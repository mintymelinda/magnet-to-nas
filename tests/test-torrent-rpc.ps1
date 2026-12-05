$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$handlerPath = Join-Path $repositoryRoot 'add-torrent-file.ps1'
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("MagnetToNASTest-" + [Guid]::NewGuid().ToString('N'))
$installRoot = Join-Path $tempRoot 'MagnetToNAS'
$logRoot = Join-Path $installRoot 'logs'
$configPath = Join-Path $installRoot 'config.json'
$torrentPath = Join-Path $tempRoot 'rpc-fixture.torrent'
$capturePath = Join-Path $tempRoot 'captured-request.json'
$readyPath = Join-Path $tempRoot 'server-ready.txt'
$serverErrorPath = Join-Path $tempRoot 'server-error.txt'
$oldLocalAppData = $env:LOCALAPPDATA
$serverJob = $null

try {
    New-Item -ItemType Directory -Force -Path $logRoot | Out-Null

    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port
    $probe.Stop()

    $serverJob = Start-Job -ArgumentList @($port, $capturePath, $readyPath, $serverErrorPath) -ScriptBlock {
        param($Port, $CapturePath, $ReadyPath, $ServerErrorPath)

        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, [int]$Port)
        $crlf = [string][char]13 + [string][char]10
        $headerTerminator = $crlf + $crlf
        try {
            $listener.Start()
            [IO.File]::WriteAllText($ReadyPath, 'ready')

            for ($requestNumber = 1; $requestNumber -le 2; $requestNumber++) {
                $client = $listener.AcceptTcpClient()
                try {
                    $stream = $client.GetStream()
                    $headerBytes = New-Object 'System.Collections.Generic.List[byte]'

                    while ($true) {
                        $nextByte = $stream.ReadByte()
                        if ($nextByte -lt 0) { throw 'Client closed before completing HTTP headers.' }
                        $headerBytes.Add([byte]$nextByte)
                        $count = $headerBytes.Count
                        if ($count -ge 4) {
                            $bytes = $headerBytes.ToArray()
                            if ($bytes[$count - 4] -eq 13 -and $bytes[$count - 3] -eq 10 -and
                                $bytes[$count - 2] -eq 13 -and $bytes[$count - 1] -eq 10) {
                                break
                            }
                        }
                    }

                    $headerText = [Text.Encoding]::ASCII.GetString($headerBytes.ToArray())
                    $requestLine = ($headerText -split $crlf)[0]
                    if ($requestLine -notmatch '^POST /transmission/rpc/ HTTP/') {
                        throw "Unexpected request line: $requestLine"
                    }

                    $contentLength = 0
                    foreach ($line in ($headerText -split $crlf)) {
                        if ($line -match '(?i)^Content-Length:\s*(\d+)') {
                            $contentLength = [int]$matches[1]
                        }
                    }
                    if ($contentLength -le 0) { throw 'RPC request did not include a positive Content-Length.' }

                    $bodyBytes = New-Object byte[] $contentLength
                    $offset = 0
                    while ($offset -lt $contentLength) {
                        $readCount = $stream.Read($bodyBytes, $offset, $contentLength - $offset)
                        if ($readCount -le 0) { throw 'Client closed before completing the RPC request body.' }
                        $offset += $readCount
                    }

                    if ($requestNumber -eq 1) {
                        $responseText = "HTTP/1.1 409 Conflict" + $crlf +
                            "X-Transmission-Session-Id: mock-session-id" + $crlf +
                            "Content-Length: 0" + $crlf +
                            "Connection: close" + $crlf + $crlf
                    } else {
                        if ($headerText -notmatch '(?im)^X-Transmission-Session-Id:\s*mock-session-id\s*$') {
                            throw 'Retry did not include the session ID returned by the 409 response.'
                        }
                        $requestJson = [Text.Encoding]::UTF8.GetString($bodyBytes)
                        [IO.File]::WriteAllText($CapturePath, $requestJson, [Text.Encoding]::UTF8)

                        Start-Sleep -Milliseconds 900
                        $responseBody = '{"result":"success","arguments":{"torrent-added":{"name":"Synthetic RPC fixture"}}}'
                        $responseBodyBytes = [Text.Encoding]::UTF8.GetBytes($responseBody)
                        $responseHeader = "HTTP/1.1 200 OK" + $crlf +
                            "Content-Type: application/json; charset=utf-8" + $crlf +
                            "Content-Length: $($responseBodyBytes.Length)" + $crlf +
                            "Connection: close" + $crlf + $crlf
                        $responseHeaderBytes = [Text.Encoding]::ASCII.GetBytes($responseHeader)
                        $stream.Write($responseHeaderBytes, 0, $responseHeaderBytes.Length)
                        $stream.Write($responseBodyBytes, 0, $responseBodyBytes.Length)
                        $stream.Flush()
                        continue
                    }

                    $responseHeaderBytes = [Text.Encoding]::ASCII.GetBytes($responseText)
                    $stream.Write($responseHeaderBytes, 0, $responseHeaderBytes.Length)
                    $stream.Flush()
                } finally {
                    $client.Close()
                }
            }
        } catch {
            [IO.File]::WriteAllText($ServerErrorPath, $_.Exception.ToString(), [Text.Encoding]::UTF8)
            throw
        } finally {
            $listener.Stop()
        }
    }

    $readyDeadline = (Get-Date).AddSeconds(15)
    while (-not (Test-Path -LiteralPath $readyPath) -and (Get-Date) -lt $readyDeadline) {
        if ($serverJob.State -eq 'Failed') { throw (Receive-Job -Job $serverJob | Out-String) }
        Start-Sleep -Milliseconds 100
    }
    if (-not (Test-Path -LiteralPath $readyPath)) { throw 'Mock Transmission server did not start.' }

    $env:LOCALAPPDATA = $tempRoot
    $config = [ordered]@{
        rpcUrl = "http://127.0.0.1:$port/transmission/rpc/"
        authentication = $false
        username = ''
        encryptedPassword = ''
        deleteTorrentAfterAdd = $true
    }
    $config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8

    $torrentBytes = [Text.Encoding]::ASCII.GetBytes('d4:infod4:name4:testee')
    [IO.File]::WriteAllBytes($torrentPath, $torrentBytes)

    $powershellExe = Join-Path $PSHOME 'powershell.exe'
    & $powershellExe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $handlerPath $torrentPath
    $handlerExitCode = $LASTEXITCODE
    if ($handlerExitCode -ne 0) { throw "Handler exited with code $handlerExitCode." }

    $serverWait = Wait-Job -Job $serverJob -Timeout 10
    if (-not $serverWait) { throw 'Mock Transmission server did not receive the expected retry request.' }
    if ($serverJob.State -eq 'Failed') { throw (Receive-Job -Job $serverJob | Out-String) }
    if (Test-Path -LiteralPath $serverErrorPath) {
        throw (Get-Content -LiteralPath $serverErrorPath -Raw)
    }
    if (-not (Test-Path -LiteralPath $capturePath)) { throw 'Mock server did not capture the torrent-add request.' }

    $captured = Get-Content -LiteralPath $capturePath -Raw | ConvertFrom-Json
    if ($captured.method -ne 'torrent-add') { throw "Unexpected RPC method: $($captured.method)" }
    if ($captured.arguments.paused -ne $false) { throw 'Torrent-add request did not set paused=false.' }
    $decodedTorrent = [Convert]::FromBase64String($captured.arguments.metainfo)
    if ([Convert]::ToBase64String($decodedTorrent) -ne [Convert]::ToBase64String($torrentBytes)) {
        throw 'The metainfo sent to Transmission did not match the original .torrent bytes.'
    }
    if (Test-Path -LiteralPath $torrentPath) {
        throw 'Delete-after-add did not remove the local torrent after the mocked torrent-added response.'
    }

    $logPath = Join-Path $logRoot 'magnet-to-nas.log'
    $log = Get-Content -LiteralPath $logPath -Raw
    foreach ($expected in @(
        'RPC TARGET:',
        'RPC INITIAL REQUEST-STREAM:',
        'RPC INITIAL RESPONSE-HEADERS:',
        'RPC SESSION CHALLENGE: HTTP 409',
        'RPC RETRY RESPONSE-HEADERS:',
        'RPC RETRY READ-BODY:',
        'RPC RETRY TOTAL:',
        'ADDED FILE:',
        'DELETED LOCAL TORRENT FILE AFTER ADD:',
        'HANDLER COMPLETE:'
    )) {
        if ($log -notmatch [regex]::Escape($expected)) { throw "Expected log event was missing: $expected" }
    }

    $responseTiming = [regex]::Match($log, 'RPC RETRY RESPONSE-HEADERS: elapsed-ms=(\d+)')
    if (-not $responseTiming.Success -or [int]$responseTiming.Groups[1].Value -lt 700) {
        throw 'The RPC response timing did not capture the mock server delay.'
    }

    Write-Host 'PASS: Transmission HTTP 409 retry, metainfo integrity, add confirmation, optional cleanup, and measured server-response delay.'
} finally {
    if ($serverJob) {
        if ($serverJob.State -eq 'Running') { Stop-Job -Job $serverJob -ErrorAction SilentlyContinue }
        Remove-Job -Job $serverJob -Force -ErrorAction SilentlyContinue
    }
    $env:LOCALAPPDATA = $oldLocalAppData
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
