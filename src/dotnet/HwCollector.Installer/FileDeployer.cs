using System.Runtime.InteropServices;
using System.Security.Cryptography;

namespace HwCollector.Installer;

/// <summary>
/// File copy with retries, equivalent to Copy-FileRobust from
/// deploy\install.ps1 (1.0.3): identical files are skipped by SHA256, a locked
/// destination is renamed aside on the same volume, copied again and the old
/// file is deleted later (or on reboot).
/// </summary>
public static class FileDeployer
{
    private const int MoveFileDelayUntilReboot = 4;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool MoveFileEx(string existingFileName, string? newFileName, int flags);

    public static string? TrySha256(string path)
    {
        try
        {
            if (!File.Exists(path)) { return null; }
            using var stream = File.OpenRead(path);
            return Convert.ToHexString(SHA256.HashData(stream));
        }
        catch
        {
            return null;
        }
    }

    public static string Sha256(string path) => TrySha256(path) ?? string.Empty;

    public static bool CopyFileRobust(string source, string destination, SetupLog log)
    {
        if (!File.Exists(source))
        {
            throw new SetupException("Source file not found: " + source);
        }
        var destinationDirectory = Path.GetDirectoryName(destination);
        if (!string.IsNullOrEmpty(destinationDirectory))
        {
            Directory.CreateDirectory(destinationDirectory);
        }
        if (File.Exists(destination))
        {
            var sourceHash = TrySha256(source);
            var destinationHash = TrySha256(destination);
            if (sourceHash is not null && destinationHash is not null &&
                string.Equals(sourceHash, destinationHash, StringComparison.OrdinalIgnoreCase))
            {
                return false;
            }
        }

        Exception? lastError = null;
        for (var attempt = 1; attempt <= 4; attempt++)
        {
            try
            {
                File.Copy(source, destination, overwrite: true);
                return true;
            }
            catch (Exception ex)
            {
                lastError = ex;
                Thread.Sleep(300 * attempt);
            }
        }

        if (File.Exists(destination))
        {
            var aside = destination + ".old." + Guid.NewGuid().ToString("N")[..8];
            File.Move(destination, aside, overwrite: true);
            try
            {
                File.Copy(source, destination, overwrite: true);
            }
            catch
            {
                try { File.Move(aside, destination, overwrite: true); } catch { }
                throw;
            }
            if (!RemoveWithRetry(aside))
            {
                RegisterDeleteOnReboot(aside);
            }
            log.Detail("Replaced locked file: " + destination);
            return true;
        }
        throw lastError ?? new IOException("Cannot copy '" + source + "' to '" + destination + "'.");
    }

    public static bool RemoveWithRetry(string path, int attempts = 5)
    {
        for (var attempt = 1; attempt <= attempts; attempt++)
        {
            try
            {
                if (!File.Exists(path)) { return true; }
                File.Delete(path);
                return true;
            }
            catch
            {
                Thread.Sleep(300);
            }
        }
        return false;
    }

    public static void RegisterDeleteOnReboot(string path)
    {
        try
        {
            MoveFileEx(path, null, MoveFileDelayUntilReboot);
        }
        catch
        {
            // Best effort only: the caller still reports the failure.
        }
    }

    public static void TryDelete(string path, SetupLog log, string message)
    {
        try
        {
            if (!File.Exists(path)) { return; }
            File.Delete(path);
            log.Step(message);
        }
        catch (Exception ex)
        {
            log.Warn("File could not be removed: " + path + " (" + ex.Message + ")");
        }
    }
}
