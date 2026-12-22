# Supabase

Project: `aegis-ai-test` (ref `ekndgnhiivfoczewmgpz`, region ap-northeast-1). This is currently the only environment.

## migrations/
Ordered SQL files `001`–`036`. Dev (`noventra-dev`) and Live (`aegis-ai-test`) both run 001–035 and are schema-identical (22 Dec 2026). 034–035 make function and table grants explicit so new projects match Live. Migration 019 renamed several original functions to `*_core_v1` (bodies unchanged, see 010–013/017) and placed permission-checking wrappers under the original names. Files 001–013 were written phase by phase; 014 reconciles two functions with the live database; 015–016 are the assurance security fixes of 30 Nov 2026.

Drift check (30 Nov 2026): all 41 public functions in the live database match these files exactly (whitespace-normalised).

Before 30 Nov 2026 the SQL was applied manually through the SQL editor, so the database's own migration history only starts at 015. **From now on every schema change is applied as a migration and committed here in the same change.**

## functions/
`aegis-ai` — legacy Phase 2 Edge Function (see header comment). Secrets are set in Supabase, never in this repository.

## Access model
- All business tables: RLS enabled, no policies (browser cannot read or write tables directly).
- Browser access is only through `SECURITY DEFINER` RPCs. Each checks the caller's role permission (`require_app_permission`, migration 019); Business Unit roles are limited to their own unit.
- Workflow RPCs (Phases 3–7) are server-only: callable with the service role key from n8n.
- `audit_events` is append-only (UPDATE/DELETE/TRUNCATE blocked by trigger).
- Maker-checker: triggers block a reviewer from approving their own CET test, CET evidence, remediation evidence or extension request (018).
- `gap_assessment_findings.ai_proposed_outcome` keeps the AI verdict permanently; `outcome` is the reviewer's decision (018).

## Migration 021 candidate
`021_reg_library_gap_cleanup.sql` adds the permission-gated document-first Regulatory Library, audited S/G correction, AI-versus-human gap review and confirmed-gap remediation assignment. It is committed to `main` but must be applied to the live Supabase project and independently verified before Phase 3/4 status can return to ✅.

## Migration history note (RA-08)

Migrations `001`–`014` and `017` were applied through the SQL editor, so they are not in Supabase's migration history table. The repository files match the live function bodies (checked by independent assurance). From `015` onwards, apply every change as a numbered migration from this folder, never by hand.

## Rebuild check (22 Dec 2026)

A fresh database was built from `001`–`033` on the Dev project. `006` needed a one-character quoting fix (NOV-040), now in the file. Any new environment should be built from this folder in order.

## Automation A (036, 22 Dec 2026)

`036_automation_foundation.sql` moves the reminder cycle out of n8n (DEC-038, DEC-034 step 1): versioned settings with maker-checker (`automation_settings`), a pg_cron daily run (`noventra_reminder_cycle`, default 09:00 MYT), a run log (`automation_job_runs`) and failures into `workflow_error_events`. Browser RPCs: `get_automation_settings_v1`, `propose_automation_setting_v1`, `review_automation_setting_v1`, `run_automation_job_now_v1`. Test: `tests/automation_foundation.sql` (needs pg_cron, so it runs on a Supabase project, not in CI). Applied to Dev only.
