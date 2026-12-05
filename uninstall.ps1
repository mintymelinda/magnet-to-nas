[CmdletBinding()]
param()
$protocolKey = 'HKCU:\Software\Classes\magnet'
$progIdKey = 'HKCU:\Software\Classes\MagnetToNAS'
$torrentProgIdKey = 'HKCU:\Software\Classes\MagnetToNAS.Torrent'
$torrentOpenWithKey = 'HKCU:\Software\Classes\.torrent\OpenWithProgids'
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$commandKey = Join-Path $progIdKey 'shell\open\command'
$currentCommand = if (Test-Path $commandKey) { (Get-Item $commandKey).GetValue('') } else { '' }

if ($currentCommand -like '*MagnetToNAS*') {
    if (Test-Path $protocolKey) { Remove-Item -LiteralPath $protocolKey -Recurse -Force }
    if (Test-Path $progIdKey) { Remove-Item -LiteralPath $progIdKey -Recurse -Force }
    if (Test-Path $torrentProgIdKey) { Remove-Item -LiteralPath $torrentProgIdKey -Recurse -Force }
    if (Test-Path $torrentOpenWithKey) {
        Remove-ItemProperty -Path $torrentOpenWithKey -Name 'MagnetToNAS.Torrent' -ErrorAction SilentlyContinue
        if ((Get-Item $torrentOpenWithKey).GetValueNames().Count -eq 0) {
            Remove-Item -LiteralPath $torrentOpenWithKey -Force
        }
    }
    if (Test-Path $capabilitiesKey) { Remove-Item -LiteralPath $capabilitiesKey -Recurse -Force }
    if (Test-Path $registeredAppsKey) {
        Remove-ItemProperty -Path $registeredAppsKey -Name 'Magnet to NAS' -ErrorAction SilentlyContinue
    }
    Write-Host 'Removed Magnet to NAS protocol registration.'
    if (Test-Path $backupPath) {
        & reg.exe import $backupPath | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Could not restore the previous magnet protocol registration automatically.' }
        else { Write-Host 'Restored the previous magnet protocol registration.' }
    }
} else {
    Write-Host 'The current magnet: association is not owned by Magnet to NAS; leaving it unchanged.'
}

# Refresh the Windows association cache after changing protocol registration.
if (-not ('MagnetToNASShellNotify' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MagnetToNASShellNotify {
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2);
}
'@
}
[MagnetToNASShellNotify]::SHChangeNotify(0x08000000, 0x1003, [IntPtr]::Zero, [IntPtr]::Zero)

if (Test-Path $installDir) {
    Remove-Item -LiteralPath $installDir -Recurse -Force
    Write-Host "Removed $installDir"
}
Write-Host 'If Magnet to NAS was selected as the Windows MAGNET or .torrent default, choose another handler in Settings > Apps > Default apps.'
Write-Host 'Transmission and existing torrents were not changed.'
