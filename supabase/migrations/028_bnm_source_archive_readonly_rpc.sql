-- 028 — Read-only authenticated BNM source archive explorer.
-- Shows UNVERIFIED page-extracted text, never approved/verbatim regulatory clauses.
-- Not a replacement for REG-02 completeness checks or the original source PDF.
begin;
create or replace function public.get_bnm_source_archive_v1(
 p_document_key text default null,
 p_page integer default 1
)
returns jsonb
language plpgsql stable security definer
set search_path to ''
as $$
declare
 v_doc record;
 v_page record;
 v_list jsonb;
begin
 perform public.require_app_permission('page:regulatory');
 if p_page is null or p_page < 1 or p_page > 5000 then
  raise exception 'Invalid source page' using errcode='invalid_parameter_value';
 end if;
 select d.id,d.document_key,d.title,d.pdf_pages,d.ingestion_status,d.source_pdf_stored
 into v_doc from public.bnm_source_documents d
 where p_document_key is null or d.document_key=p_document_key
 order by d.title asc limit 1;
 select coalesce(jsonb_agg(to_jsonb(t) order by t.title),'[]'::jsonb)
 into v_list
 from (
   select d.document_key,d.title,d.issue_date,d.pdf_pages,d.ingestion_status,
          d.source_pdf_stored,d.completeness_note,
          count(p.id)::integer as staged_pages,
          count(p.id) filter(where p.qa_status='verified')::integer as verified_pages
   from public.bnm_source_documents d
   left join public.bnm_source_pages p on p.document_id=d.id
   group by d.id
 ) t;
 if v_doc.id is null then
  return jsonb_build_object('documents',v_list,'selected_document_key',null,'source_page',null);
 end if;
 select p.pdf_page,p.extracted_text,p.qa_status,p.extraction_method
 into v_page from public.bnm_source_pages p
 where p.document_id=v_doc.id and p.pdf_page=p_page;
 return jsonb_build_object(
  'documents',v_list,
  'selected_document_key',v_doc.document_key,
  'selected_title',v_doc.title,
  'selected_pdf_pages',v_doc.pdf_pages,
  'selected_ingestion_status',v_doc.ingestion_status,
  'source_page',case when v_page.pdf_page is null then null else
    jsonb_build_object('page',v_page.pdf_page,'text',v_page.extracted_text,
      'qa_status',v_page.qa_status,'extraction_method',v_page.extraction_method) end
 );
end;
$$;
revoke all on function public.get_bnm_source_archive_v1(text,integer) from public,anon,authenticated;
grant execute on function public.get_bnm_source_archive_v1(text,integer) to authenticated,service_role;
comment on function public.get_bnm_source_archive_v1(text,integer) is
'Protected, page-indexed BNM source archive. Content is NOT clause-verified and must not be used as compliance certification.';
commit;
