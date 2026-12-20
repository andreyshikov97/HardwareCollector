#requires -Version 5.1
<#
    HwCollector 1.0.3 - universal Windows hardware metrics collector for Zabbix.

    The Windows service ('HwCollector', hwcollector-service.exe) runs two
    independent collection schedules and writes two JSON documents:

      * State     - variable metrics and component models every 15 minutes
                    (out\hw_state.json);
      * Inventory - S/N, P/N, part numbers and configuration hashes twice a
                    day (out\hw_inventory.json).

    Zabbix Agent 2 reads the files through UserParameters:
      hwmetrics.state.get     -> hwcollector.exe -Mode GetState
      hwinventory.get         -> hwcollector.exe -Mode GetInventory

    Modes:
      State         - collect and atomically write the state JSON document.
      Inventory     - collect and atomically write the inventory JSON document.
      GetState      - print the cached state JSON document (never collects).
      GetInventory  - print the cached inventory JSON document (never collects).
      Stdout        - collect the legacy full document and print it.
      File          - collect the legacy full document into OutputPath.
      Send          - collect and send the full document via zabbix_sender.
      GetCached     - legacy mode: print the cached full document.
#>
[CmdletBinding()]
param(
    [ValidateSet('State', 'Inventory', 'GetState', 'GetInventory', 'Stdout', 'File', 'Send', 'GetCached')]
    [string]$Mode = 'Stdout',
    [string]$ConfigPath,
    [string]$OutputPath,
    [switch]$Pretty,
    [int]$MaxAgeSec = 0,
    [switch]$CollectOnMiss,
    [switch]$NoLog
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$scriptPath = $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($scriptPath)) { $scriptPath = $PSCommandPath }
if ([string]::IsNullOrWhiteSpace($scriptPath)) {
    try { $scriptPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $scriptPath = $null }
}
if ([string]::IsNullOrWhiteSpace($scriptPath)) { $scriptPath = Join-Path (Get-Location).Path 'hwcollector.exe' }
$scriptRoot = Split-Path -Parent $scriptPath
$projectRoot = $scriptRoot
if ((Split-Path -Leaf $scriptRoot) -eq 'src' -and (Test-Path -LiteralPath (Join-Path $scriptRoot 'lib\Common.ps1'))) {
    $projectRoot = Split-Path -Parent $scriptRoot
}
. (Join-Path $scriptRoot 'lib\Common.ps1')
. (Join-Path $scriptRoot 'lib\Smbios.ps1')
. (Join-Path $scriptRoot 'lib\Sensors.Lhm.ps1')
. (Join-Path $scriptRoot 'lib\Smart.ps1')
. (Join-Path $scriptRoot 'lib\Providers.ps1')
. (Join-Path $scriptRoot 'lib\Profiles.ps1')

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $candidate = Join-Path $projectRoot 'config\hwcollector.json'
    if (Test-Path -LiteralPath $candidate) { $ConfigPath = $candidate }
}
$config = Get-HwConfiguration -Path $ConfigPath -ScriptRoot $projectRoot
if (-not [string]::IsNullOrWhiteSpace($OutputPath)) { $config.OutputPath = $OutputPath }
if ($MaxAgeSec -gt 0) { $config.CollectorMaxAgeSec = $MaxAgeSec }

function Write-HwCollectorLog {
    param([string]$Message, [string]$Level = 'INFO')
    if ($NoLog) { return }
    Write-HwLog -Message $Message -Level $Level -LogPath $config.LogPath -MinLevel $config.LogLevel
}

function Get-HwHostName {
    try { return [string][System.Net.Dns]::GetHostName() } catch { return $env:COMPUTERNAME }
}

function Get-HwHostFqdn {
    try {
        $entry = [System.Net.Dns]::GetHostEntry($env:COMPUTERNAME)
        if ($entry -and $entry.HostName) { return [string]$entry.HostName }
    } catch { }
    return $env:COMPUTERNAME
}

function Get-HwUptimeSeconds {
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $boot = [datetime]$os.LastBootUpTime
        return [int][Math]::Max(0, ([datetime]::Now - $boot).TotalSeconds)
    } catch {
        return $null
    }
}

function Add-HwIssue {
    param(
        [System.Collections.Generic.List[object]]$Issues,
        [string]$Code,
        [ValidateSet('info', 'warning', 'critical')][string]$Severity,
        [string]$Message
    )
    $Issues.Add([pscustomobject]@{
        code     = $Code
        severity = $Severity
        message  = $Message
    })
}

function Invoke-HwCollection {
    [CmdletBinding()]
    param($Config)

    $started = [DateTime]::UtcNow
    $errors = New-Object System.Collections.Generic.List[object]
    $issues = New-Object System.Collections.Generic.List[object]

    $document = [ordered]@{
        schema            = 1
        collector         = [ordered]@{
            name        = 'HwCollector'
            version     = $script:HwCollectorVersion
            mode        = $Mode
            host        = (Get-HwHostName)
            fqdn        = (Get-HwHostFqdn)
            duration_ms = $null
            errors      = @()
        }
        collected_at      = (Get-HwIsoTimestamp)
        collected_at_unix = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        uptime_seconds    = (Get-HwUptimeSeconds)
        system            = $null
        cpu               = $null
        motherboard       = $null
        platform          = $null
        memory            = $null
        gpus              = $null
        storage           = $null
        cooling           = $null
        temperatures      = $null
        voltages          = $null
        summary           = $null
        issues            = @()
    }

    # 1. Firmware inventory (SMBIOS). Failure here must not stop the rest.
    $smbios = $null
    try {
        $smbios = Get-HwSmbiosData
        if (-not $smbios -or -not $smbios.available) {
            $errors.Add([pscustomobject]@{ stage = 'smbios'; message = 'SMBIOS data is not available.' })
        }
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'smbios'; message = $_.Exception.Message })
        Write-HwCollectorLog "SMBIOS stage failed: $($_.Exception.Message)" 'WARN'
    }

    # 2. LibreHardwareMonitor sensors (single snapshot for all consumers).
    $sensors = $null
    if ($Config.EnableLhm) {
        try {
            $libraryPath = $Config.LhmLibraryPath
            if ($libraryPath -and -not [IO.Path]::IsPathRooted($libraryPath)) {
                $libraryPath = Resolve-HwPath -Path $libraryPath -BaseDirectory $projectRoot
            }
            $sensors = Get-HwLhmSnapshot -LibraryPath $libraryPath -Enabled
            if (-not $sensors.available) {
                $errors.Add([pscustomobject]@{ stage = 'lhm'; message = [string]$sensors.error })
                Write-HwCollectorLog "LHM stage failed: $($sensors.error)" 'WARN'
            }
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'lhm'; message = $_.Exception.Message })
            Write-HwCollectorLog "LHM stage failed: $($_.Exception.Message)" 'WARN'
        }
    }

    # 3. Native SMART sources.
    $ataSmart = @()
    if ($Config.EnableNativeSmart) {
        try {
            $ataSmart = @(Get-HwAtaSmartData)
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'smart-ata'; message = $_.Exception.Message })
        }
    }
    $smartCtl = $null
    $runSmartCtl = [bool]$Config.EnableSmartCtl
    if ($runSmartCtl -and $Config.SmartCtlOnlyIfNeeded) {
        # smartctl is an optional helper: run it only when the native providers
        # (ATA WMI SMART and LHM storage/NVMe) do not cover every physical disk.
        try {
            $driveCount = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop).Count
            $ataCount = @($ataSmart | Where-Object { $_ }).Count
            $lhmCount = 0
            if ($sensors -and $sensors.available) {
                $lhmNames = @($sensors.sensors | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name } | Select-Object -ExpandProperty hardware_name -Unique)
                $lhmCount = @($lhmNames).Count
            }
            if ($driveCount -gt 0 -and ($ataCount + $lhmCount) -ge $driveCount) {
                $runSmartCtl = $false
                Write-HwCollectorLog "smartctl skipped: native SMART coverage ($ataCount ATA + $lhmCount LHM) covers $driveCount disk(s)." 'DEBUG'
            }
        } catch {
            $runSmartCtl = $true
        }
    }
    if ($runSmartCtl) {
        try {
            $smartCtl = Get-HwSmartCtlData -SmartCtlPath $Config.SmartCtlPath -TimeoutSec $Config.SmartCtlTimeoutSec
            if ($smartCtl -and -not $smartCtl.available -and $smartCtl.error -notmatch 'not found') {
                $errors.Add([pscustomobject]@{ stage = 'smartctl'; message = [string]$smartCtl.error })
            }
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'smartctl'; message = $_.Exception.Message })
        }
    }

    # 4. Inventory and load providers.
    try {
        $document.system = Get-HwSystemInfo -Smbios $smbios
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'system'; message = $_.Exception.Message })
        $document.system = [pscustomobject]@{ hostname = $env:COMPUTERNAME; error = $_.Exception.Message }
    }

    $cpu = $null
    try {
        $acpi = $null
        try { $acpi = Get-HwAcpiThermalTemperature } catch { }
        $cpu = Get-HwCpuInfo -Smbios $smbios -Sensors $sensors -AcpiTemperature $acpi
        $document.cpu = $cpu
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'cpu'; message = $_.Exception.Message })
        $document.cpu = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.motherboard = Get-HwMotherboardInfo -Smbios $smbios
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'motherboard'; message = $_.Exception.Message })
        $document.motherboard = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.platform = Get-HwPlatformProfile -Smbios $smbios -Motherboard $document.motherboard -System $document.system
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'platform'; message = $_.Exception.Message })
    }

    $memory = $null
    try {
        $memory = Get-HwMemoryInfo -Smbios $smbios -Sensors $sensors
        $document.memory = $memory
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'memory'; message = $_.Exception.Message })
        $document.memory = [pscustomobject]@{ error = $_.Exception.Message }
    }

    $gpus = $null
    try {
        $smiPath = $null
        if ($Config.EnableNvidiaSmi -and $Config.NvidiaSmiPath) {
            $smiPath = Resolve-HwPath -Path $Config.NvidiaSmiPath -BaseDirectory $projectRoot
            if (-not (Test-Path -LiteralPath $smiPath)) { $smiPath = $null }
        }
        $gpus = Get-HwGpuInfo -Sensors $sensors -NvidiaSmiPath $smiPath
        $document.gpus = $gpus
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'gpu'; message = $_.Exception.Message })
        $document.gpus = [pscustomobject]@{ count = 0; gpus = @(); gpu_map = @{}; error = $_.Exception.Message }
    }

    $volumes = $null
    if ($Config.CollectVolumes) {
        try { $volumes = Get-HwVolumes } catch {
            $errors.Add([pscustomobject]@{ stage = 'volumes'; message = $_.Exception.Message })
        }
    }
    $performance = $null
    try { $performance = Get-HwDiskPerformance } catch {
        $errors.Add([pscustomobject]@{ stage = 'disk-performance'; message = $_.Exception.Message })
    }

    $storage = $null
    try {
        $storage = Get-HwStorageInfo -Sensors $sensors -Volumes $volumes -Performance $performance -AtaSmart $ataSmart -SmartCtl $smartCtl -Config $Config
        $document.storage = $storage
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'storage'; message = $_.Exception.Message })
        $document.storage = [pscustomobject]@{ disks = @(); storage_map = @{}; smart_summary = @{}; error = $_.Exception.Message }
    }

    try {
        $document.cooling = Get-HwCoolingInfo -Sensors $sensors -MaxFanRpm ([int]$Config.MaxFanRpm) -Platform $document.platform
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'cooling'; message = $_.Exception.Message })
        $document.cooling = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.temperatures = Get-HwTemperatureInfo -Sensors $sensors -Cpu $cpu -Gpus $gpus -Storage $storage
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'temperatures'; message = $_.Exception.Message })
        $document.temperatures = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.voltages = Get-HwVoltageInfo -Sensors $sensors
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'voltages'; message = $_.Exception.Message })
        $document.voltages = [pscustomobject]@{ error = $_.Exception.Message }
    }

    # 5. Derived summary and issues.
    $cpuLoad = if ($cpu) { $cpu.load_pct } else { $null }
    $ramUsed = if ($memory) { $memory.used_pct } else { $null }
    $gpuLoad = $null
    $gpuTemp = $null
    if ($gpus -and @($gpus.gpus).Count -gt 0) {
        $loads = @($gpus.gpus | Where-Object { $null -ne $_.load_pct } | Select-Object -ExpandProperty load_pct)
        if ($loads.Count -gt 0) { $gpuLoad = ($loads | Measure-Object -Maximum).Maximum }
        $temps = @($gpus.gpus | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $gpuTemp = ($temps | Measure-Object -Maximum).Maximum }
    }
    $diskLoad = $null
    $diskHealthMin = $null
    $diskTempMax = $null
    $smartFailed = 0
    $diskStatusWorst = 'good'
    $diskStatusRank = 0
    if ($storage -and $storage.disks) {
        $loads = @($storage.disks | Where-Object { $null -ne $_.load_pct } | Select-Object -ExpandProperty load_pct)
        if ($loads.Count -gt 0) { $diskLoad = ($loads | Measure-Object -Maximum).Maximum }
        $healths = @($storage.disks | Where-Object { $null -ne $_.health.percent } | ForEach-Object { $_.health.percent })
        if ($healths.Count -gt 0) { $diskHealthMin = ($healths | Measure-Object -Minimum).Minimum }
        $temps = @($storage.disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $diskTempMax = ($temps | Measure-Object -Maximum).Maximum }
        $smartFailed = @($storage.disks | Where-Object { $_.smart.status -eq 'FAILED' }).Count
        foreach ($disk in @($storage.disks)) {
            $rank = switch ([string]$disk.health.status) { 'bad' { 3 } 'caution' { 2 } 'warning' { 1 } default { 0 } }
            if ($rank -gt $diskStatusRank) { $diskStatusRank = $rank; $diskStatusWorst = [string]$disk.health.status }
        }
    }
    $fansTotal = 0; $fansRunning = 0; $liquidPresent = $false; $fansImplausible = 0
    if ($document.cooling -and $document.cooling.PSObject.Properties['fans']) {
        $fansTotal = if ($document.cooling.fan_map) { [int]$document.cooling.fan_map.Count } else { 0 }
        $fansRunning = @($document.cooling.fans | Where-Object { $_.running }).Count
        $liquidPresent = [bool]$document.cooling.liquid_cooling_present
        if ($document.cooling.PSObject.Properties['fans_implausible']) { $fansImplausible = @($document.cooling.fans_implausible).Count }
    }

    if ($null -ne $cpuLoad -and $cpuLoad -ge 95) { Add-HwIssue -Issues $issues -Code 'cpu_load_high' -Severity 'warning' -Message "CPU load is $cpuLoad%." }
    if ($null -ne $ramUsed -and $ramUsed -ge 90) { Add-HwIssue -Issues $issues -Code 'ram_used_high' -Severity 'warning' -Message "RAM usage is $ramUsed%." }
    if ($null -ne $gpuTemp -and $gpuTemp -ge 85) { Add-HwIssue -Issues $issues -Code 'gpu_temp_high' -Severity 'warning' -Message "GPU temperature is $gpuTemp C." }
    if ($null -ne $diskTempMax -and $diskTempMax -ge 65) { Add-HwIssue -Issues $issues -Code 'disk_temp_critical' -Severity 'critical' -Message "Disk temperature is $diskTempMax C." }
    elseif ($null -ne $diskTempMax -and $diskTempMax -ge 55) { Add-HwIssue -Issues $issues -Code 'disk_temp_high' -Severity 'warning' -Message "Disk temperature is $diskTempMax C." }
    if ($diskStatusRank -ge 2) { Add-HwIssue -Issues $issues -Code 'disk_health_critical' -Severity 'critical' -Message "Minimum disk health is $diskHealthMin% ($diskStatusWorst)." }
    elseif ($diskStatusRank -eq 1) { Add-HwIssue -Issues $issues -Code 'disk_health_warning' -Severity 'warning' -Message "Minimum disk health is $diskHealthMin% ($diskStatusWorst)." }
    if ($smartFailed -gt 0) { Add-HwIssue -Issues $issues -Code 'smart_failed' -Severity 'critical' -Message "$smartFailed disk(s) report SMART failure." }
    $cmos = if ($document.voltages) { $document.voltages.cmos_battery_v } else { $null }
    if ($null -ne $cmos -and $cmos -lt 2.8) { Add-HwIssue -Issues $issues -Code 'cmos_battery_low' -Severity 'warning' -Message "CMOS battery voltage is $cmos V." }
    if ($document.cooling -and $document.cooling.PSObject.Properties['liquid_cooling_present'] -and $document.cooling.liquid_cooling_present -and $document.cooling.liquid_cooling_status -eq 'stopped') {
        Add-HwIssue -Issues $issues -Code 'pump_stopped' -Severity 'critical' -Message 'Liquid cooling pump is not running.'
    }
    if ($errors.Count -gt 0) {
        Add-HwIssue -Issues $issues -Code 'collection_errors' -Severity 'info' -Message "$($errors.Count) collection stage(s) reported errors."
    }

    $critical = @($issues | Where-Object { $_.severity -eq 'critical' }).Count
    $warning = @($issues | Where-Object { $_.severity -eq 'warning' }).Count
    $healthStatus = if ($critical -gt 0) { 'critical' } elseif ($warning -gt 0) { 'warning' } else { 'ok' }

    $document.summary = [ordered]@{
        health_status           = $healthStatus
        issues_total            = $issues.Count
        issues_critical         = $critical
        issues_warning          = $warning
        cpu_load_pct            = $cpuLoad
        cpu_temperature_c       = if ($document.temperatures) { $document.temperatures.cpu_package_c } else { $null }
        gpu_load_pct            = $gpuLoad
        gpu_temperature_c       = $gpuTemp
        ram_used_pct            = $ramUsed
        ram_total_gb            = if ($memory) { $memory.total_gb } else { $null }
        disk_load_pct           = $diskLoad
        disk_temperature_max_c  = $diskTempMax
        disk_health_min_pct     = $diskHealthMin
        disk_status_worst       = $diskStatusWorst
        smart_failed            = $smartFailed
        fans_total              = $fansTotal
        fans_running            = $fansRunning
        fans_implausible        = $fansImplausible
        liquid_cooling_present  = $liquidPresent
        cmos_battery_v          = $cmos
        uptime_seconds          = $document.uptime_seconds
    }

    $document.issues = $issues.ToArray()
    $document.collector.errors = $errors.ToArray()
    $duration = [int][Math]::Round(([DateTime]::UtcNow - $started).TotalMilliseconds)
    $document.collector.duration_ms = $duration
    return $document
}

function Get-HwCacheState {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ exists = $false; age_sec = $null; json = $null }
    }
    try {
        $file = Get-Item -LiteralPath $Path
        $age = [int][Math]::Max(0, ([DateTime]::Now - $file.LastWriteTime).TotalSeconds)
        return [pscustomobject]@{ exists = $true; age_sec = $age; json = $null }
    } catch {
        return [pscustomobject]@{ exists = $false; age_sec = $null; json = $null }
    }
}

function Read-HwCacheJson {
    param([string]$Path)
    try {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8)
    } catch {
        return $null
    }
}

function Send-HwZabbix {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Json,
        [Parameter(Mandatory = $true)][string]$SenderPath,
        [Parameter(Mandatory = $true)][string]$Server,
        [Parameter(Mandatory = $true)][string]$HostName,
        [string]$Key = 'hwmetrics.json',
        [int]$TimeoutSec = 30
    )
    if (-not (Test-Path -LiteralPath $SenderPath)) {
        throw "zabbix_sender not found: $SenderPath"
    }
    $escaped = $Json.Replace('\', '\\').Replace('"', '\"')
    $line = '"{0}" {1} "{2}"' -f $HostName, $Key, $escaped
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('hwcollector_sender_{0}.txt' -f $PID)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    try {
        [IO.File]::WriteAllText($temp, $line, $encoding)
        $run = Invoke-HwProcess -FilePath $SenderPath -ArgumentList @('-z', $Server, '-i', $temp, '-t', [string]$TimeoutSec) -TimeoutSec ([Math]::Max(30, $TimeoutSec + 10))
        if ($run.ExitCode -ne 0) {
            throw ("zabbix_sender exited with code {0}: {1} {2}" -f $run.ExitCode, $run.StdOut.Trim(), $run.StdErr.Trim()).Trim()
        }
        return $run.StdOut.Trim()
    } finally {
        try { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Get-HwFreshDocument {
    [CmdletBinding()]
    param($Config, [switch]$ForceCollect)
    if (-not $ForceCollect) {
        $cache = Get-HwCacheState -Path $Config.OutputPath
        if ($cache.exists -and $null -ne $cache.age_sec -and $cache.age_sec -le [int]$Config.CollectorMaxAgeSec) {
            $cached = Read-HwCacheJson -Path $Config.OutputPath
            if (-not [string]::IsNullOrWhiteSpace($cached)) {
                return [pscustomobject]@{ source = 'cache'; json = $cached.Trim(); age_sec = $cache.age_sec }
            }
        }
    }
    $document = Invoke-HwCollection -Config $Config
    $json = ConvertTo-HwJson -InputObject $document -Depth 12
    Write-HwJsonAtomic -Path $Config.OutputPath -Json $json
    return [pscustomobject]@{ source = 'collector'; json = $json; age_sec = 0 }
}

function Get-HwCachedJson {
    [CmdletBinding()]
    param([string]$Path, [string]$Kind)
    $cached = Read-HwCacheJson -Path $Path
    if (-not [string]::IsNullOrWhiteSpace($cached)) { return $cached.Trim() }
    $errorDocument = [ordered]@{
        schema            = 2
        collector         = [ordered]@{
            name        = 'HwCollector'
            version     = $script:HwCollectorVersion
            mode        = $Kind
            host        = (Get-HwHostName)
            fqdn        = (Get-HwHostFqdn)
            duration_ms = $null
            errors      = @([ordered]@{ stage = 'cache'; message = "No $Kind JSON document found at '$Path'." })
        }
        collected_at      = (Get-HwIsoTimestamp)
        collected_at_unix = 0
        error             = "No $Kind JSON document found at '$Path'."
    }
    return (ConvertTo-HwJson -InputObject $errorDocument -Depth 6)
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
$exitCode = 0
$collectModes = @('State', 'Inventory', 'Stdout', 'File', 'Send', 'GetCached')
$collectionMutex = $null
$collectionMutexHeld = $false
try {
    if ($collectModes -contains $Mode) {
        # Only one collection pass may run at a time (service, agent test or a
        # manual start). Wait for the previous pass instead of racing LHM/SMART.
        # A non-elevated console cannot create a Global mutex: fall back to Local.
        try {
            $collectionMutex = New-Object System.Threading.Mutex($false, 'Global\HwCollectorCollect')
        } catch {
            try { $collectionMutex = New-Object System.Threading.Mutex($false, 'Local\HwCollectorCollect') } catch { $collectionMutex = $null }
        }
        if ($collectionMutex) {
            try {
                $collectionMutexHeld = $collectionMutex.WaitOne([TimeSpan]::FromSeconds(240))
            } catch [System.Threading.AbandonedMutexException] {
                $collectionMutexHeld = $true
            }
            if (-not $collectionMutexHeld) {
                throw 'Another HwCollector collection is already running.'
            }
        }
    }

    switch ($Mode) {
        'State' {
            $document = Invoke-HwCollection -Config $config
            $profile = Get-HwStateDocument -Document $document
            $json = ConvertTo-HwJson -InputObject $profile -Depth 12
            Write-HwJsonAtomic -Path $config.StateOutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.StateOutputPath).Length
            Write-HwCollectorLog ('Collected state metrics: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'Inventory' {
            $document = Invoke-HwCollection -Config $config
            $profile = Get-HwInventoryDocument -Document $document
            $json = ConvertTo-HwJson -InputObject $profile -Depth 12
            Write-HwJsonAtomic -Path $config.InventoryOutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.InventoryOutputPath).Length
            Write-HwCollectorLog ('Collected inventory: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'GetState' {
            Write-Output (Get-HwCachedJson -Path $config.StateOutputPath -Kind 'State')
        }
        'GetInventory' {
            Write-Output (Get-HwCachedJson -Path $config.InventoryOutputPath -Kind 'Inventory')
        }
        'Stdout' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Pretty:$Pretty -Depth 12
            Write-Output $json
        }
        'File' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Depth 12
            Write-HwJsonAtomic -Path $config.OutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.OutputPath).Length
            Write-HwCollectorLog ('Collected hardware metrics: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'Send' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Depth 12
            Write-HwJsonAtomic -Path $config.OutputPath -Json $json
            $hostName = $config.Zabbix.Host
            if ([string]::IsNullOrWhiteSpace($hostName)) { $hostName = Get-HwHostName }
            $result = Send-HwZabbix -Json $json -SenderPath $config.Zabbix.SenderPath -Server $config.Zabbix.Server -HostName $hostName -Key $config.Zabbix.Key
            Write-HwCollectorLog "zabbix_sender: $result"
            Write-Output $result
        }
        'GetCached' {
            $cache = Get-HwCacheState -Path $config.OutputPath
            if ($cache.exists -and $null -ne $cache.age_sec -and $cache.age_sec -le [int]$config.CollectorMaxAgeSec) {
                $cached = Read-HwCacheJson -Path $config.OutputPath
                if (-not [string]::IsNullOrWhiteSpace($cached)) {
                    Write-Output $cached.Trim()
                    break
                }
            }
            if ($cache.exists -and -not $CollectOnMiss -and -not [bool]$config.CollectOnCacheMiss) {
                # Serve the stale snapshot: previous data is more useful than none.
                $stale = Read-HwCacheJson -Path $config.OutputPath
                if (-not [string]::IsNullOrWhiteSpace($stale)) {
                    Write-HwCollectorLog ('Serving stale cache, age {0} s' -f $cache.age_sec) 'WARN'
                    Write-Output $stale.Trim()
                    break
                }
            }
            $fresh = Get-HwFreshDocument -Config $config -ForceCollect
            Write-HwCollectorLog ('Cache miss; collected synchronously ({0} ms)' -f 0)
            Write-Output $fresh.json
            break
        }
    }
} catch {
    $exitCode = 1
    $errorMessage = $_.Exception.Message
    Write-HwCollectorLog "Fatal: $errorMessage" 'ERROR'
    if ($Mode -in @('GetState', 'GetInventory')) {
        $kind = if ($Mode -eq 'GetState') { 'State' } else { 'Inventory' }
        Write-Output (ConvertTo-HwJson -InputObject ([ordered]@{
            schema            = 2
            collector         = [ordered]@{ name = 'HwCollector'; version = $script:HwCollectorVersion; mode = $kind; host = (Get-HwHostName); duration_ms = $null; errors = @([ordered]@{ stage = 'collector'; message = $errorMessage }) }
            collected_at      = (Get-HwIsoTimestamp)
            collected_at_unix = 0
            error             = $errorMessage
        }) -Depth 6)
        $exitCode = 0
    } else {
        $errorJson = ConvertTo-HwJson -InputObject ([ordered]@{
            schema            = 2
            collector         = [ordered]@{
                name        = 'HwCollector'
                version     = $script:HwCollectorVersion
                mode        = $Mode
                host        = $env:COMPUTERNAME
                fqdn        = $env:COMPUTERNAME
                duration_ms = $null
                errors      = @([ordered]@{ stage = 'collector'; message = $errorMessage })
            }
            collected_at      = (Get-HwIsoTimestamp)
            collected_at_unix = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            error             = $errorMessage
        }) -Depth 6
        if ($Mode -eq 'Stdout' -or $Mode -eq 'GetCached') { Write-Output $errorJson }
        elseif ($Mode -eq 'File') { try { Write-HwJsonAtomic -Path $config.OutputPath -Json $errorJson } catch { } }
    }
} finally {
    if ($collectionMutex) {
        if ($collectionMutexHeld) { try { $collectionMutex.ReleaseMutex() } catch { } }
        try { $collectionMutex.Dispose() } catch { }
    }
}
exit $exitCode
