#requires -Version 5.1
<#
    Removes the HwCollector scheduled task and Zabbix user parameter.
    The data directory is kept unless -RemoveData is specified.
#>
[CmdletBinding()]
param(
    [string]$TargetRoot = 'C:\ProgramData\HWCollector',
    [string]$TaskName = 'HWCollector',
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
        throw 'Administrator privileges are required.'
    }

    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Stop-TargetCollector -Root $TargetRoot -Task $TaskName
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Step "Scheduled task '$TaskName' removed."
    } else {
        Stop-TargetCollector -Root $TargetRoot -Task $TaskName
    }

    $userParameterPath = Join-Path $AgentConfDir 'hwmetrics.conf'
    if (Test-Path -LiteralPath $userParameterPath) {
        Remove-Item -LiteralPath $userParameterPath -Force
        Write-Step "User parameter removed: $userParameterPath"
    }

    $service = Get-Service -Name $AgentServiceName -ErrorAction SilentlyContinue
    if ($service -and $service.Status -eq 'Running') {
        Restart-Service -Name $AgentServiceName -Force
        Write-Step "Service '$AgentServiceName' restarted."
    }

    if ($RemoveData) {
        # Stop any agent-spawned collector process once more after the agent
        # has reloaded its configuration.
        Stop-TargetCollector -Root $TargetRoot -Task $TaskName
        if (Test-Path -LiteralPath $TargetRoot) {
            $removed = $false
            for ($attempt = 1; $attempt -le 6; $attempt++) {
                try {
                    Remove-Item -LiteralPath $TargetRoot -Recurse -Force -ErrorAction Stop
                    $removed = $true
                    break
                } catch {
                    Stop-TargetCollector -Root $TargetRoot -Task $TaskName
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
