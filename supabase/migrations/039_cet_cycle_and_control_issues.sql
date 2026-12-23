-- 039 — CET cycle and Control Issues, flow v8 steps 10–20 (DEC-007, DEC-009, DEC-011, DEC-024, DEC-025).
--   * BU sends CET evidence (PDF) straight to Compliance. Pass = next cycle. Fail = a Control Issue is created at once.
--   * Control Issue: BU root cause and plan -> fix with PDF -> HOD check -> Compliance closes -> retest -> normal cycle.
--   * Retiring a CET needs a request by Compliance and approval by a different Head of Compliance.
-- Not here yet: reminders and escalation for CET and issues (next slice), and issues verified by Risk, which need a Risk role.
begin;

create table if not exists public.control_issues (
  id uuid primary key default gen_random_uuid(),
  issue_no bigint generated always as identity unique,
  title text not null,
  tags text[] not null check (cardinality(tags) > 0 and tags <@ array['Regulatory','Shariah non-compliance','Loss event','KRI breach','CET fail','Audit finding',
    'Self-identified','Incident','Outsourcing','Customer complaint','Customer information breach']),
  severity text not null check (severity in ('low','medium','high','critical')),
  is_repeat boolean not null default false,
  business_unit_id uuid not null references public.business_units(id),
  schedule_id uuid references public.cet_schedules(id),
  source_test_id uuid unique references public.cet_tests(id),
  fail_comment text,
  status text not null default 'awaiting_bu' check (status in ('awaiting_bu','open','hod_review','compliance_review','closed')),
  root_cause text,
  corrective_action text,
  due_date date,
  fix_note text,
  file_id uuid references public.workflow_files(id),
  submitted_by uuid,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  opened_by uuid,
  opened_at timestamptz,
  closed_by uuid,
  closed_at timestamptz,
  updated_at timestamptz not null default now(),
  check (closed_by is null or closed_by <> submitted_by)
);
create index if not exists control_issues_bu_idx on public.control_issues(business_unit_id, status);
create index if not exists control_issues_schedule_idx on public.control_issues(schedule_id);
alter table public.control_issues enable row level security;
revoke all on table public.control_issues from public, anon, authenticated, service_role;

insert into public.role_permissions(role, permission) values
  ('head_compliance','cet_retire_approve'),
  ('bu_maker','page:cet'),('bu_head','page:cet'),
  ('bu_maker','page:issues'),('bu_head','page:issues'),('compliance_executive','page:issues'),('compliance_manager','page:issues'),('head_compliance','page:issues')
on conflict do nothing;

create or replace function public.issue_ref(p_no bigint) returns text language sql immutable set search_path = '' as $$ select 'CIM-'||lpad(p_no::text,greatest(4,length(p_no::text)),'0') $$;

-- 1. CET cycle -------------------------------------------------------------------------------------
create or replace function public.add_cet_test(p_schedule uuid, p_kind text, p_due date)
returns uuid language sql security definer set search_path = '' as $$
  insert into public.cet_tests(schedule_id,test_no,kind,due_date)
  select p_schedule, coalesce(max(t.test_no),0)+1, p_kind, p_due from public.cet_tests t where t.schedule_id=p_schedule returning id
$$;

create or replace function public.submit_cet_evidence_v1(p_test_id uuid, p_note text, p_file jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare t public.cet_tests%rowtype; s public.cet_schedules%rowtype; v_file uuid;
begin
  perform public.require_app_permission('evidence_upload');
  select c.* into s from public.cet_schedules c join public.cet_tests x on x.schedule_id=c.id where x.id=p_test_id for update of c;
  if not found then raise exception 'CET test not found'; end if;
  select * into t from public.cet_tests where id=p_test_id for update;
  perform public.require_bu_member(s.business_unit_id);
  if t.status <> 'due' then raise exception 'This CET test is not waiting for evidence'; end if;
  -- Otherwise several future cycles could be passed on the same day.
  if t.kind = 'cycle' and t.due_date > public.malaysia_today()+30 then
    raise exception 'Evidence can be sent from % (30 days before the due date)', to_char(t.due_date-30,'DD Mon YYYY'); end if;
  if public.clean_text(p_note) is null then raise exception 'A note is required'; end if;
  v_file := public.accept_workflow_file(p_file,'cet_test',t.id,s.business_unit_id);
  update public.cet_tests set status='submitted', note=public.clean_text(p_note), file_id=v_file, submitted_by=auth.uid(), submitted_at=now() where id=t.id;
  perform public.workflow_log('cet_test',t.id,'bu','submitted',p_note,jsonb_build_object('schedule_id',s.id,'due_date',t.due_date));
  return jsonb_build_object('ok',true,'test_id',t.id,'status','submitted');
end $$;

create or replace function public.review_cet_test_v1(p_test_id uuid, p_decision text, p_comment text default null, p_severity text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare t public.cet_tests%rowtype; s public.cet_schedules%rowtype; v text := lower(trim(p_decision)); v_sev text := lower(trim(p_severity)); v_due date; v_next uuid; v_issue public.control_issues%rowtype;
begin
  perform public.require_app_permission('cet_review');
  select c.* into s from public.cet_schedules c join public.cet_tests x on x.schedule_id=c.id where x.id=p_test_id for update of c;
  if not found then raise exception 'CET test not found'; end if;
  select * into t from public.cet_tests where id=p_test_id for update;
  if t.status <> 'submitted' then raise exception 'This CET test is not waiting for review'; end if;
  if v is null or v not in ('pass','fail','return') then raise exception 'Decision must be pass or fail'; end if;
  if auth.uid() = t.submitted_by then raise exception 'Segregation of duties: you cannot review your own evidence' using errcode='check_violation'; end if;
  if v = 'return' then   -- only for a file that has disappeared; otherwise a test is passed or failed
    if exists (select 1 from public.workflow_files f join storage.objects o on o.bucket_id='noventra-compliance-files' and o.name=f.storage_path where f.id=t.file_id) then
      raise exception 'The evidence file is available, so choose pass or fail'; end if;
    update public.cet_tests set status='due', note=null, file_id=null, submitted_by=null, submitted_at=null where id=t.id;
    perform public.workflow_log('cet_test',t.id,'compliance','returned',coalesce(public.clean_text(p_comment),'The evidence file is missing'),jsonb_build_object('schedule_id',s.id,'file_id',t.file_id));
    return jsonb_build_object('ok',true,'test_id',t.id,'result','returned');
  end if;
  if v = 'pass' then perform public.require_file(t.file_id);
  else
    perform public.require_comment(p_comment,'fail a CET');
    if v_sev is null or v_sev not in ('low','medium','high','critical') then raise exception 'Choose the severity of the control issue: low, medium, high or critical'; end if;
  end if;
  update public.cet_tests set status=case v when 'pass' then 'passed' else 'failed' end, reviewed_by=auth.uid(), reviewed_at=now(), review_comment=public.clean_text(p_comment) where id=t.id;
  if v = 'pass' and s.status <> 'retired' then
    -- Counted from the first due date, so late tests, retests and short months never move the calendar.
    select max(c.due_date) into v_due from public.cet_tests c where c.schedule_id=s.id and c.kind='cycle';
    select (s.anchor_date + n * public.cet_interval(s.frequency))::date into v_due from generate_series(-400,1200) n   -- the first due date may still lie ahead after a frequency change
      where (s.anchor_date + n * public.cet_interval(s.frequency))::date > greatest(public.malaysia_today(), v_due) order by n limit 1;
    v_next := public.add_cet_test(s.id,'cycle',v_due);
  elsif v = 'fail' then
    insert into public.control_issues(title,tags,severity,is_repeat,business_unit_id,schedule_id,source_test_id,fail_comment,created_by)
    values (s.control_title,array['Regulatory','CET fail'],v_sev,exists (select 1 from public.control_issues i where i.schedule_id=s.id),s.business_unit_id,s.id,t.id,public.clean_text(p_comment),auth.uid())
    returning * into v_issue;
    perform public.workflow_log('control_issue',v_issue.id,'system','created',p_comment,jsonb_build_object('test_id',t.id,'schedule_id',s.id,'severity',v_sev));
  end if;
  perform public.workflow_log('cet_test',t.id,'compliance',v,p_comment,jsonb_build_object('schedule_id',s.id,'next_test_id',v_next,'issue_id',v_issue.id));
  return jsonb_build_object('ok',true,'test_id',t.id,'result',v,'next_test_id',v_next,'next_due_date',case when v_next is not null then v_due end,
    'issue_id',v_issue.id,'issue_ref',public.issue_ref(v_issue.issue_no));
end $$;

create or replace function public.set_cet_frequency_v1(p_schedule_id uuid, p_frequency text, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.cet_schedules%rowtype; v text := lower(trim(p_frequency)); v_due date;
begin
  perform public.require_app_permission('closure_verify');
  select * into s from public.cet_schedules where id=p_schedule_id for update;
  if not found then raise exception 'CET schedule not found'; end if;
  if s.status = 'retired' then raise exception 'This CET is retired'; end if;
  if v is null or v not in ('monthly','quarterly','half_yearly','yearly') then raise exception 'Choose a CET frequency: monthly, quarterly, half_yearly or yearly'; end if;
  if v = s.frequency then raise exception 'The CET already has this frequency'; end if;
  perform public.require_comment(p_reason,'change the frequency');
  update public.cet_schedules set frequency=v where id=s.id;
  -- Testing more often starts now: the waiting test moves to the next date on the new calendar, with at least 14 days' notice.
  update public.cet_tests t set due_date = x.d from (
      select min((s.anchor_date + n * public.cet_interval(v))::date) d from generate_series(-400,1200) n
       where (s.anchor_date + n * public.cet_interval(v))::date >= public.malaysia_today()+14
         and (s.anchor_date + n * public.cet_interval(v))::date > coalesce((select max(p.due_date) from public.cet_tests p where p.schedule_id=s.id and p.kind='cycle' and p.status<>'due'),'-infinity')) x
   where t.schedule_id=s.id and t.kind='cycle' and t.status='due' and x.d < t.due_date returning t.due_date into v_due;
  perform public.workflow_log('cet_schedule',s.id,'compliance','frequency_changed',p_reason,jsonb_build_object('from',s.frequency,'to',v,'due_date_moved_to',v_due));
  return jsonb_build_object('ok',true,'schedule_id',s.id,'frequency',v,'due_date_moved_to',v_due);
end $$;

create or replace function public.request_cet_retirement_v1(p_schedule_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.cet_schedules%rowtype;
begin
  perform public.require_app_permission('cet_complete');
  select * into s from public.cet_schedules where id=p_schedule_id for update;
  if not found then raise exception 'CET schedule not found'; end if;
  if s.status <> 'active' then raise exception 'This CET is already retired or waiting for approval'; end if;
  perform public.require_comment(p_reason,'retire a CET');
  update public.cet_schedules set status='retirement_requested', retirement_reason=public.clean_text(p_reason), retirement_requested_by=auth.uid() where id=s.id;
  perform public.workflow_log('cet_schedule',s.id,'compliance','retirement_requested',p_reason);
  return jsonb_build_object('ok',true,'schedule_id',s.id,'status','retirement_requested');
end $$;

create or replace function public.review_cet_retirement_v1(p_schedule_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.cet_schedules%rowtype; t public.cet_tests%rowtype; v text := lower(trim(p_decision));
begin
  perform public.require_app_permission('cet_retire_approve');
  select * into s from public.cet_schedules where id=p_schedule_id for update;
  if not found then raise exception 'CET schedule not found'; end if;
  if s.status <> 'retirement_requested' then raise exception 'No retirement request is waiting'; end if;
  if v is null or v not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
  if auth.uid() = s.retirement_requested_by then raise exception 'Segregation of duties: you cannot approve your own request' using errcode='check_violation'; end if;
  if v = 'rejected' then
    perform public.require_comment(p_comment,'reject a retirement');
    update public.cet_schedules set status='active', retirement_reason=null, retirement_requested_by=null where id=s.id;
  else
    if exists (select 1 from public.control_issues i where i.schedule_id=s.id and i.status<>'closed') then raise exception 'Close the open control issue before retiring this CET'; end if;
    update public.cet_schedules set status='retired', retired_by=auth.uid(), retired_at=now() where id=s.id;
    for t in update public.cet_tests set status='cancelled' where schedule_id=s.id and status in ('due','submitted') returning * loop
      perform public.workflow_log('cet_test',t.id,'head_compliance','cancelled','CET retired',jsonb_build_object('schedule_id',s.id,'due_date',t.due_date));
    end loop;
  end if;
  perform public.workflow_log('cet_schedule',s.id,'head_compliance','retirement_'||v,p_comment);
  return jsonb_build_object('ok',true,'schedule_id',s.id,'status',case v when 'approved' then 'retired' else 'active' end);
end $$;

-- A request can be withdrawn, for example when the only Head of Compliance raised it and so cannot approve it.
create or replace function public.withdraw_cet_retirement_v1(p_schedule_id uuid, p_comment text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.cet_schedules%rowtype;
begin
  perform public.require_app_permission('cet_complete');
  select * into s from public.cet_schedules where id=p_schedule_id for update;
  if not found then raise exception 'CET schedule not found'; end if;
  if s.status <> 'retirement_requested' then raise exception 'No retirement request is waiting'; end if;
  perform public.require_comment(p_comment,'withdraw a request');
  update public.cet_schedules set status='active', retirement_reason=null, retirement_requested_by=null where id=s.id;
  perform public.workflow_log('cet_schedule',s.id,'compliance','retirement_withdrawn',p_comment);
  return jsonb_build_object('ok',true,'schedule_id',s.id,'status','active');
end $$;

-- 2. Control Issues -------------------------------------------------------------------------------------
create or replace function public.open_control_issue_v1(p_issue_id uuid, p_root_cause text, p_corrective_action text, p_due_date date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.control_issues%rowtype;
begin
  perform public.require_app_permission('evidence_upload');
  select * into i from public.control_issues where id=p_issue_id for update;
  if not found then raise exception 'Control issue not found'; end if;
  perform public.require_bu_member(i.business_unit_id);
  if i.status not in ('awaiting_bu','open') then raise exception 'The plan cannot be changed while the fix is under review or closed'; end if;
  if public.clean_text(p_root_cause) is null then raise exception 'Root cause is required'; end if;
  if public.clean_text(p_corrective_action) is null then raise exception 'Corrective and preventive action is required'; end if;
  perform public.require_date(p_due_date, public.malaysia_today(), public.malaysia_today()+730, 'The target date');
  update public.control_issues set status='open', root_cause=public.clean_text(p_root_cause), corrective_action=public.clean_text(p_corrective_action), due_date=p_due_date, opened_by=case when i.root_cause=public.clean_text(p_root_cause) and i.corrective_action=public.clean_text(p_corrective_action) then i.opened_by else auth.uid() end, opened_at=coalesce(opened_at,now()), updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'bu',case when i.status='open' then 'plan_changed' else 'opened' end,p_root_cause,jsonb_build_object('due_date',p_due_date,'previous_due_date',i.due_date,'corrective_action',public.clean_text(p_corrective_action)));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status','open');
end $$;

create or replace function public.submit_control_issue_fix_v1(p_issue_id uuid, p_note text, p_file jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.control_issues%rowtype; v_file uuid;
begin
  perform public.require_app_permission('evidence_upload');
  select * into i from public.control_issues where id=p_issue_id for update;
  if not found then raise exception 'Control issue not found'; end if;
  perform public.require_bu_member(i.business_unit_id);
  if i.status <> 'open' then raise exception 'This control issue is not waiting for a fix'; end if;
  if public.clean_text(p_note) is null then raise exception 'A note is required'; end if;
  v_file := public.accept_workflow_file(p_file,'control_issue',i.id,i.business_unit_id);
  update public.control_issues set status='hod_review', fix_note=public.clean_text(p_note), file_id=v_file, submitted_by=auth.uid(), updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'bu','fix_submitted',p_note,jsonb_build_object('file_id',v_file));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status','hod_review');
end $$;

create or replace function public.review_control_issue_hod_v1(p_issue_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision));
begin
  perform public.require_app_permission('hod_verify');
  select * into i from public.control_issues where id=p_issue_id for update;
  if not found then raise exception 'Control issue not found'; end if;
  if i.status <> 'hod_review' then raise exception 'This control issue is not waiting for the HOD'; end if;
  perform public.require_hod_check(i.business_unit_id, i.submitted_by, i.opened_by);
  if v is null or v not in ('verified','returned') then raise exception 'Decision must be verified or returned'; end if;
  if v = 'returned' then perform public.require_comment(p_comment,'return a fix'); else perform public.require_file(i.file_id); end if;
  update public.control_issues set status=case v when 'verified' then 'compliance_review' else 'open' end, updated_at=now() where id=i.id;
  perform public.workflow_log('control_issue',i.id,'hod',v,p_comment,jsonb_build_object('file_id',i.file_id));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'verified' then 'compliance_review' else 'open' end);
end $$;

create or replace function public.review_control_issue_compliance_v1(p_issue_id uuid, p_decision text, p_comment text default null, p_retest_due date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision)); v_due date := coalesce(p_retest_due, public.malaysia_today()+14); v_test uuid;
begin
  perform public.require_app_permission('closure_verify');
  select * into i from public.control_issues where id=p_issue_id for update;
  if not found then raise exception 'Control issue not found'; end if;
  if i.status <> 'compliance_review' then raise exception 'This control issue is not waiting for Compliance'; end if;
  if v is null or v not in ('closed','rejected') then raise exception 'Decision must be closed or rejected'; end if;
  if auth.uid() = i.submitted_by or auth.uid() = i.opened_by or exists (select 1 from public.workflow_decisions d where d.entity_type='control_issue' and d.entity_id=i.id and d.step='hod'
       and d.actor_user_id=auth.uid() and d.metadata->>'file_id' = i.file_id::text) then
    raise exception 'Segregation of duties: you already acted on this fix' using errcode='check_violation';
  end if;
  if v = 'rejected' then
    perform public.require_comment(p_comment,'reject a fix');
    update public.control_issues set status='open', updated_at=now() where id=i.id;
  else
    perform public.require_file(i.file_id);
    perform public.require_date(v_due, public.malaysia_today(), public.malaysia_today()+90, 'The retest date');
    update public.control_issues set status='closed', closed_by=auth.uid(), closed_at=now(), updated_at=now() where id=i.id;
    if i.schedule_id is not null then v_test := public.add_cet_test(i.schedule_id,'retest',v_due); end if;
  end if;
  perform public.workflow_log('control_issue',i.id,'compliance',v,p_comment,jsonb_build_object('file_id',i.file_id,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'closed' then 'closed' else 'open' end,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end);
end $$;

-- 3. Read models ---------------------------------------------------------------------------------------------
create or replace function public.get_cet_cycle_workspace_v1()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_role text; v_bu uuid; v_scoped boolean; v_me uuid := auth.uid();
begin
  perform public.require_app_permission('page:cet');
  v_role := public.current_app_role(); v_bu := public.current_app_bu(); v_scoped := v_role in ('bu_head','bu_maker');
  return jsonb_build_object(
    'counts',(select jsonb_build_object('active',count(distinct s.id) filter (where s.status<>'retired'),
        'due_30_days',count(*) filter (where t.status='due' and t.due_date between public.malaysia_today() and public.malaysia_today()+30),
        'overdue',count(*) filter (where t.status='due' and t.due_date<public.malaysia_today()),
        'awaiting_review',count(*) filter (where t.status='submitted'))
      from public.cet_schedules s left join public.cet_tests t on t.schedule_id=s.id and t.status in ('due','submitted') where not v_scoped or s.business_unit_id=v_bu),
    'schedules',coalesce((select jsonb_agg(q.j order by q.retired,q.due nulls last,q.id) from (
      select s.id, s.status='retired' retired, cur.due_date due, jsonb_build_object('schedule_id',s.id,'control_title',s.control_title,'business_unit',b.name,'frequency',s.frequency,'status',s.status,
        'clause_number',c.clause_number,'classification',c.classification,'document_title',d.title,'document_code',d.document_code,'retirement_reason',s.retirement_reason,
        'current_test_id',cur.id,'due_date',cur.due_date,'kind',cur.kind,'test_status',cur.status,
        'days_overdue',case when cur.status='due' then greatest(0,public.malaysia_today()-cur.due_date) else 0 end,
        'open_issue_id',iss.id,'open_issue_ref',public.issue_ref(iss.issue_no),
        'trail',public.workflow_trail('cet_schedule',s.id),
        'tests',(select coalesce(jsonb_agg(jsonb_build_object('test_id',t.id,'test_no',t.test_no,'kind',t.kind,'due_date',t.due_date,'status',t.status,'note',t.note,
            'review_comment',t.review_comment,'file',public.workflow_file_json(t.file_id),'trail',public.workflow_trail('cet_test',t.id)) order by t.test_no desc),'[]'::jsonb)
            from (select * from public.cet_tests x where x.schedule_id=s.id order by x.test_no desc limit 12) t),
        'available_actions',(select coalesce(jsonb_agg(n),'[]'::jsonb) from (
            select 'submit_evidence' n where v_scoped and cur.status='due' and (cur.kind='retest' or cur.due_date<=public.malaysia_today()+30)
            union all select 'review_test' where cur.status='submitted' and v_role in ('compliance_executive','compliance_manager','head_compliance') and cur.submitted_by<>v_me
            union all select 'set_frequency' where s.status<>'retired' and v_role in ('compliance_manager','head_compliance')
            union all select 'request_retirement' where s.status='active' and v_role in ('compliance_manager','head_compliance')
            union all select 'withdraw_retirement' where s.status='retirement_requested' and v_role in ('compliance_manager','head_compliance')
            union all select 'review_retirement' where s.status='retirement_requested' and v_role='head_compliance' and s.retirement_requested_by<>v_me) a)) j
      from public.cet_schedules s join public.business_units b on b.id=s.business_unit_id
      left join public.regulatory_clauses c on c.id=s.regulatory_clause_id left join public.regulatory_documents d on d.id=c.document_id
      left join public.cet_tests cur on cur.schedule_id=s.id and cur.status in ('due','submitted')
      left join lateral (select i.id,i.issue_no from public.control_issues i where i.schedule_id=s.id and i.status<>'closed' order by i.issue_no desc limit 1) iss on true
      where not v_scoped or s.business_unit_id=v_bu order by s.status='retired', cur.due_date nulls last, s.id limit 200) q),'[]'::jsonb));
end $$;

create or replace function public.get_control_issues_v1()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_role text; v_bu uuid; v_scoped boolean; v_me uuid := auth.uid();
begin
  perform public.require_app_permission('page:issues');
  v_role := public.current_app_role(); v_bu := public.current_app_bu(); v_scoped := v_role in ('bu_head','bu_maker');
  return jsonb_build_object(
    'counts',(select jsonb_build_object('open',count(*) filter (where i.status<>'closed'),'awaiting_bu',count(*) filter (where i.status in ('awaiting_bu','open')),
        'awaiting_hod',count(*) filter (where i.status='hod_review'),'awaiting_compliance',count(*) filter (where i.status='compliance_review'),
        'overdue',count(*) filter (where i.status<>'closed' and i.due_date<public.malaysia_today()),'closed',count(*) filter (where i.status='closed'))
      from public.control_issues i where not v_scoped or i.business_unit_id=v_bu),
    'issues',coalesce((select jsonb_agg(q.j order by q.done,q.issue_no desc) from (
      select i.issue_no, i.status='closed' done, jsonb_build_object('issue_id',i.id,'issue_ref',public.issue_ref(i.issue_no),'title',i.title,'tags',to_jsonb(i.tags),'severity',i.severity,'is_repeat',i.is_repeat,
        'business_unit',b.name,'status',i.status,'clause_number',c.clause_number,'document_title',d.title,'fail_comment',i.fail_comment,'root_cause',i.root_cause,
        'corrective_action',i.corrective_action,'due_date',i.due_date,'days_overdue',case when i.status='closed' then 0 else greatest(0,public.malaysia_today()-i.due_date) end,
        'fix_note',i.fix_note,'file',public.workflow_file_json(i.file_id),'schedule_id',i.schedule_id,'source_test_id',i.source_test_id,'created_at',i.created_at,'closed_at',i.closed_at,
        'waiting_for',case i.status when 'hod_review' then 'HOD' when 'compliance_review' then 'Compliance' when 'closed' then null else 'BU owner' end,
        'trail',public.workflow_trail('control_issue',i.id),
        'available_actions',(select coalesce(jsonb_agg(n),'[]'::jsonb) from (
            select 'open_issue' n where v_scoped and i.status='awaiting_bu'
            union all select 'change_plan' where v_scoped and i.status='open'
            union all select 'submit_fix' where v_scoped and i.status='open'
            union all select 'hod_review' where i.status='hod_review' and public.can_hod_check(i.business_unit_id,i.submitted_by,i.opened_by)
            union all select 'compliance_review' where i.status='compliance_review' and v_role in ('compliance_manager','head_compliance') and i.submitted_by<>v_me and i.opened_by is distinct from v_me and not exists (select 1 from public.workflow_decisions w
               where w.entity_type='control_issue' and w.entity_id=i.id and w.step='hod' and w.actor_user_id=v_me and w.metadata->>'file_id'=i.file_id::text)) a)) j
      from public.control_issues i join public.business_units b on b.id=i.business_unit_id
      left join public.cet_schedules s on s.id=i.schedule_id left join public.regulatory_clauses c on c.id=s.regulatory_clause_id left join public.regulatory_documents d on d.id=c.document_id
      where not v_scoped or i.business_unit_id=v_bu order by i.status='closed', i.issue_no desc limit 200) q),'[]'::jsonb));
end $$;

revoke all on function public.issue_ref(bigint), public.add_cet_test(uuid,text,date), public.submit_cet_evidence_v1(uuid,text,jsonb), public.review_cet_test_v1(uuid,text,text,text),
  public.set_cet_frequency_v1(uuid,text,text), public.request_cet_retirement_v1(uuid,text), public.review_cet_retirement_v1(uuid,text,text), public.withdraw_cet_retirement_v1(uuid,text),
  public.open_control_issue_v1(uuid,text,text,date), public.submit_control_issue_fix_v1(uuid,text,jsonb), public.review_control_issue_hod_v1(uuid,text,text),
  public.review_control_issue_compliance_v1(uuid,text,text,date), public.get_cet_cycle_workspace_v1(), public.get_control_issues_v1()
  from public, anon, authenticated, service_role;
grant execute on function public.submit_cet_evidence_v1(uuid,text,jsonb), public.review_cet_test_v1(uuid,text,text,text),
  public.set_cet_frequency_v1(uuid,text,text), public.request_cet_retirement_v1(uuid,text), public.review_cet_retirement_v1(uuid,text,text), public.withdraw_cet_retirement_v1(uuid,text),
  public.open_control_issue_v1(uuid,text,text,date), public.submit_control_issue_fix_v1(uuid,text,jsonb), public.review_control_issue_hod_v1(uuid,text,text),
  public.review_control_issue_compliance_v1(uuid,text,text,date), public.get_cet_cycle_workspace_v1(), public.get_control_issues_v1() to authenticated;

notify pgrst, 'reload schema';
commit;
