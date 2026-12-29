-- 050: fixes from the full system test. Synthetic data; each case rolls back.
create function pg_temp.want(p_case text, p_got text, p_want text) returns void language plpgsql as $$ begin if p_got is distinct from p_want then raise exception E'%\n got  %\n want %', p_case, p_got, p_want; end if; end $$;
create function pg_temp.usr(p_role text, p_bu text) returns uuid language plpgsql as $$ declare u uuid := gen_random_uuid(); begin insert into auth.users(id,email) values (u,u||'@example.test');
  insert into public.user_roles(user_id,role,business_unit_id) values (u,p_role,(select id from public.business_units where code=p_bu)); return u; end $$;
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$ declare r jsonb; begin perform set_config('request.jwt.claim.sub',p_user::text,true); perform set_config('role','authenticated',true); execute 'select '||p_sql into r; perform set_config('role','none',true); return r; end $$;
create function pg_temp.fails(p_case text, p_user uuid, p_sql text, p_like text) returns void language plpgsql as $$ declare m text; begin begin perform pg_temp.call(p_user,p_sql); exception when others then m := sqlerrm; end; perform set_config('role','none',true);
  if m is null then raise exception '% : was allowed', p_case; end if; if m not ilike '%'||p_like||'%' then raise exception '% : wrong error: %', p_case, m; end if; end $$;

begin; do $$ declare e uuid; b uuid; d uuid; g uuid; i uuid; f uuid[]; x jsonb; tech uuid := (select id from public.business_units where code='TECH'); begin
  e := pg_temp.usr('compliance_executive',null); b := pg_temp.usr('compliance_manager',null);
  insert into public.regulatory_documents(title,source_org,status) values ('Technology PD','Sample Regulator','active') returning id into d;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,review_status,applicability_status,classification) values (d,'1.1','Encrypt customer information stored on portable devices.','confirmed','applicable','S'),(d,'1.2','Privileged accounts must use multi-factor authentication tokens.','confirmed','applicable','S');
  insert into public.internal_documents(title,document_type,status) values ('IT policy','policy','active') returning id into i;
  insert into public.internal_document_sections(internal_document_id,section_number,section_title,content,page_start) values (i,'1','Purpose','Rules for staff.',1),(i,'2','Encryption','Customer information stored on portable devices is encrypted.',2),(i,'3','Accounts','Privileged accounts use multi-factor authentication tokens.',3);
  g := (pg_temp.call(e,format('public.create_manual_gap_assessment_v1(%L,%L,''A'')',d,tech))->>'assessment_id')::uuid;
  select array_agg(fi.id order by c.clause_number) into f from public.gap_assessment_findings fi join public.regulatory_clauses c on c.id=fi.regulatory_clause_id where fi.assessment_id=g;
  perform pg_temp.call(e,format('public.record_gap_assessment_v1(%L,''non_compliant'',null,''No rule'',''No policy yet'')',f[1])); update public.gap_assessment_findings set assessed_at=now()-interval '1 hour' where id=f[1];
  perform pg_temp.call(e,format('public.add_gap_assessment_source_v1(%L,%L)',g,i)); x := pg_temp.call(b,format('public.get_gap_assessment_workspace_v2(%L)',g))->'suggestions';
  perform pg_temp.want('document added after the result',(select string_agg((s->>'finding_id'=f[1]::text)::text||':'||(s->>'added_later'),',' order by (s->>'finding_id'=f[1]::text) desc) from jsonb_array_elements(x) s where (s->>'score')::numeric>=0.3),'true:true,false:false');
end $$; rollback;

begin; do $$ declare e uuid; b uuid; h uuid; ad uuid; ad2 uuid; mk uuid; hd uuid; d uuid; g uuid; i uuid; f uuid[]; c uuid[]; a uuid; r jsonb; x jsonb; tech uuid := (select id from public.business_units where code='TECH'); ops uuid; iss uuid; begin
  update public.user_roles set is_active=false; insert into public.business_units(code,name) values ('T50','Test unit fifty') returning id into ops;
  e := pg_temp.usr('compliance_executive',null); b := pg_temp.usr('compliance_manager',null); h := pg_temp.usr('head_compliance',null); ad := pg_temp.usr('admin',null); mk := pg_temp.usr('bu_maker','TECH'); hd := pg_temp.usr('bu_head','TECH');
  insert into public.regulatory_documents(title,source_org,status) values ('Fifty PD','Sample Regulator','active') returning id into d;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,review_status,applicability_status,classification) select d,'1.'||n,'Requirement '||n,'confirmed','applicable','S' from generate_series(1,4) n;
  select array_agg(id order by clause_number) into c from public.regulatory_clauses where document_id=d;
  g := (pg_temp.call(e,format('public.create_manual_gap_assessment_v1(%L,%L,''A'')',d,ops))->>'assessment_id')::uuid;
  select array_agg(fi.id order by q.clause_number) into f from public.gap_assessment_findings fi join public.regulatory_clauses q on q.id=fi.regulatory_clause_id where fi.assessment_id=g;
  perform pg_temp.call(e,format('public.record_gap_assessment_v1(%L,''non_compliant'',null,''No rule'',''Read it'')',f[1]));
  -- B-13: the same text saved by a colleague does not free the assessor to confirm
  perform pg_temp.call(b,format('public.record_gap_assessment_v1(%L,''non_compliant'',null,''No rule'',''Read it'')',f[1]));
  perform pg_temp.fails('B-13 own assessment after a re-save',e,format('public.review_gap_finding_v2(%L,''non_compliant'',null)',f[1]),'different person');
  perform pg_temp.call(b,format('public.review_gap_finding_v2(%L,''non_compliant'',null)',f[1]));
  perform pg_temp.fails('B-05 endless date',e,format('public.create_remediation_from_gap_v1(%L,%L,''Fix'',''d'',''infinity'',''low'')',f[1],tech),'must be between');
  a := (pg_temp.call(e,format('public.create_remediation_from_gap_v1(%L,%L,''Fix it'',''d'',%L,''high'')',f[1],tech,public.malaysia_today()+30))->>'action_id')::uuid;
  -- C-07: the result stays with the assessed unit, the action goes to the other unit
  x := (select j from jsonb_array_elements(pg_temp.call(h,'public.get_dashboard_records_v1()')->'items') j where j->>'finding_id'=f[1]::text);
  perform pg_temp.want('C-07 units',(x->>'bu')||(x->>'assessed_bu'),tech::text||ops::text);
  x := (select j from jsonb_array_elements(pg_temp.call(mk,'public.get_dashboard_records_v1()')->'items') j where j->>'action_id'=a::text);
  perform pg_temp.want('C-07 unit user sees no result of another unit',((x->>'posture') is null and (x->>'assessed_bu') is null)::text,'true');
  -- A-01, B-01: fixed while other clauses are still open
  update public.gap_assessment_findings set status='remediated' where id=f[1]; update public.remediation_actions set status='closed' where id=a;
  foreach i in array f[2:4] loop perform pg_temp.call(e,format('public.record_gap_assessment_v1(%L,''compliant'',''In place'',null,''Read it'')',i)); r := pg_temp.call(b,format('public.review_gap_finding_v2(%L,''compliant'',null)',i)); end loop;
  perform pg_temp.want('B-01 assessment finishes',(select status from public.gap_assessments where id=g),'approved');
  perform pg_temp.want('A-01 own result',(select outcome from public.current_gap_findings() where finding_id=f[1]),'remediated');
  x := (select j from jsonb_array_elements(pg_temp.call(h,'public.get_compliance_overview_v1()')->'posture_by_document') j where j->>'document_id'=d::text);
  perform pg_temp.want('A-01 report',concat_ws(' ',x->>'total',x->>'compliant',x->>'remediated',x->>'non_compliant'),'4 3 1 0');
  -- N-02: a failed control test takes the clause out of "Fixed and verified" until the issue is closed
  insert into public.cet_schedules(finding_id,source_action_id,business_unit_id,control_title,frequency,status,anchor_date,created_by) values (f[1],a,tech,'Control','quarterly','active',public.malaysia_today(),b) returning id into iss;
  insert into public.control_issues(schedule_id,business_unit_id,title,tags,severity,status,created_by) values (iss,tech,'Failed',array['CET fail'],'high','awaiting_bu',b) returning id into iss;
  perform pg_temp.want('N-02 failed control',(select outcome from public.current_gap_findings() where finding_id=f[1]),'non_compliant');
  insert into public.cet_tests(schedule_id,test_no,kind,due_date,status) select schedule_id,1,'cycle',public.malaysia_today(),'failed' from public.control_issues where id=iss; update public.control_issues set status='closed' where id=iss;
  perform pg_temp.want('N-02 issue closed, retest still due',(select outcome from public.current_gap_findings() where finding_id=f[1]),'non_compliant');
  insert into public.cet_tests(schedule_id,test_no,kind,due_date,status) select schedule_id,2,'retest',public.malaysia_today(),'passed' from public.control_issues where id=iss;
  perform pg_temp.want('N-02 retest passed',(select outcome from public.current_gap_findings() where finding_id=f[1]),'remediated');
  -- B-07, A-02, A-20
  perform pg_temp.fails('B-07 reject without a reason',b,format('public.review_regulatory_clause_v3(%L,''rejected'',''applicable'',''S'',null,null)',c[4]),'reject a clause');
  perform pg_temp.fails('A-02 old screen',e,format('public.review_regulatory_clause_v3(%L,''rejected'',''applicable'',''S'',''Heading'',now()-interval ''1 day'')',c[4]),'Another person');
  perform pg_temp.fails('B-07 old function',b,format('public.review_regulatory_clause_v2(%L,''rejected'',''applicable'',''S'',''x'')',c[4]),'permission denied');
  perform pg_temp.fails('B-20 a confirmed result needs the manager',e,format('public.review_regulatory_clause_v3(%L,''rejected'',''applicable'',''S'',''Heading only'',null)',c[4]),'Only the Compliance Manager');
  perform pg_temp.call(b,format('public.review_regulatory_clause_v3(%L,''rejected'',''applicable'',''S'',''Heading only'',null)',c[4]));
  perform pg_temp.want('A-20 rejected clause has no result',(select count(*)::text from public.current_gap_findings() where clause=c[4]),'0');
  -- A-04
  x := (select j from jsonb_array_elements(pg_temp.call(h,'public.get_audit_log_v1(p_search => ''Heading only'')')->'events') j limit 1);
  perform pg_temp.want('N-05 the reason can be found',(x is not null)::text,'true');
  if x is null then x := (select j from jsonb_array_elements(pg_temp.call(h,'public.get_audit_log_v1()')->'events') j where j->>'action'='regulatory_clause_reviewed' limit 1); end if;
  perform pg_temp.want('A-04 item, result, reason',concat_ws(' | ',x->>'item',x->>'result',x->>'comment'),'Fifty PD, clause 1.4 | rejected, applicable | Heading only');
  -- A-05, B-08
  perform pg_temp.fails('A-05 last Head of Compliance',ad,format('public.save_person_v1(%L,null,null,''none'')',h),'only Head of Compliance');
  perform pg_temp.want('A-05 note',pg_temp.call(ad,format('public.save_person_v1(%L,null,null,''none'')',hd))->>'note','This unit now has no HOD, so the Head of Compliance checks its items');
  -- B-11
  begin update public.remediation_actions set action_description=repeat('x',20001) where id=a; raise exception 'accepted'; exception when others then perform pg_temp.want('B-11 limit',left(sqlerrm,20),'The text is too long'); end;
  -- B-16
  perform pg_temp.call(e,format('public.add_regulator_submission_v1(''Annual return'',''SR'',%L,null)',public.malaysia_today()+9));
  perform pg_temp.fails('B-16 same submission twice',e,format('public.add_regulator_submission_v1(''annual return'',''sr'',%L,null)',public.malaysia_today()+9),'already in the list');
end $$; rollback;
