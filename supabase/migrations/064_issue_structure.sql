-- 064 — Control Issues: one issue owner, several locked action plans, self-identified issues, more time through Risk (DEC-066, DEC-067).
--   * Anyone with the Issues page can open an issue. A self-identified one waits for the HOD; Risk is told after that and may challenge it.
--   * Other sources (loss event, incident, crisis, Compliance finding, audit finding) go straight to the unit. Gap assessment stays in Remediation.
--   * The unit opens the issue (owner, what happened, due date), adds action plans, and registers them. Registered plans cannot change.
--   * Every action plan ends before the issue does. A new date needs the HOD and then Risk. The first date is kept.
-- Safe to run again.
begin;

create or replace function pg_temp.patch(p_fn regprocedure, p_mark text, variadic p_pairs text[]) returns void language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn); i int; begin
  if position(p_mark in d)>0 then return; end if;
  for i in 1..array_length(p_pairs,1)/2 loop
    if position(p_pairs[i*2-1] in d)=0 then raise exception '% is not the version this migration expects (part %)', p_fn, i; end if;
    d := replace(d,p_pairs[i*2-1],p_pairs[i*2]);
  end loop; execute d; end $f$;

-- 1. Records -----------------------------------------------------------------------------------------------
alter table public.control_issues
  add column if not exists source text, add column if not exists owner_user_id uuid references auth.users(id), add column if not exists what_happened text,
  add column if not exists accepted_by uuid, add column if not exists accepted_at timestamptz, add column if not exists clock_from timestamptz,
  add column if not exists registered_by uuid, add column if not exists registered_at timestamptz, add column if not exists first_due_date date,
  add column if not exists submission_no int not null default 0, add column if not exists outcome text,
  add column if not exists challenge text, add column if not exists challenged_by uuid, add column if not exists challenged_at timestamptz, add column if not exists resume_status text,
  add column if not exists risk_notified_at timestamptz, add column if not exists risk_seen_at timestamptz, add column if not exists risk_seen_by uuid;
alter table public.control_issues drop constraint if exists control_issues_status_check;
alter table public.control_issues add constraint control_issues_status_check check (status in ('hod_accept','awaiting_bu','open','hod_review','compliance_review','closed'));
alter table public.control_issues drop constraint if exists control_issues_tags_check;
alter table public.control_issues add constraint control_issues_tags_check check (cardinality(tags) > 0 and tags <@ array['Regulatory','Shariah non-compliance','Loss event','KRI breach','CET fail','Audit finding',
  'Self-identified','Incident','Outsourcing','Customer complaint','Customer information breach','Compliance finding','Crisis']);
alter table public.control_issues drop constraint if exists control_issues_source_check;
alter table public.control_issues add constraint control_issues_source_check check (source in ('self_identified','loss_event','kri_breach','cet_fail','incident','crisis','compliance_finding','audit_finding'));
alter table public.control_issues drop constraint if exists control_issues_outcome_check;
alter table public.control_issues add constraint control_issues_outcome_check check (outcome in ('fixed','not_accepted'));

-- Where an issue came from is worked out from its link when the caller does not say it.
create or replace function public.issue_source_default() returns trigger language plpgsql set search_path to '' as $$
begin
  new.source := coalesce(new.source, case when new.source_type='orm_event' then 'loss_event' when new.source_type='orm_kri' then 'kri_breach' when new.schedule_id is not null or 'CET fail'=any(new.tags) then 'cet_fail'
    when 'Audit finding'=any(new.tags) then 'audit_finding' when 'Compliance finding'=any(new.tags) then 'compliance_finding' when 'Incident'=any(new.tags) then 'incident' else 'self_identified' end);
  return new;
end $$;
drop trigger if exists issue_source_default on public.control_issues;
create trigger issue_source_default before insert on public.control_issues for each row execute function public.issue_source_default();
update public.control_issues set source = case when source_type='orm_event' then 'loss_event' when source_type='orm_kri' then 'kri_breach' when schedule_id is not null or 'CET fail'=any(tags) then 'cet_fail' when 'Audit finding'=any(tags) then 'audit_finding' else 'self_identified' end where source is null;
alter table public.control_issues alter column source set not null;

create table if not exists public.issue_actions (
  id uuid primary key default gen_random_uuid(),
  issue_id uuid not null references public.control_issues(id),
  action_no int not null,
  text text not null,
  owner_user_id uuid not null references auth.users(id),
  business_unit_id uuid not null references public.business_units(id),
  due_date date not null,
  first_due_date date not null,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  registered_at timestamptz,
  done_by uuid, done_at timestamptz, note text,
  file_id uuid references public.workflow_files(id),
  unique (issue_id, action_no),
  check ((done_at is null) = (done_by is null)),
  check (done_at is null or registered_at is not null)
);
create index if not exists issue_actions_unit_idx on public.issue_actions(business_unit_id) where done_at is null;
create table if not exists public.issue_extensions (
  id uuid primary key default gen_random_uuid(),
  issue_id uuid not null references public.control_issues(id),
  action_id uuid references public.issue_actions(id),
  old_date date not null, new_date date not null check (new_date > old_date),
  reason text not null,
  status text not null default 'hod' check (status in ('hod','risk','approved','refused','withdrawn')),
  requested_by uuid not null, requested_at timestamptz not null default now(),
  hod_by uuid, hod_at timestamptz, hod_comment text,
  risk_by uuid, risk_at timestamptz, risk_comment text,
  check (hod_by is distinct from requested_by and (risk_by is null or (risk_by <> requested_by and risk_by is distinct from hod_by)))
);
create unique index if not exists issue_extensions_one_waiting on public.issue_extensions(issue_id, coalesce(action_id,'00000000-0000-0000-0000-000000000000')) where status in ('hod','risk');
alter table public.issue_actions enable row level security; alter table public.issue_extensions enable row level security;
revoke all on table public.issue_actions, public.issue_extensions from public, anon, authenticated, service_role;
drop trigger if exists limit_text_length on public.issue_actions; create trigger limit_text_length before insert or update on public.issue_actions for each row execute function public.limit_text_length();
drop trigger if exists limit_text_length on public.issue_extensions; create trigger limit_text_length before insert or update on public.issue_extensions for each row execute function public.limit_text_length();

-- The lock. It holds whichever function or script touches the record.
create or replace function public.issue_action_guard() returns trigger language plpgsql security definer set search_path to '' as $$
declare v_due date;
begin
  if tg_op='DELETE' then if old.registered_at is not null then raise exception 'A registered action plan cannot be removed' using errcode='check_violation'; end if; return old; end if;
  if tg_op='UPDATE' and old.registered_at is not null then
    if (new.issue_id,new.action_no,new.text,new.owner_user_id,new.business_unit_id,new.first_due_date,new.created_by,new.registered_at) is distinct from (old.issue_id,old.action_no,old.text,old.owner_user_id,old.business_unit_id,old.first_due_date,old.created_by,old.registered_at)
      then raise exception 'A registered action plan cannot be changed' using errcode='check_violation'; end if;
    if new.due_date<>old.due_date and not exists (select 1 from public.issue_extensions e where e.action_id=old.id and e.status='approved' and e.old_date=old.due_date and e.new_date=new.due_date)
      then raise exception 'A new date needs the approval of Risk' using errcode='check_violation'; end if;
  end if;
  if tg_op='INSERT' or new.due_date is distinct from old.due_date then
    select due_date into v_due from public.control_issues where id=new.issue_id;
    if v_due is null or new.due_date >= v_due then raise exception 'The action plan date must be before the issue due date%', coalesce(', '||to_char(v_due,'FMDD Mon YYYY'),'') using errcode='check_violation'; end if;
  end if;
  return new;
end $$;
drop trigger if exists issue_action_guard on public.issue_actions;
create trigger issue_action_guard before insert or update or delete on public.issue_actions for each row execute function public.issue_action_guard();
create or replace function public.issue_due_guard() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.due_date is distinct from old.due_date and exists (select 1 from public.issue_actions a where a.issue_id=new.id and (new.due_date is null or a.due_date>=new.due_date)) then
    raise exception 'The issue due date must be after every action plan date' using errcode='check_violation'; end if;
  return new;
end $$;
drop trigger if exists issue_due_guard on public.control_issues;
create trigger issue_due_guard before update of due_date on public.control_issues for each row execute function public.issue_due_guard();

-- Older issues had one plan in the issue itself. It becomes action plan 1 and ends one day before the issue.
create or replace function public.issue_plans_from_old_fields() returns int language plpgsql security definer set search_path to '' as $$
declare i record; v_owner uuid; n int := 0; v_done boolean;
begin
  for i in select * from public.control_issues c where c.corrective_action is not null and c.due_date is not null and not exists (select 1 from public.issue_actions a where a.issue_id=c.id) for update loop
    select r.user_id into v_owner from public.user_roles r where r.business_unit_id=i.business_unit_id and r.role in ('bu_maker','bu_head') order by (r.user_id=i.opened_by) desc nulls last, r.is_active desc, (r.role='bu_maker') desc, r.assigned_at limit 1;
    v_owner := coalesce(v_owner,i.opened_by,i.created_by);
    v_done := i.file_id is not null and i.status in ('hod_review','compliance_review','closed') and i.submitted_by is not null;
    insert into public.issue_actions(issue_id,action_no,text,owner_user_id,business_unit_id,due_date,first_due_date,created_by,created_at,registered_at,done_by,done_at,note,file_id)
    values (i.id,1,i.corrective_action,v_owner,i.business_unit_id,i.due_date-1,i.due_date-1,coalesce(i.opened_by,v_owner),coalesce(i.opened_at,i.created_at),coalesce(i.opened_at,i.created_at),
      case when v_done then i.submitted_by end,case when v_done then coalesce((select f.created_at from public.workflow_files f where f.id=i.file_id),i.updated_at) end,case when v_done then i.fix_note end,case when v_done then i.file_id end);
    update public.control_issues set owner_user_id=coalesce(owner_user_id,v_owner), registered_by=coalesce(opened_by,v_owner), registered_at=coalesce(opened_at,created_at), first_due_date=due_date where id=i.id;
    n := n+1;
  end loop; return n;
end $$;
select public.issue_plans_from_old_fields();
update public.control_issues set outcome='fixed' where status='closed' and outcome is null;

-- 2. Who may do what -----------------------------------------------------------------------------------------
-- Risk decides. A client without Operational Risk has no Risk Officer, so Compliance takes that place.
create or replace function public.is_issue_risk() returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(case when public.permission_enabled('page:orm') then public.current_app_role()='risk_officer' else public.current_app_role() in ('compliance_manager','head_compliance') end,false) $$;
create or replace function public.is_issue_closer(p_verifier text) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(case when p_verifier='risk' and public.permission_enabled('page:orm') then public.current_app_role()='risk_officer' else public.current_app_role() in ('compliance_manager','head_compliance') end,false) $$;
-- Everybody who worked on the fix. None of them may check it.
create or replace function public.issue_workers(p_issue uuid) returns uuid[] language sql stable security definer set search_path to '' as $$
  select array(select distinct u from (select unnest(array[submitted_by,opened_by,registered_by]) u from public.control_issues where id=p_issue union all select unnest(array[done_by,created_by]) from public.issue_actions where issue_id=p_issue) q where u is not null) $$;
-- The HOD of the unit, or the Head of Compliance when no other HOD is free to check.
create or replace function public.is_free_hod(p_bu uuid, p_not uuid[]) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select r.user_id<>all(p_not) and case r.role when 'bu_head' then r.business_unit_id=p_bu
      when 'head_compliance' then not exists (select 1 from public.user_roles h where h.role='bu_head' and h.is_active and h.business_unit_id=p_bu and h.user_id<>all(p_not)) else false end
    from public.user_roles r where r.user_id=auth.uid() and r.is_active),false) $$;
create or replace function public.require_free_hod(p_bu uuid, p_not uuid[]) returns void language plpgsql stable security definer set search_path to '' as $$
begin
  if auth.uid()=any(p_not) then raise exception 'Segregation of duties: you cannot check your own work' using errcode='check_violation'; end if;
  if not public.is_free_hod(p_bu,p_not) then raise exception 'Access denied: this step belongs to the HOD of the Business Unit (or the Head of Compliance when there is no other active HOD)' using errcode='insufficient_privilege'; end if;
end $$;
create or replace function public.can_see_issue(p_issue uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce(not public.is_unit_user() or exists (select 1 from public.control_issues i where i.id=p_issue and (i.business_unit_id=public.current_app_bu() or i.created_by=auth.uid()))
    or exists (select 1 from public.issue_actions a where a.issue_id=p_issue and a.business_unit_id=public.current_app_bu()),false) $$;
-- An owner is a named, active person of a Business Unit.
create or replace function public.issue_owner_unit(p_user uuid) returns uuid language plpgsql stable security definer set search_path to '' as $$
declare v uuid; begin
  select r.business_unit_id into v from public.user_roles r where r.user_id=p_user and r.is_active and r.role in ('bu_maker','bu_head') and r.business_unit_id is not null;
  if v is null then raise exception 'Choose an owner who is an active user of a Business Unit'; end if; return v; end $$;
create or replace function public.lock_issue(p_issue uuid) returns public.control_issues language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; begin
  select * into i from public.control_issues where id=p_issue for update; if not found or not public.can_see_issue(p_issue) then raise exception 'Control issue not found'; end if; return i; end $$;

-- 3. Opening an issue by hand, the HOD's answer, and Risk's right to challenge -----------------------------------
create or replace function public.raise_control_issue_v1(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_src text := p->>'source'; v_bu uuid; v_sev text := lower(p->>'severity'); v_title text := public.clean_text(p->>'title'); v_what text := public.clean_text(p->>'what'); v_ref text := public.clean_text(p->>'ref'); v_reg boolean := coalesce((p->>'regulatory')::boolean,false);
  v_role text; v_tags text[]; v_verifier text; e public.orm_events%rowtype; i public.control_issues%rowtype;
begin
  perform public.require_app_permission('page:issues'); v_role := public.current_app_role();
  if v_src is null or v_src not in ('self_identified','loss_event','incident','crisis','compliance_finding','audit_finding') then raise exception 'Choose where the issue comes from'; end if;
  if v_src='compliance_finding' and v_role not in ('compliance_executive','compliance_manager','head_compliance') then raise exception 'Only Compliance can record a Compliance finding' using errcode='insufficient_privilege'; end if;
  if v_src='audit_finding' and v_role not in ('compliance_executive','compliance_manager','head_compliance','risk_officer') then raise exception 'Only Risk or Compliance can record an audit finding until Internal Audit has its own role' using errcode='insufficient_privilege'; end if;
  if v_title is null or length(v_title)>200 then raise exception 'Enter a title of up to 200 characters'; end if;
  if v_what is null then raise exception 'Describe what happened'; end if;
  if v_sev is null or v_sev not in ('low','medium','high','critical') then raise exception 'Choose the severity: low, medium, high or critical'; end if;
  select id into v_bu from public.business_units where id=nullif(p->>'unit','')::uuid and is_active; if v_bu is null then raise exception 'Choose an active Business Unit'; end if;
  if v_src<>'self_identified' and v_ref is null then raise exception 'Enter the reference number of the record this issue comes from'; end if;
  if length(v_ref)>100 then raise exception 'The reference can have up to 100 characters'; end if;
  if v_src='loss_event' then
    if not public.permission_enabled('page:orm') then raise exception 'Loss events belong to Operational Risk, which is not switched on'; end if;
    select * into e from public.orm_events x where public.orm_ref('LE',x.event_no)=upper(v_ref) and (not public.is_unit_user() or x.business_unit_id=public.current_app_bu() or x.reported_by=auth.uid()) for update;   -- two people cannot open an issue for it at the same moment
    if not found then raise exception 'Loss event % was not found. Use its number, for example LE-0001', v_ref; end if;
    if e.business_unit_id<>v_bu then raise exception 'This loss event belongs to another Business Unit'; end if;
    if exists (select 1 from public.control_issues x where x.source_type='orm_event' and x.source_id=e.id and x.status<>'closed') then raise exception 'This loss event already has an open issue'; end if;
    v_ref := public.orm_ref('LE',e.event_no);
  end if;
  v_tags := array[case v_src when 'self_identified' then 'Self-identified' when 'loss_event' then 'Loss event' when 'incident' then 'Incident' when 'crisis' then 'Crisis' when 'compliance_finding' then 'Compliance finding' else 'Audit finding' end]
    || case when v_reg then array['Regulatory'] else '{}'::text[] end;
  v_verifier := case when v_reg or v_src='compliance_finding' or not public.permission_enabled('page:orm') then 'compliance' else 'risk' end;
  insert into public.control_issues(title,tags,severity,business_unit_id,created_by,verifier,source,source_type,source_id,source_ref,what_happened,status,clock_from)
  values (v_title,v_tags,v_sev,v_bu,auth.uid(),v_verifier,v_src,case when e.id is not null then 'orm_event' end,e.id,v_ref,v_what,case when v_src='self_identified' then 'hod_accept' else 'awaiting_bu' end,now()) returning * into i;
  perform public.workflow_log('control_issue',i.id,'raised','raised',v_what,jsonb_build_object('source',v_src,'ref',v_ref,'severity',v_sev));
  return jsonb_build_object('ok',true,'issue_id',i.id,'issue_ref',public.issue_ref(i.issue_no),'status',i.status);
end $$;

create or replace function public.accept_control_issue_v1(p_issue_id uuid, p_decision text, p_comment text default null, p_severity text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision)); v_sev text := coalesce(lower(public.clean_text(p_severity)),''); v_to text;
begin
  perform public.require_app_permission('hod_verify'); i := public.lock_issue(p_issue_id);
  if i.status<>'hod_accept' then raise exception 'This issue is not waiting for the HOD to approve it'; end if;
  perform public.require_free_hod(i.business_unit_id,array[i.created_by]);
  if v is null or v not in ('accepted','not_accepted') then raise exception 'Decision must be accepted or not_accepted'; end if;
  if v_sev='' then v_sev := i.severity; elsif v_sev not in ('low','medium','high','critical') then raise exception 'Choose the severity: low, medium, high or critical'; end if;
  if v='not_accepted' then
    perform public.require_comment(p_comment,'refuse an issue');
    if i.registered_at is not null then raise exception 'Action plans are already registered. Keep the issue and answer Risk'; end if;
    update public.control_issues set status='closed', outcome='not_accepted', closed_by=auth.uid(), closed_at=now(), resume_status=null, updated_at=now(), risk_notified_at=case when challenge is not null then now() end, risk_seen_at=null, risk_seen_by=null where id=i.id;
    v_to := 'closed';
  else
    if i.challenge is not null then perform public.require_comment(p_comment,'answer Risk'); end if;
    v_to := coalesce(i.resume_status,'awaiting_bu');
    update public.control_issues set status=v_to, severity=v_sev, accepted_by=auth.uid(), accepted_at=coalesce(accepted_at,now()), clock_from=now(), resume_status=null, challenge=null, risk_notified_at=now(), risk_seen_at=null, risk_seen_by=null, updated_at=now() where id=i.id;
  end if;
  perform public.workflow_log('control_issue',i.id,'hod_accept',case when i.challenge is not null and v='accepted' then 'answered' else v end,p_comment,jsonb_build_object('severity',v_sev,'previous_severity',i.severity,'risk_told',true));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',v_to);
end $$;

-- Risk may challenge while the unit is still working. Without a challenge nothing has to be done, and the issue goes on.
create or replace function public.risk_review_issue_v1(p_issue_id uuid, p_decision text, p_comment text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision));
begin
  perform public.require_app_permission('orm_issue_close','closure_verify'); i := public.lock_issue(p_issue_id);
  if not public.is_issue_risk() then raise exception 'Access denied: this step belongs to Risk' using errcode='insufficient_privilege'; end if;
  if i.risk_notified_at is null then raise exception 'Only a self-identified issue that the HOD has decided can be challenged'; end if;
  if v is null or v not in ('challenged','seen') then raise exception 'Decision must be challenged or seen'; end if;
  if v='seen' then
    update public.control_issues set risk_seen_at=now(), risk_seen_by=auth.uid() where id=i.id;
  else
    if i.source<>'self_identified' or i.status not in ('awaiting_bu','open') then raise exception 'This issue can no longer be challenged. Use the final check instead'; end if;
    if auth.uid()=i.created_by then raise exception 'Segregation of duties: you cannot challenge the issue you opened' using errcode='check_violation'; end if;
    perform public.require_comment(p_comment,'challenge an issue');
    update public.control_issues set status='hod_accept', resume_status=i.status, challenge=public.clean_text(p_comment), challenged_by=auth.uid(), challenged_at=now(), clock_from=now(), risk_seen_at=now(), risk_seen_by=auth.uid(), updated_at=now() where id=i.id;
  end if;
  perform public.workflow_log('control_issue',i.id,'risk_challenge',v,p_comment);
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'challenged' then 'hod_accept' else i.status end);
end $$;

-- 4. The unit opens the issue and registers its action plans --------------------------------------------------------
create or replace function public.open_control_issue_v2(p_issue_id uuid, p_owner uuid, p_what text, p_root_cause text, p_due_date date) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype;
begin
  perform public.require_app_permission('evidence_upload'); i := public.lock_issue(p_issue_id); perform public.require_bu_member(i.business_unit_id);
  if i.registered_at is not null or i.status not in ('awaiting_bu','open') then raise exception 'The details cannot be changed after the action plans are registered'; end if;
  if public.issue_owner_unit(p_owner)<>i.business_unit_id then raise exception 'The issue owner must belong to the Business Unit of the issue'; end if;
  if public.clean_text(p_what) is null then raise exception 'Describe what happened'; end if;
  perform public.require_date(p_due_date, public.malaysia_today()+1, public.malaysia_today()+730, 'The issue due date');
  update public.control_issues set status='open', owner_user_id=p_owner, what_happened=public.clean_text(p_what), root_cause=public.clean_text(p_root_cause), due_date=p_due_date, first_due_date=p_due_date, opened_by=auth.uid(), opened_at=coalesce(opened_at,now()), updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'bu',case when i.status='open' then 'details_changed' else 'opened' end,p_what,jsonb_build_object('due_date',p_due_date,'previous_due_date',i.due_date,'owner',public.person_label(p_owner),'root_cause',public.clean_text(p_root_cause)));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status','open');
end $$;

create or replace function public.save_issue_action_v1(p_issue_id uuid, p_action_id uuid, p_text text, p_owner uuid, p_due_date date) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; a public.issue_actions%rowtype; v_bu uuid; v_id uuid;
begin
  perform public.require_app_permission('evidence_upload'); i := public.lock_issue(p_issue_id); perform public.require_bu_member(i.business_unit_id);
  if i.status<>'open' then raise exception 'Action plans can be added only while the unit is working on the issue'; end if;
  if public.clean_text(p_text) is null then raise exception 'Describe what will be done'; end if;
  v_bu := public.issue_owner_unit(p_owner);
  if p_due_date is null or p_due_date>=i.due_date then raise exception 'The action plan date must be before the issue due date, %', to_char(i.due_date,'FMDD Mon YYYY'); end if;
  if p_due_date<public.malaysia_today() then raise exception 'The action plan date cannot be in the past'; end if;
  if p_action_id is not null then
    select * into a from public.issue_actions where id=p_action_id and issue_id=i.id for update; if not found then raise exception 'Action plan not found'; end if;
    if a.registered_at is not null then raise exception 'A registered action plan cannot be changed' using errcode='check_violation'; end if;
    update public.issue_actions set text=public.clean_text(p_text), owner_user_id=p_owner, business_unit_id=v_bu, due_date=p_due_date, first_due_date=p_due_date, created_by=auth.uid() where id=a.id returning id into v_id;
  else
    if (select count(*) from public.issue_actions where issue_id=i.id)>=50 then raise exception 'An issue can have up to 50 action plans'; end if;
    insert into public.issue_actions(issue_id,action_no,text,owner_user_id,business_unit_id,due_date,first_due_date,created_by,registered_at)
    select i.id,coalesce(max(action_no),0)+1,public.clean_text(p_text),p_owner,v_bu,p_due_date,p_due_date,auth.uid(),case when i.registered_at is not null then now() end from public.issue_actions where issue_id=i.id returning id into v_id;
  end if;
  perform public.workflow_log('control_issue',i.id,'action',case when a.id is not null then 'changed_before_registering' when i.registered_at is not null then 'added_and_registered' else 'added' end,p_text,jsonb_build_object('action_id',v_id,'owner',public.person_label(p_owner),'due_date',p_due_date));
  return jsonb_build_object('ok',true,'action_id',v_id);
end $$;

create or replace function public.remove_issue_action_v1(p_action_id uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare a public.issue_actions%rowtype; i public.control_issues%rowtype;
begin
  perform public.require_app_permission('evidence_upload'); select * into a from public.issue_actions where id=p_action_id; if not found then raise exception 'Action plan not found'; end if;
  i := public.lock_issue(a.issue_id); perform public.require_bu_member(i.business_unit_id);
  select * into a from public.issue_actions where id=p_action_id for update;
  if a.registered_at is not null then raise exception 'A registered action plan cannot be removed' using errcode='check_violation'; end if;
  if i.status<>'open' then raise exception 'Action plans can be removed only while the unit is working on the issue'; end if;
  delete from public.issue_actions where id=a.id;
  perform public.workflow_log('control_issue',i.id,'action','removed_before_registering',a.text,jsonb_build_object('action_id',a.id));
  return jsonb_build_object('ok',true);
end $$;

create or replace function public.register_issue_actions_v1(p_issue_id uuid) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; a record; n int := 0;
begin
  perform public.require_app_permission('evidence_upload'); i := public.lock_issue(p_issue_id); perform public.require_bu_member(i.business_unit_id);
  if i.status<>'open' or i.registered_at is not null then raise exception 'There are no action plans to register'; end if;
  for a in select * from public.issue_actions where issue_id=i.id order by action_no for update loop n := n+1;
    if a.due_date<public.malaysia_today() then raise exception 'The date of action plan % is in the past', a.action_no; end if;
    if public.issue_owner_unit(a.owner_user_id)<>a.business_unit_id then raise exception 'The owner of action plan % has moved to another Business Unit. Choose the owner again', a.action_no; end if;
  end loop;
  if n=0 then raise exception 'Add at least one action plan first'; end if;
  update public.issue_actions set registered_at=now() where issue_id=i.id;
  update public.control_issues set registered_at=now(), registered_by=auth.uid(), updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'action','registered',null,jsonb_build_object('count',n));
  return jsonb_build_object('ok',true,'issue_id',i.id,'registered',n);
end $$;

create or replace function public.complete_issue_action_v1(p_action_id uuid, p_note text, p_file jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare a public.issue_actions%rowtype; i public.control_issues%rowtype; v_file uuid;
begin
  perform public.require_app_permission('evidence_upload'); select * into a from public.issue_actions where id=p_action_id; if not found then raise exception 'Action plan not found'; end if;
  i := public.lock_issue(a.issue_id); select * into a from public.issue_actions where id=p_action_id for update; perform public.require_bu_member(a.business_unit_id);
  if i.status<>'open' or a.registered_at is null then raise exception 'This action plan is not waiting for proof'; end if;
  if public.clean_text(p_note) is null then raise exception 'Describe what was done'; end if;
  v_file := public.accept_workflow_file(p_file,'control_issue',i.id,a.business_unit_id);
  update public.issue_actions set done_by=auth.uid(), done_at=now(), note=public.clean_text(p_note), file_id=v_file where id=a.id;
  update public.issue_extensions set status='withdrawn' where action_id=a.id and status in ('hod','risk');
  perform public.workflow_log('control_issue',i.id,'action',case when a.done_at is null then 'done' else 'new_proof' end,p_note,jsonb_build_object('action_id',a.id,'action_no',a.action_no,'file_id',v_file,'previous_file_id',a.file_id));
  return jsonb_build_object('ok',true,'action_id',a.id);
end $$;

-- 5. More time: the HOD first, then Risk -----------------------------------------------------------------------------
create or replace function public.request_issue_extension_v1(p_issue_id uuid, p_action_id uuid, p_new_date date, p_reason text) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; a public.issue_actions%rowtype; v_old date; v_id uuid;
begin
  perform public.require_app_permission('evidence_upload'); i := public.lock_issue(p_issue_id);
  if i.status<>'open' or i.registered_at is null then raise exception 'More time can be asked for only after the action plans are registered and before the issue is sent for approval'; end if;
  if p_action_id is not null then
    select * into a from public.issue_actions where id=p_action_id and issue_id=i.id for update; if not found then raise exception 'Action plan not found'; end if;
    perform public.require_bu_member(a.business_unit_id); if a.done_at is not null then raise exception 'This action plan is already done'; end if; v_old := a.due_date;
    if p_new_date>=i.due_date then raise exception 'The action plan date must be before the issue due date, %. Ask for more time for the issue first', to_char(i.due_date,'FMDD Mon YYYY'); end if;
  else perform public.require_bu_member(i.business_unit_id); v_old := i.due_date; end if;
  if p_new_date is null or p_new_date<=v_old then raise exception 'The new date must be after %', to_char(v_old,'FMDD Mon YYYY'); end if;
  perform public.require_date(p_new_date, public.malaysia_today(), public.malaysia_today()+730, 'The new date');
  perform public.require_comment(p_reason,'ask for more time');
  begin insert into public.issue_extensions(issue_id,action_id,old_date,new_date,reason,requested_by) values (i.id,p_action_id,v_old,p_new_date,public.clean_text(p_reason),auth.uid()) returning id into v_id;
  exception when unique_violation then raise exception 'A request for more time is already waiting'; end;
  perform public.workflow_log('control_issue',i.id,'more_time','asked',p_reason,jsonb_build_object('extension_id',v_id,'action_id',p_action_id,'action_no',a.action_no,'from',v_old,'to',p_new_date));
  return jsonb_build_object('ok',true,'extension_id',v_id,'status','hod');
end $$;

create or replace function public.review_issue_extension_v1(p_extension_id uuid, p_decision text, p_comment text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare x public.issue_extensions%rowtype; i public.control_issues%rowtype; a public.issue_actions%rowtype; v text := lower(trim(p_decision)); v_to text;
begin
  perform public.require_app_permission('hod_verify','orm_issue_close','closure_verify'); select * into x from public.issue_extensions where id=p_extension_id; if not found then raise exception 'Request not found'; end if;
  i := public.lock_issue(x.issue_id); select * into x from public.issue_extensions where id=p_extension_id for update; select * into a from public.issue_actions where id=x.action_id for update;
  if x.status not in ('hod','risk') then raise exception 'This request is not waiting for a decision'; end if;
  if v is null or v not in ('approved','refused') then raise exception 'Decision must be approved or refused'; end if;
  if x.status='hod' then perform public.require_free_hod(coalesce(a.business_unit_id,i.business_unit_id),array[x.requested_by]);
  else
    if not public.is_issue_risk() then raise exception 'Access denied: this step belongs to Risk' using errcode='insufficient_privilege'; end if;
    if auth.uid() in (x.requested_by,x.hod_by) then raise exception 'Segregation of duties: you already acted on this request' using errcode='check_violation'; end if;
  end if;
  if v='refused' then perform public.require_comment(p_comment,'refuse more time'); v_to := 'refused';
  else
    if x.new_date<public.malaysia_today() then raise exception 'The new date has already passed. Refuse the request, and ask for a later date'; end if;
    if a.id is not null and x.new_date>=i.due_date then raise exception 'The action plan date must be before the issue due date, %', to_char(i.due_date,'FMDD Mon YYYY'); end if;
    v_to := case x.status when 'hod' then 'risk' else 'approved' end;
  end if;
  if x.status='hod' then update public.issue_extensions set status=v_to, hod_by=auth.uid(), hod_at=now(), hod_comment=public.clean_text(p_comment) where id=x.id;
  else update public.issue_extensions set status=v_to, risk_by=auth.uid(), risk_at=now(), risk_comment=public.clean_text(p_comment) where id=x.id; end if;
  if v_to='approved' then
    if a.id is not null then update public.issue_actions set due_date=x.new_date where id=a.id; else update public.control_issues set due_date=x.new_date, updated_at=now() where id=i.id; end if;
  end if;
  perform public.workflow_log('control_issue',i.id,'more_time',case x.status when 'hod' then 'hod_' else 'risk_' end||v,p_comment,jsonb_build_object('extension_id',x.id,'action_id',x.action_id,'action_no',a.action_no,'from',x.old_date,'to',x.new_date));
  return jsonb_build_object('ok',true,'extension_id',x.id,'status',v_to);
end $$;

-- 6. Approval --------------------------------------------------------------------------------------------------------
create or replace function public.submit_control_issue_v2(p_issue_id uuid, p_root_cause text, p_note text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; n int;
begin
  perform public.require_app_permission('evidence_upload'); i := public.lock_issue(p_issue_id); perform public.require_bu_member(i.business_unit_id);
  if i.status<>'open' or i.registered_at is null then raise exception 'This issue is not ready to be sent for approval'; end if;
  select count(*) into n from public.issue_actions where issue_id=i.id and done_at is null; if n>0 then raise exception '% action plan(s) are not done yet', n; end if;
  if exists (select 1 from public.issue_extensions where issue_id=i.id and status in ('hod','risk')) then raise exception 'A request for more time is still waiting'; end if;
  if public.clean_text(p_root_cause) is null then raise exception 'Confirm the root cause'; end if;
  update public.control_issues set status='hod_review', root_cause=public.clean_text(p_root_cause), fix_note=public.clean_text(p_note), submitted_by=auth.uid(), submission_no=submission_no+1, updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'bu','fix_submitted',coalesce(public.clean_text(p_note),p_root_cause),jsonb_build_object('submission_no',i.submission_no+1,'root_cause',public.clean_text(p_root_cause),'previous_root_cause',i.root_cause));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status','hod_review');
end $$;
create or replace function public.require_issue_proof(p_issue uuid) returns void language plpgsql stable security definer set search_path to '' as $$
declare f record; begin for f in select file_id from public.issue_actions where issue_id=p_issue loop perform public.require_file(f.file_id); end loop; end $$;

create or replace function public.review_control_issue_hod_v1(p_issue_id uuid, p_decision text, p_comment text default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision));
begin
  perform public.require_app_permission('hod_verify'); i := public.lock_issue(p_issue_id);
  if i.status<>'hod_review' then raise exception 'This control issue is not waiting for the HOD'; end if;
  perform public.require_free_hod(i.business_unit_id, public.issue_workers(i.id));
  if v is null or v not in ('verified','returned') then raise exception 'Decision must be verified or returned'; end if;
  if v='returned' then perform public.require_comment(p_comment,'return a fix'); else perform public.require_issue_proof(i.id); end if;
  update public.control_issues set status=case v when 'verified' then 'compliance_review' else 'open' end, updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'hod',v,p_comment,jsonb_build_object('submission_no',i.submission_no));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'verified' then 'compliance_review' else 'open' end);
end $$;
create or replace function public.issue_checked_by_me(p_issue uuid, p_no int, p_file uuid) returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.workflow_decisions d where d.entity_type='control_issue' and d.entity_id=p_issue and d.step='hod' and d.actor_user_id=auth.uid()
    and case when d.metadata ? 'submission_no' then (d.metadata->>'submission_no')::int=p_no else p_no=0 and d.metadata->>'file_id' is not distinct from p_file::text end) $$;

create or replace function public.review_control_issue_compliance_v1(p_issue_id uuid, p_decision text, p_comment text default null, p_retest_due date default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision)); v_due date := coalesce(p_retest_due, public.malaysia_today()+14); v_test uuid;
begin
  perform public.require_app_permission('closure_verify','orm_issue_close'); i := public.lock_issue(p_issue_id);
  if i.status<>'compliance_review' then raise exception 'This control issue is not waiting for Compliance'; end if;
  if not public.is_issue_closer(i.verifier) then raise exception 'This issue is closed by %', case when i.verifier='risk' and public.permission_enabled('page:orm') then 'Risk' else 'Compliance' end using errcode='insufficient_privilege'; end if;
  if v is null or v not in ('closed','rejected') then raise exception 'Decision must be closed or rejected'; end if;
  if auth.uid()=any(public.issue_workers(i.id)) or public.issue_checked_by_me(i.id,i.submission_no,i.file_id) then raise exception 'Segregation of duties: you already acted on this fix' using errcode='check_violation'; end if;
  if v='rejected' then
    perform public.require_comment(p_comment,'reject a fix');
    update public.control_issues set status='open', updated_at=now() where id=i.id;
  else
    perform public.require_issue_proof(i.id);
    perform public.require_date(v_due, public.malaysia_today(), public.malaysia_today()+90, 'The retest date');
    update public.control_issues set status='closed', outcome='fixed', closed_by=auth.uid(), closed_at=now(), updated_at=now() where id=i.id;
    if i.schedule_id is not null then v_test := public.add_cet_test(i.schedule_id,'retest',v_due); end if;
  end if;
  perform public.workflow_log('control_issue',i.id,i.verifier,v,p_comment,jsonb_build_object('submission_no',i.submission_no,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'closed' then 'closed' else 'open' end,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end);
end $$;

-- A page that was open during the change still calls the old steps. It gets a clear answer.
create or replace function public.open_control_issue_v1(p_issue_id uuid, p_root_cause text, p_corrective_action text, p_due_date date) returns jsonb language plpgsql security definer set search_path to '' as $$
begin raise exception 'Noventra has been updated. Refresh the page and try again'; end $$;
create or replace function public.submit_control_issue_fix_v1(p_issue_id uuid, p_note text, p_file jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
begin raise exception 'Noventra has been updated. Refresh the page and try again'; end $$;

-- 7. Dates and reminders ------------------------------------------------------------------------------------------------
create or replace function public.control_issue_deadline(p_status text, p_due date, p_created timestamptz) returns date language sql stable security definer set search_path to '' as $$
  select case when p_status in ('hod_accept','awaiting_bu') then (p_created at time zone 'Asia/Kuala_Lumpur')::date + (public.get_active_setting('reminders.control_issue')->>'open_within_days')::int else p_due end $$;
do $$ declare f regprocedure; d text; begin   -- the days to open count from the HOD's approval, not from the day it was raised
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f' and position('control_issue_deadline(i.status,i.due_date,i.created_at)' in p.prosrc)>0 loop
    d := replace(pg_get_functiondef(f),'control_issue_deadline(i.status,i.due_date,i.created_at)','control_issue_deadline(i.status,i.due_date,coalesce(i.clock_from,i.created_at))'); execute d; end loop; end $$;

create or replace view public.reminder_subjects as
select 'remediation_action'::text entity_type, x.id, x.action_title title, x.severity, x.owner_id, x.owner_business_unit_id business_unit_id, coalesce(x.revised_due_date,x.due_date) due,
    (select count(*) from public.remediation_submissions q where q.action_id=x.id and q.stage in ('returned','rejected'))::int round
  from public.remediation_actions x where x.status not in ('closed','cancelled') and not exists (select 1 from public.remediation_submissions r where r.action_id=x.id and r.stage in ('hod_review','compliance_review'))
union all
select 'cet_test', t.id, case t.kind when 'retest' then 'CET retest: ' else 'CET test: ' end||s.control_title, null::text, null::uuid, s.business_unit_id, t.due_date,
    (select count(*) from public.workflow_decisions w where w.entity_type='cet_test' and w.entity_id=t.id and w.decision='returned')::int
  from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.status='due' and s.status<>'retired'
union all
select 'control_issue', i.id, case when i.status='hod_accept' then 'Approval of control issue ' when i.status='awaiting_bu' then 'Opening of control issue ' when i.registered_at is null and i.opened_at is not null then 'Action plans of control issue ' else 'Control issue ' end||public.issue_ref(i.issue_no)||': '||i.title,
    i.severity, case when i.status='hod_accept' then (select r.user_id from public.user_roles r where r.role='bu_head' and r.is_active and r.business_unit_id=i.business_unit_id and r.user_id<>i.created_by order by r.assigned_at limit 1) else i.owner_user_id end, i.business_unit_id,
    case when i.status='open' and i.registered_at is null and i.opened_at is not null then public.control_issue_deadline('awaiting_bu',null,i.opened_at) else public.control_issue_deadline(i.status,i.due_date,coalesce(i.clock_from,i.created_at)) end,
    (select count(*) from public.workflow_decisions w where w.entity_type='control_issue' and w.entity_id=i.id and w.decision in ('returned','rejected'))::int
  from public.control_issues i where i.status in ('hod_accept','awaiting_bu','open')
union all
select 'issue_action', a.id, 'Action plan '||a.action_no||' of '||public.issue_ref(i.issue_no)||': '||left(a.text,200), i.severity, a.owner_user_id, a.business_unit_id, a.due_date, 0
  from public.issue_actions a join public.control_issues i on i.id=a.issue_id where i.status='open' and a.registered_at is not null and a.done_at is null;

select pg_temp.patch('public.sync_reminder_rules(text)','issue_action',
  'v jsonb := public.get_active_setting(p_key)','v jsonb := public.get_active_setting(case when p_key=''issue_action'' then ''reminders.control_issue'' else p_key end)',
  '(''reminders.control_issue'',''control_issue'',''Control issue'')','(''reminders.control_issue'',''control_issue'',''Control issue''),(''issue_action'',''issue_action'',''Action plan'')',
  '  return cardinality(v_names);','  if p_key=''reminders.control_issue'' then perform public.sync_reminder_rules(''issue_action''); end if;   -- action plans follow the same days
  return cardinality(v_names);');
select pg_temp.patch('public.run_reminder_cycle_v1(date,boolean)','issue_action','''cet_test'',''control_issue''','''cet_test'',''control_issue'',''issue_action''');
select pg_temp.patch('public.dispatch_due_reminders_v1(timestamptz,integer)','issue_action','''cet_test'',''control_issue''','''cet_test'',''control_issue'',''issue_action''');
select pg_temp.patch('public.get_phase3_7_workspace_v1()','issue_action','''cet_test'',''control_issue''','''cet_test'',''control_issue'',''issue_action''');
select pg_temp.patch('public.finished_items(jsonb)','issue_action','when ''control_issue'' then','when ''issue_action'' then (select a.done_at is not null or i.status=''closed'' from public.issue_actions a join public.control_issues i on i.id=a.issue_id where a.id=(x->>''entity_id'')::uuid)
    when ''control_issue'' then');
do $$ declare d text := pg_get_viewdef('public.reminder_engine_dashboard_v1'::regclass); begin
  if position('issue_action' in d)=0 then
    if position('''control_issue''::text]' in d)=0 then raise exception 'reminder_engine_dashboard_v1 is not the version this migration expects'; end if;
    execute 'create or replace view public.reminder_engine_dashboard_v1 as '||replace(d,'''control_issue''::text]','''control_issue''::text, ''issue_action''::text]'); end if; end $$;
-- A unit has 5 days to open an issue (was 7). A client that set its own number keeps it.
update public.automation_setting_catalog set default_value=jsonb_set(default_value,'{open_within_days}','5') where setting_key='reminders.control_issue';
do $$ declare s public.automation_settings%rowtype; begin
  select * into s from public.automation_settings where setting_key='reminders.control_issue' and status='active';
  if s.id is not null and s.version=1 and s.value->>'open_within_days'='7' then
    update public.automation_settings set status='superseded' where id=s.id;
    insert into public.automation_settings(setting_key,version,value,status,change_reason,reviewed_at)
    select s.setting_key,max(version)+1,jsonb_set(s.value,'{open_within_days}','5'),'active','Five days to open an issue (owner decision, 31 Dec 2026)',now() from public.automation_settings where setting_key=s.setting_key;
  end if; perform public.sync_reminder_rules('reminders.control_issue'); end $$;

-- 8. Reading ------------------------------------------------------------------------------------------------------------------
create or replace function public.get_control_issues_v1() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_role text; v_bu uuid; v_scoped boolean; v_me uuid := auth.uid(); v_risk boolean; v_today date := public.malaysia_today(); v_list jsonb;
begin
  perform public.require_app_permission('page:issues');
  v_role := public.current_app_role(); v_bu := public.current_app_bu(); v_scoped := public.is_unit_user(); v_risk := public.is_issue_risk();
  select coalesce(jsonb_agg(q.j order by q.done,q.issue_no desc),'[]'::jsonb) into v_list from (
    select i.issue_no, i.status='closed' done, jsonb_build_object('issue_id',i.id,'issue_ref',public.issue_ref(i.issue_no),'title',i.title,'verifier',i.verifier,'source',i.source,'source_type',i.source_type,'source_id',i.source_id,'source_ref',i.source_ref,'tags',to_jsonb(i.tags),'severity',i.severity,'is_repeat',i.is_repeat,
        'business_unit',b.name,'business_unit_id',b.id,'status',i.status,'outcome',i.outcome,'clause_number',c.clause_number,'document_title',d.title,'fail_comment',i.fail_comment,'what_happened',i.what_happened,'root_cause',i.root_cause,
        'owner_id',i.owner_user_id,'owner',public.person_label(i.owner_user_id),'raised_by',public.person_label(i.created_by),'due_date',i.due_date,'first_due_date',i.first_due_date,'deadline',x.deadline,
        'days_overdue',case when i.status='closed' then 0 else greatest(0,v_today-x.deadline) end,'registered_at',i.registered_at,'challenge',i.challenge,'challenged_by',public.person_label(i.challenged_by),
        'fix_note',i.fix_note,'schedule_id',i.schedule_id,'source_test_id',i.source_test_id,'created_at',i.created_at,'closed_at',i.closed_at,
        'waiting_for',case i.status when 'hod_accept' then 'HOD' when 'hod_review' then 'HOD' when 'compliance_review' then case when i.verifier='risk' and public.permission_enabled('page:orm') then 'Risk' else 'Compliance' end when 'closed' then null else 'BU owner' end,
        'actions',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'no',a.action_no,'text',a.text,'owner_id',a.owner_user_id,'owner',public.person_label(a.owner_user_id),'unit',u.name,'due_date',a.due_date,'first_due_date',a.first_due_date,'days_overdue',case when a.done_at is null and a.registered_at is not null and i.status='open' then greatest(0,v_today-a.due_date) else 0 end,
            'registered',a.registered_at is not null,'done_at',a.done_at,'done_by',public.person_label(a.done_by),'note',a.note,'file',public.workflow_file_json(a.file_id),
            'can_change',x.main and i.status='open' and a.registered_at is null,'can_complete',v_scoped and a.business_unit_id=v_bu and i.status='open' and a.registered_at is not null,
            'can_extend',v_scoped and a.business_unit_id=v_bu and i.status='open' and a.registered_at is not null and a.done_at is null and not exists (select 1 from public.issue_extensions e where e.action_id=a.id and e.status in ('hod','risk'))) order by a.action_no),'[]')
          from public.issue_actions a join public.business_units u on u.id=a.business_unit_id where a.issue_id=i.id),
        'extensions',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'action_id',e.action_id,'action_no',a.action_no,'old_date',e.old_date,'new_date',e.new_date,'reason',e.reason,'status',e.status,'by',public.person_label(e.requested_by),'at',e.requested_at,'hod_comment',e.hod_comment,'risk_comment',e.risk_comment,
            'can_review',(e.status='hod' and public.is_free_hod(coalesce(a.business_unit_id,i.business_unit_id),array[e.requested_by])) or (e.status='risk' and v_risk and v_me<>e.requested_by and v_me is distinct from e.hod_by)) order by e.requested_at desc),'[]')
          from public.issue_extensions e left join public.issue_actions a on a.id=e.action_id where e.issue_id=i.id),
        'trail',public.workflow_trail('control_issue',i.id),'available_actions',to_jsonb(y.can),
        'task',case when 'accept' = any(y.can) then case when i.challenge is null then 'Approve this issue' else 'Answer Risk' end
            when i.status='open' and exists (select 1 from public.issue_extensions e left join public.issue_actions a on a.id=e.action_id where e.issue_id=i.id and ((e.status='hod' and public.is_free_hod(coalesce(a.business_unit_id,i.business_unit_id),array[e.requested_by])) or (e.status='risk' and v_risk and v_me<>e.requested_by and v_me is distinct from e.hod_by))) then 'Decide on more time'
            when 'open_issue' = any(y.can) then 'Open this issue' when 'register' = any(y.can) then 'Register the action plans' when x.main and i.status='open' and i.registered_at is null then 'Add the action plans'
            when i.status='open' and v_scoped and exists (select 1 from public.issue_actions a where a.issue_id=i.id and a.business_unit_id=v_bu and a.registered_at is not null and a.done_at is null) then 'Finish an action plan'
            when 'submit' = any(y.can) then 'Send for approval' when 'hod_review' = any(y.can) then 'Verify the fix' when 'compliance_review' = any(y.can) then 'Close or return'
            when 'risk_seen' = any(y.can) then case when i.status='closed' then 'The HOD withdrew this issue' else 'New issue approved by the HOD' end end) j
    from public.control_issues i join public.business_units b on b.id=i.business_unit_id
    left join public.cet_schedules s on s.id=i.schedule_id left join public.regulatory_clauses c on c.id=s.regulatory_clause_id left join public.regulatory_documents d on d.id=c.document_id
    cross join lateral (select public.control_issue_deadline(i.status,i.due_date,coalesce(i.clock_from,i.created_at)) deadline, v_scoped and i.business_unit_id=v_bu main) x
    cross join lateral (select coalesce(array_agg(n),'{}') can from (
        select 'accept' n where i.status='hod_accept' and public.is_free_hod(i.business_unit_id,array[i.created_by])
        union all select 'open_issue' where x.main and i.status='awaiting_bu'
        union all select 'change_details' where x.main and i.status='open' and i.registered_at is null
        union all select 'add_action' where x.main and i.status='open'
        union all select 'register' where x.main and i.status='open' and i.registered_at is null and exists (select 1 from public.issue_actions a where a.issue_id=i.id)
        union all select 'extend' where x.main and i.status='open' and i.registered_at is not null and not exists (select 1 from public.issue_extensions e where e.issue_id=i.id and e.action_id is null and e.status in ('hod','risk'))
        union all select 'submit' where x.main and i.status='open' and i.registered_at is not null and not exists (select 1 from public.issue_actions a where a.issue_id=i.id and a.done_at is null) and not exists (select 1 from public.issue_extensions e where e.issue_id=i.id and e.status in ('hod','risk'))
        union all select 'hod_review' where i.status='hod_review' and public.is_free_hod(i.business_unit_id,public.issue_workers(i.id))
        union all select 'compliance_review' where i.status='compliance_review' and public.is_issue_closer(i.verifier) and v_me<>all(public.issue_workers(i.id)) and not public.issue_checked_by_me(i.id,i.submission_no,i.file_id)
        union all select 'risk_seen' where v_risk and i.risk_notified_at is not null and i.risk_seen_at is null and (i.status in ('awaiting_bu','open') or i.outcome='not_accepted')
        union all select 'risk_challenge' where v_risk and i.source='self_identified' and i.risk_notified_at is not null and i.status in ('awaiting_bu','open') and i.created_by<>v_me) z) y
    where not v_scoped or public.can_see_issue(i.id) order by i.status='closed', i.issue_no desc limit 2000) q;
  return jsonb_build_object(
    'counts',(select jsonb_build_object('open',count(*) filter (where s<>'closed'),'awaiting_bu',count(*) filter (where s in ('awaiting_bu','open')),'awaiting_hod',count(*) filter (where s in ('hod_accept','hod_review')),'awaiting_compliance',count(*) filter (where s='compliance_review'),
        'overdue',count(*) filter (where s<>'closed' and late),'closed',count(*) filter (where s='closed'),'mine',count(*) filter (where task)) from (select e->>'status' s,(e->>'days_overdue')::int>0 late,e->>'task' is not null task from jsonb_array_elements(v_list) e) k),
    'issues',v_list,'me',v_me,'unit_id',case when v_scoped then v_bu end,
    'units',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name) order by name),'[]') from public.business_units where is_active),
    'people',(select coalesce(jsonb_agg(jsonb_build_object('id',r.user_id,'name',public.person_label(r.user_id),'unit_id',u.id,'unit',u.name) order by public.person_label(r.user_id)),'[]') from public.user_roles r join public.business_units u on u.id=r.business_unit_id where r.is_active and r.role in ('bu_maker','bu_head')),
    'sources',(select jsonb_agg(k) from (select 'self_identified' k union all select 'incident' union all select 'crisis' union all select 'loss_event' where public.permission_enabled('page:orm')
        union all select 'compliance_finding' where v_role in ('compliance_executive','compliance_manager','head_compliance') union all select 'audit_finding' where v_role in ('compliance_executive','compliance_manager','head_compliance','risk_officer')) z));
end $$;
-- The same tasks, for the Operational Risk overview.
create or replace function public.my_issue_tasks() returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if not public.user_has_app_permission(auth.uid(),'page:issues') then return '[]'::jsonb; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id',x->>'issue_id','title',(x->>'issue_ref')||' · '||(x->>'title'),'what',x->>'task','due',x->>'deadline')),'[]') from jsonb_array_elements(public.get_control_issues_v1()->'issues') x where x->>'task' is not null);
end $$;
select pg_temp.patch('public.get_orm_workspace_v1()','issue_tasks','''issues'',(select coalesce(jsonb_agg(jsonb_build_object(''id'',i.id,''ref''','''issue_tasks'',public.my_issue_tasks(),''issues'',(select coalesce(jsonb_agg(jsonb_build_object(''id'',i.id,''ref''');

-- The unit that owns the issue reads the proof of every action plan, also from other units.
select pg_temp.patch('public.can_read_evidence_file(text)','issue_actions','    or (exists (select 1 from public.regulatory_documents d','    or exists (select 1 from public.user_roles r join public.control_issues i on i.business_unit_id=r.business_unit_id join public.issue_actions a on a.issue_id=i.id join public.workflow_files f on f.id=a.file_id
        where r.user_id=auth.uid() and r.is_active and r.role in (''bu_head'',''bu_maker'') and f.storage_path=p_path)
    or (exists (select 1 from public.regulatory_documents d');

-- 9. Dashboards and reports know the new step and leave out issues that the HOD did not accept -----------------------------------
select pg_temp.patch('public.get_compliance_overview_v1(uuid)','not_accepted',
  'from public.control_issues i where p_business_unit_id is null or i.business_unit_id=p_business_unit_id','from public.control_issues i where i.outcome is distinct from ''not_accepted'' and (p_business_unit_id is null or i.business_unit_id=p_business_unit_id)',
  'from iss where status=''hod_review''','from iss where status in (''hod_accept'',''hod_review'')');
select pg_temp.patch('public.get_dashboard_records_v1()','not_accepted','case i.status when ''hod_review'' then ''hod''','case i.status when ''hod_accept'' then ''hod'' when ''hod_review'' then ''hod''',
  '   where not v_scoped or i.business_unit_id=v_unit;','   where i.outcome is distinct from ''not_accepted'' and (not v_scoped or i.business_unit_id=v_unit);');
select pg_temp.patch((select oid::regprocedure from pg_proc where proname='get_phase9_dashboard_v1' and pronamespace='public'::regnamespace),'hod_accept','i.status in (''hod_review'',''compliance_review'')','i.status in (''hod_accept'',''hod_review'',''compliance_review'')');
select pg_temp.patch('public.save_business_unit_v1(uuid,text,text,text,boolean)','issue_actions','or exists (select 1 from public.control_issues where business_unit_id=b.id and status<>''closed'')',
  'or exists (select 1 from public.control_issues where business_unit_id=b.id and status<>''closed'') or exists (select 1 from public.issue_actions a join public.control_issues i on i.id=a.issue_id where a.business_unit_id=b.id and a.done_at is null and i.status<>''closed'')');
do $$ declare f regprocedure; begin
  select oid::regprocedure into f from pg_proc where proname='ai_begin_v1' and pronamespace='public'::regnamespace;
  perform pg_temp.patch(f,'what_happened','''Why the control test failed: ''||left(j->>''fail_comment'',4000)','''Why it was opened: ''||left(j->>''fail_comment'',4000),''What happened: ''||left(j->>''what_happened'',4000)'); end $$;

-- 10. Rights --------------------------------------------------------------------------------------------------------------------------
do $$ declare f regprocedure; n text; begin
  for f, n in select p.oid::regprocedure, p.proname from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('issue_source_default','issue_action_guard','issue_due_guard','issue_plans_from_old_fields','is_issue_risk','is_issue_closer','issue_workers','is_free_hod','require_free_hod',
      'can_see_issue','issue_owner_unit','lock_issue','require_issue_proof','issue_checked_by_me','my_issue_tasks','control_issue_deadline','sync_reminder_rules','raise_control_issue_v1','accept_control_issue_v1','risk_review_issue_v1','open_control_issue_v2','save_issue_action_v1','remove_issue_action_v1','register_issue_actions_v1',
      'complete_issue_action_v1','request_issue_extension_v1','review_issue_extension_v1','submit_control_issue_v2','review_control_issue_hod_v1','review_control_issue_compliance_v1','get_control_issues_v1','open_control_issue_v1','submit_control_issue_fix_v1') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role',f);
    if n ~ '_v[0-9]+$' then execute format('grant execute on function %s to authenticated',f); end if;
  end loop; end $$;
revoke all on public.reminder_subjects from public, anon, authenticated;
commit;
