-- 065 — Shared base for the next modules: systems, vendors, contracts, and links between BNM paragraphs and controls (DEC-068).
--   * Systems and vendors: the unit adds, the HOD approves, then Technology risk or Risk decides (critical, outsourcing, material).
--   * Contracts: Procurement records the signed PDF, the HOD of the unit confirms. Alerts start 9 months (material) or 6 months before the end.
--   * A register row is always the approved version. Every new record, change or removal is a request that goes through the same people.
--   * Links: matching words or the AI suggest which control covers a paragraph. A person in Compliance decides. Nothing links by itself.
--   * Off for every client until Noventra switches it on (set_client_registers_v1).
-- Safe to run again.
begin;

create or replace function pg_temp.patch(p_fn regprocedure, p_mark text, variadic p_pairs text[]) returns void language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn); i int; begin
  if position(p_mark in d)>0 then return; end if;
  for i in 1..array_length(p_pairs,1)/2 loop
    if position(p_pairs[i*2-1] in d)=0 then raise exception '% is not the version this migration expects (part %)', p_fn, i; end if;
    d := replace(d,p_pairs[i*2-1],p_pairs[i*2]);
  end loop; execute d; end $f$;

-- 1. The switch, the roles and the permissions ----------------------------------------------------------------
do $$ begin
  if position('registers' in (select pg_get_constraintdef(oid) from pg_constraint where conname='client_profile_disabled_modules_check'))=0 then
    alter table public.client_profile drop constraint client_profile_disabled_modules_check;
    alter table public.client_profile add constraint client_profile_disabled_modules_check
      check (disabled_modules <@ array['ai','builder','reports','compliance','orm','registers'] and not disabled_modules @> array['compliance','orm']);
    update public.client_profile set disabled_modules=disabled_modules||'{registers}' where not 'registers'=any(disabled_modules);
    alter table public.client_profile alter column disabled_modules set default '{registers}';
  end if; end $$;
alter table public.user_roles drop constraint if exists user_roles_role_check;
alter table public.user_roles add constraint user_roles_role_check check (role in ('admin','head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker','risk_officer','management_approver','orr_approver','orr_submitter','procurement','tech_risk'));
insert into public.role_permissions(role,permission) select r,p from (values
  ('bu_maker','page:registers'),('bu_maker','register_system_add'),('bu_maker','register_vendor_add'),
  ('bu_head','page:registers'),('bu_head','register_system_add'),('bu_head','register_vendor_add'),
  ('procurement','page:registers'),('procurement','register_vendor_add'),('procurement','register_contract_add'),
  ('risk_officer','page:registers'),('risk_officer','register_system_check'),('risk_officer','register_vendor_check'),
  ('tech_risk','page:registers'),('tech_risk','register_system_check'),
  ('compliance_executive','page:registers'),('compliance_manager','page:registers'),('head_compliance','page:registers'),
  ('compliance_executive','page:links'),('compliance_manager','page:links'),('head_compliance','page:links')) x(r,p) on conflict do nothing;
select pg_temp.patch('public.permission_enabled(text)','registers','or (m=''compliance'' and p_permission in (','or (m=''registers'' and (p_permission in (''page:registers'',''page:links'') or p_permission like ''register\_%''))
       or (m=''compliance'' and p_permission in (''page:links'',');
select pg_temp.patch('public.save_client_profile_v1(jsonb)','where singleton returning','updated_at=now() returning * into a','updated_at=now() where singleton returning * into a');   -- already on Live since 1 Jan 2027
select pg_temp.patch('public.save_client_profile_v1(jsonb)','registers','t not in (''compliance'',''orm'')','t not in (''compliance'',''orm'',''registers'')','x in (''compliance'',''orm'')','x in (''compliance'',''orm'',''registers'')');   -- Supabase refuses an update without a condition when the call comes from the browser
select pg_temp.patch('public.get_my_access_v1()','page:registers','''page:cet'',''page:issues''','''page:cet'',''page:registers'',''page:links'',''page:issues''','when ''orr_submitter'' then ''BNM report submitter''','when ''orr_submitter'' then ''BNM report submitter'' when ''procurement'' then ''Procurement'' when ''tech_risk'' then ''Technology Risk Officer''');
select pg_temp.patch('public.admin_list_users_v1()','page:registers','case when public.permission_enabled(''page:orm'') then ''["risk_officer","management_approver","orr_approver","orr_submitter"]''::jsonb else ''[]''::jsonb end',
  'case when public.permission_enabled(''page:orm'') then ''["risk_officer","management_approver","orr_approver","orr_submitter"]''::jsonb when public.permission_enabled(''page:registers'') then ''["risk_officer"]''::jsonb else ''[]''::jsonb end || case when public.permission_enabled(''page:registers'') then ''["procurement","tech_risk"]''::jsonb else ''[]''::jsonb end');
create or replace function public.set_client_registers_v1(p_on boolean) returns jsonb language plpgsql security definer set search_path to '' as $$   -- only Noventra may call this
declare b public.client_profile%rowtype; a public.client_profile%rowtype; begin
  select * into b from public.client_profile for update;
  update public.client_profile set disabled_modules=array_remove(b.disabled_modules,'registers')||case when p_on then '{}'::text[] else array['registers'] end, updated_at=now() where singleton returning * into a;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state) values (auth.uid(),'system','client_modules_changed','client_profile','client','administration',to_jsonb(b),to_jsonb(a));
  return jsonb_build_object('registers',coalesce(p_on,false)); end $$;

-- 2. Records --------------------------------------------------------------------------------------------------
create table if not exists public.register_vendors(
  id uuid primary key, no bigint generated always as identity unique, name text not null check (length(name)<=160), company_no text, service text not null, location text,
  business_unit_id uuid not null references public.business_units(id), owner_user_id uuid not null references auth.users(id), exit_plan text,
  outsourcing boolean not null, material boolean not null, reason text not null, next_review_on date not null,
  status text not null default 'active' check (status in ('active','retired')), approved_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (outsourcing or not material), check (not material or exit_plan is not null));
create unique index if not exists register_vendors_name on public.register_vendors(lower(name)) where status='active';
create table if not exists public.register_systems(
  id uuid primary key, no bigint generated always as identity unique, name text not null check (length(name)<=160), purpose text not null,
  business_unit_id uuid not null references public.business_units(id), owner_user_id uuid not null references auth.users(id), vendor_id uuid references public.register_vendors(id),
  hosting text not null check (hosting in ('own','vendor','cloud')), live_since date not null, support_ends date, recovery_hours int check (recovery_hours between 0 and 8760),
  critical boolean not null, reason text not null, status text not null default 'active' check (status in ('active','retired')), approved_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (hosting='own' or vendor_id is not null));
create unique index if not exists register_systems_name on public.register_systems(lower(name)) where status='active';
create index if not exists register_systems_vendor on public.register_systems(vendor_id);
create table if not exists public.register_contracts(
  id uuid primary key, no bigint generated always as identity unique, vendor_id uuid not null references public.register_vendors(id), title text not null, reference text,
  business_unit_id uuid not null references public.business_units(id), owner_user_id uuid not null references auth.users(id), starts_on date not null, ends_on date not null, notice_days int check (notice_days between 0 and 730),
  value_rm numeric(16,2) check (value_rm>=0), file_id uuid not null references public.workflow_files(id), replaces_id uuid references public.register_contracts(id),
  plan text check (plan in ('renew','replace','end')), plan_note text, plan_by uuid, plan_at timestamptz,
  status text not null default 'active' check (status in ('active','retired')), approved_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (ends_on>=starts_on));
create index if not exists register_contracts_vendor on public.register_contracts(vendor_id);
create unique index if not exists register_contracts_replaces on public.register_contracts(replaces_id) where status='active';
create table if not exists public.register_requests(
  id uuid primary key default gen_random_uuid(), kind text not null check (kind in ('system','vendor','contract')), record_id uuid not null, action text not null check (action in ('new','change','retire')),
  business_unit_id uuid not null references public.business_units(id), data jsonb not null, note text, file_id uuid references public.workflow_files(id),
  status text not null check (status in ('hod','check','returned','approved','withdrawn')), submitted_by uuid not null references auth.users(id), submitted_at timestamptz not null default now(),
  hod_by uuid, hod_at timestamptz, checked_by uuid, checked_at timestamptz, comment text, created_at timestamptz not null default now());
create unique index if not exists register_requests_open on public.register_requests(record_id) where status in ('hod','check','returned');
create index if not exists register_requests_record on public.register_requests(record_id);
create table if not exists public.control_link_notes(
  clause_id uuid primary key references public.regulatory_clauses(id) on delete cascade, note text, suggested_control text, request_id uuid, at timestamptz not null default now());
create sequence if not exists public.compliance_control_no;
do $$ declare t text; begin foreach t in array array['register_vendors','register_systems','register_contracts','register_requests','control_link_notes'] loop
  execute format('alter table public.%I enable row level security',t); execute format('revoke all on public.%I from public, anon, authenticated',t);
  execute format('drop trigger if exists limit_text_length on public.%I',t); execute format('create trigger limit_text_length before insert or update on public.%I for each row execute function public.limit_text_length()',t); end loop; end $$;
revoke all on sequence public.compliance_control_no from public, anon, authenticated;

alter table public.workflow_files drop constraint if exists workflow_files_entity_type_check;
alter table public.workflow_files add constraint workflow_files_entity_type_check check (entity_type in ('remediation_action','cet_test','control_issue','orm_event','orm_result','orm_report','orm_project','orm_business','register_contract'));
alter table public.workflow_decisions drop constraint if exists workflow_decisions_entity_type_check;
alter table public.workflow_decisions add constraint workflow_decisions_entity_type_check check (entity_type in ('remediation_submission','remediation_extension','cet_test','cet_schedule','control_issue','orm_event','orm_kri','orm_result','orm_report','orm_risk','orm_project','orm_business',
  'register_system','register_vendor','register_contract','compliance_control','control_link'));
select pg_temp.patch('public.workflow_log(text,uuid,text,text,text,jsonb)','registers','then ''operational_risk'' else','then ''operational_risk'' when p_type like ''register\_%'' then ''registers'' else');

-- 3. Small helpers ------------------------------------------------------------------------------------------------
create or replace function public.register_ref(p_kind text, p_no bigint) returns text language sql immutable set search_path to '' as $$
  select case p_kind when 'system' then 'SYS-' when 'vendor' then 'VEN-' else 'CON-' end||lpad(p_no::text,greatest(3,length(p_no::text)),'0') $$;
create or replace function public.has_procurement() returns boolean language sql stable security definer set search_path to '' as $$ select exists (select 1 from public.user_roles where role='procurement' and is_active) $$;
/* Who may send a request of this kind. Without a Procurement person, the unit records its own contracts and the HOD confirms them. */
create or replace function public.can_send_register(p_kind text) returns boolean language sql stable security definer set search_path to '' as $$
  select public.permission_enabled('page:registers') and (exists (select 1 from public.user_roles r join public.role_permissions p on p.role=r.role where r.user_id=auth.uid() and r.is_active and p.permission='register_'||p_kind||'_add')
    or (p_kind='contract' and public.current_app_role()='bu_maker' and not public.has_procurement())) $$;
create or replace function public.can_check_register(p_kind text) returns boolean language sql stable security definer set search_path to '' as $$
  select public.permission_enabled('page:registers') and exists (select 1 from public.user_roles r join public.role_permissions p on p.role=r.role where r.user_id=auth.uid() and r.is_active and p.permission='register_'||p_kind||'_check') $$;
/* The first day of the alert, and the day by which the unit decides what happens after the contract. */
create or replace function public.contract_alert_from(p_ends date, p_material boolean) returns date language sql stable security definer set search_path to '' as $$
  select p_ends-(public.get_active_setting('reminders.registers')->>case when p_material then 'contract_alert_days_material' else 'contract_alert_days_other' end)::int $$;
create or replace function public.contract_decide_by(p_ends date, p_material boolean, p_from date) returns date language sql stable security definer set search_path to '' as $$
  select least(p_ends,greatest(public.contract_alert_from(p_ends,p_material),p_from)+(public.get_active_setting('reminders.registers')->>'contract_decide_within_days')::int) $$;
create or replace function public.register_date(p text, p_label text) returns date language plpgsql immutable set search_path to '' as $$
declare d date; begin if public.clean_text(p) is null then return null; end if;
  begin if p !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'x'; end if; d := p::date; exception when others then raise exception '%: enter a valid date', p_label; end;
  if d not between date '1980-01-01' and date '2100-12-31' then raise exception '%: enter a valid date', p_label; end if; return d; end $$;
create or replace function public.register_int(p text, p_label text, p_max int) returns int language plpgsql immutable set search_path to '' as $$
begin if public.clean_text(p) is null then return null; end if;
  if btrim(p) !~ '^\d{1,6}$' or btrim(p)::int>p_max then raise exception '%: enter a whole number from 0 to %', p_label, to_char(p_max,'FM999,999'); end if; return btrim(p)::int; end $$;

/* Checks what a person typed and returns only the known fields. */
create or replace function public.register_clean(p_kind text, p_id uuid, p_unit uuid, p jsonb) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_name text := public.clean_text(p->>case when p_kind='contract' then 'title' else 'name' end); v_owner uuid; v_vendor uuid; v_old uuid; a date; b date; c date; v_val numeric; v_dup text;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid record'; end if;
  begin v_owner := nullif(p->>'owner','')::uuid; v_vendor := nullif(p->>'vendor','')::uuid; v_old := nullif(p->>'replaces','')::uuid; exception when others then raise exception 'Choose from the list'; end;
  if v_name is null or length(v_name)>160 then raise exception 'Enter a name of up to 160 characters'; end if;
  if not exists (select 1 from public.user_roles r where r.user_id=v_owner and r.is_active and r.business_unit_id=p_unit) then raise exception 'Choose an owner who works in this Business Unit'; end if;
  if p_kind<>'vendor' and v_vendor is not null and not exists (select 1 from public.register_vendors x where x.id=v_vendor and x.status='active') then raise exception 'Choose a vendor from the approved vendor list'; end if;
  if p_kind='system' then
    select u.name into v_dup from public.register_systems s join public.business_units u on u.id=s.business_unit_id where s.status='active' and lower(s.name)=lower(v_name) and s.id<>p_id;
    if v_dup is not null then raise exception 'This system is already in the list. It belongs to %', v_dup; end if;
    if public.clean_text(p->>'purpose') is null then raise exception 'Say what runs on this system'; end if;
    if coalesce(p->>'hosting','') not in ('own','vendor','cloud') then raise exception 'Choose where the system runs'; end if;
    if p->>'hosting'<>'own' and v_vendor is null then raise exception 'Choose the vendor that runs this system'; end if;
    a := public.register_date(p->>'live_since','In use since'); b := public.register_date(p->>'support_ends','Support ends');
    if a is null then raise exception 'Enter since when the system is in use'; end if; if a>public.malaysia_today() then raise exception 'In use since: this date is in the future'; end if;
    return jsonb_build_object('name',v_name,'purpose',public.clean_text(p->>'purpose'),'owner',v_owner,'vendor',v_vendor,'hosting',p->>'hosting','live_since',a,'support_ends',b,'recovery_hours',public.register_int(p->>'recovery_hours','Back in service within',8760));
  elsif p_kind='vendor' then
    select u.name into v_dup from public.register_vendors s join public.business_units u on u.id=s.business_unit_id where s.status='active' and lower(s.name)=lower(v_name) and s.id<>p_id;
    if v_dup is not null then raise exception 'This vendor is already in the list. It belongs to %', v_dup; end if;
    if public.clean_text(p->>'service') is null then raise exception 'Say what the vendor does for you'; end if;
    return jsonb_build_object('name',v_name,'company_no',left(public.clean_text(p->>'company_no'),40),'service',public.clean_text(p->>'service'),'location',left(public.clean_text(p->>'location'),160),'owner',v_owner,'exit_plan',public.clean_text(p->>'exit_plan'));
  else
    if v_vendor is null then raise exception 'Choose the vendor'; end if;
    a := public.register_date(p->>'starts_on','Contract starts'); b := public.register_date(p->>'ends_on','Contract ends');
    if a is null or b is null then raise exception 'Enter the start and the end of the contract'; end if; if b<a then raise exception 'The contract cannot end before it starts'; end if;
    begin v_val := nullif(replace(btrim(coalesce(p->>'value_rm','')),',',''),'')::numeric; exception when others then raise exception 'Value: enter an amount in RM, for example 250,000'; end;
    if v_val<0 or v_val>=1e13 or v_val='NaN' then raise exception 'Value: enter an amount in RM, for example 250,000'; end if;
    if v_old is not null then
      if not exists (select 1 from public.register_contracts x where x.id=v_old and x.status='active' and x.id<>p_id and x.business_unit_id=p_unit) then raise exception 'Choose a contract of this Business Unit that is still in the list'; end if;
      if exists (select 1 from public.register_contracts x where x.replaces_id=v_old and x.status='active' and x.id<>p_id) then raise exception 'That contract was already replaced by another one'; end if; end if;
    return jsonb_build_object('title',v_name,'vendor',v_vendor,'reference',left(public.clean_text(p->>'reference'),80),'owner',v_owner,'starts_on',a,'ends_on',b,'notice_days',public.register_int(p->>'notice_days','Notice',730),'value_rm',round(v_val,2),'replaces',v_old);
  end if;
end $$;
create or replace function public.register_can_retire(p_kind text, p_id uuid) returns void language plpgsql stable security definer set search_path to '' as $$
begin
  if p_kind='vendor' and (exists (select 1 from public.register_systems where vendor_id=p_id and status='active') or exists (select 1 from public.register_contracts where vendor_id=p_id and status='active' and ends_on>=public.malaysia_today())) then
    raise exception 'This vendor still has a system or a running contract. Remove or move those first'; end if; end $$;
create or replace function public.register_unit(p_kind text, p_id uuid) returns uuid language sql stable security definer set search_path to '' as $$
  select case p_kind when 'system' then (select business_unit_id from public.register_systems where id=p_id and status='active') when 'vendor' then (select business_unit_id from public.register_vendors where id=p_id and status='active')
    when 'contract' then (select business_unit_id from public.register_contracts where id=p_id and status='active') end $$;

-- 4. Sending and approving ----------------------------------------------------------------------------------------
create or replace function public.submit_register_v1(p_kind text, p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare q public.register_requests%rowtype; v_id uuid := coalesce(p_id,gen_random_uuid()); v_unit uuid; v_data jsonb; v_file uuid; v_hod boolean := public.current_app_role()='bu_head'; v_note text := public.clean_text(p->>'note'); v_status text;
begin
  perform public.require_app_permission('page:registers');
  if p_kind is null or p_kind not in ('system','vendor','contract') or p_action is null or p_action not in ('new','change','retire') then raise exception 'Invalid request'; end if;
  if not public.can_send_register(p_kind) then raise exception 'Access denied: your role does not permit this action' using errcode='insufficient_privilege'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('register'||v_id::text));
  select * into q from public.register_requests where record_id=v_id and status in ('hod','check','returned') for update;
  if q.id is not null and q.kind<>p_kind then raise exception 'This record was not found'; end if;
  if q.status in ('hod','check') then raise exception 'A request for this record is already waiting for a decision'; end if;
  if q.id is not null then p_action := q.action; v_unit := q.business_unit_id;
  elsif p_id is not null then
    if p_action='new' then raise exception 'Invalid request'; end if;
    v_unit := public.register_unit(p_kind,p_id); if v_unit is null then raise exception 'This record was not found'; end if;
  else
    if p_action<>'new' then raise exception 'This record was not found'; end if;
    if public.is_unit_user() then v_unit := public.current_app_bu(); else begin v_unit := nullif(p->>'unit','')::uuid; exception when others then v_unit := null; end; end if;
    if not exists (select 1 from public.business_units where id=v_unit and is_active) then raise exception 'Choose the Business Unit'; end if;
  end if;
  if public.is_unit_user() and v_unit is distinct from public.current_app_bu() then raise exception 'Access denied: this record belongs to another Business Unit' using errcode='insufficient_privilege'; end if;
  if p_action='retire' then
    if v_note is null then raise exception 'Say why it can be removed'; end if;
    perform public.register_can_retire(p_kind,v_id); v_data := '{}';
  else
    v_data := public.register_clean(p_kind,v_id,v_unit,p);
    if p_action='new' and p_kind='contract' and (v_data->>'ends_on')::date<public.malaysia_today() then raise exception 'This contract has already ended'; end if;
    if p_action='change' and v_note is null then raise exception 'Say what changed and why'; end if;
    if p_kind='contract' then
      if public.clean_text(p_file->>'storage_path') is not null then v_file := public.accept_workflow_file(p_file,'register_contract',v_id,v_unit); else v_file := q.file_id; end if;
      if v_file is null and p_action='new' then raise exception 'Add the signed contract as a PDF'; end if;
    end if;
  end if;
  v_status := case when v_hod and p_kind<>'contract' then 'check' else 'hod' end;   -- the HOD's own request goes straight to the second check
  if q.id is null then
    insert into public.register_requests(kind,record_id,action,business_unit_id,data,note,file_id,status,submitted_by,hod_by,hod_at)
    values (p_kind,v_id,p_action,v_unit,v_data,v_note,v_file,v_status,auth.uid(),case when v_status='check' then auth.uid() end,case when v_status='check' then now() end) returning * into q;
  else
    update public.register_requests set data=v_data, note=v_note, file_id=v_file, status=v_status, submitted_by=auth.uid(), submitted_at=now(), hod_by=case when v_status='check' then auth.uid() end, hod_at=case when v_status='check' then now() end, checked_by=null, checked_at=null, comment=null where id=q.id returning * into q;
  end if;
  perform public.workflow_log('register_'||p_kind,v_id,'sent',p_action,v_note,jsonb_build_object('request_id',q.id,'data',v_data));
  return jsonb_build_object('ok',true,'id',v_id,'request_id',q.id,'status',q.status);
end $$;

create or replace function public.withdraw_register_v1(p_request_id uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare q public.register_requests%rowtype; begin
  perform public.require_app_permission('page:registers');
  select * into q from public.register_requests where id=p_request_id for update;
  if q.id is null or (public.is_unit_user() and q.business_unit_id is distinct from public.current_app_bu()) then raise exception 'This request was not found'; end if;
  if q.status not in ('hod','check','returned') then raise exception 'This request is already decided'; end if;
  if q.submitted_by<>auth.uid() and not (q.status='returned' and public.can_send_register(q.kind)) then raise exception 'Only the person who sent it can withdraw it' using errcode='insufficient_privilege'; end if;
  update public.register_requests set status='withdrawn' where id=q.id;
  perform public.workflow_log('register_'||q.kind,q.record_id,'sent','withdrawn',null,jsonb_build_object('request_id',q.id));
  return jsonb_build_object('ok',true); end $$;

create or replace function public.apply_register_request(q public.register_requests, v jsonb) returns void language plpgsql security definer set search_path to '' as $$
declare d jsonb; v_mat boolean; v_months int; v_set jsonb := public.get_active_setting('reminders.registers'); c public.register_contracts%rowtype;
begin
  if q.action='retire' then
    perform public.register_can_retire(q.kind,q.record_id);
    if q.kind='system' then update public.register_systems set status='retired', updated_at=now() where id=q.record_id and status='active';
    elsif q.kind='vendor' then update public.register_vendors set status='retired', updated_at=now() where id=q.record_id and status='active';
    else update public.register_contracts set status='retired', updated_at=now() where id=q.record_id and status='active'; end if;
    return;
  end if;
  d := public.register_clean(q.kind,q.record_id,q.business_unit_id,q.data);   -- again, because the lists can change while a request waits
  if q.kind='system' then
    insert into public.register_systems(id,name,purpose,business_unit_id,owner_user_id,vendor_id,hosting,live_since,support_ends,recovery_hours,critical,reason)
    values (q.record_id,d->>'name',d->>'purpose',q.business_unit_id,(d->>'owner')::uuid,(d->>'vendor')::uuid,d->>'hosting',(d->>'live_since')::date,(d->>'support_ends')::date,(d->>'recovery_hours')::int,(v->>'critical')::boolean,v->>'reason')
    on conflict (id) do update set name=excluded.name,purpose=excluded.purpose,owner_user_id=excluded.owner_user_id,vendor_id=excluded.vendor_id,hosting=excluded.hosting,live_since=excluded.live_since,support_ends=excluded.support_ends,recovery_hours=excluded.recovery_hours,critical=excluded.critical,reason=excluded.reason,approved_at=now(),updated_at=now();
  elsif q.kind='vendor' then
    v_mat := (v->>'material')::boolean; v_months := (v_set->>case when v_mat then 'vendor_review_months_material' else 'vendor_review_months_other' end)::int;
    insert into public.register_vendors(id,name,company_no,service,location,business_unit_id,owner_user_id,exit_plan,outsourcing,material,reason,next_review_on)
    values (q.record_id,d->>'name',d->>'company_no',d->>'service',d->>'location',q.business_unit_id,(d->>'owner')::uuid,d->>'exit_plan',(v->>'outsourcing')::boolean,v_mat,v->>'reason',(public.malaysia_today()+make_interval(months=>v_months))::date)
    on conflict (id) do update set name=excluded.name,company_no=excluded.company_no,service=excluded.service,location=excluded.location,owner_user_id=excluded.owner_user_id,exit_plan=excluded.exit_plan,outsourcing=excluded.outsourcing,material=excluded.material,reason=excluded.reason,next_review_on=excluded.next_review_on,approved_at=now(),updated_at=now();
  else
    select * into c from public.register_contracts where id=q.record_id;
    perform public.require_file(coalesce(q.file_id,c.file_id));
    insert into public.register_contracts(id,vendor_id,title,reference,business_unit_id,owner_user_id,starts_on,ends_on,notice_days,value_rm,file_id,replaces_id)
    values (q.record_id,(d->>'vendor')::uuid,d->>'title',d->>'reference',q.business_unit_id,(d->>'owner')::uuid,(d->>'starts_on')::date,(d->>'ends_on')::date,(d->>'notice_days')::int,(d->>'value_rm')::numeric,coalesce(q.file_id,c.file_id),(d->>'replaces')::uuid)
    on conflict (id) do update set vendor_id=excluded.vendor_id,title=excluded.title,reference=excluded.reference,owner_user_id=excluded.owner_user_id,starts_on=excluded.starts_on,ends_on=excluded.ends_on,notice_days=excluded.notice_days,value_rm=excluded.value_rm,file_id=excluded.file_id,replaces_id=excluded.replaces_id,approved_at=now(),updated_at=now(),
      plan=case when register_contracts.ends_on=excluded.ends_on then register_contracts.plan end, plan_note=case when register_contracts.ends_on=excluded.ends_on then register_contracts.plan_note end,
      plan_by=case when register_contracts.ends_on=excluded.ends_on then register_contracts.plan_by end, plan_at=case when register_contracts.ends_on=excluded.ends_on then register_contracts.plan_at end;   -- a new end date needs a new decision
  end if;
end $$;

create or replace function public.decide_register_v1(p_request_id uuid, p_decision text, p_comment text default null, p jsonb default '{}') returns jsonb language plpgsql security definer set search_path to '' as $$
declare q public.register_requests%rowtype; v_step text; v jsonb := '{}'; v_reason text := public.clean_text(p->>'reason'); v_comment text := public.clean_text(p_comment);
begin
  perform public.require_app_permission('page:registers');
  if p_decision is null or p_decision not in ('approved','returned') then raise exception 'Decision must be approve or return'; end if;
  select * into q from public.register_requests where id=p_request_id;
  if q.id is null then raise exception 'This request was not found'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('register_apply')); select * into q from public.register_requests where id=p_request_id for update;
  v_step := q.status;
  if v_step='hod' then perform public.require_free_hod(q.business_unit_id,array[q.submitted_by]);
  elsif v_step='check' then
    if not public.can_check_register(q.kind) then raise exception 'Access denied: this step belongs to %', case when q.kind='system' then 'Technology risk' else 'Risk' end using errcode='insufficient_privilege'; end if;
    if auth.uid() in (q.submitted_by,q.hod_by) then raise exception 'Segregation of duties: you cannot check your own work' using errcode='check_violation'; end if;
  else raise exception 'This request is not waiting for a decision'; end if;
  if p_decision='returned' then
    if v_comment is null then raise exception 'A comment is required when you return it'; end if;
    update public.register_requests set status='returned', comment=v_comment, hod_by=case when v_step='check' then hod_by end where id=q.id;
  elsif v_step='hod' and q.kind<>'contract' then
    update public.register_requests set status='check', hod_by=auth.uid(), hod_at=now() where id=q.id;
  else
    if q.kind<>'contract' and q.action<>'retire' then
      if q.kind='system' then
        if coalesce(p->>'critical','') not in ('yes','no') then raise exception 'Decide whether the system is critical'; end if; v := jsonb_build_object('critical',p->>'critical'='yes');
      else
        if coalesce(p->>'type','') not in ('material','outsourcing','none') then raise exception 'Decide what kind of vendor it is'; end if; v := jsonb_build_object('outsourcing',p->>'type'<>'none','material',p->>'type'='material');
        if p->>'type'='material' and q.data->>'exit_plan' is null then raise exception 'A material vendor needs an exit plan. Return it so that the unit can write one'; end if;
      end if;
      if v_reason is null then raise exception 'Give the reason for your decision'; end if; v := v||jsonb_build_object('reason',v_reason);
    end if;
    perform public.apply_register_request(q,v);
    update public.register_requests set status='approved', checked_by=auth.uid(), checked_at=now(), hod_by=coalesce(hod_by,case when v_step='hod' then auth.uid() end), hod_at=coalesce(hod_at,case when v_step='hod' then now() end), data=data||v where id=q.id;
  end if;
  perform public.workflow_log('register_'||q.kind,q.record_id,v_step,p_decision,coalesce(v_comment,v_reason),jsonb_build_object('request_id',q.id,'action',q.action)||v);
  return jsonb_build_object('ok',true,'id',q.record_id,'status',(select status from public.register_requests where id=q.id));
end $$;

/* What happens when the contract ends. Answering this stops the reminders. */
create or replace function public.plan_contract_v1(p_contract_id uuid, p_plan text, p_note text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare c public.register_contracts%rowtype; begin
  perform public.require_app_permission('page:registers');
  select * into c from public.register_contracts where id=p_contract_id and status='active' for update;
  if c.id is null or (public.is_unit_user() and c.business_unit_id is distinct from public.current_app_bu()) then raise exception 'This contract was not found'; end if;
  if not (public.is_unit_user() or public.current_app_role()='procurement') then raise exception 'Access denied: the Business Unit or Procurement decides this' using errcode='insufficient_privilege'; end if;
  if p_plan is null or p_plan not in ('renew','replace','end') then raise exception 'Choose what happens when the contract ends'; end if;
  if public.clean_text(p_note) is null then raise exception 'Add a short note about the next step'; end if;
  if exists (select 1 from public.register_contracts x where x.replaces_id=c.id and x.status='active') then raise exception 'This contract was already replaced'; end if;
  update public.register_contracts set plan=p_plan, plan_note=public.clean_text(p_note), plan_by=auth.uid(), plan_at=now(), updated_at=now() where id=c.id;
  perform public.workflow_log('register_contract',c.id,'plan',p_plan,p_note,jsonb_build_object('ends_on',c.ends_on));
  return jsonb_build_object('ok',true); end $$;

-- 5. Reading ------------------------------------------------------------------------------------------------------------
create or replace function public.get_registers_v1() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_me uuid := auth.uid(); v_scoped boolean; v_bu uuid; v_today date := public.malaysia_today(); v_items jsonb;
begin
  perform public.require_app_permission('page:registers'); v_scoped := public.is_unit_user(); v_bu := public.current_app_bu();
  with act as (
    select 'system'::text kind, s.id, s.no, s.name, s.status, s.business_unit_id bu, s.owner_user_id owner, jsonb_build_object('purpose',s.purpose,'vendor',s.vendor_id,'hosting',s.hosting,'live_since',s.live_since,'support_ends',s.support_ends,'recovery_hours',s.recovery_hours,'critical',s.critical,'reason',s.reason) d from public.register_systems s
    union all select 'vendor', s.id, s.no, s.name, s.status, s.business_unit_id, s.owner_user_id, jsonb_build_object('company_no',s.company_no,'service',s.service,'location',s.location,'exit_plan',s.exit_plan,'outsourcing',s.outsourcing,'material',s.material,'reason',s.reason,'next_review_on',s.next_review_on,
        'review_due',s.status='active' and s.next_review_on<=v_today+30,'systems',(select count(*) from public.register_systems x where x.vendor_id=s.id and x.status='active'),'critical_systems',(select count(*) from public.register_systems x where x.vendor_id=s.id and x.status='active' and x.critical),
        'contracts',(select count(*) from public.register_contracts x where x.vendor_id=s.id and x.status='active' and x.ends_on>=v_today)) from public.register_vendors s
    union all select 'contract', s.id, s.no, s.title, s.status, s.business_unit_id, s.owner_user_id, jsonb_build_object('vendor',s.vendor_id,'reference',s.reference,'starts_on',s.starts_on,'ends_on',s.ends_on,'notice_days',s.notice_days,'value_rm',s.value_rm,'replaces',s.replaces_id,'material',v.material,
        'alert_from',public.contract_alert_from(s.ends_on,v.material),'decide_by',public.contract_decide_by(s.ends_on,v.material,s.approved_at::date),'plan',s.plan,'plan_note',s.plan_note,'plan_by',public.person_label(s.plan_by),'plan_at',s.plan_at,
        'replaced_by',(select public.register_ref('contract',x.no) from public.register_contracts x where x.replaces_id=s.id and x.status='active'),
        'file',(select jsonb_build_object('file_name',f.file_name,'storage_path',f.storage_path,'size_bytes',f.size_bytes,'uploaded_by',public.person_label(f.uploaded_by),'uploaded_at',f.created_at) from public.workflow_files f where f.id=s.file_id)) from public.register_contracts s join public.register_vendors v on v.id=s.vendor_id
  ), req as (select * from public.register_requests where status in ('hod','check','returned')
  ), rec as (
    select a.kind, a.id, a.no, a.name, a.status state, a.bu, a.owner, a.d, r.id rid from act a left join req r on r.record_id=a.id
    union all select r.kind, r.record_id, null, coalesce(r.data->>'name',r.data->>'title'), 'new', r.business_unit_id, (r.data->>'owner')::uuid, r.data-'name'-'title'-'owner', r.id from req r where r.action='new'
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind',x.kind,'id',x.id,'ref',case when x.no is null then 'New' else public.register_ref(x.kind,x.no) end,'name',x.name,'state',x.state,'unit_id',x.bu,'unit',u.name,'owner_id',x.owner,'owner',public.person_label(x.owner),
      'owner_left',x.state='active' and not exists (select 1 from public.user_roles o where o.user_id=x.owner and o.is_active and o.business_unit_id=x.bu),'d',x.d,
      'request',case when r.id is not null then jsonb_build_object('id',r.id,'action',r.action,'status',r.status,'note',r.note,'comment',r.comment,'data',r.data,'by',public.person_label(r.submitted_by),'at',r.submitted_at,
         'file',(select jsonb_build_object('file_name',f.file_name,'storage_path',f.storage_path,'size_bytes',f.size_bytes,'uploaded_by',public.person_label(f.uploaded_by),'uploaded_at',f.created_at) from public.workflow_files f where f.id=r.file_id)) end,
      'actions',to_jsonb(array_remove(array[
         case when z.send and x.state='active' and r.id is null then 'change' end, case when z.send and x.state='active' and r.id is null then 'retire' end, case when z.send and r.status='returned' then 'resend' end,
         case when r.status in ('hod','check','returned') and (r.submitted_by=v_me or (r.status='returned' and z.send)) then 'withdraw' end,
         case when r.status='hod' and public.is_free_hod(x.bu,array[r.submitted_by]) then 'hod' end, case when r.status='check' and public.can_check_register(x.kind) and v_me not in (r.submitted_by,r.hod_by) then 'check' end,
         case when x.kind='contract' and x.state='active' and x.d->>'replaced_by' is null and (v_scoped or public.current_app_role()='procurement') then 'plan' end],null)),
      'trail',(select coalesce(jsonb_agg(jsonb_build_object('step',w.step,'decision',w.decision,'comment',w.comment,'by',public.person_label(w.actor_user_id),'role',w.actor_role,'at',w.decided_at) order by w.decided_at),'[]') from public.workflow_decisions w where w.entity_type='register_'||x.kind and w.entity_id=x.id))
      order by x.kind, x.state='retired', x.no desc nulls first, x.name),'[]') into v_items
    from rec x join public.business_units u on u.id=x.bu left join req r on r.id=x.rid cross join lateral (select public.can_send_register(x.kind) and (not v_scoped or x.bu=v_bu) send) z where not v_scoped or x.bu=v_bu;
  return jsonb_build_object('me',v_me,'unit_id',case when v_scoped then v_bu end,'today',v_today,'records',v_items,'has_procurement',public.has_procurement(),
    'can_add',(select coalesce(jsonb_agg(k),'[]') from unnest(array['system','vendor','contract']) k where public.can_send_register(k)),
    'units',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name),'[]') from public.business_units where is_active and (not v_scoped or id=v_bu)),
    'people',(select coalesce(jsonb_agg(jsonb_build_object('id',r.user_id,'name',public.person_label(r.user_id),'unit_id',r.business_unit_id) order by public.person_label(r.user_id)),'[]') from public.user_roles r where r.is_active and r.role in ('bu_maker','bu_head') and (not v_scoped or r.business_unit_id=v_bu)),
    'vendor_names',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'active',status='active') order by name),'[]') from public.register_vendors));
end $$;

-- 6. Reminders: contracts that end and vendors to review, in the same daily run ------------------------------------------
insert into public.automation_setting_catalog(setting_key,title,description,module_key,value_schema,default_value) values
 ('reminders.registers','Contract and vendor reminders','When a contract alert starts, how long the unit has to decide, how often vendors are reviewed, and the reminders and escalation for both.','registers',
  '{"contract_alert_days_material":{"type":"int","min":90,"max":730},"contract_alert_days_other":{"type":"int","min":60,"max":730},"contract_decide_within_days":{"type":"int","min":7,"max":60},"vendor_review_months_material":{"type":"int","min":3,"max":12},"vendor_review_months_other":{"type":"int","min":6,"max":36},"owner_reminder_days_before_due":{"type":"int_list","min":0,"max":60},"hod_escalation_days_overdue":{"type":"int","min":1,"max":30},"head_compliance_escalation_days_after_hod":{"type":"int","min":1,"max":60},"owner_repeat_every_days":{"type":"int","min":1,"max":30},"owner_repeat_max":{"type":"int","min":0,"max":20}}',
  '{"contract_alert_days_material":270,"contract_alert_days_other":180,"contract_decide_within_days":30,"vendor_review_months_material":12,"vendor_review_months_other":24,"owner_reminder_days_before_due":[30,14,7,0],"hod_escalation_days_overdue":1,"head_compliance_escalation_days_after_hod":14,"owner_repeat_every_days":7,"owner_repeat_max":4}')
on conflict (setting_key) do update set title=excluded.title, description=excluded.description, module_key=excluded.module_key, value_schema=excluded.value_schema, default_value=excluded.default_value;
insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at)
select c.setting_key,1,c.default_value,'active','Initial default',now() from public.automation_setting_catalog c where c.setting_key='reminders.registers' and not exists (select 1 from public.automation_settings s where s.setting_key=c.setting_key);
select pg_temp.patch('public.get_automation_settings_v1()','page:registers','from public.automation_setting_catalog c)','from public.automation_setting_catalog c where c.module_key<>''registers'' or public.permission_enabled(''page:registers''))');
do $$ declare d text := pg_get_viewdef('public.reminder_subjects'::regclass); begin
  if position('register_contract' in d)=0 then execute 'create or replace view public.reminder_subjects as '||rtrim(d,E'; \n')||$v$
union all
select 'register_contract', c.id, case when c.plan is null then 'Decide what happens after contract ' else 'New contract not recorded for ' end||public.register_ref('contract',c.no)||': '||c.title||', which ends on '||to_char(c.ends_on,'FMDD Mon YYYY'),
    case when v.material then 'high' else 'medium' end, c.owner_user_id, c.business_unit_id, case when c.plan is null then public.contract_decide_by(c.ends_on,v.material,c.approved_at::date) else c.ends_on end, 0
  from public.register_contracts c join public.register_vendors v on v.id=c.vendor_id
 where c.status='active' and c.plan is distinct from 'end' and public.permission_enabled('page:registers') and not exists (select 1 from public.register_contracts x where x.replaces_id=c.id and x.status='active')
   and not exists (select 1 from public.register_requests q where q.kind='contract' and q.action='new' and q.status in ('hod','check') and q.data->>'replaces'=c.id::text)
union all
select 'register_vendor', v.id, 'Review of vendor '||public.register_ref('vendor',v.no)||': '||v.name, case when v.material then 'high' else 'medium' end, v.owner_user_id, v.business_unit_id, v.next_review_on, 0
  from public.register_vendors v where v.status='active' and public.permission_enabled('page:registers') and not exists (select 1 from public.register_requests q where q.record_id=v.id and q.status in ('hod','check'))$v$; end if; end $$;
select pg_temp.patch('public.sync_reminder_rules(text)','register_contract','case when p_key=''issue_action'' then ''reminders.control_issue'' else p_key end','case when p_key=''issue_action'' then ''reminders.control_issue'' when p_key=''register_vendor'' then ''reminders.registers'' else p_key end',
  '(''issue_action'',''issue_action'',''Action plan'')','(''issue_action'',''issue_action'',''Action plan''),(''reminders.registers'',''register_contract'',''Contract''),(''register_vendor'',''register_vendor'',''Vendor review'')',
  '   -- action plans follow the same days','   -- action plans follow the same days
  if p_key=''reminders.registers'' then perform public.sync_reminder_rules(''register_vendor''); end if;');
select pg_temp.patch('public.review_automation_setting_v1(uuid,text,text)','reminders.registers','in (''reminders.cet'',''reminders.control_issue'')','in (''reminders.cet'',''reminders.control_issue'',''reminders.registers'')');
select pg_temp.patch(f::regprocedure,'register_contract','''control_issue'',''issue_action''','''control_issue'',''issue_action'',''register_contract'',''register_vendor''')
  from unnest(array['public.run_reminder_cycle_v1(date,boolean)','public.dispatch_due_reminders_v1(timestamptz,integer)','public.get_phase3_7_workspace_v1()']) f;
select pg_temp.patch('public.finished_items(jsonb)','register_contract','when ''control_issue'' then','when ''register_contract'' then (select c.status<>''active'' or coalesce(c.plan=''end'',false) or exists (select 1 from public.register_contracts n where n.replaces_id=c.id and n.status=''active'') or (c.plan is not null and c.ends_on::text is distinct from x->>''effective_due_date'') from public.register_contracts c where c.id=(x->>''entity_id'')::uuid)
    when ''register_vendor'' then (select v.status<>''active'' or v.next_review_on::text is distinct from x->>''effective_due_date'' from public.register_vendors v where v.id=(x->>''entity_id'')::uuid)
    when ''control_issue'' then');
do $$ declare d text := pg_get_viewdef('public.reminder_engine_dashboard_v1'::regclass); begin
  if position('register_contract' in d)=0 then
    if position('''issue_action''::text]' in d)=0 then raise exception 'reminder_engine_dashboard_v1 is not the version this migration expects'; end if;
    execute 'create or replace view public.reminder_engine_dashboard_v1 as '||replace(d,'''issue_action''::text]','''issue_action''::text, ''register_contract''::text, ''register_vendor''::text]'); end if;
  perform public.sync_reminder_rules('reminders.registers'); end $$;

-- 7. Links between BNM paragraphs and controls ---------------------------------------------------------------------------
/* Paragraphs that need a control: confirmed by Compliance and not marked as "does not apply". */
create or replace function public.link_clauses(p_document uuid) returns setof public.regulatory_clauses language sql stable security definer set search_path to '' as $$
  select c.* from public.regulatory_clauses c join public.regulatory_documents d on d.id=c.document_id where c.document_id=p_document and c.review_status='confirmed' and c.applicability_status<>'not_applicable' and not public.is_test_document(d.document_code,d.title) $$;
create or replace function public.link_state(p_clause uuid) returns text language sql stable security definer set search_path to '' as $$
  select case when bool_or(m.mapping_status='confirmed' and m.coverage_type='primary') then 'linked' when bool_or(m.mapping_status='confirmed') then 'partly' when bool_or(m.mapping_status='proposed') then 'suggested' else 'none' end
    from public.regulatory_control_mappings m join public.compliance_controls k on k.id=m.control_id and k.status='active' where m.regulatory_clause_id=p_clause $$;
create or replace function public.get_control_links_v1(p_document_id uuid default null) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_doc uuid := p_document_id; v_docs jsonb;
begin
  perform public.require_app_permission('page:links');
  select coalesce(jsonb_agg(to_jsonb(q) order by q.title),'[]') into v_docs from (select d.id, d.title, d.document_code code, (select count(*) from public.regulatory_clauses c where c.document_id=d.id and c.review_status in ('ai_extracted','review_required')) waiting, s.* from public.regulatory_documents d
     cross join lateral (select count(*) total, count(*) filter (where x='linked') linked, count(*) filter (where x='partly') partly, count(*) filter (where x='suggested') suggested, count(*) filter (where x='none') none from (select public.link_state(c.id) x from public.link_clauses(d.id) c) y) s
     where not public.is_test_document(d.document_code,d.title)) q where q.total+q.waiting>0;
  if v_doc is null then select (x->>'id')::uuid into v_doc from jsonb_array_elements(v_docs) x order by (x->>'suggested')::int desc, (x->>'total')::int desc limit 1; end if;
  return jsonb_build_object('documents',v_docs,'selected',v_doc,'ai',public.permission_enabled('page:ai') and coalesce((public.ai_setting()->>'ai_enabled')::boolean,false),
    'units',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name),'[]') from public.business_units where is_active),
    'controls',(select coalesce(jsonb_agg(jsonb_build_object('id',k.id,'code',k.control_code,'title',k.control_title,'text',k.control_description,'type',k.control_type,'frequency',k.control_frequency,'unit_id',k.owner_business_unit_id,'unit',k.owner_business_unit,'status',k.status,
        'links',(select count(*) from public.regulatory_control_mappings m where m.control_id=k.id and m.mapping_status='confirmed')) order by k.status='active' desc, k.control_code),'[]') from public.compliance_controls k where k.status in ('active','retired')),
    'clauses',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'number',c.clause_number,'section',c.section_title,'text',c.requirement_text,'page',c.page_start,'class',c.classification,'state',public.link_state(c.id),
        'note',(select jsonb_build_object('note',n.note,'suggested_control',n.suggested_control) from public.control_link_notes n where n.clause_id=c.id),
        'links',(select coalesce(jsonb_agg(jsonb_build_object('control_id',k.id,'code',k.control_code,'title',k.control_title,'unit',k.owner_business_unit,'status',m.mapping_status,'coverage',m.coverage_type,'why',m.mapping_rationale,'source',coalesce(m.metadata->>'source','person'),'score',m.metadata->'score','by',public.person_label(m.reviewed_by),'at',m.reviewed_at)
              order by m.mapping_status, (m.metadata->>'score')::numeric desc nulls last, k.control_code),'[]') from public.regulatory_control_mappings m join public.compliance_controls k on k.id=m.control_id and k.status='active' where m.regulatory_clause_id=c.id and m.mapping_status<>'rejected'))
        order by c.page_start nulls last, c.created_at, c.clause_number),'[]') from public.link_clauses(v_doc) c));
end $$;

create or replace function public.save_control_v1(p_id uuid, p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare k public.compliance_controls%rowtype; v_unit uuid; v_title text := public.clean_text(p->>'title'); v_text text := public.clean_text(p->>'text');
begin
  perform public.require_app_permission('page:links');
  begin v_unit := nullif(p->>'unit','')::uuid; exception when others then v_unit := null; end;
  if v_title is null or length(v_title)>160 then raise exception 'Enter a control name of up to 160 characters'; end if;
  if v_text is null then raise exception 'Describe what the control does'; end if;
  if not exists (select 1 from public.business_units where id=v_unit and is_active) then raise exception 'Choose the Business Unit that runs the control'; end if;
  if coalesce(p->>'type','') not in ('preventive','detective','corrective','directive') then raise exception 'Choose the kind of control'; end if;
  if coalesce(p->>'frequency','') not in ('continuous','daily','weekly','monthly','quarterly','semi_annual','annual','event_driven') then raise exception 'Choose how often it runs'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('noventra_controls'));
  if exists (select 1 from public.compliance_controls where status='active' and lower(control_title)=lower(v_title) and id is distinct from p_id) then raise exception 'A control with this name already exists'; end if;
  if p_id is null then
    insert into public.compliance_controls(control_code,control_title,control_description,control_type,control_frequency,owner_business_unit_id,owner_business_unit,status,metadata)
    select 'CTL-'||lpad(nextval('public.compliance_control_no')::text,4,'0'),v_title,v_text,p->>'type',p->>'frequency',b.id,b.name,'active','{"source":"control_library"}' from public.business_units b where b.id=v_unit returning * into k;
  else
    update public.compliance_controls c set control_title=v_title,control_description=v_text,control_type=p->>'type',control_frequency=p->>'frequency',owner_business_unit_id=b.id,owner_business_unit=b.name,updated_at=now() from public.business_units b where b.id=v_unit and c.id=p_id and c.status='active' returning c.* into k;
    if k.id is null then raise exception 'This control was not found'; end if;
  end if;
  delete from public.control_link_notes where at is not null;   -- "no control found" may no longer be true
  perform public.workflow_log('compliance_control',k.id,'compliance',case when p_id is null then 'created' else 'changed' end,null,jsonb_build_object('title',v_title,'text',v_text,'type',p->>'type','frequency',p->>'frequency','unit',k.owner_business_unit));
  return jsonb_build_object('ok',true,'id',k.id,'code',k.control_code);
end $$;
create or replace function public.retire_control_v1(p_id uuid, p_reason text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare n int; begin
  perform public.require_app_permission('page:links');
  if public.clean_text(p_reason) is null then raise exception 'Give a reason'; end if;
  update public.compliance_controls set status='retired', updated_at=now() where id=p_id and status='active'; if not found then raise exception 'This control was not found'; end if;
  select count(distinct regulatory_clause_id) into n from public.regulatory_control_mappings where control_id=p_id and mapping_status='confirmed';
  delete from public.regulatory_control_mappings where control_id=p_id and mapping_status='proposed';
  perform public.workflow_log('compliance_control',p_id,'compliance','retired',p_reason,jsonb_build_object('paragraphs',n));
  return jsonb_build_object('ok',true,'note',case when n>0 then n||case when n=1 then ' paragraph' else ' paragraphs' end||' may need another control' end); end $$;

/* A person confirms, refuses, adds or removes a link. This is the only way a link counts. */
create or replace function public.decide_control_link_v1(p_clause_id uuid, p_control_id uuid, p_decision text, p_coverage text default null, p_comment text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare m public.regulatory_control_mappings%rowtype; v_why text := public.clean_text(p_comment); v_old text;
begin
  perform public.require_app_permission('page:links');
  if p_decision is null or p_decision not in ('confirmed','rejected') then raise exception 'Decision must be confirm or refuse'; end if;
  if not exists (select 1 from public.regulatory_clauses r cross join lateral public.link_clauses(r.document_id) c where r.id=p_clause_id and c.id=p_clause_id) then raise exception 'Confirm this paragraph in the Library first'; end if;
  if not exists (select 1 from public.compliance_controls where id=p_control_id and status='active') then raise exception 'This control was not found'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('link'||p_clause_id::text));
  select * into m from public.regulatory_control_mappings where regulatory_clause_id=p_clause_id and control_id=p_control_id for update; v_old := m.mapping_status;
  if p_decision='confirmed' then
    if p_coverage is null or p_coverage not in ('primary','supporting') then raise exception 'Say whether the control covers all of it or a part of it'; end if;
    if v_why is null and m.mapping_rationale is null then raise exception 'Say how the control covers this paragraph'; end if;
    insert into public.regulatory_control_mappings(regulatory_clause_id,control_id,coverage_type,mapping_rationale,mapping_status,mapped_by,reviewed_by,reviewed_at,metadata)
    values (p_clause_id,p_control_id,p_coverage,v_why,'confirmed',auth.uid(),auth.uid(),now(),'{"source":"person"}')
    on conflict (regulatory_clause_id,control_id) do update set coverage_type=excluded.coverage_type,mapping_rationale=coalesce(excluded.mapping_rationale,regulatory_control_mappings.mapping_rationale),mapping_status='confirmed',reviewed_by=auth.uid(),reviewed_at=now() returning * into m;
    delete from public.control_link_notes where clause_id=p_clause_id;
  else
    if m.id is null or m.mapping_status='rejected' then raise exception 'This link was not found'; end if;
    if v_old='confirmed' and v_why is null then raise exception 'Say why the link is removed'; end if;
    update public.regulatory_control_mappings set mapping_status='rejected',reviewed_by=auth.uid(),reviewed_at=now() where id=m.id returning * into m;
  end if;
  perform public.workflow_log('control_link',m.id,'compliance',case when p_decision='confirmed' then 'linked' when v_old='confirmed' then 'link_removed' else 'suggestion_refused' end,v_why,
    jsonb_build_object('clause_id',p_clause_id,'control_id',p_control_id,'coverage',m.coverage_type,'source',m.metadata->>'source','before',v_old));
  return jsonb_build_object('ok',true,'state',public.link_state(p_clause_id));
end $$;

/* Suggestions from matching words. Free, and the same answer every time. A refused pair is not suggested again. */
create or replace function public.suggest_control_links_v1(p_document_id uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare n int; v_controls int;
begin
  perform public.require_app_permission('page:links');
  perform pg_catalog.pg_advisory_xact_lock(hashtext('links'||coalesce(p_document_id::text,'')));
  select count(*) into v_controls from public.compliance_controls where status='active'; if v_controls=0 then raise exception 'Add a control first'; end if;
  delete from public.regulatory_control_mappings m using public.regulatory_clauses c where c.id=m.regulatory_clause_id and c.document_id=p_document_id and m.mapping_status='proposed' and m.metadata->>'source'='words';
  with docs as materialized (select true is_clause, c.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',c.section_title,c.requirement_text),100000)) v from public.link_clauses(p_document_id) c where public.link_state(c.id)='none'
      union all select false, k.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',k.control_title,k.control_title,k.control_description),100000)) from public.compliance_controls k where k.status='active'),
  w as materialized (select d.is_clause, d.id, coalesce(g.grp,u.lexeme) w, 1+ln(sum(greatest(1,coalesce(cardinality(u.positions),1)))::float8) tf from docs d cross join unnest(d.v) u left join public.word_groups g on g.word=u.lexeme where u.lexeme ~ '^[a-z]{3,}$' group by 1,2,3),
  k as materialized (select w.w, ln(((select count(*) from docs)+1.0)/count(*))::float8 k from w group by 1),
  x as materialized (select w.is_clause, w.id, w.w, w.tf*k.k x from w join k using (w)), len as (select id, sqrt(sum(x*x)) l from x group by 1),
  hit as (select a.id cid, b.id kid, sum(a.x*b.x)/nullif(la.l*lb.l,0) score, count(*) shared, (array_agg(a.w order by a.x*b.x desc))[1:4] words from x a join x b on b.w=a.w and not b.is_clause join len la on la.id=a.id join len lb on lb.id=b.id where a.is_clause group by a.id,b.id,la.l,lb.l),
  top as (select *, row_number() over (partition by cid order by score desc, kid) r from hit where shared>=2 and score>=0.15)
  insert into public.regulatory_control_mappings(regulatory_clause_id,control_id,coverage_type,mapping_rationale,mapping_status,mapped_by,metadata)
  select cid,kid,'supporting',null,'proposed',null,jsonb_build_object('source','words','score',round(score::numeric,3),'words',to_jsonb(words)) from top where r<=3 on conflict (regulatory_clause_id,control_id) do nothing;
  select count(distinct m.regulatory_clause_id) into n from public.regulatory_control_mappings m join public.regulatory_clauses c on c.id=m.regulatory_clause_id where c.document_id=p_document_id and m.mapping_status='proposed' and m.metadata->>'source'='words';
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state) values (auth.uid(),'user','control_links_suggested','regulatory_document',p_document_id::text,'compliance',jsonb_build_object('paragraphs',n,'source','words'));
  return jsonb_build_object('ok',true,'paragraphs',n);
end $$;

-- 8. The AI reads up to 10 paragraphs that have no link yet, with the control list, and only suggests -------------------------------
create or replace function public.ai_sources_links(p_document uuid) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v jsonb; k jsonb; begin
  select jsonb_agg(jsonb_build_object('kind','clause','id',id,'title','Paragraph '||clause_number,'page',page_start,'text',left(requirement_text,3000)) order by o) into v from (
    select c.*, row_number() over (order by (c.classification='S') desc, c.page_start nulls last, c.created_at, c.clause_number) o from public.link_clauses(p_document) c
     where public.link_state(c.id) in ('none','suggested') and not exists (select 1 from public.control_link_notes n where n.clause_id=c.id)
       and not exists (select 1 from public.regulatory_control_mappings m where m.regulatory_clause_id=c.id and m.mapping_status='proposed' and m.metadata->>'source'='ai') order by o limit 10) q;
  if v is null then raise exception 'The AI has already read every paragraph without a link'; end if;
  select jsonb_agg(jsonb_build_object('kind','control','id',id,'title',control_code||' '||control_title,'text',left(concat_ws('. ',control_description,'Runs: '||replace(control_frequency,'_',' '),'Unit: '||owner_business_unit),600)) order by control_code) into k from (select * from public.compliance_controls where status='active' order by control_code limit 300) q;
  if k is null then raise exception 'Add a control first'; end if;
  return public.ai_number(v||k); end $$;
do $$ declare f regprocedure; begin select oid::regprocedure into f from pg_proc where proname='ai_begin_v1' and pronamespace='public'::regnamespace;
  perform pg_temp.patch(f,'link_suggest','when ''document_summary'' then ''page:regulatory''','when ''document_summary'' then ''page:regulatory'' when ''link_suggest'' then ''page:links''',
    'elsif p_task=''action_draft'' then','elsif p_task=''link_suggest'' then v_src := public.ai_sources_links(v_id); v_kind := ''regulatory_document'';
  elsif p_task=''action_draft'' then'); end $$;
/* Takes the answer from the saved AI request, never from the browser. */
create or replace function public.save_ai_links_v1(p_request_id uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare r public.ai_requests%rowtype; i jsonb; v_clause uuid; n int := 0; none int := 0; g int;
begin
  perform public.require_app_permission('page:links');
  select * into r from public.ai_requests where id=p_request_id and user_id=auth.uid() and task='link_suggest' and status='done' for update;
  if r.id is null then raise exception 'This AI answer was not found'; end if;
  for i in select x from jsonb_array_elements(coalesce(r.output->'items','[]')) x loop
    select (s->>'id')::uuid into v_clause from jsonb_array_elements(r.sources) s where s->>'kind'='clause' and i->'refs' ? (s->>'ref') limit 1;
    if v_clause is null or public.link_state(v_clause) in ('linked','partly') then continue; end if;
    insert into public.regulatory_control_mappings(regulatory_clause_id,control_id,coverage_type,mapping_rationale,mapping_status,mapped_by,metadata)
    select v_clause,k.id,case when i->>'fit'='all' then 'primary' else 'supporting' end,left(public.clean_text(i->>'why'),1000),'proposed',null,jsonb_build_object('source','ai','request_id',r.id,'model',r.model)
      from jsonb_array_elements(r.sources) s join public.compliance_controls k on k.id::text=s->>'id' and k.status='active' where s->>'kind'='control' and i->'refs' ? (s->>'ref') and i->>'fit' in ('all','part')
    on conflict (regulatory_clause_id,control_id) do update set coverage_type=excluded.coverage_type,mapping_rationale=excluded.mapping_rationale,metadata=excluded.metadata where regulatory_control_mappings.mapping_status='proposed';
    get diagnostics g = row_count;
    if g>0 then n := n+1; delete from public.regulatory_control_mappings where regulatory_clause_id=v_clause and mapping_status='proposed' and metadata->>'source'='words';
    else none := none+1; insert into public.control_link_notes(clause_id,note,suggested_control,request_id) values (v_clause,left(public.clean_text(i->>'why'),1000),left(public.clean_text(i->>'missing_control'),300),r.id)
      on conflict (clause_id) do update set note=excluded.note,suggested_control=excluded.suggested_control,request_id=excluded.request_id,at=now(); end if;
  end loop;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state) values (auth.uid(),'user','control_links_suggested','regulatory_document',r.entity_id::text,'compliance',jsonb_build_object('paragraphs',n,'no_control',none,'source','ai','request_id',r.id));
  return jsonb_build_object('ok',true,'paragraphs',n,'no_control',none);
end $$;

-- 9. Files, audit log, units, set-up list -----------------------------------------------------------------------------
select pg_temp.patch('public.can_read_evidence_file(text)','register_contract','    or (exists (select 1 from public.regulatory_documents d','    or exists (select 1 from public.user_roles r join public.workflow_files f on f.storage_path=p_path and f.entity_type=''register_contract'' where r.user_id=auth.uid() and r.is_active and r.role in (''procurement'',''risk_officer'',''tech_risk'') and public.permission_enabled(''page:registers''))
    or (exists (select 1 from public.regulatory_documents d');
select pg_temp.patch('public.audit_item_name(text,text)','register_system','when ''orm_event'' then','when ''register_system'' then coalesce((select public.register_ref(''system'',no)||'' ''||name from public.register_systems where id=v),(select data->>''name'' from public.register_requests where record_id=v order by created_at desc limit 1))
    when ''register_vendor'' then coalesce((select public.register_ref(''vendor'',no)||'' ''||name from public.register_vendors where id=v),(select data->>''name'' from public.register_requests where record_id=v order by created_at desc limit 1))
    when ''register_contract'' then coalesce((select public.register_ref(''contract'',no)||'' ''||title from public.register_contracts where id=v),(select data->>''title'' from public.register_requests where record_id=v order by created_at desc limit 1))
    when ''compliance_control'' then (select control_code||'' ''||control_title from public.compliance_controls where id=v)
    when ''control_link'' then (select k.control_code||'' to ''||d.title||'', paragraph ''||c.clause_number from public.regulatory_control_mappings m join public.compliance_controls k on k.id=m.control_id join public.regulatory_clauses c on c.id=m.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where m.id=v)
    when ''orm_event'' then');
select pg_temp.patch('public.save_business_unit_v1(uuid,text,text,text,boolean)','register_systems','then raise exception ''This unit still has open work''','or exists (select 1 from public.register_requests where business_unit_id=b.id and status in (''hod'',''check'',''returned'')) or exists (select 1 from public.register_systems where business_unit_id=b.id and status=''active'') or exists (select 1 from public.register_vendors where business_unit_id=b.id and status=''active'')
       or exists (select 1 from public.register_contracts where business_unit_id=b.id and status=''active'' and ends_on>=public.malaysia_today()) then raise exception ''This unit still has open work, or records in the registers''');
select pg_temp.patch('public.get_client_setup_v1()','page:registers','''orr_approver'',''orr_submitter'']) r','''orr_approver'',''orr_submitter'',''procurement'',''tech_risk'']) r','''Four people, because nobody can approve their own work'')) else ''[]''::jsonb end',
  '''Four people, because nobody can approve their own work'')) else ''[]''::jsonb end || case when public.permission_enabled(''page:registers'') then jsonb_build_array(jsonb_build_object(''key'',''registers'',''label'',''The registers have a Risk Officer and a Procurement person'',
        ''ok'',(v_roles->>''risk_officer'')::int>0 and (v_roles->>''procurement'')::int>0,''detail'',''Risk decides which vendors are material. Without Procurement, each unit records its own contracts. Without a Technology Risk Officer, Risk checks the systems too'')) else ''[]''::jsonb end');

-- 10. Rights ----------------------------------------------------------------------------------------------------------
do $$ declare f regprocedure; n text; begin
  for f, n in select p.oid::regprocedure, p.proname from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('set_client_registers_v1','register_ref','has_procurement','can_send_register','can_check_register','contract_alert_from','contract_decide_by','register_date','register_int','register_clean','register_can_retire','register_unit',
      'submit_register_v1','withdraw_register_v1','apply_register_request','decide_register_v1','plan_contract_v1','get_registers_v1','link_clauses','link_state','get_control_links_v1','save_control_v1','retire_control_v1','decide_control_link_v1','suggest_control_links_v1','ai_sources_links','save_ai_links_v1','sync_reminder_rules') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role',f);
    if n ~ '_v[0-9]+$' and n<>'set_client_registers_v1' then execute format('grant execute on function %s to authenticated',f); end if;
  end loop; end $$;
revoke all on public.reminder_subjects, public.reminder_engine_dashboard_v1 from public, anon, authenticated;
commit;
