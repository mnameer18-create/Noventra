-- Run ONLY on a disposable Supabase staging database after the 033 migration.
-- No synthetic users/tenants created here; validates the safest default-deny posture.
do $$
declare
  tbl text;
  cnt integer;
begin
  foreach tbl in array array[
    'noventra_tenants','noventra_tenant_memberships',
    'noventra_tenant_role_grants','noventra_tenant_settings'
  ] loop
    select count(*) into cnt from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname=tbl and c.relkind='r'
      and c.relrowsecurity and c.relforcerowsecurity;
    if cnt <> 1 then raise exception 'Missing FORCE RLS on %',tbl; end if;
    if has_table_privilege('anon',format('public.%I',tbl),'SELECT')
       or has_table_privilege('authenticated',format('public.%I',tbl),'SELECT')
       or has_table_privilege('authenticated',format('public.%I',tbl),'INSERT')
       or has_table_privilege('authenticated',format('public.%I',tbl),'UPDATE')
       or has_table_privilege('authenticated',format('public.%I',tbl),'DELETE') then
      raise exception 'Unexpected direct browser grant on %',tbl;
    end if;
  end loop;
  if (select count(*) from pg_constraint
      where conrelid='public.noventra_tenant_role_grants'::regclass
        and contype='f') < 1 then
    raise exception 'Missing same-tenant membership FK for role grants';
  end if;
  if not exists (select 1 from pg_trigger
    where tgrelid='public.noventra_tenant_settings'::regclass
      and tgname='noventra_tenant_settings_immutable' and not tgisinternal) then
    raise exception 'Missing settings immutability trigger';
  end if;
  raise notice 'PASS: tenant foundation default-deny grants, FORCE RLS and immutability';
end $$;
