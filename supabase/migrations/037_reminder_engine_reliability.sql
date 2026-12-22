-- 037 — Reminder engine reliability (fixes the independent reviews of 036 and 037: F1–F17, N1–N7).
-- Apply together with 036. Never re-run 036 or 008 on their own afterwards: they put back older rules.
-- Replaces the evaluator and dispatcher from 008. Each reminder now belongs to a STAGE for one action
-- and one due date, so nothing is lost after a missed run or an extension, and nothing is sent twice:
--   owner_pre     before due, nearest configured day only          -> owner (else BU maker)
--   owner_due     on the due date, or the first run after it       -> owner (else BU maker)
--   owner_repeat  every N days while overdue, up to a maximum      -> owner (else BU maker)
--   hod_pre       from D-14 (configurable)                         -> HOD
--   hod_overdue   N days overdue                                   -> HOD
--   hoc_overdue   N days after the HOD escalation was SENT         -> Head of Compliance (owner decision 22 Dec 2026)
-- If the business unit has nobody in the role, the reminder goes to the Head of Compliance and says why.
-- If nobody at all can receive it, it is marked failed, raised in the alert panel and retried next run.
-- Cut-over note: this removes service_role access to the engine, so the n8n Reminder workflow must be
-- switched off before 036/037 are applied to an environment (docs/AUTOMATION_CUTOVER.md).

begin;

-- 1. Reminder identity: stage + due date -------------------------------------------------------
alter table public.reminders
  add column if not exists stage text,
  add column if not exists due_date date,        -- the action's effective due date this reminder is about
  add column if not exists days_to_due integer,  -- when it was queued; negative = overdue
  add column if not exists as_of_date date,      -- business date (Malaysia) it was queued for
  add column if not exists sent_for_date date;   -- business date (Malaysia) it was delivered

update public.reminders set
  stage = case when reminder_type = 'upcoming_due' and escalation_level = 1 then 'hod_pre'
               when reminder_type = 'overdue_escalation' and recipient_role = 'head_compliance' then 'hoc_overdue'
               when reminder_type = 'upcoming_due' then 'owner_pre'
               when reminder_type = 'due_date' then 'owner_due'
               when reminder_type = 'overdue_repeat' then 'owner_repeat'
               when reminder_type = 'overdue_escalation' and escalation_level = 1 then 'hod_overdue'
               else 'legacy' end,
  due_date = (payload->>'effective_due_date')::date,
  days_to_due = (payload->>'days_to_due')::int,
  as_of_date = (metadata->>'evaluated_as_of')::date,
  sent_for_date = case when status = 'sent' then (metadata->>'evaluated_as_of')::date end
where entity_type = 'remediation_action' and stage is null;

create index if not exists reminders_stage_idx on public.reminders(entity_id, due_date, stage);

-- 2. Settings: repeat interval in whole days (the run is daily; the old "hours" field was never read) --
update public.automation_setting_catalog set
  value_schema  = (value_schema  - 'owner_repeat_every_hours') || '{"owner_repeat_every_days":{"type":"int","min":1,"max":30}}'::jsonb,
  default_value = (default_value - 'owner_repeat_every_hours') || '{"owner_repeat_every_days":1}'::jsonb,
  description = 'Days before the due date the owner is reminded, when the HOD is alerted, how many days overdue before escalation to the HOD, how many days after that escalation it goes to the Head of Compliance, and how often the owner is reminded while overdue.'
where setting_key = 'reminders.remediation';

-- Accepts a value saved in the old "hours" format (e.g. when an older version is proposed again).
create or replace function public.normalize_automation_setting(p_key text, p_value jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select case when p_key = 'reminders.remediation' and jsonb_typeof(p_value->'owner_repeat_every_hours') = 'number' and not p_value ? 'owner_repeat_every_days'
    then (p_value - 'owner_repeat_every_hours')
      || jsonb_build_object('owner_repeat_every_days', greatest(1, ceil((p_value->>'owner_repeat_every_hours')::numeric/24)::bigint))
    else p_value end
$$;

update public.automation_settings set status = 'withdrawn', reviewed_at = now(),
  review_comment = 'Withdrawn by migration 037: the setting format changed; please propose again'
where setting_key = 'reminders.remediation' and status = 'pending_approval' and value ? 'owner_repeat_every_hours';

do $$
declare v_old public.automation_settings%rowtype;
begin
  select * into v_old from public.automation_settings
   where setting_key = 'reminders.remediation' and status = 'active' and value ? 'owner_repeat_every_hours' for update;
  if found then
    update public.automation_settings set status = 'superseded' where id = v_old.id;
    insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at,review_comment)
    select v_old.setting_key, max(version)+1,
      public.normalize_automation_setting(v_old.setting_key, v_old.value),
      'active', 'Repeat interval converted from hours to days (migration 037)', now(), 'System conversion'
    from public.automation_settings where setting_key = v_old.setting_key;
    insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,before_state,metadata)
    values ('system','automation_setting_converted','automation_setting',v_old.setting_key,'automation',v_old.value,'{"source":"migration 037"}');
  end if;
end $$;

-- 3. Approver independence (owner decision 22 Dec 2026): Head of Compliance approves, does not propose --
with d as (delete from public.role_permissions where role = 'head_compliance' and permission = 'settings_propose' returning role, permission)
insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,before_state,metadata)
select 'system','role_permission_removed','role_permission',role,'administration',to_jsonb(d),'{"source":"migration 037, owner decision 22 Dec 2026"}' from d;
-- Restores what the rollback file takes away, so 037 can be applied again after a rollback.
insert into public.role_permissions(role, permission) values ('head_compliance','settings_approve'),('head_compliance','automation_run'),
  ('admin','settings_propose'),('admin','automation_run'),('compliance_manager','settings_propose') on conflict do nothing;

-- 4. Validation: readable errors; whole numbers only ---------------------------------------------
create or replace function public.validate_automation_setting(p_key text, p_value jsonb)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_schema jsonb; f record; v jsonb; e jsonb;
begin
  select value_schema into v_schema from public.automation_setting_catalog where setting_key = p_key;
  if v_schema is null then raise exception 'Unknown setting %', p_key; end if;
  if p_value is null or jsonb_typeof(p_value) <> 'object' then raise exception 'Setting value must be an object'; end if;
  if exists (select 1 from jsonb_object_keys(p_value) k where not v_schema ? k) then
    raise exception 'Setting % has an unknown field', p_key;
  end if;
  for f in select key, value from jsonb_each(v_schema) loop
    v := p_value -> f.key;
    if v is null then raise exception 'Field % is required', f.key; end if;
    case f.value->>'type'
      when 'bool' then
        if jsonb_typeof(v) <> 'boolean' then raise exception 'Field % must be true or false', f.key; end if;
      when 'int' then
        if v::text !~ '^-?[0-9]{1,9}$' then
          raise exception 'Field % must be a whole number from % to %', f.key, f.value->>'min', f.value->>'max';
        elsif (v::text)::int not between (f.value->>'min')::int and (f.value->>'max')::int then
          raise exception 'Field % must be a whole number from % to %', f.key, f.value->>'min', f.value->>'max';
        end if;
      when 'int_list' then
        if jsonb_typeof(v) <> 'array' then raise exception 'Field % must be a list of 1 to 10 numbers', f.key; end if;
        if jsonb_array_length(v) not between 1 and 10 then raise exception 'Field % must be a list of 1 to 10 numbers', f.key; end if;
        for e in select value from jsonb_array_elements(v) loop
          if e::text !~ '^-?[0-9]{1,9}$' then
            raise exception 'Field % values must be whole numbers from % to %', f.key, f.value->>'min', f.value->>'max';
          elsif (e::text)::int not between (f.value->>'min')::int and (f.value->>'max')::int then
            raise exception 'Field % values must be whole numbers from % to %', f.key, f.value->>'min', f.value->>'max';
          end if;
        end loop;
      else raise exception 'Unsupported schema type for %', f.key;
    end case;
  end loop;
end $$;

-- Regulatory settings cannot be changed until "stricter only" limits exist for them (F9).
create or replace function public.assert_setting_changeable(p_key text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if exists (select 1 from public.automation_setting_catalog where setting_key = p_key and regulatory_locked) then
    raise exception 'This setting is fixed by regulation and cannot be changed here';
  end if;
end $$;

-- 5. Rules generated from the settings, one per stage ---------------------------------------------
create or replace function public.remediation_rules_from_settings()
returns table(name text, trigger_type text, off int, lvl int, rtype text, rrole text, rep int, maxr int, cond jsonb, msg text)
language sql stable security definer set search_path = '' as $$
  with n as (select v, (v->>'hod_alert_days_before_due')::int hod_alert, (v->>'hod_escalation_days_overdue')::int hod_over,
                    (v->>'head_compliance_escalation_days_after_hod')::int hoc_after,
                    (v->>'owner_repeat_every_days')::int rep, (v->>'owner_repeat_max')::int maxr
             from (select public.get_active_setting('reminders.remediation') v) s)
  select distinct case when d = 0 then 'Owner reminder on due date' else 'Owner reminder '||d||' days before due' end,
         case when d = 0 then 'on_due' else 'before_due' end, d, 0, 'entity_owner', null::text, null::int, 1,
         jsonb_build_object('stage', case when d = 0 then 'owner_due' else 'owner_pre' end),
         'Action {{action_title}} {{due_text}}.'
    from n, lateral (select (x::text)::int d from jsonb_array_elements(n.v->'owner_reminder_days_before_due') x) l
  union all
  select 'HOD alert before due','before_due',hod_alert,1,'role','bu_head',null,1,'{"stage":"hod_pre"}'::jsonb,
         'HOD alert: action {{action_title}} {{due_text}}.' from n
  union all
  select 'Overdue escalation to HOD','overdue',hod_over,1,'role','bu_head',null,1,'{"stage":"hod_overdue"}'::jsonb,
         'Escalated to HOD: action {{action_title}} {{due_text}} and is overdue.' from n
  union all
  select 'Overdue escalation to Head of Compliance','overdue',hoc_after,2,'role','head_compliance',null,1,
         '{"stage":"hoc_overdue","offset_basis":"days_after_hod_escalation"}'::jsonb,
         'Escalated to Head of Compliance: action {{action_title}} {{due_text}} and is still overdue after the HOD was alerted.' from n
  union all
  select 'Overdue repeat reminder to owner','overdue',1,0,'entity_owner',null,rep*24,maxr,'{"stage":"owner_repeat","repeat":true}'::jsonb,
         'Reminder: action {{action_title}} {{due_text}} and is still overdue.' from n where maxr > 0
$$;

-- 6. Who receives it -----------------------------------------------------------------------------
create or replace function public.resolve_remediation_recipient(p_stage text, p_owner uuid, p_bu uuid)
returns table(rtype text, user_id uuid, rrole text, bu uuid, note text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_maker boolean := exists (select 1 from public.user_roles u where u.role='bu_maker' and u.business_unit_id=p_bu and u.is_active);
  v_head  boolean := exists (select 1 from public.user_roles u where u.role='bu_head'  and u.business_unit_id=p_bu and u.is_active);
  v_hoc   boolean := exists (select 1 from public.user_roles u where u.role='head_compliance' and u.is_active);
begin
  if p_stage like 'owner%' then
    if p_owner is not null and exists (select 1 from public.user_roles u where u.user_id=p_owner and u.is_active) then
      return query select 'entity_owner'::text, p_owner, null::text, p_bu, null::text; return;
    elsif v_maker then
      return query select 'role'::text, null::uuid, 'bu_maker'::text, p_bu, null::text; return;
    elsif v_head then
      return query select 'role'::text, null::uuid, 'bu_head'::text, p_bu, 'Sent to the HOD because the action has no active owner.'::text; return;
    end if;
  elsif p_stage like 'hod%' and v_head then
    return query select 'role'::text, null::uuid, 'bu_head'::text, p_bu, null::text; return;
  end if;
  if v_hoc then
    return query select 'role'::text, null::uuid, 'head_compliance'::text, p_bu,
      case when p_stage like 'hoc%' then null when p_stage like 'hod%' then 'Sent to the Head of Compliance because the business unit has no active HOD.'
           else 'Sent to the Head of Compliance because the business unit has no active owner, maker or HOD.' end::text;
  end if;
end $$;

create or replace function public.render_reminder_message(p_template text, p_title text, p_due date, p_as_of date)
returns text language sql immutable set search_path = '' as $$
  select replace(replace(p_template,'{{due_text}}',
    case when p_due - p_as_of > 1 then 'is due in '||(p_due - p_as_of)||' days'
         when p_due - p_as_of = 1 then 'is due tomorrow'
         when p_due = p_as_of then 'is due today'
         else 'was due on '||to_char(p_due,'DD Mon YYYY') end), '{{action_title}}', p_title)
$$;

-- 7. Evaluator ------------------------------------------------------------------------------------
create or replace function public.evaluate_remediation_reminders_v1(p_as_of date default current_date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a record; r record; v_days int; v_stage text; v_off int; v_fire boolean; v_key text; v_count int; v_last date; v_id uuid;
  v_generated int := 0; v_action_generated int; v_failed int := 0; v_errors jsonb := '[]'::jsonb;
begin
  -- Without usable rules every run would look fine and send nothing.
  if not exists (select 1 from public.escalation_rules e where e.is_active and e.module_key='compliance'
                  and e.entity_type='remediation_action' and e.conditions ? 'stage') then
    raise exception 'No active reminder rules: the settings have not been applied to the reminder engine';
  end if;
  for a in select x.id, x.action_title, x.severity, x.owner_business_unit_id, coalesce(x.revised_due_date,x.due_date) due
             from public.remediation_actions x where x.status not in ('closed','cancelled') order by x.id
  loop
    v_action_generated := 0;
    begin   -- one faulty action must not stop the others
      v_days := a.due - p_as_of;
      for r in select e.*, e.conditions->>'stage' st from public.escalation_rules e
                where e.is_active and e.module_key='compliance' and e.entity_type='remediation_action' and e.conditions ? 'stage'
                order by array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], e.conditions->>'stage'), e.trigger_offset_days
      loop
        v_stage := r.st; v_off := r.trigger_offset_days; v_fire := false;
        v_key := a.id||':'||v_stage||':'||a.due;
        select count(*), max(m.as_of_date) into v_count, v_last from public.reminders m
         where m.entity_type='remediation_action' and m.entity_id=a.id and m.due_date=a.due and m.stage=v_stage and m.status<>'cancelled';

        if v_stage = 'owner_pre' then
          -- Nearest configured day only, and only if nothing was sent since that day was reached.
          v_key := v_key||':'||v_off;
          v_fire := v_days between 1 and v_off
            and v_off = (select min(e2.trigger_offset_days) from public.escalation_rules e2 where e2.is_active and e2.module_key='compliance'
                          and e2.entity_type='remediation_action' and e2.conditions->>'stage'='owner_pre' and e2.trigger_offset_days >= v_days)
            and not exists (select 1 from public.reminders m where m.entity_type='remediation_action' and m.entity_id=a.id
                             and m.due_date=a.due and m.stage='owner_pre' and m.status<>'cancelled' and m.days_to_due <= v_off);
        elsif v_stage = 'owner_due' then
          v_fire := v_days <= 0 and v_count = 0
            and not exists (select 1 from public.reminders m where m.entity_type='remediation_action' and m.entity_id=a.id
                             and m.due_date=a.due and m.stage='owner_repeat' and m.status<>'cancelled');
        elsif v_stage = 'owner_repeat' then
          v_key := v_key||':'||p_as_of;
          select max(m.as_of_date) into v_last from public.reminders m where m.entity_type='remediation_action' and m.entity_id=a.id
             and m.due_date=a.due and m.stage in ('owner_due','owner_repeat') and m.status<>'cancelled';
          v_fire := v_days <= -1 and v_count < r.max_repeats
            and (v_last is null or p_as_of - v_last >= r.repeat_interval_hours/24);
        elsif v_stage = 'hod_pre' then
          v_fire := v_days between 0 and v_off and v_count = 0;
        elsif v_stage = 'hod_overdue' then
          v_fire := v_days <= -v_off and v_count = 0;
        elsif v_stage = 'hoc_overdue' then
          v_fire := v_days < 0 and v_count = 0 and exists (select 1 from public.reminders m where m.entity_type='remediation_action'
             and m.entity_id=a.id and m.due_date=a.due and m.stage='hod_overdue' and m.status='sent' and p_as_of - m.sent_for_date >= v_off);
        end if;
        continue when not coalesce(v_fire,false);

        v_id := null;
        insert into public.reminders(entity_type,entity_id,reminder_type,channel,scheduled_for,status,escalation_level,payload,
          escalation_rule_id,recipient_type,recipient_role,recipient_business_unit_id,repeat_number,dedupe_key,metadata,
          stage,due_date,days_to_due,as_of_date)
        values ('remediation_action',a.id,
          case v_stage when 'owner_pre' then 'upcoming_due' when 'hod_pre' then 'upcoming_due' when 'owner_due' then 'due_date'
                       when 'owner_repeat' then 'overdue_repeat' else 'overdue_escalation' end,
          r.channel,(p_as_of + time '09:00') at time zone 'Asia/Kuala_Lumpur','pending',r.escalation_level,
          jsonb_build_object('action_id',a.id,'action_title',a.action_title,'severity',a.severity,'effective_due_date',a.due,
            'days_to_due',v_days,'rule_name',r.name,'template',r.message_template,
            'message',public.render_reminder_message(r.message_template,a.action_title,a.due,p_as_of)),
          r.id,r.recipient_type,r.recipient_role,a.owner_business_unit_id,v_count+1,v_key,
          jsonb_build_object('evaluated_as_of',p_as_of,'engine_version','automation-a-v2'),v_stage,a.due,v_days,p_as_of)
        on conflict (dedupe_key) where dedupe_key is not null do nothing returning id into v_id;

        if v_id is not null then
          v_action_generated := v_action_generated + 1;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
          values (v_id,'queued',r.channel,r.recipient_type,coalesce(r.recipient_role,'owner'),1,'pending',jsonb_build_object('as_of',p_as_of,'stage',v_stage));
          insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
          values ('system','reminder_queued','reminder',v_id::text,'compliance',
            jsonb_build_object('action_id',a.id,'stage',v_stage,'level',r.escalation_level,'due_date',a.due),jsonb_build_object('rule_id',r.id,'as_of',p_as_of));
        end if;
      end loop;
      v_generated := v_generated + v_action_generated;
    exception when others then
      v_failed := v_failed + 1;
      if v_failed <= 10 then v_errors := v_errors || jsonb_build_object('action_id',a.id,'error',left(sqlerrm,300)); end if;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'as_of',p_as_of,'generated',v_generated,'failed',v_failed,'errors',v_errors,
    'pending_total',(select count(*) from public.reminders where status='pending'));
end $$;

-- 8. Dispatcher -----------------------------------------------------------------------------------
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
      if r.entity_type = 'remediation_action' and r.stage is not null and r.stage <> 'legacy' then
        select x.action_title, x.owner_id, x.owner_business_unit_id, x.status, coalesce(x.revised_due_date,x.due_date) due
          into a from public.remediation_actions x where x.id = r.entity_id;
        if not found or a.status in ('closed','cancelled') or a.due is distinct from r.due_date then
          update public.reminders set status='cancelled', dedupe_key=null, error_message=null where id=r.id;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,payload)
          values (r.id,'cancelled',r.channel,r.recipient_type,v_n,'cancelled','{"reason":"Action closed or due date changed"}');
          v_cancelled := v_cancelled + 1; continue;
        end if;
        select * into t from public.resolve_remediation_recipient(r.stage, a.owner_id, a.owner_business_unit_id);
        if not found then raise exception 'No active user can receive this reminder (stage %)', r.stage; end if;
        v_msg := coalesce(public.render_reminder_message(r.payload->>'template', a.action_title, a.due, v_date), v_msg)
                 || coalesce(' '||t.note,'');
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
        jsonb_build_object('action_id',r.entity_id,'stage',r.stage,'escalation_level',r.escalation_level,'repeat_number',r.repeat_number));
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
  e := public.evaluate_remediation_reminders_v1(p_as_of);
  if p_dispatch then
    -- After a delivery gap, send only the newest waiting reminder per action and audience, not the backlog.
    with waiting as (
      select r.id, row_number() over (partition by r.entity_id, split_part(r.stage,'_',1)
               order by r.as_of_date desc, array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], r.stage) desc) n
        from public.reminders r where r.entity_type='remediation_action' and r.status in ('pending','failed') and r.stage <> 'legacy'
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

-- 9. Job runner: honest status, one run at a time -----------------------------------------------------
create or replace function public.automation_run_job(p_job_key text, p_source text, p_user uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_run bigint; v_result jsonb; v_ok boolean; v_error text; v_as_of date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
begin
  if p_job_key <> 'reminder_cycle' then raise exception 'Unknown automation job %', p_job_key; end if;
  perform pg_advisory_xact_lock(hashtextextended('noventra_automation:'||p_job_key, 0));
  insert into public.automation_job_runs(job_key,trigger_source,triggered_by) values (p_job_key,p_source,p_user) returning id into v_run;
  if not coalesce((public.get_active_setting('scheduler.reminder_cycle')->>'enabled')::boolean, false) then
    update public.automation_job_runs set status='skipped', finished_at=clock_timestamp(), result='{"reason":"disabled in settings"}' where id=v_run;
    return jsonb_build_object('ok', true, 'run_id', v_run, 'status', 'skipped');
  end if;
  begin
    v_result := public.run_reminder_cycle_v1(v_as_of, true);
    v_ok := coalesce((v_result->>'ok')::boolean, false);
    if not v_ok then
      v_error := format('%s reminder(s) or action(s) failed, %s not dispatched. First error: %s',
        v_result->>'failed', v_result->>'not_dispatched', coalesce(v_result#>>'{errors,0,error}','none recorded'));
    end if;
  exception when others then
    v_ok := false; v_error := left(sqlerrm,2000); v_result := jsonb_build_object('sqlstate',sqlstate);
  end;
  update public.automation_job_runs set status = case when v_ok then 'succeeded' else 'failed' end,
    finished_at=clock_timestamp(), result=v_result, error_message=v_error where id=v_run;
  if not v_ok then
    insert into public.workflow_error_events(workflow_id,workflow_name,execution_id,execution_mode,failed_node,error_message,payload)
    values ('automation:'||p_job_key,'Noventra Automation | Reminder cycle',v_run::text,p_source,'run_reminder_cycle_v1',v_error,v_result);
  end if;
  return v_result || jsonb_build_object('ok',v_ok,'run_id',v_run,'status',case when v_ok then 'succeeded' else 'failed' end)
    || case when v_error is null then '{}'::jsonb else jsonb_build_object('error',v_error) end;
end $$;

-- 10. Watchdog: a run that never happened, or was cancelled by a timeout, leaves no row of its own ------
create or replace function public.automation_health()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s jsonb := public.get_active_setting('scheduler.reminder_cycle'); v_since timestamptz; v_local timestamp; v_expected timestamptz; v_missed boolean := false;
begin
  select reviewed_at into v_since from public.automation_settings where setting_key='scheduler.reminder_cycle' and status='active';
  if (s->>'enabled')::boolean then
    v_local := (now() at time zone 'Asia/Kuala_Lumpur')::date + make_interval(hours=>(s->>'run_hour_myt')::int, mins=>(s->>'run_minute')::int);
    if v_local > now() at time zone 'Asia/Kuala_Lumpur' then v_local := v_local - interval '1 day'; end if;
    v_expected := v_local at time zone 'Asia/Kuala_Lumpur';
    if v_since is not null and v_expected < v_since then v_expected := null; end if;  -- setting changed after that time
    v_missed := v_expected is not null and now() > v_expected + interval '15 minutes' and not exists (
      select 1 from public.automation_job_runs j where j.job_key='reminder_cycle' and j.started_at >= v_expected - interval '1 minute'
         and (j.trigger_source='schedule' or j.status='succeeded'));
  end if;
  return jsonb_build_object('enabled',(s->>'enabled')::boolean,'last_expected_at',v_expected,'missed',v_missed,
    'last_success_at',(select max(started_at) from public.automation_job_runs where job_key='reminder_cycle' and status='succeeded'));
end $$;

create or replace function public.automation_watchdog()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare h jsonb := public.automation_health(); v_ref text;
begin
  if (h->>'missed')::boolean then
    v_ref := 'missed:'||(h->>'last_expected_at');
    if not exists (select 1 from public.workflow_error_events where workflow_id='automation:reminder_cycle' and execution_id=v_ref) then
      insert into public.workflow_error_events(workflow_id,workflow_name,execution_id,execution_mode,failed_node,error_message,payload)
      values ('automation:reminder_cycle','Noventra Automation | Reminder cycle',v_ref,'watchdog','schedule',
        'The daily reminder run did not run or did not finish. Use "Run now", or the next daily run will catch up.',h);
    end if;
  end if;
  return h;
end $$;

create or replace function public.sync_automation_schedule()
returns text language plpgsql security definer set search_path = '' as $$
declare s jsonb := public.get_active_setting('scheduler.reminder_cycle'); v_cron text;
begin
  v_cron := (s->>'run_minute')::int || ' ' || (((s->>'run_hour_myt')::int + 16) % 24) || ' * * *';
  perform cron.unschedule(jobid) from cron.job where jobname in ('noventra_reminder_cycle','noventra_automation_watchdog');
  perform cron.schedule('noventra_reminder_cycle', v_cron, 'select public.automation_run_job(''reminder_cycle'',''schedule'',null)');
  perform cron.schedule('noventra_automation_watchdog', '*/30 * * * *', 'select public.automation_watchdog()');
  return v_cron;
end $$;

-- 11. Browser RPCs ----------------------------------------------------------------------------------
create or replace function public.get_automation_settings_v1()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_app_permission('settings_view');
  return jsonb_build_object(
    'settings', coalesce((select jsonb_agg(jsonb_build_object(
        'setting_key', c.setting_key, 'title', c.title, 'description', c.description, 'module_key', c.module_key,
        'value_schema', c.value_schema, 'regulatory_locked', c.regulatory_locked,
        'active', (select jsonb_build_object('version',s.version,'value',s.value,'approved_at',s.reviewed_at,'approved_by',s.reviewed_by)
                   from public.automation_settings s where s.setting_key=c.setting_key and s.status='active'),
        'pending', (select jsonb_build_object('id',s.id,'version',s.version,'value',s.value,'reason',s.change_reason,
                     'proposed_by',s.proposed_by,'proposed_at',s.proposed_at)
                    from public.automation_settings s where s.setting_key=c.setting_key and s.status='pending_approval'),
        'history', (select coalesce(jsonb_agg(jsonb_build_object('version',s.version,'status',s.status,'value',s.value,
                     'reason',s.change_reason,'proposed_by',s.proposed_by,'reviewed_by',s.reviewed_by,'reviewed_at',s.reviewed_at,
                     'review_comment',s.review_comment) order by s.version desc),'[]'::jsonb)
                    from public.automation_settings s where s.setting_key=c.setting_key)
      ) order by c.module_key, c.setting_key) from public.automation_setting_catalog c), '[]'::jsonb),
    'schedule', (select jsonb_build_object('cron', j.schedule, 'active', j.active) from cron.job j where j.jobname='noventra_reminder_cycle'),
    'health', public.automation_health(),
    'recent_runs', coalesce((select jsonb_agg(to_jsonb(r) order by r.started_at desc) from
        (select id, job_key, trigger_source, started_at, finished_at, status, result, error_message
           from public.automation_job_runs order by started_at desc limit 20) r), '[]'::jsonb));
end $$;

create or replace function public.propose_automation_setting_v1(p_setting_key text, p_value jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_row public.automation_settings%rowtype; v_next int;
begin
  perform public.require_app_permission('settings_propose');
  if nullif(trim(p_reason),'') is null then raise exception 'A reason for the change is required'; end if;
  perform public.assert_setting_changeable(p_setting_key);
  p_value := public.normalize_automation_setting(p_setting_key, p_value);
  perform public.validate_automation_setting(p_setting_key, p_value);
  if exists (select 1 from public.automation_settings where setting_key=p_setting_key and status='pending_approval') then
    raise exception 'A change to this setting is already waiting for approval';
  end if;
  if public.get_active_setting(p_setting_key) = p_value then raise exception 'The proposed value is the same as the active value'; end if;
  select coalesce(max(version),0)+1 into v_next from public.automation_settings where setting_key=p_setting_key;
  begin
    insert into public.automation_settings(setting_key,version,value,status,change_reason,proposed_by)
    values (p_setting_key, v_next, p_value, 'pending_approval', trim(p_reason), auth.uid()) returning * into v_row;
  exception when unique_violation then
    raise exception 'A change to this setting is already waiting for approval';
  end;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state)
  values (auth.uid(),'user','automation_setting_proposed','automation_setting',v_row.id::text,'automation',to_jsonb(v_row));
  return jsonb_build_object('ok',true,'id',v_row.id,'setting_key',p_setting_key,'version',v_next,'status','pending_approval');
end $$;

create or replace function public.review_automation_setting_v1(p_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
      elsif v_row.setting_key = 'scheduler.reminder_cycle' then
        v_effect := jsonb_build_object('cron', public.sync_automation_schedule());
      end if;
    end if;
  end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user','automation_setting_'||case v_decision when 'approve' then 'approved' when 'reject' then 'rejected' else 'withdrawn' end,
          'automation_setting',v_row.id::text,'automation',jsonb_build_object('active_value',v_before),to_jsonb(v_row),v_effect);
  return jsonb_build_object('ok',true,'id',v_row.id,'status',v_row.status) || v_effect;
end $$;

-- 12. Business unit users see their own unit's items ----------------------------------------------------
-- 019 cut the newest 200 reminders / 150 actions of the whole organisation first and filtered by unit after,
-- so a busy unit could hide another unit's items. Filter by unit first. Makers do not see HOD-only alerts.
create or replace function public.get_phase3_7_workspace_v1()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_role text; v_bu uuid; v_data jsonb;
begin
  perform public.require_app_permission('page:regulatory','page:gap','page:remediation','page:reminders','page:cet');
  v_role := public.current_app_role(); v_bu := public.current_app_bu();
  v_data := public.get_phase3_7_workspace_core_v1();
  if v_role in ('bu_head','bu_maker') then
    v_data := jsonb_set(v_data, '{remediation,actions}', coalesce((
      select jsonb_agg(to_jsonb(a) || jsonb_build_object(
          'evidence', coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc) from public.evidence_items e where e.action_id = a.action_id), '[]'::jsonb),
          'extensions', coalesce((select jsonb_agg(to_jsonb(x) order by x.requested_at desc) from public.remediation_date_extensions x where x.action_id = a.action_id), '[]'::jsonb)
        ) order by a.updated_at desc)
      from (select * from public.remediation_action_summary_v1 s where s.owner_business_unit_id = v_bu order by s.updated_at desc limit 150) a), '[]'::jsonb));
    v_data := jsonb_set(v_data, '{reminders,queue}', coalesce((
      select jsonb_agg(to_jsonb(q) order by q.created_at desc)
      from (select r.* from public.reminder_engine_dashboard_v1 r join public.remediation_actions ra on ra.id = r.action_id
             where ra.owner_business_unit_id = v_bu
               and (v_role = 'bu_head' or coalesce(r.recipient_role,'') not in ('bu_head','head_compliance'))
             order by r.created_at desc limit 200) q), '[]'::jsonb));
    v_data := jsonb_set(v_data, '{gap}', '{"assessments":[],"findings":[]}'::jsonb);
    v_data := jsonb_set(v_data, '{cet}', '{"assessments":[],"items":[]}'::jsonb);
  end if;
  return v_data || jsonb_build_object('access_scope', case when v_role in ('bu_head','bu_maker') then 'business_unit' else 'all' end);
end $$;

-- 13. Grants ----------------------------------------------------------------------------------------
revoke all on function public.assert_setting_changeable(text), public.resolve_remediation_recipient(text,uuid,uuid),
  public.render_reminder_message(text,text,date,date), public.automation_health(), public.automation_watchdog(),
  public.evaluate_remediation_reminders_v1(date), public.dispatch_due_reminders_v1(timestamptz,integer),
  public.run_reminder_cycle_v1(date,boolean), public.normalize_automation_setting(text,jsonb)
  from public, anon, authenticated, service_role;
-- Rules come only from approved settings (F12): the server key can read but not edit them.
revoke insert, update, delete, truncate on table public.escalation_rules from service_role;

select public.sync_remediation_escalation_rules();
select public.sync_automation_schedule();

notify pgrst, 'reload schema';
commit;
