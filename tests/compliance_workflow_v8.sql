-- Flow v8: remediation response, HOD check, Compliance review, extension chain (038), CET cycle and Control Issues (039).
-- Synthetic data, one transaction, rolled back. Calls run as the browser role, so missing grants fail too.
begin;
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb; begin
  perform set_config('request.jwt.claim.sub', p_user::text, true); perform set_config('role','authenticated',true);
  execute 'select '||p_sql into r; perform set_config('role','none',true); return r; end $$;
create function pg_temp.fails(p_case text, p_user uuid, p_sql text, p_like text) returns void language plpgsql as $$
declare m text; begin
  begin perform pg_temp.call(p_user,p_sql); exception when others then m := sqlerrm; end;
  perform set_config('role','none',true);
  if m is null then raise exception '% : was allowed', p_case; end if;
  if m not ilike '%'||p_like||'%' then raise exception '% : wrong error: %', p_case, m; end if; end $$;
create function pg_temp.want(p_case text, p_got text, p_want text) returns void language plpgsql as $$
begin if p_got is distinct from p_want then raise exception '% : got %, want %', p_case, p_got, p_want; end if; end $$;
create function pg_temp.usr(p_role text, p_bu text) returns uuid language plpgsql as $$
declare u uuid := gen_random_uuid(); begin insert into auth.users(id,email) values (u,p_role||coalesce('.'||p_bu,'')||'@example.test');
  insert into public.user_roles(user_id,role,business_unit_id) values (u,p_role,(select id from public.business_units where code=p_bu)); return u; end $$;
create sequence pg_temp.n;
-- A file as storage would hold it, and the JSON the browser sends
create function pg_temp.pdf(p_user uuid, p_ext text default 'pdf', p_mime text default 'application/pdf') returns text language plpgsql as $$
declare v text := p_user||'/evidence/'||nextval('pg_temp.n')||'.'||p_ext; begin
  insert into storage.objects(id,bucket_id,name,metadata) values (gen_random_uuid(),'noventra-compliance-files',v,jsonb_build_object('mimetype',p_mime,'size',1234));
  return quote_literal(jsonb_build_object('storage_path',v,'file_name','proof.'||p_ext))||'::jsonb'; end $$;
create function pg_temp.act(p_bu text, p_eff date default null) returns uuid language plpgsql as $$
declare doc uuid; cl uuid; ga uuid; fi uuid; a uuid; begin
  insert into public.regulatory_documents(title,source_org,effective_date) values ('SYNTHETIC PD','Test',p_eff) returning id into doc;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,classification) values (doc,'10.1','x','S') returning id into cl;
  insert into public.gap_assessments(title,regulatory_document_id) values ('SYNTHETIC',doc) returning id into ga;
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (ga,cl,'non_compliant','confirmed') returning id into fi;
  insert into public.remediation_actions(finding_id,action_title,owner_business_unit_id,due_date,status) values (fi,'Synthetic control',(select id from public.business_units where code=p_bu),public.malaysia_today()+30,'open') returning id into a;
  return a; end $$;

-- Moves a schedule so that its open test is due on p_due and the calendar starts there
create function pg_temp.shift(p_sch uuid, p_due date) returns void language sql as $$
  update public.cet_tests set due_date=p_due-300 where schedule_id=p_sch and status not in ('due','submitted');
  update public.cet_tests set due_date=p_due where schedule_id=p_sch and status in ('due','submitted');
  update public.cet_schedules set anchor_date=p_due where id=p_sch $$;

do $$
declare mk uuid:=pg_temp.usr('bu_maker','OPS'); hod uuid:=pg_temp.usr('bu_head','OPS'); mk2 uuid:=pg_temp.usr('bu_maker','TECH'); hod2 uuid:=pg_temp.usr('bu_head','TECH');
  cm uuid:=pg_temp.usr('compliance_manager',null); ex uuid:=pg_temp.usr('compliance_executive',null); hoc uuid:=pg_temp.usr('head_compliance',null); adm uuid:=pg_temp.usr('admin',null);
  a uuid; b uuid; s uuid; r jsonb; x uuid; f text; t uuid; i uuid; sch uuid; a2 uuid; tm uuid; rc uuid; inact uuid; d date := public.malaysia_today(); n int; ccmk uuid; cchod uuid; hoc2 uuid; p text;
begin
  -- A. Response -> HOD returns -> response again -> HOD verifies -> Compliance rejects -> third round -> verified with CET
  a := pg_temp.act('OPS');
  perform pg_temp.fails('A1 other unit', mk2, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,pg_temp.pdf(mk2)),'only the responsible Business Unit');
  perform pg_temp.fails('A2 Compliance cannot respond', ex, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,pg_temp.pdf(ex)),'only the responsible Business Unit');
  perform pg_temp.fails('A3 note', mk, format('public.submit_remediation_response_v1(%L,''remediated'','' '',%s)',a,pg_temp.pdf(mk)),'note is required');
  perform pg_temp.fails('A3b blank note', mk, format('public.submit_remediation_response_v1(%L,''remediated'',E''\n\t '',%s)',a,pg_temp.pdf(mk)),'note is required');
  perform pg_temp.fails('A4 no file', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',null)',a),'PDF file is required');
  perform pg_temp.fails('A5 Word file', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,pg_temp.pdf(mk,'docx','application/msword')),'Only PDF');
  perform pg_temp.fails('A6 renamed file', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,pg_temp.pdf(mk,'pdf','image/png')),'Only PDF');
  perform pg_temp.fails('A7 someone else''s file', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,pg_temp.pdf(hod)),'uploaded by you');
  perform pg_temp.fails('A8 invented file', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',''{"storage_path":"%s/none.pdf","file_name":"none.pdf"}'')',a,mk),'not found');
  perform pg_temp.fails('A9 type', mk, format('public.submit_remediation_response_v1(%L,null,''done'',%s)',a,pg_temp.pdf(mk)),'Choose remediated');
  f := pg_temp.pdf(mk);
  s := (pg_temp.call(mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,f))->>'submission_id')::uuid;
  perform pg_temp.fails('A10 twice', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''again'',%s)',a,pg_temp.pdf(mk)),'already under review');
  perform pg_temp.fails('A11 extension during review', mk, format('public.request_remediation_extension_live_v1(%L,%L,''later'')',a,d+60),'already under review');
  perform pg_temp.fails('A12 maker checks own', mk, format('public.review_remediation_hod_v1(%L,''verified'')',s),'does not permit');
  perform pg_temp.fails('A13 other HOD', hod2, format('public.review_remediation_hod_v1(%L,''verified'')',s),'belongs to the HOD');
  perform pg_temp.fails('A14 Head of Compliance while an HOD exists', hoc, format('public.review_remediation_hod_v1(%L,''verified'')',s),'belongs to the HOD');
  perform pg_temp.fails('A15 Compliance before HOD', cm, format('public.review_remediation_compliance_v1(%L,''verified'')',s),'not waiting for Compliance');
  perform pg_temp.fails('A16 old review call skips HOD', cm, format('public.review_remediation_evidence_live_v1((select evidence_id from public.remediation_submissions limit 1),''approved'')'),'permission denied');
  perform pg_temp.fails('A16b old review call during review', cm, format('public.review_remediation_evidence_live_v1(%L,''approved'')',(select evidence_id from public.remediation_submissions where id=s)),'HOD and Compliance');
  perform pg_temp.fails('A17 old closure call', cm, format('public.verify_remediation_closure_live_v1(%L,''x'')',a),'HOD and Compliance');
  perform pg_temp.fails('A18 return needs comment', hod, format('public.review_remediation_hod_v1(%L,''returned'','' '')',s),'comment is required');
  perform pg_temp.fails('A19 empty decision', hod, format('public.review_remediation_hod_v1(%L,null)',s),'Decision must be');
  perform pg_temp.call(hod, format('public.review_remediation_hod_v1(%L,''returned'',''Missing page 2'')',s));
  perform pg_temp.want('A20 returned', (select status from public.remediation_actions where id=a), 'returned');
  perform pg_temp.fails('A21 file reuse', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%s)',a,f),'already been submitted');
  s := (pg_temp.call(mk, format('public.submit_remediation_response_v1(%L,''remediated'',''round 2'',%s)',a,pg_temp.pdf(mk)))->>'submission_id')::uuid;
  perform pg_temp.call(hod, format('public.review_remediation_hod_v1(%L,''verified'')',s));
  perform pg_temp.fails('A22 executive cannot close', ex, format('public.review_remediation_compliance_v1(%L,''verified'')',s),'does not permit');
  perform pg_temp.fails('A23 reject needs comment', cm, format('public.review_remediation_compliance_v1(%L,''rejected'')',s),'comment is required');
  perform pg_temp.call(cm, format('public.review_remediation_compliance_v1(%L,''rejected'',''Not enough'')',s));
  s := (pg_temp.call(mk, format('public.submit_remediation_response_v1(%L,''claimed_compliant'',''round 3'',%s)',a,pg_temp.pdf(mk)))->>'submission_id')::uuid;
  perform pg_temp.call(hod, format('public.review_remediation_hod_v1(%L,''verified'',''ok'')',s));
  perform pg_temp.fails('A24 CET needs frequency', cm, format('public.review_remediation_compliance_v1(%L,''verified_cet'')',s),'CET frequency');
  perform pg_temp.fails('A25 CET date today', cm, format('public.review_remediation_compliance_v1(%L,''verified_cet'',null,''monthly'',%L)',s,d),'must be between');
  perform pg_temp.fails('A25b CET far ahead', cm, format('public.review_remediation_compliance_v1(%L,''verified_cet'',null,''monthly'',''infinity'')',s),'must be between');
  perform pg_temp.fails('A25c CET beyond one cycle', cm, format('public.review_remediation_compliance_v1(%L,''verified_cet'',null,''monthly'',%L)',s,d+40),'must be between');
  r := pg_temp.call(cm, format('public.review_remediation_compliance_v1(%L,''verified_cet'',''Good'',''quarterly'')',s)); sch := (r->>'cet_schedule_id')::uuid;
  perform pg_temp.want('A26 closed', (select ra.status||'/'||g.status from public.remediation_actions ra join public.gap_assessment_findings g on g.id=ra.finding_id where ra.id=a), 'closed/remediated');
  perform pg_temp.want('A27 evidence', (select string_agg(review_status,',' order by e.created_at, sb.round_no) from public.evidence_items e join public.remediation_submissions sb on sb.evidence_id=e.id where e.action_id=a), 'rejected,rejected,approved');
  perform pg_temp.fails('A28 closed action', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',a,pg_temp.pdf(mk)),'already closed');
  perform pg_temp.want('A29 trail', (select string_agg(step||':'||decision,' ' order by id) from public.workflow_decisions where entity_id=s), 'bu:submitted hod:verified compliance:verified_cet');
  select count(*) into n from public.audit_events where entity_type in ('remediation_submission','cet_schedule'); if n <> 9 then raise exception 'A30 audit rows: %', n; end if;

  -- B. Extension chain
  b := pg_temp.act('OPS', d+40);
  r := pg_temp.call(mk, format('public.request_remediation_extension_live_v1(%L,%L,''Vendor delay'')',b,d+60)); x := (r->>'extension_id')::uuid;
  perform pg_temp.want('B1 warning', r->>'past_effective_date','true');
  perform pg_temp.fails('B1a Compliance cannot request', ex, format('public.request_remediation_extension_live_v1(%L,%L,''x'')',b,d+70),'does not permit');
  perform pg_temp.fails('B1b other unit', mk2, format('public.request_remediation_extension_live_v1(%L,%L,''x'')',b,d+70),'only the responsible');
  perform pg_temp.fails('B1c endless date', mk, format('public.request_remediation_extension_live_v1(%L,''infinity'',''x'')',b),'must be between');
  perform pg_temp.fails('B2 response while extension open', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',b,pg_temp.pdf(mk)),'still open');
  perform pg_temp.fails('B3 Compliance first', cm, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'waiting for the HOD');
  perform pg_temp.fails('B4 Head of Compliance first', hoc, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'waiting for the HOD');
  perform pg_temp.fails('B5 other HOD', hod2, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'waiting for the HOD');
  perform pg_temp.call(hod, format('public.review_remediation_extension_live_v1(%L,''approved'')',x));
  perform pg_temp.fails('B6 HOD twice', hod, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'already acted');
  perform pg_temp.fails('B7 Head of Compliance skips', hoc, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'waiting for Compliance');
  perform pg_temp.call(cm, format('public.review_remediation_extension_live_v1(%L,''approved'')',x));
  if (select revised_due_date from public.remediation_actions where id=b) is not null then raise exception 'B8 date moved before final approval'; end if;
  perform pg_temp.fails('B9 manager twice', cm, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'already acted');
  r := pg_temp.call(hoc, format('public.review_remediation_extension_live_v1(%L,''approved'',''ok'')',x));
  perform pg_temp.want('B10 approved', r->>'status'||' '||(select revised_due_date::text from public.remediation_actions where id=b),'approved '||(d+60)::text);
  x := (pg_temp.call(mk, format('public.request_remediation_extension_live_v1(%L,%L,''More'')',b,d+90))->>'extension_id')::uuid;
  perform pg_temp.fails('B11 reject comment', hod, format('public.review_remediation_extension_live_v1(%L,''rejected'')',x),'comment is required');
  perform pg_temp.call(hod, format('public.review_remediation_extension_live_v1(%L,''rejected'',''No'')',x));
  perform pg_temp.want('B12 rejected', (select status||' '||stage from public.remediation_date_extensions where id=x)||' '||(select revised_due_date::text from public.remediation_actions where id=b),'rejected done '||(d+60)::text);

  -- C. Dual role: the HOD is the maker, so the Head of Compliance checks, and cannot also do the Compliance review
  s := (pg_temp.call(hod, format('public.submit_remediation_response_v1(%L,''remediated'',''by HOD'',%s)',b,pg_temp.pdf(hod)))->>'submission_id')::uuid;
  perform pg_temp.fails('C1 own work', hod, format('public.review_remediation_hod_v1(%L,''verified'')',s),'your own work');
  perform pg_temp.call(hoc, format('public.review_remediation_hod_v1(%L,''verified'')',s));
  perform pg_temp.fails('C2 same person twice', hoc, format('public.review_remediation_compliance_v1(%L,''verified'')',s),'already acted');
  perform pg_temp.call(cm, format('public.review_remediation_compliance_v1(%L,''verified'')',s));
  perform pg_temp.want('C3 no CET created', (select count(*)::text from public.cet_schedules where source_action_id=b),'0');

  -- D. CET: pass moves to the next cycle on the calendar
  select id into t from public.cet_tests where schedule_id=sch and status='due';
  perform pg_temp.want('D0 first due', (select due_date::text from public.cet_tests where id=t),(d+interval '3 months')::date::text);
  perform pg_temp.fails('D0b too early', mk, format('public.submit_cet_evidence_v1(%L,''x'',%s)',t,pg_temp.pdf(mk)),'can be sent from');
  perform pg_temp.shift(sch,d+10);
  perform pg_temp.fails('D1 other unit', mk2, format('public.submit_cet_evidence_v1(%L,''x'',%s)',t,pg_temp.pdf(mk2)),'only the responsible');
  perform pg_temp.fails('D2 PDF only', mk, format('public.submit_cet_evidence_v1(%L,''x'',%s)',t,pg_temp.pdf(mk,'png','image/png')),'Only PDF');
  perform pg_temp.fails('D3 review before evidence', ex, format('public.review_cet_test_v1(%L,''pass'')',t),'not waiting for review');
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''Q1 log'',%s)',t,pg_temp.pdf(mk)));
  perform pg_temp.fails('D4 HOD cannot review CET', hod, format('public.review_cet_test_v1(%L,''pass'')',t),'does not permit');
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t));
  perform pg_temp.want('D5 next due', r->>'next_due_date', (d+10+interval '3 months')::date::text);
  t := (r->>'next_test_id')::uuid; perform pg_temp.shift(sch,d-200);   -- late test: stays on the calendar, never a past date
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''late'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t));
  perform pg_temp.want('D6 late', r->>'next_due_date', (select min(((d-200)+g*interval '3 months')::date)::text from generate_series(1,9) g where ((d-200)+g*interval '3 months')::date > d));
  -- month ends: a calendar that starts on the 31st stays on the last day of the month
  t := (r->>'next_test_id')::uuid; update public.cet_schedules set anchor_date='2026-01-31', frequency='monthly' where id=sch;
  update public.cet_tests set due_date='2026-02-28' where id=t; update public.cet_tests set due_date='2026-01-31' where schedule_id=sch and id<>t;
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''feb'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t)); x := null;
  perform pg_temp.want('D7 month end', r->>'next_due_date', ((date_trunc('month',(r->>'next_due_date')::date)+interval '1 month - 1 day')::date)::text);
  if (r->>'next_due_date')::date not between d+1 and d+31 then raise exception 'D8 wrong month: %', r; end if;
  update public.cet_schedules set frequency='quarterly' where id=sch;

  -- E. CET: fail creates the issue at once; closure creates the retest; retest pass returns to the cycle
  t := (r->>'next_test_id')::uuid; perform pg_temp.shift(sch,d+5); p := (d+5)::text;
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''weak'',%s)',t,pg_temp.pdf(mk)));
  perform pg_temp.fails('E1 comment', ex, format('public.review_cet_test_v1(%L,''fail'',null,''high'')',t),'comment is required');
  perform pg_temp.fails('E2 severity', ex, format('public.review_cet_test_v1(%L,''fail'',''gap'')',t),'severity');
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''fail'',''Feb missing'',''high'')',t)); i := (r->>'issue_id')::uuid;
  perform pg_temp.want('E3 no next test yet', (select count(*)::text from public.cet_tests where schedule_id=sch and status in ('due','submitted')),'0');
  perform pg_temp.fails('E4 fix before opening', mk, format('public.submit_control_issue_v2(%L,''x'')',i),'not ready');
  perform pg_temp.fails('E4b page that was open during the change', mk, format('public.submit_control_issue_fix_v1(%L,''x'',%s)',i,pg_temp.pdf(mk)),'Refresh the page');
  perform pg_temp.fails('E5 other unit', mk2, format('public.open_control_issue_v2(%L,%L,''x'',''y'',%L)',i,mk2,d+10),'not found');
  perform pg_temp.fails('E6 what happened', mk, format('public.open_control_issue_v2(%L,%L,'''',''y'',%L)',i,mk,d+10),'what happened');
  perform pg_temp.fails('E7 past date', mk, format('public.open_control_issue_v2(%L,%L,''x'',''y'',%L)',i,mk,d-1),'must be between');
  perform pg_temp.fails('E7b endless date', mk, format('public.open_control_issue_v2(%L,%L,''x'',''y'',''infinity'')',i,mk),'must be between');
  perform pg_temp.call(mk, format('public.open_control_issue_v2(%L,%L,''Nobody saw the alert'',''No alert'',%L)',i,mk,d+10));
  a2 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''Add alert'',%L,%L)',i,mk,d+5))->>'action_id')::uuid; perform pg_temp.call(mk, format('public.register_issue_actions_v1(%L)',i));
  perform pg_temp.fails('E7c other unit sends the proof', mk2, format('public.complete_issue_action_v1(%L,''x'',%s)',a2,pg_temp.pdf(mk2)),'not found');
  perform pg_temp.call(mk, format('public.complete_issue_action_v1(%L,''Fixed'',%s)',a2,pg_temp.pdf(mk))); perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''No alert'')',i));
  perform pg_temp.fails('E7d details during review', mk, format('public.open_control_issue_v2(%L,%L,''x'',''y'',%L)',i,mk,d+10),'cannot be changed');
  perform pg_temp.fails('E8 Compliance before HOD', cm, format('public.review_control_issue_compliance_v1(%L,''closed'')',i),'not waiting for Compliance');
  perform pg_temp.fails('E9 other HOD', hod2, format('public.review_control_issue_hod_v1(%L,''verified'')',i),'not found');
  perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''returned'',''Show the alert'')',i));
  perform pg_temp.call(hod, format('public.complete_issue_action_v1(%L,''New proof'',%s)',a2,pg_temp.pdf(hod))); perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''Shared mailbox'')',i));
  perform pg_temp.fails('E9b HOD checks own proof', hod, format('public.review_control_issue_hod_v1(%L,''verified'')',i),'your own work');
  perform pg_temp.call(hoc, format('public.review_control_issue_hod_v1(%L,''verified'')',i));
  perform pg_temp.fails('E9c same person closes', hoc, format('public.review_control_issue_compliance_v1(%L,''closed'')',i),'already acted');
  perform pg_temp.call(cm, format('public.review_control_issue_compliance_v1(%L,''rejected'',''Unclear'')',i));
  perform pg_temp.call(mk, format('public.complete_issue_action_v1(%L,''Alert to duty phone'',%s)',a2,pg_temp.pdf(mk))); perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''Mailbox not monitored'')',i));
  perform pg_temp.want('E10 cause confirmed', (select root_cause||' '||due_date from public.control_issues where id=i),'Mailbox not monitored '||(d+10));
  perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''verified'')',i));
  perform pg_temp.fails('E10b retest far away', cm, format('public.review_control_issue_compliance_v1(%L,''closed'',null,''9999-12-31'')',i),'must be between');
  r := pg_temp.call(cm, format('public.review_control_issue_compliance_v1(%L,''closed'')',i));
  perform pg_temp.want('E11 retest', (select kind||' '||due_date from public.cet_tests where id=(r->>'retest_id')::uuid),'retest '||(d+14));
  t := (r->>'retest_id')::uuid; update public.cet_tests set due_date=d+100 where id=t; -- a late retest must not move the calendar
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''retest'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t));
  perform pg_temp.want('E12 back on the calendar', r->>'next_due_date', (p::date+interval '3 months')::date::text);
  -- more frequent testing pulls the waiting test forward; the next date follows the new calendar
  t := (r->>'next_test_id')::uuid; update public.cet_schedules set anchor_date=d+300, frequency='yearly' where id=sch;
  update public.cet_tests set due_date=d-65 where schedule_id=sch and id<>t; update public.cet_tests set due_date=d+300 where id=t;
  r := pg_temp.call(cm, format('public.set_cet_frequency_v1(%L,''monthly'',''Higher risk'')',sch));
  perform pg_temp.want('E12a moved forward', r->>'due_date_moved_to', (select min((d+300-k*interval '1 month')::date)::text from generate_series(0,20) k where (d+300-k*interval '1 month')::date >= d+14));
  update public.cet_tests set due_date=due_date-15 where id=t;
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''gone'',%s)',t,pg_temp.pdf(mk)));
  perform pg_temp.fails('E12a2 return needs a missing file', ex, format('public.review_cet_test_v1(%L,''return'')',t),'choose pass or fail');
  delete from storage.objects o using public.workflow_files w, public.cet_tests z where z.id=t and w.id=z.file_id and o.name=w.storage_path;
  perform pg_temp.fails('E12a3 pass without file', ex, format('public.review_cet_test_v1(%L,''pass'')',t),'file is missing');
  perform pg_temp.call(ex, format('public.review_cet_test_v1(%L,''return'')',t));
  -- passing early never repeats a date
  update public.cet_schedules set anchor_date=d+20 where id=sch; update public.cet_tests set due_date=d+20 where id=t;
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''early'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t)); perform pg_temp.want('E12a4 early pass', r->>'next_due_date', (d+20+interval '1 month')::date::text);
  update public.cet_schedules set frequency='quarterly' where id=sch;
  t := (r->>'next_test_id')::uuid; perform pg_temp.shift(sch,d+6);
  perform pg_temp.call(cm, format('public.set_cet_frequency_v1(%L,''monthly'',''Higher risk'')',sch));
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''q'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''pass'')',t));
  perform pg_temp.want('E12b new frequency', r->>'next_due_date', (d+6+interval '1 month')::date::text);
  t := (r->>'next_test_id')::uuid; perform pg_temp.shift(sch,d+6);
  perform pg_temp.call(mk, format('public.submit_cet_evidence_v1(%L,''q'',%s)',t,pg_temp.pdf(mk)));
  r := pg_temp.call(ex, format('public.review_cet_test_v1(%L,''fail'',''again'',''low'')',t));
  perform pg_temp.want('E13 repeat flag', (select is_repeat::text||' '||array_to_string(tags,',') from public.control_issues where id=(r->>'issue_id')::uuid),'true Regulatory,CET fail');
  i := (r->>'issue_id')::uuid;

  -- F. Frequency and retirement
  perform pg_temp.fails('F1 BU sets frequency', mk, format('public.set_cet_frequency_v1(%L,''monthly'',''x'')',sch),'does not permit');
  perform pg_temp.fails('F2 BU retires', hod, format('public.request_cet_retirement_v1(%L,''x'')',sch),'does not permit');
  perform pg_temp.call(hoc, format('public.request_cet_retirement_v1(%L,''Clause dropped'')',sch));
  perform pg_temp.fails('F2b own request', hoc, format('public.review_cet_retirement_v1(%L,''approved'')',sch),'your own request');
  perform pg_temp.call(hoc, format('public.withdraw_cet_retirement_v1(%L,''Manager to request'')',sch));
  perform pg_temp.call(cm, format('public.request_cet_retirement_v1(%L,''Clause dropped'')',sch));
  perform pg_temp.fails('F3 manager approves', cm, format('public.review_cet_retirement_v1(%L,''approved'')',sch),'does not permit');
  perform pg_temp.fails('F4 open issue', hoc, format('public.review_cet_retirement_v1(%L,''approved'')',sch),'open control issue');
  perform pg_temp.call(mk, format('public.open_control_issue_v2(%L,%L,''w'',''r'',%L)',i,mk,d+1)); a2 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''c'',%L,%L)',i,mk,d))->>'action_id')::uuid; perform pg_temp.call(mk, format('public.register_issue_actions_v1(%L)',i));
  perform pg_temp.call(mk, format('public.complete_issue_action_v1(%L,''f'',%s)',a2,pg_temp.pdf(mk))); perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''r'')',i));
  perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''verified'')',i)); perform pg_temp.call(cm, format('public.review_control_issue_compliance_v1(%L,''closed'')',i));
  perform pg_temp.call(hoc, format('public.review_cet_retirement_v1(%L,''approved'')',sch));
  perform pg_temp.want('F5 retired', (select s2.status||' '||count(t2.id) from public.cet_schedules s2 left join public.cet_tests t2 on t2.schedule_id=s2.id and t2.status in ('due','submitted') where s2.id=sch group by s2.status),'retired 0');

  perform pg_temp.fails('F5b retired stays retired', cm, format('public.withdraw_cet_retirement_v1(%L,''x'')',sch),'No retirement request');
  perform pg_temp.want('F6 cancelled test is on record', (select count(*)::text from public.workflow_decisions w join public.cet_tests z on z.id=w.entity_id where z.schedule_id=sch and w.decision='cancelled'),'1');

  -- G. Unit without an HOD: Head of Compliance covers the HOD check
  ccmk := pg_temp.usr('bu_maker','CC'); inact := pg_temp.usr('bu_head','CC'); update public.user_roles set is_active=false where user_id=inact; a := pg_temp.act('CC');
  s := (pg_temp.call(ccmk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',a,pg_temp.pdf(ccmk)))->>'submission_id')::uuid;
  perform pg_temp.want('G1 offered', pg_temp.call(hoc, format('public.get_remediation_workflow_v1(%L)',a))#>>'{actions,0,available_actions}','["hod_review"]');
  perform pg_temp.call(hoc, format('public.review_remediation_hod_v1(%L,''verified'')',s));
  x := (pg_temp.call(mk, format('public.request_remediation_extension_live_v1(%L,%L,''x'')',pg_temp.act('OPS'),d+50))->>'extension_id')::uuid;

  -- the Head of Compliance covers the missing HOD and still gives the final approval
  a2 := pg_temp.act('CC'); tm := (pg_temp.call(ccmk, format('public.request_remediation_extension_live_v1(%L,%L,''x'')',a2,d+50))->>'extension_id')::uuid;
  perform pg_temp.want('G2 no effective date is unknown, not false', (select coalesce(past_effective_date::text,'unknown') from public.remediation_date_extensions where id=tm),'unknown');
  perform pg_temp.call(hoc, format('public.review_remediation_extension_live_v1(%L,''approved'')',tm));
  perform pg_temp.call(cm, format('public.review_remediation_extension_live_v1(%L,''approved'')',tm));
  perform pg_temp.want('G3', pg_temp.call(hoc, format('public.review_remediation_extension_live_v1(%L,''approved'')',tm))->>'status','approved');
  -- a person whose role changes cannot take a second step
  rc := pg_temp.usr('bu_head','OPS'); perform pg_temp.call(rc, format('public.review_remediation_extension_live_v1(%L,''approved'')',x));
  update public.user_roles set role='compliance_manager', business_unit_id=null where user_id=rc;
  perform pg_temp.fails('G4 role change', rc, format('public.review_remediation_extension_live_v1(%L,''approved'')',x),'already acted');
  perform pg_temp.fails('G4b other unit withdraws', mk2, format('public.withdraw_remediation_extension_v1(%L,''x'')',x),'only the responsible');
  perform pg_temp.call(mk, format('public.withdraw_remediation_extension_v1(%L,''No longer needed'')',x));
  perform pg_temp.want('G4c withdrawn', pg_temp.call(mk, format('public.get_remediation_workflow_v1(%L)',(select action_id from public.remediation_date_extensions where id=x)))#>>'{actions,0,available_actions}','["submit_response", "request_extension"]');
  a2 := pg_temp.act('OPS'); update public.remediation_actions set due_date=d-100 where id=a2;
  perform pg_temp.fails('G4d extension to a past date', mk, format('public.request_remediation_extension_live_v1(%L,%L,''x'')',a2,d-50),'must be between');
  -- the old route: no evidence upload, no approval, no closure, no server key
  perform pg_temp.fails('G5 old upload', mk, 'public.register_secure_upload_v1(''{"module_key":"evidence"}'')','sent with the response');
  a2 := pg_temp.act('OPS'); insert into public.evidence_items(action_id,title,uploaded_by) values (a2,'old',mk) returning id into tm;
  perform pg_temp.want('G5b Compliance is offered the return', pg_temp.call(cm, format('public.get_remediation_workflow_v1(%L)',a2))#>>'{actions,0,available_actions}','["return_old_evidence"]');
  perform pg_temp.fails('G6 old approval', cm, format('public.review_remediation_evidence_live_v1(%L,''approved'')',tm),'only be rejected');
  perform pg_temp.fails('G7 old closure', cm, format('public.verify_remediation_closure_live_v1(%L,''x'')',a2),'HOD and Compliance');
  perform pg_temp.fails('G8 respond before old evidence is returned', mk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',a2,pg_temp.pdf(mk)),'Older evidence');
  perform pg_temp.call(cm, format('public.review_remediation_evidence_live_v1(%L,''rejected'',''Please respond again'')',tm));
  tm := (pg_temp.call(mk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',a2,pg_temp.pdf(mk)))->>'submission_id')::uuid;
  update public.remediation_actions set status='closed' where id=a2;
  perform pg_temp.fails('G9 closed elsewhere', hod, format('public.review_remediation_hod_v1(%L,''returned'',''x'')',tm),'already closed');

  -- H. What each role sees
  perform pg_temp.want('H1 unit scope', (select string_agg(distinct j->>'business_unit',',') from jsonb_array_elements(pg_temp.call(mk,'public.get_remediation_workflow_v1()')->'actions') j),'Operations');
  perform pg_temp.want('H2 other unit by id', jsonb_array_length(pg_temp.call(mk2, format('public.get_remediation_workflow_v1(%L)',a))->'actions')::text,'0');
  perform pg_temp.want('H3 manager action', pg_temp.call(cm, format('public.get_remediation_workflow_v1(%L)',a))#>>'{actions,0,available_actions}','["compliance_review"]');
  perform pg_temp.want('H4 Head of Compliance already acted', pg_temp.call(hoc, format('public.get_remediation_workflow_v1(%L)',a))#>>'{actions,0,available_actions}','[]');
  perform pg_temp.want('H5 CET scope', jsonb_array_length(pg_temp.call(mk2,'public.get_cet_cycle_workspace_v1()')->'schedules')||' '||jsonb_array_length(pg_temp.call(mk,'public.get_cet_cycle_workspace_v1()')->'schedules'),'0 1');
  perform pg_temp.want('H6 issue scope', jsonb_array_length(pg_temp.call(hod2,'public.get_control_issues_v1()')->'issues')||' '||jsonb_array_length(pg_temp.call(hoc,'public.get_control_issues_v1()')->'issues'),'0 2');
  perform pg_temp.want('H6b counts follow the unit', concat_ws(' ',pg_temp.call(hod2,'public.get_control_issues_v1()')#>>'{counts,closed}',pg_temp.call(hoc,'public.get_control_issues_v1()')#>>'{counts,closed}',pg_temp.call(mk2,'public.get_remediation_workflow_v1()')#>>'{counts,closed}',pg_temp.call(mk2,'public.get_cet_cycle_workspace_v1()')#>>'{counts,active}'),'0 2 0 0');
  perform pg_temp.fails('H7 admin has no access', adm, 'public.get_control_issues_v1()','does not permit');
  perform pg_temp.fails('H8 not signed in', null, 'public.get_control_issues_v1()','Authentication required');

  -- I. Files: reviewers can open them, other units and admins cannot, and submitted files cannot be deleted
  select storage_path into p from public.workflow_files where uploaded_by=mk order by created_at limit 1;
  perform pg_temp.want('I1 read', concat_ws(',', pg_temp.call(hod,format('to_jsonb(public.can_read_evidence_file(%L))',p)), pg_temp.call(cm,format('to_jsonb(public.can_read_evidence_file(%L))',p)),
     pg_temp.call(hod2,format('to_jsonb(public.can_read_evidence_file(%L))',p)), pg_temp.call(adm,format('to_jsonb(public.can_read_evidence_file(%L))',p))),'true,true,false,false');
  execute 'alter table storage.objects enable row level security'; execute 'grant usage on schema storage to authenticated'; execute 'grant select, delete on storage.objects to authenticated';
  perform set_config('request.jwt.claim.sub',mk::text,true); perform set_config('role','authenticated',true);
  delete from storage.objects where name=p; get diagnostics n = row_count; perform set_config('role','none',true);
  perform pg_temp.want('I2 delete submitted file', n::text,'0');
  f := pg_temp.pdf(mk); perform set_config('role','authenticated',true); delete from storage.objects where name=(replace(replace(f,'''::jsonb',''),'''','')::jsonb)->>'storage_path'; get diagnostics n = row_count; perform set_config('role','none',true);
  perform pg_temp.want('I3 delete unsent file', n::text,'1');
  perform set_config('request.jwt.claim.sub',hod2::text,true); perform set_config('role','authenticated',true); select count(*) into n from storage.objects where name=p; perform set_config('role','none',true);
  perform pg_temp.want('I4 other unit cannot see the file', n::text,'0');

  -- a missing file blocks approval, and returning the item still works
  a2 := pg_temp.act('OPS'); tm := (pg_temp.call(mk, format('public.submit_remediation_response_v1(%L,''remediated'',''x'',%s)',a2,pg_temp.pdf(mk)))->>'submission_id')::uuid;
  delete from storage.objects o using public.workflow_files w, public.remediation_submissions z where z.id=tm and w.id=z.file_id and o.name=w.storage_path;
  perform pg_temp.fails('I5 missing file', hod, format('public.review_remediation_hod_v1(%L,''verified'')',tm),'file is missing');
  perform pg_temp.call(hod, format('public.review_remediation_hod_v1(%L,''returned'',''File missing'')',tm));

  -- J. The trail cannot be edited; internal helpers are not callable
  begin update public.workflow_decisions set comment='x'; raise exception 'J1 trail was edited'; exception when others then if sqlerrm not like '%append-only%' then raise; end if; end;
  begin truncate public.workflow_decisions; raise exception 'J1b trail was emptied'; exception when others then if sqlerrm not like '%append-only%' then raise; end if; end;
  select string_agg(c.relname,',') into p from pg_class c, unnest(array['service_role','authenticated','anon']) g where c.oid in ('public.workflow_decisions'::regclass,'public.workflow_files'::regclass,
    'public.remediation_submissions'::regclass,'public.cet_schedules'::regclass,'public.cet_tests'::regclass,'public.control_issues'::regclass) and has_table_privilege(g,c.oid,'select,insert,update,delete,truncate');
  if p is not null then raise exception 'J1c direct table access: %', p; end if;
  select string_agg(pr.proname,',') into p from pg_proc pr where pr.pronamespace='public'::regnamespace and has_function_privilege('service_role',pr.oid,'execute')
    and pr.proname in ('submit_remediation_evidence_v1','review_remediation_evidence_v1','request_remediation_extension_v1','review_remediation_extension_v1','verify_remediation_closure_v1','workflow_log','submit_remediation_response_v1');
  if p is not null then raise exception 'J1d server key can call %', p; end if;
  select string_agg(pr.proname,',') into p from pg_proc pr where pr.pronamespace='public'::regnamespace and has_function_privilege('authenticated',pr.oid,'execute')
    and pr.proname in ('workflow_log','accept_workflow_file','create_cet_schedule','add_cet_test','workflow_trail','workflow_file_json','can_hod_check','require_bu_member');
  if p is not null then raise exception 'J2 browser can call %', p; end if;
  select string_agg(pr.proname,',') into p from pg_proc pr where pr.pronamespace='public'::regnamespace and pr.prosecdef and has_function_privilege('anon',pr.oid,'execute');
  if p is not null then raise exception 'J3 anonymous can call %', p; end if;
end $$;
rollback;
