#requires -Version 5.1
<#
    Verifies SHA256 hashes of bundled third-party tools and downloaded
    distributions against tools\checksums.sha256.

    Usage:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\verify_checksums.ps1
#>
[CmdletBinding()]
param(
    [string]$RepoRoot
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
}
$manifestPath = Join-Path $RepoRoot 'tools\checksums.sha256'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "Checksum manifest not found: $manifestPath"
}

$failed = 0
$checked = 0
foreach ($line in Get-Content -LiteralPath $manifestPath -Encoding ASCII) {
    if ($line -notmatch '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') { continue }
    $expected = $Matches[1].ToUpperInvariant()
    $rel = $Matches[2].Replace('/', '\')
    $path = Join-Path $RepoRoot $rel
    $checked++
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Write-Host ("MISSING  {0}" -f $rel)
        $failed++
        continue
    }
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash.ToUpperInvariant()
    if ($actual -eq $expected) {
        Write-Host ("OK       {0}" -f $rel)
    } else {
        Write-Host ("FAILED   {0}" -f $rel)
        Write-Host ("         expected {0}" -f $expected)
        Write-Host ("         actual   {0}" -f $actual)
        $failed++
    }
}

if ($failed -gt 0) {
    Write-Host ("Checksum verification failed: {0} of {1} file(s)." -f $failed, $checked)
    exit 1
}
Write-Host ("Checksum verification OK: {0} file(s)." -f $checked)
exit 0
