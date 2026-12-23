-- 049: product owner feedback of 23 Dec 2026.
--   A. BU owner and HOD: no Library, and a Dashboard of their own Business Unit. The server decides the unit.
--   B. Dashboard: one record set behind every chart, plus two small registers it needs (accountable senior officers, submissions to the regulator) and saved layouts.
--   C. Library: what is linked to each clause.
--   D. Gap Assessment: upload an internal document and assess it against a document in the Library. Word matching only suggests a section; people decide.
-- Safe to run again.
begin;

-- A. Access ---------------------------------------------------------------------------------------------------------
delete from public.role_permissions where role in ('bu_head','bu_maker') and permission='page:regulatory';
insert into public.role_permissions(role,permission) values ('bu_head','page:home'),('bu_maker','page:home') on conflict do nothing;

create or replace function public.is_unit_user() returns boolean language sql stable security definer set search_path = '' as $$ select coalesce(public.current_app_role() in ('bu_head','bu_maker'),false) $$;
revoke all on function public.is_unit_user() from public, anon, authenticated, service_role;

do $$ declare d text; fn text; begin
  -- These older functions count the whole organisation, so Business Unit users may not call them.
  foreach fn in array array['public.get_compliance_overview_v1(uuid)','public.get_phase9_dashboard_v1(uuid,jsonb)'] loop
    d := pg_get_functiondef(fn::regprocedure);
    if d not like '%is_unit_user()%' then
      if position('perform public.require_app_permission(''page:home'');' in d)=0 then raise exception '% is not the version this migration expects', fn; end if;
      execute replace(d,'perform public.require_app_permission(''page:home'');','perform public.require_app_permission(''page:home'');
  if public.is_unit_user() then raise exception ''Access denied: your role sees its own Business Unit only'' using errcode = ''insufficient_privilege''; end if;');
    end if;
  end loop;
  d := pg_get_functiondef('public.get_phase3_7_workspace_v1()'::regprocedure);
  if d not like '%''{regulatory}''%' then
    if position('    v_data := jsonb_set(v_data, ''{gap}'',' in d)=0 then raise exception 'get_phase3_7_workspace_v1 is not the version this migration expects'; end if;
    execute replace(d,'    v_data := jsonb_set(v_data, ''{gap}'',','    v_data := jsonb_set(v_data, ''{regulatory}'', ''{"documents":[],"clauses":[]}''::jsonb);
    v_data := jsonb_set(v_data, ''{gap}'',');
  end if;
end $$;

-- B. Dashboard ------------------------------------------------------------------------------------------------------
alter table public.business_units add column if not exists accountable_officer text;

create or replace function public.set_accountable_officer_v1(p_business_unit_id uuid, p_officer text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.business_units%rowtype; v text := public.clean_text(p_officer);
begin
  perform public.require_app_permission('setup_edit');
  if length(v)>80 then raise exception 'Enter a title of up to 80 characters'; end if;
  select * into b from public.business_units where id=p_business_unit_id for update;
  if not found then raise exception 'Business Unit not found'; end if;
  if b.accountable_officer is not distinct from v then return jsonb_build_object('ok',true,'changed',false); end if;
  update public.business_units set accountable_officer=v, updated_at=now() where id=b.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
  values (auth.uid(),'user','accountable_officer_changed','business_unit',b.id::text,'administration',jsonb_build_object('name',b.name,'accountable_officer',b.accountable_officer),jsonb_build_object('name',b.name,'accountable_officer',v));
  return jsonb_build_object('ok',true,'changed',true);
end $$;

do $$ declare d text := pg_get_functiondef('public.get_client_setup_v1()'::regprocedure); begin
  if d not like '%accountable_officer%' then
    if position('''description'',b.description,' in d)=0 then raise exception 'get_client_setup_v1 is not the version this migration expects'; end if;
    execute replace(d,'''description'',b.description,','''description'',b.description,''accountable_officer'',b.accountable_officer,');
  end if;
end $$;

create table if not exists public.regulator_submissions(
  id uuid primary key default gen_random_uuid(),
  document_id uuid references public.regulatory_documents(id),
  title text not null, regulator text not null, due_date date not null,
  status text not null default 'required' check (status in ('required','submitted','cancelled')),
  submitted_on date, reference text, cancel_reason text,
  created_by uuid references auth.users(id), closed_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check ((status='submitted') = (submitted_on is not null)));
alter table public.regulator_submissions enable row level security;
revoke all on public.regulator_submissions from public, anon, authenticated;

create or replace function public.add_regulator_submission_v1(p_title text, p_regulator text, p_due_date date, p_document_id uuid default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public.require_app_permission('regulatory_upload');
  if public.clean_text(p_title) is null or length(p_title)>200 then raise exception 'Enter what must be submitted'; end if;
  if public.clean_text(p_regulator) is null or length(p_regulator)>100 then raise exception 'Enter the regulator'; end if;
  perform public.require_date(p_due_date, public.malaysia_today()-730, public.malaysia_today()+1825, 'The deadline');
  if p_document_id is not null and not exists (select 1 from public.regulatory_documents where id=p_document_id) then raise exception 'Document not found'; end if;
  insert into public.regulator_submissions(document_id,title,regulator,due_date,created_by) values (p_document_id,public.clean_text(p_title),public.clean_text(p_regulator),p_due_date,auth.uid()) returning id into v_id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state)
  select auth.uid(),'user','regulator_submission_added','regulator_submission',v_id::text,'compliance',to_jsonb(s) from public.regulator_submissions s where s.id=v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $$;

create or replace function public.close_regulator_submission_v1(p_id uuid, p_status text, p_submitted_on date default null, p_comment text default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.regulator_submissions%rowtype;
begin
  perform public.require_app_permission('regulatory_upload');
  select * into s from public.regulator_submissions where id=p_id for update;
  if not found then raise exception 'Submission not found'; end if;
  if s.status<>'required' then raise exception 'This submission is already closed'; end if;
  if p_status='submitted' then
    perform public.require_date(p_submitted_on, public.malaysia_today()-730, public.malaysia_today(), 'The submission date');
    if public.clean_text(p_comment) is null then raise exception 'Enter the reference or acknowledgement'; end if;
  elsif p_status='cancelled' then perform public.require_comment(p_comment,'remove a submission');
  else raise exception 'Choose submitted or cancelled'; end if;
  update public.regulator_submissions set status=p_status, submitted_on=case when p_status='submitted' then p_submitted_on end, reference=case when p_status='submitted' then left(public.clean_text(p_comment),500) end,
    cancel_reason=case when p_status='cancelled' then left(public.clean_text(p_comment),500) end, closed_by=auth.uid(), updated_at=now() where id=s.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  select auth.uid(),'user','regulator_submission_'||p_status,'regulator_submission',s.id::text,'compliance',to_jsonb(s),to_jsonb(n),jsonb_build_object('comment',public.clean_text(p_comment)) from public.regulator_submissions n where n.id=s.id;
  return jsonb_build_object('ok',true,'id',s.id);
end $$;

-- The rule from 048, now with the finding itself, so that the Dashboard and the Library can open the record behind a number.
create or replace function public.current_gap_findings()
returns table(finding_id uuid, clause uuid, outcome text, ok boolean, doc uuid, unit text, finding_created timestamptz, n bigint, newest bigint)
language sql stable security definer set search_path = '' as $$
  with r as (
    select f.id fid, f.regulatory_clause_id clause, f.outcome, coalesce(f.status,'') in ('confirmed','remediated') ok, g.regulatory_document_id doc,
      coalesce(g.business_unit_id::text,(select b.id::text from public.business_units b where lower(b.name)=lower(btrim(g.business_unit)) limit 1),lower(btrim(g.business_unit)),'') unit,
      f.created_at finding_created, g.created_at, g.id gid,
      bool_or(coalesce(f.status,'') in ('confirmed','remediated') or f.reopened_at is not null) over (partition by g.id,f.regulatory_clause_id) decided
      from public.gap_assessments g join public.regulatory_documents d on d.id=g.regulatory_document_id join public.gap_assessment_findings f on f.assessment_id=g.id
     where g.status<>'cancelled' and not public.is_test_document(d.document_code,d.title))
  -- n = 1: counts for this clause and unit. newest = 1: belongs to the unit's latest assessment of the document.
  select fid, clause, outcome, ok, doc, unit, finding_created, dense_rank() over (partition by doc,unit,clause order by decided desc, created_at desc, gid), dense_rank() over (partition by doc,unit order by created_at desc, gid) from r
$$;
create or replace function public.current_gap_results()
returns table(clause uuid, outcome text, ok boolean, doc uuid, unit text, finding_created timestamptz, n bigint, newest bigint)
language sql stable security definer set search_path = '' as $$ select clause, outcome, ok, doc, unit, finding_created, n, newest from public.current_gap_findings() $$;
revoke all on function public.current_gap_findings(), public.current_gap_results() from public, anon, authenticated, service_role;

create or replace function public.get_dashboard_records_v1() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.malaysia_today(); v_unit uuid; v_scoped boolean; v_items jsonb; v_tests jsonb; v_issues jsonb;
begin
  perform public.require_app_permission('page:home');
  v_scoped := public.is_unit_user(); v_unit := public.current_app_bu();
  if v_scoped and v_unit is null then raise exception 'Access denied: no Business Unit is assigned to this account' using errcode = 'insufficient_privilege'; end if;

  with act as (
    select a.id, a.finding_id, a.action_title, a.severity, a.status, a.owner_business_unit_id bu, coalesce(a.revised_due_date,a.due_date) due, a.created_at,
      s.stage sub, x.stage ext, row_number() over (partition by a.finding_id order by a.created_at desc, a.id) rn,
      exists (select 1 from public.remediation_submissions v where v.action_id=a.id and v.stage='verified_cet') tested,
      (select coalesce(jsonb_agg(jsonb_build_object('on',(e.requested_at at time zone 'Asia/Kuala_Lumpur')::date,'approved',e.status='approved','status',e.status) order by e.requested_at),'[]'::jsonb)
         from public.remediation_date_extensions e where e.action_id=a.id and e.status<>'cancelled') exts
      from public.remediation_actions a
      left join public.remediation_submissions s on s.action_id=a.id and s.stage in ('hod_review','compliance_review')
      left join lateral (select e.stage from public.remediation_date_extensions e where e.action_id=a.id and e.status='pending' order by e.requested_at desc limit 1) x on true
     where a.status<>'cancelled'
  ), cur as (select g.*, case when g.unit ~ '^[0-9a-f]{8}-' then g.unit::uuid end unit_id from public.current_gap_findings() g where g.n=1 or (g.newest=1 and not g.ok)
  ), rows_ as (
    select cur.finding_id, cur.n=1 counted, act.id action_id from cur left join act on act.finding_id=cur.finding_id and act.rn=1
    union all   -- actions whose finding was replaced by a newer assessment, or a second action for the same finding
    select act.finding_id, false, act.id from act where act.rn>1 or not exists (select 1 from cur where cur.finding_id=act.finding_id)
  ), full_ as (
    select r.counted, f.id fid, a.id aid, a.*, coalesce(a.bu,cur.unit_id) unit_id, f.status fstatus, cur.ok, cur.outcome, c.id clause_id, c.clause_number, c.classification, c.section_title, c.requirement_text, c.document_id, f.finding_summary, f.created_at fcreated,
      case when a.id is not null then case when a.status='closed' then case when a.tested then 'verified' else 'closed' end when a.sub='hod_review' then 'hod' when a.sub='compliance_review' then 'compliance'
             when a.ext='hod' then 'hod' when a.ext='compliance' then 'compliance' when a.ext='head_compliance' then 'head' when a.status='returned' then 'returned' else 'open' end
           when not cur.ok then case when f.status='to_assess' then 'not_assessed' else 'compliance' end
           when cur.outcome='not_applicable' then 'not_applicable' when cur.outcome='compliant' then 'verified' else 'compliance' end st
      from rows_ r left join act a on a.id=r.action_id left join cur on cur.finding_id=r.finding_id and a.id is not distinct from r.action_id
      left join public.gap_assessment_findings f on f.id=r.finding_id left join public.regulatory_clauses c on c.id=f.regulatory_clause_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('kind','gap','id',coalesce(q.aid,q.fid),'finding_id',q.fid,'action_id',q.aid,'clause',q.clause_number,'title',coalesce(q.action_title,q.finding_summary,q.section_title,left(q.requirement_text,90),'Gap record'),
      'text',left(q.requirement_text,400),'pd',q.document_id,'type',case when q.classification in ('S','G') then q.classification end,'bu',q.unit_id,'severity',q.severity,
      'posture',case when q.counted then case when q.ok then coalesce(q.outcome,'not_assessed') else 'not_assessed' end end,'status',q.st,'created',(coalesce(q.fcreated,q.created_at) at time zone 'Asia/Kuala_Lumpur')::date,'due',q.due,
      'level',case when q.aid is not null and q.status<>'closed' and q.due<v_today then coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
         where r.entity_type='remediation_action' and r.entity_id=q.aid and r.due_date=q.due and r.status='sent'),0) end,'extensions',coalesce(q.exts,'[]'::jsonb)) order by q.due nulls last, q.clause_number),'[]'::jsonb)
    into v_items from full_ q where not v_scoped or q.unit_id=v_unit;

  select coalesce(jsonb_agg(jsonb_build_object('kind','cet','id',t.id,'schedule_id',s.id,'title',s.control_title,'pd',c.document_id,'clause',c.clause_number,'type',case when c.classification in ('S','G') then c.classification end,'bu',s.business_unit_id,
      'severity',a.severity,'frequency',s.frequency,'retest',t.kind='retest','result',t.status,'due',t.due_date,'created',(t.created_at at time zone 'Asia/Kuala_Lumpur')::date,'decided',(t.reviewed_at at time zone 'Asia/Kuala_Lumpur')::date,
      'level',case when t.status='due' and t.due_date<v_today then coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
         where r.entity_type='cet_test' and r.entity_id=t.id and r.due_date=t.due_date and r.status='sent'),0) end) order by t.due_date),'[]'::jsonb)
    into v_tests from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id left join public.remediation_actions a on a.id=s.source_action_id
    left join public.gap_assessment_findings f on f.id=s.finding_id left join public.regulatory_clauses c on c.id=coalesce(s.regulatory_clause_id,f.regulatory_clause_id)
   where t.status<>'cancelled' and (not v_scoped or s.business_unit_id=v_unit) and t.due_date>v_today-1100;

  select coalesce(jsonb_agg(jsonb_build_object('kind','cim','id',i.id,'no',i.issue_no,'title',i.title,'pd',c.document_id,'clause',c.clause_number,'type',case when c.classification in ('S','G') then c.classification end,'bu',i.business_unit_id,'severity',i.severity,'repeat',i.is_repeat,
      'status',case i.status when 'hod_review' then 'hod' when 'compliance_review' then 'compliance' else i.status end,'due',d.due,'created',(i.created_at at time zone 'Asia/Kuala_Lumpur')::date,
      'level',case when i.status<>'closed' and d.due<v_today then coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
         where r.entity_type='control_issue' and r.entity_id=i.id and r.due_date=d.due and r.status='sent'),0) end) order by d.due nulls last),'[]'::jsonb)
    into v_issues from public.control_issues i cross join lateral (select public.control_issue_deadline(i.status,i.due_date,i.created_at) due) d
    left join public.cet_schedules s on s.id=i.schedule_id left join public.gap_assessment_findings f on f.id=s.finding_id left join public.regulatory_clauses c on c.id=coalesce(s.regulatory_clause_id,f.regulatory_clause_id)
   where not v_scoped or i.business_unit_id=v_unit;

  return jsonb_build_object('as_of',now(),'today',v_today,'regulator',(select regulators[1] from public.client_profile),'scope',case when v_scoped then 'business_unit' else 'all' end,'business_unit_id',case when v_scoped then v_unit end,
    'units',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'officer',b.accountable_officer) order by b.name),'[]'::jsonb) from public.business_units b where not v_scoped or b.id=v_unit),
    'documents',(select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'title',d.title,'code',d.document_code) order by d.title),'[]'::jsonb) from public.regulatory_documents d where not public.is_test_document(d.document_code,d.title)
       and (not v_scoped or exists (select 1 from jsonb_array_elements(v_items||v_tests||v_issues) x where x->>'pd'=d.id::text))),
    'items',v_items,'tests',v_tests,'issues',v_issues,
    'submissions',case when v_scoped then null else (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'pd',s.document_id,'title',s.title,'regulator',s.regulator,'due',s.due_date,'status',s.status,'submitted_on',s.submitted_on,'reference',s.reference) order by s.due_date),'[]'::jsonb) from public.regulator_submissions s where s.status<>'cancelled') end,
    'escalation',(select jsonb_build_object('hod',(v->>'hod_escalation_days_overdue')::int,'head',(v->>'hod_escalation_days_overdue')::int+(v->>'head_compliance_escalation_days_after_hod')::int) from (select public.get_active_setting('reminders.remediation') v) e),
    'layouts',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'view',replace(p.dashboard_key,'compliance_v2:',''),'items',p.layout,'active',p.is_default) order by p.name),'[]'::jsonb) from public.dashboard_preferences p where p.user_id=auth.uid() and p.dashboard_key like 'compliance\_v2:%'));
end $$;

-- Saved layouts belong to one person and one view. The active one opens by itself next time.
create or replace function public.save_dashboard_layout_v2(p_view text, p_name text, p_items jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_key text := 'compliance_v2:'||p_view; v_id uuid; v_name text := public.clean_text(p_name);
begin
  perform public.require_app_permission('page:home');
  if p_view is null or p_view not in ('exec','queue','audit') then raise exception 'Unknown view'; end if;
  if v_name is null or length(v_name)>60 then raise exception 'Enter a layout name of up to 60 characters'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 20
     or exists (select 1 from jsonb_array_elements(p_items) x where coalesce(x->>'id','') !~ '^[a-z]{2,20}$' or coalesce(x->>'size','') not in ('s','m','l')) then raise exception 'This layout could not be saved'; end if;
  if (select count(*) from public.dashboard_preferences where user_id=auth.uid() and dashboard_key=v_key and lower(name)<>lower(v_name))>=20 then raise exception 'You can keep up to 20 layouts for each view'; end if;
  update public.dashboard_preferences set is_default=false where user_id=auth.uid() and dashboard_key=v_key and is_default;
  insert into public.dashboard_preferences(user_id,dashboard_key,name,layout,is_default,last_saved_at)
    values (auth.uid(),v_key,v_name,(select jsonb_agg(jsonb_build_object('id',x->>'id','size',x->>'size') order by o) from jsonb_array_elements(p_items) with ordinality t(x,o)),true,now())
  on conflict (user_id,dashboard_key,lower(name)) do update set layout=excluded.layout, is_default=true, last_saved_at=now(), updated_at=now() returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $$;
create or replace function public.use_dashboard_layout_v2(p_view text, p_id uuid default null) returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_app_permission('page:home');
  update public.dashboard_preferences set is_default=false where user_id=auth.uid() and dashboard_key='compliance_v2:'||p_view and is_default;
  if p_id is not null then update public.dashboard_preferences set is_default=true where id=p_id and user_id=auth.uid() and dashboard_key='compliance_v2:'||p_view; if not found then raise exception 'Layout not found'; end if; end if;
  return jsonb_build_object('ok',true);
end $$;

-- C. Library: the records linked to each clause ---------------------------------------------------------------------
create or replace function public.get_document_links_v1(p_document_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_app_permission('page:regulatory');
  return jsonb_build_object('document_id',p_document_id,'clauses',coalesce((
    select jsonb_agg(jsonb_build_object('clause_id',c.id,
      'results',(select coalesce(jsonb_agg(jsonb_build_object('finding_id',g.finding_id,'unit',coalesce(b.name,nullif(g.unit,''),'No Business Unit'),'outcome',case when g.ok then g.outcome end,'status',f.status,
           'internal',(select jsonb_build_object('title',i.title,'section',s.section_number,'section_title',s.section_title,'page',s.page_start) from public.internal_document_sections s join public.internal_documents i on i.id=s.internal_document_id where s.id=f.internal_document_section_id),
           'control',f.existing_control,'gap',f.gap_description,
           'actions',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'title',a.action_title,'status',a.status,'severity',a.severity,'due',coalesce(a.revised_due_date,a.due_date)) order by a.created_at),'[]'::jsonb) from public.remediation_actions a where a.finding_id=g.finding_id and a.status<>'cancelled')) order by b.name),'[]'::jsonb)
         from public.current_gap_findings() g join public.gap_assessment_findings f on f.id=g.finding_id left join public.business_units b on b.id::text=g.unit where g.doc=p_document_id and g.clause=c.id and g.n=1),
      'controls',(select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'title',s.control_title,'unit',b.name,'frequency',s.frequency,'status',s.status,
           'last',(select t.status from public.cet_tests t where t.schedule_id=s.id and t.status in ('passed','failed') order by t.reviewed_at desc limit 1),'next',(select min(t.due_date) from public.cet_tests t where t.schedule_id=s.id and t.status='due'),
           'issues',(select count(*) from public.control_issues i where i.schedule_id=s.id and i.status<>'closed')) order by s.control_title),'[]'::jsonb)
         from public.cet_schedules s join public.business_units b on b.id=s.business_unit_id where coalesce(s.regulatory_clause_id,(select f.regulatory_clause_id from public.gap_assessment_findings f where f.id=s.finding_id))=c.id)))
    from public.regulatory_clauses c where c.document_id=p_document_id),'[]'::jsonb));
end $$;

-- D. Internal documents ---------------------------------------------------------------------------------------------
create or replace function public.import_internal_document_v1(p_job_id uuid, p_payload jsonb) returns jsonb language plpgsql security definer set search_path = '' as $$
declare j public.secure_upload_jobs%rowtype; r jsonb; v_id uuid; v_bu public.business_units%rowtype;
begin
  perform public.require_app_permission('internal_upload');
  select * into j from public.secure_upload_jobs where id=p_job_id and uploaded_by=auth.uid() and module_key='internal' for update;
  if not found then raise exception 'Upload not found'; end if;
  if j.status<>'uploaded' then raise exception 'This upload was already processed'; end if;
  if jsonb_typeof(p_payload->'sections') is distinct from 'array' then raise exception 'No text was found in this document'; end if;
  if jsonb_array_length(p_payload->'sections') not between 1 and 3000 or length(p_payload::text)>6000000 then raise exception 'This document is empty or too large to add in one go'; end if;
  if public.clean_text(p_payload->>'title') is null then raise exception 'Enter the document title'; end if;
  if coalesce(p_payload->>'checksum_sha256','') !~ '^[0-9a-f]{64}$' then raise exception 'The file could not be checked. Please choose it again'; end if;
  if exists (select 1 from jsonb_array_elements(p_payload->'sections') s where jsonb_typeof(s)<>'object' or public.clean_text(s->>'content') is null or length(s->>'content')>60000 or length(s->>'section_number')>60
      or coalesce(s->>'page_start','') !~ '^[1-9][0-9]{0,3}$' or coalesce(s->>'page_end','') !~ '^[1-9][0-9]{0,3}$') then raise exception 'A section could not be read correctly'; end if;
  if nullif(p_payload->>'business_unit_id','') is not null then
    select * into v_bu from public.business_units where id=(p_payload->>'business_unit_id')::uuid and is_active; if not found then raise exception 'Choose a Business Unit'; end if; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_payload->>'checksum_sha256',1));
  perform public.claim_secure_upload_job_v1(j.id, auth.uid());
  r := public.ingest_internal_document_v1(jsonb_build_object('request_id','secure-upload-'||j.id,'storage_path',j.storage_path,'file_name',j.file_name,'title',left(public.clean_text(p_payload->>'title'),300),
    'document_code',public.clean_text(p_payload->>'document_code'),'document_type',p_payload->>'document_type','version_label',public.clean_text(p_payload->>'version_label'),'owner_business_unit',v_bu.name,'checksum_sha256',p_payload->>'checksum_sha256',
    'sections',(select jsonb_agg(jsonb_build_object('section_number',btrim(s->>'section_number'),'section_title',left(public.clean_text(s->>'section_title'),300),'page_start',s->>'page_start','page_end',s->>'page_end','content',s->>'content','review_status','review_required',
        'metadata',jsonb_build_object('order',o)) order by o) from jsonb_array_elements(p_payload->'sections') with ordinality t(s,o)),
    'metadata',jsonb_build_object('extraction_reader','browser')));
  v_id := (r->>'internal_document_id')::uuid;
  if not (r->>'duplicate')::boolean then update public.internal_documents set created_by=auth.uid(), owner_business_unit_id=v_bu.id where id=v_id; end if;
  perform public.complete_secure_upload_job_v1(j.id,'completed',r,null);
  return r;
end $$;

create table if not exists public.gap_section_suggestions(
  finding_id uuid not null references public.gap_assessment_findings(id) on delete cascade,
  section_id uuid not null references public.internal_document_sections(id) on delete cascade,
  score numeric(5,4) not null, primary key (finding_id,section_id));
alter table public.gap_section_suggestions enable row level security;
revoke all on public.gap_section_suggestions from public, anon, authenticated;
create index if not exists gap_section_suggestions_section_idx on public.gap_section_suggestions(section_id);
create index if not exists internal_document_sections_document_idx on public.internal_document_sections(internal_document_id);
create index if not exists regulator_submissions_document_idx on public.regulator_submissions(document_id);

-- Shared words between a clause and a section, where rare words count more. No AI. The top three are only a place to start reading.
create or replace function public.suggest_gap_sections(p_assessment_id uuid) returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  delete from public.gap_section_suggestions s using public.gap_assessment_findings f where f.id=s.finding_id and f.assessment_id=p_assessment_id;
  with sec as (select s.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',s.section_title,s.section_title,s.content),200000)) v from public.gap_assessment_sources g join public.internal_document_sections s on s.internal_document_id=g.internal_document_id where g.assessment_id=p_assessment_id),
  cl as (select f.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',c.section_title,c.requirement_text),200000)) v from public.gap_assessment_findings f join public.regulatory_clauses c on c.id=f.regulatory_clause_id where f.assessment_id=p_assessment_id),
  sw as (select sec.id, u.lexeme w, 1+ln(greatest(1,coalesce(cardinality(u.positions),1))) tf from sec, unnest(sec.v) u where u.lexeme ~ '^[a-z]{3,}$'),
  cw as (select cl.id, u.lexeme w, 1+ln(greatest(1,coalesce(cardinality(u.positions),1))) tf from cl, unnest(cl.v) u where u.lexeme ~ '^[a-z]{3,}$'),
  tot as (select greatest(1,count(*)) n from sec), df as (select w, count(*) d from sw group by w),
  idf as (select a.w, ln((tot.n+1.0)/(coalesce(df.d,0)+0.5)) k from (select w from cw union select w from sw) a left join df on df.w=a.w cross join tot),
  sn as (select sw.id, sqrt(sum((sw.tf*idf.k)^2)) len from sw join idf using (w) group by sw.id), cn as (select cw.id, sqrt(sum((cw.tf*idf.k)^2)) len from cw join idf using (w) group by cw.id),
  hit as (select cw.id fid, sw.id sid, sum(cw.tf*sw.tf*idf.k^2) dot, count(*) shared from cw join sw using (w) join idf using (w) group by cw.id, sw.id),
  ranked as (select hit.fid, hit.sid, hit.dot/nullif(cn.len*sn.len,0) score, row_number() over (partition by hit.fid order by hit.dot/nullif(cn.len*sn.len,0) desc nulls last, hit.sid) r from hit join cn on cn.id=hit.fid join sn on sn.id=hit.sid where hit.shared>=2)
  insert into public.gap_section_suggestions(finding_id,section_id,score) select fid, sid, least(1,round(score::numeric,4)) from ranked where r<=3 and score>=0.2;
  select count(distinct s.finding_id) into n from public.gap_section_suggestions s join public.gap_assessment_findings f on f.id=s.finding_id where f.assessment_id=p_assessment_id;
  return n;
end $$;
revoke all on function public.suggest_gap_sections(uuid) from public, anon, authenticated, service_role;

drop function if exists public.create_manual_gap_assessment_v1(uuid,uuid,text,text);
create or replace function public.create_manual_gap_assessment_v1(p_document_id uuid, p_business_unit_id uuid, p_title text, p_scope text default null, p_internal_document_ids uuid[] default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare d public.regulatory_documents%rowtype; v_bu text; v_id uuid; n int; m int := 0;
begin
  perform public.require_app_permission('internal_upload');
  select * into d from public.regulatory_documents where id=p_document_id for update;
  if not found then raise exception 'Document not found'; end if;
  select name into v_bu from public.business_units where id=p_business_unit_id and is_active;
  if v_bu is null then raise exception 'Choose a Business Unit'; end if;
  if public.clean_text(p_title) is null then raise exception 'Enter a title'; end if;
  if cardinality(p_internal_document_ids)>20 or exists (select 1 from unnest(p_internal_document_ids) x where not exists (select 1 from public.internal_documents i where i.id=x and i.status='active')) then raise exception 'Internal document not found'; end if;
  if exists (select 1 from public.gap_assessments where regulatory_document_id=d.id and business_unit_id=p_business_unit_id and metadata->>'method'='manual' and status not in ('approved','closed','cancelled')) then
    raise exception 'An assessment of this document for this Business Unit is still open'; end if;
  insert into public.gap_assessments(title,regulatory_document_id,regulatory_document_version_id,scope,business_unit,business_unit_id,status,started_at,created_by,metadata)
    values (left(public.clean_text(p_title),200),d.id,(select id from public.regulatory_document_versions where document_id=d.id and is_current order by created_at desc limit 1),public.clean_text(p_scope),v_bu,p_business_unit_id,'in_progress',now(),auth.uid(),'{"method":"manual"}') returning id into v_id;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,status) select v_id,c.id,'to_assess' from public.regulatory_clauses c
    where c.document_id=d.id and c.review_status='confirmed' and c.applicability_status in ('applicable','partially_applicable');
  get diagnostics n = row_count;
  if n=0 then raise exception 'Confirm the clauses that apply in the Regulatory Library first'; end if;
  if cardinality(p_internal_document_ids)>0 then
    insert into public.gap_assessment_sources(assessment_id,internal_document_id) select distinct v_id, x from unnest(p_internal_document_ids) x;
    m := public.suggest_gap_sections(v_id);
  end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state) values (auth.uid(),'user','gap_assessment_started','gap_assessment',v_id::text,'compliance_gap_assessment',
    jsonb_build_object('clauses',n,'business_unit',v_bu,'method','manual','internal_documents',coalesce(to_jsonb(p_internal_document_ids),'[]'::jsonb),'clauses_with_suggestion',m));
  return jsonb_build_object('ok',true,'assessment_id',v_id,'clauses',n,'suggested',m);
end $$;

-- An internal document can also be added to an assessment that is already open.
create or replace function public.add_gap_assessment_source_v1(p_assessment_id uuid, p_internal_document_id uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare g public.gap_assessments%rowtype; m int;
begin
  perform public.require_app_permission('internal_upload');
  select * into g from public.gap_assessments where id=p_assessment_id for update;
  if not found then raise exception 'Assessment not found'; end if;
  if g.metadata->>'method' is distinct from 'manual' or g.status in ('approved','closed','cancelled') then raise exception 'This assessment is no longer open'; end if;
  if not exists (select 1 from public.internal_documents where id=p_internal_document_id and status='active') then raise exception 'Internal document not found'; end if;
  if (select count(*) from public.gap_assessment_sources where assessment_id=g.id)>=20 then raise exception 'An assessment can use up to 20 internal documents'; end if;
  insert into public.gap_assessment_sources(assessment_id,internal_document_id) values (g.id,p_internal_document_id) on conflict do nothing;
  m := public.suggest_gap_sections(g.id);
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state) values (auth.uid(),'user','gap_assessment_document_added','gap_assessment',g.id::text,'compliance_gap_assessment',jsonb_build_object('internal_document_id',p_internal_document_id,'clauses_with_suggestion',m));
  return jsonb_build_object('ok',true,'assessment_id',g.id,'suggested',m);
end $$;

drop function if exists public.record_gap_assessment_v1(uuid,text,text,text,text);
create or replace function public.record_gap_assessment_v1(p_finding_id uuid, p_outcome text, p_existing_control text, p_gap_description text, p_rationale text, p_section_id uuid default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare f public.gap_assessment_findings%rowtype;
begin
  perform public.require_app_permission('internal_upload');
  select * into f from public.gap_assessment_findings where id=p_finding_id for update;
  if not found then raise exception 'Gap finding not found'; end if;
  if not exists (select 1 from public.gap_assessments where id=f.assessment_id and metadata->>'method'='manual') then raise exception 'This finding was prepared by AI. Record the Compliance decision instead'; end if;
  if f.status not in ('to_assess','pending_review') then raise exception 'This decision is already confirmed. Reopen it with a reason first.'; end if;
  if p_outcome is null or p_outcome not in ('compliant','partially_compliant','non_compliant','not_applicable') then raise exception 'Choose a result'; end if;
  if p_outcome in ('compliant','partially_compliant') and public.clean_text(p_existing_control) is null then raise exception 'Describe the control that is in place'; end if;
  if p_outcome in ('partially_compliant','non_compliant') and public.clean_text(p_gap_description) is null then raise exception 'Describe the gap'; end if;
  perform public.require_comment(p_rationale,'explain the result');
  if p_section_id is not null and not exists (select 1 from public.internal_document_sections s join public.gap_assessment_sources g on g.internal_document_id=s.internal_document_id where s.id=p_section_id and g.assessment_id=f.assessment_id) then
    raise exception 'This section is not part of the assessment'; end if;
  update public.gap_assessment_findings set assessor_outcome=p_outcome, assessed_by=auth.uid(), assessed_at=now(), existing_control=public.clean_text(p_existing_control), internal_document_section_id=p_section_id,
    gap_description=case when p_outcome in ('partially_compliant','non_compliant') then public.clean_text(p_gap_description) end, assessor_rationale=public.clean_text(p_rationale),
    finding_summary=case when p_outcome in ('partially_compliant','non_compliant') then left(public.clean_text(p_gap_description),160) end, status='pending_review', updated_at=now() where id=f.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata) values (auth.uid(),'user','gap_finding_assessed','gap_assessment_finding',f.id::text,'compliance_gap_assessment',
    jsonb_build_object('status',f.status,'outcome',f.assessor_outcome,'internal_section',f.internal_document_section_id),jsonb_build_object('status','pending_review','outcome',p_outcome,'internal_section',p_section_id),jsonb_build_object('comment',public.clean_text(p_rationale)));
  return jsonb_build_object('ok',true,'finding_id',f.id,'status','pending_review');
end $$;

do $$ declare d text := pg_get_functiondef('public.get_gap_assessment_workspace_v2(uuid)'::regprocedure); begin
  if d not like '%internal_library%' then
    if position('    ''ready_documents'', coalesce((' in d)=0 then raise exception 'get_gap_assessment_workspace_v2 is not the version this migration expects'; end if;
    execute replace(d,'    ''ready_documents'', coalesce((','    ''internal_library'', coalesce((select jsonb_agg(jsonb_build_object(''id'',i.id,''title'',i.title,''document_code'',i.document_code,''document_type'',i.document_type,''version_label'',i.version_label,''storage_path'',i.storage_path,
        ''sections'',(select count(*) from public.internal_document_sections s where s.internal_document_id=i.id)) order by i.title) from public.internal_documents i where i.status=''active''), ''[]''::jsonb),
    ''internal_sections'', coalesce((select jsonb_agg(jsonb_build_object(''id'',s.id,''document_id'',i.id,''document_title'',i.title,''number'',s.section_number,''title'',s.section_title,''page'',s.page_start,''content'',left(s.content,6000)) order by i.title, coalesce((s.metadata->>''order'')::int,0), s.page_start)
      from public.gap_assessment_sources gs join public.internal_documents i on i.id = gs.internal_document_id join public.internal_document_sections s on s.internal_document_id = i.id where gs.assessment_id = v_selected), ''[]''::jsonb),
    ''suggestions'', coalesce((select jsonb_agg(jsonb_build_object(''finding_id'',x.finding_id,''section_id'',x.section_id,''score'',x.score) order by x.score desc)
      from public.gap_section_suggestions x join public.gap_assessment_findings f on f.id = x.finding_id where f.assessment_id = v_selected), ''[]''::jsonb),
    ''ready_documents'', coalesce((');
  end if;
end $$;

create or replace function public.can_read_evidence_file(p_path text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles r
     where r.user_id = auth.uid() and r.is_active and r.role in ('head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker')
       and (exists (select 1 from public.workflow_files f where f.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or f.business_unit_id = r.business_unit_id))
         or exists (select 1 from public.evidence_items e join public.remediation_actions a on a.id = e.action_id where e.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or a.owner_business_unit_id = r.business_unit_id))))
    or (exists (select 1 from public.regulatory_documents d where d.storage_path = p_path) and public.user_has_app_permission(auth.uid(),'page:regulatory'))
    or (exists (select 1 from public.internal_documents d where d.storage_path = p_path) and public.user_has_app_permission(auth.uid(),'page:gap'))
$$;

do $$ declare f text; begin
  foreach f in array array['set_accountable_officer_v1(uuid,text)','add_regulator_submission_v1(text,text,date,uuid)','close_regulator_submission_v1(uuid,text,date,text)','get_dashboard_records_v1()','save_dashboard_layout_v2(text,text,jsonb)','use_dashboard_layout_v2(text,uuid)',
    'get_document_links_v1(uuid)','import_internal_document_v1(uuid,jsonb)','create_manual_gap_assessment_v1(uuid,uuid,text,text,uuid[])','add_gap_assessment_source_v1(uuid,uuid)','record_gap_assessment_v1(uuid,text,text,text,text,uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated, service_role',f); execute format('grant execute on function public.%s to authenticated',f);
  end loop; end $$;

notify pgrst, 'reload schema';
commit;
