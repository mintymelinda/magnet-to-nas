[CmdletBinding()]
param([Parameter(Mandatory = $true, Position = 0)][string]$TorrentPath)

$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$configPath = Join-Path $installDir 'config.json'
$logDir = Join-Path $installDir 'logs'
$logPath = Join-Path $logDir 'magnet-to-nas.log'
$rpcTimeoutMilliseconds = 60000

function Write-Log([string]$Message) {
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
    Add-Content -LiteralPath $logPath -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message" -Encoding UTF8
}

function Get-ResponseExcerpt([string]$Content) {
    if ([string]::IsNullOrWhiteSpace($Content)) { return '(empty response body)' }
    $singleLine = ($Content -replace '\s+', ' ').Trim()
    if ($singleLine.Length -gt 400) { return $singleLine.Substring(0, 400) + '...' }
    return $singleLine
}

function Invoke-TransmissionHttpRequest {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$Payload,
        [Parameter(Mandatory = $true)][hashtable]$Headers,
        [Parameter(Mandatory = $true)][string]$RequestLabel,
        [int]$TimeoutMilliseconds = 60000
    )

    $totalTimer = [System.Diagnostics.Stopwatch]::StartNew()
    $request = [System.Net.HttpWebRequest]::Create($Uri)
    $request.Method = 'POST'
    $request.ContentType = 'application/json; charset=utf-8'
    $request.Accept = 'application/json'
    $request.UserAgent = 'MagnetToNAS/1.0'
    $request.AllowAutoRedirect = $false
    $request.KeepAlive = $false
    $request.Timeout = $TimeoutMilliseconds
    $request.ReadWriteTimeout = $TimeoutMilliseconds
    # Avoid the optional Expect: 100-continue round trip for these small LAN RPC posts.
    $request.ServicePoint.Expect100Continue = $false

    foreach ($headerName in $Headers.Keys) {
        $request.Headers[$headerName] = [string]$Headers[$headerName]
    }

    $bodyBytes = [Text.Encoding]::UTF8.GetBytes($Payload)
    $request.ContentLength = $bodyBytes.Length

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $requestStream = $request.GetRequestStream()
    $timer.Stop()
    Write-Log "RPC $RequestLabel REQUEST-STREAM: elapsed-ms=$($timer.ElapsedMilliseconds)"

    $timer.Restart()
    try {
        $requestStream.Write($bodyBytes, 0, $bodyBytes.Length)
    } finally {
        $requestStream.Dispose()
    }
    $timer.Stop()
    Write-Log "RPC $RequestLabel SEND-BODY: elapsed-ms=$($timer.ElapsedMilliseconds); bytes=$($bodyBytes.Length)"

    $httpResponse = $null
    try {
        $timer.Restart()
        try {
            $httpResponse = [System.Net.HttpWebResponse]$request.GetResponse()
        } catch [System.Net.WebException] {
            if ($_.Exception.Response -is [System.Net.HttpWebResponse]) {
                $httpResponse = [System.Net.HttpWebResponse]$_.Exception.Response
            } else {
                throw
            }
        }
        $timer.Stop()
        Write-Log "RPC $RequestLabel RESPONSE-HEADERS: elapsed-ms=$($timer.ElapsedMilliseconds); status=$([int]$httpResponse.StatusCode)"

        $content = ''
        $timer.Restart()
        $responseStream = $httpResponse.GetResponseStream()
        if ($responseStream) {
            $reader = New-Object System.IO.StreamReader($responseStream, [Text.Encoding]::UTF8, $true)
            try {
                $content = $reader.ReadToEnd()
            } finally {
                $reader.Dispose()
            }
        }
        $timer.Stop()
        Write-Log "RPC $RequestLabel READ-BODY: elapsed-ms=$($timer.ElapsedMilliseconds); bytes=$([Text.Encoding]::UTF8.GetByteCount($content))"

        return [pscustomobject]@{
            StatusCode = [int]$httpResponse.StatusCode
            StatusDescription = [string]$httpResponse.StatusDescription
            SessionId = [string]$httpResponse.Headers['X-Transmission-Session-Id']
            Content = $content
        }
    } finally {
        $totalTimer.Stop()
        Write-Log "RPC $RequestLabel TOTAL: elapsed-ms=$($totalTimer.ElapsedMilliseconds)"
        if ($httpResponse) { $httpResponse.Dispose() }
    }
}

$currentStage = 'file validation'
$handlerTimer = [System.Diagnostics.Stopwatch]::StartNew()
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
    $fileName = [IO.Path]::GetFileName($resolvedPath)
    Write-Log "READ FILE: $fileName; bytes=$($torrentBytes.Length)"
    if ($torrentBytes.Length -eq 0) { throw 'The selected .torrent file is empty.' }
    if ([char]($torrentBytes[0]) -ne 'd') {
        throw 'The selected file does not appear to be a valid bencoded .torrent file.'
    }

    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $rpcUri = [Uri]$config.rpcUrl
    if (-not $rpcUri.IsAbsoluteUri -or $rpcUri.Scheme -notin @('http', 'https')) {
        throw 'The configured Transmission RPC URL must be an absolute HTTP or HTTPS URL.'
    }

    $rpcTarget = '{0}://{1}:{2}{3}' -f $rpcUri.Scheme, $rpcUri.Host, $rpcUri.Port, $rpcUri.AbsolutePath
    $headers = @{}
    if ($config.authentication) {
        $secure = ConvertTo-SecureString $config.encryptedPassword
        $credential = New-Object System.Management.Automation.PSCredential($config.username, $secure)
        $plainPassword = $credential.GetNetworkCredential().Password
        $headers.Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($credential.UserName + ':' + $plainPassword))
    }

    $currentStage = 'Transmission RPC DNS lookup'
    Write-Log "RPC DNS START: host=$($rpcUri.DnsSafeHost)"
    $dnsTimer = [System.Diagnostics.Stopwatch]::StartNew()
    $addresses = [System.Net.Dns]::GetHostAddresses($rpcUri.DnsSafeHost)
    $dnsTimer.Stop()
    $addressList = ($addresses | ForEach-Object { $_.IPAddressToString }) -join ','
    $proxyDescription = 'unknown'
    try {
        $defaultProxy = [System.Net.WebRequest]::DefaultWebProxy
        if ($null -eq $defaultProxy -or $defaultProxy.IsBypassed($rpcUri)) {
            $proxyDescription = 'direct'
        } else {
            $proxyDescription = [string]$defaultProxy.GetProxy($rpcUri).Authority
        }
    } catch {
        $proxyDescription = "unavailable: $($_.Exception.Message)"
    }
    Write-Log "RPC TARGET: $rpcTarget; dns-ms=$($dnsTimer.ElapsedMilliseconds); addresses=$addressList; route=$proxyDescription"

    $arguments = @{
        metainfo = [Convert]::ToBase64String($torrentBytes)
        paused = $false
    }
    $payload = @{ method = 'torrent-add'; arguments = $arguments } | ConvertTo-Json -Depth 8 -Compress
    $payloadBytes = [Text.Encoding]::UTF8.GetByteCount($payload)

    # Send the real torrent-add request first. Transmission normally returns
    # HTTP 409 with its current session ID; that response does not process the
    # operation, so retry the exact same payload once with the returned ID.
    $currentStage = 'Transmission RPC request'
    Write-Log "RPC ADD REQUEST: file=$fileName; payload-bytes=$payloadBytes; timeout-ms=$rpcTimeoutMilliseconds"
    $response = Invoke-TransmissionHttpRequest -Uri $config.rpcUrl -Payload $payload -Headers $headers -RequestLabel 'INITIAL' -TimeoutMilliseconds $rpcTimeoutMilliseconds

    if ($response.StatusCode -eq 409) {
        if ([string]::IsNullOrWhiteSpace($response.SessionId)) {
            throw 'Transmission returned HTTP 409 without X-Transmission-Session-Id.'
        }
        $headers['X-Transmission-Session-Id'] = $response.SessionId
        Write-Log 'RPC SESSION CHALLENGE: HTTP 409 received; retrying the same torrent-add payload once with the returned session ID.'
        $response = Invoke-TransmissionHttpRequest -Uri $config.rpcUrl -Payload $payload -Headers $headers -RequestLabel 'RETRY' -TimeoutMilliseconds $rpcTimeoutMilliseconds
    }

    Write-Log "RPC ADD RESPONSE: HTTP $($response.StatusCode) $($response.StatusDescription)"
    if ($response.StatusCode -lt 200 -or $response.StatusCode -ge 300) {
        throw "Transmission RPC returned HTTP $($response.StatusCode) $($response.StatusDescription): $(Get-ResponseExcerpt $response.Content)"
    }

    $currentStage = 'Transmission RPC response parsing'
    try {
        $result = $response.Content | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "Transmission returned HTTP $($response.StatusCode), but its response was not valid JSON: $(Get-ResponseExcerpt $response.Content)"
    }
    if ($result.result -ne 'success') {
        throw "Transmission RPC error: $($result.result)"
    }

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
    $handlerTimer.Stop()
    Write-Log "HANDLER COMPLETE: elapsed-ms=$($handlerTimer.ElapsedMilliseconds)"
} catch {
    $handlerTimer.Stop()
    $failureMessage = $_.Exception.Message
    try { Write-Log "HANDLER FAILED: stage=$currentStage; elapsed-ms=$($handlerTimer.ElapsedMilliseconds); $failureMessage" } catch {}
    try {
        Add-Type -AssemblyName PresentationFramework
        [System.Windows.MessageBox]::Show("Could not add the .torrent file to Transmission during $currentStage. $failureMessage See $logPath", 'Magnet to NAS') | Out-Null
    } catch {}
    exit 1
}
