#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Smbios.ps1')

$structures = Get-HwSmbiosStructures
foreach ($type in @(4, 16, 17)) {
    foreach ($s in @($structures | Where-Object { $_.Type -eq $type })) {
        Write-Output ('=== Type {0} len=0x{1:X2} strings={2} ===' -f $s.Type, $s.Length, ($s.Strings -join ' | '))
        for ($i = 0; $i -lt $s.Bytes.Length; $i += 16) {
            $end = [Math]::Min($i + 15, $s.Bytes.Length - 1)
            $hex = (($s.Bytes[$i..$end] | ForEach-Object { $_.ToString('X2') }) -join ' ')
            Write-Output ('{0:X2}: {1}' -f $i, $hex)
        }
    }
}