# Supabase

Projects: Live/Staging `aegis-ai-test` (ref `ekndgnhiivfoczewmgpz`, ap-northeast-1) and Dev `noventra-dev` (ref `voqqwowlkxpokbhjpfsv`, ap-southeast-1).

## migrations/
Ordered SQL files `001`–`048`. Dev (`noventra-dev`) and Live (`aegis-ai-test`) are both at 048 and identical (functions, columns, constraints, triggers, policies, indexes, views, permissions and grants compared, 23 Dec 2026). Live got 036–048 as one tested script in parts (`noventra_036_048_part1`–`part6b`); a copy of its data and functions from before is in the schema `backup_20261223`. 034–035 make function and table grants explicit so new projects match Live. Migration 019 renamed several original functions to `*_core_v1` (bodies unchanged, see 010–013/017) and placed permission-checking wrappers under the original names. Files 001–013 were written phase by phase; 014 reconciles two functions with the live database; 015–016 are the assurance security fixes of 30 Nov 2026.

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

## Automation A (036–037, 22 Dec 2026)

Reminder automation inside the database, built to replace the n8n Reminder workflow (DEC-038, DEC-034 step 1). **On `aegis-ai-test` n8n still does this work until the switch-over in `docs/AUTOMATION_CUTOVER.md`.**

- `036`: versioned settings (`automation_settings`; values cannot be edited or deleted, only their review status moves), proposer and approver must differ, daily pg_cron run (default 09:00 MYT), run log (`automation_job_runs`), failures into `workflow_error_events`.
- `037`: reliable reminder engine (catch-up after missed runs, restart after an extension, real recipients, one faulty action does not stop the rest), watchdog for runs that never happened, regulatory lock enforced, Head of Compliance approves but does not propose.
- Browser RPCs: `get_automation_settings_v1`, `propose_automation_setting_v1`, `review_automation_setting_v1`, `run_automation_job_now_v1`.
- Tests: `tests/ci/run_full_chain.sh` builds an empty database from every migration, runs `tests/automation_foundation.sql` and `tests/automation_reminder_engine.sql`, then rehearses the upgrade from 035, the rollback (`supabase/rollback/`) and going forward again. Runs in CI.

## Compliance workflow v8 (038–039, 22 Dec 2026)

- `038`: BU response with PDF, HOD check, Compliance review (reject, verified, verified with CET), three-step extension chain, append-only decision trail, reviewers can open evidence, submitted files cannot be deleted.
- `039`: CET cycle, Control Issues created by a failed CET, retest after closure, CET retirement approved by the Head of Compliance.
- Frontend calls: `docs/BACKEND_CONTRACT_V8.md`. Tests: `tests/compliance_workflow_v8.sql` (runs in CI).
- **Apply `038` and `039` to a live environment only together with the new Remediation and CET screens.** They close the older route on purpose: evidence through the n8n upload, one-step approval and one-step closure are refused, and an extension needs three approvals. Older evidence still waiting is rejected by Compliance and sent again by the BU.

## Document dates, CET and issue reminders, Dashboard overview (040–044, 23 Dec 2026)
- `040`: reads the effective date from the clauses (or text blocks) when they are saved; Compliance confirms or corrects. Existing documents are read when the migration runs. A failure is logged and never blocks an upload.
- `041`: CET tests and Control Issues use the same daily run as remediation: BU before due and on the day, HOD when overdue, Head of Compliance 14 days after the HOD alert. Only items waiting for the BU are chased. An issue the BU has not opened is chased after 7 days. All days are settings with maker-checker.
- `042`: `get_compliance_overview_v1` for the Dashboard charts.
- `043`: remediation reminders and escalation pause while a response is with the HOD or Compliance, and start again when it is returned. The due date does not move.
- `044`: fixes from the independent review: a returned item is chased again from the start (new round), more date wordings, unclear sentences go to Compliance, typed and confirmed dates are never replaced, cancelled assessments and test documents are left out of the Dashboard.
- Raising `open_within_days` moves the opening deadline of issues not yet opened, so they are chased again for the new date.
- They need `036`–`039` and go to a live environment with them. After running `037` again (for example after a rollback), run `041`, `043` and `044` again too.
- Tests: `tests/dates_reminders_overview.sql`.

## Client setup, reports, direct upload and manual assessment (045–046, 23 Dec 2026)
- One database per client. `client_profile` holds the client's name, regulators, committees and switched-off modules; `save_business_unit_v1` manages units; `invite-user` (Edge Function) creates a one-time link for a new user.
- `045` also adds the audit log, the report pack, reopening a confirmed gap decision, and Dashboard tiles that count confirmed results only.
- `046`: the browser reads the PDF and `import_regulatory_document_v1` stores its clauses through the same checks as the workflow upload. The person who added a document cannot confirm its clauses. `create_manual_gap_assessment_v1` and `record_gap_assessment_v1` let people fill in an assessment; another person must confirm it. No AI service is needed.
- Scanned PDFs are refused because they hold no text. Checked with `tests/client_setup.sql`, `tests/upload_and_assessment.sql` and `tests/clause-reader.test.mjs`.
- The new screens need `036`–`046`. Publish the screens and upgrade the database together.
- `047`: fixes from the independent review of 045–046: every Business Unit's assessment counts and a confirmed result stays until a newer one is confirmed; a reopened decision needs two people; new link for an unfinished invitation; renaming a unit keeps its history together. After running `044`, `045` or `046` again, run the later ones up to `048` again too.
- `048`: `current_gap_results()` is the one definition of a clause's current result for a Business Unit; the overview, reports and Dashboard tiles all use it.

## Issue structure (064, 31 Dec 2026)
- Anyone with the Issues page can open an issue. A self-identified one waits for the HOD of the unit; Risk is told after the approval and may challenge it. Loss event, incident, crisis, Compliance finding and audit finding go straight to the unit. A gap from a gap assessment stays in Remediation.
- One issue owner and one due date; several action plans (`issue_actions`), each with its own owner and an earlier date. After `register_issue_actions_v1` a trigger blocks any change or removal, whichever function or script tries it.
- More time (`issue_extensions`): the HOD, then Risk. The first date is kept. Without Operational Risk, Compliance takes the place of Risk.
- The unit has 5 days to open an issue (was 7). Action plans use the reminder days of `reminders.control_issue`.
- Older issues: their single plan became action plan 1, due one day before the issue. `open_control_issue_v1` and `submit_control_issue_fix_v1` only answer "refresh the page".
- Applied to Dev and Live in parts (`064_issue_structure_part1` onwards); parts 1 and 2 change nothing on screen. After running any of `039`–`063` again, run `064` again too.
- Tests: `tests/issue_structure_064.sql`.

## Shared base (065, 31 Dec 2026)

- Registers of systems, vendors and contracts, and links between BNM paragraphs and controls (DEC-068). On **Dev only** until the owner approves Live.
- The register tables hold approved records only. New records, changes and removals wait in `register_requests`.
- New roles: `procurement`, `tech_risk`. The part is off for every client; Noventra switches it on with `select public.set_client_registers_v1(true)`.
- Reminders: subjects `register_contract` and `register_vendor`, setting `reminders.registers`.
- AI task `link_suggest` in `functions/noventra-ai`. It writes suggestions only (`mapping_status='proposed'`); a person confirms.
- After running `060` again, run `065` again too (it adds a module that 060 does not know).
- Tests: `tests/shared_base_065.sql`.

## Continuity and technology risk (066, 1 Jan 2027)

- On **Dev only** (DEC-069). Needs 065 and the registers switched on. Off for every client until `select public.set_client_continuity_v1(true,true)` (continuity, technology risk).
- `continuity_services` and `continuity_plans` hold approved versions. Everything in progress is a row in `resilience_items`, moved by `act_resilience_v1`.
- `resilience_actions(item)` decides who may do what, for the page and for the server.
- The limits and dates are in the setting `reminders.continuity`. They can be stricter than BNM's, not looser.
- After running 060 or 065 again, run 066 again too.
- Tests: `tests/continuity_technology_066.sql`.
