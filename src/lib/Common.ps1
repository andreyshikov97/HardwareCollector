#requires -Version 5.1
<#
    Common helpers for HwCollector.
    PowerShell 5.1 compatible. No external modules required.
#>

$script:HwCollectorVersion = '1.0.3'
$script:HwPlaceholders = @(
    '', 'to be filled by o.e.m.', 'to be filled by oem', 'default string',
    'system serial number', 'system manufacturer', 'system product name',
    'not specified', 'not applicable', 'not available', 'none', 'n/a', 'na',
    'unknown', 'oem', 'o.e.m.', '0123456789', '1234567890', '00000000',
    'ffffffff', 'ffffffff-ffff-ffff-ffff-ffffffffffff', 'invalid',
    'chassis serial number', 'base board serial number',
    '[n/a]', '[na]', '[none]', '[not supported]', '[unknown]', '[no serial]'
)

function Test-HwAdministrator {
    [CmdletBinding()]
    param()
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-HwRealString {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    $trimmed = $Value.Trim()
    $normalized = $trimmed.ToLowerInvariant()
    if ($script:HwPlaceholders -contains $normalized) { return $null }
    if ($trimmed -match '^0+$') { return $null }
    return $trimmed
}

function ConvertTo-HwDouble {
    [CmdletBinding()]
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [double] -or $Value -is [single] -or $Value -is [int] -or $Value -is [long] -or $Value -is [decimal]) {
        return [double]$Value
    }
    $text = [string]$Value
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $text = $text.Trim()
    $result = 0.0
    if ([double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$result)) {
        return $result
    }
    if ([double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::CurrentCulture, [ref]$result)) {
        return $result
    }
    return $null
}

function Get-HwRound {
    [CmdletBinding()]
    param([AllowNull()]$Value, [int]$Digits = 2)
    $number = ConvertTo-HwDouble $Value
    if ($null -eq $number) { return $null }
    $rounded = [Math]::Round($number, $Digits, [MidpointRounding]::AwayFromZero)
    if ($rounded -eq 0) { $rounded = 0 } # normalise -0
    return $rounded
}

function Get-HwSafeId {
    [CmdletBinding()]
    param([AllowNull()][string]$Value, [string]$Fallback = 'item')
    if ([string]::IsNullOrWhiteSpace($Value)) { $Value = $Fallback }
    $id = $Value.Trim().ToLowerInvariant()
    $id = [regex]::Replace($id, '[^a-z0-9]+', '_').Trim('_')
    if ([string]::IsNullOrWhiteSpace($id)) { $id = $Fallback }
    if ($id.Length -gt 64) { $id = $id.Substring(0, 64).Trim('_') }
    return $id
}

function Get-HwIsoTimestamp {
    [CmdletBinding()]
    param([datetimeoffset]$Timestamp = [datetimeoffset]::Now)
    return $Timestamp.ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

function Resolve-HwPath {
    [CmdletBinding()]
    param([string]$Path, [string]$BaseDirectory)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    if ([IO.Path]::IsPathRooted($expanded)) {
        return [IO.Path]::GetFullPath($expanded)
    }
    if ([string]::IsNullOrWhiteSpace($BaseDirectory)) { $BaseDirectory = (Get-Location).Path }
    return [IO.Path]::GetFullPath((Join-Path $BaseDirectory $expanded))
}

function Merge-HwConfiguration {
    [CmdletBinding()]
    param($Base, $Override)
    if ($null -eq $Override) { return $Base }
    if ($Override -is [System.Collections.IDictionary]) {
        foreach ($key in $Override.Keys) {
            $value = $Override[$key]
            if ($Base -is [System.Collections.IDictionary] -and $Base.Contains($key) -and $Base[$key] -is [System.Collections.IDictionary] -and $value -is [System.Collections.IDictionary]) {
                Merge-HwConfiguration -Base $Base[$key] -Override $value | Out-Null
            } elseif ($Base -is [System.Collections.IDictionary]) {
                $Base[$key] = $value
            }
        }
        return $Base
    }
    foreach ($property in $Override.PSObject.Properties) {
        $name = $property.Name
        $value = $property.Value
        if ($Base -is [System.Collections.IDictionary]) {
            if ($Base.Contains($name) -and $Base[$name] -is [System.Collections.IDictionary] -and $value -is [System.Collections.IDictionary]) {
                Merge-HwConfiguration -Base $Base[$name] -Override $value | Out-Null
            } else {
                $Base[$name] = $value
            }
        } else {
            if ($Base.PSObject.Properties[$name] -and $Base.$name -is [System.Collections.IDictionary] -and $value -is [System.Collections.IDictionary]) {
                Merge-HwConfiguration -Base $Base.$name -Override $value | Out-Null
            } elseif ($Base.PSObject.Properties[$name]) {
                $Base.$name = $value
            } else {
                $Base | Add-Member -NotePropertyName $name -NotePropertyValue $value -Force
            }
        }
    }
    return $Base
}

function Get-HwConfiguration {
    [CmdletBinding()]
    param([string]$Path, [string]$ScriptRoot)

    $defaults = [ordered]@{
        OutputPath                = 'out\hw_metrics.json'
        StateOutputPath           = 'out\hw_state.json'
        InventoryOutputPath       = 'out\hw_inventory.json'
        SmartDetailsPath          = 'out\smart'
        LogPath                   = 'logs\hwcollect.log'
        LogLevel                  = 'INFO'
        LhmLibraryPath            = 'tools\LibreHardwareMonitor\LibreHardwareMonitorLib.dll'
        SmartCtlPath              = 'tools\smartctl\smartctl.exe'
        SmartCtlOnlyIfNeeded      = $true
        NvidiaSmiPath             = 'nvidia-smi.exe'
        EnableLhm                 = $true
        EnableSmartCtl            = $true
        EnableNativeSmart         = $true
        EnableNvidiaSmi           = $true
        CollectVolumes            = $true
        IncludeSmartAttributes    = $true
        MaxFanRpm                 = 6000
        SmartCtlTimeoutSec        = 30
        CollectorMaxAgeSec        = 300
        CollectOnCacheMiss        = $false
        Service                   = [ordered]@{
            StateIntervalMinutes     = 15
            InventoryIntervalHours   = 12
            StartupDelaySeconds      = 3
        }
        Zabbix                    = [ordered]@{
            Server     = '127.0.0.1'
            Host       = ''
            Key        = 'hwmetrics.json'
            SenderPath = 'C:\Program Files\Zabbix Agent 2\zabbix_sender.exe'
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Path) -and (Test-Path -LiteralPath $Path)) {
        try {
            $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
            Merge-HwConfiguration -Base $defaults -Override $raw | Out-Null
        } catch {
            Write-Warning "Cannot read configuration '$Path': $($_.Exception.Message)"
        }
    }

    $baseDirectory = $ScriptRoot
    if ([string]::IsNullOrWhiteSpace($baseDirectory)) { $baseDirectory = (Get-Location).Path }

    $defaults.OutputPath = Resolve-HwPath -Path $defaults.OutputPath -BaseDirectory $baseDirectory
    $defaults.StateOutputPath = Resolve-HwPath -Path $defaults.StateOutputPath -BaseDirectory $baseDirectory
    $defaults.InventoryOutputPath = Resolve-HwPath -Path $defaults.InventoryOutputPath -BaseDirectory $baseDirectory
    $defaults.SmartDetailsPath = Resolve-HwPath -Path $defaults.SmartDetailsPath -BaseDirectory $baseDirectory
    $defaults.LogPath = Resolve-HwPath -Path $defaults.LogPath -BaseDirectory $baseDirectory
    $defaults.LhmLibraryPath = Resolve-HwPath -Path $defaults.LhmLibraryPath -BaseDirectory $baseDirectory
    if ($defaults.SmartCtlPath -and -not [IO.Path]::IsPathRooted($defaults.SmartCtlPath)) {
        $candidate = Resolve-HwPath -Path $defaults.SmartCtlPath -BaseDirectory $baseDirectory
        if (Test-Path -LiteralPath $candidate) { $defaults.SmartCtlPath = $candidate }
    }
    if ($defaults.NvidiaSmiPath -and -not [IO.Path]::IsPathRooted($defaults.NvidiaSmiPath)) {
        $candidate = Resolve-HwPath -Path $defaults.NvidiaSmiPath -BaseDirectory $baseDirectory
        if (Test-Path -LiteralPath $candidate) { $defaults.NvidiaSmiPath = $candidate }
    }
    return [pscustomobject]$defaults
}

function Write-HwLog {
    [CmdletBinding()]
    param(
        [string]$Message,
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$Level = 'INFO',
        [string]$LogPath,
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$MinLevel = 'INFO'
    )
    if ([string]::IsNullOrWhiteSpace($LogPath)) { return }
    $order = @{ DEBUG = 0; INFO = 1; WARN = 2; ERROR = 3 }
    if ($order[$Level] -lt $order[$MinLevel]) { return }
    try {
        $directory = Split-Path -Parent $LogPath
        if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Force -Path $directory | Out-Null
        }
        if (Test-Path -LiteralPath $LogPath) {
            $file = Get-Item -LiteralPath $LogPath
            if ($file.Length -gt 5MB) {
                $archive = "$LogPath.1"
                if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue }
                Move-Item -LiteralPath $LogPath -Destination $archive -Force -ErrorAction SilentlyContinue
            }
        }
        $line = '{0} [{1}] {2}' -f (Get-HwIsoTimestamp), $Level, $Message
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    } catch {
        # Logging must never break collection.
    }
}

function Write-HwJsonAtomic {
    [CmdletBinding()]
    param([string]$Path, [string]$Json)
    $directory = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($directory) -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $temp = '{0}.tmp.{1}' -f $Path, $PID
    [IO.File]::WriteAllText($temp, $Json, $encoding)
    $lastError = $null
    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        try {
            Move-Item -LiteralPath $temp -Destination $Path -Force -ErrorAction Stop
            return
        } catch {
            $lastError = $_
            Start-Sleep -Milliseconds 150
        }
    }
    try { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue } catch { }
    throw "Cannot atomically replace '$Path': $($lastError.Exception.Message)"
}

function ConvertTo-HwJson {
    [CmdletBinding()]
    param($InputObject, [switch]$Pretty, [int]$Depth = 12)
    $previousCulture = [Threading.Thread]::CurrentThread.CurrentCulture
    try {
        [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
        [Threading.Thread]::CurrentThread.CurrentUICulture = [Globalization.CultureInfo]::InvariantCulture
        return ($InputObject | ConvertTo-Json -Depth $Depth -Compress:(-not $Pretty))
    } finally {
        [Threading.Thread]::CurrentThread.CurrentCulture = $previousCulture
    }
}

function Invoke-HwProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [int]$TimeoutSec = 30
    )
    if (-not (Test-Path -LiteralPath $FilePath)) {
        throw "Executable not found: $FilePath"
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $quoted = @()
    foreach ($argument in $ArgumentList) {
        if ($null -eq $argument) { continue }
        $text = [string]$argument
        if ($text -match '[\s"]') {
            $quoted += '"' + ($text -replace '"', '\"') + '"'
        } else {
            $quoted += $text
        }
    }
    $psi.Arguments = $quoted -join ' '
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit([Math]::Max(1000, $TimeoutSec * 1000))) {
        try { $process.Kill() } catch { }
        throw "Process '$FilePath' timed out after $TimeoutSec seconds."
    }
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    return [pscustomobject]@{
        ExitCode = $process.ExitCode
        StdOut   = $stdout
        StdErr   = $stderr
    }
}

function Get-HwCimInstanceSafe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ClassName,
        [string]$Namespace = 'root\cimv2',
        [hashtable]$Filter = @{}
    )
    try {
        if ($Filter.Count -gt 0) {
            return @(Get-CimInstance -ClassName $ClassName -Namespace $Namespace -Filter (($Filter.GetEnumerator() | ForEach-Object { "$($_.Key)='$($_.Value)'" }) -join ' AND ') -ErrorAction Stop)
        }
        return @(Get-CimInstance -ClassName $ClassName -Namespace $Namespace -ErrorAction Stop)
    } catch {
        return @()
    }
}

function Get-HwFileVersionSafe {
    [CmdletBinding()]
    param([string]$Path)
    try {
        if (Test-Path -LiteralPath $Path) {
            return (Get-Item -LiteralPath $Path).VersionInfo.FileVersion
        }
    } catch { }
    return $null
}

function Get-HwFreeDriveLetters {
    [CmdletBinding()]
    param()
    $used = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    return @('C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z' | Where-Object { $used -notcontains $_ })
}
