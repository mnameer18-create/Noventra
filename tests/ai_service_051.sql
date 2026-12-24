-- 051: who may use the AI, what it may read, the limits, and that it changes no record. Synthetic data; rolls back.
create function pg_temp.want(p_case text, p_got text, p_want text) returns void language plpgsql as $$ begin if p_got is distinct from p_want then raise exception E'%\n got  %\n want %', p_case, p_got, p_want; end if; end $$;
create function pg_temp.usr(p_role text, p_bu text) returns uuid language plpgsql as $$ declare u uuid := gen_random_uuid(); begin insert into auth.users(id,email) values (u,u||'@example.test');
  insert into public.user_roles(user_id,role,business_unit_id) values (u,p_role,(select id from public.business_units where code=p_bu)); return u; end $$;
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$ declare r jsonb; begin perform set_config('request.jwt.claim.sub',p_user::text,true); perform set_config('role','authenticated',true); execute 'select '||p_sql into r; perform set_config('role','none',true); return r; end $$;
create function pg_temp.fails(p_case text, p_user uuid, p_sql text, p_like text) returns void language plpgsql as $$ declare m text; begin begin perform pg_temp.call(p_user,p_sql); exception when others then m := sqlerrm; end; perform set_config('role','none',true);
  if m is null then raise exception '% : was allowed', p_case; end if; if m not ilike '%'||p_like||'%' then raise exception '% : wrong error: %', p_case, m; end if; end $$;
create function pg_temp.finish(p_req jsonb, p_ok boolean, p_cost numeric) returns void language plpgsql as $$ begin perform set_config('role','service_role',true); perform public.ai_finish_v1((p_req->>'request_id')::uuid,p_ok,'{"outcome":"compliant"}','m',10,5,p_cost,case when p_ok then null else 'timeout' end); perform set_config('role','none',true); end $$;

begin; do $$ declare e uuid; e2 uuid; h uuid; m uuid; t uuid; ad uuid; d uuid; g uuid; cl uuid[]; f uuid[]; a uuid[]; idoc uuid; r jsonb; r2 jsonb; ops uuid := (select id from public.business_units where code='OPS'); tech uuid := (select id from public.business_units where code='TECH'); n int; before text;
begin
  e := pg_temp.usr('compliance_executive',null); e2 := pg_temp.usr('compliance_executive',null); h := pg_temp.usr('head_compliance',null); ad := pg_temp.usr('admin',null); m := pg_temp.usr('bu_maker','OPS'); t := pg_temp.usr('bu_maker','TECH');
  insert into public.regulatory_documents(title,source_org,status) values ('Technology PD','Sample Regulator','active') returning id into d;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,review_status,applicability_status,classification) values (d,'1.1','A financial institution must encrypt customer information stored on portable devices.','confirmed','applicable','S'),(d,'1.2','A financial institution must test the recovery plan every year.','confirmed','applicable','S'),(d,'1.3','Rejected wording about portable zebra devices.','rejected','applicable','S');
  select array_agg(id order by clause_number) into cl from public.regulatory_clauses where document_id=d;
  insert into public.gap_assessments(title,regulatory_document_id,business_unit_id,business_unit) values ('G',d,ops,'Operations') returning id into g;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (g,cl[1],'non_compliant','confirmed'),(g,cl[2],'not_assessed','open');
  select array_agg(x.id order by c.clause_number) into f from public.gap_assessment_findings x join public.regulatory_clauses c on c.id=x.regulatory_clause_id where assessment_id=g;
  with z as (insert into public.remediation_actions(finding_id,action_title,action_description,severity,due_date,status,owner_business_unit_id,owner_business_unit) values (f[1],'Opsonly kiosk','Encrypt','high',public.malaysia_today()-3,'open',ops,'Operations'),(f[1],'Techonly router','Patch','high',public.malaysia_today()+9,'open',tech,'Technology') returning id,action_title title) select array_agg(id order by title) into a from z;
  select md5(string_agg(x::text,'|' order by x::text)) into before from (select to_jsonb(q) x from public.remediation_actions q union all select to_jsonb(q) from public.gap_assessment_findings q union all select to_jsonb(q) from public.regulatory_clauses q) z;

  -- 1. what each person may read
  r := pg_temp.call(m,$q$public.ai_begin_v1('ask','{"question":"router kiosk zebra encrypt portable devices"}')$q$); perform pg_temp.finish(r,true,0.01);
  perform pg_temp.want('1 BU maker sees own unit only',concat_ws(' ',r::text like '%Opsonly%',r::text like '%Techonly%',(r->'sources')::text like '%portable%',r::text like '%own Business Unit only%'),'t f f t');
  r := pg_temp.call(e,$q$public.ai_begin_v1('ask','{"question":"router kiosk zebra encrypt portable devices"}')$q$); perform pg_temp.finish(r,true,0.01);
  perform pg_temp.want('1 Compliance sees all, no rejected clause',concat_ws(' ',r::text like '%Opsonly%',r::text like '%Techonly%',r::text like '%must encrypt%',r::text like '%Rejected wording%',r#>>'{sources,0,ref}'),'t t t f S1');
  -- 2. who may ask for what
  perform pg_temp.fails('2 report',m,$q$public.ai_begin_v1('report_summary','{"from":"2026-01-01","to":"2026-03-31"}')$q$,'permit'); perform pg_temp.fails('2 document',m,format('public.ai_begin_v1(''document_summary'',''{"id":"%s"}'')',d),'permit');
  perform pg_temp.fails('2 gap',m,format('public.ai_begin_v1(''gap_suggest'',''{"id":"%s"}'')',f[2]),'permit'); perform pg_temp.fails('2 other unit action',t,format('public.ai_begin_v1(''explain_action'',''{"id":"%s"}'')',a[1]),'not found');
  perform pg_temp.fails('2 unknown',e,$q$public.ai_begin_v1('approve_all','{}')$q$,'Unknown AI task'); perform pg_temp.fails('2 empty',e,$q$public.ai_begin_v1('ask','{"question":"  "}')$q$,'Write a question'); perform pg_temp.fails('2 bad id',e,$q$public.ai_begin_v1('explain_action','{"id":"x"}')$q$,'not found');
  r := pg_temp.call(m,format('public.ai_begin_v1(''explain_action'',''{"id":"%s"}'')',a[1])); perform pg_temp.finish(r,true,0.01); perform pg_temp.want('2 own action has its clause',(r::text like '%must encrypt%')::text,'true');
  -- 3. gap comparison
  perform pg_temp.fails('3 no policy',e,format('public.ai_begin_v1(''gap_suggest'',''{"id":"%s"}'')',f[2]),'internal document first'); perform pg_temp.fails('3 decided',e,format('public.ai_begin_v1(''gap_suggest'',''{"id":"%s"}'')',f[1]),'already decided');
  insert into public.internal_documents(title,status) values ('Recovery policy','active') returning id into idoc; insert into public.internal_document_sections(internal_document_id,section_number,section_title,content,page_start) values (idoc,'4','Test','The recovery plan is tested every year.',2);
  insert into public.gap_assessment_sources(assessment_id,internal_document_id) values (g,idoc);
  r := pg_temp.call(e,format('public.ai_begin_v1(''gap_suggest'',''{"id":"%s"}'')',f[2])); perform pg_temp.want('3 sources',(select string_agg(x->>'kind',',') from jsonb_array_elements(r->'sources') x),'clause,internal'); perform pg_temp.finish(r,true,0.01);
  perform pg_temp.want('3 suggestion kept',jsonb_array_length(pg_temp.call(e2,format('public.get_ai_gap_suggestions_v1(%L)',g)))::text,'1'); perform pg_temp.fails('3 BU',m,format('public.get_ai_gap_suggestions_v1(%L)',g),'permit');
  update public.gap_assessment_sources set added_at=now()+interval '1 minute' where assessment_id=g; perform pg_temp.want('3 out of date after a new policy',jsonb_array_length(pg_temp.call(e2,format('public.get_ai_gap_suggestions_v1(%L)',g)))::text,'0');
  r2 := pg_temp.call(e,format('public.ai_begin_v1(''action_draft'',''{"id":"%s"}'')',f[1])); perform pg_temp.finish(r2,true,0.01);
  -- 4. feedback and history belong to the person who asked
  perform pg_temp.fails('4 feedback by another',e2,format('to_jsonb(public.ai_feedback_v1(%L,''helpful'')::text)',r->>'request_id'),'not found'); perform pg_temp.fails('4 word',e,format('to_jsonb(public.ai_feedback_v1(%L,''x'')::text)',r->>'request_id'),'Unknown'); perform pg_temp.call(e,format('to_jsonb(public.ai_feedback_v1(%L,''helpful'')::text)',r->>'request_id'));
  perform pg_temp.want('4 history',concat_ws(' ',jsonb_array_length(pg_temp.call(e,'public.get_ai_overview_v1()')->'history'),jsonb_array_length(pg_temp.call(e2,'public.get_ai_overview_v1()')->'history'),jsonb_typeof(pg_temp.call(m,'public.get_ai_overview_v1()')->'usage')),'1 0 null');
  -- 5. nobody signed in can write an answer or read the table
  perform pg_temp.fails('5 finish',h,format('to_jsonb(public.ai_finish_v1(%L,true,''{}'',''m'',1,1,0)::text)',r->>'request_id'),'permission denied'); perform pg_temp.fails('5 table',h,'(select to_jsonb(count(*)) from public.ai_requests)','permission denied');
  perform pg_temp.fails('5 old approval',h,'public.review_phase10_intelligence_response_v1(gen_random_uuid(),''approved'',null)','permission denied'); perform pg_temp.fails('5 sources',e,'public.ai_sources_ask(''x'')','permission denied');
  begin perform pg_temp.finish(r,true,0); raise exception '5 finished twice'; exception when others then perform set_config('role','none',true); if sqlerrm not like '%not running%' then raise; end if; end;
  -- 6. three at once, then a failure frees a place
  r := pg_temp.call(e2,$q$public.ai_begin_v1('ask','{"question":"a1"}')$q$); perform pg_temp.call(e2,$q$public.ai_begin_v1('ask','{"question":"a2"}')$q$); perform pg_temp.call(e2,$q$public.ai_begin_v1('ask','{"question":"a3"}')$q$);
  perform pg_temp.fails('6 fourth',e2,$q$public.ai_begin_v1('ask','{"question":"a4"}')$q$,'still running'); perform pg_temp.finish(r,false,0); perform pg_temp.call(e2,$q$public.ai_begin_v1('ask','{"question":"a4"}')$q$);
  update public.ai_requests set status='failed' where status='running';
  -- 7. limits and the off switch
  insert into public.ai_requests(user_id,user_role,task,status,cost_usd) values (h,'x','ask','done',19.99); perform pg_temp.fails('7 month',e,$q$public.ai_begin_v1('ask','{"question":"a"}')$q$,'spending limit');
  delete from public.ai_requests where cost_usd>19; insert into public.ai_requests(user_id,user_role,task,status) select h,'x','ask','done' from generate_series(1,100); perform pg_temp.fails('7 day',h,$q$public.ai_begin_v1('ask','{"question":"a"}')$q$,'for today');
  update public.automation_setting_catalog set default_value=default_value||'{"ai_enabled":false}' where setting_key='ai.service'; delete from public.automation_settings where setting_key='ai.service'; perform pg_temp.fails('7 off',e,$q$public.ai_begin_v1('ask','{"question":"a"}')$q$,'switched off'); perform pg_temp.want('7 off shown',pg_temp.call(e,'public.get_ai_overview_v1()')->>'enabled','false');
  update public.client_profile set disabled_modules='{ai}'; perform pg_temp.fails('7 module off, other page',e,format('public.ai_begin_v1(''document_summary'',''{"id":"%s"}'')',d),'permit');
  -- 8. no compliance record changed, and every answer is in the audit record
  perform pg_temp.want('8 nothing changed',(select md5(string_agg(x::text,'|' order by x::text)) from (select to_jsonb(q) x from public.remediation_actions q union all select to_jsonb(q) from public.gap_assessment_findings q union all select to_jsonb(q) from public.regulatory_clauses q) z),before);
  select count(*) into n from public.audit_events where action in ('ai_answered','ai_failed') and actor_user_id in (e,e2,m); perform pg_temp.want('8 audited',n::text,'6');
end $$; rollback;
