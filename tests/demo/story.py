"""The demo story: a made-up company with a complete year. Every document, person and record here is invented.
usage: story.py <today> > demo.sql"""
import json,sys,uuid,datetime as dt
T=dt.date.fromisoformat(sys.argv[1]); NS=uuid.UUID('7d0e0000-0000-4000-8000-000000000000')
U=lambda *k:str(uuid.uuid5(NS,'/'.join(map(str,k)))); D=lambda n:(T+dt.timedelta(days=n)).isoformat(); at=lambda n,h=10,m=0:f"{D(n)} {h:02d}:{m:02d}+08"
out=[]
def q(v):
    if v is None: return 'null'
    if isinstance(v,bool): return 'true' if v else 'false'
    if isinstance(v,(int,float)): return str(v)
    if isinstance(v,(dict,)): return "'"+json.dumps(v).replace("'","''")+"'::jsonb"
    if isinstance(v,list): return 'array['+','.join(q(x) for x in v)+']::text[]'
    if isinstance(v,tuple): return v[0]
    return "'"+str(v).replace("'","''")+"'"
def ins(t,**k): out.append(f"insert into public.{t}({','.join(k)}) values({','.join(q(v) for v in k.values())});")
P={'admin':(1,'Farid Rahman'),'hoc':(2,'Salmah Idris'),'mgr':(3,'Aisyah Karim'),'exec':(4,'Daniel Wong'),'hops':(5,'Ravi Kumar'),'mops':(6,'Nurul Huda'),'exec2':(8,'Priya Nair'),'htech':(9,'Jason Lim'),'mtech':(10,'Tan Mei Ling'),'hcc':(12,'Hafiz Osman'),'mcc':(13,'Siti Zainal')}
I={k:'00000000-0000-0000-0000-0000000000%02d'%v[0] for k,v in P.items()}
BU={'OPS':('hops','mops'),'TECH':('htech','mtech'),'CC':('hcc','mcc')}
bu=lambda c:(f"(select id from public.business_units where code='{c}')",)
ROLE={'hops':'bu_head','htech':'bu_head','hcc':'bu_head','mops':'bu_maker','mtech':'bu_maker','mcc':'bu_maker','mgr':'compliance_manager','hoc':'head_compliance','exec':'compliance_executive','exec2':'compliance_executive'}
out.append("insert into auth.users(id,email) values ('%s','hcc@example.test'),('%s','mcc@example.test');"%(I['hcc'],I['mcc']))
out.append("insert into public.user_roles(user_id,role,business_unit_id) values ('%s','bu_head',(select id from public.business_units where code='CC')),('%s','bu_maker',(select id from public.business_units where code='CC'));"%(I['hcc'],I['mcc']))
for k,(n,name) in P.items(): out.append(f"update public.user_roles set display_name={q(name)} where user_id='{I[k]}';")
for c,o in [('OPS','Chief Operating Officer'),('TECH','Chief Technology Officer'),('CC','Chief Customer Officer'),('COMP','Chief Compliance Officer')]: out.append(f"update public.business_units set accountable_officer='{o}' where code='{c}';")
out.append("update public.client_profile set organisation_name='Sample Payments Berhad',short_name='Sample Payments',institution_type='emoney_issuer',regulators='{Sample Regulator}',committees='{Board,MARCC}';")
def trail(e,i,step,dec,who,n,com=None,**m): out.append(f"insert into public.workflow_decisions(entity_type,entity_id,step,decision,comment,actor_user_id,actor_role,metadata,decided_at) values({q(e)},'{i}',{q(step)},{q(dec)},{q(com)},'{I[who]}',{q(ROLE[who])},{q(m)},{q(at(n,9+len(out)%8,(len(out)*7)%60))});")
def wfile(e,i,unit,name,who,n):
    f=U('file',e,i,name); path=f'evidence/{f}.pdf'; ins('workflow_files',id=f,entity_type=e,entity_id=i,business_unit_id=bu(unit),storage_path=path,file_name=name,size_bytes=180000+len(name)*9731,uploaded_by=I[who],created_at=at(n)); return f,path
def remind(e,i,due,lvl,unit):
    for s,role,k in [('hod_overdue','bu_head',1),('hoc_overdue','head_compliance',2)]:
        if k<=lvl: ins('reminders',entity_type=e,entity_id=i,reminder_type='escalation',channel='in_app',scheduled_for=at(due+(1 if k==1 else 15),9),status='sent',sent_at=at(due+(1 if k==1 else 15),9),escalation_level=k,recipient_type='role',recipient_role=role,recipient_business_unit_id=bu(unit) if k==1 else None,stage=s,due_date=D(due),as_of_date=D(due+(1 if k==1 else 15)),dedupe_key=f'demo-{i}-{s}')
# --- documents: (number, S/G/-, text, result, control or gap)   c compliant, p partly, n not, x not applicable, r fixed, - not assessed
DOC={'TR':('Sample Policy Document on Technology Risk','SAMPLE-TR-01','TECH','Technology Risk Assessment 2026',-190,[
('1.1','','This policy document sets out the requirements for managing technology risk.','x',''),
('2.1','S','The board must approve the technology risk appetite at least once a year.','c','Approved by the board every January.'),
('2.2','S','An institution must appoint a chief information security officer who is independent from technology operations.','c','The CISO reports to the Chief Risk Officer.'),
('2.3','S','The technology risk framework must be reviewed at least once every three years.','c','Reviewed every two years.'),
('3.1','S','An institution must keep an inventory of all technology assets.','c','The asset register is updated every week.'),
('3.2','S','An institution must replace systems that are no longer supported by the manufacturer.','p','Two card terminal systems still run on software without support.'),
('3.3','G','An institution should use automated tools to find new assets on its network.','c','A network scan runs every night.'),
('4.1','S','Access to critical systems must use at least two authentication factors.','r','Sales partners signed in with a password only.'),
('4.2','S','Access rights must be reviewed at least every six months.','c','Reviewed every quarter by the system owners.'),
('4.3','S','Access of a person who leaves must be removed within one working day.','n','Access is removed within five working days.'),
('5.1','S','Critical security patches must be installed within 14 days.','c','Installed within ten days.'),
('5.2','S','Internet-facing systems must be tested by an independent party every year.','p','The yearly test is done by the company\'s own team, not by an independent party.'),
('5.3','S','Security events must be monitored 24 hours a day.','n','Alerts are checked on working days only.'),
('6.1','S','Data of critical systems must be backed up every day and stored at another location.','c','Copied every night to the second data centre.'),
('6.2','S','Recovery plans must be tested at least once a year.','r','The plan for the wallet platform was not tested in 2025.'),
('6.3','S','Total unplanned downtime of a critical system must not exceed four hours in 12 months.','c','2 hours 10 minutes in the last 12 months.'),
('6.4','G','An institution should test the recovery of all critical systems together.','p','Systems are tested one by one.'),
('7.1','S','A cyber incident must be reported to the regulator within 24 hours.','c','The Head of Compliance reports within the same day.'),
('7.2','S','The cause of each major incident must be recorded.','c','Recorded in the incident register.'),
('8.1','S','Changes to live systems must be approved and tested.','c','Approved by the change board after a test.'),
('8.2','S','Each change must have a plan to go back to the earlier version.','c','Part of the change form.'),
('9.1','S','All staff must complete security training every year.','c','99% completed in 2026.'),
('9.2','G','An institution should run a phishing exercise every quarter.','-',''),
('9.3','S','Members of the board must receive technology risk training every year.','-','')]),
'CP':('Sample Policy Document on Customer Protection','SAMPLE-CP-02','CC','Customer Protection Assessment 2026',-150,[
('1.1','','This policy document applies to all institutions that offer payment services.','x',''),
('2.1','S','Fees must be shown to the customer before a payment is confirmed.','c','Shown on the confirmation page of the app.'),
('2.2','S','Changes to fees must be announced at least 21 days before they apply.','c','Announced 30 days before, by e-mail and in the app.'),
('2.3','G','Terms and conditions should be written in plain language.','c','Reviewed for plain language in March 2026.'),
('3.1','S','A complaint must be answered within 14 days.','r','Complaints with an investigation took up to 30 days.'),
('3.2','S','A customer must be able to complain by phone and online.','c','Phone, e-mail and app.'),
('3.3','S','Complaint figures must be reported to the board every quarter.','p','Reported twice a year.'),
('4.1','S','A customer must be able to block an account at any time of the day.','c','Block button in the app, and a 24-hour phone line.'),
('4.2','S','A refund for an unauthorised payment must be made within five working days.','n','Refunds take up to ten working days.'),
('4.3','S','A customer must receive a message for each payment.','c','Message in the app for each payment.'),
('5.1','S','Customer data may be used only for the purpose that the customer agreed to.','c','Consent is recorded for each purpose.'),
('5.2','S','Customers affected by a data breach must be informed without delay.','c','Within 12 hours.'),
('5.3','S','Customer data must be deleted seven years after the account is closed.','p','Deletion is done by hand and was late for some accounts.'),
('6.1','G','An institution should offer help for customers with a disability.','p','The app does not work well with a screen reader.'),
('6.2','S','Staff who serve customers must be trained once a year.','c','Training completed in June 2026.'),
('6.3','G','An institution should measure customer satisfaction every year.','-','')]),
'OS':('Sample Policy Document on Outsourcing','SAMPLE-OS-03','OPS','Outsourcing Assessment 2026',-110,[
('1.1','','Terms used in this policy document have the meaning given in the appendix.','x',''),
('2.1','S','An institution must keep a register of all outsourcing arrangements.','c','Kept by Procurement, updated with each contract.'),
('2.2','S','The financial position of a provider must be checked before appointment.','c','Accounts of the last three years are checked.'),
('2.3','S','The security of a provider must be checked before appointment.','c','Checked by Information Security.'),
('3.1','S','Contracts must give the regulator the right to inspect the provider.','p','Four older contracts do not name the regulator.'),
('3.2','S','Contracts must describe the service levels.','c','Part of the standard contract.'),
('3.3','S','A provider may use a subcontractor only with written approval.','r','Approval was given by phone.'),
('4.1','S','Critical providers must be assessed at least once a year.','r','Critical providers were assessed every two years.'),
('4.2','S','There must be an exit plan for each critical provider.','n','No exit plan for two critical providers.'),
('4.3','G','An institution should visit critical providers every year.','p','Three of five were visited in 2026.'),
('5.1','S','Outsourcing risks must be reported to the board every year.','c','Reported in the December board pack.'),
('5.2','S','Customer data held by a provider must be encrypted.','c','Required by the contract and checked every year.'),
('5.3','S','A provider must report an incident within two hours.','r','Contracts allowed 24 hours.'),
('6.1','G','An institution should have a second provider for critical services.','-','')])}
A={} ; F={}
for k,(title,code,unit,ga,start,cl) in DOC.items():
    d=U('doc',k); ins('regulatory_documents',id=d,title=title,source_org='Sample Regulator',document_code=code,version_label='2026',document_type='policy_document',publication_date=D(start-120),effective_date=D(start-60),effective_date_status='confirmed',effective_date_confirmed_by=I['mgr'],effective_date_confirmed_at=at(start-30),status='active',ingestion_status='approved',applicability_status='applicable',created_at=at(start-40),reviewed_by=I['mgr'],reviewed_at=at(start-28))
    g=U('ga',k); ins('gap_assessments',id=g,title=ga,regulatory_document_id=d,status='in_progress',business_unit={'TECH':'Technology','CC':'Customer Care','OPS':'Operations'}[unit],business_unit_id=bu(unit),due_date=D(start+90),created_by=I['exec'],created_at=at(start),metadata={'manual':True})
    for n,(no,cls,text,res,note) in enumerate(cl):
        c=U('cl',k,no); ins('regulatory_clauses',id=c,document_id=d,clause_number=no,section_title='Part '+no.split('.')[0],requirement_text=text,classification=cls or 'unclassified',applicability_status='applicable',review_status='confirmed',reviewed_by=I['mgr'],reviewed_at=at(start-28),page_start=3+n//4,extraction_confidence=1,created_at=at(start-40))
        o={'c':'compliant','p':'partially_compliant','n':'non_compliant','x':'not_applicable','r':'partially_compliant','-':'not_assessed'}[res]; f=U('f',k,no); F[k+no]=f
        ins('gap_assessment_findings',id=f,assessment_id=g,regulatory_clause_id=c,outcome=o,status={'-':'to_assess','r':'remediated'}.get(res,'confirmed'),finding_summary=None if res in '-cx' else note.rstrip('.'),gap_description=note if res in 'pnr' else None,existing_control=note if res=='c' else None,assessor_outcome=None if res=='-' else o,assessed_by=None if res=='-' else I['exec'],assessed_at=None if res=='-' else at(start+6+n//3),reviewed_by=None if res=='-' else I['mgr'],reviewed_at=None if res=='-' else at(start+10+n//3),created_at=at(start))
def action(ref,title,desc,sev,due,opened,stage,unit,lvl=0,revised=None,closed=None,cet=False,note=None,file=None,comment=None):
    a=U('a',ref); A[ref]=a; h,m=BU[unit]; done=closed is not None
    ins('remediation_actions',id=a,finding_id=F[ref],action_title=title,action_description=desc,severity=sev,priority=sev,due_date=D(due),revised_due_date=D(revised) if revised else None,status='closed' if done else {'open':'open','returned':'returned','hod':'in_progress','compliance':'in_progress'}[stage],owner_business_unit={'TECH':'Technology','CC':'Customer Care','OPS':'Operations'}[unit],owner_business_unit_id=bu(unit),created_by=I['mgr'],created_at=at(opened),closed_at=at(closed) if done else None,validated_by=I['mgr'] if done else None,validated_at=at(closed) if done else None,completion_percent=100 if done else 0)
    if stage!='open':
        s0=(closed-6) if done else -5; fid,path=wfile('remediation_action',a,unit,file or 'Evidence.pdf',m,s0); e=U('e',ref); s=U('s',ref)
        ins('evidence_items',id=e,action_id=a,finding_id=F[ref],evidence_type='document',title=file or 'Evidence',file_name=file or 'Evidence.pdf',storage_path=path,uploaded_by=I[m],review_status='approved' if done else 'rejected' if stage=='returned' else 'pending_review',reviewed_by=I['mgr'] if done or stage=='returned' else None,reviewed_at=at(closed) if done else at(-2) if stage=='returned' else None,submitted_at=at(s0),created_at=at(s0))
        ins('remediation_submissions',id=s,action_id=a,round_no=1,response_type='remediated',note=note or 'The change is done. Please see the attached document.',file_id=fid,evidence_id=e,stage='verified_cet' if cet else 'verified' if done else {'hod':'hod_review','compliance':'compliance_review','returned':'rejected'}[stage],submitted_by=I[m],submitted_at=at(s0),completed_at=at(closed) if done else at(-2) if stage=='returned' else None)
        trail('remediation_submission',s,'bu','submitted',m,s0,note or 'The change is done. Please see the attached document.',action_id=a)
        if done or stage in('compliance','returned'): trail('remediation_submission',s,'hod','approved',h,s0+2,'Checked. The document is complete.',action_id=a)
        if done: trail('remediation_submission',s,'compliance','verified_cet' if cet else 'verified','mgr',closed,comment or 'The gap is closed.',action_id=a)
        if stage=='returned': trail('remediation_submission',s,'compliance','rejected','mgr',-2,comment,action_id=a)
    if not done and lvl: remind('remediation_action',a,revised or due,lvl,unit)
    return a
action('TR3.2','Replace unsupported terminal software','Move the two remaining terminal systems to a supported version.','medium',45,-160,'open','TECH')
action('TR4.3','Remove leaver access within one working day','Change the leaver process so that Human Resources informs Technology on the last day of work, and remove access the same day.','critical',18,-160,'compliance','TECH',note='The leaver form now starts the removal on the last day. Three test cases are attached.',file='Leaver process and test cases.pdf')
action('TR5.2','Appoint an independent party for the yearly penetration test','Select an independent company and plan the test for the first quarter.','high',-9,-158,'open','TECH',lvl=1)
action('TR5.3','Monitor security alerts 24 hours a day','Extend monitoring to nights and weekends, with our own team or with a provider.','high',-26,-158,'open','TECH',lvl=2)
action('TR6.4','Test the recovery of all critical systems together','Plan one joint exercise.','low',75,-157,'open','TECH')
action('TR4.1','Two factors for sales partners','Add a one-time code to the partner sign-in.','high',-70,-156,'done','TECH',closed=-82,cet=True,file='Partner sign-in change report.pdf',comment='Verified on the partner portal. Tested every quarter from now on.')
action('TR6.2','Test the recovery plan of the wallet platform','Run the yearly exercise and record the result.','high',-60,-156,'done','TECH',closed=-66,cet=True,file='Wallet recovery exercise report.pdf',comment='The exercise met the target time. Tested every half year.')
action('CP3.3','Report complaint figures to the board every quarter','Add a page to the quarterly board pack.','medium',12,-118,'hod','CC',note='The new page is ready for the January board pack.',file='Board pack page on complaints.pdf')
action('CP4.2','Refund unauthorised payments within five working days','Shorten the investigation and pay within five working days.','high',-16,-118,'returned','CC',lvl=2,file='Refund process v2.pdf',comment='The process still allows seven working days for card payments. Please change this part.')
action('CP5.3','Delete customer data automatically after seven years','Replace the work by hand with a monthly job.','medium',40,-117,'open','CC')
action('CP6.1','Make the app work with a screen reader','Correct the 14 pages found in the review.','low',90,-117,'open','CC')
action('CP3.1','Answer complaints within 14 days','Give each complaint a deadline and an owner.','high',-40,-116,'done','CC',closed=-48,cet=True,file='Complaint process and figures.pdf',comment='All complaints in October were answered in time.')
action('OS3.1','Add the regulator\'s right to inspect to four contracts','Sign an addendum with four providers.','medium',25,-78,'open','OPS')
action('OS4.2','Write exit plans for two critical providers','Describe how each service moves to another provider or back to the company.','high',9,-78,'compliance','OPS',note='Both exit plans are approved by the provider managers.',file='Exit plans 2026.pdf')
action('OS4.3','Visit all critical providers in 2027','Plan the visits for all five providers.','low',60,-77,'open','OPS')
action('OS3.3','Written approval for subcontractors','Change the contract template and the approval form.','medium',-30,-76,'done','OPS',closed=-37,file='Subcontractor approval form.pdf')
action('OS4.1','Assess critical providers every year','Change the plan from every two years to every year.','high',-25,-76,'done','OPS',closed=-31,cet=True,file='Provider assessment plan.pdf',comment='The plan covers all five providers. Tested every quarter.')
action('OS5.3','Report provider incidents within two hours','Change the contracts and test the phone chain.','medium',-20,-75,'done','OPS',closed=-24,cet=True,file='Incident clause and call test.pdf',comment='Verified. Tested every month.')
def ext(ref,old,new,why,req,status,unit,stage='done',dec=None):
    x=U('x',ref,req); h,m=BU[unit]; ins('remediation_date_extensions',id=x,action_id=A[ref],current_due_date=D(old),requested_due_date=D(new),reason=why,status=status,stage=stage,requested_by=I[m],requested_at=at(req),reviewed_by=I['hoc'] if dec else None,reviewed_at=at(dec) if dec else None,past_effective_date=True,pd_effective_date=D(-250))
    trail('remediation_extension',x,'bu','requested',m,req,why,action_id=A[ref])
    if stage in('compliance','head_compliance','done'): trail('remediation_extension',x,'hod','approved',h,req+1,None,action_id=A[ref])
    if stage in('head_compliance','done'): trail('remediation_extension',x,'compliance','approved','mgr',req+2,None,action_id=A[ref])
    if stage=='done': trail('remediation_extension',x,'head_compliance',status,'hoc',dec,None,action_id=A[ref])
ext('TR3.2',10,45,'The manufacturer delivers the new version in February.',-20,'approved','TECH',dec=-16)
ext('CP5.3',5,40,'The monthly job needs a change by the system provider.',-12,'approved','CC',dec=-8)
ext('OS3.1',25,60,'Two providers asked for more time to read the addendum.',-4,'pending','OPS',stage='head_compliance')
ext('TR6.4',20,75,'The joint exercise is planned with the yearly shutdown.',-100,'approved','TECH',dec=-96)
ext('CP6.1',30,90,'The review found more pages than expected.',-98,'approved','CC',dec=-95)
ext('TR4.1',-90,-70,'The provider of the one-time codes changed.',-135,'approved','TECH',dec=-131)
# --- control tests: (key, title, finding, unit, frequency, [(days ago decided, P/F)], next due, state)
STEP={'monthly':30,'quarterly':91,'half_yearly':182,'yearly':365}
def cet(key,title,ref,unit,freq,results,nxt,state='due',src=None):
    s=U('cs',key); h,m=BU[unit]; first=results[0][0]-12 if results else nxt-10
    ins('cet_schedules',id=s,control_title=title,finding_id=F[ref],regulatory_clause_id=U('cl',ref[:2],ref[2:]),source_action_id=A.get(ref) if src else None,business_unit_id=bu(unit),anchor_date=D(first),frequency=freq,status='active',created_by=I['mgr'],created_at=at(first-20))
    trail('cet_schedule',s,'compliance','scheduled','mgr',first-20,None,frequency=freq); no=0
    for n,r in results:
        no+=1; t=U('t',key,no); fid,_=wfile('cet_test',t,unit,f'Test evidence {D(n)[:7]}.pdf',m,n-3)
        txt='The sample shows that the control worked.' if r=='P' else FAIL[key]
        ins('cet_tests',id=t,schedule_id=s,test_no=no,kind='cycle',due_date=D(n),status='passed' if r=='P' else 'failed',note='Evidence for the period.',file_id=fid,submitted_by=I[m],submitted_at=at(n-3),reviewed_by=I['mgr'],reviewed_at=at(n),review_comment=txt,created_at=at(n-25))
        trail('cet_test',t,'bu','submitted',m,n-3,'Evidence for the period.',schedule_id=s); trail('cet_test',t,'compliance','passed' if r=='P' else 'failed','mgr',n,txt,schedule_id=s)
    no+=1; t=U('t',key,no); sub=state=='submitted'
    fid=wfile('cet_test',t,unit,'Test evidence December.pdf',m,-2)[0] if sub else None
    ins('cet_tests',id=t,schedule_id=s,test_no=no,kind='retest' if state=='retest' else 'cycle',due_date=D(nxt),status='submitted' if sub else 'due',note='Evidence for December.' if sub else None,file_id=fid,submitted_by=I[m] if sub else None,submitted_at=at(-2) if sub else None,created_at=at(-25))
    if sub: trail('cet_test',t,'bu','submitted',m,-2,'Evidence for December.',schedule_id=s)
    if state=='overdue': remind('cet_test',t,nxt,1,unit)
    return s
FAIL={'patch':'Two of 25 servers were patched after 21 days.','access':'One system owner did not confirm the list.','refund':'','block':'The phone line was not answered in two of ten test calls.','train':''}
S1=cet('access','Access rights are reviewed every quarter','TR4.2','TECH','quarterly',[(-330,'P'),(-240,'P'),(-150,'F'),(-60,'P')],30)
S2=cet('patch','Critical patches are installed within 14 days','TR5.1','TECH','monthly',[(-345,'P'),(-315,'P'),(-284,'P'),(-253,'P'),(-222,'P'),(-192,'F'),(-161,'P'),(-131,'P'),(-100,'P'),(-70,'P'),(-39,'P'),(-9,'F')],14,'retest')
cet('backup','Backups can be restored','TR6.1','TECH','quarterly',[(-305,'P'),(-212,'P'),(-121,'P'),(-30,'P')],3)
cet('mfa','Sales partners sign in with two factors','TR4.1','TECH','quarterly',[],-4,'overdue',src=True)
cet('dr','The wallet platform can be recovered in time','TR6.2','TECH','half_yearly',[],110,src=True)
cet('fees','Fees are shown before a payment','CP2.1','CC','quarterly',[(-280,'P'),(-190,'P'),(-98,'P'),(-12,'P')],80)
S3=cet('block','Customers can block an account at any time','CP4.1','CC','monthly',[(-250,'P'),(-219,'P'),(-189,'P'),(-158,'P'),(-128,'P'),(-97,'P'),(-66,'P'),(-36,'F')],-1,'submitted')
cet('compl','Complaints are answered within 14 days','CP3.1','CC','monthly',[(-18,'P')],2,src=True)
cet('reg','The outsourcing register is complete','OS2.1','OPS','quarterly',[(-268,'P'),(-177,'P'),(-86,'P')],1)
cet('prov','Critical providers are assessed every year','OS4.1','OPS','quarterly',[],64,src=True)
cet('inc','Providers report incidents within two hours','OS5.3','OPS','monthly',[],4,src=True)
def issue(no,title,sev,unit,s,key,tno,created,status,due=None,cause=None,plan=None,closed=None,repeat=False,lvl=0,file=None):
    i=U('i',no); h,m=BU[unit]; fid=wfile('control_issue',i,unit,file,m,(closed or -3)-4)[0] if file else None
    ins('control_issues',id=i,title=title,tags=['CET fail','Regulatory'],severity=sev,is_repeat=repeat,business_unit_id=bu(unit),schedule_id=s,source_test_id=U('t',key,tno),fail_comment=FAIL[key],status=status,root_cause=cause,corrective_action=plan,due_date=D(due) if due is not None else None,file_id=fid,fix_note='The change is in place. Please see the attached document.' if fid else None,submitted_by=I[m] if fid else None,created_by=I['mgr'],created_at=at(created),opened_by=I[m] if cause else None,opened_at=at(created+3) if cause else None,closed_by=I['mgr'] if closed else None,closed_at=at(closed) if closed else None)
    trail('control_issue',i,'system','created','mgr',created,FAIL[key]); 
    if cause: trail('control_issue',i,'bu','opened',m,created+3,cause)
    if fid: trail('control_issue',i,'bu','fix_submitted',m,(closed or -3)-4,'The change is in place. Please see the attached document.')
    if closed: trail('control_issue',i,'hod','approved',h,closed-2,'Checked.'); trail('control_issue',i,'compliance','closed','mgr',closed,'The control is tested again.')
issue(1,'Access review was not confirmed for one system','medium','TECH',S1,'access',3,-150,'closed',due=-125,cause='The system owner was on leave and had no deputy.',plan='Each system owner now has a deputy.',closed=-128,file='Deputy list.pdf')
issue(2,'Late patches on servers','high','TECH',S2,'patch',6,-192,'closed',due=-165,cause='The servers were missing from the patch tool.',plan='All servers were added and a weekly check was started.',closed=-170,file='Patch tool report.pdf')
issue(3,'Phone line for blocking an account was not answered','high','CC',S3,'block',8,-36,'hod_review',due=6,cause='Too few people were on the night shift.',plan='Two more people work each night since 1 December.',file='Night shift plan.pdf')
issue(4,'Late patches on servers, second time','high','TECH',S2,'patch',12,-9,'open',due=21,cause='Two new servers were installed without a request.',plan='No server goes live without an entry in the patch tool.',repeat=True)
for n,(k,t,due,sub,ref) in enumerate([('TR','Gap analysis and action plan, Technology Risk',-95,-101,'SR-2026-0418'),('CP','Gap analysis and action plan, Customer Protection',-52,-55,'SR-2026-0552'),('OS','Gap analysis and action plan, Outsourcing',11,None,None),('OS','Yearly outsourcing register',34,None,None)]):
    ins('regulator_submissions',id=U('rs',n),document_id=U('doc',k),title=t,regulator='Sample Regulator',due_date=D(due),status='submitted' if sub else 'required',submitted_on=D(sub) if sub else None,reference=ref,created_by=I['mgr'],created_at=at(-120))
# --- the sample assessment with real AI answers, copied from the live demo site (made-up policy)
import os; j=json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'ai-sample.json')))[0]['j']; who={}
def copy(t,r,**fix):
    r={**r,**fix}; r={k:v for k,v in r.items() if v is not None and k!='document_version_id' and k!='regulatory_document_version_id' and k!='supersedes_document_id' and not (t=='regulatory_documents' and k in('storage_path',))}
    out.append(f"insert into public.{t} select * from jsonb_populate_record(null::public.{t},{q({'_':0})}) where false;" if False else f"insert into public.{t}({','.join(r)}) select {','.join('x.'+c for c in r)} from jsonb_populate_record(null::public.{t},{q(r)}) x;")
copy('regulatory_documents',j['doc'],title='Sample Policy Document on Access and Resilience',source_org='Sample Regulator',document_code='SAMPLE-AR-04',effective_date_confirmed_by=None,reviewed_by=None,effective_date_status='detected')
for c in j['clauses']: copy('regulatory_clauses',c,reviewed_by=I['mgr'])
copy('internal_documents',j['int'],title='Access and Recovery Policy',created_by=I['exec'],owner_business_unit_id=None)
for c in j['secs']: copy('internal_document_sections',c)
copy('gap_assessments',{**j['ga'],'created_at':at(-1,16)},title='Access and Resilience Assessment',business_unit='Technology',business_unit_id=None,created_by=I['exec'],owner_id=None,reviewer_id=None)
out.append(f"update public.gap_assessments set business_unit_id=(select id from public.business_units where code='TECH') where id='{j['ga']['id']}';")
out.append(f"insert into public.gap_assessment_sources(assessment_id,internal_document_id,added_at) values('{j['ga']['id']}','{j['int']['id']}','{at(-1,16)}');")
c11=next(c['id'] for c in j['clauses'] if c['clause_number']=='1.1')
for f in j['f']:
    f={k:v for k,v in f.items() if k not in('assessed_by','reviewed_by','reopened_by','assessed_at','reopened_at')}
    if f['regulatory_clause_id']==c11: f.update(status='pending_review',assessor_outcome='not_applicable',assessed_by=I['exec'],assessed_at=at(-1,17),assessor_rationale='This clause only introduces the document.')
    copy('gap_assessment_findings',f)
for r in j['ai']:
    s=json.dumps(r); s=s.replace('Sample Policy Document on Customer Access and System Resilience','Sample Policy Document on Access and Resilience').replace('Sample Internal Policy - Access and Recovery','Access and Recovery Policy'); r=json.loads(s)
    r['output']['read'].update(sections=8,documents=1); copy('ai_requests',r,user_id=I['mgr'],user_role='compliance_manager',business_unit_id=None,feedback_by=None)
out.append(f"select public.suggest_gap_sections('{j['ga']['id']}');")
print('\\set ON_ERROR_STOP 1\nbegin;\n'+'\n'.join(out)+'\ncommit;')
