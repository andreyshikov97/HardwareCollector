#requires -Version 5.1
<#
    LibreHardwareMonitor integration.
    The library is loaded in-process (no GUI/service required).
    It must be deployed to an ASCII-only path (C:\ProgramData\HWCollector\lib)
    because Windows PowerShell Add-Type cannot load assemblies from paths that
    contain non-ASCII characters.
#>

function Get-HwLhmHardwareRecord {
    [CmdletBinding()]
    param($Hardware, [int]$Index, $Parent = $null)
    $hardwareRecord = [pscustomobject]@{
        type  = [string]$Hardware.HardwareType
        name  = [string]$Hardware.Name
        index = $Index
        parent = $Parent
    }
    $sensorRecords = New-Object System.Collections.Generic.List[object]
    if ($Hardware.Sensors) {
        foreach ($sensor in @($Hardware.Sensors)) {
            if ($null -eq $sensor.Value) { continue }
            $sensorRecords.Add([pscustomobject]@{
                hardware_type  = [string]$Hardware.HardwareType
                hardware_name  = [string]$Hardware.Name
                hardware_index = $Index
                sensor_type    = [string]$sensor.SensorType
                name           = [string]$sensor.Name
                value          = [double]$sensor.Value
                identifier     = [string]$sensor.Identifier
            })
        }
    }
    return [pscustomobject]@{ hardware = $hardwareRecord; sensors = $sensorRecords }
}

function Get-HwLhmSensorKey {
    param([string]$HardwareType, [string]$HardwareName, [string]$Identifier)
    return ('{0}|{1}|{2}' -f $HardwareType, $HardwareName, $Identifier)
}

function Update-HwLhmSensorValues {
    [CmdletBinding()]
    param($Hardware, [hashtable]$SensorMap)
    if (-not $Hardware.Sensors) { return }
    foreach ($sensor in @($Hardware.Sensors)) {
        if ($null -eq $sensor.Value) { continue }
        $key = Get-HwLhmSensorKey -HardwareType ([string]$Hardware.HardwareType) -HardwareName ([string]$Hardware.Name) -Identifier ([string]$sensor.Identifier)
        if (-not $SensorMap.ContainsKey($key)) { continue }
        foreach ($record in $SensorMap[$key]) {
            $record.value = [double]$sensor.Value
        }
    }
}

function Get-HwLhmSnapshot {
    [CmdletBinding()]
    param(
        [string]$LibraryPath,
        [switch]$Enabled
    )

    $result = [ordered]@{
        available      = $false
        version        = $null
        error          = $null
        hardware_count = 0
        sensor_count   = 0
        hardware       = @()
        sensors        = @()
    }

    if (-not $Enabled) { $result.error = 'Disabled by configuration.'; return [pscustomobject]$result }
    if ([string]::IsNullOrWhiteSpace($LibraryPath) -or -not (Test-Path -LiteralPath $LibraryPath)) {
        $result.error = "LibreHardwareMonitorLib.dll not found: $LibraryPath"
        return [pscustomobject]$result
    }

    try {
        if (-not ('LibreHardwareMonitor.Hardware.Computer' -as [type])) {
            Add-Type -Path $LibraryPath -ErrorAction Stop
        }
        $result.version = (Get-Item -LiteralPath $LibraryPath).VersionInfo.FileVersion
        $computer = New-Object LibreHardwareMonitor.Hardware.Computer
        $computer.IsCpuEnabled = $true
        $computer.IsGpuEnabled = $true
        $computer.IsMotherboardEnabled = $true
        $computer.IsControllerEnabled = $true
        $computer.IsMemoryEnabled = $true
        $computer.IsStorageEnabled = $true
        $computer.Open()
        try {
            Start-Sleep -Milliseconds 600
            $hardwareIndex = 0
            $sensors = New-Object System.Collections.Generic.List[object]
            $hardwareList = New-Object System.Collections.Generic.List[object]

            foreach ($hardware in @($computer.Hardware)) {
                $hardwareIndex++
                try { $hardware.Update() } catch { }
                $hardwareRecord = Get-HwLhmHardwareRecord -Hardware $hardware -Index $hardwareIndex
                $hardwareList.Add($hardwareRecord.hardware)
                foreach ($sensor in $hardwareRecord.sensors) { $sensors.Add($sensor) }
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                    $subRecord = Get-HwLhmHardwareRecord -Hardware $subHardware -Index $hardwareIndex -Parent ([string]$hardware.Name)
                    $hardwareList.Add($subRecord.hardware)
                    foreach ($sensor in $subRecord.sensors) { $sensors.Add($sensor) }
                }
            }

            # Second pass improves the first value of rate/power sensors.
            Start-Sleep -Milliseconds 400
            $sensorMap = @{}
            foreach ($sensor in $sensors) {
                $key = Get-HwLhmSensorKey -HardwareType $sensor.hardware_type -HardwareName $sensor.hardware_name -Identifier $sensor.identifier
                if (-not $sensorMap.ContainsKey($key)) { $sensorMap[$key] = New-Object System.Collections.ArrayList }
                [void]$sensorMap[$key].Add($sensor)
            }
            foreach ($hardware in @($computer.Hardware)) {
                try { $hardware.Update() } catch { }
                Update-HwLhmSensorValues -Hardware $hardware -SensorMap $sensorMap
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                    Update-HwLhmSensorValues -Hardware $subHardware -SensorMap $sensorMap
                }
            }

            $result.available = $true
            $result.hardware_count = $hardwareList.Count
            $result.sensor_count = $sensors.Count
            $result.hardware = $hardwareList.ToArray()
            $result.sensors = $sensors.ToArray()
        } finally {
            try { $computer.Close() } catch { }
        }
    } catch {
        $result.error = $_.Exception.Message
    }
    return [pscustomobject]$result
}

function Get-HwLhmSensorValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Snapshot,
        [string[]]$HardwareType,
        [Parameter(Mandatory = $true)][string]$SensorType,
        [string]$NamePattern,
        [string[]]$ExcludePattern,
        [switch]$Maximum
    )
    if ($null -eq $Snapshot -or -not $Snapshot.available) { return $null }
    $values = New-Object System.Collections.Generic.List[double]
    foreach ($sensor in @($Snapshot.sensors)) {
        if ($sensor.sensor_type -ne $SensorType) { continue }
        if ($HardwareType -and $HardwareType.Count -gt 0 -and ($HardwareType -notcontains $sensor.hardware_type)) { continue }
        if ($NamePattern -and $sensor.name -notmatch $NamePattern) { continue }
        if ($ExcludePattern) {
            $excluded = $false
            foreach ($pattern in $ExcludePattern) {
                if ($sensor.name -match $pattern) { $excluded = $true; break }
            }
            if ($excluded) { continue }
        }
        $values.Add([double]$sensor.value)
    }
    if ($values.Count -eq 0) { return $null }
    if ($Maximum) { return ($values | Measure-Object -Maximum).Maximum }
    return $values[0]
}

function Test-HwPlausibleTemperature {
    [CmdletBinding()]
    param($Value)
    $number = ConvertTo-HwDouble $Value
    if ($null -eq $number) { return $false }
    return ($number -ge -10 -and $number -le 150)
}

function Test-HwPlausibleVoltage {
    [CmdletBinding()]
    param($Value, [double]$Minimum = 0.1, [double]$Maximum = 24.0)
    $number = ConvertTo-HwDouble $Value
    if ($null -eq $number) { return $false }
    return ($number -ge $Minimum -and $number -le $Maximum)
}
