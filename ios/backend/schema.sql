-- Ento inventory app: schema on the shared "fillsign" Supabase project.
-- Applied through the Supabase MCP as migration `ento_inventory_sync`; kept here for reference.
-- All access goes through the `ento-api` edge function with the service role; RLS is on with no client policies.

create table if not exists public.ento_teams (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.ento_members (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null references public.ento_teams(id) on delete cascade,
  device_id text not null,
  secret_hash text not null,
  name text not null,
  role text not null check (role in ('owner', 'admin', 'member', 'viewer')),
  removed boolean not null default false,
  joined_at timestamptz not null default now(),
  last_seen timestamptz,
  unique (team_id, device_id)
);

create sequence if not exists public.ento_record_seq;

create table if not exists public.ento_records (
  team_id uuid not null references public.ento_teams(id) on delete cascade,
  kind text not null,
  id text not null,
  payload text not null,
  updated_at bigint not null,
  deleted boolean not null default false,
  updated_by uuid,
  seq bigint not null default nextval('public.ento_record_seq'),
  primary key (team_id, kind, id)
);

create index if not exists ento_records_team_seq on public.ento_records (team_id, seq);

alter table public.ento_teams enable row level security;
alter table public.ento_members enable row level security;
alter table public.ento_records enable row level security;

comment on table public.ento_teams is 'ento: shared inventories in the Ento iOS/Mac app. code is the join code teammates type. Service role only, via the ento-api edge function; no client policies.';
comment on table public.ento_members is 'ento: who is in each inventory and their role. device_id is a random per-install id, not a person; secret_hash is SHA-256 of the device secret; name is the display name the user typed. Service role only.';
comment on table public.ento_records is 'ento: synced inventory records (items, folders, lists, stock transactions, ...). payload is the app''s JSON for the record; last writer wins per record, ordered by seq. Service role only.';

-- Last-writer-wins upsert of a batch of records. Returns how many rows were written.
create or replace function public.ento_push(p_team uuid, p_member uuid, p_records jsonb)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  written integer;
begin
  insert into public.ento_records as r (team_id, kind, id, payload, updated_at, deleted, updated_by, seq)
  select p_team, x.kind, x.id, x.payload, x."updatedAt", coalesce(x.deleted, false), p_member,
         nextval('public.ento_record_seq')
  from jsonb_to_recordset(p_records) as x(kind text, id text, payload text, "updatedAt" bigint, deleted boolean)
  on conflict (team_id, kind, id) do update
    set payload = excluded.payload,
        updated_at = excluded.updated_at,
        deleted = excluded.deleted,
        updated_by = excluded.updated_by,
        seq = excluded.seq
    where excluded.updated_at >= r.updated_at;
  get diagnostics written = row_count;
  return written;
end;
$$;

revoke all on function public.ento_push(uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.ento_push(uuid, uuid, jsonb) to service_role;

-- Private bucket for item photos; reached only with short-lived signed URLs issued by ento-api.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ento-photos', 'ento-photos', false, 6291456, array['image/jpeg'])
on conflict (id) do nothing;

revoke all on sequence public.ento_record_seq from anon, authenticated;

-- Migration `ento_device_linking`: extra devices of one person (linked by QR) and the short-lived pairing requests.
alter table public.ento_members
  add column if not exists linked_to uuid references public.ento_members(id) on delete cascade;

create table if not exists public.ento_pairings (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null,
  device_id text not null,
  secret_hash text not null,
  device_name text not null,
  team_id uuid references public.ento_teams(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
alter table public.ento_pairings enable row level security;
