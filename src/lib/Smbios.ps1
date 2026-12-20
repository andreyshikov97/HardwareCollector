#requires -Version 5.1
<#
    SMBIOS parsing (raw firmware table). Used for inventory data that WMI does
    not expose reliably: CPU part/serial numbers, motherboard part number,
    exact memory slot population, module part/serial numbers, etc.
#>

if (-not ('HwCollectorFw.Native' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace HwCollectorFw {
    public static class Native {
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, IntPtr buffer, uint bufferSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, byte[] buffer, uint bufferSize);
    }
}
'@
}

$script:HwSmbiosRawCache = $null

function Get-HwSmbiosRaw {
    [CmdletBinding()]
    param()
    if ($null -ne $script:HwSmbiosRawCache) { return ,$script:HwSmbiosRawCache }

    $signature = [uint32]0x52534D42 # 'RSMB'
    $size = [HwCollectorFw.Native]::GetSystemFirmwareTable($signature, 0, [IntPtr]::Zero, 0)
    if ($size -le 8) {
        throw 'GetSystemFirmwareTable(RSMB) returned no data.'
    }
    $buffer = New-Object byte[] $size
    $written = [HwCollectorFw.Native]::GetSystemFirmwareTable($signature, 0, $buffer, $size)
    if ($written -le 8) {
        throw 'GetSystemFirmwareTable(RSMB) failed.'
    }
    if ($written -lt $buffer.Length) {
        $buffer = $buffer[0..($written - 1)]
    }
    $script:HwSmbiosRawCache = $buffer
    return ,$buffer
}

function Get-HwSmbiosString {
    [CmdletBinding()]
    param($Structure, [int]$Index)
    if ($null -eq $Structure -or $Index -le 0) { return $null }
    $strings = $Structure.Strings
    if ($Index -gt $strings.Count) { return $null }
    return (Test-HwRealString $strings[$Index - 1])
}

function Get-HwSmbiosStructures {
    [CmdletBinding()]
    param([byte[]]$Raw)

    if ($null -eq $Raw) { $Raw = Get-HwSmbiosRaw }
    if ($Raw.Length -lt 16) { throw 'SMBIOS table is too short.' }

    $tableLength = [BitConverter]::ToUInt32($Raw, 4)
    $end = [Math]::Min($Raw.Length, 8 + [int]$tableLength)
    $position = 8
    $result = New-Object System.Collections.Generic.List[object]

    while ($position + 4 -le $end) {
        $type = [int]$Raw[$position]
        $length = [int]$Raw[$position + 1]
        if ($length -lt 4 -or ($position + $length) -gt $end) { break }

        $handle = [BitConverter]::ToUInt16($Raw, $position + 2)
        $bytes = New-Object byte[] $length
        [Array]::Copy($Raw, $position, $bytes, 0, $length)

        $strings = New-Object System.Collections.Generic.List[string]
        $cursor = $position + $length
        while ($cursor -lt $end) {
            if ($Raw[$cursor] -eq 0) {
                # Empty string list: two consecutive NUL bytes end the structure.
                if ($cursor + 1 -lt $end -and $Raw[$cursor + 1] -eq 0) {
                    $cursor += 2
                    break
                }
                $cursor++
                continue
            }
            $start = $cursor
            while ($cursor -lt $end -and $Raw[$cursor] -ne 0) { $cursor++ }
            $text = [Text.Encoding]::ASCII.GetString($Raw, $start, $cursor - $start).Trim()
            $strings.Add($text)
            if ($cursor -lt $end -and $Raw[$cursor] -eq 0) {
                if ($cursor + 1 -lt $end -and $Raw[$cursor + 1] -eq 0) {
                    $cursor += 2
                    break
                }
                $cursor++
            }
        }

        $result.Add([pscustomobject]@{
            Type    = $type
            Handle  = $handle
            Length  = $length
            Bytes   = $bytes
            Strings = $strings.ToArray()
            Offset  = $position
        })

        if ($type -eq 127) { break }
        if ($cursor -le $position) { break }
        $position = $cursor
    }
    return $result.ToArray()
}

function Get-HwSmbiosMemoryTypeName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'DRAM'; 0x04 = 'EDRAM'; 0x05 = 'VRAM';
        0x06 = 'SRAM'; 0x07 = 'RAM'; 0x08 = 'ROM'; 0x09 = 'FLASH'; 0x0A = 'EEPROM';
        0x0B = 'FEPROM'; 0x0C = 'EPROM'; 0x0D = 'CDRAM'; 0x0E = '3DRAM'; 0x0F = 'SDRAM';
        0x10 = 'SGRAM'; 0x11 = 'RDRAM'; 0x12 = 'DDR'; 0x13 = 'DDR2'; 0x14 = 'DDR2 FB-DIMM';
        0x18 = 'DDR3'; 0x19 = 'FBD2'; 0x1A = 'DDR4'; 0x1B = 'LPDDR'; 0x1C = 'LPDDR2';
        0x1D = 'LPDDR3'; 0x1E = 'LPDDR4'; 0x1F = 'Logical non-volatile device';
        0x20 = 'HBM'; 0x21 = 'HBM2'; 0x22 = 'DDR5'; 0x23 = 'LPDDR5'; 0x24 = 'HBM3'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return "Unknown (0x{0:X2})" -f $Code
}

function Get-HwSmbiosChassisTypeName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'Desktop'; 0x04 = 'Low Profile Desktop';
        0x05 = 'Pizza Box'; 0x06 = 'Mini Tower'; 0x07 = 'Tower'; 0x08 = 'Portable';
        0x09 = 'Laptop'; 0x0A = 'Notebook'; 0x0B = 'Hand Held'; 0x0C = 'Docking Station';
        0x0D = 'All in One'; 0x0E = 'Sub Notebook'; 0x0F = 'Space-saving'; 0x10 = 'Lunch Box';
        0x11 = 'Main Server Chassis'; 0x12 = 'Expansion Chassis'; 0x13 = 'Sub Chassis';
        0x14 = 'Bus Expansion Chassis'; 0x15 = 'Peripheral Chassis'; 0x16 = 'RAID Chassis';
        0x17 = 'Rack Mount Chassis'; 0x18 = 'Sealed-case PC'; 0x19 = 'Multi-system Chassis';
        0x1A = 'Compact PCI'; 0x1B = 'Advanced TCA'; 0x1C = 'Blade'; 0x1D = 'Blade Enclosure';
        0x1E = 'Tablet'; 0x1F = 'Convertible'; 0x20 = 'Detachable'; 0x21 = 'IoT Gateway';
        0x22 = 'Embedded PC'; 0x23 = 'Mini PC'; 0x24 = 'Stick PC'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return 'Unknown'
}

function Get-HwSmbiosFormFactorName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'SIMM'; 0x04 = 'SIP'; 0x05 = 'Chip';
        0x06 = 'DIP'; 0x07 = 'ZIP'; 0x08 = 'Proprietary Card'; 0x09 = 'DIMM';
        0x0A = 'TSOP'; 0x0B = 'Row of chips'; 0x0C = 'RIMM'; 0x0D = 'SODIMM';
        0x0E = 'SRIMM'; 0x0F = 'FB-DIMM'; 0x10 = 'Die'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return 'Unknown'
}

function Get-HwSmbiosData {
    [CmdletBinding()]
    param()
    $raw = Get-HwSmbiosRaw
    $structures = Get-HwSmbiosStructures -Raw $raw

    $system = [ordered]@{
        manufacturer = $null; product = $null; version = $null; serial_number = $null;
        uuid = $null; sku = $null; family = $null
    }
    $board = [ordered]@{
        manufacturer = $null; product = $null; version = $null; serial_number = $null;
        asset_tag = $null; board_type = $null
    }
    $bios = [ordered]@{ vendor = $null; version = $null; release_date = $null }
    $chassis = [ordered]@{ type = $null; type_code = $null; lock_present = $null; asset_tag = $null; sku = $null }
    $processors = New-Object System.Collections.Generic.List[object]
    $memorySlots = New-Object System.Collections.Generic.List[object]
    $memoryArray = [ordered]@{ slots_total = $null; max_capacity_gb = $null; error_correction = $null }

    foreach ($structure in $structures) {
        $bytes = $structure.Bytes
        switch ($structure.Type) {
            1 {
                $system.manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $system.product = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                $system.version = Get-HwSmbiosString $structure ([int]$bytes[0x06])
                $system.serial_number = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                if ($bytes.Length -ge 0x19) {
                    try {
                        $uuidBytes = [byte[]]$bytes[0x08..0x17]
                        $system.uuid = [guid]::new($uuidBytes).Guid
                    } catch {
                        $system.uuid = $null
                    }
                }
                if ($bytes.Length -ge 0x1A) { $system.sku = Get-HwSmbiosString $structure ([int]$bytes[0x19]) }
                if ($bytes.Length -ge 0x1B) { $system.family = Get-HwSmbiosString $structure ([int]$bytes[0x1A]) }
            }
            2 {
                $board.manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $board.product = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                $board.version = Get-HwSmbiosString $structure ([int]$bytes[0x06])
                $board.serial_number = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                $board.asset_tag = Get-HwSmbiosString $structure ([int]$bytes[0x08])
                if ($bytes.Length -ge 0x0E) { $board.board_type = [int]$bytes[0x0D] }
            }
            0 {
                $bios.vendor = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $bios.version = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                if ($bytes.Length -ge 0x09) {
                    $date = Get-HwSmbiosString $structure ([int]$bytes[0x08])
                    if ($date -match '^\d{2}/\d{2}/\d{4}$') {
                        try { $date = ([datetime]::ParseExact($date, 'MM/dd/yyyy', [Globalization.CultureInfo]::InvariantCulture)).ToString('yyyy-MM-dd') } catch { }
                    }
                    $bios.release_date = $date
                }
            }
            3 {
                # SMBIOS type 3 (System Enclosure): 0x04 manufacturer,
                # 0x05 type (bit 7 lock, bits 0..6 chassis type), 0x06 version,
                # 0x07 serial, 0x08 asset tag, 0x09 SKU.
                if ($bytes.Length -ge 0x07) {
                    $chassis.lock_present = [bool]($bytes[0x05] -band 0x80)
                    $chassis.type_code = [int]($bytes[0x05] -band 0x7F)
                    $chassis.type = Get-HwSmbiosChassisTypeName $chassis.type_code
                }
                if ($bytes.Length -ge 0x09) { $chassis.asset_tag = Get-HwSmbiosString $structure ([int]$bytes[0x08]) }
                if ($bytes.Length -ge 0x0A) { $chassis.sku = Get-HwSmbiosString $structure ([int]$bytes[0x09]) }
            }
            4 {
                $socket = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                $version = Get-HwSmbiosString $structure ([int]$bytes[0x10])
                $serial = $null
                $part = $null
                if ($bytes.Length -ge 0x23) {
                    $serial = Get-HwSmbiosString $structure ([int]$bytes[0x20])
                    $part = Get-HwSmbiosString $structure ([int]$bytes[0x22])
                }
                $cores = $null; $threads = $null; $coresEnabled = $null
                if ($bytes.Length -ge 0x26) {
                    $cores = [int]$bytes[0x23]
                    $coresEnabled = [int]$bytes[0x24]
                    $threads = [int]$bytes[0x25]
                }
                if ($bytes.Length -ge 0x2E) {
                    if ($cores -eq 0xFF) {
                        $cores2 = [BitConverter]::ToUInt16($bytes, 0x2A)
                        if ($cores2 -gt 0) { $cores = $cores2 }
                    }
                    if ($coresEnabled -eq 0xFF) {
                        $enabled2 = [BitConverter]::ToUInt16($bytes, 0x2C)
                        if ($enabled2 -gt 0) { $coresEnabled = $enabled2 }
                    }
                    if ($threads -eq 0xFF) {
                        $threads2 = [BitConverter]::ToUInt16($bytes, 0x28)
                        if ($threads2 -gt 0) { $threads = $threads2 }
                    }
                }
                $maxSpeed = $null; $currentSpeed = $null
                if ($bytes.Length -ge 0x18) {
                    $maxSpeed = [BitConverter]::ToUInt16($bytes, 0x14)
                    $currentSpeed = [BitConverter]::ToUInt16($bytes, 0x16)
                }
                $processors.Add([pscustomobject]@{
                    socket          = $socket
                    manufacturer    = $manufacturer
                    version         = $version
                    serial_number   = $serial
                    part_number     = $part
                    cores           = $cores
                    cores_enabled   = $coresEnabled
                    threads         = $threads
                    max_speed_mhz   = if ($maxSpeed -gt 0) { $maxSpeed } else { $null }
                    current_speed_mhz = if ($currentSpeed -gt 0) { $currentSpeed } else { $null }
                })
            }
            16 {
                $slots = [BitConverter]::ToUInt16($bytes, 0x0D)
                $memoryArray.slots_total = $slots
                $maxKb = [BitConverter]::ToUInt32($bytes, 0x07)
                if ($maxKb -eq 0x80000000 -and $bytes.Length -ge 0x17) {
                    $maxBytes = [BitConverter]::ToUInt64($bytes, 0x0F)
                    if ($maxBytes -gt 0) { $memoryArray.max_capacity_gb = Get-HwRound ($maxBytes / 1GB) 2 }
                } elseif ($maxKb -gt 0 -and $maxKb -ne 0xFFFFFFFF) {
                    $memoryArray.max_capacity_gb = Get-HwRound ($maxKb / 1024 / 1024) 2
                }
                $memoryArray.error_correction = [int]$bytes[0x06]
            }
            17 {
                $sizeCode = [BitConverter]::ToUInt16($bytes, 0x0C)
                $sizeMb = $null
                if ($sizeCode -eq 0x7FFF -and $bytes.Length -ge 0x20) {
                    $extended = [BitConverter]::ToUInt32($bytes, 0x1C) -band 0x7FFFFFFF
                    if ($extended -gt 0) { $sizeMb = $extended }
                } elseif ($sizeCode -gt 0 -and $sizeCode -ne 0xFFFF) {
                    $sizeMb = $sizeCode
                }
                $memoryType = [int]$bytes[0x12]
                $speed = $null; $configuredSpeed = $null
                if ($bytes.Length -ge 0x17) { $speed = [BitConverter]::ToUInt16($bytes, 0x15) }
                if ($bytes.Length -ge 0x22) { $configuredSpeed = [BitConverter]::ToUInt16($bytes, 0x20) }
                if ($speed -eq 0) { $speed = $null }
                if ($configuredSpeed -eq 0) { $configuredSpeed = $null }
                $voltage = $null
                if ($bytes.Length -ge 0x28) {
                    $voltageMv = [BitConverter]::ToUInt16($bytes, 0x26)
                    if ($voltageMv -gt 0 -and $voltageMv -ne 0xFFFF) { $voltage = $voltageMv }
                }
                $slot = Get-HwSmbiosString $structure ([int]$bytes[0x10])
                $bank = Get-HwSmbiosString $structure ([int]$bytes[0x11])
                $manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x17])
                $serial = Get-HwSmbiosString $structure ([int]$bytes[0x18])
                $asset = Get-HwSmbiosString $structure ([int]$bytes[0x19])
                $part = Get-HwSmbiosString $structure ([int]$bytes[0x1A])
                $formFactor = [int]$bytes[0x0E]
                $memorySlots.Add([pscustomobject]@{
                    slot                 = $slot
                    bank                 = $bank
                    size_mb              = if ($null -ne $sizeMb) { [int]$sizeMb } else { $null }
                    size_gb              = if ($null -ne $sizeMb) { Get-HwRound ($sizeMb / 1024) 2 } else { $null }
                    installed            = ($null -ne $sizeMb -and $sizeMb -gt 0)
                    memory_type          = Get-HwSmbiosMemoryTypeName $memoryType
                    memory_type_code     = $memoryType
                    form_factor          = Get-HwSmbiosFormFactorName $formFactor
                    speed_mts            = $speed
                    configured_speed_mts = $configuredSpeed
                    voltage_mv           = $voltage
                    manufacturer         = $manufacturer
                    part_number          = $part
                    serial_number        = $serial
                    asset_tag            = $asset
                    device_set           = [int]$bytes[0x0F]
                })
            }
        }
    }

    # Fallback: if type 16 was not present, count slots from type 17 entries.
    if ($null -eq $memoryArray.slots_total -and $memorySlots.Count -gt 0) {
        $memoryArray.slots_total = $memorySlots.Count
    }

    return [pscustomobject]@{
        available    = $true
        version      = ('{0}.{1}' -f $raw[1], $raw[2])
        system       = [pscustomobject]$system
        board        = [pscustomobject]$board
        bios         = [pscustomobject]$bios
        chassis      = [pscustomobject]$chassis
        processors   = $processors.ToArray()
        memory_slots = $memorySlots.ToArray()
        memory_array = [pscustomobject]$memoryArray
        structure_count = @($structures).Count
    }
}
