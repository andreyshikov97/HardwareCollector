$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $root 'src\lib\Common.ps1')
. (Join-Path $root 'src\lib\Smbios.ps1')
. (Join-Path $root 'src\lib\Sensors.Lhm.ps1')
. (Join-Path $root 'src\lib\Providers.ps1')

$smbios = Get-HwSmbiosData
$memory = Get-HwMemoryInfo -Smbios $smbios -Sensors $null
Write-Output ('MEM: total={0} used={1} slots={2}/{3}/{4} type={5} speed={6}' -f $memory.total_gb, $memory.used_pct, $memory.slots_used, $memory.slots_total, $memory.slots_free, $memory.type, $memory.speed_mts)
$memory.modules | ConvertTo-Json -Depth 4

Write-Output '--- LHM ---'
$lhm = Get-HwLhmSnapshot -LibraryPath 'C:\ProgramData\HWCollector\lib\LibreHardwareMonitorLib.dll' -Enabled
Write-Output ('available={0} version={1} hardware={2} sensors={3} error={4}' -f $lhm.available, $lhm.version, $lhm.hardware_count, $lhm.sensor_count, $lhm.error)

Write-Output '--- GPU ---'
$gpus = Get-HwGpuInfo -Sensors $lhm -NvidiaSmiPath 'C:\Windows\System32\nvidia-smi.exe'
$gpus.gpus | ConvertTo-Json -Depth 4
