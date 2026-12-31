-- Operational Risk: modules, roles, deadlines, two-person checks and the links between the parts. Rolls back at the end.
begin;
create temp table t_ids(k text primary key, id uuid default gen_random_uuid()); grant all on t_ids to public;
insert into t_ids(k) values ('admin'),('maker'),('hod'),('risk'),('risk2'),('mgmt'),('re'),('so'),('cm'),('maker2'),('hod2'),('BU'),('BU2');
insert into auth.users(id,email) select id,k||'@orm.test' from t_ids where k not in ('BU','BU2');
insert into public.business_units(id,code,name) select id,'ORM'||k,'Unit '||k from t_ids where k in ('BU','BU2');
insert into public.user_roles(user_id,role,business_unit_id) select t.id,r,(select id from t_ids where k=b) from (values ('admin','admin',null),('maker','bu_maker','BU'),('hod','bu_head','BU'),('risk','risk_officer',null),('risk2','risk_officer',null),('mgmt','management_approver',null),
  ('re','orr_approver',null),('so','orr_submitter',null),('cm','compliance_manager',null),('maker2','bu_maker','BU2'),('hod2','bu_head','BU2')) v(k,r,b) join t_ids t using(k);
create function pg_temp.who(p text) returns void language sql as $$ select set_config('request.jwt.claim.sub',(select id::text from t_ids where k=p),true) $$;
create function pg_temp.no(p_sql text, p_like text) returns void language plpgsql as $$ declare m text; begin begin execute p_sql; exception when others then m := sqlerrm; end; if m is null or m not ilike '%'||p_like||'%' then raise exception 'EXPECTED "%" GOT "%" FOR %', p_like, coalesce(m,'success'), p_sql; end if; end $$;
create function pg_temp.ok(b boolean, t text) returns void language plpgsql as $$ begin if b is not true then raise exception 'FAILED: %', t; end if; end $$;
create function pg_temp.pdf(p text) returns jsonb language plpgsql as $$ declare n text := (select id from t_ids where k=p)||'/evidence/'||gen_random_uuid()||'.pdf'; begin insert into storage.objects(bucket_id,name,metadata) values ('noventra-compliance-files',n,'{"mimetype":"application/pdf","size":900}'); return jsonb_build_object('storage_path',n,'file_name','proof.pdf'); end $$;

create function pg_temp.td() returns date language sql stable as $$ select (now() at time zone 'Asia/Kuala_Lumpur')::date $$;
-- 1. The module switch. ORM is off at first; only Noventra switches it.
select pg_temp.who('risk'); select pg_temp.ok(not public.permission_enabled('page:orm'),'ORM starts off'); select pg_temp.no('select public.get_orm_workspace_v1()','denied');
set local role authenticated; select pg_temp.who('admin'); select pg_temp.no('select public.set_client_modules_v1(true,true)','permission denied');
select public.save_client_profile_v1(jsonb_build_object('organisation_name','Test company','committees',jsonb_build_array('Board'),'institution_type','emoney_issuer','disabled_modules',jsonb_build_array('compliance')));
reset role; select pg_temp.ok((select 'orm'=any(disabled_modules) and not 'compliance'=any(disabled_modules) from public.client_profile),'the client admin cannot switch modules');
select pg_temp.no('select public.set_client_modules_v1(false,false)','at least one'); select public.set_client_modules_v1(false,true);
select pg_temp.who('cm'); select pg_temp.no('select public.get_cet_cycle_workspace_v1()','denied'); select pg_temp.ok((public.get_my_access_v1()->'pages')::text like '%orm%' and (public.get_my_access_v1()->'pages')::text not like '%regulatory%','Operational Risk only'); select public.get_control_issues_v1();
select public.set_client_modules_v1(true,true); select public.get_cet_cycle_workspace_v1();
select pg_temp.ok((select count(*)=25 from public.orm_kris where type='bnm'),'BNM list for an e-money issuer');
do $$ declare t text; begin for t in select tablename from pg_tables where schemaname='public' and tablename like 'orm\_%' loop
  if has_table_privilege('authenticated','public.'||t,'select,insert,update,delete') or has_table_privilege('anon','public.'||t,'select') or not (select relrowsecurity from pg_class where oid=('public.'||t)::regclass) then raise exception 'table % is open',t; end if; end loop; end $$;
select pg_temp.ok(not exists (select 1 from pg_proc p where p.proname like 'orm\_%' and has_function_privilege('anon',p.oid,'execute')),'nothing for people who are not signed in');
select pg_temp.ok((select count(*)=8 from pg_proc p where p.proname like 'orm\_%' and has_function_privilege('authenticated',p.oid,'execute')),'only 8 write functions are open');

-- 2. BNM deadlines (ORR Tables 2 and 3)
select pg_temp.ok(public.orm_add_working_days('2026-12-24',1)='2026-12-28','skips Christmas and the weekend');
create function pg_temp.due(k text,c text,d date,cf date,tb date,l numeric,i text,m boolean) returns date language sql as $$ select (x->>'date')::date from jsonb_array_elements(public.orm_event_rules(k,c,d,cf,tb,l,i,m)) with ordinality q(x,o) order by o limit 1 $$;
select pg_temp.ok(pg_temp.due('cyber','near_miss','2026-11-02','2026-11-03',null,0,'low',false)='2026-11-17','cyber 14 days');
select pg_temp.ok(pg_temp.due('payment_fraud','actual','2026-11-28','2026-11-29',null,500,'low',false)='2026-12-15','fraud 15th of next month');
select pg_temp.ok(pg_temp.due('payment_fraud','actual','2026-11-05','2026-11-06',null,1000000,'low',false)='2026-11-10','RM 1 million: 2 working days, earliest applies');
select pg_temp.ok(pg_temp.due('breach','actual','2026-11-05','2026-11-06','2026-11-20',0,'low',false)='2026-11-23','breach after the Board');
select pg_temp.ok(jsonb_array_length(public.orm_event_rules('other','near_miss','2026-11-05',null,null,0,'low',false))=0,'no rule');

-- 3. RCSA
create temp table t_r(k text primary key, id uuid); grant all on t_r to public; set local role authenticated;
select pg_temp.who('maker');
select pg_temp.no($$select public.orm_risk_v1(null,'rate','{"title":"T","process":"P","cause":"C","inh":[2,2],"res":[3,3]}')$$,'cannot be higher');
select pg_temp.no($$select public.orm_risk_v1(null,'rate','{"title":"T","process":"P","cause":"C","inh":[5,4],"res":[4,4]}')$$,'above the appetite');
select pg_temp.no($$select public.orm_risk_v1(null,'rate','{"title":"T","process":"P","cause":"C","inh":[5,9],"res":[4,4]}')$$,'rating before controls');
insert into t_r select 'r',(public.orm_risk_v1(null,'rate',jsonb_build_object('title','Accounts taken over','process','Payments','cause','Codes given away','control','Alert','inh','[5,4]'::jsonb,'res','[4,4]'::jsonb,'treat','Hold','due',current_date+30))->>'id')::uuid;
select pg_temp.no(format($$select public.orm_risk_v1(%L,'approve')$$,(select id from t_r where k='r')),'belongs to the HOD');
select pg_temp.who('hod2'); select pg_temp.no(format($$select public.orm_risk_v1(%L,'approve')$$,(select id from t_r where k='r')),'another Business Unit');
select pg_temp.who('hod'); select public.orm_risk_v1((select id from t_r where k='r'),'approve'); select pg_temp.who('risk'); select pg_temp.no(format($$select public.orm_risk_v1(%L,'return_risk')$$,(select id from t_r where k='r')),'comment');
select public.orm_risk_v1((select id from t_r where k='r'),'agree'); select pg_temp.who('mgmt'); select public.orm_risk_v1((select id from t_r where k='r'),'publish');
select pg_temp.who('risk'); select public.orm_risk_v1((select id from t_r where k='r'),'reopen','{"comment":"check"}');
select pg_temp.who('maker'); select pg_temp.no(format($$select public.orm_risk_v1(%L,'rate','{"title":"T","inh":[5,4],"res":[2,2],"comment":"better"}')$$,(select id from t_r where k='r')),'three good quarters');

-- 4. Loss event, its Control Issue and the BNM report
insert into t_r select 'e',(public.orm_report_event_v1(jsonb_build_object('title','Paid twice','bu','Unit BU','kind','other','cls','actual','loss','5000','detected',current_date-2))->>'id')::uuid;
select pg_temp.who('maker2'); insert into t_r select 'e2',(public.orm_report_event_v1(jsonb_build_object('title','Seen in another unit','bu','Unit BU','kind','breach','cls','actual','detected',current_date-3))->>'id')::uuid;
select pg_temp.ok((select jsonb_array_length(public.get_orm_workspace_v1()->'events')=1 and jsonb_array_length(public.get_orm_workspace_v1()->'risks')=0),'a unit sees its own work and what it reported');
select pg_temp.who('maker');
select pg_temp.no(format($$select public.orm_event_v1(%L,'record','{"gross":"100","ins":"200","impact":"low","type":"People","cause":"x","action":"y"}')$$,(select id from t_r where k='e')),'more than the gross');
select pg_temp.no(format($$select public.orm_event_v1(%L,'record','{"gross":"NaN","impact":"low","type":"People","cause":"x","action":"y"}')$$,(select id from t_r where k='e')),'0 or more');
reset role; select pg_temp.who('maker'); select public.orm_event_v1((select id from t_r where k='e'),'record',jsonb_build_object('gross','1240000','oth','1105000','impact','low','type','Processes','cause','File loaded twice','action','Block it','risk',(select id from t_r where k='r')),pg_temp.pdf('maker'));
select pg_temp.ok((select count(*)=1 from public.control_issues where source_type='orm_event' and verifier='risk' and severity='high' and status='awaiting_bu'),'a large loss opens an issue for Risk');
set local role authenticated; select pg_temp.who('hod'); select public.orm_event_v1((select id from t_r where k='e'),'return_hod','{"comment":"Add dates"}'); select pg_temp.who('maker');
select public.orm_event_v1((select id from t_r where k='e'),'record',jsonb_build_object('gross','1240000','oth','1105000','impact','low','type','Processes','cause','File loaded twice','action','Block it'));
reset role; select pg_temp.ok((select count(*)=1 from public.control_issues where source_type='orm_event'),'one event, one issue'); set local role authenticated;
select pg_temp.who('hod'); select public.orm_event_v1((select id from t_r where k='e'),'approve'); select pg_temp.who('cm'); select pg_temp.no(format($$select public.orm_event_v1(%L,'verify')$$,(select id from t_r where k='e')),'belongs to Risk');
select pg_temp.who('risk'); select pg_temp.no(format($$select public.orm_event_v1(%L,'verify')$$,(select id from t_r where k='e')),'Confirm the event');
select public.orm_event_v1((select id from t_r where k='e'),'confirm',jsonb_build_object('date',current_date-1)); select pg_temp.no(format($$select public.orm_event_v1(%L,'confirm',jsonb_build_object('date',current_date))$$,(select id from t_r where k='e')),'already confirmed');
select pg_temp.who('so'); select pg_temp.no(format($$select public.orm_bnm_v1('event',%L,'submit','{"receipt":"1"}')$$,(select id from t_r where k='e')),'not ready');
select pg_temp.who('risk'); select pg_temp.ok(public.orm_event_v1((select id from t_r where k='e'),'verify')->>'status'='re','goes to the BNM team'); select pg_temp.no(format($$select public.orm_bnm_v1('event',%L,'approve')$$,(select id from t_r where k='e')),'BNM report approver');
select pg_temp.who('re'); select public.orm_bnm_v1('event',(select id::text from t_r where k='e'),'approve'); reset role;
-- the same person given the submitter role still cannot submit what they approved
update public.user_roles set role='orr_submitter' where user_id=(select id from t_ids where k='re'); set local role authenticated; select pg_temp.no(format($$select public.orm_bnm_v1('event',%L,'submit',jsonb_build_object('receipt','1','date',current_date))$$,(select id from t_r where k='e')),'another person must submit');
reset role; update public.user_roles set role='orr_approver' where user_id=(select id from t_ids where k='re'); set local role authenticated;
select pg_temp.who('so'); select pg_temp.no(format($$select public.orm_bnm_v1('event',%L,'submit',jsonb_build_object('date',current_date))$$,(select id from t_r where k='e')),'receipt number'); select public.orm_bnm_v1('event',(select id::text from t_r where k='e'),'submit',jsonb_build_object('receipt','ORR-1','date',current_date));
-- a customer information breach: Compliance checks it, the Board date and the urgent notices are needed
select pg_temp.who('maker'); select public.orm_event_v1((select id from t_r where k='e2'),'record','{"gross":"0","impact":"medium","type":"People","cause":"x","action":"y"}'); select pg_temp.who('hod'); select public.orm_event_v1((select id from t_r where k='e2'),'approve');
select pg_temp.who('risk'); select pg_temp.no(format($$select public.orm_event_v1(%L,'verify')$$,(select id from t_r where k='e2')),'belongs to Compliance'); select pg_temp.who('cm'); select public.orm_event_v1((select id from t_r where k='e2'),'confirm',jsonb_build_object('date',current_date-2));
select pg_temp.no(format($$select public.orm_event_v1(%L,'verify')$$,(select id from t_r where k='e2')),'Board'); select public.orm_event_v1((select id from t_r where k='e2'),'tabled',jsonb_build_object('date',current_date)); select public.orm_event_v1((select id from t_r where k='e2'),'verify');
select pg_temp.who('re'); select pg_temp.no(format($$select public.orm_bnm_v1('event',%L,'approve')$$,(select id from t_r where k='e2')),'urgent notice');
select pg_temp.who('cm'); select public.orm_event_v1((select id from t_r where k='e2'),'notice','{"key":"critical","how":"Phone"}'); select public.orm_event_v1((select id from t_r where k='e2'),'notice','{"key":"mcipd","how":"E-mail"}'); select pg_temp.who('re'); select public.orm_bnm_v1('event',(select id::text from t_r where k='e2'),'approve');

-- 5. KRIs
reset role; insert into t_r select code,id from public.orm_kris where code in ('BNM-T02','BNM-T04','BNM-T01'); set local role authenticated;
reset role; select pg_temp.ok(public.orm_colour(5,3,6,false,array['amber','amber'])='red' and public.orm_colour(5,3,6,false,array['green','amber'])='amber' and public.orm_colour(80,90,85,true,null)='red','colours'); set local role authenticated;
select pg_temp.who('risk'); select pg_temp.no(format($$select public.orm_kri_v1(%L,'setup','{"bu":"Unit BU","amber":"9","red":"3"}')$$,(select id from t_r where k='BNM-T04')),'higher than amber');
select public.orm_kri_v1((select id from t_r where k='BNM-T04'),'setup','{"bu":"Unit BU","amber":"3","red":"9"}'); select public.orm_kri_v1((select id from t_r where k='BNM-T02'),'setup','{"bu":"Unit BU"}');
select pg_temp.who('maker2'); select pg_temp.no(format($$select public.orm_kri_v1(%L,'enter','{"value":"1"}')$$,(select id from t_r where k='BNM-T02')),'another Business Unit');
select pg_temp.who('maker'); select pg_temp.no(format($$select public.orm_kri_v1(%L,'enter','{"value":""}')$$,(select id from t_r where k='BNM-T02')),'enter 0'); select pg_temp.no(format($$select public.orm_kri_v1(%L,'enter','{"value":"1"}')$$,(select id from t_r where k='BNM-T02')),'comment is needed');
select public.orm_kri_v1((select id from t_r where k='BNM-T02'),'enter','{"value":"1","comment":"One peak"}'); select public.orm_kri_v1((select id from t_r where k='BNM-T04'),'enter','{"value":"0"}');
select pg_temp.no(format($$select public.orm_kri_v1(%L,'propose','{"amber":"5","red":"7","reason":"x"}')$$,(select id from t_r where k='BNM-T02')),'BNM sets this limit');
select pg_temp.who('hod'); select public.orm_kri_v1(id,'approve') from t_r where k in ('BNM-T02','BNM-T04'); select pg_temp.who('risk'); select pg_temp.ok(public.orm_kri_v1((select id from t_r where k='BNM-T02'),'verify')->>'issue' is not null,'a red KRI opens an issue');
select pg_temp.who('re'); select pg_temp.no(format($$select public.orm_bnm_v1('kri',%L,'approve')$$,(select x->>'id' from jsonb_array_elements(public.get_orm_workspace_v1()->'reports') x where x->>'cycle'='monthly' limit 1)),'not ended');
select pg_temp.who('risk'); select public.orm_kri_v1((select id from t_r where k='BNM-T04'),'verify'); reset role;
-- pretend these were last month's figures
update public.orm_kris set starts_on=(date_trunc('month',pg_temp.td())-interval '1 month')::date where status='active'; update public.orm_kri_results set period=(date_trunc('month',pg_temp.td())-interval '1 month')::date; set local role authenticated; select pg_temp.who('re');
select public.orm_bnm_v1('kri','monthly|false|'||(date_trunc('month',pg_temp.td())-interval '1 month')::date,'approve'); select pg_temp.who('risk');
reset role; update public.orm_kris set starts_on=starts_on where true; set local role authenticated; select pg_temp.who('so'); select public.orm_bnm_v1('kri','monthly|false|'||(date_trunc('month',pg_temp.td())-interval '1 month')::date,'submit',jsonb_build_object('receipt','K-1','date',current_date));
-- company KRI, both ways
select pg_temp.who('maker'); insert into t_r select 'k1',(public.orm_register_kri_v1(jsonb_build_object('name','Late refunds','why','w','bu','Unit BU','risk',(select id from t_r where k='r'),'cycle','monthly','amber','2','red','4','reason','r','source','s'))->>'id')::uuid;
select pg_temp.no(format($$select public.orm_register_kri_v1(jsonb_build_object('name','late refunds','why','w','bu','Unit BU','risk',%L,'cycle','monthly','amber','2','red','4','reason','r','source','s'))$$,(select id from t_r where k='r')),'already used');
select pg_temp.who('hod'); select pg_temp.no(format($$select public.orm_kri_v1(%L,'accept')$$,(select id from t_r where k='k1')),'belongs to Risk'); select pg_temp.who('risk'); select public.orm_kri_v1((select id from t_r where k='k1'),'accept');
insert into t_r select 'k2',(public.orm_register_kri_v1(jsonb_build_object('name','Staff trained','why','w','bu','Unit BU','risk',(select id from t_r where k='r'),'cycle','quarterly','amber','90','red','80','low',true,'unit','%','reason','r','source','s'))->>'id')::uuid; select pg_temp.no(format($$select public.orm_kri_v1(%L,'accept')$$,(select id from t_r where k='k2')),'belongs to the HOD'); select pg_temp.who('hod'); select public.orm_kri_v1((select id from t_r where k='k2'),'accept');
select pg_temp.who('maker'); select public.orm_kri_v1((select id from t_r where k='k1'),'propose','{"amber":"3","red":"5","reason":"seasonal"}'); select pg_temp.who('risk'); select public.orm_kri_v1((select id from t_r where k='k1'),'limits_yes'); reset role; select pg_temp.ok((select amber=3 and red=5 and proposal is null from public.orm_kris where id=(select id from t_r where k='k1')),'new limits');

-- 6. One Issues page: Risk closes its own, Compliance closes the rest
insert into t_r select 'i',id from public.control_issues where source_type='orm_event' and verifier='risk'; select pg_temp.who('maker'); select public.open_control_issue_v2((select id from t_r where k='i'),(select id from t_ids where k='maker'),'what','cause',pg_temp.td()+10);
select public.save_issue_action_v1((select id from t_r where k='i'),null,'fix',(select id from t_ids where k='maker'),pg_temp.td()+5); select public.register_issue_actions_v1((select id from t_r where k='i'));
select public.complete_issue_action_v1((select (x->>'id')::uuid from jsonb_array_elements(public.get_control_issues_v1()->'issues') y, jsonb_array_elements(y->'actions') x where y->>'issue_id'=(select id::text from t_r where k='i')),'done',pg_temp.pdf('maker')); select public.submit_control_issue_v2((select id from t_r where k='i'),'cause');
select pg_temp.who('hod'); select public.review_control_issue_hod_v1((select id from t_r where k='i'),'verified',null); select pg_temp.who('cm'); select pg_temp.no(format($$select public.review_control_issue_compliance_v1(%L,'closed',null,null)$$,(select id from t_r where k='i')),'closed by Risk');
select pg_temp.who('risk'); select pg_temp.ok((select x->>'waiting_for'='Risk' and x->'available_actions' ? 'compliance_review' from jsonb_array_elements(public.get_control_issues_v1()->'issues') x where x->>'issue_id'=(select id::text from t_r where k='i')),'Risk has the button'); select public.review_control_issue_compliance_v1((select id from t_r where k='i'),'closed',null,null);

-- 7. Project: 11 areas, tested controls, exception at go-live, hand over to RCSA once
set local role authenticated; select pg_temp.who('maker'); insert into t_r select 'p',(public.orm_project_v1(null,'create',jsonb_build_object('title','QR abroad','about','a','golive',current_date+60))->>'id')::uuid;
create function pg_temp.pr(l int,i int,tr boolean) returns jsonb language sql as $$ select jsonb_strip_nulls(jsonb_build_object('event','e','cause','c','effect','f','owner','o','l',l,'im',jsonb_build_object('fin',i,'cus',1),'tgt',jsonb_build_array(1,i),'reason','r','sure','low','res',jsonb_build_array(1,1),'treat',case when tr then jsonb_build_object('how','reduce','action','a','due',current_date+20) end)) $$;
select pg_temp.no(format($$select public.orm_project_v1(%L,'next')$$,(select id from t_r where k='p')),'11 areas'); select pg_temp.no(format($$select public.orm_project_v1(%L,'rate',jsonb_build_object('area','Fraud','risk',pg_temp.pr(4,4,false)))$$,(select id from t_r where k='p')),'above the limit');
select public.orm_project_v1((select id from t_r where k='p'),'rate',jsonb_build_object('area','Fraud','control','Daily limit','risk',pg_temp.pr(4,4,true))); select public.orm_project_v1((select id from t_r where k='p'),'rate',jsonb_build_object('area',a,'na',true,'why','no')) from unnest(array['Legal','Operational','Technology','Information security','Financial','Related party','Customer','Project','Reputational','Compliance']) a;
reset role; select pg_temp.ok((select not cats->'Fraud' ? 'res' from public.orm_projects),'a lower rating is never taken from the form'); set local role authenticated; select pg_temp.who('maker');
select public.orm_project_v1((select id from t_r where k='p'),'next'); select pg_temp.who('hod'); select public.orm_project_v1((select id from t_r where k='p'),'next'); select pg_temp.who('risk'); select pg_temp.ok(public.orm_project_v1((select id from t_r where k='p'),'next')->>'stage'='approve','Compliance is skipped when nothing is legal or regulatory');
select pg_temp.who('mgmt'); select public.orm_project_v1((select id from t_r where k='p'),'next'); select pg_temp.who('maker'); select pg_temp.no(format($$select public.orm_project_v1(%L,'next')$$,(select id from t_r where k='p')),'every control');
select pg_temp.no(format($$select public.orm_project_v1(%L,'again','{"area":"Fraud","res":[2,3],"comment":"x"}')$$,(select id from t_r where k='p')),'test that works'); select pg_temp.no(format($$select public.orm_project_v1(%L,'test',jsonb_build_object('name','Daily limit','design','effective','works','effective','tested',current_date))$$,(select id from t_r where k='p')),'evidence');
reset role; select pg_temp.who('maker'); select public.orm_project_v1((select id from t_r where k='p'),'test',jsonb_build_object('name','Daily limit','design','effective','works','ineffective','tested',current_date),pg_temp.pdf('maker')); set local role authenticated; select public.orm_project_v1((select id from t_r where k='p'),'next');
select pg_temp.who('risk'); select public.orm_project_v1((select id from t_r where k='p'),'check','{"name":"Daily limit"}'); select public.orm_project_v1((select id from t_r where k='p'),'next'); select pg_temp.who('mgmt'); select pg_temp.no(format($$select public.orm_project_v1(%L,'next','{"comment":"go"}')$$,(select id from t_r where k='p')),'exception');
select public.orm_project_v1((select id from t_r where k='p'),'next',jsonb_build_object('comment','go','exception',current_date+30)); select pg_temp.who('risk'); select pg_temp.ok((public.orm_project_v1((select id from t_r where k='p'),'next')->>'moved')::int=1,'one risk handed over');
reset role; select pg_temp.ok((select il=4 and rl=4 and status='draft' from public.orm_risks where project_id is not null),'same rating in RCSA'); set local role authenticated; select pg_temp.who('maker'); select pg_temp.no(format($$select public.orm_project_v1(%L,'next','{"comment":"x"}')$$,(select id from t_r where k='p')),'one week before');

-- 8. Business risk: linked, not copied; frozen at approval
insert into t_r select 'b',(public.orm_business_v1(null,'create','{"title":"Cards","reason":"Yearly review","about":"a"}')->>'id')::uuid;
select public.orm_business_v1((select id from t_r where k='b'),'profile','{"Customers":"1","Products":"1","Channels":"1","Countries":"1","Yearly revenue":"1","Yearly transactions":"1","Main suppliers":"1","Critical services":"1","Data held":"1"}'); select pg_temp.no(format($$select public.orm_business_v1(%L,'next')$$,(select id from t_r where k='b')),'rules are not decided');
do $$ declare x jsonb; b uuid := (select id from t_r where k='b'); begin for x in select q from jsonb_array_elements(public.get_orm_workspace_v1()->'bras') y, jsonb_array_elements(y->'rules') q loop perform public.orm_business_v1(b,'rule',jsonb_build_object('name',x->>'name','applies',true,'why','y')); end loop;
  for x in select q from jsonb_array_elements(public.get_orm_workspace_v1()->'bras') y, jsonb_array_elements(y->'risks') q where q->>'state'='suggested' loop perform public.orm_business_v1(b,'reject',jsonb_build_object('id',x->>'id','why','y')); end loop; end $$;
select public.orm_business_v1((select id from t_r where k='b'),'link',jsonb_build_object('links',jsonb_build_array(jsonb_build_object('page','rcsa','id',(select id from t_r where k='r'),'cat','Fraud')))); select public.orm_business_v1((select id from t_r where k='b'),'risk',jsonb_build_object('cat','Strategic','risk',pg_temp.pr(2,3,false)));
select public.orm_business_v1((select id from t_r where k='b'),'next'); select pg_temp.who('hod'); select public.orm_business_v1((select id from t_r where k='b'),'next'); select pg_temp.who('risk'); select pg_temp.ok(public.orm_business_v1((select id from t_r where k='b'),'next')->>'status'='compliance','Compliance checks the rules');
select pg_temp.who('cm'); select public.orm_business_v1((select id from t_r where k='b'),'next'); select pg_temp.who('mgmt'); select pg_temp.no(format($$select public.orm_business_v1(%L,'next')$$,(select id from t_r where k='b')),'comment'); select public.orm_business_v1((select id from t_r where k='b'),'next','{"comment":"accepted"}');
reset role; update public.orm_risks set rl=1,ri=1 where id=(select id from t_r where k='r'); select pg_temp.ok((select frozen->0->'risk'->'res'='[4,4]'::jsonb and jsonb_array_length(frozen)=2 from public.orm_business where id=(select id from t_r where k='b')),'the approved version does not change'); set local role authenticated;
select pg_temp.who('maker'); select pg_temp.no(format($$select public.orm_business_v1(%L,'profile','{}')$$,(select id from t_r where k='b')),'being prepared'); select pg_temp.who('risk'); select public.orm_business_v1((select id from t_r where k='b'),'reassess','{"comment":"new event"}');
reset role; select pg_temp.ok((select count(*)>40 from public.audit_events where module_key='operational_risk'),'everything is in the audit log');
do $$ begin begin update public.workflow_decisions set comment='x' where entity_type like 'orm\_%'; exception when others then return; end; raise exception 'history can be changed'; end $$;
-- every role can open its page; nobody without the module can
set local role authenticated; select pg_temp.who(k), length(public.get_orm_workspace_v1()::text)>100 from t_ids where k in ('maker','hod','risk','mgmt','re','so','cm'); select pg_temp.who('admin'); select pg_temp.no('select public.get_orm_workspace_v1()','denied');
rollback;
