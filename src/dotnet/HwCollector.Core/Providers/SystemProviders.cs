using System.Globalization;
using System.Management;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using HwCollector.Core.Common;
using HwCollector.Core.Sensors;

namespace HwCollector.Core.Providers;

public static class SystemProviders
{
    public static JsonObject GetSystemInfo(JsonObject? smbios)
    {
        var result = new JsonObject
        {
            ["hostname"] = Environment.GetEnvironmentVariable("COMPUTERNAME"),
            ["manufacturer"] = null,
            ["model"] = null,
            ["serial_number"] = null,
            ["uuid"] = null,
            ["os_name"] = null,
            ["os_version"] = null,
            ["os_build"] = null,
            ["os_architecture"] = null,
            ["last_boot"] = null,
            ["is_admin"] = HwPowerShell.IsAdministrator(),
        };
        var os = Wmi.Query("root\\cimv2", "SELECT Caption, Version, BuildNumber, OSArchitecture, LastBootUpTime FROM Win32_OperatingSystem").FirstOrDefault();
        if (os is null) { throw new InvalidOperationException("Win32_OperatingSystem is not available."); }
        var computer = Wmi.Query("root\\cimv2", "SELECT Manufacturer, Model FROM Win32_ComputerSystem").FirstOrDefault();
        if (computer is null) { throw new InvalidOperationException("Win32_ComputerSystem is not available."); }
        var product = Wmi.TryQuery("root\\cimv2", "SELECT IdentifyingNumber, UUID FROM Win32_ComputerSystemProduct").FirstOrDefault();
        var bios = Wmi.TryQuery("root\\cimv2", "SELECT SerialNumber FROM Win32_BIOS").FirstOrDefault();

        result["os_name"] = HwPowerShell.S(HwPowerShell.RealString(os.Text("Caption")));
        result["os_version"] = HwPowerShell.S(HwPowerShell.RealString(os.Text("Version")));
        result["os_build"] = HwPowerShell.S(HwPowerShell.RealString(os.Text("BuildNumber")));
        result["os_architecture"] = HwPowerShell.S(HwPowerShell.RealString(os.Text("OSArchitecture")));
        var lastBootRaw = os.Text("LastBootUpTime");
        if (!string.IsNullOrEmpty(lastBootRaw))
        {
            try
            {
                var boot = ManagementDateTimeConverter.ToDateTime(lastBootRaw);
                result["last_boot"] = boot.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);
            }
            catch { }
        }

        var manufacturer = Prov.Real(Prov.Field(smbios, "system"), "manufacturer");
        if (manufacturer is null) { manufacturer = HwPowerShell.RealString(computer.Text("Manufacturer")); }
        result["manufacturer"] = HwPowerShell.S(manufacturer);

        var model = Prov.Real(Prov.Field(smbios, "system"), "product");
        if (model is null) { model = HwPowerShell.RealString(computer.Text("Model")); }
        result["model"] = HwPowerShell.S(model);

        var serial = Prov.Real(Prov.Field(smbios, "system"), "serial_number");
        if (serial is null && product is not null) { serial = HwPowerShell.RealString(product.Text("IdentifyingNumber")); }
        if (serial is null && bios is not null) { serial = HwPowerShell.RealString(bios.Text("SerialNumber")); }
        result["serial_number"] = HwPowerShell.S(serial);

        string? uuid = null;
        if (product is not null) { uuid = HwPowerShell.RealString(product.Text("UUID")); }
        if (uuid is null) { uuid = Prov.Real(Prov.Field(smbios, "system"), "uuid"); }
        result["uuid"] = HwPowerShell.S(uuid);
        return result;
    }

    public static JsonObject GetPlatformProfile(JsonObject? smbios, JsonObject? motherboard, JsonObject? system)
    {
        var reasons = new List<string>();
        int? chassisCode = null;
        string? chassisType = null;
        var chassisNode = Prov.Field(smbios, "chassis");
        if (chassisNode is not null)
        {
            var typeCodeNode = Prov.Field(chassisNode, "type_code");
            if (typeCodeNode is not null) { chassisCode = Prov.ToIntNode(typeCodeNode); }
            chassisType = Prov.Real(chassisNode, "type");
            if (chassisCode is not null) { reasons.Add($"chassis_code:{chassisCode.Value}"); }
        }
        var manufacturer = Prov.Real(system, "manufacturer");
        var model = Prov.Real(system, "model");
        var board = Prov.Real(motherboard, "product");
        var modelText = model ?? "";
        var chassisText = chassisType ?? "";
        var vendor = string.Join(' ', new[] { manufacturer, board }.Where(v => !string.IsNullOrEmpty(v)));

        var result = new JsonObject
        {
            ["kind"] = "unknown",
            ["confidence"] = "low",
            ["chassis_type"] = HwPowerShell.S(chassisType),
            ["chassis_code"] = HwPowerShell.N(chassisCode),
            ["manufacturer"] = HwPowerShell.S(manufacturer),
            ["model"] = HwPowerShell.S(model),
            ["board"] = HwPowerShell.S(board),
            ["reasons"] = null,
        };
        JsonObject Finish(string kind, string confidence, string? reason)
        {
            result["kind"] = kind;
            result["confidence"] = confidence;
            if (reason is not null) { reasons.Add(reason); }
            var array = new JsonArray();
            foreach (var item in reasons) { array.Add(item); }
            result["reasons"] = array;
            return result;
        }

        var thinVendor = Regex.IsMatch(vendor, @"\b(HP|Hewlett[- ]Packard|Dell|Wyse|Fujitsu|IGEL|Praim)\b", RegexOptions.IgnoreCase);
        if (thinVendor && Regex.IsMatch(modelText, @"(\bt\d{3}\b|thin\s*client|thinpro|wyse|futro|smart\s*client)", RegexOptions.IgnoreCase))
        {
            return Finish("thin_client", "high", "model_matches_thin_client");
        }

        var laptopCodes = new[] { 8, 9, 10, 14, 30, 31, 32 };
        var laptopChassis = chassisCode is not null && laptopCodes.Contains(chassisCode.Value);
        if (laptopChassis || Regex.IsMatch(modelText, @"(notebook|laptop|elitebook|probook|thinkpad|latitude|inspiron|vostro|folio|chromebook|ideapad|yoga|zenbook|vivobook|surface\s*(pro|book|laptop|go))", RegexOptions.IgnoreCase))
        {
            return Finish("laptop", laptopChassis ? "high" : "medium", "notebook_form_factor");
        }

        var miniCodes = new[] { 15, 35 };
        var miniChassis = chassisCode is not null && miniCodes.Contains(chassisCode.Value);
        if (miniChassis || Regex.IsMatch(chassisText, @"^(space-saving|mini pc|pizza box)$", RegexOptions.IgnoreCase) ||
            Regex.IsMatch(modelText, @"(\bNUC\b|mini\s*pc|nettop|optiplex\s*(micro|mff)|prodesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|elitedesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|thinkcentre\s*(tiny|m\d{3}[a-z]?))", RegexOptions.IgnoreCase))
        {
            return Finish("mini_pc", miniChassis ? "high" : "medium", "mini_pc_form_factor");
        }

        var serverCodes = new[] { 17, 22, 23, 28, 29 };
        var serverChassis = chassisCode is not null && serverCodes.Contains(chassisCode.Value);
        if (serverChassis || Regex.IsMatch(modelText, @"(poweredge|proliant|thinksystem|supermicro|primergy|storage\s*server)", RegexOptions.IgnoreCase))
        {
            return Finish("server", serverChassis ? "high" : "medium", "server_form_factor");
        }

        var desktopCodes = new[] { 3, 4, 6, 7, 13, 24 };
        var desktopChassis = chassisCode is not null && desktopCodes.Contains(chassisCode.Value);
        if (desktopChassis || Regex.IsMatch(chassisText, @"^(desktop|low profile desktop|mini tower|tower|all in one|sealed-case pc)$", RegexOptions.IgnoreCase))
        {
            return Finish("desktop", desktopChassis ? "high" : "medium", "desktop_form_factor");
        }

        return Finish("unknown", "low", null);
    }

    public static JsonObject GetCpuInfo(JsonObject? smbios, LhmSnapshot? sensors, double? acpiTemperature)
    {
        var result = new JsonObject
        {
            ["name"] = null,
            ["manufacturer"] = null,
            ["part_number"] = null,
            ["serial_number"] = null,
            ["processor_id"] = null,
            ["socket"] = null,
            ["cores"] = null,
            ["threads"] = null,
            ["base_clock_mhz"] = null,
            ["max_clock_mhz"] = null,
            ["current_clock_mhz"] = null,
            ["l2_cache_kb"] = null,
            ["l3_cache_kb"] = null,
            ["load_pct"] = null,
            ["temperature_c"] = null,
            ["temperature_max_core_c"] = null,
            ["power_w"] = null,
            ["voltage_v"] = null,
            ["source"] = null,
        };
        var processor = Wmi.Query("root\\cimv2", "SELECT Name, Manufacturer, SocketDesignation, ProcessorId, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed, L2CacheSize, L3CacheSize, LoadPercentage FROM Win32_Processor").FirstOrDefault();
        var smbiosCpu = (Prov.Field(smbios, "processors") as JsonArray)?.FirstOrDefault();

        var name = processor is not null ? HwPowerShell.RealString(processor.Text("Name")) : null;
        if (name is null && smbiosCpu is not null) { name = Prov.Real(smbiosCpu, "version"); }
        var wmiManufacturer = processor is not null ? HwPowerShell.RealString(processor.Text("Manufacturer")) : null;
        string? manufacturer = null;
        if (wmiManufacturer is not null && Regex.IsMatch(wmiManufacturer, "GenuineIntel", RegexOptions.IgnoreCase)) { manufacturer = "Intel"; }
        else if (wmiManufacturer is not null && Regex.IsMatch(wmiManufacturer, "AuthenticAMD", RegexOptions.IgnoreCase)) { manufacturer = "AMD"; }
        else if (!string.IsNullOrEmpty(wmiManufacturer)) { manufacturer = wmiManufacturer; }
        else if (smbiosCpu is not null) { manufacturer = Prov.Real(smbiosCpu, "manufacturer"); }

        string? partNumber = null, serialNumber = null, socket = null;
        if (smbiosCpu is not null)
        {
            partNumber = Prov.Real(smbiosCpu, "part_number");
            serialNumber = Prov.Real(smbiosCpu, "serial_number");
            socket = Prov.Real(smbiosCpu, "socket");
        }
        if (socket is null && processor is not null) { socket = HwPowerShell.RealString(processor.Text("SocketDesignation")); }
        var processorId = processor is not null ? HwPowerShell.RealString(processor.Text("ProcessorId")) : null;
        int? cores = processor?.Int("NumberOfCores");
        int? threads = processor?.Int("NumberOfLogicalProcessors");
        if (cores is null && smbiosCpu is not null) { cores = Prov.Int(smbiosCpu, "cores"); }
        if (threads is null && smbiosCpu is not null) { threads = Prov.Int(smbiosCpu, "threads"); }
        int? baseClock = null;
        if (processor is not null)
        {
            var maxClock = processor.Num("MaxClockSpeed");
            if (maxClock is not null && maxClock.Value != 0) { baseClock = (int)Math.Round(maxClock.Value, MidpointRounding.ToEven); }
        }
        int? maxClockMhz = null;
        if (smbiosCpu is not null)
        {
            var smbiosMax = Prov.Int(smbiosCpu, "max_speed_mhz");
            if (smbiosMax is not null && smbiosMax.Value != 0 && smbiosMax.Value <= 7000) { maxClockMhz = smbiosMax; }
        }
        int? l2Cache = null;
        if (processor is not null)
        {
            var l2 = processor.Int("L2CacheSize");
            if (l2 is not null && l2.Value != 0) { l2Cache = l2; }
        }
        int? l3Cache = null;
        if (processor is not null)
        {
            var l3 = processor.Int("L3CacheSize");
            if (l3 is not null && l3.Value != 0) { l3Cache = l3; }
        }

        double? load = null, temperature = null, coreMax = null, power = null, voltage = null, clock = null;
        if (sensors is { Available: true })
        {
            load = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Load", "^CPU Total$");
            if (load is null) { load = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Load", "^CPU Core Max$"); }
            temperature = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Temperature", "^CPU Package$");
            if (temperature is null) { temperature = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Temperature", "^Core Max$"); }
            coreMax = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Temperature", "^Core Max$");
            if (coreMax is null) { coreMax = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Temperature", "^P-Core|^E-Core|^CPU Core", null, true); }
            power = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Power", "^CPU Package$");
            voltage = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Voltage", "^CPU Core$");
            clock = LhmProvider.GetSensorValue(sensors, new[] { "Cpu" }, "Clock", "^P-Core|^E-Core|^CPU Core", null, true);
        }
        double? temperatureC = null, temperatureMaxCoreC = null, powerW = null, voltageV = null, currentClockMhz = null;
        if (temperature is not null && LhmProvider.IsPlausibleTemperature(temperature.Value)) { temperatureC = HwPowerShell.Round(temperature.Value, 1); }
        if (coreMax is not null && LhmProvider.IsPlausibleTemperature(coreMax.Value)) { temperatureMaxCoreC = HwPowerShell.Round(coreMax.Value, 1); }
        if (power is not null) { powerW = HwPowerShell.Round(power.Value, 2); }
        if (voltage is not null && LhmProvider.IsPlausibleVoltage(voltage.Value, 0.2, 2.0)) { voltageV = HwPowerShell.Round(voltage.Value, 3); }
        if (clock is not null) { currentClockMhz = HwPowerShell.Round(clock.Value, 0); }

        if (load is null && processor is not null)
        {
            var wmiLoad = processor.Num("LoadPercentage");
            if (wmiLoad is not null) { load = wmiLoad; }
        }
        if (load is null)
        {
            try
            {
                var counter = Wmi.Query("root\\cimv2", "SELECT PercentProcessorTime FROM Win32_PerfFormattedData_PerfOS_Processor WHERE Name='_Total'").FirstOrDefault();
                var counterLoad = counter?.Num("PercentProcessorTime");
                if (counterLoad is not null) { load = counterLoad; }
            }
            catch { }
        }
        double? loadPct = load is not null ? HwPowerShell.Round(load.Value, 2) : null;
        if (temperatureC is null && acpiTemperature is not null && acpiTemperature.Value != 0 && LhmProvider.IsPlausibleTemperature(acpiTemperature.Value))
        {
            temperatureC = HwPowerShell.Round(acpiTemperature.Value, 1);
        }
        if (currentClockMhz is null && processor is not null)
        {
            var currentClock = processor.Num("CurrentClockSpeed");
            if (currentClock is not null && currentClock.Value != 0) { currentClockMhz = HwPowerShell.Round(currentClock.Value, 0); }
        }

        result["name"] = HwPowerShell.S(name);
        result["manufacturer"] = HwPowerShell.S(manufacturer);
        result["part_number"] = HwPowerShell.S(partNumber);
        result["serial_number"] = HwPowerShell.S(serialNumber);
        result["processor_id"] = HwPowerShell.S(processorId);
        result["socket"] = HwPowerShell.S(socket);
        result["cores"] = HwPowerShell.N(cores);
        result["threads"] = HwPowerShell.N(threads);
        result["base_clock_mhz"] = HwPowerShell.N(baseClock);
        result["max_clock_mhz"] = HwPowerShell.N(maxClockMhz);
        result["current_clock_mhz"] = HwPowerShell.N(currentClockMhz);
        result["l2_cache_kb"] = HwPowerShell.N(l2Cache);
        result["l3_cache_kb"] = HwPowerShell.N(l3Cache);
        result["load_pct"] = HwPowerShell.N(loadPct);
        result["temperature_c"] = HwPowerShell.N(temperatureC);
        result["temperature_max_core_c"] = HwPowerShell.N(temperatureMaxCoreC);
        result["power_w"] = HwPowerShell.N(powerW);
        result["voltage_v"] = HwPowerShell.N(voltageV);
        var source = new JsonArray { "wmi" };
        if (smbiosCpu is not null) { source.Add("smbios"); }
        if (sensors is { Available: true }) { source.Add("lhm"); }
        result["source"] = source;
        return result;
    }

    public static string? MemoryTypeFromWmi(int code, int voltageMv = 0)
    {
        var map = new Dictionary<int, string>
        {
            [20] = "DDR", [21] = "DDR2", [22] = "DDR2 FB-DIMM", [23] = "DDR2 FB-DIMM", [24] = "DDR3",
            [25] = "FBD2", [26] = "DDR4", [27] = "LPDDR", [28] = "LPDDR2", [29] = "LPDDR3", [30] = "LPDDR4",
            [31] = "Logical non-volatile device", [32] = "HBM", [33] = "HBM2", [34] = "DDR5", [35] = "LPDDR5", [36] = "HBM3",
        };
        if (!map.TryGetValue(code, out var name)) { return null; }
        if (name == "DDR3" && voltageMv >= 1200 && voltageMv <= 1450) { return "DDR3L"; }
        return name;
    }

    public static JsonObject GetMemoryInfo(JsonObject? smbios, LhmSnapshot? sensors)
    {
        var result = new JsonObject
        {
            ["total_gb"] = null,
            ["used_gb"] = null,
            ["free_gb"] = null,
            ["used_pct"] = null,
            ["type"] = null,
            ["speed_mts"] = null,
            ["voltage_v"] = null,
            ["slots_total"] = null,
            ["slots_used"] = null,
            ["slots_free"] = null,
            ["temperature_max_c"] = null,
            ["modules"] = null,
            ["modules_map"] = null,
            ["slots"] = null,
        };
        var os = Wmi.TryQuery("root\\cimv2", "SELECT TotalVisibleMemorySize, FreePhysicalMemory FROM Win32_OperatingSystem").FirstOrDefault();
        var wmiModules = Wmi.TryQuery("root\\cimv2", "SELECT DeviceLocator, BankLabel, Capacity, SMBIOSMemoryType, Speed, ConfiguredClockSpeed, ConfiguredVoltage, Manufacturer, PartNumber, SerialNumber FROM Win32_PhysicalMemory");
        var wmiArray = Wmi.TryQuery("root\\cimv2", "SELECT MemoryDevices FROM Win32_PhysicalMemoryArray").FirstOrDefault();

        if (os is not null)
        {
            var totalKb = os.Num("TotalVisibleMemorySize") ?? 0;
            var freeKb = os.Num("FreePhysicalMemory") ?? 0;
            if (totalKb > 0)
            {
                result["total_gb"] = HwPowerShell.N(HwPowerShell.Round(totalKb / 1048576.0, 2));
                result["free_gb"] = HwPowerShell.N(HwPowerShell.Round(freeKb / 1048576.0, 2));
                result["used_gb"] = HwPowerShell.N(HwPowerShell.Round((totalKb - freeKb) / 1048576.0, 2));
                result["used_pct"] = HwPowerShell.N(HwPowerShell.Round(((totalKb - freeKb) / totalKb) * 100, 2));
            }
        }

        var slots = new List<JsonObject>();
        var smbiosSlots = Prov.Field(smbios, "memory_slots") as JsonArray;
        if (smbiosSlots is not null)
        {
            foreach (var slotNode in smbiosSlots)
            {
                if (slotNode is JsonObject slotObject) { slots.Add((JsonObject)slotObject.DeepClone()); }
            }
        }
        if (slots.Count == 0)
        {
            foreach (var module in wmiModules)
            {
                var capacity = module.Num("Capacity") ?? 0;
                var speed = module.Int("Speed");
                var configuredSpeed = module.Int("ConfiguredClockSpeed");
                var configuredVoltage = module.Int("ConfiguredVoltage");
                slots.Add(new JsonObject
                {
                    ["slot"] = HwPowerShell.S(module.Real("DeviceLocator")),
                    ["bank"] = HwPowerShell.S(module.Real("BankLabel")),
                    ["size_mb"] = (int)Math.Round(capacity / 1048576.0, MidpointRounding.ToEven),
                    ["installed"] = true,
                    ["memory_type"] = HwPowerShell.S(MemoryTypeFromWmi(module.Int("SMBIOSMemoryType") ?? 0, configuredVoltage ?? 0)),
                    ["form_factor"] = null,
                    ["speed_mts"] = speed is not null && speed.Value != 0 ? HwPowerShell.N(speed) : null,
                    ["configured_speed_mts"] = configuredSpeed is not null && configuredSpeed.Value != 0 ? HwPowerShell.N(configuredSpeed) : null,
                    ["voltage_mv"] = configuredVoltage is not null && configuredVoltage.Value != 0 ? HwPowerShell.N(configuredVoltage) : null,
                    ["manufacturer"] = HwPowerShell.S(module.Real("Manufacturer")),
                    ["part_number"] = HwPowerShell.S(module.Real("PartNumber")),
                    ["serial_number"] = HwPowerShell.S(module.Real("SerialNumber")),
                    ["device_set"] = 0,
                });
            }
        }

        var slotEntries = new List<(JsonObject Slot, bool Installed)>();
        var installedIndex = 0;
        foreach (var slot in slots)
        {
            installedIndex++;
            var slotName = HwPowerShell.RealString(HwPowerShell.JsonField(slot, "slot"));
            var slotId = HwPowerShell.SafeId(slotName, "slot_" + installedIndex);
            WmiRow? module = null;
            var installed = HwPowerShell.Truthy(HwPowerShell.JsonField(slot, "installed"));
            if (installed)
            {
                var slotSizeMb = HwPowerShell.JsonDouble(HwPowerShell.JsonField(slot, "size_mb"));
                module = wmiModules.FirstOrDefault(m =>
                    string.Equals(HwPowerShell.RealString(m.Text("DeviceLocator")), slotName, StringComparison.OrdinalIgnoreCase) ||
                    (slotSizeMb is not null && (m.Num("Capacity") ?? double.NaN) == slotSizeMb.Value * 1048576.0));
            }
            var voltageMv = HwPowerShell.JsonDouble(HwPowerShell.JsonField(slot, "voltage_mv"));
            var moduleObject = new JsonObject
            {
                ["id"] = slotId,
                ["slot"] = HwPowerShell.S(slotName),
                ["bank"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "bank"))),
                ["installed"] = installed,
                ["size_gb"] = HwPowerShell.N(HwPowerShell.Round(HwPowerShell.JsonDouble(HwPowerShell.JsonField(slot, "size_gb")), 2)),
                ["type"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "memory_type"))),
                ["form_factor"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "form_factor"))),
                ["speed_mts"] = HwPowerShell.N(Prov.ToIntNode(HwPowerShell.JsonField(slot, "speed_mts"))),
                ["configured_speed_mts"] = HwPowerShell.N(Prov.ToIntNode(HwPowerShell.JsonField(slot, "configured_speed_mts"))),
                ["voltage_v"] = voltageMv is not null && voltageMv.Value != 0 ? HwPowerShell.N(HwPowerShell.Round(voltageMv.Value / 1000.0, 3)) : null,
                ["manufacturer"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "manufacturer"))),
                ["part_number"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "part_number"))),
                ["serial_number"] = HwPowerShell.S(HwPowerShell.RealString(HwPowerShell.JsonField(slot, "serial_number"))),
                ["temperature_c"] = null,
            };
            if (module is not null)
            {
                if (!HwPowerShell.Truthy(moduleObject["manufacturer"])) { moduleObject["manufacturer"] = HwPowerShell.S(module.Real("Manufacturer")); }
                if (!HwPowerShell.Truthy(moduleObject["part_number"])) { moduleObject["part_number"] = HwPowerShell.S(module.Real("PartNumber")); }
                if (!HwPowerShell.Truthy(moduleObject["serial_number"])) { moduleObject["serial_number"] = HwPowerShell.S(module.Real("SerialNumber")); }
                var configuredVoltage = module.Num("ConfiguredVoltage");
                if (!HwPowerShell.Truthy(moduleObject["voltage_v"]) && configuredVoltage is not null && configuredVoltage.Value != 0)
                {
                    moduleObject["voltage_v"] = HwPowerShell.N(HwPowerShell.Round(configuredVoltage.Value / 1000.0, 3));
                }
                var voltageMvForType = configuredVoltage is not null && configuredVoltage.Value != 0 ? (int)Math.Round(configuredVoltage.Value, MidpointRounding.ToEven) : 0;
                if (!HwPowerShell.Truthy(moduleObject["type"]))
                {
                    moduleObject["type"] = HwPowerShell.S(MemoryTypeFromWmi(module.Int("SMBIOSMemoryType") ?? 0, voltageMvForType));
                }
                else if (string.Equals(HwPowerShell.JsonString(moduleObject["type"]), "DDR3", StringComparison.OrdinalIgnoreCase))
                {
                    var voltageValue = HwPowerShell.JsonDouble(moduleObject["voltage_v"]);
                    if (voltageValue is not null && voltageValue.Value >= 1.2 && voltageValue.Value <= 1.45)
                    {
                        moduleObject["type"] = "DDR3L";
                    }
                }
                var speed = module.Int("Speed");
                if (!HwPowerShell.Truthy(moduleObject["speed_mts"]) && speed is not null && speed.Value != 0)
                {
                    moduleObject["speed_mts"] = HwPowerShell.N(speed);
                }
                var configuredSpeed = module.Int("ConfiguredClockSpeed");
                if (!HwPowerShell.Truthy(moduleObject["configured_speed_mts"]) && configuredSpeed is not null && configuredSpeed.Value != 0)
                {
                    moduleObject["configured_speed_mts"] = HwPowerShell.N(configuredSpeed);
                }
                var capacity = module.Num("Capacity");
                if (!HwPowerShell.Truthy(moduleObject["size_gb"]) && capacity is not null && capacity.Value != 0)
                {
                    moduleObject["size_gb"] = HwPowerShell.N(HwPowerShell.Round(capacity.Value / 1073741824.0, 2));
                }
            }
            slotEntries.Add((moduleObject, installed));
        }

        if (sensors is { Available: true })
        {
            var dimmSensors = new List<LhmSensorRecord>();
            foreach (var sensor in sensors.Sensors)
            {
                if (!string.Equals(sensor.HardwareType, "Memory", StringComparison.OrdinalIgnoreCase)) { continue; }
                if (!string.Equals(sensor.SensorType, "Temperature", StringComparison.OrdinalIgnoreCase)) { continue; }
                if (!Regex.IsMatch(sensor.Name, "^DIMM", RegexOptions.IgnoreCase)) { continue; }
                if (Regex.IsMatch(sensor.HardwareName, "Total Memory|Virtual Memory", RegexOptions.IgnoreCase)) { continue; }
                dimmSensors.Add(sensor);
            }
            var dimmIndex = 0;
            foreach (var entry in slotEntries)
            {
                if (!entry.Installed) { continue; }
                var moduleObject = entry.Slot;
                LhmSensorRecord? match = null;
                var partNumber = HwPowerShell.RealString(moduleObject["part_number"]);
                if (!string.IsNullOrEmpty(partNumber))
                {
                    var prefix = partNumber.Substring(0, Math.Min(10, partNumber.Length));
                    var pattern = Regex.Escape(prefix);
                    match = dimmSensors.FirstOrDefault(s => Regex.IsMatch(s.HardwareName, pattern, RegexOptions.IgnoreCase));
                }
                if (match is null && dimmIndex < dimmSensors.Count) { match = dimmSensors[dimmIndex]; }
                if (match is not null && LhmProvider.IsPlausibleTemperature(match.Value))
                {
                    moduleObject["temperature_c"] = HwPowerShell.N(HwPowerShell.Round(match.Value, 2));
                }
                dimmIndex++;
            }
        }

        var installedModules = slotEntries.Where(e => e.Installed).Select(e => e.Slot).ToList();
        var modulesArray = new JsonArray();
        var modulesMap = new JsonObject();
        foreach (var moduleObject in installedModules)
        {
            modulesArray.Add((JsonObject)moduleObject.DeepClone());
            var id = HwPowerShell.JsonString(moduleObject["id"]) ?? "";
            if (!string.IsNullOrEmpty(id))
            {
                modulesMap[id] = moduleObject.DeepClone();
            }
        }
        var slotsArray = new JsonArray();
        foreach (var entry in slotEntries) { slotsArray.Add(entry.Slot); }
        result["modules"] = modulesArray;
        result["modules_map"] = modulesMap;
        result["slots"] = slotsArray;

        var slotsUsed = installedModules.Count;
        var smbiosSlotsTotal = Prov.ToIntNode(Prov.Field(Prov.Field(smbios, "memory_array"), "slots_total"));
        var slotsTotal = smbiosSlotsTotal is not null && smbiosSlotsTotal.Value != 0
            ? smbiosSlotsTotal.Value
            : (wmiArray is not null ? (wmiArray.Int("MemoryDevices") ?? 0) : slots.Count);
        result["slots_used"] = HwPowerShell.N((int?)slotsUsed);
        result["slots_total"] = HwPowerShell.N((int?)slotsTotal);
        result["slots_free"] = HwPowerShell.N((int?)Math.Max(0, slotsTotal - slotsUsed));

        if (result["total_gb"] is null)
        {
            var sumGb = 0.0;
            var anySize = false;
            foreach (var moduleObject in installedModules)
            {
                var sizeGb = HwPowerShell.JsonDouble(moduleObject["size_gb"]);
                if (sizeGb is not null) { sumGb += sizeGb.Value; anySize = true; }
            }
            if (anySize && sumGb != 0)
            {
                result["total_gb"] = HwPowerShell.N(HwPowerShell.Round(sumGb, 2));
            }
        }

        var types = new List<string>();
        foreach (var moduleObject in installedModules)
        {
            var typeName = HwPowerShell.JsonString(moduleObject["type"]);
            if (!string.IsNullOrEmpty(typeName) && !types.Contains(typeName!, StringComparer.OrdinalIgnoreCase))
            {
                types.Add(typeName!);
            }
        }
        if (types.Count == 1) { result["type"] = types[0]; }
        else if (types.Count > 1) { result["type"] = "Mixed"; }

        var speeds = new List<int>();
        foreach (var moduleObject in installedModules)
        {
            var value = Prov.ToIntNode(moduleObject["configured_speed_mts"]);
            if (value is not null && value.Value != 0 && !speeds.Contains(value.Value)) { speeds.Add(value.Value); }
        }
        if (speeds.Count == 0)
        {
            foreach (var moduleObject in installedModules)
            {
                var value = Prov.ToIntNode(moduleObject["speed_mts"]);
                if (value is not null && value.Value != 0 && !speeds.Contains(value.Value)) { speeds.Add(value.Value); }
            }
        }
        if (speeds.Count == 1) { result["speed_mts"] = HwPowerShell.N((int?)speeds[0]); }
        else if (speeds.Count > 1) { result["speed_mts"] = HwPowerShell.N((int?)speeds.Min()); }

        var voltages = new List<double>();
        foreach (var moduleObject in installedModules)
        {
            var value = HwPowerShell.JsonDouble(moduleObject["voltage_v"]);
            if (value is not null && value.Value != 0 && !voltages.Contains(value.Value)) { voltages.Add(value.Value); }
        }
        if (voltages.Count > 0) { result["voltage_v"] = HwPowerShell.N((double?)voltages[0]); }

        var temps = new List<double>();
        foreach (var moduleObject in installedModules)
        {
            var value = HwPowerShell.JsonDouble(moduleObject["temperature_c"]);
            if (value is not null) { temps.Add(value.Value); }
        }
        if (temps.Count > 0) { result["temperature_max_c"] = HwPowerShell.N((double?)temps.Max()); }

        return result;
    }

    public static JsonObject GetChipset(JsonObject? motherboard)
    {
        var knownAmd = new[]
        {
            "A320", "B350", "X370", "B450", "X470", "A520", "B550", "X570", "TRX40", "WRX80",
            "A620", "B650", "B650E", "X670", "X670E", "TRX50", "WRX90",
            "690G", "760G", "780G", "785G", "790GX", "870", "880G", "890FX", "890GX", "970", "990FX", "990X",
            "A55", "A68H", "A75", "A78", "A85X", "A88X",
        };
        var legacyIntel = new[]
        {
            "945G", "945GC", "945GZ", "945P", "946GZ", "946PL", "955X", "975X",
            "G31", "G33", "G35", "P31", "P35", "Q33", "Q35", "X38",
            "G41", "G43", "G45", "P43", "P45", "Q43", "Q45", "B43", "B45", "X48",
            "X58", "X79", "X99", "X299",
            "ICH7", "ICH8", "ICH9", "ICH10",
        };
        var knownIntel = new[]
        {
            "H55", "P55", "H57", "Q57", "QM57", "HM55", "HM57", "QS57",
            "H61", "B65", "Q65", "Q67", "H67", "P67", "Z68", "HM65", "HM67", "QM67", "QS67", "UM67",
            "B75", "Q75", "Q77", "Z75", "Z77", "H77", "HM70", "HM75", "HM76", "HM77", "QM77", "QS77", "UM77",
            "H81", "B85", "Q85", "Q87", "Z87", "H87", "HM86", "HM87", "QM87",
            "H97", "Z97", "Q97", "C202", "C204", "C206", "C216", "C222", "C224", "C226", "C602", "C610", "C612",
            "H110", "B150", "Q150", "Z170", "H170", "Q170", "C236",
            "B250", "Q250", "Z270", "H270", "Q270", "C246",
            "H310", "B360", "H370", "Z370", "Z390", "B365",
            "H410", "B460", "H470", "Z490", "W480",
            "H510", "B560", "H570", "Z590", "W580",
            "H610", "B660", "H670", "Z690", "W680",
            "B760", "H770", "Z790", "W790",
            "Z890", "B860", "H810", "W880",
        };
        var allIntelSorted = knownIntel.Concat(legacyIntel).Distinct(StringComparer.OrdinalIgnoreCase).OrderByDescending(c => c.Length).ToList();
        var allAmdSorted = knownAmd.Distinct(StringComparer.OrdinalIgnoreCase).OrderByDescending(c => c.Length).ToList();
        var legacyIntelSet = new HashSet<string>(legacyIntel, StringComparer.OrdinalIgnoreCase);
        var knownIntelSet = new HashSet<string>(knownIntel, StringComparer.OrdinalIgnoreCase);
        var knownAmdSet = new HashSet<string>(knownAmd, StringComparer.OrdinalIgnoreCase);

        try
        {
            var entities = Wmi.Query("root\\cimv2", "SELECT Name FROM Win32_PnPEntity");
            foreach (var entity in entities)
            {
                var name = entity.Text("Name");
                if (!Regex.IsMatch(name, "LPC|eSPI|ISA bridge|FCH|chipset|PCH", RegexOptions.IgnoreCase)) { continue; }
                var parenMatch = Regex.Match(name, @"\(([A-Z]{1,2}\d{2,3}[A-Z]{0,2})\)", RegexOptions.IgnoreCase);
                if (parenMatch.Success)
                {
                    var chip = parenMatch.Groups[1].Value;
                    if (knownAmdSet.Contains(chip)) { return ChipsetResult("AMD " + chip, "pnp", "modern"); }
                    if (knownIntelSet.Contains(chip)) { return ChipsetResult("Intel " + chip, "pnp", "modern"); }
                    if (Regex.IsMatch(chip, "^[ABX]", RegexOptions.IgnoreCase)) { return ChipsetResult("AMD " + chip, "pnp", "modern"); }
                    return ChipsetResult("Intel " + chip, "pnp", "modern");
                }
                if (Regex.IsMatch(name, "USB|SATA|PCI|Host Controller|SMBus|Audio|RAID|Thermal|Management Engine|Serial", RegexOptions.IgnoreCase)) { continue; }
                foreach (var chip in allIntelSorted)
                {
                    if (Regex.IsMatch(name, "(^|[^A-Za-z0-9])" + Regex.Escape(chip) + "([^A-Za-z0-9]|$)", RegexOptions.IgnoreCase))
                    {
                        var generation = legacyIntelSet.Contains(chip) ? "legacy" : "modern";
                        return ChipsetResult("Intel " + chip, "pnp_name", generation);
                    }
                }
                foreach (var chip in allAmdSorted)
                {
                    if (Regex.IsMatch(name, "(^|[^A-Za-z0-9])" + Regex.Escape(chip) + "([^A-Za-z0-9]|$)", RegexOptions.IgnoreCase))
                    {
                        return ChipsetResult("AMD " + chip, "pnp_name", "modern");
                    }
                }
            }
        }
        catch { }

        var product = HwPowerShell.JsonString(Prov.Field(motherboard, "product")) ?? "";
        foreach (var chip in allIntelSorted)
        {
            if (Regex.IsMatch(product, "(?<![A-Z])" + Regex.Escape(chip) + "(?![0-9])", RegexOptions.IgnoreCase))
            {
                var generation = legacyIntelSet.Contains(chip) ? "legacy" : "modern";
                return ChipsetResult("Intel " + chip, "board_model", generation);
            }
        }
        foreach (var chip in allAmdSorted)
        {
            if (Regex.IsMatch(product, "(?<![A-Z])" + Regex.Escape(chip) + "(?![0-9])", RegexOptions.IgnoreCase))
            {
                return ChipsetResult("AMD " + chip, "board_model", "modern");
            }
        }
        return ChipsetResult("Unknown", "none", "unknown");
    }

    private static JsonObject ChipsetResult(string name, string source, string generation) => new()
    {
        ["name"] = name,
        ["source"] = source,
        ["generation"] = generation,
    };

    public static JsonObject GetMotherboardInfo(JsonObject? smbios)
    {
        var result = new JsonObject
        {
            ["manufacturer"] = null,
            ["product"] = null,
            ["part_number"] = null,
            ["part_number_source"] = null,
            ["serial_number"] = null,
            ["version"] = null,
            ["chipset"] = null,
            ["chipset_source"] = null,
            ["bios_vendor"] = null,
            ["bios_version"] = null,
            ["bios_date"] = null,
            ["board_type"] = null,
        };
        var board = Wmi.Query("root\\cimv2", "SELECT Manufacturer, Product, SerialNumber, Version FROM Win32_BaseBoard").FirstOrDefault();
        var bios = Wmi.TryQuery("root\\cimv2", "SELECT Manufacturer, SMBIOSBIOSVersion, ReleaseDate FROM Win32_BIOS").FirstOrDefault();
        var smbiosBoard = Prov.Field(smbios, "board");
        var smbiosSystem = Prov.Field(smbios, "system");
        var smbiosBios = Prov.Field(smbios, "bios");

        var manufacturer = Prov.Real(smbiosBoard, "manufacturer");
        if (manufacturer is null && board is not null) { manufacturer = HwPowerShell.RealString(board.Text("Manufacturer")); }
        result["manufacturer"] = HwPowerShell.S(manufacturer);
        var product = Prov.Real(smbiosBoard, "product");
        if (product is null && board is not null) { product = HwPowerShell.RealString(board.Text("Product")); }
        result["product"] = HwPowerShell.S(product);
        var serial = Prov.Real(smbiosBoard, "serial_number");
        if (serial is null && board is not null) { serial = HwPowerShell.RealString(board.Text("SerialNumber")); }
        result["serial_number"] = HwPowerShell.S(serial);
        var version = Prov.Real(smbiosBoard, "version");
        if (version is null && board is not null) { version = HwPowerShell.RealString(board.Text("Version")); }
        result["version"] = HwPowerShell.S(version);
        var boardType = Prov.Int(smbiosBoard, "board_type");
        if (boardType is not null) { result["board_type"] = HwPowerShell.N(boardType); }
        var biosVendor = Prov.Real(smbiosBios, "vendor");
        if (biosVendor is null && bios is not null) { biosVendor = HwPowerShell.RealString(bios.Text("Manufacturer")); }
        result["bios_vendor"] = HwPowerShell.S(biosVendor);
        var biosVersion = Prov.Real(smbiosBios, "version");
        if (biosVersion is null && bios is not null) { biosVersion = HwPowerShell.RealString(bios.Text("SMBIOSBIOSVersion")); }
        result["bios_version"] = HwPowerShell.S(biosVersion);
        var biosDate = Prov.Real(smbiosBios, "release_date");
        if (biosDate is null && bios is not null)
        {
            var releaseRaw = bios.Text("ReleaseDate");
            if (!string.IsNullOrEmpty(releaseRaw))
            {
                try { biosDate = ManagementDateTimeConverter.ToDateTime(releaseRaw).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture); }
                catch { }
            }
        }
        result["bios_date"] = HwPowerShell.S(biosDate);

        var productText = product ?? "";
        var partMatch = Regex.Match(productText, @"\(([A-Z0-9]{4,})\)", RegexOptions.IgnoreCase);
        if (partMatch.Success)
        {
            result["part_number"] = HwPowerShell.S(partMatch.Groups[1].Value);
            result["part_number_source"] = "board_product_parentheses";
        }
        else
        {
            var systemProduct = smbiosSystem is not null ? Prov.Real(smbiosSystem, "product") : null;
            if (!string.IsNullOrEmpty(systemProduct) && Regex.IsMatch(systemProduct, "^[A-Z0-9-]{4,}$", RegexOptions.IgnoreCase))
            {
                result["part_number"] = HwPowerShell.S(systemProduct);
                result["part_number_source"] = "system_product";
            }
            else
            {
                result["part_number"] = HwPowerShell.S(product);
                result["part_number_source"] = "board_product";
            }
        }

        var chipset = GetChipset(result);
        result["chipset"] = HwPowerShell.S(HwPowerShell.JsonString(chipset["name"]));
        result["chipset_source"] = HwPowerShell.S(HwPowerShell.JsonString(chipset["source"]));
        return result;
    }
}
