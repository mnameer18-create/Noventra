-- The demo story: Sample Payments Berhad. Every document, person and record is invented. Dates count from today (T).
create function pg_temp.u(k text) returns uuid language sql immutable as $$select md5('noventra-demo/'||k)::uuid$$;
create function pg_temp.d(n int) returns date language sql as $$select public.malaysia_today()+n$$;
create function pg_temp.t(n int,h int default 10,m int default 0) returns timestamptz language sql as $$select (pg_temp.d(n)+make_time(h,m,0)) at time zone 'Asia/Kuala_Lumpur'$$;
create temp sequence tick;
create temp table who as select k,(select r.user_id from public.user_roles r join auth.users a on a.id=r.user_id left join public.business_units b on b.id=r.business_unit_id where r.role=ro and b.code is not distinct from bu order by a.email offset o limit 1) id,ro,n
 from (values('admin','admin',null,0,'Farid Rahman'),('hoc','head_compliance',null,0,'Salmah Idris'),('mgr','compliance_manager',null,0,'Aisyah Karim'),('exec','compliance_executive',null,0,'Daniel Wong'),('exec2','compliance_executive',null,1,'Priya Nair'),('hOPS','bu_head','OPS',0,'Ravi Kumar'),('mOPS','bu_maker','OPS',0,'Nurul Huda'),('hCC','bu_head','CC',0,'Hafiz Osman'),('mCC','bu_maker','CC',0,'Siti Zainal')) v(k,ro,bu,o,n);
create function pg_temp.w(p text) returns uuid language sql as $$select id from who where k=p$$;
create function pg_temp.bu(p text) returns uuid language sql as $$select id from public.business_units where code=p$$;
create function pg_temp.trail(e text,i uuid,s text,dn text,p text,n int,c text default null,m jsonb default '{}') returns void language sql as $$
 insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role,metadata,decided_at) select e,i,s,dn,c,w.id,w.ro,m,pg_temp.t($6,9+(z%8)::int,(z*7%60)::int) from who w,nextval('tick') z where w.k=p$$;
create function pg_temp.f(e text,i uuid,b text,nm text,n int) returns uuid language sql as $$
 insert into public.workflow_files(id,entity_type,entity_id,business_unit_id,storage_path,file_name,size_bytes,uploaded_by,created_at) values(pg_temp.u('file'||i||nm),e,i,pg_temp.bu(b),'evidence/'||pg_temp.u('file'||i||nm)||'.pdf',nm,180000+length(nm)*9731,pg_temp.w('m'||b),pg_temp.t(n)) returning id$$;
create function pg_temp.remind(e text,i uuid,due int,lvl int,b text) returns void language sql as $$
 insert into public.reminders(entity_type,entity_id,reminder_type,channel,scheduled_for,status,sent_at,escalation_level,recipient_type,recipient_role,recipient_business_unit_id,stage,due_date,as_of_date,dedupe_key)
 select e,i,'escalation','in_app',pg_temp.t(due+a,9),'sent',pg_temp.t(due+a,9),l,'role',r,case when l=1 then pg_temp.bu(b) end,s,pg_temp.d(due),pg_temp.d(due+a),'demo-'||i||'-'||s from (values(1,1,'bu_head','hod_overdue'),(2,15,'head_compliance','hoc_overdue')) v(l,a,r,s) where l<=lvl$$;
do $do$
declare x jsonb; c jsonb; r record; a uuid; d uuid; g uuid; s uuid; e uuid; fid uuid; f uuid; n int; k text; ref text; o text; txt text; done boolean; st int; lim int; b text; no int;
begin
if exists(select 1 from who where id is null) then raise exception 'A demo account is missing: %',(select string_agg(w.k,',') from who w where id is null); end if;
update public.user_roles z set display_name=w.n from who w where w.id=z.user_id;
update public.business_units z set accountable_officer=v.o from (values('OPS','Chief Operating Officer'),('TECH','Chief Technology Officer'),('CC','Chief Customer Officer'),('COMP','Chief Compliance Officer')) v(c,o) where v.c=z.code;
-- Documents. Clause: number, S/G, text, result (c compliant, p partly, n not, r fixed, x not applicable, - not assessed), control or gap
for x in select * from jsonb_array_elements($j$[
["TR","Technology Risk","OPS",-190,[
["1.1","","This policy document sets out the requirements for managing technology risk.","x",""],
["2.1","S","The board must approve the technology risk appetite at least once a year.","c","Approved by the board every January."],
["2.2","S","An institution must appoint a chief information security officer who is independent from technology operations.","c","The CISO reports to the Chief Risk Officer."],
["2.3","S","The technology risk framework must be reviewed at least once every three years.","c","Reviewed every two years."],
["3.1","S","An institution must keep an inventory of all technology assets.","c","The asset register is updated every week."],
["3.2","S","An institution must replace systems that are no longer supported by the manufacturer.","p","Two card terminal systems still run on software without support."],
["3.3","G","An institution should use automated tools to find new assets on its network.","c","A network scan runs every night."],
["4.1","S","Access to critical systems must use at least two authentication factors.","r","Sales partners signed in with a password only."],
["4.2","S","Access rights must be reviewed at least every six months.","c","Reviewed every quarter by the system owners."],
["4.3","S","Access of a person who leaves must be removed within one working day.","n","Access is removed within five working days."],
["5.1","S","Critical security patches must be installed within 14 days.","c","Installed within ten days."],
["5.2","S","Internet-facing systems must be tested by an independent party every year.","p","The yearly test is done by the company's own team, not by an independent party."],
["5.3","S","Security events must be monitored 24 hours a day.","n","Alerts are checked on working days only."],
["6.1","S","Data of critical systems must be backed up every day and stored at another location.","c","Copied every night to the second data centre."],
["6.2","S","Recovery plans must be tested at least once a year.","r","The plan for the wallet platform was not tested in 2025."],
["6.3","S","Total unplanned downtime of a critical system must not exceed four hours in 12 months.","c","2 hours 10 minutes in the last 12 months."],
["6.4","G","An institution should test the recovery of all critical systems together.","p","Systems are tested one by one."],
["7.1","S","A cyber incident must be reported to the regulator within 24 hours.","c","The Head of Compliance reports within the same day."],
["7.2","S","The cause of each major incident must be recorded.","c","Recorded in the incident register."],
["8.1","S","Changes to live systems must be approved and tested.","c","Approved by the change board after a test."],
["8.2","S","Each change must have a plan to go back to the earlier version.","c","Part of the change form."],
["9.1","S","All staff must complete security training every year.","c","99% completed in 2026."],
["9.2","G","An institution should run a phishing exercise every quarter.","-",""],
["9.3","S","Members of the board must receive technology risk training every year.","-",""]]],
["CP","Customer Protection","CC",-150,[
["1.1","","This policy document applies to all institutions that offer payment services.","x",""],
["2.1","S","Fees must be shown to the customer before a payment is confirmed.","c","Shown on the confirmation page of the app."],
["2.2","S","Changes to fees must be announced at least 21 days before they apply.","c","Announced 30 days before, by e-mail and in the app."],
["2.3","G","Terms and conditions should be written in plain language.","c","Reviewed for plain language in March 2026."],
["3.1","S","A complaint must be answered within 14 days.","r","Complaints with an investigation took up to 30 days."],
["3.2","S","A customer must be able to complain by phone and online.","c","Phone, e-mail and app."],
["3.3","S","Complaint figures must be reported to the board every quarter.","p","Reported twice a year."],
["4.1","S","A customer must be able to block an account at any time of the day.","c","Block button in the app, and a 24-hour phone line."],
["4.2","S","A refund for an unauthorised payment must be made within five working days.","n","Refunds take up to ten working days."],
["4.3","S","A customer must receive a message for each payment.","c","Message in the app for each payment."],
["5.1","S","Customer data may be used only for the purpose that the customer agreed to.","c","Consent is recorded for each purpose."],
["5.2","S","Customers affected by a data breach must be informed without delay.","c","Within 12 hours."],
["5.3","S","Customer data must be deleted seven years after the account is closed.","p","Deletion is done by hand and was late for some accounts."],
["6.1","G","An institution should offer help for customers with a disability.","p","The app does not work well with a screen reader."],
["6.2","S","Staff who serve customers must be trained once a year.","c","Training completed in June 2026."],
["6.3","G","An institution should measure customer satisfaction every year.","-",""]]],
["OS","Outsourcing","OPS",-110,[
["1.1","","Terms used in this policy document have the meaning given in the appendix.","x",""],
["2.1","S","An institution must keep a register of all outsourcing arrangements.","c","Kept by Procurement, updated with each contract."],
["2.2","S","The financial position of a provider must be checked before appointment.","c","Accounts of the last three years are checked."],
["2.3","S","The security of a provider must be checked before appointment.","c","Checked by Information Security."],
["3.1","S","Contracts must give the regulator the right to inspect the provider.","p","Four older contracts do not name the regulator."],
["3.2","S","Contracts must describe the service levels.","c","Part of the standard contract."],
["3.3","S","A provider may use a subcontractor only with written approval.","r","Approval was given by phone."],
["4.1","S","Critical providers must be assessed at least once a year.","r","Critical providers were assessed every two years."],
["4.2","S","There must be an exit plan for each critical provider.","n","No exit plan for two critical providers."],
["4.3","G","An institution should visit critical providers every year.","p","Three of five were visited in 2026."],
["5.1","S","Outsourcing risks must be reported to the board every year.","c","Reported in the December board pack."],
["5.2","S","Customer data held by a provider must be encrypted.","c","Required by the contract and checked every year."],
["5.3","S","A provider must report an incident within two hours.","r","Contracts allowed 24 hours."],
["6.1","G","An institution should have a second provider for critical services.","-",""]]]]$j$) loop
 k:=x->>0; st:=(x->>3)::int; d:=pg_temp.u('doc'||k); g:=pg_temp.u('ga'||k);
 insert into public.regulatory_documents(id,title,source_org,document_code,version_label,document_type,publication_date,effective_date,effective_date_status,effective_date_confirmed_by,effective_date_confirmed_at,status,ingestion_status,applicability_status,created_at,reviewed_by,reviewed_at)
 values(d,'Sample Policy Document on '||(x->>1),'Sample Regulator','SAMPLE-'||k,'2026','policy_document',pg_temp.d(st-120),pg_temp.d(st-60),'confirmed',pg_temp.w('mgr'),pg_temp.t(st-30),'active','approved','applicable',pg_temp.t(st-40),pg_temp.w('mgr'),pg_temp.t(st-28));
 insert into public.gap_assessments(id,title,regulatory_document_id,status,business_unit,business_unit_id,due_date,created_by,created_at,metadata) select g,(x->>1)||' Assessment 2026',d,'in_progress',z.name,z.id,pg_temp.d(st+90),pg_temp.w('exec'),pg_temp.t(st),'{"manual":true}' from public.business_units z where code=x->>2;
 n:=0;
 for c in select * from jsonb_array_elements(x->4) loop
  ref:=k||(c->>0); o:=c->>3; txt:=nullif(c->>4,'');
  insert into public.regulatory_clauses(id,document_id,clause_number,section_title,requirement_text,classification,applicability_status,review_status,reviewed_by,reviewed_at,page_start,extraction_confidence,created_at)
  values(pg_temp.u('cl'||ref),d,c->>0,'Part '||split_part(c->>0,'.',1),c->>2,coalesce(nullif(c->>1,''),'unclassified'),'applicable','confirmed',pg_temp.w('mgr'),pg_temp.t(st-28),3+n/4,1,pg_temp.t(st-40));
  insert into public.gap_assessment_findings(id,assessment_id,regulatory_clause_id,outcome,status,finding_summary,gap_description,existing_control,assessor_outcome,assessed_by,assessed_at,reviewed_by,reviewed_at,created_at)
  select pg_temp.u('f'||ref),g,pg_temp.u('cl'||ref),q,case o when '-' then 'to_assess' when 'r' then 'remediated' else 'confirmed' end,case when o in('p','n','r') then rtrim(txt,'.') end,case when o in('p','n','r') then txt end,case when o='c' then txt end,
   case when o<>'-' then q end,case when o<>'-' then pg_temp.w('exec') end,case when o<>'-' then pg_temp.t(st+6+n/3) end,case when o<>'-' then pg_temp.w('mgr') end,case when o<>'-' then pg_temp.t(st+10+n/3) end,pg_temp.t(st)
   from (select case o when 'c' then 'compliant' when 'n' then 'non_compliant' when 'x' then 'not_applicable' when '-' then 'not_assessed' else 'partially_compliant' end q) z;
  n:=n+1;
 end loop;
end loop;
-- Actions: finding, title, text, severity, due, opened, stage, unit, reminder level, new due date, closed, tested, note, file, comment
for x in select * from jsonb_array_elements($j$[
["TR3.2","Replace unsupported terminal software","Move the two remaining terminal systems to a supported version.","medium",10,-160,"open","OPS",0,45],
["TR4.3","Remove leaver access within one working day","Change the leaver process so that Human Resources informs Technology on the last day of work, and remove access the same day.","critical",18,-160,"compliance","OPS",0,null,null,false,"The leaver form now starts the removal on the last day. Three test cases are attached.","Leaver process and test cases.pdf"],
["TR5.2","Appoint an independent party for the yearly penetration test","Select an independent company and plan the test for the first quarter.","high",-9,-158,"open","OPS",1],
["TR5.3","Monitor security alerts 24 hours a day","Extend monitoring to nights and weekends, with our own team or with a provider.","high",-26,-158,"open","OPS",2],
["TR6.4","Test the recovery of all critical systems together","Plan one joint exercise.","low",20,-157,"open","OPS",0,75],
["TR4.1","Two factors for sales partners","Add a one-time code to the partner sign-in.","high",-90,-156,"done","OPS",0,-70,-82,true,null,"Partner sign-in change report.pdf","Verified on the partner portal. Tested every quarter from now on."],
["TR6.2","Test the recovery plan of the wallet platform","Run the yearly exercise and record the result.","high",-60,-156,"done","OPS",0,null,-66,true,null,"Wallet recovery exercise report.pdf","The exercise met the target time. Tested every half year."],
["CP3.3","Report complaint figures to the board every quarter","Add a page to the quarterly board pack.","medium",12,-118,"hod","CC",0,null,null,false,"The new page is ready for the January board pack.","Board pack page on complaints.pdf"],
["CP4.2","Refund unauthorised payments within five working days","Shorten the investigation and pay within five working days.","high",-16,-118,"returned","CC",2,null,null,false,null,"Refund process v2.pdf","The process still allows seven working days for card payments. Please change this part."],
["CP5.3","Delete customer data automatically after seven years","Replace the work by hand with a monthly job.","medium",5,-117,"open","CC",0,40],
["CP6.1","Make the app work with a screen reader","Correct the 14 pages found in the review.","low",30,-117,"open","CC",0,90],
["CP3.1","Answer complaints within 14 days","Give each complaint a deadline and an owner.","high",-40,-116,"done","CC",0,null,-48,true,null,"Complaint process and figures.pdf","All complaints in the last month were answered in time."],
["OS3.1","Add the regulator's right to inspect to four contracts","Sign an addendum with four providers.","medium",25,-78,"open","OPS"],
["OS4.2","Write exit plans for two critical providers","Describe how each service moves to another provider or back to the company.","high",9,-78,"compliance","OPS",0,null,null,false,"Both exit plans are approved by the provider managers.","Exit plans 2026.pdf"],
["OS4.3","Visit all critical providers in 2027","Plan the visits for all five providers.","low",60,-77,"open","OPS"],
["OS3.3","Written approval for subcontractors","Change the contract template and the approval form.","medium",-30,-76,"done","OPS",0,null,-37,false,null,"Subcontractor approval form.pdf"],
["OS4.1","Assess critical providers every year","Change the plan from every two years to every year.","high",-25,-76,"done","OPS",0,null,-31,true,null,"Provider assessment plan.pdf","The plan covers all five providers. Tested every quarter."],
["OS5.3","Report provider incidents within two hours","Change the contracts and test the phone chain.","medium",-20,-75,"done","OPS",0,null,-24,true,null,"Incident clause and call test.pdf","Verified. Tested every month."]]$j$) loop
 ref:=x->>0; k:=x->>6; b:=x->>7; a:=pg_temp.u('a'||ref); done:=k='done'; lim:=(x->>10)::int; o:=coalesce(x->>12,'The change is done. Please see the attached document.');
 insert into public.remediation_actions(id,finding_id,action_title,action_description,severity,priority,due_date,revised_due_date,status,owner_business_unit,owner_business_unit_id,created_by,created_at,closed_at,validated_by,validated_at,completion_percent)
 select a,pg_temp.u('f'||ref),x->>1,x->>2,x->>3,x->>3,pg_temp.d((x->>4)::int),pg_temp.d((x->>9)::int),case k when 'done' then 'closed' when 'hod' then 'in_progress' when 'compliance' then 'in_progress' else k end,z.name,z.id,pg_temp.w('mgr'),pg_temp.t((x->>5)::int),pg_temp.t(lim),case when done then pg_temp.w('mgr') end,pg_temp.t(lim),case when done then 100 else 0 end from public.business_units z where code=b;
 if k<>'open' then
  st:=case when done then lim-6 else -5 end; n:=case when done then lim when k='returned' then -2 end; s:=pg_temp.u('s'||ref); e:=pg_temp.u('e'||ref); fid:=pg_temp.f('remediation_action',a,b,x->>13,st);
  insert into public.evidence_items(id,action_id,finding_id,evidence_type,title,file_name,storage_path,uploaded_by,review_status,reviewed_by,reviewed_at,submitted_at,created_at) values(e,a,pg_temp.u('f'||ref),'document',x->>13,x->>13,'evidence/'||fid||'.pdf',pg_temp.w('m'||b),case k when 'done' then 'approved' when 'returned' then 'rejected' else 'pending_review' end,case when n is not null then pg_temp.w('mgr') end,pg_temp.t(n),pg_temp.t(st),pg_temp.t(st));
  insert into public.remediation_submissions(id,action_id,round_no,response_type,note,file_id,evidence_id,stage,submitted_by,submitted_at,completed_at) values(s,a,1,'remediated',o,fid,e,case k when 'done' then case when (x->>11)::boolean then 'verified_cet' else 'verified' end when 'hod' then 'hod_review' when 'compliance' then 'compliance_review' else 'rejected' end,pg_temp.w('m'||b),pg_temp.t(st),pg_temp.t(n));
  c:=jsonb_build_object('action_id',a); perform pg_temp.trail('remediation_submission',s,'bu','submitted','m'||b,st,o,c);
  if k<>'hod' then perform pg_temp.trail('remediation_submission',s,'hod','approved','h'||b,st+2,'Checked. The document is complete.',c); end if;
  if n is not null then perform pg_temp.trail('remediation_submission',s,'compliance',case when not done then 'rejected' when (x->>11)::boolean then 'verified_cet' else 'verified' end,'mgr',n,coalesce(x->>14,'The gap is closed.'),c); end if;
 end if;
 if (x->>8)::int>0 then perform pg_temp.remind('remediation_action',a,(x->>4)::int,(x->>8)::int,b); end if;
end loop;
-- Extensions: finding, old and new due date, reason, asked, approved (null: waits for the Head of Compliance), unit
for r in select * from (values('TR3.2',10,45,'The manufacturer delivers the new version in February.',-20,-16,'OPS'),('CP5.3',5,40,'The monthly job needs a change by the system provider.',-12,-8,'CC'),('OS3.1',25,60,'Two providers asked for more time to read the addendum.',-4,null,'OPS'),('TR6.4',20,75,'The joint exercise is planned with the yearly shutdown.',-100,-96,'OPS'),('CP6.1',30,90,'The review found more pages than expected.',-98,-95,'CC'),('TR4.1',-90,-70,'The provider of the one-time codes changed.',-135,-131,'OPS')) v(ref,a,z,why,q,ok,b) loop
 s:=pg_temp.u('x'||r.ref); c:=jsonb_build_object('action_id',pg_temp.u('a'||r.ref));
 insert into public.remediation_date_extensions(id,action_id,current_due_date,requested_due_date,reason,status,stage,requested_by,requested_at,reviewed_by,reviewed_at,past_effective_date,pd_effective_date) values(s,pg_temp.u('a'||r.ref),pg_temp.d(r.a),pg_temp.d(r.z),r.why,case when r.ok is null then 'pending' else 'approved' end,case when r.ok is null then 'head_compliance' else 'done' end,pg_temp.w('m'||r.b),pg_temp.t(r.q),case when r.ok is not null then pg_temp.w('hoc') end,pg_temp.t(r.ok),true,(select effective_date from public.regulatory_documents where id=pg_temp.u('doc'||left(r.ref,2))));
 perform pg_temp.trail('remediation_extension',s,'bu','requested','m'||r.b,r.q,r.why,c); perform pg_temp.trail('remediation_extension',s,'hod','approved','h'||r.b,r.q+1,null,c); perform pg_temp.trail('remediation_extension',s,'compliance','approved','mgr',r.q+2,null,c);
 if r.ok is not null then perform pg_temp.trail('remediation_extension',s,'head_compliance','approved','hoc',r.ok,null,c); end if;
end loop;
-- Control tests: key, control, finding, unit, frequency, results (days, negative position = failed), next due, state, from an action
for r in select * from (values('access','Access rights are reviewed every quarter','TR4.2','OPS','quarterly','{-330,-240,-150,-60}'::int[],'{3}'::int[],30,'due',false,'One system owner did not confirm the list.'),
('patch','Critical patches are installed within 14 days','TR5.1','OPS','monthly','{-345,-315,-284,-253,-222,-192,-161,-131,-100,-70,-39,-9}','{6,12}',14,'retest',false,'Two of 25 servers were patched after 21 days.'),
('backup','Backups can be restored','TR6.1','OPS','quarterly','{-305,-212,-121,-30}','{}',3,'due',false,''),
('mfa','Sales partners sign in with two factors','TR4.1','OPS','quarterly','{}','{}',-4,'overdue',true,''),
('dr','The wallet platform can be recovered in time','TR6.2','OPS','half_yearly','{}','{}',110,'due',true,''),
('fees','Fees are shown before a payment','CP2.1','CC','quarterly','{-280,-190,-98,-12}','{}',80,'due',false,''),
('block','Customers can block an account at any time','CP4.1','CC','monthly','{-250,-219,-189,-158,-128,-97,-66,-36}','{8}',-1,'submitted',false,'The phone line was not answered in two of ten test calls.'),
('compl','Complaints are answered within 14 days','CP3.1','CC','monthly','{-18}','{}',2,'due',true,''),
('reg','The outsourcing register is complete','OS2.1','OPS','quarterly','{-268,-177,-86}','{}',1,'due',false,''),
('prov','Critical providers are assessed every year','OS4.1','OPS','quarterly','{}','{}',64,'due',true,''),
('inc','Providers report incidents within two hours','OS5.3','OPS','monthly','{}','{}',4,'due',true,'')) v(k,title,ref,b,freq,days,bad,nxt,state,src,why) loop
 s:=pg_temp.u('cs'||r.k); st:=coalesce(r.days[1]-12,r.nxt-10); no:=0; c:=jsonb_build_object('schedule_id',s);
 insert into public.cet_schedules(id,control_title,finding_id,regulatory_clause_id,source_action_id,business_unit_id,anchor_date,frequency,status,created_by,created_at) values(s,r.title,pg_temp.u('f'||r.ref),pg_temp.u('cl'||r.ref),case when r.src then pg_temp.u('a'||r.ref) end,pg_temp.bu(r.b),pg_temp.d(st),r.freq,'active',pg_temp.w('mgr'),pg_temp.t(st-20));
 perform pg_temp.trail('cet_schedule',s,'compliance','scheduled','mgr',st-20,null,jsonb_build_object('frequency',r.freq));
 foreach n in array r.days loop
  no:=no+1; a:=pg_temp.u('t'||r.k||no); done:=not no=any(r.bad); fid:=pg_temp.f('cet_test',a,r.b,'Test evidence '||to_char(pg_temp.d(n),'YYYY-MM')||'.pdf',n-3); txt:=case when done then 'The sample shows that the control worked.' else r.why end;
  insert into public.cet_tests(id,schedule_id,test_no,kind,due_date,status,note,file_id,submitted_by,submitted_at,reviewed_by,reviewed_at,review_comment,created_at) values(a,s,no,'cycle',pg_temp.d(n),case when done then 'passed' else 'failed' end,'Evidence for the period.',fid,pg_temp.w('m'||r.b),pg_temp.t(n-3),pg_temp.w('mgr'),pg_temp.t(n),txt,pg_temp.t(n-25));
  perform pg_temp.trail('cet_test',a,'bu','submitted','m'||r.b,n-3,'Evidence for the period.',c); perform pg_temp.trail('cet_test',a,'compliance',case when done then 'passed' else 'failed' end,'mgr',n,txt,c);
 end loop;
 no:=no+1; a:=pg_temp.u('t'||r.k||no); done:=r.state='submitted'; fid:=null; if done then fid:=pg_temp.f('cet_test',a,r.b,'Test evidence.pdf',-2); end if;
 insert into public.cet_tests(id,schedule_id,test_no,kind,due_date,status,note,file_id,submitted_by,submitted_at,created_at) values(a,s,no,case r.state when 'retest' then 'retest' else 'cycle' end,pg_temp.d(r.nxt),case when done then 'submitted' else 'due' end,case when done then 'Evidence for the month.' end,fid,case when done then pg_temp.w('m'||r.b) end,case when done then pg_temp.t(-2) end,pg_temp.t(-25));
 if done then perform pg_temp.trail('cet_test',a,'bu','submitted','m'||r.b,-2,'Evidence for the month.',c); end if;
 if r.state='overdue' then perform pg_temp.remind('cet_test',a,r.nxt,1,r.b); end if;
end loop;
-- Control Issues: number, title, severity, unit, control, failed test, created, status, due, cause, plan, closed, repeat, file
for r in select * from (values(1,'Access review was not confirmed for one system','medium','OPS','access',3,-150,'closed',-125,'The system owner was on leave and had no deputy.','Each system owner now has a deputy.',-128,false,'Deputy list.pdf'),
(2,'Late patches on servers','high','OPS','patch',6,-192,'closed',-165,'The servers were missing from the patch tool.','All servers were added and a weekly check was started.',-170,false,'Patch tool report.pdf'),
(3,'Phone line for blocking an account was not answered','high','CC','block',8,-36,'hod_review',6,'Too few people were on the night shift.','Two more people work each night now.',null,false,'Night shift plan.pdf'),
(4,'Late patches on servers, second time','high','OPS','patch',12,-9,'open',21,'Two new servers were installed without a request.','No server goes live without an entry in the patch tool.',null,true,null)) v(i,title,sev,b,k,tn,cr,status,due,cause,plan,cl,rep,file) loop
 a:=pg_temp.u('i'||r.i); e:=pg_temp.u('t'||r.k||r.tn); n:=coalesce(r.cl,-3)-4; fid:=null; if r.file is not null then fid:=pg_temp.f('control_issue',a,r.b,r.file,n); end if; select review_comment into txt from public.cet_tests where id=e;
 insert into public.control_issues(id,title,tags,severity,is_repeat,business_unit_id,schedule_id,source_test_id,fail_comment,status,root_cause,corrective_action,due_date,file_id,fix_note,submitted_by,created_by,created_at,opened_by,opened_at,closed_by,closed_at) values(a,r.title,'{CET fail,Regulatory}',r.sev,r.rep,pg_temp.bu(r.b),pg_temp.u('cs'||r.k),e,txt,r.status,r.cause,r.plan,pg_temp.d(r.due),fid,case when fid is not null then 'The change is in place. Please see the attached document.' end,case when fid is not null then pg_temp.w('m'||r.b) end,pg_temp.w('mgr'),pg_temp.t(r.cr),pg_temp.w('m'||r.b),pg_temp.t(r.cr+3),case when r.cl is not null then pg_temp.w('mgr') end,pg_temp.t(r.cl));
 perform pg_temp.trail('control_issue',a,'system','created','mgr',r.cr,txt); perform pg_temp.trail('control_issue',a,'bu','opened','m'||r.b,r.cr+3,r.cause);
 if fid is not null then perform pg_temp.trail('control_issue',a,'bu','fix_submitted','m'||r.b,n,'The change is in place. Please see the attached document.'); end if;
 if r.cl is not null then perform pg_temp.trail('control_issue',a,'hod','approved','h'||r.b,r.cl-2,'Checked.'); perform pg_temp.trail('control_issue',a,'compliance','closed','mgr',r.cl,'The control is tested again.'); end if;
end loop;
insert into public.regulator_submissions(id,document_id,title,regulator,due_date,status,submitted_on,reference,created_by,created_at) select pg_temp.u('rs'||i),pg_temp.u('doc'||z.k),z.t,'Sample Regulator',pg_temp.d(z.due),case when z.sub is null then 'required' else 'submitted' end,pg_temp.d(z.sub),z.no,pg_temp.w('mgr'),pg_temp.t(-120)
 from (values(1,'TR','Gap analysis and action plan, Technology Risk',-95,-101,'SR-2026-0418'),(2,'CP','Gap analysis and action plan, Customer Protection',-52,-55,'SR-2026-0552'),(3,'OS','Gap analysis and action plan, Outsourcing',11,null,null),(4,'OS','Yearly outsourcing register',34,null,null)) z(i,k,t,due,sub,no);
end $do$;
