-- 052: the AI finds the right clauses. Found in the first test with real answers (26 Dec 2026): a question on recovery time missed the BNM clause on downtime,
-- because common words counted as much as rare ones and the clause uses other words. Now rare words count more, and the AI first suggests other words for the same thing.
begin;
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
  select coalesce(jsonb_agg(jsonb_build_object('kind',d.kind,'id',d.id,'title',d.title,'page',d.page,'text',d.body) order by d.kind, r.score desc, d.id),'[]') from ranked r join docs d on d.kind=r.kind and d.id=r.id where r.n <= case r.kind when 'clause' then 16 else 8 end $$;

drop function if exists public.ai_sources_ask(text);
create or replace function public.ai_sources_ask(p_question text, p_terms text default '') returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare q tsquery := public.ai_query(p_question); d jsonb := public.get_dashboard_records_v1(); v_unit boolean := public.is_unit_user(); t date := public.malaysia_today(); r jsonb; f text;
begin
  with all_ as (
    select 'action' kind, i, coalesce(i->>'title','') title, i->>'bu' bu, i->>'status' st, (i->>'due')::date due, i->>'action_id' id from jsonb_array_elements(d->'items') i where i->>'action_id' is not null
    union all select 'cet', i, coalesce(i->>'title',''), i->>'bu', i->>'status', (i->>'due')::date, i->>'id' from jsonb_array_elements(d->'tests') i
    union all select 'issue', i, coalesce(i->>'title',''), i->>'bu', i->>'status', (i->>'due')::date, i->>'id' from jsonb_array_elements(d->'issues') i),
  named as (select a.*, b.name unit, a.st not in ('closed','verified','passed','failed','cancelled','retired') is_open from all_ a left join public.business_units b on b.id::text=a.bu),
  ranked as (select n.*, n.is_open and n.due<t late, case when q is null then 0 else ts_rank(to_tsvector('pg_catalog.english',concat_ws(' ',n.title,n.unit,n.kind,n.st,n.i->>'severity')),q) end rel from named n),
  pick as (select * from ranked order by rel>0 desc, late desc nulls last, is_open desc, rel desc, due nulls last limit 40),
  figures as (select string_agg(format('%s: %s open, %s overdue, %s in total',case kind when 'action' then 'Remediation actions' when 'cet' then 'Control tests (CET)' else 'Control Issues' end,o,l,n),'. ' order by kind) s
     from (select kind,count(*) filter (where is_open) o,count(*) filter (where late) l,count(*) n from ranked group by kind) z),
  units as (select string_agg(format('%s: %s open, %s overdue',coalesce(unit,'No unit'),o,l),'. ' order by l desc,o desc) s from (select unit,count(*) filter (where is_open) o,count(*) filter (where late) l from ranked group by unit) z),
  posture as (select string_agg(p||' '||n,', ' order by p) s from (select replace(i->>'posture','_',' ') p,count(*) n from jsonb_array_elements(d->'items') i where i->>'posture' is not null group by 1) z)
  select jsonb_build_array(jsonb_build_object('kind','figures','title','Noventra figures on '||to_char(t,'FMDD Mon YYYY')||case when v_unit then ' (own Business Unit only)' else ' (all Business Units)' end,
      'text',concat_ws('. ',(select s from figures),'By Business Unit: '||(select s from units),'Clause results: '||(select s from posture),'Test documents may be included in these figures')))
    || coalesce((select jsonb_agg(jsonb_build_object('kind',kind,'id',id,'title',title,'text',concat_ws('; ','Business Unit: '||coalesce(unit,'none'),'severity: '||(i->>'severity'),'status: '||replace(st,'_',' '),'due: '||due,case when late then 'OVERDUE by '||(t-due)||' days' end))
       order by rel desc, late desc nulls last, due nulls last) from pick),'[]') into r;
  if not v_unit and public.user_has_app_permission(auth.uid(),'page:regulatory') then r := r || public.ai_sources_library(concat_ws(' ',p_question,p_terms)); end if;
  return public.ai_number(r);
end $$;

-- Second step of a question: search again with the words the AI suggested. Only for the person's own request, while it is running.
create or replace function public.ai_search_v1(p_request_id uuid, p_terms text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_q text; v_src jsonb;
begin
  perform public.require_app_permission('intelligence_ask');
  select question into v_q from public.ai_requests where id=p_request_id and user_id=auth.uid() and task='ask' and status='running';
  if not found then raise exception 'This AI request is not running'; end if;
  v_src := public.ai_sources_ask(v_q,left(coalesce(p_terms,''),600));
  update public.ai_requests set sources=(select jsonb_agg(jsonb_build_object('ref',s->>'ref','kind',s->>'kind','title',s->>'title','page',s->'page','id',s->>'id','text_md5',md5(coalesce(s->>'text',''))) order by o) from jsonb_array_elements(v_src) with ordinality q(s,o)) where id=p_request_id;
  return v_src;
end $$;
revoke all on function public.ai_sources_library(text), public.ai_sources_ask(text,text), public.ai_search_v1(uuid,text) from public, anon, authenticated;
grant execute on function public.ai_search_v1(uuid,text) to authenticated;
notify pgrst, 'reload schema';
commit;
