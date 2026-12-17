$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Smart.ps1')

$ata = Get-HwAtaSmartData
foreach ($entry in $ata) {
    Write-Output ('=== {0} predict={1} ===' -f $entry.instance_name, $entry.predict_failure)
    $entry.attributes | Where-Object { $_.id -in @(5,9,10,12,187,188,194,196,197,198,199) } |
        Select-Object id, name, value, worst, threshold, raw, raw_hex |
        Format-Table -AutoSize | Out-String -Width 200
}
