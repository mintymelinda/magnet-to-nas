[CmdletBinding()]
param()
$protocolKey = 'HKCU:\Software\Classes\magnet'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
if (Test-Path $protocolKey) {
    $commandKey = Join-Path $protocolKey 'shell\open\command'
    $currentCommand = if (Test-Path $commandKey) { (Get-Item $commandKey).GetValue('') } else { '' }
    if ($currentCommand -like '*MagnetToNAS*') {
        Remove-Item -LiteralPath $protocolKey -Recurse -Force
        Write-Host 'Removed Magnet to NAS protocol registration.'
        if (Test-Path $backupPath) {
            & reg.exe import $backupPath | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Warning 'Could not restore the previous magnet association automatically.' }
            else { Write-Host 'Restored the previous magnet: association.' }
        }
    } else { Write-Host 'The current magnet: association is not owned by Magnet to NAS; leaving it unchanged.' }
} else { Write-Host 'No magnet: protocol registration found for this user.' }
if (Test-Path $installDir) {
    Remove-Item -LiteralPath $installDir -Recurse -Force
    Write-Host "Removed $installDir"
}
Write-Host 'Transmission and existing torrents were not changed.'
