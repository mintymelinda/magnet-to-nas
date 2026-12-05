[CmdletBinding()]
param()
$protocolKey = 'HKCU:\Software\Classes\magnet'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
if (Test-Path $protocolKey) {
    Remove-Item -LiteralPath $protocolKey -Recurse -Force
    Write-Host 'Removed this user magnet: protocol registration.'
} else { Write-Host 'No magnet: protocol registration found for this user.' }
if (Test-Path $installDir) {
    Remove-Item -LiteralPath $installDir -Recurse -Force
    Write-Host "Removed $installDir"
}
Write-Host 'Transmission and existing torrents were not changed.'
