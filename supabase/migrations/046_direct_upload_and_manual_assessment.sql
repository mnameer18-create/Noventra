-- 046: a working Compliance module without AI. A policy document can be read in the browser and stored as clauses; a gap assessment can be filled in by people.
-- Every clause still needs a second person to confirm it, and every assessed result still needs a second person to decide it. Safe to run again.
begin;

alter table public.gap_assessment_findings add column if not exists assessor_outcome text, add column if not exists assessed_by uuid references auth.users(id), add column if not exists assessed_at timestamptz;
do $$ begin if not exists (select 1 from pg_constraint where conname='gap_findings_assessor_outcome_check') then
  alter table public.gap_assessment_findings add constraint gap_findings_assessor_outcome_check check (assessor_outcome is null or (assessor_outcome in ('compliant','partially_compliant','non_compliant','not_applicable') and assessed_by is not null and assessed_at is not null)); end if; end $$;

-- A finding waiting for a person has no AI suggestion, so none may be made up for it.
create or replace function public.preserve_ai_proposed_outcome() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op='INSERT' then if new.status is distinct from 'to_assess' then new.ai_proposed_outcome := coalesce(new.ai_proposed_outcome,new.outcome); end if;
  else new.ai_proposed_outcome := old.ai_proposed_outcome; end if;
  return new;
end $$;

-- Stores the clauses that the browser read from the uploaded PDF. Uses the same checks, second-person rule and date reading as the workflow upload.
create or replace function public.import_regulatory_document_v1(p_job_id uuid, p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare j public.secure_upload_jobs%rowtype; v_pages int; v_n int; v_clauses jsonb;
begin
  perform public.require_app_permission('regulatory_upload');
  select * into j from public.secure_upload_jobs where id=p_job_id and uploaded_by=auth.uid() and module_key='regulatory' for update;
  if not found then raise exception 'Upload not found'; end if;
  if j.status<>'uploaded' then raise exception 'This upload was already processed'; end if;
  if jsonb_typeof(p_payload->'clauses') is distinct from 'array' then raise exception 'No clauses were found in this document'; end if;
  v_n := jsonb_array_length(p_payload->'clauses');
  if v_n=0 then raise exception 'No clauses were found in this document'; end if;
  if v_n>3000 or length(p_payload::text)>6000000 then raise exception 'This document is too large to add in one go. Please split it'; end if;
  if public.clean_text(p_payload->>'title') is null then raise exception 'Enter the document title'; end if;
  if public.clean_text(p_payload->>'source_org') is null then raise exception 'Enter who issued the document'; end if;
  if coalesce(p_payload->>'page_count','') !~ '^[1-9][0-9]{0,3}$' then raise exception 'The number of pages is missing'; end if;
  v_pages := (p_payload->>'page_count')::int;
  if exists (select 1 from jsonb_array_elements(p_payload->'clauses') c where jsonb_typeof(c)<>'object' or length(c->>'requirement_text')>60000 or length(c->>'clause_number')>60
      or coalesce(c->>'page_start','') !~ '^[0-9]{1,4}$' or coalesce(c->>'page_end','') !~ '^[0-9]{1,4}$') then raise exception 'A clause could not be read correctly'; end if;
  if exists (select 1 from jsonb_array_elements(p_payload->'clauses') c group by btrim(c->>'clause_number') having count(*)>1) then raise exception 'Two clauses have the same number'; end if;
  if nullif(p_payload->>'effective_date','') is not null then perform public.require_date((p_payload->>'effective_date')::date, date '1950-01-01', public.malaysia_today()+5475, 'The effective date'); end if;
  select jsonb_agg(jsonb_build_object('clause_number',btrim(c->>'clause_number'),'section_title',left(public.clean_text(c->>'section_title'),300),'requirement_text',c->>'requirement_text',
    'page_start',c->>'page_start','page_end',c->>'page_end','classification',coalesce(c->>'classification','unclassified')) order by o) into v_clauses from jsonb_array_elements(p_payload->'clauses') with ordinality t(c,o);
  perform public.claim_secure_upload_job_v1(j.id, auth.uid());
  return public.ingest_regulatory_document_v1(jsonb_build_object('request_id','secure-upload-'||j.id,'storage_path',j.storage_path,'file_name',j.file_name,
    'title',public.clean_text(p_payload->>'title'),'document_code',public.clean_text(p_payload->>'document_code'),'version_label',public.clean_text(p_payload->>'version_label'),'source_org',public.clean_text(p_payload->>'source_org'),
    'effective_date',p_payload->>'effective_date','checksum_sha256',p_payload->>'checksum_sha256','clauses',v_clauses,
    'metadata',jsonb_build_object('extraction_method','secure_ui_upload_source_lines','extraction_reader','browser','page_count',v_pages,'processed_page_count',v_pages,'appendices_left_out',coalesce(p_payload->>'appendices_left_out','false')='true')));
end $$;

-- Confirms several clauses at once. Each one goes through the normal review, so the second-person rule and the audit record stay the same.
create or replace function public.confirm_regulatory_clauses_v1(p_clause_ids uuid[], p_applicability text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c record; n int := 0;
begin
  perform public.require_app_permission('clause_review');
  if coalesce(cardinality(p_clause_ids),0)=0 then raise exception 'Select at least one clause'; end if;
  if cardinality(p_clause_ids)>200 then raise exception 'Confirm up to 200 clauses at a time'; end if;
  if p_applicability is null or p_applicability not in ('applicable','partially_applicable','not_applicable') then raise exception 'Choose whether the clauses apply'; end if;
  if p_applicability='not_applicable' then perform public.require_comment(p_reason,'mark clauses as not applicable'); end if;
  for c in select x.id,x.classification,x.review_status from public.regulatory_clauses x where x.id=any(p_clause_ids) order by x.id loop
    if c.review_status in ('confirmed','rejected') then raise exception 'One of these clauses was already reviewed. Refresh the page'; end if;
    perform public.review_regulatory_clause_v2(c.id,'confirmed',p_applicability,c.classification,public.clean_text(p_reason)); n := n+1;
  end loop;
  if n=0 then raise exception 'Clauses not found'; end if;
  return jsonb_build_object('ok',true,'confirmed',n);
end $$;

-- Starts an assessment that people fill in: one line for every confirmed clause that applies.
create or replace function public.create_manual_gap_assessment_v1(p_document_id uuid, p_business_unit_id uuid, p_title text, p_scope text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d public.regulatory_documents%rowtype; v_bu text; v_id uuid; n int;
begin
  perform public.require_app_permission('internal_upload');
  select * into d from public.regulatory_documents where id=p_document_id for update;
  if not found then raise exception 'Document not found'; end if;
  select name into v_bu from public.business_units where id=p_business_unit_id and is_active;
  if v_bu is null then raise exception 'Choose a Business Unit'; end if;
  if public.clean_text(p_title) is null then raise exception 'Enter a title'; end if;
  if exists (select 1 from public.gap_assessments where regulatory_document_id=d.id and business_unit_id=p_business_unit_id and metadata->>'method'='manual' and status not in ('approved','closed','cancelled')) then
    raise exception 'An assessment of this document for this Business Unit is still open'; end if;
  insert into public.gap_assessments(title,regulatory_document_id,regulatory_document_version_id,scope,business_unit,business_unit_id,status,started_at,created_by,metadata)
    values (left(public.clean_text(p_title),200),d.id,(select id from public.regulatory_document_versions where document_id=d.id and is_current order by created_at desc limit 1),public.clean_text(p_scope),v_bu,p_business_unit_id,'in_progress',now(),auth.uid(),'{"method":"manual"}') returning id into v_id;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,status) select v_id,c.id,'to_assess' from public.regulatory_clauses c
    where c.document_id=d.id and c.review_status='confirmed' and c.applicability_status in ('applicable','partially_applicable');
  get diagnostics n = row_count;
  if n=0 then raise exception 'Confirm the clauses that apply in the Regulatory Library first'; end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state) values (auth.uid(),'user','gap_assessment_started','gap_assessment',v_id::text,'compliance_gap_assessment',jsonb_build_object('clauses',n,'business_unit',v_bu,'method','manual'));
  return jsonb_build_object('ok',true,'assessment_id',v_id,'clauses',n);
end $$;

create or replace function public.record_gap_assessment_v1(p_finding_id uuid, p_outcome text, p_existing_control text, p_gap_description text, p_rationale text)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
  update public.gap_assessment_findings set assessor_outcome=p_outcome, assessed_by=auth.uid(), assessed_at=now(), existing_control=public.clean_text(p_existing_control),
    gap_description=case when p_outcome in ('partially_compliant','non_compliant') then public.clean_text(p_gap_description) end, assessor_rationale=public.clean_text(p_rationale),
    finding_summary=case when p_outcome in ('partially_compliant','non_compliant') then left(public.clean_text(p_gap_description),160) end, status='pending_review', updated_at=now() where id=f.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata) values (auth.uid(),'user','gap_finding_assessed','gap_assessment_finding',f.id::text,'compliance_gap_assessment',
    jsonb_build_object('status',f.status,'outcome',f.assessor_outcome),jsonb_build_object('status','pending_review','outcome',p_outcome),jsonb_build_object('comment',public.clean_text(p_rationale)));
  return jsonb_build_object('ok',true,'finding_id',f.id,'status','pending_review');
end $$;

create or replace function public.review_gap_finding_live_v1(p_finding_id uuid, p_outcome text, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare f public.gap_assessment_findings%rowtype;
begin
  perform public.require_app_permission('gap_review');
  select * into f from public.gap_assessment_findings where id=p_finding_id for update;
  if f.status in ('confirmed','remediated') then raise exception 'This decision is already confirmed. Reopen it with a reason first.'; end if;
  if f.status='to_assess' then raise exception 'Fill in the assessment first'; end if;
  if f.assessed_by=auth.uid() then raise exception 'A different person must confirm your assessment' using errcode='42501'; end if;
  if f.assessor_outcome is not null and lower(btrim(p_outcome)) is distinct from f.assessor_outcome then perform public.require_comment(p_comment,'change the assessed result'); end if;
  return public.review_gap_assessment_finding_v1(p_finding_id, p_outcome, p_comment);
end $$;

-- Everyone who may use the Regulatory Library can open the original policy document, not only the person who added it.
create or replace function public.can_read_evidence_file(p_path text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_roles r
     where r.user_id = auth.uid() and r.is_active and r.role in ('head_compliance','compliance_manager','compliance_executive','bu_head','bu_maker')
       and (exists (select 1 from public.workflow_files f where f.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or f.business_unit_id = r.business_unit_id))
         or exists (select 1 from public.evidence_items e join public.remediation_actions a on a.id = e.action_id where e.storage_path = p_path
                     and (r.role not in ('bu_head','bu_maker') or a.owner_business_unit_id = r.business_unit_id))))
    or (exists (select 1 from public.regulatory_documents d where d.storage_path = p_path) and public.user_has_app_permission(auth.uid(),'page:regulatory'))
$$;

-- The Gap Assessment page: who assessed what, and which documents are ready to assess.
do $$ declare d text := pg_get_functiondef('public.get_gap_assessment_workspace_v2(uuid)'::regprocedure); n text; begin
  if d not like '%assessor_outcome%' then
    n := replace(d, E'          f.ai_proposed_outcome,\n          f.finding_summary,', E'          f.ai_proposed_outcome,\n          f.assessor_outcome,\n          f.assessed_at,\n          (select u.email from auth.users u where u.id = f.assessed_by) as assessed_by_email,\n          coalesce(f.assessed_by = auth.uid(),false) as assessed_by_me,\n          coalesce(a.metadata->>''method'','''') = ''manual'' as manual,\n          f.finding_summary,');
    n := replace(n, E'    ''business_units'', coalesce((', E'    ''ready_documents'', coalesce((select jsonb_agg(jsonb_build_object(''id'',q.id,''title'',q.title,''clauses'',q.n) order by q.title) from (\n      select d.id, d.title, count(*) n from public.regulatory_documents d join public.regulatory_clauses c on c.document_id = d.id and c.review_status = ''confirmed'' and c.applicability_status in (''applicable'',''partially_applicable'')\n      group by d.id) q), ''[]''::jsonb),\n    ''business_units'', coalesce((');
    if n not like '%assessed_by_me%' or n not like '%ready_documents%' then raise exception 'get_gap_assessment_workspace_v2 is not the version this migration expects'; end if;
    execute n;
  end if; end $$;

revoke all on function public.import_regulatory_document_v1(uuid,jsonb), public.confirm_regulatory_clauses_v1(uuid[],text,text), public.create_manual_gap_assessment_v1(uuid,uuid,text,text), public.record_gap_assessment_v1(uuid,text,text,text,text), public.preserve_ai_proposed_outcome() from public, anon, authenticated, service_role;
grant execute on function public.import_regulatory_document_v1(uuid,jsonb), public.confirm_regulatory_clauses_v1(uuid[],text,text), public.create_manual_gap_assessment_v1(uuid,uuid,text,text), public.record_gap_assessment_v1(uuid,text,text,text,text) to authenticated;

notify pgrst, 'reload schema';
commit;
