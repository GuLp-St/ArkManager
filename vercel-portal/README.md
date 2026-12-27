# ARK Player Companion Portal (Vercel)

A public, multi-server, **in-game-password-gated** player companion portal designed to deploy straight to **Vercel** with a **Private Vercel Blob Store** (`sin1` / Singapore) and **zero manual environment variables**.

Players **never** get admin controls or RCON access. Each host's local **ARK Server Manager UI** automatically pushes safe live snapshots every 30 seconds (`status`, `online player names`, `rates`, `mods`, `custom spawns`, `custom resource drops`, `Tailscale join address`, and a **SHA-256 hash** of the in-game `SERVER_PASSWORD`).

Any host running `ArkManager` can join the portal automatically: on the first sync for a new `serverId`, the portal saves a hash of that manager's auto-generated owner token so nobody else can overwrite or hijack that server entry.

---

## 3-Step Zero-Config Deploy Guide

1. **Import to Vercel:**
   - Go to https://vercel.com/new and import `GuLp-St/ArkManager`.
   - **Root Directory:** `vercel-portal`
   - **Framework Preset:** `Other`
   - **Build Command:** *(leave empty)*
   - **Output Directory:** `public`
   - Click **Deploy**. *(No manual environment variables required!)*

2. **Attach a Private Vercel Blob Store:**
   - Open your project in Vercel → **Storage → Create Database → Blob**.
   - Access: **`Private`**
   - Region: **`sin1` (Singapore)** (lowest latency for Malaysia / SEA)
   - Connect it to this project (Vercel automatically injects `BLOB_READ_WRITE_TOKEN`, which is also used as the fallback key for signing player unlock cookies).

3. **Connect Any Local Manager UI:**
   - The default portal URL (`https://arkmanager-vercel-portal.vercel.app`) is **already baked in**!
   - Open `http://localhost:8787/` → **Network & Tailscale** → **Cloud Player Portal (Vercel Sync)** (or replace the URL if you deployed your own instance).
   - Check **Enable Auto-Sync (every 30s)** and click **Save & Sync**.

> **Optional private / invite-only mode:** If you ever want to restrict which managers are allowed to register on your portal, add a `SYNC_SECRET` environment variable in Vercel (and optionally `SESSION_SECRET` for cookie signing) and redeploy. When `SYNC_SECRET` is unset, any manager can auto-claim its own unique `serverId`!

> **Adding more servers:** Any friend hosting their own ARK Server Manager just pastes the same `portalUrl` into their Manager UI, picks a unique `serverId` (auto-generated on first run), and enables Auto-Sync — it appears automatically on the portal directory, gated only by each server's in-game password!
