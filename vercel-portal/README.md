# ARK Player Companion Portal (Vercel + Supabase)

A public, multi-server, **in-game-password-gated** player companion portal designed to deploy straight to **Vercel** backed by a **Supabase Postgres** database (no Vercel Blob op limits).

Players **never** get admin controls or RCON access. Each host's local **ARK Server Manager UI** automatically pushes safe live snapshots whenever server state changes (plus a lightweight **1-minute heartbeat**): `status`, `online player names`, `rates`, `mods`, `custom spawns`, `custom resource drops`, `Tailscale/join address`, and a **SHA-256 hash** of the in-game `SERVER_PASSWORD`.

Any host running `ArkManager` can join the portal automatically: on the first sync for a new `serverId`, the portal saves a hash of that manager's auto-generated owner token so nobody else can overwrite or hijack that server entry.

**Security note:** `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are **never** hardcoded in the repo or in `ArkManager`. They live only as private **Vercel Environment Variables** on the portal deployment and are accessed exclusively by server-side API routes (`api/*.js`). Row Level Security (RLS) is enabled on `public.portal_servers` with zero `anon`/`authenticated` grants.

---

## 3-Step Deploy Guide (Self-Hosting Your Own Portal)

1. **Create a free Supabase project & run the schema:**
   - Go to https://supabase.com/dashboard and create a free project (e.g. `ap-southeast-1` / Singapore for low SEA latency).
   - Open **SQL Editor** and run the contents of [`supabase-schema.sql`](./supabase-schema.sql).
   - Grab your **Project URL** (`SUPABASE_URL`) and **Service Role / Secret Key** (`SUPABASE_SERVICE_ROLE_KEY`) from **Project Settings → API Keys**.

2. **Import to Vercel & set environment variables:**
   - Go to https://vercel.com/new and import `GuLp-St/ArkManager`.
   - **Root Directory:** `vercel-portal`
   - **Framework Preset:** `Other`
   - **Build Command:** *(leave empty)*
   - **Output Directory:** `public`
   - Add these **Environment Variables** in Vercel (**Production**, and Preview if desired):
     - `SUPABASE_URL` — your Supabase Project URL
     - `SUPABASE_SERVICE_ROLE_KEY` — your Supabase `service_role` or `sb_secret_...` key
     - *(Optional)* `SESSION_SECRET` — random secret string for signing player unlock cookies (defaults to a hash derived from `SUPABASE_SERVICE_ROLE_KEY`)
     - *(Optional)* `SYNC_SECRET` — set only if you want invite-only mode restricting which managers can register
   - Click **Deploy**.

3. **Connect Any Local Manager UI:**
   - The default portal URL (`https://arkmanager-vercel-portal.vercel.app`) is **already baked in**!
   - Open `http://localhost:8787/` → **Network & Tailscale** → **Cloud Player Portal** (or replace the URL in `portal-sync.json` if you deployed your own instance).
   - Flip the **Enable** toggle — it pushes immediately on change and sends a lightweight 1-minute heartbeat.

> **Adding more servers:** Any friend hosting their own ARK Server Manager just uses the same `portalUrl` in their Manager UI, gets a unique `serverId` (auto-generated on first run), and enables Cloud Player Portal — it appears automatically on the portal directory, gated only by each server's in-game password!
