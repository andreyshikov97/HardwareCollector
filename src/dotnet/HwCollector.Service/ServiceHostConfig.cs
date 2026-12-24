using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;

namespace HwCollector.Service;

/// <summary>
/// Settings read from config\hwcollector.json by the Windows service host.
/// Mirrors LoadConfiguration from src\service\HwCollectorService.cs (1.0.3):
/// the service reads its own schedule keys plus StateOutputPath,
/// InventoryOutputPath, CollectorExePath and Service.LogPath. Unknown or
/// unreadable configuration never stops the service - defaults are used.
/// </summary>
public sealed class ServiceHostConfig
{
    public const string DefaultCollectorExe = "hwcollector.exe";
    public const string DefaultStateRelativePath = @"out\hw_state.json";
    public const string DefaultInventoryRelativePath = @"out\hw_inventory.json";
    public const string DefaultLogRelativePath = @"logs\hwcollector-service.log";

    public string Root { get; private init; } = string.Empty;
    public string ConfigPath { get; private init; } = string.Empty;
    public string StateOutputPath { get; private init; } = string.Empty;
    public string InventoryOutputPath { get; private init; } = string.Empty;
    public string CollectorExe { get; private init; } = string.Empty;
    public string LogPath { get; private init; } = string.Empty;
    public int StateIntervalSec { get; private init; } = 15 * 60;
    public int InventoryIntervalSec { get; private init; } = 12 * 60 * 60;
    public int StartupDelaySec { get; private init; } = 3;
    public string? LoadError { get; private init; }

    public static ServiceHostConfig Load(string? root)
    {
        var resolvedRoot = string.IsNullOrWhiteSpace(root)
            ? AppContext.BaseDirectory
            : root!;
        resolvedRoot = resolvedRoot.TrimEnd('\\', '/');
        if (resolvedRoot.Length == 0) { resolvedRoot = AppContext.BaseDirectory; }
        var configPath = Path.Combine(resolvedRoot, @"config\hwcollector.json");

        // Safe defaults: 15 minutes state, 12 hours inventory, 3 seconds delay.
        var stateSec = 15 * 60;
        var inventorySec = 12 * 60 * 60;
        var startupDelaySec = 3;
        string? stateSetting = null;
        string? inventorySetting = null;
        string? collectorSetting = null;
        string? logSetting = null;
        string? loadError = null;

        try
        {
            if (File.Exists(configPath))
            {
                var text = File.ReadAllText(configPath, Encoding.UTF8);
                if (JsonNode.Parse(text) is JsonObject rootNode)
                {
                    stateSetting = GetString(rootNode, "StateOutputPath");
                    inventorySetting = GetString(rootNode, "InventoryOutputPath");
                    collectorSetting = GetString(rootNode, "CollectorExePath");
                    if (GetObject(rootNode, "Service") is { } service)
                    {
                        var minutes = GetInt(service, "StateIntervalMinutes", 15);
                        if (minutes < 1) { minutes = 1; }
                        stateSec = minutes * 60;
                        var secondsOverride = GetInt(service, "StateIntervalSeconds", 0);
                        if (secondsOverride > 0) { stateSec = secondsOverride; }

                        var hours = GetInt(service, "InventoryIntervalHours", 12);
                        if (hours < 1) { hours = 1; }
                        inventorySec = hours * 3600;
                        var inventorySecondsOverride = GetInt(service, "InventoryIntervalSeconds", 0);
                        if (inventorySecondsOverride > 0) { inventorySec = inventorySecondsOverride; }

                        startupDelaySec = GetInt(service, "StartupDelaySeconds", 3);
                        logSetting = GetString(service, "LogPath");
                    }
                }
            }
        }
        catch (Exception ex)
        {
            loadError = "Configuration read failed, using defaults: " + ex.Message;
        }

        if (stateSec < 5) { stateSec = 5; }
        if (inventorySec < 5) { inventorySec = 5; }
        if (startupDelaySec < 0) { startupDelaySec = 0; }
        if (startupDelaySec > 300) { startupDelaySec = 300; }

        return new ServiceHostConfig
        {
            Root = resolvedRoot,
            ConfigPath = configPath,
            StateOutputPath = Resolve(resolvedRoot, stateSetting, DefaultStateRelativePath),
            InventoryOutputPath = Resolve(resolvedRoot, inventorySetting, DefaultInventoryRelativePath),
            CollectorExe = Resolve(resolvedRoot, collectorSetting, DefaultCollectorExe),
            LogPath = Resolve(resolvedRoot, logSetting, DefaultLogRelativePath),
            StateIntervalSec = stateSec,
            InventoryIntervalSec = inventorySec,
            StartupDelaySec = startupDelaySec,
            LoadError = loadError,
        };
    }

    private static string Resolve(string root, string? value, string fallback)
    {
        if (string.IsNullOrWhiteSpace(value)) { value = fallback; }
        var expanded = Environment.ExpandEnvironmentVariables(value!);
        if (Path.IsPathRooted(expanded)) { return Path.GetFullPath(expanded); }
        return Path.GetFullPath(Path.Combine(root, expanded));
    }

    private static bool TryGet(JsonObject obj, string key, out JsonNode? value)
    {
        if (obj.TryGetPropertyValue(key, out value)) { return true; }
        foreach (var pair in obj)
        {
            if (string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase))
            {
                value = pair.Value;
                return true;
            }
        }
        value = null;
        return false;
    }

    private static string? GetString(JsonObject obj, string key)
    {
        if (!TryGet(obj, key, out var node) || node is null) { return null; }
        if (node is JsonValue value && value.TryGetValue<string>(out var text)) { return text; }
        return node.ToString();
    }

    private static JsonObject? GetObject(JsonObject obj, string key)
    {
        if (!TryGet(obj, key, out var node)) { return null; }
        return node as JsonObject;
    }

    private static int GetInt(JsonObject obj, string key, int fallback)
    {
        if (!TryGet(obj, key, out var node) || node is null) { return fallback; }
        if (node is JsonValue value)
        {
            if (value.TryGetValue<int>(out var number)) { return number; }
            if (value.TryGetValue<long>(out var longNumber)) { return (int)longNumber; }
            if (value.TryGetValue<double>(out var real)) { return (int)Math.Round(real); }
            if (value.TryGetValue<string>(out var text) &&
                int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed))
            {
                return parsed;
            }
        }
        return fallback;
    }
}
