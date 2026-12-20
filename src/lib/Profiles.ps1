#requires -Version 5.1
<#
    HwCollector 1.0.3 - document projections.

    The collector gathers one internal hardware document, then writes two
    independent JSON files on different schedules:
      * hw_state.json     - variable metrics and component models (15 minutes);
      * hw_inventory.json - inventory identity: S/N, P/N, part numbers and the
                            configuration hashes used for replacement triggers
                            (twice a day).
#>

function Get-HwObjectField {
    [CmdletBinding()]
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $value = $null
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { $value = $Object[$Name] }
    } else {
        $property = $Object.PSObject.Properties[$Name]
        if ($property) { $value = $property.Value }
    }
    if ($null -eq $value) { return $null }
    if ($value -is [string] -or $value.GetType().IsValueType) { return $value }
    # Do not let PowerShell unroll arrays/dictionaries into the pipeline: an
    # empty array must remain an array, a one-element array must stay an array.
    return ,$value
}

function Select-HwFields {
    [CmdletBinding()]
    param($Object, [string[]]$Names)
    $result = [ordered]@{}
    foreach ($name in $Names) {
        $result[$name] = Get-HwObjectField -Object $Object -Name $name
    }
    return $result
}

function Get-HwShortHash {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        $hash = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return (($hash[0..7] | ForEach-Object { $_.ToString('x2') }) -join '')
}

function ConvertTo-HwHashPart {
    [CmdletBinding()]
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [bool]) { if ($Value) { return '1' } else { return '0' } }
    if ($Value -is [System.IFormattable]) {
        return ([string]$Value.ToString($null, [Globalization.CultureInfo]::InvariantCulture)).Trim().ToUpperInvariant()
    }
    return ([string]$Value).Trim().ToUpperInvariant()
}

function Get-HwStateDocument {
    [CmdletBinding()]
    param($Document)

    $state = [ordered]@{
        schema            = 2
        collector         = (Select-HwFields $Document.collector @('name', 'version', 'mode', 'host', 'fqdn', 'duration_ms', 'errors'))
        collected_at      = (Get-HwObjectField $Document 'collected_at')
        collected_at_unix = (Get-HwObjectField $Document 'collected_at_unix')
        uptime_seconds    = (Get-HwObjectField $Document 'uptime_seconds')
        system            = (Select-HwFields $Document.system @('hostname', 'manufacturer', 'model', 'os_name', 'os_version', 'os_build', 'os_architecture', 'last_boot', 'is_admin'))
        motherboard       = (Select-HwFields $Document.motherboard @('manufacturer', 'product', 'version', 'chipset', 'chipset_source', 'bios_vendor', 'bios_version', 'bios_date', 'board_type'))
        platform          = (Select-HwFields $Document.platform @('kind', 'confidence', 'chassis_type', 'chassis_code', 'reasons'))
        cpu               = (Select-HwFields $Document.cpu @('name', 'manufacturer', 'socket', 'cores', 'threads', 'current_clock_mhz', 'load_pct', 'temperature_c', 'temperature_max_core_c', 'power_w', 'voltage_v', 'source'))
    }
    $state.collector['mode'] = 'State'

    # Memory: module identity is limited to slot/type/speed/size/temperature.
    $memory = Select-HwFields $Document.memory @('total_gb', 'used_gb', 'free_gb', 'used_pct', 'type', 'speed_mts', 'voltage_v', 'slots_total', 'slots_used', 'slots_free', 'temperature_max_c')
    $memoryModules = @()
    $memoryMap = [ordered]@{}
    foreach ($module in (Get-HwObjectField $Document.memory 'modules')) {
        $item = Select-HwFields $module @('id', 'slot', 'bank', 'installed', 'size_gb', 'type', 'form_factor', 'configured_speed_mts', 'temperature_c')
        $memoryModules += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $memoryMap[$id] = $item }
    }
    $memory['modules'] = @($memoryModules)
    $memory['modules_map'] = $memoryMap
    $state['memory'] = $memory

    # GPUs: model/vendor/state only; serials, P/N and firmware live in inventory.
    $gpuList = @()
    $gpuMap = [ordered]@{}
    foreach ($gpu in (Get-HwObjectField $Document.gpus 'gpus')) {
        $item = Select-HwFields $gpu @('id', 'index', 'name', 'vendor', 'manufacturer', 'board_partner', 'vram_total_mb', 'vram_used_mb', 'vram_used_pct', 'vram_type', 'load_pct', 'temperature_c', 'hotspot_c', 'memory_temp_c', 'fan_speed_pct', 'fan_speed_rpm', 'power_w', 'virtual')
        $gpuList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $gpuMap[$id] = $item }
    }
    $state['gpus'] = [ordered]@{
        count   = @($gpuList).Count
        gpus    = @($gpuList)
        gpu_map = $gpuMap
    }

    # Storage: model, capacity, health and runtime counters; no serial/firmware/attributes.
    $diskList = @()
    $diskMap = [ordered]@{}
    foreach ($disk in (Get-HwObjectField $Document.storage 'disks')) {
        $item = Select-HwFields $disk @('id', 'index', 'model', 'manufacturer', 'media_type', 'bus_type', 'interface', 'capacity_gb', 'temperature_c', 'power_on_hours', 'power_cycles', 'load_pct', 'read_bps', 'write_bps', 'queue_length', 'used_pct', 'free_gb', 'used_gb', 'volumes')
        $sourceHealth = Get-HwObjectField $disk 'health'
        $item['health'] = Select-HwFields $sourceHealth @('percent', 'status', 'reasons', 'source')
        $sourceSmart = Get-HwObjectField $disk 'smart'
        $item['smart'] = Select-HwFields $sourceSmart @('source', 'status', 'temperature_c', 'power_on_hours', 'power_cycles', 'percentage_used', 'available_spare', 'available_spare_threshold', 'media_errors', 'critical_warning', 'data_written_gb', 'data_read_gb', 'reallocated_sectors', 'pending_sectors', 'uncorrectable_sectors', 'crc_errors', 'reported_uncorrect', 'attributes_count')
        $diskList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $diskMap[$id] = $item }
    }
    $state['storage'] = [ordered]@{
        disks         = @($diskList)
        storage_map   = $diskMap
        smart_summary = (Select-HwFields $Document.storage.smart_summary @('disks_total', 'disks_ssd', 'disks_hdd', 'health_min_pct', 'smart_failed', 'temperature_max_c', 'total_capacity_gb'))
    }

    # Cooling: names, RPM and controls (fan LLD is part of the state template).
    $fanList = @()
    $fanMap = [ordered]@{}
    foreach ($fan in (Get-HwObjectField $Document.cooling 'fans')) {
        $item = Select-HwFields $fan @('id', 'name', 'type', 'rpm', 'raw_rpm', 'plausible', 'control_pct', 'running')
        $fanList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $fanMap[$id] = $item }
    }
    $state['cooling'] = Select-HwFields $Document.cooling @('cpu_fan_rpm', 'cpu_fan_present', 'pump_rpm', 'pump_present', 'case_fans_rpm', 'case_fans_running', 'liquid_cooling_present', 'liquid_cooling_status', 'liquid_cooling_devices', 'liquid_cooling_confidence', 'fans_implausible')
    $state['cooling']['fans'] = @($fanList)
    $state['cooling']['fan_map'] = $fanMap

    $state['temperatures'] = Select-HwFields $Document.temperatures @('cpu_package_c', 'cpu_core_max_c', 'gpu_core_c', 'gpu_hotspot_c', 'gpu_memory_c', 'vrm_c', 'chipset_c', 'motherboard_c', 'cpu_socket_c', 'storage_max_c')
    $state['voltages'] = Select-HwFields $Document.voltages @('cmos_battery_v', 'cpu_core_v', 'dimm_v', 'rail_12v_v', 'rail_5v_v', 'rail_3v3_v', 'source')
    $state['summary'] = Select-HwFields $Document.summary @('health_status', 'issues_total', 'issues_critical', 'issues_warning', 'cpu_load_pct', 'cpu_temperature_c', 'gpu_load_pct', 'gpu_temperature_c', 'ram_used_pct', 'ram_total_gb', 'disk_load_pct', 'disk_temperature_max_c', 'disk_health_min_pct', 'disk_status_worst', 'smart_failed', 'fans_total', 'fans_running', 'fans_implausible', 'liquid_cooling_present', 'cmos_battery_v', 'uptime_seconds')
    $issueList = @()
    foreach ($issue in (Get-HwObjectField $Document 'issues')) {
        $issueList += Select-HwFields $issue @('code', 'severity', 'message')
    }
    $state['issues'] = @($issueList)
    return $state
}

function Get-HwInventoryDocument {
    [CmdletBinding()]
    param($Document)

    $inventory = [ordered]@{
        schema            = 2
        collector         = (Select-HwFields $Document.collector @('name', 'version', 'mode', 'host', 'fqdn', 'duration_ms', 'errors'))
        collected_at      = (Get-HwObjectField $Document 'collected_at')
        collected_at_unix = (Get-HwObjectField $Document 'collected_at_unix')
        uptime_seconds    = (Get-HwObjectField $Document 'uptime_seconds')
        system            = (Select-HwFields $Document.system @('hostname', 'manufacturer', 'model', 'serial_number', 'uuid', 'os_name', 'os_version', 'os_build', 'os_architecture', 'last_boot', 'is_admin'))
        motherboard       = (Select-HwFields $Document.motherboard @('manufacturer', 'product', 'part_number', 'part_number_source', 'serial_number', 'version', 'chipset', 'chipset_source', 'bios_vendor', 'bios_version', 'bios_date', 'board_type'))
        platform          = (Select-HwFields $Document.platform @('kind', 'confidence', 'chassis_type', 'chassis_code', 'manufacturer', 'model', 'board', 'reasons'))
        cpu               = (Select-HwFields $Document.cpu @('name', 'manufacturer', 'part_number', 'serial_number', 'processor_id', 'socket', 'cores', 'threads', 'base_clock_mhz', 'max_clock_mhz', 'l2_cache_kb', 'l3_cache_kb'))
    }
    $inventory.collector['mode'] = 'Inventory'

    # Memory inventory: SPD fields, including S/N and P/N.
    $memory = Select-HwFields $Document.memory @('total_gb', 'type', 'speed_mts', 'voltage_v', 'slots_total', 'slots_used', 'slots_free')
    $moduleFields = @('id', 'slot', 'bank', 'installed', 'size_gb', 'type', 'form_factor', 'speed_mts', 'configured_speed_mts', 'voltage_v', 'manufacturer', 'part_number', 'serial_number')
    $modules = @()
    $modulesMap = [ordered]@{}
    foreach ($module in (Get-HwObjectField $Document.memory 'modules')) {
        $item = Select-HwFields $module $moduleFields
        $modules += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $modulesMap[$id] = $item }
    }
    $slots = @()
    foreach ($slot in (Get-HwObjectField $Document.memory 'slots')) {
        $slots += Select-HwFields $slot $moduleFields
    }
    $memory['modules'] = @($modules)
    $memory['slots'] = @($slots)
    $memory['modules_map'] = $modulesMap
    $inventory['memory'] = $memory

    # GPU inventory: PCI IDs, P/N, S/N, UUID, VBIOS/driver.
    $gpuFields = @('id', 'index', 'name', 'vendor', 'manufacturer', 'board_partner', 'pn', 'pn_source', 'serial_number', 'uuid', 'pnp_device_id', 'vram_total_mb', 'vram_type', 'driver_version', 'driver_version_windows', 'driver_date', 'vbios_version', 'virtual')
    $gpuList = @()
    $gpuMap = [ordered]@{}
    foreach ($gpu in (Get-HwObjectField $Document.gpus 'gpus')) {
        $item = Select-HwFields $gpu $gpuFields
        $gpuList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $gpuMap[$id] = $item }
    }
    $inventory['gpus'] = [ordered]@{
        count   = @($gpuList).Count
        gpus    = @($gpuList)
        gpu_map = $gpuMap
    }

    # Storage inventory: model, P/N, S/N, firmware, capacity, SMART identity/health.
    $diskFields = @('id', 'index', 'model', 'manufacturer', 'part_number', 'serial_number', 'firmware', 'media_type', 'bus_type', 'interface', 'capacity_gb', 'volumes')
    $smartFields = @('source', 'status', 'power_on_hours', 'power_cycles', 'percentage_used', 'available_spare', 'available_spare_threshold', 'media_errors', 'critical_warning', 'data_written_gb', 'data_read_gb', 'reallocated_sectors', 'pending_sectors', 'uncorrectable_sectors', 'crc_errors', 'reported_uncorrect')
    $diskList = @()
    $diskMap = [ordered]@{}
    foreach ($disk in (Get-HwObjectField $Document.storage 'disks')) {
        $item = Select-HwFields $disk $diskFields
        $item['health'] = Select-HwFields (Get-HwObjectField $disk 'health') @('percent', 'status', 'reasons', 'source')
        $item['smart'] = Select-HwFields (Get-HwObjectField $disk 'smart') $smartFields
        $diskList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $diskMap[$id] = $item }
    }
    $inventory['storage'] = [ordered]@{
        disks         = @($diskList)
        storage_map   = $diskMap
        smart_summary = (Select-HwFields $Document.storage.smart_summary @('disks_total', 'disks_ssd', 'disks_hdd', 'health_min_pct', 'smart_failed', 'total_capacity_gb'))
    }

    # Configuration hashes: stable fingerprints used by replacement triggers.
    $systemParts = @('manufacturer', 'model', 'serial_number', 'uuid') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.system $_) }
    $boardParts = @('manufacturer', 'product', 'serial_number', 'part_number', 'version') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.motherboard $_) }
    $cpuParts = @('name', 'manufacturer', 'part_number', 'serial_number', 'processor_id', 'socket') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.cpu $_) }

    $memoryLines = @()
    foreach ($module in @($inventory.memory.modules | Sort-Object { [string](Get-HwObjectField $_ 'id') })) {
        $parts = @('id', 'slot', 'size_gb', 'type', 'form_factor', 'manufacturer', 'part_number', 'serial_number') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $module $_) }
        $memoryLines += ($parts -join '|')
    }
    $gpuLines = @()
    foreach ($gpu in @($inventory.gpus.gpus | Sort-Object { [int](Get-HwObjectField $_ 'index') })) {
        $parts = @('index', 'name', 'vendor', 'board_partner', 'pn', 'serial_number', 'uuid', 'vram_total_mb', 'vram_type') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $gpu $_) }
        $gpuLines += ($parts -join '|')
    }
    $diskLines = @()
    foreach ($disk in @($inventory.storage.disks | Sort-Object { [int](Get-HwObjectField $_ 'index') })) {
        $parts = @('index', 'model', 'part_number', 'serial_number', 'capacity_gb', 'media_type', 'bus_type') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $disk $_) }
        $diskLines += ($parts -join '|')
    }

    $systemHash = Get-HwShortHash ($systemParts -join '|')
    $boardHash = Get-HwShortHash ($boardParts -join '|')
    $cpuHash = Get-HwShortHash ($cpuParts -join '|')
    $memoryHash = Get-HwShortHash ($memoryLines -join ';')
    $gpuHash = Get-HwShortHash ($gpuLines -join ';')
    $storageHash = Get-HwShortHash ($diskLines -join ';')
    $configHash = Get-HwShortHash ('{0}|{1}|{2}|{3}|{4}|{5}' -f $systemHash, $boardHash, $cpuHash, $memoryHash, $gpuHash, $storageHash)

    $moduleCount = @($inventory.memory.modules).Count
    $gpuCount = @($inventory.gpus.gpus).Count
    $diskCount = @($inventory.storage.disks).Count
    $inventory['inventory'] = [ordered]@{
        config_hash       = $configHash
        system_hash       = $systemHash
        motherboard_hash  = $boardHash
        cpu_hash          = $cpuHash
        memory_hash       = $memoryHash
        gpu_hash          = $gpuHash
        storage_hash      = $storageHash
        components_total  = (1 + 1 + 1 + $moduleCount + $gpuCount + $diskCount)
        memory_modules    = $moduleCount
        gpus              = $gpuCount
        disks             = $diskCount
    }
    return $inventory
}
