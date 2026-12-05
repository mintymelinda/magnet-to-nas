[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$installDir = Join-Path $env:LOCALAPPDATA 'MagnetToNAS'
$logDir = Join-Path $installDir 'logs'
$configPath = Join-Path $installDir 'config.json'
$handlerPath = Join-Path $installDir 'add-magnet.ps1'
$sourceHandler = Join-Path $PSScriptRoot 'add-magnet.ps1'
$torrentHandlerPath = Join-Path $installDir 'add-torrent-file.ps1'
$sourceTorrentHandler = Join-Path $PSScriptRoot 'add-torrent-file.ps1'
$torrentLauncherPath = Join-Path $installDir 'launch-torrent.vbs'
$sourceTorrentLauncher = Join-Path $PSScriptRoot 'launch-torrent.vbs'
$protocolKey = 'HKCU:\Software\Classes\magnet'
$rpcDefault = 'http://bigstorageparty.local:9091/transmission/rpc/'
$powershellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $powershellExe)) { throw 'Windows PowerShell 5.1 was not found at the expected Windows system path.' }
if (-not (Test-Path -LiteralPath $sourceHandler)) { throw 'add-magnet.ps1 is missing. Run the installer from the cloned repository directory.' }
if (-not (Test-Path -LiteralPath $sourceTorrentHandler)) { throw 'add-torrent-file.ps1 is missing. Run the installer from the updated repository directory.' }
if (-not (Test-Path -LiteralPath $sourceTorrentLauncher)) { throw 'launch-torrent.vbs is missing. Run the installer from the updated repository directory.' }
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
if ($useAuth -match '^(y|yes)
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$existingCommandKey = Join-Path $protocolKey 'shell\open\command'
$existingCommand = if (Test-Path $existingCommandKey) { (Get-Item $existingCommandKey).GetValue('') } else { '' }
$alreadyOwnedByMagnetToNAS = $existingCommand -like '*MagnetToNAS*'
if ((Test-Path $protocolKey) -and -not $alreadyOwnedByMagnetToNAS -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\Software\Classes\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
Copy-Item -LiteralPath $sourceTorrentHandler -Destination $torrentHandlerPath -Force
Copy-Item -LiteralPath $sourceTorrentLauncher -Destination $torrentLauncherPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}
) {
    $username = Read-NonEmpty 'Transmission RPC username'
    $securePassword = Read-Host 'Transmission RPC password' -AsSecureString
    if ($securePassword.Length -eq 0) { throw 'Password cannot be empty when authentication is enabled.' }
    $encryptedPassword = ConvertFrom-SecureString $securePassword
}
$deleteTorrentAfterAddAnswer = (Read-Host 'Delete the local .torrent file after Transmission confirms a new torrent was added? [y/N]').Trim()
$deleteTorrentAfterAdd = $deleteTorrentAfterAddAnswer -match '^(y|yes)
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$existingCommandKey = Join-Path $protocolKey 'shell\open\command'
$existingCommand = if (Test-Path $existingCommandKey) { (Get-Item $existingCommandKey).GetValue('') } else { '' }
$alreadyOwnedByMagnetToNAS = $existingCommand -like '*MagnetToNAS*'
if ((Test-Path $protocolKey) -and -not $alreadyOwnedByMagnetToNAS -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\Software\Classes\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
Copy-Item -LiteralPath $sourceTorrentHandler -Destination $torrentHandlerPath -Force
Copy-Item -LiteralPath $sourceTorrentLauncher -Destination $torrentLauncherPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)$'); username = $username; encryptedPassword = $encryptedPassword }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}

New-Item -ItemType Directory -Force -Path $installDir, $logDir | Out-Null
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$existingCommandKey = Join-Path $protocolKey 'shell\open\command'
$existingCommand = if (Test-Path $existingCommandKey) { (Get-Item $existingCommandKey).GetValue('') } else { '' }
$alreadyOwnedByMagnetToNAS = $existingCommand -like '*MagnetToNAS*'
if ((Test-Path $protocolKey) -and -not $alreadyOwnedByMagnetToNAS -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\Software\Classes\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
Copy-Item -LiteralPath $sourceTorrentHandler -Destination $torrentHandlerPath -Force
Copy-Item -LiteralPath $sourceTorrentLauncher -Destination $torrentLauncherPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)$'); username = $username; encryptedPassword = $encryptedPassword }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}
); username = $username; encryptedPassword = $encryptedPassword; deleteTorrentAfterAdd = $deleteTorrentAfterAdd }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}
) {
    $username = Read-NonEmpty 'Transmission RPC username'
    $securePassword = Read-Host 'Transmission RPC password' -AsSecureString
    if ($securePassword.Length -eq 0) { throw 'Password cannot be empty when authentication is enabled.' }
    $encryptedPassword = ConvertFrom-SecureString $securePassword
}
$deleteTorrentAfterAddAnswer = (Read-Host 'Delete the local .torrent file after Transmission confirms a new torrent was added? [y/N]').Trim()
$deleteTorrentAfterAdd = $deleteTorrentAfterAddAnswer -match '^(y|yes)
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$existingCommandKey = Join-Path $protocolKey 'shell\open\command'
$existingCommand = if (Test-Path $existingCommandKey) { (Get-Item $existingCommandKey).GetValue('') } else { '' }
$alreadyOwnedByMagnetToNAS = $existingCommand -like '*MagnetToNAS*'
if ((Test-Path $protocolKey) -and -not $alreadyOwnedByMagnetToNAS -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\Software\Classes\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
Copy-Item -LiteralPath $sourceTorrentHandler -Destination $torrentHandlerPath -Force
Copy-Item -LiteralPath $sourceTorrentLauncher -Destination $torrentLauncherPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)$'); username = $username; encryptedPassword = $encryptedPassword }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}

New-Item -ItemType Directory -Force -Path $installDir, $logDir | Out-Null
$backupPath = Join-Path $installDir 'previous-magnet-association.reg'
$existingCommandKey = Join-Path $protocolKey 'shell\open\command'
$existingCommand = if (Test-Path $existingCommandKey) { (Get-Item $existingCommandKey).GetValue('') } else { '' }
$alreadyOwnedByMagnetToNAS = $existingCommand -like '*MagnetToNAS*'
if ((Test-Path $protocolKey) -and -not $alreadyOwnedByMagnetToNAS -and -not (Test-Path $backupPath)) {
    & reg.exe export 'HKCU\Software\Classes\magnet' $backupPath /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not back up the existing magnet: association; no registry changes were made.' }
}
Copy-Item -LiteralPath $sourceHandler -Destination $handlerPath -Force
Copy-Item -LiteralPath $sourceTorrentHandler -Destination $torrentHandlerPath -Force
Copy-Item -LiteralPath $sourceTorrentLauncher -Destination $torrentLauncherPath -Force
$config = [ordered]@{ rpcUrl = $rpcUrl; authentication = ($useAuth -match '^(y|yes)$'); username = $username; encryptedPassword = $encryptedPassword }
$config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding UTF8
$command = '"' + $powershellExe + '" -NoLogo -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $handlerPath + '" "%1"'
$wscriptExe = Join-Path $env:SystemRoot 'System32\wscript.exe'
if (-not (Test-Path -LiteralPath $wscriptExe)) { throw 'Windows Script Host was not found at the expected Windows system path.' }
$torrentCommand = '"' + $wscriptExe + '" //B //NoLogo "' + $torrentLauncherPath + '" "%1"'

# Register an application-specific ProgID and advertise it to Windows Default Apps.
# Windows 10/11 require the user to choose the default; an installer must not
# silently overwrite the protected UserChoice association.
$applicationName = 'Magnet to NAS'
$progId = 'MagnetToNAS'
$progIdKey = "HKCU:\Software\Classes\$progId"
$capabilitiesKey = 'HKCU:\Software\MagnetToNAS\Capabilities'
$registeredAppsKey = 'HKCU:\Software\RegisteredApplications'
$torrentProgId = 'MagnetToNAS.Torrent'
$torrentProgIdKey = "HKCU:\Software\Classes\$torrentProgId"
$torrentExtensionKey = 'HKCU:\Software\Classes\.torrent'
$torrentOpenWithKey = Join-Path $torrentExtensionKey 'OpenWithProgids'
$fileAssociationsKey = Join-Path $capabilitiesKey 'FileAssociations'

New-Item -Path $progIdKey -Force | Out-Null
Set-Item -Path $progIdKey -Value 'Magnet to NAS URL'
New-Item -Path (Join-Path $progIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $progIdKey 'shell\open\command') -Value $command

# Register .torrent files as an Open With option and a declared application capability.
# Do not set the .torrent extension's default value; the user chooses it in Default Apps.
New-Item -Path $torrentProgIdKey -Force | Out-Null
Set-Item -Path $torrentProgIdKey -Value 'Magnet to NAS Torrent File'
New-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $torrentProgIdKey 'shell\open\command') -Value $torrentCommand
New-Item -Path $torrentOpenWithKey -Force | Out-Null
New-ItemProperty -Path $torrentOpenWithKey -Name $torrentProgId -Value '' -PropertyType String -Force | Out-Null

New-Item -Path $protocolKey -Force | Out-Null
Set-Item -Path $protocolKey -Value $progId
New-ItemProperty -Path $protocolKey -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
New-Item -Path (Join-Path $protocolKey 'shell\open\command') -Force | Out-Null
Set-Item -Path (Join-Path $protocolKey 'shell\open\command') -Value $command

New-Item -Path $capabilitiesKey -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationName' -Value $applicationName -PropertyType String -Force | Out-Null
New-ItemProperty -Path $capabilitiesKey -Name 'ApplicationDescription' -Value 'Send magnet links and .torrent files to Transmission on your NAS.' -PropertyType String -Force | Out-Null
$urlAssociationsKey = Join-Path $capabilitiesKey 'URLAssociations'
New-Item -Path $urlAssociationsKey -Force | Out-Null
New-ItemProperty -Path $urlAssociationsKey -Name 'magnet' -Value $progId -PropertyType String -Force | Out-Null
New-Item -Path $fileAssociationsKey -Force | Out-Null
New-ItemProperty -Path $fileAssociationsKey -Name '.torrent' -Value $torrentProgId -PropertyType String -Force | Out-Null
New-Item -Path $registeredAppsKey -Force | Out-Null
New-ItemProperty -Path $registeredAppsKey -Name $applicationName -Value 'Software\MagnetToNAS\Capabilities' -PropertyType String -Force | Out-Null

# Tell Explorer and the Windows default-app UI that a new association exists.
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
Start-Sleep -Seconds 1

Write-Host 'Installation complete.' -ForegroundColor Green
Write-Host "RPC endpoint: $rpcUrl"
Write-Host "Installed to: $installDir"
Write-Host 'Windows will now open Default Apps. Set Magnet to NAS for MAGNET links and .torrent files.'
try {
    Start-Process 'ms-settings:defaultapps?registeredAppUser=Magnet%20to%20NAS'
} catch {
    Write-Host 'Open Settings > Apps > Default apps, choose Magnet to NAS, then set MAGNET and .torrent to Magnet to NAS.' -ForegroundColor Yellow
}
