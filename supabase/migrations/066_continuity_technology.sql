-- 066 — Business continuity and technology risk (DEC-069). Needs the shared base (065).
--   * Continuity: impact of each service (unit, HOD, Risk, and the Board for critical ones), plans, tests, disruptions with the BNM clock.
--   * Technology: evidence that the checks were done, outages against the downtime limits, new and changed services.
--   * continuity_services and continuity_plans hold approved versions only. Everything in progress is one row in resilience_items, moved step by step.
--   * resilience_actions() is the one place that says who may do what. The page shows it, and the server checks the same answer again.
--   * A failed test, a breached downtime limit, a late recovery or a check that found problems opens a control issue.
--   * Two switches, off for every client until Noventra turns them on (set_client_continuity_v1).
-- Sources: BNM BCM policy (19 Dec 2022) 9.9 to 9.12, 9.47 to 9.50, 10.2 to 10.5; BNM RMiT (25 Sep 2026) 10.31, 10.32, 10.35 and Appendix 5.
-- Safe to run again.
begin;

create or replace function pg_temp.patch(p_fn regprocedure, p_mark text, variadic p_pairs text[]) returns void language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn); i int; begin
  if position(p_mark in d)>0 then return; end if;
  for i in 1..array_length(p_pairs,1)/2 loop
    if position(p_pairs[i*2-1] in d)=0 then raise exception '% is not the version this migration expects (part %)', p_fn, i; end if;
    d := replace(d,p_pairs[i*2-1],p_pairs[i*2]);
  end loop; execute d; end $f$;

-- 1. Switches, roles, permissions -----------------------------------------------------------------------------------
do $$ begin
  if position('techrisk' in (select pg_get_constraintdef(oid) from pg_constraint where conname='client_profile_disabled_modules_check'))=0 then
    alter table public.client_profile drop constraint client_profile_disabled_modules_check;
    alter table public.client_profile add constraint client_profile_disabled_modules_check
      check (disabled_modules <@ array['ai','builder','reports','compliance','orm','registers','bcm','techrisk'] and not disabled_modules @> array['compliance','orm']);
    update public.client_profile set disabled_modules=disabled_modules||'{bcm,techrisk}' where not 'bcm'=any(disabled_modules);
    alter table public.client_profile alter column disabled_modules set default '{registers,bcm,techrisk}';
  end if; end $$;
insert into public.role_permissions(role,permission) select r,p from (values
  ('bu_maker','page:continuity'),('bu_head','page:continuity'),('risk_officer','page:continuity'),('tech_risk','page:continuity'),('management_approver','page:continuity'),('compliance_executive','page:continuity'),('compliance_manager','page:continuity'),('head_compliance','page:continuity'),
  ('bu_maker','page:technology'),('bu_head','page:technology'),('risk_officer','page:technology'),('tech_risk','page:technology'),('management_approver','page:technology'),('compliance_executive','page:technology'),('compliance_manager','page:technology'),('head_compliance','page:technology')) x(r,p) on conflict do nothing;
select pg_temp.patch('public.permission_enabled(text)','page:continuity','or (m=''registers'' and (','or (m in (''bcm'',''registers'') and p_permission=''page:continuity'') or (m in (''techrisk'',''registers'') and p_permission=''page:technology'')   -- both need the registers
       or (m=''registers'' and (');
select pg_temp.patch('public.save_client_profile_v1(jsonb)','techrisk','''registers'')','''registers'',''bcm'',''techrisk'')');
select pg_temp.patch('public.get_my_access_v1()','page:continuity','''page:orm'',','''page:orm'',''page:continuity'',''page:technology'',');
select pg_temp.patch('public.admin_list_users_v1()','page:continuity','then ''["risk_officer"]''::jsonb else','then ''["risk_officer"]''::jsonb || case when public.permission_enabled(''page:continuity'') or public.permission_enabled(''page:technology'') then ''["management_approver"]''::jsonb else ''[]''::jsonb end else');
create or replace function public.set_client_continuity_v1(p_bcm boolean, p_tech boolean) returns jsonb language plpgsql security definer set search_path to '' as $$   -- only Noventra may call this
declare b public.client_profile%rowtype; a public.client_profile%rowtype; begin
  select * into b from public.client_profile for update;
  if (p_bcm or p_tech) and 'registers'=any(b.disabled_modules) then raise exception 'Switch on the registers first'; end if;
  update public.client_profile set disabled_modules=array_remove(array_remove(b.disabled_modules,'bcm'),'techrisk')||case when p_bcm then '{}'::text[] else array['bcm'] end||case when p_tech then '{}'::text[] else array['techrisk'] end, updated_at=now() where singleton returning * into a;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state) values (auth.uid(),'system','client_modules_changed','client_profile','client','administration',to_jsonb(b),to_jsonb(a));
  return jsonb_build_object('bcm',coalesce(p_bcm,false),'techrisk',coalesce(p_tech,false)); end $$;

-- 2. The vendor promise, so that the chain check can compare it ---------------------------------------------------------
alter table public.register_vendors add column if not exists recovery_hours int check (recovery_hours between 0 and 8760);
select pg_temp.patch('public.register_clean(text,uuid,uuid,jsonb)','Vendor is back within','''exit_plan'',public.clean_text(p->>''exit_plan''))','''exit_plan'',public.clean_text(p->>''exit_plan''),''recovery_hours'',public.register_int(p->>''recovery_hours'',''Vendor is back within'',8760))');
select pg_temp.patch('public.apply_register_request(public.register_requests,jsonb)','next_review_on,recovery_hours','reason,next_review_on)','reason,next_review_on,recovery_hours)','make_interval(months=>v_months))::date)','make_interval(months=>v_months))::date,(d->>''recovery_hours'')::int)','next_review_on=excluded.next_review_on,','next_review_on=excluded.next_review_on,recovery_hours=excluded.recovery_hours,');
select pg_temp.patch('public.get_registers_v1()','''next_review_on'',s.next_review_on,''recovery_hours''','''next_review_on'',s.next_review_on,','''next_review_on'',s.next_review_on,''recovery_hours'',s.recovery_hours,');

-- 3. Records ----------------------------------------------------------------------------------------------------------------
create table if not exists public.continuity_services(
  id uuid primary key, no bigint generated always as identity unique, name text not null check (length(name)<=160), business_unit_id uuid not null references public.business_units(id), owner_user_id uuid not null references auth.users(id),
  impact int[] not null check (cardinality(impact)=4 and 1<=all(impact) and 5>=all(impact)), mtd_hours numeric(6,1) not null check (mtd_hours>0), rto_hours numeric(6,1) not null check (rto_hours>=0), rpo_hours numeric(6,1) check (rpo_hours>=0), needs text,
  critical boolean not null, reason text not null, board_on date, board_ref text, next_review_on date not null, look_again text,
  status text not null default 'active' check (status in ('active','retired')), approved_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (rto_hours<=mtd_hours));
create unique index if not exists continuity_services_name on public.continuity_services(lower(name)) where status='active';
create table if not exists public.continuity_service_uses(
  id uuid primary key default gen_random_uuid(), service_id uuid not null references public.continuity_services(id) on delete cascade, system_id uuid references public.register_systems(id), vendor_id uuid references public.register_vendors(id),
  check (num_nonnulls(system_id,vendor_id)=1), unique (service_id,system_id), unique (service_id,vendor_id));
create index if not exists continuity_service_uses_system on public.continuity_service_uses(system_id); create index if not exists continuity_service_uses_vendor on public.continuity_service_uses(vendor_id);
create table if not exists public.continuity_plans(
  id uuid primary key, no bigint generated always as identity unique, name text not null check (length(name)<=160), type text not null check (type in ('crisis','continuity','recovery')), business_unit_id uuid not null references public.business_units(id),
  owner_user_id uuid not null references auth.users(id), summary text not null, file_id uuid not null references public.workflow_files(id), version int not null default 1, next_review_on date not null, look_again text,
  status text not null default 'active' check (status in ('active','retired')), approved_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.continuity_plan_services(plan_id uuid not null references public.continuity_plans(id) on delete cascade, service_id uuid not null references public.continuity_services(id), primary key (plan_id,service_id));
create index if not exists continuity_plan_services_service on public.continuity_plan_services(service_id);
create table if not exists public.resilience_items(
  id uuid primary key default gen_random_uuid(), kind text not null check (kind in ('service','plan','test','disruption','evidence','outage','change')), no bigint, record_id uuid, action text not null default 'new' check (action in ('new','change','retire')),
  title text not null, business_unit_id uuid not null references public.business_units(id), owner_user_id uuid references auth.users(id),
  step text not null check (step in ('fix','hod','check','board','run','judge','level','respond','review','report','running','cause','bnm','live','done','stopped')), due_on date,
  plan_id uuid references public.continuity_plans(id), system_id uuid references public.register_systems(id), vendor_id uuid references public.register_vendors(id), event_id uuid references public.orm_events(id), parent_id uuid references public.resilience_items(id), issue_id uuid references public.control_issues(id),
  started_at timestamptz, detected_at timestamptz, ended_at timestamptz, data jsonb not null default '{}', file_id uuid references public.workflow_files(id), comment text,
  created_by uuid references auth.users(id), submitted_by uuid references auth.users(id), hod_by uuid, checked_by uuid, created_at timestamptz not null default now(), step_at timestamptz not null default now(), closed_at timestamptz,
  check (ended_at is null or ended_at>=started_at));
create unique index if not exists resilience_items_open on public.resilience_items(record_id) where kind in ('service','plan') and step not in ('done','stopped');
create unique index if not exists resilience_items_no on public.resilience_items(kind,no); create index if not exists resilience_items_record on public.resilience_items(record_id); create index if not exists resilience_items_plan on public.resilience_items(plan_id); create index if not exists resilience_items_system on public.resilience_items(system_id);
do $$ declare t text; begin
  foreach t in array array['test','disruption','evidence','outage','change'] loop execute format('create sequence if not exists public.resilience_no_%s',t); execute format('revoke all on sequence public.resilience_no_%s from public, anon, authenticated',t); end loop;
  foreach t in array array['continuity_services','continuity_service_uses','continuity_plans','continuity_plan_services','resilience_items'] loop
    execute format('alter table public.%I enable row level security',t); execute format('revoke all on public.%I from public, anon, authenticated',t);
    execute format('drop trigger if exists limit_text_length on public.%I',t); execute format('create trigger limit_text_length before insert or update on public.%I for each row execute function public.limit_text_length()',t); end loop; end $$;
alter table public.workflow_files drop constraint if exists workflow_files_entity_type_check;
alter table public.workflow_files add constraint workflow_files_entity_type_check check (entity_type in ('remediation_action','cet_test','control_issue','orm_event','orm_result','orm_report','orm_project','orm_business','register_contract','resilience_item'));
alter table public.workflow_decisions drop constraint if exists workflow_decisions_entity_type_check;
alter table public.workflow_decisions add constraint workflow_decisions_entity_type_check check (entity_type in ('remediation_submission','remediation_extension','cet_test','cet_schedule','control_issue','orm_event','orm_kri','orm_result','orm_report','orm_risk','orm_project','orm_business',
  'register_system','register_vendor','register_contract','compliance_control','control_link','resilience_item','continuity_service','continuity_plan'));
select pg_temp.patch('public.workflow_log(text,uuid,text,text,text,jsonb)','resilience_item','when p_type like ''register\_%'' then ''registers''','when p_type like ''register\_%'' then ''registers'' when p_type in (''resilience_item'',''continuity_service'',''continuity_plan'') then ''resilience''');
-- Control issues can now come from continuity and technology
do $$ declare c record; begin
  for c in select conname, pg_get_constraintdef(oid) d from pg_constraint where conrelid='public.control_issues'::regclass and contype='c' and (pg_get_constraintdef(oid) ~ '\msource\M|source_type|tags') loop
    if position('resilience_item' in c.d)>0 or position('technology_risk' in c.d)>0 or position('''Technology''' in c.d)>0 then continue; end if;
    execute format('alter table public.control_issues drop constraint %I',c.conname);
    execute format('alter table public.control_issues add constraint %I %s',c.conname,replace(replace(replace(c.d,'''orm_kri''::text','''orm_kri''::text, ''resilience_item''::text'),'''audit_finding''::text','''audit_finding''::text, ''continuity''::text, ''technology_risk''::text'),'''Crisis''::text','''Crisis''::text, ''Continuity''::text, ''Technology''::text'));
  end loop; end $$;
select pg_temp.patch('public.issue_source_default()','resilience_item','when new.source_type=''orm_kri'' then ''kri_breach''','when new.source_type=''orm_kri'' then ''kri_breach'' when new.source_type=''resilience_item'' then case when ''Crisis''=any(new.tags) then ''crisis'' when ''Technology''=any(new.tags) then ''technology_risk'' else ''continuity'' end');

-- 4. Settings. The limits can be stricter than BNM's, never looser -----------------------------------------------------------
insert into public.automation_setting_catalog(setting_key,title,description,module_key,value_schema,default_value) values
 ('reminders.continuity','Continuity and technology risk','Reviews, retests, downtime limits and the early warning, and the reminders and escalation for all of them.','resilience',
  '{"review_open_days_before":{"type":"int","min":30,"max":120},"review_every_months":{"type":"int","min":3,"max":12},"retest_within_days":{"type":"int","min":14,"max":365},"cause_within_days":{"type":"int","min":1,"max":30},"max_minutes_per_outage":{"type":"int","min":10,"max":120},"max_minutes_in_12_months":{"type":"int","min":30,"max":240},"early_warning_percent":{"type":"int","min":1,"max":5},"owner_reminder_days_before_due":{"type":"int_list","min":0,"max":60},"hod_escalation_days_overdue":{"type":"int","min":1,"max":30},"head_compliance_escalation_days_after_hod":{"type":"int","min":1,"max":60},"owner_repeat_every_days":{"type":"int","min":1,"max":30},"owner_repeat_max":{"type":"int","min":0,"max":20}}',
  '{"review_open_days_before":60,"review_every_months":12,"retest_within_days":180,"cause_within_days":5,"max_minutes_per_outage":120,"max_minutes_in_12_months":240,"early_warning_percent":5,"owner_reminder_days_before_due":[30,14,7,0],"hod_escalation_days_overdue":1,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":7,"owner_repeat_max":4}')
on conflict (setting_key) do update set title=excluded.title, description=excluded.description, module_key=excluded.module_key, value_schema=excluded.value_schema, default_value=excluded.default_value;
insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at)
select c.setting_key,1,c.default_value,'active','Initial default',now() from public.automation_setting_catalog c where c.setting_key='reminders.continuity' and not exists (select 1 from public.automation_settings s where s.setting_key=c.setting_key);
select pg_temp.patch('public.get_automation_settings_v1()','page:continuity','where c.module_key<>''registers'' or public.permission_enabled(''page:registers''))','where (c.module_key<>''registers'' or public.permission_enabled(''page:registers'')) and (c.module_key<>''resilience'' or public.permission_enabled(''page:continuity'') or public.permission_enabled(''page:technology'')))');

-- 5. Small helpers -----------------------------------------------------------------------------------------------------------
create or replace function public.res_set(p_key text) returns int language sql stable security definer set search_path to '' as $$ select (public.get_active_setting('reminders.continuity')->>p_key)::int $$;
create or replace function public.res_ref(p_kind text, p_no bigint) returns text language sql immutable set search_path to '' as $$
  select case when p_no is null then 'New' else case p_kind when 'service' then 'SVC-' when 'plan' then 'PLN-' when 'test' then 'TST-' when 'disruption' then 'DIS-' when 'evidence' then 'EVD-' when 'outage' then 'OUT-' else 'CHG-' end||lpad(p_no::text,greatest(3,length(p_no::text)),'0') end $$;
create or replace function public.res_page(p_kind text) returns text language sql immutable set search_path to '' as $$ select case when p_kind in ('service','plan','test','disruption') then 'page:continuity' else 'page:technology' end $$;
create or replace function public.res_hours(p text, p_label text) returns numeric language plpgsql immutable set search_path to '' as $$
begin if public.clean_text(p) is null then return null; end if;
  if btrim(p) !~ '^\d{1,4}(\.\d)?$' or btrim(p)::numeric>8760 then raise exception '%: enter the hours as a number, for example 4 or 0.5', p_label; end if; return btrim(p)::numeric; end $$;
create or replace function public.res_time(p text, p_label text) returns timestamptz language plpgsql stable set search_path to '' as $$   -- the browser sends Malaysian time
declare t timestamptz; begin if public.clean_text(p) is null then return null; end if;
  begin if p !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}' then raise exception 'x'; end if; t := (left(p,16)||':00+08')::timestamptz; exception when others then raise exception '%: enter a valid date and time', p_label; end;
  if t>now()+interval '2 minutes' then raise exception '%: this time is in the future', p_label; end if; if t<now()-interval '3 years' then raise exception '%: this time is too long ago', p_label; end if; return t; end $$;
create or replace function public.res_ids(p jsonb) returns uuid[] language plpgsql immutable set search_path to '' as $$
begin if p is null or jsonb_typeof(p)='null' then return '{}'; end if; if jsonb_typeof(p)<>'array' or jsonb_array_length(p)>60 then raise exception 'Choose from the list'; end if;
  return (select coalesce(array_agg(distinct x::uuid),'{}') from jsonb_array_elements_text(p) x); exception when invalid_text_representation then raise exception 'Choose from the list'; end $$;
/* The fastest target among the services of a plan. */
create or replace function public.plan_target(p_plan uuid) returns numeric language sql stable security definer set search_path to '' as $$
  select trim_scale(min(s.rto_hours)) from public.continuity_plan_services x join public.continuity_services s on s.id=x.service_id and s.status='active' where x.plan_id=p_plan $$;
/* Minutes that count against the limit: unplanned, felt by customers, inside the period. A running outage counts up to now. */
create or replace function public.downtime_minutes(p_system uuid, p_from timestamptz, p_to timestamptz) returns int language sql stable security definer set search_path to '' as $$
  select coalesce(ceil(sum(extract(epoch from least(coalesce(ended_at,now()),p_to)-greatest(started_at,p_from)))/60),0)::int from public.resilience_items
   where kind='outage' and system_id=p_system and step<>'stopped' and data->>'planned'='no' and data->>'customers'='yes' and started_at<p_to and coalesce(ended_at,now())>p_from $$;
/* Can the promise be kept? Every system and vendor under a service, with its own recovery time. */
create or replace function public.service_chain(p_service uuid) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind',q.kind,'id',q.id,'ref',q.ref,'name',q.name,'hours',q.hours,'state',case when q.gone then 'gone' when q.hours is null then 'unknown' when q.hours>s.rto_hours then 'late' else 'ok' end) order by q.kind,q.name),'[]')
    from public.continuity_services s join lateral (
      select 'system' kind, y.id, public.register_ref('system',y.no) ref, y.name, y.recovery_hours hours, y.status<>'active' gone from public.continuity_service_uses u join public.register_systems y on y.id=u.system_id where u.service_id=s.id
      union select 'vendor', v.id, public.register_ref('vendor',v.no), v.name, v.recovery_hours, v.status<>'active' from public.continuity_service_uses u join public.register_vendors v on v.id=u.vendor_id where u.service_id=s.id
      union select 'vendor', v.id, public.register_ref('vendor',v.no), v.name, v.recovery_hours, v.status<>'active' from public.continuity_service_uses u join public.register_systems y on y.id=u.system_id join public.register_vendors v on v.id=y.vendor_id where u.service_id=s.id) q on true where s.id=p_service $$;

/* Who may do what, now. The page shows these; act_resilience_v1 refuses everything else. */
create or replace function public.resilience_actions(q public.resilience_items) returns text[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(a),'{}') from (select auth.uid() me, public.current_app_role() r, public.is_unit_user() and q.business_unit_id=public.current_app_bu() unit, public.current_app_role()='risk_officer' risk, public.current_app_role() in ('tech_risk','risk_officer') tech, public.current_app_role()='management_approver' mgmt) w
    cross join lateral (
      select 'resend' a where q.step='fix' and w.unit
      union all select 'withdraw' where q.kind in ('service','plan','change') and q.step in ('fix','hod','check') and (q.submitted_by=w.me or (q.step='fix' and w.unit))
      union all select unnest(array['approve','return']) where q.step='hod' and public.is_free_hod(q.business_unit_id,array[q.submitted_by])
      union all select unnest(array['approve','return']) where q.step='check' and w.me is distinct from q.submitted_by and w.me is distinct from q.hod_by and case when q.kind in ('service','plan') then w.risk else w.tech end
      union all select unnest(array['approve','return']) where q.step='board' and w.mgmt
      union all select 'run' where q.step='run' and w.unit
      union all select 'move' where q.step='run' and case when q.kind='test' then w.risk else w.tech end
      union all select 'stop' where (q.step='run' and case when q.kind='test' then w.risk else w.tech end) or (q.kind='disruption' and q.step in ('level','respond') and w.risk and q.data->>'bnm_sent_at' is null) or (q.kind='outage' and q.step in ('running','cause') and w.tech)
      union all select unnest(array['judge','return']) where q.step='judge' and w.risk and w.me is distinct from q.submitted_by
      union all select 'level' where q.kind='disruption' and q.step in ('level','respond') and w.risk
      union all select 'notify' where q.step='respond' and w.risk and q.data->>'tell'='yes' and (q.data->>'bnm_sent_at' is null or (q.data->>'rest_due' is not null and q.data->>'rest_sent_at' is null))
      union all select 'recover' where q.kind='disruption' and q.step in ('level','respond') and q.ended_at is null and w.unit
      union all select 'review' where q.step='review' and w.risk
      union all select 'report' where q.step='report' and w.mgmt
      union all select unnest(array['update','restore']) where q.step='running' and (w.unit or w.r='tech_risk')
      union all select 'seen' where q.kind='outage' and q.data->>'alert_at' is not null and q.data->>'seen_at' is null and w.mgmt
      union all select 'cause' where q.step='cause' and w.unit
      union all select 'disrupt' where q.kind='outage' and q.step in ('running','cause','check') and (w.unit or w.risk) and public.permission_enabled('page:continuity') and not exists (select 1 from public.resilience_items d where d.parent_id=q.id and d.kind='disruption')
      union all select 'bnm' where q.step='bnm' and w.tech
      union all select 'live' where q.step='live' and w.unit) z $$;

-- 6. Checking what was typed -----------------------------------------------------------------------------------------------------
create or replace function public.resilience_clean(p_kind text, p_record uuid, p_unit uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_name text := public.clean_text(p->>'name'); v_owner uuid; v_imp int[]; m numeric; r numeric; o numeric; v_sys uuid[]; v_ven uuid[]; v_srv uuid[]; v_dup text; i int;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid record'; end if;
  if v_name is null or length(v_name)>160 then raise exception 'Enter a name of up to 160 characters'; end if;
  begin v_owner := nullif(p->>'owner','')::uuid; exception when others then raise exception 'Choose from the list'; end;
  if not exists (select 1 from public.user_roles x where x.user_id=v_owner and x.is_active and x.business_unit_id=p_unit) then raise exception 'Choose an owner who works in this Business Unit'; end if;
  if p_kind='service' then
    select u.name into v_dup from public.continuity_services s join public.business_units u on u.id=s.business_unit_id where s.status='active' and lower(s.name)=lower(v_name) and s.id<>p_record;
    if v_dup is not null then raise exception 'This service is already in the list. It belongs to %', v_dup; end if;
    for i in 1..4 loop if coalesce(p->>('i'||i),'') !~ '^[1-5]$' then raise exception 'Choose the impact for every period'; end if; v_imp := v_imp||(p->>('i'||i))::int;
      if i>1 and v_imp[i]<v_imp[i-1] then raise exception 'The impact cannot become smaller when the outage is longer'; end if; end loop;
    m := public.res_hours(p->>'mtd','Longest outage'); r := public.res_hours(p->>'rto','Back within'); o := public.res_hours(p->>'rpo','Data loss');
    if coalesce(m,0)=0 or r is null then raise exception 'Enter the longest outage and the target, in hours'; end if; if r>m then raise exception 'The target cannot be longer than the outage you can survive'; end if;
    v_sys := public.res_ids(p->'systems'); v_ven := public.res_ids(p->'vendors');
    if (select count(*) from public.register_systems where id=any(v_sys) and status='active')<>cardinality(v_sys) then raise exception 'Choose systems from the approved list'; end if;
    if (select count(*) from public.register_vendors where id=any(v_ven) and status='active')<>cardinality(v_ven) then raise exception 'Choose vendors from the approved list'; end if;
    return jsonb_build_object('name',v_name,'owner',v_owner,'i1',v_imp[1],'i2',v_imp[2],'i3',v_imp[3],'i4',v_imp[4],'mtd',m,'rto',r,'rpo',o,'needs',public.clean_text(p->>'needs'),'systems',to_jsonb(v_sys),'vendors',to_jsonb(v_ven));
  end if;
  if coalesce(p->>'type','') not in ('crisis','continuity','recovery') then raise exception 'Choose the kind of plan'; end if;
  if public.clean_text(p->>'summary') is null then raise exception 'Write the first steps, so that people can act without opening the document'; end if;
  v_srv := public.res_ids(p->'services');
  if (select count(*) from public.continuity_services where id=any(v_srv) and status='active' and business_unit_id=p_unit)<>cardinality(v_srv) then raise exception 'Choose approved services of this Business Unit'; end if;
  if p->>'type'<>'crisis' and cardinality(v_srv)=0 then raise exception 'Choose the services this plan covers'; end if;
  return jsonb_build_object('name',v_name,'owner',v_owner,'type',p->>'type','summary',public.clean_text(p->>'summary'),'services',to_jsonb(v_srv));
end $$;

create or replace function public.resilience_log(q public.resilience_items, p_step text, p_decision text, p_comment text, p_meta jsonb default '{}') returns void language sql security definer set search_path to '' as $$
  select public.workflow_log(case q.kind when 'service' then 'continuity_service' when 'plan' then 'continuity_plan' else 'resilience_item' end,coalesce(q.record_id,q.id),p_step,p_decision,p_comment,coalesce(p_meta,'{}')||jsonb_build_object('item_id',q.id)) $$;
create or replace function public.resilience_issue(q public.resilience_items, p_title text, p_severity text, p_why text, p_tags text[]) returns uuid language plpgsql security definer set search_path to '' as $$
declare v uuid; begin
  v := public.orm_open_issue(p_title,q.business_unit_id,p_severity,'risk',p_tags,'resilience_item',q.id,public.res_ref(q.kind,q.no),p_why);
  update public.resilience_items set issue_id=v where id=q.id; return v; end $$;
create or replace function public.resilience_new_no(p_kind text) returns bigint language sql volatile security definer set search_path to '' as $$ select nextval('public.resilience_no_'||p_kind) $$;
create or replace function public.open_plan_test(p_plan uuid, p_due date, p_type text default null, p_parent uuid default null) returns uuid language plpgsql security definer set search_path to '' as $$
declare v uuid; begin
  if exists (select 1 from public.resilience_items where kind='test' and plan_id=p_plan and step not in ('done','stopped')) then return null; end if;
  insert into public.resilience_items(kind,no,title,business_unit_id,owner_user_id,step,due_on,plan_id,parent_id,created_by,data)
  select 'test',public.resilience_new_no('test'),case when p_parent is null then 'Test of ' else 'Retest of ' end||p.name,p.business_unit_id,p.owner_user_id,'run',p_due,p.id,p_parent,auth.uid(),jsonb_build_object('type',coalesce(p_type,case when p.type='recovery' then 'live' when p.type='crisis' then 'talk' else 'exercise' end))
    from public.continuity_plans p where p.id=p_plan and p.status='active' returning id into v;
  if v is not null then perform public.workflow_log('resilience_item',v,'system','opened',null,jsonb_build_object('due_on',p_due)); end if; return v; end $$;

-- 7. Starting something -----------------------------------------------------------------------------------------------------------------
create or replace function public.start_resilience_v1(p_kind text, p_record uuid default null, p_action text default 'new', p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare q public.resilience_items%rowtype; x public.resilience_items%rowtype; v_role text := public.current_app_role(); v_unit uuid; v jsonb; v_id uuid; v_note text := public.clean_text(p->>'note'); v_name text := public.clean_text(p->>'name'); v_what text := public.clean_text(p->>'what'); s public.register_systems%rowtype; v_ref uuid; v_due date; t timestamptz; t2 timestamptz; v_pct int; v_srv uuid[];
begin
  if p_kind is null or p_kind not in ('service','plan','test','disruption','evidence','outage','change') or p_action is null or p_action not in ('new','change','retire') then raise exception 'Invalid request'; end if;
  perform public.require_app_permission(public.res_page(p_kind));
  if not (public.is_unit_user() or (p_kind in ('test','disruption') and v_role='risk_officer') or (p_kind in ('evidence','outage') and v_role in ('tech_risk','risk_officer'))) or (p_kind='evidence' and public.is_unit_user()) then
    raise exception 'Access denied: your role does not permit this action' using errcode='insufficient_privilege'; end if;
  if public.is_unit_user() then v_unit := public.current_app_bu(); else begin v_unit := nullif(p->>'unit','')::uuid; exception when others then v_unit := null; end; end if;
  q.id := gen_random_uuid(); q.kind := p_kind; q.action := 'new'; q.created_by := auth.uid(); q.created_at := now(); q.step_at := now(); q.data := '{}';

  if p_kind in ('service','plan') then
    v_id := coalesce(p_record,gen_random_uuid()); perform pg_catalog.pg_advisory_xact_lock(hashtext('resilience'||v_id::text));
    if exists (select 1 from public.resilience_items where record_id=v_id and step not in ('done','stopped')) then raise exception 'A request for this record is already open'; end if;
    if p_record is null then if p_action<>'new' then raise exception 'This record was not found'; end if;
    else
      if p_action='new' then raise exception 'Invalid request'; end if;
      if p_kind='service' then select business_unit_id, name into v_ref, v_name from public.continuity_services where id=v_id and status='active'; else select business_unit_id, name into v_ref, v_name from public.continuity_plans where id=v_id and status='active'; end if;
      if v_ref is null then raise exception 'This record was not found'; end if; if v_ref<>v_unit then raise exception 'Access denied: this record belongs to another Business Unit' using errcode='insufficient_privilege'; end if;
      if v_note is null then raise exception 'Say what changed and why'; end if;
    end if;
    if p_action='retire' then v := '{}'; if p_kind='service' and exists (select 1 from public.continuity_plan_services a join public.continuity_plans b on b.id=a.plan_id and b.status='active' where a.service_id=v_id) then raise exception 'A plan still covers this service. Change or remove the plan first'; end if;
    else v := public.resilience_clean(p_kind,v_id,v_unit,p); v_name := v->>'name'; end if;
    q.record_id := v_id; q.action := p_action; q.title := v_name; q.data := v||jsonb_build_object('note',v_note); q.owner_user_id := (v->>'owner')::uuid; q.submitted_by := auth.uid();
    q.step := case when v_role='bu_head' then 'check' else 'hod' end; if v_role='bu_head' then q.hod_by := auth.uid(); end if;

  elsif p_kind='test' then
    begin v_ref := nullif(p->>'plan','')::uuid; exception when others then v_ref := null; end;
    select business_unit_id into v_id from public.continuity_plans where id=v_ref and status='active'; if v_id is null or (public.is_unit_user() and v_id<>v_unit) then raise exception 'Choose an approved plan'; end if;
    if coalesce(p->>'type','') not in ('talk','exercise','live') then raise exception 'Choose the kind of test'; end if;
    v_due := public.register_date(p->>'due','Test date'); if v_due is null or v_due<public.malaysia_today() then raise exception 'Test date: choose today or later'; end if;
    v_id := public.open_plan_test(v_ref,v_due,p->>'type'); if v_id is null then raise exception 'This plan already has an open test'; end if;
    return jsonb_build_object('ok',true,'id',v_id);

  elsif p_kind='disruption' then
    begin q.event_id := nullif(p->>'event','')::uuid; q.parent_id := nullif(p->>'outage','')::uuid; exception when others then raise exception 'Choose from the list'; end;
    if q.parent_id is not null then
      select * into x from public.resilience_items where id=q.parent_id and kind='outage' for update; if x.id is null or not 'disrupt'=any(public.resilience_actions(x)) then raise exception 'This outage was not found'; end if;
      v_unit := x.business_unit_id; q.system_id := x.system_id; q.ended_at := x.ended_at;
    end if;
    if not exists (select 1 from public.business_units where id=v_unit and is_active) then raise exception 'Choose the Business Unit'; end if;
    if q.event_id is not null and not exists (select 1 from public.orm_events e where e.id=q.event_id and e.business_unit_id=v_unit and public.permission_enabled('page:orm')) then raise exception 'Choose a loss event of this Business Unit'; end if;
    if v_name is null or length(v_name)>160 then raise exception 'Enter a name of up to 160 characters'; end if; if v_what is null then raise exception 'Say what happened'; end if;
    t := public.res_time(p->>'started','Started'); t2 := public.res_time(p->>'detected','Found'); if t is null or t2 is null then raise exception 'Enter when it started and when you found it'; end if; if t2<t then raise exception 'It cannot be found before it started'; end if;
    v_srv := public.res_ids(p->'services'); if (select count(*) from public.continuity_services where id=any(v_srv) and status='active' and business_unit_id=v_unit)<>cardinality(v_srv) then raise exception 'Choose approved services of this Business Unit'; end if;
    if coalesce(p->>'cyber','') not in ('yes','no') then raise exception 'Say whether it may be a cyber attack'; end if;
    q.title := v_name; q.started_at := t; q.detected_at := t2; q.step := 'level'; q.due_on := public.malaysia_today(); q.submitted_by := auth.uid(); if q.ended_at<t then raise exception 'The outage ended before this time. Check when it started'; end if;
    q.owner_user_id := case when public.is_unit_user() then auth.uid() end;
    q.data := jsonb_build_object('what',v_what,'cyber',p->>'cyber','services',to_jsonb(v_srv),'target',(select trim_scale(min(rto_hours)) from public.continuity_services where id=any(v_srv)));

  elsif p_kind='evidence' then
    if v_name is null or length(v_name)>160 then raise exception 'Enter a name of up to 160 characters'; end if;
    if not exists (select 1 from public.business_units where id=v_unit and is_active) then raise exception 'Choose the Business Unit'; end if;
    begin q.owner_user_id := nullif(p->>'owner','')::uuid; q.system_id := nullif(p->>'system','')::uuid; exception when others then raise exception 'Choose from the list'; end;
    if not exists (select 1 from public.user_roles r where r.user_id=q.owner_user_id and r.is_active and r.business_unit_id=v_unit) then raise exception 'Choose an owner who works in this Business Unit'; end if;
    if q.system_id is not null and not exists (select 1 from public.register_systems where id=q.system_id and status='active') then raise exception 'Choose a system from the approved list'; end if;
    if coalesce(p->>'months','') not in ('0','3','6','12','24','36') then raise exception 'Choose how often'; end if; if v_what is null then raise exception 'Say what the evidence must show'; end if;
    q.due_on := public.register_date(p->>'due','First due date'); if q.due_on is null or q.due_on<public.malaysia_today() then raise exception 'First due date: choose today or later'; end if;
    q.title := v_name; q.step := 'run'; q.data := jsonb_build_object('what',v_what,'rule',left(public.clean_text(p->>'rule'),120),'months',(p->>'months')::int);

  elsif p_kind='outage' then
    begin v_ref := nullif(p->>'system','')::uuid; exception when others then v_ref := null; end;
    select * into s from public.register_systems where id=v_ref and status='active'; if s.id is null or (public.is_unit_user() and s.business_unit_id<>v_unit) then raise exception 'Choose a system from the approved list'; end if;
    perform pg_catalog.pg_advisory_xact_lock(hashtext('outage'||s.id::text)); if exists (select 1 from public.resilience_items where kind='outage' and system_id=s.id and step='running') then raise exception 'This system already has an outage that is still running'; end if;
    if v_what is null then raise exception 'Say what people notice'; end if; if coalesce(p->>'planned','') not in ('yes','no') or coalesce(p->>'customers','') not in ('yes','no') then raise exception 'Answer both questions'; end if;
    q.started_at := public.res_time(p->>'started','Started'); if q.started_at is null then raise exception 'Enter when it started'; end if;
    v_pct := public.register_int(p->>'percent','Customers hit',100);
    v_unit := s.business_unit_id; q.system_id := s.id; q.owner_user_id := s.owner_user_id; q.title := 'Outage of '||s.name; q.step := 'running'; q.due_on := public.malaysia_today(); q.submitted_by := auth.uid();
    q.data := jsonb_build_object('what',v_what,'planned',p->>'planned','customers',p->>'customers','percent',v_pct)||case when v_pct>=public.res_set('early_warning_percent') and p->>'planned'='no' then jsonb_build_object('alert_at',now()) else '{}' end;

  else   -- change
    if v_name is null or length(v_name)>160 then raise exception 'Enter a name of up to 160 characters'; end if; if v_what is null then raise exception 'Say what changes'; end if;
    if coalesce(p->>'type','') not in ('digital','cloud','ai','system','other') then raise exception 'Choose the kind of change'; end if;
    begin q.system_id := nullif(p->>'system','')::uuid; q.vendor_id := nullif(p->>'vendor','')::uuid; exception when others then raise exception 'Choose from the list'; end;
    if q.system_id is not null and not exists (select 1 from public.register_systems where id=q.system_id and status='active') then raise exception 'Choose a system from the approved list'; end if;
    if q.vendor_id is not null and not exists (select 1 from public.register_vendors where id=q.vendor_id and status='active') then raise exception 'Choose a vendor from the approved list'; end if;
    v_due := public.register_date(p->>'planned_on','Planned date'); if v_due is null or v_due<public.malaysia_today() then raise exception 'Planned date: choose today or later'; end if;
    q.title := v_name; q.step := 'check'; q.owner_user_id := auth.uid(); q.submitted_by := auth.uid(); q.data := jsonb_build_object('type',p->>'type','what',v_what,'back',public.clean_text(p->>'back'),'planned_on',v_due);
    if q.data->>'back' is null then raise exception 'Say how you go back if it fails'; end if;
  end if;
  q.business_unit_id := v_unit; if p_kind not in ('service','plan') then q.no := public.resilience_new_no(p_kind); end if;
  insert into public.resilience_items select q.* returning * into q;
  if public.clean_text(p_file->>'storage_path') is not null and p_kind in ('plan','change') then update public.resilience_items set file_id=public.accept_workflow_file(p_file,'resilience_item',q.id,q.business_unit_id) where id=q.id returning * into q; end if;
  if p_kind='plan' and p_action='new' and q.file_id is null then raise exception 'Add the plan as a PDF'; end if;
  perform public.resilience_log(q,'sent',p_action,coalesce(v_note,v_what),q.data);
  return jsonb_build_object('ok',true,'id',coalesce(q.record_id,q.id),'item_id',q.id,'step',q.step);
end $$;

/* Puts an approved service or plan in force. */
create or replace function public.apply_resilience(q public.resilience_items, p_critical boolean default null, p_reason text default null) returns void language plpgsql security definer set search_path to '' as $$
declare d jsonb; v_next date := (public.malaysia_today()+make_interval(months=>public.res_set('review_every_months')))::date; v_file uuid; n int;
begin
  if q.kind='service' then
    if q.action='retire' then update public.continuity_services set status='retired', updated_at=now() where id=q.record_id; return; end if;
    d := public.resilience_clean('service',q.record_id,q.business_unit_id,q.data);   -- again, because the lists can change while it waits
    insert into public.continuity_services(id,name,business_unit_id,owner_user_id,impact,mtd_hours,rto_hours,rpo_hours,needs,critical,reason,board_on,board_ref,next_review_on)
    values (q.record_id,d->>'name',q.business_unit_id,(d->>'owner')::uuid,array[(d->>'i1')::int,(d->>'i2')::int,(d->>'i3')::int,(d->>'i4')::int],(d->>'mtd')::numeric,(d->>'rto')::numeric,(d->>'rpo')::numeric,d->>'needs',p_critical,p_reason,(q.data->>'board_on')::date,q.data->>'board_ref',v_next)
    on conflict (id) do update set name=excluded.name,owner_user_id=excluded.owner_user_id,impact=excluded.impact,mtd_hours=excluded.mtd_hours,rto_hours=excluded.rto_hours,rpo_hours=excluded.rpo_hours,needs=excluded.needs,critical=excluded.critical,reason=excluded.reason,board_on=excluded.board_on,board_ref=excluded.board_ref,next_review_on=excluded.next_review_on,look_again=null,approved_at=now(),updated_at=now();
    delete from public.continuity_service_uses where service_id=q.record_id;
    insert into public.continuity_service_uses(service_id,system_id) select q.record_id, x::uuid from jsonb_array_elements_text(d->'systems') x; insert into public.continuity_service_uses(service_id,vendor_id) select q.record_id, x::uuid from jsonb_array_elements_text(d->'vendors') x;
  else
    if q.action='retire' then update public.continuity_plans set status='retired', updated_at=now() where id=q.record_id; update public.resilience_items set step='stopped', closed_at=now(), comment='The plan was removed' where kind='test' and plan_id=q.record_id and step in ('run','judge'); return; end if;
    d := public.resilience_clean('plan',q.record_id,q.business_unit_id,q.data); select file_id into v_file from public.continuity_plans where id=q.record_id; v_file := coalesce(q.file_id,v_file); perform public.require_file(v_file);
    insert into public.continuity_plans(id,name,type,business_unit_id,owner_user_id,summary,file_id,next_review_on) values (q.record_id,d->>'name',d->>'type',q.business_unit_id,(d->>'owner')::uuid,d->>'summary',v_file,v_next)
    on conflict (id) do update set name=excluded.name,type=excluded.type,owner_user_id=excluded.owner_user_id,summary=excluded.summary,file_id=excluded.file_id,version=continuity_plans.version+1,next_review_on=excluded.next_review_on,look_again=null,approved_at=now(),updated_at=now();
    delete from public.continuity_plan_services where plan_id=q.record_id; insert into public.continuity_plan_services(plan_id,service_id) select q.record_id, x::uuid from jsonb_array_elements_text(d->'services') x;
    if q.action='new' then perform public.open_plan_test(q.record_id,public.malaysia_today()+public.res_set('retest_within_days')); end if;   -- a plan nobody tested is only paper
  end if; end $$;

-- 8. Every later step --------------------------------------------------------------------------------------------------------------------------
create or replace function public.act_resilience_v1(p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare q public.resilience_items%rowtype; b public.resilience_items%rowtype; v_note text := public.clean_text(p->>'note'); v_to text; d jsonb := '{}'; v_today date := public.malaysia_today(); v_msg text; a date; t timestamptz; t2 timestamptz; h numeric; n int; n12 int; v_old boolean; v_crit boolean; v_why text; v_due date; v_file uuid; v_say text;
begin
  select * into q from public.resilience_items where id=p_id; if q.id is null then raise exception 'This record was not found'; end if;
  perform public.require_app_permission(public.res_page(q.kind));
  if public.is_unit_user() and q.business_unit_id is distinct from public.current_app_bu() then raise exception 'This record was not found'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('resilience'||coalesce(q.record_id,q.id)::text)); select * into q from public.resilience_items where id=p_id for update; b := q;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid record'; end if;
  if p_action is null or not p_action=any(public.resilience_actions(q)) then
    if auth.uid() in (q.submitted_by,q.hod_by) and q.step in ('hod','check','judge') and p_action in ('approve','return','judge') then raise exception 'Segregation of duties: you cannot check your own work' using errcode='check_violation'; end if;
    raise exception 'Access denied: this step is not yours, or it is already done' using errcode='insufficient_privilege'; end if;
  v_due := q.due_on; v_file := q.file_id;
  if public.clean_text(p_file->>'storage_path') is not null and p_action in ('resend','run','live') then v_file := public.accept_workflow_file(p_file,'resilience_item',q.id,q.business_unit_id); end if;

  if p_action='withdraw' then v_to := 'stopped';
  elsif p_action='stop' then if v_note is null then raise exception 'Say why it stops'; end if; v_to := 'stopped'; q.comment := v_note;
  elsif p_action='move' then
    a := public.register_date(p->>'due','New date'); if a is null or a<v_today then raise exception 'New date: choose today or later'; end if; if v_note is null then raise exception 'Say why the date moves'; end if;
    if a>greatest(q.created_at::date,v_today)+365 then raise exception 'Choose a date within a year'; end if; v_to := q.step; v_due := a; d := jsonb_build_object('first_due',coalesce(q.data->>'first_due',q.due_on::text));
  elsif p_action='return' then
    if v_note is null then raise exception 'A comment is required when you return it'; end if; q.comment := v_note;
    v_to := case when q.kind in ('service','plan','change') then 'fix' when q.kind='outage' then 'cause' else 'run' end;
  elsif p_action='resend' then
    if q.kind='change' then
      if public.clean_text(p->>'what') is null or public.clean_text(p->>'back') is null then raise exception 'Say what changes, and how you go back if it fails'; end if;
      a := public.register_date(p->>'planned_on','Planned date'); if a is null or a<v_today then raise exception 'Planned date: choose today or later'; end if;
      d := jsonb_build_object('what',public.clean_text(p->>'what'),'back',public.clean_text(p->>'back'),'planned_on',a); v_to := 'check';
    else
      if q.action='retire' then if v_note is null then raise exception 'Say why it can be removed'; end if; else q.data := public.resilience_clean(q.kind,q.record_id,q.business_unit_id,p); q.title := q.data->>'name'; q.owner_user_id := (q.data->>'owner')::uuid; if q.action='change' and v_note is null then raise exception 'Say what changed and why'; end if; end if;
      d := jsonb_build_object('note',v_note); v_to := case when public.current_app_role()='bu_head' then 'check' else 'hod' end;
    end if;
    q.submitted_by := auth.uid(); q.hod_by := case when v_to='check' and q.kind<>'change' then auth.uid() end; q.checked_by := null; q.comment := null;
  elsif p_action='approve' and q.step='hod' then v_to := 'check'; q.hod_by := auth.uid(); q.comment := null;
  elsif p_action='approve' and q.step='check' then
    q.checked_by := auth.uid(); q.comment := null;
    if q.kind='service' then
      select critical into v_old from public.continuity_services where id=q.record_id;
      if q.action='retire' then v_crit := false; else
        if coalesce(p->>'critical','') not in ('yes','no') then raise exception 'Decide whether the service is critical'; end if; if public.clean_text(p->>'reason') is null then raise exception 'Give the reason for your decision'; end if;
        v_crit := p->>'critical'='yes'; d := jsonb_build_object('critical',v_crit,'reason',public.clean_text(p->>'reason')); v_note := public.clean_text(p->>'reason'); end if;
      if v_crit or coalesce(v_old,false) then v_to := 'board'; else v_to := 'done'; perform public.apply_resilience(q,false,d->>'reason'); end if;   -- the Board approves the critical list, and what leaves it
    elsif q.kind='plan' then v_to := 'done'; perform public.apply_resilience(q);
    elsif q.kind='evidence' then
      if coalesce(p->>'result','') not in ('clean','problems') then raise exception 'Choose the result'; end if; if p->>'result'='problems' and v_note is null then raise exception 'Say which problems were found'; end if;
      v_to := 'done'; d := jsonb_build_object('result',p->>'result','verdict',v_note);
      if p->>'result'='problems' then perform public.resilience_issue(q,'Problems found: '||q.title,case when exists (select 1 from public.register_systems where id=q.system_id and critical) then 'high' else 'medium' end,v_note,array['Technology']); v_say := 'A control issue is open'; end if;
      if (q.data->>'months')::int>0 then
        insert into public.resilience_items(kind,no,title,business_unit_id,owner_user_id,step,due_on,system_id,parent_id,created_by,data)
        select 'evidence',public.resilience_new_no('evidence'),q.title,q.business_unit_id,q.owner_user_id,'run',greatest((q.due_on+make_interval(months=>(q.data->>'months')::int))::date,v_today+14),q.system_id,q.id,auth.uid(),jsonb_build_object('what',q.data->'what','rule',q.data->'rule','months',q.data->'months');
      end if;
    elsif q.kind='outage' then v_to := 'done';
    else
      if coalesce(p->>'risk','') not in ('low','medium','high') then raise exception 'Choose the risk'; end if; if coalesce(p->>'route','') not in ('none','notify','consult') then raise exception 'Say whether BNM must be told'; end if;
      if v_note is null then raise exception 'Give the reason for your decision'; end if; d := jsonb_build_object('risk',p->>'risk','route',p->>'route','verdict',v_note,'conditions',public.clean_text(p->>'conditions'));
      v_to := case when p->>'route'='none' then 'live' else 'bnm' end; if v_to='live' then v_due := (q.data->>'planned_on')::date; end if;
    end if;
  elsif p_action='approve' and q.step='board' then
    a := public.register_date(p->>'board_on','Board date'); if a is null or a>v_today then raise exception 'Enter the date of the Board decision, today or earlier'; end if; if public.clean_text(p->>'board_ref') is null then raise exception 'Enter the Board paper or minutes number'; end if;
    d := jsonb_build_object('board_on',a,'board_ref',left(public.clean_text(p->>'board_ref'),80)); q.data := q.data||d; v_to := 'done'; perform public.apply_resilience(q,(q.data->>'critical')::boolean,q.data->>'reason');

  elsif p_action='run' then
    a := public.register_date(p->>'done_on','Done on'); if a is null or a>v_today then raise exception 'Enter the date it was done, today or earlier'; end if; if public.clean_text(p_file->>'storage_path') is null then raise exception 'Add the proof as a PDF'; end if;
    q.submitted_by := auth.uid(); q.hod_by := null; q.checked_by := null; q.comment := null;
    if q.kind='test' then
      h := public.res_hours(p->>'actual','Time to recover'); if h is null then raise exception 'Enter how many hours the recovery took'; end if; if v_note is null then raise exception 'Say what worked and what did not'; end if;
      if q.data->>'type'='live' and coalesce(p->>'business_day','') not in ('yes','no') then raise exception 'Say whether it was on a business day'; end if;
      d := jsonb_build_object('done_on',a,'actual',h,'target',public.plan_target(q.plan_id),'business_day',p->>'business_day','result_note',v_note); v_to := 'judge';
    else if v_note is null then raise exception 'Say what the result was'; end if; d := jsonb_build_object('done_on',a,'result_note',v_note); v_to := 'hod'; if public.current_app_role()='bu_head' then v_to := 'check'; q.hod_by := auth.uid(); end if; end if;
  elsif p_action='judge' then
    if coalesce(p->>'verdict','') not in ('passed','failed') then raise exception 'Choose the verdict'; end if; if v_note is null then raise exception 'Give the reason for your decision'; end if;
    if p->>'verdict'='passed' and (q.data->>'actual')::numeric>(q.data->>'target')::numeric then raise exception 'It took % hours and the target is % hours, so it cannot pass', q.data->>'actual', q.data->>'target'; end if;
    q.checked_by := auth.uid(); d := jsonb_build_object('verdict',p->>'verdict','reason',v_note); v_to := 'done'; update public.resilience_items set step='done' where id=q.id;
    if p->>'verdict'='failed' then
      perform public.resilience_issue(q,'Failed test: '||q.title,case when exists (select 1 from public.continuity_plan_services x join public.continuity_services s on s.id=x.service_id and s.critical where x.plan_id=q.plan_id) then 'high' else 'medium' end,v_note,array['Continuity']);
      update public.continuity_plans set look_again='The test on '||to_char((q.data->>'done_on')::date,'FMDD Mon YYYY')||' failed' where id=q.plan_id;
      perform public.open_plan_test(q.plan_id,v_today+public.res_set('retest_within_days'),q.data->>'type',q.id); v_say := 'A control issue and a retest are open';
    else perform public.open_plan_test(q.plan_id,((q.data->>'done_on')::date+interval '12 months')::date,q.data->>'type'); v_say := 'The next yearly test is planned'; end if;

  elsif p_action='level' then
    if coalesce(p->>'level','') !~ '^[1-5]$' then raise exception 'Choose the level'; end if; if coalesce(p->>'cyber','') not in ('yes','no') or coalesce(p->>'tell','') not in ('yes','no') then raise exception 'Answer every question'; end if;
    if v_note is null then raise exception 'Give the reason for your decision'; end if; if q.data->>'bnm_sent_at' is not null and p->>'tell'='no' then raise exception 'BNM was already told'; end if;
    if p->>'cyber'='yes' then t := public.res_time(p->>'confirmed','Cyber incident confirmed'); if t is null then raise exception 'Enter when the cyber incident was confirmed'; end if; if t<q.started_at then raise exception 'It cannot be confirmed before it started'; end if; end if;
    n := (p->>'level')::int; t2 := case when t is not null then t+interval '2 hours' else q.detected_at+case when n=1 then interval '48 hours' when n=2 then interval '24 hours' else interval '2 hours' end end;   -- BCM policy 10.4 and 10.5
    d := jsonb_build_object('level',n,'cyber',p->>'cyber','confirmed_at',t,'tell',p->>'tell','level_note',v_note,'bnm_due',case when p->>'tell'='yes' then t2 end); q.checked_by := auth.uid(); v_to := 'respond'; v_due := (t2 at time zone 'Asia/Kuala_Lumpur')::date;
  elsif p_action='notify' then
    t := public.res_time(p->>'sent','Sent'); if t is null then raise exception 'Enter when it was sent'; end if; if t<q.detected_at then raise exception 'It cannot be sent before the disruption was found'; end if; if public.clean_text(p->>'ref') is null then raise exception 'Enter the BNM reference, or who received it'; end if;
    if q.data->>'bnm_sent_at' is null then d := jsonb_build_object('bnm_sent_at',t,'bnm_ref',left(public.clean_text(p->>'ref'),120))||case when (q.data->>'level')::int>=3 and q.data->>'cyber'='no' then jsonb_build_object('rest_due',t+interval '12 hours') else '{}' end; else d := jsonb_build_object('rest_sent_at',t,'rest_ref',left(public.clean_text(p->>'ref'),120)); end if; v_to := 'respond';
  elsif p_action='recover' then
    t := public.res_time(p->>'back','Service is back'); if t is null then raise exception 'Enter when the service was back'; end if; if t<q.started_at then raise exception 'It cannot be back before it started'; end if;
    q.ended_at := t; d := jsonb_build_object('back_note',v_note); v_to := q.step;
  elsif p_action='review' then
    if v_note is null then raise exception 'Write what you change because of this'; end if; if coalesce(p->>'issue','') not in ('yes','no') then raise exception 'Say whether an issue is needed'; end if;
    h := trim_scale(round((extract(epoch from q.ended_at-q.started_at)/3600)::numeric,1));
    if p->>'issue'='yes' or h>(q.data->>'target')::numeric then
      perform public.resilience_issue(q,'After the disruption: '||q.title,case when (q.data->>'level')::int>=3 or exists (select 1 from public.continuity_services where q.data->'services' ? id::text and critical) then 'high' else 'medium' end,case when h>(q.data->>'target')::numeric then 'Recovery took '||h||' hours. The target is '||(q.data->>'target')||' hours. ' else '' end||v_note,array['Crisis','Continuity']); v_say := 'A control issue is open'; end if;
    update public.continuity_services set look_again='Disruption '||public.res_ref('disruption',q.no) where q.data->'services' ? id::text and status='active';
    update public.continuity_plans set look_again='Disruption '||public.res_ref('disruption',q.no) where status='active' and id in (select plan_id from public.continuity_plan_services where q.data->'services' ? service_id::text);
    d := jsonb_build_object('lessons',v_note,'hours',h); v_to := 'report'; v_due := null;
  elsif p_action='report' then
    a := public.register_date(p->>'board_on','Board date'); if a is null or a>v_today then raise exception 'Enter the date the Board was told, today or earlier'; end if; if public.clean_text(p->>'board_ref') is null then raise exception 'Enter the Board paper or minutes number'; end if;
    d := jsonb_build_object('board_on',a,'board_ref',left(public.clean_text(p->>'board_ref'),80)); v_to := 'done';

  elsif p_action='update' then
    n := public.register_int(p->>'percent','Customers hit',100); if n is null then raise exception 'Enter how many percent of customers are hit'; end if; v_to := q.step; d := jsonb_build_object('percent',n);
    if n>=public.res_set('early_warning_percent') and q.data->>'planned'='no' and q.data->>'alert_at' is null then d := d||jsonb_build_object('alert_at',now()); v_say := 'Management can see the warning now'; end if;
  elsif p_action='seen' then d := jsonb_build_object('seen_at',now(),'seen_by',public.person_label(auth.uid())); v_to := q.step;
  elsif p_action='restore' then
    t := public.res_time(p->>'back','Service is back'); if t is null then raise exception 'Enter when the service was back'; end if; if t<=q.started_at then raise exception 'It cannot be back before it started'; end if;
    q.ended_at := t; n := ceil(extract(epoch from t-q.started_at)/60)::int; d := jsonb_build_object('minutes',n,'message',public.clean_text(p->>'message')); v_to := 'cause'; v_due := v_today+public.res_set('cause_within_days');
    update public.resilience_items set ended_at=t where id=q.id; update public.resilience_items set ended_at=t where parent_id=q.id and kind='disruption' and ended_at is null and step<>'stopped' and started_at<=t;
    update public.resilience_items set step='review' where parent_id=q.id and kind='disruption' and step='respond' and ended_at is not null and (data->>'tell'='no' or (data->>'bnm_sent_at' is not null and (data->>'rest_due' is null or data->>'rest_sent_at' is not null)));
    if q.data->>'planned'='no' and q.data->>'customers'='yes' then
      n12 := public.downtime_minutes(q.system_id,t-interval '12 months',t);
      v_why := concat_ws(' ',case when n>public.res_set('max_minutes_per_outage') then 'The outage took '||n||' minutes. The limit is '||public.res_set('max_minutes_per_outage')||'.' end,case when n12>public.res_set('max_minutes_in_12_months') then 'The system was down for '||n12||' minutes in 12 months. The limit is '||public.res_set('max_minutes_in_12_months')||'.' end);
      if v_why<>'' then perform public.resilience_issue(q,'Downtime limit passed: '||(select name from public.register_systems where id=q.system_id),case when exists (select 1 from public.register_systems where id=q.system_id and critical) then 'high' else 'medium' end,v_why,array['Technology','Incident']); d := d||jsonb_build_object('breach',v_why); v_say := 'The limit was passed, so a control issue is open'; end if;
    end if;
  elsif p_action='cause' then
    if public.clean_text(p->>'cause') is null or public.clean_text(p->>'fix') is null then raise exception 'Write the cause and the lasting fix'; end if; d := jsonb_build_object('cause',public.clean_text(p->>'cause'),'fix',public.clean_text(p->>'fix')); v_to := 'check'; q.submitted_by := auth.uid(); q.checked_by := null; q.comment := null;
  elsif p_action='bnm' then
    a := public.register_date(p->>'sent_on','Sent on'); if a is null or a>v_today then raise exception 'Enter when it was sent to BNM, today or earlier'; end if; if public.clean_text(p->>'ref') is null then raise exception 'Enter the BNM reference'; end if;
    if q.data->>'route'='consult' and v_note is null then raise exception 'Write what BNM replied'; end if; d := jsonb_build_object('bnm_on',a,'bnm_ref',left(public.clean_text(p->>'ref'),120),'bnm_note',v_note); v_to := 'live'; v_due := (q.data->>'planned_on')::date;
  elsif p_action='live' then
    a := public.register_date(p->>'live_on','Live since'); if a is null or a>v_today then raise exception 'Enter the date it went live, today or earlier'; end if; if a<q.step_at::date then raise exception 'It was cleared on %. It cannot go live before that', to_char(q.step_at at time zone 'Asia/Kuala_Lumpur','FMDD Mon YYYY'); end if;
    if q.data->>'conditions' is not null and v_note is null then raise exception 'Say how you met the conditions'; end if; d := jsonb_build_object('live_on',a,'live_note',v_note); v_to := 'done';
  else raise exception 'Invalid request'; end if;

  -- A disruption moves on when the service is back and BNM has everything it needs
  if q.kind='disruption' and v_to='respond' and q.ended_at is not null and ((q.data||d)->>'tell'='no' or ((q.data||d)->>'bnm_sent_at' is not null and ((q.data||d)->>'rest_due' is null or (q.data||d)->>'rest_sent_at' is not null))) then v_to := 'review'; end if;
  update public.resilience_items set title=q.title, owner_user_id=q.owner_user_id, data=q.data||d, step=v_to, step_at=case when v_to<>b.step then now() else step_at end, due_on=v_due, ended_at=q.ended_at, file_id=v_file, comment=q.comment, submitted_by=q.submitted_by, hod_by=q.hod_by, checked_by=q.checked_by, closed_at=case when v_to in ('done','stopped') then now() end where id=q.id;
  perform public.resilience_log(q,b.step,p_action,coalesce(v_note,public.clean_text(p->>'cause'),public.clean_text(p->>'message')),d);
  return jsonb_build_object('ok',true,'id',coalesce(q.record_id,q.id),'step',v_to,'note',v_say);
end $$;

-- 9. Reading ----------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.get_resilience_v1(p_area text) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_unit boolean; v_bu uuid; v_role text := public.current_app_role(); v_today date := public.malaysia_today(); v_items jsonb; v_kinds text[]; v_open int := public.res_set('review_open_days_before'); v_q1 timestamptz; v_q2 timestamptz; v_up jsonb;
begin
  if p_area is null or p_area not in ('continuity','technology') then raise exception 'Invalid request'; end if;
  perform public.require_app_permission('page:'||p_area); v_unit := public.is_unit_user(); v_bu := public.current_app_bu();
  v_kinds := case p_area when 'continuity' then array['service','plan','test','disruption'] else array['evidence','outage','change'] end;
  with base as (
    select 'service'::text kind, s.id, s.no, s.name, s.status state, s.business_unit_id bu, s.owner_user_id owner, s.next_review_on due, jsonb_build_object('i1',s.impact[1],'i2',s.impact[2],'i3',s.impact[3],'i4',s.impact[4],'mtd',s.mtd_hours,'rto',s.rto_hours,'rpo',s.rpo_hours,'needs',s.needs,'critical',s.critical,'reason',s.reason,'board_on',s.board_on,'board_ref',s.board_ref,'next_review_on',s.next_review_on,'look_again',s.look_again,
        'review_due',s.status='active' and (s.next_review_on<=v_today+v_open or s.look_again is not null),'chain',public.service_chain(s.id),
        'systems',(select coalesce(jsonb_agg(u.system_id),'[]') from public.continuity_service_uses u where u.service_id=s.id and u.system_id is not null),'vendors',(select coalesce(jsonb_agg(u.vendor_id),'[]') from public.continuity_service_uses u where u.service_id=s.id and u.vendor_id is not null),
        'plans',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'ref',public.res_ref('plan',p.no),'name',p.name,'type',p.type) order by p.no),'[]') from public.continuity_plan_services x join public.continuity_plans p on p.id=x.plan_id and p.status='active' where x.service_id=s.id)) d, null::uuid file, null::public.resilience_items q0
      from public.continuity_services s where p_area='continuity' and (not v_unit or s.business_unit_id=v_bu)
    union all select 'plan', p.id, p.no, p.name, p.status, p.business_unit_id, p.owner_user_id, p.next_review_on, jsonb_build_object('type',p.type,'summary',p.summary,'version',p.version,'next_review_on',p.next_review_on,'look_again',p.look_again,'review_due',p.status='active' and (p.next_review_on<=v_today+v_open or p.look_again is not null),'target',public.plan_target(p.id),
        'services',(select coalesce(jsonb_agg(x.service_id),'[]') from public.continuity_plan_services x where x.plan_id=p.id),
        'versions',(select coalesce(jsonb_agg(jsonb_build_object('at',h.closed_at,'note',h.data->>'note','file',public.workflow_file_json(h.file_id)) order by h.closed_at desc),'[]') from public.resilience_items h where h.record_id=p.id and h.step='done' and h.file_id is not null),
        'last_test',(select jsonb_build_object('id',t.id,'ref',public.res_ref('test',t.no),'verdict',t.data->>'verdict','on',t.data->>'done_on') from public.resilience_items t where t.kind='test' and t.plan_id=p.id and t.step='done' order by t.closed_at desc limit 1),
        'next_test',(select jsonb_build_object('id',t.id,'ref',public.res_ref('test',t.no),'on',t.due_on) from public.resilience_items t where t.kind='test' and t.plan_id=p.id and t.step in ('run','judge') limit 1)), p.file_id, null
      from public.continuity_plans p where p_area='continuity' and (not v_unit or p.business_unit_id=v_bu)
    union all select i.kind, coalesce(i.record_id,i.id), i.no, i.title, case when i.kind in ('service','plan') then 'new' when i.step in ('done','stopped') then i.step else 'open' end, i.business_unit_id, i.owner_user_id, case when i.kind not in ('service','plan') and i.step in ('run','cause','live','level','respond') then i.due_on end,
        i.data||jsonb_build_object('system',i.system_id,'vendor',i.vendor_id,'started_at',i.started_at,'detected_at',i.detected_at,'ended_at',i.ended_at,'issue',(select public.issue_ref(c.issue_no) from public.control_issues c where c.id=i.issue_id),'issue_id',i.issue_id,
          'plan',case when i.plan_id is not null then (select jsonb_build_object('id',p.id,'ref',public.res_ref('plan',p.no),'name',p.name) from public.continuity_plans p where p.id=i.plan_id) end,
          'event',case when i.event_id is not null then (select public.orm_ref('LE',e.event_no)||' '||e.title from public.orm_events e where e.id=i.event_id) end,
          'parent',case when i.parent_id is not null then (select jsonb_build_object('id',b.id,'kind',b.kind,'ref',public.res_ref(b.kind,b.no)) from public.resilience_items b where b.id=i.parent_id) end)
          ||case when i.kind='test' and i.step='run' then jsonb_build_object('target',public.plan_target(i.plan_id)) else '{}' end, i.file_id, i
      from public.resilience_items i where i.kind=any(v_kinds) and (not v_unit or i.business_unit_id=v_bu) and (i.kind not in ('service','plan') or (i.action='new' and i.step not in ('done','stopped')))
  ), full_ as (select b.*, case when b.q0 is null then r else b.q0 end q from base b left join public.resilience_items r on b.q0 is null and r.record_id=b.id and r.step not in ('done','stopped'))
  select coalesce(jsonb_agg(jsonb_build_object('kind',x.kind,'id',x.id,'ref',public.res_ref(x.kind,x.no),'name',x.name,'state',x.state,'unit_id',x.bu,'unit',u.name,'owner_id',x.owner,'owner',public.person_label(x.owner),
      'owner_left',x.owner is not null and x.state in ('active','open') and not exists (select 1 from public.user_roles o where o.user_id=x.owner and o.is_active and o.business_unit_id=x.bu),'due',x.due,'late',case when x.state in ('open','active') then greatest(0,v_today-x.due) end,'d',x.d,'file',public.workflow_file_json(x.file),
      'item',case when (x.q).id is not null then jsonb_build_object('id',(x.q).id,'step',(x.q).step,'action',(x.q).action,'data',(x.q).data,'comment',(x.q).comment,'by',public.person_label((x.q).submitted_by),'at',(x.q).step_at,'file',case when x.kind='plan' then public.workflow_file_json((x.q).file_id) end) end,
      'actions',to_jsonb(case when (x.q).id is not null and (x.q).step not in ('done','stopped') then public.resilience_actions(x.q) when x.state='active' and v_unit then array['change','retire'] when x.kind='outage' and (x.q).step='done' then array_remove(array[case when 'seen'=any(public.resilience_actions(x.q)) then 'seen' end],null) else '{}'::text[] end),
      'trail',(select coalesce(jsonb_agg(jsonb_build_object('step',w.step,'decision',w.decision,'comment',w.comment,'by',public.person_label(w.actor_user_id),'role',w.actor_role,'at',w.decided_at) order by w.decided_at),'[]') from public.workflow_decisions w where w.entity_type=case x.kind when 'service' then 'continuity_service' when 'plan' then 'continuity_plan' else 'resilience_item' end and w.entity_id=x.id))
      order by x.kind, x.state in ('retired','stopped'), x.state='done', x.due nulls first, x.no desc nulls first),'[]') into v_items from full_ x join public.business_units u on u.id=x.bu;
  if p_area='technology' then
    v_q2 := date_trunc('quarter',now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur'; v_q1 := (date_trunc('quarter',now() at time zone 'Asia/Kuala_Lumpur')-interval '3 months') at time zone 'Asia/Kuala_Lumpur';
    select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'ref',public.register_ref('system',s.no),'name',s.name,'critical',s.critical,'minutes',public.downtime_minutes(s.id,now()-interval '12 months',now()),
       'quarter',round(100-100.0*public.downtime_minutes(s.id,v_q1,v_q2)/(extract(epoch from v_q2-v_q1)/60),2)) order by s.critical desc, s.name),'[]') into v_up from public.register_systems s where s.status='active' and (s.critical or exists (select 1 from public.resilience_items i where i.system_id=s.id and i.kind='outage')) and (not v_unit or s.business_unit_id=v_bu);
  end if;
  return jsonb_build_object('me',auth.uid(),'unit_id',case when v_unit then v_bu end,'today',v_today,'records',v_items,
    'can_add',(select coalesce(jsonb_agg(k),'[]') from unnest(v_kinds) k where case when v_unit then k<>'evidence' when v_role='risk_officer' then k in ('test','disruption','evidence','outage') when v_role='tech_risk' then k in ('evidence','outage') else false end),
    'units',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name),'[]') from public.business_units where is_active and (not v_unit or id=v_bu)),
    'people',(select coalesce(jsonb_agg(jsonb_build_object('id',r.user_id,'name',public.person_label(r.user_id),'unit_id',r.business_unit_id) order by public.person_label(r.user_id)),'[]') from public.user_roles r where r.is_active and r.role in ('bu_maker','bu_head') and (not v_unit or r.business_unit_id=v_bu)),
    'systems',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'ref',public.register_ref('system',no),'name',name,'unit_id',business_unit_id,'critical',critical,'hours',recovery_hours,'active',status='active') order by name),'[]') from public.register_systems),
    'vendors',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'hours',recovery_hours,'active',status='active') order by name),'[]') from public.register_vendors),
    'services',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'ref',public.res_ref('service',no),'name',name,'unit_id',business_unit_id,'critical',critical,'rto',rto_hours,'active',status='active') order by name),'[]') from public.continuity_services where not v_unit or business_unit_id=v_bu),
    'events',case when p_area='continuity' and public.permission_enabled('page:orm') then (select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',public.orm_ref('LE',event_no)||' '||title,'unit_id',business_unit_id) order by event_no desc),'[]') from (select * from public.orm_events where (not v_unit or business_unit_id=v_bu) and occurred_on>v_today-90 order by event_no desc limit 50) e) else '[]'::jsonb end,
    'limits',jsonb_build_object('outage',public.res_set('max_minutes_per_outage'),'year',public.res_set('max_minutes_in_12_months'),'percent',public.res_set('early_warning_percent'),'retest',public.res_set('retest_within_days')),
    'uptime',coalesce(v_up,'[]'),'quarter',case when v_q1 is not null then jsonb_build_object('from',(v_q1 at time zone 'Asia/Kuala_Lumpur')::date,'to',(v_q2 at time zone 'Asia/Kuala_Lumpur')::date-1,'publish_by',(v_q2 at time zone 'Asia/Kuala_Lumpur')::date+14) end);
end $$;

-- 10. Reminders: the same daily run -----------------------------------------------------------------------------------------------------------------------
do $$ declare d text := pg_get_viewdef('public.reminder_subjects'::regclass); begin
  if position('resilience_item' in d)=0 then execute 'create or replace view public.reminder_subjects as '||rtrim(d,E'; \n')||$v$
union all
select 'resilience_item', i.id, case i.step when 'run' then case i.kind when 'test' then 'Run ' else 'Evidence for ' end when 'cause' then 'Find the cause of ' else 'Go live with ' end||public.res_ref(i.kind,i.no)||': '||i.title, case when i.step='cause' then 'high' else 'medium' end, i.owner_user_id, i.business_unit_id, i.due_on, 0
  from public.resilience_items i where i.step in ('run','cause','live') and i.due_on is not null and public.permission_enabled(public.res_page(i.kind))
union all
select 'continuity_service', s.id, 'Review the impact of '||public.res_ref('service',s.no)||': '||s.name, case when s.critical then 'high' else 'medium' end, s.owner_user_id, s.business_unit_id, s.next_review_on, 0
  from public.continuity_services s where s.status='active' and public.permission_enabled('page:continuity') and not exists (select 1 from public.resilience_items q where q.record_id=s.id and q.step in ('hod','check','board'))
union all
select 'continuity_plan', p.id, 'Review plan '||public.res_ref('plan',p.no)||': '||p.name, 'medium', p.owner_user_id, p.business_unit_id, p.next_review_on, 0
  from public.continuity_plans p where p.status='active' and public.permission_enabled('page:continuity') and not exists (select 1 from public.resilience_items q where q.record_id=p.id and q.step in ('hod','check'))$v$; end if; end $$;
select pg_temp.patch('public.sync_reminder_rules(text)','resilience_item','when p_key=''register_vendor'' then ''reminders.registers''','when p_key=''register_vendor'' then ''reminders.registers'' when p_key in (''continuity_service'',''continuity_plan'') then ''reminders.continuity''',
  '(''register_vendor'',''register_vendor'',''Vendor review'')','(''register_vendor'',''register_vendor'',''Vendor review''),(''reminders.continuity'',''resilience_item'',''Continuity and technology''),(''continuity_service'',''continuity_service'',''Impact review''),(''continuity_plan'',''continuity_plan'',''Plan review'')',
  'perform public.sync_reminder_rules(''register_vendor''); end if;','perform public.sync_reminder_rules(''register_vendor''); end if;
  if p_key=''reminders.continuity'' then perform public.sync_reminder_rules(''continuity_service''); perform public.sync_reminder_rules(''continuity_plan''); end if;');
select pg_temp.patch('public.review_automation_setting_v1(uuid,text,text)','reminders.continuity','''reminders.registers'')','''reminders.registers'',''reminders.continuity'')');
select pg_temp.patch(f::regprocedure,'resilience_item','''register_contract'',''register_vendor''','''register_contract'',''register_vendor'',''resilience_item'',''continuity_service'',''continuity_plan''')
  from unnest(array['public.run_reminder_cycle_v1(date,boolean)','public.dispatch_due_reminders_v1(timestamptz,integer)','public.get_phase3_7_workspace_v1()']) f;
select pg_temp.patch('public.finished_items(jsonb)','resilience_item','when ''control_issue'' then (select i.status','when ''resilience_item'' then (select i.step not in (''run'',''cause'',''live'') or i.due_on::text is distinct from x->>''effective_due_date'' from public.resilience_items i where i.id=(x->>''entity_id'')::uuid)
    when ''continuity_service'' then (select s.status<>''active'' or s.next_review_on::text is distinct from x->>''effective_due_date'' from public.continuity_services s where s.id=(x->>''entity_id'')::uuid)
    when ''continuity_plan'' then (select s.status<>''active'' or s.next_review_on::text is distinct from x->>''effective_due_date'' from public.continuity_plans s where s.id=(x->>''entity_id'')::uuid)
    when ''control_issue'' then (select i.status');
do $$ declare d text := pg_get_viewdef('public.reminder_engine_dashboard_v1'::regclass); begin
  if position('resilience_item' in d)=0 then
    if position('''register_vendor''::text]' in d)=0 then raise exception 'reminder_engine_dashboard_v1 is not the version this migration expects'; end if;
    execute 'create or replace view public.reminder_engine_dashboard_v1 as '||replace(d,'''register_vendor''::text]','''register_vendor''::text, ''resilience_item''::text, ''continuity_service''::text, ''continuity_plan''::text]'); end if;
  perform public.sync_reminder_rules('reminders.continuity'); end $$;

-- 11. Files, audit log, registers, units, set-up list ---------------------------------------------------------------------------------------------------------
select pg_temp.patch('public.can_read_evidence_file(text)','resilience_item','    or (exists (select 1 from public.regulatory_documents d','    or exists (select 1 from public.user_roles r join public.workflow_files f on f.storage_path=p_path and f.entity_type=''resilience_item'' where r.user_id=auth.uid() and r.is_active and r.role in (''risk_officer'',''tech_risk'',''management_approver'') and (public.permission_enabled(''page:continuity'') or public.permission_enabled(''page:technology'')))
    or (exists (select 1 from public.regulatory_documents d');
select pg_temp.patch('public.audit_item_name(text,text)','resilience_item','when ''orm_event'' then','when ''resilience_item'' then (select public.res_ref(kind,no)||'' ''||title from public.resilience_items where id=v)
    when ''continuity_service'' then coalesce((select public.res_ref(''service'',no)||'' ''||name from public.continuity_services where id=v),(select title from public.resilience_items where record_id=v order by created_at desc limit 1))
    when ''continuity_plan'' then coalesce((select public.res_ref(''plan'',no)||'' ''||name from public.continuity_plans where id=v),(select title from public.resilience_items where record_id=v order by created_at desc limit 1))
    when ''orm_event'' then');
select pg_temp.patch('public.register_can_retire(text,uuid)','continuity_service_uses','begin
','begin
  if exists (select 1 from public.continuity_service_uses u join public.continuity_services s on s.id=u.service_id and s.status=''active'' where (p_kind=''system'' and u.system_id=p_id) or (p_kind=''vendor'' and u.vendor_id=p_id)) then raise exception ''A service still depends on it. Change the service first''; end if;
');
select pg_temp.patch('public.save_business_unit_v1(uuid,text,text,text,boolean)','resilience_items','then raise exception ''This unit still has open work, or records in the registers''','or exists (select 1 from public.resilience_items where business_unit_id=b.id and step not in (''done'',''stopped'')) or exists (select 1 from public.continuity_services where business_unit_id=b.id and status=''active'') or exists (select 1 from public.continuity_plans where business_unit_id=b.id and status=''active'')
       then raise exception ''This unit still has open work, or records in the registers''');
select pg_temp.patch('public.get_client_setup_v1()','page:continuity','Without a Technology Risk Officer, Risk checks the systems too'')) else ''[]''::jsonb end','Without a Technology Risk Officer, Risk checks the systems too'')) else ''[]''::jsonb end || case when public.permission_enabled(''page:continuity'') or public.permission_enabled(''page:technology'') then jsonb_build_array(jsonb_build_object(''key'',''continuity'',''label'',''Continuity and technology risk have a Risk Officer and a Management approver'',
        ''ok'',(v_roles->>''risk_officer'')::int>0 and (v_roles->>''management_approver'')::int>0,''detail'',''Risk checks targets, plans and tests. The Management approver records what the Board decided and sees the early warnings'')) else ''[]''::jsonb end');

-- 12. Rights --------------------------------------------------------------------------------------------------------------------------------------------------
do $$ declare f regprocedure; n text; begin
  for f, n in select p.oid::regprocedure, p.proname from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('set_client_continuity_v1','res_set','res_ref','res_page','res_hours','res_time','res_ids','plan_target','downtime_minutes','service_chain','resilience_actions','resilience_clean','resilience_log','resilience_issue','resilience_new_no','open_plan_test','apply_resilience','start_resilience_v1','act_resilience_v1','get_resilience_v1') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role',f);
    if n in ('start_resilience_v1','act_resilience_v1','get_resilience_v1') then execute format('grant execute on function %s to authenticated',f); end if;
  end loop; end $$;
revoke all on public.reminder_subjects, public.reminder_engine_dashboard_v1 from public, anon, authenticated;
commit;
