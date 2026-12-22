-- 036 — Automation A foundation (DEC-038). First slice of the move off n8n (DEC-034 order step 1):
-- reminder cycle and failure alerts run inside the database.
--   * automation_setting_catalog: what can be configured, with validation limits.
--   * automation_settings: versioned values; maker proposes, a different checker approves;
--     one active version per key; revert = propose an older value again.
--   * automation_job_runs: every scheduled/manual run with result or error.
--   * Failures are also written to workflow_error_events (existing in-app alert panel, 023).
--   * pg_cron runs the reminder cycle daily at the configured Malaysian time.
--   * Reminder/escalation rules for remediation are generated from the active settings
--     into escalation_rules, so the existing tested engine (008) keeps doing the work.
-- No n8n change. Browser access only through permission-checked RPCs.

create extension if not exists pg_cron;

begin;

-- 1. Catalogue of configurable settings -------------------------------------------------
create table if not exists public.automation_setting_catalog (
  setting_key text primary key,
  title text not null,
  description text not null,
  module_key text not null,
  value_schema jsonb not null,          -- {field: {"type":"int","min":0,"max":90}}
  default_value jsonb not null,
  regulatory_locked boolean not null default false,  -- clients may only make it stricter
  created_at timestamptz not null default now()
);

create table if not exists public.automation_settings (
  id uuid primary key default gen_random_uuid(),
  setting_key text not null references public.automation_setting_catalog(setting_key),
  version integer not null check (version > 0),
  value jsonb not null,
  status text not null default 'pending_approval'
    check (status in ('pending_approval','active','superseded','rejected','withdrawn')),
  change_reason text not null check (length(trim(change_reason)) > 0),
  proposed_by uuid,
  proposed_at timestamptz not null default now(),
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_comment text,
  unique (setting_key, version),
  check (reviewed_by is null or proposed_by is null or reviewed_by <> proposed_by)
);
create unique index if not exists automation_settings_one_active
  on public.automation_settings(setting_key) where status = 'active';
create unique index if not exists automation_settings_one_pending
  on public.automation_settings(setting_key) where status = 'pending_approval';

create table if not exists public.automation_job_runs (
  id bigint generated always as identity primary key,
  job_key text not null,
  trigger_source text not null check (trigger_source in ('schedule','manual')),
  triggered_by uuid,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null default 'running' check (status in ('running','succeeded','failed','skipped')),
  result jsonb not null default '{}'::jsonb,
  error_message text
);
create index if not exists automation_job_runs_recent_idx on public.automation_job_runs(job_key, started_at desc);

alter table public.automation_setting_catalog enable row level security;
alter table public.automation_settings enable row level security;
alter table public.automation_job_runs enable row level security;
revoke all on public.automation_setting_catalog, public.automation_settings, public.automation_job_runs
  from public, anon, authenticated, service_role;

-- Settings rows are history: never deleted; only status/review fields change.
create or replace function public.automation_settings_guard()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Automation settings history cannot be deleted';
  end if;
  if new.setting_key <> old.setting_key or new.version <> old.version or new.value <> old.value
     or new.proposed_by is distinct from old.proposed_by or new.proposed_at <> old.proposed_at
     or new.change_reason <> old.change_reason then
    raise exception 'Automation setting versions are immutable; propose a new version';
  end if;
  return new;
end $$;
drop trigger if exists automation_settings_guard on public.automation_settings;
create trigger automation_settings_guard before update or delete on public.automation_settings
  for each row execute function public.automation_settings_guard();

-- 2. Catalogue content (Compliance module, flow v8 / DEC-010) ------------------------------
insert into public.automation_setting_catalog(setting_key,title,description,module_key,value_schema,default_value)
values
 ('scheduler.reminder_cycle','Daily reminder run',
  'Whether the daily reminder and escalation run is on, and the Malaysian time it runs.',
  'platform',
  '{"enabled":{"type":"bool"},"run_hour_myt":{"type":"int","min":0,"max":23},"run_minute":{"type":"int","min":0,"max":59}}',
  '{"enabled":true,"run_hour_myt":9,"run_minute":0}'),
 ('reminders.remediation','Remediation reminders and escalation',
  'Days before the due date the BU owner is reminded, when the HOD is alerted, overdue escalation to the HOD and then the Head of Compliance, and repeat reminders.',
  'compliance',
  '{"owner_reminder_days_before_due":{"type":"int_list","min":0,"max":60},"hod_alert_days_before_due":{"type":"int","min":0,"max":60},"hod_escalation_days_overdue":{"type":"int","min":1,"max":30},"head_compliance_escalation_days_after_hod":{"type":"int","min":1,"max":60},"owner_repeat_every_hours":{"type":"int","min":12,"max":168},"owner_repeat_max":{"type":"int","min":0,"max":20}}',
  '{"owner_reminder_days_before_due":[7,0],"hod_alert_days_before_due":14,"hod_escalation_days_overdue":1,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_hours":24,"owner_repeat_max":5}')
on conflict (setting_key) do update set title=excluded.title, description=excluded.description,
  value_schema=excluded.value_schema, default_value=excluded.default_value;

-- Initial active versions = catalogue defaults (system-seeded, no maker/checker).
insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at,review_comment)
select c.setting_key, 1, c.default_value, 'active', 'Initial default (migration 036)', now(), 'System default'
from public.automation_setting_catalog c
where not exists (select 1 from public.automation_settings s where s.setting_key = c.setting_key);

-- 3. Permissions -----------------------------------------------------------------------------
insert into public.role_permissions(role, permission) values
  ('admin','settings_view'),('admin','settings_propose'),('admin','automation_run'),
  ('head_compliance','settings_view'),('head_compliance','settings_propose'),('head_compliance','settings_approve'),('head_compliance','automation_run'),
  ('compliance_manager','settings_view'),('compliance_manager','settings_propose')
on conflict do nothing;

-- 4. Helpers -----------------------------------------------------------------------------------
create or replace function public.get_active_setting(p_key text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select s.value from public.automation_settings s where s.setting_key = p_key and s.status = 'active'),
    (select c.default_value from public.automation_setting_catalog c where c.setting_key = p_key))
$$;

-- Validates a proposed value against the catalogue schema; raises with a readable message.
create or replace function public.validate_automation_setting(p_key text, p_value jsonb)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_schema jsonb; f record; v jsonb; e jsonb;
begin
  select value_schema into v_schema from public.automation_setting_catalog where setting_key = p_key;
  if v_schema is null then raise exception 'Unknown setting %', p_key; end if;
  if jsonb_typeof(p_value) <> 'object' then raise exception 'Setting value must be an object'; end if;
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
        if jsonb_typeof(v) <> 'number' or (v::text)::numeric <> trunc((v::text)::numeric)
           or (v::text)::int < (f.value->>'min')::int or (v::text)::int > (f.value->>'max')::int then
          raise exception 'Field % must be a whole number from % to %', f.key, f.value->>'min', f.value->>'max';
        end if;
      when 'int_list' then
        if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) = 0 or jsonb_array_length(v) > 10 then
          raise exception 'Field % must be a list of 1 to 10 numbers', f.key;
        end if;
        for e in select value from jsonb_array_elements(v) loop
          if jsonb_typeof(e) <> 'number' or (e::text)::numeric <> trunc((e::text)::numeric)
             or (e::text)::int < (f.value->>'min')::int or (e::text)::int > (f.value->>'max')::int then
            raise exception 'Field % values must be whole numbers from % to %', f.key, f.value->>'min', f.value->>'max';
          end if;
        end loop;
      else raise exception 'Unsupported schema type for %', f.key;
    end case;
  end loop;
end $$;

-- The remediation reminder/escalation rules implied by the active setting.
create or replace function public.remediation_rules_from_settings()
returns table(name text, trigger_type text, off int, lvl int, rtype text, rrole text, rep int, maxr int, cond jsonb, msg text)
language sql stable security definer set search_path = '' as $$
  with s as (select public.get_active_setting('reminders.remediation') v),
  n as (select (v->>'hod_alert_days_before_due')::int hod_alert,
               (v->>'hod_escalation_days_overdue')::int hod_over,
               (v->>'hod_escalation_days_overdue')::int + (v->>'head_compliance_escalation_days_after_hod')::int hoc_over,
               (v->>'owner_repeat_every_hours')::int rep, (v->>'owner_repeat_max')::int maxr, v from s)
  select distinct case when d = 0 then 'Owner reminder on due date' else 'Owner reminder '||d||' days before due' end,
         case when d = 0 then 'on_due' else 'before_due' end, d, 0, 'entity_owner', null::text, null::int, 1, '{}'::jsonb,
         case when d = 0 then 'Action {{action_title}} is due today.' else 'Action {{action_title}} is due in '||d||' days.' end
    from n, lateral (select (x::text)::int d from jsonb_array_elements(n.v->'owner_reminder_days_before_due') x) l
  union all
  select 'HOD alert '||hod_alert||' days before due','before_due',hod_alert,1,'business_unit',null,null,1,'{}'::jsonb,
         'Action {{action_title}} is due in '||hod_alert||' days (HOD alert).' from n
  union all
  select 'Overdue escalation to HOD','overdue',hod_over,1,'business_unit',null,null,1,'{}'::jsonb,
         'Action {{action_title}} is overdue and is escalated to the HOD.' from n
  union all
  select 'Overdue escalation to Head of Compliance','overdue',hoc_over,2,'role','head_compliance',null,1,'{}'::jsonb,
         'Action {{action_title}} is still overdue and is escalated to the Head of Compliance.' from n
  union all
  select 'Overdue repeat reminder to owner','overdue',1,1,'entity_owner',null,rep,maxr,'{"repeat":true}'::jsonb,
         'Repeated reminder: action {{action_title}} remains overdue.' from n where maxr > 0
$$;

-- Writes those rules into escalation_rules (the engine from 008 reads them).
create or replace function public.sync_remediation_escalation_rules()
returns integer language plpgsql security definer set search_path = '' as $$
declare v_count int;
begin
  insert into public.escalation_rules(name,module_key,entity_type,trigger_type,trigger_offset_days,escalation_level,
    recipient_type,recipient_role,channel,repeat_interval_hours,max_repeats,conditions,message_template,is_active)
  select r.name,'compliance','remediation_action',r.trigger_type,r.off,r.lvl,r.rtype,r.rrole,'in_app',r.rep,r.maxr,
         r.cond||'{"source":"automation_settings"}'::jsonb,r.msg,true
    from public.remediation_rules_from_settings() r
  on conflict (name,module_key,entity_type) do update set trigger_type=excluded.trigger_type,
    trigger_offset_days=excluded.trigger_offset_days, escalation_level=excluded.escalation_level,
    recipient_type=excluded.recipient_type, recipient_role=excluded.recipient_role,
    repeat_interval_hours=excluded.repeat_interval_hours, max_repeats=excluded.max_repeats,
    conditions=excluded.conditions, message_template=excluded.message_template, is_active=true, updated_at=now();
  get diagnostics v_count = row_count;
  -- Rules no longer produced by the settings are switched off (kept: existing reminders reference them).
  update public.escalation_rules e set is_active = false, updated_at = now()
   where e.module_key = 'compliance' and e.entity_type = 'remediation_action' and e.is_active
     and not exists (select 1 from public.remediation_rules_from_settings() r where r.name = e.name);
  return v_count;
end $$;

-- Re-registers the daily pg_cron job at the configured time (MYT = UTC+8).
create or replace function public.sync_automation_schedule()
returns text language plpgsql security definer set search_path = '' as $$
declare s jsonb := public.get_active_setting('scheduler.reminder_cycle'); v_cron text;
begin
  v_cron := (s->>'run_minute')::int || ' ' || (((s->>'run_hour_myt')::int + 16) % 24) || ' * * *';
  perform cron.unschedule(jobid) from cron.job where jobname = 'noventra_reminder_cycle';
  perform cron.schedule('noventra_reminder_cycle', v_cron, 'select public.automation_run_job(''reminder_cycle'',''schedule'',null)');
  return v_cron;
end $$;

-- 5. Job runner: logs every run; failures go to the alert panel -------------------------------
create or replace function public.automation_run_job(p_job_key text, p_source text, p_user uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_run bigint; v_result jsonb; v_as_of date := (now() at time zone 'Asia/Kuala_Lumpur')::date;
begin
  if p_job_key <> 'reminder_cycle' then raise exception 'Unknown automation job %', p_job_key; end if;
  insert into public.automation_job_runs(job_key,trigger_source,triggered_by) values (p_job_key,p_source,p_user)
    returning id into v_run;
  if not coalesce((public.get_active_setting('scheduler.reminder_cycle')->>'enabled')::boolean, false) then
    update public.automation_job_runs set status='skipped', finished_at=now(), result='{"reason":"disabled in settings"}'
     where id = v_run;
    return jsonb_build_object('ok', true, 'run_id', v_run, 'status', 'skipped');
  end if;
  begin
    v_result := public.run_reminder_cycle_v1(v_as_of, true);
    update public.automation_job_runs set status = case when (v_result->>'ok')::boolean then 'succeeded' else 'failed' end,
      finished_at = now(), result = v_result,
      error_message = case when (v_result->>'ok')::boolean then null else 'Some reminders failed to dispatch' end
     where id = v_run;
    if not (v_result->>'ok')::boolean then
      insert into public.workflow_error_events(workflow_id,workflow_name,execution_id,execution_mode,failed_node,error_message,payload)
      values ('automation:'||p_job_key,'Noventra Automation | Reminder cycle',v_run::text,p_source,'dispatch',
              'Some reminders failed to dispatch', v_result);
    end if;
    return jsonb_build_object('ok', true, 'run_id', v_run, 'status', 'succeeded') || v_result;
  exception when others then
    -- The failed attempt's changes roll back; record the failure outside that work.
    update public.automation_job_runs set status='failed', finished_at=now(), error_message=left(sqlerrm,2000) where id = v_run;
    insert into public.workflow_error_events(workflow_id,workflow_name,execution_id,execution_mode,failed_node,error_message,payload)
    values ('automation:'||p_job_key,'Noventra Automation | Reminder cycle',v_run::text,p_source,'run_reminder_cycle_v1',
            left(sqlerrm,2000), jsonb_build_object('sqlstate',sqlstate));
    return jsonb_build_object('ok', false, 'run_id', v_run, 'status', 'failed', 'error', left(sqlerrm,2000));
  end;
end $$;

-- 6. Browser RPCs (permission-checked) ----------------------------------------------------------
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
  perform public.validate_automation_setting(p_setting_key, p_value);
  if exists (select 1 from public.automation_settings where setting_key=p_setting_key and status='pending_approval') then
    raise exception 'A change to this setting is already waiting for approval';
  end if;
  if public.get_active_setting(p_setting_key) = p_value then raise exception 'The proposed value is the same as the active value'; end if;
  select coalesce(max(version),0)+1 into v_next from public.automation_settings where setting_key=p_setting_key;
  insert into public.automation_settings(setting_key,version,value,status,change_reason,proposed_by)
  values (p_setting_key, v_next, p_value, 'pending_approval', trim(p_reason), auth.uid()) returning * into v_row;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state)
  values (auth.uid(),'user','automation_setting_proposed','automation_setting',v_row.id::text,'automation',to_jsonb(v_row));
  return jsonb_build_object('ok',true,'id',v_row.id,'setting_key',p_setting_key,'version',v_next,'status','pending_approval');
end $$;

create or replace function public.review_automation_setting_v1(p_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_row public.automation_settings%rowtype; v_before jsonb; v_decision text := lower(trim(p_decision)); v_effect jsonb := '{}'::jsonb;
begin
  if v_decision not in ('approve','reject','withdraw') then raise exception 'Decision must be approve, reject or withdraw'; end if;
  select * into v_row from public.automation_settings where id=p_id for update;
  if not found or v_row.status <> 'pending_approval' then raise exception 'No pending change found'; end if;
  if v_decision = 'withdraw' then
    if v_row.proposed_by is distinct from auth.uid() then raise exception 'Only the proposer can withdraw a change'; end if;
    perform public.require_app_permission('settings_propose');
    update public.automation_settings set status='withdrawn', reviewed_at=now(), review_comment=p_comment where id=p_id returning * into v_row;
  else
    perform public.require_app_permission('settings_approve');
    if v_row.proposed_by = auth.uid() then raise exception 'You cannot approve or reject your own change'; end if;
    if v_decision = 'reject' and nullif(trim(p_comment),'') is null then raise exception 'A comment is required to reject a change'; end if;
    select value into v_before from public.automation_settings where setting_key=v_row.setting_key and status='active';
    if v_decision = 'approve' then
      perform public.validate_automation_setting(v_row.setting_key, v_row.value);
      update public.automation_settings set status='superseded' where setting_key=v_row.setting_key and status='active';
      update public.automation_settings set status='active', reviewed_by=auth.uid(), reviewed_at=now(), review_comment=p_comment
       where id=p_id returning * into v_row;
      if v_row.setting_key = 'reminders.remediation' then
        v_effect := jsonb_build_object('rules_synced', public.sync_remediation_escalation_rules());
      elsif v_row.setting_key = 'scheduler.reminder_cycle' then
        v_effect := jsonb_build_object('cron', public.sync_automation_schedule());
      end if;
    else
      update public.automation_settings set status='rejected', reviewed_by=auth.uid(), reviewed_at=now(), review_comment=trim(p_comment)
       where id=p_id returning * into v_row;
    end if;
  end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user','automation_setting_'||case v_decision when 'approve' then 'approved' when 'reject' then 'rejected' else 'withdrawn' end,
          'automation_setting',v_row.id::text,'automation',jsonb_build_object('active_value',v_before),to_jsonb(v_row),v_effect);
  return jsonb_build_object('ok',true,'id',v_row.id,'status',v_row.status) || v_effect;
end $$;

create or replace function public.run_automation_job_now_v1(p_job_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb;
begin
  perform public.require_app_permission('automation_run');
  v_result := public.automation_run_job(p_job_key,'manual',auth.uid());
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state)
  values (auth.uid(),'user','automation_job_run_manually','automation_job',p_job_key,'automation',v_result);
  return v_result;
end $$;

-- 7. Grants: browser wrappers to authenticated only; everything else no direct caller ----------
revoke all on function public.automation_settings_guard(), public.get_active_setting(text),
  public.validate_automation_setting(text,jsonb), public.remediation_rules_from_settings(), public.sync_remediation_escalation_rules(),
  public.sync_automation_schedule(), public.automation_run_job(text,text,uuid),
  public.get_automation_settings_v1(), public.propose_automation_setting_v1(text,jsonb,text),
  public.review_automation_setting_v1(uuid,text,text), public.run_automation_job_now_v1(text)
  from public, anon, authenticated, service_role;
grant execute on function public.get_automation_settings_v1(), public.propose_automation_setting_v1(text,jsonb,text),
  public.review_automation_setting_v1(uuid,text,text), public.run_automation_job_now_v1(text) to authenticated;

comment on table public.automation_settings is 'Versioned automation settings (DEC-038 A). Maker proposes, different checker approves; history immutable.';
comment on table public.automation_job_runs is 'Log of scheduled and manual automation runs; failures also go to workflow_error_events.';

-- 8. Apply the defaults now: generate rules and register the daily schedule ------------------
select public.sync_remediation_escalation_rules();
select public.sync_automation_schedule();

notify pgrst, 'reload schema';
commit;
