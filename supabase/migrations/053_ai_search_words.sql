-- 053: keep the search words of a question with the request, so that a missed clause can be explained, and read 24 clauses instead of 16.
begin;
alter table public.ai_requests add column if not exists search_words text;
create or replace function public.ai_sources_library(p_text text) returns jsonb language sql stable security definer set search_path = '' as $$
  with docs as materialized (
      select 'clause' kind, c.id, d.title||', clause '||c.clause_number title, c.page_start page, concat_ws(' ',case when c.review_status is distinct from 'confirmed' then '[Not yet confirmed by Compliance]' end,case c.classification when 'S' then '[Mandatory]' when 'G' then '[Guidance]' end,left(c.requirement_text,1500),left(c.guidance_text,600)) body,
        to_tsvector('pg_catalog.english',concat_ws(' ',c.section_title,c.clause_title,c.requirement_text,c.guidance_text)) v
        from public.regulatory_clauses c join public.regulatory_documents d on d.id=c.document_id where c.review_status is distinct from 'rejected' and not coalesce(public.is_test_document(d.document_code,d.title),false)
      union all select 'internal', s.id, concat_ws(', ',i.title,'section '||s.section_number), s.page_start, left(s.content,1200), to_tsvector('pg_catalog.english',concat_ws(' ',s.section_title,s.content))
        from public.internal_document_sections s join public.internal_documents i on i.id=s.internal_document_id),
    words as (select w from unnest(tsvector_to_array(to_tsvector('pg_catalog.english',left(p_text,3000)))) w limit 80),
    hits as materialized (select d.kind, d.id, w.w, length(d.v) len from docs d join words w on d.v @@ pg_catalog.quote_literal(w.w)::tsquery),
    weight as (select w, ln(1+(select count(*) from docs)::numeric/count(*)) x from hits group by w),
    ranked as (select h.kind, h.id, sum(x)/(1+ln(1+greatest(1,max(len)/60.0))) score, row_number() over (partition by h.kind order by sum(x)/(1+ln(1+greatest(1,max(len)/60.0))) desc, h.id) n from hits h join weight using (w) group by h.kind, h.id)
  select coalesce(jsonb_agg(jsonb_build_object('kind',d.kind,'id',d.id,'title',d.title,'page',d.page,'text',d.body) order by d.kind, r.score desc, d.id),'[]') from ranked r join docs d on d.kind=r.kind and d.id=r.id where r.n <= case r.kind when 'clause' then 24 else 8 end $$;
create or replace function public.ai_search_v1(p_request_id uuid, p_terms text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_q text; v_src jsonb;
begin
  perform public.require_app_permission('intelligence_ask');
  select question into v_q from public.ai_requests where id=p_request_id and user_id=auth.uid() and task='ask' and status='running';
  if not found then raise exception 'This AI request is not running'; end if;
  v_src := public.ai_sources_ask(v_q,left(coalesce(p_terms,''),800));
  update public.ai_requests set search_words=left(p_terms,800), sources=(select jsonb_agg(jsonb_build_object('ref',s->>'ref','kind',s->>'kind','title',s->>'title','page',s->'page','id',s->>'id','text_md5',md5(coalesce(s->>'text',''))) order by o) from jsonb_array_elements(v_src) with ordinality q(s,o)) where id=p_request_id;
  return v_src;
end $$;
notify pgrst, 'reload schema';
commit;
