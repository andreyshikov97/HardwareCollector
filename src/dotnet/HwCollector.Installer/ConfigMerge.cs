using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace HwCollector.Installer;

/// <summary>
/// Configuration handling ported from deploy\install.ps1 (1.0.3):
///   Merge-HwConfiguration - packaged defaults win for new keys, existing user
///                           values are preserved, nested objects are merged;
///   alignment             - absolute LHM/SmartCtl paths, default output paths
///                           and the installed State/Inventory schedule.
/// The packaged defaults are embedded from config\hwcollector.json at build
/// time so the helper has a single source of truth for defaults.
/// </summary>
public static class ConfigMerge
{
    private const string DefaultResourceName = "HwCollector.Installer.default-hwcollector.json";

    private static readonly JsonSerializerOptions WriteOptions = new()
    {
        WriteIndented = true,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static JsonObject LoadDefaults()
    {
        using var stream = typeof(ConfigMerge).Assembly.GetManifestResourceStream(DefaultResourceName);
        if (stream is null)
        {
            throw new SetupException("Embedded default configuration not found: " + DefaultResourceName);
        }
        using var reader = new StreamReader(stream, Encoding.UTF8);
        var parsed = JsonNode.Parse(reader.ReadToEnd()) as JsonObject;
        return parsed ?? throw new SetupException("Embedded default configuration is not a JSON object.");
    }

    public static JsonObject LoadDefaultsFromFile(string path, SetupLog log)
    {
        if (!File.Exists(path)) { return LoadDefaults(); }
        try
        {
            var parsed = JsonNode.Parse(File.ReadAllText(path, Encoding.UTF8)) as JsonObject;
            if (parsed is not null) { return parsed; }
            log.Warn("Configuration defaults are not a JSON object, embedded defaults are used: " + path);
        }
        catch (Exception ex)
        {
            log.Warn("Configuration defaults could not be read, embedded defaults are used: " + path + " (" + ex.Message + ")");
        }
        return LoadDefaults();
    }

    public static JsonObject? LoadExisting(string path, SetupLog log)
    {
        if (!File.Exists(path)) { return null; }
        try
        {
            var parsed = JsonNode.Parse(File.ReadAllText(path, Encoding.UTF8)) as JsonObject;
            if (parsed is null) { throw new JsonException("Root JSON value is not an object."); }
            return parsed;
        }
        catch (Exception ex)
        {
            log.Warn("Existing configuration is not valid JSON and will be replaced: " + path + " (" + ex.Message + ")");
            return null;
        }
    }

    public static JsonObject Merge(JsonObject defaults, JsonObject? existing)
    {
        if (existing is null) { return defaults; }
        foreach (var pair in existing)
        {
            var key = FindKey(defaults, pair.Key) ?? pair.Key;
            if (defaults[key] is JsonObject currentObject && pair.Value is JsonObject incomingObject)
            {
                foreach (var child in incomingObject)
                {
                    currentObject[child.Key] = child.Value?.DeepClone();
                }
            }
            else
            {
                defaults[key] = pair.Value?.DeepClone();
            }
        }
        return defaults;
    }

    public static void Align(JsonObject config, SetupOptions options)
    {
        Set(config, "LhmLibraryPath", Path.Combine(options.TargetRoot, "lib", "LibreHardwareMonitorLib.dll"));
        if (File.Exists(options.SmartCtlPath))
        {
            // Absolute path: the service can start from any working directory.
            Set(config, "SmartCtlPath", options.SmartCtlPath);
        }
        if (string.IsNullOrWhiteSpace(GetString(config, "StateOutputPath")))
        {
            Set(config, "StateOutputPath", @"out\hw_state.json");
        }
        if (string.IsNullOrWhiteSpace(GetString(config, "InventoryOutputPath")))
        {
            Set(config, "InventoryOutputPath", @"out\hw_inventory.json");
        }
        var service = GetObject(config, "Service");
        if (service is null)
        {
            service = new JsonObject();
            Set(config, "Service", service);
        }
        Set(service, "StateIntervalMinutes", options.StateIntervalMinutes);
        Set(service, "InventoryIntervalHours", options.InventoryIntervalHours);
        Set(service, "StartupDelaySeconds", options.StartupDelaySeconds);
    }

    public static void Write(string path, JsonObject config)
    {
        var directory = Path.GetDirectoryName(path);
        if (!string.IsNullOrWhiteSpace(directory)) { Directory.CreateDirectory(directory!); }
        var json = config.ToJsonString(WriteOptions);
        var temp = path + ".tmp";
        File.WriteAllText(temp, json, new UTF8Encoding(false));
        File.Move(temp, path, overwrite: true);
    }

    private static string? FindKey(JsonObject obj, string key)
    {
        if (obj.ContainsKey(key)) { return key; }
        foreach (var pair in obj)
        {
            if (string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase)) { return pair.Key; }
        }
        return null;
    }

    private static void Set(JsonObject obj, string key, JsonNode? value)
    {
        var existingKey = FindKey(obj, key);
        if (existingKey is not null && !string.Equals(existingKey, key, StringComparison.Ordinal))
        {
            obj.Remove(existingKey);
        }
        obj[key] = value;
    }

    private static string? GetString(JsonObject obj, string key)
    {
        var actual = FindKey(obj, key);
        if (actual is null) { return null; }
        var node = obj[actual];
        if (node is null) { return null; }
        if (node is JsonValue value && value.TryGetValue<string>(out var text)) { return text; }
        return node.ToString();
    }

    private static JsonObject? GetObject(JsonObject obj, string key)
    {
        var actual = FindKey(obj, key);
        if (actual is null) { return null; }
        return obj[actual] as JsonObject;
    }
}
