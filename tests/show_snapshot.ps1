$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$path = Join-Path $root 'out\hw_metrics.json'
$file = Get-Item -LiteralPath $path
$json = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json

Write-Output ('Size = {0} bytes' -f $file.Length)
Write-Output ('Duration = {0} ms; errors = {1}' -f $json.collector.duration_ms, @($json.collector.errors).Count)
Write-Output ('Status = {0}; issues = {1}' -f $json.summary.health_status, @($json.issues).Count)
Write-Output ''
Write-Output '--- CPU ---'
$json.cpu | Select-Object name, manufacturer, part_number, serial_number, processor_id, socket, cores, threads, base_clock_mhz, current_clock_mhz, load_pct, temperature_c, temperature_max_core_c, power_w, voltage_v | Format-List | Out-String
Write-Output '--- BOARD ---'
$json.motherboard | Format-List | Out-String
Write-Output '--- MEMORY ---'
$json.memory | Select-Object total_gb, used_gb, used_pct, type, speed_mts, voltage_v, slots_total, slots_used, slots_free, temperature_max_c | Format-List | Out-String
$json.memory.modules | Select-Object slot, size_gb, type, speed_mts, manufacturer, part_number, serial_number, temperature_c | Format-Table -AutoSize | Out-String -Width 200
Write-Output '--- GPU ---'
$json.gpus.gpus | Select-Object name, vendor, board_partner, pn, serial_number, vram_total_mb, vram_used_mb, vram_type, load_pct, temperature_c, hotspot_c, memory_temp_c, fan_speed_pct, fan_speed_rpm, power_w | Format-List | Out-String
Write-Output '--- DISKS ---'
$json.storage.disks | Select-Object index, model, media_type, bus_type, capacity_gb, @{n='health%';e={$_.health.percent}}, @{n='health';e={$_.health.status}}, @{n='source';e={$_.smart.source}}, @{n='status';e={$_.smart.status}}, temperature_c, power_on_hours, load_pct, used_pct, @{n='realloc';e={$_.smart.reallocated_sectors}}, @{n='pending';e={$_.smart.pending_sectors}}, @{n='uncorr';e={$_.smart.uncorrectable_sectors}}, @{n='crc';e={$_.smart.crc_errors}}, @{n='used%';e={$_.smart.percentage_used}}, @{n='spare';e={$_.smart.available_spare}} | Format-Table -AutoSize | Out-String -Width 260
Write-Output '--- HEALTH REASONS ---'
$json.storage.disks | ForEach-Object { Write-Output ("disk{0} {1}: {2}%" -f $_.index, $_.model, $_.health.percent); $_.health.reasons | ForEach-Object { Write-Output ('    ' + $_) } }
Write-Output '--- COOLING ---'
$json.cooling | Select-Object cpu_fan_rpm, pump_rpm, pump_present, liquid_cooling_present, liquid_cooling_status, liquid_cooling_confidence, case_fans_running, fans_implausible | Format-List | Out-String
$json.cooling.fans | Select-Object type, name, rpm, control_pct, running | Format-Table -AutoSize | Out-String
Write-Output '--- TEMPERATURES / VOLTAGES ---'
$json.temperatures | Format-List | Out-String
$json.voltages | Format-List | Out-String
Write-Output '--- SUMMARY ---'
$json.summary | Format-List | Out-String
Write-Output '--- ISSUES ---'
$json.issues | Format-Table severity, code, message -AutoSize | Out-String -Width 200
Write-Output '--- ERRORS ---'
$json.collector.errors | Format-Table stage, message -AutoSize | Out-String -Width 200
