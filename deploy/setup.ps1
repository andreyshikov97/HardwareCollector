#requires -Version 5.1
<#
    HwCollector 1.0.3 setup bootstrap.
    The distribution payload (payload.zip) is embedded by tests\build_exe.ps1 and
    extracted by ps2exe to %TEMP%\HwCollectorSetup\payload.zip at startup.
    The script unpacks it and runs install.exe (or uninstall.exe with -Uninstall).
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
    [switch]$Uninstall,
    [switch]$RemoveData,
    [switch]$Quiet,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'

function Write-SetupStep {
    param([string]$Message)
    if (-not $Quiet) { Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Message) }
}

$exitCode = 1
$setupDir = Join-Path $env:TEMP 'HwCollectorSetup'

try {
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator privileges are required. Run HwCollector-Setup as Administrator.'
    }

    $selfPath = $MyInvocation.MyCommand.Path
    if ([string]::IsNullOrWhiteSpace($selfPath)) {
        try { $selfPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $selfPath = $null }
    }
    $zipPath = Join-Path $setupDir 'payload.zip'
    if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
        $selfDir = if ($selfPath) { Split-Path -Parent $selfPath } else { (Get-Location).Path }
        $fallback = Join-Path $selfDir 'payload.zip'
        if (Test-Path -LiteralPath $fallback -PathType Leaf) { $zipPath = $fallback }
        else { throw "Setup payload not found: $zipPath" }
    }

    Write-SetupStep 'Unpacking HwCollector 1.0.3 payload...'
    $pkgDir = Join-Path $setupDir 'pkg'
    if (Test-Path -LiteralPath $pkgDir) { Remove-Item -LiteralPath $pkgDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
    Expand-Archive -LiteralPath $zipPath -DestinationPath $pkgDir -Force

    $actionName = if ($Uninstall) { 'uninstall.exe' } else { 'install.exe' }
    $actionExe = Join-Path $pkgDir $actionName
    if (-not (Test-Path -LiteralPath $actionExe -PathType Leaf)) {
        throw "Required executable not found in payload: $actionExe"
    }

    $actionArgs = @(
        '-TargetRoot', $TargetRoot,
        '-ServiceName', $ServiceName,
        '-LegacyTaskName', $LegacyTaskName,
        '-AgentServiceName', $AgentServiceName,
        '-AgentConfDir', $AgentConfDir
    )
    if ($Uninstall) {
        if ($RemoveData) { $actionArgs += '-RemoveData' }
    } else {
        $actionArgs += @(
            '-StateIntervalMinutes', [string]$StateIntervalMinutes,
            '-InventoryIntervalHours', [string]$InventoryIntervalHours,
            '-StartupDelaySeconds', [string]$StartupDelaySeconds
        )
        if ($SkipAgent) { $actionArgs += '-SkipAgent' }
        if ($SkipPawnIO) { $actionArgs += '-SkipPawnIO' }
        if ($SkipSmartCtl) { $actionArgs += '-SkipSmartCtl' }
        if ($SkipServiceStart) { $actionArgs += '-SkipServiceStart' }
    }
    if ($Quiet) { $actionArgs += '-Quiet' }

    if ($Uninstall) { Write-SetupStep 'Uninstalling HwCollector...' }
    $LASTEXITCODE = 0
    & $actionExe @actionArgs
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }

    if ($code -eq 0) {
        $exitCode = 0
        if ($Uninstall) { Write-SetupStep 'Uninstall completed successfully.' }
        else { Write-SetupStep 'Setup completed successfully.' }
        try { Remove-Item -LiteralPath $setupDir -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    } else {
        $exitCode = [int]$code
        Write-Host ("Setup failed with exit code {0}. Files kept at {1} for diagnostics." -f $code, $setupDir)
    }
} catch {
    $exitCode = 1
    Write-Host ("Setup error: " + $_.Exception.Message)
}

if (-not $Quiet -and -not $NoPause) {
    Write-Host ''
    try { Read-Host 'Press Enter to exit' | Out-Null } catch { }
}
exit $exitCode
