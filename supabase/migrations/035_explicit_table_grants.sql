-- 035 — Explicit table grants (Dev/Live alignment, 22 Dec 2026).
-- Live (aegis-ai-test) was hardened outside migrations: browser roles have no direct table
-- privileges and the server role only has what n8n uses directly. A fresh project built from
-- the repo got Supabase's default grants instead (RLS still blocked every read). This migration
-- records Live's grants exactly so every environment is identical. No change on aegis-ai-test.
-- Follow-up (not changed here): leftover service_role TRUNCATE/TRIGGER/REFERENCES grants.
begin;
revoke all on table public.audit_events from anon, authenticated, service_role;
grant references, trigger on table public.audit_events to service_role;
revoke all on table public.cet_assessments from anon, authenticated, service_role;
grant references, trigger, truncate on table public.cet_assessments to service_role;
revoke all on table public.cet_dashboard_v1 from anon, authenticated, service_role;
grant references, select, trigger, truncate on table public.cet_dashboard_v1 to service_role;
revoke all on table public.cet_items from anon, authenticated, service_role;
grant references, trigger, truncate on table public.cet_items to service_role;
revoke all on table public.evidence_items from anon, authenticated, service_role;
grant references, trigger, truncate on table public.evidence_items to service_role;
revoke all on table public.gap_assessment_findings from anon, authenticated, service_role;
grant references, trigger, truncate on table public.gap_assessment_findings to service_role;
revoke all on table public.gap_assessment_sources from anon, authenticated, service_role;
grant references, trigger, truncate on table public.gap_assessment_sources to service_role;
revoke all on table public.gap_assessment_summary_v1 from anon, authenticated, service_role;
grant references, select, trigger, truncate on table public.gap_assessment_summary_v1 to service_role;
revoke all on table public.gap_assessments from anon, authenticated, service_role;
grant references, trigger, truncate on table public.gap_assessments to service_role;
revoke all on table public.internal_document_sections from anon, authenticated, service_role;
grant references, trigger, truncate on table public.internal_document_sections to service_role;
revoke all on table public.internal_documents from anon, authenticated, service_role;
grant references, trigger, truncate on table public.internal_documents to service_role;
revoke all on table public.noventra_tenant_memberships from anon, authenticated, service_role;
grant references, trigger, truncate on table public.noventra_tenant_memberships to service_role;
revoke all on table public.noventra_tenant_role_grants from anon, authenticated, service_role;
grant references, trigger, truncate on table public.noventra_tenant_role_grants to service_role;
revoke all on table public.noventra_tenant_settings from anon, authenticated, service_role;
grant references, trigger, truncate on table public.noventra_tenant_settings to service_role;
revoke all on table public.noventra_tenants from anon, authenticated, service_role;
grant references, trigger, truncate on table public.noventra_tenants to service_role;
revoke all on table public.regulatory_chunks from anon, authenticated, service_role;
grant delete, insert, references, select, trigger, truncate, update on table public.regulatory_chunks to service_role;
revoke all on table public.regulatory_clauses from anon, authenticated, service_role;
grant references, trigger, truncate on table public.regulatory_clauses to service_role;
revoke all on table public.regulatory_document_versions from anon, authenticated, service_role;
grant references, trigger, truncate on table public.regulatory_document_versions to service_role;
revoke all on table public.regulatory_documents from anon, authenticated, service_role;
grant delete, insert, references, select, trigger, truncate, update on table public.regulatory_documents to service_role;
revoke all on table public.regulatory_requirements_library from anon, authenticated, service_role;
grant references, select, trigger, truncate on table public.regulatory_requirements_library to service_role;
revoke all on table public.remediation_action_summary_v1 from anon, authenticated, service_role;
grant references, select, trigger, truncate on table public.remediation_action_summary_v1 to service_role;
revoke all on table public.remediation_actions from anon, authenticated, service_role;
grant references, trigger, truncate on table public.remediation_actions to service_role;
revoke all on table public.reminder_engine_dashboard_v1 from anon, authenticated, service_role;
grant references, select, trigger, truncate on table public.reminder_engine_dashboard_v1 to service_role;
revoke all on table public.reminders from anon, authenticated, service_role;
grant references, trigger, truncate on table public.reminders to service_role;
revoke all on table public.role_permissions from anon, authenticated, service_role;
grant references, trigger, truncate on table public.role_permissions to service_role;
revoke all on table public.user_roles from anon, authenticated, service_role;
grant references, trigger, truncate on table public.user_roles to service_role;
revoke all on table public.workflow_definitions from anon, authenticated, service_role;
grant references, trigger, truncate on table public.workflow_definitions to service_role;
revoke all on table public.workflow_error_events from anon, authenticated, service_role;
grant references, trigger, truncate on table public.workflow_error_events to service_role;
revoke all on table public.workflow_instances from anon, authenticated, service_role;
grant references, trigger, truncate on table public.workflow_instances to service_role;
commit;
