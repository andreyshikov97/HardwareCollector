using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json.Nodes;
using HwCollector.Core.Common;

namespace HwCollector.Core.Smbios;

public sealed class SmbiosStructure
{
    public int Type { get; init; }
    public ushort Handle { get; init; }
    public int Length { get; init; }
    public required byte[] Bytes { get; init; }
    public required string[] Strings { get; init; }
    public int Offset { get; init; }
}

public sealed class SmbiosData
{
    public byte[] Raw { get; init; } = [];
    public List<SmbiosStructure> Structures { get; init; } = [];
    public JsonObject ToLegacyJson()
    {
        return SmbiosParser.ParseToJson(Raw, Structures);
    }
}

public static class SmbiosParser
{
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, byte[] buffer, uint bufferSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, IntPtr buffer, uint bufferSize);

    private static byte[]? _rawCache;

    public static byte[] GetRaw()
    {
        if (_rawCache is not null) { return _rawCache; }
        const uint signature = 0x52534D42; // 'RSMB'
        var size = GetSystemFirmwareTable(signature, 0, IntPtr.Zero, 0);
        if (size <= 8) { throw new InvalidOperationException("GetSystemFirmwareTable(RSMB) returned no data."); }
        var buffer = new byte[size];
        var written = GetSystemFirmwareTable(signature, 0, buffer, size);
        if (written <= 8) { throw new InvalidOperationException("GetSystemFirmwareTable(RSMB) failed."); }
        if (written < buffer.Length)
        {
            Array.Resize(ref buffer, (int)written);
        }
        _rawCache = buffer;
        return buffer;
    }

    public static List<SmbiosStructure> GetStructures(byte[]? raw = null)
    {
        raw ??= GetRaw();
        if (raw.Length < 16) { throw new InvalidOperationException("SMBIOS table is too short."); }
        var tableLength = BitConverter.ToUInt32(raw, 4);
        var end = Math.Min(raw.Length, 8 + (int)tableLength);
        var position = 8;
        var result = new List<SmbiosStructure>();
        while (position + 4 <= end)
        {
            var type = (int)raw[position];
            var length = (int)raw[position + 1];
            if (length < 4 || position + length > end) { break; }
            var handle = BitConverter.ToUInt16(raw, position + 2);
            var bytes = new byte[length];
            Array.Copy(raw, position, bytes, 0, length);

            var strings = new List<string>();
            var cursor = position + length;
            while (cursor < end)
            {
                if (raw[cursor] == 0)
                {
                    if (cursor + 1 < end && raw[cursor + 1] == 0)
                    {
                        cursor += 2;
                        break;
                    }
                    cursor++;
                    continue;
                }
                var start = cursor;
                while (cursor < end && raw[cursor] != 0) { cursor++; }
                var text = Encoding.ASCII.GetString(raw, start, cursor - start).Trim();
                strings.Add(text);
                if (cursor < end && raw[cursor] == 0)
                {
                    if (cursor + 1 < end && raw[cursor + 1] == 0)
                    {
                        cursor += 2;
                        break;
                    }
                    cursor++;
                }
            }
            result.Add(new SmbiosStructure
            {
                Type = type,
                Handle = handle,
                Length = length,
                Bytes = bytes,
                Strings = strings.ToArray(),
                Offset = position,
            });
            if (type == 127) { break; }
            if (cursor <= position) { break; }
            position = cursor;
        }
        return result;
    }

    private static string? GetString(SmbiosStructure? structure, int index)
    {
        if (structure is null || index <= 0) { return null; }
        if (index > structure.Strings.Length) { return null; }
        return HwPowerShell.RealString(structure.Strings[index - 1]);
    }

    private static string MemoryTypeName(int code) => code switch
    {
        0x01 => "Other", 0x02 => "Unknown", 0x03 => "DRAM", 0x04 => "EDRAM", 0x05 => "VRAM",
        0x06 => "SRAM", 0x07 => "RAM", 0x08 => "ROM", 0x09 => "FLASH", 0x0A => "EEPROM",
        0x0B => "FEPROM", 0x0C => "EPROM", 0x0D => "CDRAM", 0x0E => "3DRAM", 0x0F => "SDRAM",
        0x10 => "SGRAM", 0x11 => "RDRAM", 0x12 => "DDR", 0x13 => "DDR2", 0x14 => "DDR2 FB-DIMM",
        0x18 => "DDR3", 0x19 => "FBD2", 0x1A => "DDR4", 0x1B => "LPDDR", 0x1C => "LPDDR2",
        0x1D => "LPDDR3", 0x1E => "LPDDR4", 0x1F => "Logical non-volatile device",
        0x20 => "HBM", 0x21 => "HBM2", 0x22 => "DDR5", 0x23 => "LPDDR5", 0x24 => "HBM3",
        _ => $"Unknown (0x{code:X2})",
    };

    private static string ChassisTypeName(int code) => code switch
    {
        0x01 => "Other", 0x02 => "Unknown", 0x03 => "Desktop", 0x04 => "Low Profile Desktop",
        0x05 => "Pizza Box", 0x06 => "Mini Tower", 0x07 => "Tower", 0x08 => "Portable",
        0x09 => "Laptop", 0x0A => "Notebook", 0x0B => "Hand Held", 0x0C => "Docking Station",
        0x0D => "All in One", 0x0E => "Sub Notebook", 0x0F => "Space-saving", 0x10 => "Lunch Box",
        0x11 => "Main Server Chassis", 0x12 => "Expansion Chassis", 0x13 => "Sub Chassis",
        0x14 => "Bus Expansion Chassis", 0x15 => "Peripheral Chassis", 0x16 => "RAID Chassis",
        0x17 => "Rack Mount Chassis", 0x18 => "Sealed-case PC", 0x19 => "Multi-system Chassis",
        0x1A => "Compact PCI", 0x1B => "Advanced TCA", 0x1C => "Blade", 0x1D => "Blade Enclosure",
        0x1E => "Tablet", 0x1F => "Convertible", 0x20 => "Detachable", 0x21 => "IoT Gateway",
        0x22 => "Embedded PC", 0x23 => "Mini PC", 0x24 => "Stick PC",
        _ => "Unknown",
    };

    private static string FormFactorName(int code) => code switch
    {
        0x01 => "Other", 0x02 => "Unknown", 0x03 => "SIMM", 0x04 => "SIP", 0x05 => "Chip",
        0x06 => "DIP", 0x07 => "ZIP", 0x08 => "Proprietary Card", 0x09 => "DIMM",
        0x0A => "TSOP", 0x0B => "Row of chips", 0x0C => "RIMM", 0x0D => "SODIMM",
        0x0E => "SRIMM", 0x0F => "FB-DIMM", 0x10 => "Die",
        _ => "Unknown",
    };

    public static JsonObject ParseToJson(byte[]? raw = null, List<SmbiosStructure>? structures = null)
    {
        raw ??= GetRaw();
        structures ??= GetStructures(raw);

        var system = new JsonObject
        {
            ["manufacturer"] = null, ["product"] = null, ["version"] = null, ["serial_number"] = null,
            ["uuid"] = null, ["sku"] = null, ["family"] = null,
        };
        var board = new JsonObject
        {
            ["manufacturer"] = null, ["product"] = null, ["version"] = null, ["serial_number"] = null,
            ["asset_tag"] = null, ["board_type"] = null,
        };
        var bios = new JsonObject { ["vendor"] = null, ["version"] = null, ["release_date"] = null };
        var chassis = new JsonObject { ["type"] = null, ["type_code"] = null, ["lock_present"] = null, ["asset_tag"] = null, ["sku"] = null };
        var processors = new JsonArray();
        var memorySlots = new JsonArray();
        var memoryArray = new JsonObject { ["slots_total"] = null, ["max_capacity_gb"] = null, ["error_correction"] = null };

        foreach (var structure in structures)
        {
            var bytes = structure.Bytes;
            switch (structure.Type)
            {
                case 1:
                    system["manufacturer"] = HwPowerShell.S(GetString(structure, bytes[0x04]));
                    system["product"] = HwPowerShell.S(GetString(structure, bytes[0x05]));
                    system["version"] = HwPowerShell.S(GetString(structure, bytes[0x06]));
                    system["serial_number"] = HwPowerShell.S(GetString(structure, bytes[0x07]));
                    if (bytes.Length >= 0x19)
                    {
                        try
                        {
                            var uuidBytes = new byte[16];
                            Array.Copy(bytes, 0x08, uuidBytes, 0, 16);
                            system["uuid"] = new Guid(uuidBytes).ToString();
                        }
                        catch
                        {
                            system["uuid"] = null;
                        }
                    }
                    if (bytes.Length >= 0x1A) { system["sku"] = HwPowerShell.S(GetString(structure, bytes[0x19])); }
                    if (bytes.Length >= 0x1B) { system["family"] = HwPowerShell.S(GetString(structure, bytes[0x1A])); }
                    break;
                case 2:
                    board["manufacturer"] = HwPowerShell.S(GetString(structure, bytes[0x04]));
                    board["product"] = HwPowerShell.S(GetString(structure, bytes[0x05]));
                    board["version"] = HwPowerShell.S(GetString(structure, bytes[0x06]));
                    board["serial_number"] = HwPowerShell.S(GetString(structure, bytes[0x07]));
                    board["asset_tag"] = HwPowerShell.S(GetString(structure, bytes[0x08]));
                    if (bytes.Length >= 0x0E) { board["board_type"] = (int)bytes[0x0D]; }
                    break;
                case 0:
                    bios["vendor"] = HwPowerShell.S(GetString(structure, bytes[0x04]));
                    bios["version"] = HwPowerShell.S(GetString(structure, bytes[0x05]));
                    if (bytes.Length >= 0x09)
                    {
                        var date = GetString(structure, bytes[0x08]);
                        if (date is not null && System.Text.RegularExpressions.Regex.IsMatch(date, @"^\d{2}/\d{2}/\d{4}$"))
                        {
                            if (DateTime.TryParseExact(date, "MM/dd/yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsed))
                            {
                                date = parsed.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
                            }
                        }
                        bios["release_date"] = HwPowerShell.S(date);
                    }
                    break;
                case 3:
                    if (bytes.Length >= 0x07)
                    {
                        chassis["lock_present"] = (bytes[0x05] & 0x80) != 0;
                        chassis["type_code"] = (int)(bytes[0x05] & 0x7F);
                        chassis["type"] = ChassisTypeName((int)(bytes[0x05] & 0x7F));
                    }
                    if (bytes.Length >= 0x09) { chassis["asset_tag"] = HwPowerShell.S(GetString(structure, bytes[0x08])); }
                    if (bytes.Length >= 0x0A) { chassis["sku"] = HwPowerShell.S(GetString(structure, bytes[0x09])); }
                    break;
                case 4:
                {
                    var socket = GetString(structure, bytes[0x04]);
                    var manufacturer = GetString(structure, bytes[0x07]);
                    var version = GetString(structure, bytes[0x10]);
                    string? serial = null;
                    string? part = null;
                    if (bytes.Length >= 0x23)
                    {
                        serial = GetString(structure, bytes[0x20]);
                        part = GetString(structure, bytes[0x22]);
                    }
                    int? cores = null, threads = null, coresEnabled = null;
                    if (bytes.Length >= 0x26)
                    {
                        cores = bytes[0x23];
                        coresEnabled = bytes[0x24];
                        threads = bytes[0x25];
                    }
                    if (bytes.Length >= 0x2E)
                    {
                        if (cores == 0xFF)
                        {
                            var cores2 = BitConverter.ToUInt16(bytes, 0x2A);
                            if (cores2 > 0) { cores = cores2; }
                        }
                        if (coresEnabled == 0xFF)
                        {
                            var enabled2 = BitConverter.ToUInt16(bytes, 0x2C);
                            if (enabled2 > 0) { coresEnabled = enabled2; }
                        }
                        if (threads == 0xFF)
                        {
                            var threads2 = BitConverter.ToUInt16(bytes, 0x28);
                            if (threads2 > 0) { threads = threads2; }
                        }
                    }
                    ushort maxSpeed = 0, currentSpeed = 0;
                    if (bytes.Length >= 0x18)
                    {
                        maxSpeed = BitConverter.ToUInt16(bytes, 0x14);
                        currentSpeed = BitConverter.ToUInt16(bytes, 0x16);
                    }
                    processors.Add(new JsonObject
                    {
                        ["socket"] = HwPowerShell.S(socket),
                        ["manufacturer"] = HwPowerShell.S(manufacturer),
                        ["version"] = HwPowerShell.S(version),
                        ["serial_number"] = HwPowerShell.S(serial),
                        ["part_number"] = HwPowerShell.S(part),
                        ["cores"] = HwPowerShell.N(cores),
                        ["cores_enabled"] = HwPowerShell.N(coresEnabled),
                        ["threads"] = HwPowerShell.N(threads),
                        ["max_speed_mhz"] = maxSpeed > 0 ? HwPowerShell.N((int)maxSpeed) : null,
                        ["current_speed_mhz"] = currentSpeed > 0 ? HwPowerShell.N((int)currentSpeed) : null,
                    });
                    break;
                }
                case 16:
                {
                    var slots = BitConverter.ToUInt16(bytes, 0x0D);
                    memoryArray["slots_total"] = slots;
                    var maxKb = BitConverter.ToUInt32(bytes, 0x07);
                    if (maxKb == 0x80000000 && bytes.Length >= 0x17)
                    {
                        var maxBytes = BitConverter.ToUInt64(bytes, 0x0F);
                        if (maxBytes > 0)
                        {
                            memoryArray["max_capacity_gb"] = HwPowerShell.N(HwPowerShell.Round(maxBytes / (double)(1024UL * 1024 * 1024), 2));
                        }
                    }
                    else if (maxKb > 0 && maxKb != 0xFFFFFFFF)
                    {
                        memoryArray["max_capacity_gb"] = HwPowerShell.N(HwPowerShell.Round(maxKb / 1024.0 / 1024.0, 2));
                    }
                    memoryArray["error_correction"] = (int)bytes[0x06];
                    break;
                }
                case 17:
                {
                    var sizeCode = BitConverter.ToUInt16(bytes, 0x0C);
                    uint? sizeMb = null;
                    if (sizeCode == 0x7FFF && bytes.Length >= 0x20)
                    {
                        var extended = BitConverter.ToUInt32(bytes, 0x1C) & 0x7FFFFFFF;
                        if (extended > 0) { sizeMb = extended; }
                    }
                    else if (sizeCode > 0 && sizeCode != 0xFFFF)
                    {
                        sizeMb = sizeCode;
                    }
                    var memoryType = (int)bytes[0x12];
                    ushort? speed = null, configuredSpeed = null;
                    if (bytes.Length >= 0x17) { speed = BitConverter.ToUInt16(bytes, 0x15); }
                    if (bytes.Length >= 0x22) { configuredSpeed = BitConverter.ToUInt16(bytes, 0x20); }
                    if (speed == 0) { speed = null; }
                    if (configuredSpeed == 0) { configuredSpeed = null; }
                    ushort? voltage = null;
                    if (bytes.Length >= 0x28)
                    {
                        var voltageMv = BitConverter.ToUInt16(bytes, 0x26);
                        if (voltageMv > 0 && voltageMv != 0xFFFF) { voltage = voltageMv; }
                    }
                    memorySlots.Add(new JsonObject
                    {
                        ["slot"] = HwPowerShell.S(GetString(structure, bytes[0x10])),
                        ["bank"] = HwPowerShell.S(GetString(structure, bytes[0x11])),
                        ["size_mb"] = sizeMb is not null ? HwPowerShell.N((int)sizeMb.Value) : null,
                        ["size_gb"] = sizeMb is not null ? HwPowerShell.N(HwPowerShell.Round(sizeMb.Value / 1024.0, 2)) : null,
                        ["installed"] = sizeMb is not null && sizeMb > 0,
                        ["memory_type"] = MemoryTypeName(memoryType),
                        ["memory_type_code"] = memoryType,
                        ["form_factor"] = FormFactorName((int)bytes[0x0E]),
                        ["speed_mts"] = speed is not null ? HwPowerShell.N((int)speed.Value) : null,
                        ["configured_speed_mts"] = configuredSpeed is not null ? HwPowerShell.N((int)configuredSpeed.Value) : null,
                        ["voltage_mv"] = voltage is not null ? HwPowerShell.N((int)voltage.Value) : null,
                        ["manufacturer"] = HwPowerShell.S(GetString(structure, bytes[0x17])),
                        ["part_number"] = HwPowerShell.S(GetString(structure, bytes[0x1A])),
                        ["serial_number"] = HwPowerShell.S(GetString(structure, bytes[0x18])),
                        ["asset_tag"] = HwPowerShell.S(GetString(structure, bytes[0x19])),
                        ["device_set"] = (int)bytes[0x0F],
                    });
                    break;
                }
            }
        }

        if (memoryArray["slots_total"] is null && memorySlots.Count > 0)
        {
            memoryArray["slots_total"] = memorySlots.Count;
        }

        return new JsonObject
        {
            ["available"] = true,
            ["version"] = $"{raw[1]}.{raw[2]}",
            ["system"] = system,
            ["board"] = board,
            ["bios"] = bios,
            ["chassis"] = chassis,
            ["processors"] = processors,
            ["memory_slots"] = memorySlots,
            ["memory_array"] = memoryArray,
            ["structure_count"] = structures.Count,
        };
    }
}
