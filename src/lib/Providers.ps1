#requires -Version 5.1
<#
    Inventory, sensor and load providers.
    Every provider is defensive: missing WMI classes, denied access, absent
    sensors or a broken LHM installation must not abort collection.
#>

function Get-HwSystemInfo {
    [CmdletBinding()]
    param($Smbios)
    $result = [ordered]@{
        hostname        = $env:COMPUTERNAME
        manufacturer    = $null
        model           = $null
        serial_number   = $null
        uuid            = $null
        os_name         = $null
        os_version      = $null
        os_build        = $null
        os_architecture = $null
        last_boot       = $null
        is_admin        = (Test-HwAdministrator)
    }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $product = Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction SilentlyContinue
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
        $result.os_name = Test-HwRealString ([string]$os.Caption)
        $result.os_version = Test-HwRealString ([string]$os.Version)
        $result.os_build = Test-HwRealString ([string]$os.BuildNumber)
        $result.os_architecture = Test-HwRealString ([string]$os.OSArchitecture)
        if ($os.LastBootUpTime) {
            try { $result.last_boot = ([datetime]$os.LastBootUpTime).ToString('yyyy-MM-ddTHH:mm:ss') } catch { }
        }
        $manufacturer = $null
        if ($Smbios -and $Smbios.system) { $manufacturer = Test-HwRealString ([string]$Smbios.system.manufacturer) }
        if (-not $manufacturer) { $manufacturer = Test-HwRealString ([string]$computer.Manufacturer) }
        $result.manufacturer = $manufacturer

        $model = $null
        if ($Smbios -and $Smbios.system) { $model = Test-HwRealString ([string]$Smbios.system.product) }
        if (-not $model) { $model = Test-HwRealString ([string]$computer.Model) }
        $result.model = $model

        $serial = $null
        if ($Smbios -and $Smbios.system) { $serial = Test-HwRealString ([string]$Smbios.system.serial_number) }
        if (-not $serial -and $product) { $serial = Test-HwRealString ([string]$product.IdentifyingNumber) }
        if (-not $serial -and $bios) { $serial = Test-HwRealString ([string]$bios.SerialNumber) }
        $result.serial_number = $serial

        if ($product) { $result.uuid = Test-HwRealString ([string]$product.UUID) }
        if (-not $result.uuid -and $Smbios -and $Smbios.system) { $result.uuid = Test-HwRealString ([string]$Smbios.system.uuid) }
    } catch {
        # Keep nulls; the caller records the error.
        throw
    }
    return [pscustomobject]$result
}

function Get-HwPlatformProfile {
    [CmdletBinding()]
    param($Smbios, $Motherboard, $System)

    $result = [ordered]@{
        kind         = 'unknown'
        confidence   = 'low'
        chassis_type = $null
        chassis_code = $null
        manufacturer = $null
        model        = $null
        board        = $null
        reasons      = @()
    }
    $reasons = New-Object System.Collections.ArrayList

    if ($Smbios -and $Smbios.chassis) {
        if ($null -ne $Smbios.chassis.type_code) { $result.chassis_code = [int]$Smbios.chassis.type_code }
        $result.chassis_type = Test-HwRealString ([string]$Smbios.chassis.type)
        if ($null -ne $result.chassis_code) { [void]$reasons.Add(('chassis_code:{0}' -f $result.chassis_code)) }
    }
    if ($System) {
        $result.manufacturer = Test-HwRealString ([string]$System.manufacturer)
        $result.model = Test-HwRealString ([string]$System.model)
    }
    if ($Motherboard) {
        $result.board = Test-HwRealString ([string]$Motherboard.product)
    }

    $code = $result.chassis_code
    $model = [string]$result.model
    $vendor = (@($result.manufacturer, $result.board) | Where-Object { $_ }) -join ' '
    $chassis = [string]$result.chassis_type

    $finish = {
        param([string]$Kind, [string]$Confidence, [string]$Reason)
        $result.kind = $Kind
        $result.confidence = $Confidence
        [void]$reasons.Add($Reason)
        $result.reasons = @($reasons)
        return [pscustomobject]$result
    }

    # 1. Thin clients (HP t5xx/t6xx/t7xx, Wyse, IGEL, Futro): single-purpose
    #    images where the firmware model is the most reliable marker.
    $thinVendor = $vendor -match '(?i)\b(HP|Hewlett[- ]Packard|Dell|Wyse|Fujitsu|IGEL|Praim)\b'
    if ($thinVendor -and ($model -match '(?i)(\bt\d{3}\b|thin\s*client|thinpro|wyse|futro|smart\s*client)')) {
        return (& $finish 'thin_client' 'high' 'model_matches_thin_client')
    }

    # 2. Notebooks: SMBIOS chassis codes 8/9/10/14/30/31/32 or a known
    #    notebook product family (many laptops report a generic chassis).
    $laptopCodes = @(8, 9, 10, 14, 30, 31, 32)
    $laptopChassis = ($null -ne $code -and ($laptopCodes -contains [int]$code))
    if ($laptopChassis -or ($model -match '(?i)(notebook|laptop|elitebook|probook|thinkpad|latitude|inspiron|vostro|folio|chromebook|ideapad|yoga|zenbook|vivobook|surface\s*(pro|book|laptop|go))')) {
        $confidence = if ($laptopChassis) { 'high' } else { 'medium' }
        return (& $finish 'laptop' $confidence 'notebook_form_factor')
    }

    # 3. Net-tops and desktop mini/small form factor (HP ProDesk/EliteDesk
    #    DM/Mini, Lenovo ThinkCentre Tiny, Intel NUC, Dell OptiPlex Micro/MFF).
    $miniCodes = @(15, 35)
    $miniChassis = ($null -ne $code -and ($miniCodes -contains [int]$code))
    if ($miniChassis -or $chassis -match '(?i)^(space-saving|mini pc|pizza box)$' -or
        $model -match '(?i)(\bNUC\b|mini\s*pc|nettop|optiplex\s*(micro|mff)|prodesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|elitedesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|thinkcentre\s*(tiny|m\d{3}[a-z]?))') {
        $confidence = if ($miniChassis) { 'high' } else { 'medium' }
        return (& $finish 'mini_pc' $confidence 'mini_pc_form_factor')
    }

    # 4. Servers and rack/blade enclosures.
    $serverCodes = @(17, 22, 23, 28, 29)
    $serverChassis = ($null -ne $code -and ($serverCodes -contains [int]$code))
    if ($serverChassis -or $model -match '(?i)(poweredge|proliant|thinksystem|supermicro|primergy|storage\s*server)') {
        $confidence = if ($serverChassis) { 'high' } else { 'medium' }
        return (& $finish 'server' $confidence 'server_form_factor')
    }

    # 5. Classic desktop: tower/desktop/all-in-one/sealed-case chassis.
    $desktopCodes = @(3, 4, 6, 7, 13, 24)
    $desktopChassis = ($null -ne $code -and ($desktopCodes -contains [int]$code))
    if ($desktopChassis -or $chassis -match '(?i)^(desktop|low profile desktop|mini tower|tower|all in one|sealed-case pc)$') {
        $confidence = if ($desktopChassis) { 'high' } else { 'medium' }
        return (& $finish 'desktop' $confidence 'desktop_form_factor')
    }

    $result.reasons = @($reasons)
    return [pscustomobject]$result
}

function Get-HwCpuInfo {
    [CmdletBinding()]
    param($Smbios, $Sensors, [string]$AcpiTemperature)
    $result = [ordered]@{
        name                  = $null
        manufacturer          = $null
        part_number           = $null
        serial_number         = $null
        processor_id          = $null
        socket                = $null
        cores                 = $null
        threads               = $null
        base_clock_mhz        = $null
        max_clock_mhz         = $null
        current_clock_mhz     = $null
        l2_cache_kb           = $null
        l3_cache_kb           = $null
        load_pct              = $null
        temperature_c         = $null
        temperature_max_core_c = $null
        power_w               = $null
        voltage_v             = $null
        source                = @()
    }
    try {
        $processor = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $smbiosCpu = $null
        if ($Smbios -and $Smbios.processors) { $smbiosCpu = @($Smbios.processors) | Select-Object -First 1 }

        $result.name = Test-HwRealString ([string]$processor.Name)
        if (-not $result.name -and $smbiosCpu) { $result.name = Test-HwRealString ([string]$smbiosCpu.version) }
        $wmiManufacturer = Test-HwRealString ([string]$processor.Manufacturer)
        if ($wmiManufacturer -match 'GenuineIntel') { $result.manufacturer = 'Intel' }
        elseif ($wmiManufacturer -match 'AuthenticAMD') { $result.manufacturer = 'AMD' }
        elseif ($wmiManufacturer) { $result.manufacturer = $wmiManufacturer }
        elseif ($smbiosCpu) { $result.manufacturer = Test-HwRealString ([string]$smbiosCpu.manufacturer) }

        if ($smbiosCpu) {
            $result.part_number = Test-HwRealString ([string]$smbiosCpu.part_number)
            $result.serial_number = Test-HwRealString ([string]$smbiosCpu.serial_number)
            $result.socket = Test-HwRealString ([string]$smbiosCpu.socket)
        }
        if (-not $result.socket) { $result.socket = Test-HwRealString ([string]$processor.SocketDesignation) }
        $result.processor_id = Test-HwRealString ([string]$processor.ProcessorId)
        $result.cores = $processor.NumberOfCores
        $result.threads = $processor.NumberOfLogicalProcessors
        if (-not $result.cores -and $smbiosCpu) { $result.cores = $smbiosCpu.cores }
        if (-not $result.threads -and $smbiosCpu) { $result.threads = $smbiosCpu.threads }
        if ($processor.MaxClockSpeed) { $result.base_clock_mhz = [int]$processor.MaxClockSpeed }
        if ($smbiosCpu -and $smbiosCpu.max_speed_mhz -and $smbiosCpu.max_speed_mhz -le 7000) {
            $result.max_clock_mhz = [int]$smbiosCpu.max_speed_mhz
        }
        if ($processor.L2CacheSize) { $result.l2_cache_kb = [int]$processor.L2CacheSize }
        if ($processor.L3CacheSize) { $result.l3_cache_kb = [int]$processor.L3CacheSize }

        $load = $null
        $temperature = $null
        $coreMax = $null
        $power = $null
        $voltage = $null
        $clock = $null
        if ($Sensors -and $Sensors.available) {
            $load = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Load' -NamePattern '^CPU Total$'
            if ($null -eq $load) { $load = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Load' -NamePattern '^CPU Core Max$' }
            $temperature = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^CPU Package$'
            if ($null -eq $temperature) { $temperature = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^Core Max$' }
            $coreMax = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^Core Max$'
            if ($null -eq $coreMax) {
                $coreMax = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^P-Core|^E-Core|^CPU Core' -Maximum
            }
            $power = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Power' -NamePattern '^CPU Package$'
            $voltage = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Voltage' -NamePattern '^CPU Core$'
            $clock = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Clock' -NamePattern '^P-Core|^E-Core|^CPU Core' -Maximum
            if ($null -ne $temperature -and (Test-HwPlausibleTemperature $temperature)) { $result.temperature_c = Get-HwRound $temperature 1 }
            if ($null -ne $coreMax -and (Test-HwPlausibleTemperature $coreMax)) { $result.temperature_max_core_c = Get-HwRound $coreMax 1 }
            if ($null -ne $power) { $result.power_w = Get-HwRound $power 2 }
            if ($null -ne $voltage -and (Test-HwPlausibleVoltage $voltage 0.2 2.0)) { $result.voltage_v = Get-HwRound $voltage 3 }
            if ($null -ne $clock) { $result.current_clock_mhz = Get-HwRound $clock 0 }
        }
        if ($null -eq $load -and $null -ne $processor.LoadPercentage) { $load = [double]$processor.LoadPercentage }
        if ($null -eq $load) {
            try {
                $counter = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
                $load = [double]$counter.PercentProcessorTime
            } catch { }
        }
        if ($null -ne $load) { $result.load_pct = Get-HwRound $load 2 }
        if ($null -eq $result.temperature_c -and $AcpiTemperature) {
            $acpi = ConvertTo-HwDouble $AcpiTemperature
            if ($acpi -and (Test-HwPlausibleTemperature $acpi)) { $result.temperature_c = Get-HwRound $acpi 1 }
        }
        if ($null -eq $result.current_clock_mhz -and $processor.CurrentClockSpeed) {
            $result.current_clock_mhz = Get-HwRound ([double]$processor.CurrentClockSpeed) 0
        }
        $result.source = @('wmi') + $(if ($smbiosCpu) { @('smbios') } else { @() }) + $(if ($Sensors -and $Sensors.available) { @('lhm') } else { @() })
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwMemoryTypeFromWmi {
    [CmdletBinding()]
    param([int]$Code, [int]$VoltageMv = 0)
    # SMBIOS 3.x memory device types (Win32_PhysicalMemory.SMBIOSMemoryType).
    # DDR3L has no dedicated code: it is DDR3 (0x18) running at 1.35 V, so the
    # configured voltage decides between DDR3 and DDR3L.
    $map = @{
        20 = 'DDR'; 21 = 'DDR2'; 22 = 'DDR2 FB-DIMM'; 23 = 'DDR2 FB-DIMM'; 24 = 'DDR3';
        25 = 'FBD2'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4';
        31 = 'Logical non-volatile device'; 32 = 'HBM'; 33 = 'HBM2'; 34 = 'DDR5'; 35 = 'LPDDR5'; 36 = 'HBM3'
    }
    if (-not $map.ContainsKey($Code)) { return $null }
    $name = $map[$Code]
    if ($name -eq 'DDR3' -and $VoltageMv -ge 1200 -and $VoltageMv -le 1450) { return 'DDR3L' }
    return $name
}

function Get-HwMemoryInfo {
    [CmdletBinding()]
    param($Smbios, $Sensors)
    $result = [ordered]@{
        total_gb        = $null
        used_gb         = $null
        free_gb         = $null
        used_pct        = $null
        type            = $null
        speed_mts       = $null
        voltage_v       = $null
        slots_total     = $null
        slots_used      = $null
        slots_free      = $null
        temperature_max_c = $null
        modules         = @()
        modules_map     = @{}
        slots           = @()
    }
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $wmiModules = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $wmiArray = Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1
    try {
        if ($os) {
            $totalKb = [double]$os.TotalVisibleMemorySize
            $freeKb = [double]$os.FreePhysicalMemory
            if ($totalKb -gt 0) {
                $result.total_gb = Get-HwRound ($totalKb / 1MB) 2
                $result.free_gb = Get-HwRound ($freeKb / 1MB) 2
                $result.used_gb = Get-HwRound (($totalKb - $freeKb) / 1MB) 2
                $result.used_pct = Get-HwRound ((($totalKb - $freeKb) / $totalKb) * 100) 2
            }
        }

        $slots = @()
        if ($Smbios -and $Smbios.memory_slots) {
            $slots = @($Smbios.memory_slots)
        }
        if ($slots.Count -eq 0) {
            foreach ($module in $wmiModules) {
                $slots += [pscustomobject]@{
                    slot = Test-HwRealString ([string]$module.DeviceLocator)
                    bank = Test-HwRealString ([string]$module.BankLabel)
                    size_mb = [int]([double]$module.Capacity / 1MB)
                    installed = $true
                    memory_type = Get-HwMemoryTypeFromWmi -Code ([int]$module.SMBIOSMemoryType) -VoltageMv ([int]$(if ($module.ConfiguredVoltage) { $module.ConfiguredVoltage } else { 0 }))
                    form_factor = $null
                    speed_mts = if ($module.Speed) { [int]$module.Speed } else { $null }
                    configured_speed_mts = if ($module.ConfiguredClockSpeed) { [int]$module.ConfiguredClockSpeed } else { $null }
                    voltage_mv = if ($module.ConfiguredVoltage) { [int]$module.ConfiguredVoltage } else { $null }
                    manufacturer = Test-HwRealString ([string]$module.Manufacturer)
                    part_number = Test-HwRealString ([string]$module.PartNumber)
                    serial_number = Test-HwRealString ([string]$module.SerialNumber)
                    device_set = 0
                }
            }
        }

        $installedIndex = 0
        foreach ($slot in $slots) {
            $installedIndex++
            $slotName = Test-HwRealString ([string]$slot.slot)
            $slotId = Get-HwSafeId -Value $slotName -Fallback ('slot_' + $installedIndex)
            $module = $null
            if ($slot.installed) {
                $module = $wmiModules | Where-Object {
                    ((Test-HwRealString ([string]$_.DeviceLocator)) -eq $slotName) -or
                    ([double]$_.Capacity -eq ([double]$slot.size_mb * 1MB))
                } | Select-Object -First 1
            }
            $moduleObject = [ordered]@{
                id                   = $slotId
                slot                 = $slotName
                bank                 = Test-HwRealString ([string]$slot.bank)
                installed            = [bool]$slot.installed
                size_gb              = Get-HwRound $slot.size_gb 2
                type                 = Test-HwRealString ([string]$slot.memory_type)
                form_factor          = Test-HwRealString ([string]$slot.form_factor)
                speed_mts            = $slot.speed_mts
                configured_speed_mts = $slot.configured_speed_mts
                voltage_v            = if ($slot.voltage_mv) { Get-HwRound ($slot.voltage_mv / 1000) 3 } else { $null }
                manufacturer         = Test-HwRealString ([string]$slot.manufacturer)
                part_number          = Test-HwRealString ([string]$slot.part_number)
                serial_number        = Test-HwRealString ([string]$slot.serial_number)
                temperature_c        = $null
            }
            if ($module) {
                if (-not $moduleObject.manufacturer) { $moduleObject.manufacturer = Test-HwRealString ([string]$module.Manufacturer) }
                if (-not $moduleObject.part_number) { $moduleObject.part_number = Test-HwRealString ([string]$module.PartNumber) }
                if (-not $moduleObject.serial_number) { $moduleObject.serial_number = Test-HwRealString ([string]$module.SerialNumber) }
                if (-not $moduleObject.voltage_v -and $module.ConfiguredVoltage) { $moduleObject.voltage_v = Get-HwRound ([double]$module.ConfiguredVoltage / 1000) 3 }
                if (-not $moduleObject.type) {
                    $moduleObject.type = Get-HwMemoryTypeFromWmi -Code ([int]$module.SMBIOSMemoryType) -VoltageMv ([int]$(if ($module.ConfiguredVoltage) { $module.ConfiguredVoltage } else { 0 }))
                } elseif ($moduleObject.type -eq 'DDR3' -and $moduleObject.voltage_v -ge 1.2 -and $moduleObject.voltage_v -le 1.45) {
                    $moduleObject.type = 'DDR3L'
                }
                if (-not $moduleObject.speed_mts -and $module.Speed) { $moduleObject.speed_mts = [int]$module.Speed }
                if (-not $moduleObject.configured_speed_mts -and $module.ConfiguredClockSpeed) { $moduleObject.configured_speed_mts = [int]$module.ConfiguredClockSpeed }
                if (-not $moduleObject.size_gb -and $module.Capacity) { $moduleObject.size_gb = Get-HwRound ([double]$module.Capacity / 1GB) 2 }
            }
            $result.slots += [pscustomobject]$moduleObject
            if ($moduleObject.installed) { $result.modules += [pscustomobject]$moduleObject }
        }

        # Attach LHM DIMM temperatures.
        if ($Sensors -and $Sensors.available) {
            $dimmSensors = @()
            foreach ($sensor in @($Sensors.sensors)) {
                if ($sensor.hardware_type -ne 'Memory') { continue }
                if ($sensor.sensor_type -ne 'Temperature') { continue }
                if ($sensor.name -notmatch '^DIMM') { continue }
                if ($sensor.hardware_name -match 'Total Memory|Virtual Memory') { continue }
                $dimmSensors += $sensor
            }
            $dimmIndex = 0
            foreach ($module in $result.modules) {
                $match = $null
                if ($module.part_number) {
                    $match = $dimmSensors | Where-Object { $_.hardware_name -match [regex]::Escape($module.part_number.Substring(0, [Math]::Min(10, $module.part_number.Length))) } | Select-Object -First 1
                }
                if (-not $match -and $dimmIndex -lt $dimmSensors.Count) { $match = $dimmSensors[$dimmIndex] }
                if ($match -and (Test-HwPlausibleTemperature $match.value)) {
                    $module.temperature_c = Get-HwRound $match.value 2
                }
                $dimmIndex++
            }
        }

        $result.modules_map = @{}
        foreach ($module in $result.modules) {
            $result.modules_map[$module.id] = $module
        }
        $installed = @($result.modules)
        $result.slots_used = $installed.Count
        $result.slots_total = if ($Smbios -and $Smbios.memory_array.slots_total) { [int]$Smbios.memory_array.slots_total } elseif ($wmiArray) { [int]$wmiArray.MemoryDevices } else { $slots.Count }
        $result.slots_free = [Math]::Max(0, $result.slots_total - $result.slots_used)
        if ($null -eq $result.total_gb) {
            $sumGb = ($installed | Measure-Object -Property size_gb -Sum).Sum
            if ($sumGb) { $result.total_gb = Get-HwRound $sumGb 2 }
        }
        $types = @($installed | Where-Object { $_.type } | Select-Object -ExpandProperty type -Unique)
        if ($types.Count -eq 1) { $result.type = $types[0] } elseif ($types.Count -gt 1) { $result.type = 'Mixed' }
        $speeds = @($installed | Where-Object { $_.configured_speed_mts } | Select-Object -ExpandProperty configured_speed_mts -Unique)
        if ($speeds.Count -eq 0) { $speeds = @($installed | Where-Object { $_.speed_mts } | Select-Object -ExpandProperty speed_mts -Unique) }
        if ($speeds.Count -eq 1) { $result.speed_mts = $speeds[0] } elseif ($speeds.Count -gt 1) { $result.speed_mts = ($speeds | Measure-Object -Minimum).Minimum }
        $voltages = @($installed | Where-Object { $_.voltage_v } | Select-Object -ExpandProperty voltage_v -Unique)
        if ($voltages.Count -gt 0) { $result.voltage_v = $voltages[0] }
        $temps = @($installed | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $result.temperature_max_c = ($temps | Measure-Object -Maximum).Maximum }
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwPciVendorName {
    [CmdletBinding()]
    param([string]$VendorId)
    $map = @{
        '10DE' = 'NVIDIA'; '1002' = 'AMD'; '8086' = 'Intel'; '1AF4' = 'Red Hat';
        '1A03' = 'ASPEED'; '15AD' = 'VMware'; '80EE' = 'VirtualBox'; '1234' = 'QEMU';
        '102B' = 'Matrox'; '13B5' = 'ARM'
    }
    if ($VendorId -and $map.ContainsKey($VendorId.ToUpperInvariant())) { return $map[$VendorId.ToUpperInvariant()] }
    return $null
}

function Get-HwBoardPartnerName {
    [CmdletBinding()]
    param([string]$VendorId)
    $map = @{
        '1043' = 'ASUS'; '1462' = 'MSI'; '1458' = 'Gigabyte'; '3842' = 'EVGA';
        '19DA' = 'Zotac'; '196E' = 'PNY'; '10B0' = 'Gainward'; '1B4C' = 'Galax';
        '1682' = 'XFX'; '1EAE' = 'Sapphire'; '1DA2' = 'PowerColor'; '148C' = 'PowerColor';
        '1787' = 'ASRock'; '1569' = 'Palit'; '1ACC' = 'PNY'; '1028' = 'Dell';
        '103C' = 'HP'; '17AA' = 'Lenovo'; '104D' = 'Sony'; '106B' = 'Apple'
    }
    if ($VendorId -and $map.ContainsKey($VendorId.ToUpperInvariant())) { return $map[$VendorId.ToUpperInvariant()] }
    return $null
}

function Get-HwVramType {
    [CmdletBinding()]
    param([string]$Name, [string]$Vendor)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $n = $Name.ToUpperInvariant()
    if ($Vendor -eq 'NVIDIA') {
        if ($n -match 'RTX\s*40(60|4050)') { return 'GDDR6' }
        if ($n -match 'RTX\s*(4090|4080|4070|4060)') { return 'GDDR6X' }
        if ($n -match 'RTX\s*30(90|80|70\s*TI)') { return 'GDDR6X' }
        if ($n -match 'RTX\s*30(70|60|50)') { return 'GDDR6' }
        if ($n -match 'RTX\s*20|GTX\s*16') { return 'GDDR6' }
        if ($n -match 'GTX\s*10(80|70)|GTX\s*1080') { return 'GDDR5X' }
        if ($n -match 'GTX|QUADRO|TESLA') { return 'GDDR5' }
    }
    if ($Vendor -eq 'AMD') {
        if ($n -match 'RX\s*7[0-9]{3}|RX\s*6[0-9]{3}|RX\s*5[0-9]{3}') { return 'GDDR6' }
        if ($n -match 'RADEON\s*VII|VEGA') { return 'HBM2' }
        if ($n -match 'FURY|R9\s*FURY') { return 'HBM' }
        if ($n -match 'RX\s*[4-5][0-9]{2}') { return 'GDDR5' }
    }
    if ($Vendor -eq 'Intel') {
        if ($n -match 'ARC') { return 'GDDR6' }
        if ($n -match 'GRAPHICS') { return 'Shared' }
    }
    return $null
}

function Get-HwNvidiaSmiData {
    [CmdletBinding()]
    param([string]$NvidiaSmiPath)
    $exe = $null
    if ($NvidiaSmiPath -and (Test-Path -LiteralPath $NvidiaSmiPath)) { $exe = $NvidiaSmiPath }
    if (-not $exe -and (Test-Path 'C:\Windows\System32\nvidia-smi.exe')) { $exe = 'C:\Windows\System32\nvidia-smi.exe' }
    if (-not $exe) { return @() }
    $fields = 'index,name,serial,uuid,pci.device_id,pci.sub_device_id,memory.total,driver_version,vbios_version,temperature.gpu,utilization.gpu,memory.used,fan.speed,power.draw'
    try {
        $run = Invoke-HwProcess -FilePath $exe -ArgumentList @(('--query-gpu=' + $fields), '--format=csv,noheader,nounits') -TimeoutSec 20
        if ($run.ExitCode -ne 0 -and [string]::IsNullOrWhiteSpace($run.StdOut)) { return @() }
        $list = @()
        foreach ($line in ($run.StdOut -split "`r?`n")) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = @($line -split ',')
            if ($parts.Count -lt 8) { continue }
            $list += [pscustomobject]@{
                index           = ConvertTo-HwDouble $parts[0]
                name            = $parts[1].Trim()
                serial          = Test-HwRealString $parts[2].Trim()
                uuid            = Test-HwRealString $parts[3].Trim()
                pci_device_id   = $parts[4].Trim()
                pci_sub_device  = $parts[5].Trim()
                memory_total_mb = ConvertTo-HwDouble $parts[6]
                driver_version  = $parts[7].Trim()
                vbios_version   = if ($parts.Count -gt 8) { Test-HwRealString $parts[8].Trim() } else { $null }
                temperature_c   = if ($parts.Count -gt 9) { ConvertTo-HwDouble $parts[9] } else { $null }
                load_pct        = if ($parts.Count -gt 10) { ConvertTo-HwDouble $parts[10] } else { $null }
                memory_used_mb  = if ($parts.Count -gt 11) { ConvertTo-HwDouble $parts[11] } else { $null }
                fan_speed_pct   = if ($parts.Count -gt 12) { ConvertTo-HwDouble $parts[12] } else { $null }
                power_w         = if ($parts.Count -gt 13) { ConvertTo-HwDouble $parts[13] } else { $null }
            }
        }
        return $list
    } catch {
        return @()
    }
}

function Get-HwGpuInfo {
    [CmdletBinding()]
    param($Sensors, [string]$NvidiaSmiPath)
    $result = [ordered]@{
        count   = 0
        gpus    = @()
        gpu_map = @{}
    }
    try {
        $controllers = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
    } catch {
        return [pscustomobject]$result
    }
    $nvidia = @(Get-HwNvidiaSmiData -NvidiaSmiPath $NvidiaSmiPath)
    $lhmGpus = @()
    if ($Sensors -and $Sensors.available) {
        $lhmGpus = @($Sensors.hardware | Where-Object { $_.type -match '^Gpu' })
    }
    $usedLhmNames = @()
    $index = 0
    foreach ($controller in $controllers) {
        $name = Test-HwRealString ([string]$controller.Name)
        if (-not $name) { continue }
        if ($name -match 'Microsoft Basic Display|Remote Display|Parsec|Citrix|VMware SVGA|VirtualBox|Hyper-V') { continue }
        $pnp = [string]$controller.PNPDeviceID
        $vendorId = $null; $deviceId = $null; $subVendor = $null; $subDevice = $null
        if ($pnp -match 'VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})&SUBSYS_([0-9A-F]{8})') {
            $vendorId = $Matches[1]; $deviceId = $Matches[2]
            $subsys = $Matches[3]
            $subDevice = $subsys.Substring(0, 4)
            $subVendor = $subsys.Substring(4, 4)
        }
        $vendor = Get-HwPciVendorName $vendorId
        if (-not $vendor) {
            if ($name -match 'NVIDIA') { $vendor = 'NVIDIA' }
            elseif ($name -match 'AMD|Radeon') { $vendor = 'AMD' }
            elseif ($name -match 'Intel') { $vendor = 'Intel' }
        }
        $smi = $null
        if ($nvidia.Count -gt 0) {
            $smi = $nvidia | Where-Object { $_.name -eq $name } | Select-Object -First 1
            if (-not $smi -and $index -lt $nvidia.Count) { $smi = $nvidia[$index] }
        }
        $lhm = $null
        foreach ($candidate in $lhmGpus) {
            if ($usedLhmNames -contains $candidate.name) { continue }
            if ($candidate.name -eq $name -or $name.Contains($candidate.name) -or $candidate.name.Contains($name)) { $lhm = $candidate; break }
        }
        if (-not $lhm -and $lhmGpus.Count -gt $index) {
            $candidate = $lhmGpus[$index]
            if ($usedLhmNames -notcontains $candidate.name) { $lhm = $candidate }
        }
        if ($lhm) { $usedLhmNames += $lhm.name }
        $lhmHardwareName = if ($lhm) { $lhm.name } else { $name }
        $lhmHardwareType = if ($lhm) { $lhm.type } else { $null }

        $vramTotal = $null; $vramUsed = $null
        $load = $null; $temperature = $null; $hotspot = $null; $memoryTemp = $null
        $fanPct = $null; $fanRpm = $null; $power = $null
        if ($Sensors -and $Sensors.available -and $lhm) {
            $sensorFilter = @{ Snapshot = $Sensors; HardwareType = @($lhmHardwareType) }
            $vramTotal = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^GPU Memory Total$'
            $vramUsed = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^GPU Memory Used$'
            if ($null -eq $vramUsed) { $vramUsed = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^D3D Dedicated Memory Used$' }
            $load = Get-HwLhmSensorValue @sensorFilter -SensorType 'Load' -NamePattern '^GPU Core$'
            $temperature = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Core$'
            $hotspot = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Hot Spot$'
            $memoryTemp = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Memory Junction$'
            $fanPct = Get-HwLhmSensorValue @sensorFilter -SensorType 'Control' -NamePattern '^GPU Fan 1$'
            $fanRpm = Get-HwLhmSensorValue @sensorFilter -SensorType 'Fan' -NamePattern '^GPU Fan' -Maximum
            $power = Get-HwLhmSensorValue @sensorFilter -SensorType 'Power' -NamePattern '^GPU Package$'
        }
        if ($null -eq $vramTotal -and $smi -and $smi.memory_total_mb) { $vramTotal = $smi.memory_total_mb }
        if ($null -eq $vramTotal -and $controller.AdapterRAM) {
            $adapterRam = [double]$controller.AdapterRAM
            if ($adapterRam -gt 0) { $vramTotal = Get-HwRound ($adapterRam / 1MB) 0 }
        }
        if ($null -eq $vramUsed -and $smi -and $smi.memory_used_mb) { $vramUsed = $smi.memory_used_mb }
        if ($null -eq $load -and $smi -and $smi.load_pct) { $load = $smi.load_pct }
        if ($null -eq $temperature -and $smi -and $smi.temperature_c) { $temperature = $smi.temperature_c }
        if ($null -eq $fanPct -and $smi -and $smi.fan_speed_pct) { $fanPct = $smi.fan_speed_pct }
        if ($null -eq $power -and $smi -and $smi.power_w) { $power = $smi.power_w }
        $vramPct = $null
        if ($vramTotal -and $vramUsed -and $vramTotal -gt 0) { $vramPct = Get-HwRound (($vramUsed / $vramTotal) * 100) 2 }

        $gpu = [ordered]@{
            id                    = 'gpu' + $index
            index                 = $index
            name                  = $name
            vendor                = $vendor
            manufacturer          = if ($vendor) { $vendor } else { Test-HwRealString ([string]$controller.AdapterCompatibility) }
            board_partner         = Get-HwBoardPartnerName $subVendor
            pn                    = if ($vendorId -and $deviceId) { ('{0}:{1}-{2}:{3}' -f $vendorId, $deviceId, $(if ($subVendor) { $subVendor } else { '0000' }), $(if ($subDevice) { $subDevice } else { '0000' })) } else { $null }
            pn_source             = if ($vendorId -and $deviceId) { 'pci_ids' } else { $null }
            serial_number         = if ($smi) { $smi.serial } else { $null }
            uuid                  = if ($smi) { $smi.uuid } else { $null }
            pnp_device_id         = if ($pnp) { $pnp } else { $null }
            vram_total_mb         = Get-HwRound $vramTotal 0
            vram_used_mb          = Get-HwRound $vramUsed 0
            vram_used_pct         = $vramPct
            vram_type             = Get-HwVramType -Name $name -Vendor $vendor
            driver_version        = if ($smi -and $smi.driver_version) { $smi.driver_version } else { Test-HwRealString ([string]$controller.DriverVersion) }
            driver_version_windows = Test-HwRealString ([string]$controller.DriverVersion)
            driver_date           = if ($controller.DriverDate) { ([datetime]$controller.DriverDate).ToString('yyyy-MM-dd') } else { $null }
            vbios_version         = if ($smi) { $smi.vbios_version } else { $null }
            load_pct              = Get-HwRound $load 2
            temperature_c         = if (Test-HwPlausibleTemperature $temperature) { Get-HwRound $temperature 1 } else { $null }
            hotspot_c             = if (Test-HwPlausibleTemperature $hotspot) { Get-HwRound $hotspot 1 } else { $null }
            memory_temp_c         = if (Test-HwPlausibleTemperature $memoryTemp) { Get-HwRound $memoryTemp 1 } else { $null }
            fan_speed_pct         = Get-HwRound $fanPct 0
            fan_speed_rpm         = Get-HwRound $fanRpm 0
            power_w               = Get-HwRound $power 2
            virtual               = [bool]($name -match 'Virtual|VMware|Hyper-V|Parsec')
        }
        $result.gpus += [pscustomobject]$gpu
        $result.gpu_map[[string]$gpu.id] = [pscustomobject]$gpu
        $index++
    }
    $result.count = @($result.gpus).Count
    return [pscustomobject]$result
}

function Get-HwChipset {
    [CmdletBinding()]
    param($Motherboard)
    $knownAmd = @(
        'A320','B350','X370','B450','X470','A520','B550','X570','TRX40','WRX80',
        'A620','B650','B650E','X670','X670E','TRX50','WRX90',
        # Legacy AMD (AM2/AM3/FM1/FM2): matched by board model only.
        '690G','760G','780G','785G','790GX','870','880G','890FX','890GX','970','990FX','990X',
        'A55','A68H','A75','A78','A85X','A88X'
    )
    # Legacy Intel (LGA775 / Core 2 and the 5-9 series Core i chipsets). Their
    # PnP names carry slash-separated marketing strings such as
    # "82G33/G31/P35/P31", so they are matched by name token, not by a single
    # parenthesised identifier.
    $legacyIntel = @(
        '945G','945GC','945GZ','945P','946GZ','946PL','955X','975X',
        'G31','G33','G35','P31','P35','Q33','Q35','X38',
        'G41','G43','G45','P43','P45','Q43','Q45','B43','B45','X48',
        'X58','X79','X99','X299',
        'ICH7','ICH8','ICH9','ICH10'
    )
    $knownIntel = @(
        'H55','P55','H57','Q57','QM57','HM55','HM57','QS57',
        'H61','B65','Q65','Q67','H67','P67','Z68','HM65','HM67','QM67','QS67','UM67',
        'B75','Q75','Q77','Z75','Z77','H77','HM70','HM75','HM76','HM77','QM77','QS77','UM77',
        'H81','B85','Q85','Q87','Z87','H87','HM86','HM87','QM87',
        'H97','Z97','Q97','C202','C204','C206','C216','C222','C224','C226','C602','C610','C612',
        'H110','B150','Q150','Z170','H170','Q170','C236',
        'B250','Q250','Z270','H270','Q270','C246',
        'H310','B360','H370','Z370','Z390','B365',
        'H410','B460','H470','Z490','W480',
        'H510','B560','H570','Z590','W580',
        'H610','B660','H670','Z690','W680',
        'B760','H770','Z790','W790',
        'Z890','B860','H810','W880'
    )
    $allIntel = @($knownIntel + $legacyIntel)
    $allAmd = @($knownAmd)
    # Try longer codes first so that X670E/B650E win over X670/B650.
    $allIntelSorted = @($allIntel | Sort-Object -Unique | Sort-Object { $_.Length } -Descending)
    $allAmdSorted = @($allAmd | Sort-Object -Unique | Sort-Object { $_.Length } -Descending)
    try {
        $entities = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)
        foreach ($entity in $entities) {
            $name = [string]$entity.Name
            if ($name -notmatch 'LPC|eSPI|ISA bridge|FCH|chipset|PCH') { continue }
            if ($name -match '\(([A-Z]{1,2}\d{2,3}[A-Z]{0,2})\)') {
                $chip = $Matches[1]
                if ($knownAmd -contains $chip) { return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp'; generation = 'modern' } }
                if ($knownIntel -contains $chip) { return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp'; generation = 'modern' } }
                if ($chip -match '^[ABX]') { return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp'; generation = 'modern' } }
                return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp'; generation = 'modern' }
            }
            # Older drivers expose the chipset name without parentheses, e.g.
            # "Intel(R) H77 Express Chipset LPC Controller" or
            # "Intel(R) 82G33/G31/P35/P31 Express DRAM Controller". Skip
            # peripheral controllers that merely mention the chipset family
            # ("7 Series/C216 Chipset Family USB Enhanced Host Controller").
            if ($name -match '(?i)USB|SATA|PCI|Host Controller|SMBus|Audio|RAID|Thermal|Management Engine|Serial') { continue }
            foreach ($chip in $allIntelSorted) {
                if ($name -match ('(^|[^A-Za-z0-9])' + [regex]::Escape($chip) + '([^A-Za-z0-9]|$)')) {
                    $generation = if ($legacyIntel -contains $chip) { 'legacy' } else { 'modern' }
                    return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp_name'; generation = $generation }
                }
            }
            foreach ($chip in $allAmdSorted) {
                if ($name -match ('(^|[^A-Za-z0-9])' + [regex]::Escape($chip) + '([^A-Za-z0-9]|$)')) {
                    return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp_name'; generation = 'modern' }
                }
            }
        }
    } catch { }
    $product = [string]$Motherboard.product
    # Board marketing names often glue the chipset to a prefix/suffix without
    # word boundaries: P8H77-M PRO, P8Z77-V, B650M-DS3H, Z97X-UD5H. Require only
    # that the code is not preceded by a letter and not followed by a digit.
    foreach ($chip in $allIntelSorted) {
        if ($product -match ('(?<![A-Z])' + [regex]::Escape($chip) + '(?![0-9])')) {
            $generation = if ($legacyIntel -contains $chip) { 'legacy' } else { 'modern' }
            return [pscustomobject]@{ name = "Intel $chip"; source = 'board_model'; generation = $generation }
        }
    }
    foreach ($chip in $allAmdSorted) {
        if ($product -match ('(?<![A-Z])' + [regex]::Escape($chip) + '(?![0-9])')) {
            return [pscustomobject]@{ name = "AMD $chip"; source = 'board_model'; generation = 'modern' }
        }
    }
    return [pscustomobject]@{ name = 'Unknown'; source = 'none'; generation = 'unknown' }
}

function Get-HwMotherboardInfo {
    [CmdletBinding()]
    param($Smbios)
    $result = [ordered]@{
        manufacturer  = $null
        product       = $null
        part_number   = $null
        part_number_source = $null
        serial_number = $null
        version       = $null
        chipset       = $null
        chipset_source = $null
        bios_vendor   = $null
        bios_version  = $null
        bios_date     = $null
        board_type    = $null
    }
    try {
        $board = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
        $smbiosBoard = if ($Smbios) { $Smbios.board } else { $null }
        $smbiosSystem = if ($Smbios) { $Smbios.system } else { $null }
        $smbiosBios = if ($Smbios) { $Smbios.bios } else { $null }
        $result.manufacturer = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.manufacturer } else { $null }))
        if (-not $result.manufacturer) { $result.manufacturer = Test-HwRealString ([string]$board.Manufacturer) }
        $result.product = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.product } else { $null }))
        if (-not $result.product) { $result.product = Test-HwRealString ([string]$board.Product) }
        $result.serial_number = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.serial_number } else { $null }))
        if (-not $result.serial_number) { $result.serial_number = Test-HwRealString ([string]$board.SerialNumber) }
        $result.version = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.version } else { $null }))
        if (-not $result.version) { $result.version = Test-HwRealString ([string]$board.Version) }
        if ($smbiosBoard -and $null -ne $smbiosBoard.board_type) { $result.board_type = $smbiosBoard.board_type }
        $result.bios_vendor = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.vendor } else { $null }))
        if (-not $result.bios_vendor -and $bios) { $result.bios_vendor = Test-HwRealString ([string]$bios.Manufacturer) }
        $result.bios_version = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.version } else { $null }))
        if (-not $result.bios_version -and $bios) { $result.bios_version = Test-HwRealString ([string]$bios.SMBIOSBIOSVersion) }
        $result.bios_date = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.release_date } else { $null }))
        if (-not $result.bios_date -and $bios -and $bios.ReleaseDate) {
            try { $result.bios_date = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') } catch { }
        }
        $productText = [string]$result.product
        if ($productText -match '\(([A-Z0-9]{4,})\)') {
            $result.part_number = $Matches[1]
            $result.part_number_source = 'board_product_parentheses'
        } elseif ($smbiosSystem -and $smbiosSystem.product -and ([string]$smbiosSystem.product -match '^[A-Z0-9-]{4,}$')) {
            $result.part_number = Test-HwRealString ([string]$smbiosSystem.product)
            $result.part_number_source = 'system_product'
        } else {
            $result.part_number = $result.product
            $result.part_number_source = 'board_product'
        }
        $chipset = Get-HwChipset -Motherboard $result
        $result.chipset = $chipset.name
        $result.chipset_source = $chipset.source
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwCoolingInfo {
    [CmdletBinding()]
    param($Sensors, [int]$MaxFanRpm = 6000, $Platform = $null)
    $laptopLike = [bool]($Platform -and ([string]$Platform.kind -in @('laptop', 'thin_client', 'mini_pc')))
    $result = [ordered]@{
        cpu_fan_rpm            = $null
        cpu_fan_present        = $false
        pump_rpm               = $null
        pump_present           = $false
        case_fans_rpm          = @()
        case_fans_running      = 0
        liquid_cooling_present = $false
        liquid_cooling_status  = 'not_detected'
        liquid_cooling_devices = @()
        liquid_cooling_confidence = 'none'
        fans                   = @()
        fans_implausible       = @()
        fan_map                = @{}
    }
    try {
        $aioPattern = 'NZXT|Kraken|Corsair iCUE|Hydro Series|Arctic Liquid|Liquid Freezer|Thermaltake Water|Water 3.0|DeepCool (LT|LS|LE|Mystique)|MAG CORELIQUID|Galahad|Ryujin|ROG Strix LC|MasterLiquid|EK-|AIO|H150i|H115i|H100i|H60|H170i|Silent Loop|Pure Loop|Floe|Liqmax|Enermax'
        $devices = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $aioPattern } | Select-Object -ExpandProperty Name -Unique)
        $result.liquid_cooling_devices = $devices
        if ($Sensors -and $Sensors.available) {
            $fanSensors = @($Sensors.sensors | Where-Object { $_.sensor_type -eq 'Fan' -and $_.hardware_type -match 'Motherboard|SuperIO|EmbeddedController' })
            $controlSensors = @($Sensors.sensors | Where-Object { $_.sensor_type -eq 'Control' -and $_.hardware_type -match 'Motherboard|SuperIO|EmbeddedController' })
            $usedIds = @{}
            $fanIndex = 0
            $pumpSensorSeen = $false
            foreach ($sensor in $fanSensors) {
                $fanIndex++
                $rawRpm = ConvertTo-HwDouble $sensor.value
                $plausible = $null -ne $rawRpm -and $rawRpm -ge 0 -and $rawRpm -le $MaxFanRpm
                $rpm = if ($plausible) { [int][Math]::Round($rawRpm) } else { $null }
                $type = 'case'
                if ($sensor.name -match '(?i)cpu.*fan|fan.*cpu') { $type = 'cpu' }
                elseif ($sensor.name -match '(?i)pump|aio|water') { $type = 'pump' }
                elseif ($laptopLike -and $sensor.name -match '(?i)^(fan|fan\s*#?\d+|system|cooling fan|processor fan)$') { $type = 'cpu' }
                $control = $controlSensors | Where-Object { $_.name -eq $sensor.name -and $_.hardware_name -eq $sensor.hardware_name } | Select-Object -First 1
                $id = Get-HwSafeId -Value $sensor.name -Fallback ('fan_' + $fanIndex)
                if ($usedIds.ContainsKey($id)) { $id = $id + '_' + $fanIndex }
                $usedIds[$id] = $true
                $fan = [pscustomobject]@{
                    id          = $id
                    name        = $sensor.name
                    type        = $type
                    rpm         = $rpm
                    raw_rpm     = if ($null -ne $rawRpm) { Get-HwRound $rawRpm 0 } else { $null }
                    plausible   = $plausible
                    control_pct = if ($control) { Get-HwRound $control.value 0 } else { $null }
                    running     = ($null -ne $rpm -and $rpm -gt 0)
                }
                if (-not $plausible) {
                    $result.fans_implausible += $sensor.name
                    continue
                }
                $result.fans += $fan
                $result.fan_map[$id] = $fan
                if ($type -eq 'cpu' -and $null -ne $rpm) {
                    $result.cpu_fan_present = $true
                    if ($null -eq $result.cpu_fan_rpm) { $result.cpu_fan_rpm = $rpm }
                }
                if ($type -eq 'pump') {
                    # A pump header without a pump reads 0 RPM on most boards, so
                    # pump_present is only claimed when the header actually turns.
                    $pumpSensorSeen = $true
                    if ($null -ne $rpm -and $rpm -gt 0) {
                        $result.pump_present = $true
                        if ($null -eq $result.pump_rpm -or $rpm -gt $result.pump_rpm) { $result.pump_rpm = $rpm }
                    }
                }
                if ($type -eq 'case' -and $null -ne $rpm) { $result.case_fans_rpm += $rpm }
            }
        }
        $result.case_fans_running = @($result.case_fans_rpm | Where-Object { $_ -gt 0 }).Count
        # A detected AIO device implies a pump even when the header sensor is dead.
        if ($devices.Count -gt 0 -and $pumpSensorSeen) { $result.pump_present = $true }
        $pumpRunning = ($null -ne $result.pump_rpm -and $result.pump_rpm -gt 200)
        if ($devices.Count -gt 0 -or $pumpRunning) {
            $result.liquid_cooling_present = $true
            $result.liquid_cooling_status = if ($pumpRunning) { 'ok' } else { 'stopped' }
            $result.liquid_cooling_confidence = if ($devices.Count -gt 0) { 'high' } elseif ($pumpRunning) { 'high' } else { 'medium' }
        } elseif ($result.pump_present) {
            $result.liquid_cooling_confidence = 'medium'
        }
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwTemperatureInfo {
    [CmdletBinding()]
    param($Sensors, $Cpu, $Gpus, $Storage)
    $result = [ordered]@{
        cpu_package_c = $null
        cpu_core_max_c = $null
        gpu_core_c    = $null
        gpu_hotspot_c = $null
        gpu_memory_c  = $null
        vrm_c         = $null
        chipset_c     = $null
        motherboard_c = $null
        cpu_socket_c  = $null
        storage_max_c = $null
    }
    if ($Cpu) {
        $result.cpu_package_c = $Cpu.temperature_c
        $result.cpu_core_max_c = $Cpu.temperature_max_core_c
    }
    if ($Gpus -and $Gpus.gpus -and @($Gpus.gpus).Count -gt 0) {
        $first = @($Gpus.gpus)[0]
        $result.gpu_core_c = $first.temperature_c
        $result.gpu_hotspot_c = $first.hotspot_c
        $result.gpu_memory_c = $first.memory_temp_c
    }
    if ($Storage -and $Storage.disks) {
        $temps = @($Storage.disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $result.storage_max_c = ($temps | Measure-Object -Maximum).Maximum }
    }
    if ($Sensors -and $Sensors.available) {
        $boardHardware = @('Motherboard', 'SuperIO', 'EmbeddedController')
        $vrm = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'VRM|MOS' -Maximum
        $chipset = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'PCH|Chipset'
        $board = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern '^System$|^Motherboard$'
        $socket = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'CPU Socket'
        if (Test-HwPlausibleTemperature $vrm) { $result.vrm_c = Get-HwRound $vrm 1 }
        if (Test-HwPlausibleTemperature $chipset) { $result.chipset_c = Get-HwRound $chipset 1 }
        if (Test-HwPlausibleTemperature $board) { $result.motherboard_c = Get-HwRound $board 1 }
        if (Test-HwPlausibleTemperature $socket) { $result.cpu_socket_c = Get-HwRound $socket 1 }
    }
    return [pscustomobject]$result
}

function Get-HwVoltageInfo {
    [CmdletBinding()]
    param($Sensors)
    $result = [ordered]@{
        cmos_battery_v = $null
        cpu_core_v     = $null
        dimm_v         = $null
        rail_12v_v     = $null
        rail_5v_v      = $null
        rail_3v3_v     = $null
        source         = $null
    }
    if ($Sensors -and $Sensors.available) {
        $boardHardware = @('Motherboard', 'SuperIO', 'EmbeddedController')
        $cmos = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern 'CMOS|VBat|RTC|Battery'
        $vcpu = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Voltage' -NamePattern '^CPU Core$'
        $dimm = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^DIMM$|DRAM'
        $v12 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^\+?12V$'
        $v5 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^\+?5V$'
        $v33 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern 'AVCC3|3V3|3\.3V'
        if (Test-HwPlausibleVoltage $cmos 1.5 4.0) { $result.cmos_battery_v = Get-HwRound $cmos 3; $result.source = 'lhm' }
        if (Test-HwPlausibleVoltage $vcpu 0.2 2.0) { $result.cpu_core_v = Get-HwRound $vcpu 3 }
        if (Test-HwPlausibleVoltage $dimm 0.5 2.5) { $result.dimm_v = Get-HwRound $dimm 3 }
        if (Test-HwPlausibleVoltage $v12 8 16) { $result.rail_12v_v = Get-HwRound $v12 3 }
        if (Test-HwPlausibleVoltage $v5 3.5 7) { $result.rail_5v_v = Get-HwRound $v5 3 }
        if (Test-HwPlausibleVoltage $v33 2.5 4.5) { $result.rail_3v3_v = Get-HwRound $v33 3 }
    }
    return [pscustomobject]$result
}

function Get-HwAcpiThermalTemperature {
    [CmdletBinding()]
    param()
    try {
        $zones = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSAcpi_ThermalZoneTemperature' -ErrorAction Stop)
        $temps = @()
        foreach ($zone in $zones) {
            $celsius = ([double]$zone.CurrentTemperature / 10) - 273.15
            if ($celsius -gt -10 -and $celsius -lt 150) { $temps += $celsius }
        }
        if ($temps.Count -gt 0) { return ($temps | Measure-Object -Maximum).Maximum }
    } catch { }
    return $null
}

function Get-HwDiskPerformance {
    [CmdletBinding()]
    param()
    $result = @{}
    try {
        $counters = @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop)
        foreach ($counter in $counters) {
            $name = [string]$counter.Name
            if ($name -eq '_Total') { continue }
            if ($name -match '^(\d+)(\s|$)') {
                $index = [int]$Matches[1]
                $diskTime = ConvertTo-HwDouble $counter.PercentDiskTime
                $readBps = ConvertTo-HwDouble $counter.DiskReadBytesPerSec
                $writeBps = ConvertTo-HwDouble $counter.DiskWriteBytesPerSec
                $queue = ConvertTo-HwDouble $counter.AvgDiskQueueLength
                if (-not $result.ContainsKey($index)) {
                    $result[$index] = [pscustomobject]@{
                        load_pct  = if ($null -ne $diskTime) { Get-HwRound ([Math]::Min(100, [Math]::Max(0, $diskTime))) 2 } else { $null }
                        read_bps  = $readBps
                        write_bps = $writeBps
                        queue     = $queue
                    }
                } else {
                    if ($null -ne $diskTime) { $result[$index].load_pct = Get-HwRound ([Math]::Min(100, [Math]::Max(0, [Math]::Max($result[$index].load_pct, $diskTime)))) 2 }
                    $result[$index].read_bps = [double]$result[$index].read_bps + [double]$readBps
                    $result[$index].write_bps = [double]$result[$index].write_bps + [double]$writeBps
                }
            }
        }
    } catch { }
    return $result
}

function Get-HwVolumes {
    [CmdletBinding()]
    param()
    $result = [ordered]@{
        volumes    = @()
        volume_map = @{}
        by_disk    = @{}
    }
    try {
        $partitions = @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter })
        foreach ($partition in $partitions) {
            $letter = ([string]$partition.DriveLetter).Trim().TrimEnd(':')
            if ([string]::IsNullOrWhiteSpace($letter)) { continue }
            $volume = $null
            try { $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop } catch { }
            $logical = $null
            if (-not $volume) {
                $logical = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$letter`:'" -ErrorAction SilentlyContinue
            }
            $totalBytes = $null; $freeBytes = $null; $label = $null; $fileSystem = $null
            if ($volume) {
                $totalBytes = [double]$volume.Size
                $freeBytes = [double]$volume.SizeRemaining
                $label = Test-HwRealString ([string]$volume.FileSystemLabel)
                $fileSystem = Test-HwRealString ([string]$volume.FileSystem)
            } elseif ($logical) {
                $totalBytes = [double]$logical.Size
                $freeBytes = [double]$logical.FreeSpace
                $label = Test-HwRealString ([string]$logical.VolumeName)
                $fileSystem = Test-HwRealString ([string]$logical.FileSystem)
            }
            if (-not $totalBytes -or $totalBytes -le 0) { continue }
            $usedPct = if ($null -ne $freeBytes) { Get-HwRound ((($totalBytes - $freeBytes) / $totalBytes) * 100) 2 } else { $null }
            $volumeObject = [pscustomobject]@{
                id         = Get-HwSafeId -Value $letter -Fallback 'volume'
                drive_letter = $letter + ':'
                label      = $label
                file_system = $fileSystem
                disk_index = [int]$partition.DiskNumber
                total_gb   = Get-HwRound ($totalBytes / 1GB) 2
                free_gb    = if ($null -ne $freeBytes) { Get-HwRound ($freeBytes / 1GB) 2 } else { $null }
                used_gb    = if ($null -ne $freeBytes) { Get-HwRound (($totalBytes - $freeBytes) / 1GB) 2 } else { $null }
                used_pct   = $usedPct
            }
            $result.volumes += $volumeObject
            $result.volume_map[$volumeObject.id] = $volumeObject
            $diskIndex = [int]$partition.DiskNumber
            if (-not $result.by_disk.ContainsKey($diskIndex)) { $result.by_disk[$diskIndex] = @() }
            $result.by_disk[$diskIndex] += $volumeObject
        }
    } catch {
        # Fallback: logical disks without physical disk mapping.
        try {
            foreach ($logical in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)) {
                $letter = ([string]$logical.DeviceID).TrimEnd(':')
                $totalBytes = [double]$logical.Size
                $freeBytes = [double]$logical.FreeSpace
                if ($totalBytes -le 0) { continue }
                $volumeObject = [pscustomobject]@{
                    id = Get-HwSafeId -Value $letter -Fallback 'volume'
                    drive_letter = $letter + ':'
                    label = Test-HwRealString ([string]$logical.VolumeName)
                    file_system = Test-HwRealString ([string]$logical.FileSystem)
                    disk_index = $null
                    total_gb = Get-HwRound ($totalBytes / 1GB) 2
                    free_gb = Get-HwRound ($freeBytes / 1GB) 2
                    used_gb = Get-HwRound (($totalBytes - $freeBytes) / 1GB) 2
                    used_pct = Get-HwRound ((($totalBytes - $freeBytes) / $totalBytes) * 100) 2
                }
                $result.volumes += $volumeObject
                $result.volume_map[$volumeObject.id] = $volumeObject
            }
        } catch { }
    }
    return [pscustomobject]$result
}

function Get-HwDiskManufacturer {
    [CmdletBinding()]
    param([string]$Model, [string]$Serial)
    if ([string]::IsNullOrWhiteSpace($Model)) { return $null }
    $m = $Model.ToUpperInvariant()
    if ($m -match 'SAMSUNG|^MZ[VL]|^PM9|^SM9') { return 'Samsung' }
    if ($m -match 'KINGSTON|^SA2000|^SNV|^SKC|^SUV') { return 'Kingston' }
    if ($m -match 'TOSHIBA|KIOXIA|^DT01|^MG0|^MD0|^THNS') { return 'Kioxia/Toshiba' }
    if ($m -match '^ST[0-9]|SEAGATE|BARRACUDA|IRONWOLF|SKYHAWK') { return 'Seagate' }
    if ($m -match '^WD|WESTERN DIGITAL|^WDC|^WD[0-9]') { return 'Western Digital' }
    if ($m -match 'HGST|HITACHI|^HUS|^HDS|^HDN') { return 'HGST' }
    if ($m -match 'CRUCIAL|^CT[0-9]|^MX[0-9]|^BX[0-9]|^P[0-9]') { return 'Crucial' }
    if ($m -match 'INTEL|^SSDPE|^SSDSC') { return 'Intel' }
    if ($m -match 'MICRON|^MTFD|^M600|^M500') { return 'Micron' }
    if ($m -match 'SK ?HYNIX|^HFS|^PC[0-9]|^SH') { return 'SK hynix' }
    if ($m -match 'A-?DATA|^AX[0-9]|^SU[0-9]') { return 'ADATA' }
    if ($m -match 'SABRENT') { return 'Sabrent' }
    if ($m -match 'PATRIOT') { return 'Patriot' }
    if ($m -match 'CORSAIR') { return 'Corsair' }
    if ($m -match 'PLEXTOR') { return 'Plextor' }
    return 'Unknown'
}

function Find-HwLhmStorageSensors {
    [CmdletBinding()]
    param($Sensors, [string]$Model, [double]$CapacityGb)
    if ($null -eq $Sensors -or -not $Sensors.available) { return @() }
    $storages = @($Sensors.hardware | Where-Object { $_.type -eq 'Storage' })
    if ($storages.Count -eq 0) { return @() }
    $modelNormalized = ([string]$Model -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    $match = $null
    foreach ($storage in $storages) {
        $nameNormalized = ([string]$storage.name -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        if ($nameNormalized -and ($nameNormalized -eq $modelNormalized -or $nameNormalized.Contains($modelNormalized) -or $modelNormalized.Contains($nameNormalized))) { $match = $storage; break }
    }
    if (-not $match) {
        foreach ($storage in $storages) {
            $totalSensor = @($Sensors.sensors) | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name -eq $storage.name -and $_.sensor_type -eq 'Data' -and $_.name -eq 'Total Space' } | Select-Object -First 1
            if ($totalSensor -and $CapacityGb -gt 0 -and [Math]::Abs([double]$totalSensor.value - $CapacityGb) / $CapacityGb -lt 0.05) { $match = $storage; break }
        }
    }
    if (-not $match) { return @() }
    return @($Sensors.sensors | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name -eq $match.name })
}

function Get-HwStorageInfo {
    [CmdletBinding()]
    param($Sensors, $Volumes, $Performance, $AtaSmart, $SmartCtl, $Config)
    $result = [ordered]@{
        disks          = @()
        storage_map    = @{}
        smart_summary  = [ordered]@{
            disks_total    = 0
            disks_ssd      = 0
            disks_hdd      = 0
            health_min_pct = $null
            smart_failed   = 0
            temperature_max_c = $null
            total_capacity_gb = $null
        }
    }
    $physicalDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
    $pdList = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $includeAttributes = $true
    if ($Config -and $Config.PSObject.Properties['IncludeSmartAttributes']) { $includeAttributes = [bool]$Config.IncludeSmartAttributes }

    foreach ($disk in $physicalDisks) {
        $index = [int]$disk.Index
        $pd = $pdList | Where-Object { [string]$_.DeviceId -eq [string]$index } | Select-Object -First 1
        $model = Test-HwRealString ([string]$disk.Model)
        if (-not $model -and $pd) { $model = Test-HwRealString ([string]$pd.Model) }
        $serial = Test-HwRealString ([string]$disk.SerialNumber)
        if (-not $serial -and $pd) { $serial = Test-HwRealString ([string]$pd.SerialNumber) }
        $busType = if ($pd -and $pd.BusType) { [string]$pd.BusType } else { $null }
        if (-not $busType -or $busType -eq 'Unspecified') {
            if ([string]$disk.InterfaceType -match 'NVMe') { $busType = 'NVMe' }
            elseif ([string]$disk.InterfaceType -match 'SCSI|SATA') { $busType = 'SATA' }
            elseif ([string]$disk.InterfaceType) { $busType = [string]$disk.InterfaceType }
        }
        $mediaType = $null
        if ($pd -and $pd.MediaType) { $mediaType = [string]$pd.MediaType }
        if ($mediaType -notin @('HDD', 'SSD')) {
            if ($busType -eq 'NVMe' -or $model -match 'SSD|NVME|SA2000|MZ[VL]|CT[0-9]|MX[0-9]') { $mediaType = 'SSD' }
            elseif ($model -match 'ST[0-9]|WD[0-9]|DT01|MG0|HUS|MB[0-9]|HDD|BARRACUDA|IRONWOLF') { $mediaType = 'HDD' }
            else { $mediaType = 'Unknown' }
        }
        $isSsd = $mediaType -eq 'SSD'
        $capacityGb = if ($disk.Size) { Get-HwRound ([double]$disk.Size / 1GB) 2 } else { $null }
        $firmware = Test-HwRealString ([string]$disk.FirmwareRevision)
        if (-not $firmware -and $pd) { $firmware = Test-HwRealString ([string]$pd.FirmwareVersion) }
        $manufacturer = Get-HwDiskManufacturer -Model $model -Serial $serial
        $lhmSensors = @(Find-HwLhmStorageSensors -Sensors $Sensors -Model $model -CapacityGb ([double]$capacityGb))
        $reliability = $null
        try {
            if ($pd) { $reliability = $pd | Get-StorageReliabilityCounter -ErrorAction Stop }
        } catch { }
        $ataEntry = Find-HwAtaSmartForDisk -AtaSmartData $AtaSmart -Disk $disk
        $smartCtlDevice = Find-HwSmartCtlForDisk -SmartCtlData $SmartCtl -Disk $disk
        $smart = $null
        if ($smartCtlDevice -and $smartCtlDevice.smart) {
            $smart = $smartCtlDevice.smart
        } elseif ($ataEntry) {
            $smart = Get-HwSmartFromAta -AtaEntry $ataEntry
        } else {
            $lhmSmart = Get-HwSmartFromLhmStorage -Sensors $lhmSensors
            if ($lhmSmart) { $smart = $lhmSmart }
            elseif ($reliability) { $smart = Get-HwSmartFromReliability -Reliability $reliability }
        }
        if ($smart) {
            if ($null -eq $smart.temperature_c) {
                $lhmTemp = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Temperature' -and $_.name -match '^(Composite Temperature|Temperature)$' } | Select-Object -First 1)
                if ($lhmTemp.Count -gt 0 -and (Test-HwPlausibleTemperature $lhmTemp[0].value)) { $smart.temperature_c = [double]$lhmTemp[0].value }
                elseif ($reliability -and (Test-HwPlausibleTemperature $reliability.Temperature)) { $smart.temperature_c = [double]$reliability.Temperature }
            }
            if ($null -eq $smart.power_on_hours) {
                $lhmHours = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Factor' -and $_.name -eq 'Power On Hours' } | Select-Object -First 1)
                if ($lhmHours.Count -gt 0) { $smart.power_on_hours = [double]$lhmHours[0].value }
                elseif ($reliability -and $null -ne $reliability.PowerOnHours) { $smart.power_on_hours = [double]$reliability.PowerOnHours }
            }
            if ($null -eq $smart.power_cycles) {
                $lhmCycles = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Factor' -and $_.name -eq 'Power On Count' } | Select-Object -First 1)
                if ($lhmCycles.Count -gt 0) { $smart.power_cycles = [double]$lhmCycles[0].value }
            }
        }
        $health = Get-HwHealthFromSmart -Smart $smart -IsSsd $isSsd
        $temperature = $null
        if ($smart -and (Test-HwPlausibleTemperature $smart.temperature_c)) { $temperature = Get-HwRound $smart.temperature_c 1 }
        if ($null -eq $temperature) {
            $lhmTemp = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Temperature' } | Select-Object -First 1)
            if ($lhmTemp.Count -gt 0 -and (Test-HwPlausibleTemperature $lhmTemp[0].value)) { $temperature = Get-HwRound $lhmTemp[0].value 1 }
            elseif ($reliability -and (Test-HwPlausibleTemperature $reliability.Temperature)) { $temperature = Get-HwRound $reliability.Temperature 1 }
        }
        $powerOnHours = $null
        if ($smart -and $null -ne $smart.power_on_hours) { $powerOnHours = Get-HwRound $smart.power_on_hours 0 }
        $powerCycles = $null
        if ($smart -and $null -ne $smart.power_cycles) { $powerCycles = Get-HwRound $smart.power_cycles 0 }

        $diskVolumes = @()
        $usedPct = $null; $freeGb = $null; $usedGb = $null
        if ($Volumes -and $Volumes.by_disk.ContainsKey($index)) {
            $diskVolumes = @($Volumes.by_disk[$index])
            $totalBytes = 0.0; $freeBytes = 0.0
            foreach ($volume in $diskVolumes) {
                $totalBytes += [double]$volume.total_gb
                $freeBytes += [double]$volume.free_gb
            }
            if ($totalBytes -gt 0) {
                $usedPct = Get-HwRound (($totalBytes - $freeBytes) / $totalBytes * 100) 2
                $freeGb = Get-HwRound $freeBytes 2
                $usedGb = Get-HwRound ($totalBytes - $freeBytes) 2
            }
        }
        if ($null -eq $usedPct) {
            $usedSpace = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Load' -and $_.name -eq 'Used Space' } | Select-Object -First 1)
            if ($usedSpace.Count -gt 0) { $usedPct = Get-HwRound $usedSpace[0].value 2 }
        }
        $loadPct = $null; $readBps = $null; $writeBps = $null; $queue = $null
        if ($Performance -and $Performance.ContainsKey($index)) {
            $loadPct = $Performance[$index].load_pct
            $readBps = $Performance[$index].read_bps
            $writeBps = $Performance[$index].write_bps
            $queue = $Performance[$index].queue
        }

        $attrs = @()
        if ($smart -and $smart.attributes) { $attrs = @($smart.attributes) }
        $attributesOut = @()
        if ($includeAttributes) {
            foreach ($attribute in $attrs) {
                $attributesOut += [pscustomobject]@{
                    id        = $attribute.id
                    name      = $attribute.name
                    value     = $attribute.value
                    worst     = $attribute.worst
                    threshold = $attribute.threshold
                    raw       = $attribute.raw
                    raw_hex   = $attribute.raw_hex
                }
            }
        }
        $smartStatus = if ($smart) { [string]$smart.status } else { 'UNKNOWN' }
        $smartObject = [ordered]@{
            source                  = if ($smart) { [string]$smart.source } else { $null }
            status                  = $smartStatus
            temperature_c           = $temperature
            power_on_hours          = $powerOnHours
            power_cycles            = $powerCycles
            percentage_used         = if ($smart -and $null -ne $smart.percentage_used) { Get-HwRound $smart.percentage_used 0 } else { $null }
            available_spare         = if ($smart -and $null -ne $smart.available_spare) { Get-HwRound $smart.available_spare 0 } else { $null }
            available_spare_threshold = if ($smart -and $null -ne $smart.available_spare_threshold) { Get-HwRound $smart.available_spare_threshold 0 } else { $null }
            media_errors            = if ($smart -and $null -ne $smart.media_errors) { Get-HwRound $smart.media_errors 0 } else { 0 }
            critical_warning        = if ($smart -and $null -ne $smart.critical_warning) { Get-HwRound $smart.critical_warning 0 } else { 0 }
            data_written_gb         = if ($smart -and $null -ne $smart.data_written_gb) { Get-HwRound $smart.data_written_gb 2 } else { $null }
            data_read_gb            = if ($smart -and $null -ne $smart.data_read_gb) { Get-HwRound $smart.data_read_gb 2 } else { $null }
            reallocated_sectors     = if ($smart -and $null -ne $smart.reallocated_sectors) { [double]$smart.reallocated_sectors } else { 0 }
            pending_sectors         = if ($smart -and $null -ne $smart.pending_sectors) { [double]$smart.pending_sectors } else { 0 }
            uncorrectable_sectors   = if ($smart -and $null -ne $smart.uncorrectable_sectors) { [double]$smart.uncorrectable_sectors } else { 0 }
            crc_errors              = if ($smart -and $null -ne $smart.crc_errors) { [double]$smart.crc_errors } else { 0 }
            reported_uncorrect      = if ($smart -and $null -ne $smart.reported_uncorrect) { [double]$smart.reported_uncorrect } else { 0 }
            attributes_count        = $attributesOut.Count
            attributes              = $attributesOut
        }
        $diskObject = [ordered]@{
            id                   = 'disk' + $index
            index                = $index
            model                = $model
            manufacturer         = $manufacturer
            part_number          = $model
            serial_number        = $serial
            firmware             = $firmware
            media_type           = $mediaType
            bus_type             = $busType
            interface            = $busType
            capacity_gb          = $capacityGb
            health               = [ordered]@{
                percent = $health.percent
                status  = $health.status
                reasons = @($health.reasons)
                source  = $health.source
            }
            windows_health_status = if ($pd) { Test-HwRealString ([string]$pd.HealthStatus) } else { $null }
            operational_status   = if ($pd) { @($pd.OperationalStatus) -join ',' } else { $null }
            smart                = [pscustomobject]$smartObject
            temperature_c        = $temperature
            power_on_hours       = $powerOnHours
            power_cycles         = $powerCycles
            load_pct             = $loadPct
            read_bps             = $readBps
            write_bps            = $writeBps
            queue_length         = $queue
            used_pct             = $usedPct
            free_gb              = $freeGb
            used_gb              = $usedGb
            volumes              = @($diskVolumes | ForEach-Object { $_.drive_letter })
        }
        $result.disks += [pscustomobject]$diskObject
        $result.storage_map['disk' + $index] = [pscustomobject]$diskObject
    }

    $disks = @($result.disks)
    $result.smart_summary.disks_total = $disks.Count
    $result.smart_summary.disks_ssd = @($disks | Where-Object { $_.media_type -eq 'SSD' }).Count
    $result.smart_summary.disks_hdd = @($disks | Where-Object { $_.media_type -eq 'HDD' }).Count
    $result.smart_summary.smart_failed = @($disks | Where-Object { $_.smart.status -eq 'FAILED' }).Count
    $healthValues = @($disks | Where-Object { $null -ne $_.health.percent } | ForEach-Object { $_.health.percent })
    if ($healthValues.Count -gt 0) { $result.smart_summary.health_min_pct = ($healthValues | Measure-Object -Minimum).Minimum }
    $tempValues = @($disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
    if ($tempValues.Count -gt 0) { $result.smart_summary.temperature_max_c = ($tempValues | Measure-Object -Maximum).Maximum }
    $capacityValues = @($disks | Where-Object { $null -ne $_.capacity_gb } | Select-Object -ExpandProperty capacity_gb)
    if ($capacityValues.Count -gt 0) { $result.smart_summary.total_capacity_gb = Get-HwRound (($capacityValues | Measure-Object -Sum).Sum) 2 }
    return [pscustomobject]$result
}
