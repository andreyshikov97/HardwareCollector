#requires -Version 5.1
<#
    Builds the Zabbix 8.0 template for HwCollector:
      1. Generates the template object model.
      2. Imports it through configuration.import (format=json).
      3. Exports the canonical YAML from Zabbix into deploy\zabbix_template_hwcollector.yaml.

    Usage (from an elevated or normal prompt):
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_template.ps1
#>
[CmdletBinding()]
param(
    [string]$Server = 'http://192.168.0.166/api_jsonrpc.php',
    [string]$User = 'Admin',
    [string]$Password = 'zabbix',
    [string]$TemplateName = 'HwCollector Hardware Metrics',
    [switch]$SkipImport
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$jsonOut = Join-Path $root 'tools\template_source.json'
$yamlOut = Join-Path $root 'deploy\zabbix_template_hwcollector.yaml'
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

$script:tagCache = @{}
function Get-ItemTags {
    param([string]$Component, [string]$ExtraName, [string]$ExtraValue)
    $tags = @(New-Tag 'component' $Component)
    if ($ExtraName) { $tags += New-Tag $ExtraName $ExtraValue }
    return $tags
}

function New-DepItem {
    param(
        [string]$Name,
        [string]$Key,
        [string]$Path,
        [string]$ValueType = 'FLOAT',
        [string]$Units,
        [string]$History = '7d',
        [string]$Trends = '7d',
        [string]$Component = 'system',
        [switch]$Heartbeat,
        [switch]$Boolean
    )
    $pre = New-Object System.Collections.ArrayList
    [void]$pre.Add([ordered]@{ type = 'JSONPATH'; parameters = @($Path); error_handler = 'DISCARD_VALUE' })
    if ($ValueType -eq 'CHAR' -or $ValueType -eq 'TEXT') {
        [void]$pre.Add([ordered]@{ type = 'STR_REPLACE'; parameters = @('null', '') })
    }
    if ($Boolean) {
        [void]$pre.Add([ordered]@{ type = 'BOOL_TO_DECIMAL' })
    }
    if ($Heartbeat) {
        [void]$pre.Add([ordered]@{ type = 'DISCARD_UNCHANGED_HEARTBEAT'; parameters = @('1d') })
    }
    $item = [ordered]@{
        uuid         = Get-Uuid ("item:" + $Key)
        name         = $Name
        type         = 'DEPENDENT'
        key          = $Key
        value_type   = $ValueType
        history      = $History
        trends       = $Trends
        preprocessing = @($pre)
        master_item  = [ordered]@{ key = 'hwmetrics.get' }
        tags         = @(New-Tag 'component' $Component)
    }
    if ($Units) { $item['units'] = $Units }
    return $item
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
        [string]$ErrorValue,
        [object[]]$Triggers = @()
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
    }
    $item = [ordered]@{
        uuid          = Get-Uuid ("proto:" + $Key)
        name          = $Name
        type          = 'DEPENDENT'
        key           = $Key
        value_type    = $ValueType
        history       = $History
        trends        = $Trends
        preprocessing = @($steps)
        master_item   = [ordered]@{ key = 'hwmetrics.get' }
        tags          = Get-ItemTags -Component $Component -ExtraName $LldName -ExtraValue $LldValue
    }
    if ($Units) { $item['units'] = $Units }
    if ($Triggers.Count -gt 0) { $item['trigger_prototypes'] = $Triggers }
    return $item
}

function New-Trigger {
    param(
        [string]$Name,
        [string]$Expression,
        [string]$Priority = 'WARNING',
        [string]$Description,
        [string]$Component = 'system',
        [string]$Opdata
    )
    $trigger = [ordered]@{
        uuid        = Get-Uuid ("trigger:" + $Expression)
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
        [string]$Component
    )
    $rule = [ordered]@{
        uuid          = Get-Uuid ("lld:" + $Key)
        name          = $Name
        type          = 'DEPENDENT'
        key           = $Key
        description   = $Description
        master_item   = [ordered]@{ key = 'hwmetrics.get' }
        preprocessing = @([ordered]@{ type = 'JSONPATH'; parameters = @($Path) })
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

$T = $TemplateName
$items = New-Object System.Collections.ArrayList
function Add-Item { param($Item) [void]$items.Add($Item) }

# ---------------------------------------------------------------- master + collector
Add-Item ([ordered]@{
    uuid        = Get-Uuid 'item:hwmetrics.get'
    name        = 'HwCollector: исходный JSON'
    type        = 'ZABBIX_PASSIVE'
    key         = 'hwmetrics.get'
    delay       = '{$HW.COLLECT.INTERVAL}'
    history     = '0'
    trends      = '0'
    value_type  = 'TEXT'
    description = 'Единый JSON-снимок со всеми аппаратными метриками. Master-item для всех зависимых элементов шаблона.'
    tags        = @(New-Tag 'component' 'raw')
})

Add-Item (New-DepItem -Name 'HwCollector: время сбора' -Key 'hwmetrics.collected_at' -Path '$.collected_at_unix' -ValueType 'UNSIGNED' -Units 'unixtime' -Component 'collector')
Add-Item (New-DepItem -Name 'HwCollector: длительность сбора' -Key 'hwmetrics.collector.duration' -Path '$.collector.duration_ms' -ValueType 'UNSIGNED' -Units 'ms' -Component 'collector')
Add-Item (New-DepItem -Name 'HwCollector: хост коллектора' -Key 'hwmetrics.collector.host' -Path '$.collector.host' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'collector' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия коллектора' -Key 'hwmetrics.collector.version' -Path '$.collector.version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'collector' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: аптайм' -Key 'hwmetrics.system.uptime' -Path '$.uptime_seconds' -ValueType 'UNSIGNED' -Units 'uptime' -Component 'system')

# ---------------------------------------------------------------- system / board / cpu
Add-Item (New-DepItem -Name 'HwCollector: имя ОС' -Key 'hwmetrics.system.os' -Path '$.system.os_name' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия ОС' -Key 'hwmetrics.system.os_version' -Path '$.system.os_version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: модель компьютера' -Key 'hwmetrics.system.model' -Path '$.system.model' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: серийный номер системы' -Key 'hwmetrics.system.serial' -Path '$.system.serial_number' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: UUID системы' -Key 'hwmetrics.system.uuid' -Path '$.system.uuid' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'system' -Heartbeat)

Add-Item (New-DepItem -Name 'HwCollector: модель материнской платы' -Key 'hwmetrics.board.product' -Path '$.motherboard.product' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: артикул материнской платы' -Key 'hwmetrics.board.part_number' -Path '$.motherboard.part_number' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: серийный номер материнской платы' -Key 'hwmetrics.board.serial' -Path '$.motherboard.serial_number' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: чипсет' -Key 'hwmetrics.board.chipset' -Path '$.motherboard.chipset' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: версия BIOS' -Key 'hwmetrics.board.bios_version' -Path '$.motherboard.bios_version' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'motherboard' -Heartbeat)

Add-Item (New-DepItem -Name 'HwCollector: модель CPU' -Key 'hwmetrics.cpu.name' -Path '$.cpu.name' -ValueType 'TEXT' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: артикул CPU' -Key 'hwmetrics.cpu.part_number' -Path '$.cpu.part_number' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: серийный номер CPU' -Key 'hwmetrics.cpu.serial' -Path '$.cpu.serial_number' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cpu' -Heartbeat)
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
Add-Item (New-DepItem -Name 'HwCollector: обороты помпы' -Key 'hwmetrics.cooling.pump_rpm' -Path '$.cooling.pump_rpm' -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: обнаружена СЖО' -Key 'hwmetrics.cooling.liquid_present' -Path '$.cooling.liquid_cooling_present' -ValueType 'UNSIGNED' -Component 'cooling' -Boolean)
Add-Item (New-DepItem -Name 'HwCollector: состояние СЖО' -Key 'hwmetrics.cooling.liquid_status' -Path '$.cooling.liquid_cooling_status' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'cooling' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: работающих корпусных вентиляторов' -Key 'hwmetrics.cooling.case_fans_running' -Path '$.cooling.case_fans_running' -ValueType 'UNSIGNED' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: всего вентиляторов' -Key 'hwmetrics.cooling.fans_total' -Path '$.summary.fans_total' -ValueType 'UNSIGNED' -Trends '0' -Component 'cooling')
Add-Item (New-DepItem -Name 'HwCollector: работающих вентиляторов' -Key 'hwmetrics.cooling.fans_running' -Path '$.summary.fans_running' -ValueType 'UNSIGNED' -Component 'cooling')

Add-Item (New-DepItem -Name 'HwCollector: общий статус оборудования' -Key 'hwmetrics.summary.health' -Path '$.summary.health_status' -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'summary' -Heartbeat)
Add-Item (New-DepItem -Name 'HwCollector: всего проблем' -Key 'hwmetrics.summary.issues' -Path '$.summary.issues_total' -ValueType 'UNSIGNED' -Component 'summary')
Add-Item (New-DepItem -Name 'HwCollector: критических проблем' -Key 'hwmetrics.summary.issues_critical' -Path '$.summary.issues_critical' -ValueType 'UNSIGNED' -Component 'summary')
Add-Item (New-DepItem -Name 'HwCollector: предупреждений' -Key 'hwmetrics.summary.issues_warning' -Path '$.summary.issues_warning' -ValueType 'UNSIGNED' -Component 'summary')

# ---------------------------------------------------------------- triggers
$triggers = New-Object System.Collections.ArrayList
function Add-Trigger { param($Trigger) [void]$triggers.Add($Trigger) }

Add-Trigger (New-Trigger -Name 'HwCollector: нет данных об оборудовании' -Expression ('nodata(/{0}/hwmetrics.collected_at,{{$HW.NODATA.PERIOD}})=1' -f $T) -Priority 'DISASTER' -Component 'collector' `
    -Description 'Агент не возвращает JSON-снимок в течение {$HW.NODATA.PERIOD}. Проверьте Zabbix Agent 2, UserParameter hwmetrics.get и сетевую доступность.')
Add-Trigger (New-Trigger -Name 'HwCollector: снимок метрик устарел' -Expression ('now()-last(/{0}/hwmetrics.collected_at)>{{$HW.DATA.AGE.MAX}}' -f $T) -Priority 'WARNING' -Component 'collector' `
    -Description 'Агент отдаёт кэшированный снимок, но плановая задача не обновляла его дольше {$HW.DATA.AGE.MAX} секунд.')

Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура CPU' -Expression ('min(/{0}/hwmetrics.cpu.temperature,5m)>{{$HW.CPU.TEMP.MAX}}' -f $T) -Priority 'HIGH' -Component 'cpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура CPU превышает {$HW.CPU.TEMP.MAX} °C в течение 5 минут. Проверьте кулер, помпу и продув корпуса.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая загрузка CPU' -Expression ('avg(/{0}/hwmetrics.cpu.load,5m)>{{$HW.CPU.LOAD.MAX}}' -f $T) -Priority 'WARNING' -Component 'cpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Средняя загрузка CPU превышает {$HW.CPU.LOAD.MAX}% в течение 5 минут.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая загрузка RAM' -Expression ('avg(/{0}/hwmetrics.memory.used_pct,5m)>{{$HW.RAM.USED.MAX}}' -f $T) -Priority 'WARNING' -Component 'memory' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Среднее использование RAM превышает {$HW.RAM.USED.MAX}% в течение 5 минут.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура GPU' -Expression ('min(/{0}/hwmetrics.gpu.temperature,5m)>{{$HW.GPU.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура ядра GPU превышает {$HW.GPU.TEMP.MAX} °C в течение 5 минут.')
Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура горячей точки GPU' -Expression ('min(/{0}/hwmetrics.gpu.hotspot,5m)>{{$HW.GPU.HOTSPOT.MAX}}' -f $T) -Priority 'HIGH' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура горячей точки GPU превышает {$HW.GPU.HOTSPOT.MAX} °C в течение 5 минут. Проверьте охлаждение GPU и продув корпуса.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура VRM' -Expression ('min(/{0}/hwmetrics.temperature.vrm,5m)>{{$HW.VRM.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'motherboard' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура VRM MOS превышает {$HW.VRM.TEMP.MAX} °C в течение 5 минут.')
Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура чипсета' -Expression ('min(/{0}/hwmetrics.temperature.chipset,5m)>{{$HW.CHIPSET.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'motherboard' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура чипсета (PCH) превышает {$HW.CHIPSET.TEMP.MAX} °C в течение 5 минут.')

Add-Trigger (New-Trigger -Name 'HwCollector: низкое напряжение батарейки CMOS' -Expression ('last(/{0}/hwmetrics.voltage.cmos)<{{$HW.CMOS.MIN}}' -f $T) -Priority 'WARNING' -Component 'voltage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Напряжение батарейки CMOS ниже {$HW.CMOS.MIN} В. Замените батарейку CR2032, чтобы не потерять настройки BIOS.')

Add-Trigger (New-Trigger -Name 'HwCollector: высокая температура диска' -Expression ('min(/{0}/hwmetrics.storage.temperature_max,5m)>{{$HW.DISK.TEMP.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура хотя бы одного диска превышает {$HW.DISK.TEMP.WARN} °C в течение 5 минут.')
Add-Trigger (New-Trigger -Name 'HwCollector: критическая температура диска' -Expression ('min(/{0}/hwmetrics.storage.temperature_max,5m)>{{$HW.DISK.TEMP.CRIT}}' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' `
    -Description 'Температура хотя бы одного диска превышает {$HW.DISK.TEMP.CRIT} °C в течение 5 минут.')
Add-Trigger (New-Trigger -Name 'HwCollector: низкий ресурс диска' -Expression ('last(/{0}/hwmetrics.storage.health_min)<{{$HW.DISK.HEALTH.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Минимум: {ITEM.LASTVALUE1}%' `
    -Description 'Оценка ресурса хотя бы одного диска ниже {$HW.DISK.HEALTH.WARN}%. Запланируйте замену и проверьте резервные копии.')
Add-Trigger (New-Trigger -Name 'HwCollector: критический ресурс диска' -Expression ('last(/{0}/hwmetrics.storage.health_min)<{{$HW.DISK.HEALTH.CRIT}}' -f $T) -Priority 'HIGH' -Component 'storage' -Opdata 'Минимум: {ITEM.LASTVALUE1}%' `
    -Description 'Оценка ресурса хотя бы одного диска ниже {$HW.DISK.HEALTH.CRIT}%. Замените диск как можно скорее.')
Add-Trigger (New-Trigger -Name 'HwCollector: зафиксирована ошибка SMART' -Expression ('last(/{0}/hwmetrics.storage.smart_failed)>{{$HW.SMART.FAIL.MAX}}' -f $T) -Priority 'DISASTER' -Component 'storage' -Opdata 'Дисков: {ITEM.LASTVALUE1}' `
    -Description 'Хотя бы один диск сообщает общую ошибку SMART. Немедленно создайте резервную копию данных.')

Add-Trigger (New-Trigger -Name 'HwCollector: вентилятор CPU не вращается' -Expression ('min(/{0}/hwmetrics.cooling.cpu_fan_rpm,5m)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Текущее: {ITEM.LASTVALUE1} об/мин' `
    -Description 'Обороты вентилятора CPU ниже {$HW.FAN.MIN.RPM} об/мин в течение 5 минут. Проверьте подключение вентилятора и кулер.')
Add-Trigger (New-Trigger -Name 'HwCollector: помпа СЖО не работает' -Expression ('last(/{0}/hwmetrics.cooling.liquid_present)=1 and min(/{0}/hwmetrics.cooling.pump_rpm,3m)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Помпа: {ITEM.LASTVALUE2} об/мин' `
    -Description 'Обнаружена СЖО, но обороты помпы ниже {$HW.FAN.MIN.RPM} об/мин в течение 3 минут.')

Add-Trigger (New-Trigger -Name 'HwCollector: обнаружены критические проблемы оборудования' -Expression ('last(/{0}/hwmetrics.summary.issues_critical)>0' -f $T) -Priority 'WARNING' -Component 'summary' -Opdata 'Критических проблем: {ITEM.LASTVALUE1}' `
    -Description 'Коллектор сообщил об одной или нескольких критических проблемах оборудования. Проверьте массив issues в исходном JSON.')
Add-Trigger (New-Trigger -Name 'HwCollector: состояние оборудования не в норме' -Expression ('last(/{0}/hwmetrics.summary.health)<>"ok"' -f $T) -Priority 'WARNING' -Component 'summary' -Opdata 'Статус: {ITEM.LASTVALUE1}' `
    -Description 'Итоговый статус оборудования не ok. Проверьте массив issues в исходном JSON.')

# Zabbix import schema nests triggers inside the item they belong to.
foreach ($trigger in $triggers) {
    $match = [regex]::Match([string]$trigger.expression, '/' + [regex]::Escape($T) + '/([^,\[\)]+)')
    if (-not $match.Success) { throw ('Cannot resolve item for trigger: ' + $trigger.name) }
    $ownerKey = $match.Groups[1].Value
    $owner = $items | Where-Object { $_.key -eq $ownerKey } | Select-Object -First 1
    if (-not $owner) { throw ('Trigger owner item not found: ' + $ownerKey + ' (' + $trigger.name + ')') }
    if (-not $owner.Contains('triggers')) { $owner['triggers'] = @() }
    $owner['triggers'] = @($owner['triggers']) + $trigger
}

# ---------------------------------------------------------------- LLD: disks (common)
$diskMacros = @(
    (New-LldMacro '{#DISK_ID}' '$.id'),
    (New-LldMacro '{#DISK_INDEX}' '$.index'),
    (New-LldMacro '{#DISK_MODEL}' '$.model'),
    (New-LldMacro '{#DISK_SERIAL}' '$.serial_number'),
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
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: высокая температура' -Expression ('min(/{0}/hwmetrics.disk.temperature[{{#DISK_ID}}],5m)>{{$HW.DISK.TEMP.WARN}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура диска превышает {$HW.DISK.TEMP.WARN} °C в течение 5 минут.'),
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: критическая температура' -Expression ('min(/{0}/hwmetrics.disk.temperature[{{#DISK_ID}}],5m)>{{$HW.DISK.TEMP.CRIT}}' -f $T) -Priority 'AVERAGE' -Component 'storage' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура диска превышает {$HW.DISK.TEMP.CRIT} °C в течение 5 минут.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: загрузка' -Key 'hwmetrics.disk.load[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.load_pct') -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: занято места' -Key 'hwmetrics.disk.used_pct[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.used_pct') -Units '%' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}' -Triggers @(
    (New-TriggerProto -Name 'Диск [{#DISK_MODEL}]: том почти заполнен' -Expression ('min(/{0}/hwmetrics.disk.used_pct[{{#DISK_ID}}],30m)>{{$HW.DISK.USED.MAX}}' -f $T) -Priority 'WARNING' -Component 'storage' -Opdata 'Занято: {ITEM.LASTVALUE1}%' -Description 'Занятое место на диске превышает {$HW.DISK.USED.MAX}% в течение 30 минут.')
)
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: скорость чтения' -Key 'hwmetrics.disk.read_bps[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.read_bps') -Units 'Bps' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: скорость записи' -Key 'hwmetrics.disk.write_bps[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.write_bps') -Units 'Bps' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: наработка, ч' -Key 'hwmetrics.disk.power_on_hours[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.power_on_hours') -ValueType 'UNSIGNED' -Units 'h' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'
$diskProtos += New-DepItemProto -Name 'Диск [{#DISK_MODEL}]: объём' -Key 'hwmetrics.disk.capacity[{#DISK_ID}]' -Path ('$.storage.storage_map.{#DISK_ID}.capacity_gb') -Units 'GB' -Trends '0' -Component 'storage' -LldName 'disk' -LldValue '{#DISK_ID}'

$diskRule = New-DiscoveryRule -Name 'Обнаружение дисков' -Key 'hwmetrics.discovery.disks' -Path '$.storage.disks' -Component 'storage' `
    -Description 'Обнаруживает физические диски (HDD/SSD/NVMe) и их общие метрики SMART.' -Macros $diskMacros -Prototypes $diskProtos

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

# ---------------------------------------------------------------- LLD: GPUs
$gpuProtos = @()
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: загрузка' -Key 'hwmetrics.gpu.item.load[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.load_pct') -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура' -Key 'hwmetrics.gpu.item.temperature[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.temperature_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: высокая температура' -Expression ('min(/{0}/hwmetrics.gpu.item.temperature[{{#GPU_ID}}],5m)>{{$HW.GPU.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура ядра GPU превышает {$HW.GPU.TEMP.MAX} °C в течение 5 минут.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура горячей точки' -Key 'hwmetrics.gpu.item.hotspot[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.hotspot_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: критическая температура горячей точки' -Expression ('min(/{0}/hwmetrics.gpu.item.hotspot[{{#GPU_ID}}],5m)>{{$HW.GPU.HOTSPOT.MAX}}' -f $T) -Priority 'HIGH' -Component 'gpu' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура горячей точки GPU превышает {$HW.GPU.HOTSPOT.MAX} °C в течение 5 минут.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: температура памяти' -Key 'hwmetrics.gpu.item.memory_temperature[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.memory_temp_c') -Units $degC -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: объём VRAM' -Key 'hwmetrics.gpu.item.vram_total[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_total_mb') -Units 'MB' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: использование VRAM' -Key 'hwmetrics.gpu.item.vram_used_pct[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_used_pct') -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}' -Triggers @(
    (New-TriggerProto -Name 'GPU [{#GPU_NAME}]: высокое использование VRAM' -Expression ('avg(/{0}/hwmetrics.gpu.item.vram_used_pct[{{#GPU_ID}}],5m)>{{$HW.GPU.VRAM.MAX}}' -f $T) -Priority 'WARNING' -Component 'gpu' -Opdata 'Занято: {ITEM.LASTVALUE1}%' -Description 'Использование VRAM превышает {$HW.GPU.VRAM.MAX}% в течение 5 минут.')
)
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: скорость вентилятора' -Key 'hwmetrics.gpu.item.fan_pct[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.fan_speed_pct') -ValueType 'UNSIGNED' -Units '%' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: обороты вентилятора' -Key 'hwmetrics.gpu.item.fan_rpm[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.fan_speed_rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: мощность' -Key 'hwmetrics.gpu.item.power[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.power_w') -Units 'W' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: тип VRAM' -Key 'hwmetrics.gpu.item.vram_type[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vram_type') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: артикул' -Key 'hwmetrics.gpu.item.pn[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.pn') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: серийный номер' -Key 'hwmetrics.gpu.item.serial[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.serial_number') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: версия драйвера' -Key 'hwmetrics.gpu.item.driver[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.driver_version') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuProtos += New-DepItemProto -Name 'GPU [{#GPU_NAME}]: версия VBIOS' -Key 'hwmetrics.gpu.item.vbios[{#GPU_ID}]' -Path ('$.gpus.gpu_map.{#GPU_ID}.vbios_version') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'gpu' -LldName 'gpu' -LldValue '{#GPU_ID}'
$gpuRule = New-DiscoveryRule -Name 'Обнаружение GPU' -Key 'hwmetrics.discovery.gpus' -Path '$.gpus.gpus' -Component 'gpu' `
    -Description 'Обнаруживает GPU и их сенсоры.' -Macros @(
        (New-LldMacro '{#GPU_ID}' '$.id'),
        (New-LldMacro '{#GPU_NAME}' '$.name'),
        (New-LldMacro '{#GPU_VENDOR}' '$.vendor'),
        (New-LldMacro '{#GPU_PARTNER}' '$.board_partner'),
        (New-LldMacro '{#GPU_PN}' '$.pn')
    ) -Prototypes $gpuProtos

# ---------------------------------------------------------------- LLD: RAM modules
$ramProtos = @()
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: объём' -Key 'hwmetrics.ram.size[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.size_gb') -Units 'GB' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: температура' -Key 'hwmetrics.ram.temperature[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.temperature_c') -Units $degC -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}' -Triggers @(
    (New-TriggerProto -Name 'RAM [{#RAM_SLOT}]: высокая температура' -Expression ('min(/{0}/hwmetrics.ram.temperature[{{#RAM_ID}}],5m)>{{$HW.RAM.TEMP.MAX}}' -f $T) -Priority 'WARNING' -Component 'memory' -Opdata 'Текущее: {ITEM.LASTVALUE1}' -Description 'Температура DIMM превышает {$HW.RAM.TEMP.MAX} °C в течение 5 минут.')
)
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: частота' -Key 'hwmetrics.ram.speed[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.configured_speed_mts') -ValueType 'UNSIGNED' -Units 'MHz' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: тип' -Key 'hwmetrics.ram.type[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.type') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: производитель' -Key 'hwmetrics.ram.manufacturer[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.manufacturer') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: артикул' -Key 'hwmetrics.ram.part_number[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.part_number') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramProtos += New-DepItemProto -Name 'RAM [{#RAM_SLOT}]: серийный номер' -Key 'hwmetrics.ram.serial[{#RAM_ID}]' -Path ('$.memory.modules_map.{#RAM_ID}.serial_number') -ValueType 'CHAR' -History '1d' -Trends '0' -Component 'memory' -LldName 'slot' -LldValue '{#RAM_ID}'
$ramRule = New-DiscoveryRule -Name 'Обнаружение модулей RAM' -Key 'hwmetrics.discovery.ram' -Path '$.memory.modules' -Component 'memory' `
    -Description 'Обнаруживает установленные модули RAM и данные SPD.' -Macros @(
        (New-LldMacro '{#RAM_ID}' '$.id'),
        (New-LldMacro '{#RAM_SLOT}' '$.slot'),
        (New-LldMacro '{#RAM_PART}' '$.part_number'),
        (New-LldMacro '{#RAM_SERIAL}' '$.serial_number'),
        (New-LldMacro '{#RAM_MANUFACTURER}' '$.manufacturer')
    ) -Prototypes $ramProtos

# ---------------------------------------------------------------- LLD: fans
$fanProtos = @()
$fanProtos += New-DepItemProto -Name 'Вентилятор [{#FAN_NAME}]: обороты' -Key 'hwmetrics.fan.rpm[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}'
$fanProtos += New-DepItemProto -Name 'Вентилятор [{#FAN_NAME}]: управление' -Key 'hwmetrics.fan.control[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.control_pct') -ValueType 'UNSIGNED' -Units '%' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}'
$fanRule = New-DiscoveryRule -Name 'Обнаружение вентиляторов' -Key 'hwmetrics.discovery.fans' -Path '$.cooling.fans' -Component 'cooling' `
    -Description 'Обнаруживает вентиляторы с достоверными оборотами (CPU, помпа, корпус).' -Macros @(
        (New-LldMacro '{#FAN_ID}' '$.id'),
        (New-LldMacro '{#FAN_NAME}' '$.name'),
        (New-LldMacro '{#FAN_TYPE}' '$.type')
    ) -Prototypes $fanProtos

$cpuFanProtos = @()
$cpuFanProtos += New-DepItemProto -Name 'Вентилятор CPU [{#FAN_NAME}]: обороты' -Key 'hwmetrics.fan.cpu.rpm[{#FAN_ID}]' -Path ('$.cooling.fan_map.{#FAN_ID}.rpm') -ValueType 'UNSIGNED' -Units 'rpm' -Component 'cooling' -LldName 'fan' -LldValue '{#FAN_ID}' -Triggers @(
    (New-TriggerProto -Name 'Вентилятор CPU [{#FAN_NAME}]: вентилятор не вращается' -Expression ('min(/{0}/hwmetrics.fan.cpu.rpm[{{#FAN_ID}}],5m)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Текущее: {ITEM.LASTVALUE1} об/мин' -Description 'Обороты вентилятора CPU ниже {$HW.FAN.MIN.RPM} об/мин в течение 5 минут.')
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
    (New-TriggerProto -Name 'Помпа [{#FAN_NAME}]: помпа не работает' -Expression ('last(/{0}/hwmetrics.cooling.liquid_present)=1 and min(/{0}/hwmetrics.fan.pump.rpm[{{#FAN_ID}}],3m)<{{$HW.FAN.MIN.RPM}}' -f $T) -Priority 'HIGH' -Component 'cooling' -Opdata 'Помпа: {ITEM.LASTVALUE1} об/мин' -Description 'Обнаружена СЖО, но обороты помпы ниже {$HW.FAN.MIN.RPM} об/мин в течение 3 минут.')
)
$pumpRule = New-DiscoveryRule -Name 'Обнаружение помпы' -Key 'hwmetrics.discovery.pump' -Path '$.cooling.fans' -Component 'cooling' `
    -Description 'Обнаруживает помпы жидкостного охлаждения.' -Macros @(
        (New-LldMacro '{#FAN_ID}' '$.id'),
        (New-LldMacro '{#FAN_NAME}' '$.name'),
        (New-LldMacro '{#FAN_TYPE}' '$.type')
    ) -Prototypes $pumpProtos `
    -Filter ([ordered]@{ evaltype = 'AND'; conditions = @([ordered]@{ macro = '{#FAN_TYPE}'; value = 'pump'; operator = 'MATCHES_REGEX' }) })

# ---------------------------------------------------------------- template macros
$macros = @(
    @{ macro = '{$HW.COLLECT.INTERVAL}'; value = '1m'; description = 'Интервал обновления master-item (согласуйте с расписанием задачи и CollectorMaxAgeSec).' },
    @{ macro = '{$HW.NODATA.PERIOD}'; value = '5m'; description = 'Период отсутствия данных для аварийного триггера (для интервала 5m рекомендуется 15m).' },
    @{ macro = '{$HW.CPU.TEMP.MAX}'; value = '95'; description = 'Порог температуры CPU, °C.' },
    @{ macro = '{$HW.CPU.LOAD.MAX}'; value = '90'; description = 'Порог средней загрузки CPU, %.' },
    @{ macro = '{$HW.RAM.USED.MAX}'; value = '90'; description = 'Порог среднего использования RAM, %.' },
    @{ macro = '{$HW.RAM.TEMP.MAX}'; value = '65'; description = 'Порог температуры модулей DIMM, °C.' },
    @{ macro = '{$HW.GPU.TEMP.MAX}'; value = '85'; description = 'Порог температуры ядра GPU, °C.' },
    @{ macro = '{$HW.GPU.HOTSPOT.MAX}'; value = '95'; description = 'Порог температуры горячей точки GPU, °C.' },
    @{ macro = '{$HW.GPU.VRAM.MAX}'; value = '95'; description = 'Порог использования VRAM, %.' },
    @{ macro = '{$HW.VRM.TEMP.MAX}'; value = '95'; description = 'Порог температуры VRM MOS, °C.' },
    @{ macro = '{$HW.CHIPSET.TEMP.MAX}'; value = '80'; description = 'Порог температуры чипсета (PCH), °C.' },
    @{ macro = '{$HW.DISK.TEMP.WARN}'; value = '55'; description = 'Порог предупреждения о температуре диска, °C.' },
    @{ macro = '{$HW.DISK.TEMP.CRIT}'; value = '65'; description = 'Критический порог температуры диска, °C.' },
    @{ macro = '{$HW.DISK.HEALTH.WARN}'; value = '70'; description = 'Порог предупреждения о ресурсе диска, %.' },
    @{ macro = '{$HW.DISK.HEALTH.CRIT}'; value = '40'; description = 'Критический порог ресурса диска, %.' },
    @{ macro = '{$HW.DISK.USED.MAX}'; value = '90'; description = 'Порог заполнения тома диска, %.' },
    @{ macro = '{$HW.NVME.WEAR.MAX}'; value = '90'; description = 'Порог износа NVMe (процент износа), %.' },
    @{ macro = '{$HW.NVME.SPARE.MIN}'; value = '10'; description = 'Минимальный доступный резерв NVMe, %.' },
    @{ macro = '{$HW.CMOS.MIN}'; value = '2.8'; description = 'Минимальное напряжение батарейки CMOS, В.' },
    @{ macro = '{$HW.FAN.MIN.RPM}'; value = '200'; description = 'Минимальные ожидаемые обороты вентилятора/помпы, об/мин.' },
    @{ macro = '{$HW.DATA.AGE.MAX}'; value = '180'; description = 'Максимальный допустимый возраст снимка, секунд (должен превышать интервал сбора; для 5m рекомендуется 960).' },
    @{ macro = '{$HW.SMART.FAIL.MAX}'; value = '0'; description = 'Допустимое число дисков с ошибкой SMART.' }
)

$template = [ordered]@{
    uuid        = Get-Uuid ('template:' + $T)
    template    = $T
    name        = $T
    description = @"
Инвентаризация, сенсоры и метрики SMART, собираемые HwCollector 1.0.1
(автор: Andrey Shikov; PowerShell 5.1 + LibreHardwareMonitor + нативный Windows SMART)
передаются единым JSON-документом через UserParameter hwmetrics.get.

Требования к наблюдаемому хосту:
  * HwCollector 1.0.1 установлен через HwCollector-Setup-1.0.1.exe
  * Zabbix Agent 2 с UserParameter hwmetrics.get
  * TCP 10050 доступен с Zabbix Server

Шаблон создаёт зависимые элементы через JSONPath, LLD для
дисков (общие, SATA SMART, NVMe SMART), GPU, модулей RAM и вентиляторов, а также
основные пороговые триггеры. Пороги задаются макросами {$HW.*}, интервал обновления — {$HW.COLLECT.INTERVAL}.
"@
    groups      = @([ordered]@{ name = 'Templates/Hardware' })
    macros      = $macros
    items       = @($items)
    discovery_rules = @($diskRule, $sataRule, $nvmeRule, $gpuRule, $ramRule, $fanRule, $cpuFanRule, $pumpRule)
}

$export = [ordered]@{
    zabbix_export = [ordered]@{
        version         = '8.0'
        template_groups = @([ordered]@{ uuid = Get-Uuid 'group:Templates/Hardware'; name = 'Templates/Hardware' })
        templates       = @($template)
    }
}

$json = $export | ConvertTo-Json -Depth 100
[IO.File]::WriteAllText($jsonOut, $json, (New-Object Text.UTF8Encoding($false)))
Write-Host ("Template source written: {0} ({1} bytes)" -f $jsonOut, (Get-Item $jsonOut).Length)
Write-Host ("Items: {0}, triggers: {1}, discovery rules: {2}" -f $items.Count, $triggers.Count, 8)

if (-not $SkipImport) {
    $api = $Server
    $loginBody = @{ jsonrpc = '2.0'; method = 'user.login'; params = @{ username = $User; password = $Password }; id = 1 } | ConvertTo-Json -Depth 5 -Compress
    $token = (Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($loginBody)) -TimeoutSec 30).result
    $headers = @{ Authorization = "Bearer $token" }

    $findBody = @{ jsonrpc = '2.0'; method = 'template.get'; params = @{ output = @('templateid', 'host'); search = @{ name = $T } }; id = 1 } | ConvertTo-Json -Depth 10 -Compress
    $existing = (Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($findBody)) -TimeoutSec 30).result
    foreach ($item in @($existing)) {
        if ($item.host -eq $T) {
            $delBody = @{ jsonrpc = '2.0'; method = 'template.delete'; params = @($item.templateid); id = 1 } | ConvertTo-Json -Depth 5 -Compress
            Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($delBody)) -TimeoutSec 30 | Out-Null
            Write-Host ("Existing template deleted: {0}" -f $item.templateid)
        }
    }

    $importParams = @{
        jsonrpc = '2.0'
        method  = 'configuration.import'
        params  = @{
            format = 'json'
            source = $json
            rules  = @{
                template_groups = @{ createMissing = $true; updateExisting = $true }
                templates      = @{ createMissing = $true; updateExisting = $true }
                items          = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
                triggers       = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
                discoveryRules = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
                graphs         = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
                valueMaps      = @{ createMissing = $true; updateExisting = $true }
                templateLinkage = @{ createMissing = $true }
            }
        }
        id = 1
    } | ConvertTo-Json -Depth 30 -Compress
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $result = Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($importParams)) -TimeoutSec 120
    $sw.Stop()
    if ($result.error) {
        Write-Host ("Import failed in {0} ms" -f $sw.ElapsedMilliseconds)
        $result.error | ConvertTo-Json -Depth 10
        exit 1
    }
    Write-Host ("Import OK in {0} ms" -f $sw.ElapsedMilliseconds)

    $getBody = @{ jsonrpc = '2.0'; method = 'template.get'; params = @{ output = @('templateid', 'host'); filter = @{ host = $T } }; id = 1 } | ConvertTo-Json -Depth 10 -Compress
    $created = (Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($getBody)) -TimeoutSec 30).result
    if (-not $created) { throw 'Template was imported but cannot be found by name.' }
    $templateId = @($created)[0].templateid
    Write-Host ("Template id: {0}" -f $templateId)

    $exportBody = @{ jsonrpc = '2.0'; method = 'configuration.export'; params = @{ format = 'yaml'; options = @{ templates = @($templateId) } }; id = 1 } | ConvertTo-Json -Depth 10 -Compress
    $yaml = (Invoke-RestMethod -Uri $api -Method Post -ContentType 'application/json' -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($exportBody)) -TimeoutSec 120).result
    [IO.File]::WriteAllText($yamlOut, $yaml, (New-Object Text.UTF8Encoding($false)))
    Write-Host ("Canonical YAML exported: {0} ({1} bytes)" -f $yamlOut, (Get-Item $yamlOut).Length)
}
