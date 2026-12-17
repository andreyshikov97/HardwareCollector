#requires -Version 5.1
<#
    Builds compiled HwCollector artifacts with ps2exe.

    Output (dist\ by default):
      hwcollector.exe           - self-contained collector (all lib scripts merged)
      install.exe               - installer
      uninstall.exe             - uninstaller
      config\hwcollector.json   - configuration
      lib\*.dll                 - LibreHardwareMonitor runtime
      zabbix_template_hwcollector.yaml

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
$version = '1.0.1.0'
$shortVersion = '1.0.1'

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

$endMarker = ". (Join-Path `$scriptRoot 'lib\Providers.ps1')"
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

$libNames = @('Common.ps1', 'Smbios.ps1', 'Sensors.Lhm.ps1', 'Smart.ps1', 'Providers.ps1')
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
    -Description 'Windows hardware metrics collector for Zabbix.'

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
Copy-Item -Path (Join-Path $lhmSource '*.dll') -Destination $libTarget -Force

$yamlSource = Join-Path $root 'deploy\zabbix_template_hwcollector.yaml'
if (Test-Path -LiteralPath $yamlSource) {
    Copy-Item -LiteralPath $yamlSource -Destination (Join-Path $OutputDir 'zabbix_template_hwcollector.yaml') -Force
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
    Write-Host 'Running compiled collector smoke test (GetCached)...'
    Push-Location $env:TEMP
    try {
        $raw = (& $collectorExe -Mode GetCached -NoLog 2>&1) -join "`n"
    } finally {
        Pop-Location
    }
    if ($raw -notmatch '"schema"\s*:\s*1') {
        throw ('Collector smoke test failed: ' + $raw.Substring(0, [Math]::Min(400, $raw.Length)))
    }
    Write-Host ("  OK: {0:N0} chars of JSON" -f $raw.Length)
}

Write-Host ''
Write-Host 'Distribution ready:'
Get-ChildItem -LiteralPath $OutputDir -Recurse -File | Sort-Object FullName | ForEach-Object {
    Write-Host ("  {0,-55} {1,12:N0}" -f $_.FullName.Substring($OutputDir.Length + 1), $_.Length)
}
