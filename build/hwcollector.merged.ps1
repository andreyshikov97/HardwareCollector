#requires -Version 5.1
<#
    HwCollector 1.0.3 - universal Windows hardware metrics collector for Zabbix.

    The Windows service ('HwCollector', hwcollector-service.exe) runs two
    independent collection schedules and writes two JSON documents:

      * State     - variable metrics and component models every 15 minutes
                    (out\hw_state.json);
      * Inventory - S/N, P/N, part numbers and configuration hashes twice a
                    day (out\hw_inventory.json).

    Zabbix Agent 2 reads the files through UserParameters:
      hwmetrics.state.get     -> hwcollector.exe -Mode GetState
      hwinventory.get         -> hwcollector.exe -Mode GetInventory

    Modes:
      State         - collect and atomically write the state JSON document.
      Inventory     - collect and atomically write the inventory JSON document.
      GetState      - print the cached state JSON document (never collects).
      GetInventory  - print the cached inventory JSON document (never collects).
      Stdout        - collect the legacy full document and print it.
      File          - collect the legacy full document into OutputPath.
      Send          - collect and send the full document via zabbix_sender.
      GetCached     - legacy mode: print the cached full document.
#>
[CmdletBinding()]
param(
    [ValidateSet('State', 'Inventory', 'GetState', 'GetInventory', 'Stdout', 'File', 'Send', 'GetCached')]
    [string]$Mode = 'Stdout',
    [string]$ConfigPath,
    [string]$OutputPath,
    [switch]$Pretty,
    [int]$MaxAgeSec = 0,
    [switch]$CollectOnMiss,
    [switch]$NoLog
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$scriptPath = $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($scriptPath)) { $scriptPath = $PSCommandPath }
if ([string]::IsNullOrWhiteSpace($scriptPath)) {
    try { $scriptPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $scriptPath = $null }
}
if ([string]::IsNullOrWhiteSpace($scriptPath)) { $scriptPath = Join-Path (Get-Location).Path 'hwcollector.exe' }
$scriptRoot = Split-Path -Parent $scriptPath
$projectRoot = $scriptRoot
if ((Split-Path -Leaf $scriptRoot) -eq 'src' -and (Test-Path -LiteralPath (Join-Path $scriptRoot 'lib\Common.ps1'))) {
    $projectRoot = Split-Path -Parent $scriptRoot
}
# ---- src\lib\Common.ps1 ----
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

# ---- src\lib\Smbios.ps1 ----
<#
    SMBIOS parsing (raw firmware table). Used for inventory data that WMI does
    not expose reliably: CPU part/serial numbers, motherboard part number,
    exact memory slot population, module part/serial numbers, etc.
#>

if (-not ('HwCollectorFw.Native' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace HwCollectorFw {
    public static class Native {
        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, IntPtr buffer, uint bufferSize);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern uint GetSystemFirmwareTable(uint firmwareTableProviderSignature, uint firmwareTableId, byte[] buffer, uint bufferSize);
    }
}
'@
}

$script:HwSmbiosRawCache = $null

function Get-HwSmbiosRaw {
    [CmdletBinding()]
    param()
    if ($null -ne $script:HwSmbiosRawCache) { return ,$script:HwSmbiosRawCache }

    $signature = [uint32]0x52534D42 # 'RSMB'
    $size = [HwCollectorFw.Native]::GetSystemFirmwareTable($signature, 0, [IntPtr]::Zero, 0)
    if ($size -le 8) {
        throw 'GetSystemFirmwareTable(RSMB) returned no data.'
    }
    $buffer = New-Object byte[] $size
    $written = [HwCollectorFw.Native]::GetSystemFirmwareTable($signature, 0, $buffer, $size)
    if ($written -le 8) {
        throw 'GetSystemFirmwareTable(RSMB) failed.'
    }
    if ($written -lt $buffer.Length) {
        $buffer = $buffer[0..($written - 1)]
    }
    $script:HwSmbiosRawCache = $buffer
    return ,$buffer
}

function Get-HwSmbiosString {
    [CmdletBinding()]
    param($Structure, [int]$Index)
    if ($null -eq $Structure -or $Index -le 0) { return $null }
    $strings = $Structure.Strings
    if ($Index -gt $strings.Count) { return $null }
    return (Test-HwRealString $strings[$Index - 1])
}

function Get-HwSmbiosStructures {
    [CmdletBinding()]
    param([byte[]]$Raw)

    if ($null -eq $Raw) { $Raw = Get-HwSmbiosRaw }
    if ($Raw.Length -lt 16) { throw 'SMBIOS table is too short.' }

    $tableLength = [BitConverter]::ToUInt32($Raw, 4)
    $end = [Math]::Min($Raw.Length, 8 + [int]$tableLength)
    $position = 8
    $result = New-Object System.Collections.Generic.List[object]

    while ($position + 4 -le $end) {
        $type = [int]$Raw[$position]
        $length = [int]$Raw[$position + 1]
        if ($length -lt 4 -or ($position + $length) -gt $end) { break }

        $handle = [BitConverter]::ToUInt16($Raw, $position + 2)
        $bytes = New-Object byte[] $length
        [Array]::Copy($Raw, $position, $bytes, 0, $length)

        $strings = New-Object System.Collections.Generic.List[string]
        $cursor = $position + $length
        while ($cursor -lt $end) {
            if ($Raw[$cursor] -eq 0) {
                # Empty string list: two consecutive NUL bytes end the structure.
                if ($cursor + 1 -lt $end -and $Raw[$cursor + 1] -eq 0) {
                    $cursor += 2
                    break
                }
                $cursor++
                continue
            }
            $start = $cursor
            while ($cursor -lt $end -and $Raw[$cursor] -ne 0) { $cursor++ }
            $text = [Text.Encoding]::ASCII.GetString($Raw, $start, $cursor - $start).Trim()
            $strings.Add($text)
            if ($cursor -lt $end -and $Raw[$cursor] -eq 0) {
                if ($cursor + 1 -lt $end -and $Raw[$cursor + 1] -eq 0) {
                    $cursor += 2
                    break
                }
                $cursor++
            }
        }

        $result.Add([pscustomobject]@{
            Type    = $type
            Handle  = $handle
            Length  = $length
            Bytes   = $bytes
            Strings = $strings.ToArray()
            Offset  = $position
        })

        if ($type -eq 127) { break }
        if ($cursor -le $position) { break }
        $position = $cursor
    }
    return $result.ToArray()
}

function Get-HwSmbiosMemoryTypeName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'DRAM'; 0x04 = 'EDRAM'; 0x05 = 'VRAM';
        0x06 = 'SRAM'; 0x07 = 'RAM'; 0x08 = 'ROM'; 0x09 = 'FLASH'; 0x0A = 'EEPROM';
        0x0B = 'FEPROM'; 0x0C = 'EPROM'; 0x0D = 'CDRAM'; 0x0E = '3DRAM'; 0x0F = 'SDRAM';
        0x10 = 'SGRAM'; 0x11 = 'RDRAM'; 0x12 = 'DDR'; 0x13 = 'DDR2'; 0x14 = 'DDR2 FB-DIMM';
        0x18 = 'DDR3'; 0x19 = 'FBD2'; 0x1A = 'DDR4'; 0x1B = 'LPDDR'; 0x1C = 'LPDDR2';
        0x1D = 'LPDDR3'; 0x1E = 'LPDDR4'; 0x1F = 'Logical non-volatile device';
        0x20 = 'HBM'; 0x21 = 'HBM2'; 0x22 = 'DDR5'; 0x23 = 'LPDDR5'; 0x24 = 'HBM3'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return "Unknown (0x{0:X2})" -f $Code
}

function Get-HwSmbiosChassisTypeName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'Desktop'; 0x04 = 'Low Profile Desktop';
        0x05 = 'Pizza Box'; 0x06 = 'Mini Tower'; 0x07 = 'Tower'; 0x08 = 'Portable';
        0x09 = 'Laptop'; 0x0A = 'Notebook'; 0x0B = 'Hand Held'; 0x0C = 'Docking Station';
        0x0D = 'All in One'; 0x0E = 'Sub Notebook'; 0x0F = 'Space-saving'; 0x10 = 'Lunch Box';
        0x11 = 'Main Server Chassis'; 0x12 = 'Expansion Chassis'; 0x13 = 'Sub Chassis';
        0x14 = 'Bus Expansion Chassis'; 0x15 = 'Peripheral Chassis'; 0x16 = 'RAID Chassis';
        0x17 = 'Rack Mount Chassis'; 0x18 = 'Sealed-case PC'; 0x19 = 'Multi-system Chassis';
        0x1A = 'Compact PCI'; 0x1B = 'Advanced TCA'; 0x1C = 'Blade'; 0x1D = 'Blade Enclosure';
        0x1E = 'Tablet'; 0x1F = 'Convertible'; 0x20 = 'Detachable'; 0x21 = 'IoT Gateway';
        0x22 = 'Embedded PC'; 0x23 = 'Mini PC'; 0x24 = 'Stick PC'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return 'Unknown'
}

function Get-HwSmbiosFormFactorName {
    [CmdletBinding()]
    param([int]$Code)
    $map = @{
        0x01 = 'Other'; 0x02 = 'Unknown'; 0x03 = 'SIMM'; 0x04 = 'SIP'; 0x05 = 'Chip';
        0x06 = 'DIP'; 0x07 = 'ZIP'; 0x08 = 'Proprietary Card'; 0x09 = 'DIMM';
        0x0A = 'TSOP'; 0x0B = 'Row of chips'; 0x0C = 'RIMM'; 0x0D = 'SODIMM';
        0x0E = 'SRIMM'; 0x0F = 'FB-DIMM'; 0x10 = 'Die'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return 'Unknown'
}

function Get-HwSmbiosData {
    [CmdletBinding()]
    param()
    $raw = Get-HwSmbiosRaw
    $structures = Get-HwSmbiosStructures -Raw $raw

    $system = [ordered]@{
        manufacturer = $null; product = $null; version = $null; serial_number = $null;
        uuid = $null; sku = $null; family = $null
    }
    $board = [ordered]@{
        manufacturer = $null; product = $null; version = $null; serial_number = $null;
        asset_tag = $null; board_type = $null
    }
    $bios = [ordered]@{ vendor = $null; version = $null; release_date = $null }
    $chassis = [ordered]@{ type = $null; type_code = $null; lock_present = $null; asset_tag = $null; sku = $null }
    $processors = New-Object System.Collections.Generic.List[object]
    $memorySlots = New-Object System.Collections.Generic.List[object]
    $memoryArray = [ordered]@{ slots_total = $null; max_capacity_gb = $null; error_correction = $null }

    foreach ($structure in $structures) {
        $bytes = $structure.Bytes
        switch ($structure.Type) {
            1 {
                $system.manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $system.product = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                $system.version = Get-HwSmbiosString $structure ([int]$bytes[0x06])
                $system.serial_number = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                if ($bytes.Length -ge 0x19) {
                    try {
                        $uuidBytes = [byte[]]$bytes[0x08..0x17]
                        $system.uuid = [guid]::new($uuidBytes).Guid
                    } catch {
                        $system.uuid = $null
                    }
                }
                if ($bytes.Length -ge 0x1A) { $system.sku = Get-HwSmbiosString $structure ([int]$bytes[0x19]) }
                if ($bytes.Length -ge 0x1B) { $system.family = Get-HwSmbiosString $structure ([int]$bytes[0x1A]) }
            }
            2 {
                $board.manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $board.product = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                $board.version = Get-HwSmbiosString $structure ([int]$bytes[0x06])
                $board.serial_number = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                $board.asset_tag = Get-HwSmbiosString $structure ([int]$bytes[0x08])
                if ($bytes.Length -ge 0x0E) { $board.board_type = [int]$bytes[0x0D] }
            }
            0 {
                $bios.vendor = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $bios.version = Get-HwSmbiosString $structure ([int]$bytes[0x05])
                if ($bytes.Length -ge 0x09) {
                    $date = Get-HwSmbiosString $structure ([int]$bytes[0x08])
                    if ($date -match '^\d{2}/\d{2}/\d{4}$') {
                        try { $date = ([datetime]::ParseExact($date, 'MM/dd/yyyy', [Globalization.CultureInfo]::InvariantCulture)).ToString('yyyy-MM-dd') } catch { }
                    }
                    $bios.release_date = $date
                }
            }
            3 {
                # SMBIOS type 3 (System Enclosure): 0x04 manufacturer,
                # 0x05 type (bit 7 lock, bits 0..6 chassis type), 0x06 version,
                # 0x07 serial, 0x08 asset tag, 0x09 SKU.
                if ($bytes.Length -ge 0x07) {
                    $chassis.lock_present = [bool]($bytes[0x05] -band 0x80)
                    $chassis.type_code = [int]($bytes[0x05] -band 0x7F)
                    $chassis.type = Get-HwSmbiosChassisTypeName $chassis.type_code
                }
                if ($bytes.Length -ge 0x09) { $chassis.asset_tag = Get-HwSmbiosString $structure ([int]$bytes[0x08]) }
                if ($bytes.Length -ge 0x0A) { $chassis.sku = Get-HwSmbiosString $structure ([int]$bytes[0x09]) }
            }
            4 {
                $socket = Get-HwSmbiosString $structure ([int]$bytes[0x04])
                $manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x07])
                $version = Get-HwSmbiosString $structure ([int]$bytes[0x10])
                $serial = $null
                $part = $null
                if ($bytes.Length -ge 0x23) {
                    $serial = Get-HwSmbiosString $structure ([int]$bytes[0x20])
                    $part = Get-HwSmbiosString $structure ([int]$bytes[0x22])
                }
                $cores = $null; $threads = $null; $coresEnabled = $null
                if ($bytes.Length -ge 0x26) {
                    $cores = [int]$bytes[0x23]
                    $coresEnabled = [int]$bytes[0x24]
                    $threads = [int]$bytes[0x25]
                }
                if ($bytes.Length -ge 0x2E) {
                    if ($cores -eq 0xFF) {
                        $cores2 = [BitConverter]::ToUInt16($bytes, 0x2A)
                        if ($cores2 -gt 0) { $cores = $cores2 }
                    }
                    if ($coresEnabled -eq 0xFF) {
                        $enabled2 = [BitConverter]::ToUInt16($bytes, 0x2C)
                        if ($enabled2 -gt 0) { $coresEnabled = $enabled2 }
                    }
                    if ($threads -eq 0xFF) {
                        $threads2 = [BitConverter]::ToUInt16($bytes, 0x28)
                        if ($threads2 -gt 0) { $threads = $threads2 }
                    }
                }
                $maxSpeed = $null; $currentSpeed = $null
                if ($bytes.Length -ge 0x18) {
                    $maxSpeed = [BitConverter]::ToUInt16($bytes, 0x14)
                    $currentSpeed = [BitConverter]::ToUInt16($bytes, 0x16)
                }
                $processors.Add([pscustomobject]@{
                    socket          = $socket
                    manufacturer    = $manufacturer
                    version         = $version
                    serial_number   = $serial
                    part_number     = $part
                    cores           = $cores
                    cores_enabled   = $coresEnabled
                    threads         = $threads
                    max_speed_mhz   = if ($maxSpeed -gt 0) { $maxSpeed } else { $null }
                    current_speed_mhz = if ($currentSpeed -gt 0) { $currentSpeed } else { $null }
                })
            }
            16 {
                $slots = [BitConverter]::ToUInt16($bytes, 0x0D)
                $memoryArray.slots_total = $slots
                $maxKb = [BitConverter]::ToUInt32($bytes, 0x07)
                if ($maxKb -eq 0x80000000 -and $bytes.Length -ge 0x17) {
                    $maxBytes = [BitConverter]::ToUInt64($bytes, 0x0F)
                    if ($maxBytes -gt 0) { $memoryArray.max_capacity_gb = Get-HwRound ($maxBytes / 1GB) 2 }
                } elseif ($maxKb -gt 0 -and $maxKb -ne 0xFFFFFFFF) {
                    $memoryArray.max_capacity_gb = Get-HwRound ($maxKb / 1024 / 1024) 2
                }
                $memoryArray.error_correction = [int]$bytes[0x06]
            }
            17 {
                $sizeCode = [BitConverter]::ToUInt16($bytes, 0x0C)
                $sizeMb = $null
                if ($sizeCode -eq 0x7FFF -and $bytes.Length -ge 0x20) {
                    $extended = [BitConverter]::ToUInt32($bytes, 0x1C) -band 0x7FFFFFFF
                    if ($extended -gt 0) { $sizeMb = $extended }
                } elseif ($sizeCode -gt 0 -and $sizeCode -ne 0xFFFF) {
                    $sizeMb = $sizeCode
                }
                $memoryType = [int]$bytes[0x12]
                $speed = $null; $configuredSpeed = $null
                if ($bytes.Length -ge 0x17) { $speed = [BitConverter]::ToUInt16($bytes, 0x15) }
                if ($bytes.Length -ge 0x22) { $configuredSpeed = [BitConverter]::ToUInt16($bytes, 0x20) }
                if ($speed -eq 0) { $speed = $null }
                if ($configuredSpeed -eq 0) { $configuredSpeed = $null }
                $voltage = $null
                if ($bytes.Length -ge 0x28) {
                    $voltageMv = [BitConverter]::ToUInt16($bytes, 0x26)
                    if ($voltageMv -gt 0 -and $voltageMv -ne 0xFFFF) { $voltage = $voltageMv }
                }
                $slot = Get-HwSmbiosString $structure ([int]$bytes[0x10])
                $bank = Get-HwSmbiosString $structure ([int]$bytes[0x11])
                $manufacturer = Get-HwSmbiosString $structure ([int]$bytes[0x17])
                $serial = Get-HwSmbiosString $structure ([int]$bytes[0x18])
                $asset = Get-HwSmbiosString $structure ([int]$bytes[0x19])
                $part = Get-HwSmbiosString $structure ([int]$bytes[0x1A])
                $formFactor = [int]$bytes[0x0E]
                $memorySlots.Add([pscustomobject]@{
                    slot                 = $slot
                    bank                 = $bank
                    size_mb              = if ($null -ne $sizeMb) { [int]$sizeMb } else { $null }
                    size_gb              = if ($null -ne $sizeMb) { Get-HwRound ($sizeMb / 1024) 2 } else { $null }
                    installed            = ($null -ne $sizeMb -and $sizeMb -gt 0)
                    memory_type          = Get-HwSmbiosMemoryTypeName $memoryType
                    memory_type_code     = $memoryType
                    form_factor          = Get-HwSmbiosFormFactorName $formFactor
                    speed_mts            = $speed
                    configured_speed_mts = $configuredSpeed
                    voltage_mv           = $voltage
                    manufacturer         = $manufacturer
                    part_number          = $part
                    serial_number        = $serial
                    asset_tag            = $asset
                    device_set           = [int]$bytes[0x0F]
                })
            }
        }
    }

    # Fallback: if type 16 was not present, count slots from type 17 entries.
    if ($null -eq $memoryArray.slots_total -and $memorySlots.Count -gt 0) {
        $memoryArray.slots_total = $memorySlots.Count
    }

    return [pscustomobject]@{
        available    = $true
        version      = ('{0}.{1}' -f $raw[1], $raw[2])
        system       = [pscustomobject]$system
        board        = [pscustomobject]$board
        bios         = [pscustomobject]$bios
        chassis      = [pscustomobject]$chassis
        processors   = $processors.ToArray()
        memory_slots = $memorySlots.ToArray()
        memory_array = [pscustomobject]$memoryArray
        structure_count = @($structures).Count
    }
}

# ---- src\lib\Sensors.Lhm.ps1 ----
<#
    LibreHardwareMonitor integration.
    The library is loaded in-process (no GUI/service required).
    It must be deployed to an ASCII-only path (C:\ProgramData\HWCollector\lib)
    because Windows PowerShell Add-Type cannot load assemblies from paths that
    contain non-ASCII characters.
#>

function Get-HwLhmSnapshot {
    [CmdletBinding()]
    param(
        [string]$LibraryPath,
        [switch]$Enabled
    )

    $result = [ordered]@{
        available      = $false
        version        = $null
        error          = $null
        hardware_count = 0
        sensor_count   = 0
        hardware       = @()
        sensors        = @()
    }

    if (-not $Enabled) { $result.error = 'Disabled by configuration.'; return [pscustomobject]$result }
    if ([string]::IsNullOrWhiteSpace($LibraryPath) -or -not (Test-Path -LiteralPath $LibraryPath)) {
        $result.error = "LibreHardwareMonitorLib.dll not found: $LibraryPath"
        return [pscustomobject]$result
    }

    try {
        if (-not ('LibreHardwareMonitor.Hardware.Computer' -as [type])) {
            Add-Type -Path $LibraryPath -ErrorAction Stop
        }
        $result.version = (Get-Item -LiteralPath $LibraryPath).VersionInfo.FileVersion
        $computer = New-Object LibreHardwareMonitor.Hardware.Computer
        $computer.IsCpuEnabled = $true
        $computer.IsGpuEnabled = $true
        $computer.IsMotherboardEnabled = $true
        $computer.IsControllerEnabled = $true
        $computer.IsMemoryEnabled = $true
        $computer.IsStorageEnabled = $true
        $computer.Open()
        try {
            Start-Sleep -Milliseconds 600
            $hardwareIndex = 0
            $sensors = New-Object System.Collections.Generic.List[object]
            $hardwareList = New-Object System.Collections.Generic.List[object]

            foreach ($hardware in @($computer.Hardware)) {
                $hardwareIndex++
                try { $hardware.Update() } catch { }
                $hardwareList.Add([pscustomobject]@{
                    type  = [string]$hardware.HardwareType
                    name  = [string]$hardware.Name
                    index = $hardwareIndex
                    parent = $null
                })
                if ($hardware.Sensors) {
                    foreach ($sensor in @($hardware.Sensors)) {
                        if ($null -eq $sensor.Value) { continue }
                        $sensors.Add([pscustomobject]@{
                            hardware_type  = [string]$hardware.HardwareType
                            hardware_name  = [string]$hardware.Name
                            hardware_index = $hardwareIndex
                            sensor_type    = [string]$sensor.SensorType
                            name           = [string]$sensor.Name
                            value          = [double]$sensor.Value
                            identifier     = [string]$sensor.Identifier
                        })
                    }
                }
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                    $hardwareList.Add([pscustomobject]@{
                        type  = [string]$subHardware.HardwareType
                        name  = [string]$subHardware.Name
                        index = $hardwareIndex
                        parent = [string]$hardware.Name
                    })
                    if ($subHardware.Sensors) {
                        foreach ($sensor in @($subHardware.Sensors)) {
                            if ($null -eq $sensor.Value) { continue }
                            $sensors.Add([pscustomobject]@{
                                hardware_type  = [string]$subHardware.HardwareType
                                hardware_name  = [string]$subHardware.Name
                                hardware_index = $hardwareIndex
                                sensor_type    = [string]$sensor.SensorType
                                name           = [string]$sensor.Name
                                value          = [double]$sensor.Value
                                identifier     = [string]$sensor.Identifier
                            })
                        }
                    }
                }
            }

            # Second pass improves the first value of rate/power sensors.
            Start-Sleep -Milliseconds 400
            foreach ($hardware in @($computer.Hardware)) {
                try { $hardware.Update() } catch { }
                foreach ($subHardware in @($hardware.SubHardware)) {
                    try { $subHardware.Update() } catch { }
                }
            }
            foreach ($sensor in $sensors) {
                $hardware = $computer.Hardware | Where-Object { [string]$_.Name -eq $sensor.hardware_name -and [string]$_.HardwareType -eq $sensor.hardware_type } | Select-Object -First 1
                $sourceSensor = $null
                if ($hardware) {
                    $sourceSensor = @($hardware.Sensors) | Where-Object { [string]$_.Identifier -eq $sensor.identifier } | Select-Object -First 1
                    if ($null -eq $sourceSensor) {
                        foreach ($sub in @($hardware.SubHardware)) {
                            $sourceSensor = @($sub.Sensors) | Where-Object { [string]$_.Identifier -eq $sensor.identifier } | Select-Object -First 1
                            if ($sourceSensor) { break }
                        }
                    }
                }
                if ($sourceSensor -and $null -ne $sourceSensor.Value) {
                    $sensor.value = [double]$sourceSensor.Value
                }
            }

            $result.available = $true
            $result.hardware_count = $hardwareList.Count
            $result.sensor_count = $sensors.Count
            $result.hardware = $hardwareList.ToArray()
            $result.sensors = $sensors.ToArray()
        } finally {
            try { $computer.Close() } catch { }
        }
    } catch {
        $result.error = $_.Exception.Message
    }
    return [pscustomobject]$result
}

function Get-HwLhmSensorValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Snapshot,
        [string[]]$HardwareType,
        [Parameter(Mandatory = $true)][string]$SensorType,
        [string]$NamePattern,
        [string[]]$ExcludePattern,
        [switch]$Maximum
    )
    if ($null -eq $Snapshot -or -not $Snapshot.available) { return $null }
    $values = New-Object System.Collections.Generic.List[double]
    foreach ($sensor in @($Snapshot.sensors)) {
        if ($sensor.sensor_type -ne $SensorType) { continue }
        if ($HardwareType -and $HardwareType.Count -gt 0 -and ($HardwareType -notcontains $sensor.hardware_type)) { continue }
        if ($NamePattern -and $sensor.name -notmatch $NamePattern) { continue }
        if ($ExcludePattern) {
            $excluded = $false
            foreach ($pattern in $ExcludePattern) {
                if ($sensor.name -match $pattern) { $excluded = $true; break }
            }
            if ($excluded) { continue }
        }
        $values.Add([double]$sensor.value)
    }
    if ($values.Count -eq 0) { return $null }
    if ($Maximum) { return ($values | Measure-Object -Maximum).Maximum }
    return $values[0]
}

function Get-HwLhmSensors {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$Snapshot, [string]$HardwareType, [string]$SensorType)
    if ($null -eq $Snapshot -or -not $Snapshot.available) { return @() }
    $list = @()
    foreach ($sensor in @($Snapshot.sensors)) {
        if ($HardwareType -and $sensor.hardware_type -ne $HardwareType) { continue }
        if ($SensorType -and $sensor.sensor_type -ne $SensorType) { continue }
        $list += $sensor
    }
    return $list
}

function Test-HwPlausibleTemperature {
    [CmdletBinding()]
    param($Value)
    $number = ConvertTo-HwDouble $Value
    if ($null -eq $number) { return $false }
    return ($number -ge -10 -and $number -le 150)
}

function Test-HwPlausibleVoltage {
    [CmdletBinding()]
    param($Value, [double]$Minimum = 0.1, [double]$Maximum = 24.0)
    $number = ConvertTo-HwDouble $Value
    if ($null -eq $number) { return $false }
    return ($number -ge $Minimum -and $number -le $Maximum)
}

# ---- src\lib\Smart.ps1 ----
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

# ---- src\lib\Providers.ps1 ----
<#
    Inventory, sensor and load providers.
    Every provider is defensive: missing WMI classes, denied access, absent
    sensors or a broken LHM installation must not abort collection.
#>

function Get-HwSystemInfo {
    [CmdletBinding()]
    param($Smbios)
    $result = [ordered]@{
        hostname        = $env:COMPUTERNAME
        manufacturer    = $null
        model           = $null
        serial_number   = $null
        uuid            = $null
        os_name         = $null
        os_version      = $null
        os_build        = $null
        os_architecture = $null
        last_boot       = $null
        is_admin        = (Test-HwAdministrator)
    }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $product = Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction SilentlyContinue
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
        $result.os_name = Test-HwRealString ([string]$os.Caption)
        $result.os_version = Test-HwRealString ([string]$os.Version)
        $result.os_build = Test-HwRealString ([string]$os.BuildNumber)
        $result.os_architecture = Test-HwRealString ([string]$os.OSArchitecture)
        if ($os.LastBootUpTime) {
            try { $result.last_boot = ([datetime]$os.LastBootUpTime).ToString('yyyy-MM-ddTHH:mm:ss') } catch { }
        }
        $manufacturer = $null
        if ($Smbios -and $Smbios.system) { $manufacturer = Test-HwRealString ([string]$Smbios.system.manufacturer) }
        if (-not $manufacturer) { $manufacturer = Test-HwRealString ([string]$computer.Manufacturer) }
        $result.manufacturer = $manufacturer

        $model = $null
        if ($Smbios -and $Smbios.system) { $model = Test-HwRealString ([string]$Smbios.system.product) }
        if (-not $model) { $model = Test-HwRealString ([string]$computer.Model) }
        $result.model = $model

        $serial = $null
        if ($Smbios -and $Smbios.system) { $serial = Test-HwRealString ([string]$Smbios.system.serial_number) }
        if (-not $serial -and $product) { $serial = Test-HwRealString ([string]$product.IdentifyingNumber) }
        if (-not $serial -and $bios) { $serial = Test-HwRealString ([string]$bios.SerialNumber) }
        $result.serial_number = $serial

        if ($product) { $result.uuid = Test-HwRealString ([string]$product.UUID) }
        if (-not $result.uuid -and $Smbios -and $Smbios.system) { $result.uuid = Test-HwRealString ([string]$Smbios.system.uuid) }
    } catch {
        # Keep nulls; the caller records the error.
        throw
    }
    return [pscustomobject]$result
}

function Get-HwPlatformProfile {
    [CmdletBinding()]
    param($Smbios, $Motherboard, $System)

    $result = [ordered]@{
        kind         = 'unknown'
        confidence   = 'low'
        chassis_type = $null
        chassis_code = $null
        manufacturer = $null
        model        = $null
        board        = $null
        reasons      = @()
    }
    $reasons = New-Object System.Collections.ArrayList

    if ($Smbios -and $Smbios.chassis) {
        if ($null -ne $Smbios.chassis.type_code) { $result.chassis_code = [int]$Smbios.chassis.type_code }
        $result.chassis_type = Test-HwRealString ([string]$Smbios.chassis.type)
        if ($null -ne $result.chassis_code) { [void]$reasons.Add(('chassis_code:{0}' -f $result.chassis_code)) }
    }
    if ($System) {
        $result.manufacturer = Test-HwRealString ([string]$System.manufacturer)
        $result.model = Test-HwRealString ([string]$System.model)
    }
    if ($Motherboard) {
        $result.board = Test-HwRealString ([string]$Motherboard.product)
    }

    $code = $result.chassis_code
    $model = [string]$result.model
    $vendor = (@($result.manufacturer, $result.board) | Where-Object { $_ }) -join ' '
    $chassis = [string]$result.chassis_type

    $finish = {
        param([string]$Kind, [string]$Confidence, [string]$Reason)
        $result.kind = $Kind
        $result.confidence = $Confidence
        [void]$reasons.Add($Reason)
        $result.reasons = @($reasons)
        return [pscustomobject]$result
    }

    # 1. Thin clients (HP t5xx/t6xx/t7xx, Wyse, IGEL, Futro): single-purpose
    #    images where the firmware model is the most reliable marker.
    $thinVendor = $vendor -match '(?i)\b(HP|Hewlett[- ]Packard|Dell|Wyse|Fujitsu|IGEL|Praim)\b'
    if ($thinVendor -and ($model -match '(?i)(\bt\d{3}\b|thin\s*client|thinpro|wyse|futro|smart\s*client)')) {
        return (& $finish 'thin_client' 'high' 'model_matches_thin_client')
    }

    # 2. Notebooks: SMBIOS chassis codes 8/9/10/14/30/31/32 or a known
    #    notebook product family (many laptops report a generic chassis).
    $laptopCodes = @(8, 9, 10, 14, 30, 31, 32)
    $laptopChassis = ($null -ne $code -and ($laptopCodes -contains [int]$code))
    if ($laptopChassis -or ($model -match '(?i)(notebook|laptop|elitebook|probook|thinkpad|latitude|inspiron|vostro|folio|chromebook|ideapad|yoga|zenbook|vivobook|surface\s*(pro|book|laptop|go))')) {
        $confidence = if ($laptopChassis) { 'high' } else { 'medium' }
        return (& $finish 'laptop' $confidence 'notebook_form_factor')
    }

    # 3. Net-tops and desktop mini/small form factor (HP ProDesk/EliteDesk
    #    DM/Mini, Lenovo ThinkCentre Tiny, Intel NUC, Dell OptiPlex Micro/MFF).
    $miniCodes = @(15, 35)
    $miniChassis = ($null -ne $code -and ($miniCodes -contains [int]$code))
    if ($miniChassis -or $chassis -match '(?i)^(space-saving|mini pc|pizza box)$' -or
        $model -match '(?i)(\bNUC\b|mini\s*pc|nettop|optiplex\s*(micro|mff)|prodesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|elitedesk\s*\d+\s*(g\d+\s*)?(desktop\s*)?(mini|dm)|thinkcentre\s*(tiny|m\d{3}[a-z]?))') {
        $confidence = if ($miniChassis) { 'high' } else { 'medium' }
        return (& $finish 'mini_pc' $confidence 'mini_pc_form_factor')
    }

    # 4. Servers and rack/blade enclosures.
    $serverCodes = @(17, 22, 23, 28, 29)
    $serverChassis = ($null -ne $code -and ($serverCodes -contains [int]$code))
    if ($serverChassis -or $model -match '(?i)(poweredge|proliant|thinksystem|supermicro|primergy|storage\s*server)') {
        $confidence = if ($serverChassis) { 'high' } else { 'medium' }
        return (& $finish 'server' $confidence 'server_form_factor')
    }

    # 5. Classic desktop: tower/desktop/all-in-one/sealed-case chassis.
    $desktopCodes = @(3, 4, 6, 7, 13, 24)
    $desktopChassis = ($null -ne $code -and ($desktopCodes -contains [int]$code))
    if ($desktopChassis -or $chassis -match '(?i)^(desktop|low profile desktop|mini tower|tower|all in one|sealed-case pc)$') {
        $confidence = if ($desktopChassis) { 'high' } else { 'medium' }
        return (& $finish 'desktop' $confidence 'desktop_form_factor')
    }

    $result.reasons = @($reasons)
    return [pscustomobject]$result
}

function Get-HwCpuInfo {
    [CmdletBinding()]
    param($Smbios, $Sensors, [string]$AcpiTemperature)
    $result = [ordered]@{
        name                  = $null
        manufacturer          = $null
        part_number           = $null
        serial_number         = $null
        processor_id          = $null
        socket                = $null
        cores                 = $null
        threads               = $null
        base_clock_mhz        = $null
        max_clock_mhz         = $null
        current_clock_mhz     = $null
        l2_cache_kb           = $null
        l3_cache_kb           = $null
        load_pct              = $null
        temperature_c         = $null
        temperature_max_core_c = $null
        power_w               = $null
        voltage_v             = $null
        source                = @()
    }
    try {
        $processor = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $smbiosCpu = $null
        if ($Smbios -and $Smbios.processors) { $smbiosCpu = @($Smbios.processors) | Select-Object -First 1 }

        $result.name = Test-HwRealString ([string]$processor.Name)
        if (-not $result.name -and $smbiosCpu) { $result.name = Test-HwRealString ([string]$smbiosCpu.version) }
        $wmiManufacturer = Test-HwRealString ([string]$processor.Manufacturer)
        if ($wmiManufacturer -match 'GenuineIntel') { $result.manufacturer = 'Intel' }
        elseif ($wmiManufacturer -match 'AuthenticAMD') { $result.manufacturer = 'AMD' }
        elseif ($wmiManufacturer) { $result.manufacturer = $wmiManufacturer }
        elseif ($smbiosCpu) { $result.manufacturer = Test-HwRealString ([string]$smbiosCpu.manufacturer) }

        if ($smbiosCpu) {
            $result.part_number = Test-HwRealString ([string]$smbiosCpu.part_number)
            $result.serial_number = Test-HwRealString ([string]$smbiosCpu.serial_number)
            $result.socket = Test-HwRealString ([string]$smbiosCpu.socket)
        }
        if (-not $result.socket) { $result.socket = Test-HwRealString ([string]$processor.SocketDesignation) }
        $result.processor_id = Test-HwRealString ([string]$processor.ProcessorId)
        $result.cores = $processor.NumberOfCores
        $result.threads = $processor.NumberOfLogicalProcessors
        if (-not $result.cores -and $smbiosCpu) { $result.cores = $smbiosCpu.cores }
        if (-not $result.threads -and $smbiosCpu) { $result.threads = $smbiosCpu.threads }
        if ($processor.MaxClockSpeed) { $result.base_clock_mhz = [int]$processor.MaxClockSpeed }
        if ($smbiosCpu -and $smbiosCpu.max_speed_mhz -and $smbiosCpu.max_speed_mhz -le 7000) {
            $result.max_clock_mhz = [int]$smbiosCpu.max_speed_mhz
        }
        if ($processor.L2CacheSize) { $result.l2_cache_kb = [int]$processor.L2CacheSize }
        if ($processor.L3CacheSize) { $result.l3_cache_kb = [int]$processor.L3CacheSize }

        $load = $null
        $temperature = $null
        $coreMax = $null
        $power = $null
        $voltage = $null
        $clock = $null
        if ($Sensors -and $Sensors.available) {
            $load = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Load' -NamePattern '^CPU Total$'
            if ($null -eq $load) { $load = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Load' -NamePattern '^CPU Core Max$' }
            $temperature = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^CPU Package$'
            if ($null -eq $temperature) { $temperature = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^Core Max$' }
            $coreMax = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^Core Max$'
            if ($null -eq $coreMax) {
                $coreMax = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Temperature' -NamePattern '^P-Core|^E-Core|^CPU Core' -Maximum
            }
            $power = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Power' -NamePattern '^CPU Package$'
            $voltage = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Voltage' -NamePattern '^CPU Core$'
            $clock = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Clock' -NamePattern '^P-Core|^E-Core|^CPU Core' -Maximum
            if ($null -ne $temperature -and (Test-HwPlausibleTemperature $temperature)) { $result.temperature_c = Get-HwRound $temperature 1 }
            if ($null -ne $coreMax -and (Test-HwPlausibleTemperature $coreMax)) { $result.temperature_max_core_c = Get-HwRound $coreMax 1 }
            if ($null -ne $power) { $result.power_w = Get-HwRound $power 2 }
            if ($null -ne $voltage -and (Test-HwPlausibleVoltage $voltage 0.2 2.0)) { $result.voltage_v = Get-HwRound $voltage 3 }
            if ($null -ne $clock) { $result.current_clock_mhz = Get-HwRound $clock 0 }
        }
        if ($null -eq $load -and $null -ne $processor.LoadPercentage) { $load = [double]$processor.LoadPercentage }
        if ($null -eq $load) {
            try {
                $counter = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
                $load = [double]$counter.PercentProcessorTime
            } catch { }
        }
        if ($null -ne $load) { $result.load_pct = Get-HwRound $load 2 }
        if ($null -eq $result.temperature_c -and $AcpiTemperature) {
            $acpi = ConvertTo-HwDouble $AcpiTemperature
            if ($acpi -and (Test-HwPlausibleTemperature $acpi)) { $result.temperature_c = Get-HwRound $acpi 1 }
        }
        if ($null -eq $result.current_clock_mhz -and $processor.CurrentClockSpeed) {
            $result.current_clock_mhz = Get-HwRound ([double]$processor.CurrentClockSpeed) 0
        }
        $result.source = @('wmi') + $(if ($smbiosCpu) { @('smbios') } else { @() }) + $(if ($Sensors -and $Sensors.available) { @('lhm') } else { @() })
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwMemoryTypeFromWmi {
    [CmdletBinding()]
    param([int]$Code, [int]$VoltageMv = 0)
    # SMBIOS 3.x memory device types (Win32_PhysicalMemory.SMBIOSMemoryType).
    # DDR3L has no dedicated code: it is DDR3 (0x18) running at 1.35 V, so the
    # configured voltage decides between DDR3 and DDR3L.
    $map = @{
        20 = 'DDR'; 21 = 'DDR2'; 22 = 'DDR2 FB-DIMM'; 23 = 'DDR2 FB-DIMM'; 24 = 'DDR3';
        25 = 'FBD2'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4';
        31 = 'Logical non-volatile device'; 32 = 'HBM'; 33 = 'HBM2'; 34 = 'DDR5'; 35 = 'LPDDR5'; 36 = 'HBM3'
    }
    if (-not $map.ContainsKey($Code)) { return $null }
    $name = $map[$Code]
    if ($name -eq 'DDR3' -and $VoltageMv -ge 1200 -and $VoltageMv -le 1450) { return 'DDR3L' }
    return $name
}

function Get-HwMemoryInfo {
    [CmdletBinding()]
    param($Smbios, $Sensors)
    $result = [ordered]@{
        total_gb        = $null
        used_gb         = $null
        free_gb         = $null
        used_pct        = $null
        type            = $null
        speed_mts       = $null
        voltage_v       = $null
        slots_total     = $null
        slots_used      = $null
        slots_free      = $null
        temperature_max_c = $null
        modules         = @()
        modules_map     = @{}
        slots           = @()
    }
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $wmiModules = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $wmiArray = Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1
    try {
        if ($os) {
            $totalKb = [double]$os.TotalVisibleMemorySize
            $freeKb = [double]$os.FreePhysicalMemory
            if ($totalKb -gt 0) {
                $result.total_gb = Get-HwRound ($totalKb / 1MB) 2
                $result.free_gb = Get-HwRound ($freeKb / 1MB) 2
                $result.used_gb = Get-HwRound (($totalKb - $freeKb) / 1MB) 2
                $result.used_pct = Get-HwRound ((($totalKb - $freeKb) / $totalKb) * 100) 2
            }
        }

        $slots = @()
        if ($Smbios -and $Smbios.memory_slots) {
            $slots = @($Smbios.memory_slots)
        }
        if ($slots.Count -eq 0) {
            foreach ($module in $wmiModules) {
                $slots += [pscustomobject]@{
                    slot = Test-HwRealString ([string]$module.DeviceLocator)
                    bank = Test-HwRealString ([string]$module.BankLabel)
                    size_mb = [int]([double]$module.Capacity / 1MB)
                    installed = $true
                    memory_type = Get-HwMemoryTypeFromWmi -Code ([int]$module.SMBIOSMemoryType) -VoltageMv ([int]$(if ($module.ConfiguredVoltage) { $module.ConfiguredVoltage } else { 0 }))
                    form_factor = $null
                    speed_mts = if ($module.Speed) { [int]$module.Speed } else { $null }
                    configured_speed_mts = if ($module.ConfiguredClockSpeed) { [int]$module.ConfiguredClockSpeed } else { $null }
                    voltage_mv = if ($module.ConfiguredVoltage) { [int]$module.ConfiguredVoltage } else { $null }
                    manufacturer = Test-HwRealString ([string]$module.Manufacturer)
                    part_number = Test-HwRealString ([string]$module.PartNumber)
                    serial_number = Test-HwRealString ([string]$module.SerialNumber)
                    device_set = 0
                }
            }
        }

        $installedIndex = 0
        foreach ($slot in $slots) {
            $installedIndex++
            $slotName = Test-HwRealString ([string]$slot.slot)
            $slotId = Get-HwSafeId -Value $slotName -Fallback ('slot_' + $installedIndex)
            $module = $null
            if ($slot.installed) {
                $module = $wmiModules | Where-Object {
                    ((Test-HwRealString ([string]$_.DeviceLocator)) -eq $slotName) -or
                    ([double]$_.Capacity -eq ([double]$slot.size_mb * 1MB))
                } | Select-Object -First 1
            }
            $moduleObject = [ordered]@{
                id                   = $slotId
                slot                 = $slotName
                bank                 = Test-HwRealString ([string]$slot.bank)
                installed            = [bool]$slot.installed
                size_gb              = Get-HwRound $slot.size_gb 2
                type                 = Test-HwRealString ([string]$slot.memory_type)
                form_factor          = Test-HwRealString ([string]$slot.form_factor)
                speed_mts            = $slot.speed_mts
                configured_speed_mts = $slot.configured_speed_mts
                voltage_v            = if ($slot.voltage_mv) { Get-HwRound ($slot.voltage_mv / 1000) 3 } else { $null }
                manufacturer         = Test-HwRealString ([string]$slot.manufacturer)
                part_number          = Test-HwRealString ([string]$slot.part_number)
                serial_number        = Test-HwRealString ([string]$slot.serial_number)
                temperature_c        = $null
            }
            if ($module) {
                if (-not $moduleObject.manufacturer) { $moduleObject.manufacturer = Test-HwRealString ([string]$module.Manufacturer) }
                if (-not $moduleObject.part_number) { $moduleObject.part_number = Test-HwRealString ([string]$module.PartNumber) }
                if (-not $moduleObject.serial_number) { $moduleObject.serial_number = Test-HwRealString ([string]$module.SerialNumber) }
                if (-not $moduleObject.voltage_v -and $module.ConfiguredVoltage) { $moduleObject.voltage_v = Get-HwRound ([double]$module.ConfiguredVoltage / 1000) 3 }
                if (-not $moduleObject.type) {
                    $moduleObject.type = Get-HwMemoryTypeFromWmi -Code ([int]$module.SMBIOSMemoryType) -VoltageMv ([int]$(if ($module.ConfiguredVoltage) { $module.ConfiguredVoltage } else { 0 }))
                } elseif ($moduleObject.type -eq 'DDR3' -and $moduleObject.voltage_v -ge 1.2 -and $moduleObject.voltage_v -le 1.45) {
                    $moduleObject.type = 'DDR3L'
                }
                if (-not $moduleObject.speed_mts -and $module.Speed) { $moduleObject.speed_mts = [int]$module.Speed }
                if (-not $moduleObject.configured_speed_mts -and $module.ConfiguredClockSpeed) { $moduleObject.configured_speed_mts = [int]$module.ConfiguredClockSpeed }
                if (-not $moduleObject.size_gb -and $module.Capacity) { $moduleObject.size_gb = Get-HwRound ([double]$module.Capacity / 1GB) 2 }
            }
            $result.slots += [pscustomobject]$moduleObject
            if ($moduleObject.installed) { $result.modules += [pscustomobject]$moduleObject }
        }

        # Attach LHM DIMM temperatures.
        if ($Sensors -and $Sensors.available) {
            $dimmSensors = @()
            foreach ($sensor in @($Sensors.sensors)) {
                if ($sensor.hardware_type -ne 'Memory') { continue }
                if ($sensor.sensor_type -ne 'Temperature') { continue }
                if ($sensor.name -notmatch '^DIMM') { continue }
                if ($sensor.hardware_name -match 'Total Memory|Virtual Memory') { continue }
                $dimmSensors += $sensor
            }
            $dimmIndex = 0
            foreach ($module in $result.modules) {
                $match = $null
                if ($module.part_number) {
                    $match = $dimmSensors | Where-Object { $_.hardware_name -match [regex]::Escape($module.part_number.Substring(0, [Math]::Min(10, $module.part_number.Length))) } | Select-Object -First 1
                }
                if (-not $match -and $dimmIndex -lt $dimmSensors.Count) { $match = $dimmSensors[$dimmIndex] }
                if ($match -and (Test-HwPlausibleTemperature $match.value)) {
                    $module.temperature_c = Get-HwRound $match.value 2
                }
                $dimmIndex++
            }
        }

        $result.modules_map = @{}
        foreach ($module in $result.modules) {
            $result.modules_map[$module.id] = $module
        }
        $installed = @($result.modules)
        $result.slots_used = $installed.Count
        $result.slots_total = if ($Smbios -and $Smbios.memory_array.slots_total) { [int]$Smbios.memory_array.slots_total } elseif ($wmiArray) { [int]$wmiArray.MemoryDevices } else { $slots.Count }
        $result.slots_free = [Math]::Max(0, $result.slots_total - $result.slots_used)
        if ($null -eq $result.total_gb) {
            $sumGb = ($installed | Measure-Object -Property size_gb -Sum).Sum
            if ($sumGb) { $result.total_gb = Get-HwRound $sumGb 2 }
        }
        $types = @($installed | Where-Object { $_.type } | Select-Object -ExpandProperty type -Unique)
        if ($types.Count -eq 1) { $result.type = $types[0] } elseif ($types.Count -gt 1) { $result.type = 'Mixed' }
        $speeds = @($installed | Where-Object { $_.configured_speed_mts } | Select-Object -ExpandProperty configured_speed_mts -Unique)
        if ($speeds.Count -eq 0) { $speeds = @($installed | Where-Object { $_.speed_mts } | Select-Object -ExpandProperty speed_mts -Unique) }
        if ($speeds.Count -eq 1) { $result.speed_mts = $speeds[0] } elseif ($speeds.Count -gt 1) { $result.speed_mts = ($speeds | Measure-Object -Minimum).Minimum }
        $voltages = @($installed | Where-Object { $_.voltage_v } | Select-Object -ExpandProperty voltage_v -Unique)
        if ($voltages.Count -gt 0) { $result.voltage_v = $voltages[0] }
        $temps = @($installed | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $result.temperature_max_c = ($temps | Measure-Object -Maximum).Maximum }
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwPciVendorName {
    [CmdletBinding()]
    param([string]$VendorId)
    $map = @{
        '10DE' = 'NVIDIA'; '1002' = 'AMD'; '8086' = 'Intel'; '1AF4' = 'Red Hat';
        '1A03' = 'ASPEED'; '15AD' = 'VMware'; '80EE' = 'VirtualBox'; '1234' = 'QEMU';
        '102B' = 'Matrox'; '13B5' = 'ARM'
    }
    if ($VendorId -and $map.ContainsKey($VendorId.ToUpperInvariant())) { return $map[$VendorId.ToUpperInvariant()] }
    return $null
}

function Get-HwBoardPartnerName {
    [CmdletBinding()]
    param([string]$VendorId)
    $map = @{
        '1043' = 'ASUS'; '1462' = 'MSI'; '1458' = 'Gigabyte'; '3842' = 'EVGA';
        '19DA' = 'Zotac'; '196E' = 'PNY'; '10B0' = 'Gainward'; '1B4C' = 'Galax';
        '1682' = 'XFX'; '1EAE' = 'Sapphire'; '1DA2' = 'PowerColor'; '148C' = 'PowerColor';
        '1787' = 'ASRock'; '1569' = 'Palit'; '1ACC' = 'PNY'; '1028' = 'Dell';
        '103C' = 'HP'; '17AA' = 'Lenovo'; '104D' = 'Sony'; '106B' = 'Apple'
    }
    if ($VendorId -and $map.ContainsKey($VendorId.ToUpperInvariant())) { return $map[$VendorId.ToUpperInvariant()] }
    return $null
}

function Get-HwVramType {
    [CmdletBinding()]
    param([string]$Name, [string]$Vendor)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $n = $Name.ToUpperInvariant()
    if ($Vendor -eq 'NVIDIA') {
        if ($n -match 'RTX\s*40(60|4050)') { return 'GDDR6' }
        if ($n -match 'RTX\s*(4090|4080|4070|4060)') { return 'GDDR6X' }
        if ($n -match 'RTX\s*30(90|80|70\s*TI)') { return 'GDDR6X' }
        if ($n -match 'RTX\s*30(70|60|50)') { return 'GDDR6' }
        if ($n -match 'RTX\s*20|GTX\s*16') { return 'GDDR6' }
        if ($n -match 'GTX\s*10(80|70)|GTX\s*1080') { return 'GDDR5X' }
        if ($n -match 'GTX|QUADRO|TESLA') { return 'GDDR5' }
    }
    if ($Vendor -eq 'AMD') {
        if ($n -match 'RX\s*7[0-9]{3}|RX\s*6[0-9]{3}|RX\s*5[0-9]{3}') { return 'GDDR6' }
        if ($n -match 'RADEON\s*VII|VEGA') { return 'HBM2' }
        if ($n -match 'FURY|R9\s*FURY') { return 'HBM' }
        if ($n -match 'RX\s*[4-5][0-9]{2}') { return 'GDDR5' }
    }
    if ($Vendor -eq 'Intel') {
        if ($n -match 'ARC') { return 'GDDR6' }
        if ($n -match 'GRAPHICS') { return 'Shared' }
    }
    return $null
}

function Get-HwNvidiaSmiData {
    [CmdletBinding()]
    param([string]$NvidiaSmiPath)
    $exe = $null
    if ($NvidiaSmiPath -and (Test-Path -LiteralPath $NvidiaSmiPath)) { $exe = $NvidiaSmiPath }
    if (-not $exe -and (Test-Path 'C:\Windows\System32\nvidia-smi.exe')) { $exe = 'C:\Windows\System32\nvidia-smi.exe' }
    if (-not $exe) { return @() }
    $fields = 'index,name,serial,uuid,pci.device_id,pci.sub_device_id,memory.total,driver_version,vbios_version,temperature.gpu,utilization.gpu,memory.used,fan.speed,power.draw'
    try {
        $run = Invoke-HwProcess -FilePath $exe -ArgumentList @(('--query-gpu=' + $fields), '--format=csv,noheader,nounits') -TimeoutSec 20
        if ($run.ExitCode -ne 0 -and [string]::IsNullOrWhiteSpace($run.StdOut)) { return @() }
        $list = @()
        foreach ($line in ($run.StdOut -split "`r?`n")) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = @($line -split ',')
            if ($parts.Count -lt 8) { continue }
            $list += [pscustomobject]@{
                index           = ConvertTo-HwDouble $parts[0]
                name            = $parts[1].Trim()
                serial          = Test-HwRealString $parts[2].Trim()
                uuid            = Test-HwRealString $parts[3].Trim()
                pci_device_id   = $parts[4].Trim()
                pci_sub_device  = $parts[5].Trim()
                memory_total_mb = ConvertTo-HwDouble $parts[6]
                driver_version  = $parts[7].Trim()
                vbios_version   = if ($parts.Count -gt 8) { Test-HwRealString $parts[8].Trim() } else { $null }
                temperature_c   = if ($parts.Count -gt 9) { ConvertTo-HwDouble $parts[9] } else { $null }
                load_pct        = if ($parts.Count -gt 10) { ConvertTo-HwDouble $parts[10] } else { $null }
                memory_used_mb  = if ($parts.Count -gt 11) { ConvertTo-HwDouble $parts[11] } else { $null }
                fan_speed_pct   = if ($parts.Count -gt 12) { ConvertTo-HwDouble $parts[12] } else { $null }
                power_w         = if ($parts.Count -gt 13) { ConvertTo-HwDouble $parts[13] } else { $null }
            }
        }
        return $list
    } catch {
        return @()
    }
}

function Get-HwGpuInfo {
    [CmdletBinding()]
    param($Sensors, [string]$NvidiaSmiPath)
    $result = [ordered]@{
        count   = 0
        gpus    = @()
        gpu_map = @{}
    }
    try {
        $controllers = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
    } catch {
        return [pscustomobject]$result
    }
    $nvidia = @(Get-HwNvidiaSmiData -NvidiaSmiPath $NvidiaSmiPath)
    $lhmGpus = @()
    if ($Sensors -and $Sensors.available) {
        $lhmGpus = @($Sensors.hardware | Where-Object { $_.type -match '^Gpu' })
    }
    $usedLhmNames = @()
    $index = 0
    foreach ($controller in $controllers) {
        $name = Test-HwRealString ([string]$controller.Name)
        if (-not $name) { continue }
        if ($name -match 'Microsoft Basic Display|Remote Display|Parsec|Citrix|VMware SVGA|VirtualBox|Hyper-V') { continue }
        $pnp = [string]$controller.PNPDeviceID
        $vendorId = $null; $deviceId = $null; $subVendor = $null; $subDevice = $null
        if ($pnp -match 'VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})&SUBSYS_([0-9A-F]{8})') {
            $vendorId = $Matches[1]; $deviceId = $Matches[2]
            $subsys = $Matches[3]
            $subDevice = $subsys.Substring(0, 4)
            $subVendor = $subsys.Substring(4, 4)
        }
        $vendor = Get-HwPciVendorName $vendorId
        if (-not $vendor) {
            if ($name -match 'NVIDIA') { $vendor = 'NVIDIA' }
            elseif ($name -match 'AMD|Radeon') { $vendor = 'AMD' }
            elseif ($name -match 'Intel') { $vendor = 'Intel' }
        }
        $smi = $null
        if ($nvidia.Count -gt 0) {
            $smi = $nvidia | Where-Object { $_.name -eq $name } | Select-Object -First 1
            if (-not $smi -and $index -lt $nvidia.Count) { $smi = $nvidia[$index] }
        }
        $lhm = $null
        foreach ($candidate in $lhmGpus) {
            if ($usedLhmNames -contains $candidate.name) { continue }
            if ($candidate.name -eq $name -or $name.Contains($candidate.name) -or $candidate.name.Contains($name)) { $lhm = $candidate; break }
        }
        if (-not $lhm -and $lhmGpus.Count -gt $index) {
            $candidate = $lhmGpus[$index]
            if ($usedLhmNames -notcontains $candidate.name) { $lhm = $candidate }
        }
        if ($lhm) { $usedLhmNames += $lhm.name }
        $lhmHardwareName = if ($lhm) { $lhm.name } else { $name }
        $lhmHardwareType = if ($lhm) { $lhm.type } else { $null }

        $vramTotal = $null; $vramUsed = $null
        $load = $null; $temperature = $null; $hotspot = $null; $memoryTemp = $null
        $fanPct = $null; $fanRpm = $null; $power = $null
        if ($Sensors -and $Sensors.available -and $lhm) {
            $sensorFilter = @{ Snapshot = $Sensors; HardwareType = @($lhmHardwareType) }
            $vramTotal = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^GPU Memory Total$'
            $vramUsed = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^GPU Memory Used$'
            if ($null -eq $vramUsed) { $vramUsed = Get-HwLhmSensorValue @sensorFilter -SensorType 'SmallData' -NamePattern '^D3D Dedicated Memory Used$' }
            $load = Get-HwLhmSensorValue @sensorFilter -SensorType 'Load' -NamePattern '^GPU Core$'
            $temperature = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Core$'
            $hotspot = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Hot Spot$'
            $memoryTemp = Get-HwLhmSensorValue @sensorFilter -SensorType 'Temperature' -NamePattern '^GPU Memory Junction$'
            $fanPct = Get-HwLhmSensorValue @sensorFilter -SensorType 'Control' -NamePattern '^GPU Fan 1$'
            $fanRpm = Get-HwLhmSensorValue @sensorFilter -SensorType 'Fan' -NamePattern '^GPU Fan' -Maximum
            $power = Get-HwLhmSensorValue @sensorFilter -SensorType 'Power' -NamePattern '^GPU Package$'
        }
        if ($null -eq $vramTotal -and $smi -and $smi.memory_total_mb) { $vramTotal = $smi.memory_total_mb }
        if ($null -eq $vramTotal -and $controller.AdapterRAM) {
            $adapterRam = [double]$controller.AdapterRAM
            if ($adapterRam -gt 0) { $vramTotal = Get-HwRound ($adapterRam / 1MB) 0 }
        }
        if ($null -eq $vramUsed -and $smi -and $smi.memory_used_mb) { $vramUsed = $smi.memory_used_mb }
        if ($null -eq $load -and $smi -and $smi.load_pct) { $load = $smi.load_pct }
        if ($null -eq $temperature -and $smi -and $smi.temperature_c) { $temperature = $smi.temperature_c }
        if ($null -eq $fanPct -and $smi -and $smi.fan_speed_pct) { $fanPct = $smi.fan_speed_pct }
        if ($null -eq $power -and $smi -and $smi.power_w) { $power = $smi.power_w }
        $vramPct = $null
        if ($vramTotal -and $vramUsed -and $vramTotal -gt 0) { $vramPct = Get-HwRound (($vramUsed / $vramTotal) * 100) 2 }

        $gpu = [ordered]@{
            id                    = 'gpu' + $index
            index                 = $index
            name                  = $name
            vendor                = $vendor
            manufacturer          = if ($vendor) { $vendor } else { Test-HwRealString ([string]$controller.AdapterCompatibility) }
            board_partner         = Get-HwBoardPartnerName $subVendor
            pn                    = if ($vendorId -and $deviceId) { ('{0}:{1}-{2}:{3}' -f $vendorId, $deviceId, $(if ($subVendor) { $subVendor } else { '0000' }), $(if ($subDevice) { $subDevice } else { '0000' })) } else { $null }
            pn_source             = if ($vendorId -and $deviceId) { 'pci_ids' } else { $null }
            serial_number         = if ($smi) { $smi.serial } else { $null }
            uuid                  = if ($smi) { $smi.uuid } else { $null }
            pnp_device_id         = if ($pnp) { $pnp } else { $null }
            vram_total_mb         = Get-HwRound $vramTotal 0
            vram_used_mb          = Get-HwRound $vramUsed 0
            vram_used_pct         = $vramPct
            vram_type             = Get-HwVramType -Name $name -Vendor $vendor
            driver_version        = if ($smi -and $smi.driver_version) { $smi.driver_version } else { Test-HwRealString ([string]$controller.DriverVersion) }
            driver_version_windows = Test-HwRealString ([string]$controller.DriverVersion)
            driver_date           = if ($controller.DriverDate) { ([datetime]$controller.DriverDate).ToString('yyyy-MM-dd') } else { $null }
            vbios_version         = if ($smi) { $smi.vbios_version } else { $null }
            load_pct              = Get-HwRound $load 2
            temperature_c         = if (Test-HwPlausibleTemperature $temperature) { Get-HwRound $temperature 1 } else { $null }
            hotspot_c             = if (Test-HwPlausibleTemperature $hotspot) { Get-HwRound $hotspot 1 } else { $null }
            memory_temp_c         = if (Test-HwPlausibleTemperature $memoryTemp) { Get-HwRound $memoryTemp 1 } else { $null }
            fan_speed_pct         = Get-HwRound $fanPct 0
            fan_speed_rpm         = Get-HwRound $fanRpm 0
            power_w               = Get-HwRound $power 2
            virtual               = [bool]($name -match 'Virtual|VMware|Hyper-V|Parsec')
        }
        $result.gpus += [pscustomobject]$gpu
        $result.gpu_map[[string]$gpu.id] = [pscustomobject]$gpu
        $index++
    }
    $result.count = @($result.gpus).Count
    return [pscustomobject]$result
}

function Get-HwChipset {
    [CmdletBinding()]
    param($Motherboard)
    $knownAmd = @(
        'A320','B350','X370','B450','X470','A520','B550','X570','TRX40','WRX80',
        'A620','B650','B650E','X670','X670E','TRX50','WRX90',
        # Legacy AMD (AM2/AM3/FM1/FM2): matched by board model only.
        '690G','760G','780G','785G','790GX','870','880G','890FX','890GX','970','990FX','990X',
        'A55','A68H','A75','A78','A85X','A88X'
    )
    # Legacy Intel (LGA775 / Core 2 and the 5-9 series Core i chipsets). Their
    # PnP names carry slash-separated marketing strings such as
    # "82G33/G31/P35/P31", so they are matched by name token, not by a single
    # parenthesised identifier.
    $legacyIntel = @(
        '945G','945GC','945GZ','945P','946GZ','946PL','955X','975X',
        'G31','G33','G35','P31','P35','Q33','Q35','X38',
        'G41','G43','G45','P43','P45','Q43','Q45','B43','B45','X48',
        'X58','X79','X99','X299',
        'ICH7','ICH8','ICH9','ICH10'
    )
    $knownIntel = @(
        'H55','P55','H57','Q57','QM57','HM55','HM57','QS57',
        'H61','B65','Q65','Q67','H67','P67','Z68','HM65','HM67','QM67','QS67','UM67',
        'B75','Q75','Q77','Z75','Z77','H77','HM70','HM75','HM76','HM77','QM77','QS77','UM77',
        'H81','B85','Q85','Q87','Z87','H87','HM86','HM87','QM87',
        'H97','Z97','Q97','C202','C204','C206','C216','C222','C224','C226','C602','C610','C612',
        'H110','B150','Q150','Z170','H170','Q170','C236',
        'B250','Q250','Z270','H270','Q270','C246',
        'H310','B360','H370','Z370','Z390','B365',
        'H410','B460','H470','Z490','W480',
        'H510','B560','H570','Z590','W580',
        'H610','B660','H670','Z690','W680',
        'B760','H770','Z790','W790',
        'Z890','B860','H810','W880'
    )
    $allIntel = @($knownIntel + $legacyIntel)
    $allAmd = @($knownAmd)
    # Try longer codes first so that X670E/B650E win over X670/B650.
    $allIntelSorted = @($allIntel | Sort-Object -Unique | Sort-Object { $_.Length } -Descending)
    $allAmdSorted = @($allAmd | Sort-Object -Unique | Sort-Object { $_.Length } -Descending)
    try {
        $entities = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)
        foreach ($entity in $entities) {
            $name = [string]$entity.Name
            if ($name -notmatch 'LPC|eSPI|ISA bridge|FCH|chipset|PCH') { continue }
            if ($name -match '\(([A-Z]{1,2}\d{2,3}[A-Z]{0,2})\)') {
                $chip = $Matches[1]
                if ($knownAmd -contains $chip) { return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp'; generation = 'modern' } }
                if ($knownIntel -contains $chip) { return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp'; generation = 'modern' } }
                if ($chip -match '^[ABX]') { return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp'; generation = 'modern' } }
                return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp'; generation = 'modern' }
            }
            # Older drivers expose the chipset name without parentheses, e.g.
            # "Intel(R) H77 Express Chipset LPC Controller" or
            # "Intel(R) 82G33/G31/P35/P31 Express DRAM Controller". Skip
            # peripheral controllers that merely mention the chipset family
            # ("7 Series/C216 Chipset Family USB Enhanced Host Controller").
            if ($name -match '(?i)USB|SATA|PCI|Host Controller|SMBus|Audio|RAID|Thermal|Management Engine|Serial') { continue }
            foreach ($chip in $allIntelSorted) {
                if ($name -match ('(^|[^A-Za-z0-9])' + [regex]::Escape($chip) + '([^A-Za-z0-9]|$)')) {
                    $generation = if ($legacyIntel -contains $chip) { 'legacy' } else { 'modern' }
                    return [pscustomobject]@{ name = "Intel $chip"; source = 'pnp_name'; generation = $generation }
                }
            }
            foreach ($chip in $allAmdSorted) {
                if ($name -match ('(^|[^A-Za-z0-9])' + [regex]::Escape($chip) + '([^A-Za-z0-9]|$)')) {
                    return [pscustomobject]@{ name = "AMD $chip"; source = 'pnp_name'; generation = 'modern' }
                }
            }
        }
    } catch { }
    $product = [string]$Motherboard.product
    # Board marketing names often glue the chipset to a prefix/suffix without
    # word boundaries: P8H77-M PRO, P8Z77-V, B650M-DS3H, Z97X-UD5H. Require only
    # that the code is not preceded by a letter and not followed by a digit.
    foreach ($chip in $allIntelSorted) {
        if ($product -match ('(?<![A-Z])' + [regex]::Escape($chip) + '(?![0-9])')) {
            $generation = if ($legacyIntel -contains $chip) { 'legacy' } else { 'modern' }
            return [pscustomobject]@{ name = "Intel $chip"; source = 'board_model'; generation = $generation }
        }
    }
    foreach ($chip in $allAmdSorted) {
        if ($product -match ('(?<![A-Z])' + [regex]::Escape($chip) + '(?![0-9])')) {
            return [pscustomobject]@{ name = "AMD $chip"; source = 'board_model'; generation = 'modern' }
        }
    }
    return [pscustomobject]@{ name = 'Unknown'; source = 'none'; generation = 'unknown' }
}

function Get-HwMotherboardInfo {
    [CmdletBinding()]
    param($Smbios)
    $result = [ordered]@{
        manufacturer  = $null
        product       = $null
        part_number   = $null
        part_number_source = $null
        serial_number = $null
        version       = $null
        chipset       = $null
        chipset_source = $null
        bios_vendor   = $null
        bios_version  = $null
        bios_date     = $null
        board_type    = $null
    }
    try {
        $board = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop
        $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue
        $smbiosBoard = if ($Smbios) { $Smbios.board } else { $null }
        $smbiosSystem = if ($Smbios) { $Smbios.system } else { $null }
        $smbiosBios = if ($Smbios) { $Smbios.bios } else { $null }
        $result.manufacturer = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.manufacturer } else { $null }))
        if (-not $result.manufacturer) { $result.manufacturer = Test-HwRealString ([string]$board.Manufacturer) }
        $result.product = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.product } else { $null }))
        if (-not $result.product) { $result.product = Test-HwRealString ([string]$board.Product) }
        $result.serial_number = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.serial_number } else { $null }))
        if (-not $result.serial_number) { $result.serial_number = Test-HwRealString ([string]$board.SerialNumber) }
        $result.version = Test-HwRealString ([string]$(if ($smbiosBoard) { $smbiosBoard.version } else { $null }))
        if (-not $result.version) { $result.version = Test-HwRealString ([string]$board.Version) }
        if ($smbiosBoard -and $null -ne $smbiosBoard.board_type) { $result.board_type = $smbiosBoard.board_type }
        $result.bios_vendor = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.vendor } else { $null }))
        if (-not $result.bios_vendor -and $bios) { $result.bios_vendor = Test-HwRealString ([string]$bios.Manufacturer) }
        $result.bios_version = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.version } else { $null }))
        if (-not $result.bios_version -and $bios) { $result.bios_version = Test-HwRealString ([string]$bios.SMBIOSBIOSVersion) }
        $result.bios_date = Test-HwRealString ([string]$(if ($smbiosBios) { $smbiosBios.release_date } else { $null }))
        if (-not $result.bios_date -and $bios -and $bios.ReleaseDate) {
            try { $result.bios_date = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') } catch { }
        }
        $productText = [string]$result.product
        if ($productText -match '\(([A-Z0-9]{4,})\)') {
            $result.part_number = $Matches[1]
            $result.part_number_source = 'board_product_parentheses'
        } elseif ($smbiosSystem -and $smbiosSystem.product -and ([string]$smbiosSystem.product -match '^[A-Z0-9-]{4,}$')) {
            $result.part_number = Test-HwRealString ([string]$smbiosSystem.product)
            $result.part_number_source = 'system_product'
        } else {
            $result.part_number = $result.product
            $result.part_number_source = 'board_product'
        }
        $chipset = Get-HwChipset -Motherboard $result
        $result.chipset = $chipset.name
        $result.chipset_source = $chipset.source
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwCoolingInfo {
    [CmdletBinding()]
    param($Sensors, [int]$MaxFanRpm = 6000, $Platform = $null)
    $laptopLike = [bool]($Platform -and ([string]$Platform.kind -in @('laptop', 'thin_client', 'mini_pc')))
    $result = [ordered]@{
        cpu_fan_rpm            = $null
        cpu_fan_present        = $false
        pump_rpm               = $null
        pump_present           = $false
        case_fans_rpm          = @()
        case_fans_running      = 0
        liquid_cooling_present = $false
        liquid_cooling_status  = 'not_detected'
        liquid_cooling_devices = @()
        liquid_cooling_confidence = 'none'
        fans                   = @()
        fans_implausible       = @()
        fan_map                = @{}
    }
    try {
        $aioPattern = 'NZXT|Kraken|Corsair iCUE|Hydro Series|Arctic Liquid|Liquid Freezer|Thermaltake Water|Water 3.0|DeepCool (LT|LS|LE|Mystique)|MAG CORELIQUID|Galahad|Ryujin|ROG Strix LC|MasterLiquid|EK-|AIO|H150i|H115i|H100i|H60|H170i|Silent Loop|Pure Loop|Floe|Liqmax|Enermax'
        $devices = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $aioPattern } | Select-Object -ExpandProperty Name -Unique)
        $result.liquid_cooling_devices = $devices
        if ($Sensors -and $Sensors.available) {
            $fanSensors = @($Sensors.sensors | Where-Object { $_.sensor_type -eq 'Fan' -and $_.hardware_type -match 'Motherboard|SuperIO|EmbeddedController' })
            $controlSensors = @($Sensors.sensors | Where-Object { $_.sensor_type -eq 'Control' -and $_.hardware_type -match 'Motherboard|SuperIO|EmbeddedController' })
            $usedIds = @{}
            $fanIndex = 0
            $pumpSensorSeen = $false
            foreach ($sensor in $fanSensors) {
                $fanIndex++
                $rawRpm = ConvertTo-HwDouble $sensor.value
                $plausible = $null -ne $rawRpm -and $rawRpm -ge 0 -and $rawRpm -le $MaxFanRpm
                $rpm = if ($plausible) { [int][Math]::Round($rawRpm) } else { $null }
                $type = 'case'
                if ($sensor.name -match '(?i)cpu.*fan|fan.*cpu') { $type = 'cpu' }
                elseif ($sensor.name -match '(?i)pump|aio|water') { $type = 'pump' }
                elseif ($laptopLike -and $sensor.name -match '(?i)^(fan|fan\s*#?\d+|system|cooling fan|processor fan)$') { $type = 'cpu' }
                $control = $controlSensors | Where-Object { $_.name -eq $sensor.name -and $_.hardware_name -eq $sensor.hardware_name } | Select-Object -First 1
                $id = Get-HwSafeId -Value $sensor.name -Fallback ('fan_' + $fanIndex)
                if ($usedIds.ContainsKey($id)) { $id = $id + '_' + $fanIndex }
                $usedIds[$id] = $true
                $fan = [pscustomobject]@{
                    id          = $id
                    name        = $sensor.name
                    type        = $type
                    rpm         = $rpm
                    raw_rpm     = if ($null -ne $rawRpm) { Get-HwRound $rawRpm 0 } else { $null }
                    plausible   = $plausible
                    control_pct = if ($control) { Get-HwRound $control.value 0 } else { $null }
                    running     = ($null -ne $rpm -and $rpm -gt 0)
                }
                if (-not $plausible) {
                    $result.fans_implausible += $sensor.name
                    continue
                }
                $result.fans += $fan
                $result.fan_map[$id] = $fan
                if ($type -eq 'cpu' -and $null -ne $rpm) {
                    $result.cpu_fan_present = $true
                    if ($null -eq $result.cpu_fan_rpm) { $result.cpu_fan_rpm = $rpm }
                }
                if ($type -eq 'pump') {
                    # A pump header without a pump reads 0 RPM on most boards, so
                    # pump_present is only claimed when the header actually turns.
                    $pumpSensorSeen = $true
                    if ($null -ne $rpm -and $rpm -gt 0) {
                        $result.pump_present = $true
                        if ($null -eq $result.pump_rpm -or $rpm -gt $result.pump_rpm) { $result.pump_rpm = $rpm }
                    }
                }
                if ($type -eq 'case' -and $null -ne $rpm) { $result.case_fans_rpm += $rpm }
            }
        }
        $result.case_fans_running = @($result.case_fans_rpm | Where-Object { $_ -gt 0 }).Count
        # A detected AIO device implies a pump even when the header sensor is dead.
        if ($devices.Count -gt 0 -and $pumpSensorSeen) { $result.pump_present = $true }
        $pumpRunning = ($null -ne $result.pump_rpm -and $result.pump_rpm -gt 200)
        if ($devices.Count -gt 0 -or $pumpRunning) {
            $result.liquid_cooling_present = $true
            $result.liquid_cooling_status = if ($pumpRunning) { 'ok' } else { 'stopped' }
            $result.liquid_cooling_confidence = if ($devices.Count -gt 0) { 'high' } elseif ($pumpRunning) { 'high' } else { 'medium' }
        } elseif ($result.pump_present) {
            $result.liquid_cooling_confidence = 'medium'
        }
    } catch {
        throw
    }
    return [pscustomobject]$result
}

function Get-HwTemperatureInfo {
    [CmdletBinding()]
    param($Sensors, $Cpu, $Gpus, $Storage)
    $result = [ordered]@{
        cpu_package_c = $null
        cpu_core_max_c = $null
        gpu_core_c    = $null
        gpu_hotspot_c = $null
        gpu_memory_c  = $null
        vrm_c         = $null
        chipset_c     = $null
        motherboard_c = $null
        cpu_socket_c  = $null
        storage_max_c = $null
    }
    if ($Cpu) {
        $result.cpu_package_c = $Cpu.temperature_c
        $result.cpu_core_max_c = $Cpu.temperature_max_core_c
    }
    if ($Gpus -and $Gpus.gpus -and @($Gpus.gpus).Count -gt 0) {
        $first = @($Gpus.gpus)[0]
        $result.gpu_core_c = $first.temperature_c
        $result.gpu_hotspot_c = $first.hotspot_c
        $result.gpu_memory_c = $first.memory_temp_c
    }
    if ($Storage -and $Storage.disks) {
        $temps = @($Storage.disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $result.storage_max_c = ($temps | Measure-Object -Maximum).Maximum }
    }
    if ($Sensors -and $Sensors.available) {
        $boardHardware = @('Motherboard', 'SuperIO', 'EmbeddedController')
        $vrm = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'VRM|MOS' -Maximum
        $chipset = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'PCH|Chipset'
        $board = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern '^System$|^Motherboard$'
        $socket = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Temperature' -NamePattern 'CPU Socket'
        if (Test-HwPlausibleTemperature $vrm) { $result.vrm_c = Get-HwRound $vrm 1 }
        if (Test-HwPlausibleTemperature $chipset) { $result.chipset_c = Get-HwRound $chipset 1 }
        if (Test-HwPlausibleTemperature $board) { $result.motherboard_c = Get-HwRound $board 1 }
        if (Test-HwPlausibleTemperature $socket) { $result.cpu_socket_c = Get-HwRound $socket 1 }
    }
    return [pscustomobject]$result
}

function Get-HwVoltageInfo {
    [CmdletBinding()]
    param($Sensors)
    $result = [ordered]@{
        cmos_battery_v = $null
        cpu_core_v     = $null
        dimm_v         = $null
        rail_12v_v     = $null
        rail_5v_v      = $null
        rail_3v3_v     = $null
        source         = $null
    }
    if ($Sensors -and $Sensors.available) {
        $boardHardware = @('Motherboard', 'SuperIO', 'EmbeddedController')
        $cmos = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern 'CMOS|VBat|RTC|Battery'
        $vcpu = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType @('Cpu') -SensorType 'Voltage' -NamePattern '^CPU Core$'
        $dimm = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^DIMM$|DRAM'
        $v12 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^\+?12V$'
        $v5 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern '^\+?5V$'
        $v33 = Get-HwLhmSensorValue -Snapshot $Sensors -HardwareType $boardHardware -SensorType 'Voltage' -NamePattern 'AVCC3|3V3|3\.3V'
        if (Test-HwPlausibleVoltage $cmos 1.5 4.0) { $result.cmos_battery_v = Get-HwRound $cmos 3; $result.source = 'lhm' }
        if (Test-HwPlausibleVoltage $vcpu 0.2 2.0) { $result.cpu_core_v = Get-HwRound $vcpu 3 }
        if (Test-HwPlausibleVoltage $dimm 0.5 2.5) { $result.dimm_v = Get-HwRound $dimm 3 }
        if (Test-HwPlausibleVoltage $v12 8 16) { $result.rail_12v_v = Get-HwRound $v12 3 }
        if (Test-HwPlausibleVoltage $v5 3.5 7) { $result.rail_5v_v = Get-HwRound $v5 3 }
        if (Test-HwPlausibleVoltage $v33 2.5 4.5) { $result.rail_3v3_v = Get-HwRound $v33 3 }
    }
    return [pscustomobject]$result
}

function Get-HwAcpiThermalTemperature {
    [CmdletBinding()]
    param()
    try {
        $zones = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSAcpi_ThermalZoneTemperature' -ErrorAction Stop)
        $temps = @()
        foreach ($zone in $zones) {
            $celsius = ([double]$zone.CurrentTemperature / 10) - 273.15
            if ($celsius -gt -10 -and $celsius -lt 150) { $temps += $celsius }
        }
        if ($temps.Count -gt 0) { return ($temps | Measure-Object -Maximum).Maximum }
    } catch { }
    return $null
}

function Get-HwDiskPerformance {
    [CmdletBinding()]
    param()
    $result = @{}
    try {
        $counters = @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction Stop)
        foreach ($counter in $counters) {
            $name = [string]$counter.Name
            if ($name -eq '_Total') { continue }
            if ($name -match '^(\d+)(\s|$)') {
                $index = [int]$Matches[1]
                $diskTime = ConvertTo-HwDouble $counter.PercentDiskTime
                $readBps = ConvertTo-HwDouble $counter.DiskReadBytesPerSec
                $writeBps = ConvertTo-HwDouble $counter.DiskWriteBytesPerSec
                $queue = ConvertTo-HwDouble $counter.AvgDiskQueueLength
                if (-not $result.ContainsKey($index)) {
                    $result[$index] = [pscustomobject]@{
                        load_pct  = if ($null -ne $diskTime) { Get-HwRound ([Math]::Min(100, [Math]::Max(0, $diskTime))) 2 } else { $null }
                        read_bps  = $readBps
                        write_bps = $writeBps
                        queue     = $queue
                    }
                } else {
                    if ($null -ne $diskTime) { $result[$index].load_pct = Get-HwRound ([Math]::Min(100, [Math]::Max(0, [Math]::Max($result[$index].load_pct, $diskTime)))) 2 }
                    $result[$index].read_bps = [double]$result[$index].read_bps + [double]$readBps
                    $result[$index].write_bps = [double]$result[$index].write_bps + [double]$writeBps
                }
            }
        }
    } catch { }
    return $result
}

function Get-HwVolumes {
    [CmdletBinding()]
    param()
    $result = [ordered]@{
        volumes    = @()
        volume_map = @{}
        by_disk    = @{}
    }
    try {
        $partitions = @(Get-Partition -ErrorAction Stop | Where-Object { $_.DriveLetter })
        foreach ($partition in $partitions) {
            $letter = ([string]$partition.DriveLetter).Trim().TrimEnd(':')
            if ([string]::IsNullOrWhiteSpace($letter)) { continue }
            $volume = $null
            try { $volume = Get-Volume -DriveLetter $letter -ErrorAction Stop } catch { }
            $logical = $null
            if (-not $volume) {
                $logical = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$letter`:'" -ErrorAction SilentlyContinue
            }
            $totalBytes = $null; $freeBytes = $null; $label = $null; $fileSystem = $null
            if ($volume) {
                $totalBytes = [double]$volume.Size
                $freeBytes = [double]$volume.SizeRemaining
                $label = Test-HwRealString ([string]$volume.FileSystemLabel)
                $fileSystem = Test-HwRealString ([string]$volume.FileSystem)
            } elseif ($logical) {
                $totalBytes = [double]$logical.Size
                $freeBytes = [double]$logical.FreeSpace
                $label = Test-HwRealString ([string]$logical.VolumeName)
                $fileSystem = Test-HwRealString ([string]$logical.FileSystem)
            }
            if (-not $totalBytes -or $totalBytes -le 0) { continue }
            $usedPct = if ($null -ne $freeBytes) { Get-HwRound ((($totalBytes - $freeBytes) / $totalBytes) * 100) 2 } else { $null }
            $volumeObject = [pscustomobject]@{
                id         = Get-HwSafeId -Value $letter -Fallback 'volume'
                drive_letter = $letter + ':'
                label      = $label
                file_system = $fileSystem
                disk_index = [int]$partition.DiskNumber
                total_gb   = Get-HwRound ($totalBytes / 1GB) 2
                free_gb    = if ($null -ne $freeBytes) { Get-HwRound ($freeBytes / 1GB) 2 } else { $null }
                used_gb    = if ($null -ne $freeBytes) { Get-HwRound (($totalBytes - $freeBytes) / 1GB) 2 } else { $null }
                used_pct   = $usedPct
            }
            $result.volumes += $volumeObject
            $result.volume_map[$volumeObject.id] = $volumeObject
            $diskIndex = [int]$partition.DiskNumber
            if (-not $result.by_disk.ContainsKey($diskIndex)) { $result.by_disk[$diskIndex] = @() }
            $result.by_disk[$diskIndex] += $volumeObject
        }
    } catch {
        # Fallback: logical disks without physical disk mapping.
        try {
            foreach ($logical in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)) {
                $letter = ([string]$logical.DeviceID).TrimEnd(':')
                $totalBytes = [double]$logical.Size
                $freeBytes = [double]$logical.FreeSpace
                if ($totalBytes -le 0) { continue }
                $volumeObject = [pscustomobject]@{
                    id = Get-HwSafeId -Value $letter -Fallback 'volume'
                    drive_letter = $letter + ':'
                    label = Test-HwRealString ([string]$logical.VolumeName)
                    file_system = Test-HwRealString ([string]$logical.FileSystem)
                    disk_index = $null
                    total_gb = Get-HwRound ($totalBytes / 1GB) 2
                    free_gb = Get-HwRound ($freeBytes / 1GB) 2
                    used_gb = Get-HwRound (($totalBytes - $freeBytes) / 1GB) 2
                    used_pct = Get-HwRound ((($totalBytes - $freeBytes) / $totalBytes) * 100) 2
                }
                $result.volumes += $volumeObject
                $result.volume_map[$volumeObject.id] = $volumeObject
            }
        } catch { }
    }
    return [pscustomobject]$result
}

function Get-HwDiskManufacturer {
    [CmdletBinding()]
    param([string]$Model, [string]$Serial)
    if ([string]::IsNullOrWhiteSpace($Model)) { return $null }
    $m = $Model.ToUpperInvariant()
    if ($m -match 'SAMSUNG|^MZ[VL]|^PM9|^SM9') { return 'Samsung' }
    if ($m -match 'KINGSTON|^SA2000|^SNV|^SKC|^SUV') { return 'Kingston' }
    if ($m -match 'TOSHIBA|KIOXIA|^DT01|^MG0|^MD0|^THNS') { return 'Kioxia/Toshiba' }
    if ($m -match '^ST[0-9]|SEAGATE|BARRACUDA|IRONWOLF|SKYHAWK') { return 'Seagate' }
    if ($m -match '^WD|WESTERN DIGITAL|^WDC|^WD[0-9]') { return 'Western Digital' }
    if ($m -match 'HGST|HITACHI|^HUS|^HDS|^HDN') { return 'HGST' }
    if ($m -match 'CRUCIAL|^CT[0-9]|^MX[0-9]|^BX[0-9]|^P[0-9]') { return 'Crucial' }
    if ($m -match 'INTEL|^SSDPE|^SSDSC') { return 'Intel' }
    if ($m -match 'MICRON|^MTFD|^M600|^M500') { return 'Micron' }
    if ($m -match 'SK ?HYNIX|^HFS|^PC[0-9]|^SH') { return 'SK hynix' }
    if ($m -match 'A-?DATA|^AX[0-9]|^SU[0-9]') { return 'ADATA' }
    if ($m -match 'SABRENT') { return 'Sabrent' }
    if ($m -match 'PATRIOT') { return 'Patriot' }
    if ($m -match 'CORSAIR') { return 'Corsair' }
    if ($m -match 'PLEXTOR') { return 'Plextor' }
    return 'Unknown'
}

function Find-HwLhmStorageSensors {
    [CmdletBinding()]
    param($Sensors, [string]$Model, [double]$CapacityGb)
    if ($null -eq $Sensors -or -not $Sensors.available) { return @() }
    $storages = @($Sensors.hardware | Where-Object { $_.type -eq 'Storage' })
    if ($storages.Count -eq 0) { return @() }
    $modelNormalized = ([string]$Model -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    $match = $null
    foreach ($storage in $storages) {
        $nameNormalized = ([string]$storage.name -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        if ($nameNormalized -and ($nameNormalized -eq $modelNormalized -or $nameNormalized.Contains($modelNormalized) -or $modelNormalized.Contains($nameNormalized))) { $match = $storage; break }
    }
    if (-not $match) {
        foreach ($storage in $storages) {
            $totalSensor = @($Sensors.sensors) | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name -eq $storage.name -and $_.sensor_type -eq 'Data' -and $_.name -eq 'Total Space' } | Select-Object -First 1
            if ($totalSensor -and $CapacityGb -gt 0 -and [Math]::Abs([double]$totalSensor.value - $CapacityGb) / $CapacityGb -lt 0.05) { $match = $storage; break }
        }
    }
    if (-not $match) { return @() }
    return @($Sensors.sensors | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name -eq $match.name })
}

function Get-HwStorageInfo {
    [CmdletBinding()]
    param($Sensors, $Volumes, $Performance, $AtaSmart, $SmartCtl, $Config)
    $result = [ordered]@{
        disks          = @()
        storage_map    = @{}
        smart_summary  = [ordered]@{
            disks_total    = 0
            disks_ssd      = 0
            disks_hdd      = 0
            health_min_pct = $null
            smart_failed   = 0
            temperature_max_c = $null
            total_capacity_gb = $null
        }
    }
    $physicalDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
    $pdList = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    $includeAttributes = $true
    if ($Config -and $Config.PSObject.Properties['IncludeSmartAttributes']) { $includeAttributes = [bool]$Config.IncludeSmartAttributes }

    foreach ($disk in $physicalDisks) {
        $index = [int]$disk.Index
        $pd = $pdList | Where-Object { [string]$_.DeviceId -eq [string]$index } | Select-Object -First 1
        $model = Test-HwRealString ([string]$disk.Model)
        if (-not $model -and $pd) { $model = Test-HwRealString ([string]$pd.Model) }
        $serial = Test-HwRealString ([string]$disk.SerialNumber)
        if (-not $serial -and $pd) { $serial = Test-HwRealString ([string]$pd.SerialNumber) }
        $busType = if ($pd -and $pd.BusType) { [string]$pd.BusType } else { $null }
        if (-not $busType -or $busType -eq 'Unspecified') {
            if ([string]$disk.InterfaceType -match 'NVMe') { $busType = 'NVMe' }
            elseif ([string]$disk.InterfaceType -match 'SCSI|SATA') { $busType = 'SATA' }
            elseif ([string]$disk.InterfaceType) { $busType = [string]$disk.InterfaceType }
        }
        $mediaType = $null
        if ($pd -and $pd.MediaType) { $mediaType = [string]$pd.MediaType }
        if ($mediaType -notin @('HDD', 'SSD')) {
            if ($busType -eq 'NVMe' -or $model -match 'SSD|NVME|SA2000|MZ[VL]|CT[0-9]|MX[0-9]') { $mediaType = 'SSD' }
            elseif ($model -match 'ST[0-9]|WD[0-9]|DT01|MG0|HUS|MB[0-9]|HDD|BARRACUDA|IRONWOLF') { $mediaType = 'HDD' }
            else { $mediaType = 'Unknown' }
        }
        $isSsd = $mediaType -eq 'SSD'
        $capacityGb = if ($disk.Size) { Get-HwRound ([double]$disk.Size / 1GB) 2 } else { $null }
        $firmware = Test-HwRealString ([string]$disk.FirmwareRevision)
        if (-not $firmware -and $pd) { $firmware = Test-HwRealString ([string]$pd.FirmwareVersion) }
        $manufacturer = Get-HwDiskManufacturer -Model $model -Serial $serial
        $lhmSensors = @(Find-HwLhmStorageSensors -Sensors $Sensors -Model $model -CapacityGb ([double]$capacityGb))
        $reliability = $null
        try {
            if ($pd) { $reliability = $pd | Get-StorageReliabilityCounter -ErrorAction Stop }
        } catch { }
        $ataEntry = Find-HwAtaSmartForDisk -AtaSmartData $AtaSmart -Disk $disk
        $smartCtlDevice = Find-HwSmartCtlForDisk -SmartCtlData $SmartCtl -Disk $disk
        $smart = $null
        if ($smartCtlDevice -and $smartCtlDevice.smart) {
            $smart = $smartCtlDevice.smart
        } elseif ($ataEntry) {
            $smart = Get-HwSmartFromAta -AtaEntry $ataEntry
        } else {
            $lhmSmart = Get-HwSmartFromLhmStorage -Sensors $lhmSensors
            if ($lhmSmart) { $smart = $lhmSmart }
            elseif ($reliability) { $smart = Get-HwSmartFromReliability -Reliability $reliability }
        }
        if ($smart) {
            if ($null -eq $smart.temperature_c) {
                $lhmTemp = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Temperature' -and $_.name -match '^(Composite Temperature|Temperature)$' } | Select-Object -First 1)
                if ($lhmTemp.Count -gt 0 -and (Test-HwPlausibleTemperature $lhmTemp[0].value)) { $smart.temperature_c = [double]$lhmTemp[0].value }
                elseif ($reliability -and (Test-HwPlausibleTemperature $reliability.Temperature)) { $smart.temperature_c = [double]$reliability.Temperature }
            }
            if ($null -eq $smart.power_on_hours) {
                $lhmHours = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Factor' -and $_.name -eq 'Power On Hours' } | Select-Object -First 1)
                if ($lhmHours.Count -gt 0) { $smart.power_on_hours = [double]$lhmHours[0].value }
                elseif ($reliability -and $null -ne $reliability.PowerOnHours) { $smart.power_on_hours = [double]$reliability.PowerOnHours }
            }
            if ($null -eq $smart.power_cycles) {
                $lhmCycles = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Factor' -and $_.name -eq 'Power On Count' } | Select-Object -First 1)
                if ($lhmCycles.Count -gt 0) { $smart.power_cycles = [double]$lhmCycles[0].value }
            }
        }
        $health = Get-HwHealthFromSmart -Smart $smart -IsSsd $isSsd
        $temperature = $null
        if ($smart -and (Test-HwPlausibleTemperature $smart.temperature_c)) { $temperature = Get-HwRound $smart.temperature_c 1 }
        if ($null -eq $temperature) {
            $lhmTemp = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Temperature' } | Select-Object -First 1)
            if ($lhmTemp.Count -gt 0 -and (Test-HwPlausibleTemperature $lhmTemp[0].value)) { $temperature = Get-HwRound $lhmTemp[0].value 1 }
            elseif ($reliability -and (Test-HwPlausibleTemperature $reliability.Temperature)) { $temperature = Get-HwRound $reliability.Temperature 1 }
        }
        $powerOnHours = $null
        if ($smart -and $null -ne $smart.power_on_hours) { $powerOnHours = Get-HwRound $smart.power_on_hours 0 }
        $powerCycles = $null
        if ($smart -and $null -ne $smart.power_cycles) { $powerCycles = Get-HwRound $smart.power_cycles 0 }

        $diskVolumes = @()
        $usedPct = $null; $freeGb = $null; $usedGb = $null
        if ($Volumes -and $Volumes.by_disk.ContainsKey($index)) {
            $diskVolumes = @($Volumes.by_disk[$index])
            $totalBytes = 0.0; $freeBytes = 0.0
            foreach ($volume in $diskVolumes) {
                $totalBytes += [double]$volume.total_gb
                $freeBytes += [double]$volume.free_gb
            }
            if ($totalBytes -gt 0) {
                $usedPct = Get-HwRound (($totalBytes - $freeBytes) / $totalBytes * 100) 2
                $freeGb = Get-HwRound $freeBytes 2
                $usedGb = Get-HwRound ($totalBytes - $freeBytes) 2
            }
        }
        if ($null -eq $usedPct) {
            $usedSpace = @($lhmSensors | Where-Object { $_.sensor_type -eq 'Load' -and $_.name -eq 'Used Space' } | Select-Object -First 1)
            if ($usedSpace.Count -gt 0) { $usedPct = Get-HwRound $usedSpace[0].value 2 }
        }
        $loadPct = $null; $readBps = $null; $writeBps = $null; $queue = $null
        if ($Performance -and $Performance.ContainsKey($index)) {
            $loadPct = $Performance[$index].load_pct
            $readBps = $Performance[$index].read_bps
            $writeBps = $Performance[$index].write_bps
            $queue = $Performance[$index].queue
        }

        $attrs = @()
        if ($smart -and $smart.attributes) { $attrs = @($smart.attributes) }
        $attributesOut = @()
        if ($includeAttributes) {
            foreach ($attribute in $attrs) {
                $attributesOut += [pscustomobject]@{
                    id        = $attribute.id
                    name      = $attribute.name
                    value     = $attribute.value
                    worst     = $attribute.worst
                    threshold = $attribute.threshold
                    raw       = $attribute.raw
                    raw_hex   = $attribute.raw_hex
                }
            }
        }
        $smartStatus = if ($smart) { [string]$smart.status } else { 'UNKNOWN' }
        $smartObject = [ordered]@{
            source                  = if ($smart) { [string]$smart.source } else { $null }
            status                  = $smartStatus
            temperature_c           = $temperature
            power_on_hours          = $powerOnHours
            power_cycles            = $powerCycles
            percentage_used         = if ($smart -and $null -ne $smart.percentage_used) { Get-HwRound $smart.percentage_used 0 } else { $null }
            available_spare         = if ($smart -and $null -ne $smart.available_spare) { Get-HwRound $smart.available_spare 0 } else { $null }
            available_spare_threshold = if ($smart -and $null -ne $smart.available_spare_threshold) { Get-HwRound $smart.available_spare_threshold 0 } else { $null }
            media_errors            = if ($smart -and $null -ne $smart.media_errors) { Get-HwRound $smart.media_errors 0 } else { 0 }
            critical_warning        = if ($smart -and $null -ne $smart.critical_warning) { Get-HwRound $smart.critical_warning 0 } else { 0 }
            data_written_gb         = if ($smart -and $null -ne $smart.data_written_gb) { Get-HwRound $smart.data_written_gb 2 } else { $null }
            data_read_gb            = if ($smart -and $null -ne $smart.data_read_gb) { Get-HwRound $smart.data_read_gb 2 } else { $null }
            reallocated_sectors     = if ($smart -and $null -ne $smart.reallocated_sectors) { [double]$smart.reallocated_sectors } else { 0 }
            pending_sectors         = if ($smart -and $null -ne $smart.pending_sectors) { [double]$smart.pending_sectors } else { 0 }
            uncorrectable_sectors   = if ($smart -and $null -ne $smart.uncorrectable_sectors) { [double]$smart.uncorrectable_sectors } else { 0 }
            crc_errors              = if ($smart -and $null -ne $smart.crc_errors) { [double]$smart.crc_errors } else { 0 }
            reported_uncorrect      = if ($smart -and $null -ne $smart.reported_uncorrect) { [double]$smart.reported_uncorrect } else { 0 }
            attributes_count        = $attributesOut.Count
            attributes              = $attributesOut
        }
        $diskObject = [ordered]@{
            id                   = 'disk' + $index
            index                = $index
            model                = $model
            manufacturer         = $manufacturer
            part_number          = $model
            serial_number        = $serial
            firmware             = $firmware
            media_type           = $mediaType
            bus_type             = $busType
            interface            = $busType
            capacity_gb          = $capacityGb
            health               = [ordered]@{
                percent = $health.percent
                status  = $health.status
                reasons = @($health.reasons)
                source  = $health.source
            }
            windows_health_status = if ($pd) { Test-HwRealString ([string]$pd.HealthStatus) } else { $null }
            operational_status   = if ($pd) { @($pd.OperationalStatus) -join ',' } else { $null }
            smart                = [pscustomobject]$smartObject
            temperature_c        = $temperature
            power_on_hours       = $powerOnHours
            power_cycles         = $powerCycles
            load_pct             = $loadPct
            read_bps             = $readBps
            write_bps            = $writeBps
            queue_length         = $queue
            used_pct             = $usedPct
            free_gb              = $freeGb
            used_gb              = $usedGb
            volumes              = @($diskVolumes | ForEach-Object { $_.drive_letter })
        }
        $result.disks += [pscustomobject]$diskObject
        $result.storage_map['disk' + $index] = [pscustomobject]$diskObject
    }

    $disks = @($result.disks)
    $result.smart_summary.disks_total = $disks.Count
    $result.smart_summary.disks_ssd = @($disks | Where-Object { $_.media_type -eq 'SSD' }).Count
    $result.smart_summary.disks_hdd = @($disks | Where-Object { $_.media_type -eq 'HDD' }).Count
    $result.smart_summary.smart_failed = @($disks | Where-Object { $_.smart.status -eq 'FAILED' }).Count
    $healthValues = @($disks | Where-Object { $null -ne $_.health.percent } | ForEach-Object { $_.health.percent })
    if ($healthValues.Count -gt 0) { $result.smart_summary.health_min_pct = ($healthValues | Measure-Object -Minimum).Minimum }
    $tempValues = @($disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
    if ($tempValues.Count -gt 0) { $result.smart_summary.temperature_max_c = ($tempValues | Measure-Object -Maximum).Maximum }
    $capacityValues = @($disks | Where-Object { $null -ne $_.capacity_gb } | Select-Object -ExpandProperty capacity_gb)
    if ($capacityValues.Count -gt 0) { $result.smart_summary.total_capacity_gb = Get-HwRound (($capacityValues | Measure-Object -Sum).Sum) 2 }
    return [pscustomobject]$result
}

# ---- src\lib\Profiles.ps1 ----
<#
    HwCollector 1.0.3 - document projections.

    The collector gathers one internal hardware document, then writes two
    independent JSON files on different schedules:
      * hw_state.json     - variable metrics and component models (15 minutes);
      * hw_inventory.json - inventory identity: S/N, P/N, part numbers and the
                            configuration hashes used for replacement triggers
                            (twice a day).
#>

function Get-HwObjectField {
    [CmdletBinding()]
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $value = $null
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { $value = $Object[$Name] }
    } else {
        $property = $Object.PSObject.Properties[$Name]
        if ($property) { $value = $property.Value }
    }
    if ($null -eq $value) { return $null }
    if ($value -is [string] -or $value.GetType().IsValueType) { return $value }
    # Do not let PowerShell unroll arrays/dictionaries into the pipeline: an
    # empty array must remain an array, a one-element array must stay an array.
    return ,$value
}

function Select-HwFields {
    [CmdletBinding()]
    param($Object, [string[]]$Names)
    $result = [ordered]@{}
    foreach ($name in $Names) {
        $result[$name] = Get-HwObjectField -Object $Object -Name $name
    }
    return $result
}

function Get-HwShortHash {
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { $Text = '' }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        $hash = $sha.ComputeHash($bytes)
    } finally {
        $sha.Dispose()
    }
    return (($hash[0..7] | ForEach-Object { $_.ToString('x2') }) -join '')
}

function ConvertTo-HwHashPart {
    [CmdletBinding()]
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [bool]) { if ($Value) { return '1' } else { return '0' } }
    if ($Value -is [System.IFormattable]) {
        return ([string]$Value.ToString($null, [Globalization.CultureInfo]::InvariantCulture)).Trim().ToUpperInvariant()
    }
    return ([string]$Value).Trim().ToUpperInvariant()
}

function Get-HwStateDocument {
    [CmdletBinding()]
    param($Document)

    $state = [ordered]@{
        schema            = 2
        collector         = (Select-HwFields $Document.collector @('name', 'version', 'mode', 'host', 'fqdn', 'duration_ms', 'errors'))
        collected_at      = (Get-HwObjectField $Document 'collected_at')
        collected_at_unix = (Get-HwObjectField $Document 'collected_at_unix')
        uptime_seconds    = (Get-HwObjectField $Document 'uptime_seconds')
        system            = (Select-HwFields $Document.system @('hostname', 'manufacturer', 'model', 'os_name', 'os_version', 'os_build', 'os_architecture', 'last_boot', 'is_admin'))
        motherboard       = (Select-HwFields $Document.motherboard @('manufacturer', 'product', 'version', 'chipset', 'chipset_source', 'bios_vendor', 'bios_version', 'bios_date', 'board_type'))
        platform          = (Select-HwFields $Document.platform @('kind', 'confidence', 'chassis_type', 'chassis_code', 'reasons'))
        cpu               = (Select-HwFields $Document.cpu @('name', 'manufacturer', 'socket', 'cores', 'threads', 'current_clock_mhz', 'load_pct', 'temperature_c', 'temperature_max_core_c', 'power_w', 'voltage_v', 'source'))
    }
    $state.collector['mode'] = 'State'

    # Memory: module identity is limited to slot/type/speed/size/temperature.
    $memory = Select-HwFields $Document.memory @('total_gb', 'used_gb', 'free_gb', 'used_pct', 'type', 'speed_mts', 'voltage_v', 'slots_total', 'slots_used', 'slots_free', 'temperature_max_c')
    $memoryModules = @()
    $memoryMap = [ordered]@{}
    foreach ($module in (Get-HwObjectField $Document.memory 'modules')) {
        $item = Select-HwFields $module @('id', 'slot', 'bank', 'installed', 'size_gb', 'type', 'form_factor', 'configured_speed_mts', 'temperature_c')
        $memoryModules += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $memoryMap[$id] = $item }
    }
    $memory['modules'] = @($memoryModules)
    $memory['modules_map'] = $memoryMap
    $state['memory'] = $memory

    # GPUs: model/vendor/state only; serials, P/N and firmware live in inventory.
    $gpuList = @()
    $gpuMap = [ordered]@{}
    foreach ($gpu in (Get-HwObjectField $Document.gpus 'gpus')) {
        $item = Select-HwFields $gpu @('id', 'index', 'name', 'vendor', 'manufacturer', 'board_partner', 'vram_total_mb', 'vram_used_mb', 'vram_used_pct', 'vram_type', 'load_pct', 'temperature_c', 'hotspot_c', 'memory_temp_c', 'fan_speed_pct', 'fan_speed_rpm', 'power_w', 'virtual')
        $gpuList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $gpuMap[$id] = $item }
    }
    $state['gpus'] = [ordered]@{
        count   = @($gpuList).Count
        gpus    = @($gpuList)
        gpu_map = $gpuMap
    }

    # Storage: model, capacity, health and runtime counters; no serial/firmware/attributes.
    $diskList = @()
    $diskMap = [ordered]@{}
    foreach ($disk in (Get-HwObjectField $Document.storage 'disks')) {
        $item = Select-HwFields $disk @('id', 'index', 'model', 'manufacturer', 'media_type', 'bus_type', 'interface', 'capacity_gb', 'temperature_c', 'power_on_hours', 'power_cycles', 'load_pct', 'read_bps', 'write_bps', 'queue_length', 'used_pct', 'free_gb', 'used_gb', 'volumes')
        $sourceHealth = Get-HwObjectField $disk 'health'
        $item['health'] = Select-HwFields $sourceHealth @('percent', 'status', 'reasons', 'source')
        $sourceSmart = Get-HwObjectField $disk 'smart'
        $item['smart'] = Select-HwFields $sourceSmart @('source', 'status', 'temperature_c', 'power_on_hours', 'power_cycles', 'percentage_used', 'available_spare', 'available_spare_threshold', 'media_errors', 'critical_warning', 'data_written_gb', 'data_read_gb', 'reallocated_sectors', 'pending_sectors', 'uncorrectable_sectors', 'crc_errors', 'reported_uncorrect', 'attributes_count')
        $diskList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $diskMap[$id] = $item }
    }
    $state['storage'] = [ordered]@{
        disks         = @($diskList)
        storage_map   = $diskMap
        smart_summary = (Select-HwFields $Document.storage.smart_summary @('disks_total', 'disks_ssd', 'disks_hdd', 'health_min_pct', 'smart_failed', 'temperature_max_c', 'total_capacity_gb'))
    }

    # Cooling: names, RPM and controls (fan LLD is part of the state template).
    $fanList = @()
    $fanMap = [ordered]@{}
    foreach ($fan in (Get-HwObjectField $Document.cooling 'fans')) {
        $item = Select-HwFields $fan @('id', 'name', 'type', 'rpm', 'raw_rpm', 'plausible', 'control_pct', 'running')
        $fanList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $fanMap[$id] = $item }
    }
    $state['cooling'] = Select-HwFields $Document.cooling @('cpu_fan_rpm', 'cpu_fan_present', 'pump_rpm', 'pump_present', 'case_fans_rpm', 'case_fans_running', 'liquid_cooling_present', 'liquid_cooling_status', 'liquid_cooling_devices', 'liquid_cooling_confidence', 'fans_implausible')
    $state['cooling']['fans'] = @($fanList)
    $state['cooling']['fan_map'] = $fanMap

    $state['temperatures'] = Select-HwFields $Document.temperatures @('cpu_package_c', 'cpu_core_max_c', 'gpu_core_c', 'gpu_hotspot_c', 'gpu_memory_c', 'vrm_c', 'chipset_c', 'motherboard_c', 'cpu_socket_c', 'storage_max_c')
    $state['voltages'] = Select-HwFields $Document.voltages @('cmos_battery_v', 'cpu_core_v', 'dimm_v', 'rail_12v_v', 'rail_5v_v', 'rail_3v3_v', 'source')
    $state['summary'] = Select-HwFields $Document.summary @('health_status', 'issues_total', 'issues_critical', 'issues_warning', 'cpu_load_pct', 'cpu_temperature_c', 'gpu_load_pct', 'gpu_temperature_c', 'ram_used_pct', 'ram_total_gb', 'disk_load_pct', 'disk_temperature_max_c', 'disk_health_min_pct', 'disk_status_worst', 'smart_failed', 'fans_total', 'fans_running', 'fans_implausible', 'liquid_cooling_present', 'cmos_battery_v', 'uptime_seconds')
    $issueList = @()
    foreach ($issue in (Get-HwObjectField $Document 'issues')) {
        $issueList += Select-HwFields $issue @('code', 'severity', 'message')
    }
    $state['issues'] = @($issueList)
    return $state
}

function Get-HwInventoryDocument {
    [CmdletBinding()]
    param($Document)

    $inventory = [ordered]@{
        schema            = 2
        collector         = (Select-HwFields $Document.collector @('name', 'version', 'mode', 'host', 'fqdn', 'duration_ms', 'errors'))
        collected_at      = (Get-HwObjectField $Document 'collected_at')
        collected_at_unix = (Get-HwObjectField $Document 'collected_at_unix')
        uptime_seconds    = (Get-HwObjectField $Document 'uptime_seconds')
        system            = (Select-HwFields $Document.system @('hostname', 'manufacturer', 'model', 'serial_number', 'uuid', 'os_name', 'os_version', 'os_build', 'os_architecture', 'last_boot', 'is_admin'))
        motherboard       = (Select-HwFields $Document.motherboard @('manufacturer', 'product', 'part_number', 'part_number_source', 'serial_number', 'version', 'chipset', 'chipset_source', 'bios_vendor', 'bios_version', 'bios_date', 'board_type'))
        platform          = (Select-HwFields $Document.platform @('kind', 'confidence', 'chassis_type', 'chassis_code', 'manufacturer', 'model', 'board', 'reasons'))
        cpu               = (Select-HwFields $Document.cpu @('name', 'manufacturer', 'part_number', 'serial_number', 'processor_id', 'socket', 'cores', 'threads', 'base_clock_mhz', 'max_clock_mhz', 'l2_cache_kb', 'l3_cache_kb'))
    }
    $inventory.collector['mode'] = 'Inventory'

    # Memory inventory: SPD fields, including S/N and P/N.
    $memory = Select-HwFields $Document.memory @('total_gb', 'type', 'speed_mts', 'voltage_v', 'slots_total', 'slots_used', 'slots_free')
    $moduleFields = @('id', 'slot', 'bank', 'installed', 'size_gb', 'type', 'form_factor', 'speed_mts', 'configured_speed_mts', 'voltage_v', 'manufacturer', 'part_number', 'serial_number')
    $modules = @()
    $modulesMap = [ordered]@{}
    foreach ($module in (Get-HwObjectField $Document.memory 'modules')) {
        $item = Select-HwFields $module $moduleFields
        $modules += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $modulesMap[$id] = $item }
    }
    $slots = @()
    foreach ($slot in (Get-HwObjectField $Document.memory 'slots')) {
        $slots += Select-HwFields $slot $moduleFields
    }
    $memory['modules'] = @($modules)
    $memory['slots'] = @($slots)
    $memory['modules_map'] = $modulesMap
    $inventory['memory'] = $memory

    # GPU inventory: PCI IDs, P/N, S/N, UUID, VBIOS/driver.
    $gpuFields = @('id', 'index', 'name', 'vendor', 'manufacturer', 'board_partner', 'pn', 'pn_source', 'serial_number', 'uuid', 'pnp_device_id', 'vram_total_mb', 'vram_type', 'driver_version', 'driver_version_windows', 'driver_date', 'vbios_version', 'virtual')
    $gpuList = @()
    $gpuMap = [ordered]@{}
    foreach ($gpu in (Get-HwObjectField $Document.gpus 'gpus')) {
        $item = Select-HwFields $gpu $gpuFields
        $gpuList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $gpuMap[$id] = $item }
    }
    $inventory['gpus'] = [ordered]@{
        count   = @($gpuList).Count
        gpus    = @($gpuList)
        gpu_map = $gpuMap
    }

    # Storage inventory: model, P/N, S/N, firmware, capacity, SMART identity/health.
    $diskFields = @('id', 'index', 'model', 'manufacturer', 'part_number', 'serial_number', 'firmware', 'media_type', 'bus_type', 'interface', 'capacity_gb', 'volumes')
    $smartFields = @('source', 'status', 'power_on_hours', 'power_cycles', 'percentage_used', 'available_spare', 'available_spare_threshold', 'media_errors', 'critical_warning', 'data_written_gb', 'data_read_gb', 'reallocated_sectors', 'pending_sectors', 'uncorrectable_sectors', 'crc_errors', 'reported_uncorrect')
    $diskList = @()
    $diskMap = [ordered]@{}
    foreach ($disk in (Get-HwObjectField $Document.storage 'disks')) {
        $item = Select-HwFields $disk $diskFields
        $item['health'] = Select-HwFields (Get-HwObjectField $disk 'health') @('percent', 'status', 'reasons', 'source')
        $item['smart'] = Select-HwFields (Get-HwObjectField $disk 'smart') $smartFields
        $diskList += $item
        $id = [string](Get-HwObjectField $item 'id')
        if ($id) { $diskMap[$id] = $item }
    }
    $inventory['storage'] = [ordered]@{
        disks         = @($diskList)
        storage_map   = $diskMap
        smart_summary = (Select-HwFields $Document.storage.smart_summary @('disks_total', 'disks_ssd', 'disks_hdd', 'health_min_pct', 'smart_failed', 'total_capacity_gb'))
    }

    # Configuration hashes: stable fingerprints used by replacement triggers.
    $systemParts = @('manufacturer', 'model', 'serial_number', 'uuid') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.system $_) }
    $boardParts = @('manufacturer', 'product', 'serial_number', 'part_number', 'version') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.motherboard $_) }
    $cpuParts = @('name', 'manufacturer', 'part_number', 'serial_number', 'processor_id', 'socket') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $inventory.cpu $_) }

    $memoryLines = @()
    foreach ($module in @($inventory.memory.modules | Sort-Object { [string](Get-HwObjectField $_ 'id') })) {
        $parts = @('id', 'slot', 'size_gb', 'type', 'form_factor', 'manufacturer', 'part_number', 'serial_number') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $module $_) }
        $memoryLines += ($parts -join '|')
    }
    $gpuLines = @()
    foreach ($gpu in @($inventory.gpus.gpus | Sort-Object { [int](Get-HwObjectField $_ 'index') })) {
        $parts = @('index', 'name', 'vendor', 'board_partner', 'pn', 'serial_number', 'uuid', 'vram_total_mb', 'vram_type') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $gpu $_) }
        $gpuLines += ($parts -join '|')
    }
    $diskLines = @()
    foreach ($disk in @($inventory.storage.disks | Sort-Object { [int](Get-HwObjectField $_ 'index') })) {
        $parts = @('index', 'model', 'part_number', 'serial_number', 'capacity_gb', 'media_type', 'bus_type') | ForEach-Object { ConvertTo-HwHashPart (Get-HwObjectField $disk $_) }
        $diskLines += ($parts -join '|')
    }

    $systemHash = Get-HwShortHash ($systemParts -join '|')
    $boardHash = Get-HwShortHash ($boardParts -join '|')
    $cpuHash = Get-HwShortHash ($cpuParts -join '|')
    $memoryHash = Get-HwShortHash ($memoryLines -join ';')
    $gpuHash = Get-HwShortHash ($gpuLines -join ';')
    $storageHash = Get-HwShortHash ($diskLines -join ';')
    $configHash = Get-HwShortHash ('{0}|{1}|{2}|{3}|{4}|{5}' -f $systemHash, $boardHash, $cpuHash, $memoryHash, $gpuHash, $storageHash)

    $moduleCount = @($inventory.memory.modules).Count
    $gpuCount = @($inventory.gpus.gpus).Count
    $diskCount = @($inventory.storage.disks).Count
    $inventory['inventory'] = [ordered]@{
        config_hash       = $configHash
        system_hash       = $systemHash
        motherboard_hash  = $boardHash
        cpu_hash          = $cpuHash
        memory_hash       = $memoryHash
        gpu_hash          = $gpuHash
        storage_hash      = $storageHash
        components_total  = (1 + 1 + 1 + $moduleCount + $gpuCount + $diskCount)
        memory_modules    = $moduleCount
        gpus              = $gpuCount
        disks             = $diskCount
    }
    return $inventory
}



if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $candidate = Join-Path $projectRoot 'config\hwcollector.json'
    if (Test-Path -LiteralPath $candidate) { $ConfigPath = $candidate }
}
$config = Get-HwConfiguration -Path $ConfigPath -ScriptRoot $projectRoot
if (-not [string]::IsNullOrWhiteSpace($OutputPath)) { $config.OutputPath = $OutputPath }
if ($MaxAgeSec -gt 0) { $config.CollectorMaxAgeSec = $MaxAgeSec }

function Write-HwCollectorLog {
    param([string]$Message, [string]$Level = 'INFO')
    if ($NoLog) { return }
    Write-HwLog -Message $Message -Level $Level -LogPath $config.LogPath -MinLevel $config.LogLevel
}

function Get-HwHostName {
    try { return [string][System.Net.Dns]::GetHostName() } catch { return $env:COMPUTERNAME }
}

function Get-HwHostFqdn {
    try {
        $entry = [System.Net.Dns]::GetHostEntry($env:COMPUTERNAME)
        if ($entry -and $entry.HostName) { return [string]$entry.HostName }
    } catch { }
    return $env:COMPUTERNAME
}

function Get-HwUptimeSeconds {
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $boot = [datetime]$os.LastBootUpTime
        return [int][Math]::Max(0, ([datetime]::Now - $boot).TotalSeconds)
    } catch {
        return $null
    }
}

function Add-HwIssue {
    param(
        [System.Collections.Generic.List[object]]$Issues,
        [string]$Code,
        [ValidateSet('info', 'warning', 'critical')][string]$Severity,
        [string]$Message
    )
    $Issues.Add([pscustomobject]@{
        code     = $Code
        severity = $Severity
        message  = $Message
    })
}

function Invoke-HwCollection {
    [CmdletBinding()]
    param($Config)

    $started = [DateTime]::UtcNow
    $errors = New-Object System.Collections.Generic.List[object]
    $issues = New-Object System.Collections.Generic.List[object]

    $document = [ordered]@{
        schema            = 1
        collector         = [ordered]@{
            name        = 'HwCollector'
            version     = $script:HwCollectorVersion
            mode        = $Mode
            host        = (Get-HwHostName)
            fqdn        = (Get-HwHostFqdn)
            duration_ms = $null
            errors      = @()
        }
        collected_at      = (Get-HwIsoTimestamp)
        collected_at_unix = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        uptime_seconds    = (Get-HwUptimeSeconds)
        system            = $null
        cpu               = $null
        motherboard       = $null
        platform          = $null
        memory            = $null
        gpus              = $null
        storage           = $null
        cooling           = $null
        temperatures      = $null
        voltages          = $null
        summary           = $null
        issues            = @()
    }

    # 1. Firmware inventory (SMBIOS). Failure here must not stop the rest.
    $smbios = $null
    try {
        $smbios = Get-HwSmbiosData
        if (-not $smbios -or -not $smbios.available) {
            $errors.Add([pscustomobject]@{ stage = 'smbios'; message = 'SMBIOS data is not available.' })
        }
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'smbios'; message = $_.Exception.Message })
        Write-HwCollectorLog "SMBIOS stage failed: $($_.Exception.Message)" 'WARN'
    }

    # 2. LibreHardwareMonitor sensors (single snapshot for all consumers).
    $sensors = $null
    if ($Config.EnableLhm) {
        try {
            $libraryPath = $Config.LhmLibraryPath
            if ($libraryPath -and -not [IO.Path]::IsPathRooted($libraryPath)) {
                $libraryPath = Resolve-HwPath -Path $libraryPath -BaseDirectory $projectRoot
            }
            $sensors = Get-HwLhmSnapshot -LibraryPath $libraryPath -Enabled
            if (-not $sensors.available) {
                $errors.Add([pscustomobject]@{ stage = 'lhm'; message = [string]$sensors.error })
                Write-HwCollectorLog "LHM stage failed: $($sensors.error)" 'WARN'
            }
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'lhm'; message = $_.Exception.Message })
            Write-HwCollectorLog "LHM stage failed: $($_.Exception.Message)" 'WARN'
        }
    }

    # 3. Native SMART sources.
    $ataSmart = @()
    if ($Config.EnableNativeSmart) {
        try {
            $ataSmart = @(Get-HwAtaSmartData)
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'smart-ata'; message = $_.Exception.Message })
        }
    }
    $smartCtl = $null
    $runSmartCtl = [bool]$Config.EnableSmartCtl
    if ($runSmartCtl -and $Config.SmartCtlOnlyIfNeeded) {
        # smartctl is an optional helper: run it only when the native providers
        # (ATA WMI SMART and LHM storage/NVMe) do not cover every physical disk.
        try {
            $driveCount = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop).Count
            $ataCount = @($ataSmart | Where-Object { $_ }).Count
            $lhmCount = 0
            if ($sensors -and $sensors.available) {
                $lhmNames = @($sensors.sensors | Where-Object { $_.hardware_type -eq 'Storage' -and $_.hardware_name } | Select-Object -ExpandProperty hardware_name -Unique)
                $lhmCount = @($lhmNames).Count
            }
            if ($driveCount -gt 0 -and ($ataCount + $lhmCount) -ge $driveCount) {
                $runSmartCtl = $false
                Write-HwCollectorLog "smartctl skipped: native SMART coverage ($ataCount ATA + $lhmCount LHM) covers $driveCount disk(s)." 'DEBUG'
            }
        } catch {
            $runSmartCtl = $true
        }
    }
    if ($runSmartCtl) {
        try {
            $smartCtl = Get-HwSmartCtlData -SmartCtlPath $Config.SmartCtlPath -TimeoutSec $Config.SmartCtlTimeoutSec
            if ($smartCtl -and -not $smartCtl.available -and $smartCtl.error -notmatch 'not found') {
                $errors.Add([pscustomobject]@{ stage = 'smartctl'; message = [string]$smartCtl.error })
            }
        } catch {
            $errors.Add([pscustomobject]@{ stage = 'smartctl'; message = $_.Exception.Message })
        }
    }

    # 4. Inventory and load providers.
    try {
        $document.system = Get-HwSystemInfo -Smbios $smbios
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'system'; message = $_.Exception.Message })
        $document.system = [pscustomobject]@{ hostname = $env:COMPUTERNAME; error = $_.Exception.Message }
    }

    $cpu = $null
    try {
        $acpi = $null
        try { $acpi = Get-HwAcpiThermalTemperature } catch { }
        $cpu = Get-HwCpuInfo -Smbios $smbios -Sensors $sensors -AcpiTemperature $acpi
        $document.cpu = $cpu
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'cpu'; message = $_.Exception.Message })
        $document.cpu = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.motherboard = Get-HwMotherboardInfo -Smbios $smbios
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'motherboard'; message = $_.Exception.Message })
        $document.motherboard = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.platform = Get-HwPlatformProfile -Smbios $smbios -Motherboard $document.motherboard -System $document.system
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'platform'; message = $_.Exception.Message })
    }

    $memory = $null
    try {
        $memory = Get-HwMemoryInfo -Smbios $smbios -Sensors $sensors
        $document.memory = $memory
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'memory'; message = $_.Exception.Message })
        $document.memory = [pscustomobject]@{ error = $_.Exception.Message }
    }

    $gpus = $null
    try {
        $smiPath = $null
        if ($Config.EnableNvidiaSmi -and $Config.NvidiaSmiPath) {
            $smiPath = Resolve-HwPath -Path $Config.NvidiaSmiPath -BaseDirectory $projectRoot
            if (-not (Test-Path -LiteralPath $smiPath)) { $smiPath = $null }
        }
        $gpus = Get-HwGpuInfo -Sensors $sensors -NvidiaSmiPath $smiPath
        $document.gpus = $gpus
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'gpu'; message = $_.Exception.Message })
        $document.gpus = [pscustomobject]@{ count = 0; gpus = @(); gpu_map = @{}; error = $_.Exception.Message }
    }

    $volumes = $null
    if ($Config.CollectVolumes) {
        try { $volumes = Get-HwVolumes } catch {
            $errors.Add([pscustomobject]@{ stage = 'volumes'; message = $_.Exception.Message })
        }
    }
    $performance = $null
    try { $performance = Get-HwDiskPerformance } catch {
        $errors.Add([pscustomobject]@{ stage = 'disk-performance'; message = $_.Exception.Message })
    }

    $storage = $null
    try {
        $storage = Get-HwStorageInfo -Sensors $sensors -Volumes $volumes -Performance $performance -AtaSmart $ataSmart -SmartCtl $smartCtl -Config $Config
        $document.storage = $storage
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'storage'; message = $_.Exception.Message })
        $document.storage = [pscustomobject]@{ disks = @(); storage_map = @{}; smart_summary = @{}; error = $_.Exception.Message }
    }

    try {
        $document.cooling = Get-HwCoolingInfo -Sensors $sensors -MaxFanRpm ([int]$Config.MaxFanRpm) -Platform $document.platform
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'cooling'; message = $_.Exception.Message })
        $document.cooling = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.temperatures = Get-HwTemperatureInfo -Sensors $sensors -Cpu $cpu -Gpus $gpus -Storage $storage
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'temperatures'; message = $_.Exception.Message })
        $document.temperatures = [pscustomobject]@{ error = $_.Exception.Message }
    }

    try {
        $document.voltages = Get-HwVoltageInfo -Sensors $sensors
    } catch {
        $errors.Add([pscustomobject]@{ stage = 'voltages'; message = $_.Exception.Message })
        $document.voltages = [pscustomobject]@{ error = $_.Exception.Message }
    }

    # 5. Derived summary and issues.
    $cpuLoad = if ($cpu) { $cpu.load_pct } else { $null }
    $ramUsed = if ($memory) { $memory.used_pct } else { $null }
    $gpuLoad = $null
    $gpuTemp = $null
    if ($gpus -and @($gpus.gpus).Count -gt 0) {
        $loads = @($gpus.gpus | Where-Object { $null -ne $_.load_pct } | Select-Object -ExpandProperty load_pct)
        if ($loads.Count -gt 0) { $gpuLoad = ($loads | Measure-Object -Maximum).Maximum }
        $temps = @($gpus.gpus | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $gpuTemp = ($temps | Measure-Object -Maximum).Maximum }
    }
    $diskLoad = $null
    $diskHealthMin = $null
    $diskTempMax = $null
    $smartFailed = 0
    $diskStatusWorst = 'good'
    $diskStatusRank = 0
    if ($storage -and $storage.disks) {
        $loads = @($storage.disks | Where-Object { $null -ne $_.load_pct } | Select-Object -ExpandProperty load_pct)
        if ($loads.Count -gt 0) { $diskLoad = ($loads | Measure-Object -Maximum).Maximum }
        $healths = @($storage.disks | Where-Object { $null -ne $_.health.percent } | ForEach-Object { $_.health.percent })
        if ($healths.Count -gt 0) { $diskHealthMin = ($healths | Measure-Object -Minimum).Minimum }
        $temps = @($storage.disks | Where-Object { $null -ne $_.temperature_c } | Select-Object -ExpandProperty temperature_c)
        if ($temps.Count -gt 0) { $diskTempMax = ($temps | Measure-Object -Maximum).Maximum }
        $smartFailed = @($storage.disks | Where-Object { $_.smart.status -eq 'FAILED' }).Count
        foreach ($disk in @($storage.disks)) {
            $rank = switch ([string]$disk.health.status) { 'bad' { 3 } 'caution' { 2 } 'warning' { 1 } default { 0 } }
            if ($rank -gt $diskStatusRank) { $diskStatusRank = $rank; $diskStatusWorst = [string]$disk.health.status }
        }
    }
    $fansTotal = 0; $fansRunning = 0; $liquidPresent = $false; $fansImplausible = 0
    if ($document.cooling -and $document.cooling.PSObject.Properties['fans']) {
        $fansTotal = if ($document.cooling.fan_map) { [int]$document.cooling.fan_map.Count } else { 0 }
        $fansRunning = @($document.cooling.fans | Where-Object { $_.running }).Count
        $liquidPresent = [bool]$document.cooling.liquid_cooling_present
        if ($document.cooling.PSObject.Properties['fans_implausible']) { $fansImplausible = @($document.cooling.fans_implausible).Count }
    }

    if ($null -ne $cpuLoad -and $cpuLoad -ge 95) { Add-HwIssue -Issues $issues -Code 'cpu_load_high' -Severity 'warning' -Message "CPU load is $cpuLoad%." }
    if ($null -ne $ramUsed -and $ramUsed -ge 90) { Add-HwIssue -Issues $issues -Code 'ram_used_high' -Severity 'warning' -Message "RAM usage is $ramUsed%." }
    if ($null -ne $gpuTemp -and $gpuTemp -ge 85) { Add-HwIssue -Issues $issues -Code 'gpu_temp_high' -Severity 'warning' -Message "GPU temperature is $gpuTemp C." }
    if ($null -ne $diskTempMax -and $diskTempMax -ge 65) { Add-HwIssue -Issues $issues -Code 'disk_temp_critical' -Severity 'critical' -Message "Disk temperature is $diskTempMax C." }
    elseif ($null -ne $diskTempMax -and $diskTempMax -ge 55) { Add-HwIssue -Issues $issues -Code 'disk_temp_high' -Severity 'warning' -Message "Disk temperature is $diskTempMax C." }
    if ($diskStatusRank -ge 2) { Add-HwIssue -Issues $issues -Code 'disk_health_critical' -Severity 'critical' -Message "Minimum disk health is $diskHealthMin% ($diskStatusWorst)." }
    elseif ($diskStatusRank -eq 1) { Add-HwIssue -Issues $issues -Code 'disk_health_warning' -Severity 'warning' -Message "Minimum disk health is $diskHealthMin% ($diskStatusWorst)." }
    if ($smartFailed -gt 0) { Add-HwIssue -Issues $issues -Code 'smart_failed' -Severity 'critical' -Message "$smartFailed disk(s) report SMART failure." }
    $cmos = if ($document.voltages) { $document.voltages.cmos_battery_v } else { $null }
    if ($null -ne $cmos -and $cmos -lt 2.8) { Add-HwIssue -Issues $issues -Code 'cmos_battery_low' -Severity 'warning' -Message "CMOS battery voltage is $cmos V." }
    if ($document.cooling -and $document.cooling.PSObject.Properties['liquid_cooling_present'] -and $document.cooling.liquid_cooling_present -and $document.cooling.liquid_cooling_status -eq 'stopped') {
        Add-HwIssue -Issues $issues -Code 'pump_stopped' -Severity 'critical' -Message 'Liquid cooling pump is not running.'
    }
    if ($errors.Count -gt 0) {
        Add-HwIssue -Issues $issues -Code 'collection_errors' -Severity 'info' -Message "$($errors.Count) collection stage(s) reported errors."
    }

    $critical = @($issues | Where-Object { $_.severity -eq 'critical' }).Count
    $warning = @($issues | Where-Object { $_.severity -eq 'warning' }).Count
    $healthStatus = if ($critical -gt 0) { 'critical' } elseif ($warning -gt 0) { 'warning' } else { 'ok' }

    $document.summary = [ordered]@{
        health_status           = $healthStatus
        issues_total            = $issues.Count
        issues_critical         = $critical
        issues_warning          = $warning
        cpu_load_pct            = $cpuLoad
        cpu_temperature_c       = if ($document.temperatures) { $document.temperatures.cpu_package_c } else { $null }
        gpu_load_pct            = $gpuLoad
        gpu_temperature_c       = $gpuTemp
        ram_used_pct            = $ramUsed
        ram_total_gb            = if ($memory) { $memory.total_gb } else { $null }
        disk_load_pct           = $diskLoad
        disk_temperature_max_c  = $diskTempMax
        disk_health_min_pct     = $diskHealthMin
        disk_status_worst       = $diskStatusWorst
        smart_failed            = $smartFailed
        fans_total              = $fansTotal
        fans_running            = $fansRunning
        fans_implausible        = $fansImplausible
        liquid_cooling_present  = $liquidPresent
        cmos_battery_v          = $cmos
        uptime_seconds          = $document.uptime_seconds
    }

    $document.issues = $issues.ToArray()
    $document.collector.errors = $errors.ToArray()
    $duration = [int][Math]::Round(([DateTime]::UtcNow - $started).TotalMilliseconds)
    $document.collector.duration_ms = $duration
    return $document
}

function Get-HwCacheState {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ exists = $false; age_sec = $null; json = $null }
    }
    try {
        $file = Get-Item -LiteralPath $Path
        $age = [int][Math]::Max(0, ([DateTime]::Now - $file.LastWriteTime).TotalSeconds)
        return [pscustomobject]@{ exists = $true; age_sec = $age; json = $null }
    } catch {
        return [pscustomobject]@{ exists = $false; age_sec = $null; json = $null }
    }
}

function Read-HwCacheJson {
    param([string]$Path)
    try {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8)
    } catch {
        return $null
    }
}

function Send-HwZabbix {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Json,
        [Parameter(Mandatory = $true)][string]$SenderPath,
        [Parameter(Mandatory = $true)][string]$Server,
        [Parameter(Mandatory = $true)][string]$HostName,
        [string]$Key = 'hwmetrics.json',
        [int]$TimeoutSec = 30
    )
    if (-not (Test-Path -LiteralPath $SenderPath)) {
        throw "zabbix_sender not found: $SenderPath"
    }
    $escaped = $Json.Replace('\', '\\').Replace('"', '\"')
    $line = '"{0}" {1} "{2}"' -f $HostName, $Key, $escaped
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('hwcollector_sender_{0}.txt' -f $PID)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    try {
        [IO.File]::WriteAllText($temp, $line, $encoding)
        $run = Invoke-HwProcess -FilePath $SenderPath -ArgumentList @('-z', $Server, '-i', $temp, '-t', [string]$TimeoutSec) -TimeoutSec ([Math]::Max(30, $TimeoutSec + 10))
        if ($run.ExitCode -ne 0) {
            throw ("zabbix_sender exited with code {0}: {1} {2}" -f $run.ExitCode, $run.StdOut.Trim(), $run.StdErr.Trim()).Trim()
        }
        return $run.StdOut.Trim()
    } finally {
        try { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Get-HwFreshDocument {
    [CmdletBinding()]
    param($Config, [switch]$ForceCollect)
    if (-not $ForceCollect) {
        $cache = Get-HwCacheState -Path $Config.OutputPath
        if ($cache.exists -and $null -ne $cache.age_sec -and $cache.age_sec -le [int]$Config.CollectorMaxAgeSec) {
            $cached = Read-HwCacheJson -Path $Config.OutputPath
            if (-not [string]::IsNullOrWhiteSpace($cached)) {
                return [pscustomobject]@{ source = 'cache'; json = $cached.Trim(); age_sec = $cache.age_sec }
            }
        }
    }
    $document = Invoke-HwCollection -Config $Config
    $json = ConvertTo-HwJson -InputObject $document -Depth 12
    Write-HwJsonAtomic -Path $Config.OutputPath -Json $json
    return [pscustomobject]@{ source = 'collector'; json = $json; age_sec = 0 }
}

function Get-HwCachedJson {
    [CmdletBinding()]
    param([string]$Path, [string]$Kind)
    $cached = Read-HwCacheJson -Path $Path
    if (-not [string]::IsNullOrWhiteSpace($cached)) { return $cached.Trim() }
    $errorDocument = [ordered]@{
        schema            = 2
        collector         = [ordered]@{
            name        = 'HwCollector'
            version     = $script:HwCollectorVersion
            mode        = $Kind
            host        = (Get-HwHostName)
            fqdn        = (Get-HwHostFqdn)
            duration_ms = $null
            errors      = @([ordered]@{ stage = 'cache'; message = "No $Kind JSON document found at '$Path'." })
        }
        collected_at      = (Get-HwIsoTimestamp)
        collected_at_unix = 0
        error             = "No $Kind JSON document found at '$Path'."
    }
    return (ConvertTo-HwJson -InputObject $errorDocument -Depth 6)
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
$exitCode = 0
$collectModes = @('State', 'Inventory', 'Stdout', 'File', 'Send', 'GetCached')
$collectionMutex = $null
$collectionMutexHeld = $false
try {
    if ($collectModes -contains $Mode) {
        # Only one collection pass may run at a time (service, agent test or a
        # manual start). Wait for the previous pass instead of racing LHM/SMART.
        # A non-elevated console cannot create a Global mutex: fall back to Local.
        try {
            $collectionMutex = New-Object System.Threading.Mutex($false, 'Global\HwCollectorCollect')
        } catch {
            try { $collectionMutex = New-Object System.Threading.Mutex($false, 'Local\HwCollectorCollect') } catch { $collectionMutex = $null }
        }
        if ($collectionMutex) {
            try {
                $collectionMutexHeld = $collectionMutex.WaitOne([TimeSpan]::FromSeconds(240))
            } catch [System.Threading.AbandonedMutexException] {
                $collectionMutexHeld = $true
            }
            if (-not $collectionMutexHeld) {
                throw 'Another HwCollector collection is already running.'
            }
        }
    }

    switch ($Mode) {
        'State' {
            $document = Invoke-HwCollection -Config $config
            $profile = Get-HwStateDocument -Document $document
            $json = ConvertTo-HwJson -InputObject $profile -Depth 12
            Write-HwJsonAtomic -Path $config.StateOutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.StateOutputPath).Length
            Write-HwCollectorLog ('Collected state metrics: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'Inventory' {
            $document = Invoke-HwCollection -Config $config
            $profile = Get-HwInventoryDocument -Document $document
            $json = ConvertTo-HwJson -InputObject $profile -Depth 12
            Write-HwJsonAtomic -Path $config.InventoryOutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.InventoryOutputPath).Length
            Write-HwCollectorLog ('Collected inventory: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'GetState' {
            Write-Output (Get-HwCachedJson -Path $config.StateOutputPath -Kind 'State')
        }
        'GetInventory' {
            Write-Output (Get-HwCachedJson -Path $config.InventoryOutputPath -Kind 'Inventory')
        }
        'Stdout' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Pretty:$Pretty -Depth 12
            Write-Output $json
        }
        'File' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Depth 12
            Write-HwJsonAtomic -Path $config.OutputPath -Json $json
            $size = (Get-Item -LiteralPath $config.OutputPath).Length
            Write-HwCollectorLog ('Collected hardware metrics: {0} bytes, {1} ms' -f $size, $document.collector.duration_ms)
            if ($Pretty) { Write-Output $json }
        }
        'Send' {
            $document = Invoke-HwCollection -Config $config
            $json = ConvertTo-HwJson -InputObject $document -Depth 12
            Write-HwJsonAtomic -Path $config.OutputPath -Json $json
            $hostName = $config.Zabbix.Host
            if ([string]::IsNullOrWhiteSpace($hostName)) { $hostName = Get-HwHostName }
            $result = Send-HwZabbix -Json $json -SenderPath $config.Zabbix.SenderPath -Server $config.Zabbix.Server -HostName $hostName -Key $config.Zabbix.Key
            Write-HwCollectorLog "zabbix_sender: $result"
            Write-Output $result
        }
        'GetCached' {
            $cache = Get-HwCacheState -Path $config.OutputPath
            if ($cache.exists -and $null -ne $cache.age_sec -and $cache.age_sec -le [int]$config.CollectorMaxAgeSec) {
                $cached = Read-HwCacheJson -Path $config.OutputPath
                if (-not [string]::IsNullOrWhiteSpace($cached)) {
                    Write-Output $cached.Trim()
                    break
                }
            }
            if ($cache.exists -and -not $CollectOnMiss -and -not [bool]$config.CollectOnCacheMiss) {
                # Serve the stale snapshot: previous data is more useful than none.
                $stale = Read-HwCacheJson -Path $config.OutputPath
                if (-not [string]::IsNullOrWhiteSpace($stale)) {
                    Write-HwCollectorLog ('Serving stale cache, age {0} s' -f $cache.age_sec) 'WARN'
                    Write-Output $stale.Trim()
                    break
                }
            }
            $fresh = Get-HwFreshDocument -Config $config -ForceCollect
            Write-HwCollectorLog ('Cache miss; collected synchronously ({0} ms)' -f 0)
            Write-Output $fresh.json
            break
        }
    }
} catch {
    $exitCode = 1
    $errorMessage = $_.Exception.Message
    Write-HwCollectorLog "Fatal: $errorMessage" 'ERROR'
    if ($Mode -in @('GetState', 'GetInventory')) {
        $kind = if ($Mode -eq 'GetState') { 'State' } else { 'Inventory' }
        Write-Output (ConvertTo-HwJson -InputObject ([ordered]@{
            schema            = 2
            collector         = [ordered]@{ name = 'HwCollector'; version = $script:HwCollectorVersion; mode = $kind; host = (Get-HwHostName); duration_ms = $null; errors = @([ordered]@{ stage = 'collector'; message = $errorMessage }) }
            collected_at      = (Get-HwIsoTimestamp)
            collected_at_unix = 0
            error             = $errorMessage
        }) -Depth 6)
        $exitCode = 0
    } else {
        $errorJson = ConvertTo-HwJson -InputObject ([ordered]@{
            schema            = 2
            collector         = [ordered]@{
                name        = 'HwCollector'
                version     = $script:HwCollectorVersion
                mode        = $Mode
                host        = $env:COMPUTERNAME
                fqdn        = $env:COMPUTERNAME
                duration_ms = $null
                errors      = @([ordered]@{ stage = 'collector'; message = $errorMessage })
            }
            collected_at      = (Get-HwIsoTimestamp)
            collected_at_unix = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            error             = $errorMessage
        }) -Depth 6
        if ($Mode -eq 'Stdout' -or $Mode -eq 'GetCached') { Write-Output $errorJson }
        elseif ($Mode -eq 'File') { try { Write-HwJsonAtomic -Path $config.OutputPath -Json $errorJson } catch { } }
    }
} finally {
    if ($collectionMutex) {
        if ($collectionMutexHeld) { try { $collectionMutex.ReleaseMutex() } catch { } }
        try { $collectionMutex.Dispose() } catch { }
    }
}
exit $exitCode
