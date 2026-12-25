using System.Globalization;
using System.Management;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using HwCollector.Core.Sensors;

namespace HwCollector.Core.Providers;

internal static class PnpNames
{
    private static List<string>? _cache;
    private static readonly object Lock = new();

    public static List<string> All()
    {
        lock (Lock)
        {
            if (_cache is not null) { return _cache; }
            var list = new List<string>();
            try
            {
                foreach (var row in Wmi.Query(@"root\cimv2", "SELECT Name FROM Win32_PnPEntity"))
                {
                    var name = row.Text("Name");
                    if (name.Length > 0) { list.Add(name); }
                }
            }
            catch { }
            _cache = list;
            return list;
        }
    }
}

public sealed class NvidiaSmiEntry
{
    public double? Index { get; init; }
    public string Name { get; init; } = "";
    public string? Serial { get; init; }
    public string? Uuid { get; init; }
    public string PciDeviceId { get; init; } = "";
    public string PciSubDevice { get; init; } = "";
    public double? MemoryTotalMb { get; init; }
    public string DriverVersion { get; init; } = "";
    public string? VbiosVersion { get; init; }
    public double? TemperatureC { get; init; }
    public double? LoadPct { get; init; }
    public double? MemoryUsedMb { get; init; }
    public double? FanSpeedPct { get; init; }
    public double? PowerW { get; init; }
}

public sealed class DiskPerf
{
    public double? LoadPct { get; set; }
    public double? ReadBps { get; set; }
    public double? WriteBps { get; set; }
    public double? Queue { get; init; }

    public DiskPerf(double? loadPct, double? readBps, double? writeBps, double? queue)
    {
        LoadPct = loadPct;
        ReadBps = readBps;
        WriteBps = writeBps;
        Queue = queue;
    }
}

public static class HardwareProviders
{
    private static readonly Dictionary<string, string> PciVendors = new(StringComparer.OrdinalIgnoreCase)
    {
        ["10DE"] = "NVIDIA", ["1002"] = "AMD", ["8086"] = "Intel", ["1AF4"] = "Red Hat",
        ["1A03"] = "ASPEED", ["15AD"] = "VMware", ["80EE"] = "VirtualBox", ["1234"] = "QEMU",
        ["102B"] = "Matrox", ["13B5"] = "ARM",
    };

    private static readonly Dictionary<string, string> BoardPartners = new(StringComparer.OrdinalIgnoreCase)
    {
        ["1043"] = "ASUS", ["1462"] = "MSI", ["1458"] = "Gigabyte", ["3842"] = "EVGA",
        ["19DA"] = "Zotac", ["196E"] = "PNY", ["10B0"] = "Gainward", ["1B4C"] = "Galax",
        ["1682"] = "XFX", ["1EAE"] = "Sapphire", ["1DA2"] = "PowerColor", ["148C"] = "PowerColor",
        ["1787"] = "ASRock", ["1569"] = "Palit", ["1ACC"] = "PNY", ["1028"] = "Dell",
        ["103C"] = "HP", ["17AA"] = "Lenovo", ["104D"] = "Sony", ["106B"] = "Apple",
    };

    // Generic (non-vendor) display drivers ship with Windows itself. The device
    // name is localized, so classification relies on the signed-driver INF and
    // provider first and only then on a name pattern (English + Russian).
    private static readonly HashSet<string> GenericDisplayInfs = new(StringComparer.OrdinalIgnoreCase)
    {
        "display.inf", "basicdisplay.inf", "vga.inf", "vgasave.inf",
    };

    private static readonly Regex GenericDisplayName = new(
        "Microsoft Basic Display|Basic Display Adapter|Standard VGA|Базовый видеоадаптер|Базовый адаптер дисплея|Стандартный VGA",
        RegexOptions.IgnoreCase);

    private static readonly Regex RemoteDisplayName = new(
        "Remote Display|Parsec|Citrix|VMware SVGA|VirtualBox|Hyper-V|Virtual Display|Удаленн\\w* отображени",
        RegexOptions.IgnoreCase);

    private sealed record DisplayDriver(string Provider, string Inf);

    /// <summary>
    /// Signed display drivers by device id. Lets the collector tell a vendor GPU
    /// driver apart from the in-box Microsoft basic/remote one without relying
    /// on the localized device name.
    /// </summary>
    private static Dictionary<string, DisplayDriver> GetDisplayDrivers()
    {
        var map = new Dictionary<string, DisplayDriver>(StringComparer.OrdinalIgnoreCase);
        try
        {
            foreach (var row in Wmi.Query(@"root\cimv2",
                "SELECT DeviceID, DriverProviderName, InfName FROM Win32_PnPSignedDriver WHERE DeviceClass='DISPLAY'"))
            {
                var deviceId = row.Text("DeviceID");
                if (deviceId.Length == 0) { continue; }
                map[deviceId] = new DisplayDriver(row.Text("DriverProviderName"), row.Text("InfName"));
            }
        }
        catch { }
        return map;
    }

    /// <summary>
    /// "vendor" - a real GPU driver; "basic" - in-box Microsoft basic display
    /// driver (no vendor driver installed); "remote" - virtual/RDP adapter.
    /// </summary>
    private static string ClassifyDisplayDriver(string name, string pnp, DisplayDriver? driver)
    {
        var inf = driver?.Inf ?? string.Empty;
        var provider = driver?.Provider ?? string.Empty;
        if (RemoteDisplayName.IsMatch(name) ||
            inf.Equals("rdpidd.inf", StringComparison.OrdinalIgnoreCase) ||
            inf.Equals("indirectkmd.inf", StringComparison.OrdinalIgnoreCase) ||
            pnp.StartsWith(@"SWD\REMOTEDISPLAYENUM", StringComparison.OrdinalIgnoreCase))
        {
            return "remote";
        }
        if (GenericDisplayInfs.Contains(inf)) { return "basic"; }
        if (GenericDisplayName.IsMatch(name)) { return "basic"; }
        if (provider.Equals("Microsoft", StringComparison.OrdinalIgnoreCase) && inf.Length > 0) { return "basic"; }
        if (inf.Length > 0) { return "vendor"; }
        return "unknown";
    }

    /// <summary>Language-independent name used for hashing.</summary>
    private static string CanonicalGpuName(string name, string driverKind)
    {
        return driverKind == "basic" ? "Microsoft Basic Display Adapter" : name;
    }

    private static string? PciVendorName(string? vendorId)
    {
        if (string.IsNullOrEmpty(vendorId)) { return null; }
        return PciVendors.TryGetValue(vendorId, out var name) ? name : null;
    }

    private static string? BoardPartnerName(string? vendorId)
    {
        if (string.IsNullOrEmpty(vendorId)) { return null; }
        return BoardPartners.TryGetValue(vendorId, out var name) ? name : null;
    }

    private static string? VramType(string? name, string? vendor)
    {
        if (string.IsNullOrWhiteSpace(name)) { return null; }
        var n = name.ToUpperInvariant();
        if (string.Equals(vendor, "NVIDIA", StringComparison.OrdinalIgnoreCase))
        {
            if (Regex.IsMatch(n, @"RTX\s*40(60|4050)")) { return "GDDR6"; }
            if (Regex.IsMatch(n, @"RTX\s*(4090|4080|4070|4060)")) { return "GDDR6X"; }
            if (Regex.IsMatch(n, @"RTX\s*30(90|80|70\s*TI)")) { return "GDDR6X"; }
            if (Regex.IsMatch(n, @"RTX\s*30(70|60|50)")) { return "GDDR6"; }
            if (Regex.IsMatch(n, @"RTX\s*20|GTX\s*16")) { return "GDDR6"; }
            if (Regex.IsMatch(n, @"GTX\s*10(80|70)|GTX\s*1080")) { return "GDDR5X"; }
            if (Regex.IsMatch(n, @"GTX|QUADRO|TESLA")) { return "GDDR5"; }
        }
        if (string.Equals(vendor, "AMD", StringComparison.OrdinalIgnoreCase))
        {
            if (Regex.IsMatch(n, @"RX\s*7[0-9]{3}|RX\s*6[0-9]{3}|RX\s*5[0-9]{3}")) { return "GDDR6"; }
            if (Regex.IsMatch(n, @"RADEON\s*VII|VEGA")) { return "HBM2"; }
            if (Regex.IsMatch(n, @"FURY|R9\s*FURY")) { return "HBM"; }
            if (Regex.IsMatch(n, @"RX\s*[4-5][0-9]{2}")) { return "GDDR5"; }
        }
        if (string.Equals(vendor, "Intel", StringComparison.OrdinalIgnoreCase))
        {
            if (Regex.IsMatch(n, @"ARC")) { return "GDDR6"; }
            if (Regex.IsMatch(n, @"GRAPHICS")) { return "Shared"; }
        }
        return null;
    }

    private static List<NvidiaSmiEntry> GetNvidiaSmiData(string? nvidiaSmiPath)
    {
        string? exe = null;
        if (!string.IsNullOrEmpty(nvidiaSmiPath) && File.Exists(nvidiaSmiPath)) { exe = nvidiaSmiPath; }
        if (exe is null && File.Exists(@"C:\Windows\System32\nvidia-smi.exe")) { exe = @"C:\Windows\System32\nvidia-smi.exe"; }
        if (exe is null) { return []; }
        const string fields = "index,name,serial,uuid,pci.device_id,pci.sub_device_id,memory.total,driver_version,vbios_version,temperature.gpu,utilization.gpu,memory.used,fan.speed,power.draw";
        try
        {
            var run = HwPowerShell.InvokeProcess(exe, new[] { "--query-gpu=" + fields, "--format=csv,noheader,nounits" }, 20);
            if (run.ExitCode != 0 && string.IsNullOrWhiteSpace(run.StdOut)) { return []; }
            var list = new List<NvidiaSmiEntry>();
            foreach (var line in Regex.Split(run.StdOut, "\r?\n"))
            {
                if (string.IsNullOrWhiteSpace(line)) { continue; }
                var parts = line.Split(',');
                if (parts.Length < 8) { continue; }
                string Part(int i) => i < parts.Length ? parts[i].Trim() : "";
                double? Num(int i) => HwPowerShell.ToDouble(Part(i));
                list.Add(new NvidiaSmiEntry
                {
                    Index = Num(0),
                    Name = Part(1),
                    Serial = HwPowerShell.RealString(Part(2)),
                    Uuid = HwPowerShell.RealString(Part(3)),
                    PciDeviceId = Part(4),
                    PciSubDevice = Part(5),
                    MemoryTotalMb = Num(6),
                    DriverVersion = Part(7),
                    VbiosVersion = parts.Length > 8 ? HwPowerShell.RealString(Part(8)) : null,
                    TemperatureC = parts.Length > 9 ? Num(9) : null,
                    LoadPct = parts.Length > 10 ? Num(10) : null,
                    MemoryUsedMb = parts.Length > 11 ? Num(11) : null,
                    FanSpeedPct = parts.Length > 12 ? Num(12) : null,
                    PowerW = parts.Length > 13 ? Num(13) : null,
                });
            }
            return list;
        }
        catch
        {
            return [];
        }
    }

    public static JsonObject GetGpuInfo(LhmSnapshot? sensors, string? nvidiaSmiPath)
    {
        var gpus = new JsonArray();
        var gpuMap = new JsonObject();
        List<WmiRow> controllers;
        try
        {
            controllers = Wmi.Query(@"root\cimv2",
                "SELECT Name, PNPDeviceID, AdapterCompatibility, AdapterRAM, DriverVersion, DriverDate FROM Win32_VideoController");
        }
        catch (Exception ex)
        {
            // An empty list without a reason is indistinguishable from "no GPU".
            return new JsonObject
            {
                ["count"] = 0,
                ["gpus"] = gpus,
                ["gpu_map"] = gpuMap,
                ["driver_state"] = "unknown",
                ["vendor_driver_count"] = 0,
                ["basic_driver_count"] = 0,
                ["error"] = ex.Message,
            };
        }
        var drivers = GetDisplayDrivers();

        var nvidia = GetNvidiaSmiData(nvidiaSmiPath);
        var lhmGpus = new List<LhmHardwareRecord>();
        if (sensors is { Available: true })
        {
            lhmGpus = sensors.Hardware.Where(h => Regex.IsMatch(h.Type, "^Gpu", RegexOptions.IgnoreCase)).ToList();
        }
        var usedLhmNames = new List<string>();
        var index = 0;
        var vendorDriverCount = 0;
        var basicDriverCount = 0;
        foreach (var controller in controllers)
        {
            var name = HwPowerShell.RealString(controller.Text("Name"));
            if (name is null) { continue; }
            var pnp = controller.Text("PNPDeviceID");
            var driver = drivers.TryGetValue(pnp, out var found) ? found : null;
            var driverKind = ClassifyDisplayDriver(name, pnp, driver);
            // Remote/virtual adapters are not hardware. Adapters on the in-box
            // Microsoft driver stay visible, so "no vendor driver installed" is
            // distinguishable from "no display adapter at all".
            if (driverKind == "remote") { continue; }
            if (driverKind == "vendor") { vendorDriverCount++; }
            else if (driverKind == "basic") { basicDriverCount++; }
            string? vendorId = null, deviceId = null, subVendor = null, subDevice = null;
            var pnpMatch = Regex.Match(pnp, "VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})&SUBSYS_([0-9A-F]{8})", RegexOptions.IgnoreCase);
            if (pnpMatch.Success)
            {
                vendorId = pnpMatch.Groups[1].Value;
                deviceId = pnpMatch.Groups[2].Value;
                var subsys = pnpMatch.Groups[3].Value;
                subDevice = subsys.Substring(0, 4);
                subVendor = subsys.Substring(4, 4);
            }
            var vendor = PciVendorName(vendorId);
            if (vendor is null)
            {
                if (Regex.IsMatch(name, "NVIDIA", RegexOptions.IgnoreCase)) { vendor = "NVIDIA"; }
                else if (Regex.IsMatch(name, "AMD|Radeon", RegexOptions.IgnoreCase)) { vendor = "AMD"; }
                else if (Regex.IsMatch(name, "Intel", RegexOptions.IgnoreCase)) { vendor = "Intel"; }
            }

            NvidiaSmiEntry? smi = null;
            if (nvidia.Count > 0)
            {
                smi = nvidia.FirstOrDefault(n => string.Equals(n.Name, name, StringComparison.OrdinalIgnoreCase));
                if (smi is null && index < nvidia.Count) { smi = nvidia[index]; }
            }

            LhmHardwareRecord? lhm = null;
            foreach (var candidate in lhmGpus)
            {
                if (usedLhmNames.Contains(candidate.Name, StringComparer.OrdinalIgnoreCase)) { continue; }
                if (string.Equals(candidate.Name, name, StringComparison.OrdinalIgnoreCase) ||
                    name.Contains(candidate.Name, StringComparison.OrdinalIgnoreCase) ||
                    candidate.Name.Contains(name, StringComparison.OrdinalIgnoreCase))
                {
                    lhm = candidate;
                    break;
                }
            }
            if (lhm is null && lhmGpus.Count > index)
            {
                var candidate = lhmGpus[index];
                if (!usedLhmNames.Contains(candidate.Name, StringComparer.OrdinalIgnoreCase)) { lhm = candidate; }
            }
            if (lhm is not null) { usedLhmNames.Add(lhm.Name); }
            string? lhmHardwareType = lhm?.Type;

            double? vramTotal = null, vramUsed = null;
            double? load = null, temperature = null, hotspot = null, memoryTemp = null;
            double? fanPct = null, fanRpm = null, power = null;
            if (sensors is { Available: true } && lhm is not null && lhmHardwareType is not null)
            {
                var hwTypes = new[] { lhmHardwareType };
                vramTotal = LhmProvider.GetSensorValue(sensors, hwTypes, "SmallData", "^GPU Memory Total$");
                vramUsed = LhmProvider.GetSensorValue(sensors, hwTypes, "SmallData", "^GPU Memory Used$");
                if (vramUsed is null) { vramUsed = LhmProvider.GetSensorValue(sensors, hwTypes, "SmallData", "^D3D Dedicated Memory Used$"); }
                load = LhmProvider.GetSensorValue(sensors, hwTypes, "Load", "^GPU Core$");
                temperature = LhmProvider.GetSensorValue(sensors, hwTypes, "Temperature", "^GPU Core$");
                hotspot = LhmProvider.GetSensorValue(sensors, hwTypes, "Temperature", "^GPU Hot Spot$");
                memoryTemp = LhmProvider.GetSensorValue(sensors, hwTypes, "Temperature", "^GPU Memory Junction$");
                fanPct = LhmProvider.GetSensorValue(sensors, hwTypes, "Control", "^GPU Fan 1$");
                fanRpm = LhmProvider.GetSensorValue(sensors, hwTypes, "Fan", "^GPU Fan", null, true);
                power = LhmProvider.GetSensorValue(sensors, hwTypes, "Power", "^GPU Package$");
            }
            if (vramTotal is null && smi is not null && smi.MemoryTotalMb is not null && smi.MemoryTotalMb.Value != 0)
            {
                vramTotal = smi.MemoryTotalMb;
            }
            if (vramTotal is null)
            {
                var adapterRam = controller.Num("AdapterRAM");
                if (adapterRam is not null && adapterRam.Value != 0)
                {
                    var adapterRamValue = (double)adapterRam.Value;
                    if (adapterRamValue > 0) { vramTotal = HwPowerShell.Round(adapterRamValue / 1048576.0, 0); }
                }
            }
            if (vramUsed is null && smi is not null && smi.MemoryUsedMb is not null && smi.MemoryUsedMb.Value != 0) { vramUsed = smi.MemoryUsedMb; }
            if (load is null && smi is not null && smi.LoadPct is not null && smi.LoadPct.Value != 0) { load = smi.LoadPct; }
            if (temperature is null && smi is not null && smi.TemperatureC is not null && smi.TemperatureC.Value != 0) { temperature = smi.TemperatureC; }
            if (fanPct is null && smi is not null && smi.FanSpeedPct is not null && smi.FanSpeedPct.Value != 0) { fanPct = smi.FanSpeedPct; }
            if (power is null && smi is not null && smi.PowerW is not null && smi.PowerW.Value != 0) { power = smi.PowerW; }

            double? vramPct = null;
            if (vramTotal is not null && vramTotal.Value != 0 && vramUsed is not null && vramUsed.Value != 0 && vramTotal.Value > 0)
            {
                vramPct = HwPowerShell.Round((vramUsed.Value / vramTotal.Value) * 100, 2);
            }

            string? driverDate = null;
            var driverDateRaw = controller.Text("DriverDate");
            if (!string.IsNullOrEmpty(driverDateRaw))
            {
                try
                {
                    driverDate = ManagementDateTimeConverter.ToDateTime(driverDateRaw).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                }
                catch { }
            }
            string? driverVersion = null;
            if (smi is not null && !string.IsNullOrEmpty(smi.DriverVersion)) { driverVersion = smi.DriverVersion; }
            if (driverVersion is null) { driverVersion = HwPowerShell.RealString(controller.Text("DriverVersion")); }

            var gpu = new JsonObject
            {
                ["id"] = "gpu" + index,
                ["index"] = index,
                ["name"] = name,
                ["vendor"] = HwPowerShell.S(vendor),
                ["manufacturer"] = HwPowerShell.S(vendor ?? HwPowerShell.RealString(controller.Text("AdapterCompatibility"))),
                ["board_partner"] = HwPowerShell.S(BoardPartnerName(subVendor)),
                ["pn"] = vendorId is not null && deviceId is not null
                    ? $"{vendorId}:{deviceId}-{(subVendor ?? "0000")}:{(subDevice ?? "0000")}"
                    : null,
                ["pn_source"] = vendorId is not null && deviceId is not null ? "pci_ids" : null,
                ["serial_number"] = HwPowerShell.S(smi?.Serial),
                ["uuid"] = HwPowerShell.S(smi?.Uuid),
                ["pnp_device_id"] = HwPowerShell.S(string.IsNullOrEmpty(pnp) ? null : pnp),
                ["vram_total_mb"] = HwPowerShell.N(HwPowerShell.Round(vramTotal, 0)),
                ["vram_used_mb"] = HwPowerShell.N(HwPowerShell.Round(vramUsed, 0)),
                ["vram_used_pct"] = HwPowerShell.N(vramPct),
                ["vram_type"] = HwPowerShell.S(VramType(name, vendor)),
                ["driver_version"] = HwPowerShell.S(driverVersion),
                ["driver_version_windows"] = HwPowerShell.S(HwPowerShell.RealString(controller.Text("DriverVersion"))),
                ["driver_date"] = HwPowerShell.S(driverDate),
                ["vbios_version"] = HwPowerShell.S(smi?.VbiosVersion),
                ["load_pct"] = HwPowerShell.N(HwPowerShell.Round(load, 2)),
                ["temperature_c"] = LhmProvider.IsPlausibleTemperature(temperature) ? HwPowerShell.N(HwPowerShell.Round(temperature, 1)) : null,
                ["hotspot_c"] = LhmProvider.IsPlausibleTemperature(hotspot) ? HwPowerShell.N(HwPowerShell.Round(hotspot, 1)) : null,
                ["memory_temp_c"] = LhmProvider.IsPlausibleTemperature(memoryTemp) ? HwPowerShell.N(HwPowerShell.Round(memoryTemp, 1)) : null,
                ["fan_speed_pct"] = HwPowerShell.N(HwPowerShell.Round(fanPct, 0)),
                ["fan_speed_rpm"] = HwPowerShell.N(HwPowerShell.Round(fanRpm, 0)),
                ["power_w"] = HwPowerShell.N(HwPowerShell.Round(power, 2)),
                ["virtual"] = Regex.IsMatch(name, "Virtual|VMware|Hyper-V|Parsec", RegexOptions.IgnoreCase),
                // Driver state: "vendor" = real GPU driver, "basic" = in-box
                // Microsoft basic display driver, "unknown" = driver not found.
                ["driver_kind"] = driverKind,
                ["basic_driver"] = driverKind == "basic",
                ["driver_provider"] = HwPowerShell.S(HwPowerShell.RealString(driver?.Provider)),
                ["driver_inf"] = HwPowerShell.S(HwPowerShell.RealString(driver?.Inf)),
                ["name_canonical"] = CanonicalGpuName(name, driverKind),
            };
            gpus.Add(gpu);
            gpuMap["gpu" + index] = gpu.DeepClone();
            index++;
        }
        // Summary flag: "vendor" only when every adapter has a vendor driver,
        // "basic" when at least one adapter runs on the in-box driver.
        var driverState = gpus.Count == 0
            ? "none"
            : basicDriverCount > 0 ? "basic" : vendorDriverCount > 0 ? "vendor" : "unknown";
        return new JsonObject
        {
            ["count"] = gpus.Count,
            ["gpus"] = gpus,
            ["gpu_map"] = gpuMap,
            ["driver_state"] = driverState,
            ["vendor_driver_count"] = vendorDriverCount,
            ["basic_driver_count"] = basicDriverCount,
        };
    }

    public static JsonObject GetCoolingInfo(LhmSnapshot? sensors, int maxFanRpm, JsonObject? platform)
    {
        var platformKind = HwPowerShell.JsonString(platform?["kind"]);
        var laptopLike = platformKind is not null && (
            string.Equals(platformKind, "laptop", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(platformKind, "thin_client", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(platformKind, "mini_pc", StringComparison.OrdinalIgnoreCase));

        int? cpuFanRpm = null; var cpuFanPresent = false;
        int? pumpRpm = null; var pumpPresent = false;
        var pumpSensorSeen = false;
        var caseFansRpm = new List<int>();
        var liquidDevices = new List<string>();
        var fans = new JsonArray();
        var fansImplausible = new JsonArray();
        var fanMap = new JsonObject();

        const string aioPattern = "NZXT|Kraken|Corsair iCUE|Hydro Series|Arctic Liquid|Liquid Freezer|Thermaltake Water|Water 3.0|DeepCool (LT|LS|LE|Mystique)|MAG CORELIQUID|Galahad|Ryujin|ROG Strix LC|MasterLiquid|EK-|AIO|H150i|H115i|H100i|H60|H170i|Silent Loop|Pure Loop|Floe|Liqmax|Enermax";
        foreach (var name in PnpNames.All())
        {
            if (Regex.IsMatch(name, aioPattern, RegexOptions.IgnoreCase) && !liquidDevices.Contains(name)) { liquidDevices.Add(name); }
        }

        if (sensors is { Available: true })
        {
            var fanSensors = sensors.Sensors
                .Where(s => string.Equals(s.SensorType, "Fan", StringComparison.OrdinalIgnoreCase) &&
                            Regex.IsMatch(s.HardwareType, "Motherboard|SuperIO|EmbeddedController", RegexOptions.IgnoreCase))
                .ToList();
            var controlSensors = sensors.Sensors
                .Where(s => string.Equals(s.SensorType, "Control", StringComparison.OrdinalIgnoreCase) &&
                            Regex.IsMatch(s.HardwareType, "Motherboard|SuperIO|EmbeddedController", RegexOptions.IgnoreCase))
                .ToList();
            var usedIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var fanIndex = 0;
            foreach (var sensor in fanSensors)
            {
                fanIndex++;
                var rawRpm = sensor.Value;
                var plausible = rawRpm >= 0 && rawRpm <= maxFanRpm;
                int? rpm = plausible ? (int)Math.Round(rawRpm, MidpointRounding.ToEven) : null;
                var type = "case";
                if (Regex.IsMatch(sensor.Name, "cpu.*fan|fan.*cpu", RegexOptions.IgnoreCase)) { type = "cpu"; }
                else if (Regex.IsMatch(sensor.Name, "pump|aio|water", RegexOptions.IgnoreCase)) { type = "pump"; }
                else if (laptopLike && Regex.IsMatch(sensor.Name, @"^(fan|fan\s*#?\d+|system|cooling fan|processor fan)$", RegexOptions.IgnoreCase)) { type = "cpu"; }
                var control = controlSensors.FirstOrDefault(c =>
                    string.Equals(c.Name, sensor.Name, StringComparison.OrdinalIgnoreCase) &&
                    string.Equals(c.HardwareName, sensor.HardwareName, StringComparison.OrdinalIgnoreCase));
                var id = HwPowerShell.SafeId(sensor.Name, "fan_" + fanIndex);
                if (usedIds.Contains(id)) { id = id + "_" + fanIndex; }
                usedIds.Add(id);
                var fan = new JsonObject
                {
                    ["id"] = id,
                    ["name"] = sensor.Name,
                    ["type"] = type,
                    ["rpm"] = HwPowerShell.N(rpm),
                    ["raw_rpm"] = HwPowerShell.N(HwPowerShell.Round(rawRpm, 0)),
                    ["plausible"] = plausible,
                    ["control_pct"] = control is not null ? HwPowerShell.N(HwPowerShell.Round(control.Value, 0)) : null,
                    ["running"] = rpm is not null && rpm.Value > 0,
                };
                if (!plausible)
                {
                    fansImplausible.Add(sensor.Name);
                    continue;
                }
                fans.Add(fan);
                fanMap[id] = fan.DeepClone();
                if (type == "cpu" && rpm is not null)
                {
                    cpuFanPresent = true;
                    if (cpuFanRpm is null) { cpuFanRpm = rpm; }
                }
                if (type == "pump")
                {
                    pumpSensorSeen = true;
                    if (rpm is not null && rpm.Value > 0)
                    {
                        pumpPresent = true;
                        if (pumpRpm is null || rpm.Value > pumpRpm.Value) { pumpRpm = rpm; }
                    }
                }
                if (type == "case" && rpm is not null) { caseFansRpm.Add(rpm.Value); }
            }
        }
        var caseFansRunning = caseFansRpm.Count(v => v > 0);
        if (liquidDevices.Count > 0 && pumpSensorSeen) { pumpPresent = true; }
        var pumpRunning = pumpRpm is not null && pumpRpm.Value > 200;
        var liquidPresent = false;
        var liquidStatus = "not_detected";
        var liquidConfidence = "none";
        if (liquidDevices.Count > 0 || pumpRunning)
        {
            liquidPresent = true;
            liquidStatus = pumpRunning ? "ok" : "stopped";
            liquidConfidence = liquidDevices.Count > 0 || pumpRunning ? "high" : "medium";
        }
        else if (pumpPresent)
        {
            liquidConfidence = "medium";
        }

        var caseFansRpmArray = new JsonArray();
        foreach (var value in caseFansRpm) { caseFansRpmArray.Add(value); }
        var devicesArray = new JsonArray();
        foreach (var value in liquidDevices) { devicesArray.Add(value); }

        return new JsonObject
        {
            ["cpu_fan_rpm"] = HwPowerShell.N(cpuFanRpm),
            ["cpu_fan_present"] = cpuFanPresent,
            ["pump_rpm"] = HwPowerShell.N(pumpRpm),
            ["pump_present"] = pumpPresent,
            ["case_fans_rpm"] = caseFansRpmArray,
            ["case_fans_running"] = caseFansRunning,
            ["liquid_cooling_present"] = liquidPresent,
            ["liquid_cooling_status"] = liquidStatus,
            ["liquid_cooling_devices"] = devicesArray,
            ["liquid_cooling_confidence"] = liquidConfidence,
            ["fans"] = fans,
            ["fans_implausible"] = fansImplausible,
            ["fan_map"] = fanMap,
        };
    }

    public static JsonObject GetTemperatureInfo(LhmSnapshot? sensors, JsonObject? cpu, JsonObject? gpus, JsonObject? storage)
    {
        var result = new JsonObject
        {
            ["cpu_package_c"] = cpu?["temperature_c"]?.DeepClone(),
            ["cpu_core_max_c"] = cpu?["temperature_max_core_c"]?.DeepClone(),
            ["gpu_core_c"] = null,
            ["gpu_hotspot_c"] = null,
            ["gpu_memory_c"] = null,
            ["vrm_c"] = null,
            ["chipset_c"] = null,
            ["motherboard_c"] = null,
            ["cpu_socket_c"] = null,
            ["storage_max_c"] = null,
        };
        var firstGpu = (gpus?["gpus"] as JsonArray)?.FirstOrDefault();
        if (firstGpu is not null)
        {
            result["gpu_core_c"] = firstGpu["temperature_c"]?.DeepClone();
            result["gpu_hotspot_c"] = firstGpu["hotspot_c"]?.DeepClone();
            result["gpu_memory_c"] = firstGpu["memory_temp_c"]?.DeepClone();
        }
        var diskTemps = new List<double>();
        if (storage?["disks"] is JsonArray disks)
        {
            foreach (var disk in disks)
            {
                var value = HwPowerShell.JsonDouble(disk?["temperature_c"]);
                if (value is not null) { diskTemps.Add(value.Value); }
            }
        }
        if (diskTemps.Count > 0) { result["storage_max_c"] = HwPowerShell.N((double?)diskTemps.Max()); }

        if (sensors is { Available: true })
        {
            var boardHardware = new[] { "Motherboard", "SuperIO", "EmbeddedController" };
            var vrm = LhmProvider.GetSensorValue(sensors, boardHardware, "Temperature", "VRM|MOS", null, true);
            var chipset = LhmProvider.GetSensorValue(sensors, boardHardware, "Temperature", "PCH|Chipset");
            var board = LhmProvider.GetSensorValue(sensors, boardHardware, "Temperature", "^System$|^Motherboard$");
            var socket = LhmProvider.GetSensorValue(sensors, boardHardware, "Temperature", "CPU Socket");
            if (LhmProvider.IsPlausibleTemperature(vrm)) { result["vrm_c"] = HwPowerShell.N(HwPowerShell.Round(vrm, 1)); }
            if (LhmProvider.IsPlausibleTemperature(chipset)) { result["chipset_c"] = HwPowerShell.N(HwPowerShell.Round(chipset, 1)); }
            if (LhmProvider.IsPlausibleTemperature(board)) { result["motherboard_c"] = HwPowerShell.N(HwPowerShell.Round(board, 1)); }
            if (LhmProvider.IsPlausibleTemperature(socket)) { result["cpu_socket_c"] = HwPowerShell.N(HwPowerShell.Round(socket, 1)); }
        }
        return result;
    }

    public static JsonObject GetVoltageInfo(LhmSnapshot? sensors)
    {
        var result = new JsonObject
        {
            ["cmos_battery_v"] = null,
            ["cpu_core_v"] = null,
            ["dimm_v"] = null,
            ["rail_12v_v"] = null,
            ["rail_5v_v"] = null,
            ["rail_3v3_v"] = null,
            ["source"] = null,
        };
        if (sensors is { Available: true })
        {
            var boardHardware = new[] { "Motherboard", "SuperIO", "EmbeddedController" };
            var cmos = LhmProvider.GetSensorValue(sensors, boardHardware, "Voltage", "CMOS|VBat|RTC|Battery");
            var vcpu = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Voltage", "^CPU Core$");
            var dimm = LhmProvider.GetSensorValue(sensors, boardHardware, "Voltage", "^DIMM$|DRAM");
            var v12 = LhmProvider.GetSensorValue(sensors, boardHardware, "Voltage", @"^\+?12V$");
            var v5 = LhmProvider.GetSensorValue(sensors, boardHardware, "Voltage", @"^\+?5V$");
            var v33 = LhmProvider.GetSensorValue(sensors, boardHardware, "Voltage", @"AVCC3|3V3|3\.3V");
            if (LhmProvider.IsPlausibleVoltage(cmos, 1.5, 4.0))
            {
                result["cmos_battery_v"] = HwPowerShell.N(HwPowerShell.Round(cmos, 3));
                result["source"] = "lhm";
            }
            if (LhmProvider.IsPlausibleVoltage(vcpu, 0.2, 2.0)) { result["cpu_core_v"] = HwPowerShell.N(HwPowerShell.Round(vcpu, 3)); }
            if (LhmProvider.IsPlausibleVoltage(dimm, 0.5, 2.5)) { result["dimm_v"] = HwPowerShell.N(HwPowerShell.Round(dimm, 3)); }
            if (LhmProvider.IsPlausibleVoltage(v12, 8, 16)) { result["rail_12v_v"] = HwPowerShell.N(HwPowerShell.Round(v12, 3)); }
            if (LhmProvider.IsPlausibleVoltage(v5, 3.5, 7)) { result["rail_5v_v"] = HwPowerShell.N(HwPowerShell.Round(v5, 3)); }
            if (LhmProvider.IsPlausibleVoltage(v33, 2.5, 4.5)) { result["rail_3v3_v"] = HwPowerShell.N(HwPowerShell.Round(v33, 3)); }
        }
        return result;
    }

    public static double? GetAcpiThermalTemperature()
    {
        try
        {
            var zones = Wmi.Query(@"root\wmi", "SELECT CurrentTemperature FROM MSAcpi_ThermalZoneTemperature");
            var temps = new List<double>();
            foreach (var zone in zones)
            {
                var raw = zone.Num("CurrentTemperature");
                if (raw is null) { continue; }
                var celsius = raw.Value / 10.0 - 273.15;
                if (celsius > -10 && celsius < 150) { temps.Add(celsius); }
            }
            if (temps.Count > 0) { return temps.Max(); }
        }
        catch { }
        return null;
    }

    public static Dictionary<int, DiskPerf> GetDiskPerformance()
    {
        var result = new Dictionary<int, DiskPerf>();
        try
        {
            var counters = Wmi.Query(@"root\cimv2",
                "SELECT Name, PercentDiskTime, DiskReadBytesPerSec, DiskWriteBytesPerSec, AvgDiskQueueLength FROM Win32_PerfFormattedData_PerfDisk_PhysicalDisk");
            foreach (var counter in counters)
            {
                var name = counter.Text("Name");
                if (name == "_Total") { continue; }
                var match = Regex.Match(name, @"^(\d+)(\s|$)");
                if (!match.Success) { continue; }
                var index = int.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
                var diskTime = counter.Num("PercentDiskTime");
                var readBps = counter.Num("DiskReadBytesPerSec");
                var writeBps = counter.Num("DiskWriteBytesPerSec");
                var queue = counter.Num("AvgDiskQueueLength");
                if (!result.TryGetValue(index, out var existing))
                {
                    result[index] = new DiskPerf(
                        diskTime is not null ? HwPowerShell.Round(Math.Min(100, Math.Max(0, diskTime.Value)), 2) : null,
                        readBps, writeBps, queue);
                }
                else
                {
                    if (diskTime is not null)
                    {
                        existing.LoadPct = HwPowerShell.Round(Math.Min(100, Math.Max(0, Math.Max(existing.LoadPct ?? 0, diskTime.Value))), 2);
                    }
                    existing.ReadBps = (existing.ReadBps ?? 0) + (readBps ?? 0);
                    existing.WriteBps = (existing.WriteBps ?? 0) + (writeBps ?? 0);
                }
            }
        }
        catch { }
        return result;
    }
}
