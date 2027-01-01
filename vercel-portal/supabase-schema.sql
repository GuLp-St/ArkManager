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

-- Remote Phone Web Manager relay tables (host beacon + adaptive command queue)
create table if not exists public.remote_hosts (
  key_hash text primary key check (key_hash ~ '^[a-f0-9]{64}$'),
  host_label text not null default '',
  snapshot jsonb not null default '{}'::jsonb,
  last_beacon_at timestamptz not null default now(),
  last_admin_seen_at timestamptz,
  updated_at timestamptz not null default now()
);

create table if not exists public.remote_commands (
  id uuid primary key default gen_random_uuid(),
  key_hash text not null references public.remote_hosts(key_hash) on delete cascade,
  profile_id text not null default '',
  action text not null,
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending' check (status in ('pending','running','done','error','expired')),
  result jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '2 minutes'),
  completed_at timestamptz
);

create index if not exists remote_commands_pending_idx
  on public.remote_commands (key_hash, status, created_at asc);

create index if not exists remote_commands_created_idx
  on public.remote_commands (created_at desc);

alter table public.remote_hosts enable row level security;
alter table public.remote_commands enable row level security;

revoke all on table public.remote_hosts from anon, authenticated;
revoke all on table public.remote_commands from anon, authenticated;

-- Persistent auth rate-limit buckets (with graceful in-memory fallback in _lib.js)
create table if not exists public.rate_limits (
  bucket_key text primary key,
  hits integer not null default 0,
  reset_at timestamptz not null,
  updated_at timestamptz not null default now()
);

create index if not exists rate_limits_reset_at_idx
  on public.rate_limits (reset_at asc);

alter table public.rate_limits enable row level security;
revoke all on table public.rate_limits from anon, authenticated;

-- Anonymous global boot-time benchmarks (hardware specs + mod IDs + map, zero PII)
create table if not exists public.boot_benchmarks (
  id bigint generated always as identity primary key,
  host_hash text not null check (host_hash ~ '^[a-f0-9]{64}$'),
  profile_hash text not null check (profile_hash ~ '^[a-f0-9]{64}$'),
  boot_sec integer not null check (boot_sec between 8 and 1800),
  boot_samples smallint not null default 1 check (boot_samples between 1 and 100),
  map_name text not null,
  map_mod_id text not null default '',
  mod_ids text[] not null default '{}',
  mod_count integer not null default 0 check (mod_count between 0 and 200),
  cpu_model text not null default '',
  cpu_cores smallint not null default 0 check (cpu_cores between 0 and 256),
  cpu_threads smallint not null default 0 check (cpu_threads between 0 and 512),
  cpu_ghz numeric(4,2) not null default 0,
  ram_gb smallint not null default 0 check (ram_gb between 0 and 4096),
  storage_type text not null default 'Unknown' check (storage_type in ('NVMe','SSD','HDD','Unknown')),
  use_cache boolean not null default false,
  use_all_cores boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint boot_benchmarks_host_profile_uniq unique (host_hash, profile_hash)
);

create index if not exists boot_benchmarks_created_at_idx
  on public.boot_benchmarks (created_at desc);

create index if not exists boot_benchmarks_updated_at_idx
  on public.boot_benchmarks (updated_at desc);

create index if not exists boot_benchmarks_map_boot_idx
  on public.boot_benchmarks (map_name, boot_sec asc);

alter table public.boot_benchmarks enable row level security;
revoke all on table public.boot_benchmarks from anon, authenticated;
