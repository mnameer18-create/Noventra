-- Shared base 065: registers (add, approve, check, change, remove), contract alerts, links between paragraphs and controls, AI suggestions, the switch.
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

select public.set_client_modules_v1(true,true);


create function pg_temp.rec(p_user uuid, p_id uuid) returns jsonb language sql as $$ select x from jsonb_array_elements(pg_temp.call(p_user,'public.get_registers_v1()')->'records') x where x->>'id'=p_id::text $$;
create function pg_temp.send(p_kind text, p_id uuid, p_action text, p jsonb, p_file text default 'null') returns text language sql as $$ select format('public.submit_register_v1(%L,%L,%L,%L::jsonb,%s)',p_kind,p_id,p_action,p,p_file) $$;
create function pg_temp.dec(p_user uuid, p_id uuid, p_decision text, p_comment text default null, p jsonb default '{}') returns text language sql as $$
  select format('public.decide_register_v1(%L,%L,%L,%L::jsonb)',(select id from public.register_requests where record_id=p_id and status in ('hod','check','returned')),p_decision,p_comment,p) $$;

do $$
declare mk uuid; hod uuid; mk2 uuid; hod2 uuid; cm uuid; hoc uuid; risk uuid; adm uuid; proc uuid; tech uuid; d date:=public.malaysia_today(); r jsonb; v1 uuid; v2 uuid; s1 uuid; c1 uuid; c2 uuid; x uuid; ops uuid:=(select id from public.business_units where code='OPS');
  sys jsonb; ven jsonb; con jsonb; doc uuid; cl uuid[]; k1 uuid; k2 uuid; req uuid; n int; f text;
begin
  mk:=pg_temp.usr('bu_maker','OPS'); hod:=pg_temp.usr('bu_head','OPS'); mk2:=pg_temp.usr('bu_maker','TECH'); hod2:=pg_temp.usr('bu_head','TECH'); cm:=pg_temp.usr('compliance_manager',null); hoc:=pg_temp.usr('head_compliance',null); risk:=pg_temp.usr('risk_officer',null); adm:=pg_temp.usr('admin',null); proc:=pg_temp.usr('procurement',null); tech:=pg_temp.usr('tech_risk',null);
  -- A. The switch is off until Noventra turns it on
  perform pg_temp.fails('A1 off for a new client',mk,'public.get_registers_v1()','does not permit'); perform pg_temp.fails('A2 links off',cm,'public.get_control_links_v1()','does not permit');
  perform pg_temp.want('A3 no page',(pg_temp.call(mk,'public.get_my_access_v1()')->'pages' ? 'registers')::text,'false');
  perform pg_temp.want('A4 no reminder setting',(select count(*)::text from jsonb_array_elements(pg_temp.call(cm,'public.get_automation_settings_v1()')->'settings') q where q->>'setting_key'='reminders.registers'),'0');
  perform pg_temp.want('A5 no role',(pg_temp.call(adm,'public.admin_list_users_v1()')->'roles' ? 'procurement')::text,'false');
  perform pg_temp.fails('A6 a client cannot switch it on',adm,'public.set_client_registers_v1(true)','permission denied');
  perform public.set_client_registers_v1(true);
  perform pg_temp.call(adm,$q$public.save_client_profile_v1('{"organisation_name":"Example","committees":["Board"],"disabled_modules":["registers"]}')$q$);
  perform pg_temp.want('A7 a client cannot switch it off either',public.permission_enabled('page:registers')::text,'true');
  perform pg_temp.want('A8 pages',(pg_temp.call(proc,'public.get_my_access_v1()')->>'pages'),'["registers"]');
  perform pg_temp.want('A9 roles',(pg_temp.call(adm,'public.admin_list_users_v1()')->'roles' ?& array['procurement','tech_risk','risk_officer'])::text,'true');
  perform pg_temp.fails('A10 admin has no registers',adm,'public.get_registers_v1()','does not permit');

  -- B. Vendor
  ven:=jsonb_build_object('name','CloudHost Asia','service','Hosting','owner',mk);
  perform pg_temp.fails('B1 compliance cannot add',cm,pg_temp.send('vendor',null,'new',ven),'does not permit');
  perform pg_temp.fails('B2 owner from another unit',mk,pg_temp.send('vendor',null,'new',ven||jsonb_build_object('owner',mk2)),'works in this Business Unit');
  perform pg_temp.fails('B3 no service',mk,pg_temp.send('vendor',null,'new',ven||'{"service":" "}'),'what the vendor does');
  r:=pg_temp.call(mk,pg_temp.send('vendor',null,'new',ven||jsonb_build_object('unit',(select id from public.business_units where code='TECH')))); v1:=(r->>'id')::uuid;
  perform pg_temp.want('B4 a unit adds only for itself',pg_temp.rec(mk,v1)->>'unit_id',ops::text); perform pg_temp.want('B5 other unit does not see it',(pg_temp.rec(mk2,v1) is null)::text,'true');
  perform pg_temp.want('B6 not in the register yet',(select count(*)::text from public.register_vendors),'0');
  perform pg_temp.fails('B7 maker cannot approve',mk,pg_temp.dec(mk,v1,'approved'),'cannot check your own'); perform pg_temp.fails('B8 other HOD',hod2,pg_temp.dec(hod2,v1,'approved'),'belongs to the HOD'); perform pg_temp.fails('B9 risk before HOD',risk,pg_temp.dec(risk,v1,'approved',null,'{"type":"none","reason":"x"}'),'belongs to the HOD');
  perform pg_temp.fails('B10 return needs words',hod,pg_temp.dec(hod,v1,'returned'),'comment is required'); perform pg_temp.call(hod,pg_temp.dec(hod,v1,'returned','Add the location'));
  perform pg_temp.want('B11 back with the unit',pg_temp.rec(mk,v1)->>'actions','["resend", "withdraw"]');
  perform pg_temp.call(mk,pg_temp.send('vendor',v1,'new',ven||'{"location":"Malaysia"}')); perform pg_temp.fails('B12 twice',mk,pg_temp.send('vendor',v1,'new',ven),'already waiting');
  perform pg_temp.call(hod,pg_temp.dec(hod,v1,'approved')); perform pg_temp.fails('B13 technology risk does not judge vendors',tech,pg_temp.dec(tech,v1,'approved',null,'{"type":"material","reason":"x"}'),'belongs to Risk');
  perform pg_temp.fails('B14 no kind',risk,pg_temp.dec(risk,v1,'approved',null,'{"reason":"x"}'),'what kind of vendor'); perform pg_temp.fails('B15 material without exit plan',risk,pg_temp.dec(risk,v1,'approved',null,'{"type":"material","reason":"x"}'),'exit plan');
  perform pg_temp.call(risk,pg_temp.dec(risk,v1,'returned','Write the exit plan')); perform pg_temp.call(mk,pg_temp.send('vendor',v1,'new',ven||'{"exit_plan":"Move to the second site"}')); perform pg_temp.call(hod,pg_temp.dec(hod,v1,'approved'));
  perform pg_temp.fails('B16 no reason',risk,pg_temp.dec(risk,v1,'approved',null,'{"type":"material"}'),'reason'); perform pg_temp.call(risk,pg_temp.dec(risk,v1,'approved',null,'{"type":"material","reason":"Runs payments"}'));
  perform pg_temp.want('B17 in the register',pg_temp.rec(cm,v1)->>'ref','VEN-'||lpad((select no::text from public.register_vendors where id=v1),3,'0')); perform pg_temp.want('B18 review in a year',pg_temp.rec(mk,v1)#>>'{d,next_review_on}',(d+interval '12 months')::date::text);
  perform pg_temp.fails('B19 same name',mk2,pg_temp.send('vendor',null,'new',jsonb_build_object('name','cloudhost asia','service','x','owner',mk2)),'already in the list');
  r:=pg_temp.call(proc,pg_temp.send('vendor',null,'new',jsonb_build_object('name','PayLink','service','Cards','owner',mk2,'unit',(select id from public.business_units where code='TECH')))); v2:=(r->>'id')::uuid;
  perform pg_temp.call(hod2,pg_temp.dec(hod2,v2,'approved')); perform pg_temp.call(risk,pg_temp.dec(risk,v2,'approved',null,'{"type":"none","reason":"Buys a licence"}')); perform pg_temp.want('B20 others every two years',(select next_review_on::text from public.register_vendors where id=v2),(d+interval '24 months')::date::text);

  -- C. System
  sys:=jsonb_build_object('name','Payment switch','purpose','E-wallet payments','owner',mk,'vendor',v1,'hosting','cloud','live_since',d-900,'support_ends',d+400,'recovery_hours','4');
  perform pg_temp.fails('C1 procurement adds no system',proc,pg_temp.send('system',null,'new',sys||jsonb_build_object('unit',ops)),'does not permit'); perform pg_temp.fails('C2 future date',mk,pg_temp.send('system',null,'new',sys||jsonb_build_object('live_since',d+1)),'future'); perform pg_temp.fails('C3 cloud without vendor',mk,pg_temp.send('system',null,'new',sys-'vendor'),'Choose the vendor'); perform pg_temp.fails('C4 hours',mk,pg_temp.send('system',null,'new',sys||'{"recovery_hours":"four"}'),'whole number');
  perform pg_temp.fails('C5 a wrong date',mk,pg_temp.send('system',null,'new',sys||'{"support_ends":"2027-02-31"}'),'valid date');
  r:=pg_temp.call(hod,pg_temp.send('system',null,'new',sys)); s1:=(r->>'id')::uuid; perform pg_temp.want('C6 HOD request goes to the second check',r->>'status','check');
  perform pg_temp.fails('C7 not decided',tech,pg_temp.dec(tech,s1,'approved'),'critical'); perform pg_temp.call(tech,pg_temp.dec(tech,s1,'approved',null,'{"critical":"yes","reason":"All payments"}')); perform pg_temp.want('C8 critical',pg_temp.rec(mk,s1)#>>'{d,critical}','true');
  perform pg_temp.fails('C9 a change needs words',mk,pg_temp.send('system',s1,'change',sys||'{"recovery_hours":"2"}'),'what changed'); perform pg_temp.fails('C10 other unit cannot change',mk2,pg_temp.send('system',s1,'change',sys||'{"note":"x"}'),'another Business Unit');
  perform pg_temp.call(mk,pg_temp.send('system',s1,'change',sys||'{"recovery_hours":"2","note":"New target"}')); perform pg_temp.want('C11 the approved one stays in force',(select recovery_hours::text from public.register_systems where id=s1),'4');
  perform pg_temp.call(hod,pg_temp.dec(hod,s1,'approved')); perform pg_temp.call(risk,pg_temp.dec(risk,s1,'approved',null,'{"critical":"yes","reason":"All payments"}')); perform pg_temp.want('C13 changed after both',(select recovery_hours::text from public.register_systems where id=s1),'2');
  perform pg_temp.fails('C14 vendor in use',mk,pg_temp.send('vendor',v1,'retire','{"note":"Not needed"}'),'still has a system');
  -- the second checker cannot be the HOD who approved: a person whose role changed in between
  perform pg_temp.call(mk,pg_temp.send('system',s1,'change',sys||'{"recovery_hours":"3","note":"Again"}')); perform pg_temp.call(hod,pg_temp.dec(hod,s1,'approved')); update public.user_roles set role='risk_officer',business_unit_id=null where user_id=hod;
  perform pg_temp.fails('C15 same person twice',hod,pg_temp.dec(hod,s1,'approved',null,'{"critical":"yes","reason":"x"}'),'cannot check your own'); perform pg_temp.want('C16 no button either',(pg_temp.rec(hod,s1)->'actions' ? 'check')::text,'false'); update public.user_roles set role='bu_head',business_unit_id=ops where user_id=hod;
  perform pg_temp.call(tech,pg_temp.dec(tech,s1,'returned','Why again?')); perform pg_temp.call(mk,'public.withdraw_register_v1('||quote_literal((select id from public.register_requests where record_id=s1 and status='returned'))||')'); perform pg_temp.want('C17 withdrawn',(pg_temp.rec(mk,s1)->'request')::text,'null');

  -- D. Contract
  con:=jsonb_build_object('title','Hosting 2026','vendor',v1,'owner',mk,'unit',ops,'starts_on',d-300,'ends_on',d+400,'value_rm','1,800,000');
  perform pg_temp.fails('D1 maker, while Procurement exists',mk,pg_temp.send('contract',null,'new',con,pg_temp.pdf(mk)),'does not permit'); perform pg_temp.fails('D2 no PDF',proc,pg_temp.send('contract',null,'new',con),'signed contract'); perform pg_temp.fails('D3 not a PDF',proc,pg_temp.send('contract',null,'new',con,pg_temp.pdf(proc,'docx','application/msword')),'Only PDF');
  perform pg_temp.fails('D4 ends before it starts',proc,pg_temp.send('contract',null,'new',con||jsonb_build_object('ends_on',d-301),pg_temp.pdf(proc)),'cannot end before'); perform pg_temp.fails('D5 already ended',proc,pg_temp.send('contract',null,'new',con||jsonb_build_object('ends_on',d-1),pg_temp.pdf(proc)),'already ended'); perform pg_temp.fails('D6 value',proc,pg_temp.send('contract',null,'new',con||'{"value_rm":"a lot"}',pg_temp.pdf(proc)),'amount in RM');
  f:=pg_temp.pdf(proc); r:=pg_temp.call(proc,pg_temp.send('contract',null,'new',con,f)); c1:=(r->>'id')::uuid; perform pg_temp.want('D7 the unit HOD must confirm',r->>'status','hod');
  perform pg_temp.fails('D8 procurement cannot confirm',proc,pg_temp.dec(proc,c1,'approved'),'cannot check your own'); perform pg_temp.call(hod,pg_temp.dec(hod,c1,'approved')); perform pg_temp.want('D9 value',(select value_rm::text from public.register_contracts where id=c1),'1800000.00');
  perform pg_temp.want('D10 9 months for a material vendor',pg_temp.rec(proc,c1)#>>'{d,alert_from}',(d+130)::text); perform pg_temp.want('D11 decide 30 days later',pg_temp.rec(proc,c1)#>>'{d,decide_by}',(d+160)::text);
  select storage_path into f from public.workflow_files where entity_id=c1; perform pg_temp.want('D12 the PDF opens for the unit, Risk and Procurement',(pg_temp.call(mk,'to_jsonb(public.can_read_evidence_file('||quote_literal(f)||'))')::text||pg_temp.call(risk,'to_jsonb(public.can_read_evidence_file('||quote_literal(f)||'))')::text||pg_temp.call(proc,'to_jsonb(public.can_read_evidence_file('||quote_literal(f)||'))')::text||pg_temp.call(mk2,'to_jsonb(public.can_read_evidence_file('||quote_literal(f)||'))')::text||pg_temp.call(adm,'to_jsonb(public.can_read_evidence_file('||quote_literal(f)||'))')::text),'truetruetruefalsefalse');
  -- a 6-month contract of another vendor
  r:=pg_temp.call(proc,pg_temp.send('contract',null,'new',jsonb_build_object('title','Card licence','vendor',v2,'owner',mk2,'unit',(select id from public.business_units where code='TECH'),'starts_on',d-10,'ends_on',d+400),pg_temp.pdf(proc))); x:=(r->>'id')::uuid; perform pg_temp.call(hod2,pg_temp.dec(hod2,x,'approved')); perform pg_temp.want('D13 6 months for others',pg_temp.rec(proc,x)#>>'{d,alert_from}',(d+220)::text);
  -- reminders: nothing before the alert, then the unit, HOD, Head of Compliance
  perform public.run_reminder_cycle_v1(d+129,true); perform pg_temp.want('D14 quiet before the alert',(select count(*)::text from public.reminders where entity_id=c1),'0');
  perform public.run_reminder_cycle_v1(d+130,true); perform pg_temp.want('D15 first reminder on the alert day',(select string_agg(entity_type||' '||status,',') from public.reminders where entity_id=c1),'register_contract sent');
  perform public.run_reminder_cycle_v1(d+161,true); perform pg_temp.want('D16 HOD when late',(select count(*)::text from public.reminders where entity_id=c1 and stage='hod_overdue' and status='sent'),'1');
  perform pg_temp.want('D17 the unit reads it',(select (count(*)>0)::text from jsonb_array_elements(pg_temp.call(mk,'public.get_phase3_7_workspace_v1()')#>'{reminders,queue}') q where q->>'entity_id'=c1::text and not (q->>'item_done')::boolean),'true');
  perform pg_temp.fails('D18 another unit cannot decide',mk2,format('public.plan_contract_v1(%L,''end'',''x'')',c1),'not found'); perform pg_temp.fails('D19 compliance cannot decide',cm,format('public.plan_contract_v1(%L,''end'',''x'')',c1),'Procurement decides'); perform pg_temp.fails('D20 note',mk,format('public.plan_contract_v1(%L,''renew'','''')',c1),'short note');
  perform pg_temp.call(mk,format('public.plan_contract_v1(%L,''renew'',''Asked for a quote'')',c1)); perform pg_temp.want('D21 no longer chased for a decision',(select due::text from public.reminder_subjects where id=c1),(d+400)::text);
  perform pg_temp.want('D22 the old reminder is done',(select bool_and((q->>'item_done')::boolean)::text from jsonb_array_elements(pg_temp.call(mk,'public.get_phase3_7_workspace_v1()')#>'{reminders,queue}') q where q->>'entity_id'=c1::text),'true');
  r:=pg_temp.call(proc,pg_temp.send('contract',null,'new',con||jsonb_build_object('title','Hosting 2028','starts_on',d+401,'ends_on',d+1100,'replaces',c1),pg_temp.pdf(proc))); c2:=(r->>'id')::uuid; perform pg_temp.want('D23 quiet while the new one waits',(select count(*)::text from public.reminder_subjects where id=c1),'0');
  perform pg_temp.call(hod,pg_temp.dec(hod,c2,'approved')); perform pg_temp.want('D24 replaced',(pg_temp.rec(mk,c1)#>>'{d,replaced_by}'),pg_temp.rec(mk,c2)->>'ref'); perform pg_temp.fails('D25 only one successor',proc,pg_temp.send('contract',null,'new',con||jsonb_build_object('title','Hosting B','replaces',c1),pg_temp.pdf(proc)),'already replaced');
  -- vendor review
  update public.register_vendors set next_review_on=d+30 where id=v2; perform public.run_reminder_cycle_v1(d,true); perform pg_temp.want('D26 vendor review reminder',(select count(*)::text from public.reminders where entity_id=v2 and entity_type='register_vendor' and status='sent'),'1');
  perform pg_temp.call(mk2,pg_temp.send('vendor',v2,'change',jsonb_build_object('name','PayLink','service','Cards','owner',mk2,'note','Reviewed, nothing changed'))); perform pg_temp.call(hod2,pg_temp.dec(hod2,v2,'approved')); perform pg_temp.call(risk,pg_temp.dec(risk,v2,'approved',null,'{"type":"outsourcing","reason":"Now runs the card desk"}')); perform pg_temp.want('D27 next review moves',(select next_review_on::text from public.register_vendors where id=v2),(d+interval '24 months')::date::text);
  -- without Procurement the unit records, the HOD confirms
  update public.user_roles set is_active=false where user_id=proc; r:=pg_temp.call(mk,pg_temp.send('contract',null,'new',con||'{"title":"Support"}',pg_temp.pdf(mk))); perform pg_temp.fails('D28 HOD does not record contracts',hod,pg_temp.send('contract',null,'new',con,pg_temp.pdf(hod)),'does not permit'); perform pg_temp.want('D29 with the HOD',r->>'status','hod'); update public.user_roles set is_active=true where user_id=proc;
  -- unit without a HOD: the Head of Compliance
  update public.user_roles set is_active=false where user_id=hod; perform pg_temp.call(hoc,pg_temp.dec(hoc,(r->>'id')::uuid,'approved')); update public.user_roles set is_active=true where user_id=hod;
  perform pg_temp.fails('D30 a unit with records stays',adm,format('public.save_business_unit_v1(%L,''OPS'',''Operations'',null,false)',ops),'%');

  -- E. Links
  insert into public.regulatory_documents(title,document_code,source_org,status) values ('Risk Management in Technology','BNM-RMIT','BNM','active') returning id into doc;
  for n in 1..4 loop insert into public.regulatory_clauses(document_id,clause_number,requirement_text,classification,review_status,applicability_status,page_start) values (doc,'10.'||n,(array['A financial institution must review user access rights at least every quarter and remove access of leavers.','A financial institution must encrypt customer data in transit and at rest.','A financial institution must hold board training every year.','This paragraph is not confirmed yet.'])[n],'S',case when n=4 then 'ai_extracted' else 'confirmed' end,case when n=4 then 'pending_review' else 'applicable' end,n) returning id into x; cl:=cl||x; end loop;
  perform pg_temp.fails('E1 a unit has no links page',mk,'public.get_control_links_v1()','does not permit'); perform pg_temp.fails('E2 no controls yet',cm,format('public.suggest_control_links_v1(%L)',doc),'Add a control first') where not exists (select 1 from public.compliance_controls where status='active');
  perform pg_temp.fails('E3 control needs a unit',cm,$q$public.save_control_v1(null,'{"title":"X","text":"y","type":"preventive","frequency":"quarterly"}')$q$,'Business Unit');
  k1:=(pg_temp.call(cm,format('public.save_control_v1(null,%L::jsonb)',jsonb_build_object('title','Quarterly user access review','text','The HOD reviews all user access rights every quarter and removes leavers','type','detective','frequency','quarterly','unit',ops)))->>'id')::uuid; k2:=(pg_temp.call(cm,format('public.save_control_v1(null,%L::jsonb)',jsonb_build_object('title','Encryption of customer data','text','Customer data is encrypted in transit and at rest','type','preventive','frequency','continuous','unit',ops)))->>'id')::uuid;
  r:=pg_temp.call(cm,format('public.suggest_control_links_v1(%L)',doc)); perform pg_temp.want('E4 two of three get a suggestion',r->>'paragraphs','2');
  r:=pg_temp.call(cm,format('public.get_control_links_v1(%L)',doc)); perform pg_temp.want('E5 counted',(select (q-'id'-'title'-'code')::text from jsonb_array_elements(r->'documents') q where q->>'id'=doc::text),'{"none": 1, "total": 3, "linked": 0, "partly": 0, "waiting": 1, "suggested": 2}'); perform pg_temp.want('E6 right control first',r#>>'{clauses,0,links,0,control_id}',k1::text);
  perform pg_temp.want('E7 a suggestion never counts as a link',(select count(*)::text from public.regulatory_control_mappings where regulatory_clause_id=any(cl) and mapping_status='confirmed'),'0');
  perform pg_temp.fails('E8 needs a reason',cm,format('public.decide_control_link_v1(%L,%L,''confirmed'',''primary'',null)',cl[1],k1),'how the control covers'); perform pg_temp.call(cm,format('public.decide_control_link_v1(%L,%L,''confirmed'',''primary'',''Same check, same period'')',cl[1],k1)); perform pg_temp.want('E9 linked',public.link_state(cl[1]),'linked');
  perform pg_temp.fails('E10 not confirmed in the Library',cm,format('public.decide_control_link_v1(%L,%L,''confirmed'',''primary'',''x'')',cl[4],k1),'Library first'); perform pg_temp.call(cm,format('public.decide_control_link_v1(%L,%L,''rejected'')',cl[2],k2)); perform pg_temp.call(cm,format('public.suggest_control_links_v1(%L)',doc)); perform pg_temp.want('E11 a refused pair stays away',public.link_state(cl[2]),'none');
  perform pg_temp.fails('E12 removing needs a reason',cm,format('public.decide_control_link_v1(%L,%L,''rejected'')',cl[1],k1),'why the link is removed');
  -- AI
  update public.automation_setting_catalog set default_value=default_value||'{"ai_enabled":true}' where setting_key='ai.service'; delete from public.automation_settings where setting_key='ai.service';
  perform pg_temp.fails('E13 a unit cannot ask',mk,format('public.ai_begin_v1(''link_suggest'',%L::jsonb)',jsonb_build_object('id',doc)),'does not permit');
  r:=pg_temp.call(cm,format('public.ai_begin_v1(''link_suggest'',%L::jsonb)',jsonb_build_object('id',doc))); req:=(r->>'request_id')::uuid;
  perform pg_temp.want('E14 the AI reads the two open paragraphs and the controls',(select string_agg((q->>'ref')||(q->>'kind'),',' order by o) from jsonb_array_elements(r->'sources') with ordinality z(q,o)),'S1clause,S2clause,S3control,S4control');
  perform pg_temp.fails('E15 not before the AI is done',cm,format('public.save_ai_links_v1(%L)',req),'not found');
  -- It covers S1 with S4 (which a person refused before), and finds nothing for S2. S9 does not exist.
  perform public.ai_finish_v1(req,true,'{"items":[{"refs":["S1","S4","S9"],"fit":"all","why":"Both speak about encryption","missing_control":""},{"refs":["S2"],"fit":"none","why":"No control is about training","missing_control":"Yearly board training"}]}','test',1,1,0,null);
  perform pg_temp.fails('E16 another person cannot save it',hoc,format('public.save_ai_links_v1(%L)',req),'not found'); r:=pg_temp.call(cm,format('public.save_ai_links_v1(%L)',req));
  perform pg_temp.want('E17 a refused pair is not brought back by the AI',(select mapping_status from public.regulatory_control_mappings where regulatory_clause_id=cl[2] and control_id=k2),'rejected');
  perform pg_temp.want('E18 missing control is noted',(select suggested_control from public.control_link_notes where clause_id=cl[3]),'Yearly board training'); perform pg_temp.want('E19 nothing linked by the AI',(select count(*)::text from public.regulatory_control_mappings where regulatory_clause_id=any(cl) and mapping_status='confirmed'),'1');
  perform pg_temp.fails('E20 all read',cm,format('public.ai_begin_v1(''link_suggest'',%L::jsonb)',jsonb_build_object('id',doc)),'already read');
  -- A new control: asked again, and this time suggested
  x:=(pg_temp.call(cm,format('public.save_control_v1(null,%L::jsonb)',jsonb_build_object('title','Board training','text','Yearly plan','type','directive','frequency','annual','unit',ops)))->>'id')::uuid;
  r:=pg_temp.call(cm,format('public.ai_begin_v1(''link_suggest'',%L::jsonb)',jsonb_build_object('id',doc))); req:=(r->>'request_id')::uuid; perform public.ai_finish_v1(req,true,jsonb_build_object('items',jsonb_build_array(jsonb_build_object('refs',jsonb_build_array('S2',(select q->>'ref' from jsonb_array_elements(r->'sources') q where q->>'id'=x::text)),'fit','all','why','Same yearly training','missing_control',''))),'test',1,1,0,null);
  perform pg_temp.call(cm,format('public.save_ai_links_v1(%L)',req)); perform pg_temp.want('E21 suggested',public.link_state(cl[3]),'suggested'); perform pg_temp.call(cm,format('public.decide_control_link_v1(%L,%L,''confirmed'',''supporting'')',cl[3],x)); perform pg_temp.want('E22 a part only',public.link_state(cl[3]),'partly');
  perform pg_temp.fails('E23 reason to retire',cm,format('public.retire_control_v1(%L,'''')',x),'reason'); perform pg_temp.want('E24 tells what is open again',pg_temp.call(cm,format('public.retire_control_v1(%L,''Stopped'')',x))->>'note','1 paragraph may need another control'); perform pg_temp.want('E25 open again',public.link_state(cl[3]),'none');

  -- F. Nothing can be reached around the functions, and everything is in the audit log
  for f in select unnest(array['register_vendors','register_systems','register_contracts','register_requests','control_link_notes','reminder_subjects']) loop
    if has_table_privilege('authenticated','public.'||f,'select') or has_table_privilege('anon','public.'||f,'select') then raise exception 'F1 % is open',f; end if; end loop;
  perform pg_temp.want('F2 helpers are closed',(select count(*)::text from unnest(array['apply_register_request(public.register_requests,jsonb)','register_clean(text,uuid,uuid,jsonb)','ai_sources_links(uuid)','set_client_registers_v1(boolean)']) q where has_function_privilege('authenticated',('public.'||q)::regprocedure,'execute')),'0');
  perform pg_temp.want('F3 audit names',public.audit_item_name('register_system',s1::text),(select 'SYS-'||lpad(no::text,3,'0')||' Payment switch' from public.register_systems where id=s1)); perform pg_temp.want('F4 audit module',(select string_agg(distinct module_key,',') from public.audit_events where entity_type like 'register\_%'),'registers');
  perform pg_temp.want('F5 set-up list',(select q->>'ok' from jsonb_array_elements(pg_temp.call(adm,'public.get_client_setup_v1()')->'checks') q where q->>'key'='registers'),'true');
  -- Supabase refuses an update or delete without a condition from the browser. The local database does not, so the text is checked.
  perform pg_temp.want('F8 no change without a condition',(select string_agg(distinct p.proname,', ') from pg_proc p, regexp_matches(p.prosrc,'((?:update|delete from)\s+public\.\w+[^;]*);','gi') m where p.pronamespace='public'::regnamespace and m[1] !~* '\mwhere\M'),null);
  -- Switched off: everything closes, no reminders
  perform public.set_client_registers_v1(false); perform pg_temp.fails('F6 off again',mk,'public.get_registers_v1()','does not permit'); perform pg_temp.want('F7 no reminders',(select count(*)::text from public.reminder_subjects where entity_type like 'register\_%'),'0');
end $$;
rollback;
