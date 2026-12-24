#requires -Version 5.1
<#
    Packages the HwCollector 1.1 MSI (or the single-file setup bundle) into a
    Microsoft Intune Win32 app package (.intunewin) with IntuneWinAppUtil.exe.

    Prerequisites:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_dotnet.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_msi.ps1
      tools\downloads\IntuneWinAppUtil.exe (pinned in tools\checksums.sha256)

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_intune.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_intune.ps1 -Package dist\HwCollector-Setup-1.1.0.exe

    Output:
      dist\HwCollector-1.1.0-x64.intunewin        (for the MSI, default)
      dist\HwCollector-Setup-1.1.0.intunewin      (for the setup bundle)

    Intune Win32 app settings for the MSI package:
      Install command:    msiexec /i "HwCollector-1.1.0-x64.msi" /qn
      Uninstall command:  msiexec /x "{EA1A75FC-F6E7-315E-AC71-A341352B8C32}" /qn
      Install behavior:   System
      Detection rule:     Registry HKLM\SOFTWARE\HwCollector\Install, value
                          Version (String) equals 1.1.0 (or MSI product code)
      Return codes:       0, 3010, 1641 success

    The ProductCode is derived from the version (tests\msi_common.ps1,
    Get-HwMsiProductCode); the same value is printed by tests\build_msi.ps1 and
    embedded in the Detection.xml of the .intunewin package.

    SCCM can import the same MSI as a Windows Installer deployment type
    (detection: HKLM\SOFTWARE\HwCollector\Install\Version = 1.1.0); the setup
    bundle can be used as a Script Installer deployment type with the same
    detection rule and "HwCollector-Setup-1.1.0.exe -Quiet -NoPause" as the
    install command.
#>
[CmdletBinding()]
param(
    [string]$Package,
    [string]$Version = '1.1.0',
    [string]$OutputDir,
    [string]$IntuneToolPath,
    [switch]$SkipToolHashCheck
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

. (Join-Path $PSScriptRoot 'msi_common.ps1')
$productCode = Get-HwMsiProductCode -Version $Version

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = Join-Path $root 'dist' }
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
if ([string]::IsNullOrWhiteSpace($Package)) {
    $Package = Join-Path $root ('dist\HwCollector-' + $Version + '-x64.msi')
}
if (-not [IO.Path]::IsPathRooted($Package)) {
    $Package = Join-Path $root $Package
}
$Package = [IO.Path]::GetFullPath($Package)
if (-not (Test-Path -LiteralPath $Package -PathType Leaf)) {
    throw "Input package not found: $Package. Build it first (tests\build_dotnet.ps1, tests\build_msi.ps1)."
}
if ([string]::IsNullOrWhiteSpace($IntuneToolPath)) {
    $IntuneToolPath = Join-Path $root 'tools\downloads\IntuneWinAppUtil.exe'
}
if (-not (Test-Path -LiteralPath $IntuneToolPath -PathType Leaf)) {
    throw "IntuneWinAppUtil.exe not found: $IntuneToolPath (download Microsoft-Win32-Content-Prep-Tool)."
}

if (-not $SkipToolHashCheck) {
    $manifestPath = Join-Path $root 'tools\checksums.sha256'
    $expected = $null
    foreach ($line in Get-Content -LiteralPath $manifestPath -Encoding ASCII) {
        if ($line -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
            if ($Matches[2].Trim().Replace('\', '/') -ieq 'tools/downloads/IntuneWinAppUtil.exe') {
                $expected = $Matches[1].ToUpperInvariant()
                break
            }
        }
    }
    if (-not $expected) {
        throw "No checksum manifest entry for tools/downloads/IntuneWinAppUtil.exe in $manifestPath."
    }
    $actual = (Get-FileHash -LiteralPath $IntuneToolPath -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
    if ($actual -ne $expected) {
        throw ("IntuneWinAppUtil.exe SHA256 mismatch: expected {0}, got {1}" -f $expected, $actual)
    }
    Write-Host 'SHA256 OK: tools/downloads/IntuneWinAppUtil.exe'
}

if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
}

$packageName = [IO.Path]::GetFileName($Package)
$packageBase = [IO.Path]::GetFileNameWithoutExtension($Package)
$intuneName = $packageBase + '.intunewin'
if ([string]::IsNullOrWhiteSpace($env:ProgramData)) {
    throw 'ProgramData is not set; cannot determine an ASCII staging directory for IntuneWinAppUtil.exe.'
}
# IntuneWinAppUtil.exe fails with UnauthorizedAccessException when the catalog
# path contains non-ASCII characters (the repository path has Cyrillic), so
# stage the input and build the output under an ASCII directory outside the repo.
$workDir = Join-Path $env:ProgramData 'hwcollector-intune-work'
if ($workDir -match '[^\x20-\x7E]') {
    throw ("ASCII staging path required for IntuneWinAppUtil.exe, got: {0}" -f $workDir)
}
$stageDir = Join-Path $workDir 'src'
$outTmpDir = Join-Path $workDir 'out'

# The catalog folder must contain only the setup file, otherwise every extra
# file ends up inside the .intunewin package.
foreach ($directory in @($stageDir, $outTmpDir)) {
    if (Test-Path -LiteralPath $directory) {
        Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Force -Path $directory | Out-Null
}
Copy-Item -LiteralPath $Package -Destination (Join-Path $stageDir $packageName) -Force

Write-Host ("Packaging {0} -> {1}" -f $packageName, (Join-Path $OutputDir $intuneName))
# IntuneWinAppUtil.exe also misbehaves when launched from a non-ASCII path, so
# run a copy placed in the ASCII work directory. Do not pass -q: it exits 0
# without a package when something goes wrong.
$localTool = Join-Path $workDir 'IntuneWinAppUtil.exe'
Copy-Item -LiteralPath $IntuneToolPath -Destination $localTool -Force
Push-Location $workDir
try {
    & $localTool -c $stageDir -s $packageName -o $outTmpDir 2>&1 | ForEach-Object { Write-Host $_ }
    $toolExit = $LASTEXITCODE
} finally {
    Pop-Location
}
if ($toolExit -ne 0) {
    throw ("IntuneWinAppUtil.exe failed with exit code {0}" -f $toolExit)
}

$produced = @(Get-ChildItem -LiteralPath $outTmpDir -File -Filter '*.intunewin' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending)
if ($produced.Count -eq 0) {
    throw ("IntuneWinAppUtil.exe produced no .intunewin file in {0}" -f $outTmpDir)
}

$destination = Join-Path $OutputDir $intuneName
Copy-Item -LiteralPath $produced[0].FullName -Destination $destination -Force
$hash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
Write-Host ''
Write-Host ("Intune package ready: {0}" -f $destination)
Write-Host ("  size   : {0:N0} bytes" -f (Get-Item -LiteralPath $destination).Length)
Write-Host ("  sha256 : {0}" -f $hash)
Write-Host ''
Write-Host 'Intune Win32 app (for the MSI package):'
Write-Host ("  Install command   : msiexec /i `"{0}`" /qn" -f $packageName)
Write-Host ("  Uninstall command : msiexec /x `"{{{0}}}`" /qn" -f $productCode)
Write-Host '  Install behavior  : System'
Write-Host ('  Detection rule    : Registry HKLM\SOFTWARE\HwCollector\Install, Version (String) = ' + $Version)
Write-Host 'SCCM: import the MSI directly (Windows Installer deployment type, same detection rule).'
