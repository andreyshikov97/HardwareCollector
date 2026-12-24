#requires -Version 5.1
<#
    Captures HwCollector outputs for the .NET CLI build into a local golden
    directory (same artifact set as capture_golden.ps1, usable by
    tests\compare_golden.py).

    The .NET build output is staged into an ASCII-only temp directory because
    apphost/LibreHardwareMonitor fail from paths with non-ASCII characters.

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\capture_golden_dotnet.ps1 -Label new-1.1
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\capture_golden_dotnet.ps1 -Label new-1.1 -BinDir .\src\dotnet\HwCollector.Cli\bin\Release\net10.0-windows
#>
[CmdletBinding()]
param(
    [string]$Label = 'dotnet',
    [string]$BinDir,
    [string]$ToolsDir,
    [string]$ConfigTemplate,
    [string]$OutputRoot,
    [string]$StageDir,
    [string]$DotnetRoot,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($BinDir)) { $BinDir = Join-Path $repoRoot 'src\dotnet\HwCollector.Cli\bin\Release\net10.0-windows' }
if ([string]::IsNullOrWhiteSpace($ToolsDir)) { $ToolsDir = Join-Path $repoRoot 'dist\tools' }
if ([string]::IsNullOrWhiteSpace($ConfigTemplate)) { $ConfigTemplate = Join-Path $repoRoot 'config\hwcollector.json' }
if ([string]::IsNullOrWhiteSpace($OutputRoot)) { $OutputRoot = Join-Path $repoRoot ('golden\' + $Label) }
if ([string]::IsNullOrWhiteSpace($StageDir)) { $StageDir = Join-Path $env:TEMP 'hwcollector-golden-stage-dotnet' }
if ([string]::IsNullOrWhiteSpace($DotnetRoot)) { $DotnetRoot = Join-Path $env:USERPROFILE '.dotnet' }

function Resolve-FullPath {
    param([string]$Path)
    if ([IO.Path]::IsPathRooted($Path)) { return [IO.Path]::GetFullPath($Path) }
    return [IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Path))
}

$BinDir = Resolve-FullPath $BinDir
$ToolsDir = Resolve-FullPath $ToolsDir
$ConfigTemplate = Resolve-FullPath $ConfigTemplate
$OutputRoot = Resolve-FullPath $OutputRoot
$StageDir = Resolve-FullPath $StageDir
$DotnetRoot = Resolve-FullPath $DotnetRoot

if (-not (Test-Path -LiteralPath $BinDir -PathType Container)) { throw "Build dir not found: $BinDir" }
if (-not (Test-Path -LiteralPath (Join-Path $BinDir 'hwcollector.exe') -PathType Leaf)) { throw "hwcollector.exe not found in $BinDir" }
if (-not (Test-Path -LiteralPath (Join-Path $BinDir 'LibreHardwareMonitorLib.dll') -PathType Leaf)) { throw "LibreHardwareMonitorLib.dll not found in $BinDir" }
if (-not (Test-Path -LiteralPath $ConfigTemplate -PathType Leaf)) { throw "Config template not found: $ConfigTemplate" }
if ($StageDir -match '[^\x20-\x7E]') { throw "StageDir must be an ASCII-only path: $StageDir" }

if (Test-Path -LiteralPath $OutputRoot) {
    if (-not $Force) { throw "Golden directory already exists (use -Force to replace): $OutputRoot" }
    Remove-Item -LiteralPath $OutputRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$metadata = [ordered]@{
    label            = $Label
    captured_at      = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
    collector_file   = 'hwcollector.exe'
    collector_sha256 = (Get-FileHash -LiteralPath (Join-Path $BinDir 'hwcollector.exe') -Algorithm SHA256).Hash
    files            = [ordered]@{}
    runs             = [ordered]@{}
}

function Invoke-CapturedProcess {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [int]$TimeoutSec = 300
    )
    $quoted = @()
    foreach ($argument in $Arguments) {
        $text = [string]$argument
        if ($text -match '[\s"]') {
            $quoted += '"' + ($text -replace '"', '\"') + '"'
        } else {
            $quoted += $text
        }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = $utf8NoBom
    $psi.StandardErrorEncoding = $utf8NoBom
    $psi.EnvironmentVariables['DOTNET_ROOT'] = $DotnetRoot
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    $started = [DateTime]::UtcNow
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit([Math]::Max(1000, $TimeoutSec * 1000))) {
        try { $process.Kill() } catch { }
        throw "Process timed out after $TimeoutSec s: $FilePath"
    }
    $durationMs = [int][Math]::Round(([DateTime]::UtcNow - $started).TotalMilliseconds)
    $result = [pscustomobject]@{
        ExitCode = $process.ExitCode
        StdOut   = $stdoutTask.Result
        StdErr   = $stderrTask.Result
        DurationMs = $durationMs
    }
    $process.Dispose()
    return $result
}

function Save-TextFile {
    param([string]$Name, [string]$Text)
    $path = Join-Path $OutputRoot $Name
    [IO.File]::WriteAllText($path, $Text, $utf8NoBom)
    $metadata.files[$Name] = [ordered]@{
        bytes  = (Get-Item -LiteralPath $path).Length
        sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    }
}

function Copy-ArtifactFile {
    param([string]$Source, [string]$Name)
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { throw "Expected artifact not produced: $Source" }
    $destination = Join-Path $OutputRoot $Name
    Copy-Item -LiteralPath $Source -Destination $destination -Force
    $metadata.files[$Name] = [ordered]@{
        bytes  = (Get-Item -LiteralPath $destination).Length
        sha256 = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    }
}

function Invoke-CollectorMode {
    param(
        [string]$Name,
        [string]$Mode,
        [string]$ConfigPath,
        [bool]$ExpectStdout = $false
    )
    $run = Invoke-CapturedProcess -FilePath $exePath -Arguments @('-Mode', $Mode, '-ConfigPath', $ConfigPath, '-NoLog') -WorkingDirectory $workDir
    $metadata.runs[$Name] = [ordered]@{
        mode       = $Mode
        exit_code  = $run.ExitCode
        duration_ms = $run.DurationMs
        stderr     = $run.StdErr.Trim()
    }
    if ($run.ExitCode -ne 0) {
        throw ("Mode $Mode failed with exit code {0}: {1}" -f $run.ExitCode, $run.StdErr.Trim())
    }
    if ($ExpectStdout -and [string]::IsNullOrWhiteSpace($run.StdOut)) {
        throw "Mode $Mode produced no stdout."
    }
    return $run
}

if (Test-Path -LiteralPath $StageDir) { Remove-Item -LiteralPath $StageDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $StageDir 'app'),(Join-Path $StageDir 'config'),(Join-Path $StageDir 'tools'),(Join-Path $StageDir 'work'),(Join-Path $StageDir 'empty') | Out-Null

try {
    $appDir = Join-Path $StageDir 'app'
    Copy-Item -Path (Join-Path $BinDir '*') -Destination $appDir -Recurse -Force
    $exePath = Join-Path $appDir 'hwcollector.exe'
    if (Test-Path -LiteralPath $ToolsDir -PathType Container) {
        Copy-Item -Path (Join-Path $ToolsDir '*') -Destination (Join-Path $StageDir 'tools') -Recurse -Force
    }
    $workDir = Join-Path $StageDir 'work'

    $config = Get-Content -LiteralPath $ConfigTemplate -Raw -Encoding UTF8 | ConvertFrom-Json
    $config.StateOutputPath = Join-Path $workDir 'hw_state.json'
    $config.InventoryOutputPath = Join-Path $workDir 'hw_inventory.json'
    $config.OutputPath = Join-Path $workDir 'hw_metrics.json'
    $config.SmartDetailsPath = Join-Path $workDir 'smart'
    $config.LogPath = Join-Path $workDir 'hwcollect.log'
    $config.LhmLibraryPath = Join-Path $appDir 'LibreHardwareMonitorLib.dll'
    $smartctl = Join-Path $StageDir 'tools\smartctl\smartctl.exe'
    if (Test-Path -LiteralPath $smartctl -PathType Leaf) { $config.SmartCtlPath = $smartctl }
    $configPath = Join-Path $StageDir 'config\hwcollector.json'
    [IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 10), $utf8NoBom)

    $missingConfig = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $missingConfig.StateOutputPath = Join-Path $StageDir 'empty\hw_state.json'
    $missingConfig.InventoryOutputPath = Join-Path $StageDir 'empty\hw_inventory.json'
    $missingConfigPath = Join-Path $StageDir 'config\hwcollector-missing.json'
    [IO.File]::WriteAllText($missingConfigPath, ($missingConfig | ConvertTo-Json -Depth 10), $utf8NoBom)

    # State and Inventory projections.
    $null = Invoke-CollectorMode -Name 'state' -Mode 'State' -ConfigPath $configPath
    Copy-ArtifactFile -Source $config.StateOutputPath -Name 'state.json'
    $null = Invoke-CollectorMode -Name 'inventory' -Mode 'Inventory' -ConfigPath $configPath
    Copy-ArtifactFile -Source $config.InventoryOutputPath -Name 'inventory.json'

    # Cached getters (schema=2).
    $run = Invoke-CollectorMode -Name 'get_state' -Mode 'GetState' -ConfigPath $configPath -ExpectStdout $true
    Save-TextFile -Name 'get_state.json' -Text $run.StdOut
    $run = Invoke-CollectorMode -Name 'get_inventory' -Mode 'GetInventory' -ConfigPath $configPath -ExpectStdout $true
    Save-TextFile -Name 'get_inventory.json' -Text $run.StdOut

    # Legacy modes (schema=1 internal document).
    $run = Invoke-CollectorMode -Name 'stdout' -Mode 'Stdout' -ConfigPath $configPath -ExpectStdout $true
    Save-TextFile -Name 'stdout.json' -Text $run.StdOut
    $null = Invoke-CollectorMode -Name 'file' -Mode 'File' -ConfigPath $configPath
    Copy-ArtifactFile -Source $config.OutputPath -Name 'file.json'
    $run = Invoke-CollectorMode -Name 'get_cached' -Mode 'GetCached' -ConfigPath $configPath -ExpectStdout $true
    Save-TextFile -Name 'get_cached.json' -Text $run.StdOut

    # Cache-miss fallbacks (schema=2 with collected_at_unix=0 and error).
    $run = Invoke-CollectorMode -Name 'get_state_missing' -Mode 'GetState' -ConfigPath $missingConfigPath -ExpectStdout $true
    Save-TextFile -Name 'get_state_missing.json' -Text $run.StdOut
    $run = Invoke-CollectorMode -Name 'get_inventory_missing' -Mode 'GetInventory' -ConfigPath $missingConfigPath -ExpectStdout $true
    Save-TextFile -Name 'get_inventory_missing.json' -Text $run.StdOut

    $stateDoc = Get-Content -LiteralPath (Join-Path $OutputRoot 'state.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $metadata['collector_version'] = [string]$stateDoc.collector.version
    [IO.File]::WriteAllText((Join-Path $OutputRoot 'capture.json'), ($metadata | ConvertTo-Json -Depth 10), $utf8NoBom)
} finally {
    Remove-Item -LiteralPath $StageDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ("Golden capture written to {0}" -f $OutputRoot)
foreach ($name in $metadata.files.Keys) {
    Write-Host ("  {0,-30} {1,10:N0} bytes" -f $name, $metadata.files[$name].bytes)
}
