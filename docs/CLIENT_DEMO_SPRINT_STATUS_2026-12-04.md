# Noventra client demo sprint — implementation status, 4 Dec 2026

**Owner instruction:** Prioritise (1) the agreed Compliance Dashboard with Data, Card and Intelligence perspectives and (2) real BNM Policy Document content in Noventra before independent client access. Stay aligned to [Product Blueprint v1.0](PRODUCT_BLUEPRINT_V1.md) and [Development Rules](DEVELOPMENT_RULES.md). Synthetic internal data only for the trial.

**Release state: IN DEVELOPMENT — NOT YET APPROVED FOR CLIENT ACCESS.**

## Work actually completed this sprint

### Regulatory source data (live Supabase DEV, read-only server-controlled staging)

The existing development Supabase project `aegis-ai-test` has **5 newly registered, staged BNM source documents** in dedicated tables `bnm_source_documents` and `bnm_source_pages`. Page-indexed, extracted text and source-text SHA256 fingerprints were persisted. Source-file SHA256 values, issue dates, title and declared PDF page counts are registered. No page was marked human verified; all retained `qa_status='not_verified'`. No original PDF binary was uploaded to private storage by this sprint, and no BNM source file was sent to n8n/OpenAI.

| Key | Document | Total / stored PDF pages | Candidate S/G clause markers | Verified |
|---|---|---:|---:|---:|
| BCM | Business Continuity Management | 26 / 26 | 75 | 0 |
| RMiT | Risk Management in Technology | 113 / 113 | 121 | 0 |
| EMONEY | Electronic Money | 77 / 77 | 301 | 0 |
| TECHPSR | Technology Requirements for Payment Services Regulatees | 76 / 76 | 115 | 0 |
| ORR | Operational Risk Reporting | 366 / 366 | 40 | 0 |
| **Total** | **Five unrestricted reference documents** | **658 / 658** | **652 (not exhaustive)** | **0** |

**Critical interpretation:** 658/658 stored page records means contiguous page coverage, *not* verified full clauses, table layout or an ingestion-quality PASS. The regex-generated 652 candidate S/G markers are **unverified and incomplete**, especially in ORR (only 40 detected). They must not be treated as the denominator of regulatory obligations or used as confirmed gap conclusions. Original source documents and appendices must be validated. Existing six `regulatory_documents` / 43 short `regulatory_clauses` were **not modified**; dashboard metrics and the current Regulatory Library must not count new staging data as approved requirements.

**Restricted file:** MCIPD (37 pages) contains `SULIT` markings and was **deliberately not uploaded to Supabase** or the new source page tables. Its local uploaded reference remains subject to handling approval. Thus the owner supplied **six PDFs (695 pages)**, but only **five PDFs (658 pages)** have entered non-public cloud staging.

### Implemented schema and access controls

Numbered migrations `027`–`031` were applied to the development Supabase project; matching SQL is recorded on the unmerged `fix-client-dashboard-views` branch. Avoid a second manual application, and reconcile migration history at merge time:

- `027_bnm_source_text_staging.sql`: protected source document and page tables, RLS, no browser/anon table grants.
- `028_bnm_source_archive_readonly_rpc.sql`: `get_bnm_source_archive_v1`, permission-gated page-text explorer.
- `029_bnm_source_clause_candidate_index.sql`: protected, explicitly unverified S/G marker index.
- `030_bnm_source_clause_candidates_rpc.sql`: read-only candidate S/G navigation by source page.
- `031_dashboard_verified_relationships_rpc.sql`: cross-module source finding → remediation → CET relationships using *actual foreign keys*, gated by *all* five relevant Compliance page permissions.

Read-only SQL confirmed no direct `anon` or `authenticated` table SELECT on the three new staging tables, RLS enabled, `anon` denied for new archive RPCs, and `authenticated` execution allowed through function-internal role checks. Cross-user/journey tests remain outstanding; RLS and grant inspection alone are not G4 acceptance.

### Dashboard & Regulatory Library front-end

[Draft PR #4 — client demo dashboard and source explorer](https://github.com/mnameer18-create/Noventra/pull/4) contains:

- Dashboard **Data View, Card View, Intelligence View** with the same live metrics and permission-gated records.
- Intelligence connection cards for actual regulatory clause → gap finding → remediation action → CET associations; not a complete graph engine with zoom/drill-down yet.
- Suppression of fake KPI fallback on API failure; explicit error/retry.
- Corrected client-facing wording (removed internal “Phase 9” labels and inaccurate claims that old abbreviated clauses are authoritative).
- Source Archive UI: choose any of five BNM sources, navigate all staged pages, browse labelled unverified S/G marker candidates, see status and warnings.
- Reset of user-specific in-memory and localStorage data on login/logout; both fresh-login and session-restore load new authorised views.

**Static JavaScript syntax checks PASS** on the branch (not browser acceptance). Visual consistency, session race tests, actual browser RPC calls, data graph layout on mobile, page selector navigation, multi-user security and n8n source reconciliation are **NOT VERIFIED**. PR stays **draft / no merge to `main`** pending independent assurance and sign-off.

## First-impression demo sequence to approve

1. **Dashboard:** Data View shows live approved metrics or clear unavailable state; Card View offers clear functional drill-down; Intelligence View shows foreign-key-backed connections and flags unverified source text.
2. **Regulatory Library:** open a staged BNM policy and move page-by-page; click candidate S/G markers to source page. Say the clause index is pending full validation, not a regulatory certification.
3. **Gap Assessment:** open a previously prepared synthetic scenario using two internal fictional documents. Do not run current gap engine on missing evidence unless the “unknown/insufficient” classification is corrected (GAP-03).
4. **Findings/remediation/CET:** follow existing linked records, with edit/review actions disabled to the client until maker-checker G4 passes.
5. **Noventra Intelligence:** ground explanations in source citations; no uncontrolled AI write actions.

## Blockers before giving independent access

1. **Separate environment and organisation boundaries**. Current project has development/test data and Japan region; never issue client access to it.
2. **Original source PDFs in secure private storage**, plus tested source references and rights/handling, if the client should open the original PDFs.
3. **REG-02 quality gate:** exact clause/subclause/table/appendix segmentation + confirmed S/G and evidence; avoid pretending page coverage means correctness.
4. **GAP-03 deficiency:** current engine treats missing evidence as non-compliant. Correct before any independent AI gap run.
5. **G4 independent two-user browser acceptance**, including session reset, roleless user, BU isolation, source navigator, remediation and CET controls.
6. **n8n live parity/reliability** and exposed webhook/AI security test.
7. **Management report exports and full three-view support across modules** remain incomplete versus full blueprint, and must be clearly disclosed as staged roadmap if visible.
8. Owner-controlled trial URL, credentials, retention/expiry, support and access revocation.

**Overall status: demo foundations materially improved; client independent trial remains HOLD.** Work on `main` only after release-gate PASS or approved PASS WITH CONDITIONS; developer and independent reviewer should not simultaneously mutate the same code.
