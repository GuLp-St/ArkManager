-- ArkManager Cloud Player Portal schema for Supabase Postgres
-- Run once in Supabase Dashboard -> SQL Editor (or via supabase db push).
-- Access is server-side only (Vercel API routes using SUPABASE_SERVICE_ROLE_KEY / SUPABASE_SECRET_KEY).

create table if not exists public.portal_servers (
  server_id text primary key check (server_id ~ '^[a-z0-9-]{2,48}$'),
  owner_token_hash text not null,
  snapshot jsonb not null,
  pushed_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists portal_servers_pushed_at_idx
  on public.portal_servers (pushed_at desc);

-- Lock down Data API access: only server-side service role / secret key reads or writes this table.
alter table public.portal_servers enable row level security;

revoke all on table public.portal_servers from anon, authenticated;
