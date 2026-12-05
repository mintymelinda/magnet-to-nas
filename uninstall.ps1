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

$magnetCommandKey = Join-Path $progIdKey 'shell\open\command'
$torrentCommandKey = Join-Path $torrentProgIdKey 'shell\open\command'
$magnetCommand = if (Test-Path $magnetCommandKey) { (Get-Item $magnetCommandKey).GetValue('') } else { '' }
$torrentCommand = if (Test-Path $torrentCommandKey) { (Get-Item $torrentCommandKey).GetValue('') } else { '' }
$ownsMagnetHandler = $magnetCommand -like '*\MagnetToNAS\add-magnet.ps1*'
$ownsTorrentHandler = ($torrentCommand -like '*\MagnetToNAS\launch-torrent.vbs*') -or ($torrentCommand -like '*\MagnetToNAS\add-torrent-file.ps1*')

if ($ownsMagnetHandler -or $ownsTorrentHandler) {
    if ($ownsMagnetHandler) {
        $registeredMagnetProgId = if (Test-Path $protocolKey) { (Get-Item $protocolKey).GetValue('') } else { '' }
        if ($registeredMagnetProgId -eq 'MagnetToNAS') {
            Remove-Item -LiteralPath $protocolKey -Recurse -Force
            Write-Host 'Removed Magnet to NAS magnet-link registration.'
            if (Test-Path $backupPath) {
                & reg.exe import $backupPath | Out-Null
                if ($LASTEXITCODE -ne 0) { Write-Warning 'Could not restore the previous magnet protocol registration automatically.' }
                else { Write-Host 'Restored the previous magnet protocol registration.' }
            }
        }
        if (Test-Path $progIdKey) { Remove-Item -LiteralPath $progIdKey -Recurse -Force }
    }

    if ($ownsTorrentHandler) {
        if (Test-Path $torrentProgIdKey) { Remove-Item -LiteralPath $torrentProgIdKey -Recurse -Force }
        if (Test-Path $torrentOpenWithKey) {
            Remove-ItemProperty -Path $torrentOpenWithKey -Name 'MagnetToNAS.Torrent' -ErrorAction SilentlyContinue
            if ((Get-Item $torrentOpenWithKey).GetValueNames().Count -eq 0) {
                Remove-Item -LiteralPath $torrentOpenWithKey -Force
            }
        }
        Write-Host 'Removed Magnet to NAS .torrent-file registration.'
    }

    if (Test-Path $capabilitiesKey) { Remove-Item -LiteralPath $capabilitiesKey -Recurse -Force }
    if (Test-Path $registeredAppsKey) {
        Remove-ItemProperty -Path $registeredAppsKey -Name 'Magnet to NAS' -ErrorAction SilentlyContinue
    }
} else {
    Write-Host 'No Magnet to NAS handler registration was found; leaving Windows file and protocol associations unchanged.'
}

# Refresh the Windows association cache after changing protocol or file registrations.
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

if ($ownsMagnetHandler -or $ownsTorrentHandler) {
    if (Test-Path $installDir) {
        Remove-Item -LiteralPath $installDir -Recurse -Force
        Write-Host "Removed $installDir"
    }
}
Write-Host 'If Magnet to NAS was selected as the Windows MAGNET or .torrent default, choose another handler in Settings > Apps > Default apps.'
Write-Host 'Transmission and existing torrents were not changed.'
