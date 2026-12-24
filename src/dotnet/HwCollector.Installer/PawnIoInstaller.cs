using System.ServiceProcess;

namespace HwCollector.Installer;

/// <summary>
/// PawnIO driver provisioning ported from deploy\install.ps1 (1.0.3):
/// the bundled PawnIO_setup.exe is verified by SHA256 and Authenticode, then
/// executed as "-install -silent" only when the PawnIO service is absent.
/// </summary>
public static class PawnIoInstaller
{
    public const string PawnIoServiceName = "PawnIO";

    public static void Ensure(SetupOptions options, SetupLog log)
    {
        var setupPath = options.PawnIoSetupPath;
        if (!File.Exists(setupPath))
        {
            log.Warn("Bundled PawnIO_setup.exe is missing; LHM SuperIO sensors (fans, CMOS, rails) may stay empty.");
            return;
        }

        var hash = FileDeployer.Sha256(setupPath);
        var signatureValid = Authenticode.IsValid(setupPath);
        if (!string.Equals(hash, PinnedHashes.PawnIoSetup, StringComparison.OrdinalIgnoreCase) || !signatureValid)
        {
            log.Warn(string.Format(
                "Bundled PawnIO_setup.exe failed integrity check (SHA256 expected {0}, got {1}; signature valid: {2}); skipped.",
                PinnedHashes.PawnIoSetup, hash, signatureValid));
            return;
        }
        log.Detail("PawnIO_setup.exe verified (SHA256 + Authenticode).");

        var status = ServiceManager.GetStatus(PawnIoServiceName);
        if (status == ServiceControllerStatus.Running)
        {
            log.Step("PawnIO driver is already installed and running.");
            return;
        }
        if (status is not null)
        {
            try
            {
                ServiceManager.Start(PawnIoServiceName, 30);
                log.Step("PawnIO driver started.");
            }
            catch (Exception ex)
            {
                log.Warn("PawnIO service exists but could not be started: " + ex.Message);
            }
            return;
        }

        log.Step("Installing PawnIO driver (LibreHardwareMonitor SuperIO sensors)...");
        var result = ProcessRunner.Run(setupPath, new[] { "-install", "-silent" }, 300);
        if (result.ExitCode != 0)
        {
            log.Warn(string.Format(
                "PawnIO installer exited with code {0}; LHM SuperIO sensors (fans, CMOS, rails) may stay empty.",
                result.ExitCode));
            return;
        }

        var deadline = DateTime.UtcNow.AddSeconds(20);
        while (true)
        {
            Thread.Sleep(500);
            if (ServiceManager.Exists(PawnIoServiceName))
            {
                log.Step("PawnIO driver installed.");
                return;
            }
            if (DateTime.UtcNow >= deadline) { break; }
        }
        log.Warn("PawnIO installer returned 0, but the PawnIO service is still missing.");
    }
}
