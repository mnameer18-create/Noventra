-- 060 — Modules per client, Operational Risk roles, and Control Issues shared by both modules (DEC-024, DEC-049, DEC-054, DEC-055).
--   * A client has Compliance, Operational Risk (ORM), or both. The server decides; a module that is off cannot be opened by any call.
--   * Only Noventra switches a module (set_client_modules_v1 has no grant for signed-in people). ORM starts OFF, so existing clients see no change.
--   * Always included: Control Issues, people and Business Units, reminders, audit log, setup.
--   * An issue is closed by Compliance, or by Risk when it comes from Operational Risk and is not regulatory.
begin;

alter table public.user_roles drop constraint if exists user_roles_role_check;
alter table public.user_roles add constraint user_roles_role_check check (role in ('admin','head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker',
  'risk_officer','management_approver','orr_approver','orr_submitter'));

alter table public.client_profile drop constraint if exists client_profile_disabled_modules_check;
alter table public.client_profile add constraint client_profile_disabled_modules_check check (disabled_modules <@ array['ai','builder','reports','compliance','orm']
  and not (disabled_modules @> array['compliance','orm']));
do $$ begin
  if not exists (select 1 from public.role_permissions where permission='page:orm') then
    update public.client_profile set disabled_modules = array_append(disabled_modules,'orm') where not disabled_modules && array['orm','compliance']; end if;
end $$;

insert into public.role_permissions(role,permission)
  select r,'page:orm' from unnest(array['bu_maker','bu_head','risk_officer','compliance_executive','compliance_manager','head_compliance','management_approver','orr_approver','orr_submitter']) r
  union all select r,'page:issues' from unnest(array['risk_officer','management_approver']) r
  union all select 'risk_officer','orm_issue_close'
on conflict do nothing;

create or replace function public.permission_enabled(p_permission text)
returns boolean language sql stable security definer set search_path to '' as $$
  select not exists (select 1 from public.client_profile c, unnest(c.disabled_modules) m
    where (m='ai' and p_permission in ('page:ai','intelligence_ask','intelligence_review')) or (m='builder' and p_permission in ('page:builder','builder_edit','builder_publish'))
       or (m='reports' and p_permission='page:reports')
       or (m='orm' and (p_permission='page:orm' or p_permission like 'orm\_%'))
       or (m='compliance' and p_permission in ('page:home','page:regulatory','page:gap','page:remediation','page:cet','page:ai','page:builder','page:reports','intelligence_ask','intelligence_review',
            'builder_edit','builder_publish','regulatory_upload','internal_upload','clause_review','gap_review','gap_reopen','finding_create','cet_test','cet_review','cet_complete','cet_retire_approve',
            'evidence_review','extension_request','extension_review')))
$$;

-- Only Noventra calls this (as the database owner or the service key). There is no grant for signed-in people, the client's administrator included.
create or replace function public.set_client_modules_v1(p_compliance boolean, p_orm boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare b public.client_profile%rowtype; a public.client_profile%rowtype;
begin
  if p_compliance is null or p_orm is null or not (p_compliance or p_orm) then raise exception 'A client needs at least one module'; end if;
  select * into b from public.client_profile for update;
  update public.client_profile set disabled_modules = (select coalesce(array_agg(m),'{}') from unnest(b.disabled_modules) m where m not in ('compliance','orm'))
      || case when p_compliance then '{}'::text[] else array['compliance'] end || case when p_orm then '{}'::text[] else array['orm'] end, updated_at=now() returning * into a;
  if p_orm then perform public.orm_load_bnm_kris(); end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
  values (auth.uid(),'system','client_modules_changed','client_profile','client','administration',to_jsonb(b),to_jsonb(a));
  return jsonb_build_object('compliance',p_compliance,'orm',p_orm);
end $$;
revoke all on function public.set_client_modules_v1(boolean,boolean) from public, anon, authenticated;
grant execute on function public.set_client_modules_v1(boolean,boolean) to service_role;

alter table public.control_issues add column if not exists verifier text not null default 'compliance' check (verifier in ('compliance','risk'));
alter table public.control_issues add column if not exists source_type text check (source_type in ('orm_event','orm_kri'));
alter table public.control_issues add column if not exists source_id uuid;
alter table public.control_issues add column if not exists source_ref text;
create index if not exists control_issues_source_idx on public.control_issues(source_type, source_id);

alter table public.workflow_decisions drop constraint if exists workflow_decisions_entity_type_check;
alter table public.workflow_decisions add constraint workflow_decisions_entity_type_check check (entity_type in ('remediation_submission','remediation_extension','cet_test','cet_schedule','control_issue',
  'orm_event','orm_kri','orm_result','orm_report','orm_risk','orm_project','orm_business'));
alter table public.workflow_files drop constraint if exists workflow_files_entity_type_check;
alter table public.workflow_files add constraint workflow_files_entity_type_check check (entity_type in ('remediation_action','cet_test','control_issue',
  'orm_event','orm_result','orm_report','orm_project','orm_business'));

CREATE OR REPLACE FUNCTION public.user_has_app_permission(p_user_id uuid, p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.user_roles r
    join public.role_permissions p on p.role = r.role
   where r.user_id = p_user_id and r.is_active and p.permission = p_permission and public.permission_enabled(p_permission))
$function$;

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
           array['page:users','page:home','page:orm','page:remediation','page:regulatory','page:gap','page:reminders','page:cet','page:issues','page:builder','page:ai','page:reports','page:audit','page:setup'], p))
    into v_pages from unnest(v_perms) p where p like 'page:%';
  return jsonb_build_object(
    'role', r.role,
    'role_label', case r.role
        when 'admin' then 'System Administrator'
        when 'head_compliance' then 'Head of Compliance'
        when 'compliance_manager' then 'Compliance Manager'
        when 'compliance_executive' then 'Compliance Executive'
        when 'risk_officer' then 'Risk Officer'
        when 'management_approver' then 'Management approver'
        when 'orr_approver' then 'BNM report approver'
        when 'orr_submitter' then 'BNM report submitter'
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

CREATE OR REPLACE FUNCTION public.save_client_profile_v1(p_profile jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b public.client_profile%rowtype; a public.client_profile%rowtype; r text[]; c text[]; m text[];
begin
  perform public.require_app_permission('setup_edit');
  if jsonb_typeof(p_profile) is distinct from 'object' then raise exception 'Invalid client profile'; end if;
  select * into b from public.client_profile for update;
  select coalesce(array_agg(distinct x) filter (where x is not null),'{}') into r from (select left(public.clean_text(t),80) x from jsonb_array_elements_text(coalesce(p_profile->'regulators','[]')) t) q;
  select coalesce(array_agg(x order by o) filter (where x is not null),'{}') into c from (select left(public.clean_text(t),60) x, o from jsonb_array_elements_text(coalesce(p_profile->'committees','[]')) with ordinality z(t,o)) q;
  select coalesce(array_agg(distinct t),'{}') into m from (select t from jsonb_array_elements_text(coalesce(p_profile->'disabled_modules','[]')) t where t not in ('compliance','orm')
    union select x from unnest(b.disabled_modules) x where x in ('compliance','orm')) q(t);   -- modules are switched by Noventra, not here
  if public.clean_text(p_profile->>'organisation_name') is null then raise exception 'The client name is required'; end if;
  if cardinality(c)=0 then raise exception 'Enter at least one committee for reports'; end if;
  update public.client_profile set organisation_name=public.clean_text(p_profile->>'organisation_name'), short_name=public.clean_text(p_profile->>'short_name'),
    institution_type=coalesce(p_profile->>'institution_type',b.institution_type), regulators=r, committees=c, disabled_modules=m, updated_by=auth.uid(), updated_at=now() returning * into a;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
  values (auth.uid(),'user','client_profile_updated','client_profile','client','administration',to_jsonb(b),to_jsonb(a));
  if a.institution_type is distinct from b.institution_type and public.permission_enabled('page:orm') then perform public.orm_load_bnm_kris(); end if;
  return jsonb_build_object('ok',true);
end $function$;

CREATE OR REPLACE FUNCTION public.get_client_setup_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_units jsonb; v_roles jsonb;
begin
  perform public.require_app_permission('page:setup');
  select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'code',b.code,'name',b.name,'description',b.description,'accountable_officer',b.accountable_officer,'is_active',b.is_active,'heads',q.heads,'makers',q.makers,'open_work',q.work) order by b.is_active desc,b.name),'[]'::jsonb)
    into v_units from public.business_units b cross join lateral (select
      (select count(*) from public.user_roles r where r.business_unit_id=b.id and r.role='bu_head' and r.is_active) heads,
      (select count(*) from public.user_roles r where r.business_unit_id=b.id and r.role='bu_maker' and r.is_active) makers,
      (select count(*) from public.remediation_actions a where a.owner_business_unit_id=b.id and a.status not in ('closed','cancelled'))
       +(select count(*) from public.cet_schedules s where s.business_unit_id=b.id and s.status<>'retired')
       +(select count(*) from public.control_issues i where i.business_unit_id=b.id and i.status<>'closed') work) q;
  select jsonb_object_agg(r,(select count(*) from public.user_roles u where u.role=r and u.is_active)) into v_roles from unnest(array['admin','head_compliance','compliance_manager','compliance_executive','risk_officer','management_approver','orr_approver','orr_submitter']) r;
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
      jsonb_build_object('key','documents','label','At least one policy document is uploaded','ok',not public.permission_enabled('page:regulatory') or exists (select 1 from public.regulatory_documents d where not public.is_test_document(d.document_code,d.title)),'detail',null),
      jsonb_build_object('key','reminders','label','Daily reminders are running','ok',exists (select 1 from public.automation_job_runs r where r.job_key='reminder_cycle' and r.status='succeeded' and r.started_at>now()-interval '26 hours'),'detail','The daily run must have succeeded in the last 26 hours'))
      || case when public.permission_enabled('page:orm') then jsonb_build_array(jsonb_build_object('key','orm','label','Operational Risk has a Risk Officer, a Management approver, and a BNM report approver and submitter',
        'ok',(v_roles->>'risk_officer')::int>0 and (v_roles->>'management_approver')::int>0 and (v_roles->>'orr_approver')::int>0 and (v_roles->>'orr_submitter')::int>0,'detail','Four people, because nobody can approve their own work')) else '[]'::jsonb end
    ) from public.client_profile c);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_list_users_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_app_permission('admin_users');
  return jsonb_build_object(
    'users', coalesce((
      select jsonb_agg(jsonb_build_object(
        'user_id', u.id, 'email', u.email, 'name', (select r9.display_name from public.user_roles r9 where r9.user_id=u.id), 'last_sign_in_at', u.last_sign_in_at,
        'role', r.role, 'is_active', coalesce(r.is_active, false),
        'business_unit_code', b.code, 'business_unit_name', b.name) order by u.email)
      from auth.users u
      left join public.user_roles r on r.user_id = u.id
      left join public.business_units b on b.id = r.business_unit_id), '[]'::jsonb),
    'business_units', coalesce((
      select jsonb_agg(jsonb_build_object('code', b.code, 'name', b.name) order by b.name)
      from public.business_units b where b.is_active), '[]'::jsonb),
    'roles', '["admin","head_compliance","compliance_manager","compliance_executive","bu_head","bu_maker"]'::jsonb || case when public.permission_enabled('page:orm') then '["risk_officer","management_approver","orr_approver","orr_submitter"]'::jsonb else '[]'::jsonb end);
end $function$;

CREATE OR REPLACE FUNCTION public.workflow_log(p_type text, p_id uuid, p_step text, p_decision text, p_comment text, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_prev jsonb := (select jsonb_build_object('step',w.step,'decision',w.decision,'at',w.decided_at) from public.workflow_decisions w where w.entity_type=p_type and w.entity_id=p_id order by w.decided_at desc limit 1);
begin
  insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role,metadata)
  values (p_type,p_id,p_step,p_decision,public.clean_text(p_comment),auth.uid(),public.current_app_role(),coalesce(p_meta,'{}'::jsonb));
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user',p_type||'_'||p_step||'_'||p_decision,p_type,p_id::text,case when p_type like 'orm\_%' then 'operational_risk' else 'compliance' end,v_prev,
    jsonb_build_object('step',p_step,'decision',p_decision,'comment',public.clean_text(p_comment)),coalesce(p_meta,'{}'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.can_read_evidence_file(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.user_roles r
     where r.user_id = auth.uid() and r.is_active and r.role in ('head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker')
       and (exists (select 1 from public.workflow_files f where f.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or f.business_unit_id = r.business_unit_id))
         or exists (select 1 from public.evidence_items e join public.remediation_actions a on a.id = e.action_id where e.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or a.owner_business_unit_id = r.business_unit_id))))
    or exists (select 1 from public.user_roles r join public.workflow_files f on f.storage_path=p_path and (f.entity_type like 'orm\_%' or f.entity_type='control_issue')
        where r.user_id=auth.uid() and r.is_active and (r.role='risk_officer' or (r.role in ('management_approver','orr_approver','orr_submitter') and f.entity_type like 'orm\_%')) and public.permission_enabled('page:orm'))
    or (exists (select 1 from public.regulatory_documents d where d.storage_path = p_path) and public.user_has_app_permission(auth.uid(),'page:regulatory'))
    or (exists (select 1 from public.internal_documents d where d.storage_path = p_path) and public.user_has_app_permission(auth.uid(),'page:gap'))
$function$;

CREATE OR REPLACE FUNCTION public.review_control_issue_compliance_v1(p_issue_id uuid, p_decision text, p_comment text DEFAULT NULL::text, p_retest_due date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i public.control_issues%rowtype; v text := lower(trim(p_decision)); v_due date := coalesce(p_retest_due, public.malaysia_today()+14); v_test uuid;
begin
  perform public.require_app_permission('closure_verify','orm_issue_close');
  select * into i from public.control_issues where id=p_issue_id for update;
  if not found then raise exception 'Control issue not found'; end if;
  if i.status <> 'compliance_review' then raise exception 'This control issue is not waiting for Compliance'; end if;
  if (i.verifier='risk' and public.permission_enabled('page:orm')) is distinct from (public.current_app_role()='risk_officer') then raise exception 'This issue is closed by %', case i.verifier when 'risk' then 'Risk' else 'Compliance' end using errcode='insufficient_privilege'; end if;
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
  perform public.workflow_log('control_issue',i.id,i.verifier,v,p_comment,jsonb_build_object('file_id',i.file_id,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end));
  return jsonb_build_object('ok',true,'issue_id',i.id,'status',case v when 'closed' then 'closed' else 'open' end,'retest_id',v_test,'retest_due',case when v_test is not null then v_due end);
end $function$;

CREATE OR REPLACE FUNCTION public.get_control_issues_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_role text; v_bu uuid; v_scoped boolean; v_me uuid := auth.uid();
begin
  perform public.require_app_permission('page:issues');
  v_role := public.current_app_role(); v_bu := public.current_app_bu(); v_scoped := v_role in ('bu_head','bu_maker');
  return jsonb_build_object(
    'counts',(select jsonb_build_object('open',count(*) filter (where i.status<>'closed'),'awaiting_bu',count(*) filter (where i.status in ('awaiting_bu','open')),
        'awaiting_hod',count(*) filter (where i.status='hod_review'),'awaiting_compliance',count(*) filter (where i.status='compliance_review'),
        'overdue',count(*) filter (where i.status<>'closed' and public.control_issue_deadline(i.status,i.due_date,i.created_at)<public.malaysia_today()),'closed',count(*) filter (where i.status='closed'))
      from public.control_issues i where not v_scoped or i.business_unit_id=v_bu),
    'issues',coalesce((select jsonb_agg(q.j order by q.done,q.issue_no desc) from (
      select i.issue_no, i.status='closed' done, jsonb_build_object('issue_id',i.id,'issue_ref',public.issue_ref(i.issue_no),'title',i.title,'verifier',i.verifier,'source_type',i.source_type,'source_id',i.source_id,'source_ref',i.source_ref,'tags',to_jsonb(i.tags),'severity',i.severity,'is_repeat',i.is_repeat,
        'business_unit',b.name,'status',i.status,'clause_number',c.clause_number,'document_title',d.title,'fail_comment',i.fail_comment,'root_cause',i.root_cause,
        'corrective_action',i.corrective_action,'due_date',i.due_date,'deadline',public.control_issue_deadline(i.status,i.due_date,i.created_at),'days_overdue',case when i.status='closed' then 0 else greatest(0,public.malaysia_today()-public.control_issue_deadline(i.status,i.due_date,i.created_at)) end,
        'fix_note',i.fix_note,'file',public.workflow_file_json(i.file_id),'schedule_id',i.schedule_id,'source_test_id',i.source_test_id,'created_at',i.created_at,'closed_at',i.closed_at,
        'waiting_for',case i.status when 'hod_review' then 'HOD' when 'compliance_review' then case when i.verifier='risk' and public.permission_enabled('page:orm') then 'Risk' else 'Compliance' end when 'closed' then null else 'BU owner' end,
        'trail',public.workflow_trail('control_issue',i.id),
        'available_actions',(select coalesce(jsonb_agg(n),'[]'::jsonb) from (
            select 'open_issue' n where v_scoped and i.status='awaiting_bu'
            union all select 'change_plan' where v_scoped and i.status='open'
            union all select 'submit_fix' where v_scoped and i.status='open'
            union all select 'hod_review' where i.status='hod_review' and public.can_hod_check(i.business_unit_id,i.submitted_by,i.opened_by)
            union all select 'compliance_review' where i.status='compliance_review' and (case when i.verifier='risk' and public.permission_enabled('page:orm') then v_role='risk_officer' else v_role in ('compliance_manager','head_compliance') end) and i.submitted_by<>v_me and i.opened_by is distinct from v_me and not exists (select 1 from public.workflow_decisions w
               where w.entity_type='control_issue' and w.entity_id=i.id and w.step='hod' and w.actor_user_id=v_me and w.metadata->>'file_id'=i.file_id::text)) a)) j
      from public.control_issues i join public.business_units b on b.id=i.business_unit_id
      left join public.cet_schedules s on s.id=i.schedule_id left join public.regulatory_clauses c on c.id=s.regulatory_clause_id left join public.regulatory_documents d on d.id=c.document_id
      where not v_scoped or i.business_unit_id=v_bu order by i.status='closed', i.issue_no desc limit 2000) q),'[]'::jsonb));
end $function$;

-- The PDFs of the made-up demo company are kept with the web page, not in storage. A client file always starts with a user id, so this path can only come from the demo loader.

CREATE OR REPLACE FUNCTION public.require_file(p_file uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.workflow_files f where f.id=p_file and f.storage_path='evidence/'||f.id||'.pdf') then return; end if;
  if not exists (select 1 from public.workflow_files f join storage.objects o on o.bucket_id='noventra-compliance-files' and o.name=f.storage_path where f.id=p_file) then
    raise exception 'The evidence file is missing. Return this item so that the Business Unit can send it again'; end if;
end $function$;

commit;
