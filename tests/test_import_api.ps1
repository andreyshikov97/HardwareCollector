param(
    [string]$Server = $env:ZABBIX_URL,
    [string]$Token = $env:ZABBIX_TOKEN
)
$ErrorActionPreference = 'Stop'
if (-not $Server) { throw 'Zabbix API URL is not set. Pass -Server or set ZABBIX_URL.' }
if (-not $Token) { throw 'Zabbix API token is not set. Pass -Token or set ZABBIX_TOKEN.' }
$server = $Server
$token = $Token

function Invoke-ZbxApi {
    param([string]$Method, $Params, [string]$AuthToken)
    $payload = @{ jsonrpc = '2.0'; method = $Method; params = $Params; id = 1 } | ConvertTo-Json -Depth 30 -Compress
    $headers = @{}
    if ($AuthToken) { $headers['Authorization'] = "Bearer $AuthToken" }
    return Invoke-RestMethod -Uri $server -Method Post -ContentType 'application/json' -Headers $headers -Body $payload -TimeoutSec 60
}

$yamlPath = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'tools\test_import.yaml'
$source = Get-Content -LiteralPath $yamlPath -Raw -Encoding UTF8
$params = @{
    format = 'yaml'
    source = $source
    rules  = @{
        templates       = @{ createMissing = $true; updateExisting = $true }
        templateLinkage = @{ createMissing = $true }
        items           = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
        triggers        = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
        discoveryRules  = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
        graphs          = @{ createMissing = $true; updateExisting = $true; deleteMissing = $false }
        valueMaps       = @{ createMissing = $true; updateExisting = $true }
    }
}
$result = Invoke-ZbxApi -Method 'configuration.import' -Params $params -AuthToken $token
$result | ConvertTo-Json -Depth 10
