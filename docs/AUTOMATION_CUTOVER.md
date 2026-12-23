# Reminder automation: switch-over from n8n (036 + 037)

Status: **done on Live on 23 Dec 2026** (owner approved). The database sends the reminders, daily at 09:00 Malaysian time. n8n can no longer send them, because 037 removed its access; the n8n Reminder workflow still has to be switched off so that it does not fail every day.

## Before
1. PR #16 merged, independent review passed, Dev has 037 and its tests pass.
2. At least one active Head of Compliance, and one other user who can propose settings (Admin or Compliance Manager).
3. Every business unit with open actions has an active HOD and maker. Where one is missing, reminders go to the Head of Compliance with a note.

## Switch-over (same day, in this order)
1. Let the day's n8n reminder run finish, then **deactivate** the n8n Reminder workflow. 037 also removes its database access, so a workflow left on by mistake fails instead of sending duplicates (check first that its error workflow is set, so the failure is seen).
2. Apply `036`, then `037`, straight after each other. Never re-run `036` or `008` alone afterwards. Reminders the old engine already sent are recognised and not sent again for the same due date.
3. In the Supabase SQL editor, run it once: `select public.automation_run_job('reminder_cycle','manual',null);` Expect `"status": "succeeded"` and `"failed": 0`. (The app's "Run now" button comes with the Settings screen.)
4. Check the schedule: `select public.automation_health();` (expect `"missed": false`) and `select jobname, schedule, active from cron.job;` (expect two Noventra jobs).
5. Next day, confirm the scheduled run is in the run log.

## Rollback
1. Run the whole of `supabase/rollback/036_037_restore_n8n_reminders.sql` in the SQL editor. It is one transaction: all of it applies or none.
2. Switch the n8n Reminder workflow back on.

Reminders, settings history, the run log and the audit log are kept. Reminders already sent are not repeated; the old engine may add its own Compliance (3 days overdue) and Management (7 days) escalations. Settings cannot be changed while rolled back, because approving one would restart the new engine. To go forward again, switch n8n off and apply `037` again.

## How reminders behave
| Stage | When | Who |
|---|---|---|
| Before due | Each configured day (default D-7). If a run is missed, the next run sends the nearest one | Owner; if none, the BU maker |
| Due date | On the day, or the next run after it | Owner; if none, the BU maker |
| Overdue repeat | Every N days (default 1), up to a maximum (default 5) | Owner; if none, the BU maker |
| HOD alert | From D-14, or at once if the action is created later than that | HOD |
| Overdue escalation | N days overdue (default 1) | HOD |
| Second escalation | N days (default 14) after the HOD escalation was sent | Head of Compliance |

An extension starts the sequence again for the new due date. If nobody can receive a reminder it is marked failed, shown in the alert panel and retried on the next run. After a gap, only the newest waiting reminder per action and audience is sent.
