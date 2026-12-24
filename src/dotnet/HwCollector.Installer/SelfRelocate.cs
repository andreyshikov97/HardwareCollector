using System.Diagnostics;

namespace HwCollector.Installer;

/// <summary>
/// .NET apphost / single-file executables started from a directory whose path
/// contains non-ASCII characters cannot write files on some Windows
/// configurations (the same limitation that affected ps2exe in 1.0.3, where
/// loading LibreHardwareMonitorLib.dll from the Cyrillic repo path returned
/// 0x80131515). Users normally run the setup bundle from a localized folder
/// such as "Загрузки", so the installer copies itself to an ASCII directory and
/// runs that copy instead. The relaunch is guarded by an environment variable
/// to rule out loops.
/// </summary>
public static class SelfRelocate
{
    public const string GuardVariable = "HWCOLLECTOR_SETUP_RELOCATED";

    public static bool TryRelaunch(string[] args, out int exitCode)
    {
        exitCode = 0;
        var current = Environment.ProcessPath;
        if (string.IsNullOrWhiteSpace(current)) { return false; }
        if (IsAscii(current!)) { return false; }
        if (string.Equals(Environment.GetEnvironmentVariable(GuardVariable), "1", StringComparison.Ordinal))
        {
            return false;
        }

        var destinationDirectory = FindAsciiDirectory();
        if (destinationDirectory is null) { return false; }

        try
        {
            Directory.CreateDirectory(destinationDirectory);
            var destination = Path.Combine(destinationDirectory, Path.GetFileName(current!));
            if (!SameFile(current!, destination))
            {
                CopyWithRetry(current!, destination);
            }

            var info = new ProcessStartInfo
            {
                FileName = destination,
                WorkingDirectory = destinationDirectory,
                UseShellExecute = false,
                CreateNoWindow = false,
            };
            foreach (var arg in args) { info.ArgumentList.Add(arg); }
            info.Environment[GuardVariable] = "1";

            using var process = Process.Start(info);
            if (process is null) { return false; }
            process.WaitForExit();
            exitCode = process.ExitCode;
            return true;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("hwcollector-setup: could not relaunch from an ASCII directory: " + ex.Message);
            return false;
        }
    }

    private static string? FindAsciiDirectory()
    {
        var candidates = new List<string>
        {
            Path.Combine(Path.GetTempPath(), "HwCollectorSetup"),
        };
        try
        {
            candidates.Add(Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                "HwCollectorSetup"));
        }
        catch
        {
            // Special folder lookup may fail in restricted environments.
        }
        foreach (var candidate in candidates)
        {
            if (IsAscii(candidate)) { return candidate; }
        }
        return null;
    }

    private static bool IsAscii(string value)
    {
        foreach (var c in value)
        {
            if (c < 0x20 || c > 0x7E) { return false; }
        }
        return true;
    }

    private static bool SameFile(string source, string destination)
    {
        try
        {
            if (!File.Exists(destination)) { return false; }
            var sourceInfo = new FileInfo(source);
            var destinationInfo = new FileInfo(destination);
            return sourceInfo.Length == destinationInfo.Length &&
                   sourceInfo.LastWriteTimeUtc == destinationInfo.LastWriteTimeUtc;
        }
        catch
        {
            return false;
        }
    }

    private static void CopyWithRetry(string source, string destination)
    {
        Exception? lastError = null;
        for (var attempt = 1; attempt <= 4; attempt++)
        {
            try
            {
                File.Copy(source, destination, overwrite: true);
                return;
            }
            catch (Exception ex)
            {
                lastError = ex;
                Thread.Sleep(250 * attempt);
            }
        }
        throw lastError ?? new IOException("Cannot copy the setup executable to " + destination + ".");
    }
}
