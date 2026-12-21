-- 030 — Read-only candidate marker explorer, fully review-labelled.
begin;
create or replace function public.get_bnm_source_clause_candidates_v1(p_document_key text)
returns jsonb
language plpgsql stable security definer
set search_path to ''
as $$
declare v_total integer;
declare v_items jsonb;
begin
 perform public.require_app_permission('page:regulatory');
 if p_document_key is null or length(p_document_key)>40 then
  raise exception 'Select a source document' using errcode='invalid_parameter_value';
 end if;
 select count(*) into v_total
 from public.bnm_source_clause_candidates c
 join public.bnm_source_documents d on d.id=c.document_id
 where d.document_key=p_document_key;
 select coalesce(jsonb_agg(to_jsonb(t) order by t.pdf_page,t.clause_number),'[]'::jsonb)
 into v_items
 from (
  select c.pdf_page,c.clause_number,c.classification,c.review_status
  from public.bnm_source_clause_candidates c
  join public.bnm_source_documents d on d.id=c.document_id
  where d.document_key=p_document_key
  order by c.pdf_page,c.clause_number
  limit 500
 ) t;
 return jsonb_build_object('document_key',p_document_key,'count',v_total,
   'items',v_items,'coverage_status','incomplete_unverified_candidate_index');
end;
$$;
revoke all on function public.get_bnm_source_clause_candidates_v1(text) from public,anon,authenticated;
grant execute on function public.get_bnm_source_clause_candidates_v1(text) to authenticated,service_role;
comment on function public.get_bnm_source_clause_candidates_v1(text) is 'S/G candidate anchors only. Does not imply full obligation extraction, classification validity or appendix coverage.';
commit;
