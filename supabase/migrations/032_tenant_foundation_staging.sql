-- Noventra Compliance v2.1: TENANT FOUNDATION (STAGING ONLY)
-- Depends on approved/reconciled migrations 027–031 and source-grounded ingestion PR #7.
-- DO NOT apply to aegis-ai-test until historical rows have an approved tenant ownership plan.
-- This only creates isolated NEW tenancy metadata. It does not expose or migrate legacy compliance rows.
begin;

create table if not exists public.noventra_tenants (
  tenant_id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
  display_name text not null check (length(trim(display_name)) > 0),
  status text not null default 'provisioning'
    check (status in ('provisioning','active','suspended','offboarding','closed')),
  region text not null default 'MY',
  timezone text not null default 'Asia/Kuala_Lumpur',
  retention_profile text not null default 'pending_contract',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.noventra_tenant_memberships (
  tenant_id uuid not null references public.noventra_tenants(tenant_id),
  user_id uuid not null references auth.users(id),
  status text not null default 'invited'
    check (status in ('invited','active','suspended','revoked')),
  access_version bigint not null default 1 check (access_version > 0),
  invited_at timestamptz not null default now(),
  joined_at timestamptz,
  revoked_at timestamptz,
  primary key (tenant_id, user_id)
);

create table if not exists public.noventra_tenant_role_grants (
  grant_id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  user_id uuid not null,
  role_key text not null check (role_key in
    ('tenant_admin','action_owner','hod','compliance_officer','head_of_compliance','auditor')),
  scope_key text not null default 'tenant',
  valid_from timestamptz not null default now(),
  valid_until timestamptz,
  granted_by uuid,
  grant_reason text not null check (length(trim(grant_reason)) > 0),
  created_at timestamptz not null default now(),
  foreign key (tenant_id, user_id)
    references public.noventra_tenant_memberships(tenant_id,user_id),
  check (valid_until is null or valid_until > valid_from),
  check (granted_by is null or granted_by <> user_id)
);
create index if not exists noventra_tenant_role_grants_lookup
  on public.noventra_tenant_role_grants(tenant_id,user_id,role_key,valid_until);

create table if not exists public.noventra_tenant_settings (
  tenant_id uuid not null references public.noventra_tenants(tenant_id),
  settings_key text not null check (length(trim(settings_key)) > 0),
  version integer not null check (version > 0),
  settings_value jsonb not null,
  effective_at timestamptz not null default now(),
  created_by uuid,
  created_at timestamptz not null default now(),
  primary key(tenant_id,settings_key,version),
  check (jsonb_typeof(settings_value) in ('object','array','string','number','boolean'))
);
-- Immutable configuration versions; create a NEW version instead of rewriting old ones.
create or replace function public.noventra_prevent_config_mutation()
returns trigger language plpgsql security invoker set search_path = public
as $$ begin raise exception 'Tenant setting versions are immutable'; end; $$;
drop trigger if exists noventra_tenant_settings_immutable on public.noventra_tenant_settings;
create trigger noventra_tenant_settings_immutable before update or delete
  on public.noventra_tenant_settings for each row
  execute function public.noventra_prevent_config_mutation();

-- Explicit RLS default-deny. Worker access is via later scoped routines,
-- never through exposing these tables to direct browser writes.
alter table public.noventra_tenants enable row level security;
alter table public.noventra_tenant_memberships enable row level security;
alter table public.noventra_tenant_role_grants enable row level security;
alter table public.noventra_tenant_settings enable row level security;

alter table public.noventra_tenants force row level security;
alter table public.noventra_tenant_memberships force row level security;
alter table public.noventra_tenant_role_grants force row level security;
alter table public.noventra_tenant_settings force row level security;

revoke all on public.noventra_tenants from public,anon,authenticated;
revoke all on public.noventra_tenant_memberships from public,anon,authenticated;
revoke all on public.noventra_tenant_role_grants from public,anon,authenticated;
revoke all on public.noventra_tenant_settings from public,anon,authenticated;
revoke execute on function public.noventra_prevent_config_mutation() from public,anon,authenticated;

comment on table public.noventra_tenants is 'v2.1 staging foundation: tenant identities; no legacy compliance row mapping yet.';
comment on table public.noventra_tenant_memberships is 'v2.1 tenant-scoped membership; no browser table grants.';
comment on table public.noventra_tenant_role_grants is 'v2.1 role grants separate from product compliance approval authority.';
comment on table public.noventra_tenant_settings is 'v2.1 immutable versioned settings. Mandatory product invariants cannot be overridden.';

commit;
