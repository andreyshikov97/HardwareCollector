#requires -Version 5.1
<#
    Captures HwCollector outputs into a local golden directory for the
    1.0.3 vs 1.1 equivalence gate.

    The golden files contain real serial numbers, UUIDs, P/N, host names and
    other inventory identifiers. They are written under golden\ (ignored by
    git) and must stay local/offline.

    Captured artifacts:
      state.json             - -Mode State projection (schema=2)
      inventory.json         - -Mode Inventory projection (schema=2)
      get_state.json         - -Mode GetState stdout
      get_inventory.json     - -Mode GetInventory stdout
      stdout.json            - legacy -Mode Stdout (schema=1)
      file.json              - legacy -Mode File (schema=1)
      get_cached.json        - legacy -Mode GetCached (schema=1)
      get_state_missing.json - GetState with no cache (schema=2 fallback)
      get_inventory_missing.json - GetInventory with no cache (schema=2 fallback)
      capture.json           - capture metadata

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\capture_golden.ps1 -Label old-1.0.3
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\capture_golden.ps1 -Label new-1.1 -CollectorPath .\dist\hwcollector.exe

    The compiled ps2exe collector cannot run from a path with non-ASCII
    characters, so the exe/runtime/tools are staged into an ASCII-only temp
    directory before execution.
#>
[CmdletBinding()]
param(
    [string]$Label = '',
    [string]$CollectorPath,
    [string]$LibraryDir,
    [string]$ToolsDir,
    [string]$ConfigTemplate,
    [string]$OutputRoot,
    [string]$StageDir,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if ([string]::IsNullOrWhiteSpace($Label)) { $Label = 'machine-' + $env:COMPUTERNAME }
if ([string]::IsNullOrWhiteSpace($CollectorPath)) { $CollectorPath = Join-Path $repoRoot 'dist\hwcollector.exe' }
if ([string]::IsNullOrWhiteSpace($LibraryDir)) { $LibraryDir = Join-Path $repoRoot 'dist\lib' }
if ([string]::IsNullOrWhiteSpace($ToolsDir)) { $ToolsDir = Join-Path $repoRoot 'dist\tools' }
if ([string]::IsNullOrWhiteSpace($ConfigTemplate)) { $ConfigTemplate = Join-Path $repoRoot 'dist\config\hwcollector.json' }
if ([string]::IsNullOrWhiteSpace($OutputRoot)) { $OutputRoot = Join-Path $repoRoot ('golden\' + $Label) }
if ([string]::IsNullOrWhiteSpace($StageDir)) { $StageDir = Join-Path $env:TEMP 'hwcollector-golden-stage' }

function Resolve-FullPath {
    param([string]$Path)
    if ([IO.Path]::IsPathRooted($Path)) { return [IO.Path]::GetFullPath($Path) }
    return [IO.Path]::GetFullPath((Join-Path (Get-Location).Path $Path))
}

$CollectorPath = Resolve-FullPath $CollectorPath
$LibraryDir = Resolve-FullPath $LibraryDir
$ToolsDir = Resolve-FullPath $ToolsDir
$ConfigTemplate = Resolve-FullPath $ConfigTemplate
$OutputRoot = Resolve-FullPath $OutputRoot
$StageDir = Resolve-FullPath $StageDir

if (-not (Test-Path -LiteralPath $CollectorPath -PathType Leaf)) { throw "Collector not found: $CollectorPath" }
if (-not (Test-Path -LiteralPath $LibraryDir -PathType Container)) { throw "Library dir not found: $LibraryDir" }
if (-not (Test-Path -LiteralPath (Join-Path $LibraryDir 'LibreHardwareMonitorLib.dll') -PathType Leaf)) { throw "LibreHardwareMonitorLib.dll not found in $LibraryDir" }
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
    collector_file   = [IO.Path]::GetFileName($CollectorPath)
    collector_sha256 = (Get-FileHash -LiteralPath $CollectorPath -Algorithm SHA256).Hash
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
New-Item -ItemType Directory -Force -Path (Join-Path $StageDir 'config'),(Join-Path $StageDir 'lib'),(Join-Path $StageDir 'tools'),(Join-Path $StageDir 'work'),(Join-Path $StageDir 'empty') | Out-Null

try {
    $exePath = Join-Path $StageDir 'hwcollector.exe'
    Copy-Item -LiteralPath $CollectorPath -Destination $exePath -Force
    Copy-Item -Path (Join-Path $LibraryDir '*') -Destination (Join-Path $StageDir 'lib') -Recurse -Force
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
    $config.LhmLibraryPath = Join-Path $StageDir 'lib\LibreHardwareMonitorLib.dll'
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
