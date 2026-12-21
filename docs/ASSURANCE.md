## React Dashboard release decision — 8 Dec 2026 — PASS WITH CONDITIONS (internal live test only)

**Owner-authorised scope:** Release the new React+TypeScript Dashboard on GitHub Pages `main` so existing **internal development test users** can sign in via the ordinary Noventra URL, while **all other modules retain the existing HTML/JS shell**. This is **not** approval for independent client access, production deployment, the BNM extraction quality gate or W0/G4 completion.

**Gate rationale:** The previous implementation repeatedly failed to mount and silently fell back to the legacy dashboard. Investigated and fixed the React 19 IIFE's stray `process.env.NODE_ENV` reference using Vite's compile-time `define`; final built `modules/react-dashboard.js` has **zero unguarded `process.env` references**. Kept the original Noventra blue/white palette, native top header and existing bottom navigation, rather than a duplicate emerald sidebar. Host passes `embedded:true` and only existing authorised Supabase RPC output. Failed dashboard RPCs show unavailable state, **not sample KPIs**. Ensured React unmounts and user-specific view/state is cleared on sign-out.

**Automated tests:** CI push run `48086324524` PASS — `tsc`, Vite bundle, Chromium synthetic 3-view UI smoke, and **mock-authenticated full `index.html` browser integration**: original header + dock visible, React mounted into home screen, Card and Intelligence switches, actual foreign-key link display, navigation React → existing Regulatory page → React, sign-out clearing React contents; no JS page errors. No new DB migration, new browser RPC or privileged key introduced. Versioned bundle, CSS and lockfile committed with host changes.

**Conditions to verify in deployed `main`:** (1) a real existing internal user signs in, sees React Dashboard with actual `get_phase9_dashboard_v1` metrics, switches three views; (2) saved dashboard layout RPC and filters work; (3) navigation to Regulatory Library, Gap, Remediation and CET, and back, works; (4) sign out and account switch do not show another user's data; (5) roleless/BU role access regression and mobile/keyboard browser checks. Owner must not issue client trial accounts until independent G4 and tenant isolation PASS. Roll back to pre-React `main` commit if a critical defect appears.

**Reviewer caveat:** Above is builder-generated CI and code inspection, **not an independent Claude security assessment**. Release gate is a narrow owner-authorised internal UX test with these conditions; platform-wide G4 remains HOLD.

## Emerald Executive React Dashboard acceptance — 8 December 2026

**Builder:** ChatGPT; **reviewer:** Pending independent assurance. **Gate: NOT VERIFIED / HOLD for `main`**.

- **Scope:** React + TypeScript dashboard only. Emerald sidebar and executive light workspace; other HTML/JS modules, Supabase schemas, role checks, n8n and Auth unchanged. Existing `index.html` mounts React only at the home route and provides the same server-authorised metrics, role-filtered document/action summaries, and controlled navigation callbacks.
- **Source truth:** The dashboard score is explicitly **CET/control effectiveness**, read from `get_phase9_dashboard_v1`. No overall compliance grade is manufactured. The trend is existing compliance activity (not inferred risk). "Milestones" reflect existing effective action due dates, **not** automatically detected BNM regulatory deadlines. Document review bars represent recorded clause review counts, not validated regulatory coverage.
- **CI test:** GitHub Actions `48080878649` completed **success**, including TypeScript, Vite bundle and an actual Chromium smoke run on a synthetic preview: 4 KPI cards, three perspectives, six module cards, 3 synthetic source-linked findings, widget customisation/save, responsive 390px width and no browser exceptions. This checks the self-contained UI only.
- **Integration:** React bundle, CSS and dependency lockfile are versioned on draft PR #5; the actual main GitHub Pages app remains unchanged. No secrets or service-role tokens were added to the browser.
- **Independent acceptance STILL REQUIRED:** authenticated live `get_phase9_dashboard_v1` and layout-save RPC paths; full role & BU-denial test; navigate React → legacy Regulatory/Gaps/Remediation/CET and back; sign out/sign in; responsive browsers; keyboard accessibility; data isolation from client-facing trial. Do not merge or distribute independent trial access before PASS/PASS WITH CONDITIONS.

# Noventra Development Assurance — Findings, Actions & Decisions

Independent technical assurance of Noventra (GitHub, Supabase, n8n, live app).
Last updated: 2 Dec 2026 MYT. Latest gate: **v0.10.2 (action sheets) — PASS** (H3 closed). C2, C3 and C4 closed. **3 Dec: Product Blueprint v1.0 locked; development frozen pending reconciliation.** Reconciliation v1 and W0 baseline independently checked: ACCURATE; W0 remains HOLD (G4, n8n parity, owner decisions).


## 4 Dec 2026 — Accelerated client demo sprint (dashboard + BNM archive) — HOLD FOR INDEPENDENT ASSURANCE

**Owner goal:** First client experience must centre on the agreed premium Compliance Dashboard and real BNM Policy Document data. Independent access targeted next week; existing development database must not be shared with the client. See [sprint status](CLIENT_DEMO_SPRINT_STATUS_2026-12-04.md), [draft PR #4](https://github.com/mnameer18-create/aegis-grc/pull/4) and [Blueprint v1](PRODUCT_BLUEPRINT_V1.md).

**Backend applied in DEV:** Supabase migrations 027–031 were applied and independently enumerated in migration history as `bnm_source_text_staging_027`, `bnm_source_archive_readonly_rpc_028`, `bnm_source_clause_candidate_index_029`, `bnm_source_clause_candidates_rpc_030`, `dashboard_verified_relationships_rpc_031`. SQL files are on PR #4 branch, not yet released to `main`; reconcile this temporary deployment/source drift at acceptance.

**Actual content:** Five BNM PDFs stored as private page-indexed source *text*: BCM 26, RMiT 113, E-Money 77, Tech Requirements 76, ORR 366 — **658/658 distinct consecutive pages, no sparse pages detected, zero pages human verified**. Staged S/G index: 652 distinct *unverified marker proposals*, not complete clauses. Existing 43 legacy incomplete clause rows remain unchanged; no original PDF binary placed into private Storage, no new live vector embedding, no automatic AI gap run. MCIPD (SULIT) excluded from cloud.

**Security checks:** Three new source tables have RLS on and no direct anon/authenticated SELECT grants. New authenticated SECURITY DEFINER RPCs use `require_app_permission`, deny anon EXECUTE, and configure empty `search_path`. SQL read-only test with a Compliance Executive UUID scoped as authenticated returned source page 9 of BCM, 5 documents, 75 BCM candidate markers, 8 data-linked findings. Read-only negative SQL tests returned expected access denied for roleless source explorer and BU Maker relationship graph. **These were SQL-simulated role checks, NOT independent real JWT/browser sessions.** No test user credentials were revealed.

**Front end:** Draft PR #4 implements dashboard Data/Card/Intelligence views, first source-backed clause → finding → remediation → CET layout, indexed BNM source text explorer, and prevention of fake fallback KPI. Login/logout session data clearing added. JavaScript syntax was evaluated on edited source and passed. No signed-in browser click-through or mobile layout tests; no live `main` deployment.

**Critical acceptance gaps:** Complete source text and visual PDF table QA, verified hierarchy/S/G and applicability (REG-02); original source binaries; user-by-user G4; deployed n8n workflow parity; GAP-03 insufficient-evidence outcome; final three-view requirements across all modules; isolated trial tenancy and credentials. Until these are resolved or explicitly restricted, client independent access is a **HOLD**. Do not treat 658 staged page rows or 652 candidate markers as 658 verified obligations or certified regulatory compliance.


## Environment
| Component | Identifier | Notes |
|---|---|---|
| GitHub | `mnameer18-create/aegis-grc` (public), `main` | GitHub Pages serves `main` |
| Supabase | `aegis-ai-test` (ref `ekndgnhiivfoczewmgpz`), ap-northeast-1, Postgres 17 | Only environment. 37 tables, 80 functions, 1 Edge Function, 1 private bucket, 11 users (9 role-assigned test users). Migrations up to 026 |
| n8n | `woolly-mediumblue-frog-03.hostingersite.com` | 7 Noventra + Error Alerts (published) + C4 loader (one-off, unpublished), 3 AEGIS (legacy), 3 ReplyFlow (unrelated project) workflows |

## Actions

| # | Action | Finding | Timing | Status |
|---|---|---|---|---|
| A1 | Revoke anon/public EXECUTE on 17 legacy RPCs | NOV-001 | Now | ✅ Done 30 Nov (migration 015) |
| A2/A3 | Make the 17 workflow RPCs server-only (service_role) | NOV-001, NOV-003 | Now | ✅ Done 30 Nov (migration 016). Verified: anon 0/17, authenticated 0/17, service_role 17/17 |
| A4 | Enforce append-only `audit_events` | NOV-002 | Before pilot | ✅ Done 30 Nov (migration 016). Verified: UPDATE rejected; 78 rows intact |
| A6 | All schema changes as numbered migrations in the repo | NOV-004 | Now | ✅ In place. Repo represents all 53 live functions (018 added 2 trigger functions); rule in `DEVELOPMENT_RULES.md` |
| A13 | Serve the real app from GitHub Pages | NOV-013 | Now | ✅ `main` now holds v0.9 |
| A15 | Single source of truth on `main`; backup branches replaced by `docs/ROLLBACK_POINTS.md` | NOV-014 | Now | ✅ Done 1 Dec |
| A16 | Correct phase statuses | NOV-015 | Now | ✅ Tracker corrected (Phases 3–7 → 🟡) |
| C1 | Connect Phase 3–7 workspaces to live data and actions using JWT-verified flows | NOV-015, NOV-009 | Before pilot | ✅ Done 1 Dec (migration 017 + canonical v0.9.1). Authenticated read/action RPCs derive identity from `auth.uid()` |
| C2 | Per-workflow webhook keys; move user-triggered actions to JWT-verified webhooks | NOV-009 | Before pilot | ✅ Done 2 Dec: 10 unused shared-key webhooks deactivated; the 7 active header-auth webhooks moved to two new owner-created keys — `Noventra Internal Call Key` (Gap Assessment, Submit Evidence, and the two Secure Upload nodes that call them) and `Noventra Operator Key` (CET Map Control, CET Create Assessment, Reminder cycle, BNM PDF ingest, regulatory ingest). Shared key now used only by deactivated nodes and legacy AEGIS workflows |
| C3 | n8n error workflow with alerting on all Noventra workflows | NOV-010 | Before pilot | ✅ Done 2 Dec: migration 023 (`workflow_error_events` + log/list/acknowledge RPCs); "Noventra \| Error Alerts v1" published and set as Error Workflow on all 7 Noventra workflows. In-app error panel not built yet (RPCs ready) |
| C4 | Load the regulatory corpus (BNM documents → chunks) and re-test Phase 10 retrieval | NOV-018 | Before pilot | ✅ Done 2 Dec: migration 024 (question-ranked clause context); 37 verified BNM clauses embedded into `regulatory_chunks` (025 + one-off loader); 026 keeps test documents out of vector retrieval. More documents: owner uploads via Reg Library |
| A5 | Remove test/seed functions from the live database, or create a separate dev project | NOV-003, NOV-005 | Before pilot | Open — owner decision |
| A7 | Enable leaked-password protection (Supabase Auth) | NOV-007 | Before pilot | Open — owner (dashboard setting) |
| A8 | Retire the Phase 2 AI path (Edge Function `aegis-ai` + n8n "Compliance AI Assistant v0.1") | NOV-008, NOV-016 | Before pilot | Open — owner decision |
| A11 | Confirm ReplyFlow does not share credentials with Noventra | NOV-011 | Before pilot | Open |
| A12 | Delete leftover "Temporary protected webhook probe" workflow | NOV-012 | Later | Open |
| A14 | Decide the tenancy model | NOV-006 | Before production | Open — owner decision |
| A17 | Pin supabase-js to an exact version with an SRI hash | NOV-017 | Before pilot | Open |
| A18 | Export the two unexported n8n workflows, or delete them (A8/A12) | NOV-019 | Later | Open |

## Gate log

### 3 Dec 2026 — Reconciliation v1 and W0 baseline (ChatGPT commits b8c4ab5…1ff5457, docs only) — independent check: ACCURATE, W0 HOLD confirmed

**Re-checked by Claude:**
- Classification counts match the table (Enhance 23, Build 12, Correct 3, Reuse 1 = 39). Live facts in the W0 addendum (project, region, 38 tables with RLS, 0 anon-executable functions, 31 authenticated SECURITY DEFINER RPCs, roles, 37 indexed clause chunks, 0 error events) agree with Claude's own checks.
- Static claims confirmed in code: gap workflow prompt says "If no adequate evidence exists, choose non_compliant" and invalid outcomes default to `non_compliant` (NOV-032); `reports()` is a placeholder listing build phases as "Complete" (NOV-033); `datePlusOne()` uses `toISOString()` after a local-midnight date, so in UTC+8 the minimum extension date equals the current due date instead of the next day (NOV-035).
- **Role-less security lead resolved at the server.** Rolled-back test as an account with no role: `get_my_access_v1` returns an empty role; all 8 other read RPCs (workspace, dashboard, library, builder, upload context, intelligence history, workflow errors, admin user list) refuse with "no Noventra role is assigned". The dashboard figures in ChatGPT's snapshot come from the app's hard-coded `FALLBACK_DASH` sample metrics (regulatory 8, gaps 8, CET 4 …), not from a data leak (NOV-033). Sign-out hides the app but does not clear the rendered view or loaded dashboard state, so the previous user's screen stays in the hidden page until reload (NOV-034).
- ORG-05 fact: Supabase's offered regions do not include Malaysia; the nearest is Singapore (`ap-southeast-1`). Malaysian hosting therefore means a different database host or a self-hosted stack — an owner decision before pilot.

**Agree with the reconciliation's decision:** W0 stays HOLD until G4 (distinct users), n8n deployed-vs-export parity, the test-environment decision and owner approval of the W1–W8 backlog. Claude can do the n8n parity check and run G4 through the browser (owner types each test password in the secure form).

### 3 Dec 2026 — Product Blueprint v1.0 (commits 526189d, 67272c9, docs only) — independent review: ACCEPTED AS BASELINE, with observations

**Verified:** documentation only; no code, migration or workflow change. 39 requirement IDs present (UX 4, REG 6, GAP 5, REM 5, CET 4, RPT 4, AI 5, ORG 6). Roles, freeze and release boundaries are consistent with the assurance process.

**Early evidence against the blueprint (live database, 3 Dec):**
- **REG-02 not met by existing data (NOV-030).** RMiT (BNM-PD-2026) holds 29 rows numbered at top level only (1–34, with 6, 7, 11, 12, 13 missing), average 136 / max 190 characters per row, pages 4–64. BO guidance holds 8 section-level rows (1.0–8.0), average 181 characters. These are summaries or headings, not verbatim clause/subclause text. The C4 embeddings (37 chunks) were built from these rows and must be regenerated after re-extraction; the loader is idempotent per chunk index, so old chunks must be deleted first.
- **ORG-02 roles (NOV-031).** Live roles: admin, head_compliance, compliance_manager, compliance_executive, bu_head, bu_maker. Management and Auditor roles are not implemented.
- **ORG-05 hosting.** Supabase is in ap-northeast-1 (Tokyo); n8n hosting region and OpenAI processing location are not Malaysian. Acceptable for a synthetic-data demo; a pilot/commercial blocker until decided.
- **Release 01 "no hidden prepared outcomes".** Synthetic test records are still in the live database (NOV-024, A5); they must be removed or isolated before D01–D06.
- A14 (tenancy) is now partly decided by ORG-05 (isolated single-organisation pilot, later shared/dedicated); there is still no tenant model (NOV-006).

**Observations on the document:** REG-02 needs a measurable completeness method (e.g. page coverage and source clause count reconciliation); RPT-04 (four export formats) and UX-02/03 (three views across six modules) are the largest demo scope items and the most likely deferral candidates, which need explicit owner approval; data-protection obligations (PDPA 2010, client outsourcing/cloud requirements) are not named and belong in ORG-06 before pilot.

### 2 Dec 2026 — v0.10.2 "Action sheets" (ChatGPT commits 773ecdd…c3ba029, app only) — PASS

**Verified:**
- Only `index.html`, `BUILD_TRACKER.md` and `ROLLBACK_POINTS.md` changed; no database or n8n change.
- 0 `prompt()` / `confirm()` calls remain; the 9 Remediation/CET dialogs are now in-app sheets that keep the database error message when an action is refused (279ebac).
- JavaScript syntax checked. Click-through of every sheet by role is part of G4.

### 2 Dec 2026 — C2 / C3 / C4 (Claude, owner "Approve all") — C2, C3 and C4 closed

**C3 — failure alerting:**
- Migration 023 applied. `log_workflow_error_v1` is service-role only; `get_workflow_errors_v1` and `acknowledge_workflow_error_v1` need the new `system_alerts` permission (Admin, Head of Compliance); acknowledging needs a comment and writes an audit row.
- "Noventra | Error Alerts v1" imported from the repo, credential corrected to the Supabase server credential, published, and set as Error Workflow on Remediation, CET, AI Gap Assessment, Secure Upload Intake, Reminder Engine, Platform Intelligence (Phase 10) and Automatic BNM PDF Ingestion.
- Test: a rolled-back service-role call logged a synthetic failure (workflow, node, message and mode all captured). A manual run from the n8n editor could not be started from the cloud browser ("Lost connection to the server"), so the n8n → Supabase leg will be confirmed by the first real failure; check `workflow_error_events` during G4.

**C4 — regulatory retrieval:**
- Migration 024: Phase 10 context ranks clauses by relevance to the question (full-text) instead of newest first, and excludes test documents. Test: "cloud services and outsourcing" puts RMiT clause 18 first.
- Migration 025: `get_clause_embedding_source_v1()` (service-role only) returns the 37 eligible clauses (RMiT 29, BO 8). Needed because `regulatory_clauses` has no table grant to service_role (the first loader run got 403).
- One-off workflow "Noventra | C4 Clause Embedding Loader v1" (repo export) embedded each clause with `text-embedding-3-small` (the model Phase 10 uses for questions) into `regulatory_chunks` (chunk_index 1000+; metadata links each chunk to its clause_id). Result: 37 inserted; a second run inserted 0 (idempotent). Loader then unpublished.
- Check: 37 chunks, 1536 dimensions, 37 distinct clauses. Nearest-neighbour test returns the right document's clauses (similarity 0.82–1.00).
- Migration 026: `match_regulatory_chunks` now excludes test documents (the old AEGIS test chunk was still retrievable). Verified: 0 test hits; anon cannot execute.

**C2 — webhook keys:** 10 unused shared-key webhooks deactivated. Owner created two Header Auth credentials (values never shared). Claude switched 7 active webhooks plus the 2 Secure Upload caller nodes and republished 6 workflows (version "C2 internal call key" / "C2 operator key"). n8n credential list confirms each new key is used by 3 workflows. A wrong-key call could not be made from Claude's sandbox (Hostinger host not on its network allowlist); the internal pair is exercised end-to-end by the real upload in G4. Operators calling these webhooks by hand must now use the Operator Key.

### 1 Dec 2026 — v0.10.1 "Reg Library & Gap Assessment cleanup" (ChatGPT commits fcb118a…9505c20, migration 021) — PASS WITH CONDITIONS

**Verified:**
- Migration 021 reviewed and applied by Claude as a Supabase migration ("reg_library_gap_cleanup"). All 5 new functions match the repository; 0 functions are anonymously executable.
- Rolled-back role test: Operations Maker sees the library (read-only) but is denied gap and clause review; Admin is denied the library; Executive sees test documents only when asked and they are flagged; changing Shariah/General classification or marking not-applicable without a rationale is blocked, with a rationale it succeeds and writes 1 audit row; overriding the AI outcome without a rationale is blocked; remediation from a gap is created for the chosen Business Unit.
- App v0.10.1: new review/finding/upload sheets are hidden by role (CSS gating); JavaScript syntax checked.
- n8n exports: prompt-only changes (regulatory clause text kept verbatim and authoritative). Improvement.

**Conditions:**
- H1 (NOV-028, NOV-029): ✅ Migration 022 applied by Claude (owner approved, "checker_fixes_021"). Rolled-back test as Head of Compliance: Reg Library opens on RMiT (BNM-PD-2026), test documents hidden; remediation created with priority "critical" is stored with severity "critical".
- H2: ✅ Live n8n updated by Claude (owner approved), editing only the changed nodes in the existing workflows so credentials and webhook URLs are unchanged. Each live node was confirmed identical to the old export before the change and to the repo export after it. Published versions: AI Gap Assessment Engine "v0.10.1 verbatim-clause prompt" (1 node, repo 7972995); Secure Upload Intake "v0.10.1 verbatim BNM clause extraction" (3 nodes, repo 3ee984c). Rollback: the previous published version in each workflow's history. Not yet exercised end-to-end (needs a real upload; include in G4).
- H3: ✅ Closed in v0.10.2 (see the 2 Dec gate).
- Note: Prepare Internal Gap Request no longer defaults to the BO guidance; a request without a selected regulatory document is now rejected by the gap engine (400) instead of being assessed against the wrong document. The app always sends the selected document.

### 1 Dec 2026 — v0.10.0 "Role-based access" (commit 6ba6c4a, migrations 019–020) — PASS WITH CONDITIONS

**Verified:**
- Migration 019 applied as a Supabase migration; all 31 new or replaced functions match the repository.
- A rolled-back test impersonated all 11 accounts. Each role received exactly its screens; Business Unit users saw only their own unit's action (1 each) and no gap or CET data; BU Heads could not act; makers could request extensions only for their own unit; only Manager and Head of Compliance could verify closure; only the Admin could list users; accounts without a role were denied everywhere.
- Hardening: the 12 new permission wrappers had inherited anonymous EXECUTE from Supabase default privileges. They already rejected unauthenticated callers, but migration 020 removed the grant; 0 functions are now anonymously executable.
- The live app (v0.10.0) is deployed; JavaScript syntax checked.

**Live check (Operations Maker, 1 Dec 21:50):** signed in through the secure form. The dock showed only Reg Library, Remediation and Reminders; header showed "Operations Maker"; banner "Showing Operations only"; 1 Operations action; evidence upload offered only that action; "Request extension" visible, "Verify closure" hidden; Reg Library read-only (no upload, no review buttons). Other roles verified in the database test only.

**Security note:** test accounts must use strong passwords, and leaked-password protection (A7) should be enabled before pilot.

**Conditions:** G4 (two-user acceptance run, now using the role logins in `docs/TEST_USERS.md`) remains open.


### 1 Dec 2026 — v0.9.1 "Release live Phase 3–7 workspaces" (commits a9e182c, 95a62fc, 8314067) — PASS WITH CONDITIONS

**Verified:**
- Migration 017 matches the live database exactly (all 10 new functions). Browser-callable wrappers take the actor from `auth.uid()`; no anon access; workflow RPCs remain service-role only. The security advisor shows no new issues.
- The live app (GitHub Pages, v0.9.1) loads real data for Phases 3–7: 43 clauses from 6 documents, 6 remediation actions, and a CET assessment with 4 reviewed tests. Closure is correctly disabled when no approved evidence exists.
- Exercised live today: a secure document upload (BNM Beneficial Ownership guidance ingested, 8 clauses), 2 gap-finding confirmations and dashboard saves.

**Not yet exercised live:** clause applicability review, evidence review, extension request and approval, verified closure, CET result, CET review and CET completion. These are implemented but not tested.

**Conditions (before Phase 11 starts):**

| # | Condition | Finding | Status |
|---|---|---|---|
| G1 | Enforce maker-checker in the database: CET reviewer ≠ tester; extension approver ≠ requester; evidence reviewer ≠ submitter | NOV-020 | ✅ Migration 018 |
| G2 | Record `actor_user_id` (and the prior outcome as `before_state`) in the gap-finding review audit event | NOV-021 | ✅ Migration 018 |
| G3 | Preserve the AI-proposed gap outcome separately from the reviewer's final outcome | NOV-022 | ✅ Migration 018 |
| G4 | Run a two-user acceptance test of every Phase 3–7 action listed above, and record the evidence in the tracker | NOV-023 | Open |

**G1–G3 verification (migration 018, 1 Dec 2026):** a two-user test ran inside a rolled-back transaction. Self-approval was blocked for extensions, remediation evidence and CET items, and a missing reviewer was blocked; approval by a second user was allowed. A direct attempt to change `ai_proposed_outcome` was ignored. A gap review through the app wrapper recorded the reviewer, before/after outcome, the AI outcome and `ai_outcome_overridden=true`. No test data remained (audit rows unchanged at 85). Repo file matches the live function bodies.

**UI follow-ups for the developer:** show `ai_proposed_outcome` next to the reviewer's decision in the Gap workspace; show a clear message when the database blocks a self-review.

**Process notes:** migration 017 was applied outside Supabase's migration history (SQL editor), contrary to `DEVELOPMENT_RULES.md` §2; the function bodies match, so there is no drift. Phases were marked ✅ before the gate review.

## Findings

| ID | Finding | Severity | Status |
|---|---|---|---|
| NOV-001 | 17 SECURITY DEFINER RPCs were callable without sign-in and accepted reviewer/approver IDs from the caller, so approvals and audit attribution could be forged. | Critical (pilot) | ✅ Resolved: server-only. Residual risk moves to NOV-009 |
| NOV-002 | `audit_events` was described as immutable but not enforced; browser roles also held TRUNCATE. | High | ✅ Resolved |
| NOV-003 | Test/seed functions run against the only database. | Medium | Mitigated (server-only); removal open (A5) |
| NOV-004 | Database had no migration history; SQL applied manually. *Corrected 1 Dec: SQL and workflow exports did exist, on the development branch.* Two functions had drifted. | Medium | ✅ Resolved (drift reconciled in 014) |
| NOV-005 | Single environment for development, testing and any pilot. | Medium | Open — decision |
| NOV-006 | No tenant/organisation model. | Observation | Open — decision |
| NOV-007 | Leaked-password protection disabled. | Low | Open |
| NOV-008 | Legacy "Compliance AI Assistant v0.1" still published (no RAG, no identity, no audit). | Medium | Open |
| NOV-009 | Header-auth webhooks share one static key and accept actor IDs in the payload. Anyone holding the key can act as any user on Phase 4/5/7 actions. | Medium now / High before pilot | ✅ Resolved 2 Dec (C2): unused webhooks off; internal and operator calls on separate keys. Residual: header keys still static and payloads still carry actor IDs on operator webhooks (operator-only use) |
| NOV-010 | No n8n error workflow or alerting. | Medium | ✅ Resolved 2 Dec (C3) |
| NOV-011 | Unrelated ReplyFlow workflows share the n8n instance. | Low | Open |
| NOV-012 | Leftover test webhook workflow. | Low | Open |
| NOV-013 | GitHub Pages served the old v0.3 demo; the real app was reachable only via htmlpreview links. | Medium | ✅ Resolved |
| NOV-014 | *Corrected 1 Dec:* the live app was in the repo, but on side branch `noventra-phase1-foundation`, with `main` on a divergent old line and 11 backup branches. | High | ✅ Resolved |
| NOV-015 | Phase 3–7 workspaces were static pages: no live data, review, closure or CET actions from the UI. | Medium | ✅ Resolved in v0.9.1; archived sample pages are no longer rendered |
| NOV-016 | Three AI paths (Edge Function → n8n v0.1; Phase 4 gap engine; Phase 10 intelligence). | Medium | Open (A8) |
| NOV-017 | supabase-js loaded as floating `@2` without an integrity hash. | Low | Open |
| NOV-018 | Regulatory RAG corpus holds 1 chunk, so Phase 10 citations have almost nothing to retrieve from. | Medium | ✅ Resolved 2 Dec (C4): 37 clause chunks; test documents excluded from retrieval. Coverage still limited to RMiT and BO guidance |
| NOV-019 | Two live n8n workflows have no export in the repo. | Low | Open |
| NOV-020 | No segregation of duties: one user can record a CET test and also perform the "independent" review, request and approve their own extension, and submit and approve their own evidence. The tracker claims independent review. | Medium now / **High before pilot** | ✅ Resolved 1 Dec (migration 018): database triggers block self-review on CET items, CET evidence, remediation evidence and extensions, and require an identified reviewer |
| NOV-021 | `review_gap_assessment_finding_v1` writes its audit event without `actor_user_id` or `before_state`. The reviewer is stored on the finding, but the audit trail cannot show who decided or what changed. Both reviews today have a null actor. | Medium | ✅ Resolved 1 Dec (migration 018) for new reviews. The 3 earlier events stay as recorded (append-only); the reviewer is on the finding row |
| NOV-022 | The AI-proposed gap outcome is overwritten when a reviewer confirms. AI-vs-human overrides cannot be reconstructed. | Medium | ✅ Resolved 1 Dec (migration 018): `ai_proposed_outcome` column, captured on creation and immutable. 5 findings backfilled; 3 confirmed earlier are NULL (not recoverable) |
| NOV-023 | Phase 5 and 7 user actions and the clause review were released without a live end-to-end run. | Medium | Open (G4) |
| NOV-024 | Synthetic test records (NOVENTRA-TEST/WF-TEST/AI-TEST documents, Phase 6 "controlled action" items, CET controlled test) are shown alongside real BNM records in the live app. | Medium before pilot | Open (A5) |
| NOV-026 | New functions in `public` inherit anonymous EXECUTE from Supabase default privileges; 12 wrappers from 019 were affected (no exposure: each rejected unauthenticated callers). | Low | ✅ Resolved (migration 020); rule added to `DEVELOPMENT_RULES.md` |
| NOV-028 | `create_remediation_from_gap_v1` (021) sets priority but not severity, so every action from a gap is stored as severity "medium"; high/critical gaps are under-escalated in reminders and the dashboard. | Medium | ✅ Resolved (migration 022) |
| NOV-029 | Reg Library opens by default on "AEGIS Phase 3 Controlled Ingestion Test" (0 clauses), which the 021 test-data filter does not catch, so users land on an empty test document. BNM-PD-2026 / "RMiT" title confirmed correct by owner. | Low | ✅ Resolved (migration 022) |
| NOV-030 | Stored regulatory clauses are summaries/headings, not complete verbatim clauses and subclauses (RMiT 29 top-level rows, max 190 characters; BO 8 section rows). Fails REG-02; C4 embeddings inherit the defect. | High (demo blocker for D01) | Open — reconciliation |
| NOV-031 | Blueprint default roles Management and Auditor are not implemented. | Medium | Open — reconciliation |
| NOV-032 | Gap engine treats missing evidence and invalid AI output as `non_compliant`, so absence of evidence is reported as a breach. Fails GAP-03. | High (demo blocker for D02) | Open — reconciliation |
| NOV-033 | Dashboard starts from hard-coded sample metrics (`FALLBACK_DASH`) and the Reporting page lists build phases as "Complete"; both can be mistaken for live business data. Fails RPT-02 / UX-03 "no decorative fake data". | Medium | Open — reconciliation |
| NOV-034 | Sign-out does not clear the rendered view or loaded data; the previous user's screen remains in the hidden page until reload (shared-device exposure). Server access is correctly denied. | Low | Open |
| NOV-035 | Extension request date minimum is computed in UTC, so in Malaysia it equals the current due date instead of the next day. | Low | Open |
| NOV-025 | CET assessment creation and control mapping are not available in the app (n8n only). Review comments are collected through browser `prompt()` dialogs. | Observation | 🟡 Dialogs replaced by sheets in v0.10.2; CET creation/mapping still n8n-only |

## Verification evidence (30 Nov – 1 Dec 2026)
- Supabase security advisor: the "anon can execute SECURITY DEFINER" lint is cleared. Remaining advisories: RLS-enabled-no-policy (intended: RPC-only access), authenticated SECURITY DEFINER functions (Phase 3 upload and 8–10 RPCs, which check `auth.uid()`), leaked-password protection (A7).
- API logs: n8n uses the service-role key; the browser uses the publishable key with a signed-in session.
- Drift baseline: the original 41 public functions matched the repository; migration 017 adds the 10 live-workspace functions now applied and tracked in the repository.
- Secret scan of full git history (all branches): no secret keys or tokens found.
- Migration 017 authenticated-workspace acceptance: signed-in role returned 5 regulatory documents, 14 clauses, 8 gap findings, 6 remediation actions, 13 reminders and 4 CET items; anon has no EXECUTE grant.

## Decision log
| Date | Decision | By |
|---|---|---|
| 30 Nov 2026 | `aegis-ai-test` confirmed as the Noventra backend and only environment | Owner |
| 30 Nov 2026 | NOV-001: quick fix now, full fix next | Owner |
| 30 Nov 2026 | New phases paused for a consolidation sprint | Owner |
| 30 Nov 2026 | Claude given full rights to consolidate the repo and apply fixes without per-change approval | Owner |
| 30 Nov 2026 | A2/A3 implemented as server-only grants instead of rewriting functions (no caller in the app; zero breakage) | Claude |
| 1 Dec 2026 | Development branch merged into `main` without rewriting history; backup branches replaced by commit-referenced rollback points (tag push not permitted from this session) | Claude |
| 1 Dec 2026 | v0.9.1 gate: PASS WITH CONDITIONS (G1–G4) | Claude |
| 1 Dec 2026 | G1–G3 fixed by Claude (owner approved) as migration 018, using table triggers so the rules apply whether a change comes from the app or n8n | Owner / Claude |
| 1 Dec 2026 | Role model approved by owner: Admin (no business decisions), Head of Compliance (backup approver), Manager (approver), 2 Executives (reviewer/tester), Head and Maker for Operations and Customer Care. Implemented as migration 019 + v0.10.0 by Claude | Owner / Claude |
| 1 Dec 2026 | Legacy accounts `test@compliance.com` and `phase10.qa…` left without a role | Claude |
| 1 Dec 2026 | Clause applicability and gap-finding review stay single-step (Compliance Executive, Manager or Head of Compliance). Two-step Executive → Manager approval deferred; revisit before pilot | Owner |
| 1 Dec 2026 | Phase 3–7 user actions moved to authenticated browser RPC wrappers that derive the actor from `auth.uid()`; workflow-only RPCs remain service-role only | ChatGPT |
| 1 Dec 2026 | Migration 021 (ChatGPT) reviewed and applied by Claude; 022 prepared for two defects found in review | Claude |
| 1 Dec 2026 | Migration 022 applied and the two n8n workflows updated in place (changed nodes only) by Claude with owner approval; BNM-PD-2026 "RMiT" confirmed correct | Owner / Claude |
| 2 Dec 2026 | ChatGPT assigned H3 (v0.10.2); Claude assigned G4 and C2–C4 | Owner |
| 2 Dec 2026 | "Approve all": deactivate unused shared-key webhooks (C2), migration 023 + Error Alerts workflow (C3), migration 024 and embedding the 37 verified BNM clauses with OpenAI (C4) | Owner |
| 2 Dec 2026 | Migrations 025 (service-role clause source for embedding) and 026 (exclude test documents from vector retrieval) added within the approved C4 scope | Claude |
| 2 Dec 2026 | One-off C4 loader kept in the repo and in n8n but unpublished; rerunning is safe (idempotent) | Claude |
| 2 Dec 2026 | Owner created `Noventra Internal Call Key` and `Noventra Operator Key`; Claude moved 7 webhooks + 2 callers onto them. Old shared credential kept for legacy AEGIS workflows until A8/A12 | Owner / Claude |
| 3 Dec 2026 | Product Blueprint v1.0 locked by owner; development frozen pending reconciliation. Claude's independent review accepts it as the baseline with observations (NOV-030, NOV-031, ORG-05 hosting, REG-02 measurability, demo scope size) | Owner / Claude |
| 3 Dec 2026 | Reconciliation v1 / W0 baseline independently checked as accurate; W0 HOLD confirmed; role-less access lead resolved server-side; NOV-032–035 added | Claude |


## W0 continuation — live verification follow-up (3 December 2026, MYT)

### Scope and evidence

Read-only checks covered the deployed Noventra page, Hostinger n8n workflow inventory/editor, GitHub workflow exports on `main`, and live Supabase migration/table/function/advisor metadata. No app code, Supabase schema/data, n8n workflow, credential, or existing business record was changed. No secrets were opened or copied.

### Results

- The deployed app loaded as v0.10.2 and showed the sign-in form. The browser had no authenticated test-user session. Regulatory review, gap assessment, remediation/evidence/extension/closure and CET G4 flows were not run.
- Live Supabase reports 38 public base tables with RLS; no `anon` table privileges; authenticated SELECT on `secure_upload_jobs` only; 84 public functions, 79 SECURITY DEFINER, 31 authenticated-executable, 0 anon-executable. Existing RLS/RPC findings are structural; maker-checker, BU scope and role restrictions still require real separate-user behavior tests.
- Current security advisors show 37 RLS-enabled tables without direct policies, 31 authenticated SECURITY DEFINER warnings, and leaked-password protection disabled. Review the first two in context of the RPC-only access design; treat disabled leaked-password protection as an open security configuration finding.
- The n8n list shows 15 total workflows, including nine Noventra flows (eight Published, one-off C4 loader unpublished), legacy AEGIS flows and ReplyFlow flows. The published BNM PDF ingestion canvas contains 23 node boxes against 12 in the GitHub export: an additional legacy AEGIS RAG path remains in the deployed canvas. Its Header Auth credential reference name matches the export; no secret value was read. Other workflow config parity and the production endpoint were not fully checked.
- The n8n overview shows 20 production executions and 2 failures instance-wide; no attribution or failed-run details were inspected. The error-capture/alert path remains unverified.

### G4 status and disposition

All user-facing G4 lifecycle, maker-checker, BU isolation, audit, role-restriction and negative/error tests are **NOT RUN** because no authorized separate test-user sessions were available. No synthetic test rows were created, no documents uploaded and no existing business data modified. Do not count prior static inspection, past rollback tests, or database row presence as current live acceptance evidence.

**W0 remains HOLD.** Required next evidence: owner-operated or otherwise authorized distinct test sessions for Compliance maker/checker and BU users; controlled synthetic records; persisted row/audit evidence; full n8n export-to-deployed config comparison; attributable error workflow test; and review of the live security findings. W1–W8 remain unapproved and no implementation work is authorized by this result.

### Current unresolved errors / issues

1. Deployed BNM ingestion flow has 11 extra legacy canvas nodes relative to the GitHub export.
2. Two n8n production failures are visible at instance level; ownership/workflow and impact are unknown.
3. Supabase leaked-password protection is disabled.
4. G4 behavior remains unverified; no test users were logged in.
5. Existing NOV-030 / REG-02 extraction completeness and GAP-03 evidence-state semantics remain documented blockers.
