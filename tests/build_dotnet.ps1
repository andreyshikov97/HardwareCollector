#requires -Version 5.1
<#
    Builds the HwCollector 1.1 (.NET 10) distribution payload.

    Output (dist\ by default):
      hwcollector.exe           - self-contained collector (single-file .NET 10)
      hwcollector-service.exe   - self-contained Windows service host (single-file .NET 10)
      config\hwcollector.json   - default configuration
      lib\*.dll                 - LibreHardwareMonitor runtime for .NET 10
      tools\smartctl\smartctl.exe
      tools\pawnio\PawnIO_setup.exe
      zabbix_template_hwcollector_*.yaml

    The layout matches the 1.0.3 dist\ payload so the golden capture scripts and the
    existing installer contract keep working.

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_dotnet.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_dotnet.ps1 -TestCollector
#>
[CmdletBinding()]
param(
    [string]$OutputDir,
    [string]$DotnetPath,
    [string]$Runtime = 'win-x64',
    [switch]$FrameworkDependent,
    [switch]$TestCollector
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = Join-Path $root 'dist' }
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
$buildDir = Join-Path $root 'build'
$defaultDist = [IO.Path]::GetFullPath((Join-Path $root 'dist'))
$publishDir = Join-Path $buildDir 'publish'
$shortVersion = '1.1.0'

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

# Third-party binaries must match tools\checksums.sha256 before they are
# bundled (same policy as tests\build_exe.ps1).
$checksumFile = Join-Path $root 'tools\checksums.sha256'
if (-not (Test-Path -LiteralPath $checksumFile -PathType Leaf)) {
    throw "Checksum manifest not found: $checksumFile"
}
$script:ExpectedSha256 = @{}
foreach ($line in Get-Content -LiteralPath $checksumFile -Encoding ASCII) {
    if ($line -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
        $script:ExpectedSha256[$Matches[2].Trim().Replace('\', '/')] = $Matches[1].ToUpperInvariant()
    }
}

function Assert-ExpectedSha256 {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ManifestPath
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File for checksum verification not found: $Path"
    }
    $expected = $script:ExpectedSha256[$ManifestPath]
    if (-not $expected) {
        throw "No checksum manifest entry for '$ManifestPath' ($Path)."
    }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
    if ($actual -ne $expected) {
        throw ("SHA256 mismatch for {0}: expected {1}, got {2} ({3})" -f $ManifestPath, $expected, $actual, $Path)
    }
    Write-Host ("SHA256 OK: {0}" -f $ManifestPath)
}

foreach ($directory in @($buildDir, $OutputDir)) {
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}

# Rebuild the default distribution directory from scratch. A custom -OutputDir
# is never wiped; files there are overwritten in place.
if ($OutputDir.TrimEnd('\') -ieq $defaultDist.TrimEnd('\')) {
    Get-ChildItem -LiteralPath $OutputDir -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
if (Test-Path -LiteralPath $publishDir) {
    Remove-Item -LiteralPath $publishDir -Recurse -Force -ErrorAction SilentlyContinue
}

function Invoke-DotnetPublish {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Output
    )
    if (Test-Path -LiteralPath $Output) {
        Remove-Item -LiteralPath $Output -Recurse -Force -ErrorAction SilentlyContinue
    }
    $arguments = @('publish', $Project, '-c', 'Release', '-r', $Runtime, '--nologo')
    if ($FrameworkDependent) {
        $arguments += @('--self-contained', 'false')
    } else {
        $arguments += @(
            '--self-contained', 'true',
            '-p:PublishSingleFile=true',
            '-p:IncludeNativeLibrariesForSelfExtract=true',
            '-p:EnableCompressionInSingleFile=true',
            '-p:DebugType=None',
            '-p:DebugSymbols=false'
        )
    }
    $arguments += @('-o', $Output)
    Write-Host ("Publishing {0} -> {1}" -f (Split-Path -Leaf $Project), $Output)
    & $DotnetPath @arguments
    if ($LASTEXITCODE -ne 0) {
        throw ("dotnet publish failed with exit code {0}: {1}" -f $LASTEXITCODE, $Project)
    }
}

# ---------------------------------------------------------------------------
# 1. Publish the collector and the service host.
# ---------------------------------------------------------------------------
$cliPublish = Join-Path $publishDir 'cli'
Invoke-DotnetPublish -Project (Join-Path $root 'src\dotnet\HwCollector.Cli\HwCollector.Cli.csproj') -Output $cliPublish
$svcPublish = Join-Path $publishDir 'service'
Invoke-DotnetPublish -Project (Join-Path $root 'src\dotnet\HwCollector.Service\HwCollector.Service.csproj') -Output $svcPublish

if (-not (Test-Path -LiteralPath (Join-Path $cliPublish 'hwcollector.exe') -PathType Leaf)) {
    throw "Published collector not found: $cliPublish\hwcollector.exe"
}
if (-not (Test-Path -LiteralPath (Join-Path $svcPublish 'hwcollector-service.exe') -PathType Leaf)) {
    throw "Published service host not found: $svcPublish\hwcollector-service.exe"
}

if ($FrameworkDependent) {
    # Framework-dependent build: the exe needs its sibling .dll/.json files.
    foreach ($file in @(Get-ChildItem -LiteralPath $cliPublish -File)) {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $OutputDir $file.Name) -Force
    }
    foreach ($file in @(Get-ChildItem -LiteralPath $svcPublish -File)) {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $OutputDir $file.Name) -Force
    }
} else {
    # Self-contained single-file build: only the two executables at the root.
    Copy-Item -LiteralPath (Join-Path $cliPublish 'hwcollector.exe') -Destination (Join-Path $OutputDir 'hwcollector.exe') -Force
    Copy-Item -LiteralPath (Join-Path $svcPublish 'hwcollector-service.exe') -Destination (Join-Path $OutputDir 'hwcollector-service.exe') -Force
}
$collectorExe = Join-Path $OutputDir 'hwcollector.exe'

# ---------------------------------------------------------------------------
# 2. Stage config, LHM runtime and helper tools.
# ---------------------------------------------------------------------------
foreach ($relative in @('config', 'lib', 'tools\smartctl', 'tools\pawnio')) {
    $directory = Join-Path $OutputDir $relative
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}
Copy-Item -LiteralPath (Join-Path $root 'config\hwcollector.json') -Destination (Join-Path $OutputDir 'config\hwcollector.json') -Force

$lhmSource = Join-Path $root 'tools\lhm-runtime-net10'
if (-not (Test-Path -LiteralPath (Join-Path $lhmSource 'LibreHardwareMonitorLib.dll') -PathType Leaf)) {
    throw "LibreHardwareMonitor .NET 10 runtime not found at $lhmSource"
}
$lhmDlls = @(Get-ChildItem -LiteralPath $lhmSource -Filter '*.dll' -File | Sort-Object Name)
if ($lhmDlls.Count -eq 0) { throw "No DLLs found in LibreHardwareMonitor runtime: $lhmSource" }
foreach ($dll in $lhmDlls) {
    Assert-ExpectedSha256 -Path $dll.FullName -ManifestPath ('tools/lhm-runtime-net10/' + $dll.Name)
    Copy-Item -LiteralPath $dll.FullName -Destination (Join-Path $OutputDir ('lib\' + $dll.Name)) -Force
}

$smartctlSource = Join-Path $root 'tools\smartctl\smartctl.exe'
if (Test-Path -LiteralPath $smartctlSource -PathType Leaf) {
    Assert-ExpectedSha256 -Path $smartctlSource -ManifestPath 'tools/smartctl/smartctl.exe'
    Copy-Item -LiteralPath $smartctlSource -Destination (Join-Path $OutputDir 'tools\smartctl\smartctl.exe') -Force
} else {
    Write-Warning 'smartctl.exe not found; the payload will rely on native SMART providers.'
}

$pawnioSource = Join-Path $root 'tools\pawnio\PawnIO_setup.exe'
if (Test-Path -LiteralPath $pawnioSource -PathType Leaf) {
    Assert-ExpectedSha256 -Path $pawnioSource -ManifestPath 'tools/pawnio/PawnIO_setup.exe'
    Copy-Item -LiteralPath $pawnioSource -Destination (Join-Path $OutputDir 'tools\pawnio\PawnIO_setup.exe') -Force
} else {
    Write-Warning 'PawnIO_setup.exe not found; LHM SuperIO sensors (fans, CMOS) may stay empty.'
}

$templateNames = @(
    'zabbix_template_hwcollector_state.yaml',
    'zabbix_template_hwcollector_inventory.yaml',
    'zabbix_template_hwcollector_state_7.0.yaml',
    'zabbix_template_hwcollector_inventory_7.0.yaml',
    'zabbix_template_hwcollector_state_7.4.yaml',
    'zabbix_template_hwcollector_inventory_7.4.yaml'
)
foreach ($name in $templateNames) {
    $source = Join-Path $root ('deploy\' + $name)
    if (Test-Path -LiteralPath $source -PathType Leaf) {
        Copy-Item -LiteralPath $source -Destination (Join-Path $OutputDir $name) -Force
    } else {
        Write-Warning ("Zabbix template not found (skipped): " + $name)
    }
}

# ---------------------------------------------------------------------------
# 3. Optional smoke test of the published collector.
# ---------------------------------------------------------------------------
if ($TestCollector) {
    Write-Host 'Running .NET collector smoke test (State + Inventory + getters)...'
    $smokeRoot = Join-Path $env:ProgramData 'hwcollector-dotnet-smoke'
    if (Test-Path -LiteralPath $smokeRoot) { Remove-Item -LiteralPath $smokeRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $smokeRoot 'config'),(Join-Path $smokeRoot 'lib') | Out-Null
    try {
        foreach ($file in @(Get-ChildItem -LiteralPath $OutputDir -File)) {
            if ($file.Name -like 'zabbix_template_*') { continue }
            Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $smokeRoot $file.Name) -Force
        }
        Copy-Item -Path (Join-Path $OutputDir 'lib\*.dll') -Destination (Join-Path $smokeRoot 'lib') -Force
        $smokeConfigPath = Join-Path $smokeRoot 'config\hwcollector.json'
        Copy-Item -LiteralPath (Join-Path $OutputDir 'config\hwcollector.json') -Destination $smokeConfigPath -Force
        $smokeConfig = Get-Content -LiteralPath $smokeConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $smokeConfig.LhmLibraryPath = Join-Path $smokeRoot 'lib\LibreHardwareMonitorLib.dll'
        [IO.File]::WriteAllText($smokeConfigPath, ($smokeConfig | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))
        $smokeExe = Join-Path $smokeRoot 'hwcollector.exe'
        $previousDotnetRoot = $env:DOTNET_ROOT
        if ($FrameworkDependent) { $env:DOTNET_ROOT = Split-Path -Parent $DotnetPath }
        Push-Location $smokeRoot
        try {
            & $smokeExe -Mode State -NoLog 2>&1 | Out-Null
            & $smokeExe -Mode Inventory -NoLog 2>&1 | Out-Null
            $stateRaw = (& $smokeExe -Mode GetState -NoLog 2>&1) -join "`n"
            $inventoryRaw = (& $smokeExe -Mode GetInventory -NoLog 2>&1) -join "`n"
        } finally {
            Pop-Location
            $env:DOTNET_ROOT = $previousDotnetRoot
        }
        [IO.File]::WriteAllText((Join-Path $buildDir 'smoke_dotnet_state.json'), $stateRaw, (New-Object Text.UTF8Encoding($false)))
        [IO.File]::WriteAllText((Join-Path $buildDir 'smoke_dotnet_inventory.json'), $inventoryRaw, (New-Object Text.UTF8Encoding($false)))
        if ($stateRaw -notmatch '"schema"\s*:\s*2' -or $stateRaw -notmatch '"mode"\s*:\s*"State"' -or $stateRaw -notmatch '"storage_map"\s*:\s*\{' -or $stateRaw -notmatch '"issues"\s*:\s*\[' -or $stateRaw -notmatch '"volumes"\s*:\s*\[' -or $stateRaw -match '"serial_number"\s*:\s*"[^"]' -or $stateRaw -match '"config_hash"') {
            throw ('Collector smoke test failed (state): ' + $stateRaw.Substring(0, [Math]::Min(400, $stateRaw.Length)))
        }
        if ($inventoryRaw -notmatch '"schema"\s*:\s*2' -or $inventoryRaw -notmatch '"mode"\s*:\s*"Inventory"' -or $inventoryRaw -notmatch '"config_hash"' -or $inventoryRaw -notmatch '"part_number"' -or $inventoryRaw -notmatch '"storage_hash"' -or $inventoryRaw -notmatch '"volumes"\s*:\s*\[') {
            throw ('Collector smoke test failed (inventory): ' + $inventoryRaw.Substring(0, [Math]::Min(400, $inventoryRaw.Length)))
        }
        Write-Host ("  OK: state JSON {0:N0} chars, inventory JSON {1:N0} chars" -f $stateRaw.Length, $inventoryRaw.Length)
    } finally {
        Remove-Item -LiteralPath $smokeRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ''
Write-Host ("HwCollector {0} .NET distribution ready:" -f $shortVersion)
Get-ChildItem -LiteralPath $OutputDir -Recurse -File | Sort-Object FullName | ForEach-Object {
    Write-Host ("  {0,-55} {1,12:N0}" -f $_.FullName.Substring($OutputDir.Length + 1), $_.Length)
}
