#requires -Version 5.1
<#
    Shared MSI helpers for the HwCollector 1.1 build scripts.
#>

function Get-HwMsiProductCode {
    <#
        Deterministic ProductCode per product version.

        MajorUpgrade keeps the UpgradeCode stable and expects a different
        ProductCode for every version, otherwise a newer MSI is treated as a
        reinstall of the same product. Deriving the code from
        "HwCollector|<version>" keeps rebuilds of the same version reproducible.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Version
    )
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes('HwCollector|' + $Version))
    } finally {
        $sha.Dispose()
    }
    $guid = New-Object byte[] 16
    [Array]::Copy($bytes, $guid, 16)
    $guid[6] = ($guid[6] -band 0x0F) -bor 0x50
    $guid[8] = ($guid[8] -band 0x3F) -bor 0x80
    return ((New-Object Guid (,$guid)).ToString().ToUpperInvariant())
}
