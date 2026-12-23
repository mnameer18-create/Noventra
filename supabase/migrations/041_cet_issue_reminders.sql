-- 041 — Reminders and escalation for CET tests and Control Issues (DEC-010, DEC-024), in the same daily run as remediation.
--   * Same engine, same behaviour: catch-up after missed days, one message per stage and due date, recipient fallback, failure alerts.
--   * Before due and on the day: BU maker. Overdue: HOD, then the Head of Compliance N days after the HOD was actually alerted.
--   * Only items waiting for the Business Unit are chased. Evidence or fixes under review by HOD or Compliance are not.
--   * A control issue the Business Unit has not opened yet has no due date, so it is chased against an opening deadline (setting).
--   * Remediation reminders are unchanged.
begin;

insert into public.automation_setting_catalog(setting_key,title,description,module_key,value_schema,default_value) values
 ('reminders.cet','CET reminders and escalation','Days before a CET test is due that the BU is reminded, overdue escalation to the HOD and then the Head of Compliance, and repeat reminders.','compliance',
  '{"owner_reminder_days_before_due":{"type":"int_list","min":0,"max":60},"hod_escalation_days_overdue":{"type":"int","min":1,"max":30},"head_compliance_escalation_days_after_hod":{"type":"int","min":1,"max":60},"owner_repeat_every_days":{"type":"int","min":1,"max":30},"owner_repeat_max":{"type":"int","min":0,"max":20}}',
  '{"owner_reminder_days_before_due":[14,7,0],"hod_escalation_days_overdue":1,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":1,"owner_repeat_max":5}'),
 ('reminders.control_issue','Control Issue reminders and escalation','Days the BU has to open a control issue, days before its due date that the BU is reminded, overdue escalation to the HOD and then the Head of Compliance, and repeat reminders.','compliance',
  '{"open_within_days":{"type":"int","min":1,"max":30},"owner_reminder_days_before_due":{"type":"int_list","min":0,"max":60},"hod_escalation_days_overdue":{"type":"int","min":1,"max":30},"head_compliance_escalation_days_after_hod":{"type":"int","min":1,"max":60},"owner_repeat_every_days":{"type":"int","min":1,"max":30},"owner_repeat_max":{"type":"int","min":0,"max":20}}',
  '{"open_within_days":7,"owner_reminder_days_before_due":[7,0],"hod_escalation_days_overdue":1,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":1,"owner_repeat_max":5}')
on conflict (setting_key) do update set title=excluded.title, description=excluded.description, value_schema=excluded.value_schema, default_value=excluded.default_value;
insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at)
select c.setting_key,1,c.default_value,'active','Initial default',now() from public.automation_setting_catalog c
 where c.setting_key in ('reminders.cet','reminders.control_issue') and not exists (select 1 from public.automation_settings s where s.setting_key=c.setting_key);

-- The date a control issue is measured against: its due date, or the opening deadline while the BU has not opened it.
create or replace function public.control_issue_deadline(p_status text, p_due date, p_created timestamptz)
returns date language sql stable security definer set search_path = '' as $$
  select case when p_status='awaiting_bu' then (p_created at time zone 'Asia/Kuala_Lumpur')::date + (public.get_active_setting('reminders.control_issue')->>'open_within_days')::int else p_due end
$$;

-- Everything the engine may chase today: only items waiting for the Business Unit (remediation: as before, until closed).
drop view if exists public.reminder_subjects;   -- 044 adds a column, so a plain replace could not be run again
create view public.reminder_subjects with (security_invoker=true) as
  select 'remediation_action'::text entity_type, x.id, x.action_title title, x.severity, x.owner_id, x.owner_business_unit_id business_unit_id, coalesce(x.revised_due_date,x.due_date) due
    from public.remediation_actions x where x.status not in ('closed','cancelled')
  union all
  select 'cet_test', t.id, case t.kind when 'retest' then 'CET retest: ' else 'CET test: ' end||s.control_title, null, null, s.business_unit_id, t.due_date
    from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.status='due' and s.status<>'retired'
  union all
  select 'control_issue', i.id, case i.status when 'awaiting_bu' then 'Opening of control issue ' else 'Control issue ' end||'CIM-'||lpad(i.issue_no::text,greatest(4,length(i.issue_no::text)),'0')||': '||i.title,
         i.severity, null, i.business_unit_id, public.control_issue_deadline(i.status,i.due_date,i.created_at)
    from public.control_issues i where i.status in ('awaiting_bu','open');
revoke all on table public.reminder_subjects from public, anon, authenticated, service_role;

-- Rules from the approved settings, one per stage
create or replace function public.sync_reminder_rules(p_key text)
returns integer language plpgsql security definer set search_path = '' as $$
declare v jsonb := public.get_active_setting(p_key); v_type text; v_label text; v_names text[];
begin
  select x.t, x.l into v_type, v_label from (values ('reminders.cet','cet_test','CET'),('reminders.control_issue','control_issue','Control issue')) x(k,t,l) where x.k=p_key;
  if v_type is null then raise exception 'No reminder rules for setting %', p_key; end if;
  with r(name,ttype,off,lvl,rtype,rrole,rep,maxr,cond,msg) as (
    select distinct case when d=0 then 'reminder on due date' else 'reminder '||d||' days before due' end, case when d=0 then 'on_due' else 'before_due' end, d, 0, 'entity_owner', null::text, null::int, 1,
           jsonb_build_object('stage',case when d=0 then 'owner_due' else 'owner_pre' end), '{{action_title}} {{due_text}}.'
      from (select x::text::int d from jsonb_array_elements(v->'owner_reminder_days_before_due') x) l
    union all select 'overdue escalation to HOD','overdue',(v->>'hod_escalation_days_overdue')::int,1,'role','bu_head',null,1,'{"stage":"hod_overdue"}','Escalated to HOD: {{action_title}} {{due_text}} and is overdue.'
    union all select 'overdue escalation to Head of Compliance','overdue',(v->>'head_compliance_escalation_days_after_hod')::int,2,'role','head_compliance',null,1,
           '{"stage":"hoc_overdue","offset_basis":"days_after_hod_escalation"}','Escalated to Head of Compliance: {{action_title}} {{due_text}} and is still overdue after the HOD was alerted.'
    union all select 'overdue repeat reminder','overdue',1,0,'entity_owner',null,(v->>'owner_repeat_every_days')::int*24,(v->>'owner_repeat_max')::int,'{"stage":"owner_repeat","repeat":true}',
           'Reminder: {{action_title}} {{due_text}} and is still overdue.' where (v->>'owner_repeat_max')::int > 0
  ), w as (
    insert into public.escalation_rules(name,module_key,entity_type,trigger_type,trigger_offset_days,escalation_level,recipient_type,recipient_role,channel,repeat_interval_hours,max_repeats,conditions,message_template,is_active)
    select v_label||' '||r.name,'compliance',v_type,r.ttype,r.off,r.lvl,r.rtype,r.rrole,'in_app',r.rep,r.maxr,r.cond||'{"source":"automation_settings"}'::jsonb,r.msg,true from r
    on conflict (name,module_key,entity_type) do update set trigger_type=excluded.trigger_type, trigger_offset_days=excluded.trigger_offset_days, escalation_level=excluded.escalation_level,
      recipient_type=excluded.recipient_type, recipient_role=excluded.recipient_role, repeat_interval_hours=excluded.repeat_interval_hours, max_repeats=excluded.max_repeats,
      conditions=excluded.conditions, message_template=excluded.message_template, is_active=true, updated_at=now()
    returning name)
  select array_agg(name) into v_names from w;
  update public.escalation_rules e set is_active=false, updated_at=now() where e.module_key='compliance' and e.entity_type=v_type and e.is_active and e.name <> all(v_names);
  return cardinality(v_names);
end $$;

-- A change of these settings takes effect when it is approved.
CREATE OR REPLACE FUNCTION public.review_automation_setting_v1(p_id uuid, p_decision text, p_comment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_row public.automation_settings%rowtype; v_before jsonb; v_decision text := lower(trim(p_decision)); v_effect jsonb := '{}'::jsonb;
begin
  if v_decision is null or v_decision not in ('approve','reject','withdraw') then raise exception 'Decision must be approve, reject or withdraw'; end if;
  if v_decision = 'withdraw' then perform public.require_app_permission('settings_view','settings_propose');
  else perform public.require_app_permission('settings_approve'); end if;
  select * into v_row from public.automation_settings where id=p_id for update;
  if not found or v_row.status <> 'pending_approval' then raise exception 'No pending change found'; end if;
  select value into v_before from public.automation_settings where setting_key=v_row.setting_key and status='active';
  if v_decision = 'withdraw' then
    if v_row.proposed_by is distinct from auth.uid() then raise exception 'Only the proposer can withdraw a change'; end if;
    update public.automation_settings set status='withdrawn', reviewed_at=now(), review_comment=p_comment where id=p_id returning * into v_row;
  else
    if v_row.proposed_by = auth.uid() then raise exception 'You cannot approve or reject your own change'; end if;
    if v_decision = 'reject' then
      if nullif(trim(p_comment),'') is null then raise exception 'A comment is required to reject a change'; end if;
      update public.automation_settings set status='rejected', reviewed_by=auth.uid(), reviewed_at=now(), review_comment=trim(p_comment)
       where id=p_id returning * into v_row;
    else
      perform public.assert_setting_changeable(v_row.setting_key);
      perform public.validate_automation_setting(v_row.setting_key, v_row.value);
      update public.automation_settings set status='superseded' where setting_key=v_row.setting_key and status='active';
      update public.automation_settings set status='active', reviewed_by=auth.uid(), reviewed_at=now(), review_comment=p_comment
       where id=p_id returning * into v_row;
      if v_row.setting_key = 'reminders.remediation' then
        v_effect := jsonb_build_object('rules_synced', public.sync_remediation_escalation_rules());
      elsif v_row.setting_key in ('reminders.cet','reminders.control_issue') then
        v_effect := jsonb_build_object('rules_synced', public.sync_reminder_rules(v_row.setting_key));
      elsif v_row.setting_key = 'scheduler.reminder_cycle' then
        v_effect := jsonb_build_object('cron', public.sync_automation_schedule());
      end if;
    end if;
  end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user','automation_setting_'||case v_decision when 'approve' then 'approved' when 'reject' then 'rejected' else 'withdrawn' end,
          'automation_setting',v_row.id::text,'automation',jsonb_build_object('active_value',v_before),to_jsonb(v_row),v_effect);
  return jsonb_build_object('ok',true,'id',v_row.id,'status',v_row.status) || v_effect;
end $function$;

-- Evaluator (037), now for any kind of item
create or replace function public.evaluate_reminders_v1(p_as_of date, p_types text[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a record; r record; v_days int; v_stage text; v_off int; v_fire boolean; v_key text; v_count int; v_last date; v_id uuid;
  v_generated int := 0; v_action_generated int; v_failed int := 0; v_errors jsonb := '[]'::jsonb; v_type text;
begin
  -- Without usable rules a run would look fine and send nothing. The other kinds of item still get their reminders.
  foreach v_type in array p_types loop
    if not exists (select 1 from public.escalation_rules e where e.is_active and e.module_key='compliance'
                    and e.entity_type=v_type and e.conditions ? 'stage') then
      v_failed := v_failed + 1;
      v_errors := v_errors || jsonb_build_object('entity_type',v_type,'error','No active reminder rules: the settings have not been applied to the reminder engine');
    end if;
  end loop;
  for a in select x.* from public.reminder_subjects x where x.entity_type = any(p_types) order by x.entity_type, x.id
  loop
    v_action_generated := 0;
    begin   -- one faulty item must not stop the others
      v_days := a.due - p_as_of;
      for r in select e.*, e.conditions->>'stage' st from public.escalation_rules e
                where e.is_active and e.module_key='compliance' and e.entity_type=a.entity_type and e.conditions ? 'stage'
                order by array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], e.conditions->>'stage'), e.trigger_offset_days
      loop
        v_stage := r.st; v_off := r.trigger_offset_days; v_fire := false;
        v_key := a.id||':'||v_stage||':'||a.due;
        select count(*), max(m.as_of_date) into v_count, v_last from public.reminders m
         where m.entity_type=a.entity_type and m.entity_id=a.id and m.due_date=a.due and m.stage=v_stage and m.status<>'cancelled';

        if v_stage = 'owner_pre' then
          -- Nearest configured day only, and only if nothing was sent since that day was reached.
          v_key := v_key||':'||v_off;
          v_fire := v_days between 1 and v_off
            and v_off = (select min(e2.trigger_offset_days) from public.escalation_rules e2 where e2.is_active and e2.module_key='compliance'
                          and e2.entity_type=a.entity_type and e2.conditions->>'stage'='owner_pre' and e2.trigger_offset_days >= v_days)
            and not exists (select 1 from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
                             and m.due_date=a.due and m.stage='owner_pre' and m.status<>'cancelled' and m.days_to_due <= v_off);
        elsif v_stage = 'owner_due' then
          v_fire := v_days <= 0 and v_count = 0
            and not exists (select 1 from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
                             and m.due_date=a.due and m.stage='owner_repeat' and m.status<>'cancelled');
        elsif v_stage = 'owner_repeat' then
          v_key := v_key||':'||p_as_of;
          select max(m.as_of_date) into v_last from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
             and m.due_date=a.due and m.stage in ('owner_due','owner_repeat') and m.status<>'cancelled';
          v_fire := v_days <= -1 and v_count < r.max_repeats
            and (v_last is null or p_as_of - v_last >= r.repeat_interval_hours/24);
        elsif v_stage = 'hod_pre' then
          v_fire := v_days between 0 and v_off and v_count = 0;
        elsif v_stage = 'hod_overdue' then
          v_fire := v_days <= -v_off and v_count = 0;
        elsif v_stage = 'hoc_overdue' then
          v_fire := v_days < 0 and v_count = 0 and exists (select 1 from public.reminders m where m.entity_type=a.entity_type
             and m.entity_id=a.id and m.due_date=a.due and m.stage='hod_overdue' and m.status='sent' and p_as_of - m.sent_for_date >= v_off);
        end if;
        continue when not coalesce(v_fire,false);

        v_id := null;
        insert into public.reminders(entity_type,entity_id,reminder_type,channel,scheduled_for,status,escalation_level,payload,
          escalation_rule_id,recipient_type,recipient_role,recipient_business_unit_id,repeat_number,dedupe_key,metadata,
          stage,due_date,days_to_due,as_of_date)
        values (a.entity_type,a.id,
          case v_stage when 'owner_pre' then 'upcoming_due' when 'hod_pre' then 'upcoming_due' when 'owner_due' then 'due_date'
                       when 'owner_repeat' then 'overdue_repeat' else 'overdue_escalation' end,
          r.channel,(p_as_of + time '09:00') at time zone 'Asia/Kuala_Lumpur','pending',r.escalation_level,
          jsonb_build_object(case a.entity_type when 'remediation_action' then 'action_id' else 'item_id' end,a.id,'action_title',a.title,'severity',a.severity,'effective_due_date',a.due,
            'days_to_due',v_days,'rule_name',r.name,'template',r.message_template,
            'message',public.render_reminder_message(r.message_template,a.title,a.due,p_as_of)),
          r.id,r.recipient_type,r.recipient_role,a.business_unit_id,v_count+1,v_key,
          jsonb_build_object('evaluated_as_of',p_as_of,'engine_version','automation-a-v2'),v_stage,a.due,v_days,p_as_of)
        on conflict (dedupe_key) where dedupe_key is not null do nothing returning id into v_id;

        if v_id is not null then
          v_action_generated := v_action_generated + 1;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
          values (v_id,'queued',r.channel,r.recipient_type,coalesce(r.recipient_role,'owner'),1,'pending',jsonb_build_object('as_of',p_as_of,'stage',v_stage));
          insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
          values ('system','reminder_queued','reminder',v_id::text,'compliance',
            jsonb_build_object('entity_type',a.entity_type,'action_id',a.id,'stage',v_stage,'level',r.escalation_level,'due_date',a.due),jsonb_build_object('rule_id',r.id,'as_of',p_as_of));
        end if;
      end loop;
      v_generated := v_generated + v_action_generated;
    exception when others then
      v_failed := v_failed + 1;
      if v_failed <= 10 then v_errors := v_errors || jsonb_build_object('entity_type',a.entity_type,'action_id',a.id,'error',left(sqlerrm,300)); end if;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'as_of',p_as_of,'generated',v_generated,'failed',v_failed,'errors',v_errors,
    'pending_total',(select count(*) from public.reminders where status='pending'));
end $$;

create or replace function public.evaluate_remediation_reminders_v1(p_as_of date default current_date)
returns jsonb language sql security definer set search_path = '' as $$ select public.evaluate_reminders_v1(p_as_of, array['remediation_action']) $$;

-- Dispatcher (037): the item is checked again just before sending
create or replace function public.dispatch_due_reminders_v1(p_as_of timestamptz default now(), p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.reminders%rowtype; a record; t record; v_date date := (p_as_of at time zone 'Asia/Kuala_Lumpur')::date;
  v_sent int := 0; v_failed int := 0; v_cancelled int := 0; v_rerouted int := 0; v_errors jsonb := '[]'::jsonb; v_msg text; v_n int; v_err text;
begin
  for r in select * from public.reminders where status in ('pending','failed') and scheduled_for <= p_as_of
    order by escalation_level desc, scheduled_for for update skip locked limit greatest(1,least(p_limit,10000))
  loop
    begin
      v_msg := r.payload->>'message'; v_n := 0;
      select 1 + count(*) into v_n from public.reminder_delivery_events where reminder_id=r.id and event_type in ('sent','failed');
      if r.entity_type in ('remediation_action','cet_test','control_issue') and r.stage is not null and r.stage <> 'legacy' then
        select x.* into a from public.reminder_subjects x where x.entity_type = r.entity_type and x.id = r.entity_id;
        if not found or a.due is distinct from r.due_date then
          update public.reminders set status='cancelled', dedupe_key=null, error_message=null where id=r.id;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,payload)
          values (r.id,'cancelled',r.channel,r.recipient_type,v_n,'cancelled',case r.entity_type when 'remediation_action' then '{"reason":"Action closed or due date changed"}'
              else '{"reason":"No longer waiting for the Business Unit, or due date changed"}' end::jsonb);
          v_cancelled := v_cancelled + 1; continue;
        end if;
        select * into t from public.resolve_remediation_recipient(r.stage, a.owner_id, a.business_unit_id);
        if not found then raise exception 'No active user can receive this reminder (stage %)', r.stage; end if;
        v_msg := coalesce(public.render_reminder_message(r.payload->>'template', a.title, a.due, v_date), v_msg)
                 || coalesce(' '||case r.entity_type when 'remediation_action' then t.note else replace(t.note,'the action','this item') end,'');
        if t.note is not null then v_rerouted := v_rerouted + 1; end if;
        update public.reminders set recipient_type=t.rtype, recipient_user_id=t.user_id, recipient_role=t.rrole, recipient_business_unit_id=t.bu,
          payload = payload || jsonb_build_object('message',v_msg), metadata = metadata || jsonb_build_object('reroute_note',t.note)
         where id=r.id returning * into r;
      end if;
      -- In-app delivery: the reminder is visible to its recipients once sent. Email can be added here later.
      update public.reminders set status='sent', sent_at=now(), dispatched_at=now(), sent_for_date=v_date, error_message=null where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
      values (r.id,'sent',r.channel,r.recipient_type,coalesce(r.recipient_user_id::text,r.recipient_role,r.recipient_business_unit_id::text),v_n,'success',r.payload);
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
      values ('system','reminder_sent','reminder',r.id::text,'compliance',
        jsonb_build_object('status','sent','channel',r.channel,'recipient_type',r.recipient_type,'recipient_role',r.recipient_role),
        jsonb_build_object('entity_type',r.entity_type,'action_id',r.entity_id,'stage',r.stage,'escalation_level',r.escalation_level,'repeat_number',r.repeat_number));
      v_sent := v_sent + 1;
    exception when others then
      v_err := left(sqlerrm,300);
      update public.reminders set status='failed', dispatched_at=now(), error_message=v_err where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,error_message)
      values (r.id,'failed',r.channel,r.recipient_type,greatest(v_n,1),'failure',v_err);
      v_failed := v_failed + 1;
      if v_failed <= 10 then v_errors := v_errors || jsonb_build_object('reminder_id',r.id,'action_id',r.entity_id,'error',v_err); end if;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'sent',v_sent,'failed',v_failed,'cancelled',v_cancelled,'rerouted',v_rerouted,
    'processed',v_sent+v_failed+v_cancelled,'errors',v_errors);
end $$;

create or replace function public.run_reminder_cycle_v1(p_as_of date default current_date, p_dispatch boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare e jsonb; d jsonb := '{"sent":0,"failed":0,"cancelled":0,"rerouted":0,"errors":[]}'::jsonb; v_left int := 0; v_failed int; v_superseded int := 0;
  v_end timestamptz := (p_as_of + time '23:59:59') at time zone 'Asia/Kuala_Lumpur';
begin
  e := public.evaluate_reminders_v1(p_as_of, array['remediation_action','cet_test','control_issue']);
  if p_dispatch then
    -- After a delivery gap, send only the newest waiting reminder per item and audience, not the backlog.
    with waiting as (
      select r.id, row_number() over (partition by r.entity_id, split_part(r.stage,'_',1)
               order by r.as_of_date desc, array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], r.stage) desc) n
        from public.reminders r where r.entity_type in ('remediation_action','cet_test','control_issue') and r.status in ('pending','failed') and r.stage <> 'legacy'
    ), c as (
      update public.reminders r set status='cancelled', dedupe_key=null, error_message=null from waiting w where w.id=r.id and w.n>1
      returning r.id, r.channel, r.recipient_type)
    insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,outcome,payload)
    select id,'cancelled',channel,recipient_type,'cancelled','{"reason":"Replaced by a newer reminder"}' from c;
    get diagnostics v_superseded = row_count;
    d := public.dispatch_due_reminders_v1(v_end, 10000);
    select count(*) into v_left from public.reminders where status='pending' and scheduled_for <= v_end;
  end if;
  v_failed := (e->>'failed')::int + (d->>'failed')::int;
  return jsonb_build_object('ok', v_failed = 0 and v_left = 0, 'as_of', p_as_of,
    'generated',(e->>'generated')::int,'sent',(d->>'sent')::int,'failed',v_failed,'cancelled',(d->>'cancelled')::int + v_superseded,
    'rerouted',(d->>'rerouted')::int,'not_dispatched',v_left,'errors',(e->'errors')||(d->'errors'),
    'upcoming',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type='upcoming_due'),
    'due_today',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type='due_date'),
    'overdue',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type in ('overdue_escalation','overdue_repeat')),
    'management_escalations',(select count(*) from public.reminders where as_of_date=p_as_of and stage='hoc_overdue'));
end $$;

-- What the Reminders page reads: new columns at the end; action_id stays empty for CET and issues.
create or replace view public.reminder_engine_dashboard_v1 as
 select r.id reminder_id, case when r.entity_type in ('cet_test','control_issue') then null else r.entity_id end action_id,
    coalesce(a.action_title, r.payload->>'action_title') action_title, coalesce(a.severity, r.payload->>'severity') severity, a.status action_status,
    coalesce(a.revised_due_date, a.due_date, r.due_date) effective_due_date, r.reminder_type, r.escalation_level, r.recipient_type, r.recipient_role,
    coalesce(b.name, a.owner_business_unit) business_unit, r.channel, r.status reminder_status, r.repeat_number, r.scheduled_for, r.sent_at, r.error_message,
    r.payload->>'message' message, r.created_at,
    r.entity_type, r.entity_id, coalesce(a.owner_business_unit_id, r.recipient_business_unit_id) business_unit_id, r.stage
   from public.reminders r
     left join public.remediation_actions a on r.entity_type='remediation_action' and a.id=r.entity_id
     left join public.business_units b on b.id=coalesce(r.recipient_business_unit_id, a.owner_business_unit_id);

CREATE OR REPLACE FUNCTION public.get_phase3_7_workspace_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_role text; v_bu uuid; v_data jsonb;
begin
  perform public.require_app_permission('page:regulatory','page:gap','page:remediation','page:reminders','page:cet');
  v_role := public.current_app_role(); v_bu := public.current_app_bu();
  v_data := public.get_phase3_7_workspace_core_v1();
  v_data := jsonb_set(v_data, '{reminders,rules}', coalesce((select jsonb_agg(to_jsonb(r) order by array_position(array['remediation_action','cet_test','control_issue'],r.entity_type), r.escalation_level, r.trigger_offset_days)
    from public.escalation_rules r where r.module_key='compliance' and r.entity_type in ('remediation_action','cet_test','control_issue') and r.is_active), '[]'::jsonb));
  if v_role in ('bu_head','bu_maker') then
    v_data := jsonb_set(v_data, '{remediation,actions}', coalesce((
      select jsonb_agg(to_jsonb(a) || jsonb_build_object(
          'evidence', coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc) from public.evidence_items e where e.action_id = a.action_id), '[]'::jsonb),
          'extensions', coalesce((select jsonb_agg(to_jsonb(x) order by x.requested_at desc) from public.remediation_date_extensions x where x.action_id = a.action_id), '[]'::jsonb)
        ) order by a.updated_at desc)
      from (select * from public.remediation_action_summary_v1 s where s.owner_business_unit_id = v_bu order by s.updated_at desc limit 150) a), '[]'::jsonb));
    v_data := jsonb_set(v_data, '{reminders,queue}', coalesce((
      select jsonb_agg(to_jsonb(q) order by q.created_at desc)
      from (select r.* from public.reminder_engine_dashboard_v1 r
             where r.business_unit_id = v_bu
               and (v_role = 'bu_head' or coalesce(r.recipient_role,'') not in ('bu_head','head_compliance'))
             order by r.created_at desc limit 200) q), '[]'::jsonb));
    v_data := jsonb_set(v_data, '{gap}', '{"assessments":[],"findings":[]}'::jsonb);
    v_data := jsonb_set(v_data, '{cet}', '{"assessments":[],"items":[]}'::jsonb);
  end if;
  return v_data || jsonb_build_object('access_scope', case when v_role in ('bu_head','bu_maker') then 'business_unit' else 'all' end);
end $function$;

revoke all on function public.control_issue_deadline(text,date,timestamptz), public.sync_reminder_rules(text), public.evaluate_reminders_v1(date,text[]),
  public.evaluate_remediation_reminders_v1(date), public.dispatch_due_reminders_v1(timestamptz,integer), public.run_reminder_cycle_v1(date,boolean) from public, anon, authenticated, service_role;

select public.sync_reminder_rules('reminders.cet'), public.sync_reminder_rules('reminders.control_issue');

notify pgrst, 'reload schema';
commit;
