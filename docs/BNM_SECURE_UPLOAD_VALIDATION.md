# BNM secure upload validation

**Release gate — NOT VERIFIED.** This branch builds on draft PR #6 at `78fba19` and PR #7. Its 8 December deployment record describes the earlier export. This revision requires reconciled migrations 027–031, migration 032 and the matching workflow and UI. The operator runs the following steps in an isolated staging project. Record the exact Git SHA, migration history, n8n version, workflow revision and date with the results.

## Automated evidence

- Run `node --test tests/secure-regulatory.test.mjs` with Node 22 and Poppler's `pdftotext` on PATH. The test generates a real 366-page PDF, extracts it with Poppler, then runs the exported n8n Code nodes with controlled AI responses. It also exercises missing pages and batches, malformed/truncated responses, duplicate and conflicting identifiers, continuations, source-only S/G and lettered subclauses.
- On an empty disposable PostgreSQL 16 database, run the three commands in the final step of `.github/workflows/secure-regulatory.yml`. The bootstrap loads the relevant repository DDL and supplies a minimal Auth fixture. On a fully migrated disposable Supabase database, run only `psql -v ON_ERROR_STOP=1 -f tests/secure-regulatory.sql`. It rolls back its test rows. Assertions cover grants, ownership, atomic completion, duplicate uploads, checked library output, and independent review through the existing RPC.
- From `dashboard-react`, run `npm ci`, `npm run typecheck` and `node tests/integration-smoke.mjs` with Chromium installed. The signed-in shell uses mocked Storage, RPCs and webhook responses. It exercises a denied upload, a successful upload and navigation across the dashboard views.

## Prepare the staging copy

1. Check out the PR head. Use a separate Supabase project with migrations through 031, a private `noventra-compliance-files` bucket, and test users assigned Compliance Executive (maker), Compliance Manager (checker), and BU Maker. Apply `supabase/migrations/032_secure_regulatory_source_coverage.sql` through the staging project's migration runner. Verify 032 appears in migration history and run the SQL test above.
2. In a separate staging n8n instance, choose **Import from File** and select `n8n/workflows/Noventra_Secure_Upload_Intake_v1.json`. Open **Authenticated Secure Upload Webhook** and confirm POST, response via Respond to Webhook and zero pinned items. Use a staging-only path such as `bnm-acceptance-upload`. Keep the Hostinger workflow identified in PR #6 out of this exercise.
3. In the imported workflow replace the checked-in Supabase host in every URL, including the expression in **Download Regulatory File**. Set the staging publishable key on **Verify Supabase Session** and **Download Regulatory File**, retaining the incoming Authorization header. Map the Supabase RPC HTTP Header credential to the staging server credential, and the AI node to an approved staging OpenAI Bearer credential. Point the internal/evidence downstream webhook nodes at staging equivalents. Inspect the export for production hosts before execution. Limit access and execution retention since n8n execution data can include session headers and source text.
4. Activate only this staging workflow and copy its webhook URL. In a disposable local copy of `index.html`, set `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `UPLOAD_WEBHOOK_URL` and `AI_URL` to their staging values. Run `python3 -m http.server 5179 --bind 127.0.0.1` in the checkout and open `http://127.0.0.1:5179/`. Confirm the browser's network destinations and sign in as the maker. Keep environment-specific edits and credentials outside the PR.

## Validate the five originals

1. For BCM, E-Money, RMiT, TECHPSR and ORR, record title, version, byte SHA-256 (`sha256sum FILE.pdf`), page count (`pdfinfo FILE.pdf`) and an independent source inventory of clause and subclause identifiers, classifications, wording and physical PDF page spans. Include contents pages, appendices, lettered items and boundary continuations. Use authorized originals and keep the reconciliation sheet in the controlled evidence store.
2. For each PDF select **Regulatory Library → Add Policy Document**, enter its source metadata, then **Choose PDF** once. Record the job and n8n execution IDs. In the execution, verify session and claim, private download, SHA-256, extracted page array length and last physical page. Inspect batch item counts, AI finish reasons and final payload counts. For ORR confirm 366 extracted and processed pages against the actual edition. Record elapsed time and any rate limit, proxy or payload limit.
3. As a staging database operator, run the following read-only query with the captured job UUID. Compare the checksum with the original. Expect completed, equal physical and processed page counts and the linked document ID. Inspect the first-upload audit rows for the job registration, claim, document ingestion and job completion; verify the maker ID. Re-upload the same bytes as a new job and verify the same document ID, unchanged clause count and preserved review decisions.

   ```sql
   select j.id, j.status, d.id as document_id, d.checksum_sha256,
          d.metadata->>'page_count' as physical_pages,
          d.metadata->>'processed_page_count' as processed_pages,
          j.workflow_result->>'clauses_stored' as clauses
   from public.secure_upload_jobs j
   left join public.regulatory_documents d
     on d.id = (j.workflow_result->>'document_id')::uuid
   where j.id = '<job UUID>'::uuid;
   ```

4. Compare **every** extracted row with the independent inventory in both directions. Record omissions, spurious headings, wrong parents, wrong S/G, partial text and bad spans by PDF page. Compare text allowing parser whitespace differences. Confirm all newly stored candidates initially say `review_required`. Reload the library, select the document, search for the last subclause, and apply each S/G filter. Reopen the existing dashboard's Data, Card and Intelligence views and follow the Regulatory Library navigation. Compare counts under identical filters and record which view exposes each value.
5. Try **Review / correct S-G** as the uploader, then as the independent checker. Expect self-review denial, and a checker decision with reviewer ID, timestamp, rationale and audit record. As BU Maker verify the permitted library view and hidden upload action. Exercise registration with the BU Maker's normal signed-in staging session and verify denial. Confirm one user cannot check another user's upload job, and an expired session cannot claim a job. Record outcomes against the configured roles.

## Exercise failures and recovery

1. On staging submit a fresh PDF containing one image-only or blank page. Expect failure before the AI call, a failed job and zero new documents or clauses. For incomplete AI output, duplicate the staging workflow on a separate test path. Insert an Edit Fields node between AI and preparation, preserving item linking. With synthetic source input set `choices[0].message.content` to `{` or set `choices[0].finish_reason` to `length`. Run each fault separately. In a multi-batch run drop the last response using a Limit node. Expect a preparation error, the failure RPC and a non-success response. Compare database counts before and after each run.
2. In that test copy use a denied staging AI credential once. Confirm the job reports failure and storage, auth and AI errors cannot reach a successful ingestion. Revert the test-only changes. After a failed extraction correct the cause and register a fresh upload. While a large valid run is processing, close the browser tab, reopen the form under the same account and choose **Check status**. Confirm the completed job opens the same document after a lost webhook response.
3. Preserve redacted IDs, counts, mismatches, timings and checker decision with the commit SHA. Remove the temporary fault-injection workflow. Keep the release gate on HOLD for any mismatch or unresolved failure. A separate acceptance decision is required for merge or production rollout.

## Known limits

Page and line coverage can be checked mechanically. Whether the model called a header, table, continuation, or nested item correctly still requires reconciliation. The workflow copies parser text with normalized line boundaries. Scans need controlled OCR. A blank page, a text line longer than 10,000 characters, an unresolved parent, or conflicting duplicate wording stops ingestion. Subclause resolution supports a numbered parent and a lettered parent below it. The existing 25 MB upload limit applies. A checksum match with an older, differently ingested record requires reconciliation. Legacy fingerprints and old staging rows are not backfilled.

The workflow holds the final payload in memory and sends serial AI batches. Provider limits, n8n execution limits, and throughput on the five originals require staging measurement. If n8n terminates or the database is unavailable before the failure RPC can run, a claimed job can remain processing. Inspect the execution and persisted job before recovery. After confirming the execution has stopped and no document committed, an authorized staging operator can use the existing service-only completion RPC to mark it failed with the execution ID and reason. Retry from a fresh registration. There is no batch checkpoint or automatic OCR.
