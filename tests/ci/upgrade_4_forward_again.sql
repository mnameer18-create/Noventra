do $$ declare r jsonb; n int; begin
  select count(*) into n from public.reminders; r := public.run_reminder_cycle_v1('2027-04-04');
  if not (r->>'ok')::boolean or (select count(*) from public.reminders) <> n then raise exception 're-applying 037 repeated reminders: %', r; end if;
  if not exists (select 1 from public.role_permissions where role='head_compliance' and permission='settings_approve') or (select count(*) from cron.job where jobname like 'noventra%') <> 2 then raise exception 're-apply incomplete'; end if;
end $$;
