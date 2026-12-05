[CmdletBinding()]
param([Parameter(Mandatory = $true, Position = 0)][string]$TorrentPath)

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
    Write-Log "START FILE HANDLER: $TorrentPath"
    if ([IO.Path]::GetExtension($TorrentPath) -ine '.torrent') {
        throw 'The selected file does not have a .torrent extension.'
    }
    if (-not (Test-Path -LiteralPath $TorrentPath -PathType Leaf)) {
        throw "The torrent file does not exist: $TorrentPath"
    }
    if (-not (Test-Path -LiteralPath $configPath)) {
        throw 'Configuration is missing. Run install.ps1 again.'
    }

    $resolvedPath = (Resolve-Path -LiteralPath $TorrentPath).ProviderPath
    $torrentBytes = [IO.File]::ReadAllBytes($resolvedPath)
    Write-Log "READ FILE: $([IO.Path]::GetFileName($resolvedPath)); bytes=$($torrentBytes.Length)"
    if ($torrentBytes.Length -eq 0) { throw 'The selected .torrent file is empty.' }
    if ([char]($torrentBytes[0]) -ne 'd') {
        throw 'The selected file does not appear to be a valid bencoded .torrent file.'
    }

    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $headers = @{}
    if ($config.authentication) {
        $secure = ConvertTo-SecureString $config.encryptedPassword
        $credential = New-Object System.Management.Automation.PSCredential($config.username, $secure)
        $plainPassword = $credential.GetNetworkCredential().Password
        $headers.Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($credential.UserName + ':' + $plainPassword))
    }

    # Transmission requires a session ID. Its first response normally returns HTTP 409
    # with X-Transmission-Session-Id; retry the actual request with that header.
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
    $arguments = @{
        metainfo = [Convert]::ToBase64String($torrentBytes)
        paused = $false
    }
    $payload = @{ method = 'torrent-add'; arguments = $arguments } | ConvertTo-Json -Depth 8 -Compress
    $response = Invoke-WebRequest -Uri $config.rpcUrl -Method Post -Headers $headers -Body $payload -ContentType 'application/json; charset=utf-8' -UseBasicParsing -ErrorAction Stop
    $result = $response.Content | ConvertFrom-Json
    if ($result.result -ne 'success') { throw "Transmission RPC error: $($result.result)" }

    $fileName = [IO.Path]::GetFileName($resolvedPath)
    if ($result.arguments.'torrent-duplicate') {
        $torrentName = $result.arguments.'torrent-duplicate'.name
        Write-Log "DUPLICATE FILE: $fileName ($torrentName); local file kept"
    } elseif ($result.arguments.'torrent-added') {
        $torrentName = $result.arguments.'torrent-added'.name
        Write-Log "ADDED FILE: $fileName ($torrentName)"

        # Only delete the local download after Transmission explicitly confirms
        # a new torrent was added. Duplicate files and failed RPC requests remain.
        if ($config.deleteTorrentAfterAdd -eq $true) {
            try {
                Remove-Item -LiteralPath $resolvedPath -Force -ErrorAction Stop
                Write-Log "DELETED LOCAL TORRENT FILE AFTER ADD: $fileName"
            } catch {
                # The torrent is already safely in Transmission; report cleanup
                # failure in the log without showing a success or error popup.
                Write-Log "LOCAL TORRENT CLEANUP FAILED: $fileName; $($_.Exception.Message)"
            }
        }
    } else {
        Write-Log "ACCEPTED FILE: $fileName; no torrent-added response, local file kept"
    }

    if ((Test-Path $logPath) -and ((Get-Date) - (Get-Item $logPath).LastWriteTime -gt [TimeSpan]::FromDays(30))) {
        Clear-Content -LiteralPath $logPath
        Write-Log 'Log rotated after 30 days.'
    }
} catch {
    try { Write-Log "ERROR FILE: $($_.Exception.Message)" } catch {}
    try {
        Add-Type -AssemblyName PresentationFramework
        [System.Windows.MessageBox]::Show("Could not add the .torrent file to Transmission. $($_.Exception.Message) See $logPath", 'Magnet to NAS') | Out-Null
    } catch {}
    exit 1
}
