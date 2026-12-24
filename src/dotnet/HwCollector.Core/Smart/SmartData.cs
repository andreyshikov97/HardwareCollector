using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using HwCollector.Core.Providers;
using HwCollector.Core.Sensors;

namespace HwCollector.Core.Smart;

public sealed class SmartAttribute
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
    public int? Value { get; init; }
    public int? Worst { get; init; }
    public int? Threshold { get; init; }
    public ulong? Raw { get; init; }
    public string? RawHex { get; init; }
    public int? Flags { get; init; }
}

public sealed class SmartData
{
    public string Source { get; init; } = "";
    public string Status { get; set; } = "UNKNOWN";
    public double? TemperatureC { get; set; }
    public double? PowerOnHours { get; set; }
    public double? PowerCycles { get; set; }
    public double? PercentageUsed { get; init; }
    public double? AvailableSpare { get; init; }
    public double? AvailableSpareThreshold { get; init; }
    public double? MediaErrors { get; init; }
    public double? CriticalWarning { get; init; }
    public double? DataWrittenGb { get; init; }
    public double? DataReadGb { get; init; }
    public ulong? ReallocatedSectors { get; init; }
    public ulong? PendingSectors { get; init; }
    public ulong? UncorrectableSectors { get; init; }
    public ulong? CrcErrors { get; init; }
    public ulong? ReportedUncorrect { get; init; }
    public IReadOnlyList<SmartAttribute> Attributes { get; init; } = [];
}

public sealed class SmartHealth
{
    public double? Percent { get; init; }
    public string Status { get; init; } = "unknown";
    public IReadOnlyList<string> Reasons { get; init; } = [];
    public string Source { get; init; } = "none";
}

public sealed class AtaSmartEntry
{
    public string InstanceName { get; init; } = "";
    public bool? PredictFailure { get; init; }
    public int? FailureReason { get; init; }
    public IReadOnlyList<SmartAttribute> Attributes { get; init; } = [];
}

public sealed class SmartCtlDevice
{
    public string Name { get; init; } = "";
    public string InfoName { get; init; } = "";
    public string Type { get; init; } = "";
    public string Protocol { get; init; } = "";
    public string? Model { get; init; }
    public string? Serial { get; init; }
    public string? Firmware { get; init; }
    public ulong? CapacityBytes { get; init; }
    public SmartData? Smart { get; init; }
}

public sealed class SmartCtlData
{
    public bool Available { get; set; }
    public string? Path { get; set; }
    public List<SmartCtlDevice> Devices { get; init; } = [];
    public string? Error { get; set; }
}

public static class SmartTools
{
    private static readonly Dictionary<int, string> AttributeNames = new()
    {
        [1] = "Read_Error_Rate", [2] = "Throughput_Performance", [3] = "Spin_Up_Time",
        [4] = "Start_Stop_Count", [5] = "Reallocated_Sector_Ct", [7] = "Seek_Error_Rate",
        [8] = "Seek_Time_Performance", [9] = "Power_On_Hours", [10] = "Spin_Retry_Count",
        [11] = "Calibration_Retry_Count", [12] = "Power_Cycle_Count", [13] = "Read_Soft_Error_Rate",
        [22] = "Helium_Level", [177] = "Wear_Leveling_Count", [178] = "Used_Rsvd_Blk_Cnt_Chip",
        [179] = "Used_Rsvd_Blk_Cnt_Tot", [180] = "Unused_Rsvd_Blk_Cnt_Tot",
        [181] = "Program_Fail_Cnt_Total", [182] = "Erase_Fail_Count_Total",
        [183] = "Runtime_Bad_Block", [184] = "End-to-End_Error", [187] = "Reported_Uncorrect",
        [188] = "Command_Timeout", [189] = "High_Fly_Writes", [190] = "Airflow_Temperature_Cel",
        [191] = "G-Sense_Error_Rate", [192] = "Power-Off_Retract_Count", [193] = "Load_Cycle_Count",
        [194] = "Temperature_Celsius", [195] = "Hardware_ECC_Recovered",
        [196] = "Reallocated_Event_Count", [197] = "Current_Pending_Sector",
        [198] = "Offline_Uncorrectable", [199] = "UDMA_CRC_Error_Count",
        [200] = "Multi_Zone_Error_Rate", [201] = "Soft_Read_Error_Rate",
        [202] = "Percent_Lifetime_Remain", [203] = "Run_Out_Cancel",
        [204] = "Soft_ECC_Correction", [205] = "Thermal_Asperity_Rate",
        [206] = "Flying_Height", [207] = "Spin_High_Current", [208] = "Spin_Buzz",
        [209] = "Offline_Seek_Performance", [210] = "Vibration_While_Write",
        [211] = "Vibration_While_Read", [212] = "Shock_While_Write", [213] = "Shock_While_Read",
        [220] = "Disk_Shift", [221] = "G-Sense_Error_Rate", [222] = "Loaded_Hours",
        [223] = "Load_Retry_Count", [224] = "Load_Friction", [225] = "Load_Cycle_Count",
        [226] = "Load-in_Time", [227] = "Torq-amp_Count", [228] = "Power-off_Retract_Count",
        [230] = "Head_Amplitude", [231] = "SSD_Life_Left", [232] = "Available_Reservd_Space",
        [233] = "Media_Wearout_Indicator", [234] = "Thermal_Throttle",
        [235] = "Power_Loss_Protection_Failure", [240] = "Head_Flying_Hours",
        [241] = "Total_LBAs_Written", [242] = "Total_LBAs_Read", [243] = "NAND_Writes",
        [244] = "NAND_Reads", [245] = "NAND_Writes_1GiB", [246] = "Total_LBAs_Written",
    };

    public static string AttributeName(int id, string? fallback = null)
    {
        if (AttributeNames.TryGetValue(id, out var name)) { return name; }
        if (!string.IsNullOrEmpty(fallback)) { return fallback!; }
        return $"Vendor_Specific_0x{id:X2}";
    }

    public static List<AtaSmartEntry> GetAtaSmartData()
    {
        List<WmiRow> instances;
        try { instances = Wmi.Query("root\\wmi", "SELECT * FROM MSStorageDriver_ATAPISmartData"); }
        catch { return []; }
        var statuses = Wmi.TryQuery("root\\wmi", "SELECT * FROM MSStorageDriver_FailurePredictStatus");
        var thresholdInstances = Wmi.TryQuery("root\\wmi", "SELECT * FROM MSStorageDriver_FailurePredictThresholds");
        var results = new List<AtaSmartEntry>();
        foreach (var instance in instances)
        {
            try
            {
                var instanceName = instance.Text("InstanceName");
                var vendor = instance["VendorSpecific"] as byte[];
                if (vendor is null || vendor.Length < 14) { continue; }
                var thresholds = new Dictionary<int, int>();
                var thresholdInstance = thresholdInstances.FirstOrDefault(t => string.Equals(t.Text("InstanceName"), instanceName, StringComparison.OrdinalIgnoreCase));
                if (thresholdInstance is not null)
                {
                    var thresholdBytes = thresholdInstance["VendorSpecific"] as byte[] ?? [];
                    for (var offset = 2; offset + 12 <= thresholdBytes.Length && offset < 362; offset += 12)
                    {
                        var id = (int)thresholdBytes[offset];
                        if (id <= 0) { continue; }
                        thresholds[id] = (int)thresholdBytes[offset + 1];
                    }
                }
                var attributes = new List<SmartAttribute>();
                for (var offset = 2; offset + 12 <= vendor.Length && offset < 362; offset += 12)
                {
                    var id = (int)vendor[offset];
                    if (id <= 0) { continue; }
                    var flags = (int)BitConverter.ToUInt16(vendor, offset + 1);
                    var value = (int)vendor[offset + 3];
                    var worst = (int)vendor[offset + 4];
                    var rawBytes = new byte[6];
                    Array.Copy(vendor, offset + 5, rawBytes, 0, 6);
                    ulong raw = 0;
                    for (var i = 0; i < 6; i++) { raw |= (ulong)rawBytes[i] << (8 * i); }
                    int? threshold = thresholds.TryGetValue(id, out var thresholdValue) ? thresholdValue : null;
                    attributes.Add(new SmartAttribute
                    {
                        Id = id,
                        Name = AttributeName(id),
                        Value = value,
                        Worst = worst,
                        Threshold = threshold,
                        Raw = raw,
                        RawHex = Convert.ToHexString(rawBytes),
                        Flags = flags,
                    });
                }
                var status = statuses.FirstOrDefault(s => string.Equals(s.Text("InstanceName"), instanceName, StringComparison.OrdinalIgnoreCase));
                bool? predict = null;
                int? reason = null;
                if (status is not null)
                {
                    predict = status.Bool("PredictFailure") ?? false;
                    reason = status.Int("Reason");
                }
                results.Add(new AtaSmartEntry
                {
                    InstanceName = instanceName,
                    PredictFailure = predict,
                    FailureReason = reason,
                    Attributes = attributes,
                });
            }
            catch { }
        }
        return results;
    }

    public static AtaSmartEntry? FindAtaSmartForDisk(IReadOnlyList<AtaSmartEntry>? ata, WmiRow disk)
    {
        if (ata is null || ata.Count == 0) { return null; }
        var pnp = disk.Text("PNPDeviceID");
        var model = disk.Text("Model");
        foreach (var entry in ata)
        {
            var trimmed = Regex.Replace(entry.InstanceName, "_0$", "");
            if (!string.IsNullOrEmpty(pnp) && (trimmed.Equals(pnp, StringComparison.OrdinalIgnoreCase) || pnp.StartsWith(trimmed, StringComparison.OrdinalIgnoreCase)))
            {
                return entry;
            }
        }
        var modelNormalized = Regex.Replace(model, "[^A-Za-z0-9]", "").ToLowerInvariant();
        foreach (var entry in ata)
        {
            var match = Regex.Match(entry.InstanceName, @"Prod_([^&\\]+)");
            if (!match.Success) { continue; }
            var prod = Regex.Replace(match.Groups[1].Value, "[^A-Za-z0-9]", "").ToLowerInvariant();
            if (prod.Length > 0 && (modelNormalized.Contains(prod, StringComparison.Ordinal) || prod.Contains(modelNormalized, StringComparison.Ordinal)))
            {
                return entry;
            }
        }
        return null;
    }

    public static SmartAttribute? GetAttributeById(IReadOnlyList<SmartAttribute>? attributes, int id)
        => attributes?.FirstOrDefault(a => a.Id == id);

    public static ulong? GetAttributeRaw(IReadOnlyList<SmartAttribute>? attributes, int id)
        => GetAttributeById(attributes, id)?.Raw;

    public static double? GetAtaTemperature(IReadOnlyList<SmartAttribute>? attributes)
    {
        foreach (var id in new[] { 194, 190 })
        {
            var attribute = GetAttributeById(attributes, id);
            if (attribute?.Raw is null) { continue; }
            var raw = attribute.Raw.Value;
            var low = (int)(raw & 0xFF);
            var high = (int)((raw >> 8) & 0xFF);
            if (low >= 1 && low <= 100) { return low; }
            if (high >= 1 && high <= 100) { return high; }
        }
        return null;
    }

    public static SmartHealth HealthFromSmart(SmartData? smart, bool isSsd)
    {
        var reasons = new List<string>();
        var health = 100.0;
        var hasData = false;
        if (smart is null)
        {
            return new SmartHealth { Percent = null, Status = "unknown", Reasons = ["SMART data is not available"], Source = "none" };
        }
        if (smart.Status == "FAILED")
        {
            return new SmartHealth { Percent = 0, Status = "bad", Reasons = ["SMART overall status is FAILED"], Source = smart.Source };
        }
        if (smart.PercentageUsed is not null)
        {
            hasData = true;
            health = 100 - smart.PercentageUsed.Value;
            reasons.Add($"NVMe Percentage Used = {smart.PercentageUsed.Value}%");
            if (smart.AvailableSpare is not null && smart.AvailableSpareThreshold is not null)
            {
                if (smart.AvailableSpare.Value < smart.AvailableSpareThreshold.Value)
                {
                    health = Math.Min(health, 10);
                    reasons.Add($"Available spare {smart.AvailableSpare.Value}% is below threshold {smart.AvailableSpareThreshold.Value}%");
                }
            }
            if (smart.MediaErrors is not null && smart.MediaErrors.Value > 0)
            {
                var penalty = Math.Min(30, 5 + 5 * Math.Log10(smart.MediaErrors.Value + 1));
                health -= penalty;
                reasons.Add($"Media errors = {smart.MediaErrors.Value}");
            }
            if (smart.CriticalWarning is not null && smart.CriticalWarning.Value > 0)
            {
                health = Math.Min(health, 20);
                reasons.Add($"NVMe critical warning = 0x{(int)smart.CriticalWarning.Value:X2}");
            }
        }
        else if (isSsd && smart.Attributes.Count > 0)
        {
            var lifeValues = new List<int>();
            foreach (var id in new[] { 231, 202, 233, 169, 177, 232 })
            {
                var attribute = GetAttributeById(smart.Attributes, id);
                if (attribute?.Value is not null && attribute.Value.Value >= 0 && attribute.Value.Value <= 100)
                {
                    lifeValues.Add(attribute.Value.Value);
                }
            }
            if (lifeValues.Count > 0)
            {
                hasData = true;
                var life = lifeValues.Min();
                health = Math.Min(health, life);
                reasons.Add($"SSD remaining life = {life}%");
            }
        }
        else if (smart.Attributes.Count > 0)
        {
            hasData = true;
        }

        if (smart.Attributes.Count > 0)
        {
            var rules = new (int Id, double Base, double Per, double Cap, string Label)[]
            {
                (5, 5, 0.5, 40, "Reallocated sectors"),
                (197, 10, 2.0, 40, "Current pending sectors"),
                (198, 10, 2.0, 40, "Offline uncorrectable sectors"),
                (187, 5, 1.0, 20, "Reported uncorrect errors"),
                (196, 2, 1.0, 15, "Reallocated event count"),
                (188, 2, 0.5, 10, "Command timeouts"),
                (10, 10, 10.0, 20, "Spin retry count"),
                (184, 5, 1.0, 15, "End-to-end errors"),
                (199, 1, 0.2, 10, "UDMA CRC errors"),
            };
            var penalty = 0.0;
            foreach (var rule in rules)
            {
                var raw = GetAttributeRaw(smart.Attributes, rule.Id);
                if (raw is null || raw.Value <= 0) { continue; }
                hasData = true;
                var value = (double)raw.Value;
                if (rule.Id == 188)
                {
                    value = (raw.Value & 0xFFFFUL) + ((raw.Value >> 16) & 0xFFFFUL) + ((raw.Value >> 32) & 0xFFFFUL);
                    if (value <= 0) { continue; }
                }
                var add = Math.Min(rule.Cap, rule.Base + rule.Per * value);
                penalty += add;
                reasons.Add($"{rule.Label} = {value} (-{Math.Round(add, 1)})");
            }
            if (penalty > 0) { health -= penalty; }
        }

        if (!hasData)
        {
            return new SmartHealth { Percent = null, Status = "unknown", Reasons = ["No usable SMART counters were found"], Source = smart.Source };
        }
        health = Math.Max(0, Math.Min(100, health));
        var rounded = Math.Round(health, 0, MidpointRounding.AwayFromZero);
        var status = rounded >= 70 ? "good" : rounded >= 50 ? "warning" : rounded >= 30 ? "caution" : "bad";
        return new SmartHealth { Percent = rounded, Status = status, Reasons = reasons, Source = smart.Source };
    }

    public static SmartData? SmartFromAta(AtaSmartEntry? entry)
    {
        if (entry is null) { return null; }
        var attributes = entry.Attributes;
        var status = "UNKNOWN";
        if (entry.PredictFailure is not null) { status = entry.PredictFailure.Value ? "FAILED" : "PASSED"; }
        var powerOn = GetAttributeRaw(attributes, 9);
        if (powerOn is not null) { powerOn &= 0xFFFFFFFFUL; }
        var powerCycles = GetAttributeRaw(attributes, 12);
        if (powerCycles is not null) { powerCycles &= 0xFFFFFFFFUL; }
        return new SmartData
        {
            Source = "ata-wmi",
            Status = status,
            TemperatureC = GetAtaTemperature(attributes),
            PowerOnHours = powerOn,
            PowerCycles = powerCycles,
            ReallocatedSectors = GetAttributeRaw(attributes, 5),
            PendingSectors = GetAttributeRaw(attributes, 197),
            UncorrectableSectors = GetAttributeRaw(attributes, 198),
            CrcErrors = GetAttributeRaw(attributes, 199),
            ReportedUncorrect = GetAttributeRaw(attributes, 187),
            Attributes = attributes,
        };
    }

    public static SmartData? SmartFromLhmStorage(IReadOnlyList<LhmSensorRecord>? sensors)
    {
        if (sensors is null || sensors.Count == 0) { return null; }
        double? percentageUsed = null, availableSpare = null, spareThreshold = null, life = null;
        double? temperature = null, powerOn = null, powerCycles = null, dataWritten = null, dataRead = null;
        foreach (var sensor in sensors)
        {
            if (string.Equals(sensor.SensorType, "Level", StringComparison.OrdinalIgnoreCase))
            {
                if (string.Equals(sensor.Name, "Percentage Used", StringComparison.OrdinalIgnoreCase)) { percentageUsed = sensor.Value; }
                else if (string.Equals(sensor.Name, "Available Spare", StringComparison.OrdinalIgnoreCase)) { availableSpare = sensor.Value; }
                else if (string.Equals(sensor.Name, "Available Spare Threshold", StringComparison.OrdinalIgnoreCase)) { spareThreshold = sensor.Value; }
                else if (string.Equals(sensor.Name, "Life", StringComparison.OrdinalIgnoreCase)) { life = sensor.Value; }
            }
            else if (string.Equals(sensor.SensorType, "Temperature", StringComparison.OrdinalIgnoreCase))
            {
                if (Regex.IsMatch(sensor.Name, "^(Composite Temperature|Temperature)$", RegexOptions.IgnoreCase))
                {
                    if (LhmProvider.IsPlausibleTemperature(sensor.Value)) { temperature = sensor.Value; }
                }
            }
            else if (string.Equals(sensor.SensorType, "Factor", StringComparison.OrdinalIgnoreCase))
            {
                if (string.Equals(sensor.Name, "Power On Hours", StringComparison.OrdinalIgnoreCase)) { powerOn = sensor.Value; }
                else if (string.Equals(sensor.Name, "Power On Count", StringComparison.OrdinalIgnoreCase)) { powerCycles = sensor.Value; }
            }
            else if (string.Equals(sensor.SensorType, "Data", StringComparison.OrdinalIgnoreCase))
            {
                if (string.Equals(sensor.Name, "Data Written", StringComparison.OrdinalIgnoreCase)) { dataWritten = sensor.Value; }
                else if (string.Equals(sensor.Name, "Data Read", StringComparison.OrdinalIgnoreCase)) { dataRead = sensor.Value; }
            }
        }
        if (percentageUsed is null && life is not null) { percentageUsed = 100 - life.Value; }
        if (percentageUsed is null && temperature is null && powerOn is null) { return null; }
        var status = percentageUsed is not null ? "PASSED" : "UNKNOWN";
        return new SmartData
        {
            Source = "lhm-nvme",
            Status = status,
            TemperatureC = temperature,
            PowerOnHours = powerOn,
            PowerCycles = powerCycles,
            PercentageUsed = percentageUsed,
            AvailableSpare = availableSpare,
            AvailableSpareThreshold = spareThreshold,
            DataWrittenGb = dataWritten,
            DataReadGb = dataRead,
        };
    }

    public static SmartData? SmartFromReliability(WmiRow? reliability)
    {
        if (reliability is null) { return null; }
        var wear = reliability.Num("Wear");
        var temperature = reliability.Num("Temperature");
        var powerOn = reliability.Num("PowerOnHours");
        if (wear is null && temperature is null && powerOn is null) { return null; }
        double? percentageUsed = null;
        if (wear is not null && wear.Value > 0) { percentageUsed = wear; }
        return new SmartData
        {
            Source = "storage-reliability",
            Status = percentageUsed is not null ? "PASSED" : "UNKNOWN",
            TemperatureC = temperature,
            PowerOnHours = powerOn,
            PercentageUsed = percentageUsed,
        };
    }

    private static ulong? ToULongNode(JsonNode? node)
    {
        if (node is null) { return null; }
        var text = node.ToString();
        if (ulong.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed)) { return parsed; }
        var number = HwPowerShell.ToDouble(text);
        if (number is null || number.Value < 0) { return null; }
        return (ulong)Math.Round(number.Value, MidpointRounding.ToEven);
    }

    public static SmartData? ParseSmartCtlAta(JsonNode? json)
    {
        if (json is null) { return null; }
        var attrs = new List<SmartAttribute>();
        var table = Prov.Field(Prov.Field(json, "ata_smart_attributes"), "table") as JsonArray;
        if (table is not null)
        {
            foreach (var item in table)
            {
                ulong? rawValue = null;
                var rawNode = Prov.Field(item, "raw");
                if (rawNode is not null)
                {
                    var valueNode = Prov.Field(rawNode, "value");
                    if (valueNode is not null) { rawValue = ToULongNode(valueNode); }
                }
                attrs.Add(new SmartAttribute
                {
                    Id = Prov.Int(item, "id") ?? 0,
                    Name = HwPowerShell.JsonString(Prov.Field(item, "name")) ?? "",
                    Value = Prov.Int(item, "value") ?? 0,
                    Worst = Prov.Int(item, "worst") ?? 0,
                    Threshold = Prov.Int(item, "thresh"),
                    Raw = rawValue,
                    RawHex = null,
                    Flags = null,
                });
            }
        }
        var status = "UNKNOWN";
        var smartStatus = Prov.Field(json, "smart_status");
        if (smartStatus is not null)
        {
            var passed = Prov.Field(smartStatus, "passed");
            if (passed is not null) { status = HwPowerShell.Truthy(passed) ? "PASSED" : "FAILED"; }
        }
        double? powerOn = null;
        var powerOnNode = Prov.Field(Prov.Field(json, "power_on_time"), "hours");
        if (powerOnNode is not null) { powerOn = HwPowerShell.JsonDouble(powerOnNode); }
        double? powerCycles = null;
        var powerCyclesNode = Prov.Field(json, "power_cycle_count");
        if (powerCyclesNode is not null) { powerCycles = HwPowerShell.JsonDouble(powerCyclesNode); }
        double? temperature = null;
        var tempNode = Prov.Field(Prov.Field(json, "temperature"), "current");
        if (tempNode is not null) { temperature = HwPowerShell.JsonDouble(tempNode); }
        return new SmartData
        {
            Source = "smartctl",
            Status = status,
            TemperatureC = temperature,
            PowerOnHours = powerOn,
            PowerCycles = powerCycles,
            ReallocatedSectors = GetAttributeRaw(attrs, 5),
            PendingSectors = GetAttributeRaw(attrs, 197),
            UncorrectableSectors = GetAttributeRaw(attrs, 198),
            CrcErrors = GetAttributeRaw(attrs, 199),
            ReportedUncorrect = GetAttributeRaw(attrs, 187),
            Attributes = attrs,
        };
    }

    public static SmartData? ParseSmartCtlNvme(JsonNode? json)
    {
        if (json is null) { return null; }
        var log = Prov.Field(json, "nvme_smart_health_information_log");
        if (log is null) { return null; }
        var status = "UNKNOWN";
        var smartStatus = Prov.Field(json, "smart_status");
        if (smartStatus is not null)
        {
            var passed = Prov.Field(smartStatus, "passed");
            if (passed is not null) { status = HwPowerShell.Truthy(passed) ? "PASSED" : "FAILED"; }
        }
        double? temperature = null;
        var tempNode = Prov.Field(Prov.Field(json, "temperature"), "current");
        if (tempNode is not null) { temperature = HwPowerShell.JsonDouble(tempNode); }
        if (temperature is null)
        {
            var sensors = Prov.Field(log, "temperature_sensors") as JsonArray;
            if (sensors is not null && sensors.Count > 0) { temperature = HwPowerShell.JsonDouble(sensors[0]); }
        }
        double? writtenGb = null;
        var writtenNode = Prov.Field(log, "data_units_written");
        if (writtenNode is not null)
        {
            var written = HwPowerShell.JsonDouble(writtenNode);
            if (written is not null) { writtenGb = Math.Round(written.Value * 512000 / 1073741824.0, 2); }
        }
        double? readGb = null;
        var readNode = Prov.Field(log, "data_units_read");
        if (readNode is not null)
        {
            var read = HwPowerShell.JsonDouble(readNode);
            if (read is not null) { readGb = Math.Round(read.Value * 512000 / 1073741824.0, 2); }
        }
        return new SmartData
        {
            Source = "smartctl-nvme",
            Status = status,
            TemperatureC = temperature,
            PowerOnHours = HwPowerShell.JsonDouble(Prov.Field(log, "power_on_hours")),
            PowerCycles = HwPowerShell.JsonDouble(Prov.Field(log, "power_cycles")),
            PercentageUsed = HwPowerShell.JsonDouble(Prov.Field(log, "percentage_used")),
            AvailableSpare = HwPowerShell.JsonDouble(Prov.Field(log, "available_spare")),
            AvailableSpareThreshold = HwPowerShell.JsonDouble(Prov.Field(log, "available_spare_threshold")),
            MediaErrors = HwPowerShell.JsonDouble(Prov.Field(log, "media_errors")),
            CriticalWarning = HwPowerShell.JsonDouble(Prov.Field(log, "critical_warning")),
            DataWrittenGb = writtenGb,
            DataReadGb = readGb,
        };
    }

    private sealed class ScanDevice
    {
        public string Name { get; init; } = "";
        public string InfoName { get; init; } = "";
        public string Type { get; init; } = "";
        public string Protocol { get; init; } = "";
    }

    private static List<ScanDevice> ParseScanDevices(string stdout)
    {
        var list = new List<ScanDevice>();
        JsonNode? json = null;
        try { json = JsonNode.Parse(stdout); }
        catch { }
        var devices = Prov.Field(json, "devices") as JsonArray;
        if (devices is null) { return list; }
        foreach (var node in devices)
        {
            list.Add(new ScanDevice
            {
                Name = HwPowerShell.JsonString(Prov.Field(node, "name")) ?? "",
                InfoName = HwPowerShell.JsonString(Prov.Field(node, "info_name")) ?? "",
                Type = HwPowerShell.JsonString(Prov.Field(node, "type")) ?? "",
                Protocol = HwPowerShell.JsonString(Prov.Field(node, "protocol")) ?? "",
            });
        }
        return list;
    }

    private static string? FindOnPath(string fileName)
    {
        var path = Environment.GetEnvironmentVariable("PATH") ?? "";
        foreach (var directory in path.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            try
            {
                var candidate = Path.Combine(directory.Trim().Trim('"'), fileName);
                if (File.Exists(candidate)) { return candidate; }
            }
            catch { }
        }
        return null;
    }

    public static SmartCtlData GetSmartCtlData(string? smartCtlPath, int timeoutSec = 30)
    {
        var result = new SmartCtlData();
        string? exe = null;
        if (!string.IsNullOrWhiteSpace(smartCtlPath) && File.Exists(smartCtlPath)) { exe = Path.GetFullPath(smartCtlPath); }
        if (exe is null)
        {
            foreach (var candidate in new[] { @"C:\Program Files\smartmontools\bin\smartctl.exe", @"C:\Program Files (x86)\smartmontools\bin\smartctl.exe" })
            {
                if (File.Exists(candidate)) { exe = candidate; break; }
            }
        }
        if (exe is null) { exe = FindOnPath("smartctl.exe"); }
        if (exe is null)
        {
            result.Error = "smartctl.exe not found; using native SMART/LHM providers.";
            return result;
        }
        result.Path = exe;
        try
        {
            var scan = HwPowerShell.InvokeProcess(exe, new[] { "--scan-open", "--json" }, timeoutSec);
            var devices = ParseScanDevices(scan.StdOut);
            if (devices.Count == 0)
            {
                scan = HwPowerShell.InvokeProcess(exe, new[] { "--scan", "--json" }, timeoutSec);
                devices = ParseScanDevices(scan.StdOut);
            }
            foreach (var device in devices)
            {
                var name = device.Name.Trim();
                if (string.IsNullOrWhiteSpace(name)) { continue; }
                var arguments = new List<string> { "-a", "-j" };
                if (!string.IsNullOrWhiteSpace(device.Type)) { arguments.Add("-d"); arguments.Add(device.Type); }
                arguments.Add(name);
                try
                {
                    var run = HwPowerShell.InvokeProcess(exe, arguments, timeoutSec);
                    var stdout = run.StdOut;
                    if (string.IsNullOrWhiteSpace(stdout) || !stdout.TrimStart().StartsWith("{")) { continue; }
                    var json = JsonNode.Parse(stdout);
                    var model = HwPowerShell.JsonString(Prov.Field(json, "model_name"));
                    if (string.IsNullOrEmpty(model)) { model = HwPowerShell.JsonString(Prov.Field(Prov.Field(json, "device"), "model_name")); }
                    var serial = HwPowerShell.JsonString(Prov.Field(json, "serial_number"));
                    if (string.IsNullOrEmpty(serial)) { serial = HwPowerShell.JsonString(Prov.Field(Prov.Field(json, "device"), "serial_number")); }
                    var firmware = HwPowerShell.JsonString(Prov.Field(json, "firmware_version"));
                    if (string.IsNullOrEmpty(firmware)) { firmware = HwPowerShell.JsonString(Prov.Field(Prov.Field(json, "device"), "firmware_version")); }
                    ulong? capacity = null;
                    var capacityNode = Prov.Field(Prov.Field(json, "user_capacity"), "bytes");
                    if (capacityNode is not null) { capacity = ToULongNode(capacityNode); }
                    var smart = Prov.Field(json, "nvme_smart_health_information_log") is not null
                        ? ParseSmartCtlNvme(json)
                        : ParseSmartCtlAta(json);
                    result.Devices.Add(new SmartCtlDevice
                    {
                        Name = name,
                        InfoName = device.InfoName,
                        Type = device.Type,
                        Protocol = device.Protocol,
                        Model = model,
                        Serial = serial,
                        Firmware = firmware,
                        CapacityBytes = capacity,
                        Smart = smart,
                    });
                }
                catch { }
            }
            result.Available = true;
        }
        catch (Exception ex)
        {
            result.Error = ex.Message;
        }
        return result;
    }

    public static SmartCtlDevice? FindSmartCtlForDisk(SmartCtlData? data, WmiRow disk)
    {
        if (data is null || !data.Available) { return null; }
        var model = Regex.Replace(disk.Text("Model"), "[^A-Za-z0-9]", "").ToLowerInvariant();
        var serial = disk.Text("SerialNumber").Trim().ToLowerInvariant();
        foreach (var device in data.Devices)
        {
            var deviceModel = Regex.Replace(device.Model ?? "", "[^A-Za-z0-9]", "").ToLowerInvariant();
            var deviceSerial = (device.Serial ?? "").Trim().ToLowerInvariant();
            if (serial.Length > 0 && deviceSerial.Length > 0 && serial == deviceSerial) { return device; }
            if (model.Length > 0 && deviceModel.Length > 0 && (model == deviceModel || model.Contains(deviceModel, StringComparison.Ordinal) || deviceModel.Contains(model, StringComparison.Ordinal))) { return device; }
            var diskSize = disk.Num("Size");
            if (device.CapacityBytes is not null && diskSize is not null && Math.Abs((double)device.CapacityBytes.Value - diskSize.Value) < 1073741824) { return device; }
        }
        return null;
    }
}
