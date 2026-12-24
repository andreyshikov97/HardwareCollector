#requires -Version 5.1
<#
    Builds the HwCollector 1.1 MSI package with the WiX Toolset 5.0.2 SDK.

    The MSI packages the same payload that tests\build_dotnet.ps1 produces in
    dist\, so that script must be run first:

      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_dotnet.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_msi.ps1

    Output:
      dist\HwCollector-1.1.0-x64.msi

    The MSI installs the files into C:\ProgramData\HWCollector (override with
    TARGETROOT=...) and delegates service registration, configuration merge,
    PawnIO, smartctl, Zabbix UserParameters and the firewall rule to the bundled
    hwcollector-setup.exe custom actions. See src\wix\HwCollector.Msi\Package.wxs.
#>
[CmdletBinding()]
param(
    [string]$OutputDir,
    [string]$DotnetPath,
    [string]$Version = '1.1.0',
    [string]$ProductCode,
    [string]$DistDir,
    [switch]$SkipDistCheck
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = Join-Path $root 'dist' }
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
if ([string]::IsNullOrWhiteSpace($DistDir)) { $DistDir = Join-Path $root 'dist' }
$DistDir = [IO.Path]::GetFullPath($DistDir)
$wixProject = Join-Path $root 'src\wix\HwCollector.Msi\HwCollector.Msi.wixproj'
$msiName = 'HwCollector-' + $Version + '-x64.msi'

if (-not (Test-Path -LiteralPath $wixProject -PathType Leaf)) {
    throw "WiX project not found: $wixProject"
}

if ([string]::IsNullOrWhiteSpace($DotnetPath)) {
    $candidate = Join-Path $env:USERPROFILE '.dotnet\dotnet.exe'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $DotnetPath = $candidate }
    else {
        $command = Get-Command 'dotnet.exe' -ErrorAction SilentlyContinue
        if ($command) { $DotnetPath = $command.Source }
    }
}
if ([string]::IsNullOrWhiteSpace($DotnetPath) -or -not (Test-Path -LiteralPath $DotnetPath -PathType Leaf)) {
    throw 'dotnet.exe not found. Install the .NET 10 SDK or pass -DotnetPath.'
}

if (-not $SkipDistCheck) {
    $required = @(
        'hwcollector.exe',
        'hwcollector-service.exe',
        'hwcollector-setup.exe',
        'lib\LibreHardwareMonitorLib.dll',
        'tools\smartctl\smartctl.exe',
        'tools\pawnio\PawnIO_setup.exe',
        'zabbix_template_hwcollector_state.yaml',
        'zabbix_template_hwcollector_inventory.yaml',
        'zabbix_template_hwcollector_state_7.0.yaml',
        'zabbix_template_hwcollector_inventory_7.0.yaml',
        'zabbix_template_hwcollector_state_7.4.yaml',
        'zabbix_template_hwcollector_inventory_7.4.yaml'
    )
    $missing = New-Object System.Collections.ArrayList
    foreach ($relative in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $DistDir $relative) -PathType Leaf)) {
            [void]$missing.Add($relative)
        }
    }
    if ($missing.Count -gt 0) {
        throw ("HwCollector distribution is incomplete in {0}. Run tests\build_dotnet.ps1 first. Missing: {1}" -f $DistDir, ($missing -join ', '))
    }
}

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
}

. (Join-Path $PSScriptRoot 'msi_common.ps1')
if ([string]::IsNullOrWhiteSpace($ProductCode)) {
    $ProductCode = Get-HwMsiProductCode -Version $Version
}

# WiX incremental builds reuse obj\ even when ProductVersion/ProductCode
# change (the generated MSI name changes, MSBuild then copies a missing file),
# so always start from a clean intermediate directory.
foreach ($stale in @('obj', 'bin')) {
    $stalePath = Join-Path (Split-Path -Parent $wixProject) $stale
    if (Test-Path -LiteralPath $stalePath) {
        Remove-Item -LiteralPath $stalePath -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ("Building {0} (WiX 5.0.2) from {1}" -f $msiName, $DistDir)
Write-Host ("  ProductCode : {{{0}}}" -f $ProductCode)
& $DotnetPath build $wixProject -c Release --nologo `
    "-p:ProductVersion=$Version" `
    "-p:ProductCode=$ProductCode" `
    "-p:DistDir=$DistDir"
if ($LASTEXITCODE -ne 0) {
    throw ("WiX build failed with exit code {0}" -f $LASTEXITCODE)
}

$built = @(Get-ChildItem -LiteralPath (Join-Path $root 'src\wix\HwCollector.Msi') -Recurse -File -Filter '*.msi' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending)
if ($built.Count -eq 0) {
    throw 'WiX build produced no MSI.'
}
$msi = $built[0]
$destination = Join-Path $OutputDir $msiName
Copy-Item -LiteralPath $msi.FullName -Destination $destination -Force
$hash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
Write-Host ''
Write-Host ("MSI ready: {0}" -f $destination)
Write-Host ("  size   : {0:N0} bytes" -f (Get-Item -LiteralPath $destination).Length)
Write-Host ("  sha256 : {0}" -f $hash)
Write-Host ''
Write-Host 'Silent install/upgrade:'
Write-Host ("  msiexec /i `"{0}`" /qn" -f $destination)
Write-Host 'Silent install with 1.0.3-compatible options:'
Write-Host ("  msiexec /i `"{0}`" /qn STATEINTERVALMINUTES=15 INVENTORYINTERVALHOURS=12 STARTUPDELAYSECONDS=3 SKIPPAWNIO=0 SKIPSMARTCTL=0" -f $destination)
Write-Host 'Silent uninstall (data directory kept):'
Write-Host ("  msiexec /x `"{0}`" /qn" -f $destination)
Write-Host 'Silent uninstall with data removal:'
Write-Host ("  msiexec /x `"{0}`" /qn REMOVEDATA=1" -f $destination)
