# Noventra Compliance v2.1 UAT readiness

**Release recommendation: HOLD / NOT VERIFIED.**  
**Scope:** controlled internal UAT in an isolated staging environment.  
**Branch:** \`phase-21-uat-reconciliation\`.

This report separates code and automated evidence from live acceptance. A requirement is not PASS because a mock, static build or historical test exists.

| Requirement | Status | Evidence | Outstanding defect or acceptance |
| --- | --- | --- | --- |
| Migration 027–031 lineage is represented in the repository | PASS | Recovered trusted files and live migration ledger recorded in \`docs/MIGRATION_RECONCILIATION_V21.md\` | Target checksum comparison and isolated apply still required |
| PR #7 whole-document BNM extraction | NOT VERIFIED | Seven automated source-line tests, including 366-page fixture | Run BCM 26, E-Money 77, RMiT 113, Technology Requirements 76 and ORR 366 from authorized bytes |
| Exact clause/subclause text, S/G and page references | NOT VERIFIED | Parser rejects gaps, malformed output, conflicts and unaccounted lines | Independent two-way source inventory and table/appendix review required |
| Ingestion failure, retry and duplicate behavior | PASS (automated) / NOT VERIFIED (live) | Failure-path, duplicate and transport-loss tests exist | Exercise real n8n timeout, rate limit, malformed output and recovery |
| Regulatory Library reload without reupload | NOT VERIFIED | Existing RPC and browser integration path are wired | Verify on real staging records and all three views |
| Data/Card/Intelligence relationship consistency | NOT VERIFIED | Relationship RPC uses persisted foreign keys | Compare records and denominators across views with real approved versions |
| Tenant metadata default deny | PASS (code) / NOT VERIFIED (staging) | \`033_tenant_foundation_staging.sql\` and default-deny SQL test | Apply only after ownership plan and verify FORCE RLS in staging |
| Tenant isolation for existing compliance rows | NOT VERIFIED | No \`tenant_id\` mapping exists for legacy core entities | Add approved ownership/quarantine plan, tenant columns and same-tenant checks |
| Tenant isolation for Storage, workflows, AI and audit | NOT VERIFIED | PR #8 foundation does not yet bind these systems to a tenant | Implement and adversarially test wrong-tenant object IDs, retrieval, jobs, cache and audit |
| Maker-checker-approver and no self-approval | PASS (existing controls) / NOT VERIFIED (v2.1 path) | Existing triggers and review RPCs, plus secure-upload checker trigger | Test Action Owner, HOD, Compliance Officer and Head of Compliance across two tenants |
| Evidence formats and rejection comments | NOT VERIFIED | Existing upload and review paths are present | Test PDF/DOC/DOCX/PNG/JPEG, substantive comments and preservation of prior attempts |
| Configurable remediation dates and 14-day HOD escalation | NOT VERIFIED | Existing reminder engine and date controls are present | Run a date-boundary test and verify the HOD notification/audit event |
| CET schedule and failed-test issue creation | NOT VERIFIED | Existing CET structures and workflow are present | Run scheduled and ad hoc tests, failed result, root cause, preventive action and independent review |
| Immutable audit history and retention | PASS (code) / NOT VERIFIED (operations) | Append-only trigger is present | Run tamper attempt, retention, backup/restore and independent audit review |
| Internal UAT environment isolation | NOT VERIFIED | DEV is the only known Supabase project and is not suitable as client UAT | Provision separate staging Supabase and n8n with separate credentials |

Supabase advisors on DEV reported no health lints. Security advisors reported 40 RLS-enabled tables without policies, including the BNM staging tables and core compliance tables. The current design relies on revoked browser table grants and controlled security-definer RPCs, so this is not treated as proof of exposure. It is a required tenant-isolation review item before shared UAT.

## Defect register

| ID | Severity | Defect | Disposition |
| --- | --- | --- | --- |
| V21-001 | Critical | DEV migration ledger 027–031 was absent from \`main\`; PR #7 and PR #8 reused numbers 027/032 | Corrected in this branch at repository level. Live apply remains blocked until ledger/hash comparison |
| V21-002 | Critical | Existing compliance rows, storage objects, workflows, AI records and audit events have no tenant ownership boundary | Open. Required before shared multi-tenant UAT |
| V21-003 | High | Five BNM source PDFs have zero \`source_pdf_stored=true\` in DEV and no independently reconciled full-document run | Open. Controlled staging upload required |
| V21-004 | High | Four secure upload jobs are currently \`processing\` in DEV | Open. Investigate n8n executions and mark failed only through the service-only completion path after confirming no committed document |
| V21-005 | High | The deployed DEV function inventory does not include PR #7's status RPC or checker trigger | Open. Do not infer PR #7 deployment from repository CI |
| V21-006 | Medium | Legacy BNM staging APIs are role-gated but their tables have no row policies or tenant scope | Open. Keep staging-only and controlled-RPC access until tenant mapping is implemented |

## UAT acceptance cases

1. Upload each authorized BNM PDF once. Record source SHA-256, physical page count, job ID, n8n execution ID, document/version ID and final clause count.
2. Compare every extracted clause and subclause against the PDF in both directions, including tables, appendices, footnotes, cross-page continuations and explicit S/G markers.
3. Reload the app and inspect Data, Card and Intelligence views without uploading again. Reconcile counts and links to the same document/version.
4. Repeat with duplicate bytes and a new version. Verify idempotency, version separation, preserved audit and no duplicate obligations.
5. Inject missing batch, truncated AI response, empty page, provider timeout and transport interruption. Verify failed or review-required status and recovery without a false completion.
6. Use maker, checker, approver, Auditor, BU Maker and revoked users. Verify wrong-tenant IDs, wrong-BU actions, self-approval and Auditor mutation are denied.
7. Submit accepted and rejected evidence in all allowed formats. Verify rejection comments, prior-attempt retention, owner return and audit.
8. Set remediation dates around the 14-day boundary. Verify recurring reminders and HOD escalation.
9. Run scheduled and ad hoc CET cases, including failed tests and issue creation. Verify independent review and audit.
10. Attempt direct table, storage, audit and configuration writes. Verify default deny, immutable settings and append-only audit.

## Release decision

The code and automated regression evidence support a controlled staging build. The release is **HOLD** for internal UAT until V21-001 through V21-006 are dispositioned, the tenant boundary is implemented for existing data and every acceptance case has redacted evidence. No merge to \`main\`, production n8n deployment or production data mutation is authorized by this report.
