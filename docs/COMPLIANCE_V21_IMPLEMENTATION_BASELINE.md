# Noventra Compliance v2.1 — Implementation Baseline & Release Gates

**Date:** 14 December 2026  
**Status:** PARTIAL IMPLEMENTATION / HOLD FOR STAGING.  
**Authority:** Functional Specification v2.1 and Technical Specification v2.1 prepared from the owner's original v2 PDFs. Existing v2 compliance rules are immutable product invariants, not tenant-configurable preferences.

## Locked functionality (do not delete or weaken)
- Dual repositories: Regulatory Library and Internal SOP & Control Library.
- Five canonical logical tables: `regulatory_clauses`, `internal_controls`, `gap_assessments`, `remediation_and_evidence`, `audit_vault`. Existing live Noventra tables are not to be arbitrarily renamed.
- Source-verbatim BNM clause and subclause extraction; explicit S/G only; cross-policy suggestions and evidence-linked clause/control mapping; gap severity and mitigations reviewed by authorized humans.
- Per-item configurable remediation date, recurring reminders and mandatory 14-day pre-deadline HOD escalation.
- Evidence PDF/DOC/DOCX/PNG/JPEG, no arbitrary product size cap (actual provider limits handled transparently); otherwise nonempty written justification. Rejections require substantive comments and return to Action Owner, without loss of previous attempts.
- Per-control CET frequency; failed test prompts human issue creation including root cause and preventive actions.
- Maker/Checker/Approver: Action Owner, HOD, Compliance Officer, Head of Compliance; strictly read-only Auditor; no self-approval including dual roles or role changes.
- WORM-equivalent append-only audit, with tamper evidence and independent retention safeguards.

## Code and environment now
1. Existing frontend: HTML/JavaScript shell with React + TypeScript dashboard. Keep stable interface; migrate other modules incrementally, not as a blocker.
2. Existing platform: Supabase DEV, Hostinger n8n, OpenAI integration. No new architecture.
3. PR #7 `fix-bnm-source-coverage`: source-grounded secure upload extraction and matching SQL, CI successful but live BNM PDF acceptance not verified. This branch is BASED ON PR #7, not merged to `main`.
4. New `032_tenant_foundation_staging.sql`: NEW tables for tenancy metadata, active membership status, tenant-specific role grants and immutable settings, with FORCE RLS and explicit browser default deny. It intentionally makes no migration of legacy compliance rows.
5. Blocking migration drift: DEV has migrations named 027–031 (BNM source archive) but `main` only stores files through 026; PR #7 also adds a different 027. Reconstruct and verify the applied migration files from trusted code and database metadata, reconcile numbering, then safely evaluate 032. **Never apply 027 or 032 blindly to current DEV.**

## Tenant staging milestones
| Milestone | Required implementation and acceptance | State |
| --- | --- | --- |
| T0 | Reconcile historical migrations 027–031 and PR #7 027, prove no destructive drift | BLOCKED |
| T1 | Provision tenant identity, membership, scoped grants, immutable settings with denied browser writes | CODED (not deployed) |
| T2 | Map existing live Noventra tables to five canonical logical entities; inventory and quarantine ambiguous legacy ownership | NOT STARTED |
| T3 | Add tenant_id + composite same-tenant FK to all owned rows, uploads, control tests, forms, reminders, AI responses, audit | NOT STARTED |
| T4 | Enforce membership, BU and role checks in ALL RPCs and storage; tenant-bound worker job claims, no cross-tenant service scope | NOT STARTED |
| T5 | Enforce maker-checker, evidence, mandatory rejection reasons, 14-day escalation, CET tests for tenant A and B | NOT VERIFIED |
| T6 | Run two-tenant adversarial tests covering object ID guesses, RLS, storage, API, jobs, AI retrieval, caching and auditor writes | NOT STARTED |
| T7 | Verify tenant-aware Data/Card/Intelligence views in existing application and independent security review | NOT VERIFIED |

## PD ingestion must-work acceptance (PR #7)
- A **single** PDF upload must queue the same approved document version and preserve immutable original bytes and SHA-256; no second upload to switch views.
- BNM PDFs **BCM (26 pages), E-Money (77), RMiT (113), Technology Requirements for Payment Services Regulatees (76), ORR (366)** are test input editions registered in DEV staging; page counts require confirmation against actual file bytes and version.
- Every physical page MUST be processed; any blank/scan/OCR, truncated AI response, overlong line, missing batch, duplicate conflict or malformed output must be surfaced as FAILED or REVIEW REQUIRED, never marked as complete silently.
- Each numbered clause and subclause must retain verbatim PDF text and page references, explicit source S/G marker and version identity. Verify against independent inventory both ways: no omitted obligations, phantom clauses, incorrect attachments, tables or appendices.
- Tenant-scoped AI suggestions must be human-review drafts. Only confirmed clauses can enter final compliance conclusions. Reviewer identity must differ from uploader/action owner.
- Reload the app and navigate Data, Card and Intelligence views without reuploading; verify counts and links against the same approved document version.
- Run tests for two users, two tenants, revoked user, wrong-tenant object ID, long PDF limits, transport interruption, duplicate upload, partial failure and recovery; capture redacted evidence.

## Immediate checks performed
- Live DEV Supabase exists; historic migration inventory inspected; PR #7 is still draft and unmerged.
- Attempt to materialize three previously provided BNM original PDF files from Project library was unsuccessful (not authorized for raw bytes), so real PDF acceptance **cannot** be claimed.
- No tenant migration, production workflow or `main` release has been applied during this update.

## Release rule
Review with CODE + DB + workflow evidence. Release states: PASS, PASS WITH CONDITIONS, HOLD, NOT VERIFIED. Until all critical tenant isolation and PD ingestion tests pass, **HOLD** for client access and no merge to `main`.
