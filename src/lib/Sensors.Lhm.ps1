#requires -Version 5.1
<#
    LibreHardwareMonitor integration.
    The library is loaded in-process (no GUI/service required).
    It must be deployed to an ASCII-only path (C:\ProgramData\HWCollector\lib)
    because Windows PowerShell Add-Type cannot load assemblies from paths that
    contain non-ASCII characters.
#>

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
                $hardwareList.Add([pscustomobject]@{
                    type  = [string]$hardware.HardwareType
                    name  = [string]$hardware.Name
                    index = $hardwareIndex
                    parent = $null
                })
                if ($hardware.Sensors) {
                    foreach ($sensor in @($hardware.Sensors)) {
                        if ($null -eq $sensor.Value) { continue }
                        $sensors.Add([pscustomobject]@{
                            hardware_type  = [string]$hardware.HardwareType
                            hardware_name  = [string]$hardware.Name
                            hardware_index = $hardwareIndex
                            sensor_type    = [string]$sensor.SensorType
                            name           = [string]$sensor.Name
                            value          = [double]$sensor.Value
                            identifier     = [string]$sensor.Identifier
                        })
                    }
                }
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                    $hardwareList.Add([pscustomobject]@{
                        type  = [string]$subHardware.HardwareType
                        name  = [string]$subHardware.Name
                        index = $hardwareIndex
                        parent = [string]$hardware.Name
                    })
                    if ($subHardware.Sensors) {
                        foreach ($sensor in @($subHardware.Sensors)) {
                            if ($null -eq $sensor.Value) { continue }
                            $sensors.Add([pscustomobject]@{
                                hardware_type  = [string]$subHardware.HardwareType
                                hardware_name  = [string]$subHardware.Name
                                hardware_index = $hardwareIndex
                                sensor_type    = [string]$sensor.SensorType
                                name           = [string]$sensor.Name
                                value          = [double]$sensor.Value
                                identifier     = [string]$sensor.Identifier
                            })
                        }
                    }
                }
            }

            # Second pass improves the first value of rate/power sensors.
            Start-Sleep -Milliseconds 400
            foreach ($hardware in @($computer.Hardware)) {
                try { $hardware.Update() } catch { }
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                }
            }
            foreach ($sensor in $sensors) {
                $hardware = $computer.Hardware | Where-Object { [string]$_.Name -eq $sensor.hardware_name -and [string]$_.HardwareType -eq $sensor.hardware_type } | Select-Object -First 1
                $sourceSensor = $null
                if ($hardware) {
                    $sourceSensor = @($hardware.Sensors) | Where-Object { [string]$_.Identifier -eq $sensor.identifier } | Select-Object -First 1
                    if ($null -eq $sourceSensor) {
                        foreach ($sub in @($hardware.SubHardware)) {
                            $sourceSensor = @($sub.Sensors) | Where-Object { [string]$_.Identifier -eq $sensor.identifier } | Select-Object -First 1
                            if ($sourceSensor) { break }
                        }
                    }
                }
                if ($sourceSensor -and $null -ne $sourceSensor.Value) {
                    $sensor.value = [double]$sourceSensor.Value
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

function Get-HwLhmSensors {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Snapshot, [string]$HardwareType, [string]$SensorType)
    if ($null -eq $Snapshot -or -not $Snapshot.available) { return @() }
    $list = @()
    foreach ($sensor in @($Snapshot.sensors)) {
        if ($HardwareType -and $sensor.hardware_type -ne $HardwareType) { continue }
        if ($SensorType -and $sensor.sensor_type -ne $SensorType) { continue }
        $list += $sensor
    }
    return $list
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
