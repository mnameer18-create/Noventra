-- After 036 + 037: nothing already sent is sent again, and later steps follow on from the old engine's history.
do $$ declare r jsonb; v text; d date; begin
  r := public.run_reminder_cycle_v1('2027-03-21');
  select string_agg(a.action_title||':'||m.stage, ' ' order by a.action_title, m.stage) into v from public.reminders m join public.remediation_actions a on a.id=m.entity_id where m.metadata->>'engine_version'='automation-a-v2';
  if v is distinct from 'upcoming:hod_pre' then raise exception 'same-day duplicates after upgrade: %', v; end if;  -- only the HOD alert the old engine did not have
  for d in select generate_series('2027-03-22'::date,'2027-04-03','1 day')::date loop perform public.run_reminder_cycle_v1(d); end loop;
  if exists (select 1 from public.reminders m join public.remediation_actions a on a.id=m.entity_id where a.action_title='overdue' and m.stage='hoc_overdue') then raise exception 'Head of Compliance too early'; end if;
  perform public.run_reminder_cycle_v1('2027-04-04');
  if not exists (select 1 from public.reminders m join public.remediation_actions a on a.id=m.entity_id where a.action_title='overdue' and m.stage='hoc_overdue' and m.status='sent') then raise exception 'old HOD escalation not recognised'; end if;
end $$;
-- Two repeat reminders for one action on one day (due date changed, job run again): the rollback must cope.
insert into public.reminders(entity_type,entity_id,reminder_type,channel,scheduled_for,status,escalation_level,payload,escalation_rule_id,
  recipient_type,repeat_number,dedupe_key,metadata,stage,due_date,days_to_due,as_of_date,sent_for_date)
select entity_type,entity_id,reminder_type,channel,scheduled_for,status,escalation_level,payload,escalation_rule_id,
  recipient_type,repeat_number,dedupe_key||':copy',metadata,stage,due_date-1,days_to_due-1,as_of_date,sent_for_date
from public.reminders where stage='owner_repeat' and status='sent' and metadata->>'engine_version'='automation-a-v2' limit 1;
do $$ begin if not exists (select 1 from public.reminders where dedupe_key like '%:copy') then raise exception 'setup: no repeat reminder to copy'; end if; end $$;
