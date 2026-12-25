using System.Management;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using HwCollector.Core.Providers;
using HwCollector.Core.Sensors;
using HwCollector.Core.Smart;
using HwCollector.Core.Smbios;

namespace HwCollector.Core.Collection;

/// <summary>
/// Port of Invoke-HwCollection from src\HwCollector.ps1. Builds the internal
/// schema=1 document consumed by ProfileProjector for State/Inventory output
/// and by the legacy Stdout/File/Send modes.
/// </summary>
public static class Collector
{
    public static JsonObject Collect(HwConfig config, string mode, string rootDirectory, Action<string, string> log)
    {
        var started = DateTime.UtcNow;
        var errors = new JsonArray();
        var issues = new JsonArray();
        var document = new JsonObject
        {
            ["schema"] = 1,
            ["collector"] = new JsonObject
            {
                ["name"] = "HwCollector",
                ["version"] = HwPowerShell.CollectorVersion,
                ["mode"] = mode,
                ["host"] = HwPowerShell.GetHostName(),
                ["fqdn"] = HwPowerShell.GetHostFqdn(),
                ["duration_ms"] = null,
                ["errors"] = new JsonArray(),
            },
            ["collected_at"] = HwPowerShell.IsoTimestamp(),
            ["collected_at_unix"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
            ["uptime_seconds"] = HwPowerShell.N(GetUptimeSeconds()),
            ["system"] = null,
            ["cpu"] = null,
            ["motherboard"] = null,
            ["platform"] = null,
            ["memory"] = null,
            ["gpus"] = null,
            ["storage"] = null,
            ["cooling"] = null,
            ["temperatures"] = null,
            ["voltages"] = null,
            ["summary"] = null,
            ["issues"] = new JsonArray(),
        };

        // 1. Firmware inventory (SMBIOS). Failure here must not stop the rest.
        JsonObject? smbios = null;
        try
        {
            smbios = SmbiosParser.ParseToJson();
            if (!HwPowerShell.Truthy(smbios?["available"]))
            {
                AddError(errors, "smbios", "SMBIOS data is not available.");
            }
        }
        catch (Exception ex)
        {
            AddError(errors, "smbios", ex.Message);
            log($"SMBIOS stage failed: {ex.Message}", "WARN");
        }

        // 2. LibreHardwareMonitor sensors (single snapshot for all consumers).
        LhmSnapshot? sensors = null;
        if (config.EnableLhm)
        {
            try
            {
                var libraryPath = config.LhmLibraryPath;
                if (!string.IsNullOrEmpty(libraryPath) && !Path.IsPathRooted(libraryPath))
                {
                    libraryPath = HwPowerShell.ResolvePath(libraryPath, rootDirectory);
                }
                sensors = LhmProvider.GetSnapshot(libraryPath, true);
                if (!sensors.Available)
                {
                    var message = sensors.Error ?? "";
                    AddError(errors, "lhm", message);
                    log($"LHM stage failed: {message}", "WARN");
                }
            }
            catch (Exception ex)
            {
                AddError(errors, "lhm", ex.Message);
                log($"LHM stage failed: {ex.Message}", "WARN");
            }
        }

        // 3. Native SMART sources.
        IReadOnlyList<AtaSmartEntry> ataSmart = [];
        if (config.EnableNativeSmart)
        {
            try { ataSmart = SmartTools.GetAtaSmartData(); }
            catch (Exception ex) { AddError(errors, "smart-ata", ex.Message); }
        }
        SmartCtlData? smartCtl = null;
        var runSmartCtl = config.EnableSmartCtl;
        if (runSmartCtl && config.SmartCtlOnlyIfNeeded)
        {
            try
            {
                var driveCount = Wmi.Query(@"root\cimv2", "SELECT Index FROM Win32_DiskDrive").Count;
                var ataCount = 0;
                foreach (var entry in ataSmart) { if (entry is not null) { ataCount++; } }
                var lhmCount = 0;
                if (sensors is { Available: true })
                {
                    var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    foreach (var sensor in sensors.Sensors)
                    {
                        if (string.Equals(sensor.HardwareType, "Storage", StringComparison.OrdinalIgnoreCase) &&
                            !string.IsNullOrEmpty(sensor.HardwareName))
                        {
                            names.Add(sensor.HardwareName);
                        }
                    }
                    lhmCount = names.Count;
                }
                if (driveCount > 0 && ataCount + lhmCount >= driveCount)
                {
                    runSmartCtl = false;
                    log($"smartctl skipped: native SMART coverage ({ataCount} ATA + {lhmCount} LHM) covers {driveCount} disk(s).", "DEBUG");
                }
            }
            catch { runSmartCtl = true; }
        }
        if (runSmartCtl)
        {
            try
            {
                smartCtl = SmartTools.GetSmartCtlData(config.SmartCtlPath, config.SmartCtlTimeoutSec);
                if (!smartCtl.Available && smartCtl.Error is not null &&
                    !Regex.IsMatch(smartCtl.Error, "not found", RegexOptions.IgnoreCase))
                {
                    AddError(errors, "smartctl", smartCtl.Error);
                }
            }
            catch (Exception ex) { AddError(errors, "smartctl", ex.Message); }
        }

        // 4. Inventory and load providers.
        try { document["system"] = SystemProviders.GetSystemInfo(smbios); }
        catch (Exception ex)
        {
            AddError(errors, "system", ex.Message);
            document["system"] = new JsonObject
            {
                ["hostname"] = Environment.GetEnvironmentVariable("COMPUTERNAME"),
                ["error"] = ex.Message,
            };
        }

        JsonObject? cpu = null;
        try
        {
            double? acpi = null;
            try { acpi = HardwareProviders.GetAcpiThermalTemperature(); } catch { }
            cpu = SystemProviders.GetCpuInfo(smbios, sensors, acpi);
            document["cpu"] = cpu;
        }
        catch (Exception ex)
        {
            AddError(errors, "cpu", ex.Message);
            document["cpu"] = new JsonObject { ["error"] = ex.Message };
        }

        try { document["motherboard"] = SystemProviders.GetMotherboardInfo(smbios); }
        catch (Exception ex)
        {
            AddError(errors, "motherboard", ex.Message);
            document["motherboard"] = new JsonObject { ["error"] = ex.Message };
        }

        try
        {
            document["platform"] = SystemProviders.GetPlatformProfile(
                smbios,
                document["motherboard"] as JsonObject,
                document["system"] as JsonObject);
        }
        catch (Exception ex) { AddError(errors, "platform", ex.Message); }

        JsonObject? memory = null;
        try
        {
            memory = SystemProviders.GetMemoryInfo(smbios, sensors);
            document["memory"] = memory;
        }
        catch (Exception ex)
        {
            AddError(errors, "memory", ex.Message);
            document["memory"] = new JsonObject { ["error"] = ex.Message };
        }

        JsonObject? gpus = null;
        try
        {
            string? smiPath = null;
            if (config.EnableNvidiaSmi && !string.IsNullOrEmpty(config.NvidiaSmiPath))
            {
                smiPath = HwPowerShell.ResolvePath(config.NvidiaSmiPath, rootDirectory);
                if (smiPath is not null && !File.Exists(smiPath)) { smiPath = null; }
            }
            gpus = HardwareProviders.GetGpuInfo(sensors, smiPath);
            document["gpus"] = gpus;
            var gpuError = HwPowerShell.JsonString(gpus["error"]);
            if (!string.IsNullOrEmpty(gpuError))
            {
                AddError(errors, "gpu", gpuError);
            }
        }
        catch (Exception ex)
        {
            AddError(errors, "gpu", ex.Message);
            document["gpus"] = new JsonObject
            {
                ["count"] = 0,
                ["gpus"] = new JsonArray(),
                ["gpu_map"] = new JsonObject(),
                ["driver_state"] = "unknown",
                ["vendor_driver_count"] = 0,
                ["basic_driver_count"] = 0,
                ["error"] = ex.Message,
            };
        }

        VolumesResult? volumes = null;
        if (config.CollectVolumes)
        {
            try { volumes = StorageProviders.GetVolumes(); }
            catch (Exception ex) { AddError(errors, "volumes", ex.Message); }
        }
        Dictionary<int, DiskPerf>? performance = null;
        try { performance = HardwareProviders.GetDiskPerformance(); }
        catch (Exception ex) { AddError(errors, "disk-performance", ex.Message); }

        JsonObject? storage = null;
        try
        {
            storage = StorageProviders.GetStorageInfo(sensors, volumes, performance, ataSmart, smartCtl, config.IncludeSmartAttributes);
            document["storage"] = storage;
        }
        catch (Exception ex)
        {
            AddError(errors, "storage", ex.Message);
            document["storage"] = new JsonObject
            {
                ["disks"] = new JsonArray(),
                ["storage_map"] = new JsonObject(),
                ["smart_summary"] = new JsonObject(),
                ["error"] = ex.Message,
            };
        }

        try
        {
            document["cooling"] = HardwareProviders.GetCoolingInfo(sensors, config.MaxFanRpm, document["platform"] as JsonObject);
        }
        catch (Exception ex)
        {
            AddError(errors, "cooling", ex.Message);
            document["cooling"] = new JsonObject { ["error"] = ex.Message };
        }

        try { document["temperatures"] = HardwareProviders.GetTemperatureInfo(sensors, cpu, gpus, storage); }
        catch (Exception ex)
        {
            AddError(errors, "temperatures", ex.Message);
            document["temperatures"] = new JsonObject { ["error"] = ex.Message };
        }

        try { document["voltages"] = HardwareProviders.GetVoltageInfo(sensors); }
        catch (Exception ex)
        {
            AddError(errors, "voltages", ex.Message);
            document["voltages"] = new JsonObject { ["error"] = ex.Message };
        }

        // 5. Derived summary and issues.
        var cpuLoad = cpu is not null ? HwPowerShell.JsonDouble(cpu["load_pct"]) : null;
        var ramUsed = memory is not null ? HwPowerShell.JsonDouble(memory["used_pct"]) : null;
        double? gpuLoad = null;
        double? gpuTemp = null;
        if (gpus?["gpus"] is JsonArray gpuArray && gpuArray.Count > 0)
        {
            var loads = gpuArray
                .Select(g => g is JsonObject go ? HwPowerShell.JsonDouble(go["load_pct"]) : null)
                .Where(v => v is not null).Select(v => v!.Value).ToList();
            if (loads.Count > 0) { gpuLoad = loads.Max(); }
            var temps = gpuArray
                .Select(g => g is JsonObject go ? HwPowerShell.JsonDouble(go["temperature_c"]) : null)
                .Where(v => v is not null).Select(v => v!.Value).ToList();
            if (temps.Count > 0) { gpuTemp = temps.Max(); }
        }

        double? diskLoad = null;
        double? diskHealthMin = null;
        double? diskTempMax = null;
        var smartFailed = 0;
        var diskStatusWorst = "good";
        var diskStatusRank = 0;
        if (storage?["disks"] is JsonArray diskArray && diskArray.Count > 0)
        {
            var loads = diskArray
                .Select(d => d is JsonObject dobj ? HwPowerShell.JsonDouble(dobj["load_pct"]) : null)
                .Where(v => v is not null).Select(v => v!.Value).ToList();
            if (loads.Count > 0) { diskLoad = loads.Max(); }
            var healths = diskArray
                .Select(d => d is JsonObject dobj && dobj["health"] is JsonObject h ? HwPowerShell.JsonDouble(h["percent"]) : null)
                .Where(v => v is not null).Select(v => v!.Value).ToList();
            if (healths.Count > 0) { diskHealthMin = healths.Min(); }
            var temps = diskArray
                .Select(d => d is JsonObject dobj ? HwPowerShell.JsonDouble(dobj["temperature_c"]) : null)
                .Where(v => v is not null).Select(v => v!.Value).ToList();
            if (temps.Count > 0) { diskTempMax = temps.Max(); }
            foreach (var diskNode in diskArray)
            {
                if (diskNode is not JsonObject disk) { continue; }
                var smartStatus = disk["smart"] is JsonObject smartObj ? HwPowerShell.JsonString(smartObj["status"]) : null;
                if (string.Equals(smartStatus, "FAILED", StringComparison.OrdinalIgnoreCase)) { smartFailed++; }
                var status = disk["health"] is JsonObject healthObj ? HwPowerShell.JsonString(healthObj["status"]) : null;
                var rank = (status ?? "").ToLowerInvariant() switch
                {
                    "bad" => 3,
                    "caution" => 2,
                    "warning" => 1,
                    _ => 0,
                };
                if (rank > diskStatusRank)
                {
                    diskStatusRank = rank;
                    diskStatusWorst = status ?? "";
                }
            }
        }

        var fansTotal = 0;
        var fansRunning = 0;
        var liquidPresent = false;
        var fansImplausible = 0;
        var coolingObj = document["cooling"] as JsonObject;
        if (coolingObj is not null && coolingObj.ContainsKey("fans"))
        {
            if (coolingObj["fan_map"] is JsonObject fanMap) { fansTotal = fanMap.Count; }
            if (coolingObj["fans"] is JsonArray fans)
            {
                foreach (var fan in fans)
                {
                    if (fan is JsonObject fanObj && HwPowerShell.Truthy(fanObj["running"])) { fansRunning++; }
                }
            }
            liquidPresent = HwPowerShell.Truthy(coolingObj["liquid_cooling_present"]);
            if (coolingObj.ContainsKey("fans_implausible") && coolingObj["fans_implausible"] is JsonArray implausible)
            {
                fansImplausible = implausible.Count;
            }
        }

        if (cpuLoad is not null && cpuLoad.Value >= 95)
        {
            AddIssue(issues, "cpu_load_high", "warning", $"CPU load is {cpuLoad.Value}%.");
        }
        if (ramUsed is not null && ramUsed.Value >= 90)
        {
            AddIssue(issues, "ram_used_high", "warning", $"RAM usage is {ramUsed.Value}%.");
        }
        if (gpuTemp is not null && gpuTemp.Value >= 85)
        {
            AddIssue(issues, "gpu_temp_high", "warning", $"GPU temperature is {gpuTemp.Value} C.");
        }
        var gpuBasicCount = gpus is not null
            ? HwPowerShell.ToInt(HwPowerShell.JsonDouble(gpus["basic_driver_count"]))
            : null;
        if (gpuBasicCount is not null && gpuBasicCount.Value > 0)
        {
            AddIssue(issues, "gpu_basic_driver", "warning",
                $"{gpuBasicCount.Value} GPU(s) run on the Microsoft Basic Display Adapter; the vendor graphics driver is not installed.");
        }
        if (diskTempMax is not null && diskTempMax.Value >= 65)
        {
            AddIssue(issues, "disk_temp_critical", "critical", $"Disk temperature is {diskTempMax.Value} C.");
        }
        else if (diskTempMax is not null && diskTempMax.Value >= 55)
        {
            AddIssue(issues, "disk_temp_high", "warning", $"Disk temperature is {diskTempMax.Value} C.");
        }
        if (diskStatusRank >= 2)
        {
            AddIssue(issues, "disk_health_critical", "critical", $"Minimum disk health is {diskHealthMin}% ({diskStatusWorst}).");
        }
        else if (diskStatusRank == 1)
        {
            AddIssue(issues, "disk_health_warning", "warning", $"Minimum disk health is {diskHealthMin}% ({diskStatusWorst}).");
        }
        if (smartFailed > 0)
        {
            AddIssue(issues, "smart_failed", "critical", $"{smartFailed} disk(s) report SMART failure.");
        }
        var cmos = HwPowerShell.JsonDouble((document["voltages"] as JsonObject)?["cmos_battery_v"]);
        if (cmos is not null && cmos.Value < 2.8)
        {
            AddIssue(issues, "cmos_battery_low", "warning", $"CMOS battery voltage is {cmos.Value} V.");
        }
        if (coolingObj is not null &&
            coolingObj.ContainsKey("liquid_cooling_present") &&
            HwPowerShell.Truthy(coolingObj["liquid_cooling_present"]) &&
            string.Equals(HwPowerShell.JsonString(coolingObj["liquid_cooling_status"]), "stopped", StringComparison.OrdinalIgnoreCase))
        {
            AddIssue(issues, "pump_stopped", "critical", "Liquid cooling pump is not running.");
        }
        if (errors.Count > 0)
        {
            AddIssue(issues, "collection_errors", "info", $"{errors.Count} collection stage(s) reported errors.");
        }

        var critical = CountSeverity(issues, "critical");
        var warning = CountSeverity(issues, "warning");
        var healthStatus = critical > 0 ? "critical" : warning > 0 ? "warning" : "ok";

        document["summary"] = new JsonObject
        {
            ["health_status"] = healthStatus,
            ["issues_total"] = issues.Count,
            ["issues_critical"] = critical,
            ["issues_warning"] = warning,
            ["cpu_load_pct"] = HwPowerShell.N(cpuLoad),
            ["cpu_temperature_c"] = document["temperatures"] is JsonObject temperaturesObj ? temperaturesObj["cpu_package_c"]?.DeepClone() : null,
            ["gpu_load_pct"] = HwPowerShell.N(gpuLoad),
            ["gpu_temperature_c"] = HwPowerShell.N(gpuTemp),
            ["ram_used_pct"] = HwPowerShell.N(ramUsed),
            ["ram_total_gb"] = memory is not null ? memory["total_gb"]?.DeepClone() : null,
            ["disk_load_pct"] = HwPowerShell.N(diskLoad),
            ["disk_temperature_max_c"] = HwPowerShell.N(diskTempMax),
            ["disk_health_min_pct"] = HwPowerShell.N(diskHealthMin),
            ["disk_status_worst"] = diskStatusWorst,
            ["smart_failed"] = smartFailed,
            ["fans_total"] = fansTotal,
            ["fans_running"] = fansRunning,
            ["fans_implausible"] = fansImplausible,
            ["liquid_cooling_present"] = liquidPresent,
            ["cmos_battery_v"] = HwPowerShell.N(cmos),
            ["uptime_seconds"] = document["uptime_seconds"]?.DeepClone(),
        };

        document["issues"] = issues;
        var collectorObj = (JsonObject)document["collector"]!;
        collectorObj["errors"] = errors;
        var duration = (int)Math.Round((DateTime.UtcNow - started).TotalMilliseconds, MidpointRounding.ToEven);
        collectorObj["duration_ms"] = duration;
        return document;
    }

    private static int? GetUptimeSeconds()
    {
        try
        {
            var os = Wmi.Query(@"root\cimv2", "SELECT LastBootUpTime FROM Win32_OperatingSystem").FirstOrDefault();
            if (os is null) { return null; }
            var bootRaw = os.Text("LastBootUpTime");
            if (string.IsNullOrEmpty(bootRaw)) { return null; }
            var boot = ManagementDateTimeConverter.ToDateTime(bootRaw);
            return (int)Math.Max(0, (DateTime.Now - boot).TotalSeconds);
        }
        catch
        {
            return null;
        }
    }

    private static void AddError(JsonArray errors, string stage, string message)
        => errors.Add(new JsonObject { ["stage"] = stage, ["message"] = message });

    private static void AddIssue(JsonArray issues, string code, string severity, string message)
        => issues.Add(new JsonObject { ["code"] = code, ["severity"] = severity, ["message"] = message });

    private static int CountSeverity(JsonArray issues, string severity)
    {
        var count = 0;
        foreach (var issue in issues)
        {
            if (issue is JsonObject obj &&
                string.Equals(HwPowerShell.JsonString(obj["severity"]), severity, StringComparison.OrdinalIgnoreCase))
            {
                count++;
            }
        }
        return count;
    }
}
