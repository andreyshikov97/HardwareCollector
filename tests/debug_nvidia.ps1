$ErrorActionPreference = 'Stop'
$exe = 'C:\Windows\System32\nvidia-smi.exe'
$fields = 'index,name,serial,uuid,pci.device_id,pci.sub_device_id,memory.total,driver_version,vbios_version,temperature.gpu,utilization.gpu,memory.used,fan.speed,power.draw'

Write-Output '--- native operator ---'
$native = & $exe "--query-gpu=$fields" '--format=csv,noheader,nounits' 2>&1
Write-Output ('EXIT=' + $LASTEXITCODE)
Write-Output ($native -join "`n")

Write-Output '--- argv echo via cmd ---'
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = 'cmd.exe'
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.CreateNoWindow = $true
$args = @('--query-gpu=' + $fields, '--format=csv,noheader,nounits')
$quoted = @()
foreach ($a in $args) { if ($a -match '[\s"]') { $quoted += '"' + ($a -replace '"','\"') + '"' } else { $quoted += $a } }
$psi.Arguments = '/c echo ' + ($quoted -join ' ')
$p = [System.Diagnostics.Process]::Start($psi)
Write-Output $p.StandardOutput.ReadToEnd()
$p.WaitForExit()

Write-Output '--- minimal --format first ---'
$run = & $exe '--format=csv,noheader,nounits' "--query-gpu=index,name,memory.total,temperature.gpu,utilization.gpu" 2>&1
Write-Output ('EXIT=' + $LASTEXITCODE)
Write-Output ($run -join "`n")
