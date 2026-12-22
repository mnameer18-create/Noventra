-- After the rollback file: old engine works for the server key, repeats nothing already sent, and settings cannot restart the new one.
do $$ declare r jsonb; begin
  if (select count(*) from public.escalation_rules where is_active and entity_type='remediation_action') <> 6 or exists (select 1 from cron.job where jobname like 'noventra%')
     or exists (select 1 from public.role_permissions where permission='settings_approve') then raise exception 'rollback incomplete'; end if;
  set local role service_role; r := public.run_reminder_cycle_v1('2027-04-04'); reset role;
  if exists (select 1 from public.reminders m join public.escalation_rules e on e.id=m.escalation_rule_id where m.stage is null and e.name not in ('Action overdue management escalation','Action overdue Compliance escalation'))
    then raise exception 'rollback repeated reminders: %', r; end if;
end $$;
