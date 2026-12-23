# Noventra test users and access (23 Dec 2026)

Passwords are held by the owner only. They are never stored in this repository or shared in chat.

| Login (email) | Role | Business Unit | Main work |
|---|---|---|---|
| abc+nov-admin@gmail.com | System Administrator | | Users, client setup, Business Units, audit log. No compliance decisions |
| abc+nov-hoc@gmail.com | Head of Compliance | | Final approval of extensions and CET retirement, approves settings, covers a missing HOD |
| abc+nov-mgr@gmail.com | Compliance Manager | | Verifies responses, sets CET, second step of extensions, reopens decisions |
| abc+nov-exec@gmail.com | Compliance Executive | | Adds policy documents, fills in assessments, creates actions, reviews CET |
| abc+nov-exec2@gmail.com | Compliance Executive | | Second person for clauses and assessments |
| abc+nov-hops@gmail.com | Head of Operations | Operations | HOD check for Operations |
| abc+nov-opsmaker@gmail.com | Operations Maker | Operations | Responds with evidence, asks for extensions |
| abc+nov-hcc@gmail.com | Head of Customer Care | Customer Care | HOD check for Customer Care |
| abc+nov-ccmaker@gmail.com | Customer Care Maker | Customer Care | Responds with evidence, asks for extensions |

`test@compliance.com` and `phase10.qa…@noventra.test` have no role and see "No role assigned".

## Rules the database enforces regardless of the app
- Every function checks the role's permission first.
- BU owners and HODs have a Dashboard, Remediation, CET, Issues and Reminders. They have no Library (since migration 049).
- Business Unit users only see their own unit's dashboard figures, actions, tests, issues and reminders.
- Two people are always needed: the person who added a document cannot confirm it, and nobody can approve their own assessment, response, extension or test.
- Decisions, role changes and settings are recorded in the audit log.
