[CmdletBinding()]
param([Parameter(Mandatory = $true, Position = 0)][string]$MagnetUri)
$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$configPath = Join-Path $installDir 'config.json'
$logDir = Join-Path $installDir 'logs'
$logPath = Join-Path $logDir 'magnet-to-nas.log'
function Write-Log([string]$Message) {
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
    Add-Content -LiteralPath $logPath -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" -Encoding UTF8
}
try {
    if ($MagnetUri -notmatch '^magnet:\?') { throw 'The supplied URL is not a magnet link.' }
    if (-not (Test-Path -LiteralPath $configPath)) { throw 'Configuration is missing. Run install.ps1 again.' }
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $headers = @{}
    if ($config.authentication) {
        $secure = ConvertTo-SecureString $config.encryptedPassword
        $credential = New-Object System.Management.Automation.PSCredential($config.username, $secure)
        $plainPassword = $credential.GetNetworkCredential().Password
        $headers.Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($credential.UserName + ':' + $plainPassword))
    }
    try {
        $null = Invoke-WebRequest -Uri $config.rpcUrl -Method Post -Headers $headers -Body '{}' -ContentType 'application/json' -UseBasicParsing -ErrorAction Stop
        throw 'Transmission did not request a session ID. Verify that the configured URL is the RPC endpoint.'
    } catch {
        $response = $_.Exception.Response
        if (-not $response -or [int]$response.StatusCode -ne 409) { throw }
        $sessionId = $response.Headers['X-Transmission-Session-Id']
        if (-not $sessionId) { $sessionId = $response.Headers.Get('X-Transmission-Session-Id') }
    }
    if (-not $sessionId) { throw 'Transmission returned HTTP 409 without an RPC session ID.' }
    $headers['X-Transmission-Session-Id'] = $sessionId
    $payload = @{ method = 'torrent-add'; arguments = @{ filename = $MagnetUri; paused = $false } } | ConvertTo-Json -Depth 8 -Compress
    $response = Invoke-WebRequest -Uri $config.rpcUrl -Method Post -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($payload)) -ContentType 'application/json' -UseBasicParsing -ErrorAction Stop
    $result = $response.Content | ConvertFrom-Json
    if ($result.result -ne 'success') { throw "Transmission RPC error: $($result.result)" }
    if ($result.arguments.'torrent-duplicate') { Write-Log "DUPLICATE: $($result.arguments.'torrent-duplicate'.name)" }
    elseif ($result.arguments.'torrent-added') { Write-Log "ADDED: $($result.arguments.'torrent-added'.name)" }
    else { Write-Log "ACCEPTED: $MagnetUri" }
    if ((Test-Path $logPath) -and ((Get-Date) - (Get-Item $logPath).LastWriteTime -gt [TimeSpan]::FromDays(30))) {
        Clear-Content -LiteralPath $logPath
        Write-Log 'Log rotated after 30 days.'
    }
} catch {
    try { Write-Log "ERROR: $($_.Exception.Message)" } catch {}
    try {
        Add-Type -AssemblyName PresentationFramework
        [System.Windows.MessageBox]::Show("Could not add magnet to Transmission. $($_.Exception.Message) See $logPath", 'Magnet to NAS') | Out-Null
    } catch {}
    exit 1
}
