## BNM secure upload source coverage — 13 December 2026

**🟡 NOT VERIFIED for release.** Follow-up to PR #6 ties extraction to physical source lines, preserves cross-page clauses and S/G markers, records the uploader for independent review, and refreshes the existing library and dashboard. Migration 027 and the matching export are staged in Git. Offline workflow, PostgreSQL and mocked Chromium checks passed. Real n8n, five-source reconciliation and independent acceptance remain pending. [Staging procedure and known limitations](BNM_SECURE_UPLOAD_VALIDATION.md)

## BNM full-document PDF ingestion — PR #6 (8 December 2026)

**Status: 🟡 LIVE DEPLOYED FOR ACCEPTANCE; TESTING HOLD; NOT MERGED.** PR #6 adds bounded page-batch extraction to the existing authenticated secure-upload workflow. On 8 December, the updated workflow was published in Hostinger n8n 2.48.4 as `Noventra | Secure Upload Intake v1.1 | Batched BNM Regulatory Extraction` (workflow ID `bqjABjPq5uqU4YGl`). Existing named shared Supabase/OpenAI credentials were mapped in n8n; no credential values or IDs were committed. The former published workflow was unpublished to release the shared `noventra-secure-upload-intake-v1` production webhook path, now owned by the updated workflow. The authenticated app loads its live Regulatory Library and dashboard, but no real PDF has yet been submitted through the new workflow. The five original PDFs are in the user's Library; current `bnm_source_documents` rows are staging/unverified and are not authoritative Regulatory Library records. Clause extraction must remain `review_required`. Actual PDF upload, page coverage, full clause reconciliation, error/retry handling, Library/dashboard refresh, and maker-checker/security acceptance are pending; browser file access requires the user to supply the originals through the app upload form. PR #6 remains open/draft; `main` is unchanged. Do not merge until all acceptance cases pass. See [BNM PDF ingestion acceptance](BNM_FULL_DOCUMENT_INGESTION_ACCEPTANCE_2026-12-08.md).

## React Dashboard — release for authenticated internal testing, 8 Dec 2026

**Status: 🟡 DEPLOY TO `main` FOR INTERNAL VALIDATION; NOT CLIENT-READY.** React Dashboard aligned with current Noventra native top navigation/bottom dock and blue-white glass theme; duplicate green sidebar removed. The source was compiled into `modules/react-dashboard.js` and CSS with no unguarded `process.env` browser reference. Three dashboard perspectives, live dashboard RPC bridge, role-checking navigation, fall-back error state, and logout clearing are covered by CI run `48086324524` (PASS incl. mocked authenticated full-shell navigation and sign-out). Source file `index.html`, assets, TypeScript source, build configuration and lockfile are included in PR #5. No changes to other Compliance modules, Supabase schema or n8n.

**Pending before ✅:** Real signed-in users must verify live dashboards, layout saves, role/BU isolation, regulatory/remediation navigation, mobile and keyboard behavior; independent security/assurance tests must pass before any client independent trial. Rollback to pre-React `main` if UI/auth defects appear. See `docs/ASSURANCE.md` gate.

## Emerald Executive visual integration — 8 December 2026

**Status: 🟡 CI + synthetic browser smoke PASS / authenticated acceptance HOLD.** User selected emerald-green sidebar and white executive workspace for React Dashboard. Implemented in draft [PR #5](https://github.com/mnameer18-create/aegis-grc/pull/5), keeping old login, Supabase client, permissions, RPCs and every non-Dashboard page unchanged. The legacy host mounts the React bundle only for `home`, hides its old nav/header on the Emerald home screen, and restores the original shell for other modules. On bundle failure, legacy Dashboard remains the fallback. Existing `get_phase9_dashboard_v1` metrics are used without fabricated production figures; CET score is **labelled CET/control effectiveness** rather than an invented global compliance rating, and recorded remediation effective due dates are labelled milestones rather than BNM regulatory obligations. React access/navigation uses the existing `canPage` permission checks. The attached synthetic design preview is strictly fictional.

**Build test evidence:** GitHub Actions React Dashboard Build `48080878649` passed `tsc --noEmit`, Vite bundle, and Chromium browser smoke tests: four KPI cards, three views, module cards, source-linked records, widget customisation/save, 390px horizontal overflow and zero page JS exceptions. Screenshot artifacts generated for all three views; lockfile and generated assets retained in the pilot branch.

**Still blocking merge to main / client trial:** real Supabase-authenticated browser tests for Head of Compliance / Compliance Executive / Business Unit Maker / roleless user; approved data scope, dashboard save RPC, 2-user G4, login/logout and navigation handoff to existing modules; business-unit isolation, accessibility and responsive device review. No live `main` release has been authorised.

## React dashboard pilot — 8 December 2026

**Status: 🟡 BUILT / NOT YET ACCEPTED.** Draft [PR #5](https://github.com/mnameer18-create/aegis-grc/pull/5) moves only the Dashboard interface to React + TypeScript via an embedded Vite library bundle, preserving vanilla JS modules, Supabase auth, role checks and n8n. Compiled bundle and CSS plus a lockfile are committed to the pilot branch. CI `npm run build` passed; synthetic preview screenshots demonstrate Data/Card/Intelligence views. The live `main` GitHub Pages deployment has NOT changed. Before marking ✅: test signed-in dashboard RPCs, roleless and BU restrictions, layout persistence, all three views, module navigation, mobile layout, logout/session transitions and non-dashboard regressions. Obtain independent review per `docs/DEVELOPMENT_RULES.md`. Refer to `docs/ADR-001_REACT_DASHBOARD.md`.

## Client demo sprint — 4 December 2026

**Status: IMPLEMENTED IN DEV / RELEASE HOLD.** Five unrestricted BNM source PDFs (658/658 pages) stored in protected Supabase staging; 652 unverified candidate S/G markers. All 0 source pages human-reviewed; source PDFs not yet stored as original binaries; MCIPD SULIT excluded. Supabase migrations 027–031 applied to DEV, with SQL and front-end changes on **draft [PR #4](https://github.com/mnameer18-create/aegis-grc/pull/4)**. Data/Card/Intelligence dashboard perspectives, source-page explorer, role-gated graph and login/logout state reset compile statically but are **NOT live browser-tested or merged to `main`**. Existing 43 legacy clauses remain incomplete; no client trial account or separate environment exists. See [Demo Sprint Status](CLIENT_DEMO_SPRINT_STATUS_2026-12-04.md). G4 and independent release gate remain HOLD.

# Noventra Compliance — Master Build Tracker

Status legend: ⬜ Not started · 🟡 In progress · ✅ Completed · 🔴 Blocked

## W0 verified baseline — 3 December 2026

**W0 status: 🟡 PARTIAL / HOLD for live verification.** Read-only GitHub implementation review, earlier Claude assurance evidence, live-page text snapshot and all six uploaded BNM PDF hashes/page counts were checked. See [W0 Verified Baseline](W0_VERIFIED_BASELINE.md) for the evidence table and G4 two-user acceptance script. The live Supabase database and deployed n8n nodes were **not** directly retested in this ChatGPT session; G4 remains open. Do not promote phases or resume code development until the live drift/role test, separate test-environment decision and fixed demo backlog are accepted. Existing statuses retained.

## Product blueprint baseline — 3 December 2026

The owner agreed all eight product areas. [Product Blueprint v1.0](PRODUCT_BLUEPRINT_V1.md) is the functional reference for the next reconciliation, with 39 requirement IDs and demo/pilot/commercial release boundaries. Development is frozen pending reconciliation and owner approval of the fixed demo backlog. Historical phase statuses below are preserved and do not establish blueprint compliance. Independent assurance of the blueprint and live reconciliation remain pending. Documentation only; no application release or backend changes.

## Independent verification — 30 Nov 2026 (updated 1 Dec, gate v0.9.1: PASS WITH CONDITIONS — see ASSURANCE.md)

Verified by the Noventra technical assurance review against the live Supabase project, n8n instance and this repository. Full findings: [`docs/ASSURANCE.md`](ASSURANCE.md).

Phases 3–7 were corrected from ✅ to 🟡 after independent review, then consolidated on 1 Dec 2026. The canonical workspaces now load live Supabase records and execute browser-safe authenticated actions through migration 017. The actor is derived from `auth.uid()` and every controlled mutation preserves audit evidence. The archived sample pages in `modules/` are no longer rendered by the canonical app.

| Phase | Backend & workflow | UI integration | Verified status |
|---|---|---|---|
| 1 Foundation | ✅ | ✅ | ✅ |
| 2 Data model | ✅ (all 51 live functions represented in repo) | n/a | ✅ |
| 3 Ingestion & library | ✅ backend/upload | v0.10.1 document-first library + verbatim clauses + S/G review submitted | 🟡 checker review |
| 4 Gap assessment | ✅ backend/workflow | v0.10.1 clause-vs-internal comparison + AI/human verdict + finding assignment submitted | 🟡 checker review |
| 5 Remediation & evidence | ✅ (workflow RPCs server-only since 30 Nov) | v0.10.2 evidence review, extension request/decision and closure sheets ready for assurance; maker-checker preserved | 🟡 ready for assurance |
| 6 Reminders & escalation | ✅ (daily schedule live) | Live queue, delivery outcomes and rules ✅ | ✅ |
| 7 CET | ✅ (workflow RPCs server-only since 30 Nov) | v0.10.2 CET result, independent review and completion sheets ready for assurance; reviewer independence preserved | 🟡 ready for assurance |
| 8 Builder | ✅ | ✅ | ✅ |
| 9 Dashboard | ✅ | ✅ | ✅ |
| 10 Intelligence | ✅ | ✅ | ✅ (regulatory corpus thin — 1 chunk) |

Audit events: "immutable" was a design statement until 30 Nov 2026; it is now enforced by trigger (migration 016).

## Phase 1 — Foundation & Rebrand ✅
- [x] Rename user-facing Aegis branding to Noventra
- [x] Add “Powered by AI” tagline
- [x] Update frontend title, assistant labels, sign-in and export naming
- [x] Preserve working Phase 2 and Phase 3 branches/workflows
- [x] Create dedicated Noventra development branch
- [x] Confirm Noventra branch is additive and ahead of preserved Phase 3 baseline

## Phase 2 — Core Data Model & Compliance Architecture ✅
- [x] Regulatory documents and versions
- [x] Regulatory clauses / requirements
- [x] S / G classification
- [x] Applicability and review status
- [x] Internal documents and sections
- [x] Gap assessments and clause-level findings
- [x] Remediation actions
- [x] Evidence records
- [x] CET assessment structures
- [x] Workflow definitions and instances
- [x] Reminder dispatch records
- [x] Dashboard preferences
- [x] Audit events
- [x] RLS enabled on new business tables
- [x] Business Unit master and relational references (migration prepared)
- [x] Configurable workflow approval-step definitions (migration prepared)
- [x] Reminder / escalation rule definitions (migration prepared)
- [x] Apply and verify Phase 2 completion migration in Supabase

## Phase 3 — Regulatory Document Ingestion & Requirements Library 🟡
- [x] Controlled clause-ingestion RPC
- [x] Version/checksum duplicate protection
- [x] Page/section/source traceability contract
- [x] S / G / unclassified storage
- [x] Extraction confidence + human review routing
- [x] Regulatory Requirements Library backend view
- [x] Automatic BNM document/PDF ingestion
- [x] Official BNM PDF controlled test downloaded and parsed 20 pages, stored 8 clauses, preserved pages 3–17 and routed 8 items to human review
- [x] AI clause extraction from source document
- [x] Controlled AI extraction test stored S/G clauses with page, section, confidence and review status
- [x] Protected extracted-text clause ingestion workflow tested and published
- [x] Requirements Library frontend connected to live authenticated workspace API
- [x] User-facing BNM document upload UI added
- [x] Connect upload UI to secure Supabase Storage + ingestion workflow
- [x] Owner-bound regulatory upload job completed through registered → claimed → completed with three immutable audit events
- [x] Requirements Library server-side search/filter API prepared
- [x] Search by document / clause / requirement
- [x] Filters for S/G, applicability and review status
- [x] Compliance applicability confirmation UI

## Phase 4 — AI Gap Assessment Engine 🟡
- [x] Upload/select internal Policy, SOP/OSOPM and Process documents
- [x] User-facing internal document upload UI added
- [x] Connect internal document upload UI to secure storage/extraction workflow
- [x] Owner-bound internal-document upload job completed through registered → claimed → completed with three immutable audit events
- [x] Clause-by-clause regulatory comparison
- [x] AI proposed outcome: Compliant / Partially Compliant / Non-Compliant / Not Applicable
- [x] Source evidence and rationale
- [x] Human reviewer confirmation
- [x] Assessment summary and history
- [x] Controlled Phase 4 test compared 8 BNM clauses with 4 internal-policy sections, stored 8 findings, and verified reviewer confirmation plus pending-review history

## Phase 5 — Action, Remediation & Evidence Management 🟡
- [x] Convert gaps to actions
- [x] Assign Business Unit, owner, severity and due date
- [x] Evidence upload/submission
- [x] User-facing remediation evidence upload UI added
- [x] Connect evidence upload UI to secure storage and action/evidence records
- [x] Evidence upload target validated against an open remediation action and completed with three immutable audit events
- [x] Compliance evidence review
- [x] Date extension approval
- [x] Verified closure
- [x] Controlled Phase 5 lifecycle created action `94a214f9-eedb-4342-ae0e-8f328e6ac7ce`, approved one evidence item and one due-date extension, verified closure, and preserved six immutable audit events
- [x] v0.10.2 Remediation sheets replace browser prompts for evidence review, extension request/decision and closure verification; ready for independent assurance, not marked complete

## Phase 6 — Reminder, Due Date & Escalation Engine ✅
- [x] Upcoming-due reminders
- [x] Due-date reminders
- [x] Overdue flagging
- [x] Repeated reminders
- [x] BU / Compliance / management escalation
- [x] Audit reminder events
- [x] Controlled Phase 6 test sent 13 reminders across two cycles with zero failures, including owner, BU, Compliance and management routing; preserved 39 delivery events and 26 immutable audit events

## Phase 7 — Regulatory CET / Control Effectiveness Testing 🟡
- [x] Regulatory requirement → control mapping
- [x] Test frequency / methodology / evidence
- [x] Tester and independent reviewer
- [x] Effective / Partially Effective / Ineffective / Not Tested / Not Applicable
- [x] Auto-create remediation from ineffective control
- [x] Native CET workspace integrated into the canonical iOS-style Noventra shell
- [x] Protected n8n workflow configured and published
- [x] Controlled Phase 7 lifecycle mapped 4 requirements to 4 controls, tested and independently reviewed 4 items, approved 3 evidence records, calculated a 50% ineffective rating and automatically created 1 high-severity remediation action
- [x] Verified latest database summary as approved with 1 Effective, 1 Partially Effective, 1 Ineffective and 1 Not Applicable result; verified 14 recent CET audit events across the two controlled executions
- [x] v0.10.2 CET sheets replace browser prompts for test result, independent review and assessment completion; ready for independent assurance, not marked complete

## Phase 8 — Configurable Workflow & Form Builder ✅
- [x] Workflow builder
- [x] Approval routing
- [x] Conditional/risk-based routing
- [x] Form builder
- [x] Reusable/versioned templates
- [x] Native Builder workspace integrated into the canonical iOS-style Noventra shell
- [x] Authenticated save/publish APIs with immutable audit events
- [x] Controlled lifecycle published a 3-field remediation form and linked 2-step approval workflow with 1 high-risk route and 4 audit events

## Phase 9 — Customizable Dashboard ✅
- [x] Widget framework
- [x] User-specific add/remove/reorder/resize
- [x] Gap, action, pending, overdue, evidence, CET and trend widgets
- [x] User filters and saved layouts
- [x] Native dashboard workspace integrated into the canonical iOS-style Noventra shell
- [x] Authenticated layout save/load APIs with immutable audit events prepared
- [x] Apply the Phase 9 migration and verify the connected save/reload/audit lifecycle
- [x] Controlled acceptance saved and reloaded an 8-widget user layout with period filters and preserved one immutable audit event

## Phase 10 — Noventra Intelligence ✅
- [x] Platform-wide grounded AI architecture and context contract
- [x] Exact regulatory citation validation
- [x] Gap/remediation/evidence/CET/workflow/dashboard assistance
- [x] No-evidence fallback
- [x] Human approval guardrails with no operational mutation
- [x] Governed query, citation, suggestion and review schema applied in Supabase
- [x] Native Intelligence workspace integrated into the canonical iOS-style Noventra shell
- [x] Configure and publish the Phase 10 n8n workflow
- [x] Verify sourced, cross-module and no-evidence controlled tests
- [x] Controlled sourced test returned exact authoritative BNM citations with document, version, page, section and source links; synthetic test sources were excluded
- [x] Controlled cross-module test produced operational-only prioritisation when no verified regulatory evidence matched, with an explicit no-conclusion warning
- [x] Human approval changed only the governed Intelligence record, preserved an immutable approval audit event and left gap, action, evidence, CET and workflow counts unchanged

## Phase 11 — Reporting, Management Information & Exports ⬜
- [ ] Gap, action, overdue, BU exposure and CET reports
- [ ] Regulatory requirement coverage
- [ ] Excel/PDF export
- [ ] Management packs and scheduled reporting

## Phase 12 — Roles, Permissions & Audit Trail 🟡
- [x] Admin / Head of Compliance / Compliance Manager / Compliance Executive / BU Head / BU Maker roles (migration 019, v0.10.0)
- [x] Page and action access per role, enforced in the database and reflected in the UI
- [x] Business Unit data scoping for BU roles
- [x] Maker-checker on evidence, extensions and CET (migration 018)
- [x] Audited role administration (Admin → Users)
- [ ] Compliance / Reviewer / Manager / Head / BU / Admin roles
- [ ] Page and record-level access
- [ ] RLS by role
- [ ] Segregation of duties
- [ ] Full decision/evidence/approval history

## Phase 13 — Production Readiness & Reliability ⬜
- [ ] Rate limiting
- [ ] Central logs/error tracking
- [ ] Retry and failed-job handling
- [ ] Backup/restore/fallback
- [ ] CI/CD and automated regression tests
- [ ] Security hardening and secrets management
- [ ] Performance/scaling review

## Current build position
v0.10.2 H3 is ready for independent assurance. Remediation and CET browser prompts have been replaced by in-app iOS-style sheets while preserving the existing RPC contracts and role permissions. Database errors remain visible inside the active sheet, required rejection/closure/completion rationale is enforced client-side, and submit controls are disabled while requests run. No Supabase, migration, n8n, Regulatory Library or Gap Assessment changes were made in H3. Phases 5 and 7 remain 🟡 until Claude runs the assurance gate. Phases 3 and 4 retain their existing independent-assurance status; no new phase has been advanced.

## UI completion gate
A phase is marked ✅ only when its backend/workflow capability, Noventra UI integration, end-to-end user flow and audit check are complete. Standalone phase pages are development workspaces only and must render inside the canonical Noventra shell before completion.

## UI version control
- **Noventra v0.3** — original Apple-inspired intelligence concept: liquid-glass surfaces, soft gradients, floating bottom dock, Noventra orb, rounded sheets and subtle motion.
- **Pre-v0.4 rollback snapshot** — rollback point `noventra-canonical-pre-ios-restore-2026-11-29` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves the clean canonical structure before visual restoration.
- **Noventra v0.4** — restored original Apple-inspired design direction on the canonical UI while preserving Phase 3–6 module integration, corrected phase status, upload integration gates, authentication and live AI foundation.
- **Noventra v0.4.1** — user-facing brand capitalization standardized to “Noventra” across the canonical UI; technical identifiers remain unchanged for compatibility.
- **Noventra v0.4.2** — capitalized the visible Noventra logo mark from “n” to “N” on both the sign-in screen and authenticated application header.
- **Noventra v0.4.3** — restored Home as the operational Compliance Dashboard with regulatory, gap, remediation, overdue, evidence-review, escalation and CET-readiness widgets; Build Audit remains separate.
- **Pre-Phase 7 rollback snapshot** — rollback point `noventra-pre-phase7-2026-11-29` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves v0.4.3 before CET integration.
- **Noventra v0.5.0** — added the native Regulatory CET workspace, CET dashboard signals, reports and build-audit status within the existing iOS-style liquid-glass system. No visual-direction reset or traditional enterprise-UI drift.
- **Pre-Phase 3–5 integration rollback snapshot** — rollback point `noventra-pre-phase345-integration-2026-11-29` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves v0.5.0 before the shared secure-upload integration.
- **Noventra v0.6.0** — connected the existing regulatory, internal-document and evidence upload controls to private Supabase Storage, authenticated job registration and the published Phase 3–5 n8n router while preserving the iOS-style liquid-glass UI.
- **Pre-Phase 8 rollback snapshot** — rollback point `noventra-pre-phase8-2026-11-30` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves v0.6.0 before the configurable builder integration.
- **Noventra v0.7.0** — added the native Workflow & Form Builder with immutable versions, ordered approval steps, conditional risk routing and authenticated publication while preserving the iOS-style liquid-glass UI.
- **Pre-Phase 9 rollback snapshot** — rollback point `noventra-pre-phase9-2026-11-30` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves v0.7.0 before the customizable dashboard integration.
- **Noventra v0.8.0** — adds user-specific dashboard widgets, saved layouts, filters, drag/reorder and resize controls within the existing iOS-style liquid-glass experience, verified through the connected save/reload/audit lifecycle.
- **Pre-Phase 10 rollback snapshot** — rollback point `noventra-pre-phase10-2026-11-30` (see [ROLLBACK_POINTS.md](ROLLBACK_POINTS.md)) preserves v0.8.0 before platform-wide Intelligence integration.
- **Noventra v0.9.0** — adds governed cross-module Intelligence, authoritative BNM clause citations, draft recommendations, no-evidence handling and human review inside the existing iOS-style experience. Connected workflow, approval and audit acceptance are verified.
- **Noventra v0.9.1** — replaces the static Phase 3–7 workspaces with native live-data views and authenticated, audited regulatory review, gap confirmation, evidence, extension, closure and CET actions while preserving the established iOS-style experience.
- **Noventra v0.10.2 — H3 ready for assurance** — replaces all nine Remediation/CET browser prompts with seven iOS-style in-app sheets for evidence review, extension request/decision, closure verification, CET result, independent review and CET completion. Same RPC contracts and role gating retained; no backend changes. Status remains 🟡 pending Claude assurance.
- Future UI changes must preserve this visual direction unless explicitly approved otherwise.

- **v0.10.1 — Reg Library / Gap cleanup candidate** — document-first Regulatory Library, button/sheet uploads, exact clause presentation, reviewer-correctable audited S/G classification, test-data filter, side-by-side regulatory/internal Gap Assessment, AI-vs-human verdicts, rationale-required overrides, and confirmed-gap assignment to Business Units. Status remains 🟡 pending independent assurance and live migration/workflow verification.


## W0 live follow-up — 3 December 2026

**W0 status: 🔴 HOLD.** The current live check confirms the app is signed out, so G4 actions using distinct test users were not run. Supabase structural access findings were refreshed; no table writes, workflow executions, schema changes, uploads or account logins were performed.

The deployed BNM PDF ingestion workflow has 23 canvas nodes versus 12 in its GitHub export; 11 legacy AEGIS RAG nodes remain in the deployed canvas. The header-auth credential reference name matches the export; its value was not read. The n8n instance contains 15 workflows (nine Noventra; eight published, with the one-off C4 loader unpublished) and reports two production failures across the instance, with no workflow attribution. Full parity for other workflows and error handling remain unverified.

Live Supabase shows 38 RLS-enabled public tables, no anon table grants, only authenticated SELECT on `secure_upload_jobs`, 0 anon-executable public functions, and current security-advisor findings including disabled leaked-password protection. These are structural observations, not proof of two-user role, Business Unit or maker-checker behavior.

No G4 lifecycle tests were performed: regulatory review, gap review, remediation evidence, extensions, closure, CET, audit, role restrictions, Business Unit isolation and error behavior are all still open. No test records/documents were created or uploaded and no existing business data was changed. The historical phase statuses below remain historical and do not override this W0 HOLD. Do not start W1–W8; the conditional backlog is not promoted because W0 did not pass.
