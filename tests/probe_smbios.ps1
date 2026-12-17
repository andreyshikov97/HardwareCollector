#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Smbios.ps1')

$data = Get-HwSmbiosData
$data | ConvertTo-Json -Depth 8