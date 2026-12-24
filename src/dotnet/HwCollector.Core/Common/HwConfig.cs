using System.Text.Json;
using System.Text.Json.Nodes;

namespace HwCollector.Core.Common;

public sealed class HwServiceConfig
{
    public int StateIntervalMinutes { get; set; } = 15;
    public int InventoryIntervalHours { get; set; } = 12;
    public int StartupDelaySeconds { get; set; } = 3;
}

public sealed class HwZabbixConfig
{
    public string Server { get; set; } = "127.0.0.1";
    public string Host { get; set; } = "";
    public string Key { get; set; } = "hwmetrics.json";
    public string SenderPath { get; set; } = @"C:\Program Files\Zabbix Agent 2\zabbix_sender.exe";
}

public sealed class HwConfig
{
    public string OutputPath { get; set; } = @"out\hw_metrics.json";
    public string StateOutputPath { get; set; } = @"out\hw_state.json";
    public string InventoryOutputPath { get; set; } = @"out\hw_inventory.json";
    public string SmartDetailsPath { get; set; } = @"out\smart";
    public string LogPath { get; set; } = @"logs\hwcollect.log";
    public string LogLevel { get; set; } = "INFO";
    public string? LhmLibraryPath { get; set; } = @"tools\LibreHardwareMonitor\LibreHardwareMonitorLib.dll";
    public string? SmartCtlPath { get; set; } = @"tools\smartctl\smartctl.exe";
    public bool SmartCtlOnlyIfNeeded { get; set; } = true;
    public string? NvidiaSmiPath { get; set; } = "nvidia-smi.exe";
    public bool EnableLhm { get; set; } = true;
    public bool EnableSmartCtl { get; set; } = true;
    public bool EnableNativeSmart { get; set; } = true;
    public bool EnableNvidiaSmi { get; set; } = true;
    public bool CollectVolumes { get; set; } = true;
    public bool IncludeSmartAttributes { get; set; } = true;
    public int MaxFanRpm { get; set; } = 6000;
    public int SmartCtlTimeoutSec { get; set; } = 30;
    public int CollectorMaxAgeSec { get; set; } = 300;
    public bool CollectOnCacheMiss { get; set; }
    public HwServiceConfig Service { get; set; } = new();
    public HwZabbixConfig Zabbix { get; set; } = new();

    public static HwConfig Load(string? path, string scriptRoot)
    {
        var defaults = new JsonObject
        {
            ["OutputPath"] = @"out\hw_metrics.json",
            ["StateOutputPath"] = @"out\hw_state.json",
            ["InventoryOutputPath"] = @"out\hw_inventory.json",
            ["SmartDetailsPath"] = @"out\smart",
            ["LogPath"] = @"logs\hwcollect.log",
            ["LogLevel"] = "INFO",
            ["LhmLibraryPath"] = @"tools\LibreHardwareMonitor\LibreHardwareMonitorLib.dll",
            ["SmartCtlPath"] = @"tools\smartctl\smartctl.exe",
            ["SmartCtlOnlyIfNeeded"] = true,
            ["NvidiaSmiPath"] = "nvidia-smi.exe",
            ["EnableLhm"] = true,
            ["EnableSmartCtl"] = true,
            ["EnableNativeSmart"] = true,
            ["EnableNvidiaSmi"] = true,
            ["CollectVolumes"] = true,
            ["IncludeSmartAttributes"] = true,
            ["MaxFanRpm"] = 6000,
            ["SmartCtlTimeoutSec"] = 30,
            ["CollectorMaxAgeSec"] = 300,
            ["CollectOnCacheMiss"] = false,
            ["Service"] = new JsonObject
            {
                ["StateIntervalMinutes"] = 15,
                ["InventoryIntervalHours"] = 12,
                ["StartupDelaySeconds"] = 3,
            },
            ["Zabbix"] = new JsonObject
            {
                ["Server"] = "127.0.0.1",
                ["Host"] = "",
                ["Key"] = "hwmetrics.json",
                ["SenderPath"] = @"C:\Program Files\Zabbix Agent 2\zabbix_sender.exe",
            },
        };

        if (!string.IsNullOrWhiteSpace(path) && File.Exists(path))
        {
            try
            {
                var raw = JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
                if (raw is not null)
                {
                    Merge(defaults, raw);
                }
            }
            catch
            {
                // Matches 1.0.3 behavior: invalid config falls back to defaults.
            }
        }

        var config = new HwConfig();
        config.OutputPath = GetString(defaults, "OutputPath", config.OutputPath)!;
        config.StateOutputPath = GetString(defaults, "StateOutputPath", config.StateOutputPath)!;
        config.InventoryOutputPath = GetString(defaults, "InventoryOutputPath", config.InventoryOutputPath)!;
        config.SmartDetailsPath = GetString(defaults, "SmartDetailsPath", config.SmartDetailsPath)!;
        config.LogPath = GetString(defaults, "LogPath", config.LogPath)!;
        config.LogLevel = GetString(defaults, "LogLevel", config.LogLevel)!;
        config.LhmLibraryPath = GetString(defaults, "LhmLibraryPath", config.LhmLibraryPath);
        config.SmartCtlPath = GetString(defaults, "SmartCtlPath", config.SmartCtlPath);
        config.SmartCtlOnlyIfNeeded = GetBool(defaults, "SmartCtlOnlyIfNeeded", config.SmartCtlOnlyIfNeeded);
        config.NvidiaSmiPath = GetString(defaults, "NvidiaSmiPath", config.NvidiaSmiPath);
        config.EnableLhm = GetBool(defaults, "EnableLhm", config.EnableLhm);
        config.EnableSmartCtl = GetBool(defaults, "EnableSmartCtl", config.EnableSmartCtl);
        config.EnableNativeSmart = GetBool(defaults, "EnableNativeSmart", config.EnableNativeSmart);
        config.EnableNvidiaSmi = GetBool(defaults, "EnableNvidiaSmi", config.EnableNvidiaSmi);
        config.CollectVolumes = GetBool(defaults, "CollectVolumes", config.CollectVolumes);
        config.IncludeSmartAttributes = GetBool(defaults, "IncludeSmartAttributes", config.IncludeSmartAttributes);
        config.MaxFanRpm = GetInt(defaults, "MaxFanRpm", config.MaxFanRpm);
        config.SmartCtlTimeoutSec = GetInt(defaults, "SmartCtlTimeoutSec", config.SmartCtlTimeoutSec);
        config.CollectorMaxAgeSec = GetInt(defaults, "CollectorMaxAgeSec", config.CollectorMaxAgeSec);
        config.CollectOnCacheMiss = GetBool(defaults, "CollectOnCacheMiss", config.CollectOnCacheMiss);

        if (defaults["Service"] is JsonObject service)
        {
            config.Service.StateIntervalMinutes = GetInt(service, "StateIntervalMinutes", config.Service.StateIntervalMinutes);
            config.Service.InventoryIntervalHours = GetInt(service, "InventoryIntervalHours", config.Service.InventoryIntervalHours);
            config.Service.StartupDelaySeconds = GetInt(service, "StartupDelaySeconds", config.Service.StartupDelaySeconds);
        }
        if (defaults["Zabbix"] is JsonObject zabbix)
        {
            config.Zabbix.Server = GetString(zabbix, "Server", config.Zabbix.Server)!;
            config.Zabbix.Host = GetString(zabbix, "Host", config.Zabbix.Host)!;
            config.Zabbix.Key = GetString(zabbix, "Key", config.Zabbix.Key)!;
            config.Zabbix.SenderPath = GetString(zabbix, "SenderPath", config.Zabbix.SenderPath)!;
        }

        var baseDirectory = string.IsNullOrWhiteSpace(scriptRoot) ? Directory.GetCurrentDirectory() : scriptRoot;
        config.OutputPath = HwPowerShell.ResolvePath(config.OutputPath, baseDirectory)!;
        config.StateOutputPath = HwPowerShell.ResolvePath(config.StateOutputPath, baseDirectory)!;
        config.InventoryOutputPath = HwPowerShell.ResolvePath(config.InventoryOutputPath, baseDirectory)!;
        config.SmartDetailsPath = HwPowerShell.ResolvePath(config.SmartDetailsPath, baseDirectory)!;
        config.LogPath = HwPowerShell.ResolvePath(config.LogPath, baseDirectory)!;
        config.LhmLibraryPath = HwPowerShell.ResolvePath(config.LhmLibraryPath, baseDirectory);
        if (!string.IsNullOrWhiteSpace(config.SmartCtlPath) && !Path.IsPathRooted(config.SmartCtlPath))
        {
            var candidate = HwPowerShell.ResolvePath(config.SmartCtlPath, baseDirectory);
            if (candidate is not null && File.Exists(candidate)) { config.SmartCtlPath = candidate; }
        }
        if (!string.IsNullOrWhiteSpace(config.NvidiaSmiPath) && !Path.IsPathRooted(config.NvidiaSmiPath))
        {
            var candidate = HwPowerShell.ResolvePath(config.NvidiaSmiPath, baseDirectory);
            if (candidate is not null && File.Exists(candidate)) { config.NvidiaSmiPath = candidate; }
        }
        return config;
    }

    private static void Merge(JsonObject target, JsonObject overrides)
    {
        foreach (var pair in overrides)
        {
            var existing = target.TryGetPropertyValue(pair.Key, out var value) ? value : null;
            var key = pair.Key;
            if (!ContainsKey(target, key))
            {
                target[key] = pair.Value?.DeepClone();
            }
            else if (existing is JsonObject existingObject && pair.Value is JsonObject overrideObject)
            {
                Merge(existingObject, overrideObject);
            }
            else
            {
                target[key] = pair.Value?.DeepClone();
            }
        }
    }

    private static bool ContainsKey(JsonObject obj, string key)
    {
        if (obj.ContainsKey(key)) { return true; }
        foreach (var pair in obj)
        {
            if (string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase)) { return true; }
        }
        return false;
    }

    private static JsonNode? Find(JsonObject obj, string key)
    {
        if (obj.TryGetPropertyValue(key, out var value)) { return value; }
        foreach (var pair in obj)
        {
            if (string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase)) { return pair.Value; }
        }
        return null;
    }

    private static string? GetString(JsonObject obj, string key, string? fallback)
    {
        var node = Find(obj, key);
        if (node is null) { return fallback; }
        if (node is JsonValue value && value.TryGetValue<string>(out var text)) { return text; }
        return node.ToString();
    }

    private static bool GetBool(JsonObject obj, string key, bool fallback)
    {
        var node = Find(obj, key);
        if (node is JsonValue value)
        {
            if (value.TryGetValue<bool>(out var flag)) { return flag; }
            if (value.TryGetValue<string>(out var text) && bool.TryParse(text, out var parsed)) { return parsed; }
        }
        return fallback;
    }

    private static int GetInt(JsonObject obj, string key, int fallback)
    {
        var node = Find(obj, key);
        if (node is JsonValue value)
        {
            if (value.TryGetValue<int>(out var number)) { return number; }
            if (value.TryGetValue<long>(out var l)) { return (int)l; }
            if (value.TryGetValue<double>(out var d)) { return (int)Math.Round(d); }
            if (value.TryGetValue<string>(out var text) && int.TryParse(text, out var parsed)) { return parsed; }
        }
        return fallback;
    }
}
