-- 050: fixes from the full system test of 23-24 Dec 2026.
-- Safe to run again.
begin;

-- Gap Assessment: know when an internal document joined an assessment, so that a result recorded before it is not shown as if the document had been used.
alter table public.gap_assessment_sources add column if not exists added_at timestamptz;
update public.gap_assessment_sources s set added_at = coalesce(
  (select max(e.occurred_at) from public.audit_events e where e.action='gap_assessment_document_added' and e.entity_id=s.assessment_id::text and e.after_state->>'internal_document_id'=s.internal_document_id::text),
  (select g.created_at from public.gap_assessments g where g.id=s.assessment_id)) where s.added_at is null;
alter table public.gap_assessment_sources alter column added_at set default now();
do $$ declare d text := pg_get_functiondef('public.get_gap_assessment_workspace_v2(uuid)'::regprocedure); begin
  if d not like '%added_later%' then
    if position('''score'',x.score) order by x.score desc)' in d)=0 then raise exception 'get_gap_assessment_workspace_v2 is not the version this migration expects'; end if;
    execute replace(d,'''score'',x.score) order by x.score desc)','''score'',x.score,''added_later'',coalesce((select gs.added_at > f.assessed_at from public.internal_document_sections sx join public.gap_assessment_sources gs on gs.internal_document_id=sx.internal_document_id and gs.assessment_id=f.assessment_id where sx.id=x.section_id),false)) order by x.score desc)');
  end if;
end $$;

-- Changes named parts of a function and stops if a part is not there, so nothing is changed by accident. Running it again changes nothing.
create or replace function pg_temp.patch(p_fn regprocedure, p_mark text, variadic p_pairs text[]) returns void language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn); i int; begin
  if position(p_mark in d)>0 then return; end if;
  for i in 1..array_length(p_pairs,1)/2 loop
    if position(p_pairs[i*2-1] in d)=0 then raise exception '% is not the version this migration expects (part %)', p_fn, i; end if;
    d := replace(d,p_pairs[i*2-1],p_pairs[i*2]);
  end loop; execute d; end $f$;

-- C-02: an issue the BU owner has not opened yet has a date to open it by, and is overdue after that date, as in the Dashboard, Reports and reminders.
select pg_temp.patch('public.get_control_issues_v1()','''deadline''',
  'i.status<>''closed'' and i.due_date<public.malaysia_today()','i.status<>''closed'' and public.control_issue_deadline(i.status,i.due_date,i.created_at)<public.malaysia_today()',
  '''due_date'',i.due_date,''days_overdue''','''due_date'',i.due_date,''deadline'',public.control_issue_deadline(i.status,i.due_date,i.created_at),''days_overdue''',
  'greatest(0,public.malaysia_today()-i.due_date) end','greatest(0,public.malaysia_today()-public.control_issue_deadline(i.status,i.due_date,i.created_at)) end',
  'limit 200','limit 2000');
-- C-03: the lists stopped at 200 records.
select pg_temp.patch('public.get_remediation_workflow_v1(uuid)','limit 2000','limit 200','limit 2000');
select pg_temp.patch('public.get_cet_cycle_workspace_v1()','limit 2000','limit 200','limit 2000');
-- C-07: a compliance result belongs to the unit that was assessed; an action belongs to the unit that fixes it. A unit user sees the result of the own unit even when another unit fixes the gap, without the details of that action.
-- C-11: the date an extension was approved. C-01: the client name for the printed page.
select pg_temp.patch('public.get_dashboard_records_v1()','assessed_bu',
  '''approved'',e.status=''approved'',','''approved'',e.status=''approved'',''approved_on'',case when e.status=''approved'' then (e.reviewed_at at time zone ''Asia/Kuala_Lumpur'')::date end,',
  'coalesce(a.bu,cur.unit_id) unit_id','case when a.id is not null then a.bu else cur.unit_id end unit_id, cur.unit_id assessed_id',
  '  )
  select coalesce(jsonb_agg(jsonb_build_object(''kind'',''gap'',''id'',coalesce(q.aid,q.fid)','  ), seen as (select z.*, v_scoped and z.unit_id is distinct from v_unit elsewhere from full_ z where not v_scoped or z.unit_id=v_unit or (z.counted and z.assessed_id=v_unit))
  select coalesce(jsonb_agg(jsonb_build_object(''kind'',''gap'',''assessed_bu'',case when not v_scoped or q.assessed_id=v_unit then q.assessed_id end,''position_only'',q.elsewhere,''id'',case when q.elsewhere then q.fid else coalesce(q.aid,q.fid) end',
  '''action_id'',q.aid,','''action_id'',case when not q.elsewhere then q.aid end,',
  '''title'',coalesce(q.action_title,','''title'',coalesce(case when not q.elsewhere then q.action_title end,',
  '''bu'',q.unit_id,''severity'',q.severity,','''bu'',case when q.elsewhere then q.assessed_id else q.unit_id end,''severity'',case when not q.elsewhere then q.severity end,',
  'case when q.counted then case when q.ok','case when q.counted and (not v_scoped or q.assessed_id=v_unit) then case when q.ok',
  '''due'',q.due,
      ''level'',case when q.aid is not null','''due'',case when not q.elsewhere then q.due end,
      ''level'',case when not q.elsewhere and q.aid is not null',
  '''extensions'',coalesce(q.exts,''[]''::jsonb))','''extensions'',case when q.elsewhere then ''[]''::jsonb else coalesce(q.exts,''[]''::jsonb) end)',
  'into v_items from full_ q where not v_scoped or q.unit_id=v_unit;','into v_items from seen q;',
  '''today'',v_today,','''today'',v_today,''client'',(select organisation_name from public.client_profile),');
-- C-17: Gap Assessment opens on the newest assessment of a real document, not of a test document.
select pg_temp.patch('public.get_gap_assessment_workspace_v2(uuid)','is_test_document(dd.',
  '(select a.id from public.gap_assessments a order by a.created_at desc limit 1)','(select a.id from public.gap_assessments a left join public.regulatory_documents dd on dd.id=a.regulatory_document_id order by coalesce(public.is_test_document(dd.document_code,dd.title),false), a.created_at desc limit 1)');

-- B-01, B-03: a gap that is already fixed counts as decided, so the assessment can finish; two decisions at the same moment wait for each other.
select pg_temp.patch('public.review_gap_assessment_finding_v1(uuid,text,text)','for update of',
  'select * into v_before from public.gap_assessment_findings where id = p_finding_id for update;','perform 1 from public.gap_assessments g where g.id=(select x.assessment_id from public.gap_assessment_findings x where x.id=p_finding_id) for update of g;
  select * into v_before from public.gap_assessment_findings where id = p_finding_id for update;',
  'status<>''confirmed'';','status not in (''confirmed'',''remediated'');');
with stuck as (update public.gap_assessments g set status='approved', approved_at=coalesce(g.approved_at,now()), updated_at=now() where g.status='pending_review' and exists (select 1 from public.gap_assessment_findings f where f.assessment_id=g.id)
    and not exists (select 1 from public.gap_assessment_findings f where f.assessment_id=g.id and f.status not in ('confirmed','remediated')) returning g.id)
insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata) select 'system','gap_assessment_completed','gap_assessment',id::text,'compliance_gap_assessment','{"status":"approved"}','{"comment":"Corrected: every clause was already decided"}' from stuck;

-- B-02: the word comparison took minutes at 300 clauses by 500 sections because of the plan the database chose. Same rule and same results as before.
create or replace function public.suggest_gap_sections(p_assessment_id uuid) returns integer language plpgsql security definer set search_path = pg_catalog, pg_temp as $$
declare n int; v_sections int;
begin
  delete from public.gap_section_suggestions s using public.gap_assessment_findings f where f.id=s.finding_id and f.assessment_id=p_assessment_id;
  -- The word lists are kept in small temporary tables with short numbers instead of ids, so that a long policy document stays within the time limit.
  drop table if exists pg_temp.gsw, pg_temp.gcw, pg_temp.gsec, pg_temp.gcl, pg_temp.gk;
  create temp table gsec on commit drop as select row_number() over ()::int i, s.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',s.section_title,s.section_title,s.content),200000)) v
    from public.gap_assessment_sources g join public.internal_document_sections s on s.internal_document_id=g.internal_document_id where g.assessment_id=p_assessment_id;
  create temp table gcl on commit drop as select row_number() over ()::int i, f.id, to_tsvector('pg_catalog.english',left(concat_ws(' ',c.section_title,c.requirement_text),200000)) v
    from public.gap_assessment_findings f join public.regulatory_clauses c on c.id=f.regulatory_clause_id where f.assessment_id=p_assessment_id;
  select greatest(1,count(*)) into v_sections from pg_temp.gsec;
  create temp table gsw on commit drop as select t.i, u.lexeme w, (1+ln(greatest(1,coalesce(cardinality(u.positions),1))))::float8 tf from pg_temp.gsec t, unnest(t.v) u where u.lexeme ~ '^[a-z]{3,}$';
  create temp table gcw on commit drop as select t.i, u.lexeme w, (1+ln(greatest(1,coalesce(cardinality(u.positions),1))))::float8 tf from pg_temp.gcl t, unnest(t.v) u where u.lexeme ~ '^[a-z]{3,}$';
  create temp table gk on commit drop as select row_number() over ()::int wi, a.w, ln((v_sections+1.0)/(coalesce(d.d,0)+0.5))::float8 k
    from (select w from pg_temp.gcw union select w from pg_temp.gsw) a left join (select w, count(*) d from pg_temp.gsw group by w) d on d.w=a.w;
  analyze pg_temp.gsw; analyze pg_temp.gcw; analyze pg_temp.gk;
  with sw as materialized (select s.i, k.wi, s.tf*k.k x from pg_temp.gsw s join pg_temp.gk k using (w)), cw as materialized (select c.i, k.wi, c.tf*k.k x from pg_temp.gcw c join pg_temp.gk k using (w)),
  sn as (select i, sqrt(sum(x*x)) len from sw group by i), cn as (select i, sqrt(sum(x*x)) len from cw group by i),
  hit as (select cw.i ci, sw.i si, sum(cw.x*sw.x) dot, count(*) shared from cw join sw using (wi) group by 1,2),
  ranked as (select hit.ci, gsec.id sid, hit.dot/nullif(cn.len*sn.len,0) score, row_number() over (partition by hit.ci order by hit.dot/nullif(cn.len*sn.len,0) desc nulls last, gsec.id) r
    from hit join cn on cn.i=hit.ci join sn on sn.i=hit.si join pg_temp.gsec on gsec.i=hit.si where hit.shared>=2)
  insert into public.gap_section_suggestions(finding_id,section_id,score) select gcl.id, sid, least(1,round(score::numeric,4)) from ranked join pg_temp.gcl on gcl.i=ranked.ci where r<=3 and score>=0.2;
  drop table pg_temp.gsw, pg_temp.gcw, pg_temp.gsec, pg_temp.gcl, pg_temp.gk;
  select count(distinct s.finding_id) into n from public.gap_section_suggestions s join public.gap_assessment_findings f on f.id=s.finding_id where f.assessment_id=p_assessment_id;
  return n;
end $$;

-- A-01: a gap that Compliance verified as fixed has its own result. It counts as compliant in the percentage and stays visible as fixed. After a failed control test the clause goes back to its earlier result, until the retest passes. A-20: a rejected clause is not a requirement, so it has no result.
select pg_temp.patch('public.current_gap_findings()','then ''remediated''',
  'f.outcome, coalesce(f.status,'''') in (''confirmed'',''remediated'') ok','case when f.status=''remediated'' and f.outcome in (''partially_compliant'',''non_compliant'') and not exists (select 1 from public.cet_schedules cs where (cs.finding_id=f.id or (cs.regulatory_clause_id=f.regulatory_clause_id and cs.business_unit_id=g.business_unit_id)) and cs.status<>''retired''
      and (exists (select 1 from public.control_issues ci where ci.schedule_id=cs.id and ci.status<>''closed'') or (select t.status from public.cet_tests t where t.schedule_id=cs.id and t.status in (''passed'',''failed'') order by t.test_no desc limit 1)=''failed'')) then ''remediated'' else f.outcome end outcome, coalesce(f.status,'''') in (''confirmed'',''remediated'') ok',
  'join public.gap_assessment_findings f on f.assessment_id=g.id','join public.gap_assessment_findings f on f.assessment_id=g.id join public.regulatory_clauses rc on rc.id=f.regulatory_clause_id and rc.review_status is distinct from ''rejected''');
select pg_temp.patch('public.get_compliance_overview_v1(uuid)','''remediated''',
  '''partially_compliant'',count(*) filter (where k.n=1 and k.ok and k.outcome=''partially_compliant'')','''remediated'',count(*) filter (where k.n=1 and k.ok and k.outcome=''remediated''),''partially_compliant'',count(*) filter (where k.n=1 and k.ok and k.outcome=''partially_compliant'')');

-- B-07, A-02: a reason is needed to reject a clause or to change a decided one, and a decision made on an old screen is refused.
select pg_temp.patch('public.review_regulatory_clause_v2(uuid,text,text,text,text)','reject a clause',
  '  update public.regulatory_clauses','  if p_review_status=''rejected'' then perform public.require_comment(v_reason,''reject a clause''); end if;
  if v_before.review_status in (''confirmed'',''rejected'') and (v_before.review_status,v_before.applicability_status) is distinct from (p_review_status,p_applicability_status) then perform public.require_comment(v_reason,''change a clause that was already reviewed''); end if;
  update public.regulatory_clauses');
create or replace function public.review_regulatory_clause_v3(p_clause_id uuid, p_review_status text, p_applicability_status text, p_classification text, p_rationale text, p_seen_at timestamptz) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_at timestamptz;
begin
  perform public.require_app_permission('clause_review');
  select reviewed_at into v_at from public.regulatory_clauses where id=p_clause_id for update;
  if not found then raise exception 'Regulatory clause not found'; end if;
  if v_at is distinct from p_seen_at then raise exception 'Another person reviewed this clause while it was open on your screen. Refresh the page to see that decision'; end if;
  if (lower(btrim(p_review_status))='rejected' or lower(btrim(p_applicability_status))='not_applicable') and not public.user_has_app_permission(auth.uid(),'gap_reopen')
     and exists (select 1 from public.gap_assessment_findings f join public.gap_assessments g on g.id=f.assessment_id where f.regulatory_clause_id=p_clause_id and f.status in ('confirmed','remediated') and g.status<>'cancelled') then
    raise exception 'This clause has a confirmed gap assessment result. Only the Compliance Manager or the Head of Compliance can take it out'; end if;
  return public.review_regulatory_clause_v2(p_clause_id,p_review_status,p_applicability_status,p_classification,p_rationale);
end $$;
revoke all on function public.review_regulatory_clause_v3(uuid,text,text,text,text,timestamptz) from public, anon;
grant execute on function public.review_regulatory_clause_v3(uuid,text,text,text,text,timestamptz) to authenticated;
-- B-06, B-07: older functions that the app no longer uses and that skip the newer rules.
revoke execute on function public.review_regulatory_clause_live_v1(uuid,text,text,text), public.review_regulatory_clause_v2(uuid,text,text,text,text) from public, anon, authenticated;
do $$ declare f regprocedure; begin for f in select p.oid::regprocedure from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('record_cet_test_result_live_v1','review_cet_item_live_v1','complete_cet_assessment_live_v1') loop execute format('revoke execute on function %s from public, anon, authenticated',f); end loop; end $$;

-- B-05: dates must be real dates in the next five years.
select pg_temp.patch('public.create_remediation_from_gap_v1(uuid,uuid,text,text,date,text)','require_date',
  'if p_due_date is null or p_due_date < current_date then
    raise exception ''Due date must be today or later'';
  end if;','if p_due_date is null or p_due_date < public.malaysia_today() then
    raise exception ''Due date must be today or later'';
  end if;
  perform public.require_date(p_due_date, public.malaysia_today(), public.malaysia_today()+1825, ''The due date'');');
alter table public.remediation_actions drop constraint if exists remediation_actions_real_dates;
alter table public.remediation_actions add constraint remediation_actions_real_dates check (isfinite(due_date) and isfinite(revised_due_date));

-- B-11: one limit on text length for every record people write. A-03: an empty file is not evidence.
create or replace function public.limit_text_length() returns trigger language plpgsql set search_path = '' as $$
declare k text; v text; m int; o jsonb := case when tg_op='UPDATE' then to_jsonb(old) else '{}'::jsonb end;
begin
  for k, v in select * from jsonb_each_text(to_jsonb(new)) loop
    m := case when k in ('title','action_title','file_name','name','regulator') and tg_table_name<>'control_issues' then 1000 else 20000 end;
    continue when k in ('requirement_text','guidance_text','source_text','content');   -- text read from the documents has its own limits
    if length(v) > m and v is distinct from o->>k then raise exception 'The text is too long. Use up to % characters', to_char(m,'FM99,999'); end if;
  end loop; return new;
end $$;
revoke all on function public.limit_text_length() from public, anon, authenticated;
do $$ declare t text; begin foreach t in array array['remediation_actions','remediation_submissions','remediation_date_extensions','workflow_files','workflow_decisions','cet_schedules','cet_tests','control_issues','gap_assessment_findings','regulator_submissions','business_units','dashboard_preferences','gap_assessments','regulatory_clauses','regulatory_documents','automation_settings'] loop
  execute format('drop trigger if exists limit_text_length on public.%I',t); execute format('create trigger limit_text_length before insert or update on public.%I for each row execute function public.limit_text_length()',t); end loop; end $$;
select pg_temp.patch('public.require_comment(text,text)','too long','begin if','begin if length(p_comment)>20000 then raise exception ''The text is too long. Use up to 20,000 characters''; end if; if');
select pg_temp.patch('public.accept_workflow_file(jsonb,text,uuid,uuid)','file is empty',
  '  if exists (select 1 from public.evidence_items e where e.storage_path = v_path)','  if coalesce((v_meta->>''size'')::bigint,1) < 1 then raise exception ''This file is empty. Choose another PDF''; end if;
  if exists (select 1 from public.evidence_items e where e.storage_path = v_path)');

-- A-05, B-10: there is always an administrator and a Head of Compliance.
select pg_temp.patch('public.admin_set_user_role_v1(uuid,text,text)','noventra_roles',
  '  if p_user_id = auth.uid()','  perform pg_catalog.pg_advisory_xact_lock(hashtext(''noventra_roles''));
  perform public.require_app_permission(''admin_users'');
  if p_user_id = auth.uid()',
  '  p_role := nullif(lower(btrim(p_role)), '''');','  p_role := nullif(lower(btrim(p_role)), '''');
  if v_before.is_active and v_before.role in (''head_compliance'',''admin'') and p_role is distinct from v_before.role
     and not exists (select 1 from public.user_roles r where r.role=v_before.role and r.is_active and r.user_id<>p_user_id) then
    raise exception ''This is the only %. Give that role to another person first'', case v_before.role when ''admin'' then ''System Administrator'' else ''Head of Compliance'' end; end if;',
  '''is_active'', v_after.is_active);','''is_active'', v_after.is_active, ''note'', case when v_before.is_active and v_before.role=''bu_head'' and not exists (select 1 from public.user_roles r where r.role=''bu_head'' and r.is_active and r.business_unit_id=v_before.business_unit_id) then ''This unit now has no HOD, so the Head of Compliance checks its items'' end);');
-- B-08: no new link for a person who already uses the account with a role.
select pg_temp.patch('public.record_user_invitation_v1(text)','No access first',
  '    if u.email_confirmed_at is not null then v_type','    if u.last_sign_in_at is not null and exists (select 1 from public.user_roles r where r.user_id=u.id and r.is_active) then raise exception ''This person has opened the account before and has a role. Set the role to No access first, then create a new link''; end if;
    if u.email_confirmed_at is not null then v_type');

-- B-13: saving the same assessment again does not make another person the assessor.
select pg_temp.patch('public.record_gap_assessment_v1(uuid,text,text,text,text,uuid)','is not distinct from',
  'assessed_by=auth.uid(), assessed_at=now()','assessed_by=case when f.status=''pending_review'' and f.assessed_by is not null and (f.assessor_outcome,f.existing_control,f.gap_description,f.assessor_rationale,f.internal_document_section_id) is not distinct from
      (p_outcome,public.clean_text(p_existing_control),case when p_outcome in (''partially_compliant'',''non_compliant'') then public.clean_text(p_gap_description) end,public.clean_text(p_rationale),p_section_id) then f.assessed_by else auth.uid() end, assessed_at=now()');

-- B-16: two people saving the same thing at the same moment.
select pg_temp.patch('public.save_business_unit_v1(uuid,text,text,text,boolean)','noventra_units','  if v_name is null or length(v_name)>80','  perform pg_catalog.pg_advisory_xact_lock(hashtext(''noventra_units''));
  if v_name is null or length(v_name)>80');
select pg_temp.patch('public.add_regulator_submission_v1(text,text,date,uuid)','noventra_submissions','  insert into public.regulator_submissions','  perform pg_catalog.pg_advisory_xact_lock(hashtext(''noventra_submissions''));
  if exists (select 1 from public.regulator_submissions s where s.status<>''cancelled'' and lower(s.title)=lower(public.clean_text(p_title)) and lower(s.regulator)=lower(public.clean_text(p_regulator)) and s.due_date=p_due_date) then raise exception ''This submission is already in the list''; end if;
  insert into public.regulator_submissions');

-- B-17: the step before is kept with each workflow decision.
select pg_temp.patch('public.workflow_log(text,uuid,text,text,text,jsonb)','v_prev','
begin
  insert into','
declare v_prev jsonb := (select jsonb_build_object(''step'',w.step,''decision'',w.decision,''at'',w.decided_at) from public.workflow_decisions w where w.entity_type=p_type and w.entity_id=p_id order by w.decided_at desc limit 1);
begin
  insert into','module_key,after_state,metadata)','module_key,before_state,after_state,metadata)','p_id::text,''compliance'',','p_id::text,''compliance'',v_prev,');

-- B-12: files in your own upload folder need an active role; a Business Unit user reads sent files only through the rule for the unit.
create or replace function public.can_use_own_folder(p_path text, p_reading boolean) returns boolean language sql stable security definer set search_path = '' as $$
  select split_part(p_path,'/',1)=auth.uid()::text and public.current_app_role() is not null and not (p_reading and public.is_unit_user() and public.is_submitted_file(p_path)) $$;
revoke all on function public.can_use_own_folder(text,boolean) from public, anon;
grant execute on function public.can_use_own_folder(text,boolean) to authenticated;
do $$ begin if exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='noventra_upload_select_own') then
  drop policy noventra_upload_select_own on storage.objects; drop policy if exists noventra_upload_insert_own on storage.objects;
  create policy noventra_upload_insert_own on storage.objects for insert to authenticated with check (bucket_id='noventra-compliance-files' and public.can_use_own_folder(name,false));
  create policy noventra_upload_select_own on storage.objects for select to authenticated using (bucket_id='noventra-compliance-files' and public.can_use_own_folder(name,true));
end if; end $$;

-- A-12: settings messages in plain words.
select pg_temp.patch('public.validate_automation_setting(text,jsonb)',': this must be a whole',
  '''Field % must be a whole number from % to %'', f.key,','''%: this must be a whole number from % to %'', initcap(left(f.key,1))||replace(substr(f.key,2),''_'','' ''),','''Field % values must be whole numbers from % to %'', f.key,','''%: this must be a whole number from % to %'', initcap(left(f.key,1))||replace(substr(f.key,2),''_'','' ''),',
  '''Field % must be a list of 1 to 10 numbers'', f.key','''Enter 1 to 10 numbers''');

-- A-04: the audit log names the item, the result and the reason.
create or replace function public.audit_item_name(p_type text, p_id text) returns text language plpgsql stable security definer set search_path = '' as $$
declare v uuid;
begin
  if p_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return p_id; end if; v := p_id::uuid;
  return left(case p_type
    when 'remediation_action' then (select action_title from public.remediation_actions where id=v)
    when 'remediation_submission' then (select a.action_title from public.remediation_submissions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'remediation_extension' then (select a.action_title from public.remediation_date_extensions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'remediation_date_extension' then (select a.action_title from public.remediation_date_extensions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'cet_schedule' then (select control_title from public.cet_schedules where id=v)
    when 'cet_test' then (select s.control_title from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.id=v)
    when 'control_issue' then (select public.issue_ref(issue_no)||' '||title from public.control_issues where id=v)
    when 'gap_assessment' then (select d.title||coalesce(', '||g.business_unit,'') from public.gap_assessments g join public.regulatory_documents d on d.id=g.regulatory_document_id where g.id=v)
    when 'gap_assessment_finding' then (select d.title||', clause '||c.clause_number from public.gap_assessment_findings f join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where f.id=v)
    when 'regulatory_clause' then (select d.title||', clause '||c.clause_number from public.regulatory_clauses c join public.regulatory_documents d on d.id=c.document_id where c.id=v)
    when 'regulatory_document' then (select title from public.regulatory_documents where id=v) when 'internal_document' then (select title from public.internal_documents where id=v)
    when 'business_unit' then (select name from public.business_units where id=v) when 'user' then (select email from auth.users where id=v)
    when 'regulator_submission' then (select title from public.regulator_submissions where id=v) when 'secure_upload_job' then (select file_name from public.secure_upload_jobs where id=v)
    when 'automation_setting' then (select setting_key from public.automation_settings where id=v) end,300);
end $$;
revoke all on function public.audit_item_name(text,text) from public, anon, authenticated;
select pg_temp.patch('public.get_audit_log_v1(text,text,date,date,bigint,boolean)','audit_item_name',
  'e.entity_id, e.module_key,','e.entity_id, public.audit_item_name(e.entity_type,e.entity_id) item, case when e.entity_type=''regulatory_clause'' then nullif(concat_ws('', '',e.after_state->>''review_status'',e.after_state->>''applicability_status''),'''') when e.entity_type=''gap_assessment_finding'' then e.after_state->>''outcome'' when e.action=''user_role_assigned'' then case when (e.after_state->>''is_active'')::boolean then e.after_state->>''role'' else ''no_access'' end end result, e.module_key,',
  'e.after_state->>''change_reason'')','e.after_state->>''change_reason'',e.after_state->>''applicability_rationale'')');
select pg_temp.patch('public.get_audit_log_v1(text,text,date,date,bigint,boolean)','or lower(coalesce(public.audit_item_name','e.after_state->>''change_reason'','''')) like v_q)','e.after_state->>''change_reason'',e.after_state->>''applicability_rationale'','''')) like v_q or (e.id > v_recent and lower(coalesce(public.audit_item_name(e.entity_type,e.entity_id),'''')) like v_q))',
  'declare v_rows jsonb;','declare v_rows jsonb; v_recent bigint := (select coalesce(max(id),0)-5000 from public.audit_events); /* item names are searched in the newest 5,000 records, so the search stays fast */');

-- A-18: a reminder says when its item is already finished.
create or replace function public.finished_items(p_queue jsonb) returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x || jsonb_build_object('item_done',case x->>'entity_type' when 'cet_test' then (select t.status not in ('due','submitted') from public.cet_tests t where t.id=(x->>'entity_id')::uuid)
    when 'control_issue' then (select i.status='closed' from public.control_issues i where i.id=(x->>'entity_id')::uuid) else coalesce(x->>'action_status','') in ('closed','cancelled') end) order by o),'[]'::jsonb) from jsonb_array_elements(p_queue) with ordinality q(x,o) $$;
revoke all on function public.finished_items(jsonb) from public, anon, authenticated;
select pg_temp.patch('public.get_phase3_7_workspace_v1()','finished_items','  return v_data ||','  v_data := jsonb_set(v_data,''{reminders,queue}'',public.finished_items(coalesce(v_data#>''{reminders,queue}'',''[]''::jsonb)));
  return v_data ||');
-- END OF PART 3

notify pgrst, 'reload schema';
commit;
