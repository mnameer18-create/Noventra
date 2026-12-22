-- Old-style records present before 038: an extension with no requester, a pending extension past the PD date, evidence without a file.
do $$ declare a uuid[]; begin
  update public.regulatory_documents set effective_date='2027-04-01';
  select array_agg(id order by due_date) into a from public.remediation_actions;
  insert into public.remediation_date_extensions(action_id,current_due_date,requested_due_date,reason,requested_by) values
    (a[1],'2027-03-20','2027-06-20','no requester',null),(a[2],'2027-03-25','2027-05-25','normal','00000000-0000-0000-0000-000000000001');
  insert into public.evidence_items(action_id,title,description) values (a[1],'old','text only');
end $$;
