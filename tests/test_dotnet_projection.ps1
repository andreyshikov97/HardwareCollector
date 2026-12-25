#requires -Version 5.1
<#
    Validates the .NET projection layer against the anonymized golden fixture.

    The internal schema=1 legacy document (stdout.json) is re-projected by
    HwCollector.Core.ProfileProjector; the resulting state.json and
    inventory.json must be equivalent to the captured 1.0.3 projection.

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\test_dotnet_projection.ps1
#>
[CmdletBinding()]
param(
    [string]$DotnetPath,
    [string]$FixtureDir
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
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
if ([string]::IsNullOrWhiteSpace($FixtureDir)) {
    $FixtureDir = Join-Path $repoRoot 'tests\fixtures\golden\sample'
}
$FixtureDir = [IO.Path]::GetFullPath($FixtureDir)
if (-not (Test-Path -LiteralPath (Join-Path $FixtureDir 'stdout.json') -PathType Leaf)) {
    throw "Fixture is missing stdout.json: $FixtureDir"
}

$project = Join-Path $repoRoot 'tests\dotnet\ProjectionCheck\ProjectionCheck.csproj'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) 'hwcollector-projection-check'
if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
$projectedDir = Join-Path $tempRoot 'projected'
$captureDir = Join-Path $tempRoot 'capture'
$reportPath = Join-Path $repoRoot 'build\projection-report.json'
$reportDir = Split-Path -Parent $reportPath
if (-not (Test-Path -LiteralPath $reportDir)) { New-Item -ItemType Directory -Force -Path $reportDir | Out-Null }

try {
    & $DotnetPath build $project -c Release --nologo -v:minimal
    if ($LASTEXITCODE -ne 0) { throw "dotnet build failed with exit code $LASTEXITCODE." }

    $dll = Join-Path $repoRoot 'tests\dotnet\ProjectionCheck\bin\Release\net10.0-windows\ProjectionCheck.dll'
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "ProjectionCheck build output not found: $dll" }
    & $DotnetPath $dll $FixtureDir $projectedDir
    if ($LASTEXITCODE -ne 0) { throw "ProjectionCheck failed with exit code $LASTEXITCODE." }

    Copy-Item -LiteralPath $FixtureDir -Destination $captureDir -Recurse -Force
    foreach ($name in @('state.json', 'inventory.json')) {
        Copy-Item -LiteralPath (Join-Path $projectedDir $name) -Destination (Join-Path $captureDir $name) -Force
    }

    python -X utf8 (Join-Path $repoRoot 'tests\compare_golden.py') $FixtureDir $captureDir --expected (Join-Path $repoRoot 'tests\golden_expected_differences.json') --report $reportPath
    if ($LASTEXITCODE -ne 0) { throw "Golden comparison failed with exit code $LASTEXITCODE." }
    Write-Host 'Projection equivalence check passed.'
} finally {
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}
