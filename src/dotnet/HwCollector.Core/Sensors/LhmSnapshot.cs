using System.Diagnostics;
using System.Reflection;
using System.Runtime.Loader;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using LibreHardwareMonitor.Hardware;

namespace HwCollector.Core.Sensors;

public sealed class LhmSensorRecord
{
    public string HardwareType { get; init; } = "";
    public string HardwareName { get; init; } = "";
    public int HardwareIndex { get; init; }
    public string SensorType { get; init; } = "";
    public string Name { get; init; } = "";
    public double Value { get; set; }
    public string Identifier { get; init; } = "";

    public JsonObject ToJson() => new()
    {
        ["hardware_type"] = HardwareType,
        ["hardware_name"] = HardwareName,
        ["hardware_index"] = HardwareIndex,
        ["sensor_type"] = SensorType,
        ["name"] = Name,
        ["value"] = Value,
        ["identifier"] = Identifier,
    };
}

public sealed class LhmHardwareRecord
{
    public string Type { get; init; } = "";
    public string Name { get; init; } = "";
    public int Index { get; init; }
    public string? Parent { get; init; }

    public JsonObject ToJson() => new()
    {
        ["type"] = Type,
        ["name"] = Name,
        ["index"] = Index,
        ["parent"] = HwPowerShell.S(Parent),
    };
}

public sealed class LhmSnapshot
{
    public bool Available { get; set; }
    public string? Version { get; set; }
    public string? Error { get; set; }
    public int HardwareCount { get; set; }
    public int SensorCount { get; set; }
    public List<LhmHardwareRecord> Hardware { get; set; } = [];
    public List<LhmSensorRecord> Sensors { get; set; } = [];

    public JsonObject ToJson()
    {
        var hardware = new JsonArray();
        foreach (var item in Hardware) { hardware.Add(item.ToJson()); }
        var sensors = new JsonArray();
        foreach (var item in Sensors) { sensors.Add(item.ToJson()); }
        return new JsonObject
        {
            ["available"] = Available,
            ["version"] = HwPowerShell.S(Version),
            ["error"] = HwPowerShell.S(Error),
            ["hardware_count"] = HardwareCount,
            ["sensor_count"] = SensorCount,
            ["hardware"] = hardware,
            ["sensors"] = sensors,
        };
    }

    public static LhmSnapshot CreateDisabled(string? error = "Disabled by configuration.")
    {
        return new LhmSnapshot { Error = error };
    }
}

public static class LhmProvider
{
    private static readonly object LoadLock = new();
    private static string? _loadedDirectory;

    private static void EnsureResolvers(string libraryPath)
    {
        var directory = Path.GetDirectoryName(Path.GetFullPath(libraryPath));
        if (string.IsNullOrWhiteSpace(directory)) { return; }
        lock (LoadLock)
        {
            if (string.Equals(_loadedDirectory, directory, StringComparison.OrdinalIgnoreCase)) { return; }
            _loadedDirectory = directory;
            AssemblyLoadContext.Default.Resolving -= OnResolving;
            AssemblyLoadContext.Default.Resolving += OnResolving;
        }
    }

    private static Assembly? OnResolving(AssemblyLoadContext context, AssemblyName name)
    {
        var directory = _loadedDirectory;
        if (string.IsNullOrWhiteSpace(directory)) { return null; }
        var candidate = Path.Combine(directory, name.Name + ".dll");
        if (File.Exists(candidate))
        {
            return context.LoadFromAssemblyPath(candidate);
        }
        return null;
    }

    public static LhmSnapshot GetSnapshot(string? libraryPath, bool enabled, string? assemblyDirectory = null)
    {
        var result = new LhmSnapshot();
        if (!enabled)
        {
            result.Error = "Disabled by configuration.";
            return result;
        }
        if (string.IsNullOrWhiteSpace(libraryPath) || !File.Exists(libraryPath))
        {
            result.Error = $"LibreHardwareMonitorLib.dll not found: {libraryPath}";
            return result;
        }

        try
        {
            EnsureResolvers(libraryPath);
            try
            {
                result.Version = FileVersionInfo.GetVersionInfo(libraryPath).FileVersion;
            }
            catch
            {
                result.Version = null;
            }

            var computer = new Computer
            {
                IsCpuEnabled = true,
                IsGpuEnabled = true,
                IsMotherboardEnabled = true,
                IsControllerEnabled = true,
                IsMemoryEnabled = true,
                IsStorageEnabled = true,
            };
            computer.Open();
            try
            {
                Thread.Sleep(600);
                var hardwareIndex = 0;
                var sensors = new List<LhmSensorRecord>();
                var hardwareList = new List<LhmHardwareRecord>();

                foreach (var hardware in computer.Hardware)
                {
                    hardwareIndex++;
                    try { hardware.Update(); } catch { }
                    var record = GetHardwareRecord(hardware, hardwareIndex, null);
                    hardwareList.Add(record.Hardware);
                    sensors.AddRange(record.Sensors);
                    foreach (var subHardware in hardware.SubHardware)
                    {
                        try { subHardware.Update(); } catch { }
                        var subRecord = GetHardwareRecord(subHardware, hardwareIndex, hardware.Name);
                        hardwareList.Add(subRecord.Hardware);
                        sensors.AddRange(subRecord.Sensors);
                    }
                }

                Thread.Sleep(400);
                var sensorMap = new Dictionary<string, List<LhmSensorRecord>>(StringComparer.OrdinalIgnoreCase);
                foreach (var sensor in sensors)
                {
                    var key = GetSensorKey(sensor.HardwareType, sensor.HardwareName, sensor.Identifier);
                    if (!sensorMap.TryGetValue(key, out var list))
                    {
                        list = new List<LhmSensorRecord>();
                        sensorMap[key] = list;
                    }
                    list.Add(sensor);
                }
                foreach (var hardware in computer.Hardware)
                {
                    try { hardware.Update(); } catch { }
                    UpdateSensorValues(hardware, sensorMap);
                    foreach (var subHardware in hardware.SubHardware)
                    {
                        try { subHardware.Update(); } catch { }
                        UpdateSensorValues(subHardware, sensorMap);
                    }
                }

                result.Available = true;
                result.HardwareCount = hardwareList.Count;
                result.SensorCount = sensors.Count;
                result.Hardware = hardwareList;
                result.Sensors = sensors;
            }
            finally
            {
                try { computer.Close(); } catch { }
            }
        }
        catch (Exception ex)
        {
            result.Error = ex.Message;
        }
        return result;
    }

    private sealed record HardwareRecord(LhmHardwareRecord Hardware, List<LhmSensorRecord> Sensors);

    private static HardwareRecord GetHardwareRecord(IHardware hardware, int index, string? parent)
    {
        var hardwareType = hardware.HardwareType.ToString();
        var hardwareName = hardware.Name;
        var hardwareRecord = new LhmHardwareRecord
        {
            Type = hardwareType,
            Name = hardwareName,
            Index = index,
            Parent = parent,
        };
        var sensors = new List<LhmSensorRecord>();
        foreach (var sensor in hardware.Sensors)
        {
            if (sensor.Value is null) { continue; }
            sensors.Add(new LhmSensorRecord
            {
                HardwareType = hardwareType,
                HardwareName = hardwareName,
                HardwareIndex = index,
                SensorType = sensor.SensorType.ToString(),
                Name = sensor.Name,
                Value = (double)sensor.Value.Value,
                Identifier = sensor.Identifier.ToString(),
            });
        }
        return new HardwareRecord(hardwareRecord, sensors);
    }

    public static string GetSensorKey(string hardwareType, string hardwareName, string identifier)
        => $"{hardwareType}|{hardwareName}|{identifier}";

    private static void UpdateSensorValues(IHardware hardware, Dictionary<string, List<LhmSensorRecord>> sensorMap)
    {
        var hardwareType = hardware.HardwareType.ToString();
        var hardwareName = hardware.Name;
        foreach (var sensor in hardware.Sensors)
        {
            if (sensor.Value is null) { continue; }
            var key = GetSensorKey(hardwareType, hardwareName, sensor.Identifier.ToString());
            if (!sensorMap.TryGetValue(key, out var list)) { continue; }
            foreach (var record in list)
            {
                record.Value = (double)sensor.Value.Value;
            }
        }
    }

    public static double? GetSensorValue(
        LhmSnapshot? snapshot,
        string[]? hardwareTypes,
        string sensorType,
        string? namePattern = null,
        string[]? excludePattern = null,
        bool maximum = false)
    {
        if (snapshot is null || !snapshot.Available) { return null; }
        var values = new List<double>();
        var typeSet = hardwareTypes is { Length: > 0 }
            ? new HashSet<string>(hardwareTypes, StringComparer.OrdinalIgnoreCase)
            : null;
        Regex? includeRegex = string.IsNullOrWhiteSpace(namePattern) ? null : new Regex(namePattern, RegexOptions.IgnoreCase);
        var excludeRegexes = (excludePattern ?? []).Select(p => new Regex(p, RegexOptions.IgnoreCase)).ToList();
        foreach (var sensor in snapshot.Sensors)
        {
            if (!string.Equals(sensor.SensorType, sensorType, StringComparison.OrdinalIgnoreCase)) { continue; }
            if (typeSet is not null && !typeSet.Contains(sensor.HardwareType)) { continue; }
            if (includeRegex is not null && !includeRegex.IsMatch(sensor.Name)) { continue; }
            if (excludeRegexes.Any(r => r.IsMatch(sensor.Name))) { continue; }
            values.Add(sensor.Value);
        }
        if (values.Count == 0) { return null; }
        return maximum ? values.Max() : values[0];
    }

    public static bool IsPlausibleTemperature(object? value)
    {
        var number = HwPowerShell.ToDouble(value);
        return number is not null && number >= -10 && number <= 150;
    }

    public static bool IsPlausibleVoltage(object? value, double minimum = 0.1, double maximum = 24.0)
    {
        var number = HwPowerShell.ToDouble(value);
        return number is not null && number >= minimum && number <= maximum;
    }
}
