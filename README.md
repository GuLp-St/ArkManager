# ARK Server Manager v2 + Cloud Player Portal & Remote Admin

A zero-dependency Windows toolkit for hosting **ARK: Survival Evolved** dedicated servers (Steam App ID `376030`) with a modern local **Web Server Manager**, a shared **Mod Vault**, multi-profile NTFS junction isolation, crash diagnostics, automated S3/WebDAV backups, and an installable (PWA) **Vercel Player Companion Portal + Remote Phone Admin**.

---

## Key Features

- **One-Click Launcher (`ARK-Manager.bat`) & Streamlined Onboarding**
  - Double-click **`ARK-Manager.bat`** to open the local Web Manager at `http://localhost:8787/`.
  - On first launch, a single **Welcome** screen lets you **Create From Scratch** (with automatic SteamCMD/ARK install, Firewall rules, optional UPnP port-forwarding, and Auto-Start When Ready) or **Import Existing Server** from **Cloud Storage** or a local `.zip`.
  - Automatically detects pre-existing `server\` folders so you never lose or redownload your 30 GB dedicated server install.
- **Shared Mod Vault (`mods-store\`)**
  - Extracts Workshop mods once into `mods-store\extracted\` with a multi-threaded long-path (`\\?\`) extractor (up to 8 threads), cleans raw `.z` cache afterward, and links mods into each profile via **zero-extra-space NTFS junctions**.
  - Resumable SteamCMD batch downloads with live progress bars in both the Local Dashboard and Remote Admin.
  - Built-in **Mod Vault Storage Manager** reports per-mod disk size and profile usage badges, with one-click **Clean Unused Mods**.
- **8-Tab Local Web Server Manager (`http://localhost:8787/`)**
  - **Dashboard:** Server controls, live install/update & mod-sync progress bars, **Auto-Start When Ready**, **Update before Start** (ON by default), live telemetry sparklines, Save History (`.bak` snapshots hidden, **Browse** button on local zips), **Last Crash** snapshot viewer, **Crash-Loop Guard** (pauses after 3 crashes in 10 min with 1-click resume), and **Danger Zone** profile deletion.
  - **Players & Console:** Online players, ban/whitelist/admin lists, live RCON runner, and `ShooterGame.log` viewer.
  - **Server Settings:** 5 sub-tabs (`General & Profile`, `Launch Options`, `GameUserSettings.ini`, `Game.ini`, `Engine.ini`) with Quick Presets, 2-way Visual/Raw editing, per-subtab unsaved change counters, and tab/profile-switch unsaved guards.
  - **Mods Manager:** Global reusable Mod Profiles, Steam Collection importer, **+ Installed Mods** dropdown, drag-and-drop load order, **Install / Update Mods**, and **Mod Vault Storage**.
  - **Backups:** Local / Both / Cloud per-profile modes, BYO S3/R2/WebDAV cloud sync, smart retention & storage budgets, optional safety backup checkbox (ON by default), post-create `.zip` integrity check, and startup orphan temp folder sweep.
  - **Network & Connection:** `Auto-Detect`, `Public IP`, `VPN` (Tailscale / ZeroTier / Radmin / Hamachi / Custom), or `LAN` mode with live verification, Firewall rules, and UPnP forwarding.
  - **Updates & Health:** Non-blocking background GitHub & Steam update checks, scheduled maintenance, 24/7 crash auto-restart watchdog, and 1-click Manager self-update.
  - **Manager Logs:** Retained, searchable, category-filtered activity log (automatically synced to Remote Admin).
  - Sidebar includes **Alerts: ON/OFF** (browser notifications), **Save & Stop All**, and localhost-only Origin/CSRF protection.
- **Deployable Vercel Player Portal + Remote Phone Web Manager (`vercel-portal/`)**
  - Powered by **Vercel Serverless Functions + Supabase Postgres**, installable as a full-screen mobile/desktop **PWA** (`manifest.json` + `sw.js`).
  - **Player Portal:** Password-unlocked companion with live status, players, one-click Steam/Epic join, mods/Workshop links, rates, interactive map heatmap, Dododex calculator, and Resource Codex.
  - **Remote Phone Admin** (unique key or local QR code, no port forwarding needed): start/stop/restart/stop-all, **Update before Start**, **Auto-Start When Ready**, live install & mod-sync progress, **Crash-Loop Guard** resume, **Crash-Log Viewer**, full **Manager Activity Log** sync (filters, search, pagination, `.txt` export), live **`ShooterGame.log`** tail, **one-tap RCON preset chips**, **Local + Cloud Backup Browser**, and **Remote Mod Vault Storage & Cleanup**.
  - Includes login/key auth rate-limiting (`429` backoff) on `/api/unlock` and `/api/remote-admin`.

---

## Fresh-Clone Quick Start

### One-Line PowerShell Install (Recommended)
```powershell
irm https://raw.githubusercontent.com/GuLp-St/ArkManager/main/install.ps1 | iex
```
*(Prompts for install folder, defaults to `C:\ArkManager`, checks disk space, creates an optional Desktop shortcut, and can launch immediately.)*

### CLI Shortcuts
- `ARK-Manager.bat` — Open Manager Web UI (`http://localhost:8787/`)
- `ARK-Manager.bat start` — Launch ARK server + open Manager UI
- `ARK-Manager.bat stop-all` — Gracefully broadcast, `SaveWorld`, and stop all running profiles
- `ARK-Manager.bat update` — Update SteamCMD & ARK server files
- `ARK-Manager.bat backup` — Create a timestamped `.zip` backup immediately
- `ARK-Manager.bat firewall` — Add inbound Windows Firewall rules

### Full Uninstall
Run **`Uninstaller.bat`** next to `ARK-Manager.bat` and type **`UNINSTALL`**. It elevates via UAC, stops this install's servers/scripts, removes `ARK Server*` Scheduled Tasks and Firewall rules, removes shortcuts, safely unlinks NTFS junctions, and deletes the entire folder (including `mods-store\`, using long-path-safe `robocopy /MIR` removal). External cloud backups are not touched.

---

## Repository Structure

- `ARK-Manager.bat` — Main launcher & CLI shortcut wrapper.
- `install.ps1` — One-line PowerShell installer.
- `Uninstaller.bat` — Full interactive uninstaller.
- `scripts/` — Helper scripts (`profiles.ps1`, `launch-server.ps1`, `stop-all-servers.ps1`, `sync-mods.ps1`, `extract-ark-mod.ps1`, `backup-now.ps1`, `cloud-storage.ps1`, `setup-firewall.ps1`, `install-or-update.bat`).
- `templates/WindowsServer/` — Clean starter `GameUserSettings.ini`, `Game.ini`, and `Engine.ini` templates.
- `manager/` — Local backend (`server.ps1`, `lib/remote-relay.ps1`, `lib/diagnostics-and-vault.ps1`, `lib/monitoring.ps1`) and frontend (`index.html`, `styles.css`, `js/ui-core.js`, `js/mods-vault.js`, `ark-ini-schema.js`).
- `vercel-portal/` — Vercel Player Portal + Remote Admin PWA (`api/` serverless functions + `public/` frontend & `sw.js`).
