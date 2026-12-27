# ARK Player Companion Portal (Vercel)

A public, multi-server, **in-game-password-gated** player companion portal designed to deploy straight to **Vercel** with a **Private Vercel Blob Store** (`sin1` / Singapore).

Players **never** get admin controls or RCON access. Each host's local **ARK Server Manager UI** automatically pushes safe live snapshots every 30 seconds (`status`, `online player names`, `rates`, `mods`, `custom spawns`, `custom resource drops`, `Tailscale join address`, and a **SHA-256 hash** of the in-game `SERVER_PASSWORD`).

---

## 4-Step Deploy Guide

1. **Import to Vercel:**
   - Push this `vercel-portal/` folder to a GitHub repository (or run `npx vercel --prod` from a machine with Node.js).
   - Go to https://vercel.com/new and import the repo.
   - **Framework Preset:** `Other`
   - **Output Directory:** `public`
   - Click **Deploy**.

2. **Attach a Private Vercel Blob Store:**
   - Open your project in Vercel → **Storage → Create Database → Blob**.
   - Name: `ark-portal-store`
   - Access: **`Private`**
   - Region: **`sin1` (Singapore)** (lowest latency for Malaysia)
   - Connect it to this project (Vercel automatically adds `BLOB_READ_WRITE_TOKEN`).

3. **Set Environment Variables:**
   - Go to **Settings → Environment Variables** and add:
     - `SYNC_SECRET` — copy the exact secret from your local Manager UI (**Network & Ping → Cloud Player Portal** card, stored in `manager/portal-sync.json`).
     - `SESSION_SECRET` — any random 32+ character string (used to sign player unlock cookies).
   - Trigger a **Redeploy** so the new environment variables take effect.

4. **Connect Your Local Manager UI:**
   - Open `http://localhost:8787/` → **Network & Ping** → **Cloud Player Portal (Vercel Sync)**.
   - Paste your live URL (e.g. `https://ark-companion-portal.vercel.app`).
   - Check **Enable Auto-Sync (30s)** and click **Save & Sync**.

> **Adding more servers later:** Any friend hosting their own ARK Server Manager can point their `portal-sync.json` to the same `portalUrl` and `SYNC_SECRET` with a unique `serverId` (e.g. `friends-fjordur`) — it will appear automatically on the landing directory!

