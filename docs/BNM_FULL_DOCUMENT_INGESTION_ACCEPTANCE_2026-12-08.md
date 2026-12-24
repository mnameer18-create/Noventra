# BNM PDF full-document ingestion — implementation and acceptance
Status: **LIVE DEPLOYED FOR ACCEPTANCE; NOT ACCEPTED / HOLD** (8 December 2026)

## User requirement
A single uploaded BNM Policy Document must be read in full, converted into traceable numbered clauses with explicit S/G classifications, and made available to the existing Regulatory Library and dashboard perspectives without a second upload.

## Change in this branch
The existing `Noventra_Secure_Upload_Intake_v1.json` export now processes PDF pages in batches rather than sending the entire document to one LLM request.
- Preserve PDF page numbers; halt on missing pages or empty text pages (OCR/review required).
- Form bounded page batches with one-page overlap to support cross-page clauses.
- Make one AI extraction request per batch, parse **every** response and reject missing/malformed responses.
- Validate extracted clause page references against the associated batch.
- Dedupe candidates by clause number, retaining the longest visible text candidate.
- Ensure all PDF pages were included in the extraction requests.
- Keep all new clauses in **review_required** state; no automated gap conclusion or assertion of verified source truth.
- Do not send expiring private Supabase signed URLs as permanent source links.

## Limitations / required follow-up
- GitHub commits do not deploy n8n. The PR #6 workflow is now published in Hostinger n8n 2.48.4 under workflow ID `bqjABjPq5uqU4YGl` for acceptance testing. Its shared Supabase and OpenAI credential mappings were selected in the Hostinger UI; no credential values or IDs are stored in GitHub. The prior published workflow was unpublished to release the conflicting `noventra-secure-upload-intake-v1` production webhook path.
- This is *processing coverage*, NOT proof of exhaustive clause extraction. Reconcile paragraph counts, source layouts, tables and appendices against the PDF; cross-page splitting can still produce partial or repeated clauses.
- PDF pages with no text require secure OCR or an explicit review path, not silent success.
- Existing staging documents (BCM, E-Money, RMiT, TECHPSR, ORR) remain unverified and are not automatically promoted to the authoritative Regulatory Library. One existing library record is mislabeled RMiT while referencing an E-Money filename; fix via audited approved workflow before client use.
- Existing metadata checksum is a legacy noncryptographic fingerprint; implement real SHA-256 in the controlled upload pipeline before treating it as evidence of file integrity.
- The batch pipeline currently assembles a final payload before calling `ingest_regulatory_document_v1`; large payload database limits, workflow timeouts, high-volume processing and rate limits need real tests.
- If n8n executes one item per AI request, verify its per-item output and error behavior; never mark a partly completed job successful.
- Client-facing Data/Card/Intelligence views must show unverified source status and use authoritative promoted clauses only for actual assessment conclusions.
- Secure-upload failures must be surfaced as failed jobs rather than left processing indefinitely; G4 security and maker/checker acceptance remain required.

## Tests run
Static checks: workflow JSON parsed; modified three Code node JS blocks compiled; all connection targets resolved. Live Hostinger deployment is published, but the five original BNM PDFs have not yet been submitted through the app, so there is no live ingestion, clause, error-path, or dashboard acceptance result yet.

## Acceptance cases
1. Upload each of five existing BNM PD types through the authenticated Noventra app (including ORR, 366 pages).
2. Original PDF persists privately; every page is indexed, with explicit OCR flags where required.
3. Exact clause and subclause source wording, page references, S/G marker, tables and appendices validated against originals, with maker/checker sign-off.
4. Reopen Regulatory Library without reuploading; consistent Data/Card/Intelligence results; distinguish candidates vs verified obligations.
5. Incomplete parsing, API errors, rate limiting, and retry/resume paths produce accurate error/status and do not silently publish incomplete clauses.
6. Verify role and organisation isolation; no unauthorized document access; no source PDF or secrets in GitHub.

## Offline and live deployment status (8 December 2026)
- Synthetically modeled 366 PDF pages with realistic bounded text lengths: split into **27 batches**, every page included, overlaps on boundary, maximum batch length 10,513 characters.
- Synthetically modeled 12 PDF pages with six AI batch responses: generated six distinct candidates; all candidates retained `review_required` status; private source storage path preserved.
- Negative test removing one AI batch response **correctly rejected** completion.
- These checks exercise workflow Code node logic with mock input. They do **not** test actual PDFs, live credentials, AI response quality, client database integration, full extraction, error/retry handling, or maker-checker/security acceptance.
- On 8 December, the updated workflow was published to Hostinger n8n 2.48.4 for acceptance testing. The old published intake was unpublished because it held the same webhook path; the new workflow now owns that path. GitHub PR #6 remains open/draft and unmerged; `main` was not changed.
- The authenticated Noventra app loads its live Regulatory Library and dashboard. The five original PDFs remain in the user's Library, while the five `bnm_source_documents` entries in Supabase are staging/unverified and the originals are not stored in private Supabase storage.
- Actual PDF upload testing is **pending**: the browser could not use workspace-materialized PDF paths in its file picker, and browser download access to Library files was blocked by its download permission gate. The user has browser control to upload the five originals through the Regulatory Library. Do not mark acceptance PASS or merge until uploads, page coverage, clauses, dashboard/library integration, error handling, and maker-checker/security review have been verified.