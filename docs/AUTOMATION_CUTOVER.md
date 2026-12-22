# Reminder automation: switch-over from n8n (036 + 037)

Status: **not yet done.** `aegis-ai-test` still runs reminders through n8n. Every step below needs owner approval first.

## Before
1. PR #16 merged, independent review passed, Dev has 037 and its tests pass.
2. At least one active Head of Compliance, and one other user who can propose settings (Admin or Compliance Manager).
3. Every business unit with open actions has an active HOD and maker. Where one is missing, reminders go to the Head of Compliance with a note.

## Switch-over (same day, in this order)
1. Let the day's n8n reminder run finish, then **deactivate** the n8n Reminder workflow. 037 also removes its database access, so a workflow left on would fail and raise an alert rather than send duplicates.
2. Apply `036`, then `037`. Reminders the old engine already sent are recognised and not sent again for the same due date.
3. Press "Run now" (`run_automation_job_now_v1`) once and check the result: `status = succeeded`, `failed = 0`.
4. Check `get_automation_settings_v1`: both schedules present, `health.missed = false`.
5. Next day, confirm the scheduled run is in the run log.

## Rollback
Reminders and audit history are kept.
```sql
select cron.unschedule(jobid) from cron.job where jobname in ('noventra_reminder_cycle','noventra_automation_watchdog');
update public.escalation_rules set is_active = (name like 'Action %')
 where module_key='compliance' and entity_type='remediation_action';
```
Then re-create the three engine functions from `008` (functions only), grant EXECUTE on them to `service_role`, and reactivate the n8n workflow. Do **not** re-run the whole of `008` while 036/037 are in use: it switches the old rules back on.

## How reminders behave
| Stage | When | Who |
|---|---|---|
| Before due | Each configured day (default D-7). If a run is missed, the next run sends the nearest one | Owner; if none, the BU maker |
| Due date | On the day, or the next run after it | Owner; if none, the BU maker |
| Overdue repeat | Every N days (default 1), up to a maximum (default 5) | Owner; if none, the BU maker |
| HOD alert | From D-14, or at once if the action is created later than that | HOD |
| Overdue escalation | N days overdue (default 1) | HOD |
| Second escalation | N days (default 14) after the HOD escalation was sent | Head of Compliance |

An extension starts the sequence again for the new due date. If nobody can receive a reminder it is marked failed, shown in the alert panel and retried on the next run.
