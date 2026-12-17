#requires -Version 5.1
<#
    SMART collection and health scoring.

    Providers (in order of preference):
      1. smartctl (optional, if installed) - full ATA/NVMe SMART, best coverage.
      2. Native Windows ATA SMART (root\wmi MSStorageDriver_ATAPISmartData)
         + MSStorageDriver_FailurePredictStatus - SATA HDD/SSD.
      3. LibreHardwareMonitor storage sensors - NVMe health/temperature/wear.
      4. Get-StorageReliabilityCounter - fallback for NVMe/USB.

    Health percentage follows CrystalDiskInfo principles:
      - NVMe: 100 - Percentage Used, degraded by spare/media/critical warnings.
      - SATA SSD: remaining life attribute (231/202/233/169/177) or wear.
      - HDD: 100 minus penalties for reallocated/pending/uncorrectable sectors,
        command timeouts, spin retries, CRC errors.
#>

$script:HwSmartAttributeNames = @{
    1 = 'Read_Error_Rate'; 2 = 'Throughput_Performance'; 3 = 'Spin_Up_Time';
    4 = 'Start_Stop_Count'; 5 = 'Reallocated_Sector_Ct'; 7 = 'Seek_Error_Rate';
    8 = 'Seek_Time_Performance'; 9 = 'Power_On_Hours'; 10 = 'Spin_Retry_Count';
    11 = 'Calibration_Retry_Count'; 12 = 'Power_Cycle_Count'; 13 = 'Read_Soft_Error_Rate';
    22 = 'Helium_Level'; 177 = 'Wear_Leveling_Count'; 178 = 'Used_Rsvd_Blk_Cnt_Chip';
    179 = 'Used_Rsvd_Blk_Cnt_Tot'; 180 = 'Unused_Rsvd_Blk_Cnt_Tot';
    181 = 'Program_Fail_Cnt_Total'; 182 = 'Erase_Fail_Count_Total';
    183 = 'Runtime_Bad_Block'; 184 = 'End-to-End_Error'; 187 = 'Reported_Uncorrect';
    188 = 'Command_Timeout'; 189 = 'High_Fly_Writes'; 190 = 'Airflow_Temperature_Cel';
    191 = 'G-Sense_Error_Rate'; 192 = 'Power-Off_Retract_Count'; 193 = 'Load_Cycle_Count';
    194 = 'Temperature_Celsius'; 195 = 'Hardware_ECC_Recovered';
    196 = 'Reallocated_Event_Count'; 197 = 'Current_Pending_Sector';
    198 = 'Offline_Uncorrectable'; 199 = 'UDMA_CRC_Error_Count';
    200 = 'Multi_Zone_Error_Rate'; 201 = 'Soft_Read_Error_Rate';
    202 = 'Percent_Lifetime_Remain'; 203 = 'Run_Out_Cancel';
    204 = 'Soft_ECC_Correction'; 205 = 'Thermal_Asperity_Rate';
    206 = 'Flying_Height'; 207 = 'Spin_High_Current'; 208 = 'Spin_Buzz';
    209 = 'Offline_Seek_Performance'; 210 = 'Vibration_While_Write';
    211 = 'Vibration_While_Read'; 212 = 'Shock_While_Write'; 213 = 'Shock_While_Read';
    220 = 'Disk_Shift'; 221 = 'G-Sense_Error_Rate'; 222 = 'Loaded_Hours';
    223 = 'Load_Retry_Count'; 224 = 'Load_Friction'; 225 = 'Load_Cycle_Count';
    226 = 'Load-in_Time'; 227 = 'Torq-amp_Count'; 228 = 'Power-off_Retract_Count';
    230 = 'Head_Amplitude'; 231 = 'SSD_Life_Left'; 232 = 'Available_Reservd_Space';
    233 = 'Media_Wearout_Indicator'; 234 = 'Thermal_Throttle';
    235 = 'Power_Loss_Protection_Failure'; 240 = 'Head_Flying_Hours';
    241 = 'Total_LBAs_Written'; 242 = 'Total_LBAs_Read'; 243 = 'NAND_Writes';
    244 = 'NAND_Reads'; 245 = 'NAND_Writes_1GiB'; 246 = 'Total_LBAs_Written'
}

function Get-HwSmartAttributeName {
    [CmdletBinding()]
    param([int]$Id, [string]$Fallback = $null)
    if ($script:HwSmartAttributeNames.ContainsKey($Id)) { return $script:HwSmartAttributeNames[$Id] }
    if ($Fallback) { return $Fallback }
    return ('Vendor_Specific_0x{0:X2}' -f $Id)
}

function Get-HwAtaSmartData {
    [CmdletBinding()]
    param()
    $results = @()
    try {
        $instances = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSStorageDriver_ATAPISmartData' -ErrorAction Stop)
    } catch {
        return @()
    }
    $statuses = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSStorageDriver_FailurePredictStatus' -ErrorAction SilentlyContinue)
    $thresholdInstances = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSStorageDriver_FailurePredictThresholds' -ErrorAction SilentlyContinue)

    foreach ($instance in $instances) {
        try {
            $vendor = @($instance.VendorSpecific)
            if ($vendor.Count -lt 14) { continue }

            $thresholds = @{}
            $thresholdInstance = $thresholdInstances | Where-Object { $_.InstanceName -eq $instance.InstanceName } | Select-Object -First 1
            if ($thresholdInstance) {
                $thresholdBytes = @($thresholdInstance.VendorSpecific)
                for ($offset = 2; $offset + 12 -le $thresholdBytes.Count -and $offset -lt 362; $offset += 12) {
                    $id = [int]$thresholdBytes[$offset]
                    if ($id -le 0) { continue }
                    $thresholds[$id] = [int]$thresholdBytes[$offset + 1]
                }
            }

            $attributes = @()
            for ($offset = 2; $offset + 12 -le $vendor.Count -and $offset -lt 362; $offset += 12) {
                $id = [int]$vendor[$offset]
                if ($id -le 0) { continue }
                $flags = [BitConverter]::ToUInt16([byte[]]$vendor, $offset + 1)
                $value = [int]$vendor[$offset + 3]
                $worst = [int]$vendor[$offset + 4]
                $rawBytes = New-Object byte[] 6
                for ($i = 0; $i -lt 6; $i++) { $rawBytes[$i] = [byte]$vendor[$offset + 5 + $i] }
                [uint64]$raw = 0
                for ($i = 0; $i -lt 6; $i++) { $raw = $raw -bor ([uint64]$rawBytes[$i] -shl (8 * $i)) }
                $threshold = $null
                if ($thresholds.ContainsKey($id)) { $threshold = $thresholds[$id] }
                $attributes += [pscustomobject]@{
                    id        = $id
                    name      = Get-HwSmartAttributeName -Id $id
                    value     = $value
                    worst     = $worst
                    threshold = $threshold
                    raw       = $raw
                    raw_hex   = (($rawBytes | ForEach-Object { $_.ToString('X2') }) -join '')
                    flags     = $flags
                }
            }

            $status = $statuses | Where-Object { $_.InstanceName -eq $instance.InstanceName } | Select-Object -First 1
            $results += [pscustomobject]@{
                instance_name    = [string]$instance.InstanceName
                predict_failure  = if ($status) { [bool]$status.PredictFailure } else { $null }
                failure_reason   = if ($status) { [int]$status.Reason } else { $null }
                attributes       = $attributes
            }
        } catch {
            continue
        }
    }
    return $results
}

function Find-HwAtaSmartForDisk {
    [CmdletBinding()]
    param($AtaSmartData, $Disk)
    if ($null -eq $AtaSmartData -or $AtaSmartData.Count -eq 0) { return $null }
    $pnp = [string]$Disk.PnpDeviceId
    $model = [string]$Disk.Model
    $serial = [string]$Disk.SerialNumber

    foreach ($entry in $AtaSmartData) {
        $instance = [string]$entry.instance_name
        $trimmed = $instance -replace '_0$', ''
        if ($pnp -and ($trimmed.Equals($pnp, [StringComparison]::OrdinalIgnoreCase) -or $pnp.StartsWith($trimmed, [StringComparison]::OrdinalIgnoreCase))) {
            return $entry
        }
    }
    $modelNormalized = ($model -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    foreach ($entry in $AtaSmartData) {
        if ($entry.instance_name -match 'Prod_([^&\\]+)') {
            $prod = ($Matches[1] -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
            if ($prod -and ($modelNormalized.Contains($prod) -or $prod.Contains($modelNormalized))) { return $entry }
        }
    }
    return $null
}

function Get-HwAttributeById {
    [CmdletBinding()]
    param($Attributes, [int]$Id)
    if ($null -eq $Attributes) { return $null }
    return ($Attributes | Where-Object { $_.id -eq $Id } | Select-Object -First 1)
}

function Get-HwAttributeRaw {
    [CmdletBinding()]
    param($Attributes, [int]$Id)
    $attribute = Get-HwAttributeById -Attributes $Attributes -Id $Id
    if ($null -eq $attribute) { return $null }
    return [uint64]$attribute.raw
}

function Get-HwAtaTemperature {
    [CmdletBinding()]
    param($Attributes)
    foreach ($id in @(194, 190)) {
        $attribute = Get-HwAttributeById -Attributes $Attributes -Id $id
        if ($null -eq $attribute) { continue }
        $raw = [uint64]$attribute.raw
        $low = [int]($raw -band 0xFF)
        $high = [int](($raw -shr 8) -band 0xFF)
        if ($low -ge 1 -and $low -le 100) { return $low }
        if ($high -ge 1 -and $high -le 100) { return $high }
    }
    return $null
}

function Get-HwHealthFromSmart {
    [CmdletBinding()]
    param($Smart, [bool]$IsSsd)
    $reasons = New-Object System.Collections.Generic.List[string]
    $health = 100.0
    $hasData = $false

    if ($null -eq $Smart) {
        return [pscustomobject]@{
            percent  = $null
            status   = 'unknown'
            reasons  = @('SMART data is not available')
            source   = 'none'
        }
    }

    if ($Smart.status -eq 'FAILED') {
        return [pscustomobject]@{
            percent  = 0
            status   = 'bad'
            reasons  = @('SMART overall status is FAILED')
            source   = [string]$Smart.source
        }
    }

    if ($null -ne $Smart.percentage_used) {
        $hasData = $true
        $health = [double](100 - [double]$Smart.percentage_used)
        $reasons.Add(('NVMe Percentage Used = {0}%' -f $Smart.percentage_used))
        if ($null -ne $Smart.available_spare -and $null -ne $Smart.available_spare_threshold) {
            if ([double]$Smart.available_spare -lt [double]$Smart.available_spare_threshold) {
                $health = [Math]::Min($health, 10)
                $reasons.Add(('Available spare {0}% is below threshold {1}%' -f $Smart.available_spare, $Smart.available_spare_threshold))
            }
        }
        if ($null -ne $Smart.media_errors -and [double]$Smart.media_errors -gt 0) {
            $penalty = [Math]::Min(30, 5 + 5 * [Math]::Log10([double]$Smart.media_errors + 1))
            $health -= $penalty
            $reasons.Add(('Media errors = {0}' -f $Smart.media_errors))
        }
        if ($null -ne $Smart.critical_warning -and [double]$Smart.critical_warning -gt 0) {
            $health = [Math]::Min($health, 20)
            $reasons.Add(('NVMe critical warning = 0x{0:X2}' -f [int]$Smart.critical_warning))
        }
    } elseif ($IsSsd -and $null -ne $Smart.attributes -and $Smart.attributes.Count -gt 0) {
        $lifeValues = @()
        foreach ($id in @(231, 202, 233, 169, 177, 232)) {
            $attribute = Get-HwAttributeById -Attributes $Smart.attributes -Id $id
            if ($null -ne $attribute -and $null -ne $attribute.value -and [int]$attribute.value -ge 0 -and [int]$attribute.value -le 100) {
                $lifeValues += [int]$attribute.value
            }
        }
        if ($lifeValues.Count -gt 0) {
            $hasData = $true
            $life = ($lifeValues | Measure-Object -Minimum).Minimum
            $health = [Math]::Min($health, $life)
            $reasons.Add(('SSD remaining life = {0}%' -f $life))
        }
    } elseif ($null -ne $Smart.attributes -and $Smart.attributes.Count -gt 0) {
        $hasData = $true
    }

    if ($null -ne $Smart.attributes -and $Smart.attributes.Count -gt 0) {
        $rules = @(
            @{ id = 5;   base = 5;   per = 0.5;  cap = 40; label = 'Reallocated sectors' },
            @{ id = 197; base = 10;  per = 2.0;  cap = 40; label = 'Current pending sectors' },
            @{ id = 198; base = 10;  per = 2.0;  cap = 40; label = 'Offline uncorrectable sectors' },
            @{ id = 187; base = 5;   per = 1.0;  cap = 20; label = 'Reported uncorrect errors' },
            @{ id = 196; base = 2;   per = 1.0;  cap = 15; label = 'Reallocated event count' },
            @{ id = 188; base = 2;   per = 0.5;  cap = 10; label = 'Command timeouts' },
            @{ id = 10;  base = 10;  per = 10.0; cap = 20; label = 'Spin retry count' },
            @{ id = 184; base = 5;   per = 1.0;  cap = 15; label = 'End-to-end errors' },
            @{ id = 199; base = 1;   per = 0.2;  cap = 10; label = 'UDMA CRC errors' }
        )
        $penalty = 0.0
        foreach ($rule in $rules) {
            $raw = Get-HwAttributeRaw -Attributes $Smart.attributes -Id $rule.id
            if ($null -eq $raw -or $raw -le 0) { continue }
            $hasData = $true
            $value = [double]$raw
            if ($rule.id -eq 188) {
                # ATA command timeout is three packed 16-bit counters (total, read, write).
                $value = [double](($raw -band 0xFFFF) + (($raw -shr 16) -band 0xFFFF) + (($raw -shr 32) -band 0xFFFF))
                if ($value -le 0) { continue }
            }
            $add = [Math]::Min([double]$rule.cap, [double]$rule.base + [double]$rule.per * $value)
            $penalty += $add
            $reasons.Add(('{0} = {1} (-{2})' -f $rule.label, $value, [Math]::Round($add, 1)))
        }
        if ($penalty -gt 0) { $health -= $penalty }
    }

    if (-not $hasData) {
        return [pscustomobject]@{
            percent  = $null
            status   = 'unknown'
            reasons  = @('No usable SMART counters were found')
            source   = [string]$Smart.source
        }
    }

    $health = [Math]::Max(0, [Math]::Min(100, $health))
    $rounded = [Math]::Round($health, 0, [MidpointRounding]::AwayFromZero)
    if ($rounded -ge 70) { $status = 'good' }
    elseif ($rounded -ge 50) { $status = 'warning' }
    elseif ($rounded -ge 30) { $status = 'caution' }
    else { $status = 'bad' }
    return [pscustomobject]@{
        percent  = $rounded
        status   = $status
        reasons  = $reasons.ToArray()
        source   = [string]$Smart.source
    }
}

function Get-HwSmartFromAta {
    [CmdletBinding()]
    param($AtaEntry)
    if ($null -eq $AtaEntry) { return $null }
    $attrs = @($AtaEntry.attributes)
    $status = 'UNKNOWN'
    if ($null -ne $AtaEntry.predict_failure) {
        $status = if ($AtaEntry.predict_failure) { 'FAILED' } else { 'PASSED' }
    }
    $powerOn = Get-HwAttributeRaw -Attributes $attrs -Id 9
    if ($null -ne $powerOn) { $powerOn = [uint64]$powerOn -band 0xFFFFFFFF }
    $powerCycles = Get-HwAttributeRaw -Attributes $attrs -Id 12
    if ($null -ne $powerCycles) { $powerCycles = [uint64]$powerCycles -band 0xFFFFFFFF }
    return [pscustomobject]@{
        source                  = 'ata-wmi'
        status                  = $status
        temperature_c           = Get-HwAtaTemperature -Attributes $attrs
        power_on_hours          = $powerOn
        power_cycles            = $powerCycles
        percentage_used         = $null
        available_spare         = $null
        available_spare_threshold = $null
        media_errors            = $null
        critical_warning        = $null
        data_written_gb         = $null
        data_read_gb            = $null
        reallocated_sectors     = Get-HwAttributeRaw -Attributes $attrs -Id 5
        pending_sectors         = Get-HwAttributeRaw -Attributes $attrs -Id 197
        uncorrectable_sectors   = Get-HwAttributeRaw -Attributes $attrs -Id 198
        crc_errors              = Get-HwAttributeRaw -Attributes $attrs -Id 199
        reported_uncorrect      = Get-HwAttributeRaw -Attributes $attrs -Id 187
        attributes              = $attrs
    }
}

function Get-HwSmartFromLhmStorage {
    [CmdletBinding()]
    param($Sensors)
    if ($null -eq $Sensors -or $Sensors.Count -eq 0) { return $null }
    $percentageUsed = $null; $availableSpare = $null; $spareThreshold = $null
    $life = $null; $temperature = $null; $powerOn = $null; $powerCycles = $null
    $dataWritten = $null; $dataRead = $null
    foreach ($sensor in $Sensors) {
        switch ($sensor.sensor_type) {
            'Level' {
                if ($sensor.name -eq 'Percentage Used') { $percentageUsed = [double]$sensor.value }
                elseif ($sensor.name -eq 'Available Spare') { $availableSpare = [double]$sensor.value }
                elseif ($sensor.name -eq 'Available Spare Threshold') { $spareThreshold = [double]$sensor.value }
                elseif ($sensor.name -eq 'Life') { $life = [double]$sensor.value }
            }
            'Temperature' {
                if ($sensor.name -match '^(Composite Temperature|Temperature)$') {
                    if (Test-HwPlausibleTemperature $sensor.value) { $temperature = [double]$sensor.value }
                }
            }
            'Factor' {
                if ($sensor.name -eq 'Power On Hours') { $powerOn = [double]$sensor.value }
                elseif ($sensor.name -eq 'Power On Count') { $powerCycles = [double]$sensor.value }
            }
            'Data' {
                if ($sensor.name -eq 'Data Written') { $dataWritten = [double]$sensor.value }
                elseif ($sensor.name -eq 'Data Read') { $dataRead = [double]$sensor.value }
            }
        }
    }
    if ($null -eq $percentageUsed -and $null -ne $life) {
        # LHM "Life" is remaining life, equivalent to 100 - percentage used.
        $percentageUsed = 100 - $life
    }
    if ($null -eq $percentageUsed -and $null -eq $temperature -and $null -eq $powerOn) { return $null }
    $status = 'UNKNOWN'
    if ($null -ne $percentageUsed) { $status = 'PASSED' }
    return [pscustomobject]@{
        source                  = 'lhm-nvme'
        status                  = $status
        temperature_c           = $temperature
        power_on_hours          = $powerOn
        power_cycles            = $powerCycles
        percentage_used         = $percentageUsed
        available_spare         = $availableSpare
        available_spare_threshold = $spareThreshold
        media_errors            = $null
        critical_warning        = $null
        data_written_gb         = $dataWritten
        data_read_gb            = $dataRead
        reallocated_sectors     = $null
        pending_sectors         = $null
        uncorrectable_sectors   = $null
        crc_errors              = $null
        reported_uncorrect      = $null
        attributes              = @()
    }
}

function Get-HwSmartFromReliability {
    [CmdletBinding()]
    param($Reliability)
    if ($null -eq $Reliability) { return $null }
    $wear = ConvertTo-HwDouble $Reliability.Wear
    $temperature = ConvertTo-HwDouble $Reliability.Temperature
    $powerOn = ConvertTo-HwDouble $Reliability.PowerOnHours
    if ($null -eq $wear -and $null -eq $temperature -and $null -eq $powerOn) { return $null }
    $percentageUsed = $null
    if ($null -ne $wear -and $wear -gt 0) { $percentageUsed = $wear }
    return [pscustomobject]@{
        source                  = 'storage-reliability'
        status                  = if ($null -ne $percentageUsed) { 'PASSED' } else { 'UNKNOWN' }
        temperature_c           = $temperature
        power_on_hours          = $powerOn
        power_cycles            = $null
        percentage_used         = $percentageUsed
        available_spare         = $null
        available_spare_threshold = $null
        media_errors            = $null
        critical_warning        = $null
        data_written_gb         = $null
        data_read_gb            = $null
        reallocated_sectors     = $null
        pending_sectors         = $null
        uncorrectable_sectors   = $null
        crc_errors              = $null
        reported_uncorrect      = $null
        attributes              = @()
    }
}

function ConvertFrom-HwSmartCtlAta {
    [CmdletBinding()]
    param($Json)
    if ($null -eq $Json) { return $null }
    $attrs = @()
    if ($Json.ata_smart_attributes -and $Json.ata_smart_attributes.table) {
        foreach ($attribute in @($Json.ata_smart_attributes.table)) {
            $rawValue = $null
            if ($null -ne $attribute.raw) {
                if ($null -ne $attribute.raw.value) { $rawValue = [uint64]$attribute.raw.value }
            }
            $attrs += [pscustomobject]@{
                id        = [int]$attribute.id
                name      = [string]$attribute.name
                value     = [int]$attribute.value
                worst     = [int]$attribute.worst
                threshold = if ($null -ne $attribute.thresh) { [int]$attribute.thresh } else { $null }
                raw       = $rawValue
                raw_hex   = $null
                flags     = $null
            }
        }
    }
    $status = 'UNKNOWN'
    if ($null -ne $Json.smart_status -and $null -ne $Json.smart_status.passed) {
        $status = if ([bool]$Json.smart_status.passed) { 'PASSED' } else { 'FAILED' }
    }
    $powerOn = $null
    if ($Json.power_on_time -and $null -ne $Json.power_on_time.hours) { $powerOn = [double]$Json.power_on_time.hours }
    $powerCycles = $null
    if ($null -ne $Json.power_cycle_count) { $powerCycles = [double]$Json.power_cycle_count }
    $temperature = $null
    if ($Json.temperature -and $null -ne $Json.temperature.current) { $temperature = [double]$Json.temperature.current }
    return [pscustomobject]@{
        source                  = 'smartctl'
        status                  = $status
        temperature_c           = $temperature
        power_on_hours          = $powerOn
        power_cycles            = $powerCycles
        percentage_used         = $null
        available_spare         = $null
        available_spare_threshold = $null
        media_errors            = $null
        critical_warning        = $null
        data_written_gb         = $null
        data_read_gb            = $null
        reallocated_sectors     = Get-HwAttributeRaw -Attributes $attrs -Id 5
        pending_sectors         = Get-HwAttributeRaw -Attributes $attrs -Id 197
        uncorrectable_sectors   = Get-HwAttributeRaw -Attributes $attrs -Id 198
        crc_errors              = Get-HwAttributeRaw -Attributes $attrs -Id 199
        reported_uncorrect      = Get-HwAttributeRaw -Attributes $attrs -Id 187
        attributes              = $attrs
    }
}

function ConvertFrom-HwSmartCtlNvme {
    [CmdletBinding()]
    param($Json)
    if ($null -eq $Json -or $null -eq $Json.nvme_smart_health_information_log) { return $null }
    $log = $Json.nvme_smart_health_information_log
    $status = 'UNKNOWN'
    if ($null -ne $Json.smart_status -and $null -ne $Json.smart_status.passed) {
        $status = if ([bool]$Json.smart_status.passed) { 'PASSED' } else { 'FAILED' }
    }
    $temperature = $null
    if ($Json.temperature -and $null -ne $Json.temperature.current) { $temperature = [double]$Json.temperature.current }
    if ($null -eq $temperature -and $log.temperature_sensors) {
        $sensor = @($log.temperature_sensors) | Select-Object -First 1
        if ($null -ne $sensor) { $temperature = [double]$sensor }
    }
    $writtenGb = $null
    if ($null -ne $log.data_units_written) { $writtenGb = [Math]::Round(([double]$log.data_units_written * 512000) / 1GB, 2) }
    $readGb = $null
    if ($null -ne $log.data_units_read) { $readGb = [Math]::Round(([double]$log.data_units_read * 512000) / 1GB, 2) }
    return [pscustomobject]@{
        source                  = 'smartctl-nvme'
        status                  = $status
        temperature_c           = $temperature
        power_on_hours          = if ($null -ne $log.power_on_hours) { [double]$log.power_on_hours } else { $null }
        power_cycles            = if ($null -ne $log.power_cycles) { [double]$log.power_cycles } else { $null }
        percentage_used         = if ($null -ne $log.percentage_used) { [double]$log.percentage_used } else { $null }
        available_spare         = if ($null -ne $log.available_spare) { [double]$log.available_spare } else { $null }
        available_spare_threshold = if ($null -ne $log.available_spare_threshold) { [double]$log.available_spare_threshold } else { $null }
        media_errors            = if ($null -ne $log.media_errors) { [double]$log.media_errors } else { $null }
        critical_warning        = if ($null -ne $log.critical_warning) { [double]$log.critical_warning } else { $null }
        data_written_gb         = $writtenGb
        data_read_gb            = $readGb
        reallocated_sectors     = $null
        pending_sectors         = $null
        uncorrectable_sectors   = $null
        crc_errors              = $null
        reported_uncorrect      = $null
        attributes              = @()
    }
}

function Get-HwSmartCtlData {
    [CmdletBinding()]
    param([string]$SmartCtlPath, [int]$TimeoutSec = 30)
    $result = [ordered]@{ available = $false; path = $null; devices = @(); error = $null }
    $exe = $null
    if ($SmartCtlPath) {
        if (Test-Path -LiteralPath $SmartCtlPath) { $exe = (Get-Item -LiteralPath $SmartCtlPath).FullName }
    }
    if (-not $exe) {
        foreach ($candidate in @('C:\Program Files\smartmontools\bin\smartctl.exe', 'C:\Program Files (x86)\smartmontools\bin\smartctl.exe')) {
            if (Test-Path -LiteralPath $candidate) { $exe = $candidate; break }
        }
    }
    if (-not $exe) {
        $command = Get-Command 'smartctl.exe' -ErrorAction SilentlyContinue
        if ($command) { $exe = $command.Source }
    }
    if (-not $exe) {
        $result.error = 'smartctl.exe not found; using native SMART/LHM providers.'
        return [pscustomobject]$result
    }
    $result.path = $exe
    try {
        $scan = Invoke-HwProcess -FilePath $exe -ArgumentList @('--scan-open', '--json') -TimeoutSec $TimeoutSec
        $scanJson = $null
        try { $scanJson = $scan.StdOut | ConvertFrom-Json } catch { }
        $devices = @()
        if ($scanJson -and $scanJson.devices) { $devices = @($scanJson.devices) }
        if ($devices.Count -eq 0) {
            $scan = Invoke-HwProcess -FilePath $exe -ArgumentList @('--scan', '--json') -TimeoutSec $TimeoutSec
            try { $scanJson = $scan.StdOut | ConvertFrom-Json } catch { }
            if ($scanJson -and $scanJson.devices) { $devices = @($scanJson.devices) }
        }
        foreach ($device in $devices) {
            $name = [string]$device.name
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $args = @('-a', '-j')
            if ($device.type) { $args += @('-d', [string]$device.type) }
            $args += $name
            try {
                $run = Invoke-HwProcess -FilePath $exe -ArgumentList $args -TimeoutSec $TimeoutSec
                if ([string]::IsNullOrWhiteSpace($run.StdOut) -or $run.StdOut.TrimStart() -notmatch '^\{') { continue }
                $json = $run.StdOut | ConvertFrom-Json
                $result.devices += [pscustomobject]@{
                    name        = $name
                    info_name   = [string]$device.info_name
                    type        = [string]$device.type
                    protocol    = [string]$device.protocol
                    model       = if ($json.model_name) { [string]$json.model_name } else { [string]$json.device.model_name }
                    serial      = if ($json.serial_number) { [string]$json.serial_number } else { [string]$json.device.serial_number }
                    firmware    = if ($json.firmware_version) { [string]$json.firmware_version } else { [string]$json.device.firmware_version }
                    capacity_bytes = if ($json.user_capacity -and $json.user_capacity.bytes) { [uint64]$json.user_capacity.bytes } else { $null }
                    smart       = if ($json.nvme_smart_health_information_log) { ConvertFrom-HwSmartCtlNvme -Json $json } else { ConvertFrom-HwSmartCtlAta -Json $json }
                }
            } catch {
                continue
            }
        }
        $result.available = $true
    } catch {
        $result.error = $_.Exception.Message
    }
    return [pscustomobject]$result
}

function Find-HwSmartCtlForDisk {
    [CmdletBinding()]
    param($SmartCtlData, $Disk)
    if ($null -eq $SmartCtlData -or -not $SmartCtlData.available) { return $null }
    $model = ([string]$Disk.Model -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    $serial = ([string]$Disk.SerialNumber).Trim().ToLowerInvariant()
    foreach ($device in @($SmartCtlData.devices)) {
        $deviceModel = ([string]$device.model -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        $deviceSerial = ([string]$device.serial).Trim().ToLowerInvariant()
        if ($serial -and $deviceSerial -and $serial -eq $deviceSerial) { return $device }
        if ($model -and $deviceModel -and ($model -eq $deviceModel -or $model.Contains($deviceModel) -or $deviceModel.Contains($model))) { return $device }
        if ($device.capacity_bytes -and $Disk.Size -and [Math]::Abs([double]$device.capacity_bytes - [double]$Disk.Size) -lt 1GB) { return $device }
    }
    return $null
}
