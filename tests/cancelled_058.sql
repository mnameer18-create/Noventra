-- 058: cancelled work is out of view and still stored. Everything is rolled back.
begin;
insert into auth.users(id,email) values ('00000000-0000-0000-0058-000000000001','a58@example.test');
insert into public.user_roles(user_id,role) values ('00000000-0000-0000-0058-000000000001','compliance_manager');
do $$
declare d uuid; c uuid; g uuid; g2 uuid; f uuid; a uuid; s uuid; j jsonb; bu uuid := (select id from public.business_units where code='OPS'); k int;
begin
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0058-000000000001',true);
  insert into public.regulatory_documents(title,source_org,status) values('Doc 58','R','active') returning id into d;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values(d,'1.1','x') returning id into c;
  insert into public.gap_assessments(title,regulatory_document_id,status,business_unit_id) values('Old 58',d,'in_progress',bu) returning id into g;
  insert into public.gap_assessments(title,regulatory_document_id,status,business_unit_id) values('Kept 58',d,'in_progress',bu) returning id into g2;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values(g,c,'not_assessed','to_assess') returning id into f;
  insert into public.remediation_actions(finding_id,action_title,severity,status,due_date,owner_business_unit_id) values(f,'Act 58','low','open',current_date,bu) returning id into a;
  insert into public.cet_schedules(control_title,finding_id,regulatory_clause_id,business_unit_id,anchor_date,frequency,status,created_by) values('Cet 58',f,c,bu,current_date,'yearly','active','00000000-0000-0000-0058-000000000001') returning id into s;
  for k in 1..2 loop
    j := jsonb_build_array(public.get_gap_assessment_workspace_v2(null)->'assessments',public.get_remediation_workflow_v1(null)->'actions',public.get_cet_cycle_workspace_v1()->'schedules');
    if (j::text like '%Old 58%') is distinct from (k=1) or (j::text like '%Act 58%') is distinct from (k=1) or (j::text like '%Cet 58%') is distinct from (k=1) or j::text not like '%Kept 58%' then raise exception 'round %: wrong items in view', k; end if;
    update public.gap_assessments set status='cancelled' where id=g; update public.remediation_actions set status='cancelled' where id=a; update public.cet_schedules set status='retired' where id=s;
  end loop;
  if public.get_gap_assessment_workspace_v2(null)->>'selected_assessment_id'=g::text then raise exception 'a cancelled assessment opens first'; end if;
  if not exists(select 1 from public.gap_assessment_findings where id=f) then raise exception 'something was deleted'; end if;
end $$;
rollback;
