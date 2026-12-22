-- Runs on a database at 035 (what Live has): the old engine sends real reminders. Kept, not rolled back.
insert into auth.users(id) select ('00000000-0000-0000-0000-00000000000'||i)::uuid from generate_series(1,3) i;
insert into public.user_roles(user_id,role,business_unit_id) values
 ('00000000-0000-0000-0000-000000000001','bu_maker',(select id from public.business_units where code='OPS')),
 ('00000000-0000-0000-0000-000000000002','bu_head',(select id from public.business_units where code='OPS')),
 ('00000000-0000-0000-0000-000000000003','head_compliance',null);
do $$ declare doc uuid; cl uuid; ga uuid; fi uuid; d date; begin
  insert into public.regulatory_documents(title,source_org) values ('SYNTHETIC','Test') returning id into doc;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (doc,'1','x') returning id into cl;
  insert into public.gap_assessments(title,regulatory_document_id) values ('SYNTHETIC',doc) returning id into ga;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (ga,cl,'non_compliant','confirmed') returning id into fi;
  insert into public.remediation_actions(finding_id,action_title,owner_business_unit,due_date) values (fi,'overdue','Operations','2027-03-20'),(fi,'upcoming','Operations','2027-03-25');
  for d in select generate_series('2027-03-10'::date,'2027-03-21','1 day')::date loop perform public.run_reminder_cycle_v1(d); end loop;
  if (select count(*) from public.reminders where status='sent') <> 5 then raise exception 'setup: old engine sent %', (select count(*) from public.reminders); end if;
end $$;
