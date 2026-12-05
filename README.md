# Magnet to NAS

Send Windows magnet links and downloaded `.torrent` files directly to an existing Transmission RPC server on your NAS.

The project installs per-user Windows handlers. It does not install Docker, Transmission, a browser extension, or a local torrent client.

## Quick install

Requirements:
- Windows 10 or 11
- Windows PowerShell 5.1 or later
- Git

Clone the repository, then run the installer from PowerShell:

```powershell
git clone https://github.com/mintymelinda/magnet-to-nas.git
cd magnet-to-nas
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

The installer asks for the Transmission RPC URL and credentials. It registers **Magnet to NAS** as a per-user Windows application for both the `magnet:` URL scheme and `.torrent` files. It then opens the Windows Default Apps page for Magnet to NAS. Set **Magnet to NAS** as the default for both **MAGNET** and **.torrent**. Windows protects the user's default-app choice, so this is a required approval; the installer does not silently take over existing defaults.

The installer defaults the RPC URL to `http://localhost:9091/transmission/rpc/`. This is appropriate when Transmission runs on the same Windows PC. If Transmission runs on another computer or a NAS, replace `localhost` in the installer prompt with that server's LAN hostname or IP address, keeping the `/transmission/rpc/` path. The installer also asks whether to delete the local `.torrent` file after Transmission confirms a new torrent was added. This defaults to **No**. The default RPC URL is:

```
http://localhost:9091/transmission/rpc/
```

The password is encrypted with Windows DPAPI for the current Windows user. The handlers and configuration are installed under `%LOCALAPPDATA%\MagnetToNAS`. No administrator privileges should be needed.

## Use it

**Magnet links:** Click a `magnet:` link on a website and approve the browser's confirmation prompt. Windows opens the registered Magnet to NAS handler, which submits the magnet URI to Transmission.

**Downloaded torrent files:** Download a `.torrent` file as usual. Once the download finishes, open the downloaded file from the browser's download list or your Downloads folder. Choose **Magnet to NAS** if Windows asks which application should open it. The handler reads the local torrent file and sends its metainfo to Transmission's `torrent-add` RPC method. It launches through Windows Script Host in the background, so opening a torrent should not leave a PowerShell console on screen. Successful additions and duplicates are silent and recorded in the log. Errors still display a dialog.

The Windows file association controls what happens when a `.torrent` file is opened; it does not force every browser to open files automatically after downloading. To skip the extra click, enable the browser's own **Always open files of this type** / automatic-open option for `.torrent` files when the browser offers it.

## Transmission requirements

- Transmission RPC must be enabled and reachable from the Windows PC.
- If RPC authentication is enabled, provide the matching username and password during installation.
- Keep RPC restricted to your trusted LAN. Do not expose it directly to the public internet.
- The RPC endpoint is the API path ending in `/transmission/rpc/`, not the web UI path ending in `/transmission/web/`.

## Maintenance

Re-run `install.ps1` to update the installed handlers or change the RPC endpoint and credentials.

Run `uninstall.ps1` to remove this user's Magnet to NAS registrations and installed files. It does not change Transmission or remove torrents. If Magnet to NAS was selected as the Windows default for MAGNET or .torrent, choose another handler in Windows Default Apps after uninstalling.

When delete-after-add is enabled, only a local `.torrent` file that Transmission explicitly confirms as newly added is deleted. Duplicate files and files involved in failed or ambiguous requests are kept. This does not delete the torrent or its data from Transmission. Logs are written to `%LOCALAPPDATA%\MagnetToNAS\logs\magnet-to-nas.log`.

## Troubleshooting

- When Transmission runs on this PC, check that `http://localhost:9091/transmission/web/` opens in your browser.
- When Transmission runs on another computer or a NAS, check that its web UI opens using the configured LAN hostname or IP address.
- Confirm the configured RPC URL uses the correct server address and ends in `/transmission/rpc/`.
- In Windows Settings → Apps → Default apps, confirm **Magnet to NAS** is assigned to **MAGNET** and **.torrent**.
- Do not select `powershell.exe` as the application. Choose **Magnet to NAS**.
- Check `%LOCALAPPDATA%\MagnetToNAS\logs\magnet-to-nas.log` for RPC or file errors. Duplicate torrents are logged as duplicates, not failures.

For slow .torrent additions, the log now separates DNS lookup, request-stream setup, request-body send, time waiting for the HTTP response headers, response-body read, and total request time. The `RESPONSE-HEADERS` measurement is the most useful indicator of time spent waiting for Transmission or a proxy after the request body was sent. Each HTTP RPC attempt has a 60-second timeout. The log also notes whether the configured system proxy is bypassed for the RPC destination; it does not record the RPC password or Authorization header.

## Security

Credentials are stored as a DPAPI-encrypted secure string scoped to the Windows user who installed the handler. The config file is not portable to another Windows account or machine. RPC traffic uses HTTP; use this only on a trusted LAN or place the RPC endpoint behind an appropriately secured HTTPS reverse proxy.
