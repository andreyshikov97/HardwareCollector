#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Smbios.ps1')

$raw = Get-HwSmbiosRaw
Write-Output ('First bytes: ' + (($raw[0..100] | ForEach-Object { $_.ToString('X2') }) -join ' '))
Write-Output ('ASCII: ' + ([Text.Encoding]::ASCII.GetString($raw, 8, 100) -replace '[^\x20-\x7E]', '.'))
$structures = Get-HwSmbiosStructures -Raw $raw
Write-Output ('Structure count: ' + $structures.Count)
foreach ($s in $structures) {
    Write-Output ('type={0} len={1} strings={2} first={3}' -f $s.Type, $s.Length, $s.Strings.Count, ($s.Strings | Select-Object -First 1))
}