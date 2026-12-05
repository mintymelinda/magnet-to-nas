[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$logDir = Join-Path $installDir 'logs'
$configPath = Join-Path $installDir 'config.json'
$handlerPath = Join-Path $installDir 'add-magnet.ps1'
$sourceHandler = Join-Path $PSScriptRoot 'add-magnet.ps1'
$protocolKey = 'HKCU:\Software\Classes\magnet'
$rpcDefault = 'http://bigstorageparty.local:9091/transmission/rpc/'
function Read-NonEmpty([string]$Prompt, [string]$Default = '') {
    while ($true) {
        if ($Default) { $value = Read-Host "$Prompt [$Default]"; if ([string]::IsNullOrWhiteSpace($value)) { $value = $Default } }
        else { $value = Read-Host $Prompt }
        if (-not [string]::IsNullOrWhiteSpace($value)) { return $value.Trim() }
        Write-Host 'A value is required.' -ForegroundColor Yellow
    }
}
Write-Host 'Magnet to NAS - Windows installer' -ForegroundColor Cyan
$rpcUrl = Read-NonEmpty 'Transmission RPC URL' $rpcDefault
$uri = [Uri]$rpcUrl
if ($uri.Scheme -notin @('http','https') -or -not $uri.IsAbsoluteUri -or -not $uri.AbsolutePath.EndsWith('/transmission/rpc/')) { throw 'Use an absolute HTTP(S) RPC URL ending in /transmission/rpc/.' }
$useAuth = (Read-Host 'Does Transmission RPC require authentication? [Y/n]').Trim()
if ([string]::IsNullOrWhiteSpace($useAuth)) { $useAuth = 'Y' }
$username = ''; $encryptedPassword = ''
if ($useAuth -match '^(y|yes)$') {
    $username = Read-NonEmpty 'Transmission RPC username'
    $securePassword = Read-Host 'Transmission RPC password' -AsSecureString
    if ($securePassword.Length -eq 0) { throw 'Password cannot be empty when authentication is enabled.' }
    $encryptedPassword = ConvertFrom-SecureString $securePassword
}
New-Item -ItemType Directory -Force -Path $installDir, $logDir | Out-Null
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
if ((Test-Path $protocolKey) -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\\Software\\Classes\\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)$'); username = $username; encryptedPassword = $encryptedPassword }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = 'powershell.exe -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value 'URL:Magnet Protocol'
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command
Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Click a magnet link to test. Windows may ask you to choose the handler the first time.'
