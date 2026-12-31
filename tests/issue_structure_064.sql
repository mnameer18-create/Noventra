-- Control Issues 064: raising by hand, HOD approval, Risk challenge, locked action plans, more time through Risk, reminders, old records.
-- Synthetic data, one transaction, rolled back. Calls run as the browser role.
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

create function pg_temp.task(p_user uuid, p_issue uuid) returns text language sql as $$ select x->>'task' from jsonb_array_elements(pg_temp.call(p_user,'public.get_control_issues_v1()')->'issues') x where x->>'issue_id'=p_issue::text $$;
create function pg_temp.sees(p_user uuid, p_issue uuid) returns text language sql as $$ select count(*)::text from jsonb_array_elements(pg_temp.call(p_user,'public.get_control_issues_v1()')->'issues') x where x->>'issue_id'=p_issue::text $$;
create function pg_temp.raise_it(p_user uuid, p_bu text, p_src text, p_more jsonb default '{}') returns text language sql as $$
  select format('public.raise_control_issue_v1(%L::jsonb)',jsonb_build_object('source',p_src,'title','Leavers keep their access','what','Three leavers could still sign in','severity','medium','unit',(select id from public.business_units where code=p_bu))||p_more) $$;
select public.set_client_modules_v1(true,true);

do $$
declare mk uuid:=pg_temp.usr('bu_maker','OPS'); mk3 uuid:=pg_temp.usr('bu_maker','OPS'); hod uuid:=pg_temp.usr('bu_head','OPS'); mk2 uuid:=pg_temp.usr('bu_maker','TECH'); hod2 uuid:=pg_temp.usr('bu_head','TECH');
  cm uuid:=pg_temp.usr('compliance_manager',null); hoc uuid:=pg_temp.usr('head_compliance',null); risk uuid:=pg_temp.usr('risk_officer',null); risk2 uuid:=pg_temp.usr('risk_officer',null); mg uuid:=pg_temp.usr('management_approver',null); adm uuid:=pg_temp.usr('admin',null);
  d date:=public.malaysia_today(); r jsonb; i uuid; k uuid; a1 uuid; a2 uuid; a3 uuid; x uuid; y uuid; n int; f text; old uuid; ops uuid:=(select id from public.business_units where code='OPS'); fid uuid;
begin
  -- A. Raising
  perform pg_temp.fails('A1 admin', adm, pg_temp.raise_it(adm,'OPS','self_identified'),'does not permit');
  perform pg_temp.fails('A2 not signed in', null, pg_temp.raise_it(null,'OPS','self_identified'),'Authentication');
  perform pg_temp.fails('A3 gap assessment stays in Remediation', mk, pg_temp.raise_it(mk,'OPS','gap_assessment'),'where the issue comes from');
  perform pg_temp.fails('A4 BU records a Compliance finding', mk, pg_temp.raise_it(mk,'OPS','compliance_finding','{"ref":"CF-1"}'),'Only Compliance');
  perform pg_temp.fails('A5 BU records an audit finding', mk, pg_temp.raise_it(mk,'OPS','audit_finding','{"ref":"AF-1"}'),'Only Risk or Compliance');
  perform pg_temp.fails('A6 incident needs a number', mk, pg_temp.raise_it(mk,'OPS','incident'),'reference number');
  perform pg_temp.fails('A7 title', mk, pg_temp.raise_it(mk,'OPS','self_identified','{"title":" "}'),'title');
  perform pg_temp.fails('A8 what happened', mk, pg_temp.raise_it(mk,'OPS','self_identified','{"what":""}'),'what happened');
  perform pg_temp.fails('A9 severity', mk, pg_temp.raise_it(mk,'OPS','self_identified','{"severity":"huge"}'),'severity');
  perform pg_temp.fails('A10 unknown loss event', mk, pg_temp.raise_it(mk,'OPS','loss_event','{"ref":"LE-9999"}'),'was not found');
  r := pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','incident','{"ref":"INC-12"}')); perform pg_temp.want('A11 incident goes straight to the unit', r->>'status','awaiting_bu');
  r := pg_temp.call(cm, pg_temp.raise_it(cm,'OPS','compliance_finding','{"ref":"CF-1"}')); perform pg_temp.want('A12 Compliance finding', (select status||' '||verifier||' '||source from public.control_issues where id=(r->>'issue_id')::uuid),'awaiting_bu compliance compliance_finding');
  r := pg_temp.call(risk, pg_temp.raise_it(risk,'OPS','audit_finding','{"ref":"AF-1"}')); perform pg_temp.want('A13 audit finding', (select status||' '||verifier from public.control_issues where id=(r->>'issue_id')::uuid),'awaiting_bu risk');
  r := pg_temp.call(mk2, pg_temp.raise_it(mk2,'OPS','self_identified','{"regulatory":true}')); i := (r->>'issue_id')::uuid; perform pg_temp.want('A14 regulatory goes to Compliance', (select verifier from public.control_issues where id=i),'compliance');
  perform pg_temp.want('A15 the raiser sees it, another unit does not', pg_temp.sees(mk2,i)||pg_temp.sees(hod2,i)||pg_temp.sees(mk,i),'101');
  insert into public.orm_events(business_unit_id,title,kind,class,occurred_on,detected_on,reported_by) values (ops,'Small loss','other','actual',d,d,mk) returning id into x; f := (select public.orm_ref('LE',event_no) from public.orm_events where id=x);
  perform pg_temp.fails('A16 loss event of another unit', mk2, pg_temp.raise_it(mk2,'TECH','loss_event',jsonb_build_object('ref',f)),'was not found');
  perform pg_temp.fails('A17 wrong unit', risk, pg_temp.raise_it(risk,'TECH','loss_event',jsonb_build_object('ref',f)),'another Business Unit');
  r := pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','loss_event',jsonb_build_object('ref',lower(f)))); perform pg_temp.want('A18 linked to the event', (select source_id::text||source_ref||status from public.control_issues where id=(r->>'issue_id')::uuid),x||f||'awaiting_bu');
  perform pg_temp.fails('A19 one open issue for one event', mk, pg_temp.raise_it(mk,'OPS','loss_event',jsonb_build_object('ref',f)),'already has an open issue');

  -- B. Self-identified: HOD approves, Risk is told and may challenge
  i := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid;
  perform pg_temp.want('B1 HOD task', pg_temp.task(hod,i),'Approve this issue'); perform pg_temp.want('B2 not for Risk yet', pg_temp.task(risk,i),null); perform pg_temp.want('B3 not for the raiser', pg_temp.task(mk,i),null);
  perform pg_temp.fails('B4 unit works before approval', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,mk,d+30),'cannot be changed');
  perform pg_temp.fails('B5 maker approves', mk, format('public.accept_control_issue_v1(%L,''accepted'')',i),'does not permit');
  perform pg_temp.fails('B6 other HOD', hod2, format('public.accept_control_issue_v1(%L,''accepted'')',i),'not found');
  perform pg_temp.fails('B7 Head of Compliance while an HOD exists', hoc, format('public.accept_control_issue_v1(%L,''accepted'')',i),'belongs to the HOD');
  perform pg_temp.fails('B8 refusal needs a reason', hod, format('public.accept_control_issue_v1(%L,''not_accepted'','' '')',i),'comment is required');
  perform pg_temp.fails('B9 Risk before the HOD', risk, format('public.risk_review_issue_v1(%L,''challenged'',''x'')',i),'HOD has decided');
  perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'',null,''high'')',i));
  perform pg_temp.want('B10 approved', (select status||' '||severity from public.control_issues where id=i),'awaiting_bu high'); perform pg_temp.want('B11 Risk is told', pg_temp.task(risk,i),'New issue approved by the HOD');
  perform pg_temp.want('B12 also in the Operational Risk overview', (select count(*)::text from jsonb_array_elements(pg_temp.call(risk,'public.get_orm_workspace_v1()')->'issue_tasks') t where t->>'id'=i::text),'1');
  perform pg_temp.want('B13 no action needed, the unit can go on', pg_temp.task(mk,i),'Open this issue');
  perform pg_temp.fails('B14 Compliance does not challenge', cm, format('public.risk_review_issue_v1(%L,''challenged'',''x'')',i),'belongs to Risk');
  perform pg_temp.fails('B15 challenge needs words', risk, format('public.risk_review_issue_v1(%L,''challenged'','''')',i),'comment is required');
  perform pg_temp.call(risk, format('public.risk_review_issue_v1(%L,''challenged'',''Contractors are missing'')',i));
  perform pg_temp.want('B16 back to the HOD', pg_temp.task(hod,i),'Answer Risk'); perform pg_temp.fails('B17 answer needs words', hod, format('public.accept_control_issue_v1(%L,''accepted'')',i),'comment is required');
  perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'',''Contractors are included now'')',i)); perform pg_temp.want('B18 Risk is told again', pg_temp.task(risk,i),'New issue approved by the HOD');
  perform pg_temp.call(risk, format('public.risk_review_issue_v1(%L,''seen'')',i)); perform pg_temp.want('B19 seen', pg_temp.task(risk,i),null);
  k := (pg_temp.call(hod, pg_temp.raise_it(hod,'OPS','self_identified'))->>'issue_id')::uuid;
  perform pg_temp.fails('B20 HOD approves the own issue', hod, format('public.accept_control_issue_v1(%L,''accepted'')',k),'your own work');
  perform pg_temp.call(hoc, format('public.accept_control_issue_v1(%L,''not_accepted'',''Not an issue'')',k)); perform pg_temp.want('B21 not accepted', (select status||' '||outcome from public.control_issues where id=k),'closed not_accepted');
  perform pg_temp.want('B22 not in the Dashboard', (select count(*)::text from jsonb_array_elements(pg_temp.call(hoc,'public.get_dashboard_records_v1()')->'issues') t where t->>'id'=k::text),'0');

  -- C. Opening, action plans, the lock
  perform pg_temp.fails('C1 owner of another unit', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,mk2,d+30),'must belong');
  perform pg_temp.fails('C2 owner without a unit', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,cm,d+30),'active user of a Business Unit');
  perform pg_temp.fails('C3 due today', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,mk,d),'must be between');
  perform pg_temp.call(mk, format('public.open_control_issue_v2(%L,%L,''HR told IT late'','''',%L)',i,mk3,d+30)); perform pg_temp.want('C4 cause can wait', (select status||coalesce(root_cause,'-') from public.control_issues where id=i),'open-');
  perform pg_temp.fails('C5 nothing to register', mk, format('public.register_issue_actions_v1(%L)',i),'at least one');
  perform pg_temp.fails('C6 same day as the issue', mk, format('public.save_issue_action_v1(%L,null,''x'',%L,%L)',i,mk,d+30),'before the issue due date');
  perform pg_temp.fails('C7 after the issue', mk, format('public.save_issue_action_v1(%L,null,''x'',%L,%L)',i,mk,d+31),'before the issue due date');
  perform pg_temp.fails('C8 past', mk, format('public.save_issue_action_v1(%L,null,''x'',%L,%L)',i,mk,d-1),'in the past'); perform pg_temp.fails('C8b no date', mk, format('public.save_issue_action_v1(%L,null,''x'',%L,null)',i,mk),'before the issue');
  a1 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''HR sends the list daily'',%L,%L)',i,mk,d+10))->>'action_id')::uuid;
  a2 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''Remove access the same day'',%L,%L)',i,mk2,d+29))->>'action_id')::uuid;
  perform pg_temp.want('C9 another unit sees the issue through its plan', pg_temp.sees(mk2,i),'1');
  perform pg_temp.fails('C10 the other unit does not add plans', mk2, format('public.save_issue_action_v1(%L,null,''x'',%L,%L)',i,mk2,d+3),'only the responsible');
  perform pg_temp.fails('C11 proof before registering', mk2, format('public.complete_issue_action_v1(%L,''x'',%s)',a2,pg_temp.pdf(mk2)),'not waiting for proof');
  perform pg_temp.fails('C12 issue date before a plan', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,mk3,d+29),'after every action plan');
  perform pg_temp.call(mk, format('public.save_issue_action_v1(%L,%L,''HR sends the list each day'',%L,%L)',i,a1,mk,d+12)); perform pg_temp.want('C13 can change before registering', (select text||(due_date-d) from public.issue_actions where id=a1),'HR sends the list each day12');
  perform pg_temp.call(mk, format('public.register_issue_actions_v1(%L)',i));
  perform pg_temp.fails('C14 change after registering', mk, format('public.save_issue_action_v1(%L,%L,''Less work'',%L,%L)',i,a1,mk,d+12),'cannot be changed'); perform pg_temp.fails('C15 remove after registering', mk, format('public.remove_issue_action_v1(%L)',a1),'cannot be removed');
  perform pg_temp.fails('C16 details after registering', mk, format('public.open_control_issue_v2(%L,%L,''w'','''',%L)',i,mk3,d+60),'after the action plans are registered');
  begin update public.issue_actions set text='x' where id=a1; raise exception 'C17 lock missing'; exception when check_violation then null; end;
  begin update public.issue_actions set due_date=d+20 where id=a1; raise exception 'C18 date lock missing'; exception when check_violation then null; end;
  begin delete from public.issue_actions where id=a1; raise exception 'C19 delete lock missing'; exception when check_violation then null; end;
  a3 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''Check the list monthly'',%L,%L)',i,mk3,d+20))->>'action_id')::uuid; perform pg_temp.fails('C20 a later plan is locked at once', mk, format('public.save_issue_action_v1(%L,%L,''y'',%L,%L)',i,a3,mk,d+12),'cannot be changed');

  -- D. More time goes to the HOD, then to Risk
  perform pg_temp.fails('D1 beyond the issue', mk2, format('public.request_issue_extension_v1(%L,%L,%L,''late'')',i,a2,d+30),'Ask for more time for the issue first');
  perform pg_temp.fails('D2 earlier date', mk, format('public.request_issue_extension_v1(%L,%L,%L,''late'')',i,a1,d+12),'must be after'); perform pg_temp.fails('D3 reason', mk, format('public.request_issue_extension_v1(%L,%L,%L,'''')',i,a1,d+15),'comment is required');
  perform pg_temp.fails('D4 not my plan', mk, format('public.request_issue_extension_v1(%L,%L,%L,''late'')',i,a2,d+30),'only the responsible');
  x := (pg_temp.call(mk, format('public.request_issue_extension_v1(%L,%L,%L,''HR system is late'')',i,a1,d+15))->>'extension_id')::uuid;
  perform pg_temp.fails('D5 twice', mk, format('public.request_issue_extension_v1(%L,%L,%L,''again'')',i,a1,d+16),'already waiting');
  perform pg_temp.want('D6 HOD task', pg_temp.task(hod,i),'Decide on more time'); perform pg_temp.want('D7 Risk waits for the HOD', pg_temp.task(risk,i),null);
  perform pg_temp.fails('D8 Risk before the HOD', risk, format('public.review_issue_extension_v1(%L,''approved'')',x),'belongs to the HOD'); perform pg_temp.fails('D8b HOD of another unit', hod2, format('public.review_issue_extension_v1(%L,''approved'')',x),'belongs to the HOD');
  perform pg_temp.call(hod, format('public.review_issue_extension_v1(%L,''approved'')',x)); perform pg_temp.want('D9 the old date still counts', (select (due_date-d)::text from public.issue_actions where id=a1),'12');
  perform pg_temp.want('D10 Risk task', pg_temp.task(risk,i),'Decide on more time'); perform pg_temp.fails('D11 HOD cannot do the Risk step', hod, format('public.review_issue_extension_v1(%L,''approved'')',x),'belongs to Risk'); perform pg_temp.fails('D12 nor Compliance', cm, format('public.review_issue_extension_v1(%L,''approved'')',x),'belongs to Risk');
  perform pg_temp.call(risk, format('public.review_issue_extension_v1(%L,''approved'',''Fine'')',x)); perform pg_temp.want('D13 new date, first date kept', (select (due_date-d)||' '||(first_due_date-d) from public.issue_actions where id=a1),'15 12');
  y := (pg_temp.call(mk, format('public.request_issue_extension_v1(%L,null,%L,''Project moved'')',i,d+60))->>'extension_id')::uuid; perform pg_temp.call(hod, format('public.review_issue_extension_v1(%L,''approved'')',y)); perform pg_temp.call(risk, format('public.review_issue_extension_v1(%L,''approved'')',y));
  perform pg_temp.want('D14 issue date', (select (due_date-d)||' '||(first_due_date-d) from public.control_issues where id=i),'60 30');
  y := (pg_temp.call(mk2, format('public.request_issue_extension_v1(%L,%L,%L,''Vendor'')',i,a2,d+40))->>'extension_id')::uuid; perform pg_temp.fails('D15 the HOD of the unit that does the work', hod, format('public.review_issue_extension_v1(%L,''approved'')',y),'belongs to the HOD');
  perform pg_temp.call(hod2, format('public.review_issue_extension_v1(%L,''approved'')',y)); perform pg_temp.fails('D16 refusing needs a reason', risk, format('public.review_issue_extension_v1(%L,''refused'')',y),'comment is required'); perform pg_temp.call(risk, format('public.review_issue_extension_v1(%L,''refused'',''Too long'')',y));
  perform pg_temp.want('D17 refused', (select (due_date-d)::text from public.issue_actions where id=a2),'29');

  -- E. Proof, approval, closing
  perform pg_temp.fails('E1 plans are open', mk, format('public.submit_control_issue_v2(%L,''Late list'')',i),'not done yet'); perform pg_temp.fails('E2 no file', mk2, format('public.complete_issue_action_v1(%L,''done'',null)',a2),'PDF file is required');
  perform pg_temp.fails('E3 another unit''s plan', mk, format('public.complete_issue_action_v1(%L,''done'',%s)',a2,pg_temp.pdf(mk)),'only the responsible');
  perform pg_temp.call(mk2, format('public.complete_issue_action_v1(%L,''done'',%s)',a2,pg_temp.pdf(mk2))); perform pg_temp.call(mk, format('public.complete_issue_action_v1(%L,''done'',%s)',a1,pg_temp.pdf(mk)));
  perform pg_temp.want('E4 other unit has finished', pg_temp.task(mk2,i),null); perform pg_temp.call(mk3, format('public.complete_issue_action_v1(%L,''done'',%s)',a3,pg_temp.pdf(mk3)));
  perform pg_temp.want('E5 owner unit reads the proof of the other unit', pg_temp.call(mk, format('to_jsonb(public.can_read_evidence_file(%L))',(select storage_path from public.workflow_files w join public.issue_actions q on q.file_id=w.id where q.id=a2)))::text,'true');
  perform pg_temp.want('E6 the other unit does not read ours', pg_temp.call(mk2, format('to_jsonb(public.can_read_evidence_file(%L))',(select storage_path from public.workflow_files w join public.issue_actions q on q.file_id=w.id where q.id=a1)))::text,'false');
  perform pg_temp.fails('E7 root cause', mk, format('public.submit_control_issue_v2(%L,'' '')',i),'root cause'); perform pg_temp.fails('E8 the other unit does not send it', mk2, format('public.submit_control_issue_v2(%L,''x'')',i),'only the responsible');
  perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''The list came weekly'')',i)); perform pg_temp.fails('E9 challenge is too late', risk, format('public.risk_review_issue_v1(%L,''challenged'',''x'')',i),'no longer');
  perform pg_temp.fails('E10 new plan during review', mk, format('public.save_issue_action_v1(%L,null,''x'',%L,%L)',i,mk,d+10),'only while');
  perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''verified'')',i)); perform pg_temp.fails('E11 Compliance does not close it', cm, format('public.review_control_issue_compliance_v1(%L,''closed'')',i),'closed by Risk');
  perform pg_temp.call(risk, format('public.review_control_issue_compliance_v1(%L,''rejected'',''Show the monthly check'')',i)); perform pg_temp.call(mk3, format('public.complete_issue_action_v1(%L,''report'',%s)',a3,pg_temp.pdf(mk3)));
  perform pg_temp.call(mk, format('public.submit_control_issue_v2(%L,''The list came weekly'')',i)); perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''verified'')',i)); perform pg_temp.call(risk2, format('public.review_control_issue_compliance_v1(%L,''closed'')',i));
  perform pg_temp.want('E12 closed', (select status||' '||outcome from public.control_issues where id=i),'closed fixed'); perform pg_temp.want('E13 nothing left for anybody', concat(pg_temp.task(mk,i),pg_temp.task(hod,i),pg_temp.task(risk,i),pg_temp.task(cm,i)),'');

  -- F. After a challenge, registered plans stay; the HOD cannot make the issue disappear
  k := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid; perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'')',k)); perform pg_temp.call(mk, format('public.open_control_issue_v2(%L,%L,''w'',''c'',%L)',k,mk,d+30));
  a1 := (pg_temp.call(mk, format('public.save_issue_action_v1(%L,null,''p'',%L,%L)',k,mk2,d+20))->>'action_id')::uuid; perform pg_temp.call(mk, format('public.register_issue_actions_v1(%L)',k)); perform pg_temp.call(risk, format('public.risk_review_issue_v1(%L,''challenged'',''More'')',k));
  perform pg_temp.fails('F1', hod, format('public.accept_control_issue_v1(%L,''not_accepted'',''Drop it'')',k),'already registered'); perform pg_temp.fails('F2 work stops meanwhile', mk2, format('public.complete_issue_action_v1(%L,''x'',%s)',a1,pg_temp.pdf(mk2)),'not waiting for proof');
  perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'',''Added'')',k)); perform pg_temp.want('F3 goes on where it was', (select status from public.control_issues where id=k),'open');
  perform pg_temp.fails('F4 unit with an open plan cannot be switched off', adm, format('public.save_business_unit_v1(%L,''TECH'',''Technology'',null,false)',(select id from public.business_units where code='TECH')),'unit''s users');

  a2 := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid; perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'')',a2)); perform pg_temp.call(risk, format('public.risk_review_issue_v1(%L,''challenged'',''Is it one?'')',a2));
  perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''not_accepted'',''No'')',a2)); perform pg_temp.want('F5 Risk is told of a withdrawal', pg_temp.task(risk,a2),'The HOD withdrew this issue');
  a2 := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid; perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'')',a2)); update public.control_issues set status='closed', outcome='fixed' where id=a2;
  perform pg_temp.want('F6 nothing for Risk after a normal closing', pg_temp.task(risk,a2),null);

  -- G. Reminders go to the owner of each plan; a day late goes to the HOD of that unit
  perform public.run_reminder_cycle_v1(d+13); perform pg_temp.want('G1 owner of the plan', (select recipient_user_id::text from public.reminders m where m.entity_type='issue_action' and m.entity_id=a1 and stage='owner_pre' and status='sent'),mk2::text);
  perform public.run_reminder_cycle_v1(d+21); perform pg_temp.want('G2 HOD of the unit of the plan', (select recipient_role||' '||b.code from public.reminders m join public.business_units b on b.id=m.recipient_business_unit_id where m.entity_type='issue_action' and m.entity_id=a1 and stage='hod_overdue' and m.status='sent'),'bu_head TECH');
  r := pg_temp.call(mk2,'public.get_phase3_7_workspace_v1()'); perform pg_temp.want('G3 on the Reminders page', (select count(*)>0 from jsonb_array_elements(r#>'{reminders,queue}') q where q->>'entity_id'=a1::text)::text,'true');
  i := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid; perform public.run_reminder_cycle_v1(d+5); perform pg_temp.want('G4 the HOD is reminded to approve', (select recipient_user_id::text from public.reminders m where m.entity_id=i and stage='owner_due' and status='sent'),hod::text);
  perform pg_temp.want('G5 five days', (public.get_active_setting('reminders.control_issue')->>'open_within_days'),'5');

  -- H. An issue from before: its plan becomes action plan 1
  insert into public.workflow_files(entity_type,entity_id,business_unit_id,storage_path,file_name,uploaded_by) values ('control_issue',gen_random_uuid(),ops,mk||'/old.pdf','old.pdf',mk) returning id into fid;
  insert into public.control_issues(title,tags,severity,business_unit_id,status,root_cause,corrective_action,due_date,file_id,fix_note,submitted_by,opened_by,opened_at,created_by) values ('Old',array['CET fail'],'high',ops,'hod_review','c','Old plan',d-3,fid,'Fixed',mk,mk,now()-interval '20 days',cm) returning id into old;
  perform pg_temp.want('H1', public.issue_plans_from_old_fields()::text,'1'); perform pg_temp.want('H2', (select text||' '||(due_date-d)||' '||(done_by=mk)||' '||(file_id=fid) from public.issue_actions where issue_id=old),'Old plan -4 true true'); perform pg_temp.want('H3 once only', public.issue_plans_from_old_fields()::text,'0');
  insert into storage.objects(id,bucket_id,name,metadata) values (gen_random_uuid(),'noventra-compliance-files',mk||'/old.pdf','{}'); perform pg_temp.call(hod, format('public.review_control_issue_hod_v1(%L,''verified'')',old)); perform pg_temp.call(cm, format('public.review_control_issue_compliance_v1(%L,''closed'')',old));

  insert into public.control_issues(title,tags,severity,business_unit_id,status,root_cause,corrective_action,due_date,created_by,verifier) values ('Older, opener not recorded',array['Loss event'],'high',ops,'open','c','Old plan',d+9,risk,'risk') returning id into old;
  perform public.issue_plans_from_old_fields(); perform pg_temp.want('H4 the person who raised it can still close it', (risk=any(public.issue_workers(old)))::text||(select (registered_by in (mk,mk3))::text from public.control_issues where id=old),'falsetrue');

  -- I. Without Operational Risk, Compliance takes the place of Risk
  perform public.set_client_modules_v1(true,false); i := (pg_temp.call(mk, pg_temp.raise_it(mk,'OPS','self_identified'))->>'issue_id')::uuid; perform pg_temp.call(hod, format('public.accept_control_issue_v1(%L,''accepted'')',i));
  perform pg_temp.want('I1', pg_temp.task(cm,i)||(select verifier from public.control_issues where id=i),'New issue approved by the HODcompliance'); perform pg_temp.fails('I2', mk, pg_temp.raise_it(mk,'OPS','loss_event','{"ref":"LE-0001"}'),'not switched on');

  -- J. The browser cannot reach the tables or the helpers
  select count(*) into n from pg_class c, unnest(array['anon','authenticated','service_role']) g where c.oid in ('public.issue_actions'::regclass,'public.issue_extensions'::regclass) and has_table_privilege(g,c.oid,'select,insert,update,delete,truncate'); perform pg_temp.want('J1',n::text,'0');
  select count(*) into n from pg_proc p where p.pronamespace='public'::regnamespace and p.proname in ('lock_issue','is_free_hod','issue_workers','can_see_issue','my_issue_tasks','issue_plans_from_old_fields','issue_owner_unit') and has_function_privilege('authenticated',p.oid,'execute'); perform pg_temp.want('J2',n::text,'0');
  select count(*) into n from pg_proc p where p.pronamespace='public'::regnamespace and p.proname ~ 'issue' and has_function_privilege('anon',p.oid,'execute'); perform pg_temp.want('J3',n::text,'0');
end $$;
rollback;
