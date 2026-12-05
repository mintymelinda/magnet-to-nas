# Magnet to NAS

Send Windows `magnet:` links directly to an existing Transmission RPC server on your NAS.

The project installs a per-user Windows URL protocol handler. It does not install Docker, Transmission, a browser extension, or a local torrent client.

## Quick install

Requirements:
- Windows 10 or 11
- PowerShell 5.1 or later
- Git

Clone the repository, then run the installer from PowerShell:

```powershell
git clone https://github.com/mintymelinda/magnet-to-nas.git
cd magnet-to-nas
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

The installer asks for the Transmission RPC URL and credentials. It registers **Magnet to NAS** as a per-user Windows application for the `magnet:` URL scheme, not as `powershell.exe`. It then opens the Windows Default Apps page for Magnet to NAS. Choose **Set default** (or assign the `MAGNET` link type to Magnet to NAS). Windows protects the user's default-app choice, so this is a required one-time approval; the installer does not bypass it. The default RPC URL is:

```
http://bigstorageparty.local:9091/transmission/rpc/
```

It stores the password encrypted with Windows DPAPI for the current Windows user, installs the handler under `%LOCALAPPDATA%\MagnetToNAS`, and registers the `magnet:` protocol for the current user. No administrator privileges should be needed.

Once **Magnet to NAS** is selected as the `MAGNET` default in Windows Settings, click a magnet link and approve the browser's confirmation prompt.

## Transmission requirements

- Transmission RPC must be enabled and reachable from the Windows PC.
- If RPC authentication is enabled, provide the matching username and password during installation.
- Keep RPC restricted to your trusted LAN. Do not expose it directly to the public internet.
- The RPC endpoint is the API path ending in `/transmission/rpc/`, not the web UI path ending in `/transmission/web/`.

## Maintenance

Re-run `install.ps1` to update the installed handler or change the RPC endpoint and credentials.

Run `uninstall.ps1` to remove this user's protocol registration and installed files. It does not change Transmission or remove torrents.

Logs are written to `%LOCALAPPDATA%\MagnetToNAS\logs\` and old logs are pruned after 30 days.

## Troubleshooting

- Check that `http://bigstorageparty.local:9091/transmission/web/` opens in your browser.
- Confirm the RPC URL is `http://bigstorageparty.local:9091/transmission/rpc/`.
- Check `%LOCALAPPDATA%\MagnetToNAS\logs\magnet-to-nas.log`.
- A duplicate torrent is reported as a duplicate, not as a failure.

## Security

Credentials are stored as a DPAPI-encrypted secure string scoped to the Windows user who installed the handler. The config file is not portable to another Windows account or machine. RPC traffic uses HTTP; use this only on a trusted LAN or place the RPC endpoint behind an appropriately secured HTTPS reverse proxy.
