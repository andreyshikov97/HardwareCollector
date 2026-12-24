using System.Diagnostics;

namespace HwCollector.Installer;

/// <summary>
/// Host cleanup ported from deploy\install.ps1 / deploy\uninstall.ps1 (1.0.3):
/// legacy scheduled task removal, stopping target collector processes, dropping
/// cached documents, removing legacy files and obsolete LHM runtime libraries.
/// </summary>
public static class SystemCleanup
{
    private static readonly string[] LegacyRelativePaths =
    [
        @"zabbix_template_hwcollector.yaml",
        "src",
    ];

    private static readonly string[] CacheRelativePaths =
    [
        @"out\hw_state.json",
        @"out\hw_inventory.json",
        @"out\hw_metrics.json",
    ];

    // LibreHardwareMonitor runtime files from the 1.0.3 net472 build that are not
    // part of the .NET 10 runtime; removed during upgrade so lib\ stays clean.
    private static readonly string[] ObsoleteRuntimeFiles =
    [
        "Aga.Controls.dll",
        "Microsoft.Bcl.AsyncInterfaces.dll",
        "Microsoft.Bcl.HashCode.dll",
        "Microsoft.Win32.TaskScheduler.dll",
        "OxyPlot.dll",
        "OxyPlot.WindowsForms.dll",
        "System.Buffers.dll",
        "System.CodeDom.dll",
        "System.Collections.Immutable.dll",
        "System.Formats.Nrbf.dll",
        "System.IO.Pipelines.dll",
        "System.Memory.dll",
        "System.Numerics.Vectors.dll",
        "System.Reflection.Metadata.dll",
        "System.Resources.Extensions.dll",
        "System.Runtime.CompilerServices.Unsafe.dll",
        "System.Security.AccessControl.dll",
        "System.Security.Principal.Windows.dll",
        "System.Threading.AccessControl.dll",
        "System.Threading.Tasks.Extensions.dll",
    ];

    private static string SystemExe(string name) => Path.Combine(Environment.SystemDirectory, name);

    public static bool RemoveLegacyTask(string taskName, SetupLog log)
    {
        var schtasks = SystemExe("schtasks.exe");
        var query = ProcessRunner.Run(schtasks, new[] { "/Query", "/TN", taskName }, 30);
        if (query.ExitCode != 0) { return false; }
        ProcessRunner.Run(schtasks, new[] { "/End", "/TN", taskName }, 30);
        Thread.Sleep(1000);
        var delete = ProcessRunner.Run(schtasks, new[] { "/Delete", "/TN", taskName, "/F" }, 30);
        if (delete.ExitCode != 0)
        {
            log.Warn($"Legacy scheduled task '{taskName}' could not be removed: {ProcessRunner.Summary(delete)}");
            return false;
        }
        return true;
    }

    public static int StopTargetProcesses(string root, SetupLog log, int timeoutSeconds = 12)
    {
        var rootPrefix = root.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
            + Path.DirectorySeparatorChar;
        var killed = 0;
        var deadline = DateTime.UtcNow.AddSeconds(timeoutSeconds);
        while (true)
        {
            var targets = FindTargetProcesses(rootPrefix);
            if (targets.Count == 0) { return killed; }
            foreach (var process in targets)
            {
                try
                {
                    process.Kill(entireProcessTree: true);
                    killed++;
                    log.Detail($"Stopped process {process.ProcessName} ({process.Id}).");
                }
                catch (Exception ex)
                {
                    log.Detail($"Process {process.Id} could not be stopped: {ex.Message}");
                }
                finally
                {
                    process.Dispose();
                }
            }
            if (DateTime.UtcNow >= deadline) { return killed; }
            Thread.Sleep(500);
        }
    }

    private static List<Process> FindTargetProcesses(string rootPrefix)
    {
        var result = new List<Process>();
        var self = Environment.ProcessId;
        foreach (var name in new[] { "hwcollector", "hwcollector-service" })
        {
            foreach (var process in Process.GetProcessesByName(name))
            {
                if (process.Id == self || !IsTargetProcess(process, rootPrefix))
                {
                    process.Dispose();
                    continue;
                }
                result.Add(process);
            }
        }
        return result;
    }

    private static bool IsTargetProcess(Process process, string rootPrefix)
    {
        try
        {
            var image = process.MainModule?.FileName;
            if (!string.IsNullOrEmpty(image))
            {
                return image!.StartsWith(rootPrefix, StringComparison.OrdinalIgnoreCase);
            }
        }
        catch
        {
            // The image path of a System process may be unreadable.
        }
        // Only hwcollector*.exe are matched by name, so treat unknown paths as ours.
        return true;
    }

    public static void RemoveLegacyArtifacts(string root, SetupLog log)
    {
        foreach (var relative in LegacyRelativePaths)
        {
            var path = Path.Combine(root, relative);
            try
            {
                if (Directory.Exists(path))
                {
                    Directory.Delete(path, recursive: true);
                    log.Detail("Removed legacy directory: " + path);
                }
                else if (File.Exists(path))
                {
                    File.Delete(path);
                    log.Detail("Removed legacy file: " + path);
                }
            }
            catch (Exception ex)
            {
                log.Warn($"Legacy path could not be removed: {path} ({ex.Message})");
            }
        }
    }

    public static void DropCaches(string root, SetupLog log)
    {
        foreach (var relative in CacheRelativePaths)
        {
            var path = Path.Combine(root, relative);
            try
            {
                if (File.Exists(path))
                {
                    File.Delete(path);
                    log.Detail("Removed cache file: " + path);
                }
            }
            catch (Exception ex)
            {
                log.Warn($"Cache file could not be removed: {path} ({ex.Message})");
            }
        }
    }

    public static void RemoveObsoleteRuntimeFiles(string root, SetupLog log)
    {
        foreach (var name in ObsoleteRuntimeFiles)
        {
            var path = Path.Combine(root, "lib", name);
            try
            {
                if (File.Exists(path))
                {
                    File.Delete(path);
                    log.Detail("Removed obsolete runtime file: " + path);
                }
            }
            catch (Exception ex)
            {
                log.Warn($"Obsolete runtime file could not be removed: {path} ({ex.Message})");
            }
        }
    }

    public static void RemoveRenamedAsideFiles(string root, SetupLog log)
    {
        try
        {
            foreach (var file in Directory.EnumerateFiles(root, "*.old.*", SearchOption.AllDirectories))
            {
                try
                {
                    File.Delete(file);
                    log.Detail("Removed leftover file: " + file);
                }
                catch (Exception ex)
                {
                    log.Detail($"Leftover file could not be removed: {file} ({ex.Message})");
                }
            }
        }
        catch (Exception ex)
        {
            log.Detail("Leftover file scan failed: " + ex.Message);
        }
    }

    public static bool RemoveDirectoryWithRetry(string path, SetupLog log, Action? beforeRetry = null, int attempts = 6)
    {
        if (!Directory.Exists(path)) { return true; }
        for (var attempt = 1; attempt <= attempts; attempt++)
        {
            try
            {
                Directory.Delete(path, recursive: true);
                return true;
            }
            catch (Exception ex)
            {
                log.Detail($"Directory removal attempt {attempt} failed: {path} ({ex.Message})");
                if (beforeRetry is not null) { try { beforeRetry(); } catch { } }
                Thread.Sleep(500);
            }
        }
        return false;
    }
}
