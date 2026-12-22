-- Reminder engine behaviour over simulated days (037). Each case rolls back. Settings are the defaults:
-- owner D-7 and D-0, HOD D-14, HOD escalation +1, Head of Compliance 14 days after that, daily repeats, max 5.
create function pg_temp.act(p_title text, p_due date, p_owner uuid, p_bu text) returns uuid language plpgsql as $$
declare doc uuid; cl uuid; ga uuid; fi uuid; a uuid; begin
  insert into public.regulatory_documents(title,source_org) values ('SYNTHETIC','Test') returning id into doc;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (doc,'1','x') returning id into cl;
  insert into public.gap_assessments(title,regulatory_document_id) values ('SYNTHETIC',doc) returning id into ga;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (ga,cl,'non_compliant','confirmed') returning id into fi;
  insert into public.remediation_actions(finding_id,action_title,owner_id,owner_business_unit,due_date,status) values (fi,p_title,p_owner,p_bu,p_due,'open') returning id into a;
  return a; end $$;
create function pg_temp.usr(p_role text, p_bu text) returns uuid language plpgsql as $$
declare u uuid := gen_random_uuid(); begin
  insert into auth.users(id) values (u);
  insert into public.user_roles(user_id,role,business_unit_id) values (u,p_role,(select id from public.business_units where code=p_bu)); return u; end $$;
create function pg_temp.run(p_from date, p_to date) returns void language plpgsql as $$
declare d date; begin for d in select generate_series(p_from,p_to,interval '1 day')::date loop perform public.run_reminder_cycle_v1(d); end loop; end $$;
-- "stage@days to due" of everything sent for one action, in order
create function pg_temp.log(p uuid) returns text language sql as $$
  select coalesce(string_agg(stage||'@'||days_to_due, ' ' order by as_of_date, array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'],stage)),'')
  from public.reminders where entity_id=p and status='sent' $$;
create function pg_temp.want(p_case text, p_got text, p_want text) returns void language plpgsql as $$
begin if p_got is distinct from p_want then raise exception E'%\n got  %\n want %', p_case, p_got, p_want; end if; end $$;

begin; do $$ declare a uuid; o uuid; h uuid; begin  -- 1. Full life of one action
  o := pg_temp.usr('bu_maker','OPS'); h := pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  a := pg_temp.act('A','2027-03-20',o,'Operations'); perform pg_temp.run('2027-03-01','2027-04-20');
  perform pg_temp.want('1 full life', pg_temp.log(a),
    'hod_pre@14 owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1 owner_repeat@-2 owner_repeat@-3 owner_repeat@-4 owner_repeat@-5 hoc_overdue@-15');
  if (select count(*) from public.reminders where entity_id=a and recipient_user_id=o) <> 7 then raise exception '1 owner reminders not addressed to the owner'; end if;
  if (select string_agg(distinct recipient_role,',') from public.reminders where stage like 'hod%') <> 'bu_head' then raise exception '1 HOD alerts not addressed to the HOD'; end if;
end $$; rollback;

begin; do $$ declare a uuid; begin  -- 2. Repeat interval really changes behaviour (F1)
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  update public.escalation_rules set repeat_interval_hours=72 where conditions->>'stage'='owner_repeat' and is_active;
  a := pg_temp.act('B','2027-03-20',null,'Operations'); perform pg_temp.run('2027-03-20','2027-04-01');
  perform pg_temp.want('2 every 3 days', pg_temp.log(a), 'owner_due@0 hod_pre@0 hod_overdue@-1 owner_repeat@-3 owner_repeat@-6 owner_repeat@-9 owner_repeat@-12');
end $$; rollback;

begin; do $$ declare a uuid; begin  -- 3. Extension restarts the reminders for the new date (F2)
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  a := pg_temp.act('C','2027-03-20',null,'Operations'); perform pg_temp.run('2027-03-05','2027-03-21');
  update public.remediation_actions set revised_due_date='2027-05-20' where id=a; perform pg_temp.run('2027-03-22','2027-05-21');
  perform pg_temp.want('3 extension', pg_temp.log(a),
    'hod_pre@14 owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1 hod_pre@14 owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1');
end $$; rollback;

begin; do $$ declare a uuid; b uuid; c uuid; begin  -- 4. Missed days and late actions catch up, once (F3)
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  a := pg_temp.act('missed','2027-03-20',null,'Operations');
  perform public.run_reminder_cycle_v1('2027-03-05'); perform public.run_reminder_cycle_v1('2027-03-07'); -- 6 Mar missed (D-14)
  perform public.run_reminder_cycle_v1('2027-03-15'); -- 13 Mar missed (D-7)
  perform public.run_reminder_cycle_v1('2027-03-21'); -- due date missed
  perform pg_temp.want('4 missed days', pg_temp.log(a), 'hod_pre@13 owner_pre@5 owner_due@-1 hod_overdue@-1');
  b := pg_temp.act('late','2027-03-31',null,'Operations'); perform pg_temp.run('2027-03-28','2027-03-29');
  perform pg_temp.want('4 created 3 days before due', pg_temp.log(b), 'owner_pre@3 hod_pre@3');
  if not exists (select 1 from public.reminders where entity_id=b and payload->>'message' like '%is due in 3 days.') then raise exception '4 wrong day count in message'; end if;
  c := pg_temp.act('old overdue','2027-01-01',null,'Operations'); perform pg_temp.run('2027-04-01','2027-04-15'); -- first seen 90 days late (F5)
  if exists (select 1 from public.reminders where entity_id=c and stage='hoc_overdue' and as_of_date < '2027-04-15') then raise exception '4 Head of Compliance alerted before 14 days after the HOD'; end if;
  if not exists (select 1 from public.reminders where entity_id=c and stage='hoc_overdue' and as_of_date = '2027-04-15') then raise exception '4 no Head of Compliance alert 14 days after the HOD'; end if;
end $$; rollback;

begin; do $$ declare a uuid; m uuid; h uuid; hc uuid; r jsonb; n int; begin  -- 5. Recipients (F4)
  m := pg_temp.usr('bu_maker','OPS'); h := pg_temp.usr('bu_head','OPS'); hc := pg_temp.usr('head_compliance',null);
  a := pg_temp.act('no owner','2027-03-20',null,'Operations'); perform public.run_reminder_cycle_v1('2027-03-20');
  if not exists (select 1 from public.reminders where entity_id=a and stage='owner_due' and recipient_role='bu_maker' and recipient_business_unit_id is not null and status='sent')
    then raise exception '5 ownerless reminder not sent to the BU maker'; end if;
  update public.user_roles set is_active=false where user_id in (m,h);
  perform public.run_reminder_cycle_v1('2027-03-21');
  if not exists (select 1 from public.reminders where entity_id=a and stage='hod_overdue' and recipient_role='head_compliance' and payload->>'message' like '%no active HOD%')
    then raise exception '5 no fallback when the unit has no HOD'; end if;
  update public.user_roles set is_active=false where user_id=hc;
  a := pg_temp.act('nobody','2027-03-22',null,'Operations'); r := public.run_reminder_cycle_v1('2027-03-22');
  if (r->>'ok')::boolean or (r->>'failed')::int < 2 or r#>>'{errors,0,error}' not like 'No active user%' then raise exception '5 undeliverable reminder reported as fine: %', r; end if;
  if exists (select 1 from public.reminders where entity_id=a and status='sent') then raise exception '5 marked sent with no recipient'; end if;
  update public.user_roles set is_active=true; r := public.run_reminder_cycle_v1('2027-03-23');  -- retried next day once someone exists
  if not (r->>'ok')::boolean or not exists (select 1 from public.reminders where entity_id=a and stage='owner_due' and status='sent') then raise exception '5 failed reminder not retried: %', r; end if;
  if not exists (select 1 from public.reminders where entity_id=a and stage='owner_due' and payload->>'message' like '%was due on 22 Mar 2027%') then raise exception '5 retried message is stale'; end if;
end $$; rollback;

begin; do $$ declare a uuid; b uuid; r jsonb; begin  -- 6. One faulty action does not stop the others (F7); honest status and alert (F8)
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  a := pg_temp.act('bad',(now() at time zone 'Asia/Kuala_Lumpur')::date,null,'Operations');
  b := pg_temp.act('good',(now() at time zone 'Asia/Kuala_Lumpur')::date,null,'Operations');
  create function pg_temp.bad() returns trigger language plpgsql as $f$ begin if new.payload->>'action_title'='bad' then raise exception 'synthetic failure'; end if; return new; end $f$;
  create trigger bad before insert on public.reminders for each row execute function pg_temp.bad();
  r := public.automation_run_job('reminder_cycle','manual',null);
  if (r->>'ok')::boolean or r->>'status' <> 'failed' then raise exception '6 partial failure reported as success: %', r; end if;
  if pg_temp.log(b) <> 'owner_due@0 hod_pre@0' then raise exception '6 good action not processed: %', pg_temp.log(b); end if;
  if (select status from public.automation_job_runs where id=(r->>'run_id')::bigint) <> 'failed' then raise exception '6 run row disagrees'; end if;
  if not exists (select 1 from public.workflow_error_events where execution_id=r->>'run_id' and error_message like '%synthetic failure%') then raise exception '6 no alert'; end if;
end $$; rollback;

begin; do $$ declare a uuid; n int; begin  -- 7. Reminder waiting when the action closes or moves is cancelled, not sent
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS');
  a := pg_temp.act('closing','2027-03-20',null,'Operations'); perform public.run_reminder_cycle_v1('2027-03-20',false);
  update public.remediation_actions set status='closed' where id=a; perform public.run_reminder_cycle_v1('2027-03-20');
  if (select count(*) from public.reminders where entity_id=a and status='cancelled') <> 2 then raise exception '7 not cancelled'; end if;
end $$; rollback;

begin; do $$ declare a uuid; begin  -- 8. Cut-over: reminders already sent by the old engine are not repeated (F10)
  perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null);
  a := pg_temp.act('old','2027-03-20',null,'Operations');
  insert into public.reminders(entity_type,entity_id,reminder_type,scheduled_for,status,stage,due_date,days_to_due,as_of_date,sent_for_date)
  values ('remediation_action',a,'upcoming_due',now(),'sent','owner_pre','2027-03-20',7,'2027-03-13','2027-03-13');
  perform public.run_reminder_cycle_v1('2027-03-14');
  perform pg_temp.want('8 cut-over', pg_temp.log(a), 'owner_pre@7 hod_pre@6');
end $$; rollback;

begin; do $$ declare h jsonb; begin  -- 9. Watchdog raises one alert for a run that never happened (F6)
  alter table public.automation_settings disable trigger user;
  update public.automation_settings set reviewed_at = now() - interval '3 days',
    value = jsonb_build_object('enabled',true,'run_hour_myt',extract(hour from (now()-interval '2 hours') at time zone 'Asia/Kuala_Lumpur')::int,'run_minute',0)
   where setting_key='scheduler.reminder_cycle' and status='active';
  h := public.automation_watchdog(); perform public.automation_watchdog();
  if not (h->>'missed')::boolean then raise exception '9 missed run not detected %', h; end if;
  if (select count(*) from public.workflow_error_events where execution_mode='watchdog') <> 1 then raise exception '9 expected exactly one alert'; end if;
  insert into public.automation_job_runs(job_key,trigger_source,status) values ('reminder_cycle','schedule','succeeded');
  if (public.automation_health()->>'missed')::boolean then raise exception '9 still reported missed after a run'; end if;
end $$; rollback;

do $$ begin  -- 10. The server key cannot run the engine or edit the rules, bypassing settings and approval (F10, F12)
  if has_function_privilege('service_role','public.run_reminder_cycle_v1(date,boolean)','EXECUTE')
     or has_function_privilege('service_role','public.dispatch_due_reminders_v1(timestamptz,integer)','EXECUTE')
     or has_function_privilege('service_role','public.evaluate_remediation_reminders_v1(date)','EXECUTE')
     or has_function_privilege('authenticated','public.automation_watchdog()','EXECUTE')
     or has_table_privilege('service_role','public.escalation_rules','UPDATE') then raise exception '10 bypass open'; end if;
  if (select count(*) from cron.job where jobname in ('noventra_reminder_cycle','noventra_automation_watchdog')) <> 2 then raise exception '10 schedules missing'; end if;
end $$;
