-- 045 — Ready for more than one client: each client has its own database, set up from the app instead of in code (DEC-032, DEC-036).
--   * Client profile: name, type of institution, regulators, committee names, and optional modules that can be switched off.
--   * Business Units can be added, renamed and switched off. A checklist shows what is still missing before the client can start.
--   * Audit log and report pack: read-only functions with the caller's permission checked.
--   * A confirmed gap decision can only be changed after it is reopened with a reason (NOV-045).
begin;

create table if not exists public.client_profile (
  singleton boolean primary key default true check (singleton),
  organisation_name text not null default 'Your organisation' check (length(organisation_name) between 2 and 120),
  short_name text check (short_name is null or length(short_name) between 1 and 24),
  institution_type text not null default 'other' check (institution_type in ('bank','islamic_bank','insurer','takaful_operator','dfi','emoney_issuer','payment_operator','capital_market','other')),
  regulators text[] not null default '{}' check (cardinality(regulators) <= 20),
  committees text[] not null default array['Board','MARCC'] check (cardinality(committees) between 1 and 10),
  disabled_modules text[] not null default '{}' check (disabled_modules <@ array['ai','builder','reports']),
  updated_by uuid, updated_at timestamptz not null default now()
);
alter table public.client_profile enable row level security;
revoke all on table public.client_profile from public, anon, authenticated, service_role;
insert into public.client_profile default values on conflict do nothing;

insert into public.role_permissions(role,permission) values ('admin','page:setup'),('admin','setup_edit'),('head_compliance','page:setup'),('compliance_manager','page:setup'),
  ('head_compliance','gap_reopen'),('compliance_manager','gap_reopen') on conflict do nothing;

create or replace function public.permission_enabled(p_permission text)
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.client_profile c, unnest(c.disabled_modules) m
    where (m='ai' and p_permission in ('page:ai','intelligence_ask','intelligence_review')) or (m='builder' and p_permission in ('page:builder','builder_edit','builder_publish'))
       or (m='reports' and p_permission='page:reports'))
$$;
create or replace function public.client_public_profile()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('organisation_name',organisation_name,'short_name',short_name,'committees',to_jsonb(committees)) from public.client_profile
$$;

CREATE OR REPLACE FUNCTION public.require_app_permission(VARIADIC p_permissions text[])
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_role text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = 'insufficient_privilege';
  end if;
  select r.role into v_role from public.user_roles r where r.user_id = auth.uid() and r.is_active;
  if v_role is null then
    raise exception 'Access denied: no Noventra role is assigned to this account' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.role_permissions p where p.role = v_role and p.permission = any(p_permissions) and public.permission_enabled(p.permission)) then
    raise exception 'Access denied: your role does not permit this action' using errcode = 'insufficient_privilege';
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_access_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; v_perms text[]; v_pages text[];
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode = 'insufficient_privilege'; end if;
  select ur.role, ur.business_unit_id, b.code bu_code, b.name bu_name
    into r
    from public.user_roles ur left join public.business_units b on b.id = ur.business_unit_id
   where ur.user_id = auth.uid() and ur.is_active;
  if r.role is null then
    return jsonb_build_object('role', null, 'role_label', 'No role assigned', 'pages', '[]'::jsonb,
      'permissions', '[]'::jsonb, 'default_page', null, 'business_unit', null);
  end if;
  select array_agg(permission order by permission) into v_perms from public.role_permissions where role = r.role and public.permission_enabled(permission);
  select array_agg(substr(p, 6) order by array_position(
           array['page:users','page:home','page:remediation','page:regulatory','page:gap','page:reminders','page:cet','page:issues','page:builder','page:ai','page:reports','page:audit','page:setup'], p))
    into v_pages from unnest(v_perms) p where p like 'page:%';
  return jsonb_build_object(
    'role', r.role,
    'role_label', case r.role
        when 'admin' then 'System Administrator'
        when 'head_compliance' then 'Head of Compliance'
        when 'compliance_manager' then 'Compliance Manager'
        when 'compliance_executive' then 'Compliance Executive'
        when 'bu_head' then 'Head of ' || r.bu_name
        when 'bu_maker' then r.bu_name || ' Maker' end,
    'business_unit', case when r.business_unit_id is null then null
        else jsonb_build_object('id', r.business_unit_id, 'code', r.bu_code, 'name', r.bu_name) end,
    'scope', case when r.role in ('bu_head','bu_maker') then 'business_unit' else 'all' end,
    'pages', to_jsonb(v_pages),
    'permissions', to_jsonb(v_perms),
    'default_page', v_pages[1],
    'client', public.client_public_profile());
end $function$;

CREATE OR REPLACE FUNCTION public.review_gap_finding_live_v1(p_finding_id uuid, p_outcome text, p_comment text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.require_app_permission('gap_review');
  if exists (select 1 from public.gap_assessment_findings where id=p_finding_id and status in ('confirmed','remediated')) then
    raise exception 'This decision is already confirmed. Reopen it with a reason first.'; end if;
  return public.review_gap_assessment_finding_v1(p_finding_id, p_outcome, p_comment);
end;
$function$;

-- Overview (044): a result counts as compliant or not only after a person has confirmed it. The AI's proposal alone is "not assessed".
CREATE OR REPLACE FUNCTION public.get_compliance_overview_v1(p_business_unit_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_today date := public.malaysia_today();
begin
  perform public.require_app_permission('page:home');
  if p_business_unit_id is not null and not exists (select 1 from public.business_units where id=p_business_unit_id) then raise exception 'Business Unit not found'; end if;
  return (
  with act as (
    select a.id, a.severity, a.status, a.owner_business_unit_id bu, coalesce(a.revised_due_date,a.due_date) due, s.stage sub, x.stage ext, x.past_effective_date past, c.classification cls
      from public.remediation_actions a
      left join public.remediation_submissions s on s.action_id=a.id and s.stage in ('hod_review','compliance_review')
      left join lateral (select e.stage,e.past_effective_date from public.remediation_date_extensions e where e.action_id=a.id and e.status='pending' order by e.requested_at desc limit 1) x on true
      left join public.gap_assessment_findings f on f.id=a.finding_id left join public.regulatory_clauses c on c.id=f.regulatory_clause_id
     where a.status not in ('closed','cancelled') and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id)
  ), tests as (
    select t.*, s.business_unit_id bu from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where p_business_unit_id is null or s.business_unit_id=p_business_unit_id
  ), iss as (
    select i.*, public.control_issue_deadline(i.status,i.due_date,i.created_at) deadline from public.control_issues i where p_business_unit_id is null or i.business_unit_id=p_business_unit_id
  ), late as (   -- every overdue item once, with the highest level already alerted for its current due date
    select w.kind, coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
             where r.entity_type=w.kind and r.entity_id=w.id and r.due_date=w.due and r.status='sent'),0) lvl
      from (select 'remediation_action' kind,id,due from act union all select 'cet_test',id,due_date from tests where status='due'
            union all select 'control_issue',id,deadline from iss where status<>'closed') w where w.due < v_today
  ), latest as (select distinct on (g.regulatory_document_id) g.id, g.regulatory_document_id doc from public.gap_assessments g
     join public.regulatory_documents d on d.id=g.regulatory_document_id where g.status<>'cancelled' and not public.is_test_document(d.document_code,d.title) order by g.regulatory_document_id, g.created_at desc, g.id)
  select jsonb_build_object(
    'as_of', now(), 'business_unit_id', p_business_unit_id,
    -- Gap assessments belong to the organisation, so this part does not change with the unit filter.
    'posture_by_document', (select coalesce(jsonb_agg(j order by j->>'title'),'[]'::jsonb) from (
        select jsonb_build_object('document_id',d.id,'title',d.title,'document_code',d.document_code,'assessment_id',l.id,'total',count(f.id),
          'compliant',count(f.id) filter (where f.outcome='compliant' and f.status in ('confirmed','remediated')),'partially_compliant',count(f.id) filter (where f.outcome='partially_compliant' and f.status in ('confirmed','remediated')),
          'non_compliant',count(f.id) filter (where f.outcome='non_compliant' and f.status in ('confirmed','remediated')),'not_applicable',count(f.id) filter (where f.outcome='not_applicable' and f.status in ('confirmed','remediated')),
          'not_assessed',count(f.id) filter (where coalesce(f.outcome,'not_assessed')='not_assessed' or coalesce(f.status,'') not in ('confirmed','remediated')),
          'awaiting_confirmation',count(f.id) filter (where coalesce(f.status,'draft') not in ('confirmed','remediated'))) j
        from latest l join public.regulatory_documents d on d.id=l.doc left join public.gap_assessment_findings f on f.assessment_id=l.id group by d.id,l.id) q),
    'open_actions_by_unit', (select coalesce(jsonb_agg(j order by j->>'business_unit'),'[]'::jsonb) from (
        select jsonb_build_object('business_unit_id',a.bu,'business_unit',coalesce(b.name,'No Business Unit'),'total',count(*),'low',count(*) filter (where a.severity='low'),
          'medium',count(*) filter (where a.severity='medium'),'high',count(*) filter (where a.severity='high'),'critical',count(*) filter (where a.severity='critical'),
          'not_rated',count(*) filter (where coalesce(a.severity,'') not in ('low','medium','high','critical')),'overdue',count(*) filter (where a.due<v_today)) j
        from act a left join public.business_units b on b.id=a.bu group by a.bu,b.name) q),
    'open_actions_by_requirement', (select jsonb_build_object('standard',count(*) filter (where cls='S'),'guidance',count(*) filter (where cls='G'),'not_tagged',count(*) filter (where coalesce(cls,'') not in ('S','G'))) from act),
    -- Who has to act next. Each open item is counted once.
    'waiting_for', (select jsonb_agg(jsonb_build_object('step',s.step,'label',s.label,'remediation',s.rem,'cet',s.cet,'issues',s.iss,'total',s.rem+s.cet+s.iss) order by s.o) from (values
        (1,'bu','BU owner',(select count(*) from act where sub is null and ext is null)::int,(select count(*) from tests where status='due' and (kind='retest' or due_date<=v_today+30))::int,(select count(*) from iss where status in ('awaiting_bu','open'))::int),
        (2,'hod','HOD',(select count(*) from act where sub='hod_review' or (sub is null and ext='hod'))::int,0,(select count(*) from iss where status='hod_review')::int),
        (3,'compliance','Compliance',(select count(*) from act where sub='compliance_review' or (sub is null and ext='compliance'))::int,(select count(*) from tests where status='submitted')::int,(select count(*) from iss where status='compliance_review')::int),
        (4,'head_compliance','Head of Compliance',(select count(*) from act where sub is null and ext='head_compliance')::int,
           (select count(*) from public.cet_schedules s where s.status='retirement_requested' and (p_business_unit_id is null or s.business_unit_id=p_business_unit_id))::int,0)) s(o,step,label,rem,cet,iss)),
    'overdue_by_level', (select jsonb_build_object('total',count(*),'not_escalated',count(*) filter (where lvl=0),'hod',count(*) filter (where lvl=1),'head_compliance',count(*) filter (where lvl=2),
        'remediation',count(*) filter (where kind='remediation_action'),'cet',count(*) filter (where kind='cet_test'),'issues',count(*) filter (where kind='control_issue')) from late),
    'cet_by_month', (select jsonb_agg(jsonb_build_object('month',to_char(m,'YYYY-MM'),'passed',(select count(*) from tests t where t.status='passed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m),
        'failed',(select count(*) from tests t where t.status='failed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m)) order by m)
        from generate_series(date_trunc('month',v_today::timestamp)-interval '11 months',date_trunc('month',v_today::timestamp),interval '1 month') m),
    'cet', (select jsonb_build_object('due_30_days',count(*) filter (where status='due' and due_date between v_today and v_today+30),'overdue',count(*) filter (where status='due' and due_date<v_today),'awaiting_review',count(*) filter (where status='submitted')) from tests),
    'issues', (select jsonb_build_object('open',count(*) filter (where status<>'closed'),'closed',count(*) filter (where status='closed'),'repeat_open',count(*) filter (where status<>'closed' and is_repeat),
        'overdue',count(*) filter (where status<>'closed' and deadline<v_today),'low',count(*) filter (where status<>'closed' and severity='low'),'medium',count(*) filter (where status<>'closed' and severity='medium'),
        'high',count(*) filter (where status<>'closed' and severity='high'),'critical',count(*) filter (where status<>'closed' and severity='critical')) from iss),
    'extensions', (select jsonb_build_object('pending',count(*) filter (where ext is not null),'hod',count(*) filter (where ext='hod'),'compliance',count(*) filter (where ext='compliance'),'head_compliance',count(*) filter (where ext='head_compliance'),
        'past_effective_date',count(*) filter (where ext is not null and past),
        'approved_12_months',(select count(*) from public.remediation_date_extensions e join public.remediation_actions a on a.id=e.action_id where e.status='approved' and e.reviewed_at>=now()-interval '12 months' and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id))) from act),
    'documents', (select jsonb_build_object('total',count(*),'effective_date_to_confirm',count(*) filter (where effective_date_status in ('detected','check','entered')),'effective_date_not_stated',count(*) filter (where effective_date_status='not_stated')) from public.regulatory_documents where status='active' and not public.is_test_document(document_code,title))));
end $function$;

-- Dashboard tiles: tests, evidence and decisions now come from the workflow of 038-039 instead of the older tables, and only confirmed results are counted.
create or replace function public.get_phase9_dashboard_v1(p_layout_id uuid default null, p_filters jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare j jsonb; v_bu text; v_since timestamptz; v_unit uuid; v_ok int; v_bad int; v_pending int; v_evidence int;
begin
  perform public.require_app_permission('page:home');
  j := public.get_phase9_dashboard_core_v1(p_layout_id, p_filters);
  v_bu := nullif(trim(j#>>'{filters,business_unit}'),'');
  v_since := now()-make_interval(days => case when j#>>'{filters,period_days}' ~ '^[0-9]{1,5}$' then greatest(least((j#>>'{filters,period_days}')::int,3650),1) else 365 end);
  select id into v_unit from public.business_units where name=v_bu;
  select count(*) filter (where t.status='passed'), count(*) filter (where t.status='failed') into v_ok, v_bad from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id
   where t.reviewed_at>=v_since and (v_bu is null or s.business_unit_id=v_unit);
  select (select count(*) from public.remediation_submissions s join public.remediation_actions a on a.id=s.action_id where s.stage in ('hod_review','compliance_review') and (v_bu is null or a.owner_business_unit_id=v_unit))
       + (select count(*) from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.status='submitted' and (v_bu is null or s.business_unit_id=v_unit))
       + (select count(*) from public.control_issues i where i.status in ('hod_review','compliance_review') and (v_bu is null or i.business_unit_id=v_unit)) into v_evidence;
  v_pending := v_evidence + coalesce((j#>>'{metrics,gap_pending}')::int,0)
       + (select count(*) from public.remediation_date_extensions x join public.remediation_actions a on a.id=x.action_id where x.status='pending' and a.status not in ('closed','cancelled') and (v_bu is null or a.owner_business_unit_id=v_unit))
       + (select count(*) from public.cet_schedules s where s.status='retirement_requested' and (v_bu is null or s.business_unit_id=v_unit));
  return jsonb_set(j,'{metrics}',(j->'metrics')||jsonb_build_object('cet_total',v_ok+v_bad,'cet_reviewed',v_ok+v_bad,'cet_score',case when v_ok+v_bad=0 then 0 else round(100.0*v_ok/(v_ok+v_bad),1) end,
    'cet_ineffective',(select count(distinct i.schedule_id) from public.control_issues i where i.status<>'closed' and i.schedule_id is not null and (v_bu is null or i.business_unit_id=v_unit)),
    'evidence_pending',v_evidence,'pending_decisions',v_pending)
    ||(select jsonb_build_object('gap_compliant',count(*) filter (where f.outcome='compliant'),'gap_partial',count(*) filter (where f.outcome='partially_compliant'),'gap_non_compliant',count(*) filter (where f.outcome='non_compliant'))
         from public.gap_assessment_findings f join public.gap_assessments a on a.id=f.assessment_id where f.created_at>=v_since and f.status in ('confirmed','remediated') and (v_bu is null or a.business_unit=v_bu)));
end $$;

create or replace function public.reopen_gap_finding_v1(p_finding_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare f public.gap_assessment_findings%rowtype;
begin
  perform public.require_app_permission('gap_reopen'); perform public.require_comment(p_reason,'reopen a confirmed decision');
  select * into f from public.gap_assessment_findings where id=p_finding_id for update;
  if not found then raise exception 'Gap finding not found'; end if;
  if coalesce(f.status,'') not in ('confirmed','remediated') then raise exception 'Only a confirmed decision can be reopened'; end if;
  if exists (select 1 from public.remediation_actions a where a.finding_id=f.id and a.status<>'cancelled') then
    raise exception 'This finding already has a remediation action, so the decision cannot be reopened'; end if;
  update public.gap_assessment_findings set status='pending_review', updated_at=now() where id=f.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user','gap_decision_reopened','gap_assessment_finding',f.id::text,'gap_assessment',jsonb_build_object('status',f.status,'outcome',f.outcome),
    jsonb_build_object('status','pending_review'),jsonb_build_object('comment',public.clean_text(p_reason)));
  return jsonb_build_object('ok',true,'finding_id',f.id,'status','pending_review');
end $$;

-- What is set up, and what is still missing before the client can start.
create or replace function public.get_client_setup_v1()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_units jsonb; v_roles jsonb;
begin
  perform public.require_app_permission('page:setup');
  select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'code',b.code,'name',b.name,'description',b.description,'is_active',b.is_active,'heads',q.heads,'makers',q.makers,'open_work',q.work) order by b.is_active desc,b.name),'[]'::jsonb)
    into v_units from public.business_units b cross join lateral (select
      (select count(*) from public.user_roles r where r.business_unit_id=b.id and r.role='bu_head' and r.is_active) heads,
      (select count(*) from public.user_roles r where r.business_unit_id=b.id and r.role='bu_maker' and r.is_active) makers,
      (select count(*) from public.remediation_actions a where a.owner_business_unit_id=b.id and a.status not in ('closed','cancelled'))
       +(select count(*) from public.cet_schedules s where s.business_unit_id=b.id and s.status<>'retired')
       +(select count(*) from public.control_issues i where i.business_unit_id=b.id and i.status<>'closed') work) q;
  select jsonb_object_agg(r,(select count(*) from public.user_roles u where u.role=r and u.is_active)) into v_roles from unnest(array['admin','head_compliance','compliance_manager','compliance_executive']) r;
  return (select jsonb_build_object(
    'profile',jsonb_build_object('organisation_name',c.organisation_name,'short_name',c.short_name,'institution_type',c.institution_type,'regulators',to_jsonb(c.regulators),
       'committees',to_jsonb(c.committees),'disabled_modules',to_jsonb(c.disabled_modules),'updated_at',c.updated_at),
    'business_units',v_units,'role_counts',v_roles,
    'checks',jsonb_build_array(
      jsonb_build_object('key','profile','label','Client name entered','ok',c.organisation_name<>'Your organisation','detail',null),
      jsonb_build_object('key','units','label','At least one Business Unit is active','ok',exists (select 1 from public.business_units where is_active),'detail',null),
      jsonb_build_object('key','heads','label','Every Business Unit has an HOD','ok',not exists (select 1 from jsonb_array_elements(v_units) u where (u->>'is_active')::boolean and (u->>'heads')::int=0),
        'detail',(select string_agg(u->>'name',', ') from jsonb_array_elements(v_units) u where (u->>'is_active')::boolean and (u->>'heads')::int=0)),
      jsonb_build_object('key','makers','label','Every Business Unit has a BU owner','ok',not exists (select 1 from jsonb_array_elements(v_units) u where (u->>'is_active')::boolean and (u->>'makers')::int=0),
        'detail',(select string_agg(u->>'name',', ') from jsonb_array_elements(v_units) u where (u->>'is_active')::boolean and (u->>'makers')::int=0)),
      jsonb_build_object('key','compliance','label','A Compliance Manager and a Head of Compliance are assigned','ok',(v_roles->>'compliance_manager')::int>0 and (v_roles->>'head_compliance')::int>0,'detail','Two people are needed, because nobody can approve their own work'),
      jsonb_build_object('key','documents','label','At least one policy document is uploaded','ok',exists (select 1 from public.regulatory_documents d where not public.is_test_document(d.document_code,d.title)),'detail',null),
      jsonb_build_object('key','reminders','label','Daily reminders are running','ok',exists (select 1 from public.automation_job_runs r where r.job_key='reminder_cycle' and r.status='succeeded' and r.started_at>now()-interval '26 hours'),'detail','The daily run must have succeeded in the last 26 hours'))
    ) from public.client_profile c);
end $$;

create or replace function public.save_client_profile_v1(p_profile jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.client_profile%rowtype; a public.client_profile%rowtype; r text[]; c text[]; m text[];
begin
  perform public.require_app_permission('setup_edit');
  if jsonb_typeof(p_profile) is distinct from 'object' then raise exception 'Invalid client profile'; end if;
  select * into b from public.client_profile for update;
  select coalesce(array_agg(distinct x) filter (where x is not null),'{}') into r from (select left(public.clean_text(t),80) x from jsonb_array_elements_text(coalesce(p_profile->'regulators','[]')) t) q;
  select coalesce(array_agg(x order by o) filter (where x is not null),'{}') into c from (select left(public.clean_text(t),60) x, o from jsonb_array_elements_text(coalesce(p_profile->'committees','[]')) with ordinality z(t,o)) q;
  select coalesce(array_agg(distinct t),'{}') into m from jsonb_array_elements_text(coalesce(p_profile->'disabled_modules','[]')) t;
  if public.clean_text(p_profile->>'organisation_name') is null then raise exception 'The client name is required'; end if;
  if cardinality(c)=0 then raise exception 'Enter at least one committee for reports'; end if;
  update public.client_profile set organisation_name=public.clean_text(p_profile->>'organisation_name'), short_name=public.clean_text(p_profile->>'short_name'),
    institution_type=coalesce(p_profile->>'institution_type',b.institution_type), regulators=r, committees=c, disabled_modules=m, updated_by=auth.uid(), updated_at=now() returning * into a;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
  values (auth.uid(),'user','client_profile_updated','client_profile','client','administration',to_jsonb(b),to_jsonb(a));
  return jsonb_build_object('ok',true);
end $$;

create or replace function public.save_business_unit_v1(p_id uuid, p_code text, p_name text, p_description text default null, p_is_active boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.business_units%rowtype; a public.business_units%rowtype; v_code text := upper(public.clean_text(p_code)); v_name text := public.clean_text(p_name);
begin
  perform public.require_app_permission('setup_edit');
  if v_name is null or length(v_name)>80 then raise exception 'Enter a Business Unit name of up to 80 characters'; end if;
  if p_id is not null then
    select * into b from public.business_units where id=p_id for update; if not found then raise exception 'Business Unit not found'; end if;
    v_code := b.code;   -- the code identifies the unit and never changes
  elsif v_code is null or v_code !~ '^[A-Z0-9_-]{2,12}$' then raise exception 'Enter a code of 2 to 12 letters or numbers'; end if;
  if exists (select 1 from public.business_units u where u.id is distinct from p_id and (lower(u.name)=lower(v_name) or u.code=v_code)) then raise exception 'A Business Unit with this name or code already exists'; end if;
  if p_id is not null and b.is_active and not coalesce(p_is_active,true) then
    if exists (select 1 from public.user_roles where business_unit_id=b.id and is_active) then raise exception 'Move or remove this unit''s users first'; end if;
    if exists (select 1 from public.remediation_actions where owner_business_unit_id=b.id and status not in ('closed','cancelled')) or exists (select 1 from public.cet_schedules where business_unit_id=b.id and status<>'retired')
       or exists (select 1 from public.control_issues where business_unit_id=b.id and status<>'closed') then raise exception 'This unit still has open work'; end if;
  end if;
  if p_id is null then insert into public.business_units(code,name,description,is_active) values (v_code,v_name,public.clean_text(p_description),coalesce(p_is_active,true)) returning * into a;
  else update public.business_units set name=v_name, description=public.clean_text(p_description), is_active=coalesce(p_is_active,true), updated_at=now() where id=p_id returning * into a; end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
  values (auth.uid(),'user',case when p_id is null then 'business_unit_created' else 'business_unit_updated' end,'business_unit',a.id::text,'administration',case when p_id is null then null else to_jsonb(b) end,to_jsonb(a));
  return jsonb_build_object('ok',true,'id',a.id);
end $$;

-- Audit log: newest first, 50 at a time. p_before_id continues from the last row.
create or replace function public.get_audit_log_v1(p_module text default null, p_search text default null, p_from date default null, p_to date default null, p_before_id bigint default null, p_people_only boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_rows jsonb; v_q text := '%'||replace(replace(replace(lower(coalesce(public.clean_text(p_search),'')),'\','\\'),'%','\%'),'_','\_')||'%';
begin
  perform public.require_app_permission('page:audit');
  select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into v_rows from (
    select e.id, e.occurred_at, e.action, e.entity_type, e.entity_id, e.module_key, e.actor_type, u.email actor, coalesce(e.metadata->>'comment',e.metadata->>'reason',e.after_state->>'comment',e.after_state->>'review_comment',e.after_state->>'change_reason') comment,
      e.after_state->>'step' step, e.after_state->>'decision' decision,
      e.before_state->>'status' status_before, e.after_state->>'status' status_after
      from public.audit_events e left join auth.users u on u.id=e.actor_user_id
     where (p_before_id is null or e.id<p_before_id) and (p_module is null or e.module_key=p_module) and (not coalesce(p_people_only,false) or e.actor_user_id is not null)
       and (p_from is null or e.occurred_at >= p_from::timestamp at time zone 'Asia/Kuala_Lumpur') and (p_to is null or e.occurred_at < (p_to+1)::timestamp at time zone 'Asia/Kuala_Lumpur')
       and (v_q='%%' or lower(replace(e.action,'_',' ')||' '||e.action||' '||coalesce(u.email,'')||' '||coalesce(e.entity_id,'')||' '||coalesce(e.metadata->>'comment',e.metadata->>'reason',e.after_state->>'comment',e.after_state->>'review_comment',e.after_state->>'change_reason','')) like v_q)
     order by e.id desc limit 51) q;
  return jsonb_build_object('events',(select coalesce(jsonb_agg(x order by o),'[]'::jsonb) from jsonb_array_elements(v_rows) with ordinality t(x,o) where o<=50),'has_more',jsonb_array_length(v_rows)>50,
    'modules',(select coalesce(jsonb_agg(distinct module_key),'[]'::jsonb) from public.audit_events where module_key is not null));
end $$;

-- Everything a Board or committee report needs for a period. Lists are complete up to 500 rows each, and say so when cut.
create or replace function public.get_report_pack_v1(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t date := public.malaysia_today(); a timestamptz; z timestamptz;
begin
  perform public.require_app_permission('page:reports');
  if p_from is null or p_to is null or p_from>p_to or p_to-p_from>1100 then raise exception 'Choose a valid period of up to three years'; end if;
  a := p_from::timestamp at time zone 'Asia/Kuala_Lumpur'; z := (p_to+1)::timestamp at time zone 'Asia/Kuala_Lumpur';
  return (with o as (select public.get_compliance_overview_v1() j),
  late as (select s.entity_type kind, s.title, b.name unit, s.due, t-s.due days, coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
        where r.entity_type=s.entity_type and r.entity_id=s.id and r.due_date=s.due and r.status='sent'),0) lvl
     from (select 'remediation_action' entity_type,x.id,x.action_title title,x.owner_business_unit_id bu,coalesce(x.revised_due_date,x.due_date) due from public.remediation_actions x where x.status not in ('closed','cancelled')
           union all select 'cet_test',c.id,s.control_title,s.business_unit_id,c.due_date from public.cet_tests c join public.cet_schedules s on s.id=c.schedule_id where c.status='due'
           union all select 'control_issue',i.id,public.issue_ref(i.issue_no)||': '||i.title,i.business_unit_id,public.control_issue_deadline(i.status,i.due_date,i.created_at) from public.control_issues i where i.status<>'closed') s
     left join public.business_units b on b.id=s.bu where s.due<t),
  ext as (select x.action_title title,b.name unit,e.current_due_date old_due,e.requested_due_date new_due,e.reason,e.past_effective_date,e.reviewed_at from public.remediation_date_extensions e join public.remediation_actions x on x.id=e.action_id
     left join public.business_units b on b.id=x.owner_business_unit_id where e.status='approved' and e.reviewed_at>=a and e.reviewed_at<z),
  failed as (select s.control_title title,b.name unit,c.due_date,c.reviewed_at,c.review_comment comment from public.cet_tests c join public.cet_schedules s on s.id=c.schedule_id left join public.business_units b on b.id=s.business_unit_id
     where c.status='failed' and c.reviewed_at>=a and c.reviewed_at<z),
  iss as (select public.issue_ref(i.issue_no) ref,i.title,b.name unit,i.severity,i.status,i.is_repeat,i.due_date,i.root_cause from public.control_issues i left join public.business_units b on b.id=i.business_unit_id where i.status<>'closed')
  select jsonb_build_object('client',public.client_public_profile(),'from',p_from,'to',p_to,'as_of',now(),
    'posture',o.j->'posture_by_document','open_actions_by_unit',o.j->'open_actions_by_unit','overdue_by_level',o.j->'overdue_by_level','issues',o.j->'issues','extensions_pending',o.j->'extensions',
    'closed_actions',(select count(distinct w.entity_id) from public.workflow_decisions w where w.entity_type='remediation_submission' and w.step='compliance' and w.decision in ('verified','verified_cet') and w.decided_at>=a and w.decided_at<z),
    'cet',jsonb_build_object('passed',(select count(*) from public.cet_tests where status='passed' and reviewed_at>=a and reviewed_at<z),'failed',(select count(*) from failed)),
    'overdue_total',(select count(*) from late),'overdue',(select coalesce(jsonb_agg(to_jsonb(q) order by q.lvl desc,q.days desc,q.title),'[]') from (select * from late order by lvl desc,days desc,title limit 500) q),
    'extensions_total',(select count(*) from ext),'extensions',(select coalesce(jsonb_agg(to_jsonb(q) order by q.reviewed_at),'[]') from (select * from ext order by reviewed_at limit 500) q),
    'failed_tests',(select coalesce(jsonb_agg(to_jsonb(q) order by q.reviewed_at),'[]') from (select * from failed order by reviewed_at limit 500) q),
    'open_issues_total',(select count(*) from iss),'open_issues',(select coalesce(jsonb_agg(to_jsonb(q) order by q.ref),'[]') from (select * from iss order by ref limit 500) q)) from o);
end $$;

-- First step of adding a person: checks the administrator, refuses existing accounts, writes the audit record. The Edge Function invite-user calls it as the administrator.
create or replace function public.record_user_invitation_v1(p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := lower(public.clean_text(p_email));
begin
  perform public.require_app_permission('admin_users');
  if v is null or length(v)>200 or v !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'Enter a valid email address'; end if;
  if exists (select 1 from auth.users where lower(email)=v) then raise exception 'This person already has an account'; end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key) values (auth.uid(),'admin','user_invited','user',v,'administration');
  return jsonb_build_object('ok',true,'email',v);
end $$;

revoke all on function public.record_user_invitation_v1(text), public.permission_enabled(text), public.client_public_profile(), public.reopen_gap_finding_v1(uuid,text), public.get_client_setup_v1(), public.save_client_profile_v1(jsonb),
  public.save_business_unit_v1(uuid,text,text,text,boolean), public.get_audit_log_v1(text,text,date,date,bigint,boolean), public.get_report_pack_v1(date,date) from public, anon, authenticated, service_role;
grant execute on function public.record_user_invitation_v1(text), public.reopen_gap_finding_v1(uuid,text), public.get_client_setup_v1(), public.save_client_profile_v1(jsonb), public.save_business_unit_v1(uuid,text,text,text,boolean),
  public.get_audit_log_v1(text,text,date,date,bigint,boolean), public.get_report_pack_v1(date,date) to authenticated;

notify pgrst, 'reload schema';
commit;
