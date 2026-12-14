# v2.1 staging evidence

**Status: NOT VERIFIED / BLOCKED.**

The repository and automated fixtures are ready for an isolated UAT deployment. The only connected Supabase project is \`aegis-ai-test\` (\`ekndgnhiivfoczewmgpz\`) in \`ap-northeast-1\`. It is the DEV project and was not modified during this work.

On 14 December 2026, creation of a Supabase development branch named \`v21-uat-staging\` was attempted through the connected Supabase integration. Supabase returned \`PaymentRequiredException: Branching is supported only on the Pro plan or above\`. No branch, migration, workflow, storage policy or production record was changed.

## What was verified without a hosted staging target

- DEV migration ledger 027–031 was read without mutation and matched the five restored migration files.
- The reconciled 032 and 033 migrations passed isolated PostgreSQL/PGlite fixtures.
- Secure ingestion regression tests passed seven source-line cases, including a 366-page stress fixture.
- Tenant foundation default-deny, FORCE RLS and immutable-settings tests passed in the isolated fixture.
- Dashboard typecheck passed.

## Required owner action

Provision a separate Supabase project or enable a paid development branch, then create a separate n8n workspace/credential set. Apply only the reconciled migrations through the staging migration runner. Record the project ref, migration ledger, storage policies, n8n workflow revision, test user IDs (redacted), and CI/test output here before UAT. Do not use \`aegis-ai-test\` as the v2.1 UAT target.
