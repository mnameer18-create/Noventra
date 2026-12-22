-- 038 — Remediation workflow, flow v8 steps 5–9 (DEC-001, DEC-005 to DEC-008).
--   * BU response (remediated / claimed compliant) with a PDF and a note, without n8n.
--   * HOD check, then Compliance review: reject, verified, or verified and continue with CET.
--   * Extension chain: HOD -> Compliance (warning if past the PD effective date) -> Head of Compliance.
--   * If the maker is the HOD, or the unit has no other active HOD, the Head of Compliance does the HOD check.
--   * One append-only decision trail for every workflow step, plus the audit log.
--   * Evidence files: reviewers can open them; a submitted file can no longer be deleted by its uploader.
-- The older one-step route is closed: old evidence can only be returned to the BU, which then uses the new steps.
-- So on a live environment, apply this together with the new Remediation screen.
begin;

-- 1. Shared: decision trail and evidence files -------------------------------------------------
create table if not exists public.workflow_decisions (
  id bigint generated always as identity primary key,
  entity_type text not null check (entity_type in ('remediation_submission','remediation_extension','cet_test','cet_schedule','control_issue')),
  entity_id uuid not null,
  step text not null,
  decision text not null,
  comment text,
  actor_user_id uuid not null,
  actor_role text not null,
  metadata jsonb not null default '{}'::jsonb,
  decided_at timestamptz not null default clock_timestamp()
);
create index if not exists workflow_decisions_entity_idx on public.workflow_decisions(entity_type, entity_id, id);

create or replace function public.workflow_decisions_guard()
returns trigger language plpgsql set search_path = '' as $$
begin raise exception 'Workflow decisions are append-only'; end $$;
drop trigger if exists workflow_decisions_append_only on public.workflow_decisions;
create trigger workflow_decisions_append_only before update or delete on public.workflow_decisions
  for each row execute function public.workflow_decisions_guard();
drop trigger if exists workflow_decisions_no_truncate on public.workflow_decisions;
create trigger workflow_decisions_no_truncate before truncate on public.workflow_decisions
  for each statement execute function public.workflow_decisions_guard();

create table if not exists public.workflow_files (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in ('remediation_action','cet_test','control_issue')),
  entity_id uuid not null,
  business_unit_id uuid references public.business_units(id),
  storage_path text not null unique,
  file_name text not null,
  size_bytes bigint,
  uploaded_by uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists workflow_files_entity_idx on public.workflow_files(entity_type, entity_id);

create table if not exists public.remediation_submissions (
  id uuid primary key default gen_random_uuid(),
  action_id uuid not null references public.remediation_actions(id),
  round_no integer not null,
  response_type text not null check (response_type in ('remediated','claimed_compliant')),
  note text not null check (length(trim(note)) > 0),
  file_id uuid not null references public.workflow_files(id),
  evidence_id uuid not null references public.evidence_items(id),
  stage text not null default 'hod_review' check (stage in ('hod_review','compliance_review','returned','rejected','verified','verified_cet')),
  submitted_by uuid not null,
  submitted_at timestamptz not null default now(),
  completed_at timestamptz,
  unique (action_id, round_no)
);
create unique index if not exists remediation_submissions_one_open on public.remediation_submissions(action_id)
  where stage in ('hod_review','compliance_review');
create index if not exists remediation_submissions_evidence_idx on public.remediation_submissions(evidence_id);

alter table public.remediation_date_extensions
  add column if not exists stage text not null default 'hod',
  add column if not exists pd_effective_date date,
  add column if not exists past_effective_date boolean;   -- null = the policy document has no effective date
update public.remediation_date_extensions set stage = 'done' where status <> 'pending';
update public.remediation_date_extensions x set pd_effective_date = d.effective_date, past_effective_date = x.requested_due_date > d.effective_date
  from public.remediation_actions a join public.gap_assessment_findings f on f.id=a.finding_id
  join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id
 where a.id = x.action_id and x.status = 'pending' and x.pd_effective_date is null;
alter table public.remediation_date_extensions drop constraint if exists remediation_date_extensions_status_check;
alter table public.remediation_date_extensions add constraint remediation_date_extensions_status_check
  check (status in ('pending','approved','rejected','cancelled'));
-- Nobody may review a request with no recorded requester, so it would block the action for good.
with x as (update public.remediation_date_extensions set status='cancelled', stage='done', reviewed_at=now(),
    reviewer_comment='Cancelled by migration 038: the requester was not recorded. Please request again.'
  where status='pending' and requested_by is null returning id, action_id)
insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,metadata)
select 'system','remediation_extension_cancelled','remediation_date_extension',x.id::text,'compliance',jsonb_build_object('action_id',x.action_id,'source','migration 038') from x;
alter table public.remediation_date_extensions drop constraint if exists remediation_date_extensions_stage_check;
alter table public.remediation_date_extensions add constraint remediation_date_extensions_stage_check
  check (stage in ('hod','compliance','head_compliance','done'));

-- 2. CET schedule and test records (used here by "verified and continue with CET"; workflow in 039) ---
create table if not exists public.cet_schedules (
  id uuid primary key default gen_random_uuid(),
  control_title text not null,
  regulatory_clause_id uuid references public.regulatory_clauses(id),
  finding_id uuid references public.gap_assessment_findings(id),
  source_action_id uuid references public.remediation_actions(id),
  business_unit_id uuid not null references public.business_units(id),
  anchor_date date not null,   -- first due date; every cycle is counted from it, so month ends stay month ends
  frequency text not null check (frequency in ('monthly','quarterly','half_yearly','yearly')),
  status text not null default 'active' check (status in ('active','retirement_requested','retired')),
  created_by uuid not null,
  created_at timestamptz not null default now(),
  retirement_reason text,
  retirement_requested_by uuid,
  retired_by uuid,
  retired_at timestamptz,
  check (retired_by is null or retired_by <> retirement_requested_by)
);
create unique index if not exists cet_schedules_one_per_clause on public.cet_schedules(regulatory_clause_id, business_unit_id)
  where status <> 'retired';
create index if not exists cet_schedules_bu_idx on public.cet_schedules(business_unit_id);
create index if not exists cet_schedules_action_idx on public.cet_schedules(source_action_id);

create table if not exists public.cet_tests (
  id uuid primary key default gen_random_uuid(),
  schedule_id uuid not null references public.cet_schedules(id),
  test_no integer not null,
  kind text not null default 'cycle' check (kind in ('cycle','retest')),
  due_date date not null,
  status text not null default 'due' check (status in ('due','submitted','passed','failed','cancelled')),
  note text,
  file_id uuid references public.workflow_files(id),
  submitted_by uuid,
  submitted_at timestamptz,
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_comment text,
  created_at timestamptz not null default now(),
  unique (schedule_id, test_no),
  check (reviewed_by is null or reviewed_by <> submitted_by)
);
create unique index if not exists cet_tests_one_open on public.cet_tests(schedule_id) where status in ('due','submitted');

alter table public.workflow_decisions enable row level security;
alter table public.workflow_files enable row level security;
alter table public.remediation_submissions enable row level security;
alter table public.cet_schedules enable row level security;
alter table public.cet_tests enable row level security;
revoke all on table public.workflow_decisions, public.workflow_files, public.remediation_submissions, public.cet_schedules, public.cet_tests
  from public, anon, authenticated, service_role;

-- 3. Permissions ----------------------------------------------------------------------------------
-- The HOD needs the maker rights too, for units where the HOD is also the BU owner (DEC-007).
insert into public.role_permissions(role, permission) values
  ('bu_head','hod_verify'),('head_compliance','hod_verify'),
  ('bu_head','evidence_upload'),('bu_head','extension_request'),('bu_head','extension_review')
on conflict do nothing;
delete from public.role_permissions where role='compliance_executive' and permission='extension_request';  -- the BU asks for extensions (DEC-006)

-- 4. Helpers --------------------------------------------------------------------------------------
create or replace function public.malaysia_today()
returns date language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Kuala_Lumpur')::date $$;

-- Text without surrounding spaces, tabs or line breaks; null when nothing is left.
create or replace function public.clean_text(p text)
returns text language sql immutable set search_path = '' as $$ select nullif(regexp_replace(p,'^\s+|\s+$','','g'),'') $$;

create or replace function public.require_date(p_date date, p_min date, p_max date, p_what text)
returns void language plpgsql immutable set search_path = '' as $$
begin if p_date is null or p_date < p_min or p_date > p_max then
  raise exception '% must be between % and %', p_what, to_char(p_min,'DD Mon YYYY'), to_char(p_max,'DD Mon YYYY'); end if; end $$;

create or replace function public.workflow_log(p_type text, p_id uuid, p_step text, p_decision text, p_comment text, p_meta jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role,metadata)
  values (p_type,p_id,p_step,p_decision,public.clean_text(p_comment),auth.uid(),public.current_app_role(),coalesce(p_meta,'{}'::jsonb));
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
  values (auth.uid(),'user',p_type||'_'||p_step||'_'||p_decision,p_type,p_id::text,'compliance',
    jsonb_build_object('step',p_step,'decision',p_decision,'comment',public.clean_text(p_comment)),coalesce(p_meta,'{}'::jsonb));
end $$;

create or replace function public.require_comment(p_comment text, p_what text)
returns void language plpgsql immutable set search_path = '' as $$
begin if public.clean_text(p_comment) is null then raise exception 'A comment is required to %', p_what; end if; end $$;

-- True when the caller may do the HOD check: the unit's HOD, but never the maker or (for issues) the author of the plan.
-- The Head of Compliance covers it only when the unit has no other active HOD.
create or replace function public.can_hod_check(p_bu uuid, p_maker uuid, p_author uuid default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select r.user_id <> p_maker and r.user_id is distinct from p_author and case r.role
      when 'bu_head' then r.business_unit_id = p_bu
      when 'head_compliance' then not exists (select 1 from public.user_roles h where h.role='bu_head' and h.is_active
                                               and h.business_unit_id = p_bu and h.user_id <> p_maker and h.user_id is distinct from p_author)
      else false end
    from public.user_roles r where r.user_id = auth.uid() and r.is_active), false)
$$;

create or replace function public.require_hod_check(p_bu uuid, p_maker uuid, p_author uuid default null)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() = p_maker or auth.uid() = p_author then raise exception 'Segregation of duties: you cannot check your own work' using errcode='check_violation'; end if;
  if not public.can_hod_check(p_bu, p_maker, p_author) then
    raise exception 'Access denied: this step belongs to the HOD of the Business Unit (or the Head of Compliance when there is no other active HOD)' using errcode='insufficient_privilege';
  end if;
end $$;

-- The response step belongs to the Business Unit that owns the record.
create or replace function public.require_bu_member(p_bu uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if public.current_app_role() not in ('bu_maker','bu_head') or public.current_app_bu() is distinct from p_bu then
    raise exception 'Access denied: only the responsible Business Unit can do this' using errcode='insufficient_privilege';
  end if;
end $$;

-- Records an uploaded PDF against a workflow item. The type is the one storage recorded at upload; the file's content is not inspected.
create or replace function public.accept_workflow_file(p_file jsonb, p_type text, p_id uuid, p_bu uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_path text := nullif(trim(p_file->>'storage_path'),''); v_name text := nullif(trim(p_file->>'file_name'),''); v_meta jsonb; v_id uuid;
begin
  if v_path is null or v_name is null then raise exception 'A PDF file is required'; end if;
  if split_part(v_path,'/',1) <> auth.uid()::text then raise exception 'The file must be uploaded by you'; end if;
  select coalesce(o.metadata,'{}'::jsonb) into v_meta from storage.objects o where o.bucket_id='noventra-compliance-files' and o.name=v_path;
  if not found then raise exception 'The uploaded file was not found'; end if;
  if lower(v_name) not like '%.pdf' or lower(v_path) not like '%.pdf' or v_meta->>'mimetype' is distinct from 'application/pdf' then
    raise exception 'Only PDF files are accepted';
  end if;
  if exists (select 1 from public.evidence_items e where e.storage_path = v_path) then raise exception 'This file has already been submitted'; end if;
  begin
    insert into public.workflow_files(entity_type,entity_id,business_unit_id,storage_path,file_name,size_bytes,uploaded_by)
    values (p_type,p_id,p_bu,v_path,v_name,(v_meta->>'size')::bigint,auth.uid()) returning id into v_id;
  exception when unique_violation then raise exception 'This file has already been submitted';
  end;
  return v_id;
end $$;

-- A file can still be deleted in the instant before its submission is saved, so every approval checks that it is there.
create or replace function public.require_file(p_file uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.workflow_files f join storage.objects o on o.bucket_id='noventra-compliance-files' and o.name=f.storage_path where f.id=p_file) then
    raise exception 'The evidence file is missing. Return this item so that the Business Unit can send it again'; end if;
end $$;

create or replace function public.workflow_trail(p_type text, p_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('step',d.step,'decision',d.decision,'comment',d.comment,'by',u.email,'role',d.actor_role,
           'at',d.decided_at,'details',d.metadata) order by d.id),'[]'::jsonb)
    from public.workflow_decisions d left join auth.users u on u.id = d.actor_user_id where d.entity_type=p_type and d.entity_id=p_id
$$;

create or replace function public.workflow_file_json(p_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('file_name',f.file_name,'storage_path',f.storage_path,'size_bytes',f.size_bytes,'uploaded_by',u.email,'uploaded_at',f.created_at)
    from public.workflow_files f left join auth.users u on u.id=f.uploaded_by where f.id=p_id
$$;

create or replace function public.cet_interval(p_frequency text)
returns interval language sql immutable set search_path = '' as $$
  select case p_frequency when 'monthly' then interval '1 month' when 'quarterly' then interval '3 months'
                          when 'half_yearly' then interval '6 months' when 'yearly' then interval '1 year' end
$$;

-- 5. Storage: reviewers can open evidence; submitted files cannot be deleted --------------------------
create or replace function public.can_read_evidence_file(p_path text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles r
     where r.user_id = auth.uid() and r.is_active and r.role in ('head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker')
       and (exists (select 1 from public.workflow_files f where f.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or f.business_unit_id = r.business_unit_id))
         or exists (select 1 from public.evidence_items e join public.remediation_actions a on a.id = e.action_id where e.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or a.owner_business_unit_id = r.business_unit_id))))
$$;
create or replace function public.is_submitted_file(p_path text)
returns boolean language sql stable security definer set search_path = '' as $$
  -- Answers only for the caller's own folder.
  select split_part(p_path,'/',1) = auth.uid()::text and (
         exists (select 1 from public.workflow_files f where f.storage_path = p_path)
      or exists (select 1 from public.evidence_items e where e.storage_path = p_path)
      or exists (select 1 from public.cet_evidence_items c where c.storage_path = p_path)
      or exists (select 1 from public.secure_upload_jobs j where j.storage_path = p_path and j.status <> 'failed'))
$$;
drop policy if exists noventra_evidence_select_scoped on storage.objects;
create policy noventra_evidence_select_scoped on storage.objects for select to authenticated
  using (bucket_id='noventra-compliance-files' and public.can_read_evidence_file(name));
drop policy if exists noventra_upload_delete_own on storage.objects;
create policy noventra_upload_delete_own on storage.objects for delete to authenticated
  using (bucket_id='noventra-compliance-files' and (storage.foldername(name))[1]=(select auth.uid())::text and not public.is_submitted_file(name));

-- 6. BU response, HOD check, Compliance review ----------------------------------------------------------
create or replace function public.submit_remediation_response_v1(p_action_id uuid, p_response_type text, p_note text, p_file jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a public.remediation_actions%rowtype; v_file uuid; v_ev uuid; v_id uuid; v_round int; v_type text := lower(trim(p_response_type));
begin
  perform public.require_app_permission('evidence_upload');
  select * into a from public.remediation_actions where id = p_action_id for update;
  if not found then raise exception 'Remediation action not found'; end if;
  perform public.require_bu_member(a.owner_business_unit_id);
  if a.status in ('closed','cancelled') then raise exception 'This action is already closed'; end if;
  if v_type is null or v_type not in ('remediated','claimed_compliant') then raise exception 'Choose remediated or claimed_compliant'; end if;
  if public.clean_text(p_note) is null then raise exception 'A note is required'; end if;
  if exists (select 1 from public.remediation_submissions s where s.action_id=a.id and s.stage in ('hod_review','compliance_review')) then
    raise exception 'A response for this action is already under review';
  end if;
  if exists (select 1 from public.evidence_items e where e.action_id=a.id and e.review_status='pending_review' and e.uploaded_by is not null) then
    raise exception 'Older evidence is waiting: Compliance must return it first';
  end if;
  if exists (select 1 from public.remediation_date_extensions x where x.action_id=a.id and x.status='pending') then
    raise exception 'An extension request is still open for this action';
  end if;
  v_file := public.accept_workflow_file(p_file,'remediation_action',a.id,a.owner_business_unit_id);
  insert into public.evidence_items(action_id,finding_id,evidence_type,title,description,file_name,storage_path,evidence_date,uploaded_by,review_status,submitted_at,metadata)
  select a.id,a.finding_id,'document',f.file_name,public.clean_text(p_note),f.file_name,f.storage_path,public.malaysia_today(),auth.uid(),'pending_review',now(),'{"source":"workflow_v8"}'
    from public.workflow_files f where f.id=v_file returning id into v_ev;
  select coalesce(max(round_no),0)+1 into v_round from public.remediation_submissions where action_id=a.id;
  insert into public.remediation_submissions(action_id,round_no,response_type,note,file_id,evidence_id,submitted_by)
  values (a.id,v_round,v_type,public.clean_text(p_note),v_file,v_ev,auth.uid()) returning id into v_id;
  update public.remediation_actions set status='pending_validation', submitted_for_validation_at=now(), submitted_by=auth.uid(),
    completion_percent=100, updated_at=now() where id=a.id;
  perform public.workflow_log('remediation_submission',v_id,'bu','submitted',p_note,jsonb_build_object('action_id',a.id,'round',v_round,'response_type',v_type));
  return jsonb_build_object('ok',true,'submission_id',v_id,'action_id',a.id,'round',v_round,'stage','hod_review');
end $$;

create or replace function public.review_remediation_hod_v1(p_submission_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.remediation_submissions%rowtype; a public.remediation_actions%rowtype; v text := lower(trim(p_decision));
begin
  perform public.require_app_permission('hod_verify');
  select * into s from public.remediation_submissions where id=p_submission_id for update;
  if not found then raise exception 'Response not found'; end if;
  select * into a from public.remediation_actions where id=s.action_id for update;
  perform public.require_hod_check(a.owner_business_unit_id, s.submitted_by);
  if a.status in ('closed','cancelled') then raise exception 'This action is already closed'; end if;
  if s.stage <> 'hod_review' then raise exception 'This response is not waiting for the HOD'; end if;
  if v is null or v not in ('verified','returned') then raise exception 'Decision must be verified or returned'; end if;
  if v = 'returned' then
    perform public.require_comment(p_comment,'return a response');
    update public.remediation_submissions set stage='returned', completed_at=now() where id=s.id;
    update public.evidence_items set review_status='rejected', reviewed_by=auth.uid(), reviewed_at=now(), reviewer_comment=public.clean_text(p_comment) where id=s.evidence_id;
    update public.remediation_actions set status='returned', updated_at=now() where id=a.id;
  else
    perform public.require_file(s.file_id);
    update public.remediation_submissions set stage='compliance_review' where id=s.id;
    update public.remediation_actions set updated_at=now() where id=a.id;
  end if;
  perform public.workflow_log('remediation_submission',s.id,'hod',v,p_comment,jsonb_build_object('action_id',a.id));
  return jsonb_build_object('ok',true,'submission_id',s.id,'action_id',a.id,'stage',case v when 'verified' then 'compliance_review' else 'returned' end);
end $$;

create or replace function public.create_cet_schedule(p_action public.remediation_actions, p_frequency text, p_first_due date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_clause uuid; v_today date := public.malaysia_today(); v_max date := (public.malaysia_today() + public.cet_interval(p_frequency))::date; v_due date := coalesce(p_first_due, v_max);
begin
  if p_frequency is null or p_frequency not in ('monthly','quarterly','half_yearly','yearly') then
    raise exception 'Choose a CET frequency: monthly, quarterly, half_yearly or yearly';
  end if;
  perform public.require_date(v_due, v_today+1, v_max, 'The first CET due date');
  if p_action.owner_business_unit_id is null then raise exception 'The action has no Business Unit, so CET cannot be scheduled'; end if;
  select f.regulatory_clause_id into v_clause from public.gap_assessment_findings f where f.id=p_action.finding_id;
  if exists (select 1 from public.cet_schedules s where s.regulatory_clause_id=v_clause and s.business_unit_id=p_action.owner_business_unit_id and s.status<>'retired') then
    raise exception 'CET is already running for this clause and Business Unit; choose verified instead';
  end if;
  insert into public.cet_schedules(control_title,regulatory_clause_id,finding_id,source_action_id,business_unit_id,anchor_date,frequency,created_by)
  values (p_action.action_title,v_clause,p_action.finding_id,p_action.id,p_action.owner_business_unit_id,v_due,p_frequency,auth.uid()) returning id into v_id;
  insert into public.cet_tests(schedule_id,test_no,due_date) values (v_id,1,v_due);
  perform public.workflow_log('cet_schedule',v_id,'compliance','scheduled',null,jsonb_build_object('action_id',p_action.id,'frequency',p_frequency,'first_due',v_due));
  return v_id;
end $$;

create or replace function public.review_remediation_compliance_v1(p_submission_id uuid, p_decision text, p_comment text default null,
  p_cet_frequency text default null, p_cet_first_due date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.remediation_submissions%rowtype; a public.remediation_actions%rowtype; v text := lower(trim(p_decision)); v_sched uuid;
begin
  perform public.require_app_permission('closure_verify');
  select * into s from public.remediation_submissions where id=p_submission_id for update;
  if not found then raise exception 'Response not found'; end if;
  if s.stage <> 'compliance_review' then raise exception 'This response is not waiting for Compliance'; end if;
  if v is null or v not in ('rejected','verified','verified_cet') then raise exception 'Decision must be rejected, verified or verified_cet'; end if;
  if auth.uid() = s.submitted_by or exists (select 1 from public.workflow_decisions d where d.entity_type='remediation_submission' and d.entity_id=s.id
       and d.step='hod' and d.actor_user_id=auth.uid()) then
    raise exception 'Segregation of duties: you already acted on this response' using errcode='check_violation';
  end if;
  if v <> 'verified_cet' and (p_cet_frequency is not null or p_cet_first_due is not null) then raise exception 'A CET frequency only applies to verified_cet'; end if;
  select * into a from public.remediation_actions where id=s.action_id for update;
  if a.status in ('closed','cancelled') then raise exception 'This action is already closed'; end if;
  if v = 'rejected' then
    perform public.require_comment(p_comment,'reject a response');
    update public.evidence_items set review_status='rejected', reviewed_by=auth.uid(), reviewed_at=now(), reviewer_comment=public.clean_text(p_comment) where id=s.evidence_id;
    update public.remediation_actions set status='returned', updated_at=now() where id=a.id;
  else
    perform public.require_file(s.file_id);
    if v = 'verified_cet' then v_sched := public.create_cet_schedule(a, lower(trim(p_cet_frequency)), p_cet_first_due); end if;
    update public.evidence_items set review_status='approved', reviewed_by=auth.uid(), reviewed_at=now(), reviewer_comment=public.clean_text(p_comment) where id=s.evidence_id;
    update public.remediation_actions set status='closed', validated_at=now(), validated_by=auth.uid(), closed_at=now(),
      closure_comment=public.clean_text(p_comment), updated_at=now() where id=a.id;
    update public.gap_assessment_findings set status='remediated', updated_at=now() where id=a.finding_id;
  end if;
  update public.remediation_submissions set stage=v, completed_at=now() where id=s.id;
  perform public.workflow_log('remediation_submission',s.id,'compliance',v,p_comment,jsonb_build_object('action_id',a.id,'cet_schedule_id',v_sched));
  return jsonb_build_object('ok',true,'submission_id',s.id,'action_id',a.id,'stage',v,'cet_schedule_id',v_sched);
end $$;

-- 7. Extension chain (same call names as before, so the current screens keep working) ---------------------
create or replace function public.request_remediation_extension_live_v1(p_action_id uuid, p_requested_due_date date, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v jsonb; v_eff date; v_id uuid; a public.remediation_actions%rowtype;
begin
  perform public.require_app_permission('extension_request');
  select * into a from public.remediation_actions where id=p_action_id for update;   -- same lock as submitting a response
  if not found then raise exception 'Remediation action not found'; end if;
  perform public.require_bu_member(a.owner_business_unit_id);
  if a.status in ('closed','cancelled') then raise exception 'This action is already closed'; end if;
  if public.clean_text(p_reason) is null then raise exception 'Extension reason is required'; end if;
  perform public.require_date(p_requested_due_date, greatest(coalesce(a.revised_due_date,a.due_date)+1, public.malaysia_today()),
    greatest(coalesce(a.revised_due_date,a.due_date), public.malaysia_today())+1095, 'The requested date');
  if exists (select 1 from public.remediation_submissions s where s.action_id=p_action_id and s.stage in ('hod_review','compliance_review')) then
    raise exception 'A response for this action is already under review';
  end if;
  v := public.request_remediation_extension_v1(p_action_id, p_requested_due_date, p_reason, auth.uid());
  v_id := (v->>'extension_id')::uuid;
  select d.effective_date into v_eff from public.gap_assessment_findings f
    join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where f.id=a.finding_id;
  update public.remediation_date_extensions set stage='hod', pd_effective_date=v_eff, past_effective_date=(p_requested_due_date > v_eff) where id=v_id;
  perform public.workflow_log('remediation_extension',v_id,'bu','requested',p_reason,jsonb_build_object('action_id',p_action_id,'requested_due_date',p_requested_due_date));
  return v || jsonb_build_object('stage','hod','past_effective_date',p_requested_due_date > v_eff,'pd_effective_date',v_eff);
end $$;

create or replace function public.review_remediation_extension_live_v1(p_extension_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x public.remediation_date_extensions%rowtype; a public.remediation_actions%rowtype; v text := lower(trim(p_decision)); v_role text := public.current_app_role(); v_next text;
begin
  perform public.require_app_permission('extension_review');
  select * into x from public.remediation_date_extensions where id=p_extension_id for update;
  if not found then raise exception 'Extension request not found'; end if;
  if x.status <> 'pending' then raise exception 'Extension request has already been reviewed'; end if;
  select * into a from public.remediation_actions where id=x.action_id for update;
  if a.status in ('closed','cancelled') then raise exception 'This action is already closed'; end if;
  if v is null or v not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
  if x.requested_by is null then raise exception 'Segregation of duties: the requester is not recorded' using errcode='check_violation'; end if;
  if auth.uid() = x.requested_by then raise exception 'Segregation of duties: the requester cannot review their own work' using errcode='check_violation'; end if;
  -- One person decides one step. The only exception: the Head of Compliance who covered a missing HOD still gives the final approval.
  if exists (select 1 from public.workflow_decisions d where d.entity_type='remediation_extension' and d.entity_id=x.id and d.actor_user_id=auth.uid()
       and not (d.step='hod' and d.actor_role='head_compliance' and x.stage='head_compliance')) then
    raise exception 'Segregation of duties: you already acted on this extension' using errcode='check_violation'; end if;
  if x.stage = 'hod' then
    if not public.can_hod_check(a.owner_business_unit_id, x.requested_by) then
      raise exception 'This extension is waiting for the HOD of the Business Unit' using errcode='insufficient_privilege'; end if;
    v_next := 'compliance';
  elsif x.stage = 'compliance' then
    if v_role is distinct from 'compliance_manager' then raise exception 'This extension is waiting for Compliance (Compliance Manager)' using errcode='insufficient_privilege'; end if;
    v_next := 'head_compliance';
  else
    if v_role is distinct from 'head_compliance' then raise exception 'This extension is waiting for the Head of Compliance' using errcode='insufficient_privilege'; end if;
    v_next := 'done';
  end if;
  perform public.workflow_log('remediation_extension',x.id,x.stage,v,p_comment,
    jsonb_build_object('action_id',a.id,'requested_due_date',x.requested_due_date,'past_effective_date',x.past_effective_date));
  if v = 'rejected' then
    perform public.require_comment(p_comment,'reject an extension');
    perform public.review_remediation_extension_v1(x.id,'rejected',p_comment,auth.uid());
    v_next := 'done';
  elsif v_next = 'done' then
    perform public.review_remediation_extension_v1(x.id,'approved',p_comment,auth.uid());
  end if;
  update public.remediation_date_extensions set stage=v_next where id=x.id;
  return jsonb_build_object('ok',true,'extension_id',x.id,'action_id',a.id,'decision',v,'stage',v_next,
    'status',case when v='rejected' then 'rejected' when v_next='done' then 'approved' else 'pending' end,
    'effective_due_date',(select coalesce(revised_due_date,due_date) from public.remediation_actions where id=a.id));
end $$;

-- The unit can take back its own request, so an action never waits for a reviewer who is not there.
create or replace function public.withdraw_remediation_extension_v1(p_extension_id uuid, p_comment text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare x public.remediation_date_extensions%rowtype; v_bu uuid;
begin
  perform public.require_app_permission('extension_request');
  select * into x from public.remediation_date_extensions where id=p_extension_id for update;
  if not found then raise exception 'Extension request not found'; end if;
  select a.owner_business_unit_id into v_bu from public.remediation_actions a where a.id=x.action_id;
  perform public.require_bu_member(v_bu);
  if x.status <> 'pending' then raise exception 'Extension request has already been reviewed'; end if;
  perform public.require_comment(p_comment,'withdraw a request');
  update public.remediation_date_extensions set status='cancelled', stage='done', reviewed_at=now(), reviewer_comment=public.clean_text(p_comment) where id=x.id;
  perform public.workflow_log('remediation_extension',x.id,'bu','withdrawn',p_comment,jsonb_build_object('action_id',x.action_id));
  return jsonb_build_object('ok',true,'extension_id',x.id,'status','cancelled');
end $$;

-- 8. The older one-step route is closed (DEC-001, DEC-007) ---------------------------------------------------
create or replace function public.review_remediation_evidence_live_v1(p_evidence_id uuid, p_decision text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_app_permission('evidence_review');
  if exists (select 1 from public.remediation_submissions s where s.evidence_id=p_evidence_id)
     or exists (select 1 from public.evidence_items e join public.remediation_submissions s on s.action_id=e.action_id
                 where e.id=p_evidence_id and s.stage in ('hod_review','compliance_review')) then
    raise exception 'This action follows the HOD and Compliance review steps';
  end if;
  if lower(trim(p_decision)) is distinct from 'rejected' then
    raise exception 'Older evidence can only be rejected. The Business Unit then responds again so that the HOD can check it';
  end if;
  if exists (select 1 from public.evidence_items e join public.remediation_actions a on a.id=e.action_id where e.id=p_evidence_id and a.status in ('closed','cancelled')) then
    raise exception 'This action is already closed'; end if;
  perform public.require_comment(p_comment,'reject evidence');
  return public.review_remediation_evidence_v1(p_evidence_id, 'rejected', p_comment, auth.uid());
end $$;
create or replace function public.verify_remediation_closure_live_v1(p_action_id uuid, p_comment text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_app_permission('closure_verify');
  raise exception 'Actions are closed through the HOD and Compliance review steps';
end $$;
create or replace function public.register_secure_upload_v1(p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_module text := lower(coalesce(trim(p_payload->>'module_key'),''));
begin
  if v_module = 'regulatory' then perform public.require_app_permission('regulatory_upload');
  elsif v_module = 'internal' then perform public.require_app_permission('internal_upload');
  elsif v_module = 'evidence' then raise exception 'Evidence is now sent with the response on the Remediation page';
  else raise exception 'Invalid upload module';
  end if;
  return public.register_secure_upload_core_v1(p_payload);
end $$;
-- The server key (n8n) could submit, approve, extend and close with any reviewer name.
revoke all on function public.submit_remediation_evidence_v1(jsonb), public.review_remediation_evidence_v1(uuid,text,text,uuid),
  public.request_remediation_extension_v1(uuid,date,text,uuid), public.review_remediation_extension_v1(uuid,text,text,uuid),
  public.verify_remediation_closure_v1(uuid,text,uuid) from public, anon, authenticated, service_role;

-- 9. Read model for the Remediation screen ---------------------------------------------------------------------
create or replace function public.get_remediation_workflow_v1(p_action_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_role text; v_bu uuid; v_me uuid := auth.uid(); v_scoped boolean;
begin
  perform public.require_app_permission('page:remediation');
  v_role := public.current_app_role(); v_bu := public.current_app_bu(); v_scoped := v_role in ('bu_head','bu_maker');
  return jsonb_build_object(
    'counts', (select jsonb_build_object(
        'open', count(*) filter (where a.status not in ('closed','cancelled')),
        'awaiting_hod', count(*) filter (where s.stage='hod_review'),
        'awaiting_compliance', count(*) filter (where s.stage='compliance_review'),
        'returned', count(*) filter (where a.status='returned'),
        'overdue', count(*) filter (where a.status not in ('closed','cancelled') and coalesce(a.revised_due_date,a.due_date) < public.malaysia_today()),
        'pending_extensions', count(*) filter (where exists (select 1 from public.remediation_date_extensions x where x.action_id=a.id and x.status='pending')),
        'closed', count(*) filter (where a.status='closed'))
      from public.remediation_actions a left join public.remediation_submissions s on s.action_id=a.id and s.stage in ('hod_review','compliance_review')
      where not v_scoped or a.owner_business_unit_id=v_bu),
    'actions', coalesce((select jsonb_agg(q.j order by q.done, q.due, q.id) from (
      select a.id, a.status in ('closed','cancelled') done, coalesce(a.revised_due_date,a.due_date) due,
        jsonb_build_object('action_id',a.id,'title',a.action_title,'description',a.action_description,'severity',a.severity,'status',a.status,
          'business_unit',b.name,'due_date',a.due_date,'effective_due_date',coalesce(a.revised_due_date,a.due_date),
          'days_overdue',case when a.status in ('closed','cancelled') then 0 else greatest(0, public.malaysia_today()-coalesce(a.revised_due_date,a.due_date)) end,
          'clause_number',c.clause_number,'classification',c.classification,'document_title',d.title,'document_code',d.document_code,
          'waiting_for',case when a.status in ('closed','cancelled') then null when cur.stage='hod_review' then 'HOD' when cur.stage='compliance_review' then 'Compliance'
             when x.stage='hod' then 'HOD' when x.stage='compliance' then 'Compliance' when x.stage='head_compliance' then 'Head of Compliance' else 'BU owner' end,
          'submissions',coalesce((select jsonb_agg(jsonb_build_object('submission_id',s.id,'round',s.round_no,'response_type',s.response_type,'note',s.note,'stage',s.stage,
              'submitted_at',s.submitted_at,'file',public.workflow_file_json(s.file_id),'trail',public.workflow_trail('remediation_submission',s.id)) order by s.round_no desc)
              from public.remediation_submissions s where s.action_id=a.id),'[]'::jsonb),
          'old_evidence',coalesce((select jsonb_agg(jsonb_build_object('evidence_id',ev.id,'title',ev.title,'file_name',ev.file_name,'storage_path',ev.storage_path))
              from public.evidence_items ev where ev.action_id=a.id and ev.review_status='pending_review' and ev.uploaded_by is not null
               and not exists (select 1 from public.remediation_submissions s where s.evidence_id=ev.id)),'[]'::jsonb),
          'extensions',coalesce((select jsonb_agg(jsonb_build_object('extension_id',e.id,'current_due_date',e.current_due_date,'requested_due_date',e.requested_due_date,'reason',e.reason,
              'status',e.status,'stage',e.stage,'past_effective_date',e.past_effective_date,'pd_effective_date',e.pd_effective_date,
              'trail',public.workflow_trail('remediation_extension',e.id)) order by e.requested_at desc)
              from public.remediation_date_extensions e where e.action_id=a.id),'[]'::jsonb),
          'available_actions',(select coalesce(jsonb_agg(n),'[]'::jsonb) from (
              select 'submit_response' n where v_scoped and a.status not in ('closed','cancelled') and cur.id is null and x.id is null
                 and not exists (select 1 from public.evidence_items ev where ev.action_id=a.id and ev.review_status='pending_review' and ev.uploaded_by is not null)
              union all select 'request_extension' where v_scoped and a.status not in ('closed','cancelled') and cur.id is null and x.id is null
              union all select 'withdraw_extension' where v_scoped and x.id is not null
              union all select 'return_old_evidence' where cur.id is null and a.status not in ('closed','cancelled') and v_role in ('compliance_executive','compliance_manager','head_compliance')
                 and exists (select 1 from public.evidence_items ev where ev.action_id=a.id and ev.review_status='pending_review' and ev.uploaded_by is not null and ev.uploaded_by<>v_me)
              union all select 'hod_review' where cur.stage='hod_review' and public.can_hod_check(a.owner_business_unit_id,cur.submitted_by)
              union all select 'compliance_review' where cur.stage='compliance_review' and v_role in ('compliance_manager','head_compliance') and cur.submitted_by<>v_me
                 and not exists (select 1 from public.workflow_decisions w where w.entity_type='remediation_submission' and w.entity_id=cur.id and w.step='hod' and w.actor_user_id=v_me)
              union all select 'extension_review' where x.requested_by is not null and x.requested_by<>v_me
                 and not exists (select 1 from public.workflow_decisions w where w.entity_type='remediation_extension' and w.entity_id=x.id and w.actor_user_id=v_me
                   and not (w.step='hod' and w.actor_role='head_compliance' and x.stage='head_compliance')) and (
                 (x.stage='hod' and public.can_hod_check(a.owner_business_unit_id,x.requested_by)) or (x.stage='compliance' and v_role='compliance_manager')
                 or (x.stage='head_compliance' and v_role='head_compliance'))) t)) j
      from public.remediation_actions a
      left join public.business_units b on b.id=a.owner_business_unit_id
      left join public.gap_assessment_findings f on f.id=a.finding_id
      left join public.regulatory_clauses c on c.id=f.regulatory_clause_id
      left join public.regulatory_documents d on d.id=c.document_id
      left join public.remediation_submissions cur on cur.action_id=a.id and cur.stage in ('hod_review','compliance_review')
      left join lateral (select e.* from public.remediation_date_extensions e where e.action_id=a.id and e.status='pending' order by e.requested_at desc limit 1) x on true
      where (p_action_id is null or a.id=p_action_id) and (not v_scoped or a.owner_business_unit_id=v_bu)
      order by a.status in ('closed','cancelled'), coalesce(a.revised_due_date,a.due_date), a.id limit 200) q),'[]'::jsonb));
end $$;

revoke all on function public.workflow_decisions_guard(), public.malaysia_today(), public.workflow_log(text,uuid,text,text,text,jsonb), public.require_comment(text,text),
  public.can_hod_check(uuid,uuid,uuid), public.require_hod_check(uuid,uuid,uuid), public.clean_text(text), public.require_file(uuid), public.require_date(date,date,date,text), public.require_bu_member(uuid), public.accept_workflow_file(jsonb,text,uuid,uuid),
  public.workflow_trail(text,uuid), public.workflow_file_json(uuid), public.cet_interval(text), public.can_read_evidence_file(text), public.is_submitted_file(text),
  public.create_cet_schedule(public.remediation_actions,text,date),
  public.submit_remediation_response_v1(uuid,text,text,jsonb), public.review_remediation_hod_v1(uuid,text,text),
  public.review_remediation_compliance_v1(uuid,text,text,text,date), public.get_remediation_workflow_v1(uuid), public.withdraw_remediation_extension_v1(uuid,text)
  from public, anon, authenticated, service_role;
grant execute on function public.submit_remediation_response_v1(uuid,text,text,jsonb), public.review_remediation_hod_v1(uuid,text,text),
  public.review_remediation_compliance_v1(uuid,text,text,text,date), public.get_remediation_workflow_v1(uuid), public.withdraw_remediation_extension_v1(uuid,text),
  public.can_read_evidence_file(text), public.is_submitted_file(text) to authenticated;   -- the last two only answer yes/no for storage rules

notify pgrst, 'reload schema';
commit;
