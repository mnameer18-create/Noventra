-- 043 — No remediation reminders or escalation while a response is under review (owner decision, 23 Dec 2026).
--   * From the BU's submission until the HOD or Compliance returns it, the action is not chased. Same rule as CET and issues (041).
--   * The due date does not move: a response returned after it is overdue and is chased at the next daily run.
--   * A pending extension request does not pause reminders.
begin;

drop view if exists public.reminder_subjects;   -- 044 adds a column, so a plain replace could not be run again
create view public.reminder_subjects with (security_invoker=true) as
  select 'remediation_action'::text entity_type, x.id, x.action_title title, x.severity, x.owner_id, x.owner_business_unit_id business_unit_id, coalesce(x.revised_due_date,x.due_date) due
    from public.remediation_actions x where x.status not in ('closed','cancelled')
     and not exists (select 1 from public.remediation_submissions r where r.action_id=x.id and r.stage in ('hod_review','compliance_review'))
  union all
  select 'cet_test', t.id, case t.kind when 'retest' then 'CET retest: ' else 'CET test: ' end||s.control_title, null, null, s.business_unit_id, t.due_date
    from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.status='due' and s.status<>'retired'
  union all
  select 'control_issue', i.id, case i.status when 'awaiting_bu' then 'Opening of control issue ' else 'Control issue ' end||'CIM-'||lpad(i.issue_no::text,greatest(4,length(i.issue_no::text)),'0')||': '||i.title,
         i.severity, null, i.business_unit_id, public.control_issue_deadline(i.status,i.due_date,i.created_at)
    from public.control_issues i where i.status in ('awaiting_bu','open');
revoke all on table public.reminder_subjects from public, anon, authenticated, service_role;

-- Dispatcher (041): only the recorded reason for a cancelled reminder changes.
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
          values (r.id,'cancelled',r.channel,r.recipient_type,v_n,'cancelled','{"reason":"No longer waiting for the Business Unit, or due date changed"}');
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
revoke all on function public.dispatch_due_reminders_v1(timestamptz,integer) from public, anon, authenticated, service_role;

notify pgrst, 'reload schema';
commit;
