#requires -Version 5.1
<#
    Builds the TWO Zabbix 8.0 templates for HwCollector 1.1.1:
      1. "HwCollector Hardware State"     - variable metrics, models, sensors, SMART
                                            status from out\hw_state.json (UserParameter
                                            hwmetrics.state.get, every {$HW.STATE.INTERVAL});
      2. "HwCollector Hardware Inventory" - S/N, P/N, part numbers, firmware and
                                            configuration hashes from out\hw_inventory.json
                                            (UserParameter hwmetrics.inventory.get, every
                                            {$HW.INVENTORY.INTERVAL}).

    For each template the script:
      * generates the template object model;
      * writes tools\template_source.json with both source models;
      * imports it through configuration.import (format=json);
      * removes duplicate template triggers / trigger prototypes left by an
        in-place import (keeps objects whose UUID matches the source model);
      * exports the canonical YAML from Zabbix into
          deploy\zabbix_template_hwcollector_state.yaml
          deploy\zabbix_template_hwcollector_inventory.yaml.

    Connection settings are not stored in the repository. Pass -Server/-User/-Password
    or set environment variables ZABBIX_URL / ZABBIX_USER / ZABBIX_PASSWORD.

    Usage:
      # offline model generation (no Zabbix API):
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1 -SkipImport
      # full re-creation on a test stand (deletes templates, loses host links):
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1
      # safe in-place update of already linked templates:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1 -InPlace
#>
[CmdletBinding()]
param(
    [string]$Server = $env:ZABBIX_URL,
    [string]$User = $env:ZABBIX_USER,
    [string]$Password = $env:ZABBIX_PASSWORD,
    [string]$StateTemplateName = 'HwCollector Hardware State',
    [string]$InventoryTemplateName = 'HwCollector Hardware Inventory',
    [switch]$SkipImport,
    [switch]$InPlace
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$sourceOut = Join-Path $root 'tools\template_source.json'
$stateYamlOut = Join-Path $root 'deploy\zabbix_template_hwcollector_state.yaml'
$inventoryYamlOut = Join-Path $root 'deploy\zabbix_template_hwcollector_inventory.yaml'
$degC = [string][char]0x00B0 + 'C'

function Get-Uuid {
    param([string]$Seed)
    $md5 = [Security.Cryptography.MD5]::Create()
    try { $hash = $md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($Seed)) } finally { $md5.Dispose() }
    $bytes = [byte[]]$hash.Clone()
    $bytes[6] = (($bytes[6] -band 0x0F) -bor 0x40)
    $bytes[8] = (($bytes[8] -band 0x3F) -bor 0x80)
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function New-Tag {
    param([string]$Name, [string]$Value)
    return [ordered]@{ tag = $Name; value = $Value }
}

function Get-ItemTags {
    param([string]$Component, [string]$ExtraName, [string]$ExtraValue)
    $tags = @(New-Tag 'component' $Component)
    if ($ExtraName) { $tags += New-Tag $ExtraName $ExtraValue }
    return $tags
}

function New-DepItem {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ValueType = 'FLOAT',
        [string]$Units,
        [string]$History = '7d',
        [string]$Trends = '7d',
        [string]$Component = 'system',
        [string]$MasterKey = 'hwmetrics.state.get',
        [switch]$Heartbeat,
        [switch]$Boolean
    )
    $pre = New-Object System.Collections.ArrayList
    [void]$pre.Add([ordered]@{ type = 'JSONPATH'; parameters = @($Path); error_handler = 'DISCARD_VALUE' })
    if ($ValueType -eq 'CHAR' -or $ValueType -eq 'TEXT') {
        [void]$pre.Add([ordered]@{ type = 'STR_REPLACE'; parameters = @('null', '') })
    } else {
        # JSONPath returns the literal 'null' for nullable numbers; numeric
        # item value types reject it, so treat null as 0 (unknown).
        [void]$pre.Add([ordered]@{ type = 'STR_REPLACE'; parameters = @('null', '0') })
    }
    if ($Boolean) {
        [void]$pre.Add([ordered]@{ type = 'BOOL_TO_DECIMAL' })
    }
    if ($Heartbeat) {
        [void]$pre.Add([ordered]@{ type = 'DISCARD_UNCHANGED_HEARTBEAT'; parameters = @('1d') })
    }
    $item = [ordered]@{
        uuid           = Get-Uuid ("v102:item:" + $Key)
        name           = $Name
        type           = 'DEPENDENT'
        key            = $Key
        value_type     = $ValueType
        history        = $History
        trends         = $Trends
        preprocessing  = @($pre)
        master_item    = [ordered]@{ key = $MasterKey }
        tags           = @(New-Tag 'component' $Component)
    }
    if ($Units) { $item['units'] = $Units }
    return $item
}

function New-InvItem {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ValueType = 'CHAR',
        [string]$Units,
        [string]$History = '1d',
        [string]$Trends = '0',
        [string]$Component = 'inventory',
        [switch]$Heartbeat
    )
    $splat = @{
        Name = $Name; Key = $Key; Path = $Path; ValueType = $ValueType
        History = $History; Trends = $Trends; Component = $Component
        MasterKey = 'hwmetrics.inventory.get'; Heartbeat = $Heartbeat
    }
    if ($PSBoundParameters.ContainsKey('Units')) { $splat['Units'] = $Units }
    return New-DepItem @splat
}

function New-DepItemProto {
    param(
        [string]$Name,
        [string]$Key,
        [string]$Path,
        [string]$ValueType = 'FLOAT',
        [string]$Units,
        [string]$History = '7d',
        [string]$Trends = '7d',
        [string]$Component = 'system',
        [string]$LldName,
        [string]$LldValue,
        [string]$MasterKey = 'hwmetrics.state.get',
        [string]$ErrorValue,
        [object[]]$Triggers = @(),
        [switch]$Boolean
    )
    $step = [ordered]@{ type = 'JSONPATH'; parameters = @($Path) }
    if ($PSBoundParameters.ContainsKey('ErrorValue')) {
        $step['error_handler'] = 'CUSTOM_VALUE'
        $step['error_handler_params'] = $ErrorValue
    } else {
        $step['error_handler'] = 'DISCARD_VALUE'
    }
    $steps = New-Object System.Collections.ArrayList
    [void]$steps.Add($step)
    if ($ValueType -eq 'CHAR' -or $ValueType -eq 'TEXT') {
        [void]$steps.Add([ordered]@{ type = 'STR_REPLACE'; parameters = @('null', '') })
    } else {
        [void]$steps.Add([ordered]@{ type = 'STR_REPLACE'; parameters = @('null', '0') })
    }
    if ($Boolean) {
        [void]$steps.Add([ordered]@{ type = 'BOOL_TO_DECIMAL' })
    }
    $item = [ordered]@{
        uuid          = Get-Uuid ("v102:proto:" + $Key)
        name          = $Name
        type          = 'DEPENDENT'
        key           = $Key
        value_type    = $ValueType
        history       = $History
        trends        = $Trends
        preprocessing = @($steps)
        master_item   = [ordered]@{ key = $MasterKey }
        tags          = Get-ItemTags -Component $Component -ExtraName $LldName -ExtraValue $LldValue
    }
    if ($Units) { $item['units'] = $Units }
    if ($Triggers.Count -gt 0) { $item['trigger_prototypes'] = $Triggers }
    return $item
}

function New-InvProto {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$ValueType = 'CHAR',
        [string]$Units,
        [string]$History = '1d',
        [string]$Trends = '0',
        [string]$Component = 'inventory',
        [string]$LldName,
        [string]$LldValue,
        [string]$ErrorValue,
        [object[]]$Triggers = @()
    )
    $splat = @{
        Name = $Name; Key = $Key; Path = $Path; ValueType = $ValueType
        History = $History; Trends = $Trends; Component = $Component
        LldName = $LldName; LldValue = $LldValue; Triggers = $Triggers
        MasterKey = 'hwmetrics.inventory.get'
    }
    if ($PSBoundParameters.ContainsKey('Units')) { $splat['Units'] = $Units }
    if ($PSBoundParameters.ContainsKey('ErrorValue')) { $splat['ErrorValue'] = $ErrorValue }
    return New-DepItemProto @splat
}

function New-Trigger {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Expression,
        [string]$Priority = 'WARNING',
        [string]$Description,
        [string]$Component = 'system',
        [string]$Opdata
    )
    $trigger = [ordered]@{
        uuid        = Get-Uuid ("v102:trigger:" + $Expression)
        expression  = $Expression
        name        = $Name
        priority    = $Priority
        description = $Description
        tags        = @(New-Tag 'component' $Component)
    }
    if ($Opdata) { $trigger['opdata'] = $Opdata }
    return $trigger
}

function New-TriggerProto {
    param(
        [string]$Name,
        [string]$Expression,
        [string]$Priority = 'WARNING',
        [string]$Description,
        [string]$Component = 'system',
        [string]$Opdata
    )
    return New-Trigger -Name $Name -Expression $Expression -Priority $Priority -Description $Description -Component $Component -Opdata $Opdata
}

function New-DiscoveryRule {
    param(
        [string]$Name,
        [string]$Key,
        [string]$Path,
        [string]$Description,
        [object[]]$Macros,
        [object[]]$Prototypes,
        [object]$Filter,
        [string]$Component,
        [string]$MasterKey = 'hwmetrics.state.get',
        [string]$UuidSeed
    )
    $rule = [ordered]@{
        uuid            = Get-Uuid ("v102:lld:" + $(if ($UuidSeed) { $UuidSeed } else { $Key }))
        name            = $Name
        type            = 'DEPENDENT'
        key             = $Key
        description     = $Description
        master_item     = [ordered]@{ key = $MasterKey }
        preprocessing   = @([ordered]@{ type = 'JSONPATH'; parameters = @($Path) })
        lld_macro_paths = @($Macros)
        item_prototypes = @($Prototypes)
    }
    if ($Filter) { $rule['filter'] = $Filter }
    return $rule
}

function New-LldMacro {
    param([string]$Macro, [string]$Path)
    return [ordered]@{ lld_macro = $Macro; path = $Path }
}

function Add-OwnedTriggers {
    param([object]$Items, [object]$Triggers, [string]$TemplateName)
    foreach ($trigger in @($Triggers)) {
        $match = [regex]::Match([string]$trigger.expression, '/' + [regex]::Escape($TemplateName) + '/([^,\[\)]+)')
        if (-not $match.Success) { throw ('Cannot resolve item for trigger: ' + $trigger.name) }
        $ownerKey = $match.Groups[1].Value
        $owner = @($Items | Where-Object { $_.key -eq $ownerKey }) | Select-Object -First 1
        if (-not $owner) { throw ('Trigger owner item not found: ' + $ownerKey + ' (' + $trigger.name + ')') }
        if (-not $owner.Contains('triggers')) { $owner['triggers'] = @() }
        $owner['triggers'] = @($owner['triggers']) + $trigger
    }
}

# ===========================================================================
#  TEMPLATE 1: HwCollector Hardware State  (hw_state.json, 15 min)
# ===========================================================================
$T = $StateTemplateName
$items = New-Object System.Collections.ArrayList
function Add-Item { param($Item) [void]$items.Add($Item) }

# ---------------------------------------------------------------- master
Add-Item ([ordered]@{
    uuid        = Get-Uuid 'v102:item:hwmetrics.state.get'
    name        = 'HwCollector: состояние оборудования (JSON)'
    type        = 'ZABBIX_PASSIVE'
    key         = 'hwmetrics.state.get'
    delay       = '{$HW.STATE.INTERVAL}'
    history     = '0'
    trends      = '0'
    value_type  = 'TEXT'
    description = 'Документ out\hw_state.json: переменные метрики, модели узлов, сенсоры, температуры, напряжения, вентиляторы, SMART-статусы. Обновляется службой HwCollector каждые {$HW.STATE.INTERVAL}. Master-item для всех зависимых элементов шаблона.'
    tags        = @(New-Tag 'component' 'raw')
})

# ---------------------------------------------------------------- collector + system
Add-Item (New-DepItem -Name 'HwCollector: время сбора' -Key 'hwmetrics.collected_at' -Path '$.collected_at_unix' -ValueType 'UNSIGNED' -Units 'unixtime' -Component 'collector')
Add-Item (New-DepItem -Name 'HwCollector: длительность сбора' -Key 'hwmetrics.collector.duration' -Path '$.collector.duration_ms' -ValueType 'UNSIGNED' -Units 'ms' -Component 'collector')
Add-Item (New-DepItem -Name 'HwCollector: хост коллектора' -Key 'hwmetrics.collector.host' -Path '$.collector.host' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'collector' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия коллектора' -Key 'hwmetrics.collector.version' -Path '$.collector.version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'collector' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: аптайм' -Key 'hwmetrics.system.uptime' -Path '$.uptime_seconds' -ValueType 'UNSIGNED' -Units 'uptime' -Component 'system')

Add-Item (New-DepItem -Name 'HwCollector: имя узла' -Key 'hwmetrics.system.hostname' -Path '$.system.hostname' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: производитель компьютера' -Key 'hwmetrics.system.manufacturer' -Path '$.system.manufacturer' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: модель компьютера' -Key 'hwmetrics.system.model' -Path '$.system.model' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: имя ОС' -Key 'hwmetrics.system.os' -Path '$.system.os_name' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия ОС' -Key 'hwmetrics.system.os_version' -Path '$.system.os_version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)

# ---------------------------------------------------------------- platform profile
Add-Item (New-DepItem -Name 'HwCollector: класс платформы' -Key 'hwmetrics.platform.kind' -Path '$.platform.kind' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'platform' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: достоверность класса платформы' -Key 'hwmetrics.platform.confidence' -Path '$.platform.confidence' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'platform' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: тип корпуса (SMBIOS)' -Key 'hwmetrics.platform.chassis_type' -Path '$.platform.chassis_type' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'platform' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: код типа корпуса (SMBIOS)' -Key 'hwmetrics.platform.chassis_code' -Path '$.platform.chassis_code' -ValueType 'UNSIGNED' -Trends '0' -Component 'platform')

# ---------------------------------------------------------------- motherboard
Add-Item (New-DepItem -Name 'HwCollector: производитель материнской платы' -Key 'hwmetrics.board.manufacturer' -Path '$.motherboard.manufacturer' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: модель материнской платы' -Key 'hwmetrics.board.product' -Path '$.motherboard.product' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: ревизия материнской платы' -Key 'hwmetrics.board.version' -Path '$.motherboard.version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: чипсет' -Key 'hwmetrics.board.chipset' -Path '$.motherboard.chipset' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия BIOS' -Key 'hwmetrics.board.bios_version' -Path '$.motherboard.bios_version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: дата BIOS' -Key 'hwmetrics.board.bios_date' -Path '$.motherboard.bios_date' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)

# ---------------------------------------------------------------- CPU
Add-Item (New-DepItem -Name 'HwCollector: модель CPU' -Key 'hwmetrics.cpu.name' -Path '$.cpu.name' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: производитель CPU' -Key 'hwmetrics.cpu.manufacturer' -Path '$.cpu.manufacturer' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: сокет CPU' -Key 'hwmetrics.cpu.socket' -Path '$.cpu.socket' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: ядра CPU' -Key 'hwmetrics.cpu.cores' -Path '$.cpu.cores' -ValueType 'UNSIGNED' -Trends '0' -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: потоки CPU' -Key 'hwmetrics.cpu.threads' -Path '$.cpu.threads' -ValueType 'UNSIGNED' -Trends '0' -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: загрузка CPU' -Key 'hwmetrics.cpu.load' -Path '$.cpu.load_pct' -Units '%' -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: температура CPU' -Key 'hwmetrics.cpu.temperature' -Path '$.cpu.temperature_c' -Units $degC -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: максимальная температура ядер CPU' -Key 'hwmetrics.cpu.temperature.max' -Path '$.cpu.temperature_max_core_c' -Units $degC -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: мощность CPU' -Key 'hwmetrics.cpu.power' -Path '$.cpu.power_w' -Units 'W' -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: напряжение ядра CPU' -Key 'hwmetrics.cpu.voltage' -Path '$.cpu.voltage_v' -Units 'V' -Component 'cpu')
Add-Item (New-DepItem -Name 'HwCollector: текущая частота CPU' -Key 'hwmetrics.cpu.clock' -Path '$.cpu.current_clock_mhz' -Units 'MHz' -Component 'cpu')

# ---------------------------------------------------------------- memory
Add-Item (New-DepItem -Name 'HwCollector: объём RAM' -Key 'hwmetrics.memory.total' -Path '$.memory.total_gb' -Units 'GB' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: использование RAM' -Key 'hwmetrics.memory.used_pct' -Path '$.memory.used_pct' -Units '%' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: тип RAM' -Key 'hwmetrics.memory.type' -Path '$.memory.type' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: частота RAM' -Key 'hwmetrics.memory.speed' -Path '$.memory.speed_mts' -ValueType 'UNSIGNED' -Units 'MHz' -Trends '0' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: всего слотов RAM' -Key 'hwmetrics.memory.slots_total' -Path '$.memory.slots_total' -ValueType 'UNSIGNED' -Trends '0' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: занято слотов RAM' -Key 'hwmetrics.memory.slots_used' -Path '$.memory.slots_used' -ValueType 'UNSIGNED' -Trends '0' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: свободно слотов RAM' -Key 'hwmetrics.memory.slots_free' -Path '$.memory.slots_free' -ValueType 'UNSIGNED' -Trends '0' -Component 'memory')
Add-Item (New-DepItem -Name 'HwCollector: максимальная температура RAM' -Key 'hwmetrics.memory.temperature' -Path '$.memory.temperature_max_c' -Units $degC -Component 'memory')

# ---------------------------------------------------------------- GPU aggregate
Add-Item (New-DepItem -Name 'HwCollector: количество GPU' -Key 'hwmetrics.gpu.count' -Path '$.gpus.count' -ValueType 'UNSIGNED' -Trends '0' -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: максимальная загрузка GPU' -Key 'hwmetrics.gpu.load' -Path '$.summary.gpu_load_pct' -Units '%' -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: максимальная температура GPU' -Key 'hwmetrics.gpu.temperature' -Path '$.summary.gpu_temperature_c' -Units $degC -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: температура горячей точки GPU' -Key 'hwmetrics.gpu.hotspot' -Path '$.temperatures.gpu_hotspot_c' -Units $degC -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: температура памяти GPU' -Key 'hwmetrics.gpu.memory_temperature' -Path '$.temperatures.gpu_memory_c' -Units $degC -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: состояние драйвера GPU' -Key 'hwmetrics.gpu.driver_state' -Path '$.gpus.driver_state' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: GPU на базовом драйвере Майкрософт' -Key 'hwmetrics.gpu.basic_count' -Path '$.gpus.basic_driver_count' -ValueType 'UNSIGNED' -Trends '0' -Component 'gpu')
Add-Item (New-DepItem -Name 'HwCollector: GPU с драйвером производителя' -Key 'hwmetrics.gpu.vendor_count' -Path '$.gpus.vendor_driver_count' -ValueType 'UNSIGNED' -Trends '0' -Component 'gpu')

# ---------------------------------------------------------------- storage aggregate + temps + voltages
Add-Item (New-DepItem -Name 'HwCollector: всего дисков' -Key 'hwmetrics.storage.disks_total' -Path '$.storage.smart_summary.disks_total' -ValueType 'UNSIGNED' -Trends '0' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: количество HDD' -Key 'hwmetrics.storage.hdd_count' -Path '$.storage.smart_summary.disks_hdd' -ValueType 'UNSIGNED' -Trends '0' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: количество SSD' -Key 'hwmetrics.storage.ssd_count' -Path '$.storage.smart_summary.disks_ssd' -ValueType 'UNSIGNED' -Trends '0' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: суммарный объём дисков' -Key 'hwmetrics.storage.capacity_total' -Path '$.storage.smart_summary.total_capacity_gb' -Units 'GB' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: минимальный ресурс диска' -Key 'hwmetrics.storage.health_min' -Path '$.summary.disk_health_min_pct' -Units '%' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: худший статус ресурса диска' -Key 'hwmetrics.storage.health_status' -Path '$.summary.disk_status_worst' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'storage' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: максимальная температура диска' -Key 'hwmetrics.storage.temperature_max' -Path '$.summary.disk_temperature_max_c' -Units $degC -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: максимальная загрузка диска' -Key 'hwmetrics.storage.load_max' -Path '$.summary.disk_load_pct' -Units '%' -Component 'storage')
Add-Item (New-DepItem -Name 'HwCollector: диски с ошибкой SMART' -Key 'hwmetrics.storage.smart_failed' -Path '$.summary.smart_failed' -ValueType 'UNSIGNED' -Component 'storage')

Add-Item (New-DepItem -Name 'HwCollector: температура VRM' -Key 'hwmetrics.temperature.vrm' -Path '$.temperatures.vrm_c' -Units $degC -Component 'motherboard')
Add-Item (New-DepItem -Name 'HwCollector: температура чипсета' -Key 'hwmetrics.temperature.chipset' -Path '$.temperatures.chipset_c' -Units $degC -Component 'motherboard')
Add-Item (New-DepItem -Name 'HwCollector: температура материнской платы' -Key 'hwmetrics.temperature.motherboard' -Path '$.temperatures.motherboard_c' -Units $degC -Component 'motherboard')
Add-Item (New-DepItem -Name 'HwCollector: температура сокета CPU' -Key 'hwmetrics.temperature.cpu_socket' -Path '$.temperatures.cpu_socket_c' -Units $degC -Component 'cpu')

Add-Item (New-DepItem -Name 'HwCollector: напряжение батарейки CMOS' -Key 'hwmetrics.voltage.cmos' -Path '$.voltages.cmos_battery_v' -Units 'V' -Component 'voltage')
Add-Item (New-DepItem -Name 'HwCollector: напряжение ядра CPU (сенсор платы)' -Key 'hwmetrics.voltage.vcore' -Path '$.voltages.cpu_core_v' -Units 'V' -Component 'voltage')
Add-Item (New-DepItem -Name 'HwCollector: напряжение DIMM' -Key 'hwmetrics.voltage.dimm' -Path '$.voltages.dimm_v' -Units 'V' -Component 'voltage')
Add-Item (New-DepItem -Name 'HwCollector: линия +12 В' -Key 'hwmetrics.voltage.12v' -Path '$.voltages.rail_12v_v' -Units 'V' -Component 'voltage')
Add-Item (New-DepItem -Name 'HwCollector: линия +5 В' -Key 'hwmetrics.voltage.5v' -Path '$.voltages.rail_5v_v' -Units 'V' -Component 'voltage')
Add-Item (New-DepItem -Name 'HwCollector: линия +3.3 В' -Key 'hwmetrics.voltage.3v3' -Path '$.voltages.rail_3v3_v' -Units 'V' -Component 'voltage')

# ---------------------------------------------------------------- cooling + summary
Add-Item (New-DepItem -Name 'HwCollector: обороты вентилятора CPU' -Key 'hwmetrics.cooling.cpu_fan_rpm' -Path '$.cooling.cpu_fan_rpm' -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: вентилятор CPU обнаружен' -Key 'hwmetrics.cooling.cpu_fan_present' -Path '$.cooling.cpu_fan_present' -ValueType 'UNSIGNED' -Component 'cooling' -Boolean)
Add-Item (New-DepItem -Name 'HwCollector: обороты помпы' -Key 'hwmetrics.cooling.pump_rpm' -Path '$.cooling.pump_rpm' -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: разъём помпы задействован' -Key 'hwmetrics.cooling.pump_present' -Path '$.cooling.pump_present' -ValueType 'UNSIGNED' -Component 'cooling' -Boolean)
Add-Item (New-DepItem -Name 'HwCollector: обнаружена СЖО' -Key 'hwmetrics.cooling.liquid_present' -Path '$.cooling.liquid_cooling_present' -ValueType 'UNSIGNED' -Component 'cooling' -Boolean)
Add-Item (New-DepItem -Name 'HwCollector: состояние СЖО' -Key 'hwmetrics.cooling.liquid_status' -Path '$.cooling.liquid_cooling_status' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cooling' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: работающих корпусных вентиляторов' -Key 'hwmetrics.cooling.case_fans_running' -Path '$.cooling.case_fans_running' -ValueType 'UNSIGNED' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: всего вентиляторов' -Key 'hwmetrics.cooling.fans_total' -Path '$.summary.fans_total' -ValueType 'UNSIGNED' -Trends '0' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: работающих вентиляторов' -Key 'hwmetrics.cooling.fans_running' -Path '$.summary.fans_running' -ValueType 'UNSIGNED' -Component 'cooling')

Add-Item (New-DepItem -Name 'HwCollector: общий статус оборудования' -Key 'hwmetrics.summary.health' -Path '$.summary.health_status' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'summary' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: всего проблем' -Key 'hwmetrics.summary.issues' -Path '$.summary.issues_total' -ValueType 'UNSIGNED' -Component 'summary')
Add-Item (New-DepItem -Name 'HwCollector: критических проблем' -Key 'hwmetrics.summary.issues_critical' -Path '$.summary.issues_critical' -ValueType 'UNSIGNED' -Component 'summary')
Add-Item (New-DepItem -Name 'HwCollector: предупреждений' -Key 'hwmetrics.summary.issues_warning' -Path '$.summary.issues_warning' -ValueType 'UNSIGNED' -Component 'summary')

# ---------------------------------------------------------------- state triggers
$triggers = New-Object System.Collections.ArrayList
function Add-Trigger { param($Trigger) [void]$triggers.Add($Trigger) }

Add-Trigger (New-Trigger -Name 'HwCollector: нет данных о состоянии оборудования' -Expression ('nodata(/{0}/hwmetrics.collected_at,{{$HW.STATE.NODATA.PERIOD}})=1' -f $T) -Priority 'DISASTER' -Component 'collector' `
    -Description 'Агент Zabbix не возвращает документ hw_state.json в течение {$HW.STATE.NODATA.PERIOD} (интервал {$HW.STATE.INTERVAL}). Проверьте службу HwCollector, Zabbix Agent 2, UserParameter hwmetrics.state.get и TCP 10050.')
Add-Trigger (New-Trigger -Name 'HwCollector: снимок состояния устарел' -Expression ('now()-last(/{0}/hwmetrics.collected_at)>{{$HW.STATE.DATA.AGE.MAX}}' -f $T) -Priority 'WARNING' -Component 'collector' `
    -Description 'Агент отдаёт кэшированный out\hw_state.json, но служба HwCollector не обновляла его дольше {$HW.STATE.DATA.AGE.MAX} секунд. Проверьте службу HwCollector и logs\hwcollector-service.log.')
Add-Trigger (New-Trigger -Name 'HwCollector: служба сбора не работает' -Expression ('last(/{0}/hwmetrics.collected_at)<1' -f $T) -Priority 'DISASTER' -Component 'collector' `
    -Description 'Коллектор не записал ни одного снимка состояния. Проверьте службу HwCollector.')

Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура CPU' -Expression ('last(/{0}/hwmetrics.cpu.temperature)>{{$HW.CPU.TEMP.MAX}}' -f $T) -Priority 'HIGH' -Component 'cpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура CPU превышает {$HW.CPU.TEMP.MAX} °C по последнему сбору. Проверьте кулер, помпу и продув корпуса.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая загрузка CPU' -Expression ('avg(/{0}/hwmetrics.cpu.load,#3)>{{$HW.CPU.LOAD.MAX}}' -f $T) -Priority 'WARNING' -Component 'cpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Средняя загрузка CPU по трём последним сборам (около 45 минут при интервале 15m) превышает {$HW.CPU.LOAD.MAX}%.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая загрузка RAM' -Expression ('avg(/{0}/hwmetrics.memory.used_pct,#3)>{{$HW.RAM.USED.MAX}}' -f $T) -Priority 'WARNING' -Component 'memory' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Среднее использование RAM по трём последним сборам превышает {$HW.RAM.USED.MAX}%.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура GPU' -Expression ('last(/{0}/hwmetrics.gpu.temperature)>{{$HW.GPU.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура ядра GPU превышает {$HW.GPU.TEMP.MAX} °C по последнему сбору.')
Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура горячей точки GPU' -Expression ('last(/{0}/hwmetrics.gpu.hotspot)>{{$HW.GPU.HOTSPOT.MAX}}' -f $T) -Priority 'HIGH' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура горячей точки GPU превышает {$HW.GPU.HOTSPOT.MAX} °C. Проверьте охлаждение GPU и продув корпуса.')
Add-Trigger (New-Trigger -Name 'HwCollector: GPU работает на базовом драйвере Майкрософт' -Expression ('last(/{0}/hwmetrics.gpu.basic_count)>0' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'GPU без драйвера: {ITEM.LASTVALUE1}' `
    -Description 'Хотя бы один видеоадаптер использует базовый драйвер Майкрософт (Microsoft Basic Display Adapter): драйвер производителя (Intel/AMD/NVIDIA) не установлен или не загружен, поэтому недоступны датчики и метрики GPU. Установите драйвер графики производителя.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура VRM' -Expression ('last(/{0}/hwmetrics.temperature.vrm)>{{$HW.VRM.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'motherboard' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура VRM MOS превышает {$HW.VRM.TEMP.MAX} °C.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура чипсета' -Expression ('last(/{0}/hwmetrics.temperature.chipset)>{{$HW.CHIPSET.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'motherboard' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура чипсета (PCH) превышает {$HW.CHIPSET.TEMP.MAX} °C.')

Add-Trigger (New-Trigger -Name 'HwCollector: низкое напряжение батарейки CMOS' -Expression ('last(/{0}/hwmetrics.voltage.cmos)<{{$HW.CMOS.MIN}}' -f $T) -Priority 'WARNING' -Component 'voltage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Напряжение батарейки CMOS ниже {$HW.CMOS.MIN} В. Замените батарейку CR2032, чтобы не потерять настройки BIOS.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура диска' -Expression ('last(/{0}/hwmetrics.storage.temperature_max)>{{$HW.DISK.TEMP.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура хотя бы одного диска превышает {$HW.DISK.TEMP.WARN} °C.')
Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура диска' -Expression ('last(/{0}/hwmetrics.storage.temperature_max)>{{$HW.DISK.TEMP.CRIT}}' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура хотя бы одного диска превышает {$HW.DISK.TEMP.CRIT} °C.')
Add-Trigger (New-Trigger -Name 'HwCollector: низкий ресурс диска' -Expression ('last(/{0}/hwmetrics.storage.health_min)<{{$HW.DISK.HEALTH.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Минимум: {ITEM.LASTVALUE1}%' `
    -Description 'Оценка ресурса хотя бы одного диска ниже {$HW.DISK.HEALTH.WARN}%. Запланируйте замену и проверьте резервные копии.')
Add-Trigger (New-Trigger -Name 'HwCollector: критический ресурс диска' -Expression ('last(/{0}/hwmetrics.storage.health_min)<{{$HW.DISK.HEALTH.CRIT}}' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Минимум: {ITEM.LASTVALUE1}%' `
    -Description 'Оценка ресурса хотя бы одного диска ниже {$HW.DISK.HEALTH.CRIT}%. Замените диск как можно скорее.')
Add-Trigger (New-Trigger -Name 'HwCollector: зафиксирована ошибка SMART' -Expression ('last(/{0}/hwmetrics.storage.smart_failed)>{{$HW.SMART.FAIL.MAX}}' -f $T) -Priority 'DISASTER' -Component 'storage' -Opdata 'Дисков: {ITEM.LASTVALUE1}' `
    -Description 'Хотя бы один диск сообщает общую ошибку SMART. Немедленно создайте резервную копию данных.')

Add-Trigger (New-Trigger -Name 'HwCollector: вентилятор CPU не вращается' -Expression ('last(/{0}/hwmetrics.cooling.cpu_fan_present)=1 and last(/{0}/hwmetrics.cooling.cpu_fan_rpm)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Обороты: {ITEM.LASTVALUE2} об/мин' `
    -Description 'Вентилятор CPU обнаружен коллектором, но его обороты ниже {$HW.FAN.MIN.RPM} об/мин. Проверьте подключение вентилятора и кулер. Если LHM не распознал вентилятор CPU (нет сенсора с именем CPU Fan), триггер не срабатывает: контролируйте обороты через LLD-триггер вентилятора.')
Add-Trigger (New-Trigger -Name 'HwCollector: помпа СЖО не работает' -Expression ('last(/{0}/hwmetrics.cooling.liquid_present)=1 and last(/{0}/hwmetrics.cooling.pump_rpm)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Помпа: {ITEM.LASTVALUE2} об/мин' `
    -Description 'Обнаружена СЖО, но обороты помпы ниже {$HW.FAN.MIN.RPM} об/мин.')

Add-Trigger (New-Trigger -Name 'HwCollector: обнаружены критические проблемы оборудования' -Expression ('last(/{0}/hwmetrics.summary.issues_critical)>0' -f $T) -Priority 'WARNING' -Component 'summary' -Opdata 'Критических проблем: {ITEM.LASTVALUE1}' `
    -Description 'Коллектор сообщил об одной или нескольких критических проблемах оборудования. Проверьте массив issues в out\hw_state.json.')
Add-Trigger (New-Trigger -Name 'HwCollector: состояние оборудования не в норме' -Expression ('last(/{0}/hwmetrics.summary.health)<>"ok"' -f $T) -Priority 'WARNING' -Component 'summary' -Opdata 'Статус: {ITEM.LASTVALUE1}' `
    -Description 'Итоговый статус оборудования не ok. Проверьте массив issues в out\hw_state.json.')

Add-OwnedTriggers -Items $items -Triggers $triggers -TemplateName $T

# ---------------------------------------------------------------- LLD: disks (common)
$diskMacros = @(
    (New-LldMacro '{#DISK_ID}' '$.id'),
    (New-LldMacro '{#DISK_INDEX}' '$.index'),
    (New-LldMacro '{#DISK_MODEL}' '$.model'),
    (New-LldMacro '{#DISK_MEDIA}' '$.media_type'),
    (New-LldMacro '{#DISK_BUS}' '$.bus_type'),
    (New-LldMacro '{#DISK_CAPACITY}' '$.capacity_gb'),
    (New-LldMacro '{#DISK_VOLUME}' '$.volumes[0]')
)
$diskProtos = @()
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: ресурс' -Key 'hwmetrics.disk.health[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.health.percent') -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: низкий ресурс' -Expression ('last(/{0}/hwmetrics.disk.health[{{#DISK_ID}}])<{{$HW.DISK.HEALTH.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Ресурс: {ITEM.LASTVALUE1}%' -Description 'Оценка ресурса диска ниже {$HW.DISK.HEALTH.WARN}%. Проверьте атрибуты SMART и запланируйте замену.'),
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: критический ресурс' -Expression ('last(/{0}/hwmetrics.disk.health[{{#DISK_ID}}])<{{$HW.DISK.HEALTH.CRIT}}' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Ресурс: {ITEM.LASTVALUE1}%' -Description 'Оценка ресурса диска ниже {$HW.DISK.HEALTH.CRIT}%. Замените диск и проверьте резервные копии.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: статус ресурса' -Key 'hwmetrics.disk.health_status[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.health.status') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: статус SMART' -Key 'hwmetrics.disk.smart_status[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.status') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: ошибка SMART' -Expression ('last(/{0}/hwmetrics.disk.smart_status[{{#DISK_ID}}])="FAILED"' -f $T) -Priority 'DISASTER' -Component 'storage' -Description 'Общий статус SMART — FAILED (отказ). Немедленно создайте резервную копию данных.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: температура' -Key 'hwmetrics.disk.temperature[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.temperature_c') -Units $degC -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: высокая температура' -Expression ('last(/{0}/hwmetrics.disk.temperature[{{#DISK_ID}}])>{{$HW.DISK.TEMP.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура диска превышает {$HW.DISK.TEMP.WARN} °C.'),
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: критическая температура' -Expression ('last(/{0}/hwmetrics.disk.temperature[{{#DISK_ID}}])>{{$HW.DISK.TEMP.CRIT}}' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура диска превышает {$HW.DISK.TEMP.CRIT} °C.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: загрузка' -Key 'hwmetrics.disk.load[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.load_pct') -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: занято места' -Key 'hwmetrics.disk.used_pct[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.used_pct') -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: том почти заполнен' -Expression ('avg(/{0}/hwmetrics.disk.used_pct[{{#DISK_ID}}],#3)>{{$HW.DISK.USED.MAX}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Занято: {ITEM.LASTVALUE1}%' -Description 'Занятое место на диске превышает {$HW.DISK.USED.MAX}% по трём последним сборам.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: скорость чтения' -Key 'hwmetrics.disk.read_bps[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.read_bps') -Units 'Bps' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: скорость записи' -Key 'hwmetrics.disk.write_bps[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.write_bps') -Units 'Bps' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: наработка, ч' -Key 'hwmetrics.disk.power_on_hours[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.power_on_hours') -ValueType 'UNSIGNED' -Units 'h' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: объём' -Key 'hwmetrics.disk.capacity[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.capacity_gb') -Units 'GB' -Trends '0' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'

$diskRule = New-DiscoveryRule -Name 'Обнаружение дисков' -Key 'hwmetrics.discovery.disks' -Path '$.storage.disks' -Component 'storage' `
    -Description 'Обнаруживает физические диски (HDD/SSD/NVMe) и их общие метрики (ресурс, температура, загрузка, объём). S/N и P/N — в шаблоне инвентаря.' -Macros $diskMacros -Prototypes $diskProtos

# ---------------------------------------------------------------- LLD: disks SATA
$sataProtos = @()
$sataProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: переназначенные сектора' -Key 'hwmetrics.disk.reallocated[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.reallocated_sectors') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: рост переназначенных секторов' -Expression ('change(/{0}/hwmetrics.disk.reallocated[{{#DISK_ID}}])>0' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Число переназначенных секторов увеличилось. Создайте резервную копию и проверьте диск.')
)
$sataProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: нестабильные сектора' -Key 'hwmetrics.disk.pending[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.pending_sectors') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: обнаружены нестабильные сектора' -Expression ('last(/{0}/hwmetrics.disk.pending[{{#DISK_ID}}])>0' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Ожидающих: {ITEM.LASTVALUE1}' -Description 'На диске есть нестабильные сектора, ожидающие переназначения. Создайте резервную копию.')
)
$sataProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: некорректируемые сектора' -Key 'hwmetrics.disk.uncorrectable[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.uncorrectable_sectors') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: обнаружены некорректируемые сектора' -Expression ('last(/{0}/hwmetrics.disk.uncorrectable[{{#DISK_ID}}])>0' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Некорректируемых: {ITEM.LASTVALUE1}' -Description 'Обнаружены некорректируемые сектора. Создайте резервную копию и проверьте диск.')
)
$sataProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: сообщённые некорректируемые ошибки' -Key 'hwmetrics.disk.reported_uncorrect[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.reported_uncorrect') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: рост сообщённых некорректируемых ошибок' -Expression ('change(/{0}/hwmetrics.disk.reported_uncorrect[{{#DISK_ID}}])>0' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Число сообщённых некорректируемых ошибок увеличилось.')
)
$sataProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: ошибки CRC' -Key 'hwmetrics.disk.crc_errors[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.crc_errors') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: рост ошибок UDMA CRC' -Expression ('change(/{0}/hwmetrics.disk.crc_errors[{{#DISK_ID}}])>0' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Зарегистрированы новые ошибки UDMA CRC. Проверьте SATA-кабель и питание.')
)
$sataRule = New-DiscoveryRule -Name 'Обнаружение SATA-дисков (SMART)' -Key 'hwmetrics.discovery.disks.sata' -Path '$.storage.disks' -Component 'storage' `
    -Description 'Обнаруживает SATA-диски для счётчиков ATA SMART (переназначенные, нестабильные, некорректируемые, CRC).' -Macros $diskMacros -Prototypes $sataProtos `
    -Filter ([ordered]@{ evaltype = 'AND'; conditions = @([ordered]@{ macro = '{#DISK_BUS}'; value = 'SATA'; operator = 'MATCHES_REGEX' }) })

# ---------------------------------------------------------------- LLD: disks NVMe
$nvmeProtos = @()
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe износ' -Key 'hwmetrics.disk.percentage_used[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.percentage_used') -ValueType 'UNSIGNED' -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: высокий износ NVMe' -Expression ('last(/{0}/hwmetrics.disk.percentage_used[{{#DISK_ID}}])>{{$HW.NVME.WEAR.MAX}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Занято: {ITEM.LASTVALUE1}%' -Description 'Износ NVMe (процент износа) превысил {$HW.NVME.WEAR.MAX}%. Запланируйте замену диска.')
)
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe доступный резерв' -Key 'hwmetrics.disk.available_spare[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.available_spare') -ValueType 'UNSIGNED' -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: низкий доступный резерв NVMe' -Expression ('last(/{0}/hwmetrics.disk.available_spare[{{#DISK_ID}}])<{{$HW.NVME.SPARE.MIN}}' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Резерв: {ITEM.LASTVALUE1}%' -Description 'Доступный резерв NVMe опустился ниже {$HW.NVME.SPARE.MIN}%.')
)
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe ошибки носителя' -Key 'hwmetrics.disk.media_errors[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.media_errors') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: обнаружены ошибки носителя NVMe' -Expression ('last(/{0}/hwmetrics.disk.media_errors[{{#DISK_ID}}])>0' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Ошибок: {ITEM.LASTVALUE1}' -Description 'Контроллер NVMe сообщил об ошибках носителя.')
)
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe критическое предупреждение' -Key 'hwmetrics.disk.critical_warning[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.critical_warning') -ValueType 'UNSIGNED' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: NVMe критическое предупреждение' -Expression ('last(/{0}/hwmetrics.disk.critical_warning[{{#DISK_ID}}])>0' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Биты предупреждений: {ITEM.LASTVALUE1}' -Description 'Контроллер NVMe сообщает о критическом предупреждении.')
)
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe записано данных' -Key 'hwmetrics.disk.data_written[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.data_written_gb') -Units 'GB' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$nvmeProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: NVMe прочитано данных' -Key 'hwmetrics.disk.data_read[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.data_read_gb') -Units 'GB' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$nvmeRule = New-DiscoveryRule -Name 'Обнаружение NVMe-дисков (SMART)' -Key 'hwmetrics.discovery.disks.nvme' -Path '$.storage.disks' -Component 'storage' `
    -Description 'Обнаруживает NVMe-диски для метрик износа, резерва и ошибок носителя.' -Macros $diskMacros -Prototypes $nvmeProtos `
    -Filter ([ordered]@{ evaltype = 'AND'; conditions = @([ordered]@{ macro = '{#DISK_BUS}'; value = 'NVMe'; operator = 'MATCHES_REGEX' }) })

# ---------------------------------------------------------------- LLD: GPUs (state: sensors only)
$gpuProtos = @()
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: загрузка' -Key 'hwmetrics.gpu.item.load[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.load_pct') -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура' -Key 'hwmetrics.gpu.item.temperature[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.temperature_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: высокая температура' -Expression ('last(/{0}/hwmetrics.gpu.item.temperature[{{#GPU_ID}}])>{{$HW.GPU.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура ядра GPU превышает {$HW.GPU.TEMP.MAX} °C.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура горячей точки' -Key 'hwmetrics.gpu.item.hotspot[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.hotspot_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: критическая температура горячей точки' -Expression ('last(/{0}/hwmetrics.gpu.item.hotspot[{{#GPU_ID}}])>{{$HW.GPU.HOTSPOT.MAX}}' -f $T) -Priority 'HIGH' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура горячей точки GPU превышает {$HW.GPU.HOTSPOT.MAX} °C.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура памяти' -Key 'hwmetrics.gpu.item.memory_temperature[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.memory_temp_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: объём VRAM' -Key 'hwmetrics.gpu.item.vram_total[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_total_mb') -Units 'MB' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: использование VRAM' -Key 'hwmetrics.gpu.item.vram_used_pct[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_used_pct') -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: высокое использование VRAM' -Expression ('avg(/{0}/hwmetrics.gpu.item.vram_used_pct[{{#GPU_ID}}],#3)>{{$HW.GPU.VRAM.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Занято: {ITEM.LASTVALUE1}%' -Description 'Использование VRAM превышает {$HW.GPU.VRAM.MAX}% по трём последним сборам.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: скорость вентилятора' -Key 'hwmetrics.gpu.item.fan_pct[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.fan_speed_pct') -ValueType 'UNSIGNED' -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: обороты вентилятора' -Key 'hwmetrics.gpu.item.fan_rpm[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.fan_speed_rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: мощность' -Key 'hwmetrics.gpu.item.power[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.power_w') -Units 'W' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: тип VRAM' -Key 'hwmetrics.gpu.item.vram_type[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_type') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: тип драйвера' -Key 'hwmetrics.gpu.item.driver_kind[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_kind') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: базовый драйвер Майкрософт' -Key 'hwmetrics.gpu.item.basic_driver[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.basic_driver') -ValueType 'UNSIGNED' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Boolean
$gpuRule = New-DiscoveryRule -Name 'Обнаружение GPU (сенсоры)' -Key 'hwmetrics.discovery.gpus' -Path '$.gpus.gpus' -Component 'gpu' `
    -Description 'Обнаруживает GPU и их сенсоры (загрузка, температуры, VRAM, вентиляторы, мощность).' -Macros @(
        (New-LldMacro '{#GPU_ID}' '$.id'),
        (New-LldMacro '{#GPU_NAME}' '$.name'),
        (New-LldMacro '{#GPU_VENDOR}' '$.vendor'),
        (New-LldMacro '{#GPU_PARTNER}' '$.board_partner')
    ) -Prototypes $gpuProtos

# ---------------------------------------------------------------- LLD: RAM modules (state: size/type/temp/speed)
$ramProtos = @()
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: объём' -Key 'hwmetrics.ram.size[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.size_gb') -Units 'GB' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: температура' -Key 'hwmetrics.ram.temperature[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.temperature_c') -Units $degC -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}' -Triggers @(
    (New-TriggerProto -Name 'RAM [{#RAM_SLOT}]: высокая температура' -Expression ('last(/{0}/hwmetrics.ram.temperature[{{#RAM_ID}}])>{{$HW.RAM.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'memory' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура DIMM превышает {$HW.RAM.TEMP.MAX} °C.')
)
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: частота' -Key 'hwmetrics.ram.speed[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.configured_speed_mts') -ValueType 'UNSIGNED' -Units 'MHz' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: тип' -Key 'hwmetrics.ram.type[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.type') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: форм-фактор' -Key 'hwmetrics.ram.form_factor[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.form_factor') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramRule = New-DiscoveryRule -Name 'Обнаружение модулей RAM' -Key 'hwmetrics.discovery.ram' -Path '$.memory.modules' -Component 'memory' `
    -Description 'Обнаруживает установленные модули RAM и их метрики (объём, частота, тип, температура).' -Macros @(
        (New-LldMacro '{#RAM_ID}' '$.id'),
        (New-LldMacro '{#RAM_SLOT}' '$.slot'),
        (New-LldMacro '{#RAM_BANK}' '$.bank'),
        (New-LldMacro '{#RAM_TYPE}' '$.type'),
        (New-LldMacro '{#RAM_FORMFACTOR}' '$.form_factor'),
        (New-LldMacro '{#RAM_SIZE}' '$.size_gb')
    ) -Prototypes $ramProtos

# ---------------------------------------------------------------- LLD: fans
$fanProtos = @()
$fanProtos += New-DepItemProto -Name 'Вентилятор [{#FAN_NAME}]: обороты' -Key 'hwmetrics.fan.rpm[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}'
$fanProtos += New-DepItemProto -Name 'Вентилятор [{#FAN_NAME}]: управление' -Key 'hwmetrics.fan.control[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.control_pct') -ValueType 'UNSIGNED' -Units '%' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}'
$fanProtos += New-DepItemProto -Name 'Вентилятор [{#FAN_NAME}]: работает' -Key 'hwmetrics.fan.running[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.running') -ValueType 'UNSIGNED' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}' -Boolean
$fanRule = New-DiscoveryRule -Name 'Обнаружение вентиляторов' -Key 'hwmetrics.discovery.fans' -Path '$.cooling.fans' -Component 'cooling' `
    -Description 'Обнаруживает вентиляторы (CPU, помпа, корпус) с оборотами и управлением.' -Macros @(
        (New-LldMacro '{#FAN_ID}' '$.id'),
        (New-LldMacro '{#FAN_NAME}' '$.name'),
        (New-LldMacro '{#FAN_TYPE}' '$.type')
    ) -Prototypes $fanProtos

$cpuFanProtos = @()
$cpuFanProtos += New-DepItemProto -Name 'Вентилятор CPU [{#FAN_NAME}]: обороты' -Key 'hwmetrics.fan.cpu.rpm[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}' -Triggers @(
    (New-TriggerProto -Name 'Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается' -Expression ('last(/{0}/hwmetrics.fan.cpu.rpm[{{#FAN_ID}}])<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Текущее: {ITEM.LASTVALUE1} об/мин' -Description 'Обороты вентилятора CPU ниже {$HW.FAN.MIN.RPM} об/мин.')
)
$cpuFanRule = New-DiscoveryRule -Name 'Обнаружение вентилятора CPU' -Key 'hwmetrics.discovery.cpu_fan' -Path '$.cooling.fans' -Component 'cooling' `
    -Description 'Обнаруживает вентилятор CPU для триггера остановки.' -Macros @(
        (New-LldMacro '{#FAN_ID}' '$.id'),
        (New-LldMacro '{#FAN_NAME}' '$.name'),
        (New-LldMacro '{#FAN_TYPE}' '$.type')
    ) -Prototypes $cpuFanProtos `
    -Filter ([ordered]@{ evaltype = 'AND'; conditions = @([ordered]@{ macro = '{#FAN_TYPE}'; value = 'cpu'; operator = 'MATCHES_REGEX' }) })

$pumpProtos = @()
$pumpProtos += New-DepItemProto -Name 'Помпа [{#FAN_NAME}]: обороты' -Key 'hwmetrics.fan.pump.rpm[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}' -Triggers @(
    (New-TriggerProto -Name 'Помпа [{#FAN_NAME}]: помпа не работает' -Expression ('last(/{0}/hwmetrics.cooling.liquid_present)=1 and last(/{0}/hwmetrics.fan.pump.rpm[{{#FAN_ID}}])<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Помпа: {ITEM.LASTVALUE1} об/мин' -Description 'Обнаружена СЖО, но обороты помпы ниже {$HW.FAN.MIN.RPM} об/мин.')
)
$pumpRule = New-DiscoveryRule -Name 'Обнаружение помпы' -Key 'hwmetrics.discovery.pump' -Path '$.cooling.fans' -Component 'cooling' `
    -Description 'Обнаруживает помпы жидкостного охлаждения.' -Macros @(
        (New-LldMacro '{#FAN_ID}' '$.id'),
        (New-LldMacro '{#FAN_NAME}' '$.name'),
        (New-LldMacro '{#FAN_TYPE}' '$.type')
    ) -Prototypes $pumpProtos `
    -Filter ([ordered]@{ evaltype = 'AND'; conditions = @([ordered]@{ macro = '{#FAN_TYPE}'; value = 'pump'; operator = 'MATCHES_REGEX' }) })

# ---------------------------------------------------------------- state template macros
$stateMacros = @(
    @{ macro = '{$HW.STATE.INTERVAL}'; value = '15m'; description = 'Интервал опроса hwmetrics.state.get; согласуйте с Service.StateIntervalMinutes в config\hwcollector.json.' },
    @{ macro = '{$HW.STATE.NODATA.PERIOD}'; value = '45m'; description = 'Период отсутствия данных для аварийного триггера (3 интервала по 15m).' },
    @{ macro = '{$HW.STATE.DATA.AGE.MAX}'; value = '1800'; description = 'Максимальный допустимый возраст state-снимка, секунд (30 мин = 2 интервала по 15m).' },
    @{ macro = '{$HW.CPU.TEMP.MAX}'; value = '95'; description = 'Порог температуры CPU, °C.' },
    @{ macro = '{$HW.CPU.LOAD.MAX}'; value = '90'; description = 'Порог средней загрузки CPU (avg по 3 сборам), %.' },
    @{ macro = '{$HW.RAM.USED.MAX}'; value = '90'; description = 'Порог среднего использования RAM (avg по 3 сборам), %.' },
    @{ macro = '{$HW.RAM.TEMP.MAX}'; value = '65'; description = 'Порог температуры модулей DIMM, °C.' },
    @{ macro = '{$HW.GPU.TEMP.MAX}'; value = '85'; description = 'Порог температуры ядра GPU, °C.' },
    @{ macro = '{$HW.GPU.HOTSPOT.MAX}'; value = '95'; description = 'Порог температуры горячей точки GPU, °C.' },
    @{ macro = '{$HW.GPU.VRAM.MAX}'; value = '95'; description = 'Порог использования VRAM (avg по 3 сборам), %.' },
    @{ macro = '{$HW.VRM.TEMP.MAX}'; value = '95'; description = 'Порог температуры VRM MOS, °C.' },
    @{ macro = '{$HW.CHIPSET.TEMP.MAX}'; value = '80'; description = 'Порог температуры чипсета (PCH), °C.' },
    @{ macro = '{$HW.DISK.TEMP.WARN}'; value = '55'; description = 'Порог предупреждения о температуре диска, °C.' },
    @{ macro = '{$HW.DISK.TEMP.CRIT}'; value = '65'; description = 'Критический порог температуры диска, °C.' },
    @{ macro = '{$HW.DISK.HEALTH.WARN}'; value = '70'; description = 'Порог предупреждения о ресурсе диска, %.' },
    @{ macro = '{$HW.DISK.HEALTH.CRIT}'; value = '40'; description = 'Критический порог ресурса диска, %.' },
    @{ macro = '{$HW.DISK.USED.MAX}'; value = '90'; description = 'Порог заполнения тома диска (avg по 3 сборам), %.' },
    @{ macro = '{$HW.NVME.WEAR.MAX}'; value = '90'; description = 'Порог износа NVMe (процент износа), %.' },
    @{ macro = '{$HW.NVME.SPARE.MIN}'; value = '10'; description = 'Минимальный доступный резерв NVMe, %.' },
    @{ macro = '{$HW.CMOS.MIN}'; value = '2.8'; description = 'Минимальное напряжение батарейки CMOS, В.' },
    @{ macro = '{$HW.FAN.MIN.RPM}'; value = '200'; description = 'Минимальные ожидаемые обороты вентилятора/помпы, об/мин.' },
    @{ macro = '{$HW.SMART.FAIL.MAX}'; value = '0'; description = 'Допустимое число дисков с ошибкой SMART.' }
)

$stateTemplate = [ordered]@{
    uuid        = Get-Uuid ('v102:template:' + $T)
    template    = $T
    name        = $T
    description = @"
Переменные метрики, модели узлов, сенсоры, температуры, напряжения, вентиляторы, SMART-статусы и состояние драйвера GPU HwCollector 1.1.1
(автор: Andrey Shikov; PowerShell 5.1 + LibreHardwareMonitor + нативный Windows SMART).
Данные берутся из out\hw_state.json через UserParameter hwmetrics.state.get (режим hwcollector.exe -Mode GetState).

Требования к наблюдаемому хосту:
  * HwCollector 1.1.1 установлен и служба Windows "HwCollector" запущена
  * Zabbix Agent 2 с UserParameter hwmetrics.state.get
  * TCP 10050 доступен с Zabbix Server

Шаблон создаёт зависимые элементы через JSONPath, LLD для дисков (общие, SATA SMART, NVMe SMART),
GPU, модулей RAM и вентиляторов, а также пороговые триггеры и контроль устаревания данных (15m).
Пороги задаются макросами {$HW.*}, интервал опроса — {$HW.STATE.INTERVAL}.
S/N, P/N, артикулы и триггеры замены комплектующих — в шаблоне "HwCollector Hardware Inventory".
"@
    groups      = @([ordered]@{ name = 'Templates/Hardware' })
    macros      = $stateMacros
    items       = @($items)
    discovery_rules = @($diskRule, $sataRule, $nvmeRule, $gpuRule, $ramRule, $fanRule, $cpuFanRule, $pumpRule)
}

# ===========================================================================
#  TEMPLATE 2: HwCollector Hardware Inventory  (hw_inventory.json, 12 h)
# ===========================================================================
$TI = $InventoryTemplateName
$invItems = New-Object System.Collections.ArrayList
function Add-InvItem { param($Item) [void]$invItems.Add($Item) }

# ---------------------------------------------------------------- master
Add-InvItem ([ordered]@{
    uuid        = Get-Uuid 'v102:item:hwmetrics.inventory.get'
    name        = 'HwCollector: инвентарь оборудования (JSON)'
    type        = 'ZABBIX_PASSIVE'
    key         = 'hwmetrics.inventory.get'
    delay       = '{$HW.INVENTORY.INTERVAL}'
    history     = '0'
    trends      = '0'
    value_type  = 'TEXT'
    description = 'Документ out\hw_inventory.json: серийные номера, парт-номера, артикулы, прошивки и хеши конфигурации для контроля замены комплектующих. Обновляется службой HwCollector каждые {$HW.INVENTORY.INTERVAL}. Master-item для зависимых элементов шаблона.'
    tags        = @(New-Tag 'component' 'raw')
})

# ---------------------------------------------------------------- collector
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: время сбора' -Key 'hwmetrics.inv.collected_at' -Path '$.collected_at_unix' -ValueType 'UNSIGNED' -Units 'unixtime' -Component 'inventory.collector')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: длительность сбора' -Key 'hwmetrics.inv.collector.duration' -Path '$.collector.duration_ms' -ValueType 'UNSIGNED' -Units 'ms' -Component 'inventory.collector')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хост коллектора' -Key 'hwmetrics.inv.collector.host' -Path '$.collector.host' -Component 'inventory.collector' -Heartbeat)
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: версия коллектора' -Key 'hwmetrics.inv.collector.version' -Path '$.collector.version' -Component 'inventory.collector' -Heartbeat)

# ---------------------------------------------------------------- system
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: имя узла' -Key 'hwmetrics.inv.system.hostname' -Path '$.system.hostname' -Component 'inventory.system')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: производитель компьютера' -Key 'hwmetrics.inv.system.manufacturer' -Path '$.system.manufacturer' -Component 'inventory.system')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: модель компьютера' -Key 'hwmetrics.inv.system.model' -Path '$.system.model' -Component 'inventory.system')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: серийный номер системы' -Key 'hwmetrics.inv.system.serial' -Path '$.system.serial_number' -Component 'inventory.system' -History '1d')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: UUID системы' -Key 'hwmetrics.inv.system.uuid' -Path '$.system.uuid' -Component 'inventory.system' -History '1d')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: имя ОС' -Key 'hwmetrics.inv.system.os' -Path '$.system.os_name' -ValueType 'TEXT' -Component 'inventory.system')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: версия ОС' -Key 'hwmetrics.inv.system.os_version' -Path '$.system.os_version' -Component 'inventory.system')

# ---------------------------------------------------------------- motherboard
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: производитель материнской платы' -Key 'hwmetrics.inv.board.manufacturer' -Path '$.motherboard.manufacturer' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: модель материнской платы' -Key 'hwmetrics.inv.board.product' -Path '$.motherboard.product' -ValueType 'TEXT' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: артикул материнской платы' -Key 'hwmetrics.inv.board.part_number' -Path '$.motherboard.part_number' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: серийный номер материнской платы' -Key 'hwmetrics.inv.board.serial' -Path '$.motherboard.serial_number' -Component 'inventory.motherboard' -History '1d')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: ревизия материнской платы' -Key 'hwmetrics.inv.board.version' -Path '$.motherboard.version' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: чипсет' -Key 'hwmetrics.inv.board.chipset' -Path '$.motherboard.chipset' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: версия BIOS' -Key 'hwmetrics.inv.board.bios_version' -Path '$.motherboard.bios_version' -Component 'inventory.motherboard')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: дата BIOS' -Key 'hwmetrics.inv.board.bios_date' -Path '$.motherboard.bios_date' -Component 'inventory.motherboard')

# ---------------------------------------------------------------- CPU
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: модель CPU' -Key 'hwmetrics.inv.cpu.name' -Path '$.cpu.name' -ValueType 'TEXT' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: производитель CPU' -Key 'hwmetrics.inv.cpu.manufacturer' -Path '$.cpu.manufacturer' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: артикул CPU' -Key 'hwmetrics.inv.cpu.part_number' -Path '$.cpu.part_number' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: серийный номер CPU' -Key 'hwmetrics.inv.cpu.serial' -Path '$.cpu.serial_number' -Component 'inventory.cpu' -History '1d')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: идентификатор CPU (CPUID)' -Key 'hwmetrics.inv.cpu.processor_id' -Path '$.cpu.processor_id' -Component 'inventory.cpu' -History '1d')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: сокет CPU' -Key 'hwmetrics.inv.cpu.socket' -Path '$.cpu.socket' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: ядра CPU' -Key 'hwmetrics.inv.cpu.cores' -Path '$.cpu.cores' -ValueType 'UNSIGNED' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: потоки CPU' -Key 'hwmetrics.inv.cpu.threads' -Path '$.cpu.threads' -ValueType 'UNSIGNED' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: базовая частота CPU' -Key 'hwmetrics.inv.cpu.base_clock' -Path '$.cpu.base_clock_mhz' -ValueType 'UNSIGNED' -Units 'MHz' -Component 'inventory.cpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: максимальная частота CPU' -Key 'hwmetrics.inv.cpu.max_clock' -Path '$.cpu.max_clock_mhz' -ValueType 'UNSIGNED' -Units 'MHz' -Component 'inventory.cpu')

# ---------------------------------------------------------------- memory aggregate
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: объём RAM' -Key 'hwmetrics.inv.memory.total' -Path '$.memory.total_gb' -Units 'GB' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: тип RAM' -Key 'hwmetrics.inv.memory.type' -Path '$.memory.type' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: частота RAM' -Key 'hwmetrics.inv.memory.speed' -Path '$.memory.speed_mts' -ValueType 'UNSIGNED' -Units 'MHz' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: напряжение RAM' -Key 'hwmetrics.inv.memory.voltage' -Path '$.memory.voltage_v' -Units 'V' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: всего слотов RAM' -Key 'hwmetrics.inv.memory.slots_total' -Path '$.memory.slots_total' -ValueType 'UNSIGNED' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: занято слотов RAM' -Key 'hwmetrics.inv.memory.slots_used' -Path '$.memory.slots_used' -ValueType 'UNSIGNED' -Component 'inventory.memory')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: свободно слотов RAM' -Key 'hwmetrics.inv.memory.slots_free' -Path '$.memory.slots_free' -ValueType 'UNSIGNED' -Component 'inventory.memory')

# ---------------------------------------------------------------- GPU aggregate
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: состояние драйвера GPU' -Key 'hwmetrics.inv.gpu.driver_state' -Path '$.gpus.driver_state' -Component 'inventory.gpu' -Heartbeat)
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: GPU на базовом драйвере Майкрософт' -Key 'hwmetrics.inv.gpu.basic_count' -Path '$.gpus.basic_driver_count' -ValueType 'UNSIGNED' -Component 'inventory.gpu')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: GPU с драйвером производителя' -Key 'hwmetrics.inv.gpu.vendor_count' -Path '$.gpus.vendor_driver_count' -ValueType 'UNSIGNED' -Component 'inventory.gpu')

# ---------------------------------------------------------------- configuration hashes and counters
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш конфигурации оборудования' -Key 'hwmetrics.inv.config_hash' -Path '$.inventory.config_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш системы' -Key 'hwmetrics.inv.hash.system' -Path '$.inventory.system_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш материнской платы' -Key 'hwmetrics.inv.hash.motherboard' -Path '$.inventory.motherboard_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш CPU' -Key 'hwmetrics.inv.hash.cpu' -Path '$.inventory.cpu_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш модулей памяти' -Key 'hwmetrics.inv.hash.memory' -Path '$.inventory.memory_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш GPU' -Key 'hwmetrics.inv.hash.gpu' -Path '$.inventory.gpu_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: хеш накопителей' -Key 'hwmetrics.inv.hash.storage' -Path '$.inventory.storage_hash' -Component 'inventory.hash')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: всего комплектующих' -Key 'hwmetrics.inv.components_total' -Path '$.inventory.components_total' -ValueType 'UNSIGNED' -Component 'inventory.count')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: модулей памяти' -Key 'hwmetrics.inv.memory_modules' -Path '$.inventory.memory_modules' -ValueType 'UNSIGNED' -Component 'inventory.count')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: GPU' -Key 'hwmetrics.inv.gpus' -Path '$.inventory.gpus' -ValueType 'UNSIGNED' -Component 'inventory.count')
Add-InvItem (New-InvItem -Name 'HwCollector Инвентарь: накопителей' -Key 'hwmetrics.inv.disks' -Path '$.inventory.disks' -ValueType 'UNSIGNED' -Component 'inventory.count')

# ---------------------------------------------------------------- inventory triggers
$invTriggers = New-Object System.Collections.ArrayList
function Add-InvTrigger { param($Trigger) [void]$invTriggers.Add($Trigger) }
$changeNote = 'Триггер сравнивает текущее значение с предыдущим (change()<>0) и снимается после следующего опроса (интервал {$HW.INVENTORY.INTERVAL}), если конфигурация стабильна. Сверьте S/N и P/N в Latest data; при плановой замене подтвердите замену комплектующего.'

Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: нет данных инвентаризации' -Expression ('nodata(/{0}/hwmetrics.inv.collected_at,{{$HW.INVENTORY.NODATA.PERIOD}})=1' -f $TI) -Priority 'DISASTER' -Component 'inventory' `
    -Description 'Агент Zabbix не возвращает документ hw_inventory.json в течение {$HW.INVENTORY.NODATA.PERIOD} (интервал {$HW.INVENTORY.INTERVAL}). Проверьте службу HwCollector, Zabbix Agent 2, UserParameter hwmetrics.inventory.get и TCP 10050.')
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: данные инвентаризации устарели' -Expression ('now()-last(/{0}/hwmetrics.inv.collected_at)>{{$HW.INVENTORY.DATA.AGE.MAX}}' -f $TI) -Priority 'WARNING' -Component 'inventory' `
    -Description 'Агент отдаёт кэшированный out\hw_inventory.json, но служба HwCollector не обновляла его дольше {$HW.INVENTORY.DATA.AGE.MAX} секунд (пропущено несколько циклов по {$HW.INVENTORY.INTERVAL}). Проверьте службу HwCollector и logs\hwcollector-service.log.')

Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась конфигурация оборудования' -Expression ('change(/{0}/hwmetrics.inv.config_hash)<>0' -f $TI) -Priority 'HIGH' -Component 'inventory.hash' `
    -Description ('Изменился общий хеш конфигурации оборудования (config_hash). Обнаружена замена или переустановка комплектующего. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась система (S/N/UUID)' -Expression ('change(/{0}/hwmetrics.inv.hash.system)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.system' `
    -Description ('Изменился хеш системы (производитель, модель, S/N, UUID). ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась материнская плата' -Expression ('change(/{0}/hwmetrics.inv.hash.motherboard)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.motherboard' `
    -Description ('Изменился хеш материнской платы (производитель, модель, S/N, P/N, ревизия). Возможна замена платы. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился процессор' -Expression ('change(/{0}/hwmetrics.inv.hash.cpu)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.cpu' `
    -Description ('Изменился хеш CPU (модель, производитель, P/N, S/N, CPUID, сокет). Возможна замена процессора. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась конфигурация памяти (замена ОЗУ)' -Expression ('change(/{0}/hwmetrics.inv.hash.memory)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.memory' `
    -Description ('Изменился хеш модулей памяти (слот, объём, тип, производитель, P/N, S/N). Возможна замена или перестановка модулей ОЗУ. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась конфигурация GPU (замена видеокарты)' -Expression ('change(/{0}/hwmetrics.inv.hash.gpu)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.gpu' `
    -Description ('Изменился хеш GPU (модель, вендор, партнёр, P/N, S/N, UUID, VRAM). Возможна замена видеокарты. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилась конфигурация накопителей (замена диска)' -Expression ('change(/{0}/hwmetrics.inv.hash.storage)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.storage' `
    -Description ('Изменился хеш накопителей (модель, P/N, S/N, объём, тип, шина). Возможна замена или перестановка дисков. ' + $changeNote))

Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилось количество комплектующих' -Expression ('change(/{0}/hwmetrics.inv.components_total)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.count' -Opdata 'Комплектующих: {ITEM.LASTVALUE1}' `
    -Description ('Изменилось суммарное количество комплектующих. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилось количество модулей памяти' -Expression ('change(/{0}/hwmetrics.inv.memory_modules)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.count' -Opdata 'Модулей: {ITEM.LASTVALUE1}' `
    -Description ('Изменилось число установленных модулей памяти. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилось количество GPU' -Expression ('change(/{0}/hwmetrics.inv.gpus)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.count' -Opdata 'GPU: {ITEM.LASTVALUE1}' `
    -Description ('Изменилось число видеокарт. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменилось количество накопителей' -Expression ('change(/{0}/hwmetrics.inv.disks)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.count' -Opdata 'Накопителей: {ITEM.LASTVALUE1}' `
    -Description ('Изменилось число накопителей. ' + $changeNote))

Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился серийный номер системы' -Expression ('change(/{0}/hwmetrics.inv.system.serial)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.system' -Opdata 'S/N: {ITEM.LASTVALUE1}' `
    -Description ('Изменился S/N системы. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился UUID системы' -Expression ('change(/{0}/hwmetrics.inv.system.uuid)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.system' -Opdata 'UUID: {ITEM.LASTVALUE1}' `
    -Description ('Изменился UUID системы. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился серийный номер материнской платы' -Expression ('change(/{0}/hwmetrics.inv.board.serial)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.motherboard' -Opdata 'S/N: {ITEM.LASTVALUE1}' `
    -Description ('Изменился S/N материнской платы. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился артикул материнской платы' -Expression ('change(/{0}/hwmetrics.inv.board.part_number)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.motherboard' -Opdata 'P/N: {ITEM.LASTVALUE1}' `
    -Description ('Изменился P/N материнской платы. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился серийный номер CPU' -Expression ('change(/{0}/hwmetrics.inv.cpu.serial)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.cpu' -Opdata 'S/N: {ITEM.LASTVALUE1}' `
    -Description ('Изменился S/N процессора. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился артикул CPU' -Expression ('change(/{0}/hwmetrics.inv.cpu.part_number)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.cpu' -Opdata 'P/N: {ITEM.LASTVALUE1}' `
    -Description ('Изменился P/N процессора. ' + $changeNote))
Add-InvTrigger (New-Trigger -Name 'HwCollector Инвентарь: изменился идентификатор CPU' -Expression ('change(/{0}/hwmetrics.inv.cpu.processor_id)<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.cpu' -Opdata 'CPUID: {ITEM.LASTVALUE1}' `
    -Description ('Изменился CPUID процессора. ' + $changeNote))

Add-OwnedTriggers -Items $invItems -Triggers $invTriggers -TemplateName $TI

# ---------------------------------------------------------------- LLD Inventory: RAM modules
$invRamProtos = @()
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: производитель' -Key 'hwmetrics.inv.ram.manufacturer[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.manufacturer') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: артикул' -Key 'hwmetrics.inv.ram.part_number[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.part_number') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}' -Triggers @(
    (New-TriggerProto -Name 'RAM [{#RAM_SLOT}]: изменился артикул (замена модуля)' -Expression ('change(/{0}/hwmetrics.inv.ram.part_number[{{#RAM_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.memory' -Opdata 'P/N: {ITEM.LASTVALUE1}' -Description 'Изменился парт-номер модуля RAM в слоте {#RAM_SLOT}. Возможна замена модуля ОЗУ. Сверьте значения и подтвердите замену.')
)
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: серийный номер' -Key 'hwmetrics.inv.ram.serial[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.serial_number') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}' -History '1d' -Triggers @(
    (New-TriggerProto -Name 'RAM [{#RAM_SLOT}]: изменился серийный номер (замена модуля)' -Expression ('change(/{0}/hwmetrics.inv.ram.serial[{{#RAM_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.memory' -Opdata 'S/N: {ITEM.LASTVALUE1}' -Description 'Изменился серийный номер модуля RAM в слоте {#RAM_SLOT}. Модуль ОЗУ заменён. Сверьте S/N и подтвердите замену.')
)
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: объём' -Key 'hwmetrics.inv.ram.size[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.size_gb') -ValueType 'FLOAT' -Units 'GB' -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: частота SPD' -Key 'hwmetrics.inv.ram.speed[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.speed_mts') -ValueType 'UNSIGNED' -Units 'MHz' -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: рабочая частота' -Key 'hwmetrics.inv.ram.configured_speed[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.configured_speed_mts') -ValueType 'UNSIGNED' -Units 'MHz' -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: тип' -Key 'hwmetrics.inv.ram.type[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.type') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: форм-фактор' -Key 'hwmetrics.inv.ram.form_factor[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.form_factor') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: напряжение' -Key 'hwmetrics.inv.ram.voltage[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.voltage_v') -ValueType 'FLOAT' -Units 'V' -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamProtos += New-InvProto -Name 'RAM [{#RAM_SLOT}]: банк' -Key 'hwmetrics.inv.ram.bank[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.bank') -Component 'inventory.memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$invRamRule = New-DiscoveryRule -Name 'Инвентарь: модули RAM (S/N, P/N, артикулы)' -Key 'hwmetrics.inv.discovery.ram' -Path '$.memory.modules' -Component 'inventory.memory' -MasterKey 'hwmetrics.inventory.get' `
    -Description 'Обнаруживает модули RAM для инвентаризации (S/N, P/N, производитель, тип, частота) и триггеров замены.' -Macros @(
        (New-LldMacro '{#RAM_ID}' '$.id'),
        (New-LldMacro '{#RAM_SLOT}' '$.slot'),
        (New-LldMacro '{#RAM_BANK}' '$.bank'),
        (New-LldMacro '{#RAM_TYPE}' '$.type'),
        (New-LldMacro '{#RAM_MANUFACTURER}' '$.manufacturer'),
        (New-LldMacro '{#RAM_PART}' '$.part_number'),
        (New-LldMacro '{#RAM_SERIAL}' '$.serial_number'),
        (New-LldMacro '{#RAM_SIZE}' '$.size_gb')
    ) -Prototypes $invRamProtos

# ---------------------------------------------------------------- LLD Inventory: GPUs
$invGpuProtos = @()
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: модель' -Key 'hwmetrics.inv.gpu.name[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.name') -ValueType 'TEXT' -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: производитель чипа' -Key 'hwmetrics.inv.gpu.vendor[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vendor') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: производитель платы' -Key 'hwmetrics.inv.gpu.partner[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.board_partner') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: артикул (P/N)' -Key 'hwmetrics.inv.gpu.pn[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.pn') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: изменился артикул (замена видеокарты)' -Expression ('change(/{0}/hwmetrics.inv.gpu.pn[{{#GPU_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.gpu' -Opdata 'P/N: {ITEM.LASTVALUE1}' -Description 'Изменился артикул (P/N) GPU {#GPU_NAME}. Возможна замена видеокарты. Сверьте P/N и подтвердите замену.')
)
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: источник P/N' -Key 'hwmetrics.inv.gpu.pn_source[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.pn_source') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: серийный номер' -Key 'hwmetrics.inv.gpu.serial[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.serial_number') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -History '1d' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: изменился серийный номер (замена видеокарты)' -Expression ('change(/{0}/hwmetrics.inv.gpu.serial[{{#GPU_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.gpu' -Opdata 'S/N: {ITEM.LASTVALUE1}' -Description 'Изменился серийный номер GPU {#GPU_NAME}. Видеокарта заменена. Сверьте S/N и подтвердите замену.')
)
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: UUID' -Key 'hwmetrics.inv.gpu.uuid[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.uuid') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -History '1d' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: изменился UUID' -Expression ('change(/{0}/hwmetrics.inv.gpu.uuid[{{#GPU_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.gpu' -Opdata 'UUID: {ITEM.LASTVALUE1}' -Description 'Изменился UUID GPU {#GPU_NAME}. Возможна замена видеокарты или смена устройства в слоте.')
)
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: PnP Device ID' -Key 'hwmetrics.inv.gpu.pnp_device_id[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.pnp_device_id') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: объём VRAM' -Key 'hwmetrics.inv.gpu.vram_total[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_total_mb') -ValueType 'FLOAT' -Units 'MB' -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: тип VRAM' -Key 'hwmetrics.inv.gpu.vram_type[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_type') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: версия драйвера' -Key 'hwmetrics.inv.gpu.driver[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_version') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: версия драйвера Windows' -Key 'hwmetrics.inv.gpu.driver_windows[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_version_windows') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: дата драйвера' -Key 'hwmetrics.inv.gpu.driver_date[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_date') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: версия VBIOS' -Key 'hwmetrics.inv.gpu.vbios[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vbios_version') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: тип драйвера' -Key 'hwmetrics.inv.gpu.driver_kind[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_kind') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: поставщик драйвера' -Key 'hwmetrics.inv.gpu.driver_provider[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_provider') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuProtos += New-InvProto -Name 'GPU [{#GPU_NAME}]: INF драйвера' -Key 'hwmetrics.inv.gpu.driver_inf[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_inf') -Component 'inventory.gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$invGpuRule = New-DiscoveryRule -Name 'Инвентарь: GPU (S/N, P/N, UUID, VBIOS)' -Key 'hwmetrics.inv.discovery.gpus' -Path '$.gpus.gpus' -Component 'inventory.gpu' -MasterKey 'hwmetrics.inventory.get' `
    -Description 'Обнаруживает GPU для инвентаризации (P/N, S/N, UUID, VBIOS, драйвер) и триггеров замены.' -Macros @(
        (New-LldMacro '{#GPU_ID}' '$.id'),
        (New-LldMacro '{#GPU_NAME}' '$.name'),
        (New-LldMacro '{#GPU_VENDOR}' '$.vendor'),
        (New-LldMacro '{#GPU_PARTNER}' '$.board_partner'),
        (New-LldMacro '{#GPU_PN}' '$.pn'),
        (New-LldMacro '{#GPU_SERIAL}' '$.serial_number'),
        (New-LldMacro '{#GPU_UUID}' '$.uuid')
    ) -Prototypes $invGpuProtos

# ---------------------------------------------------------------- LLD Inventory: disks
$invDiskProtos = @()
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: модель' -Key 'hwmetrics.inv.disk.model[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.model') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: производитель' -Key 'hwmetrics.inv.disk.manufacturer[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.manufacturer') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: артикул (P/N)' -Key 'hwmetrics.inv.disk.part_number[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.part_number') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: изменился артикул (замена накопителя)' -Expression ('change(/{0}/hwmetrics.inv.disk.part_number[{{#DISK_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.storage' -Opdata 'P/N: {ITEM.LASTVALUE1}' -Description 'Изменился артикул (P/N) диска [{#DISK_MODEL}]. Возможна замена накопителя. Сверьте P/N и подтвердите замену.')
)
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: серийный номер' -Key 'hwmetrics.inv.disk.serial[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.serial_number') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}' -History '1d' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: изменился серийный номер (замена накопителя)' -Expression ('change(/{0}/hwmetrics.inv.disk.serial[{{#DISK_ID}}])<>0' -f $TI) -Priority 'WARNING' -Component 'inventory.storage' -Opdata 'S/N: {ITEM.LASTVALUE1}' -Description 'Изменился серийный номер диска [{#DISK_MODEL}]. Накопитель заменён. Сверьте S/N и подтвердите замену.')
)
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: прошивка' -Key 'hwmetrics.inv.disk.firmware[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.firmware') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: изменилась прошивка' -Expression ('change(/{0}/hwmetrics.inv.disk.firmware[{{#DISK_ID}}])<>0' -f $TI) -Priority 'INFO' -Component 'inventory.storage' -Opdata 'Прошивка: {ITEM.LASTVALUE1}' -Description 'Изменилась версия прошивки накопителя [{#DISK_MODEL}]. Проверьте журнал обновления.')
)
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: объём' -Key 'hwmetrics.inv.disk.capacity[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.capacity_gb') -ValueType 'FLOAT' -Units 'GB' -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: тип носителя' -Key 'hwmetrics.inv.disk.media_type[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.media_type') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: шина' -Key 'hwmetrics.inv.disk.bus_type[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.bus_type') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: интерфейс' -Key 'hwmetrics.inv.disk.interface[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.interface') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: статус ресурса' -Key 'hwmetrics.inv.disk.health_status[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.health.status') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: статус SMART' -Key 'hwmetrics.inv.disk.smart_status[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.status') -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$invDiskProtos += New-InvProto -Name 'Диск [{#DISK_MODEL}]: наработка, ч' -Key 'hwmetrics.inv.disk.power_on_hours[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.smart.power_on_hours') -ValueType 'UNSIGNED' -Units 'h' -Component 'inventory.storage' -LldName 'disk' -LldValue '{#DISK_ID}' -ErrorValue '0'
$invDiskRule = New-DiscoveryRule -Name 'Инвентарь: накопители (S/N, P/N, прошивки)' -Key 'hwmetrics.inv.discovery.disks' -Path '$.storage.disks' -Component 'inventory.storage' -MasterKey 'hwmetrics.inventory.get' `
    -Description 'Обнаруживает накопители для инвентаризации (S/N, P/N, прошивка, объём, интерфейс) и триггеров замены.' -Macros @(
        (New-LldMacro '{#DISK_ID}' '$.id'),
        (New-LldMacro '{#DISK_INDEX}' '$.index'),
        (New-LldMacro '{#DISK_MODEL}' '$.model'),
        (New-LldMacro '{#DISK_MEDIA}' '$.media_type'),
        (New-LldMacro '{#DISK_BUS}' '$.bus_type'),
        (New-LldMacro '{#DISK_CAPACITY}' '$.capacity_gb'),
        (New-LldMacro '{#DISK_VOLUME}' '$.volumes[0]'),
        (New-LldMacro '{#DISK_PART}' '$.part_number'),
        (New-LldMacro '{#DISK_SERIAL}' '$.serial_number')
    ) -Prototypes $invDiskProtos

# ---------------------------------------------------------------- inventory template macros
$inventoryMacros = @(
    @{ macro = '{$HW.INVENTORY.INTERVAL}'; value = '12h'; description = 'Интервал опроса hwmetrics.inventory.get; согласуйте с Service.InventoryIntervalHours в config\hwcollector.json.' },
    @{ macro = '{$HW.INVENTORY.NODATA.PERIOD}'; value = '26h'; description = 'Период отсутствия данных для аварийного триггера (интервал 12h с запасом).' },
    @{ macro = '{$HW.INVENTORY.DATA.AGE.MAX}'; value = '129600'; description = 'Максимальный допустимый возраст inventory-снимка, секунд (36 ч = 3 интервала по 12h).' }
)

$inventoryTemplate = [ordered]@{
    uuid        = Get-Uuid ('v102:template:' + $TI)
    template    = $TI
    name        = $TI
    description = @"
Инвентаризация оборудования HwCollector 1.1.1: серийные номера (S/N), парт-номера (P/N), артикулы,
прошивки, объёмы и хеши конфигурации. Данные берутся из out\hw_inventory.json через UserParameter
hwmetrics.inventory.get (режим hwcollector.exe -Mode GetInventory) и обновляются дважды в сутки ({$HW.INVENTORY.INTERVAL}).

Требования к наблюдаемому хосту:
  * HwCollector 1.1.1 установлен и служба Windows "HwCollector" запущена
  * Zabbix Agent 2 с UserParameter hwmetrics.inventory.get
  * TCP 10050 доступен с Zabbix Server

Шаблон создаёт зависимые элементы через JSONPath, LLD для модулей RAM, GPU и накопителей,
а также триггеры замены комплектующих на основе change(S/N), change(P/N), change(*_hash) и
изменения количества комплектующих. Пороговые метрики состояния — в шаблоне "HwCollector Hardware State".
"@
    groups      = @([ordered]@{ name = 'Templates/Hardware' })
    macros      = $inventoryMacros
    items       = @($invItems)
    discovery_rules = @($invRamRule, $invGpuRule, $invDiskRule)
}

# ===========================================================================
#  Export source model and import into Zabbix
# ===========================================================================
$export = [ordered]@{
    zabbix_export = [ordered]@{
        version         = '8.0'
        template_groups = @([ordered]@{ uuid = Get-Uuid 'group:Templates/Hardware'; name = 'Templates/Hardware' })
        templates       = @($stateTemplate, $inventoryTemplate)
    }
}

$json = $export | ConvertTo-Json -Depth 100
[IO.File]::WriteAllText($sourceOut, $json, (New-Object Text.UTF8Encoding($false)))
Write-Host ("Template source written: {0} ({1:N0} bytes)" -f $sourceOut, (Get-Item $sourceOut).Length)
Write-Host ("State:     items={0}, triggers={1}, discovery rules={2}" -f $items.Count, $triggers.Count, 8)
Write-Host ("Inventory: items={0}, triggers={1}, discovery rules={2}" -f $invItems.Count, $invTriggers.Count, 3)

if (-not $SkipImport) {
    if (-not $Server) { throw 'Zabbix API URL is not set. Pass -Server or set ZABBIX_URL.' }
    if (-not $User) { throw 'Zabbix API user is not set. Pass -User or set ZABBIX_USER.' }
    if (-not $Password) { throw 'Zabbix API password is not set. Pass -Password or set ZABBIX_PASSWORD.' }
    $api = $Server
    $loginBody = @{ jsonrpc = '2.0'; method = 'user.login'; params = @{ username = $User; password = $Password }; id = 1 } | ConvertTo-Json -Depth 5 -Compress
    $token = (Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($loginBody)) -TimeoutSec 30).result
    $headers = @{ Authorization = "Bearer $token" }

    function Invoke-Zabbix {
        param([string]$Method, [object]$Params, [int]$TimeoutSec = 60)
        $payload = @{ jsonrpc = '2.0'; method = $Method; params = $Params; id = 1 } | ConvertTo-Json -Depth 30 -Compress
        $resp = Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($payload)) -TimeoutSec $TimeoutSec
        if ($resp.error) {
            throw ("Zabbix API {0} failed: {1} {2}" -f $Method, $resp.error.message, ($resp.error.data | ConvertTo-Json -Compress -Depth 5))
        }
        return $resp.result
    }

    function Remove-DuplicateTemplateTriggers {
        param(
            [string]$TemplateId,
            [string]$TemplateName,
            [object]$TemplateModel
        )
        $expectedTriggers = @{}
        foreach ($item in @($TemplateModel['items'])) {
            foreach ($tr in @($item['triggers'])) {
                if ($tr -and $tr['name']) { $expectedTriggers[[string]$tr['name']] = [string]$tr['uuid'] }
            }
        }
        $expectedPrototypes = @{}
        foreach ($rule in @($TemplateModel['discovery_rules'])) {
            foreach ($proto in @($rule['item_prototypes'])) {
                foreach ($tr in @($proto['trigger_prototypes'])) {
                    if ($tr -and $tr['name']) { $expectedPrototypes[[string]$tr['name']] = [string]$tr['uuid'] }
                }
            }
        }
        $checks = @(
            @{ GetMethod = 'trigger.get'; DeleteMethod = 'trigger.delete'; Expected = $expectedTriggers; Label = 'trigger' },
            @{ GetMethod = 'triggerprototype.get'; DeleteMethod = 'triggerprototype.delete'; Expected = $expectedPrototypes; Label = 'trigger prototype' }
        )
        foreach ($check in $checks) {
            $rows = @(Invoke-Zabbix -Method $check.GetMethod -Params @{ hostids = @($TemplateId); output = @('triggerid', 'description', 'expression', 'uuid') })
            $groups = @($rows | Group-Object -Property description)
            $toDelete = New-Object System.Collections.ArrayList
            foreach ($group in $groups) {
                if ($group.Count -le 1) { continue }
                $trigName = [string]$group.Name
                $keepUuid = [string]$check.Expected[$trigName]
                if (-not $keepUuid) {
                    Write-Warning ("Template '{0}': duplicate {1} '{2}' has no matching UUID in source model; skipped." -f $TemplateName, $check.Label, $trigName)
                    continue
                }
                $keeper = @($group.Group | Where-Object { [string]$_.uuid -eq $keepUuid })
                if ($keeper.Count -ne 1) {
                    Write-Warning ("Template '{0}': cannot pick source {1} '{2}' by UUID {3}; skipped." -f $TemplateName, $check.Label, $trigName, $keepUuid)
                    continue
                }
                foreach ($extra in @($group.Group | Where-Object { [string]$_.triggerid -ne [string]$keeper[0].triggerid })) {
                    [void]$toDelete.Add([string]$extra.triggerid)
                    Write-Host ("Duplicate {0} '{1}' in '{2}': removing triggerid={3}, uuid={4} (kept triggerid={5}, uuid={6})." -f $check.Label, $trigName, $TemplateName, $extra.triggerid, $extra.uuid, $keeper[0].triggerid, $keeper[0].uuid)
                }
            }
            if ($toDelete.Count -gt 0) {
                [void](Invoke-Zabbix -Method $check.DeleteMethod -Params @($toDelete.ToArray()))
                Write-Host ("Removed {0} duplicate {1}(s) from template '{2}'." -f $toDelete.Count, $check.Label, $TemplateName)
            } else {
                Write-Host ("No duplicate {0}s found in template '{1}'." -f $check.Label, $TemplateName)
            }
        }
    }

    $templateTargets = @(
        @{ Name = $T; YamlOut = $stateYamlOut; Model = $stateTemplate },
        @{ Name = $TI; YamlOut = $inventoryYamlOut; Model = $inventoryTemplate }
    )

    # Remove previously imported copies of these templates (full mode only).
    if ($InPlace) {
        Write-Host 'In-place import mode: existing templates are kept; duplicate triggers will be cleaned up after import.'
    } else {
    foreach ($target in $templateTargets) {
        $existing = @(Invoke-Zabbix -Method 'template.get' -Params @{ output = @('templateid', 'host'); filter = @{ host = $target.Name } })
        foreach ($tpl in $existing) {
            if ($tpl.host -ne $target.Name) { continue }
            $hosts = @(Invoke-Zabbix -Method 'host.get' -Params @{ output = @('hostid', 'host'); selectParentTemplates = @('templateid'); templateids = @($tpl.templateid) })
            foreach ($h in $hosts) {
                $remaining = @($h.parentTemplates | ForEach-Object { $_.templateid } | Where-Object { $_ -ne $tpl.templateid })
                [void](Invoke-Zabbix -Method 'host.update' -Params @{ hostid = $h.hostid; templates = @($remaining | ForEach-Object { @{ templateid = $_ } }) })
                Write-Host ("Template '{0}' unlinked from host {1} ({2})." -f $target.Name, $h.host, $h.hostid)
            }
            [void](Invoke-Zabbix -Method 'template.delete' -Params @($tpl.templateid))
            Write-Host ("Existing template '{0}' deleted: {1}" -f $target.Name, $tpl.templateid)
        }
    }
    }

    $importParams = @{
        format = 'json'
        source = $json
        rules  = @{
            template_groups = @{ createMissing = $true; updateExisting = $true }
            templates       = @{ createMissing = $true; updateExisting = $true }
            items           = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
            triggers        = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
            discoveryRules  = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
            graphs          = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
            valueMaps       = @{ createMissing = $true; updateExisting = $true }
            templateLinkage = @{ createMissing = $true }
        }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        [void](Invoke-Zabbix -Method 'configuration.import' -Params $importParams -TimeoutSec 120)
    } catch {
        Write-Host ("Import failed in {0} ms" -f $sw.ElapsedMilliseconds)
        throw
    }
    $sw.Stop()
    Write-Host ("Import OK in {0} ms" -f $sw.ElapsedMilliseconds)

    foreach ($target in $templateTargets) {
        $created = @(Invoke-Zabbix -Method 'template.get' -Params @{ output = @('templateid', 'host'); filter = @{ host = $target.Name } })
        if ($created.Count -eq 0) { throw ("Template was imported but cannot be found: " + $target.Name) }
        $templateId = $created[0].templateid
        Write-Host ("Template '{0}' id: {1}" -f $target.Name, $templateId)
        Remove-DuplicateTemplateTriggers -TemplateId $templateId -TemplateName $target.Name -TemplateModel $target.Model
        $yaml = Invoke-Zabbix -Method 'configuration.export' -Params @{ format = 'yaml'; options = @{ templates = @($templateId) } } -TimeoutSec 120
        [IO.File]::WriteAllText($target.YamlOut, $yaml, (New-Object Text.UTF8Encoding($false)))
        Write-Host ("Canonical YAML exported: {0} ({1:N0} bytes)" -f $target.YamlOut, (Get-Item $target.YamlOut).Length)
    }
}
