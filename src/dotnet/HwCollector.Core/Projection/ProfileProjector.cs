using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using HwCollector.Core.Json;

namespace HwCollector.Core.Projection;

/// <summary>
/// Port of src\lib\Profiles.ps1. State and Inventory projections are kept
/// deliberately field-ordered and additive-only so the golden JSON gate can
/// compare the .NET collector against 1.0.3.
/// </summary>
public static class ProfileProjector
{
    private static readonly string[] CollectorFields =
        ["name", "version", "mode", "host", "fqdn", "duration_ms", "errors"];

    private static readonly string[] StateMemoryFields =
    [
        "total_gb", "used_gb", "free_gb", "used_pct", "type", "speed_mts",
        "voltage_v", "slots_total", "slots_used", "slots_free", "temperature_max_c",
    ];

    private static readonly string[] StateMemoryModuleFields =
    [
        "id", "slot", "bank", "installed", "size_gb", "type", "form_factor",
        "configured_speed_mts", "temperature_c",
    ];

    private static readonly string[] StateGpuFields =
    [
        "id", "index", "name", "vendor", "manufacturer", "board_partner",
        "vram_total_mb", "vram_used_mb", "vram_used_pct", "vram_type", "load_pct",
        "temperature_c", "hotspot_c", "memory_temp_c", "fan_speed_pct",
        "fan_speed_rpm", "power_w", "virtual",
        // Additive 1.1.1 fields: driver state (locale-independent) and
        // canonical name used for hashing.
        "driver_kind", "basic_driver", "name_canonical",
    ];

    private static readonly string[] StateDiskFields =
    [
        "id", "index", "model", "manufacturer", "media_type", "bus_type",
        "interface", "capacity_gb", "temperature_c", "power_on_hours",
        "power_cycles", "load_pct", "read_bps", "write_bps", "queue_length",
        "used_pct", "free_gb", "used_gb", "volumes",
    ];

    private static readonly string[] HealthFields =
        ["percent", "status", "reasons", "source"];

    private static readonly string[] StateSmartFields =
    [
        "source", "status", "temperature_c", "power_on_hours", "power_cycles",
        "percentage_used", "available_spare", "available_spare_threshold",
        "media_errors", "critical_warning", "data_written_gb", "data_read_gb",
        "reallocated_sectors", "pending_sectors", "uncorrectable_sectors",
        "crc_errors", "reported_uncorrect", "attributes_count",
    ];

    private static readonly string[] StateStorageSummaryFields =
    [
        "disks_total", "disks_ssd", "disks_hdd", "health_min_pct",
        "smart_failed", "temperature_max_c", "total_capacity_gb",
    ];

    private static readonly string[] FanFields =
    [
        "id", "name", "type", "rpm", "raw_rpm", "plausible", "control_pct", "running",
    ];

    private static readonly string[] StateCoolingFields =
    [
        "cpu_fan_rpm", "cpu_fan_present", "pump_rpm", "pump_present",
        "case_fans_rpm", "case_fans_running", "liquid_cooling_present",
        "liquid_cooling_status", "liquid_cooling_devices",
        "liquid_cooling_confidence", "fans_implausible",
    ];

    private static readonly string[] StateTemperatureFields =
    [
        "cpu_package_c", "cpu_core_max_c", "gpu_core_c", "gpu_hotspot_c",
        "gpu_memory_c", "vrm_c", "chipset_c", "motherboard_c", "cpu_socket_c",
        "storage_max_c",
    ];

    private static readonly string[] StateVoltageFields =
    [
        "cmos_battery_v", "cpu_core_v", "dimm_v", "rail_12v_v", "rail_5v_v",
        "rail_3v3_v", "source",
    ];

    private static readonly string[] StateSummaryFields =
    [
        "health_status", "issues_total", "issues_critical", "issues_warning",
        "cpu_load_pct", "cpu_temperature_c", "gpu_load_pct", "gpu_temperature_c",
        "ram_used_pct", "ram_total_gb", "disk_load_pct", "disk_temperature_max_c",
        "disk_health_min_pct", "disk_status_worst", "smart_failed", "fans_total",
        "fans_running", "fans_implausible", "liquid_cooling_present",
        "cmos_battery_v", "uptime_seconds",
    ];

    private static readonly string[] IssueFields = ["code", "severity", "message"];

    private static readonly string[] InventoryMemoryFields =
        ["total_gb", "type", "speed_mts", "voltage_v", "slots_total", "slots_used", "slots_free"];

    private static readonly string[] InventoryMemoryModuleFields =
    [
        "id", "slot", "bank", "installed", "size_gb", "type", "form_factor",
        "speed_mts", "configured_speed_mts", "voltage_v", "manufacturer",
        "part_number", "serial_number",
    ];

    private static readonly string[] InventoryGpuFields =
    [
        "id", "index", "name", "vendor", "manufacturer", "board_partner", "pn",
        "pn_source", "serial_number", "uuid", "pnp_device_id", "vram_total_mb",
        "vram_type", "driver_version", "driver_version_windows", "driver_date",
        "vbios_version", "virtual",
        // Additive 1.1.1 fields: driver state and WHERE the driver came from
        // (inventory keeps provider/INF; state only the classification).
        "driver_kind", "basic_driver", "driver_provider", "driver_inf",
        "name_canonical",
    ];

    private static readonly string[] InventoryDiskFields =
    [
        "id", "index", "model", "manufacturer", "part_number", "serial_number",
        "firmware", "media_type", "bus_type", "interface", "capacity_gb", "volumes",
    ];

    private static readonly string[] InventorySmartFields =
    [
        "source", "status", "power_on_hours", "power_cycles", "percentage_used",
        "available_spare", "available_spare_threshold", "media_errors",
        "critical_warning", "data_written_gb", "data_read_gb",
        "reallocated_sectors", "pending_sectors", "uncorrectable_sectors",
        "crc_errors", "reported_uncorrect",
    ];

    private static readonly string[] InventoryStorageSummaryFields =
        [
            "disks_total", "disks_ssd", "disks_hdd", "health_min_pct",
            "smart_failed", "total_capacity_gb",
        ];

    public static JsonObject BuildState(JsonNode? document)
    {
        var state = new JsonObject
        {
            ["schema"] = 2,
            ["collector"] = HwJson.SelectFields(HwJson.Field(document, "collector"), CollectorFields),
            ["collected_at"] = HwJson.Field(document, "collected_at")?.DeepClone(),
            ["collected_at_unix"] = HwJson.Field(document, "collected_at_unix")?.DeepClone(),
            ["uptime_seconds"] = HwJson.Field(document, "uptime_seconds")?.DeepClone(),
            ["system"] = HwJson.SelectFields(HwJson.Field(document, "system"),
                "hostname", "manufacturer", "model", "os_name", "os_version", "os_build",
                "os_architecture", "last_boot", "is_admin"),
            ["motherboard"] = HwJson.SelectFields(HwJson.Field(document, "motherboard"),
                "manufacturer", "product", "version", "chipset", "chipset_source",
                "bios_vendor", "bios_version", "bios_date", "board_type"),
            ["platform"] = HwJson.SelectFields(HwJson.Field(document, "platform"),
                "kind", "confidence", "chassis_type", "chassis_code", "reasons"),
            ["cpu"] = HwJson.SelectFields(HwJson.Field(document, "cpu"),
                "name", "manufacturer", "socket", "cores", "threads", "current_clock_mhz",
                "load_pct", "temperature_c", "temperature_max_core_c", "power_w",
                "voltage_v", "source"),
        };
        state["collector"]!["mode"] = "State";

        // Memory: module identity is limited to slot/type/speed/size/temperature.
        var memory = HwJson.SelectFields(HwJson.Field(document, "memory"), StateMemoryFields);
        var memoryProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "memory"), "modules"),
            StateMemoryModuleFields);
        memory["modules"] = memoryProjection.Items;
        memory["modules_map"] = memoryProjection.Map;
        state["memory"] = memory;

        // GPUs: model/vendor/state only; serials, P/N and firmware live in inventory.
        var gpuProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "gpus"), "gpus"),
            StateGpuFields);
        state["gpus"] = new JsonObject
        {
            ["count"] = gpuProjection.Items.Count,
            ["gpus"] = gpuProjection.Items,
            ["gpu_map"] = gpuProjection.Map,
            ["driver_state"] = HwJson.Field(HwJson.Field(document, "gpus"), "driver_state")?.DeepClone(),
            ["vendor_driver_count"] = HwJson.Field(HwJson.Field(document, "gpus"), "vendor_driver_count")?.DeepClone(),
            ["basic_driver_count"] = HwJson.Field(HwJson.Field(document, "gpus"), "basic_driver_count")?.DeepClone(),
        };

        // Storage: model, capacity, health and runtime counters; no serial/firmware/attributes.
        var diskProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "storage"), "disks"),
            StateDiskFields,
            (item, disk) =>
            {
                item["health"] = HwJson.SelectFields(HwJson.Field(disk, "health"), HealthFields);
                item["smart"] = HwJson.SelectFields(HwJson.Field(disk, "smart"), StateSmartFields);
            });
        state["storage"] = new JsonObject
        {
            ["disks"] = diskProjection.Items,
            ["storage_map"] = diskProjection.Map,
            ["smart_summary"] = HwJson.SelectFields(
                HwJson.Field(HwJson.Field(document, "storage"), "smart_summary"),
                StateStorageSummaryFields),
        };

        // Cooling: names, RPM and controls (fan LLD is part of the state template).
        var fanProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "cooling"), "fans"),
            FanFields);
        var cooling = HwJson.SelectFields(HwJson.Field(document, "cooling"), StateCoolingFields);
        cooling["fans"] = fanProjection.Items;
        cooling["fan_map"] = fanProjection.Map;
        state["cooling"] = cooling;

        state["temperatures"] = HwJson.SelectFields(
            HwJson.Field(document, "temperatures"), StateTemperatureFields);
        state["voltages"] = HwJson.SelectFields(
            HwJson.Field(document, "voltages"), StateVoltageFields);
        state["summary"] = HwJson.SelectFields(
            HwJson.Field(document, "summary"), StateSummaryFields);

        var issueList = new JsonArray();
        if (HwJson.Field(document, "issues") is JsonArray issues)
        {
            foreach (var issue in issues)
            {
                issueList.Add(HwJson.SelectFields(issue, IssueFields));
            }
        }
        state["issues"] = issueList;
        return state;
    }

    public static JsonObject BuildInventory(JsonNode? document)
    {
        var inventory = new JsonObject
        {
            ["schema"] = 2,
            ["collector"] = HwJson.SelectFields(HwJson.Field(document, "collector"), CollectorFields),
            ["collected_at"] = HwJson.Field(document, "collected_at")?.DeepClone(),
            ["collected_at_unix"] = HwJson.Field(document, "collected_at_unix")?.DeepClone(),
            ["uptime_seconds"] = HwJson.Field(document, "uptime_seconds")?.DeepClone(),
            ["system"] = HwJson.SelectFields(HwJson.Field(document, "system"),
                "hostname", "manufacturer", "model", "serial_number", "uuid", "os_name",
                "os_version", "os_build", "os_architecture", "last_boot", "is_admin"),
            ["motherboard"] = HwJson.SelectFields(HwJson.Field(document, "motherboard"),
                "manufacturer", "product", "part_number", "part_number_source",
                "serial_number", "version", "chipset", "chipset_source", "bios_vendor",
                "bios_version", "bios_date", "board_type"),
            ["platform"] = HwJson.SelectFields(HwJson.Field(document, "platform"),
                "kind", "confidence", "chassis_type", "chassis_code", "manufacturer",
                "model", "board", "reasons"),
            ["cpu"] = HwJson.SelectFields(HwJson.Field(document, "cpu"),
                "name", "manufacturer", "part_number", "serial_number", "processor_id",
                "socket", "cores", "threads", "base_clock_mhz", "max_clock_mhz",
                "l2_cache_kb", "l3_cache_kb"),
        };
        inventory["collector"]!["mode"] = "Inventory";

        // Memory inventory: SPD fields, including S/N and P/N.
        var memory = HwJson.SelectFields(HwJson.Field(document, "memory"), InventoryMemoryFields);
        var modules = HwJson.Field(HwJson.Field(document, "memory"), "modules");
        var slots = HwJson.Field(HwJson.Field(document, "memory"), "slots");
        var moduleProjection = SelectFieldCollection(modules, InventoryMemoryModuleFields);
        var slotProjection = SelectFieldCollection(slots, InventoryMemoryModuleFields);
        memory["modules"] = moduleProjection.Items;
        memory["slots"] = slotProjection.Items;
        memory["modules_map"] = moduleProjection.Map;
        inventory["memory"] = memory;

        // GPU inventory: PCI IDs, P/N, S/N, UUID, VBIOS/driver.
        var gpuProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "gpus"), "gpus"),
            InventoryGpuFields);
        inventory["gpus"] = new JsonObject
        {
            ["count"] = gpuProjection.Items.Count,
            ["gpus"] = gpuProjection.Items,
            ["gpu_map"] = gpuProjection.Map,
            ["driver_state"] = HwJson.Field(HwJson.Field(document, "gpus"), "driver_state")?.DeepClone(),
            ["vendor_driver_count"] = HwJson.Field(HwJson.Field(document, "gpus"), "vendor_driver_count")?.DeepClone(),
            ["basic_driver_count"] = HwJson.Field(HwJson.Field(document, "gpus"), "basic_driver_count")?.DeepClone(),
        };

        // Storage inventory: model, P/N, S/N, firmware, capacity, SMART identity/health.
        var diskProjection = SelectFieldCollection(
            HwJson.Field(HwJson.Field(document, "storage"), "disks"),
            InventoryDiskFields,
            (item, disk) =>
            {
                item["health"] = HwJson.SelectFields(HwJson.Field(disk, "health"), HealthFields);
                item["smart"] = HwJson.SelectFields(HwJson.Field(disk, "smart"), InventorySmartFields);
            });
        inventory["storage"] = new JsonObject
        {
            ["disks"] = diskProjection.Items,
            ["storage_map"] = diskProjection.Map,
            ["smart_summary"] = HwJson.SelectFields(
                HwJson.Field(HwJson.Field(document, "storage"), "smart_summary"),
                InventoryStorageSummaryFields),
        };

        // Configuration hashes: stable fingerprints used by replacement triggers.
        var systemParts = new[] { "manufacturer", "model", "serial_number", "uuid" }
            .Select(name => HashPart(HwJson.Field(inventory["system"], name)));
        var boardParts = new[] { "manufacturer", "product", "serial_number", "part_number", "version" }
            .Select(name => HashPart(HwJson.Field(inventory["motherboard"], name)));
        var cpuParts = new[] { "name", "manufacturer", "part_number", "serial_number", "processor_id", "socket" }
            .Select(name => HashPart(HwJson.Field(inventory["cpu"], name)));

        var memoryLines = ProjectedItems(inventory["memory"]!["modules"])
            .OrderBy(module => HwJson.ScalarString(HwJson.Field(module, "id")) ?? string.Empty, StringComparer.Ordinal)
            .Select(module => JoinHashParts(module, "id", "slot", "size_gb", "type", "form_factor",
                "manufacturer", "part_number", "serial_number"));
        // Hash the canonical GPU name so a localized in-box display adapter
        // name ("Базовый видеоадаптер (Майкрософт)" vs "Microsoft Basic Display
        // Adapter") does not change gpu_hash/config_hash across UI languages.
        var gpuLines = ProjectedItems(inventory["gpus"]!["gpus"])
            .OrderBy(gpu => HwJson.AsInt(HwJson.Field(gpu, "index")) ?? 0)
            .Select(gpu =>
            {
                var canonicalName = HwJson.Field(gpu, "name_canonical") ?? HwJson.Field(gpu, "name");
                var parts = new List<string>
                {
                    HashPart(HwJson.Field(gpu, "index")),
                    HashPart(canonicalName),
                };
                parts.AddRange(new[] { "vendor", "board_partner", "pn", "serial_number", "uuid",
                    "vram_total_mb", "vram_type" }.Select(name => HashPart(HwJson.Field(gpu, name))));
                return string.Join('|', parts);
            });
        var diskLines = ProjectedItems(inventory["storage"]!["disks"])
            .OrderBy(disk => HwJson.AsInt(HwJson.Field(disk, "index")) ?? 0)
            .Select(disk => JoinHashParts(disk, "index", "model", "part_number", "serial_number",
                "capacity_gb", "media_type", "bus_type"));

        var systemHash = ShortHash(string.Join('|', systemParts));
        var boardHash = ShortHash(string.Join('|', boardParts));
        var cpuHash = ShortHash(string.Join('|', cpuParts));
        var memoryHash = ShortHash(string.Join(';', memoryLines));
        var gpuHash = ShortHash(string.Join(';', gpuLines));
        var storageHash = ShortHash(string.Join(';', diskLines));
        var configHash = ShortHash(string.Join('|',
            systemHash, boardHash, cpuHash, memoryHash, gpuHash, storageHash));

        var moduleCount = moduleProjection.Items.Count;
        var gpuCount = gpuProjection.Items.Count;
        var diskCount = diskProjection.Items.Count;
        inventory["inventory"] = new JsonObject
        {
            ["config_hash"] = configHash,
            ["system_hash"] = systemHash,
            ["motherboard_hash"] = boardHash,
            ["cpu_hash"] = cpuHash,
            ["memory_hash"] = memoryHash,
            ["gpu_hash"] = gpuHash,
            ["storage_hash"] = storageHash,
            ["components_total"] = 1 + 1 + 1 + moduleCount + gpuCount + diskCount,
            ["memory_modules"] = moduleCount,
            ["gpus"] = gpuCount,
            ["disks"] = diskCount,
        };
        return inventory;
    }

    private sealed record CollectionProjection(JsonArray Items, JsonObject Map);

    private static CollectionProjection SelectFieldCollection(
        JsonNode? source,
        string[] fields,
        Action<JsonObject, JsonNode?>? customize = null)
    {
        var items = new JsonArray();
        var map = new JsonObject();
        if (source is JsonArray array)
        {
            foreach (var entry in array)
            {
                var item = HwJson.SelectFields(entry, fields);
                customize?.Invoke(item, entry);
                items.Add(item);
                var id = HwJson.ScalarString(HwJson.Field(item, "id"));
                if (!string.IsNullOrEmpty(id))
                {
                    map[id] = item.DeepClone();
                }
            }
        }
        return new CollectionProjection(items, map);
    }

    private static IEnumerable<JsonNode?> ProjectedItems(JsonNode? arrayNode)
    {
        return arrayNode is JsonArray array ? array : [];
    }

    private static string HashPart(JsonNode? node)
    {
        if (node is null) { return string.Empty; }
        if (node is JsonValue value)
        {
            if (value.TryGetValue<bool>(out var flag)) { return flag ? "1" : "0"; }
            if (value.TryGetValue<string>(out var text)) { return text.Trim().ToUpperInvariant(); }
            if (value.TryGetValue<JsonElement>(out var element))
            {
                return element.ValueKind switch
                {
                    JsonValueKind.String => (element.GetString() ?? string.Empty).Trim().ToUpperInvariant(),
                    JsonValueKind.True => "1",
                    JsonValueKind.False => "0",
                    JsonValueKind.Number => FormatNumber(element),
                    _ => string.Empty,
                };
            }
            if (value.TryGetValue<long>(out var integer))
            {
                return integer.ToString(CultureInfo.InvariantCulture).Trim().ToUpperInvariant();
            }
            if (value.TryGetValue<double>(out var real))
            {
                return real.ToString(CultureInfo.InvariantCulture).Trim().ToUpperInvariant();
            }
        }
        return (node.ToString() ?? string.Empty).Trim().ToUpperInvariant();
    }

    private static string FormatNumber(JsonElement element)
    {
        // JSON integers from ConvertFrom-Json behave as Int32/Int64, while
        // fractional values behave as Double. Both use invariant ToString().
        if (element.TryGetInt64(out var integer))
        {
            return integer.ToString(CultureInfo.InvariantCulture);
        }
        if (element.TryGetUInt64(out var unsigned))
        {
            return unsigned.ToString(CultureInfo.InvariantCulture);
        }
        if (element.TryGetDouble(out var real))
        {
            return real.ToString(CultureInfo.InvariantCulture);
        }
        return element.GetRawText();
    }

    private static string JoinHashParts(JsonNode? item, params string[] fields)
    {
        return string.Join('|', fields.Select(name => HashPart(HwJson.Field(item, name))));
    }

    private static string ShortHash(string text)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(text ?? string.Empty));
        var builder = new StringBuilder(16);
        for (var i = 0; i < 8; i++)
        {
            builder.Append(hash[i].ToString("x2", CultureInfo.InvariantCulture));
        }
        return builder.ToString();
    }
}
