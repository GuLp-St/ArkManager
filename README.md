# ARK Server Manager v2 + Cloud Player Portal

A complete, zero-dependency Windows toolkit for hosting an **ARK: Survival Evolved** dedicated server (Steam App ID `376030`) with a modern local **Web Server Manager**, starter **Caballus + All-DLC Creatures & Custom Resources** templates, automated backups, Tailscale ping diagnostics, and a deployable **Vercel Player Companion Portal** (`vercel-portal/`).

---

## Features

- **One-Click Launcher (`ARK-Manager.bat`)**
  - The **only `.bat` file in the root folder** — double-click it to immediately launch the local Web Server Manager (`http://localhost:8787/`).
  - On a fresh clone (or whenever prerequisites are missing), a **3-Stage Onboarding Flow** guides you automatically:
    1. **Prerequisites Checklist** — live-watches Disk Space, SteamCMD, ARK Dedicated Server files (`376030`), and Windows Firewall rules (1-click install / UAC button + optional skip).
    2. **First Server Welcome Screen** — create from scratch, import from your Cloud Storage (auto-saves link into **Backups**), or import a local exported `.zip`.
    3. **Optional Guided Setup Tour** — non-blocking step-by-step bar walking through Server Settings, Mods, Network, Backups, and Dashboard.
  - Optional CLI shortcuts: `ARK-Manager.bat start` (boot server + open UI), `update` (update ARK), `backup` (create zip backup), `firewall` (add Windows Firewall rules).
- **Local Admin Server Manager (`http://localhost:8787/`) — 7 Focused Tabs:**
  - **Dashboard & Controls:** Start, stop, safe-save, restart, live resource usage, live chat, save history, and a dynamic **Player Connection** card driven by your active Network Mode.
  - **Players & Console (3 Sub-Tabs: Players | RCON | Live Logs):** Online player management + ban/whitelist/admin lists, live RCON command console, and auto-refreshing `ShooterGame.log` viewer in one place.
  - **Server Settings (5-Tab Hybrid + Per-Tab Presets + Visual ↔ Raw):** Five focused sub-tabs (`General & Profile`, `Launch Options`, `GameUserSettings.ini`, `Game.ini`, `Engine.ini`) with collapsible category sections inside each tab, dedicated **Quick Presets** per tab, search, and 2-way Visual ↔ Raw syncing.
  - **Mods Manager (with Quick Mod Presets):** Starts completely empty on fresh install; add/reorder any Steam Workshop Mod ID/URL with live-fetched titles, or apply 1-click presets (including the original Caballus + 8 QoL pack, QoL Only, QoL Lite, and Clear All).
  - **Backups (Local / Both / Cloud Radio Mode):** Choose **Local Only**, **Both (Local + Cloud)**, or **Cloud Only** (uploads `.zip` and deletes local copy only after verified upload) per profile, with plug-and-play BYO S3/WebDAV storage.
  - **Network & Connection (Mode-Adaptive + Live Port-Forward Check):** Default `Auto-Detect` (`Public IP` → `VPN` → `LAN`) or choose `Public IP (Port Forwarded)`, `VPN` (`Tailscale`, `ZeroTier`, `Radmin VPN`, `Hamachi`, `Custom`), or `LAN` — with per-mode auto-verification (including a **live Steam Master Server check** in Public IP mode to verify external port forwarding), router port-forwarding guide, ICMP ping, and Tailscale peers/ping shown only when Tailscale is active.
  - **Updates & Health:** Automated Steam/mod update checks, crash auto-restart watchdog, and **ArkManager UI GitHub Self-Update** (auto-checks `GuLp-St/ArkManager` hourly and lets you update & restart **only the Manager UI** in one click while running ARK servers stay online untouched).
- **Multi-Server / Multi-Profile Manager:**
  - Create or download multiple **self-contained Server Profiles** under `profiles/<id>/` — each profile owns its own world save, backups, `config.bat`, `launch-options.json`, all INIs, player lists, backup schedule, crash watchdog, Vercel Portal sync, and cloud auto-sync toggle.
  - Shares the single ~30 GB `server/` install across all profiles via lightweight **Windows NTFS Junctions & Hardlinks** (~200 MB per extra profile, 100% isolated INIs/saves/logs).
  - Sticky **Top Live Server Bar** + **Profile Switcher Dropdown** lets you run multiple servers simultaneously (auto-assigned non-overlapping ports + conflict checks) and switch between them instantly.
  - **1-Click Cross-ARK Cluster:** Enable in **Server Settings → Profile Identity & Cross-ARK Cluster** to share `<RootDir>\clusters\` between matching profiles.
- **Clean Vanilla Starter Templates (`templates/WindowsServer/`):**
  - Fresh installs start on `TheIsland` with **zero hardcoded mods** and clean vanilla `GameUserSettings.ini`, `Game.ini`, and `Engine.ini` templates.
  - Switch rates/tuning in one click using each **Server Settings** sub-tab's **Quick Presets** (and load optional mod packs from **Mods Manager → Quick Mod Presets**).
- *(Note: The **Interactive Heatmap**, **Dododex Calculator**, and **Resource Codex** remain exclusively in the player-facing `vercel-portal/` companion site.)*
- **Cloud Player Companion Portal (`vercel-portal/`)**
  - Multi-server, read-only public companion site powered by Vercel Serverless Functions + Private Vercel Blob.
  - Players pick any online synced server and unlock it using the **same in-game server password** (never exposes admin passwords or RCON).
  - Shows live server status, player list, map, mods/Workshop links, rates, interactive heatmap, linked Dododex calculator, and custom resource codex.

---

## Repository Structure

- **`ARK-Manager.bat`** — **Single main launcher** (fresh setup, server start, updates, backups, firewall, and Web UI).
- **`Uninstaller.bat`** — Full interactive uninstaller (stops processes, removes Scheduled Tasks, Firewall rules, shortcuts, and all manager/server/profile files after typing `UNINSTALL`).
- **`install.ps1`** — One-line PowerShell installer hosted on GitHub (with optional Desktop shortcut & auto-launch).
- `scripts/` — Internal helper scripts & config (`config.example.bat`, `config.bat` [gitignored], `install-or-update.bat`, `start-server.bat`, `backup-now.ps1`, `setup-firewall.ps1`).
- `templates/WindowsServer/` — Starter `GameUserSettings.ini`, `Game.ini`, and `Engine.ini` templates.
- `manager/` — Local web manager backend (`server.ps1`), UI (`index.html`), shared dataset (`ark-data.js`), multi-map assets (`maps/`), and app icon (`icon.png`, `favicon.ico`).
- `vercel-portal/` — Deployable Vercel Player Companion Portal (frontend in `public/`, serverless API in `api/`).

---

## 1. Fresh-Clone Quick Start

### One-Line PowerShell Install (Recommended)
Run this single command in PowerShell to download and install ARK Server Manager (prompts for install folder, defaults to `C:\ArkManager`, checks free disk space, creates an optional Desktop shortcut, and can launch immediately):

```powershell
irm https://raw.githubusercontent.com/GuLp-St/ArkManager/main/install.ps1 | iex
```

*(Short alias via the Vercel portal: `irm https://arkmanager-vercel-portal.vercel.app/install.ps1 | iex`)*

### Manual Git Clone
1. Clone this repository:
   ```bash
   git clone https://github.com/GuLp-St/ArkManager.git
   cd ArkManager
   ```
2. Double-click **`ARK-Manager.bat`**.
   - On a fresh clone, it automatically creates `scripts/config.bat` from `scripts/config.example.bat`, downloads SteamCMD, installs ARK Dedicated Server (`server/`), seeds starter `.ini` templates, and launches the Web Server Manager at `http://localhost:8787/`.
3. Open **Server Settings** and **change `ADMIN_PASSWORD`** from `ChangeMeAdmin123` (and optionally set a `SERVER_PASSWORD`).
4. Click **Start Server** on the Dashboard (first boot + mod downloads take a few minutes).
5. *(Optional)* Run `ARK-Manager.bat firewall` in an elevated PowerShell/CMD prompt to open the required Windows Firewall ports.

### Deleting a Profile or Uninstalling Everything
- **Delete a single profile (and all of its backups):** Open the **Dashboard** tab, scroll to **Danger Zone**, and click **Delete Profile & All Backups**. A warning modal shows what will be removed (including local backups, optional cloud backups, and the per-profile scheduled task) and asks you to type the profile ID to confirm.
- **Full uninstall:** Run **`Uninstaller.bat`** next to `ARK-Manager.bat` and type **`UNINSTALL`**. It elevates via UAC, stops running servers/manager processes for this install, removes all `ARK Server*` Scheduled Tasks and Windows Firewall rules, removes shortcuts, safely unlinks NTFS junctions, and deletes the entire manager folder (external cloud storage backups are not deleted).

### CLI Shortcuts
- `ARK-Manager.bat` — Fresh setup (if needed) + open Manager UI
- `ARK-Manager.bat start` — Launch ARK server (if not running) + open Manager UI
- `ARK-Manager.bat update` — Update SteamCMD & ARK server files (stop server first)
- `ARK-Manager.bat backup` — Create a timestamped `.zip` backup immediately
- `ARK-Manager.bat firewall` — Add inbound Windows Firewall rules

---

## 2. Deploying the Player Portal to Vercel (Same Repo, Zero Env Vars)

You **do not** need a separate repository for Vercel — deploy `vercel-portal/` directly from this monorepo:

1. In the **Vercel Dashboard**, click **Add New → Project** and import `GuLp-St/ArkManager`.
2. Configure the project settings:
   - **Root Directory:** `vercel-portal`
   - **Framework Preset:** `Other`
   - **Build Command:** *(leave empty)*
   - **Output Directory:** `public`
3. Attach a **Vercel Blob** store (**Storage → Create Database → Blob**), choose **Private** access (e.g. region `sin1` for Southeast Asia / Malaysia), and link it to the project. Vercel automatically injects `BLOB_READ_WRITE_TOKEN`.
4. Deploy! **No manual environment variables are required.**
5. The live portal URL (`https://arkmanager-vercel-portal.vercel.app`) is **baked in by default** — fresh cloners just open **Network & Tailscale → Cloud Player Portal (Vercel Sync)**, check **Enable Auto-Sync**, and click **Save & Sync** (or swap in their own Vercel URL).

Each local `ArkManager` auto-generates its own **Manager Owner Token** and claims its unique `serverId` on first sync — so anyone hosting `ArkManager` can opt in automatically without sharing a global secret, while nobody else can hijack another host's server entry. Players unlock any listed server using only its **in-game server password**.

> **Optional private portal mode:** Set `SYNC_SECRET` (and optionally `SESSION_SECRET`) in Vercel if you want to restrict your portal to invite-only managers.

> **Security Note:** Real passwords, `config.bat`, `manager/portal-sync.json`, `server/`, `steamcmd/`, and `backups/` are excluded by `.gitignore` and never pushed to Git. Only safe player-facing metadata and hashes are synced to the portal.

---

## 3. Steam Workshop Maps & Mods

To switch maps or mods, update `config.bat` (or use the Manager UI):

```bat
set "MAP_NAME=Caballus_P"
set "MAP_MOD_ID=1679826889"
set "MOD_IDS=731604991,1609138312,1404697612,1967741708,1428596566,2859999627,761535755"
```

- **Workshop Map ID:** The numeric ID after `?id=` in the Workshop URL.
- **Internal Map Name:** Case-sensitive name from the Workshop page description.
- `-automanagedmods` automatically downloads/updates configured mods on boot.

> **Tip:** Have players subscribe to the Workshop map and mods in Steam beforehand so they don't time out during in-game downloads.

---

## 4. Port Forwarding (Option 1 — Direct Public IP)

After running `setup-firewall.ps1`, forward these ports on your router:

- **Router admin page:** `http://<YOUR-ROUTER-IP>`
- **Host PC local IP:** `<YOUR-LOCAL-IP>`  
  *(Recommended: assign a **DHCP reservation / static lease** in your router so it never changes after reboot.)*

| External Port | Internal Port | Protocol | Purpose |
| :--- | :--- | :--- | :--- |
| `7777` | `7777` | **UDP** | Game traffic |
| `7778` | `7778` | **UDP** | Raw UDP / peer port (`GamePort + 1`) |
| `27015` | `27015` | **UDP** | Steam query / server browser |
| `27020` *(optional)* | `27020` | **TCP** | RCON remote admin console |

### Checking for CGNAT
In `http://<YOUR-ROUTER-IP>`, check your router's **WAN / Internet IP**:
- If it falls in `100.64.0.0` – `100.127.255.255`, `10.x.x.x`, or `192.168.x.x`, **or**
- If it does **not** match your public IP on `https://whatismyipaddress.com`,

your ISP uses **CGNAT** (or double-NAT). Use Option 2 below instead.

---

## 5. No-Port-Forwarding Fallbacks (Option 2)

- **Tailscale / ZeroTier / Radmin VPN (Recommended for UDP):**
  - Install on the host PC and each friend's PC, join the same network, and connect via `<HOST-TAILSCALE-IP>:27015`.
  - Check **Direct P2P vs Relayed** status inside the Manager UI's **Network & Tailscale** tab.
- **playit.gg (No app required for friends):**
  - Create UDP tunnels to local ports `7777`, `7778`, and `27015` and share the generated address/port.

---

## 6. How to Connect

- **On host PC:** Steam → **View → Game Servers → Favorites → Add** → `127.0.0.1:27015`
- **Same LAN:** Add `<YOUR-LOCAL-IP>:27015` (or use ARK's **LAN** filter)
- **Internet / Tailscale:** Add `<PUBLIC-OR-TAILSCALE-IP>:27015` in Steam **Favorites**

---

## 7. Safe Shutdown, Backups & Plug-and-Play Cloud Storage

- In-game (as admin): `enablecheats <ADMIN_PASSWORD>` then `cheat saveworld`.
- In the Manager UI: click **Save & Stop** (or press **`Ctrl+C`** in the server console).
- Save files live in `server\ShooterGame\Saved\SavedArks\`.
- Automatic `.zip` backups run every **2 hours** (keeping the latest **12**, only while running) via `backup-now.ps1` and Windows Task Scheduler (`ARK Server Auto-Backup`). Each zip includes `SavedArks/`, `WindowsServer/` INIs, `config.bat`, and `launch-options.json`.
- To update the server, stop it first and run `install-or-update.bat`.

### Supported BYO Cloud Storage Providers (`Backups & Cloud` tab)
Plug in your own storage with a 1-line **Connection Link + Secret** (credentials stay local in gitignored `manager/cloud-storage.json`):
- **S3-Compatible (AWS Signature V4):** **Cloudflare R2** *(Recommended — 10 GB free, \$0 egress)*, Backblaze B2 *(10 GB free)*, AWS S3, Wasabi, DigitalOcean Spaces, MinIO / self-hosted S3, or any custom S3 endpoint.
  - Format: `s3://<ACCESS_KEY>:<SECRET_KEY>@<ENDPOINT_HOST>/<BUCKET>?region=auto`
- **WebDAV (HTTP Basic Auth):** Nextcloud, ownCloud, Synology / QNAP NAS, Hetzner Storage Box, Koofr, pCloud, or any WebDAV URL.
  - Format: `webdavs://<USER>:<APP_PASSWORD>@<HOST>/<PATH>`

### What is inside each Profile? (and Auto-Sync)
- **Inside each Profile** (`profiles/<profileId>/` — synced to Cloud as `profile-bundle.zip` + `backups/*.zip`):
  - World save (`SavedArks/`) & full backup `.zip` files
  - `config.bat`, `launch-options.json`, mods, and all INIs (`GameUserSettings.ini`, `Game.ini`, `Engine.ini`)
  - Player lists (`BanList.txt`, `PlayersExclusiveJoinList.txt`, `AllowedCheaterAccountIDs.txt`)
  - Per-profile Manager settings (auto-backup schedule, crash watchdog, Vercel Player Portal sync, cloud auto-sync & retention, Cross-ARK Cluster toggle)
- **Global to this PC** (NOT inside profiles):
  - Shared `server/` & `steamcmd/` install, `manager/cloud-storage.json` connection link/secret, and `manager/manager-state.json` active profile selection.
- **Autosave vs. Full Backup:** ARK's 15-min autosave overwrites `<MapName>.ark` on disk; ArkManager's **Auto-Sync** uploads **full `.zip` backups** and **profile config bundles** — **excluding** ARK's 15-min autosaves.
- **Fresh PC Setup:** Connect your storage link in **Backups & Cloud**, pick any cloud profile from the dropdown or table, and click **Download to PC** — it downloads configs + backup, links the shared `server/`, auto-resolves port conflicts, and switches to it immediately.
