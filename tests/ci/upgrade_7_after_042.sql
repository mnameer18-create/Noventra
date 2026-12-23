-- After 040-042 on a database that already holds data: every document was checked, remediation rules are untouched, new rules exist.
do $$ begin
  if exists (select 1 from public.regulatory_documents where effective_date_status='not_checked') then raise exception 'document not checked'; end if;
  if (select count(*) from public.escalation_rules where entity_type='remediation_action' and is_active and conditions ? 'stage') <> 6 then raise exception 'remediation rules changed'; end if;
  if (select count(*) from public.escalation_rules where entity_type='cet_test' and is_active) <> 6 or (select count(*) from public.escalation_rules where entity_type='control_issue' and is_active) <> 5 then raise exception 'new rules'; end if;
  if exists (select setting_key from public.automation_settings where status='active' group by 1 having count(*)>1) then raise exception 'two active settings'; end if;
  if not (public.run_reminder_cycle_v1('2027-06-01')->>'ok')::boolean then raise exception 'run failed'; end if;
end $$;
