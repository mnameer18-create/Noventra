do $$ declare v text; begin
  select string_agg(reason||':'||status||':'||stage||':'||coalesce(past_effective_date::text,'-'),', ' order by reason) into v from public.remediation_date_extensions;
  if v is distinct from 'no requester:cancelled:done:true, normal:pending:hod:true' then raise exception 'extensions after 038: %', v; end if;
  if (select count(*) from public.audit_events where action='remediation_extension_cancelled') <> 1 then raise exception 'cancelled extension not audited once'; end if;
  perform set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',true);
  select string_agg((j->>'title')||(j->>'available_actions'),' ' order by j->>'title') into v from jsonb_array_elements(public.get_remediation_workflow_v1()->'actions') j;
  if v is distinct from 'overdue["submit_response", "request_extension"] upcoming["withdraw_extension"]' then raise exception 'BU is blocked after the upgrade: %', v; end if;
end $$;
