$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Sensors.Lhm.ps1')

$lhm = Get-HwLhmSnapshot -LibraryPath 'C:\ProgramData\HWCollector\lib\LibreHardwareMonitorLib.dll' -Enabled
Write-Output ('available={0} sensors={1}' -f $lhm.available, $lhm.sensor_count)
$lhm.hardware | Format-Table type,name,index,parent -AutoSize | Out-String

foreach ($type in @('Motherboard', 'SuperIO', 'Memory', 'Cpu', 'Storage', 'GpuNvidia')) {
    Write-Output ('=== {0} ===' -f $type)
    $lhm.sensors | Where-Object { $_.hardware_type -eq $type } | Sort-Object sensor_type, name |
        Select-Object hardware_name, sensor_type, name, value |
        Format-Table -AutoSize | Out-String -Width 200
}
