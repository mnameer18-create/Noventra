-- 051: one AI service for every page (DEC-040, provider chosen by the owner on 24 Dec 2026: OpenAI).
-- The database decides who may ask, what the AI may read, and when the monthly limit is reached. The Edge Function noventra-ai only passes this on.
-- The AI never writes to a compliance record. Safe to run again.
begin;

create table if not exists public.ai_requests(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, user_role text not null, business_unit_id uuid, task text not null, question text, entity_type text, entity_id uuid,
  sources jsonb not null default '[]', status text not null default 'running' check (status in ('running','done','failed')), model text, output jsonb, error text,
  input_tokens integer not null default 0, output_tokens integer not null default 0, cost_usd numeric(12,6) not null default 0, feedback text check (feedback in ('used','helpful','not_correct')), feedback_at timestamptz,
  created_at timestamptz not null default now(), finished_at timestamptz);
create index if not exists ai_requests_user on public.ai_requests(user_id, created_at desc);
create index if not exists ai_requests_created on public.ai_requests(created_at desc);
create index if not exists ai_requests_entity on public.ai_requests(entity_id, task, created_at desc);
alter table public.ai_requests enable row level security;
revoke all on public.ai_requests from public, anon, authenticated;
grant select, insert, update on public.ai_requests to service_role;

insert into public.automation_setting_catalog(setting_key,title,description,module_key,value_schema,default_value) values
 ('ai.service','AI assistant','Whether Noventra may ask the AI, the most it may cost in a calendar month, and how many requests one person may make in a day.','platform',
  '{"ai_enabled":{"type":"bool"},"monthly_limit_usd":{"type":"int","min":1,"max":1000},"requests_per_person_per_day":{"type":"int","min":1,"max":1000}}','{"ai_enabled":true,"monthly_limit_usd":20,"requests_per_person_per_day":100}') on conflict (setting_key) do nothing;
insert into public.role_permissions(role,permission) select r,p from unnest(array['bu_head','bu_maker']) r, unnest(array['page:ai','intelligence_ask']) p on conflict do nothing;

create or replace function public.ai_setting() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce((select s.value from public.automation_settings s where s.setting_key='ai.service' and s.status='active'),(select default_value from public.automation_setting_catalog where setting_key='ai.service')) $$;
create or replace function public.ai_spent_this_month() returns numeric language sql stable security definer set search_path = '' as $$
  -- A request that is still running counts as ten cents, so that many requests at once cannot pass the limit.
  select coalesce(sum(case when status='running' then case when created_at>now()-interval '10 minutes' then 0.10 else 0 end else cost_usd end),0) from public.ai_requests
   where created_at >= date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur' $$;
create or replace function public.ai_query(p_text text) returns tsquery language plpgsql immutable set search_path = '' as $$
begin return nullif(replace(plainto_tsquery('pg_catalog.english',left(p_text,2000))::text,' & ',' | '),'')::tsquery; exception when others then return null; end $$;

-- Every piece the AI may read becomes one numbered source: {ref, kind, title, text, page, id}.
create or replace function public.ai_number(p_rows jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(x || jsonb_build_object('ref','S'||o) order by o),'[]') from jsonb_array_elements(p_rows) with ordinality q(x,o) $$;

create or replace function public.ai_sources_ask(p_question text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
  if not v_unit and public.user_has_app_permission(auth.uid(),'page:regulatory') and q is not null then
    r := r || coalesce((select jsonb_agg(jsonb_build_object('kind','clause','id',id,'title',title||', clause '||clause_number,'page',page_start,'text',concat_ws(' ',case when review_status is distinct from 'confirmed' then '[Not yet confirmed by Compliance]' end,case classification when 'S' then '[Mandatory]' when 'G' then '[Guidance]' end,left(requirement_text,1500),left(guidance_text,600))) order by rk desc)
        from (select c.*, dd.title, ts_rank(to_tsvector('pg_catalog.english',concat_ws(' ',dd.title,c.section_title,c.clause_title,c.requirement_text,c.guidance_text)),q) rk from public.regulatory_clauses c join public.regulatory_documents dd on dd.id=c.document_id
          where c.review_status is distinct from 'rejected' and not coalesce(public.is_test_document(dd.document_code,dd.title),false) order by rk desc limit 12) z where rk>0),'[]')
      || coalesce((select jsonb_agg(jsonb_build_object('kind','internal','id',id,'title',concat_ws(', ',title,'section '||section_number),'page',page_start,'text',left(content,1200)) order by rk desc)
        from (select s.*, i.title, ts_rank(to_tsvector('pg_catalog.english',concat_ws(' ',i.title,s.section_title,s.content)),q) rk from public.internal_document_sections s join public.internal_documents i on i.id=s.internal_document_id order by rk desc limit 6) z where rk>0),'[]');
  end if;
  return public.ai_number(r);
end $$;

create or replace function public.ai_sources_gap(p_finding uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare f record; q tsquery; r jsonb; s jsonb;
begin
  select x.id, x.status, x.assessment_id, c.clause_number, c.requirement_text, c.guidance_text, c.classification, c.page_start, c.id clause, d.title, g.business_unit into f
    from public.gap_assessment_findings x join public.regulatory_clauses c on c.id=x.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id join public.gap_assessments g on g.id=x.assessment_id where x.id=p_finding;
  if not found then raise exception 'This clause was not found'; end if;
  if f.status in ('confirmed','remediated') then raise exception 'This clause is already decided'; end if;
  if not exists (select 1 from public.gap_assessment_sources where assessment_id=f.assessment_id) then raise exception 'Add an internal document first, so that the AI has something to compare'; end if;
  q := public.ai_query(f.requirement_text);
  r := jsonb_build_array(jsonb_build_object('kind','clause','id',f.clause,'title',f.title||', clause '||f.clause_number,'page',f.page_start,'text',concat_ws(' ',case f.classification when 'S' then '[Mandatory]' when 'G' then '[Guidance]' end,left(f.requirement_text,8000),left(f.guidance_text,3000))));
  select coalesce(jsonb_agg(jsonb_build_object('kind','internal','id',id,'title',concat_ws(', ',title,'section '||section_number,section_title),'page',page_start,'text',left(content,4000)) order by sc desc, rk desc),'[]') into s from (
    select i.*, idoc.title, coalesce(g.score,0) sc, case when q is null then 0 else ts_rank(to_tsvector('pg_catalog.english',concat_ws(' ',i.section_title,i.content)),q) end rk
      from public.gap_assessment_sources src join public.internal_documents idoc on idoc.id=src.internal_document_id join public.internal_document_sections i on i.internal_document_id=idoc.id
      left join public.gap_section_suggestions g on g.finding_id=f.id and g.section_id=i.id where src.assessment_id=f.assessment_id order by coalesce(g.score,0) desc, rk desc limit 8) z;
  return public.ai_number(r || s);
end $$;

create or replace function public.ai_begin_v1(p_task text, p_input jsonb default '{}') returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_set jsonb := public.ai_setting(); v_role text := public.current_app_role(); v_need text; v_src jsonb; v_q text := public.clean_text(p_input->>'question'); v_id uuid; v_req uuid; v_kind text; j jsonb; a date; z date; v_out jsonb := '{}';
begin
  v_need := case p_task when 'ask' then 'intelligence_ask' when 'gap_suggest' then 'gap_review' when 'action_draft' then 'finding_create' when 'explain_action' then 'page:remediation' when 'issue_draft' then 'page:issues' when 'report_summary' then 'page:reports' when 'document_summary' then 'page:regulatory' end;
  if v_need is null then raise exception 'Unknown AI task'; end if;
  perform public.require_app_permission('intelligence_ask');  -- gone when the client switches the AI module off
  perform public.require_app_permission(v_need);
  if not coalesce((v_set->>'ai_enabled')::boolean,false) then raise exception 'The AI assistant is switched off. The Head of Compliance can switch it on in Setup'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('noventra_ai'));
  if public.ai_spent_this_month() >= (v_set->>'monthly_limit_usd')::numeric then raise exception 'The AI has reached its spending limit for this month. Everything else in Noventra works as usual'; end if;
  if (select count(*) from public.ai_requests where user_id=auth.uid() and created_at >= public.malaysia_today()::timestamp at time zone 'Asia/Kuala_Lumpur') >= (v_set->>'requests_per_person_per_day')::int then raise exception 'You have reached the number of AI requests for today. Please try again tomorrow'; end if;
  if (select count(*) from public.ai_requests where user_id=auth.uid() and status='running' and created_at>now()-interval '3 minutes') >= 3 then raise exception 'Your earlier AI requests are still running. Please wait a moment'; end if;
  if length(coalesce(v_q,''))>2000 then raise exception 'The question is too long. Use up to 2,000 characters'; end if;
  begin v_id := nullif(p_input->>'id','')::uuid; exception when others then raise exception 'This record was not found'; end;
  if p_task='ask' then
    if v_q is null then raise exception 'Write a question first'; end if;
    v_src := public.ai_sources_ask(v_q);
  elsif p_task='gap_suggest' then v_src := public.ai_sources_gap(v_id); v_kind := 'gap_assessment_finding';
  elsif p_task='action_draft' then v_kind := 'gap_assessment_finding';
    select jsonb_build_array(jsonb_build_object('kind','clause','id',c.id,'title',d.title||', clause '||c.clause_number,'page',c.page_start,'text',left(c.requirement_text,6000)),
      jsonb_build_object('kind','gap','id',f.id,'title','Confirmed gap','text',concat_ws('. ','Result: '||replace(f.outcome,'_',' '),'Business Unit: '||g.business_unit,'Control in place: '||left(f.existing_control,3000),'Gap: '||left(f.gap_description,3000),'Reason: '||left(f.assessor_rationale,3000)))) into v_src
      from public.gap_assessment_findings f join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id join public.gap_assessments g on g.id=f.assessment_id where f.id=v_id and f.status='confirmed' and f.outcome in ('partially_compliant','non_compliant');
    if v_src is null then raise exception 'Only a confirmed gap can become an action'; end if;
  elsif p_task='explain_action' then v_kind := 'remediation_action';
    select x into j from jsonb_array_elements(public.get_remediation_workflow_v1(null)->'actions') x where x->>'action_id'=v_id::text;
    if j is null then raise exception 'This action was not found'; end if;
    select jsonb_build_array(jsonb_build_object('kind','action','id',v_id,'title',j->>'title','text',concat_ws('. ',left(j->>'description',4000),'Severity: '||(j->>'severity'),'Due: '||(j->>'effective_due_date'),'Status: '||(j->>'status')))) into v_src;
    v_src := v_src || coalesce((select jsonb_build_array(jsonb_build_object('kind','clause','id',c.id,'title',d.title||', clause '||c.clause_number,'page',c.page_start,'text',left(c.requirement_text,6000)))||case when f.gap_description is null then '[]' else jsonb_build_array(jsonb_build_object('kind','gap','id',f.id,'title','The gap Compliance found','text',left(f.gap_description,3000))) end
      from public.remediation_actions a join public.gap_assessment_findings f on f.id=a.finding_id join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where a.id=v_id),'[]');
    if jsonb_array_length(coalesce(j->'trail','[]'))>0 then v_src := v_src || jsonb_build_array(jsonb_build_object('kind','history','title','Earlier decisions and comments','text',(select string_agg(concat_ws(' ',e->>'step',e->>'decision',left(e->>'comment',800)),'. ') from (select e from jsonb_array_elements(j->'trail') e limit 20) y))); end if;
  elsif p_task='issue_draft' then v_kind := 'control_issue';
    select x into j from jsonb_array_elements(public.get_control_issues_v1()->'issues') x where x->>'issue_id'=v_id::text;
    if j is null then raise exception 'This issue was not found'; end if;
    v_src := jsonb_build_array(jsonb_build_object('kind','issue','id',v_id,'title',(j->>'issue_ref')||' '||(j->>'title'),'text',concat_ws('. ','Why the control test failed: '||left(j->>'fail_comment',4000),'Severity: '||(j->>'severity'),'Tags: '||(j->>'tags'),case when (j->>'is_repeat')::boolean then 'This control failed before' end)))
      || coalesce((select jsonb_build_array(jsonb_build_object('kind','clause','id',c.id,'title',d.title||', clause '||c.clause_number,'page',c.page_start,'text',left(c.requirement_text,6000))) from public.control_issues i join public.cet_schedules s on s.id=i.schedule_id join public.gap_assessment_findings f on f.id=s.finding_id join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where i.id=v_id),'[]');
  elsif p_task='report_summary' then v_kind := 'report';
    begin a := (p_input->>'from')::date; z := (p_input->>'to')::date; exception when others then raise exception 'Choose a valid period of up to three years'; end;
    j := public.get_report_pack_v1(a,z);
    v_src := jsonb_build_array(jsonb_build_object('kind','figures','title','Report figures, '||to_char(a,'FMDD Mon YYYY')||' to '||to_char(z,'FMDD Mon YYYY'),'text',left(jsonb_build_object('actions_closed',j->'closed_actions','overdue_now',j->'overdue_total','tests',j->'cet','open_issues',j->'open_issues_total','extensions_approved',j->'extensions_total','open_actions_by_unit',j->'open_actions_by_unit','results_by_document',j->'posture')::text,30000)),
      jsonb_build_object('kind','list','title','Longest overdue items','text',left(coalesce(jsonb_path_query_array(j->'overdue','$[0 to 14]')::text,'none'),12000)),
      jsonb_build_object('kind','list','title','Failed tests in the period','text',left(coalesce(jsonb_path_query_array(j->'failed_tests','$[0 to 14]')::text,'none'),12000)),
      jsonb_build_object('kind','list','title','Open Control Issues','text',left(coalesce(jsonb_path_query_array(j->'open_issues','$[0 to 14]')::text,'none'),12000)));
  else v_kind := 'regulatory_document';
    select jsonb_agg(jsonb_build_object('kind','clause','id',id,'title','Clause '||clause_number,'page',page_start,'text',concat_ws(' ',case classification when 'S' then '[Mandatory]' when 'G' then '[Guidance]' end,left(requirement_text,900))) order by o) into v_src
      from (select c.*, row_number() over (order by page_start nulls last, created_at, clause_number) o from public.regulatory_clauses c where c.document_id=v_id and c.review_status is distinct from 'rejected' order by o limit 400) x;
    if v_src is null then raise exception 'This document has no clauses to read'; end if;
    v_out := jsonb_build_object('document',(select title from public.regulatory_documents where id=v_id),'units',(select jsonb_agg(name order by name) from public.business_units where is_active),'cut',(select count(*)>400 from public.regulatory_clauses where document_id=v_id and review_status is distinct from 'rejected'));
  end if;
  if not v_src->0 ? 'ref' then v_src := public.ai_number(v_src); end if;
  insert into public.ai_requests(user_id,user_role,business_unit_id,task,question,entity_type,entity_id,sources)
   values (auth.uid(),v_role,(select business_unit_id from public.user_roles where user_id=auth.uid() and is_active limit 1),p_task,v_q,v_kind,v_id,
     (select jsonb_agg(jsonb_build_object('ref',s->>'ref','kind',s->>'kind','title',s->>'title','page',s->'page','id',s->>'id','text_md5',md5(coalesce(s->>'text',''))) order by o) from jsonb_array_elements(v_src) with ordinality q(s,o))) returning id into v_req;
  return v_out || jsonb_build_object('request_id',v_req,'task',p_task,'question',v_q,'today',public.malaysia_today(),'role',v_role,'sources',v_src);
end $$;

-- Only the Edge Function (service role) records an answer.
create or replace function public.ai_finish_v1(p_request_id uuid, p_ok boolean, p_output jsonb, p_model text, p_input_tokens integer, p_output_tokens integer, p_cost numeric, p_error text default null) returns void language plpgsql security definer set search_path = '' as $$
declare r public.ai_requests%rowtype;
begin
  update public.ai_requests set status=case when p_ok then 'done' else 'failed' end, output=case when p_ok then p_output end, model=left(p_model,100), input_tokens=greatest(0,coalesce(p_input_tokens,0)), output_tokens=greatest(0,coalesce(p_output_tokens,0)),
    cost_usd=greatest(0,coalesce(p_cost,0)), error=left(p_error,500), finished_at=now() where id=p_request_id and status='running' returning * into r;
  if not found then raise exception 'This AI request is not running'; end if;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state,metadata) values (r.user_id,'user','ai_'||case when p_ok then 'answered' else 'failed' end,coalesce(r.entity_type,'ai_request'),coalesce(r.entity_id,r.id)::text,'intelligence',
    jsonb_build_object('status',r.status),jsonb_build_object('comment',case when p_ok then concat_ws(': ',replace(r.task,'_',' '),left(r.question,300)) else 'The AI did not answer' end,'request_id',r.id,'task',r.task,'model',r.model,'records_changed',false));
end $$;

create or replace function public.ai_feedback_v1(p_request_id uuid, p_feedback text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if public.current_app_role() is null then raise exception 'Access denied'; end if;
  if p_feedback is null or p_feedback not in ('used','helpful','not_correct') then raise exception 'Unknown feedback'; end if;
  update public.ai_requests set feedback=p_feedback, feedback_at=now() where id=p_request_id and user_id=auth.uid() and status='done';
  if not found then raise exception 'This answer was not found'; end if;
end $$;

create or replace function public.get_ai_overview_v1() returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb := public.ai_setting();
begin
  perform public.require_app_permission('intelligence_ask','settings_view');
  return jsonb_build_object('enabled',coalesce((v->>'ai_enabled')::boolean,false),
    'usage',case when public.user_has_app_permission(auth.uid(),'settings_view') then jsonb_build_object('spent_usd',round(public.ai_spent_this_month(),2),'limit_usd',v->'monthly_limit_usd','requests',(select count(*) from public.ai_requests where created_at >= date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur'),
      'not_correct',(select count(*) from public.ai_requests where feedback='not_correct' and created_at >= date_trunc('month', now() at time zone 'Asia/Kuala_Lumpur') at time zone 'Asia/Kuala_Lumpur')) end,
    'history',coalesce((select jsonb_agg(jsonb_build_object('request_id',id,'question',question,'output',output,'sources',sources,'model',model,'feedback',feedback,'created_at',created_at) order by created_at desc) from (select * from public.ai_requests where user_id=auth.uid() and task='ask' and status='done' order by created_at desc limit 20) h),'[]'));
end $$;
-- The latest suggestion for each clause that is not decided yet. A suggestion made before the newest policy was added is out of date and is left out.
create or replace function public.get_ai_gap_suggestions_v1(p_assessment_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_app_permission('gap_review');
  return coalesce((select jsonb_agg(x) from (select distinct on (r.entity_id) r.entity_id finding_id, r.id request_id, r.output, r.sources, r.feedback, r.created_at from public.ai_requests r join public.gap_assessment_findings f on f.id=r.entity_id
    where r.task='gap_suggest' and r.status='done' and f.assessment_id=p_assessment_id and f.status not in ('confirmed','remediated')
      and r.created_at >= coalesce((select max(added_at) from public.gap_assessment_sources where assessment_id=p_assessment_id),r.created_at) order by r.entity_id, r.created_at desc) x),'[]');
end $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('ai_setting','ai_spent_this_month','ai_query','ai_number','ai_sources_ask','ai_sources_gap','ai_begin_v1','ai_finish_v1','ai_feedback_v1','get_ai_overview_v1','get_ai_gap_suggestions_v1') loop
    execute format('revoke all on function %s from public, anon, authenticated',f); end loop;
  grant execute on function public.ai_begin_v1(text,jsonb), public.ai_feedback_v1(uuid,text), public.get_ai_overview_v1(), public.get_ai_gap_suggestions_v1(uuid) to authenticated;
  grant execute on function public.ai_finish_v1(uuid,boolean,jsonb,text,integer,integer,numeric,text) to service_role;
  -- B-15: the old Intelligence review let a person approve the answer to the own question. The page no longer uses it.
  revoke execute on function public.review_phase10_intelligence_response_v1(uuid,text,text) from authenticated;
end $$;

notify pgrst, 'reload schema';
commit;
