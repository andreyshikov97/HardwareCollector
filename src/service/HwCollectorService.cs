// HwCollector 1.0.3 - Windows service host.
//
// The host is intentionally small: it owns the service lifecycle and starts
// hwcollector.exe (PowerShell collector compiled to exe) on two independent
// schedules:
//   * State     - every StateIntervalMinutes (default 15 minutes);
//   * Inventory - every InventoryIntervalHours (default 12 hours, twice a day).
// Settings are read from config\hwcollector.json next to this executable.
// No Windows Task Scheduler task and no external service wrapper is required.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.ServiceProcess;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;

namespace HwCollector.Service
{
    public sealed class HwCollectorWindowsService : ServiceBase
    {
        private const string DefaultLogPath = @"logs\hwcollector-service.log";
        private const string DefaultCollectorExe = "hwcollector.exe";
        private const string DefaultStatePath = @"out\hw_state.json";
        private const string DefaultInventoryPath = @"out\hw_inventory.json";

        private readonly object _sync = new object();
        private readonly object _logSync = new object();
        private readonly ManualResetEvent _stopEvent = new ManualResetEvent(false);
        private Thread _worker;
        private Process _currentProcess;
        private volatile bool _stopping;

        private string _root;
        private string _collectorExe;
        private string _configPath;
        private string _logPath;
        private string _stateOutputPath;
        private string _inventoryOutputPath;
        private int _stateIntervalSec;
        private int _inventoryIntervalSec;
        private int _startupDelaySec;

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
            _root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/');
            if (string.IsNullOrEmpty(_root)) { _root = AppDomain.CurrentDomain.BaseDirectory; }
            _configPath = Path.Combine(_root, @"config\hwcollector.json");
            LoadConfiguration();

            _stopping = false;
            _stopEvent.Reset();
            _worker = new Thread(WorkerLoop);
            _worker.IsBackground = true;
            _worker.Name = "HwCollectorWorker";
            _worker.Start();
            Log("Service started. state interval=" + _stateIntervalSec + "s, inventory interval=" + _inventoryIntervalSec + "s, startup delay=" + _startupDelaySec + "s.");
        }

        protected override void OnStop()
        {
            RequestAdditionalTime(30000);
            StopWorker("Service stop requested.");
        }

        protected override void OnShutdown()
        {
            StopWorker("System shutdown requested.");
        }

        private void StopWorker(string reason)
        {
            _stopping = true;
            _stopEvent.Set();
            Log(reason);

            Process process = null;
            lock (_sync) { process = _currentProcess; }
            if (process != null)
            {
                try { KillProcessTree(process); } catch { }
            }
            if (_worker != null)
            {
                try { _worker.Join(20000); } catch { }
            }
            Log("Service stopped.");
        }

        private void LoadConfiguration()
        {
            // Safe defaults: 15 minutes state, 12 hours inventory, 3 seconds delay.
            _stateIntervalSec = 15 * 60;
            _inventoryIntervalSec = 12 * 60 * 60;
            _startupDelaySec = 3;
            string collectorExeSetting = null;
            string logSetting = null;
            string stateSetting = null;
            string inventorySetting = null;

            try
            {
                if (File.Exists(_configPath))
                {
                    string text = File.ReadAllText(_configPath, Encoding.UTF8);
                    JavaScriptSerializer serializer = new JavaScriptSerializer();
                    Dictionary<string, object> root = serializer.Deserialize<Dictionary<string, object>>(text);
                    if (root != null)
                    {
                        stateSetting = GetString(root, "StateOutputPath");
                        inventorySetting = GetString(root, "InventoryOutputPath");
                        collectorExeSetting = GetString(root, "CollectorExePath");
                        Dictionary<string, object> service = GetDictionary(root, "Service");
                        if (service != null)
                        {
                            int minutes = GetInt(service, "StateIntervalMinutes", 15);
                            if (minutes < 1) { minutes = 1; }
                            _stateIntervalSec = minutes * 60;
                            int secondsOverride = GetInt(service, "StateIntervalSeconds", 0);
                            if (secondsOverride > 0) { _stateIntervalSec = secondsOverride; }

                            int hours = GetInt(service, "InventoryIntervalHours", 12);
                            if (hours < 1) { hours = 1; }
                            _inventoryIntervalSec = hours * 3600;
                            int invSecondsOverride = GetInt(service, "InventoryIntervalSeconds", 0);
                            if (invSecondsOverride > 0) { _inventoryIntervalSec = invSecondsOverride; }

                            _startupDelaySec = GetInt(service, "StartupDelaySeconds", 3);
                            logSetting = GetString(service, "LogPath");
                        }
                    }
                }
            }
            catch (Exception ex)
            {
                Log("Configuration read failed, using defaults: " + ex.Message);
            }

            if (_stateIntervalSec < 5) { _stateIntervalSec = 5; }
            if (_inventoryIntervalSec < 5) { _inventoryIntervalSec = 5; }
            if (_startupDelaySec < 0) { _startupDelaySec = 0; }
            if (_startupDelaySec > 300) { _startupDelaySec = 300; }

            _stateOutputPath = ResolvePath(stateSetting, DefaultStatePath);
            _inventoryOutputPath = ResolvePath(inventorySetting, DefaultInventoryPath);
            _collectorExe = ResolvePath(collectorExeSetting, DefaultCollectorExe);
            _logPath = ResolvePath(logSetting, DefaultLogPath);
        }

        private string ResolvePath(string value, string fallback)
        {
            if (string.IsNullOrWhiteSpace(value)) { value = fallback; }
            string expanded = Environment.ExpandEnvironmentVariables(value);
            if (Path.IsPathRooted(expanded))
            {
                return Path.GetFullPath(expanded);
            }
            return Path.GetFullPath(Path.Combine(_root, expanded));
        }

        private static string GetString(Dictionary<string, object> dictionary, string key)
        {
            if (dictionary == null || !dictionary.ContainsKey(key) || dictionary[key] == null) { return null; }
            return Convert.ToString(dictionary[key], CultureInfo.InvariantCulture);
        }

        private static Dictionary<string, object> GetDictionary(Dictionary<string, object> dictionary, string key)
        {
            if (dictionary == null || !dictionary.ContainsKey(key) || dictionary[key] == null) { return null; }
            return dictionary[key] as Dictionary<string, object>;
        }

        private static int GetInt(Dictionary<string, object> dictionary, string key, int fallback)
        {
            if (dictionary == null || !dictionary.ContainsKey(key) || dictionary[key] == null) { return fallback; }
            try { return Convert.ToInt32(dictionary[key], CultureInfo.InvariantCulture); }
            catch { return fallback; }
        }

        private void WorkerLoop()
        {
            try
            {
                Log("Worker started. root=" + _root + ", collector=" + _collectorExe + ", state=" + _stateOutputPath + ", inventory=" + _inventoryOutputPath);
                if (_startupDelaySec > 0)
                {
                    _stopEvent.WaitOne(_startupDelaySec * 1000);
                }
                if (_stopping) { return; }

                DateTime now = DateTime.UtcNow;
                DateTime stateWritten = GetLastWriteUtc(_stateOutputPath);
                DateTime inventoryWritten = GetLastWriteUtc(_inventoryOutputPath);
                DateTime nextState = ComputeNext(now, stateWritten, _stateIntervalSec);
                DateTime nextInventory = ComputeNext(now, inventoryWritten, _inventoryIntervalSec);
                Log("Schedule: next state at " + nextState.ToString("o", CultureInfo.InvariantCulture) + ", next inventory at " + nextInventory.ToString("o", CultureInfo.InvariantCulture));

                while (!_stopping)
                {
                    now = DateTime.UtcNow;
                    if (now >= nextState)
                    {
                        bool ok = RunCollector("State", _stateOutputPath, 180);
                        now = DateTime.UtcNow;
                        nextState = now.AddSeconds(ok ? _stateIntervalSec : Math.Min(60, Math.Max(10, _stateIntervalSec)));
                        Log("Next state collection at " + nextState.ToString("o", CultureInfo.InvariantCulture));
                    }
                    if (!_stopping && DateTime.UtcNow >= nextInventory)
                    {
                        bool ok = RunCollector("Inventory", _inventoryOutputPath, 300);
                        now = DateTime.UtcNow;
                        nextInventory = now.AddSeconds(ok ? _inventoryIntervalSec : Math.Min(300, Math.Max(30, _inventoryIntervalSec)));
                        Log("Next inventory collection at " + nextInventory.ToString("o", CultureInfo.InvariantCulture));
                    }
                    if (_stopping) { break; }

                    DateTime next = nextState < nextInventory ? nextState : nextInventory;
                    double waitMs = (next - DateTime.UtcNow).TotalMilliseconds;
                    if (waitMs < 100) { waitMs = 100; }
                    if (waitMs > 2000) { waitMs = 2000; }
                    _stopEvent.WaitOne((int)waitMs);
                }
            }
            catch (Exception ex)
            {
                Log("Worker fatal error: " + ex.ToString());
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
            DateTime started = DateTime.UtcNow;
            Log("Collection started: mode=" + mode);
            Process process = null;
            try
            {
                if (!File.Exists(_collectorExe))
                {
                    Log("Collector executable not found: " + _collectorExe);
                    return false;
                }
                ProcessStartInfo info = new ProcessStartInfo();
                info.FileName = _collectorExe;
                info.Arguments = "-Mode " + mode;
                info.WorkingDirectory = _root;
                info.UseShellExecute = false;
                info.CreateNoWindow = true;
                info.WindowStyle = ProcessWindowStyle.Hidden;

                process = new Process();
                process.StartInfo = info;
                lock (_sync)
                {
                    if (_stopping) { return false; }
                    _currentProcess = process;
                }
                process.Start();
                bool exited = process.WaitForExit(timeoutSec * 1000);
                if (!exited)
                {
                    Log("Collection timed out after " + timeoutSec + "s: mode=" + mode);
                    KillProcessTree(process);
                    try { process.WaitForExit(5000); } catch { }
                    return false;
                }
                int exitCode = process.ExitCode;
                double durationMs = (DateTime.UtcNow - started).TotalMilliseconds;
                bool fileFresh = false;
                try
                {
                    if (File.Exists(outputPath) && File.GetLastWriteTimeUtc(outputPath) >= started.AddSeconds(-2))
                    {
                        fileFresh = true;
                    }
                }
                catch { }
                Log("Collection finished: mode=" + mode + ", exit=" + exitCode + ", duration=" + ((int)durationMs) + " ms, fresh=" + fileFresh);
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
                if (process != null)
                {
                    try { process.Dispose(); } catch { }
                }
            }
        }

        private static void KillProcessTree(Process process)
        {
            if (process == null) { return; }
            try
            {
                if (process.HasExited) { return; }
            }
            catch { }
            try
            {
                ProcessStartInfo info = new ProcessStartInfo();
                info.FileName = "taskkill.exe";
                info.Arguments = "/PID " + process.Id.ToString(CultureInfo.InvariantCulture) + " /T /F";
                info.UseShellExecute = false;
                info.CreateNoWindow = true;
                info.WindowStyle = ProcessWindowStyle.Hidden;
                using (Process killer = Process.Start(info))
                {
                    if (killer != null) { killer.WaitForExit(5000); }
                }
            }
            catch
            {
                try { process.Kill(); } catch { }
            }
        }

        private void Log(string message)
        {
            try
            {
                lock (_logSync)
                {
                    string directory = Path.GetDirectoryName(_logPath);
                    if (!string.IsNullOrEmpty(directory) && !Directory.Exists(directory))
                    {
                        Directory.CreateDirectory(directory);
                    }
                    try
                    {
                        if (File.Exists(_logPath) && new FileInfo(_logPath).Length > 5 * 1024 * 1024)
                        {
                            string archive = _logPath + ".1";
                            if (File.Exists(archive)) { File.Delete(archive); }
                            File.Move(_logPath, archive);
                        }
                    }
                    catch { }
                    string line = DateTimeOffset.Now.ToString("yyyy-MM-ddTHH:mm:sszzz", CultureInfo.InvariantCulture) + " [INFO] " + message + Environment.NewLine;
                    File.AppendAllText(_logPath, line, new UTF8Encoding(false));
                }
            }
            catch { }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                try { _stopEvent.Close(); } catch { }
            }
            base.Dispose(disposing);
        }

        public static void Main(string[] args)
        {
            if (args != null && args.Length > 0 && (args[0] == "--version" || args[0] == "/version"))
            {
                Console.WriteLine("HwCollector service host 1.0.3");
                return;
            }
            ServiceBase.Run(new HwCollectorWindowsService());
        }
    }
}
