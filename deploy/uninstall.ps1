#requires -Version 5.1
<#
    Removes the HwCollector 1.0.3 Windows service, the legacy scheduled task
    (if still present) and the Zabbix user parameter file.
    The data directory is kept unless -RemoveData is specified.
#>
[CmdletBinding()]
param(
    [string]$TargetRoot = 'C:\ProgramData\HWCollector',
    [string]$ServiceName = 'HwCollector',
    [string]$LegacyTaskName = 'HWCollector',
    [string]$AgentServiceName = 'Zabbix Agent 2',
    [string]$AgentConfDir = 'C:\Program Files\Zabbix Agent 2\zabbix_agent2.d',
    [switch]$RemoveData,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

function Write-Step {
    param([string]$Message)
    if (-not $Quiet) { Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) }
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

function Remove-HwService {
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
    }
    $deadline = (Get-Date).AddSeconds(30)
    do {
        & sc.exe delete $Name 2>$null | Out-Null
        Start-Sleep -Milliseconds 500
        $service = Get-Service -Name $Name -ErrorAction SilentlyContinue
    } while ($service -and (Get-Date) -lt $deadline)
    if ($service) { throw "Service '$Name' could not be removed." }
    return $true
}

try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator privileges are required.'
    }

    $removedService = Remove-HwService -Name $ServiceName
    if ($removedService) { Write-Step "Windows service '$ServiceName' removed." }

    $task = Get-ScheduledTask -TaskName $LegacyTaskName -ErrorAction SilentlyContinue
    if ($task) {
        if ($task.State -eq 'Running') {
            try { Stop-ScheduledTask -TaskName $LegacyTaskName -ErrorAction Stop } catch { }
            Start-Sleep -Seconds 1
        }
        Unregister-ScheduledTask -TaskName $LegacyTaskName -Confirm:$false
        Write-Step "Legacy scheduled task '$LegacyTaskName' removed."
    }

    Stop-TargetCollectorProcesses -Root $TargetRoot

    $userParameterPath = Join-Path $AgentConfDir 'hwmetrics.conf'
    if (Test-Path -LiteralPath $userParameterPath) {
        Remove-Item -LiteralPath $userParameterPath -Force
        Write-Step "Zabbix user parameters removed: $userParameterPath"
    }

    $service = Get-Service -Name $AgentServiceName -ErrorAction SilentlyContinue
    if ($service -and $service.Status -eq 'Running') {
        Restart-Service -Name $AgentServiceName -Force
        Write-Step "Service '$AgentServiceName' restarted."
    }

    if ($RemoveData) {
        Stop-TargetCollectorProcesses -Root $TargetRoot
        if (Test-Path -LiteralPath $TargetRoot) {
            $removed = $false
            for ($attempt = 1; $attempt -le 6; $attempt++) {
                try {
                    Remove-Item -LiteralPath $TargetRoot -Recurse -Force -ErrorAction Stop
                    $removed = $true
                    break
                } catch {
                    Stop-TargetCollectorProcesses -Root $TargetRoot
                    Start-Sleep -Milliseconds 500
                }
            }
            if (-not $removed) {
                throw "Data directory could not be removed: $TargetRoot"
            }
            Write-Step "Data directory removed: $TargetRoot"
        }
    } else {
        Write-Step "Data directory kept: $TargetRoot"
    }

    Write-Step 'Uninstallation complete.'
    exit 0
} catch {
    Write-Host ("ERROR: " + $_.Exception.Message)
    exit 1
}
