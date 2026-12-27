# ARK Server Manager v2 + Cloud Player Portal

A complete, zero-dependency Windows toolkit for hosting an **ARK: Survival Evolved** dedicated server (Steam App ID `376030`) with a modern local **Web Server Manager**, starter **Caballus + All-DLC Creatures & Custom Resources** templates, automated backups, Tailscale ping diagnostics, and a deployable **Vercel Player Companion Portal** (`vercel-portal/`).

---

## Features

- **One-Click Launcher (`ARK-Manager.bat`)**
  - The **only `.bat` file in the root folder** — double-click it to auto-create `scripts/config.bat`, download SteamCMD + install ARK Dedicated Server (`376030`) on a fresh clone, seed starter INIs, and open the local Web Server Manager (`http://localhost:8787/`).
  - Optional shortcuts: `ARK-Manager.bat start` (boot server + open UI), `update` (update ARK), `backup` (create zip backup), `firewall` (add Windows Firewall rules).
- **Local Web Server Manager (`http://localhost:8787/`)**
  - **Dashboard & Controls:** Start, stop, safe-save, restart, live resource usage, RCON console & live server logs.
  - **Players Manager:** Online player tracking, kick/ban/whitelist helpers, and quick admin commands.
  - **Interactive Caballus Heatmap:** Browse creature and custom resource zones without dino-finder cheating.
  - **Built-in Dododex Calculator:** Instant KO, taming food, narcotics, ammo/weapon, and breeding calculations driven directly by your server rates.
  - **Giant Resource Codex:** Searchable lookup for where to acquire custom DLC resources and drops on Caballus.
  - **Updates & Health Watchdog:** Automated update checks and configurable health monitoring.
  - **Network & Tailscale Diagnostics:** Direct P2P vs DERP relay detection and one-click latency pings.
  - **Auto-Backups:** Scheduled `.zip` backups (default every 2 hours, keep latest 12, only while running) via `backup-now.ps1` and Windows Task Scheduler.
  - **Rates, Mods & Raw INI Editor:** Edit `GameUserSettings.ini`, `Game.ini`, and `Engine.ini` directly in the UI.
- **Starter Config Templates (`templates/WindowsServer/`)**
  - Balanced "Sweet Spot" rates (`2x` XP, `2.5x` Harvest, `4x` Taming, short ~2 min night via `NightTimeSpeedScale=9.5`, gamma enabled).
  - Caballus (`Caballus_P`, `1679826889`) + curated QoL mod list (`731604991, 1609138312, 1404697612, 1967741708, 1428596566, 2859999627, 761535755`).
  - Biome-accurate custom DLC creature spawns & creature-drop overrides (`bAppendItemSets=true`).
  - Low-ping `Engine.ini` network tuning (`MaxClientRate=100000`, `NetServerMaxTickRate=30`, `LanServerMaxTickRate=35`).
- **Cloud Player Companion Portal (`vercel-portal/`)**
  - Multi-server, read-only public companion site powered by Vercel Serverless Functions + Private Vercel Blob.
  - Players pick any online synced server and unlock it using the **same in-game server password** (never exposes admin passwords or RCON).
  - Shows live server status, player list, map, mods/Workshop links, rates, interactive heatmap, linked Dododex calculator, and custom resource codex.

---

## Repository Structure

- **`ARK-Manager.bat`** — **Single main launcher** (fresh setup, server start, updates, backups, firewall, and Web UI).
- `scripts/` — Internal helper scripts & config (`config.example.bat`, `config.bat` [gitignored], `install-or-update.bat`, `start-server.bat`, `backup-now.ps1`, `setup-firewall.ps1`).
- `templates/WindowsServer/` — Starter `GameUserSettings.ini`, `Game.ini`, and `Engine.ini` templates.
- `manager/` — Local web manager backend (`server.ps1`), UI (`index.html`), shared dataset (`ark-data.js`), multi-map assets (`maps/`), and app icon (`icon.png`, `favicon.ico`).
- `vercel-portal/` — Deployable Vercel Player Companion Portal (frontend in `public/`, serverless API in `api/`).

---

## 1. Fresh-Clone Quick Start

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

## 7. Safe Shutdown & Backups

- In-game (as admin): `enablecheats <ADMIN_PASSWORD>` then `cheat saveworld`.
- In the Manager UI: click **Save & Stop** (or press **`Ctrl+C`** in the server console).
- Save files live in `server\ShooterGame\Saved\SavedArks\`.
- Automatic `.zip` backups run every **2 hours** (keeping the latest **12**, only while running) via `backup-now.ps1` and Windows Task Scheduler (`ARK Server Auto-Backup`).
- To update the server, stop it first and run `install-or-update.bat`.
