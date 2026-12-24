using System.Diagnostics;
using System.Globalization;
using System.ServiceProcess;
using HwCollector.Core.Common;

namespace HwCollector.Service;

/// <summary>
/// Two independent collection schedules ported from src\service\HwCollectorService.cs:
///   State     - every StateIntervalMinutes (default 15 minutes);
///   Inventory - every InventoryIntervalHours (default 12 hours).
/// The collector itself is started as a child process (hwcollector.exe -Mode ...)
/// so the global collection mutex, cache fallbacks and legacy modes stay exactly
/// as in 1.0.3.
/// </summary>
public sealed class CollectorScheduler : IDisposable
{
    private readonly ServiceHostConfig _config;
    private readonly ManualResetEvent _stopEvent = new(false);
    private readonly object _sync = new();
    private Process? _currentProcess;
    private Thread? _worker;
    private volatile bool _stopping;
    private int _stopRequested;

    public CollectorScheduler(ServiceHostConfig config)
    {
        _config = config;
    }

    public void Start()
    {
        if (_stopping) { return; }
        if (!string.IsNullOrEmpty(_config.LoadError)) { Log(_config.LoadError!); }
        _stopping = false;
        _stopEvent.Reset();
        _worker = new Thread(WorkerLoop)
        {
            IsBackground = true,
            Name = "HwCollectorWorker",
        };
        _worker.Start();
        Log($"Service started. state interval={_config.StateIntervalSec}s, inventory interval={_config.InventoryIntervalSec}s, startup delay={_config.StartupDelaySec}s.");
    }

    public void Stop(string reason)
    {
        if (Interlocked.Exchange(ref _stopRequested, 1) != 0) { return; }
        _stopping = true;
        _stopEvent.Set();
        Log(reason);

        Process? process;
        lock (_sync) { process = _currentProcess; }
        if (process is not null)
        {
            try { KillProcessTree(process); } catch { }
        }
        if (_worker is not null)
        {
            try { _worker.Join(20000); } catch { }
        }
        Log("Service stopped.");
    }

    /// <summary>
    /// Runs one State pass and one Inventory pass synchronously (used by the
    /// --collect-once smoke mode and diagnostics).
    /// </summary>
    public bool RunOnce()
    {
        if (!string.IsNullOrEmpty(_config.LoadError)) { Log(_config.LoadError!); }
        var stateOk = RunCollector("State", _config.StateOutputPath, 180);
        var inventoryOk = RunCollector("Inventory", _config.InventoryOutputPath, 300);
        return stateOk && inventoryOk;
    }

    private void WorkerLoop()
    {
        try
        {
            Log("Worker started. root=" + _config.Root + ", collector=" + _config.CollectorExe +
                ", state=" + _config.StateOutputPath + ", inventory=" + _config.InventoryOutputPath);
            if (_config.StartupDelaySec > 0)
            {
                _stopEvent.WaitOne(_config.StartupDelaySec * 1000);
            }
            if (_stopping) { return; }

            var now = DateTime.UtcNow;
            var stateWritten = GetLastWriteUtc(_config.StateOutputPath);
            var inventoryWritten = GetLastWriteUtc(_config.InventoryOutputPath);
            var nextState = ComputeNext(now, stateWritten, _config.StateIntervalSec);
            var nextInventory = ComputeNext(now, inventoryWritten, _config.InventoryIntervalSec);
            Log("Schedule: next state at " + nextState.ToString("o", CultureInfo.InvariantCulture) +
                ", next inventory at " + nextInventory.ToString("o", CultureInfo.InvariantCulture));

            while (!_stopping)
            {
                now = DateTime.UtcNow;
                if (now >= nextState)
                {
                    var ok = RunCollector("State", _config.StateOutputPath, 180);
                    now = DateTime.UtcNow;
                    nextState = now.AddSeconds(ok ? _config.StateIntervalSec : Math.Min(60, Math.Max(10, _config.StateIntervalSec)));
                    Log("Next state collection at " + nextState.ToString("o", CultureInfo.InvariantCulture));
                }
                if (!_stopping && DateTime.UtcNow >= nextInventory)
                {
                    var ok = RunCollector("Inventory", _config.InventoryOutputPath, 300);
                    now = DateTime.UtcNow;
                    nextInventory = now.AddSeconds(ok ? _config.InventoryIntervalSec : Math.Min(300, Math.Max(30, _config.InventoryIntervalSec)));
                    Log("Next inventory collection at " + nextInventory.ToString("o", CultureInfo.InvariantCulture));
                }
                if (_stopping) { break; }

                var next = nextState < nextInventory ? nextState : nextInventory;
                var waitMs = (next - DateTime.UtcNow).TotalMilliseconds;
                if (waitMs < 100) { waitMs = 100; }
                if (waitMs > 2000) { waitMs = 2000; }
                _stopEvent.WaitOne((int)waitMs);
            }
        }
        catch (Exception ex)
        {
            Log("Worker fatal error: " + ex);
        }
        finally
        {
            Log("Worker finished.");
        }
    }

    private static DateTime ComputeNext(DateTime now, DateTime lastWritten, int intervalSec)
    {
        if (lastWritten == DateTime.MinValue) { return now; }
        if (lastWritten > now) { return now.AddSeconds(intervalSec); }
        if ((now - lastWritten).TotalSeconds >= intervalSec) { return now; }
        return lastWritten.AddSeconds(intervalSec);
    }

    private static DateTime GetLastWriteUtc(string path)
    {
        try
        {
            if (File.Exists(path)) { return File.GetLastWriteTimeUtc(path); }
        }
        catch { }
        return DateTime.MinValue;
    }

    private bool RunCollector(string mode, string outputPath, int timeoutSec)
    {
        var started = DateTime.UtcNow;
        Log("Collection started: mode=" + mode);
        Process? process = null;
        try
        {
            if (!File.Exists(_config.CollectorExe))
            {
                Log("Collector executable not found: " + _config.CollectorExe);
                return false;
            }
            var info = new ProcessStartInfo
            {
                FileName = _config.CollectorExe,
                Arguments = "-Mode " + mode,
                WorkingDirectory = _config.Root,
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
            };

            process = new Process { StartInfo = info };
            lock (_sync)
            {
                if (_stopping) { return false; }
                _currentProcess = process;
            }
            process.Start();
            var exited = process.WaitForExit(timeoutSec * 1000);
            if (!exited)
            {
                Log("Collection timed out after " + timeoutSec.ToString(CultureInfo.InvariantCulture) + "s: mode=" + mode);
                KillProcessTree(process);
                try { process.WaitForExit(5000); } catch { }
                return false;
            }
            var exitCode = process.ExitCode;
            var durationMs = (DateTime.UtcNow - started).TotalMilliseconds;
            var fileFresh = false;
            try
            {
                if (File.Exists(outputPath) && File.GetLastWriteTimeUtc(outputPath) >= started.AddSeconds(-2))
                {
                    fileFresh = true;
                }
            }
            catch { }
            Log("Collection finished: mode=" + mode + ", exit=" + exitCode.ToString(CultureInfo.InvariantCulture) +
                ", duration=" + ((int)durationMs).ToString(CultureInfo.InvariantCulture) + " ms, fresh=" + fileFresh);
            return exitCode == 0 && fileFresh;
        }
        catch (Exception ex)
        {
            Log("Collection error: mode=" + mode + ": " + ex.Message);
            return false;
        }
        finally
        {
            lock (_sync) { _currentProcess = null; }
            if (process is not null)
            {
                try { process.Dispose(); } catch { }
            }
        }
    }

    private static void KillProcessTree(Process process)
    {
        try
        {
            if (process.HasExited) { return; }
        }
        catch { }
        try
        {
            var info = new ProcessStartInfo
            {
                FileName = "taskkill.exe",
                Arguments = "/PID " + process.Id.ToString(CultureInfo.InvariantCulture) + " /T /F",
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
            };
            using var killer = Process.Start(info);
            killer?.WaitForExit(5000);
        }
        catch
        {
            try { process.Kill(); } catch { }
        }
    }

    private void Log(string message)
    {
        HwPowerShell.WriteLog(message, "INFO", _config.LogPath, "INFO");
    }

    public void Dispose()
    {
        try { _stopEvent.Close(); } catch { }
        try { _stopEvent.Dispose(); } catch { }
    }
}

public sealed class HwCollectorWindowsService : ServiceBase
{
    private CollectorScheduler? _scheduler;

    public HwCollectorWindowsService()
    {
        ServiceName = "HwCollector";
        CanStop = true;
        CanShutdown = true;
        CanPauseAndContinue = false;
        CanHandlePowerEvent = false;
        AutoLog = true;
    }

    protected override void OnStart(string[] args)
    {
        var root = AppContext.BaseDirectory.TrimEnd('\\', '/');
        if (root.Length == 0) { root = AppContext.BaseDirectory; }
        var config = ServiceHostConfig.Load(root);
        _scheduler = new CollectorScheduler(config);
        _scheduler.Start();
    }

    protected override void OnStop()
    {
        try { RequestAdditionalTime(30000); } catch { }
        _scheduler?.Stop("Service stop requested.");
    }

    protected override void OnShutdown()
    {
        _scheduler?.Stop("System shutdown requested.");
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            try { _scheduler?.Dispose(); } catch { }
        }
        base.Dispose(disposing);
    }
}
