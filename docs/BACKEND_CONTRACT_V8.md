# Backend contract: remediation, CET and Control Issues (flow v8)

For the frontend. Migrations 038 and 039. **Check the status in `supabase/README.md` before calling these on an environment.**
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

## Not built yet
Reminders and escalation for CET and issues; issues verified by Risk (needs a Risk role); accepting a risk; senior officer map; BNM submission record; applicability by unit; report export; audit log feed.
The older `cet_assessments` tests and `get_phase3_7_workspace_v1` stay available until the new screens replace them.
