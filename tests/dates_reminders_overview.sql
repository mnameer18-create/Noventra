-- 040 document dates, 041 CET and Control Issue reminders, 042 Dashboard overview. Synthetic data; each case rolls back.
create function pg_temp.want(p_case text, p_got text, p_want text) returns void language plpgsql as $$
begin if p_got is distinct from p_want then raise exception E'%\n got  %\n want %', p_case, p_got, p_want; end if; end $$;
create function pg_temp.usr(p_role text, p_bu text) returns uuid language plpgsql as $$
declare u uuid := gen_random_uuid(); begin insert into auth.users(id) values (u);
  insert into public.user_roles(user_id,role,business_unit_id) values (u,p_role,(select id from public.business_units where code=p_bu)); return u; end $$;
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb; begin perform set_config('request.jwt.claim.sub', p_user::text, true); perform set_config('role','authenticated',true);
  execute 'select '||p_sql into r; perform set_config('role','none',true); return r; end $$;
create function pg_temp.fails(p_case text, p_user uuid, p_sql text, p_like text) returns void language plpgsql as $$
declare m text; begin
  begin perform pg_temp.call(p_user,p_sql); exception when others then m := sqlerrm; end; perform set_config('role','none',true);
  if m is null then raise exception '% : was allowed', p_case; end if;
  if m not ilike '%'||p_like||'%' then raise exception '% : wrong error: %', p_case, m; end if; end $$;
create function pg_temp.run(p_from date, p_to date) returns void language plpgsql as $$
declare d date; r jsonb; begin for d in select generate_series(p_from,p_to,interval '1 day')::date loop r := public.run_reminder_cycle_v1(d);
  if not (r->>'ok')::boolean then raise exception 'run % failed: %', d, r; end if; end loop; end $$;
create function pg_temp.log(p uuid) returns text language sql as $$
  select coalesce(string_agg(stage||'@'||days_to_due, ' ' order by as_of_date, array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'],stage)),'')
  from public.reminders where entity_id=p and status='sent' $$;
create function pg_temp.doc(p_title text, p_text text, p_eff date default null) returns uuid language plpgsql as $$
declare v uuid; begin insert into public.regulatory_documents(title,source_org,effective_date,status) values (p_title,'Test',p_eff,'active') returning id into v;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,page_start,classification) values (v,'4.1',p_text,4,'S'); return v; end $$;
create function pg_temp.st(p uuid) returns text language sql as $$ select effective_date_status||' '||coalesce(effective_date::text,'-') from public.regulatory_documents where id=p $$;
create function pg_temp.bu(p text) returns uuid language sql as $$ select id from public.business_units where code=p $$;
create function pg_temp.cet(p_bu text, p_due date, p_by uuid) returns uuid language plpgsql as $$
declare s uuid; t uuid; begin insert into public.cet_schedules(control_title,business_unit_id,anchor_date,frequency,created_by) values ('Access review',pg_temp.bu(p_bu),p_due,'quarterly',p_by) returning id into s;
  insert into public.cet_tests(schedule_id,test_no,due_date) values (s,1,p_due) returning id into t; return t; end $$;
create function pg_temp.iss(p_bu text, p_status text, p_due date, p_created date, p_by uuid, p_sev text default 'high') returns uuid language sql as $$
  insert into public.control_issues(title,tags,severity,business_unit_id,status,due_date,created_by,created_at) values ('Late review',array['Regulatory'],p_sev,pg_temp.bu(p_bu),p_status,p_due,p_by,(p_created+time '10:00') at time zone 'Asia/Kuala_Lumpur') returning id $$;
create function pg_temp.act(p_doc uuid, p_bu text, p_sev text, p_due date) returns uuid language plpgsql as $$
declare ga uuid; fi uuid; a uuid; begin
  select id into ga from public.gap_assessments where regulatory_document_id=p_doc;
  if ga is null then insert into public.gap_assessments(title,regulatory_document_id) values ('SYNTHETIC',p_doc) returning id into ga; end if;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text,classification) values (p_doc,gen_random_uuid()::text,'x','S');
  insert into public.gap_assessment_findings(assessment_id,regulatory_clause_id,outcome,status) values (ga,(select id from public.regulatory_clauses where document_id=p_doc and requirement_text='x' and id not in (select regulatory_clause_id from public.gap_assessment_findings) limit 1),'non_compliant','confirmed') returning id into fi;
  insert into public.remediation_actions(finding_id,action_title,owner_business_unit_id,severity,due_date,status) values (fi,'Synthetic',pg_temp.bu(p_bu),p_sev,p_due,'open') returning id into a; return a; end $$;

do $$ declare r record; g text; begin  -- 1. Which sentences count
  for r in select * from (values
    ('This policy document comes into effect on 31 January 2025.','effective=2025-01-31'),
    ('4.1 This Policy Document comes into effect on 31 October 2025.','effective=2025-10-31'),
    ('This policy document comes into effect on 19 December 2023, with the exception of the requirement on testing as specified in paragraph 9.48 which comes into effect on 19 December 2025.','effective=2023-12-19;paragraph_effective[paragraph 9.48]=2025-12-19'),
    ('These Guidelines take effect on 15 Mar 2026 and paragraphs 7.1, 7.2 and 8.3 take effect on 1 Jan 2027','effective=2026-03-15;paragraph_effective[paragraphs 7.1, 7.2 and 8.3]=2027-01-01'),
    ('Paragraph 9.48 comes into effect on 19 December 2025.','paragraph_effective[Paragraph 9.48]=2025-12-19'),
    ('This policy document, except paragraph 10.2, comes into effect on 1 April 2026.','effective=2026-04-01'),
    ('This Notice shall take effect from January 1, 2027.','effective=2027-01-01'), ('Effective date: 1st July 2026','effective=2026-07-01'),
    (E'This policy document\ncomes into effect on 1 June\n2024.','effective=2024-06-01'),
    ('Outsourcing issued on 23 October 2019;',null), ('This policy document supersedes the Guidelines on X which came into effect on 1 March 2013.',null),
    ('The Operational Risk policy document came into effect on 10 May 2016.',null), ('The Act came into force on 30 June 2013.',null),
    ('This policy document replaces the guidelines effective 1 March 2013.',null),
    ('This policy document comes into effect on 31 February 2025.','unclear'), ('A financial institution must have effective controls by 1 January 2025.',null),
    ('This policy document comes into effect immediately upon issuance.','unclear'), 
    -- added after the independent review
    ('Paragraph 10.2 of this policy document comes into effect on 1 June 2026','paragraph_effective[Paragraph 10.2]=2026-06-01'), ('Part B of these Guidelines comes into effect on 1 June 2026.','paragraph_effective[Part B]=2026-06-01'),
    ('The requirements in Part D of this policy document come into effect on 1 June 2026.','paragraph_effective[Part D]=2026-06-01'), ('Subject to paragraph 3.2, this policy document comes into effect on 1 June 2026.','effective=2026-06-01'),
    ('This policy document comes into effect on 1.1.2026.','effective=2026-01-01'), ('Effective date: 01/02/2026','effective=2026-02-01'), ('This circular shall be effective on 2026-03-01.','effective=2026-03-01'),
    ('This policy document comes into effect on the 1st day of January 2026.','effective=2026-01-01'), ('The effective date of this policy document is 1 January 2026.','effective=2026-01-01'),
    ('EFFECTIVE DATE - 1 JANUARY 2026','effective=2026-01-01'), ('Issued on: 1 December 2025 Effective on: 1 January 2026','effective=2026-01-01'), ('The revised policy document comes into effect on 1 January 2026.','effective=2026-01-01'),
    ('This policy document supersedes the Guidelines issued on 5 May 2020 and comes into effect on 1 January 2026.','effective=2026-01-01'),
    ('In this document, references to RMiT mean the policy document effective 1 June 2023.',null), ('This policy document does not come into effect on 1 January 2026 but on 1 March 2026.','unclear'),
    ('This policy document comes into effect on 1 January 2026 for banks; 1 July 2026 for insurers.','effective=2026-01-01;unclear'), ('This paragraph comes into effect on 1 July 2026.','paragraph_effective[This paragraph]=2026-07-01'),
    ('With effect from 1 January 2026, this policy document shall apply to all banks.','effective=2026-01-01'), ('With effect from 1 January 2026, financial institutions must report monthly.',null),
    ('This policy document replaces the 2016 policy. It comes into effect on 1 Jan. 2026.','unclear'), ('This policy document sets out minimum requirements. It comes into effect on 1 Jan. 2026.','effective=2026-01-01'), ('The effective date of the Companies Act is 31 January 2017.',null),
    ('This policy document must be read with the policy on Outsourcing which comes into effect on 1 March 2026.',null), ('This policy document is effective in ensuring good conduct.',null),
    ('Sections 5 and 6 shall come into operation on 1 July 2026; the rest of this policy document comes into effect on 1 January 2026.','effective=2026-01-01;paragraph_effective[Sections 5 and 6]=2026-07-01'),
    ('This policy document except paragraph 10.2 comes into effect on 1 April 2026.','effective=2026-04-01'),
    -- added after the second review: only plain wordings count, the rest is for a person
    ('Clause 7.3 of this policy document comes into effect on 1 June 2026.','paragraph_effective[Clause 7.3]=2026-06-01'), ('Para. 10.2 of this policy document comes into effect on 1 June 2026.','paragraph_effective[Para 10.2]=2026-06-01'),
    ('Rule 12 of these Rules comes into effect on 1 June 2026.','paragraph_effective[Rule 12]=2026-06-01'), ('Regulation 7 of these Regulations shall come into operation on 1 June 2026.','paragraph_effective[Regulation 7]=2026-06-01'),
    ('The amendments to this policy document come into effect on 1 June 2026.','unclear'), ('This policy document must be read with the Outsourcing policy document, effective 1 June 2023.','unclear'),
    ('This policy document ceases to be effective on 1 June 2026.','unclear'), ('This policy document comes into effect six months from 1 January 2026.','unclear'), ('This policy document is proposed to come into effect on 1 June 2026.','unclear'),
    ('This policy document comes into effect for licensed banks on 1 January 2026 and for insurers on 1 July 2026.','unclear'), ('Version 1 effective date 1 January 2020 Version 2 effective date 1 January 2026','unclear'),
    ('This policy document supersedes the Guidelines effective 1 March 2020 and is effective from 1 January 2026.','effective=2026-01-01'), ('This policy document comes into effect on 1 January 2026 and supersedes the Guidelines issued on 5 May 2020.','effective=2026-01-01'),
    ('This policy document comes into effect on 1 January 2026, except for insurers where it applies from 1 July 2026.','effective=2026-01-01;unclear'), ('Section 5 of the Companies Act comes into effect on 1 January 2026.',null),
    ('This policy document, with the exception of paragraph 9.48 which comes into effect on 19 December 2025, comes into effect on 1 January 2024.','effective=2024-01-01;paragraph_effective[paragraph 9.48]=2025-12-19'),
    ('This policy document came into effect on 1 January 2020.','unclear'), ('This policy document amends the guidelines that came into effect on 1 January 2020.',null),
    -- added after the third review
    ('With effect from 1 March 2027, this policy document is withdrawn.',null), ('With effect from 1 March 2027, this policy document is no longer applicable.',null),
    ('This policy document supersedes the Outsourcing policy document issued in 2016 and effective 3 March 2016.','unclear'), ('This policy document supersedes the 2016 guidelines and takes effect on 1 January 2026.','effective=2026-01-01'),
    ('Related documents: (a) Guidelines on Data; effective 3 March 2013; (b) Circular on Fees; effective date 4 April 2014;','unclear'), ('This policy document refers to the FSA. It comes into force on 30 June 2013.','unclear'),
    ('This policy document comes into effect on 1 January 2026 or upon gazettement, whichever is later.','effective=2026-01-01;unclear'), ('This policy document comes into effect on 1 January 2026 or such later date as the Bank may specify.','effective=2026-01-01;unclear'),
    ('This policy document comes into effect on 1 January 2026 only for licensed banks.','effective=2026-01-01;unclear'), ('This policy document comes into effect on 1 January 2026 and supersedes the 2016 guidelines, or upon gazettement.','effective=2026-01-01;unclear'),
    ('An approval granted under paragraph 8.2 takes effect on 1 January 2026.','unclear'), ('The Payment Systems Regulations 2015 come into operation on 1 January 2015.',null),
    ('Except for paragraph 10.2, which comes into effect on 1 July 2026, this policy document comes into effect on 1 January 2026.','effective=2026-01-01;paragraph_effective[paragraph 10.2]=2026-07-01'),
    ('The Act was amended. It comes into effect on 1 January 2026.',null), ('A bank must ensure that this policy document takes effect on 1 June 2026 in its branches.','unclear'), ('The requirement in paragraph 9.48 on testing comes into effect on 1 January 2026.','unclear'),
    ('These Operational Risk Guidelines shall take effect on 1 June 2026.','effective=2026-06-01'), ('This policy document applies with effect from 1 June 2026.','effective=2026-06-01'),
    ('This policy document comes into effect on 1 January 1900.','unclear'), (null,null)) v(t,w) loop
    select string_agg(kind||coalesce('['||paragraph_ref||']','')||coalesce('='||date_value,''),';' order by kind) into g from public.extract_effective_dates(r.t);
    perform pg_temp.want('1 '||coalesce(r.t,'null'),g,r.w); end loop; end $$;

begin; alter table public.regulatory_chunks alter embedding drop not null;
do $$ declare d uuid; e uuid; n uuid; c uuid; cm uuid; bm uuid; r jsonb; a uuid; x uuid; begin  -- 2. Reading, conflict, confirming
  cm := pg_temp.usr('compliance_manager',null); bm := pg_temp.usr('bu_maker','OPS');
  d := pg_temp.doc('A','This policy document comes into effect on 31 January 2025.'); perform pg_temp.want('2 read',pg_temp.st(d),'detected 2025-01-31');
  n := pg_temp.doc('B','Senior management must review access.'); perform pg_temp.want('2 none',pg_temp.st(n),'not_stated -');
  e := pg_temp.doc('C','This policy document comes into effect on 31 January 2025.','2024-05-01'); perform pg_temp.want('2 typed date kept, flagged',pg_temp.st(e),'check 2024-05-01');
  e := pg_temp.doc('D','This policy document comes into effect on 31 January 2025.','2025-01-31'); perform pg_temp.want('2 typed date agrees',pg_temp.st(e),'entered 2025-01-31');
  c := pg_temp.doc('E','This policy document comes into effect on 31 January 2025.');
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (c,'5','This policy document comes into effect on 1 March 2026.'); perform pg_temp.want('2 two dates',pg_temp.st(c),'check 2025-01-31');
  -- text blocks are used when no clause states a date
  insert into public.regulatory_chunks(document_id,chunk_index,content,page_number) values (n,0,'This policy document comes into effect on 2 May 2026.',3);
  perform public.detect_document_dates(n); perform pg_temp.want('2 from text blocks',pg_temp.st(n),'detected 2026-05-02');
  -- library shows it with its source
  r := pg_temp.call(cm,format('public.get_regulatory_library_v2(%L,true)',d));
  select v into r from jsonb_array_elements(r->'documents') v where v->>'id'=d::text;
  perform pg_temp.want('2 library',r->>'effective_date_status'||' '||(r#>>'{effective_dates_found,0,date}')||' p'||(r#>>'{effective_dates_found,0,page}')||' cl '||(r#>>'{effective_dates_found,0,clause_number}'),'detected 2025-01-31 p4 cl 4.1');
  -- confirm / correct
  perform pg_temp.fails('2 BU',bm,format('public.confirm_document_effective_date_v1(%L,''2025-01-31'')',d),'');
  perform pg_temp.fails('2 correct without reason',cm,format('public.confirm_document_effective_date_v1(%L,''2025-02-28'')',d),'comment');
  a := pg_temp.act(d,'OPS','high',public.malaysia_today()+30);
  insert into public.remediation_date_extensions(action_id,requested_due_date,reason,requested_by,current_due_date) values (a,'2027-06-30','later',bm,public.malaysia_today()+30) returning id into x;
  perform pg_temp.call(cm,format('public.confirm_document_effective_date_v1(%L,''2025-01-31'')',d)); perform pg_temp.want('2 confirm',pg_temp.st(d),'confirmed 2025-01-31');
  perform pg_temp.want('2 warning set',(select past_effective_date::text||pd_effective_date from public.remediation_date_extensions where id=x),'true2025-01-31');
  perform pg_temp.call(cm,format('public.confirm_document_effective_date_v1(%L,''2027-12-31'',''Letter from regulator'')',d));
  perform pg_temp.want('2 warning cleared',(select past_effective_date::text from public.remediation_date_extensions where id=x),'false');
  perform pg_temp.want('2 audit',(select string_agg(action,',' order by action) from public.audit_events where entity_id=d::text and actor_type='user'),'document_effective_date_confirmed,document_effective_date_corrected');
  -- later text does not overturn the decision unless it states a new date
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (d,'9','Nothing about dates'); perform pg_temp.want('2 decision stands',pg_temp.st(d),'confirmed 2027-12-31');
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (c,'10','x'); 
  delete from public.regulatory_clauses where document_id=d and clause_number='4.1';
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (d,'4.2','This policy document comes into effect on 1 July 2028.'); perform pg_temp.want('2 new version asks again',pg_temp.st(d),'check 2027-12-31');
  -- "states none" can be confirmed
  perform pg_temp.call(cm,format('public.confirm_document_effective_date_v1(%L,null,''Not in the document'')',c)); perform pg_temp.want('2 confirm none',pg_temp.st(c),'confirmed -');
end $$; rollback;

begin; do $$ declare d uuid; begin  -- 3. A failure while reading never blocks the upload
  create or replace function public.extract_effective_dates(p_text text) returns table(kind text, paragraph_ref text, date_value date, source_text text) language plpgsql as 'begin raise exception ''boom''; end';
  d := pg_temp.doc('F','comes into effect on 1 May 2026'); if (select count(*) from public.regulatory_clauses where document_id=d)<>1 then raise exception '3 clause lost'; end if;
  if not exists (select 1 from public.audit_events where entity_id=d::text and action='document_date_reading_failed') then raise exception '3 failure not logged'; end if;
end $$; rollback;

begin; do $$ declare t uuid; u uuid; q uuid; h uuid; mk uuid; o uuid; r jsonb; begin  -- 4. CET: before due, overdue, HOD, Head of Compliance
  mk := pg_temp.usr('bu_maker','OPS'); h := pg_temp.usr('bu_head','OPS'); perform pg_temp.usr('head_compliance',null); o := pg_temp.usr('bu_maker','TECH');
  t := pg_temp.cet('OPS','2027-03-20',mk); perform pg_temp.run('2027-03-01','2027-04-20');
  perform pg_temp.want('4 full life',pg_temp.log(t),'owner_pre@14 owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1 owner_repeat@-2 owner_repeat@-3 owner_repeat@-4 owner_repeat@-5 hoc_overdue@-15');
  perform pg_temp.want('4 recipients',(select string_agg(distinct split_part(stage,'_',1)||':'||recipient_role,',' ) from public.reminders where entity_id=t),'hoc:head_compliance,hod:bu_head,owner:bu_maker');
  perform pg_temp.want('4 text',(select payload->>'message' from public.reminders where entity_id=t and stage='hod_overdue'),'Escalated to HOD: CET test: Access review was due on 20 Mar 2027 and is overdue.');
  -- unit sees its own, maker does not see the HOD alert, other unit sees nothing
  r := pg_temp.call(mk,'public.get_phase3_7_workspace_v1()'); perform pg_temp.want('4 maker sees',jsonb_array_length(r#>'{reminders,queue}')::text,'8');
  perform pg_temp.want('4 title',r#>>'{reminders,queue,0,action_title}','CET test: Access review'); if r#>>'{reminders,queue,0,action_id}' is not null then raise exception '4 action id'; end if;
  perform pg_temp.want('4 HOD sees',jsonb_array_length(pg_temp.call(h,'public.get_phase3_7_workspace_v1()')#>'{reminders,queue}')::text,'10');
  perform pg_temp.want('4 other unit',jsonb_array_length(pg_temp.call(o,'public.get_phase3_7_workspace_v1()')#>'{reminders,queue}')::text,'0');
  -- evidence submitted: silence. Returned: chased again. Passed: silence.
  u := pg_temp.cet('OPS','2027-05-20',mk); perform pg_temp.run('2027-05-13','2027-05-18'); update public.cet_tests set status='submitted' where id=u; perform pg_temp.run('2027-05-19','2027-05-25');
  perform pg_temp.want('4 submitted',pg_temp.log(u),'owner_pre@7'); update public.cet_tests set status='due' where id=u; perform pg_temp.run('2027-05-26','2027-05-26');
  perform pg_temp.want('4 returned late',pg_temp.log(u),'owner_pre@7 owner_due@-6 hod_overdue@-6'); update public.cet_tests set status='passed' where id=u; perform pg_temp.run('2027-05-27','2027-06-30');
  perform pg_temp.want('4 passed',pg_temp.log(u),'owner_pre@7 owner_due@-6 hod_overdue@-6');
  -- a waiting reminder is cancelled if the evidence arrives first
  q := pg_temp.cet('OPS','2027-09-20',mk); perform public.run_reminder_cycle_v1('2027-09-13',false); update public.cet_tests set status='submitted' where id=q; perform public.dispatch_due_reminders_v1('2027-09-13 12:00+08',100);
  perform pg_temp.want('4 cancelled',(select string_agg(status,',') from public.reminders where entity_id=q),'cancelled');
end $$; rollback;

begin; do $$ declare i uuid; j uuid; mk uuid; begin  -- 5. Control issue: opening deadline, then its own due date; no HOD in the unit
  mk := pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('head_compliance',null);
  i := pg_temp.iss('OPS','awaiting_bu',null,'2027-03-01',mk); perform pg_temp.run('2027-03-01','2027-03-09');   -- must be opened by 8 March
  perform pg_temp.want('5 unopened',pg_temp.log(i),'owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1');
  if (select payload->>'message' from public.reminders where entity_id=i and stage='hod_overdue') not like 'Escalated to HOD: Opening of control issue CIM-%: Late review was due on 08 Mar 2027 and is overdue. Sent to the Head of Compliance because the business unit has no active HOD.' then raise exception '5 text %',(select payload->>'message' from public.reminders where entity_id=i and stage='hod_overdue'); end if;
  update public.control_issues set status='open', due_date='2027-04-10' where id=i; perform pg_temp.run('2027-03-10','2027-04-11');
  perform pg_temp.want('5 opened',pg_temp.log(i),'owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1 owner_pre@7 owner_due@0 owner_repeat@-1 hod_overdue@-1');
  update public.control_issues set status='hod_review' where id=i; perform pg_temp.run('2027-04-12','2027-05-30');
  if pg_temp.log(i) like '%-2%' or pg_temp.log(i) like '%hoc%' then raise exception '5 chased while under review: %', pg_temp.log(i); end if;
  -- a unit with only a HOD: the HOD gets the owner reminder, and is told why
  perform pg_temp.usr('bu_head','TECH'); j := pg_temp.cet('TECH','2027-08-20',mk); perform public.run_reminder_cycle_v1('2027-08-13');
  perform pg_temp.want('5 no maker',(select payload->>'message' from public.reminders where entity_id=j),'CET test: Access review is due in 7 days. Sent to the HOD because this item has no active owner.');
end $$; rollback;

begin; do $$ declare p uuid; a1 uuid; a2 uuid; i uuid; r jsonb; v jsonb; begin  -- 6. Settings with maker-checker
  a1 := pg_temp.usr('compliance_manager',null); a2 := pg_temp.usr('head_compliance',null); perform pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS');
  v := public.get_active_setting('reminders.control_issue')||'{"open_within_days":3,"owner_reminder_days_before_due":[2],"owner_repeat_max":0,"hod_escalation_days_overdue":2}';
  r := pg_temp.call(a1,format('public.propose_automation_setting_v1(''reminders.control_issue'',%L::jsonb,''Faster'')',v)); p := (r->>'id')::uuid;
  perform pg_temp.fails('6 own change',a1,format('public.review_automation_setting_v1(%L,''approve'')',p),'');
  perform pg_temp.call(a2,format('public.review_automation_setting_v1(%L,''approve'',''ok'')',p));
  i := pg_temp.iss('OPS','awaiting_bu',null,'2027-03-01',a1); perform pg_temp.run('2027-03-01','2027-03-10');
  perform pg_temp.want('6 new days used',pg_temp.log(i),'owner_pre@2 hod_overdue@-2');
  if (select count(*) from public.escalation_rules where entity_type='remediation_action' and is_active) < 6 or (select count(*) from public.escalation_rules where entity_type='cet_test' and is_active)<>6 then raise exception '6 other rules changed'; end if;
  -- CET rules missing: the run says so, issues and actions still go out
  update public.escalation_rules set is_active=false where entity_type='cet_test'; i := pg_temp.iss('OPS','open','2027-06-02','2027-03-01',a1); r := public.run_reminder_cycle_v1('2027-05-31');
  if (r->>'ok')::boolean or r::text not like '%No active reminder rules%' or (r->>'sent')::int < 1 then raise exception '6 missing rules: %', r; end if;
end $$; rollback;

begin; do $$ declare d uuid; hc uuid; hod uuid; mk uuid; t uuid; r jsonb; x date := public.malaysia_today(); a uuid; b uuid; c uuid; i uuid; bd jsonb; begin  -- 7. Overview figures
  hc := pg_temp.usr('head_compliance',null); hod := pg_temp.usr('bu_head','OPS'); mk := pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','TECH');
  d := pg_temp.doc('Synthetic PD','This policy document comes into effect on 31 January 2025.');
  a := pg_temp.act(d,'OPS','high',x-3); b := pg_temp.act(d,'OPS','low',x+20); c := pg_temp.act(d,'TECH','critical',x-20); perform pg_temp.act(d,'TECH','medium',x+20);
  update public.remediation_actions set status='closed' where id=(select id from public.remediation_actions where severity='medium' and finding_id in (select f.id from public.gap_assessment_findings f join public.gap_assessments g on g.id=f.assessment_id where g.regulatory_document_id=d));
  insert into public.remediation_date_extensions(action_id,requested_due_date,reason,requested_by,current_due_date,stage,past_effective_date,pd_effective_date) values (b,x+90,'later',mk,x+20,'compliance',true,'2025-01-31');
  t := pg_temp.cet('OPS',x-2,mk); perform pg_temp.cet('TECH',x+10,mk); perform pg_temp.cet('TECH',x+60,mk);
  i := pg_temp.cet('OPS',x-1,mk); update public.cet_tests set status='failed',reviewed_at=now() where id=i; i := pg_temp.cet('OPS',x-1,mk); update public.cet_tests set status='submitted' where id=i;
  perform pg_temp.iss('OPS','awaiting_bu',null,x-10,mk,'high'); perform pg_temp.iss('OPS','hod_review',x-1,x-30,mk,'low'); perform pg_temp.iss('TECH','compliance_review',x+5,x-30,mk,'medium'); perform pg_temp.iss('TECH','closed',x-5,x-30,mk,'low');
  perform public.run_reminder_cycle_v1(x);
  r := pg_temp.call(hc,'public.get_compliance_overview_v1()');
  perform pg_temp.want('7 posture',((r#>'{posture_by_document,0}') - array['document_id','assessment_id','units','remediated'])::text,'{"title": "Synthetic PD", "total": 4, "compliant": 0, "not_assessed": 0, "document_code": null, "non_compliant": 4, "not_applicable": 0, "partially_compliant": 0, "awaiting_confirmation": 0}');
  perform pg_temp.want('7 units',(select string_agg((v->>'business_unit')||' '||(v->>'total')||' o'||(v->>'overdue')||' h'||(v->>'high')||' l'||(v->>'low')||' c'||(v->>'critical'),'; ') from jsonb_array_elements(r->'open_actions_by_unit') v),'Operations 2 o1 h1 l1 c0; Technology 1 o1 h0 l0 c1');
  perform pg_temp.want('7 waiting',(select string_agg((v->>'step')||' '||(v->>'remediation')||'/'||(v->>'cet')||'/'||(v->>'issues')||'='||(v->>'total'),'; ') from jsonb_array_elements(r->'waiting_for') v),'bu 2/2/1=5; hod 0/0/1=1; compliance 1/1/1=3; head_compliance 0/0/0=0');
  -- overdue: 2 actions, 1 CET test, 2 issues. All waiting ones were alerted to the HOD today; the issue in HOD review was not chased
  perform pg_temp.want('7 overdue',r->>'overdue_by_level','{"cet": 1, "hod": 4, "total": 5, "issues": 2, "remediation": 2, "not_escalated": 1, "head_compliance": 0}');
  perform pg_temp.want('7 cet',r->>'cet','{"overdue": 1, "due_30_days": 1, "awaiting_review": 1}');
  perform pg_temp.want('7 months',jsonb_array_length(r->'cet_by_month')||' '||(r#>>'{cet_by_month,11,month}')||' f'||(r#>>'{cet_by_month,11,failed}'),'12 '||to_char(x,'YYYY-MM')||' f1');
  perform pg_temp.want('7 issues',r->>'issues','{"low": 1, "high": 1, "open": 3, "closed": 1, "medium": 1, "overdue": 2, "critical": 0, "repeat_open": 0}');
  perform pg_temp.want('7 extensions',r->>'extensions','{"hod": 0, "pending": 1, "compliance": 1, "head_compliance": 0, "approved_12_months": 0, "past_effective_date": 1}');
  bd := pg_temp.call(hc,format('public.get_compliance_overview_v1(%L)',pg_temp.bu('TECH')));
  perform pg_temp.want('7 one unit',(bd#>>'{overdue_by_level,total}')||(bd#>>'{issues,open}')||(bd#>>'{cet,overdue}')||jsonb_array_length(bd->'open_actions_by_unit')||(bd#>>'{waiting_for,0,total}'),'11012');
  perform pg_temp.fails('7 BU has no Dashboard',mk,'public.get_compliance_overview_v1()',''); perform pg_temp.fails('7 unknown unit',hc,'public.get_compliance_overview_v1(gen_random_uuid())','not found');
end $$; rollback;

create function pg_temp.respond(p_user uuid, p_action uuid) returns uuid language plpgsql as $$
declare v text := p_user||'/evidence/'||gen_random_uuid()||'.pdf'; begin
  insert into storage.objects(id,bucket_id,name,metadata) values (gen_random_uuid(),'noventra-compliance-files',v,'{"mimetype":"application/pdf","size":1234}');
  return (pg_temp.call(p_user,format('public.submit_remediation_response_v1(%L,''remediated'',''done'',%L::jsonb)',p_action,jsonb_build_object('storage_path',v,'file_name','proof.pdf')))->>'submission_id')::uuid; end $$;
begin; do $$ declare d uuid; a uuid; b uuid; s uuid; mk uuid; h uuid; cm uuid; begin  -- 9. Remediation: silence while under review, chased again when returned (043)
  mk := pg_temp.usr('bu_maker','OPS'); h := pg_temp.usr('bu_head','OPS'); cm := pg_temp.usr('compliance_manager',null); perform pg_temp.usr('head_compliance',null);
  d := pg_temp.doc('R','x'); a := pg_temp.act(d,'OPS','high','2027-03-20'); perform pg_temp.run('2027-03-13','2027-03-17');
  perform pg_temp.want('9 before',pg_temp.log(a),'owner_pre@7 hod_pre@7');
  s := pg_temp.respond(mk,a); perform pg_temp.run('2027-03-18','2027-04-10'); perform pg_temp.want('9 HOD review',pg_temp.log(a),'owner_pre@7 hod_pre@7');
  perform pg_temp.call(h,format('public.review_remediation_hod_v1(%L,''verified'',''ok'')',s));
  perform pg_temp.run('2027-04-11','2027-04-12'); perform pg_temp.want('9 Compliance review',pg_temp.log(a),'owner_pre@7 hod_pre@7');
  perform pg_temp.call(cm,format('public.review_remediation_compliance_v1(%L,''rejected'',''Not enough'')',s)); perform pg_temp.run('2027-04-13','2027-04-13');
  perform pg_temp.want('9 returned late',pg_temp.log(a),'owner_pre@7 hod_pre@7 owner_due@-24 hod_overdue@-24');
  -- queued, then the BU responds before it is sent
  b := pg_temp.act(d,'OPS','high','2027-06-20'); perform public.run_reminder_cycle_v1('2027-06-13',false); perform pg_temp.respond(mk,b);
  perform public.dispatch_due_reminders_v1('2027-06-13 12:00+08',100); perform pg_temp.want('9 queued ones cancelled',(select string_agg(distinct status,',') from public.reminders where entity_id=b),'cancelled');
end $$; rollback;

begin; alter table public.regulatory_chunks alter embedding drop not null;
do $$ declare d uuid; e uuid; cm uuid; a uuid; x uuid; y uuid; bm uuid; begin  -- 10. Later readings never overrule a person; fallback; warnings follow a new date
  cm := pg_temp.usr('compliance_manager',null); bm := pg_temp.usr('bu_maker','OPS');
  d := pg_temp.doc('Typed','This policy document comes into effect on 31 January 2025.','2024-05-01');
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (d,'7','More text'); perform public.detect_document_dates(d); perform pg_temp.want('10 typed date survives',pg_temp.st(d),'check 2024-05-01');
  d := pg_temp.doc('Unclear','This policy document comes into effect immediately upon issuance.'); perform pg_temp.want('10 unclear is flagged',pg_temp.st(d),'check -');
  if not exists (select 1 from public.regulatory_document_dates where document_id=d and kind='unclear' and source_text like 'This policy document comes into effect immediately%') then raise exception '10 sentence not kept'; end if;
  d := pg_temp.doc('Fallback','Paragraph 9.48 comes into effect on 19 December 2025.'); perform pg_temp.want('10 paragraph only',pg_temp.st(d),'not_stated -');
  insert into public.regulatory_chunks(document_id,chunk_index,content,page_number) values (d,0,'This policy document comes into effect on 19 December 2023.',1); perform public.detect_document_dates(d); perform pg_temp.want('10 fallback with a paragraph date present',pg_temp.st(d),'detected 2023-12-19');
  insert into public.regulatory_chunks(document_id,chunk_index,content,page_number) values (d,1,'This policy document comes into effect on',1); perform public.detect_document_dates(d); perform pg_temp.want('10 cut block ignored',pg_temp.st(d),'detected 2023-12-19');
  d := pg_temp.doc('Block','x'); insert into public.regulatory_chunks(document_id,chunk_index,content,page_number) values (d,0,'This policy document takes effect one month after issuance.',1); perform public.detect_document_dates(d); perform pg_temp.want('10 unclear block flagged',pg_temp.st(d),'check -');
  d := pg_temp.doc('Typed2','This policy document comes into effect on 31 January 2025 for banks.','2025-01-31'); perform pg_temp.want('10 typed but split date',pg_temp.st(d),'check 2025-01-31');
  -- pending warning follows the date, a decided extension does not change
  e := pg_temp.doc('Warn','Nothing yet'); a := pg_temp.act(e,'OPS','high','2027-03-01');
  insert into public.remediation_date_extensions(action_id,requested_due_date,reason,requested_by,current_due_date,status) values (a,'2027-05-30','old',bm,'2027-03-01','rejected') returning id into y;
  insert into public.remediation_date_extensions(action_id,requested_due_date,reason,requested_by,current_due_date) values (a,'2027-06-30','later',bm,'2027-03-01') returning id into x;
  insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (e,'2','This policy document comes into effect on 1 January 2026.');
  perform pg_temp.want('10 warning',(select past_effective_date::text from public.remediation_date_extensions where id=x),'true'); perform pg_temp.want('10 decided one untouched',(select past_effective_date::text from public.remediation_date_extensions where id=y),null);
  -- confirmed, then a later date appears next to the old one; only a person clears the flag
  perform pg_temp.call(cm,format('public.confirm_document_effective_date_v1(%L,''2026-01-01'')',e)); insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (e,'3','This policy document comes into effect on 1 March 2027.');
  perform pg_temp.want('10 later date flagged',pg_temp.st(e),'check 2026-01-01'); insert into public.regulatory_clauses(document_id,clause_number,requirement_text) values (e,'4','z'); perform pg_temp.want('10 flag stays',pg_temp.st(e),'check 2026-01-01');
  perform pg_temp.fails('10 settle needs a reason',cm,format('public.confirm_document_effective_date_v1(%L,''2026-01-01'')',e),'comment');
  -- very long text stays fast
  set local statement_timeout='5s'; perform pg_temp.doc('Long',repeat('This policy document comes into effect on 1 January 2026 and ',30000)); perform pg_temp.doc('Long2',repeat('This policy document comes into effect on 1 January 2026. ',30000));
  if exists (select 1 from public.audit_events where action='document_date_reading_failed') then raise exception '10 reading failed'; end if;
end $$; rollback;

begin; do $$ declare d uuid; a uuid; s uuid; mk uuid; h uuid; hc uuid; i uuid; t uuid; l text; begin  -- 11. A return starts a new round, even after every stage was used
  mk := pg_temp.usr('bu_maker','OPS'); h := pg_temp.usr('bu_head','OPS'); hc := pg_temp.usr('head_compliance',null);
  d := pg_temp.doc('R','x'); a := pg_temp.act(d,'OPS','high','2027-03-20'); perform pg_temp.run('2027-03-20','2027-04-10'); l := pg_temp.log(a);
  if l not like '%hoc_overdue@-15' then raise exception '11 not fully chased: %', l; end if;
  s := pg_temp.respond(mk,a); perform pg_temp.run('2027-04-11','2027-04-20'); perform pg_temp.want('11 quiet',pg_temp.log(a),l);
  perform pg_temp.call(h,format('public.review_remediation_hod_v1(%L,''returned'',''Wrong file'')',s)); perform pg_temp.run('2027-04-21','2027-05-10');
  perform pg_temp.want('11 second round',substr(pg_temp.log(a),length(l)+2),'owner_due@-32 hod_overdue@-32 owner_repeat@-33 owner_repeat@-34 owner_repeat@-35 owner_repeat@-36 owner_repeat@-37 hoc_overdue@-46');
  perform public.run_reminder_cycle_v1('2027-05-10'); perform pg_temp.want('11 same day twice',(select count(*)::text from public.reminders where entity_id=a and as_of_date='2027-05-10'),'0');
  l := pg_temp.log(a); s := pg_temp.respond(mk,a); perform pg_temp.call(h,format('public.review_remediation_hod_v1(%L,''verified'',''ok'')',s));
  perform pg_temp.call(hc,format('public.review_remediation_compliance_v1(%L,''rejected'',''Not enough'')',s)); perform pg_temp.run('2027-05-11','2027-05-11'); perform pg_temp.want('11 rejected by Compliance',substr(pg_temp.log(a),length(l)+2),'owner_due@-52 hod_overdue@-52');
  -- queued before the response, returned before sending: the old one is dropped
  perform public.run_reminder_cycle_v1('2027-05-12',false); s := pg_temp.respond(mk,a); perform pg_temp.call(h,format('public.review_remediation_hod_v1(%L,''returned'',''Again'')',s)); perform public.dispatch_due_reminders_v1('2027-05-12 12:00+08',100);
  perform pg_temp.want('11 old round dropped',(select string_agg(distinct status,',') from public.reminders where entity_id=a and as_of_date='2027-05-12'),'cancelled');
  i := pg_temp.iss('OPS','open','2027-03-20','2027-03-01',mk); perform pg_temp.run('2027-03-20','2027-04-10'); l := pg_temp.log(i);
  insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role) values ('control_issue',i,'hod','returned','x',h,'bu_head'); perform pg_temp.run('2027-04-11','2027-04-11');
  perform pg_temp.want('11 issue',substr(pg_temp.log(i),length(l)+2),'owner_due@-22 hod_overdue@-22');
  t := pg_temp.cet('OPS','2027-03-20',mk); perform pg_temp.run('2027-03-20','2027-04-10'); l := pg_temp.log(t);
  insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role) values ('cet_test',t,'compliance','returned','x',hc,'head_compliance'); perform pg_temp.run('2027-04-11','2027-04-11');
  perform pg_temp.want('11 CET',substr(pg_temp.log(t),length(l)+2),'owner_due@-22 hod_overdue@-22');
  -- an issue rejected by Compliance also starts a round
  l := pg_temp.log(i); insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role) values ('control_issue',i,'compliance','rejected','x',hc,'head_compliance'); perform pg_temp.run('2027-04-12','2027-04-12');
  perform pg_temp.want('11 issue rejected',substr(pg_temp.log(i),length(l)+2),'owner_due@-23 hod_overdue@-23');
  -- queued, returned and run again on the same day: the new round goes out that day
  a := pg_temp.act(d,'OPS','high','2027-08-01'); perform pg_temp.run('2027-08-01','2027-08-01'); perform public.run_reminder_cycle_v1('2027-08-02',false); s := pg_temp.respond(mk,a);
  perform pg_temp.call(h,format('public.review_remediation_hod_v1(%L,''returned'',''Again'')',s)); perform public.run_reminder_cycle_v1('2027-08-02');
  perform pg_temp.want('11 same-day return',(select string_agg(stage,' ' order by stage) from public.reminders where entity_id=a and as_of_date='2027-08-02' and status='sent' and chase_round=1),'hod_overdue owner_due');
  -- a retired control is not chased
  t := pg_temp.cet('OPS','2027-03-20',mk); update public.cet_schedules set status='retired' where id=(select schedule_id from public.cet_tests where id=t); perform pg_temp.run('2027-03-20','2027-03-22'); perform pg_temp.want('11 retired',pg_temp.log(t),'');
end $$; rollback;

begin; do $$ declare d uuid; hc uuid; mk uuid; a uuid; b uuid; t uuid; r jsonb; x date := public.malaysia_today(); ga uuid; begin  -- 12. Overview: the figures the first tests did not pin down
  hc := pg_temp.usr('head_compliance',null); mk := pg_temp.usr('bu_maker','OPS'); perform pg_temp.usr('bu_head','OPS');
  d := pg_temp.doc('Synthetic PD','This policy document comes into effect on 31 January 2025.'); a := pg_temp.act(d,'OPS','high',x-40); b := pg_temp.act(d,'OPS','low',x+5); perform pg_temp.act(d,'TECH','low',x+5);
  update public.regulatory_clauses set classification='G' where id=(select f.regulatory_clause_id from public.remediation_actions q join public.gap_assessment_findings f on f.id=q.finding_id where q.id=a);
  select id into ga from public.gap_assessments where regulatory_document_id=d;
  update public.gap_assessment_findings set outcome='not_assessed', status='draft' where id=(select finding_id from public.remediation_actions where id=b);
  insert into public.gap_assessments(title,regulatory_document_id,status,created_at) values ('Cancelled',d,'cancelled',now()+interval '1 hour'); perform pg_temp.act(pg_temp.doc('Synthetic test paper','x'),'TECH','low',x+5);
  perform pg_temp.doc('No date','x');
  insert into public.remediation_date_extensions(action_id,requested_due_date,reason,requested_by,current_due_date,status,reviewed_at) values (b,x+9,'r',mk,x+5,'approved',now()-interval '2 months'),(b,x+9,'r',mk,x+5,'approved',now()-interval '14 months');
  t := pg_temp.cet('OPS',x-5,mk); update public.cet_tests set status='passed',reviewed_at=now() where id=t; update public.cet_schedules set status='retirement_requested' where id=(select schedule_id from public.cet_tests where id=t);
  perform pg_temp.run(x-39,x);
  r := pg_temp.call(hc,'public.get_compliance_overview_v1()');
  perform pg_temp.want('12 requirement',r->>'open_actions_by_requirement','{"guidance": 1, "standard": 3, "not_tagged": 0}');
  perform pg_temp.want('12 posture',jsonb_array_length(r->'posture_by_document')||' '||(r#>>'{posture_by_document,0,total}')||' n'||(r#>>'{posture_by_document,0,not_assessed}')||' w'||(r#>>'{posture_by_document,0,awaiting_confirmation}'),'1 3 n1 w1');
  perform pg_temp.want('12 levels',r->>'overdue_by_level','{"cet": 0, "hod": 0, "total": 1, "issues": 0, "remediation": 1, "not_escalated": 0, "head_compliance": 1}');
  perform pg_temp.want('12 passed',(r#>>'{cet_by_month,11,passed}')||(r#>>'{cet_by_month,11,failed}'),'10'); perform pg_temp.want('12 approved',r#>>'{extensions,approved_12_months}','1');
  perform pg_temp.want('12 documents',r->>'documents','{"total": 2, "effective_date_not_stated": 1, "effective_date_to_confirm": 1}');
  perform pg_temp.want('12 retirement by unit',(r#>>'{waiting_for,3,cet}')||(pg_temp.call(hc,format('public.get_compliance_overview_v1(%L)',pg_temp.bu('TECH')))#>>'{waiting_for,3,cet}'),'10');
end $$; rollback;

begin; do $$ declare d uuid; begin  -- 13. A reading that takes too long is stopped; the upload is still saved
  create or replace function public.extract_effective_dates(p_text text) returns table(kind text, paragraph_ref text, date_value date, source_text text) language plpgsql as 'begin perform pg_sleep(3); end';
  perform set_config('statement_timeout','400',true); insert into public.regulatory_documents(title,source_org) values ('Slow','Test') returning id into d;
end $$; savepoint t; insert into public.regulatory_clauses(document_id,clause_number,requirement_text) select id,'1','comes into effect on 1 May 2026' from public.regulatory_documents where title='Slow';
do $$ begin if (select count(*) from public.regulatory_clauses c join public.regulatory_documents d on d.id=c.document_id where d.title='Slow')<>1 or not exists (select 1 from public.audit_events where action='document_date_reading_failed') then raise exception '13 upload lost or not logged'; end if; end $$; rollback;

do $$ declare f text; begin  -- 8. Internal functions are closed to the browser and the server key
  foreach f in array array['extract_effective_dates(text)','detect_document_dates(uuid)','is_test_document(text,text)','parse_written_date(text)','refresh_extension_warnings(uuid,date)','regulatory_clauses_read_dates()','control_issue_deadline(text,date,timestamptz)','sync_reminder_rules(text)','evaluate_reminders_v1(date,text[])','evaluate_remediation_reminders_v1(date)','run_reminder_cycle_v1(date,boolean)','dispatch_due_reminders_v1(timestamptz,integer)'] loop
    if has_function_privilege('authenticated','public.'||f,'EXECUTE') or has_function_privilege('service_role','public.'||f,'EXECUTE') or has_function_privilege('anon','public.'||f,'EXECUTE') then raise exception '8 % is open', f; end if; end loop;
  if has_table_privilege('authenticated','public.reminder_subjects','SELECT') or has_table_privilege('authenticated','public.reminder_engine_dashboard_v1','SELECT') or has_table_privilege('authenticated','public.regulatory_document_dates','SELECT') then raise exception '8 table open'; end if;
  if has_function_privilege('anon','public.get_compliance_overview_v1(uuid)','EXECUTE') or has_function_privilege('anon','public.confirm_document_effective_date_v1(uuid,date,text)','EXECUTE') then raise exception '8 anon'; end if; end $$;
