#requires -Version 5.1
<#
    Installs HwCollector into an ASCII-only directory (default C:\ProgramData\HWCollector),
    registers the scheduled collection task and the Zabbix Agent 2 user parameter.

    Run from an elevated PowerShell prompt:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\deploy\install.ps1

    Supported parameters:
      -TargetRoot        Installation directory (default C:\ProgramData\HWCollector)
      -IntervalMinutes   Scheduled collection interval, 1..1440 (default 1)
      -SkipAgent         Do not create the user parameter or restart Zabbix Agent 2
      -SkipTaskStart     Do not start the task immediately after installation
      -Quiet             Suppress progress messages (for mass deployment)
#>
[CmdletBinding()]
param(
    [string]$TargetRoot = 'C:\ProgramData\HWCollector',
    [string]$TaskName = 'HWCollector',
    [string]$AgentServiceName = 'Zabbix Agent 2',
    [string]$AgentConfDir = 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.d',
    [ValidateRange(1, 1440)][int]$IntervalMinutes = 1,
    [switch]$SkipAgent,
    [switch]$SkipTaskStart,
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
$powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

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

    # The destination can be a loaded DLL or a running collector exe. Rename the
    # locked file aside on the same volume, copy the new file, and schedule the
    # old copy for deletion on the next reboot if it cannot be removed now.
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
        if ($name -ieq 'hwcollector.exe') {
            if ($exe -and $exe.ToLowerInvariant().StartsWith($rootLower + '\')) { $match = $true }
            elseif ($cmd -and $cmd.ToLowerInvariant().Contains($rootLower)) { $match = $true }
        } elseif (($name -ieq 'powershell.exe' -or $name -ieq 'pwsh.exe') -and $cmd) {
            if ($cmd.ToLowerInvariant().Contains($rootLower + '\src\hwcollector.ps1')) { $match = $true }
        }
        if ($match) { [void]$result.Add($proc) }
    }
    return $result
}

function Stop-TargetCollector {
    param(
        [string]$Root,
        [string]$Task
    )
    $task = Get-ScheduledTask -TaskName $Task -ErrorAction SilentlyContinue
    if ($task) {
        if ($task.State -eq 'Running') {
            try { Stop-ScheduledTask -TaskName $Task -ErrorAction Stop } catch { }
            $deadline = (Get-Date).AddSeconds(15)
            while ((Get-Date) -lt $deadline) {
                $state = (Get-ScheduledTask -TaskName $Task -ErrorAction SilentlyContinue).State
                if ($state -ne 'Running') { break }
                Start-Sleep -Milliseconds 500
            }
        }
    }

    # Also stop collector processes started by the Zabbix agent or manually.
    # They may hold the LHM DLLs or hwcollector.exe open during an upgrade.
    $deadline = (Get-Date).AddSeconds(10)
    do {
        $procs = @(Get-TargetCollectorProcesses -Root $Root)
        if ($procs.Count -eq 0) { break }
        foreach ($proc in $procs) {
            try { Stop-Process -Id $proc.ProcessId -Force -ErrorAction Stop } catch { }
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
}

try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator privileges are required. Start PowerShell as Administrator.'
    }

    # Locate the payload: a compiled package (hwcollector.exe next to install.exe),
    # dist\ after tests\build_exe.ps1, or deploy\bin\.
    $payloadRoot = $null
    $collectorExe = $null
    foreach ($candidateRoot in @($deployRoot, (Join-Path $projectRoot 'dist'), (Join-Path $projectRoot 'deploy\bin'))) {
        $candidateExe = Join-Path $candidateRoot 'hwcollector.exe'
        if (Test-Path -LiteralPath $candidateExe) {
            $payloadRoot = $candidateRoot
            $collectorExe = $candidateExe
            break
        }
    }
    $collectorScript = $null
    if (-not $collectorExe) {
        $candidateScript = Join-Path $projectRoot 'src\HwCollector.ps1'
        if (Test-Path -LiteralPath $candidateScript) { $collectorScript = $candidateScript }
    }
    if (-not $collectorExe -and -not $collectorScript) {
        throw "HwCollector payload not found near $deployRoot. Build it with tests\build_exe.ps1 or run install.ps1 from the source tree."
    }

    Write-Step "Installing HwCollector from $(if ($collectorExe) { $payloadRoot } else { $projectRoot }) to $TargetRoot"

    $directories = @(
        $TargetRoot,
        (Join-Path $TargetRoot 'config'),
        (Join-Path $TargetRoot 'lib'),
        (Join-Path $TargetRoot 'out'),
        (Join-Path $TargetRoot 'logs')
    )
    if ($collectorScript) {
        $directories += (Join-Path $TargetRoot 'src')
        $directories += (Join-Path $TargetRoot 'src\lib')
    }
    foreach ($directory in $directories) {
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Force -Path $directory | Out-Null
        }
    }

    # Stop the previous scheduled task and any running collector instances so
    # files can be upgraded in place.
    Stop-TargetCollector -Root $TargetRoot -Task $TaskName

    $configDest = Join-Path $TargetRoot 'config\hwcollector.json'

    if ($collectorExe) {
        # Compiled payload: one exe, configuration and the LHM runtime.
        $collectorDest = Join-Path $TargetRoot 'hwcollector.exe'
        Copy-FileRobust -Source $collectorExe -Destination $collectorDest | Out-Null

        $defaultConfig = Join-Path $payloadRoot 'config\hwcollector.json'
        if (-not (Test-Path -LiteralPath $defaultConfig -PathType Leaf)) {
            throw "Configuration template not found: $defaultConfig"
        }
        if (-not (Test-Path -LiteralPath $configDest -PathType Leaf)) {
            Copy-FileRobust -Source $defaultConfig -Destination $configDest | Out-Null
        }

        $lhmSource = Join-Path $payloadRoot 'lib'
        if (-not (Test-Path -LiteralPath (Join-Path $lhmSource 'LibreHardwareMonitorLib.dll'))) {
            throw "LibreHardwareMonitor runtime not found at $lhmSource"
        }
        foreach ($dll in @(Get-ChildItem -LiteralPath $lhmSource -Filter '*.dll' -File)) {
            Copy-FileRobust -Source $dll.FullName -Destination (Join-Path (Join-Path $TargetRoot 'lib') $dll.Name) | Out-Null
        }

        $templateSource = Join-Path $payloadRoot 'zabbix_template_hwcollector.yaml'
        if (Test-Path -LiteralPath $templateSource -PathType Leaf) {
            Copy-FileRobust -Source $templateSource -Destination (Join-Path $TargetRoot 'zabbix_template_hwcollector.yaml') | Out-Null
        }
        Write-Step 'Payload deployed (hwcollector.exe, config, LHM runtime, template).'
    } else {
        # Fallback for development: scripts and modules.
        Copy-FileRobust -Source $collectorScript -Destination (Join-Path $TargetRoot 'src\HwCollector.ps1') | Out-Null
        foreach ($module in @(Get-ChildItem -LiteralPath (Join-Path $projectRoot 'src\lib') -Filter '*.ps1' -File)) {
            Copy-FileRobust -Source $module.FullName -Destination (Join-Path (Join-Path $TargetRoot 'src\lib') $module.Name) | Out-Null
        }
        $defaultConfig = Join-Path $projectRoot 'config\hwcollector.json'
        if (-not (Test-Path -LiteralPath $configDest -PathType Leaf)) {
            Copy-FileRobust -Source $defaultConfig -Destination $configDest | Out-Null
        }
        $lhmSource = Join-Path $projectRoot 'tools\lhm-runtime'
        if (-not (Test-Path -LiteralPath (Join-Path $lhmSource 'LibreHardwareMonitorLib.dll'))) {
            throw "LibreHardwareMonitor runtime not found at $lhmSource"
        }
        foreach ($dll in @(Get-ChildItem -LiteralPath $lhmSource -Filter '*.dll' -File)) {
            Copy-FileRobust -Source $dll.FullName -Destination (Join-Path (Join-Path $TargetRoot 'lib') $dll.Name) | Out-Null
        }
        Write-Step 'Payload deployed (scripts, config, LHM runtime).'
    }

    # Always align runtime paths and cache lifetime with the selected interval.
    $cfg = Get-Content -LiteralPath $configDest -Raw -Encoding UTF8 | ConvertFrom-Json
    $cfg.LhmLibraryPath = Join-Path $TargetRoot 'lib\LibreHardwareMonitorLib.dll'
    $cfg.CollectorMaxAgeSec = [int][Math]::Max(300, ($IntervalMinutes * 120))
    $cfgJson = $cfg | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($configDest, $cfgJson, (New-Object System.Text.UTF8Encoding($false)))
    Write-Step ("Configuration aligned: LHM path {0}, cache age {1} s." -f $cfg.LhmLibraryPath, $cfg.CollectorMaxAgeSec)

    # Scheduled task: run collection as SYSTEM at the configured interval.
    if ($collectorExe) {
        $action = New-ScheduledTaskAction -Execute (Join-Path $TargetRoot 'hwcollector.exe') -Argument '-Mode File' -WorkingDirectory $TargetRoot
    } else {
        $arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Mode File' -f (Join-Path $TargetRoot 'src\HwCollector.ps1')
        $action = New-ScheduledTaskAction -Execute $powershellExe -Argument $arguments -WorkingDirectory $TargetRoot
    }
    $triggerInterval = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(1)) -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes) -RepetitionDuration (New-TimeSpan -Days 3650)
    $triggerStartup = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -RestartCount 2 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($triggerStartup, $triggerInterval) -Principal $principal -Settings $settings -Description ("Collects Windows hardware metrics into {0}\out\hw_metrics.json for Zabbix (every {1} min)." -f $TargetRoot, $IntervalMinutes) -Force | Out-Null
    Write-Step "Scheduled task '$TaskName' registered (SYSTEM, every $IntervalMinutes minute(s))."

    # The compiled payload no longer needs the legacy script directory.
    if ($collectorExe) {
        $legacySrc = Join-Path $TargetRoot 'src'
        if (Test-Path -LiteralPath $legacySrc) {
            try { Remove-Item -LiteralPath $legacySrc -Recurse -Force -ErrorAction Stop }
            catch { Write-Warning "Legacy script directory could not be removed now: $legacySrc" }
        }
    }

    if (-not $SkipTaskStart) {
        $jsonPath = Join-Path $TargetRoot 'out\hw_metrics.json'
        $startTime = Get-Date
        Start-ScheduledTask -TaskName $TaskName
        $deadline = (Get-Date).AddSeconds(120)
        $fresh = $false
        while ((Get-Date) -lt $deadline) {
            if (Test-Path -LiteralPath $jsonPath) {
                $file = Get-Item -LiteralPath $jsonPath
                if ($file.LastWriteTime -ge $startTime.AddSeconds(-2)) { $fresh = $true; break }
            }
            Start-Sleep -Seconds 2
        }
        if ($fresh) {
            $info = Get-ScheduledTaskInfo -TaskName $TaskName
            $task = Get-ScheduledTask -TaskName $TaskName
            Write-Step ("First snapshot written: {0} bytes, task state {1}, last result 0x{2:X}" -f (Get-Item -LiteralPath $jsonPath).Length, $task.State, $info.LastTaskResult)
        } else {
            Write-Warning "A fresh snapshot file was not created within 120 seconds: $jsonPath"
        }
    }

    if (-not $SkipAgent) {
        if (-not (Test-Path -LiteralPath $AgentConfDir)) {
            New-Item -ItemType Directory -Force -Path $AgentConfDir | Out-Null
        }
        $userParameter = @(
            '# Managed by HardwareCollector deploy\install.ps1',
            $(if ($collectorExe) {
                'UserParameter=hwmetrics.get,"{0}" -Mode GetCached' -f (Join-Path $TargetRoot 'hwcollector.exe')
            } else {
                'UserParameter=hwmetrics.get,"{0}" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{1}" -Mode GetCached' -f $powershellExe, (Join-Path $TargetRoot 'src\HwCollector.ps1')
            })
        ) -join "`r`n"
        $userParameterPath = Join-Path $AgentConfDir 'hwmetrics.conf'
        [IO.File]::WriteAllText($userParameterPath, $userParameter + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
        Write-Step "Zabbix user parameter written: $userParameterPath"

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
            Write-Warning "Service '$AgentServiceName' was not found; user parameter is installed but the agent is not running."
        }

        $firewallRule = Get-NetFirewallRule -DisplayName 'Zabbix Agent 2 (TCP 10050)' -ErrorAction SilentlyContinue
        if (-not $firewallRule) {
            New-NetFirewallRule -DisplayName 'Zabbix Agent 2 (TCP 10050)' -Direction Inbound -Protocol TCP -LocalPort 10050 -Action Allow -Profile Domain,Private | Out-Null
            Write-Step 'Firewall rule for TCP 10050 created.'
        }

        # Self-check through the agent test mode. A local zabbix_get is rejected because
        # the agent only accepts passive connections from the Server= allow-list.
        $agentRoot = Split-Path -Parent $AgentConfDir
        $agentExe = Join-Path $agentRoot 'zabbix_agent2.exe'
        $agentConf = Join-Path $agentRoot 'zabbix_agent2.conf'
        if ((Test-Path -LiteralPath $agentExe) -and (Test-Path -LiteralPath $agentConf)) {
            try {
                $raw = (& $agentExe -c $agentConf -t 'hwmetrics.get' 2>$null) -join "`n"
                if ($raw -match '"schema"\s*:\s*1') {
                    Write-Step ("Agent check OK: {0} chars returned by hwmetrics.get" -f $raw.Length)
                } else {
                    Write-Warning ('Agent self-check returned unexpected output: ' + $raw.Substring(0, [Math]::Min(200, $raw.Length)))
                }
            } catch {
                Write-Warning "Agent self-check failed: $($_.Exception.Message)"
            }
        }
    }

    # Clean up files renamed aside during an earlier upgrade, if they are no
    # longer locked.
    foreach ($oldFile in @(Get-ChildItem -LiteralPath $TargetRoot -Recurse -File -Filter '*.old.*' -ErrorAction SilentlyContinue)) {
        [void](Remove-FileWithRetry -Path $oldFile.FullName)
    }

    Write-Step 'Installation complete.'
    if (-not $Quiet) {
        Write-Host ''
        Write-Host 'Next steps:'
        Write-Host ("  1. Import the Zabbix template: {0}" -f (Join-Path $TargetRoot 'zabbix_template_hwcollector.yaml'))
        Write-Host '  2. Link the template to the host that has the interface pointing to this machine (TCP 10050).'
        Write-Host '  3. Check Latest data for hwmetrics.* items.'
    }
    exit 0
} catch {
    Write-Host ("ERROR: " + $_.Exception.Message)
    exit 1
}
