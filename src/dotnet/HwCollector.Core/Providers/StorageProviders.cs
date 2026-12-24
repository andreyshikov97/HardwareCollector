using System.Collections;
using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using HwCollector.Core.Sensors;
using HwCollector.Core.Smart;

namespace HwCollector.Core.Providers;

public sealed class VolumeInfo
{
    public JsonObject Node { get; init; } = new();
    public int DiskIndex { get; init; }
    public string DriveLetter { get; init; } = "";
}

public sealed class VolumesResult
{
    public List<VolumeInfo> Volumes { get; } = [];
    public Dictionary<int, List<VolumeInfo>> ByDisk { get; } = [];
    public JsonObject VolumeMap { get; } = [];
}

public static class StorageProviders
{
    private const double BytesPerGb = 1073741824.0;

    private static bool Eq(string? left, string right)
        => string.Equals(left ?? "", right, StringComparison.OrdinalIgnoreCase);

    private static string NormalizeName(string? value)
        => Regex.Replace(value ?? "", "[^A-Za-z0-9]", "").ToLowerInvariant();

    private static string? DriveLetterOf(object? value)
    {
        switch (value)
        {
            case null: return null;
            case char c: return c == '\0' ? null : c.ToString();
            case ushort us: return us == 0 ? null : ((char)us).ToString();
            case short sh: return sh <= 0 ? null : ((char)sh).ToString();
            case byte b: return b == 0 ? null : ((char)b).ToString();
            case uint ui: return ui > 0 && ui <= char.MaxValue ? ((char)ui).ToString() : null;
            case int i: return i > 0 && i <= char.MaxValue ? ((char)i).ToString() : null;
            case string s:
            {
                var trimmed = s.Trim().TrimEnd(':');
                return trimmed.Length == 0 || trimmed[0] == '\0' ? null : trimmed;
            }
            default: return null;
        }
    }

    public static VolumesResult GetVolumes()
    {
        var result = new VolumesResult();
        List<WmiRow> partitions;
        try
        {
            partitions = Wmi.Query(@"root\Microsoft\Windows\Storage", "SELECT DiskNumber, DriveLetter, Size FROM MSFT_Partition");
        }
        catch
        {
            FallbackLogicalDisks(result);
            return result;
        }
        var volumeByLetter = new Dictionary<string, WmiRow>(StringComparer.OrdinalIgnoreCase);
        try
        {
            foreach (var row in Wmi.Query(@"root\Microsoft\Windows\Storage", "SELECT DriveLetter, FileSystemLabel, FileSystem, Size, SizeRemaining FROM MSFT_Volume"))
            {
                var letter = DriveLetterOf(row["DriveLetter"]);
                if (letter is not null && !volumeByLetter.ContainsKey(letter)) { volumeByLetter[letter] = row; }
            }
        }
        catch { }

        List<WmiRow>? logicalDisks = null;
        foreach (var partition in partitions)
        {
            var letterRaw = DriveLetterOf(partition["DriveLetter"]);
            if (letterRaw is null) { continue; }
            var letter = letterRaw.Trim().TrimEnd(':');
            if (string.IsNullOrWhiteSpace(letter)) { continue; }
            WmiRow? volume = volumeByLetter.TryGetValue(letter, out var foundVolume) ? foundVolume : null;
            WmiRow? logical = null;
            if (volume is null)
            {
                logicalDisks ??= Wmi.TryQuery(@"root\cimv2", "SELECT DeviceID, Size, FreeSpace, VolumeName, FileSystem FROM Win32_LogicalDisk");
                logical = logicalDisks.FirstOrDefault(l => Eq(l.Text("DeviceID").Trim(), letter + ":"));
            }
            double totalBytes = 0;
            double freeBytes = 0;
            string? label = null;
            string? fileSystem = null;
            if (volume is not null)
            {
                totalBytes = HwPowerShell.ToDouble(volume["Size"]) ?? 0;
                freeBytes = HwPowerShell.ToDouble(volume["SizeRemaining"]) ?? 0;
                label = HwPowerShell.RealString(volume.Text("FileSystemLabel"));
                fileSystem = HwPowerShell.RealString(volume.Text("FileSystem"));
            }
            else if (logical is not null)
            {
                totalBytes = HwPowerShell.ToDouble(logical["Size"]) ?? 0;
                freeBytes = HwPowerShell.ToDouble(logical["FreeSpace"]) ?? 0;
                label = HwPowerShell.RealString(logical.Text("VolumeName"));
                fileSystem = HwPowerShell.RealString(logical.Text("FileSystem"));
            }
            if (totalBytes <= 0) { continue; }
            var diskIndex = partition.Int("DiskNumber") ?? 0;
            AddVolume(result, letter, diskIndex, totalBytes, freeBytes, label, fileSystem);
        }
        return result;
    }

    private static void FallbackLogicalDisks(VolumesResult result)
    {
        try
        {
            var logicals = Wmi.Query(@"root\cimv2", "SELECT DeviceID, Size, FreeSpace, VolumeName, FileSystem FROM Win32_LogicalDisk WHERE DriveType=3");
            foreach (var logical in logicals)
            {
                var letter = logical.Text("DeviceID").Trim().TrimEnd(':');
                var totalBytes = HwPowerShell.ToDouble(logical["Size"]) ?? 0;
                var freeBytes = HwPowerShell.ToDouble(logical["FreeSpace"]) ?? 0;
                if (totalBytes <= 0) { continue; }
                AddVolume(result, letter, null, totalBytes, freeBytes,
                    HwPowerShell.RealString(logical.Text("VolumeName")),
                    HwPowerShell.RealString(logical.Text("FileSystem")));
            }
        }
        catch { }
    }

    private static void AddVolume(VolumesResult result, string letter, int? diskIndex, double totalBytes, double freeBytes, string? label, string? fileSystem)
    {
        var usedPct = HwPowerShell.Round(((totalBytes - freeBytes) / totalBytes) * 100, 2);
        var id = HwPowerShell.SafeId(letter, "volume");
        var node = new JsonObject
        {
            ["id"] = id,
            ["drive_letter"] = letter + ":",
            ["label"] = HwPowerShell.S(label),
            ["file_system"] = HwPowerShell.S(fileSystem),
            ["disk_index"] = HwPowerShell.N(diskIndex),
            ["total_gb"] = HwPowerShell.N(HwPowerShell.Round(totalBytes / BytesPerGb, 2)),
            ["free_gb"] = HwPowerShell.N(HwPowerShell.Round(freeBytes / BytesPerGb, 2)),
            ["used_gb"] = HwPowerShell.N(HwPowerShell.Round((totalBytes - freeBytes) / BytesPerGb, 2)),
            ["used_pct"] = HwPowerShell.N(usedPct),
        };
        var info = new VolumeInfo { Node = node, DiskIndex = diskIndex ?? 0, DriveLetter = letter + ":" };
        result.Volumes.Add(info);
        result.VolumeMap[id] = node.DeepClone();
        if (diskIndex is not null)
        {
            if (!result.ByDisk.TryGetValue(diskIndex.Value, out var list))
            {
                list = [];
                result.ByDisk[diskIndex.Value] = list;
            }
            list.Add(info);
        }
    }

    private static string BusTypeName(object? value)
    {
        if (value is null) { return ""; }
        if (value is string text) { return text; }
        var code = HwPowerShell.ToInt(value);
        return code switch
        {
            0 => "Unspecified",
            1 => "SCSI",
            2 => "ATAPI",
            3 => "ATA",
            4 => "IEEE1394",
            5 => "SSA",
            6 => "FibreChannel",
            7 => "USB",
            8 => "RAID",
            9 => "iSCSI",
            10 => "SAS",
            11 => "SATA",
            12 => "SD",
            13 => "MMC",
            14 => "Virtual",
            15 => "FileBackedVirtual",
            16 => "StorageSpaces",
            17 => "NVMe",
            18 => "SCM",
            19 => "UFS",
            _ => code?.ToString(CultureInfo.InvariantCulture) ?? "",
        };
    }

    private static string MediaTypeName(object? value)
    {
        if (value is null) { return ""; }
        if (value is string text) { return text; }
        var code = HwPowerShell.ToInt(value);
        return code switch
        {
            0 => "Unspecified",
            3 => "HDD",
            4 => "SSD",
            5 => "SCM",
            _ => code?.ToString(CultureInfo.InvariantCulture) ?? "",
        };
    }

    private static string? HealthStatusName(object? value)
    {
        if (value is null) { return null; }
        if (value is string text) { return text; }
        var code = HwPowerShell.ToInt(value);
        return code switch
        {
            0 => "Healthy",
            1 => "Warning",
            2 => "Unhealthy",
            5 => "Unknown",
            _ => code?.ToString(CultureInfo.InvariantCulture),
        };
    }

    private static string OperationalStatusName(int? code) => code switch
    {
        0 => "Unknown",
        1 => "Other",
        2 => "OK",
        3 => "Degraded",
        4 => "Stressed",
        5 => "Predictive Failure",
        6 => "Error",
        7 => "Non-Recoverable Error",
        8 => "Starting",
        9 => "Stopping",
        10 => "Stopped",
        11 => "In Service",
        12 => "No Contact",
        13 => "Lost Communication",
        14 => "Aborted",
        15 => "Dormant",
        16 => "Supporting Entity in Error",
        17 => "Completed",
        18 => "Power Mode",
        _ => code?.ToString(CultureInfo.InvariantCulture) ?? "",
    };

    private static string OperationalStatusText(object? value)
    {
        if (value is null) { return ""; }
        var items = new List<object>();
        if (value is IEnumerable enumerable && value is not string)
        {
            foreach (var item in enumerable)
            {
                if (item is not null) { items.Add(item); }
            }
        }
        else
        {
            items.Add(value);
        }
        var names = new List<string>();
        foreach (var item in items)
        {
            names.Add(OperationalStatusName(HwPowerShell.ToInt(item)));
        }
        return string.Join(',', names);
    }

    private static string? DiskManufacturer(string? model)
    {
        if (string.IsNullOrWhiteSpace(model)) { return null; }
        var m = model.ToUpperInvariant();
        if (Regex.IsMatch(m, "SAMSUNG|^MZ[VL]|^PM9|^SM9")) { return "Samsung"; }
        if (Regex.IsMatch(m, "KINGSTON|^SA2000|^SNV|^SKC|^SUV")) { return "Kingston"; }
        if (Regex.IsMatch(m, "TOSHIBA|KIOXIA|^DT01|^MG0|^MD0|^THNS")) { return "Kioxia/Toshiba"; }
        if (Regex.IsMatch(m, "^ST[0-9]|SEAGATE|BARRACUDA|IRONWOLF|SKYHAWK")) { return "Seagate"; }
        if (Regex.IsMatch(m, "^WD|WESTERN DIGITAL|^WDC|^WD[0-9]")) { return "Western Digital"; }
        if (Regex.IsMatch(m, "HGST|HITACHI|^HUS|^HDS|^HDN")) { return "HGST"; }
        if (Regex.IsMatch(m, "CRUCIAL|^CT[0-9]|^MX[0-9]|^BX[0-9]|^P[0-9]")) { return "Crucial"; }
        if (Regex.IsMatch(m, "INTEL|^SSDPE|^SSDSC")) { return "Intel"; }
        if (Regex.IsMatch(m, "MICRON|^MTFD|^M600|^M500")) { return "Micron"; }
        if (Regex.IsMatch(m, "SK ?HYNIX|^HFS|^PC[0-9]|^SH")) { return "SK hynix"; }
        if (Regex.IsMatch(m, "A-?DATA|^AX[0-9]|^SU[0-9]")) { return "ADATA"; }
        if (Regex.IsMatch(m, "SABRENT")) { return "Sabrent"; }
        if (Regex.IsMatch(m, "PATRIOT")) { return "Patriot"; }
        if (Regex.IsMatch(m, "CORSAIR")) { return "Corsair"; }
        if (Regex.IsMatch(m, "PLEXTOR")) { return "Plextor"; }
        return "Unknown";
    }

    private static List<LhmSensorRecord> FindLhmStorageSensors(LhmSnapshot? sensors, string? model, double capacityGb)
    {
        if (sensors is null || !sensors.Available) { return []; }
        var storages = sensors.Hardware.Where(h => Eq(h.Type, "Storage")).ToList();
        if (storages.Count == 0) { return []; }
        var modelNormalized = NormalizeName(model);
        LhmHardwareRecord? match = null;
        foreach (var storage in storages)
        {
            var nameNormalized = NormalizeName(storage.Name);
            if (nameNormalized.Length > 0 &&
                (nameNormalized == modelNormalized ||
                 nameNormalized.Contains(modelNormalized, StringComparison.Ordinal) ||
                 modelNormalized.Contains(nameNormalized, StringComparison.Ordinal)))
            {
                match = storage;
                break;
            }
        }
        if (match is null)
        {
            foreach (var storage in storages)
            {
                var totalSensor = sensors.Sensors.FirstOrDefault(s =>
                    Eq(s.HardwareType, "Storage") &&
                    Eq(s.HardwareName, storage.Name) &&
                    Eq(s.SensorType, "Data") &&
                    Eq(s.Name, "Total Space"));
                if (totalSensor is not null && capacityGb > 0 && Math.Abs(totalSensor.Value - capacityGb) / capacityGb < 0.05)
                {
                    match = storage;
                    break;
                }
            }
        }
        if (match is null) { return []; }
        return sensors.Sensors.Where(s => Eq(s.HardwareType, "Storage") && Eq(s.HardwareName, match.Name)).ToList();
    }

    public static JsonObject GetStorageInfo(
        LhmSnapshot? sensors,
        VolumesResult? volumes,
        Dictionary<int, DiskPerf>? performance,
        IReadOnlyList<AtaSmartEntry>? ataSmart,
        SmartCtlData? smartCtl,
        bool includeSmartAttributes)
    {
        var physicalDisks = Wmi.Query(@"root\cimv2",
            "SELECT Index, Model, SerialNumber, InterfaceType, Size, FirmwareRevision, PNPDeviceID FROM Win32_DiskDrive");
        List<WmiRow> pdList;
        try
        {
            pdList = Wmi.QueryWithRelated(@"root\Microsoft\Windows\Storage",
                "SELECT DeviceId, Model, SerialNumber, BusType, MediaType, HealthStatus, OperationalStatus, FirmwareVersion FROM MSFT_PhysicalDisk",
                "MSFT_StorageReliabilityCounter");
        }
        catch { pdList = []; }

        var disks = new List<JsonObject>();
        var storageMap = new JsonObject();

        foreach (var disk in physicalDisks)
        {
            var index = disk.Int("Index") ?? 0;
            var indexText = index.ToString(CultureInfo.InvariantCulture);
            var pd = pdList.FirstOrDefault(p => string.Equals(p.Text("DeviceId"), indexText, StringComparison.OrdinalIgnoreCase));

            var model = HwPowerShell.RealString(disk.Text("Model"));
            if (model is null && pd is not null) { model = HwPowerShell.RealString(pd.Text("Model")); }
            var serial = HwPowerShell.RealString(disk.Text("SerialNumber"));
            if (serial is null && pd is not null) { serial = HwPowerShell.RealString(pd.Text("SerialNumber")); }

            string? busType = null;
            if (pd is not null)
            {
                var pdBus = BusTypeName(pd["BusType"]);
                if (pdBus.Length > 0) { busType = pdBus; }
            }
            if (busType is null || Eq(busType, "Unspecified"))
            {
                var iface = disk.Text("InterfaceType");
                if (Regex.IsMatch(iface, "NVMe", RegexOptions.IgnoreCase)) { busType = "NVMe"; }
                else if (Regex.IsMatch(iface, "SCSI|SATA", RegexOptions.IgnoreCase)) { busType = "SATA"; }
                else if (iface.Length > 0) { busType = iface; }
            }

            string? mediaType = null;
            if (pd is not null)
            {
                var pdMedia = MediaTypeName(pd["MediaType"]);
                if (pdMedia.Length > 0) { mediaType = pdMedia; }
            }
            if (mediaType is null || (!Eq(mediaType, "HDD") && !Eq(mediaType, "SSD")))
            {
                if (Eq(busType, "NVMe") || (model is not null && Regex.IsMatch(model, @"SSD|NVME|SA2000|MZ[VL]|CT[0-9]|MX[0-9]", RegexOptions.IgnoreCase)))
                {
                    mediaType = "SSD";
                }
                else if (model is not null && Regex.IsMatch(model, @"ST[0-9]|WD[0-9]|DT01|MG0|HUS|MB[0-9]|HDD|BARRACUDA|IRONWOLF", RegexOptions.IgnoreCase))
                {
                    mediaType = "HDD";
                }
                else
                {
                    mediaType = "Unknown";
                }
            }
            var isSsd = Eq(mediaType, "SSD");

            double? capacityGb = null;
            if (disk["Size"] is not null)
            {
                var size = disk.Num("Size");
                if (size is not null) { capacityGb = HwPowerShell.Round(size.Value / BytesPerGb, 2); }
            }
            var firmware = HwPowerShell.RealString(disk.Text("FirmwareRevision"));
            if (firmware is null && pd is not null) { firmware = HwPowerShell.RealString(pd.Text("FirmwareVersion")); }
            var manufacturer = DiskManufacturer(model);
            var lhmSensors = FindLhmStorageSensors(sensors, model, capacityGb ?? 0);
            var reliability = pd?.Related;
            var ataEntry = SmartTools.FindAtaSmartForDisk(ataSmart, disk);
            var smartCtlDevice = SmartTools.FindSmartCtlForDisk(smartCtl, disk);
            SmartData? smart = null;
            if (smartCtlDevice?.Smart is not null) { smart = smartCtlDevice.Smart; }
            else if (ataEntry is not null) { smart = SmartTools.SmartFromAta(ataEntry); }
            else
            {
                var lhmSmart = SmartTools.SmartFromLhmStorage(lhmSensors);
                if (lhmSmart is not null) { smart = lhmSmart; }
                else if (reliability is not null) { smart = SmartTools.SmartFromReliability(reliability); }
            }

            if (smart is not null)
            {
                if (smart.TemperatureC is null)
                {
                    var lhmTemp = lhmSensors.FirstOrDefault(s => Eq(s.SensorType, "Temperature") && Regex.IsMatch(s.Name, "^(Composite Temperature|Temperature)$", RegexOptions.IgnoreCase));
                    if (lhmTemp is not null && LhmProvider.IsPlausibleTemperature(lhmTemp.Value))
                    {
                        smart.TemperatureC = lhmTemp.Value;
                    }
                    else if (reliability is not null && reliability["Temperature"] is not null && LhmProvider.IsPlausibleTemperature(reliability["Temperature"]))
                    {
                        smart.TemperatureC = HwPowerShell.ToDouble(reliability["Temperature"]);
                    }
                }
                if (smart.PowerOnHours is null)
                {
                    var lhmHours = lhmSensors.FirstOrDefault(s => Eq(s.SensorType, "Factor") && Eq(s.Name, "Power On Hours"));
                    if (lhmHours is not null) { smart.PowerOnHours = lhmHours.Value; }
                    else if (reliability is not null && reliability["PowerOnHours"] is not null) { smart.PowerOnHours = HwPowerShell.ToDouble(reliability["PowerOnHours"]); }
                }
                if (smart.PowerCycles is null)
                {
                    var lhmCycles = lhmSensors.FirstOrDefault(s => Eq(s.SensorType, "Factor") && Eq(s.Name, "Power On Count"));
                    if (lhmCycles is not null) { smart.PowerCycles = lhmCycles.Value; }
                }
            }

            var health = SmartTools.HealthFromSmart(smart, isSsd);
            double? temperature = null;
            if (smart is not null && LhmProvider.IsPlausibleTemperature(smart.TemperatureC))
            {
                temperature = HwPowerShell.Round(smart.TemperatureC, 1);
            }
            if (temperature is null)
            {
                var lhmTempAny = lhmSensors.FirstOrDefault(s => Eq(s.SensorType, "Temperature"));
                if (lhmTempAny is not null && LhmProvider.IsPlausibleTemperature(lhmTempAny.Value))
                {
                    temperature = HwPowerShell.Round(lhmTempAny.Value, 1);
                }
                else if (reliability is not null && LhmProvider.IsPlausibleTemperature(reliability["Temperature"]))
                {
                    temperature = HwPowerShell.Round(reliability["Temperature"], 1);
                }
            }
            double? powerOnHours = smart?.PowerOnHours is not null ? HwPowerShell.Round(smart.PowerOnHours, 0) : null;
            double? powerCycles = smart?.PowerCycles is not null ? HwPowerShell.Round(smart.PowerCycles, 0) : null;

            var diskVolumes = new List<VolumeInfo>();
            double? usedPct = null;
            double? freeGb = null;
            double? usedGb = null;
            if (volumes is not null && volumes.ByDisk.TryGetValue(index, out var volumeList))
            {
                diskVolumes = volumeList;
                var totalGb = 0.0;
                var freeGbSum = 0.0;
                foreach (var volume in diskVolumes)
                {
                    totalGb += HwPowerShell.JsonDouble(volume.Node["total_gb"]) ?? 0;
                    freeGbSum += HwPowerShell.JsonDouble(volume.Node["free_gb"]) ?? 0;
                }
                if (totalGb > 0)
                {
                    usedPct = HwPowerShell.Round((totalGb - freeGbSum) / totalGb * 100, 2);
                    freeGb = HwPowerShell.Round(freeGbSum, 2);
                    usedGb = HwPowerShell.Round(totalGb - freeGbSum, 2);
                }
            }
            if (usedPct is null)
            {
                var usedSpace = lhmSensors.FirstOrDefault(s => Eq(s.SensorType, "Load") && Eq(s.Name, "Used Space"));
                if (usedSpace is not null) { usedPct = HwPowerShell.Round(usedSpace.Value, 2); }
            }

            double? loadPct = null;
            double? readBps = null;
            double? writeBps = null;
            double? queue = null;
            if (performance is not null && performance.TryGetValue(index, out var perf))
            {
                loadPct = perf.LoadPct;
                readBps = perf.ReadBps;
                writeBps = perf.WriteBps;
                queue = perf.Queue;
            }

            var attributesOut = new JsonArray();
            if (includeSmartAttributes && smart is not null)
            {
                foreach (var attribute in smart.Attributes)
                {
                    attributesOut.Add(new JsonObject
                    {
                        ["id"] = attribute.Id,
                        ["name"] = attribute.Name,
                        ["value"] = HwPowerShell.N(attribute.Value),
                        ["worst"] = HwPowerShell.N(attribute.Worst),
                        ["threshold"] = HwPowerShell.N(attribute.Threshold),
                        ["raw"] = HwPowerShell.N(attribute.Raw),
                        ["raw_hex"] = HwPowerShell.S(attribute.RawHex),
                    });
                }
            }

            var smartStatus = smart is not null ? smart.Status : "UNKNOWN";
            var smartObject = new JsonObject
            {
                ["source"] = HwPowerShell.S(smart?.Source),
                ["status"] = smartStatus,
                ["temperature_c"] = HwPowerShell.N(temperature),
                ["power_on_hours"] = HwPowerShell.N(powerOnHours),
                ["power_cycles"] = HwPowerShell.N(powerCycles),
                ["percentage_used"] = smart?.PercentageUsed is not null ? HwPowerShell.N(HwPowerShell.Round(smart.PercentageUsed, 0)) : null,
                ["available_spare"] = smart?.AvailableSpare is not null ? HwPowerShell.N(HwPowerShell.Round(smart.AvailableSpare, 0)) : null,
                ["available_spare_threshold"] = smart?.AvailableSpareThreshold is not null ? HwPowerShell.N(HwPowerShell.Round(smart.AvailableSpareThreshold, 0)) : null,
                ["media_errors"] = smart?.MediaErrors is not null ? HwPowerShell.N(HwPowerShell.Round(smart.MediaErrors, 0)) : HwPowerShell.N(0.0),
                ["critical_warning"] = smart?.CriticalWarning is not null ? HwPowerShell.N(HwPowerShell.Round(smart.CriticalWarning, 0)) : HwPowerShell.N(0.0),
                ["data_written_gb"] = smart?.DataWrittenGb is not null ? HwPowerShell.N(HwPowerShell.Round(smart.DataWrittenGb, 2)) : null,
                ["data_read_gb"] = smart?.DataReadGb is not null ? HwPowerShell.N(HwPowerShell.Round(smart.DataReadGb, 2)) : null,
                ["reallocated_sectors"] = smart?.ReallocatedSectors is not null ? HwPowerShell.N((double)smart.ReallocatedSectors.Value) : HwPowerShell.N(0.0),
                ["pending_sectors"] = smart?.PendingSectors is not null ? HwPowerShell.N((double)smart.PendingSectors.Value) : HwPowerShell.N(0.0),
                ["uncorrectable_sectors"] = smart?.UncorrectableSectors is not null ? HwPowerShell.N((double)smart.UncorrectableSectors.Value) : HwPowerShell.N(0.0),
                ["crc_errors"] = smart?.CrcErrors is not null ? HwPowerShell.N((double)smart.CrcErrors.Value) : HwPowerShell.N(0.0),
                ["reported_uncorrect"] = smart?.ReportedUncorrect is not null ? HwPowerShell.N((double)smart.ReportedUncorrect.Value) : HwPowerShell.N(0.0),
                ["attributes_count"] = attributesOut.Count,
                ["attributes"] = attributesOut,
            };

            var reasonsArray = new JsonArray();
            foreach (var reason in health.Reasons) { reasonsArray.Add(reason); }
            var volumeLetters = new JsonArray();
            foreach (var volume in diskVolumes) { volumeLetters.Add(volume.DriveLetter); }

            string? windowsHealth = null;
            if (pd is not null)
            {
                windowsHealth = HwPowerShell.RealString(HealthStatusName(pd["HealthStatus"]));
            }
            var operationalStatus = pd is not null ? OperationalStatusText(pd["OperationalStatus"]) : null;

            var diskObject = new JsonObject
            {
                ["id"] = "disk" + indexText,
                ["index"] = index,
                ["model"] = HwPowerShell.S(model),
                ["manufacturer"] = HwPowerShell.S(manufacturer),
                ["part_number"] = HwPowerShell.S(model),
                ["serial_number"] = HwPowerShell.S(serial),
                ["firmware"] = HwPowerShell.S(firmware),
                ["media_type"] = HwPowerShell.S(mediaType),
                ["bus_type"] = HwPowerShell.S(busType),
                ["interface"] = HwPowerShell.S(busType),
                ["capacity_gb"] = HwPowerShell.N(capacityGb),
                ["health"] = new JsonObject
                {
                    ["percent"] = HwPowerShell.N(health.Percent),
                    ["status"] = health.Status,
                    ["reasons"] = reasonsArray,
                    ["source"] = health.Source,
                },
                ["windows_health_status"] = HwPowerShell.S(windowsHealth),
                ["operational_status"] = HwPowerShell.S(operationalStatus),
                ["smart"] = smartObject,
                ["temperature_c"] = HwPowerShell.N(temperature),
                ["power_on_hours"] = HwPowerShell.N(powerOnHours),
                ["power_cycles"] = HwPowerShell.N(powerCycles),
                ["load_pct"] = HwPowerShell.N(loadPct),
                ["read_bps"] = HwPowerShell.N(readBps),
                ["write_bps"] = HwPowerShell.N(writeBps),
                ["queue_length"] = HwPowerShell.N(queue),
                ["used_pct"] = HwPowerShell.N(usedPct),
                ["free_gb"] = HwPowerShell.N(freeGb),
                ["used_gb"] = HwPowerShell.N(usedGb),
                ["volumes"] = volumeLetters,
            };
            disks.Add(diskObject);
            storageMap["disk" + indexText] = diskObject.DeepClone();
        }

        var disksArray = new JsonArray();
        foreach (var diskObject in disks) { disksArray.Add(diskObject); }
        var disksTotal = disks.Count;
        var disksSsd = 0;
        var disksHdd = 0;
        var smartFailed = 0;
        double? healthMin = null;
        double? tempMax = null;
        var capacitySum = 0.0;
        var hasCapacity = false;
        foreach (var diskObject in disks)
        {
            var media = HwPowerShell.JsonString(diskObject["media_type"]);
            if (Eq(media, "SSD")) { disksSsd++; }
            if (Eq(media, "HDD")) { disksHdd++; }
            var smartStatus = HwPowerShell.JsonString((diskObject["smart"] as JsonObject)?["status"]);
            if (Eq(smartStatus, "FAILED")) { smartFailed++; }
            var healthPercent = HwPowerShell.JsonDouble((diskObject["health"] as JsonObject)?["percent"]);
            if (healthPercent is not null)
            {
                healthMin = healthMin is null ? healthPercent : Math.Min(healthMin.Value, healthPercent.Value);
            }
            var temp = HwPowerShell.JsonDouble(diskObject["temperature_c"]);
            if (temp is not null)
            {
                tempMax = tempMax is null ? temp : Math.Max(tempMax.Value, temp.Value);
            }
            var capacity = HwPowerShell.JsonDouble(diskObject["capacity_gb"]);
            if (capacity is not null)
            {
                capacitySum += capacity.Value;
                hasCapacity = true;
            }
        }
        double? totalCapacity = hasCapacity ? HwPowerShell.Round(capacitySum, 2) : null;
        var smartSummary = new JsonObject
        {
            ["disks_total"] = disksTotal,
            ["disks_ssd"] = disksSsd,
            ["disks_hdd"] = disksHdd,
            ["health_min_pct"] = HwPowerShell.N(healthMin),
            ["smart_failed"] = smartFailed,
            ["temperature_max_c"] = HwPowerShell.N(tempMax),
            ["total_capacity_gb"] = HwPowerShell.N(totalCapacity),
        };
        return new JsonObject
        {
            ["disks"] = disksArray,
            ["storage_map"] = storageMap,
            ["smart_summary"] = smartSummary,
        };
    }
}
