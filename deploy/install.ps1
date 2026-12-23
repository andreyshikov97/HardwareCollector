#requires -Version 5.1
<#
    Installs HwCollector 1.0.3 as a Windows service (no Task Scheduler):
      * hwcollector-service.exe runs two independent collection schedules:
          - State     every StateIntervalMinutes (default 15)  -> out\hw_state.json
          - Inventory every InventoryIntervalHours (default 12) -> out\hw_inventory.json
      * Zabbix Agent 2 exposes both cached documents through UserParameters
        hwmetrics.state.get and hwmetrics.inventory.get.
      * Two Zabbix templates are deployed next to the collector:
          zabbix_template_hwcollector_state.yaml
          zabbix_template_hwcollector_inventory.yaml

    Run from an elevated PowerShell prompt:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\deploy\install.ps1

    Supported parameters:
      -TargetRoot              Installation directory (ASCII path, default C:\ProgramData\HWCollector)
      -ServiceName             Windows service name (default HwCollector)
      -LegacyTaskName          Scheduled task to remove during migration (default HWCollector)
      -StateIntervalMinutes    State collection interval, 1..1440 (default 15)
      -InventoryIntervalHours  Inventory collection interval, 1..168 (default 12)
      -StartupDelaySeconds     Service startup delay, 0..300 (default 3)
      -AgentServiceName        Zabbix agent service (default Zabbix Agent 2)
      -AgentConfDir            Zabbix agent include directory
      -SkipAgent               Do not create user parameters or restart the agent
      -SkipPawnIO              Do not install the bundled PawnIO driver (LHM SuperIO sensors)
      -SkipSmartCtl            Do not deploy the bundled smartctl.exe
      -SkipServiceStart        Register the service but do not start it
      -Quiet                   Suppress progress messages
#>
[CmdletBinding()]
param(
    [string]$TargetRoot = 'C:\ProgramData\HWCollector',
    [string]$ServiceName = 'HwCollector',
    [string]$LegacyTaskName = 'HWCollector',
    [string]$AgentServiceName = 'Zabbix Agent 2',
    [string]$AgentConfDir = 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.d',
    [ValidateRange(1, 1440)][int]$StateIntervalMinutes = 15,
    [ValidateRange(1, 168)][int]$InventoryIntervalHours = 12,
    [ValidateRange(0, 300)][int]$StartupDelaySeconds = 3,
    [switch]$SkipAgent,
    [switch]$SkipPawnIO,
    [switch]$SkipSmartCtl,
    [switch]$SkipServiceStart,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$selfPath = $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($selfPath)) {
    try { $selfPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $selfPath = $null }
}
if ([string]::IsNullOrWhiteSpace($selfPath)) { $selfPath = Join-Path (Get-Location).Path 'install.exe' }
$deployRoot = Split-Path -Parent $selfPath
$projectRoot = Split-Path -Parent $deployRoot

# Pinned SHA256 hashes of bundled third-party executables (see
# tools\checksums.sha256). The installer never executes or deploys a bundled
# helper whose hash does not match.
$script:ExpectedSmartctlSha256 = 'B5DB94E5082C042BE44994B7A4FA8F7B5C8E713B2AB1C9A560D8F7A7995EA27D'
$script:ExpectedPawnIoSha256 = '1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032'

function Write-Step {
    param([string]$Message)
    if (-not $Quiet) { Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) }
}

function Get-SafeHash {
    param([string]$Path)
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            return (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
        }
    } catch { }
    return $null
}

function Register-DeleteOnReboot {
    param([string]$Path)
    try {
        if (-not ('HwCollectorInstaller.NativeMethods' -as [type])) {
            Add-Type -Namespace 'HwCollectorInstaller' -Name 'NativeMethods' -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError = true, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern bool MoveFileEx(string lpExistingFileName, string lpNewFileName, int dwFlags);
'@
        }
        [void][HwCollectorInstaller.NativeMethods]::MoveFileEx($Path, $null, 4)
    } catch { }
}

function Remove-FileWithRetry {
    param([string]$Path)
    for ($i = 0; $i -lt 5; $i++) {
        try {
            if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop }
            return $true
        } catch {
            Start-Sleep -Milliseconds 300
        }
    }
    return $false
}

function Copy-FileRobust {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Source file not found: $Source"
    }
    $destDir = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    }
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        $srcHash = Get-SafeHash -Path $Source
        $dstHash = Get-SafeHash -Path $Destination
        if ($srcHash -and $dstHash -and ($srcHash -eq $dstHash)) { return $false }
    }

    $lastError = $null
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        try {
            Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
            return $true
        } catch {
            $lastError = $_
            Start-Sleep -Milliseconds (300 * $attempt)
        }
    }

    # A running collector can hold the exe or DLL open briefly. Rename the locked
    # file aside on the same volume, copy the new one and delete the old later.
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        $aside = "{0}.old.{1}" -f $Destination, ([guid]::NewGuid().ToString('N').Substring(0, 8))
        Move-Item -LiteralPath $Destination -Destination $aside -Force -ErrorAction Stop
        try {
            Copy-Item -LiteralPath $Source -Destination $Destination -Force -ErrorAction Stop
        } catch {
            try { Move-Item -LiteralPath $aside -Destination $Destination -Force -ErrorAction SilentlyContinue } catch { }
            throw
        }
        if (-not (Remove-FileWithRetry -Path $aside)) {
            Register-DeleteOnReboot -Path $aside
        }
        return $true
    }
    throw $lastError
}

function Get-TargetCollectorProcesses {
    param([string]$Root)
    $rootLower = $Root.TrimEnd('\').ToLowerInvariant()
    $result = New-Object System.Collections.ArrayList
    $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    foreach ($proc in $all) {
        if ($proc.ProcessId -eq $PID) { continue }
        $name = [string]$proc.Name
        $cmd = [string]$proc.CommandLine
        $exe = [string]$proc.ExecutablePath
        $match = $false
        if ($name -ieq 'hwcollector.exe' -or $name -ieq 'hwcollector-service.exe') {
            if ($exe -and $exe.ToLowerInvariant().StartsWith($rootLower + '\')) { $match = $true }
            elseif ($cmd -and $cmd.ToLowerInvariant().Contains($rootLower)) { $match = $true }
        } elseif (($name -ieq 'powershell.exe' -or $name -ieq 'pwsh.exe') -and $cmd) {
            if ($cmd.ToLowerInvariant().Contains($rootLower + '\src\hwcollector.ps1')) { $match = $true }
        }
        if ($match) { [void]$result.Add($proc) }
    }
    return $result
}

function Stop-HwService {
    param([string]$Name)
    $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $service) { return $false }
    if ($service.Status -ne 'Stopped') {
        try { Stop-Service -Name $Name -Force -ErrorAction Stop } catch { }
        $deadline = (Get-Date).AddSeconds(35)
        while ((Get-Date) -lt $deadline) {
            $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
            if (-not $service -or $service.Status -eq 'Stopped') { break }
            Start-Sleep -Milliseconds 500
        }
        $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($service -and $service.Status -ne 'Stopped') {
            throw "Service '$Name' did not stop (state: $($service.Status))."
        }
    }
    return $true
}

function Remove-HwService {
    param([string]$Name)
    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) { return $false }
    [void](Stop-HwService -Name $Name)
    $deadline = (Get-Date).AddSeconds(30)
    do {
        & sc.exe delete $Name 2>$null | Out-Null
        Start-Sleep -Milliseconds 500
        $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    } while ($service -and (Get-Date) -lt $deadline)
    if ($service) { throw "Service '$Name' could not be removed (marked for deletion?)." }
    return $true
}

function Remove-LegacyTask {
    param([string]$TaskName)
    $taskObj = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $taskObj) { return $false }
    if ($taskObj.State -eq 'Running') {
        try { Stop-ScheduledTask -TaskName $TaskName -ErrorAction Stop } catch { }
        $deadline = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $deadline) {
            $state = (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue).State
            if ($state -ne 'Running') { break }
            Start-Sleep -Milliseconds 500
        }
    }
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
    return $true
}

function Stop-TargetCollectorProcesses {
    param([string]$Root)
    $deadline = (Get-Date).AddSeconds(12)
    do {
        $procs = @(Get-TargetCollectorProcesses -Root $Root)
        if ($procs.Count -eq 0) { break }
        foreach ($proc in $procs) {
            try { Stop-Process -Id $proc.ProcessId -Force -ErrorAction Stop } catch { }
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
}

function Merge-HwConfiguration {
    param([string]$DefaultConfigPath, [string]$ExistingConfigPath)
    $default = Get-Content -LiteralPath $DefaultConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not (Test-Path -LiteralPath $ExistingConfigPath -PathType Leaf)) { return $default }
    try {
        $existing = Get-Content -LiteralPath $ExistingConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Write-Warning "Existing configuration is not valid JSON and will be replaced: $ExistingConfigPath"
        return $default
    }
    foreach ($prop in $existing.PSObject.Properties) {
        $baseProp = $default.PSObject.Properties[$prop.Name]
        if ($baseProp -and $baseProp.Value -is [PSCustomObject] -and $prop.Value -is [PSCustomObject]) {
            foreach ($child in $prop.Value.PSObject.Properties) {
                $childProp = $baseProp.Value.PSObject.Properties[$child.Name]
                if ($childProp) { $baseProp.Value.($child.Name) = $child.Value }
                else { $baseProp.Value | Add-Member -NotePropertyName $child.Name -NotePropertyValue $child.Value -Force }
            }
        } elseif ($baseProp) {
            $default.($prop.Name) = $prop.Value
        } else {
            $default | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
        }
    }
    return $default
}

try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator privileges are required. Start PowerShell as Administrator.'
    }

    # The service host and collector require an ASCII path: ps2exe wrappers
    # cannot be launched from some non-ASCII directories.
    if ($TargetRoot -match '[^\x00-\x7F]') {
        throw "TargetRoot must contain ASCII characters only: $TargetRoot"
    }

    $payloadRoot = $null
    foreach ($candidateRoot in @($deployRoot, (Join-Path $projectRoot 'dist'), (Join-Path $projectRoot 'deploy\bin'))) {
        if ((Test-Path -LiteralPath (Join-Path $candidateRoot 'hwcollector.exe')) -and
            (Test-Path -LiteralPath (Join-Path $candidateRoot 'hwcollector-service.exe'))) {
            $payloadRoot = $candidateRoot
            break
        }
    }
    if (-not $payloadRoot) {
        throw "HwCollector payload not found near $deployRoot. Build it with tests\build_exe.ps1."
    }

    Write-Step "Installing HwCollector 1.0.3 from $payloadRoot to $TargetRoot"

    $directories = @(
        $TargetRoot,
        (Join-Path $TargetRoot 'config'),
        (Join-Path $TargetRoot 'lib'),
        (Join-Path $TargetRoot 'out'),
        (Join-Path $TargetRoot 'logs')
    )
    foreach ($directory in $directories) {
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Force -Path $directory | Out-Null
        }
    }

    # Stop the old service/task and any running collector instances before
    # replacing binaries.
    $hadService = Remove-HwService -Name $ServiceName
    if ($hadService) { Write-Step "Previous service '$ServiceName' removed." }
    if (Remove-LegacyTask -TaskName $LegacyTaskName) {
        Write-Step "Legacy scheduled task '$LegacyTaskName' removed (Task Scheduler is no longer used)."
    }
    [void](Stop-HwService -Name $ServiceName)
    Stop-TargetCollectorProcesses -Root $TargetRoot

    # Deploy binaries, runtime libraries and configuration defaults.
    Copy-FileRobust -Source (Join-Path $payloadRoot 'hwcollector.exe') -Destination (Join-Path $TargetRoot 'hwcollector.exe') | Out-Null
    Copy-FileRobust -Source (Join-Path $payloadRoot 'hwcollector-service.exe') -Destination (Join-Path $TargetRoot 'hwcollector-service.exe') | Out-Null
    $lhmSource = Join-Path $payloadRoot 'lib'
    if (-not (Test-Path -LiteralPath (Join-Path $lhmSource 'LibreHardwareMonitorLib.dll'))) {
        throw "LibreHardwareMonitor runtime not found at $lhmSource"
    }
    foreach ($dll in @(Get-ChildItem -LiteralPath $lhmSource -Filter '*.dll' -File)) {
        Copy-FileRobust -Source $dll.FullName -Destination (Join-Path (Join-Path $TargetRoot 'lib') $dll.Name) | Out-Null
    }

    # Bundled helper tools (1.0.3):
    #   tools\smartctl\smartctl.exe   - smartmontools 7.5: full ATA/NVMe SMART and
    #                                   attribute decoding. Optional at collection
    #                                   time: the collector runs it only when the
    #                                   native providers do not cover all disks.
    #   tools\pawnio\PawnIO_setup.exe - signed PawnIO installer. LibreHardwareMonitor
    #                                   needs the PawnIO driver for SuperIO sensors
    #                                   (fans, CMOS battery, +12V/+5V rails); without
    #                                   it those values stay empty on most boards.
    $smartctlExe = Join-Path $TargetRoot 'tools\smartctl\smartctl.exe'
    $pawnioSetup = Join-Path $TargetRoot 'tools\pawnio\PawnIO_setup.exe'
    if (-not $SkipSmartCtl) {
        $smartctlSource = Join-Path $payloadRoot 'tools\smartctl\smartctl.exe'
        if (Test-Path -LiteralPath $smartctlSource -PathType Leaf) {
            $smartctlHash = Get-SafeHash -Path $smartctlSource
            if ($smartctlHash -ne $script:ExpectedSmartctlSha256) {
                Write-Warning ("Bundled smartctl.exe SHA256 mismatch (expected {0}, got {1}); skipped deployment." -f $script:ExpectedSmartctlSha256, $smartctlHash)
            } else {
                Copy-FileRobust -Source $smartctlSource -Destination $smartctlExe | Out-Null
                Write-Step 'Bundled smartctl.exe deployed (tools\smartctl\smartctl.exe), SHA256 verified.'
            }
        } else {
            Write-Warning 'Bundled smartctl.exe is missing in the payload; native SMART providers will be used.'
        }
    }
    if (-not $SkipPawnIO) {
        $pawnioSource = Join-Path $payloadRoot 'tools\pawnio\PawnIO_setup.exe'
        if (-not (Test-Path -LiteralPath $pawnioSource -PathType Leaf)) {
            Write-Warning 'Bundled PawnIO_setup.exe is missing in the payload; LHM SuperIO sensors may stay empty.'
        } else {
            $pawnioHash = Get-SafeHash -Path $pawnioSource
            $pawnioSignatureValid = $false
            try {
                $pawnioSig = Get-AuthenticodeSignature -LiteralPath $pawnioSource -ErrorAction Stop
                $pawnioSignatureValid = ($pawnioSig.Status -eq 'Valid')
            } catch { }
            if ($pawnioHash -ne $script:ExpectedPawnIoSha256 -or -not $pawnioSignatureValid) {
                Write-Warning ("Bundled PawnIO_setup.exe failed integrity check (SHA256 expected {0}, got {1}; signature valid: {2}); skipped." -f $script:ExpectedPawnIoSha256, $pawnioHash, $pawnioSignatureValid)
            } else {
                Copy-FileRobust -Source $pawnioSource -Destination $pawnioSetup | Out-Null
                $pawnioService = Get-Service -Name 'PawnIO' -ErrorAction SilentlyContinue
                if ($pawnioService -and $pawnioService.Status -eq 'Running') {
                    Write-Step 'PawnIO driver is already installed and running.'
                } elseif ($pawnioService) {
                    try {
                        Start-Service -Name 'PawnIO' -ErrorAction Stop
                        Write-Step 'PawnIO driver started.'
                    } catch {
                        Write-Warning ("PawnIO service exists but could not be started: {0}" -f $_.Exception.Message)
                    }
                } else {
                    Write-Step 'Installing PawnIO driver (LibreHardwareMonitor SuperIO sensors)...'
                    $pawnioProcess = Start-Process -FilePath $pawnioSetup -ArgumentList '-install', '-silent' -Wait -PassThru -ErrorAction Stop
                    if ($pawnioProcess.ExitCode -ne 0) {
                        Write-Warning ("PawnIO installer exited with code {0}; LHM SuperIO sensors (fans, CMOS, rails) may stay empty." -f $pawnioProcess.ExitCode)
                    } else {
                        $deadline = (Get-Date).AddSeconds(20)
                        do {
                            Start-Sleep -Milliseconds 500
                            $pawnioService = Get-Service -Name 'PawnIO' -ErrorAction SilentlyContinue
                        } while (-not $pawnioService -and (Get-Date) -lt $deadline)
                        if ($pawnioService) {
                            Write-Step 'PawnIO driver installed.'
                        } else {
                            Write-Warning 'PawnIO installer returned 0, but the PawnIO service is still missing.'
                        }
                    }
                }
            }
        }
    }

    # Configuration: start from the packaged defaults, preserve existing user
    # values on upgrade, and align service schedule and paths.
    $configDest = Join-Path $TargetRoot 'config\hwcollector.json'
    $cfg = Merge-HwConfiguration -DefaultConfigPath (Join-Path $payloadRoot 'config\hwcollector.json') -ExistingConfigPath $configDest
    $cfg.LhmLibraryPath = Join-Path $TargetRoot 'lib\LibreHardwareMonitorLib.dll'
    if (Test-Path -LiteralPath $smartctlExe -PathType Leaf) {
        # Absolute path: the service can start from any working directory.
        $cfg | Add-Member -NotePropertyName 'SmartCtlPath' -NotePropertyValue $smartctlExe -Force
    }
    if ([string]::IsNullOrWhiteSpace([string]$cfg.StateOutputPath)) { $cfg.StateOutputPath = 'out\hw_state.json' }
    if ([string]::IsNullOrWhiteSpace([string]$cfg.InventoryOutputPath)) { $cfg.InventoryOutputPath = 'out\hw_inventory.json' }
    if (-not $cfg.Service) { $cfg | Add-Member -NotePropertyName 'Service' -NotePropertyValue ([pscustomobject]@{}) -Force }
    $cfg.Service | Add-Member -NotePropertyName 'StateIntervalMinutes' -NotePropertyValue $StateIntervalMinutes -Force
    $cfg.Service | Add-Member -NotePropertyName 'InventoryIntervalHours' -NotePropertyValue $InventoryIntervalHours -Force
    $cfg.Service | Add-Member -NotePropertyName 'StartupDelaySeconds' -NotePropertyValue $StartupDelaySeconds -Force
    $cfgJson = $cfg | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($configDest, $cfgJson, (New-Object System.Text.UTF8Encoding($false)))
    Write-Step ("Configuration aligned: state every {0} min, inventory every {1} h, startup delay {2} s." -f $StateIntervalMinutes, $InventoryIntervalHours, $StartupDelaySeconds)

    # Zabbix templates and cleanup of legacy files.
    $templateNames = @('zabbix_template_hwcollector_state.yaml', 'zabbix_template_hwcollector_inventory.yaml')
    foreach ($templateName in $templateNames) {
        $templateSource = Join-Path $payloadRoot $templateName
        if (-not (Test-Path -LiteralPath $templateSource -PathType Leaf)) {
            throw "Zabbix template not found in payload: $templateSource"
        }
        Copy-FileRobust -Source $templateSource -Destination (Join-Path $TargetRoot $templateName) | Out-Null
    }
    foreach ($legacyRelative in @('zabbix_template_hwcollector.yaml', 'src')) {
        $legacyPath = Join-Path $TargetRoot $legacyRelative
        if (Test-Path -LiteralPath $legacyPath) {
            try { Remove-Item -LiteralPath $legacyPath -Recurse -Force -ErrorAction Stop } catch { }
        }
    }

    # Drop cache files (including the legacy 1.0.1 hw_metrics.json) so the new
    # service performs an immediate first pass for both documents instead of
    # waiting for the 15-minute/12-hour boundary.
    foreach ($cacheRelative in @('out\hw_state.json', 'out\hw_inventory.json', 'out\hw_metrics.json')) {
        $cachePath = Join-Path $TargetRoot $cacheRelative
        if (Test-Path -LiteralPath $cachePath) {
            try { Remove-Item -LiteralPath $cachePath -Force -ErrorAction Stop } catch { }
        }
    }

    # Register the Windows service (no Task Scheduler). LocalSystem is the
    # default account for New-Service; automatic start and restart on failure.
    $serviceExe = Join-Path $TargetRoot 'hwcollector-service.exe'
    New-Service -Name $ServiceName -BinaryPathName ('"{0}"' -f $serviceExe) `
        -DisplayName 'HwCollector Hardware Collector' -StartupType Automatic -ErrorAction Stop | Out-Null
    & sc.exe description $ServiceName 'HwCollector hardware metrics collector for Zabbix: state every 15 min, inventory twice a day.' 2>$null | Out-Null
    & sc.exe failure $ServiceName reset= 86400 actions= restart/60000/restart/60000/restart/60000 2>$null | Out-Null
    Write-Step "Windows service '$ServiceName' registered (automatic start, failure restart)."

    $statePath = Join-Path $TargetRoot 'out\hw_state.json'
    $inventoryPath = Join-Path $TargetRoot 'out\hw_inventory.json'
    if (-not $SkipServiceStart) {
        $startTime = Get-Date
        Start-Service -Name $ServiceName -ErrorAction Stop
        $deadline = (Get-Date).AddSeconds(180)
        $stateReady = $false
        $inventoryReady = $false
        while ((Get-Date) -lt $deadline) {
            $service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
            if (-not $service -or $service.Status -ne 'Running') { break }
            if (-not $stateReady -and (Test-Path -LiteralPath $statePath)) {
                $file = Get-Item -LiteralPath $statePath
                if ($file.Length -gt 0 -and $file.LastWriteTime -ge $startTime.AddSeconds(-2)) { $stateReady = $true }
            }
            if (-not $inventoryReady -and (Test-Path -LiteralPath $inventoryPath)) {
                $file = Get-Item -LiteralPath $inventoryPath
                if ($file.Length -gt 0 -and $file.LastWriteTime -ge $startTime.AddSeconds(-2)) { $inventoryReady = $true }
            }
            if ($stateReady -and $inventoryReady) { break }
            Start-Sleep -Seconds 2
        }
        $service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($service -and $service.Status -eq 'Running' -and $stateReady -and $inventoryReady) {
            Write-Step ("Service running; first files: state {0:N0} bytes, inventory {1:N0} bytes." -f (Get-Item -LiteralPath $statePath).Length, (Get-Item -LiteralPath $inventoryPath).Length)
        } elseif ($stateReady -and $inventoryReady) {
            Write-Warning ("Data files were written, but service state is '{0}'." -f $(if ($service) { $service.Status } else { 'missing' }))
        } else {
            Write-Warning ("Service started but both JSON files were not refreshed within 180 seconds (state={0}, inventory={1})." -f $stateReady, $inventoryReady)
        }
    }

    if (-not $SkipAgent) {
        if (-not (Test-Path -LiteralPath $AgentConfDir)) {
            New-Item -ItemType Directory -Force -Path $AgentConfDir | Out-Null
        }
        $collectorPath = Join-Path $TargetRoot 'hwcollector.exe'
        $userParameter = @(
            '# Managed by HwCollector 1.0.3 deploy\install.ps1',
            ('UserParameter=hwmetrics.state.get,"{0}" -Mode GetState' -f $collectorPath),
            ('UserParameter=hwmetrics.inventory.get,"{0}" -Mode GetInventory' -f $collectorPath)
        ) -join "`r`n"
        $userParameterPath = Join-Path $AgentConfDir 'hwmetrics.conf'
        [IO.File]::WriteAllText($userParameterPath, $userParameter + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
        Write-Step "Zabbix user parameters written: $userParameterPath (state + inventory)"

        $service = Get-Service -Name $AgentServiceName -ErrorAction SilentlyContinue
        if ($service) {
            if ($service.Status -eq 'Running') {
                Restart-Service -Name $AgentServiceName -Force
            } else {
                Start-Service -Name $AgentServiceName
            }
            $deadline = (Get-Date).AddSeconds(20)
            do {
                Start-Sleep -Milliseconds 500
                $service = Get-Service -Name $AgentServiceName -ErrorAction SilentlyContinue
            } while ($service -and $service.Status -ne 'Running' -and (Get-Date) -lt $deadline)
            if ($service -and $service.Status -eq 'Running') {
                Write-Step "Service '$AgentServiceName' is Running."
            } else {
                Write-Warning ("Service '{0}' did not reach Running state (current: {1})." -f $AgentServiceName, $(if ($service) { $service.Status } else { 'not found' }))
            }
        } else {
            Write-Warning "Service '$AgentServiceName' was not found; user parameters are installed but the agent is not running."
        }

        $firewallRule = Get-NetFirewallRule -DisplayName 'Zabbix Agent 2 (TCP 10050)' -ErrorAction SilentlyContinue
        if (-not $firewallRule) {
            New-NetFirewallRule -DisplayName 'Zabbix Agent 2 (TCP 10050)' -Direction Inbound -Protocol TCP -LocalPort 10050 -Action Allow -Profile Domain,Private | Out-Null
            Write-Step 'Firewall rule for TCP 10050 created.'
        }

        # Self-check both UserParameters through the agent test mode.
        $agentRoot = Split-Path -Parent $AgentConfDir
        $agentExe = Join-Path $agentRoot 'zabbix_agent2.exe'
        $agentConf = Join-Path $agentRoot 'zabbix_agent2.conf'
        if ((Test-Path -LiteralPath $agentExe) -and (Test-Path -LiteralPath $agentConf)) {
            foreach ($check in @(
                @{ Key = 'hwmetrics.state.get'; Mode = 'State' },
                @{ Key = 'hwmetrics.inventory.get'; Mode = 'Inventory' }
            )) {
                try {
                    $raw = (& $agentExe -c $agentConf -t $check.Key 2>$null) -join "`n"
                    $modePattern = '"mode"\s*:\s*"' + $check.Mode + '"'
                    if ($raw -match '"schema"\s*:\s*2' -and $raw -match $modePattern) {
                        Write-Step ("Agent check OK: {0} returned {1} chars (schema 2, mode {2})." -f $check.Key, $raw.Length, $check.Mode)
                    } else {
                        Write-Warning ("Agent self-check for {0} returned unexpected output: {1}" -f $check.Key, $raw.Substring(0, [Math]::Min(200, $raw.Length)))
                    }
                } catch {
                    Write-Warning ("Agent self-check for {0} failed: {1}" -f $check.Key, $_.Exception.Message)
                }
            }
        }
    }

    # Clean up files renamed aside during an earlier upgrade, if unlocked.
    foreach ($oldFile in @(Get-ChildItem -LiteralPath $TargetRoot -Recurse -File -Filter '*.old.*' -ErrorAction SilentlyContinue)) {
        [void](Remove-FileWithRetry -Path $oldFile.FullName)
    }

    Write-Step 'Installation complete.'
    if (-not $Quiet) {
        Write-Host ''
        Write-Host 'Next steps:'
        Write-Host ("  1. Import BOTH Zabbix templates:")
        Write-Host ("       {0}" -f (Join-Path $TargetRoot 'zabbix_template_hwcollector_state.yaml'))
        Write-Host ("       {0}" -f (Join-Path $TargetRoot 'zabbix_template_hwcollector_inventory.yaml'))
        Write-Host '  2. Link both templates to the host (interface pointing to this machine, TCP 10050).'
        Write-Host '     On upgrade from 1.0.1: unlink/delete the old HwCollector Hardware Metrics template.'
        Write-Host ("  3. Check Latest data for hwmetrics.state.get (every {0} min) and hwmetrics.inventory.get (every {1} h)." -f $StateIntervalMinutes, $InventoryIntervalHours)
    }
    exit 0
} catch {
    Write-Host ("ERROR: " + $_.Exception.Message)
    exit 1
}
