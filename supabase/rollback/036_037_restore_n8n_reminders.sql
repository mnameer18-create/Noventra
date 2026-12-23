-- ROLLBACK of the reminder automation (036/037): puts the old engine from 008 back for the n8n workflow.
-- Run the WHOLE file at once, then switch the n8n Reminder workflow back on. See docs/AUTOMATION_CUTOVER.md.
-- Keeps all reminders, settings history, run log and audit history. To go forward again, apply 037 again, then 041, 043 and 044 if they were applied before.
-- The old engine covers remediation only: waiting CET and Control Issue reminders are cancelled and no new ones are made.
-- Not a migration: never put this file in supabase/migrations.
begin;
select cron.unschedule(jobid) from cron.job where jobname in ('noventra_reminder_cycle','noventra_automation_watchdog');

-- Approving a setting would silently restart the new schedule and rules, so switch that off as well.
delete from public.role_permissions where permission in ('settings_propose','settings_approve','automation_run');

update public.escalation_rules set is_active = (name in ('Action upcoming due','Action due today','Action overdue BU escalation',
    'Action overdue Compliance escalation','Action overdue management escalation','Action overdue repeat reminder')), updated_at = now()
 where module_key='compliance' and entity_type='remediation_action';

-- Let the old engine recognise what the new one already sent, so nothing is sent twice.
update public.reminders r set status='cancelled', dedupe_key=null where r.entity_type in ('remediation_action','cet_test','control_issue') and r.status in ('pending','failed');
update public.reminders r set escalation_rule_id = e.id,
   -- One key per action and day: a changed due date can leave two repeat reminders on the same day.
   dedupe_key = case when r.stage='owner_repeat' and not exists (select 1 from public.reminders o where o.entity_type='remediation_action'
     and o.entity_id=r.entity_id and o.stage='owner_repeat' and o.status='sent' and o.as_of_date=r.as_of_date and o.id<r.id)
     then r.entity_id||':'||e.id||':'||r.as_of_date end
  from public.escalation_rules e
 where r.entity_type='remediation_action' and r.status='sent' and e.module_key='compliance' and e.entity_type='remediation_action'
   and e.name = case r.stage when 'owner_pre' then 'Action upcoming due' when 'owner_due' then 'Action due today' when 'owner_repeat' then 'Action overdue repeat reminder'
                             when 'hod_overdue' then 'Action overdue BU escalation' when 'hoc_overdue' then 'Action overdue Compliance escalation' end;

create or replace function public.evaluate_remediation_reminders_v1(p_as_of date default current_date)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r record; v_days integer; v_key text; v_repeat integer; v_inserted integer:=0; v_id uuid;
begin
  for r in
    select a.id action_id,a.action_title,a.owner_id,a.owner_business_unit_id,
      coalesce(a.revised_due_date,a.due_date) effective_due_date,a.severity,a.status,
      er.id rule_id,er.name rule_name,er.trigger_type,er.trigger_offset_days,
      er.escalation_level,er.recipient_type,er.recipient_role,er.recipient_business_unit_id,
      er.channel,er.repeat_interval_hours,er.max_repeats,er.conditions,er.message_template
    from public.remediation_actions a
    cross join public.escalation_rules er
    where a.status not in ('closed','cancelled') and er.is_active
      and er.module_key='compliance' and er.entity_type='remediation_action'
  loop
    v_days:=r.effective_due_date-p_as_of;
    if not (
      (r.trigger_type='before_due' and v_days=r.trigger_offset_days) or
      (r.trigger_type='on_due' and v_days=0) or
      (r.trigger_type='overdue' and v_days<=-coalesce(r.trigger_offset_days,1))
    ) then continue; end if;

    select count(*)::integer into v_repeat from public.reminders
      where entity_type='remediation_action' and entity_id=r.action_id
        and escalation_rule_id=r.rule_id and status in ('pending','processing','sent');
    if coalesce(r.max_repeats,1)<=v_repeat then continue; end if;

    if coalesce((r.conditions->>'repeat')::boolean,false) then
      v_key:=r.action_id::text||':'||r.rule_id::text||':'||p_as_of::text;
    else
      v_key:=r.action_id::text||':'||r.rule_id::text;
    end if;

    insert into public.reminders(
      entity_type,entity_id,recipient_user_id,reminder_type,channel,scheduled_for,status,
      escalation_level,payload,escalation_rule_id,recipient_type,recipient_role,
      recipient_business_unit_id,repeat_number,dedupe_key,metadata
    ) values (
      'remediation_action',r.action_id,
      case when r.recipient_type='entity_owner' then r.owner_id else null end,
      case when r.trigger_type='before_due' then 'upcoming_due' when r.trigger_type='on_due' then 'due_date'
           when coalesce((r.conditions->>'repeat')::boolean,false) then 'overdue_repeat' else 'overdue_escalation' end,
      r.channel,(p_as_of::timestamp+time '09:00'), 'pending',r.escalation_level,
      jsonb_build_object('action_id',r.action_id,'action_title',r.action_title,'severity',r.severity,
        'effective_due_date',r.effective_due_date,'days_to_due',v_days,'rule_name',r.rule_name,
        'message',replace(r.message_template,'{{action_title}}',r.action_title)),
      r.rule_id,r.recipient_type,r.recipient_role,
      case when r.recipient_type='business_unit' then coalesce(r.recipient_business_unit_id,r.owner_business_unit_id) else r.recipient_business_unit_id end,
      v_repeat+1,v_key,jsonb_build_object('evaluated_as_of',p_as_of,'engine_version','phase6-v1')
    ) on conflict (dedupe_key) where dedupe_key is not null do nothing returning id into v_id;

    if v_id is not null then
      v_inserted:=v_inserted+1;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
      values(v_id,'queued',r.channel,r.recipient_type,coalesce(r.owner_id::text,r.recipient_role,r.owner_business_unit_id::text),v_repeat+1,'pending',jsonb_build_object('as_of',p_as_of));
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
      values('system','reminder_queued','reminder',v_id::text,'compliance',jsonb_build_object('action_id',r.action_id,'type',r.trigger_type,'level',r.escalation_level),jsonb_build_object('rule_id',r.rule_id,'as_of',p_as_of));
    end if;
    v_id:=null;
  end loop;
  return jsonb_build_object('ok',true,'as_of',p_as_of,'generated',v_inserted,
    'pending_total',(select count(*) from public.reminders where status='pending'));
end $$;

create or replace function public.dispatch_due_reminders_v1(p_as_of timestamptz default now(),p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.reminders%rowtype; v_sent integer:=0; v_failed integer:=0;
begin
  for r in select * from public.reminders where status in ('pending','failed') and scheduled_for<=p_as_of
    order by escalation_level desc,scheduled_for for update skip locked limit greatest(1,least(p_limit,500))
  loop
    begin
      update public.reminders set status='processing',dispatched_at=now() where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
      values(r.id,'dispatch_started',r.channel,r.recipient_type,coalesce(r.recipient_user_id::text,r.recipient_role,r.recipient_business_unit_id::text),r.repeat_number,'pending',r.payload);

      -- Phase 6 delivers in-app notifications. Email/webhook adapters can consume the same queue later.
      update public.reminders set status='sent',sent_at=now(),error_message=null where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
      values(r.id,'sent',r.channel,r.recipient_type,coalesce(r.recipient_user_id::text,r.recipient_role,r.recipient_business_unit_id::text),r.repeat_number,'success',r.payload);
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
      values('system','reminder_sent','reminder',r.id::text,'compliance',jsonb_build_object('status','sent','channel',r.channel,'recipient_type',r.recipient_type),jsonb_build_object('action_id',r.entity_id,'escalation_level',r.escalation_level,'repeat_number',r.repeat_number));
      v_sent:=v_sent+1;
    exception when others then
      update public.reminders set status='failed',error_message=sqlerrm where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,error_message)
      values(r.id,'failed',r.channel,r.recipient_type,r.repeat_number,'failure',sqlerrm);
      v_failed:=v_failed+1;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'sent',v_sent,'failed',v_failed,'processed',v_sent+v_failed);
end $$;

create or replace function public.run_reminder_cycle_v1(p_as_of date default current_date,p_dispatch boolean default true)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_eval jsonb; v_dispatch jsonb:='{"sent":0,"failed":0,"processed":0}'::jsonb;
begin
  v_eval:=public.evaluate_remediation_reminders_v1(p_as_of);
  if p_dispatch then v_dispatch:=public.dispatch_due_reminders_v1(p_as_of::timestamp+time '23:59:59',500); end if;
  return jsonb_build_object('ok',coalesce((v_dispatch->>'failed')::integer,0)=0,'as_of',p_as_of,
    'generated',(v_eval->>'generated')::integer,'sent',(v_dispatch->>'sent')::integer,
    'failed',(v_dispatch->>'failed')::integer,
    'upcoming',(select count(*) from public.reminders where (metadata->>'evaluated_as_of')::date=p_as_of and reminder_type='upcoming_due'),
    'due_today',(select count(*) from public.reminders where (metadata->>'evaluated_as_of')::date=p_as_of and reminder_type='due_date'),
    'overdue',(select count(*) from public.reminders where (metadata->>'evaluated_as_of')::date=p_as_of and reminder_type in ('overdue_escalation','overdue_repeat')),
    'management_escalations',(select count(*) from public.reminders where (metadata->>'evaluated_as_of')::date=p_as_of and escalation_level>=3));
end $$;

grant execute on function public.evaluate_remediation_reminders_v1(date), public.dispatch_due_reminders_v1(timestamptz,integer),
  public.run_reminder_cycle_v1(date,boolean) to service_role;
notify pgrst,'reload schema';
commit;
