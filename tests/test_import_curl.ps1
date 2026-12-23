param(
    [string]$Server = $env:ZABBIX_URL,
    [string]$Token = $env:ZABBIX_TOKEN
)
$ErrorActionPreference = 'Stop'
if (-not $Server) { throw 'Zabbix API URL is not set. Pass -Server or set ZABBIX_URL.' }
if (-not $Token) { throw 'Zabbix API token is not set. Pass -Token or set ZABBIX_TOKEN.' }
$server = $Server
$token = $Token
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
$payload = @{ jsonrpc = '2.0'; method = 'configuration.import'; params = $params; id = 1 } | ConvertTo-Json -Depth 30 -Compress
$payloadPath = Join-Path $env:TEMP 'zbx_import_payload.json'
[IO.File]::WriteAllText($payloadPath, $payload, (New-Object Text.UTF8Encoding($false)))
Write-Output ('payload bytes: {0}' -f $payload.Length)
$outPath = Join-Path $env:TEMP 'zbx_import_response.json'
$sw = [Diagnostics.Stopwatch]::StartNew()
$proc = Start-Process -FilePath 'curl.exe' -ArgumentList @('-s','-m','60','-H','Content-Type: application/json','-H',("Authorization: Bearer $token"),'--data-binary',("@$payloadPath"),$server,'-o',$outPath,'-w','%{http_code}') -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $env:TEMP 'zbx_curl_code.txt')
$sw.Stop()
Write-Output ('curl exit={0} elapsed={1}ms' -f $proc.ExitCode, $sw.ElapsedMilliseconds)
Write-Output ('http=' + (Get-Content (Join-Path $env:TEMP 'zbx_curl_code.txt') -Raw))
if (Test-Path $outPath) { Get-Content $outPath -Raw -Encoding UTF8 }
