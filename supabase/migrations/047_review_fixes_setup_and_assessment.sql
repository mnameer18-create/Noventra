-- 047: fixes from the independent review of 045-046.
--   * Dashboard and reports count every Business Unit's assessment, and a confirmed result stays until a newer one is confirmed.
--   * A reopened decision needs two people again. The person who added a document cannot confirm its effective date.
--   * A new invitation link can be made for a person who has not finished signing up. Renaming a Business Unit keeps its history together.
-- Safe to run again.
begin;

alter table public.gap_assessment_findings add column if not exists reopened_by uuid references auth.users(id), add column if not exists reopened_at timestamptz;

create or replace function public.reopen_gap_finding_v1(p_finding_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare f public.gap_assessment_findings%rowtype; v_manual boolean; v_status text;
begin
  perform public.require_app_permission('gap_reopen'); perform public.require_comment(p_reason,'reopen a confirmed decision');
  select * into f from public.gap_assessment_findings where id=p_finding_id for update;
  if not found then raise exception 'Gap finding not found'; end if;
  if coalesce(f.status,'') not in ('confirmed','remediated') then raise exception 'Only a confirmed decision can be reopened'; end if;
  if exists (select 1 from public.remediation_actions a where a.finding_id=f.id and a.status<>'cancelled') then
    raise exception 'This finding already has a remediation action, so the decision cannot be reopened'; end if;
  select coalesce(metadata->>'method','')='manual' into v_manual from public.gap_assessments where id=f.assessment_id;
  v_status := case when v_manual then 'to_assess' else 'pending_review' end;   -- a person's assessment is filled in again; the earlier text stays as a start
  update public.gap_assessment_findings set status=v_status, reopened_by=auth.uid(), reopened_at=now(), updated_at=now(),
    assessor_outcome=null, assessed_by=null, assessed_at=null where id=f.id;
  update public.gap_assessments set status='pending_review', approved_at=null, approved_by=null, updated_at=now() where id=f.assessment_id and status='approved';
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user','gap_decision_reopened','gap_assessment_finding',f.id::text,'compliance_gap_assessment',jsonb_build_object('status',f.status,'outcome',f.outcome,'assessor_outcome',f.assessor_outcome,'gap_description',f.gap_description),
    jsonb_build_object('status',v_status),jsonb_build_object('comment',public.clean_text(p_reason)));
  return jsonb_build_object('ok',true,'finding_id',f.id,'status',v_status);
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
  if f.assessed_by is null and f.reopened_by=auth.uid() then raise exception 'You reopened this decision, so a different person must decide it' using errcode='42501'; end if;
  if f.assessor_outcome is not null and lower(btrim(p_outcome)) is distinct from f.assessor_outcome then perform public.require_comment(p_comment,'change the assessed result'); end if;
  return public.review_gap_assessment_finding_v1(p_finding_id, p_outcome, p_comment);
end $$;

create or replace function public.confirm_regulatory_clauses_v1(p_clause_ids uuid[], p_applicability text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c record; n int := 0;
begin
  perform public.require_app_permission('clause_review');
  if coalesce(cardinality(p_clause_ids),0)=0 then raise exception 'Select at least one clause'; end if;
  if cardinality(p_clause_ids)>200 then raise exception 'Confirm up to 200 clauses at a time'; end if;
  if p_applicability is null or p_applicability not in ('applicable','partially_applicable','not_applicable') then raise exception 'Choose whether the clauses apply'; end if;
  if p_applicability='not_applicable' then perform public.require_comment(p_reason,'mark clauses as not applicable'); end if;
  for c in select x.id,x.classification,x.review_status from public.regulatory_clauses x where x.id=any(p_clause_ids) order by x.id for update loop
    if c.review_status in ('confirmed','rejected') then raise exception 'One of these clauses was already reviewed. Refresh the page'; end if;
    perform public.review_regulatory_clause_v2(c.id,'confirmed',p_applicability,c.classification,public.clean_text(p_reason)); n := n+1;
  end loop;
  if n=0 then raise exception 'Clauses not found'; end if;
  return jsonb_build_object('ok',true,'confirmed',n);
end $$;

-- First step of adding a person. An account that was never finished (no password chosen, or never signed in) can get a new link.
create or replace function public.record_user_invitation_v1(p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := lower(public.clean_text(p_email)); u record; v_type text := 'invite';
begin
  perform public.require_app_permission('admin_users');
  if v is null or length(v)>200 or v !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'Enter a valid email address'; end if;
  select id, last_sign_in_at, email_confirmed_at, coalesce(encrypted_password,'')<>'' has_password into u from auth.users where lower(email)=v;
  if found then
    if u.last_sign_in_at is not null and u.has_password then raise exception 'This person already has an account'; end if;
    if u.email_confirmed_at is not null then v_type := 'recovery'; end if;
  end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key) values (auth.uid(),'admin',case when u.id is null then 'user_invited' else 'user_invited_again' end,'user',v,'administration');
  return jsonb_build_object('ok',true,'email',v,'link_type',v_type);
end $$;

create function pg_temp.patch(p_fn regprocedure, p_done text, p_pairs text[]) returns void language plpgsql as $p$
declare d text := pg_get_functiondef(p_fn); i int;
begin
  if position(p_done in d)>0 then return; end if;   -- already changed
  for i in 1..array_length(p_pairs,1) loop
    if (length(d)-length(replace(d,p_pairs[i][1],'')))/length(p_pairs[i][1]) <> 1 then raise exception 'text % not found once in %', i, p_fn; end if;
    d := replace(d,p_pairs[i][1],p_pairs[i][2]);
  end loop;
  execute d;
end $p$;

-- One row per document. Each Business Unit's clause counts once: its newest confirmed result, or "not assessed" when there is none.
select pg_temp.patch('public.get_compliance_overview_v1(uuid)','gap_rows as (', array[
  [E'), latest as (select distinct on (g.regulatory_document_id) g.id, g.regulatory_document_id doc from public.gap_assessments g\n     join public.regulatory_documents d on d.id=g.regulatory_document_id where g.status<>''cancelled'' and not public.is_test_document(d.document_code,d.title) order by g.regulatory_document_id, g.created_at desc, g.id)',
   E'), gap_rows as (\n    select f.regulatory_clause_id clause, f.outcome, coalesce(f.status,'''') in (''confirmed'',''remediated'') ok, g.regulatory_document_id doc, coalesce(g.business_unit_id::text,lower(btrim(g.business_unit)),'''') unit, g.created_at, g.id gid,\n      bool_or(coalesce(f.status,'''') in (''confirmed'',''remediated'')) over (partition by g.id,f.regulatory_clause_id) decided\n      from public.gap_assessments g join public.regulatory_documents d on d.id=g.regulatory_document_id join public.gap_assessment_findings f on f.assessment_id=g.id\n     where g.status<>''cancelled'' and not public.is_test_document(d.document_code,d.title)\n  ), gap_ranked as (select r.*, dense_rank() over (partition by doc,unit,clause order by decided desc, created_at desc, gid) n, dense_rank() over (partition by doc,unit order by created_at desc, gid) newest from gap_rows r)'],
  ['''assessment_id'',l.id,''total'',count(f.id),', '''units'',count(distinct k.unit),''total'',count(*) filter (where k.n=1),'],
  ['count(f.id) filter (where f.outcome=''compliant'' and f.status in (''confirmed'',''remediated''))', 'count(*) filter (where k.n=1 and k.ok and k.outcome=''compliant'')'],
  ['count(f.id) filter (where f.outcome=''partially_compliant'' and f.status in (''confirmed'',''remediated''))', 'count(*) filter (where k.n=1 and k.ok and k.outcome=''partially_compliant'')'],
  ['count(f.id) filter (where f.outcome=''non_compliant'' and f.status in (''confirmed'',''remediated''))', 'count(*) filter (where k.n=1 and k.ok and k.outcome=''non_compliant'')'],
  ['count(f.id) filter (where f.outcome=''not_applicable'' and f.status in (''confirmed'',''remediated''))', 'count(*) filter (where k.n=1 and k.ok and k.outcome=''not_applicable'')'],
  ['count(f.id) filter (where coalesce(f.outcome,''not_assessed'')=''not_assessed'' or coalesce(f.status,'''') not in (''confirmed'',''remediated''))', 'count(*) filter (where k.n=1 and (not k.ok or coalesce(k.outcome,''not_assessed'')=''not_assessed''))'],
  ['count(f.id) filter (where coalesce(f.status,''draft'') not in (''confirmed'',''remediated''))', 'count(*) filter (where k.newest=1 and not k.ok)'],
  ['from latest l join public.regulatory_documents d on d.id=l.doc left join public.gap_assessment_findings f on f.assessment_id=l.id group by d.id,l.id) q)', 'from gap_ranked k join public.regulatory_documents d on d.id=k.doc group by d.id) q)']]);

select pg_temp.patch('public.get_phase9_dashboard_v1(uuid,jsonb)','''regulatory_pending''', array[
  ['''evidence_pending'',v_evidence,''pending_decisions'',v_pending)', '''evidence_pending'',v_evidence,''pending_decisions'',v_pending,''regulatory_pending'',(select count(*) from public.regulatory_clauses c where c.created_at>=v_since and c.review_status in (''ai_extracted'',''pending_review'',''review_required'')))']]);

select pg_temp.patch('public.get_audit_log_v1(text,text,date,date,bigint,boolean)','''reviewer_comment''', array[
  ['e.after_state->>''change_reason'') comment,', 'e.after_state->>''reviewer_comment'',e.after_state->>''change_reason'') comment,'],
  ['e.after_state->>''change_reason'','''')) like v_q', 'e.after_state->>''reviewer_comment'',e.after_state->>''change_reason'','''')) like v_q']]);

select pg_temp.patch('public.save_business_unit_v1(uuid,text,text,text,boolean)','set owner_business_unit=v_name', array[
  ['where id=p_id returning * into a; end if;', E'where id=p_id returning * into a;\n    if b.name<>v_name then   -- older records also keep the name as text\n      update public.remediation_actions set owner_business_unit=v_name where owner_business_unit_id=p_id or (owner_business_unit_id is null and owner_business_unit=b.name);\n      update public.gap_assessments set business_unit=v_name where business_unit_id=p_id or (business_unit_id is null and business_unit=b.name);\n      update public.internal_documents set owner_business_unit=v_name where owner_business_unit_id=p_id or (owner_business_unit_id is null and owner_business_unit=b.name);\n      update public.cet_assessments set business_unit=v_name where business_unit_id=p_id or (business_unit_id is null and business_unit=b.name);\n      update public.compliance_controls set owner_business_unit=v_name where owner_business_unit_id=p_id or (owner_business_unit_id is null and owner_business_unit=b.name);\n    end if;\n  end if;']]);

select pg_temp.patch('public.confirm_document_effective_date_v1(uuid,date,text)','added this document', array[
  ['  if p_effective_date is not null then perform', E'  if exists (select 1 from public.regulatory_document_versions x where x.document_id=v.id and x.is_current and x.created_by=auth.uid()) then raise exception ''You added this document, so a different person must confirm its date'' using errcode=''42501''; end if;\n  if p_effective_date is not null then perform']]);

-- Standard and Guidance guessed from words such as "must" are marked, so that the person who confirms them knows.
select pg_temp.patch('public.import_regulatory_document_v1(uuid,jsonb)','marks_suggested', array[
  ['''appendices_left_out'',coalesce(', '''marks_suggested'',coalesce(p_payload->>''marks_suggested'',''false'')=''true'',''appendices_left_out'',coalesce(']]);
select pg_temp.patch('public.get_regulatory_library_v2(uuid,boolean)','marks_suggested', array[
  [E'          d.effective_date_status,\n', E'          d.effective_date_status,\n          coalesce(d.metadata->>''marks_suggested'','''')=''true'' as marks_suggested,\n          exists (select 1 from public.regulatory_document_versions x where x.document_id=d.id and x.is_current and x.created_by=auth.uid()) as added_by_me,\n']]);
select pg_temp.patch('public.get_gap_assessment_workspace_v2(uuid)','reopened_by_me', array[
  [E'          f.assessor_outcome,\n', E'          f.assessor_outcome,\n          coalesce(f.reopened_by = auth.uid() and f.assessed_by is null,false) as reopened_by_me,\n']]);

revoke all on function public.reopen_gap_finding_v1(uuid,text), public.review_gap_finding_live_v1(uuid,text,text), public.confirm_regulatory_clauses_v1(uuid[],text,text), public.record_user_invitation_v1(text) from public, anon, service_role;
grant execute on function public.reopen_gap_finding_v1(uuid,text), public.review_gap_finding_live_v1(uuid,text,text), public.confirm_regulatory_clauses_v1(uuid[],text,text), public.record_user_invitation_v1(text) to authenticated;

notify pgrst, 'reload schema';
commit;
