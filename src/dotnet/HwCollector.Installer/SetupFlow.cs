using System.Globalization;
using System.Security.Principal;
using System.ServiceProcess;

namespace HwCollector.Installer;

/// <summary>
/// Installation flows shared by the script-driven setup (install / uninstall)
/// and the MSI custom actions (prepare -> InstallFiles -> deploy ->
/// configure; uninstall -> RemoveFiles -> uninstall-finish). Behaviour and
/// messages follow deploy\install.ps1 and deploy\uninstall.ps1 from 1.0.3.
/// </summary>
public static class SetupFlow
{
    private static readonly string[] TemplateNames =
    [
        "zabbix_template_hwcollector_state.yaml",
        "zabbix_template_hwcollector_inventory.yaml",
        "zabbix_template_hwcollector_state_7.0.yaml",
        "zabbix_template_hwcollector_inventory_7.0.yaml",
        "zabbix_template_hwcollector_state_7.4.yaml",
        "zabbix_template_hwcollector_inventory_7.4.yaml",
    ];

    public static void Execute(SetupOptions options, SetupLog log)
    {
        switch (options.Verb)
        {
            case SetupVerb.Install:
                Install(options, log);
                break;
            case SetupVerb.Prepare:
                Prepare(options, log);
                break;
            case SetupVerb.Deploy:
                Deploy(options, log);
                break;
            case SetupVerb.Configure:
                Configure(options, log);
                break;
            case SetupVerb.Uninstall:
                Uninstall(options, log);
                if (options.RemoveData) { UninstallFinish(options, log); }
                log.Step("Uninstallation complete.");
                break;
            case SetupVerb.UninstallFinish:
                UninstallFinish(options, log);
                break;
            default:
                throw new SetupException("Unsupported command: " + options.Verb);
        }
    }

    // ------------------------------------------------------------------
    // Script-driven installation
    // ------------------------------------------------------------------
    private static void Install(SetupOptions options, SetupLog log)
    {
        RequireAdministrator();
        var source = PayloadLayout.FindSource(options, log);
        log.Step($"Installing HwCollector {SetupInfo.Version} from {source} to {options.TargetRoot}");

        EnsureDirectories(options);
        Prepare(options, log);
        DeployPayload(source, options, log);
        CopyTemplates(source, options, log);
        ApplyConfig(Path.Combine(source, "config", "hwcollector.json"), options, log);
        SystemCleanup.RemoveLegacyArtifacts(options.TargetRoot, log);
        SystemCleanup.RemoveObsoleteRuntimeFiles(options.TargetRoot, log);
        SystemCleanup.DropCaches(options.TargetRoot, log);
        CreateService(options, log);
        Configure(options, log);

        log.Step("Installation complete.");
        if (!options.Quiet)
        {
            try
            {
                Console.WriteLine();
                Console.WriteLine("Next steps:");
                Console.WriteLine("  1. Import BOTH Zabbix templates:");
                Console.WriteLine("       " + Path.Combine(options.TargetRoot, "zabbix_template_hwcollector_state.yaml"));
                Console.WriteLine("       " + Path.Combine(options.TargetRoot, "zabbix_template_hwcollector_inventory.yaml"));
                Console.WriteLine("     (7.0 and 7.4 variants are deployed next to them.)");
                Console.WriteLine("  2. Link both templates to the host (interface pointing to this machine, TCP 10050).");
                Console.WriteLine("  3. Check Latest data for hwmetrics.state.get (every " +
                                  options.StateIntervalMinutes.ToString(CultureInfo.InvariantCulture) +
                                  " min) and hwmetrics.inventory.get (every " +
                                  options.InventoryIntervalHours.ToString(CultureInfo.InvariantCulture) + " h).");
            }
            catch
            {
                // No console (for example an embedded run): the log has everything.
            }
        }
    }

    private static void DeployPayload(string source, SetupOptions options, SetupLog log)
    {
        FileDeployer.CopyFileRobust(Path.Combine(source, "hwcollector.exe"), options.CollectorExePath, log);
        FileDeployer.CopyFileRobust(Path.Combine(source, "hwcollector-service.exe"), options.ServiceExePath, log);

        var lhmSource = Path.Combine(source, "lib");
        if (!File.Exists(Path.Combine(lhmSource, "LibreHardwareMonitorLib.dll")))
        {
            throw new SetupException("LibreHardwareMonitor runtime not found at " + lhmSource);
        }
        Directory.CreateDirectory(Path.Combine(options.TargetRoot, "lib"));
        foreach (var dll in Directory.EnumerateFiles(lhmSource, "*.dll"))
        {
            FileDeployer.CopyFileRobust(dll, Path.Combine(options.TargetRoot, "lib", Path.GetFileName(dll)), log);
        }

        // Bundled helper tools: same SHA256 / Authenticode policy as 1.0.3.
        if (!options.SkipSmartCtl)
        {
            var smartctlSource = Path.Combine(source, "tools", "smartctl", "smartctl.exe");
            if (!File.Exists(smartctlSource))
            {
                log.Warn("Bundled smartctl.exe is missing in the payload; native SMART providers will be used.");
            }
            else
            {
                var hash = FileDeployer.Sha256(smartctlSource);
                if (!string.Equals(hash, PinnedHashes.SmartCtl, StringComparison.OrdinalIgnoreCase))
                {
                    log.Warn(string.Format(
                        "Bundled smartctl.exe SHA256 mismatch (expected {0}, got {1}); skipped deployment.",
                        PinnedHashes.SmartCtl, hash));
                }
                else
                {
                    FileDeployer.CopyFileRobust(smartctlSource, options.SmartCtlPath, log);
                    log.Step(@"Bundled smartctl.exe deployed (tools\smartctl\smartctl.exe), SHA256 verified.");
                }
            }
        }

        if (!options.SkipPawnIO)
        {
            var pawnioSource = Path.Combine(source, "tools", "pawnio", "PawnIO_setup.exe");
            if (!File.Exists(pawnioSource))
            {
                log.Warn("Bundled PawnIO_setup.exe is missing in the payload; LHM SuperIO sensors may stay empty.");
            }
            else
            {
                var hash = FileDeployer.Sha256(pawnioSource);
                var signatureValid = Authenticode.IsValid(pawnioSource);
                if (!string.Equals(hash, PinnedHashes.PawnIoSetup, StringComparison.OrdinalIgnoreCase) || !signatureValid)
                {
                    log.Warn(string.Format(
                        "Bundled PawnIO_setup.exe failed integrity check (SHA256 expected {0}, got {1}; signature valid: {2}); skipped.",
                        PinnedHashes.PawnIoSetup, hash, signatureValid));
                }
                else
                {
                    FileDeployer.CopyFileRobust(pawnioSource, options.PawnIoSetupPath, log);
                }
            }
        }
    }

    private static void CopyTemplates(string source, SetupOptions options, SetupLog log)
    {
        for (var index = 0; index < TemplateNames.Length; index++)
        {
            var name = TemplateNames[index];
            var templateSource = Path.Combine(source, name);
            if (!File.Exists(templateSource))
            {
                if (index < 2)
                {
                    // State and Inventory 8.0 templates are mandatory (1.0.3 contract).
                    throw new SetupException("Zabbix template not found in payload: " + templateSource);
                }
                log.Warn("Zabbix template not found in payload (skipped): " + name);
                continue;
            }
            FileDeployer.CopyFileRobust(templateSource, Path.Combine(options.TargetRoot, name), log);
        }
    }

    private static void ApplyConfig(string? payloadConfigPath, SetupOptions options, SetupLog log)
    {
        var defaults = payloadConfigPath is not null
            ? ConfigMerge.LoadDefaultsFromFile(payloadConfigPath, log)
            : ConfigMerge.LoadDefaults();
        var existing = ConfigMerge.LoadExisting(options.ConfigPath, log);
        var merged = ConfigMerge.Merge(defaults, existing);
        ConfigMerge.Align(merged, options);
        ConfigMerge.Write(options.ConfigPath, merged);
        log.Step(string.Format(
            CultureInfo.InvariantCulture,
            "Configuration aligned: state every {0} min, inventory every {1} h, startup delay {2} s.",
            options.StateIntervalMinutes, options.InventoryIntervalHours, options.StartupDelaySeconds));
    }

    // ------------------------------------------------------------------
    // MSI custom action steps
    // ------------------------------------------------------------------
    private static void Prepare(SetupOptions options, SetupLog log)
    {
        RequireAdministrator();
        if (ServiceManager.Remove(options.ServiceName, log))
        {
            log.Step($"Previous service '{options.ServiceName}' removed.");
        }
        if (SystemCleanup.RemoveLegacyTask(options.LegacyTaskName, log))
        {
            log.Step($"Legacy scheduled task '{options.LegacyTaskName}' removed (Task Scheduler is no longer used).");
        }
        var stopped = SystemCleanup.StopTargetProcesses(options.TargetRoot, log);
        if (stopped > 0) { log.Detail($"Stopped {stopped} running collector process(es)."); }
    }

    private static void Deploy(SetupOptions options, SetupLog log)
    {
        RequireAdministrator();
        log.Step($"Configuring HwCollector {SetupInfo.Version} in {options.TargetRoot}");
        EnsureDirectories(options);
        if (!File.Exists(options.CollectorExePath))
        {
            throw new SetupException("Collector executable not found: " + options.CollectorExePath);
        }
        if (!File.Exists(options.ServiceExePath))
        {
            throw new SetupException("Service host not found: " + options.ServiceExePath);
        }
        if (!File.Exists(Path.Combine(options.TargetRoot, "lib", "LibreHardwareMonitorLib.dll")))
        {
            throw new SetupException("LibreHardwareMonitor runtime not found under " + Path.Combine(options.TargetRoot, "lib"));
        }

        // In the MSI flow smartctl.exe is an MSI-owned file; -SkipSmartCtl is
        // honoured by removing it after installation (the MSI still records it,
        // so repair/uninstall stays consistent).
        if (options.SkipSmartCtl && File.Exists(options.SmartCtlPath))
        {
            try
            {
                File.Delete(options.SmartCtlPath);
                log.Step(@"Bundled smartctl.exe removed (SKIPSMARTCTL=1).");
            }
            catch (Exception ex)
            {
                log.Warn("smartctl.exe could not be removed: " + options.SmartCtlPath + " (" + ex.Message + ")");
            }
        }

        ApplyConfig(null, options, log);
        SystemCleanup.RemoveLegacyArtifacts(options.TargetRoot, log);
        SystemCleanup.RemoveObsoleteRuntimeFiles(options.TargetRoot, log);
        SystemCleanup.DropCaches(options.TargetRoot, log);
        CreateService(options, log);
    }

    private static void Configure(SetupOptions options, SetupLog log)
    {
        if (!options.SkipPawnIO)
        {
            PawnIoInstaller.Ensure(options, log);
        }

        if (!options.SkipServiceStart)
        {
            var startTime = DateTime.Now;
            ServiceManager.Start(options.ServiceName, 60);
            WaitForDocuments(options, startTime, log, 180);
        }

        if (!options.SkipAgent)
        {
            ZabbixAgent.Configure(options, log);
        }

        SystemCleanup.RemoveRenamedAsideFiles(options.TargetRoot, log);
    }

    private static void CreateService(SetupOptions options, SetupLog log)
    {
        if (!File.Exists(options.ServiceExePath))
        {
            throw new SetupException("Service host not found: " + options.ServiceExePath);
        }
        ServiceManager.Create(options.ServiceName, options.ServiceExePath, log);
        log.Step($"Windows service '{options.ServiceName}' registered (automatic start, failure restart).");
    }

    private static void WaitForDocuments(SetupOptions options, DateTime startTime, SetupLog log, int timeoutSeconds)
    {
        var deadline = DateTime.UtcNow.AddSeconds(timeoutSeconds);
        var stateReady = false;
        var inventoryReady = false;
        ServiceControllerStatus? status = null;
        while (DateTime.UtcNow < deadline)
        {
            status = ServiceManager.GetStatus(options.ServiceName);
            if (status != ServiceControllerStatus.Running) { break; }
            stateReady = stateReady || IsFresh(options.StatePath, startTime);
            inventoryReady = inventoryReady || IsFresh(options.InventoryPath, startTime);
            if (stateReady && inventoryReady) { break; }
            Thread.Sleep(2000);
        }
        status = ServiceManager.GetStatus(options.ServiceName);
        if (status == ServiceControllerStatus.Running && stateReady && inventoryReady)
        {
            log.Step(string.Format(
                CultureInfo.InvariantCulture,
                "Service running; first files: state {0:N0} bytes, inventory {1:N0} bytes.",
                new FileInfo(options.StatePath).Length, new FileInfo(options.InventoryPath).Length));
        }
        else if (stateReady && inventoryReady)
        {
            log.Warn($"Data files were written, but service state is '{status?.ToString() ?? "missing"}'.");
        }
        else
        {
            log.Warn(string.Format(
                CultureInfo.InvariantCulture,
                "Service started but both JSON files were not refreshed within {0} seconds (state={1}, inventory={2}).",
                timeoutSeconds, stateReady, inventoryReady));
        }
    }

    private static bool IsFresh(string path, DateTime since)
    {
        try
        {
            var info = new FileInfo(path);
            return info.Exists && info.Length > 0 && info.LastWriteTime >= since.AddSeconds(-2);
        }
        catch
        {
            return false;
        }
    }

    // ------------------------------------------------------------------
    // Uninstallation
    // ------------------------------------------------------------------
    private static void Uninstall(SetupOptions options, SetupLog log)
    {
        RequireAdministrator();
        if (ServiceManager.Remove(options.ServiceName, log))
        {
            log.Step($"Windows service '{options.ServiceName}' removed.");
        }
        if (SystemCleanup.RemoveLegacyTask(options.LegacyTaskName, log))
        {
            log.Step($"Legacy scheduled task '{options.LegacyTaskName}' removed.");
        }
        SystemCleanup.StopTargetProcesses(options.TargetRoot, log);

        var userParametersRemoved = false;
        if (File.Exists(options.UserParameterPath))
        {
            if (UserParametersBelongToThisInstall(options, log))
            {
                try
                {
                    File.Delete(options.UserParameterPath);
                    userParametersRemoved = true;
                    log.Step("Zabbix user parameters removed: " + options.UserParameterPath);
                }
                catch (Exception ex)
                {
                    log.Warn("Zabbix user parameters could not be removed: " + options.UserParameterPath + " (" + ex.Message + ")");
                }
            }
            else
            {
                log.Step("Zabbix user parameters kept (owned by another HwCollector installation): " + options.UserParameterPath);
            }
        }

        if (userParametersRemoved &&
            ServiceManager.GetStatus(options.AgentServiceName) == ServiceControllerStatus.Running)
        {
            try
            {
                ServiceManager.Stop(options.AgentServiceName, 30);
                ServiceManager.Start(options.AgentServiceName, 30);
                log.Step($"Service '{options.AgentServiceName}' restarted.");
            }
            catch (Exception ex)
            {
                log.Warn($"Service '{options.AgentServiceName}' could not be restarted: {ex.Message}");
            }
        }
    }

    /// <summary>
    /// hwmetrics.conf is a single shared include file, so two HwCollector
    /// installations (for example a 1.0.3 script install and a test MSI in
    /// another directory) use the same path. The file is considered owned by
    /// this installation only when it references this installation's collector
    /// executable.
    /// </summary>
    private static bool UserParametersBelongToThisInstall(SetupOptions options, SetupLog log)
    {
        try
        {
            var text = File.ReadAllText(options.UserParameterPath, System.Text.Encoding.UTF8);
            return text.IndexOf(options.CollectorExePath, StringComparison.OrdinalIgnoreCase) >= 0;
        }
        catch (Exception ex)
        {
            log.Warn("Zabbix user parameters could not be inspected: " + options.UserParameterPath + " (" + ex.Message + ")");
            return false;
        }
    }

    private static void UninstallFinish(SetupOptions options, SetupLog log)
    {
        if (!options.RemoveData)
        {
            log.Step("Data directory kept: " + options.TargetRoot);
            return;
        }
        SystemCleanup.StopTargetProcesses(options.TargetRoot, log);
        if (!Directory.Exists(options.TargetRoot))
        {
            log.Step("Data directory removed: " + options.TargetRoot);
            return;
        }
        var removed = SystemCleanup.RemoveDirectoryWithRetry(options.TargetRoot, log);
        if (!removed)
        {
            // A script-driven uninstall may run from the copy inside the target
            // directory; schedule that executable for deletion on reboot.
            var currentExe = Environment.ProcessPath;
            if (!string.IsNullOrEmpty(currentExe))
            {
                FileDeployer.RegisterDeleteOnReboot(currentExe!);
            }
            removed = SystemCleanup.RemoveDirectoryWithRetry(options.TargetRoot, log, attempts: 3);
        }
        if (removed)
        {
            log.Step("Data directory removed: " + options.TargetRoot);
        }
        else
        {
            log.Warn("Data directory could not be fully removed (files in use): " + options.TargetRoot);
        }
    }

    // ------------------------------------------------------------------
    // Shared helpers
    // ------------------------------------------------------------------
    private static void EnsureDirectories(SetupOptions options)
    {
        Directory.CreateDirectory(options.TargetRoot);
        Directory.CreateDirectory(Path.Combine(options.TargetRoot, "config"));
        Directory.CreateDirectory(Path.Combine(options.TargetRoot, "lib"));
        Directory.CreateDirectory(Path.Combine(options.TargetRoot, "out"));
        Directory.CreateDirectory(Path.Combine(options.TargetRoot, "logs"));
    }

    private static bool IsAdministrator()
    {
        try
        {
            using var identity = WindowsIdentity.GetCurrent();
            return new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    private static void RequireAdministrator()
    {
        if (!IsAdministrator())
        {
            throw new SetupException("Administrator privileges are required. Start PowerShell as Administrator.");
        }
    }
}
