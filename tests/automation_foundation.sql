-- Automation A settings, approval and job runner (036 + 037). Run on an isolated, migrated database. Everything rolls back.
begin;
do $$
declare
  maker uuid := gen_random_uuid(); checker uuid := gen_random_uuid(); bu uuid := gen_random_uuid(); head uuid := gen_random_uuid();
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

  insert into auth.users(id) values (maker),(checker),(bu),(head);
  select id into ops from public.business_units where code='OPS';
  insert into public.user_roles(user_id,role,business_unit_id) values (maker,'compliance_manager',null),(checker,'head_compliance',null),(bu,'bu_maker',ops),(head,'bu_head',ops);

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
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":7.0,"run_minute":0}','x'); raise exception 'T3 7.0 accepted';
  exception when raise_exception then if sqlerrm not like '%whole number from 0 to 23%' then raise; end if; end;

  -- 4. Maker-checker
  r := public.propose_automation_setting_v1('reminders.remediation',
    '{"owner_reminder_days_before_due":[7,3,0],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":2,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":1,"owner_repeat_max":0}',
    'Test: add D-3 reminder, HOD after 2 days, no repeats');
  pid := (r->>'id')::uuid;
  begin perform public.propose_automation_setting_v1('reminders.remediation','{"owner_reminder_days_before_due":[1],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":2,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":1,"owner_repeat_max":0}','second');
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
  if not exists (select 1 from public.escalation_rules where is_active and name='Overdue escalation to Head of Compliance' and trigger_offset_days=14 and conditions->>'offset_basis'='days_after_hod_escalation' and recipient_role='head_compliance')
    then raise exception 'T4 Head of Compliance rule not based on the HOD escalation'; end if;
  if exists (select 1 from public.escalation_rules where is_active and name='Overdue repeat reminder to owner') then raise exception 'T4 repeat rule still on'; end if;
  -- the approver role cannot propose; and even with both permissions, nobody approves their own change
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":30}','x'); raise exception 'T4 Head of Compliance could propose';
  exception when insufficient_privilege then null; end;
  insert into public.role_permissions(role,permission) values ('head_compliance','settings_propose');
  r := public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":30}','Test: earlier run');
  begin perform public.review_automation_setting_v1((r->>'id')::uuid,'approve'); raise exception 'T4 self-approval';
  exception when raise_exception then if sqlerrm not like 'You cannot approve%' then raise; end if; end;
  perform public.review_automation_setting_v1((r->>'id')::uuid,'withdraw','changed my mind');
  delete from public.role_permissions where role='head_compliance' and permission='settings_propose';
  -- a setting fixed by regulation cannot be proposed or approved
  update public.automation_setting_catalog set regulatory_locked=true where setting_key='scheduler.reminder_cycle';
  perform set_config('request.jwt.claim.sub', maker::text, true);
  begin perform public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":false,"run_hour_myt":8,"run_minute":30}','x'); raise exception 'T4 locked setting changed';
  exception when raise_exception then if sqlerrm not like '%fixed by regulation%' then raise; end if; end;
  update public.automation_setting_catalog set regulatory_locked=false where setting_key='scheduler.reminder_cycle';
  perform set_config('request.jwt.claim.sub', maker::text, true);
  r := public.propose_automation_setting_v1('scheduler.reminder_cycle','{"enabled":true,"run_hour_myt":8,"run_minute":30}','Test: earlier run');
  perform set_config('request.jwt.claim.sub', checker::text, true);
  r := public.review_automation_setting_v1((r->>'id')::uuid,'approve',null);
  select schedule into c from cron.job where jobname='noventra_reminder_cycle';
  if c <> '30 0 * * *' then raise exception 'T4 schedule not moved: %', c; end if;
  if (select count(*) from public.audit_events where entity_type='automation_setting') < 6 then raise exception 'T4 audit rows missing'; end if;

  -- 4b. Every field of an approved change reaches the generated rules
  perform set_config('request.jwt.claim.sub', maker::text, true);
  r := public.propose_automation_setting_v1('reminders.remediation','{"owner_reminder_days_before_due":[10,2],"hod_alert_days_before_due":21,"hod_escalation_days_overdue":3,"head_compliance_escalation_days_after_hod":9,"owner_repeat_every_days":4,"owner_repeat_max":6}','Test: all fields');
  perform set_config('request.jwt.claim.sub', checker::text, true);
  perform public.review_automation_setting_v1((r->>'id')::uuid,'approve',null);
  select string_agg(conditions->>'stage'||'/'||trigger_offset_days||'/'||coalesce(repeat_interval_hours,0)||'/'||max_repeats, ' ' order by conditions->>'stage', trigger_offset_days) into c
    from public.escalation_rules where is_active and module_key='compliance' and entity_type='remediation_action';
  if c <> 'hoc_overdue/9/0/1 hod_overdue/3/0/1 hod_pre/21/0/1 owner_pre/2/0/1 owner_pre/10/0/1 owner_repeat/1/96/6' then raise exception 'T4b settings not carried into rules: %', c; end if;
  -- an older version saved in hours can be proposed again; a lock added while it waits blocks approval
  perform set_config('request.jwt.claim.sub', maker::text, true);
  r := public.propose_automation_setting_v1('reminders.remediation','{"owner_reminder_days_before_due":[7,3,0],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":2,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_hours":36,"owner_repeat_max":0}','Test: revert');
  if (select value->>'owner_repeat_every_days' from public.automation_settings where id=(r->>'id')::uuid) <> '2' then raise exception 'T4b hours not rounded up to days'; end if;
  perform set_config('request.jwt.claim.sub', checker::text, true);
  update public.automation_setting_catalog set regulatory_locked=true where setting_key='reminders.remediation';
  begin perform public.review_automation_setting_v1((r->>'id')::uuid,'approve'); raise exception 'T4b locked setting approved';
  exception when raise_exception then if sqlerrm not like '%fixed by regulation%' then raise; end if; end;
  update public.automation_setting_catalog set regulatory_locked=false where setting_key='reminders.remediation';
  perform public.review_automation_setting_v1((r->>'id')::uuid,'approve',null);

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
  -- each action: one owner reminder + one HOD alert/escalation = 10; no Head of Compliance yet (HOD only just alerted)
  if n <> 10 then raise exception 'T6 expected 10 reminders, got %', n; end if;
  if exists (select 1 from public.reminders where stage='hoc_overdue') then raise exception 'T6 Head of Compliance alerted on the same day as the HOD'; end if;
  if not exists (select 1 from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id
                 where a.action_title='SYNTH -2' and r2.stage='hod_overdue' and r2.recipient_role='bu_head' and r2.recipient_business_unit_id=ops and r2.status='sent')
    then raise exception 'T6 overdue escalation not addressed to the HOD'; end if;
  r := public.run_automation_job_now_v1('reminder_cycle');
  select count(*) into n from public.reminders r2 join public.remediation_actions a on a.id=r2.entity_id where a.action_title like 'SYNTH %';
  if n <> 10 then raise exception 'T6 second run duplicated reminders (%)', n; end if;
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
  if jsonb_array_length(r->'settings') <> 4 or jsonb_array_length(r->'recent_runs') < 4 or r#>>'{schedule,cron}' <> '30 0 * * *'
    then raise exception 'T9 settings view incomplete'; end if;
end $$;
rollback;
