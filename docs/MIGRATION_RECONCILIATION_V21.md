# v2.1 migration reconciliation

**Branch:** \`phase-21-uat-reconciliation\`  
**Gate:** HOLD until an isolated staging database applies and verifies the reconciled sequence.

## Evidence

The DEV Supabase project reports these applied migration names and timestamps:

| Applied version | Applied name | Repository source restored in this branch |
| --- | --- | --- |
| 20261204094522 | \`bnm_source_text_staging_027\` | \`027_bnm_source_text_staging.sql\` |
| 20261204102758 | \`bnm_source_archive_readonly_rpc_028\` | \`028_bnm_source_archive_readonly_rpc.sql\` |
| 20261204102958 | \`bnm_source_clause_candidate_index_029\` | \`029_bnm_source_clause_candidate_index.sql\` |
| 20261204103017 | \`bnm_source_clause_candidates_rpc_030\` | \`030_bnm_source_clause_candidates_rpc.sql\` |
| 20261204103142 | \`dashboard_verified_relationships_rpc_031\` | \`031_dashboard_verified_relationships_rpc.sql\` |

The source files were recovered from the trusted PR #4 branch and match the names recorded in DEV. No migration was applied, altered, rolled back or deleted in DEV during this work.

## Reconciled repository sequence

- \`027\`–\`031\` are the historical BNM source/archive/dashboard migrations already applied in DEV.
- PR #7 secure source-grounded ingestion (database part only) is now \`032_secure_regulatory_source_coverage.sql\`.
- PR #8 tenant metadata foundation is now \`033_tenant_foundation_staging.sql\`.

The rename is a repository lineage correction. It does not claim that either 032 or 033 has been applied to DEV. The migration runner must compare its ledger and hashes before applying them to a disposable staging project.

## Safety checks before any apply

1. Export the target migration ledger, table definitions, function definitions, trigger definitions and row counts.
2. Confirm the target already has the five historical migrations by name and checksum. If a name or checksum differs, stop and obtain an owner-approved recovery plan.
3. Apply 032 and 033 only to an isolated staging project. Run \`tests/secure-regulatory.sql\` and \`tests/tenant_foundation_default_deny.sql\` with \`ON_ERROR_STOP\`.
4. Run Supabase advisors and inspect grants, RLS, FORCE RLS, storage policies and security-definer functions.
5. Record the migration ledger and test output with the commit SHA. No production or DEV apply is authorized by this branch.

## Compatibility correction

The reconciled 032 migration preserves legacy callers of \`ingest_regulatory_document_v1\`. Secure uploads set the maker actor from the claimed upload job. Legacy server-side ingestion continues with a null actor instead of dereferencing an unassigned secure-upload row. Secure rows remain \`review_required\` and retain the uploader for independent checker enforcement.

## Dev verification (22 Dec 2026)

Isolated Dev project `noventra-dev` (ref `voqqwowlkxpokbhjpfsv`, ap-southeast-1), empty before the run, synthetic data only. `aegis-ai-test` was not touched.

- Migrations 001–033 applied in order under the live ledger names. 33 recorded, 45 public tables, RLS on all, 0 anon-executable SECURITY DEFINER functions.
- `006` failed as originally committed (`as $` on line 11, syntax error). Fixed in PR #12 (NOV-040); this branch carries the fix.
- `tests/tenant_foundation_default_deny.sql`: PASS. `tests/secure-regulatory.sql`: PASS (all rows rolled back). `tests/migration_lineage.test.mjs`: 3/3 PASS.
- Supabase advisors: no ERROR items. Expected INFO/WARN only (RLS without policies by design; permission-checked SECURITY DEFINER wrappers callable by `authenticated`). Follow-ups: `auth_rls_initplan` on `secure_upload_jobs`, 37 unindexed foreign keys.

## Set aside (n8n freeze, DEC-038 / DEC-039)

Not included here and kept on the PR #7 branch (`fix-bnm-source-coverage`) for reference only: the updated n8n `Noventra_Secure_Upload_Intake_v1.json`, its test `tests/secure-regulatory.test.mjs`, the `index.html` upload changes and matching `dashboard-react/tests/integration-smoke.mjs`, and the PR #7 n8n-related docs. Regulatory ingestion moves to the worker pipeline (DEC-039). The database side (032) is kept because it secures the upload job and reviewer checks for any caller.

## Dev/Live alignment (22 Dec 2026, owner approved)

- 032 and 033 applied to `aegis-ai-test` (Live/Staging). 033 creates empty, default-deny tenant tables; no legacy row is mapped.
- `034_explicit_function_grants.sql` and `035_explicit_table_grants.sql` record Live's function and table grants explicitly. Live had been hardened outside migrations; a fresh project got Supabase default grants instead (row-level security still blocked reads). Both are no-ops on Live.
- Result: Dev and Live produce the same schema fingerprint (functions, views, triggers, policies, grants, RLS, columns, indexes, constraints, buckets, extensions; 1,439 items) and both record migrations 027–035.
- Live tidy-up: 7 stale `processing` upload jobs marked failed (NOV-039); 5 workflow errors acknowledged. Audit log untouched (append-only).
- Follow-up: leftover service_role TRUNCATE/TRIGGER/REFERENCES grants (both environments); 37 unindexed foreign keys; `auth_rls_initplan` on `secure_upload_jobs`.
