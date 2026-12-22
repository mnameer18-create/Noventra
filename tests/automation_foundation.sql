-- Automation A foundation (036). Run on an isolated, migrated database. Everything rolls back.
begin;
do $$
declare
  maker uuid := gen_random_uuid(); checker uuid := gen_random_uuid(); bu uuid := gen_random_uuid();
  t date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
  doc uuid; cl uuid; ga uuid; fi uuid; ops uuid; r jsonb; pid uuid; n int; c text;
begin
  -- 1. Browser roles: no table access, no anonymous RPC access
  if has_table_privilege('anon','public.automation_settings','SELECT') or has_table_privilege('authenticated','public.automation_settings','SELECT')
     or has_table_privilege('authenticated','public.automation_job_runs','SELECT') then raise exception 'T1 direct table access'; end if;
  if has_function_privilege('anon','public.get_automation_settings_v1()','EXECUTE')
     or has_function_privilege('authenticated','public.automation_run_job(text,text,uuid)','EXECUTE')
     or has_function_privilege('authenticated','public.sync_automation_schedule()','EXECUTE') then raise exception 'T1 function exposure'; end if;

  -- 2. Defaults applied: rules generated from settings, legacy rules switched off, schedule registered
  select count(*) into n from public.escalation_rules where module_key='compliance' and entity_type='remediation_action' and is_active;
  if n <> 6 then raise exception 'T2 expected 6 active rules, got %', n; end if;
  if exists (select 1 from public.escalation_rules where is_active and name like 'Action overdue%') then raise exception 'T2 legacy rule still active'; end if;
  select schedule into c from cron.job where jobname='noventra_reminder_cycle';
  if c is distinct from '0 1 * * *' then raise exception 'T2 schedule %', c; end if;

  insert into auth.users(id) values (maker),(checker),(bu);
  select id into ops from public.business_units where code='OPS';
  insert into public.user_roles(user_id,role,business_unit_id) values (maker,'compliance_manager',null),(checker,'head_compliance',null),(bu,'bu_maker',ops);

  -- 3. Permissions and validation
  perform set_config('request.jwt.claim.sub', bu::text, true);
  begin perform public.get_automation_settings_v1(); raise exception 'T3 bu_maker read settings';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', maker::text, true);
  begin perform public.propose_automation_setting_v1('reminders.remediation','{"owner_reminder_days_before_due":[7]}','x'); raise exception 'T3 missing fields accepted';
  exception when raise_exception then if sqlerrm not like 'Field % is required' then raise; end if; end;
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":25,"run_minute":0}','x'); raise exception 'T3 out of range accepted';
  exception when raise_exception then if sqlerrm not like '%whole number from 0 to 23%' then raise; end if; end;
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":0,"x":1}','x'); raise exception 'T3 unknown field accepted';
  exception when raise_exception then if sqlerrm not like '%unknown field%' then raise; end if; end;
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":0}','  '); raise exception 'T3 empty reason accepted';
  exception when raise_exception then if sqlerrm not like 'A reason%' then raise; end if; end;

  -- 4. Maker-checker
  r := public.propose_automation_setting_v1('reminders.remediation',
    '{"owner_reminder_days_before_due":[7,3,0],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":2,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_hours":24,"owner_repeat_max":0}',
    'Test: add D-3 reminder, HOD after 2 days, no repeats');
  pid := (r->>'id')::uuid;
  begin perform public.propose_automation_setting_v1('reminders.remediation','{"owner_reminder_days_before_due":[1],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":2,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_hours":24,"owner_repeat_max":0}','second');
    raise exception 'T4 second pending accepted';
  exception when raise_exception then if sqlerrm not like '%already waiting%' then raise; end if; end;
  begin perform public.review_automation_setting_v1(pid,'approve'); raise exception 'T4 maker without approve permission';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', checker::text, true);
  begin perform public.review_automation_setting_v1(pid,'reject',''); raise exception 'T4 reject without comment';
  exception when raise_exception then if sqlerrm not like 'A comment%' then raise; end if; end;
  r := public.review_automation_setting_v1(pid,'approve','Approved for test');
  if r->>'status' <> 'active' then raise exception 'T4 not active %', r; end if;
  select count(*) into n from public.escalation_rules where module_key='compliance' and entity_type='remediation_action' and is_active;
  if n <> 6 then raise exception 'T4 expected 6 active rules after change, got %', n; end if;  -- 3 owner + HOD alert + 2 escalations, repeat off
  if not exists (select 1 from public.escalation_rules where is_active and name='Overdue escalation to Head of Compliance' and trigger_offset_days=16 and recipient_role='head_compliance')
    then raise exception 'T4 HoC offset not 16'; end if;
  if exists (select 1 from public.escalation_rules where is_active and name='Overdue repeat reminder to owner') then raise exception 'T4 repeat rule still on'; end if;
  -- checker proposes a schedule change; checker cannot approve own
  r := public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":30}','Test: earlier run');
  begin perform public.review_automation_setting_v1((r->>'id')::uuid,'approve'); raise exception 'T4 self-approval';
  exception when raise_exception then if sqlerrm not like 'You cannot approve%' then raise; end if; end;
  perform public.review_automation_setting_v1((r->>'id')::uuid,'withdraw','changed my mind');
  perform set_config('request.jwt.claim.sub', maker::text, true);
  r := public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":30}','Test: earlier run');
  perform set_config('request.jwt.claim.sub', checker::text, true);
  r := public.review_automation_setting_v1((r->>'id')::uuid,'approve',null);
  select schedule into c from cron.job where jobname='noventra_reminder_cycle';
  if c <> '30 0 * * *' then raise exception 'T4 schedule not moved: %', c; end if;
  if (select count(*) from public.audit_events where entity_type='automation_setting') < 6 then raise exception 'T4 audit rows missing'; end if;

  -- 5. History immutable
  begin update public.automation_settings set value='{}' where id=pid; raise exception 'T5 value changed';
  exception when raise_exception then if sqlerrm not like '%immutable%' then raise; end if; end;
  begin delete from public.automation_settings where id=pid; raise exception 'T5 deleted';
  exception when raise_exception then if sqlerrm not like '%cannot be deleted%' then raise; end if; end;

  -- 6. Reminder cycle end to end (synthetic actions: due in 7 / 3 / 0 days, 2 and 16 days overdue)
  insert into public.regulatory_documents(title,source_org) values ('SYNTHETIC automation test','Test') returning id into doc;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (doc,'1.1','Synthetic') returning id into cl;
  insert into public.gap_assessments(title,regulatory_document_id) values ('SYNTHETIC',doc) returning id into ga;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (ga,cl,'non_compliant','confirmed') returning id into fi;
  insert into public.remediation_actions(finding_id,action_title,owner_id,owner_business_unit,due_date,status)
  select fi,'SYNTH '||x,bu,'Operations',t+x,'open' from unnest(array[7,3,0,-2,-16]) x;
  r := public.run_automation_job_now_v1('reminder_cycle');
  if r->>'status' <> 'succeeded' then raise exception 'T6 run failed %', r; end if;
  select count(*) into n from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id where a.action_title like 'SYNTH %';
  -- expected: +7 owner(1) +3 owner(1) +0 owner(1) ; -2: HOD(1) ; -16: HOD(1)+HoC(1) = 6
  if n <> 6 then raise exception 'T6 expected 6 reminders, got %', n; end if;
  if not exists (select 1 from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id
                 where a.action_title='SYNTH -16' and r2.escalation_level=2 and r2.recipient_role='head_compliance' and r2.status='sent')
    then raise exception 'T6 no Head of Compliance escalation'; end if;
  if not exists (select 1 from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id
                 where a.action_title='SYNTH -2' and r2.recipient_type='business_unit' and r2.recipient_business_unit_id=ops)
    then raise exception 'T6 HOD escalation not routed to the BU'; end if;
  r := public.run_automation_job_now_v1('reminder_cycle');
  select count(*) into n from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id where a.action_title like 'SYNTH %';
  if n <> 6 then raise exception 'T6 second run duplicated reminders (%)', n; end if;
  if (select count(*) from public.automation_job_runs where trigger_source='manual' and status='succeeded') < 2 then raise exception 'T6 runs not logged'; end if;

  -- 7. Failure path: a run that errors is logged and raised to the alert panel, nothing half-done
  create function pg_temp.boom() returns trigger language plpgsql as $f$ begin raise exception 'synthetic failure'; end $f$;
  create trigger boom before insert on public.reminders for each row execute function pg_temp.boom();
  insert into public.remediation_actions(finding_id,action_title,owner_id,owner_business_unit,due_date,status) values (fi,'SYNTH fail',bu,'Operations',t,'open');
  r := public.run_automation_job_now_v1('reminder_cycle');
  if (r->>'ok')::boolean or r->>'status' <> 'failed' then raise exception 'T7 failure not reported %', r; end if;
  if not exists (select 1 from public.workflow_error_events where workflow_id='automation:reminder_cycle' and error_message like '%synthetic failure%')
    then raise exception 'T7 no alert row'; end if;
  if not exists (select 1 from public.automation_job_runs where id=(r->>'run_id')::bigint and status='failed') then raise exception 'T7 run not marked failed'; end if;
  drop trigger boom on public.reminders;

  -- 8. Disabled schedule setting -> run skipped
  perform set_config('request.jwt.claim.sub', maker::text, true);
  r := public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":false,"run_hour_myt":8,"run_minute":30}','Test: pause');
  perform set_config('request.jwt.claim.sub', checker::text, true);
  perform public.review_automation_setting_v1((r->>'id')::uuid,'approve',null);
  r := public.run_automation_job_now_v1('reminder_cycle');
  if r->>'status' <> 'skipped' then raise exception 'T8 not skipped %', r; end if;

  -- 9. Settings view for the checker shows active, history and recent runs
  r := public.get_automation_settings_v1();
  if jsonb_array_length(r->'settings') <> 2 or jsonb_array_length(r->'recent_runs') < 4 or r#>>'{schedule,cron}' <> '30 0 * * *'
    then raise exception 'T9 settings view incomplete'; end if;
end $$;
rollback;
