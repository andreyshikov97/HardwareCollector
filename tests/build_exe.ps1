#requires -Version 5.1
<#
    Builds compiled HwCollector artifacts with ps2exe.

    Output (dist\ by default):
      hwcollector.exe           - self-contained collector (all lib scripts merged)
      hwcollector-service.exe   - Windows service host (no Task Scheduler)
      install.exe               - installer
      uninstall.exe             - uninstaller
      config\hwcollector.json   - configuration
      lib\*.dll                 - LibreHardwareMonitor runtime
      zabbix_template_hwcollector_state.yaml      - state template (15m)
      zabbix_template_hwcollector_inventory.yaml  - inventory/parts template (12h)

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_exe.ps1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\build_exe.ps1 -TestCollector
#>
[CmdletBinding()]
param(
    [string]$OutputDir,
    [switch]$SkipInstallers,
    [switch]$TestCollector
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = Join-Path $root 'dist' }
$buildDir = Join-Path $root 'build'
$defaultDist = Join-Path $root 'dist'
$version = '1.0.3.0'
$shortVersion = '1.0.3'

# Third-party binaries must match tools\checksums.sha256 before they are
# bundled. The manifest covers the downloaded distributions, PawnIO setup,
# smartctl.exe and the LibreHardwareMonitor runtime DLLs.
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

if (-not (Get-Module -ListAvailable ps2exe)) {
    throw 'The ps2exe module is required. Install-Module ps2exe -Scope CurrentUser.'
}
Import-Module ps2exe -Force

foreach ($directory in @($buildDir, $OutputDir)) {
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}

# Rebuild the default distribution directory from scratch. A custom -OutputDir
# is never wiped; files there are overwritten in place.
if ($OutputDir -eq $defaultDist) {
    Get-ChildItem -LiteralPath $OutputDir -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

function Invoke-HwCompile {
    param(
        [Parameter(Mandatory = $true)][string]$InputFile,
        [Parameter(Mandatory = $true)][string]$OutputFile,
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$Description = '',
        [hashtable]$EmbedFiles = @{},
        [switch]$RequireAdmin
    )
    if (Test-Path -LiteralPath $OutputFile) { Remove-Item -LiteralPath $OutputFile -Force }
    Write-Host ("Compiling {0} -> {1}" -f (Split-Path -Leaf $InputFile), $OutputFile)
    $compileArgs = @{
        inputFile    = $InputFile
        outputFile   = $OutputFile
        x64          = $true
        noConfigFile = $true
        title        = $Title
        description  = $Description
        company      = 'Andrey Shikov'
        copyright    = 'Andrey Shikov'
        product      = 'HwCollector'
        version      = $version
    }
    if ($EmbedFiles.Count -gt 0) { $compileArgs['embedFiles'] = $EmbedFiles }
    if ($RequireAdmin) { $compileArgs['requireAdmin'] = $true }
    Invoke-PS2EXE @compileArgs | Out-Host
    if (-not (Test-Path -LiteralPath $OutputFile)) { throw "Compilation failed: $OutputFile" }
    $size = (Get-Item -LiteralPath $OutputFile).Length
    Write-Host ("  OK: {0:N0} bytes" -f $size)
}

# ---------------------------------------------------------------------------
# 1. Merge the collector and its libraries into one script, then compile it.
# ---------------------------------------------------------------------------
$mainPath = Join-Path $root 'src\HwCollector.ps1'
$main = [IO.File]::ReadAllText($mainPath, [Text.Encoding]::UTF8)

$startMarker = '$scriptPath = $MyInvocation.MyCommand.Path'
$start = $main.IndexOf($startMarker, [StringComparison]::Ordinal)
if ($start -lt 0) { throw 'Cannot find the script-root block in HwCollector.ps1.' }

$endMarker = ". (Join-Path `$scriptRoot 'lib\Profiles.ps1')"
$end = $main.IndexOf($endMarker, [StringComparison]::Ordinal)
if ($end -lt 0) { throw 'Cannot find the last dot-source line in HwCollector.ps1.' }
$end = $main.IndexOf("`n", $end)
if ($end -lt 0) { $end = $main.Length } else { $end++ }

$runtimeBlock = @'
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
'@

$libNames = @('Common.ps1', 'Smbios.ps1', 'Sensors.Lhm.ps1', 'Smart.ps1', 'Providers.ps1', 'Profiles.ps1')
$libBuilder = New-Object System.Text.StringBuilder
foreach ($libName in $libNames) {
    $libPath = Join-Path $root ("src\lib\{0}" -f $libName)
    if (-not (Test-Path -LiteralPath $libPath)) { throw "Library not found: $libPath" }
    $libText = [IO.File]::ReadAllText($libPath, [Text.Encoding]::UTF8)
    # #requires is valid only once at the top of the merged script.
    $libText = [regex]::Replace($libText, '(?m)^#requires[^\r\n]*\r?\n?', '')
    [void]$libBuilder.AppendLine(('# ---- src\lib\{0} ----' -f $libName))
    [void]$libBuilder.AppendLine($libText)
}

$merged = $main.Substring(0, $start) + $runtimeBlock + "`r`n" + $libBuilder.ToString() + "`r`n" + $main.Substring($end)
$mergedPath = Join-Path $buildDir 'hwcollector.merged.ps1'
[IO.File]::WriteAllText($mergedPath, $merged, (New-Object Text.UTF8Encoding($false)))

$tokens = $null
$parseErrors = $null
[System.Management.Automation.Language.Parser]::ParseFile($mergedPath, [ref]$tokens, [ref]$parseErrors) | Out-Null
if ($parseErrors.Count -gt 0) {
    $parseErrors | ForEach-Object { Write-Host ("  {0} (line {1})" -f $_.Message, $_.Extent.StartLineNumber) }
    throw 'Merged collector has syntax errors.'
}
Write-Host ("Merged collector: {0:N0} bytes, syntax OK" -f (Get-Item -LiteralPath $mergedPath).Length)

$collectorExe = Join-Path $OutputDir 'hwcollector.exe'
Invoke-HwCompile -InputFile $mergedPath -OutputFile $collectorExe -Title 'HwCollector' `
    -Description 'Windows hardware metrics collector for Zabbix (state every 15 min, inventory twice a day).'

# ---------------------------------------------------------------------------
# 1b. Compile the Windows service host (C# / .NET Framework 4.x, no external deps).
# ---------------------------------------------------------------------------
$serviceSource = Join-Path $root 'src\service\HwCollectorService.cs'
$serviceExe = Join-Path $OutputDir 'hwcollector-service.exe'
if (-not (Test-Path -LiteralPath $serviceSource)) { throw "Service source not found: $serviceSource" }
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw "C# compiler not found: $csc" }
Write-Host ("Compiling HwCollectorService.cs -> {0}" -f $serviceExe)
$cscArgs = '/nologo /target:exe /platform:x64 /optimize+ /out:"{0}" /reference:System.ServiceProcess.dll /reference:System.Web.Extensions.dll "{1}"' -f $serviceExe, $serviceSource
$cscProcess = Start-Process -FilePath $csc -ArgumentList $cscArgs -Wait -PassThru -NoNewWindow
if ($cscProcess.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $serviceExe)) {
    throw ("Service host compilation failed with exit code {0}." -f $cscProcess.ExitCode)
}
Write-Host ("  OK: {0:N0} bytes" -f (Get-Item -LiteralPath $serviceExe).Length)

# ---------------------------------------------------------------------------
# 2. Stage the distribution payload.
# ---------------------------------------------------------------------------
$configTarget = Join-Path $OutputDir 'config'
$libTarget = Join-Path $OutputDir 'lib'
foreach ($directory in @($configTarget, $libTarget)) {
    if (-not (Test-Path -LiteralPath $directory)) { New-Item -ItemType Directory -Force -Path $directory | Out-Null }
}
Copy-Item -LiteralPath (Join-Path $root 'config\hwcollector.json') -Destination (Join-Path $configTarget 'hwcollector.json') -Force

$lhmSource = Join-Path $root 'tools\lhm-runtime'
if (-not (Test-Path -LiteralPath (Join-Path $lhmSource 'LibreHardwareMonitorLib.dll'))) {
    throw "LibreHardwareMonitor runtime not found at $lhmSource"
}
$lhmDlls = @(Get-ChildItem -LiteralPath $lhmSource -Filter '*.dll' -File | Sort-Object Name)
if ($lhmDlls.Count -eq 0) { throw "No DLLs found in LibreHardwareMonitor runtime: $lhmSource" }
foreach ($dll in $lhmDlls) {
    Assert-ExpectedSha256 -Path $dll.FullName -ManifestPath ('tools/lhm-runtime/' + $dll.Name)
    Copy-Item -LiteralPath $dll.FullName -Destination (Join-Path $libTarget $dll.Name) -Force
}

# Bundled helper tools (1.0.3):
#   tools\smartctl\smartctl.exe   - smartmontools 7.5 full ATA/NVMe SMART;
#   tools\pawnio\PawnIO_setup.exe - signed PawnIO driver installer, required
#                                   by LibreHardwareMonitor for SuperIO sensors
#                                   (fans, CMOS battery, +12V/+5V).
$smartctlTarget = Join-Path $OutputDir 'tools\smartctl'
$pawnioTarget = Join-Path $OutputDir 'tools\pawnio'
foreach ($directory in @($smartctlTarget, $pawnioTarget)) {
    if (-not (Test-Path -LiteralPath $directory)) { New-Item -ItemType Directory -Force -Path $directory | Out-Null }
}

$smartctlSource = $null
foreach ($candidate in @(
    (Join-Path $root 'tools\smartctl\smartctl.exe'),
    (Join-Path $root 'tools\downloads\smartctl.exe'),
    'C:\ProgramData\smtools\bin\smartctl.exe',
    'C:\Program Files\smartmontools\bin\smartctl.exe',
    'C:\Program Files (x86)\smartmontools\bin\smartctl.exe'
)) {
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $smartctlSource = (Get-Item -LiteralPath $candidate).FullName; break }
}
if ($smartctlSource) {
    Assert-ExpectedSha256 -Path $smartctlSource -ManifestPath 'tools/smartctl/smartctl.exe'
    Copy-Item -LiteralPath $smartctlSource -Destination (Join-Path $smartctlTarget 'smartctl.exe') -Force
    Write-Host ("Bundled smartctl.exe: {0}" -f $smartctlSource)
} else {
    Write-Warning 'smartctl.exe not found; the payload will rely on native SMART providers.'
}

$pawnioSource = $null
foreach ($candidate in @(
    (Join-Path $root 'tools\pawnio\PawnIO_setup.exe'),
    (Join-Path $root 'tools\downloads\PawnIO_setup.exe')
)) {
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $pawnioSource = (Get-Item -LiteralPath $candidate).FullName; break }
}
if ($pawnioSource) {
    Assert-ExpectedSha256 -Path $pawnioSource -ManifestPath 'tools/pawnio/PawnIO_setup.exe'
    Copy-Item -LiteralPath $pawnioSource -Destination (Join-Path $pawnioTarget 'PawnIO_setup.exe') -Force
    Write-Host ("Bundled PawnIO_setup.exe: {0}" -f $pawnioSource)
} else {
    Write-Warning 'PawnIO_setup.exe not found; LHM SuperIO sensors (fans, CMOS) may stay empty.'
}

$yamlSources = @(
    'zabbix_template_hwcollector_state.yaml',
    'zabbix_template_hwcollector_inventory.yaml'
)
foreach ($yamlName in $yamlSources) {
    $yamlSource = Join-Path $root ('deploy\' + $yamlName)
    if (Test-Path -LiteralPath $yamlSource) {
        Copy-Item -LiteralPath $yamlSource -Destination (Join-Path $OutputDir $yamlName) -Force
    }
}

# ---------------------------------------------------------------------------
# 3. Compile the installer and uninstaller.
# ---------------------------------------------------------------------------
if (-not $SkipInstallers) {
    Get-ChildItem -LiteralPath $OutputDir -Filter 'HwCollector-Setup-*.exe' -ErrorAction SilentlyContinue | Remove-Item -Force
    Invoke-HwCompile -InputFile (Join-Path $root 'deploy\install.ps1') -OutputFile (Join-Path $OutputDir 'install.exe') `
        -Title 'HwCollector Installer' -Description 'Installs HwCollector and the Zabbix user parameter.'
    Invoke-HwCompile -InputFile (Join-Path $root 'deploy\uninstall.ps1') -OutputFile (Join-Path $OutputDir 'uninstall.exe') `
        -Title 'HwCollector Uninstaller' -Description 'Removes HwCollector and the Zabbix user parameter.'

    # Build a single-file setup: payload.zip is embedded and unpacked to %TEMP%.
    $zipPath = Join-Path $buildDir 'payload.zip'
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($OutputDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    Write-Host ("Payload archive: {0} ({1:N0} bytes)" -f $zipPath, (Get-Item -LiteralPath $zipPath).Length)

    $setupExe = Join-Path $OutputDir ("HwCollector-Setup-{0}.exe" -f $shortVersion)
    Invoke-HwCompile -InputFile (Join-Path $root 'deploy\setup.ps1') -OutputFile $setupExe `
        -Title ("HwCollector {0} Setup" -f $shortVersion) `
        -Description 'HwCollector setup package (collector, config, LHM runtime, Zabbix template).' `
        -EmbedFiles @{ '%TEMP%\HwCollectorSetup\payload.zip' = $zipPath } -RequireAdmin
}

# ---------------------------------------------------------------------------
# 4. Optional smoke test of the compiled collector.
# ---------------------------------------------------------------------------
if ($TestCollector) {
    # The compiled ps2exe collector cannot run from a path with non-ASCII
    # characters (the repository path contains Cyrillic). The production path
    # C:\ProgramData\HWCollector is ASCII; mirror that here for the smoke test.
    Write-Host 'Running compiled collector smoke test (State + Inventory + getters)...'
    $smokeRoot = Join-Path $env:ProgramData 'hwcollector-build-smoke'
    if (Test-Path -LiteralPath $smokeRoot) { Remove-Item -LiteralPath $smokeRoot -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Join-Path $smokeRoot 'config') | Out-Null
    try {
        Copy-Item -LiteralPath $collectorExe -Destination (Join-Path $smokeRoot 'hwcollector.exe') -Force
        Copy-Item -LiteralPath (Join-Path $OutputDir 'config\hwcollector.json') -Destination (Join-Path $smokeRoot 'config\hwcollector.json') -Force
        Copy-Item -LiteralPath (Join-Path $OutputDir 'lib') -Destination (Join-Path $smokeRoot 'lib') -Recurse -Force
        $smokeConfigPath = Join-Path $smokeRoot 'config\hwcollector.json'
        $smokeConfig = Get-Content -LiteralPath $smokeConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $smokeConfig.LhmLibraryPath = Join-Path $smokeRoot 'lib\LibreHardwareMonitorLib.dll'
        [IO.File]::WriteAllText($smokeConfigPath, ($smokeConfig | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))
        $smokeExe = Join-Path $smokeRoot 'hwcollector.exe'
        Push-Location $smokeRoot
        try {
            & $smokeExe -Mode State -NoLog 2>&1 | Out-Null
            & $smokeExe -Mode Inventory -NoLog 2>&1 | Out-Null
            $stateRaw = (& $smokeExe -Mode GetState -NoLog 2>&1) -join "`n"
            $inventoryRaw = (& $smokeExe -Mode GetInventory -NoLog 2>&1) -join "`n"
        } finally {
            Pop-Location
        }
        [IO.File]::WriteAllText((Join-Path $buildDir 'smoke_state.json'), $stateRaw, (New-Object Text.UTF8Encoding($false)))
        [IO.File]::WriteAllText((Join-Path $buildDir 'smoke_inventory.json'), $inventoryRaw, (New-Object Text.UTF8Encoding($false)))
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
Write-Host 'Distribution ready:'
Get-ChildItem -LiteralPath $OutputDir -Recurse -File | Sort-Object FullName | ForEach-Object {
    Write-Host ("  {0,-55} {1,12:N0}" -f $_.FullName.Substring($OutputDir.Length + 1), $_.Length)
}
