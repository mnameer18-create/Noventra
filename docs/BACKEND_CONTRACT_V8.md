# Backend contract: remediation, CET and Control Issues (flow v8)

For the frontend. Migrations 038 to 044. **Check the status in `supabase/README.md` before calling these on an environment.**
Show an action only when it appears in `available_actions`. The database checks every rule again. Show its error message as it is.

## Files (PDF only)
1. Upload to bucket `noventra-compliance-files`, path `<user id>/evidence/<unique name>.pdf`, `contentType: 'application/pdf'`.
2. Pass `p_file: { storage_path, file_name }` to the submit call. No `register_secure_upload_v1` and no n8n call for these screens.
3. Reviewers open a file with `storage.from(bucket).createSignedUrl(file.storage_path, 300)`.
A submitted file cannot be deleted or used twice. The older upload for evidence (`register_secure_upload_v1` with module `evidence`), one-step approval and closure calls are refused once 038 is applied.

## Remediation
Read: `get_remediation_workflow_v1(p_action_id = null)` returns `counts` (true totals for the user's scope) and `actions` (up to 200), each with `waiting_for`, `submissions[]`, `extensions[]`, `trail[]`, `available_actions[]`.

| available_actions | Call |
|---|---|
| submit_response | `submit_remediation_response_v1(p_action_id, p_response_type 'remediated'/'claimed_compliant', p_note, p_file)` |
| hod_review | `review_remediation_hod_v1(p_submission_id, p_decision 'verified'/'returned', p_comment)` |
| compliance_review | `review_remediation_compliance_v1(p_submission_id, p_decision 'rejected'/'verified'/'verified_cet', p_comment, p_cet_frequency, p_cet_first_due)`. Frequency (`monthly`, `quarterly`, `half_yearly`, `yearly`) only with `verified_cet`; first due date is optional and at most one cycle ahead |
| request_extension | `request_remediation_extension_live_v1(p_action_id, p_requested_due_date, p_reason)`; show the warning when `past_effective_date` is true, and "PD effective date not recorded" when it is null. BU roles only. At most 3 years ahead |
| withdraw_extension | `withdraw_remediation_extension_v1(p_extension_id, p_comment)` |
| return_old_evidence | for each item in `old_evidence`: `review_remediation_evidence_live_v1(p_evidence_id, 'rejected', p_comment)` |
| extension_review | `review_remediation_extension_live_v1(p_extension_id, p_decision 'approved'/'rejected', p_comment)`; steps: `hod`, `compliance`, `head_compliance` |

## CET cycle
Read: `get_cet_cycle_workspace_v1()` returns `counts` and `schedules[]`, each with the current test, the last 12 `tests[]`, `open_issue_ref`, `available_actions[]`.

| available_actions | Call |
|---|---|
| submit_evidence | `submit_cet_evidence_v1(p_test_id, p_note, p_file)`; offered from 30 days before the due date |
| review_test | `review_cet_test_v1(p_test_id, p_decision 'pass'/'fail', p_comment, p_severity)`; fail needs a comment and a severity, and creates the control issue. `'return'` works only when the file has gone missing |
| set_frequency | `set_cet_frequency_v1(p_schedule_id, p_frequency, p_reason)`; a more frequent setting moves the waiting test forward (`due_date_moved_to`) |
| request_retirement / review_retirement | `request_cet_retirement_v1(p_schedule_id, p_reason)` / `review_cet_retirement_v1(p_schedule_id, p_decision 'approved'/'rejected', p_comment)` |
| withdraw_retirement | `withdraw_cet_retirement_v1(p_schedule_id, p_comment)` |

## Control Issues
Read: `get_control_issues_v1()` returns `counts` and `issues[]` (`issue_ref` such as CIM-0001, `trail[]`, `available_actions[]`).

| available_actions | Call |
|---|---|
| open_issue | `open_control_issue_v1(p_issue_id, p_root_cause, p_corrective_action, p_due_date)` |
| change_plan | same call as open_issue, while the issue is open |
| submit_fix | `submit_control_issue_fix_v1(p_issue_id, p_note, p_file)` |
| hod_review | `review_control_issue_hod_v1(p_issue_id, p_decision 'verified'/'returned', p_comment)` |
| compliance_review | `review_control_issue_compliance_v1(p_issue_id, p_decision 'closed'/'rejected', p_comment, p_retest_due)`; closing creates the retest, 14 days later unless a date is given (at most 90 days) |

Returning, rejecting or failing always needs a comment.

## Document dates (040)
The system reads the effective date from the document text when clauses are saved. No typing box as the normal route.
Read: `get_regulatory_library_v2` now also returns per document `effective_date_status`, `effective_date_confirmed_at` and `effective_dates_found[]` (`kind` 'effective'/'paragraph_effective'/'unclear', `paragraph`, `date`, `clause_number`, `page`, `text`).

| effective_date_status | Show |
|---|---|
| detected | the date, "Read from the document, please confirm", with the source sentence and page |
| entered | the date, "Entered at upload, please confirm" |
| check | the date (or "No date yet"), "Please check", with every sentence found: the document states a different date, more than one, or one the system could not read with certainty (`unclear`, no date) |
| not_stated | "Not stated in the document" |
| confirmed | the date (or "None stated") and "Confirmed" |
| not_checked | "Not read yet" |

Show each `paragraph_effective` date as its own line, for example "Paragraph 9.48: 19 Dec 2025".
Confirm or correct (needs permission `clause_review`): `confirm_document_effective_date_v1(p_document_id, p_effective_date, p_comment)`. A comment is required when the date changes or the status is `check`. Send null when the document states none.
The issue date is not read yet: it is on the cover page, which is not stored.

## Dashboard overview (042)
`get_compliance_overview_v1(p_business_unit_id = null)`, permission `page:home`. Counts cover all records.

| Part | Use |
|---|---|
| posture_by_document[] | one row per policy document, latest assessment; the five outcomes add up to `total`. Not changed by the unit filter: say so on the chart |
| open_actions_by_unit[] | open actions by severity per unit; the severities and `not_rated` add up to `total`; `overdue` overlaps, do not stack it |
| open_actions_by_requirement | standard, guidance, not_tagged |
| waiting_for[] | who acts next: bu, hod, compliance, head_compliance. CET tests count from 30 days before the due date (retests always). A control with a retirement request counts there and also under BU if its test is due |
| overdue_by_level | not_escalated + hod + head_compliance = total; also remediation + cet + issues = total |
| cet_by_month[] | last 12 months, passed and failed |
| cet, issues, extensions, documents | single figures; they overlap, so show them as numbers, not as parts of a whole |

## Reminders for CET and issues (041)
They arrive in the same `reminders.queue` of `get_phase3_7_workspace_v1`, with new fields `entity_type` ('remediation_action', 'cet_test', 'control_issue'), `entity_id`, `stage`. `action_id` is empty for CET and issues. Show `action_title` and `message` as they are.
Nothing is chased while it is under review by the HOD or Compliance (remediation, CET and issues). When it is returned, a new round of reminders starts for the same due date.
Settings: `reminders.cet` and `reminders.control_issue` appear in `get_automation_settings_v1` with the same propose and approve steps.

## Adding a document and assessing without AI (046)
- `register_secure_upload_v1` then `import_regulatory_document_v1(p_job_id, p_payload)`: `title`, `source_org`, `page_count`, `checksum_sha256`, `clauses[]` (`clause_number`, `section_title`, `requirement_text`, `page_start`, `page_end`, `classification`), optional `document_code`, `version_label`, `effective_date`. Returns `document_id`, `clauses_stored`, `duplicate`.
- `confirm_regulatory_clauses_v1(p_clause_ids, p_applicability, p_reason)`: up to 200 at once; reason needed for `not_applicable`; not by the person who added the document.
- `create_manual_gap_assessment_v1(p_document_id, p_business_unit_id, p_title, p_scope)`: one line per confirmed clause that applies, status `to_assess`.
- `record_gap_assessment_v1(p_finding_id, p_outcome, p_existing_control, p_gap_description, p_rationale)`: moves it to `pending_review`. `review_gap_finding_v2` by a different person makes it the decision.

## Not built yet
Issues verified by Risk (needs a Risk role); accepting a risk; senior officer map; BNM submission record; applicability by unit; report export; audit log feed.
The older `cet_assessments` tests and `get_phase3_7_workspace_v1` stay available until the new screens replace them.
