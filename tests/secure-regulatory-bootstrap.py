"""Print the repository DDL needed by the isolated PostgreSQL regression fixture."""
from pathlib import Path

migrations = Path(__file__).resolve().parents[1] / "supabase/migrations"


def excerpt(number, start, end):
    sql = next(migrations.glob(f"{number}_*.sql")).read_text()
    return sql[sql.index(start):sql.index(end, sql.index(start))]


print("""
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create table auth.users (id uuid primary key);
create table public.business_units (id uuid primary key);
create function auth.uid() returns uuid language sql as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
""")
print(excerpt("001", "create table if not exists public.regulatory_documents", "create table if not exists public.regulatory_chunks"))
print(excerpt("002", "alter table public.regulatory_documents", "create table if not exists public.internal_documents"))
print(excerpt("002", "create table if not exists public.audit_events", "create or replace view"))
print(excerpt("010", "create table if not exists public.secure_upload_jobs", "do $$"))
print(excerpt("010", "create or replace function public.complete_secure_upload_job", "revoke all on public.secure_upload_jobs"))
print(excerpt("019", "create table if not exists public.user_roles", "-- Raises when a Business Unit user"))
print(excerpt("021", "create or replace function public.review_regulatory_clause_v2", "create or replace function public.get_gap_assessment_workspace_v2"))
print(excerpt("022", "create or replace function public.get_regulatory_library_v2", "create or replace function public.create_remediation_from_gap_v1"))
