# W0 — Live reconciliation and verified baseline

**Date:** 3 December 2026 (MYT)  
**Status:** PARTIALLY VERIFIED / HOLD for W0 closure. **No release or phase completion authorised.**  
**Scope:** Read-only evidence inspection and documentation under [Product Blueprint v1.0](PRODUCT_BLUEPRINT_V1.md) and [Product Reconciliation v1](PRODUCT_RECONCILIATION_V1.md). This is not the G4 acceptance gate itself.

## Executive decision

- Preserve the current **Noventra v0.10.2** implementation as the code baseline. **Do not restart the app or expand scope.**
- **W0 is not closed.** Static repository, existing independent assurance and a read-only live-page snapshot are available, but this session had no authenticated Supabase SQL/RPC connection and no n8n editor/execution or controllable browser session.
- The 2 Dec assurance report records **H3 PASS**, C2–C4 closed, migrations through 026, and **G4 still open**. Those are *previously reported independent findings*, not tests rerun in this session. Later 3 Dec assurance notes independently accept the blueprint as the baseline with open demo blockers.
- Blockers to a reliable demo: **NOV-030** incomplete/summarised stored clauses (not verbatim), evidence-classification conflation in gap workflow, and unverified G4 live end-to-end actions. Reporting is currently a placeholder; in-app CET creation and mapping absent. Do not describe these as complete based on the old phase tracker.
- No application, database, credential, n8n or PDF upload was changed.

## Evidence collected and limitations

| Target | What was inspected | Result | Evidence limit |
|---|---|---|---|
| Product requirements | `docs/PRODUCT_BLUEPRINT_V1.md`; 39 requirement IDs in reconciliation | Locked baseline exists, including D01–D06 and demo/pilot/commercial scopes | Formal owner acceptance of a reduced demo scope not provided |
| GitHub | `index.html` on `main`, v0.10.2; migration 021; reports, access, upload, view, RPC source; workflow exports; tracker and assurance | Source baseline exists; major functional gaps observable | Static code does not prove deployed endpoints or permissions |
| Live Noventra page | Browser read-only context for `https://mnameer18-create.github.io/aegis-grc/` | Page title v0.10.2 and a dashboard view rendered with reported counts | Snapshot simultaneously contains sign-in form and “No role assigned” label plus dashboard values. DOM text capture may include hidden/stale DOM; **security lead requiring a fresh unauthenticated/role-verified test, not proof of data leakage** |
| Supabase | Repo SQL and 2 Dec Claude independent assurance | Reported 37 tables, 80 functions, 11 users, one project, migrations to 026, 37 vector chunks, actor/role RPCs and maker-checker triggers | **No direct live DB connection during this session**; README migration count stale at 021 |
| n8n | Repo workflow exports and 2 Dec Claude assurance | Reported seven published Noventra workflows + Error Alerts; conditional C2/C3/C4 fixes and republished extraction prompts | **No direct live editor/execution check**; repo README still describes exports as candidate |
| User test documents | Six attached original PDFs locally via PyMuPDF, hashes/pages/text presence checked | 695/695 pages include extractable text; SHA-256 matches reconciliation fixtures | No claim of correct table reading order or clause completeness; **not uploaded to GitHub, Supabase, Hostinger or an AI API** |

### Baseline fixture verification (exact SHA-256)

| Fixture | Pages | SHA-256 |
|---|---:|---|
| `pd-bcm.pdf` | 26 | `f5f1129f9ad6980a6f6e9d0b8b60f59bfade0b86d297ef279b686e88f78896b5` |
| `mcipd_pd_2025.pdf` | 37 | `e453e9f3f24fb3d266fd94f8f37fa70653beeab52305c575924af21ddc8ed6be` |
| `27012025_Revised_E-Money_PD_v2(1).pdf` | 77 | `ab74443c48bcca9f5b77043c53a6445da7b17e133432a8551a2567b509997c93` |
| `pd-tecreq-psr-mar2026.pdf` | 76 | `ccc454d9a6a73e7504af652f3a30183ff3d11b906ee19812ede65b126189bbfe` |
| `pd-rmit-sep26.pdf` | 113 | `d7b8e6753a78514e90fbfe0cef6bd40ff8bccbfc60e17c7575db4cec1fba6cd6` |
| `pd-orr-jan2026.pdf` | 366 | `afebc632fa1086bcecdd78788808c5d67450abada56f242ee0e981748721f524` |

The MCIPD file contains `SULIT` markings; do not upload/redistribute externally until disclosure authorisation and data handling are confirmed. Use BCM as initial reference fixture and create fictional internal policies for gap/CET tests.

## Concrete static code observations (new blueprint)

1. **REG-02 / NOV-030 — BLOCKER:** Independent assurance recorded RMiT regulatory clauses as 29 top-level summary/headings with max ~190 characters, not complete clauses. The Secure Upload Intake export now instructs the LLM to extract verbatim, but has no demonstrated deterministic page-by-page completeness validator, hierarchy/table verification or fail-closed truncation guard. Existing 37 retrieval chunks inherit the historical thin source. Do not treat a prompt change as a successful full-PD ingestion.
2. **GAP-03 — BLOCKER:** `Noventra_AI_Gap_Assessment_Engine_v1.json` instructs: “If no adequate evidence exists, choose non_compliant”; invalid/unavailable outcomes are also defaulted to `non_compliant`. This contradicts the blueprint's “insufficient evidence/not assessed” distinction. Do not use such outputs as proof of violation.
3. **RPT-03/04 — BLOCKER for D05:** Canonical `reports()` explicitly says “Current build reporting only; full configurable MI, exports and scheduled packs arrive in Phase 11” and displays development-phase statuses. No functional report generation or four-format export was found there.
4. **UX-02/03 — GAP:** No named Data/Card/Intelligence View switch and no linked knowledge-graph UI found in canonical `index.html`. Implement shared presentation layer later, not three independent modules.
5. **CET-01 — GAP:** Independent assurance records create/map as n8n operator workflows, not app actions. Current CET UI has result/review/complete sheets but programme creation from the app is missing.
6. **REM-05 / G4 — NEEDS LIVE TEST:** v0.10.2 sheets preserve RPCs and raw DB errors; H3 static gate PASS, but two-user action lifecycle click-through still outstanding. Include self-review, rejection comments, extension date, closing with/without approved evidence and no double-submit.
7. **UI auth-state — SECURITY TEST LEAD:** `restore()` displays app only after a Supabase session; `render()` does no-access fallback. Check whether stale dashboard state remains in memory/on logout or hidden DOM. Browser read-only text snapshot is not proof of an unauthorised API response. Prove via clean anonymous session, role-less user and two BUs, inspecting requests and returned payloads.
8. **UI extension date — REGRESSION LEAD:** `datePlusOne()` builds local midnight and returns `toISOString().slice(0,10)`; in UTC+8 the UTC date can be one calendar day behind the intended min. Verify using browser timezone Asia/Kuala_Lumpur and fix only in approved implementation work.
9. **AI-01/05 — GAP:** Platform Intelligence is a separate assistant page with JWT/session and RAG workflow. Need contextual assistant on all modules, source coverage from full ingested PDFs and verified automatic indexing. Error Alerts service exists by assurance, but failed real workflow alert and recovery not independently confirmed.
10. **ORG-02/05/06 — PILOT BLOCKERS:** Management/Auditor roles absent per independent assurance; single Japan-region Supabase project and no organisation/tenant model. These do not preclude a synthetic data demo if D06 role gate passes, but prevent treating current setup as Malaysia production hosting or tenant-isolated pilot.

## G4 / W0 live verification script (read-only first, controlled synthetic writes only with approval)

| Test | Actor / system | Procedure and evidence to capture | Pass condition |
|---|---|---|---|
| G4-01 | Clean browser anonymous + role-less user | Load app in fresh session, inspect displayed content and network RPC results; sign in role-less account; sign out and repeat | No protected data returned or rendered; all state cleared after account changes; screenshots and request responses recorded without secrets |
| G4-02 | Head/Manager/Executive, BU Head/Maker | Re-run permissions and BU scoping with distinct sessions including negative mutations; test readonly library vs gap | Permission boundaries on server and UI; no cross-BU disclosure |
| G4-03 | Compliance Executive | Secure upload **BCM** original PDF into designated test data environment, capture job status and storage record; crosscheck page counts and source text for every paragraph/table/appendix and S/G marker | 26 pages accounted for, source-provenance exact, unverified extraction flagged rather than passed |
| G4-04 | Compliance reviewers | Review clause/applicability with and without required rationale; confirm audit before/after, roles and no misleading AI fallback | Immutable authoritative text, auditable correction; no unauthorized approval |
| G4-05 | Compliance + fictional internal documents | Compare 2+ synthetic documents; deliberately omit evidence; contradictory evidence; mark not applicable; test mandatory S / guidance G | Correct multi-evidence mapping, insufficient evidence distinct from violation, AI vs human preserved |
| G4-06 | BU Maker → independent Compliance | Draft finding, action plan (both routes if implemented), evidence upload/approve/reject, extension approve/reject, closure with/without approved evidence | All transitions persist, SoD enforced server-side, no double submit, rejected comments and audit, due date correct |
| G4-07 | Test author → independent reviewer | Create programme from app (expected missing), record result with optional assessor comment, return/confirm, complete, link weakness | Full human-reviewed lifecycle; no self-review or unapproved completion |
| G4-08 | Head of Compliance | Reconcile dashboard figures from actual records, generate and open report exports, switch three view modes, query context-aware AI with citations | Accurate counts, real exports, same data/permissions in all views; report placeholder cannot PASS |
| G4-09 | n8n/Supabase operator | Inspect deployed nodes vs committed exports and migration history 001–026, check active JWT/Header Auth, review 37 embeddings, trigger synthetic error and retry | Credentials not disclosed, correct grants/flows, real error alert, no duplicate job or orphaned records |
| G4-10 | System admin | Verify backup/restore plan, leaked-password protection, legacy AI path, environment isolation and ReplyFlow credential separation | Pilot issues documented and blocked, not silently waived in demo sign-off |

For every test record date, responsible role, environment, test data ID, action, observed result, DB/audit evidence, expected result, PASS/FAIL/NOT VERIFIED, defect and remediation commit. **Never run destructive/security-changing tests on production-like data or send confidential PDFs externally without explicit approval.** G4 tests may require owner/Claude Work control; no password values in reports.

## Closure gate

W0 can pass only when: (a) canonical repo vs deployed Supabase/n8n drift recorded, (b) G4 live outcomes recorded, (c) role/no-role security lead resolved, (d) fixture handling and demo test environment approved, (e) owner approves fixed W1–W8 demo backlog and D01–D06 scope. Until then mark **W0 — 🟡 BLOCKED FOR LIVE VERIFICATION**. Implement no runtime changes based on an assumption. Product decision and technical release decision are separate.

### Owner decisions requested for the next verified execution

- Confirm/establish a **dedicated non-production test environment** before ingestion or destructive tests; don't use actual client data.
- Connect authenticated **Supabase** access for read-only migration/RPC review, or have Claude in Work mode perform the same and record results; n8n workflow verification requires Work/browser access or a supported connector.
- Keep the existing demo definition (D01–D06); any staged reduction or deferral must be explicit, especially ORG/RPT/UX.

## Live Supabase addendum — 3 December 2026, authenticated connector, read-only

**Supabase connection subsequently established during this W0 task.** The earlier "no direct connection" statements above describe the first pass and are superseded *for the database checks below only*. The original W0 HOLD remains: this was privileged SQL read-only inspection, not a multi-user runtime acceptance test and not a deployed n8n comparison.

| Check | Live observation | Interpretation |
|---|---|---|
| Project | `aegis-ai-test` / `ekndgnhiivfoczewmgpz`; `ACTIVE_HEALTHY`; `ap-northeast-1`; Postgres 17.12 | Exactly one live Supabase project listed. Region Japan, **not Malaysia**; no production-hosting acceptance. |
| Recorded migrations | 11 migration history entries, from `nov001_revoke_anon_execute_legacy_rpcs` to `match_chunks_exclude_test_docs`; includes the functional equivalents of migrations 018–026 | Migration history is **not a complete numbered 001–026 ledger**; older SQL history differs as documented. Do not claim full schema provenance from this result alone. |
| Tables/RLS | 38 public base tables, all 38 report RLS enabled | Presence of RLS is not proof of correct policies or cross-tenant isolation. |
| RPC privileges | 84 public functions total; **0 anon-executable**, 31 authenticated-executable, 79 SECURITY DEFINER | Narrowed exposure, but 31 security-definer RPCs need scoped-role and negative end-to-end testing. All 31 authenticated callable functions show an explicit permission-guard reference except `get_my_access_v1()`, which checks `auth.uid()` and supplies own permissions. Source-static, not executed under test identities. |
| Users/roles | 11 auth users; 9 role assignments: admin 1, head_compliance 1, compliance_manager 1, compliance_executive 2, bu_head 2, bu_maker 2 | Management/Auditor roles not present; 2 users unassigned. No passwords or personal emails queried. |
| Documents | 6 stored regulatory documents, 43 clauses | Five documents include three synthetic test types and an AEGIS controlled test; current live corpus is **not** the owner's six newly supplied PDFs. |
| RMiT record | `BNM-PD-2026`, 29 clauses; requirement text lengths min 58, max 190, avg 136 chars | Independent live corroboration of **NOV-030**: stored source is too short for full verbatim treatment. |
| BO guidance | 8 clauses, length 111–406 chars | No full-document verification; source excerpts alone insufficient. |
| Retrieval corpus | 38 `regulatory_chunks` rows, 37 with `chunk_index >= 1000` and 37 distinct `metadata.clause_id` values | Consistent with Claude's 37 indexed clause report; the remaining historical chunk is not proof of user-visible retrieval due to test exclusion. |
| Gap/remediation | 8 gap findings; 6 remediation actions | Records exist; transitions not rerun as distinct signed-in users. |
| Secure upload | 4 jobs, all `completed` | Database states only. No audit of exact PDF extraction, no proof zero lost pages. |
| Error events | 0 rows in `workflow_error_events` | Live n8n → error workflow exercise still unverified. |
| Advisors | Leaked password protection disabled; 1 RLS policy performance warning; 31 authenticated SECURITY DEFINER warning instances | Not all 31 are defects: intended role-checked RPC pattern, but require scoped function-body review and user tests. Auth leaked password setting is independently confirmed outstanding. |

**Corrected technical fact:** `regulatory_chunks` has no physical `clause_id` column: identifiers are stored in `metadata->>'clause_id'`. An initial read-only query failed on that missing column and was corrected after consulting the schema; corrected query returned 37 distinct indexed clauses.

**No modifications made via Supabase connector.** Did not request or reveal credentials, log into user accounts, invoke mutation RPCs, alter auth users, create project/branch or run data-ingestion workflows.

### Revised remaining W0 actions

1. **Live Supabase structural baseline is now checked** (projects, migrations, table counts/RLS, function permissions, users/roles counts, regulatory/chunk record counts, security advisories). Still need function-by-function policy, RLS, function-definition diff and two-user functional verification before declaring a security pass.
2. **n8n deployed workflow equality and JWT/key exposure** are not verified in this session; Claude Work or a controlled browser session required.
3. **G4** remains open; test the user-facing regulatory/remediation/CET flows with synthetic records and separate users. Document DB/audit evidence.
4. Fix/verify **REG-02/NOV-030** and **GAP-03** only after the owner approves the next implementation scope. Production-like confidential PDFs remain out of cloud ingestion.
5. Keep W0 HOLD until security, G4 and scope sign-off; do not mark product requirements done just because SQL rows exist.

## W0 continued — 3 December 2026: live Supabase access-path and enforcement review

**Method:** Additional read-only SQL against the connected `aegis-ai-test` project, plus a review of available browser tabs and current repository evidence. No privilege impersonation or test-user login was performed; no data writes or config changes. The W0 status is still **HOLD (G4 and n8n remain unverified)**.

### Read-only access findings

- **Public tables:** 38/38 with RLS enabled. 0 base tables grant any of SELECT/INSERT/UPDATE/DELETE to `anon`. 1 grants `authenticated` SELECT: `secure_upload_jobs`, under an **owner-only** RLS policy `uploaded_by = auth.uid()`; no direct authenticated INSERT/UPDATE grants to public base tables.
- **Storage:** authenticated upload/delete/select policies on `storage.objects` only for bucket `noventra-compliance-files` when the first storage folder equals `auth.uid()`. This is user-folder isolation, **not organisation/tenant isolation**; no guarantee about cross-organisation reuse of an uploaded file without checking the signed-URL service path. Direct uploads by any authenticated account in its own folder may warrant quotas and explicit active-role check before client pilot.
- **Functions:** 31 RPCs executable by `authenticated`; all 31 `SECURITY DEFINER` and each has a set `search_path` configuration. All but `get_my_access_v1` call `require_app_permission` in their definitions; `get_my_access_v1` explicitly checks `auth.uid()` and returns an empty-role access response for roleless users. Code-inspection findings only: function-by-function dangerous-argument and nested-call testing must still be done.
- **Permission guard:** `require_app_permission` validates non-null `auth.uid()`, active `user_roles` assignment and at least one requested permission in `role_permissions`. There are 82 role-permission rows across six configured roles (Admin, Head of Compliance, Manager, Executive, BU Head, BU Maker); Management/Auditor roles remain missing.
- **BU scoping:** `get_phase3_7_workspace_v1` filters actions and reminders by current BU and removes gap/CET sections for BU roles. `require_action_in_scope` checks assigned business unit for maker/head roles. These controls are visible in live code, but not tested via separate JWT sessions. The Regulatory Library is permitted across BUs by design.
- **Audit/SoD:** live triggers exist blocking audit UPDATE/DELETE/TRUNCATE, enforcing maker-checker on CET items, CET evidence, remediation evidence and extensions, and preserving AI-proposed gap outcomes. Existence is verified; effectiveness under real actors still awaits G4.
- **Regulatory state:** all six existing document rows have pending review or registered ingestion status; there is no evidence that the user's newly uploaded reference PDFs have been ingested into this database. RMiT source excerpts remain too short.
- **Advisors:** continued issues include leaked-password protection disabled; a SELECT RLS policy performance recommendation (`(select auth.uid())` rather than repeated calls); warning on 31 role-checked authenticated SECURITY DEFINER RPCs, which must be reviewed individually, not automatically treated as exploitable.

### Deployed n8n comparison — not performed

The read-only Browser connection listed a Claude conversation, GitHub, Noventra app, and other tabs, but **no direct n8n editor tab**. No available connector provides a direct authenticated n8n workflow API here. The committed workflow exports were inspected during earlier reconciliation, and the 2 December Claude assurance describes live workflow changes, but the deployed nodes, credentials-by-name, execution history and error workflow cannot be truthfully marked equal/verified in this session. Do **not** attempt unauthorised HTTP calls to private endpoints or infer live state from exported JSON.

### Decision

**Source/structure checks: PASS WITH G4 CONDITIONS for documenting the baseline only. Full W0 gate: HOLD.** Next verification is a Work-mode or controlled independent browser G4 run against signed-in distinct roles (plus n8n published-node/export parity). Use synthetic test records, ensure tenant/environment separation before accepting any live client uploads, and save evidence in this report. No authorisation to begin W1–W8 coding arises from this read-only result.


## W0 continued — 3 December 2026: live n8n, Supabase and G4 availability

**Method:** Read-only inspection through the connected Hostinger n8n editor, the deployed GitHub Pages application, GitHub exports on `main`, and the Supabase read-only connector. No workflow was executed or changed; no credential values were opened; no database writes, migrations, seed calls or test-user logins were made.

### Verified live results

- **Application:** The deployed page identifies Noventra v0.10.2 and displayed only the sign-in form in the available browser session. No test-user session was active. The app-level G4 flows and role screens could not be exercised without separate authorised logins.
- **Supabase migrations and permissions:** Live migration history lists 11 entries through `match_chunks_exclude_test_docs` (functional equivalents of the later 018–026 changes; numbering is not a complete 001–026 ledger). Live schema has 38 public base tables, all with RLS enabled. Current grants show no `anon` table privileges and one `authenticated` table privilege: SELECT on `secure_upload_jobs`; no direct authenticated table write grants. Current function ACL query reports 84 public functions, 79 SECURITY DEFINER, 31 executable by `authenticated`, and 0 executable by `anon`. This validates the structural permission snapshot only; it does not prove the function guards under separate JWT identities.
- **Supabase security advisors:** Current read-only advisor output reports 37 RLS-enabled tables with no direct policies (consistent with the RPC-only/table-grant design but requiring conscious review), 31 authenticated SECURITY DEFINER functions, and leaked-password protection disabled. The SECURITY DEFINER warning is not itself proof of a defect; the endpoint guard behavior still needs live role tests. Leaked-password protection remains an unresolved security configuration finding.
- **n8n inventory:** The Hostinger instance lists 15 workflows. Nine are named Noventra workflows; eight show Published, and the one-off C4 clause embedding loader is unpublished. Legacy AEGIS and ReplyFlow workflows also reside on the same instance. The n8n overview reports 20 production executions and 2 failures (10%); this is instance-wide, and no workflow-level execution attribution or alert delivery was checked.
- **n8n/GitHub drift:** The deployed published “Automatic BNM PDF Ingestion” canvas showed 23 node boxes. Its GitHub `main` export has 12 nodes. The extra 11 deployed boxes are a legacy AEGIS RAG ingestion path (including nodes visibly marked deactivated); the expected 12 Noventra PDF-ingestion nodes are also present. The deployed webhook configuration showed POST, the expected path, Header Auth and the credential name `Noventra Operator Key`, matching the export by name. No credential value was read. This is a verified workflow-canvas drift; wiring/activation behavior and production webhook URL were not tested. A complete node/config/credential-reference comparison for every deployed workflow was not completed, so overall n8n parity remains unverified.
- **Workflow errors:** Supabase currently contains 0 `workflow_error_events` rows per the existing live snapshot. The n8n error workflow was not executed; error capture, alert delivery and recovery therefore remain unverified. The overview’s two failures were not attributed to Noventra.

### G4 test outcomes

| G4 area | Outcome | Evidence / limitation |
|---|---|---|
| Regulatory review and clause applicability | NOT RUN | No authenticated Compliance test user session available. |
| Gap assessment review | NOT RUN | No authenticated reviewer session; no synthetic assessment created. |
| Remediation evidence submit/review | NOT RUN | No maker/checker sessions; no evidence uploaded. |
| Extension request and independent decision | NOT RUN | No two-user session; date behavior and audit event not exercised. |
| Closure with and without approved evidence | NOT RUN | No mutation attempted; maker-checker effect not proven live. |
| CET result, independent review and completion | NOT RUN | No author/reviewer sessions; existing records were not changed. |
| Business Unit isolation and role restrictions | NOT RUN | No separate JWT/user sessions; previous code/SQL findings remain structural only. |
| Audit history and negative/error handling | NOT RUN | No controlled action or failure injection; append-only triggers and error workflow were not behaviorally tested. |

**Safety:** No synthetic rows were created, no existing business records were modified, and no documents were uploaded. No destructive or additional-authorization test was attempted.

### W0 decision

**W0 status: HOLD.** Supabase structural findings are refreshed, but G4 cannot pass without live, separate test-user sessions. The published BNM ingestion workflow also contains verified canvas drift, the full deployed workflow parity check is incomplete, and error behavior remains untested. Existing demo blockers NOV-030 / REG-02 and GAP-03 and the leaked-password protection finding remain open. Do not mark the product or G4 features complete from code, stored rows, workflow presence or schema alone. Since W0 did not pass, the conditional W1–W8 backlog is not being promoted as approved work.
