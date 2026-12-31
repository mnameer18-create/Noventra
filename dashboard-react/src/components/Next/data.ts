import {day,today,type Field,type TrailEntry,type Values} from '../Workflow/lib';
/** Next modules: made-up records for the clickable sample. The flows follow DEC-058 to DEC-063. */
export type Who='bu'|'hod'|'proc'|'risk'|'tech'|'comp'|'audit'|'sus'|'mgmt'|'board';
export const PEOPLE:{value:Who;label:string;who:string}[]=[
 {value:'bu',label:'Business unit',who:'Aisyah Rahman'},{value:'hod',label:'Head of department',who:'Daniel Lim'},{value:'proc',label:'Procurement',who:'Kavitha Nair'},{value:'risk',label:'Risk and BCM',who:'Farid Hassan'},{value:'tech',label:'Technology risk',who:'Wong Mei Ling'},
 {value:'comp',label:'Compliance',who:'Suresh Kumar'},{value:'audit',label:'Internal Audit',who:'Hana Yusof'},{value:'sus',label:'Sustainability',who:'Jason Teoh'},{value:'mgmt',label:'Management',who:'Nadia Karim'},{value:'board',label:'Board',who:'Tan Sri Ahmad'}];
export const person=(w:Who)=>PEOPLE.find(p=>p.value===w)!;
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Bag=Record<string,any>;
export type Rec={id:string;page:string;ref:string;title:string;bu:string;stage:number;due?:string;trail:TrailEntry[];d:Bag};
export type Link={id:string;para:string;policy:string;text:string;sg:'S'|'G';control:string;owner:string;why:string;state:'suggested'|'linked'|'none'};
export type Db={recs:Rec[];links:Link[]};
export type Step={key:string;role:Who;name:string;note:string;btn:string;fields?:Field[];intro?:string;back?:number;skip?:(r:Rec)=>boolean;done:string;check?:(v:Values)=>string;ready?:(r:Rec)=>string;danger?:(v:Values)=>boolean;fx?:(db:Db,r:Rec,v:Values)=>Db;phase?:number};
export type PageSpec={page:string;label:string;icon:string;title:string;text:string;one:string;steps:Step[];phases?:string[];empty?:string};
export type Module={key:string;name:string;short:string;icon:string;text:string;pages:string[]};

const note:Field={name:'note',label:'Comment',kind:'area'},pdf:Field={name:'file',label:'Evidence',kind:'pdf',help:'In this sample you can leave it empty.'};
const radio=(name:string,label:string,o:string[],initial?:string):Field=>({name,label,kind:'radio',required:true,options:o.map(x=>({value:x,label:x})),initial:initial||o[0]});
let n=100;const uid=()=>'n'+(++n);
/** Opens at "Open the issue": the system says why, the unit says what happened, the cause and the plan. */
export const issue=(title:string,bu:string,from:string,why='',src?:[string,string]):Rec=>({id:uid(),page:'issues',ref:'ISS-'+(n%100+40),title,bu,stage:0,due:today(5),trail:[],d:{from,why,src}});
const num=(x?:string)=>/^\d+(\.\d+)?$/.test(x||'')?Number(x):NaN;
export const LEVELS=['Low','Low to medium','Medium','High','Critical'],TIMES=['1 hour','4 hours','1 day','3 days'];
const level=(i:number):Field=>({name:'g'+i,label:'Impact after '+TIMES[i],kind:'select',required:true,options:LEVELS.map((l,k)=>({value:String(k+1),label:l}))});
const patch=(db:Db,id:string,d:Bag):Db=>({...db,recs:db.recs.map(r=>r.id===id?{...r,d:{...r.d,...d}}:r)});
const add=(db:Db,...x:Rec[]):Db=>({...db,recs:[...x,...db.recs]});
const pick=(name:string,label:string,o:string[],help?:string):Field=>({name,label,kind:'select',required:true,options:o.map(x=>({value:x,label:x})),help});
const small=(r:Rec)=>r.d.material===false;

/** One issue has one owner. It can have several action plans, each with its own owner and date. */
export type Action={id:string;text:string;owner:string;unit:string;due:string;first?:string;done?:string;note?:string;file?:string;ext?:{to:string;why:string}};
export const STAFF:[string,string][]=[['Aisyah Rahman','Operations'],['Ravi Menon','Technology'],['Tan Hui Min','Technology'],['Zul Ariffin','Finance'],['Grace Wong','Customer Service'],['Kavitha Nair','Procurement']];
export const acts=(r:Rec):Action[]=>r.d.acts||[];
export const plansDone=(r:Rec)=>acts(r).filter(a=>a.done).length;
export const setActs=(db:Db,id:string,f:(a:Action[])=>Action[]):Db=>({...db,recs:db.recs.map(x=>x.id===id?{...x,d:{...x.d,acts:f(acts(x))}}:x)});
export const newId=()=>uid();
export const SPECS:PageSpec[]=[
 {page:'bia',label:'Impact',icon:'gap',one:'service',title:'Business impact',text:'What each service can survive, and how fast it must come back.',steps:[
  {key:'prep',role:'bu',name:'Unit sets the targets',note:'Impact, longest outage and target',btn:'Send to my HOD',done:'Sent to the HOD',check:v=>Number.isNaN(num(v.mtd))||Number.isNaN(num(v.rto))?'Write the hours as a number, for example 8.':num(v.rto)>num(v.mtd)?'The target cannot be longer than the outage we can survive.':'',
   fields:[...TIMES.map((_,i)=>level(i)),{name:'mtd',label:'Longest outage we can survive, in hours',kind:'text',required:true},{name:'rto',label:'Back within, in hours',kind:'text',required:true,help:'It cannot be longer than the outage we can survive.'},note],fx:(db,r,v)=>patch(db,r.id,{mtd:Number(v.mtd),rto:Number(v.rto),grow:TIMES.map((t,i)=>[t,Number(v['g'+i])])})},
  {key:'hod',role:'hod',name:'HOD approves',note:'The unit’s answers',btn:'Approve',back:0,done:'Approved. It is now with the BCM team'},
  {key:'risk',role:'risk',name:'BCM team challenges',note:'Is it critical, can the targets be met',btn:'Confirm as critical',back:0,done:'Confirmed. The Board approves next'},
  {key:'board',role:'board',name:'Board approves',note:'Critical list and targets',btn:'Approve',back:0,done:'Approved. The next review date is set',fx:(db,r)=>patch(db,r.id,{approved:today(),next:today(365),prev:null,why:null,ai:''})}]},
 {page:'plans',label:'Plans',icon:'file',one:'plan',title:'Continuity plans',text:'Crisis, continuity and recovery plans, each tied to a service.',steps:[
  {key:'write',role:'bu',name:'Unit writes the plan',note:'Start from the AI draft',btn:'Send for approval',done:'Sent to the HOD',fields:[{name:'file',label:'Plan document',kind:'pdf',help:'Leave it empty to send the draft that is already here.'},note],fx:(db,r,v)=>v._file?patch(db,r.id,{doc:{...r.d.doc,name:v._file,own:true,date:today()}}):db},
  {key:'hod',role:'hod',name:'HOD approves',note:'People and steps',btn:'Approve',back:0,done:'Approved. The BCM team checks it'},
  {key:'risk',role:'risk',name:'BCM team checks',note:'Against the service targets',btn:'Accept the plan',back:0,done:'Plan accepted. The next review date is set',fx:(db,r)=>patch(db,r.id,{approved:today(),next:today(365),why:null,doc:{...r.d.doc,date:today(),old:(r.d.doc.old||[]).map((o:string[])=>[o[0],o[1].replace('In force','Replaced')])}})}]},
 {page:'tests',label:'Tests',icon:'cet',one:'test',title:'Continuity tests',text:'Every plan is tested each year. The recovery plan is tested live, on a business day.',steps:[
  {key:'run',role:'bu',name:'Unit runs the test',note:'Record the real time',btn:'Record the result',done:'Result sent to the BCM team',fields:[{name:'actual',label:'Time to recover, in hours',kind:'text',required:true},pdf,note],fx:(db,r,v)=>patch(db,r.id,{actual:Number(v.actual)||0})},
  {key:'judge',role:'risk',name:'BCM team judges',note:'Did it meet the target',btn:'Give the verdict',done:'Verdict recorded',danger:v=>v.verdict==='Failed',fields:[radio('verdict','Verdict',['Passed','Failed']),{name:'note',label:'Reason',kind:'area',required:v=>v.verdict==='Failed'}],
   fx:(db,r,v)=>v.verdict==='Failed'?add(patch(db,r.id,{verdict:'Failed'}),issue('Fix before the retest: '+r.title,r.bu,'Failed test '+r.ref,'Recovery took '+r.d.actual+' hours. The target is '+r.d.rto+' hours. '+(v.note||''),['tests',r.id]),{...r,id:uid(),ref:r.ref+'R',title:r.title+' (retest)',stage:0,due:today(180),trail:[],d:{...r.d,actual:null,verdict:null,retest:true}}):patch(db,r.id,{verdict:'Passed'})},
  {key:'board',role:'board',name:'Board sees the result',note:'Passed or failed',btn:'Note the result',done:'Noted'}]},
 {page:'disrupt',label:'Disruptions',icon:'bolt',one:'disruption',title:'Disruptions',text:'Started from the incident record, so nothing is typed twice.',steps:[
  {key:'level',role:'risk',name:'Confirm the level',note:'AI suggests, you confirm',btn:'Confirm the level',done:'Level confirmed. The BNM clock is set',fields:[radio('level','Level of disruption',['1','2','3','4','5'],'3'),note],fx:(db,r,v)=>patch(db,r.id,{level:Number(v.level)})},
  {key:'bnm',role:'risk',name:'Tell Bank Negara',note:'Form is filled from the record',btn:'Record as sent',done:'Recorded as sent to BNM',intro:'Noventra never sends to BNM by itself. Send the form, then record it here.',fields:[{name:'receipt',label:'BNM reference',kind:'text',required:true},note]},
  {key:'recover',role:'bu',name:'Unit recovers the service',note:'Against the target',btn:'Service is back',done:'Recovery recorded',fields:[{name:'actual',label:'Hours until the service was back',kind:'text',required:true},note],fx:(db,r,v)=>patch(db,r.id,{actual:Number(v.actual)||0})},
  {key:'review',role:'risk',name:'Review the lessons',note:'AI drafts from the timeline',btn:'Finish the review',done:'Review finished',fields:[{name:'note',label:'What we change',kind:'area',required:true}]},
  {key:'board',role:'board',name:'Board report',note:'What happened, what changes',btn:'Note the report',done:'Closed'}]},

 {page:'systems',label:'Systems',icon:'grid',one:'system',title:'Systems',text:'One list of systems, used by continuity, outsourcing and audit too.',steps:[
  {key:'reg',role:'bu',name:'Owner registers',note:'Vendor, age, what runs on it',btn:'Send for approval',done:'Sent to the Head of IT',fields:[note]},
  {key:'hod',role:'hod',name:'Head of IT approves',note:'Complete and correct',btn:'Approve',back:0,done:'Approved. Technology risk assesses it'},
  {key:'tech',role:'tech',name:'Technology risk assesses',note:'Critical or not',btn:'Confirm',back:0,done:'Assessment recorded',fields:[radio('crit','Is this system critical?',['Critical','Not critical']),note],fx:(db,r,v)=>patch(db,r.id,{critical:v.crit==='Critical'})}]},
 {page:'evidence',label:'Evidence',icon:'cet',one:'check',title:'Tests and evidence',text:'The checks RMiT expects, with their dates and proof.',steps:[
  {key:'up',role:'bu',name:'Owner uploads',note:'AI checks the file first',btn:'Upload evidence',done:'Sent to the Head of IT',fields:[pdf,note],fx:(db,r)=>patch(db,r.id,{file:r.title+'.pdf'})},
  {key:'hod',role:'hod',name:'Head of IT approves',note:'Right file, right date',btn:'Approve',back:0,done:'Approved. Technology risk verifies'},
  {key:'tech',role:'tech',name:'Technology risk verifies',note:'Does it prove the control',btn:'Mark as proven',back:0,done:'Proven. RCSA and audit can reuse it'}]},
 {page:'outages',label:'Outages',icon:'clock',one:'outage',title:'Outages',text:'The clock starts with the incident, not at a later review.',steps:[
  {key:'restore',role:'bu',name:'Restore the service',note:'The clock is running',btn:'Service is back',done:'Clock stopped',fields:[{name:'mins',label:'Total minutes down',kind:'text',required:true},{name:'note',label:'Message to customers',kind:'area',initial:'Our service was interrupted and is now working again. Your money is safe. We are sorry for the trouble.',help:'Drafted by AI. Change it before you use it.'}],fx:(db,r,v)=>{const m=Number(v.mins)||r.d.mins,d=patch(db,r.id,{mins:m,live:false});return m>120?add(d,issue('Outage above 120 minutes: '+r.d.system,r.bu,'Outage '+r.ref,'The service was down for '+m+' minutes. The limit for one incident is 120.',['outages',r.id])):d}},
  {key:'cause',role:'bu',name:'Find the cause',note:'And the lasting fix',btn:'Save the cause',done:'Sent to Technology risk',fields:[{name:'note',label:'Cause and lasting fix',kind:'area',required:true}],fx:(db,r,v)=>patch(db,r.id,{cause:v.note})},
  {key:'tech',role:'tech',name:'Technology risk checks',note:'Before it counts in the public figure',btn:'Confirm',back:1,done:'Confirmed. It is in the quarterly uptime figure'}]},
 {page:'changes',label:'Changes',icon:'uturn',one:'change',title:'New and changed services',text:'Nothing goes live until it is cleared, and BNM is told where it applies.',steps:[
  {key:'prop',role:'bu',name:'Owner proposes',note:'Service, cloud or AI',btn:'Send to Technology risk',done:'Sent to Technology risk',fields:[note]},
  {key:'tech',role:'tech',name:'Technology risk assesses',note:'AI drafts the assessment',btn:'Accept the assessment',back:0,done:'Assessment accepted'},
  {key:'bnm',role:'tech',name:'Consult or notify BNM',note:'Where it applies',btn:'Record the BNM reply',done:'BNM reply recorded',skip:r=>r.d.route==='Not needed',fields:[{name:'receipt',label:'BNM reference',kind:'text',required:true},note]},
  {key:'live',role:'bu',name:'Go live',note:'Only when cleared',btn:'Mark as live',done:'Live. The system list and risks are updated'}]},

 {page:'requests',label:'Requests',icon:'plus',one:'request',title:'Outsourcing requests',text:'Procurement buys as usual. Noventra holds the contract and PO until the vendor is cleared.',phases:['Before buying','Choose and clear','Sign and hand over'],steps:[
  {key:'raise',phase:0,role:'bu',name:'Raise the request',note:'In plain words',btn:'Send the request',done:'Sent to the HOD',fields:[note]},
  {key:'need',phase:0,role:'hod',name:'Approve the need',note:'And the outsourcing answer',btn:'Approve',back:0,done:'Approved'},
  {key:'mat',phase:0,role:'risk',name:'First materiality',note:'So BNM time is planned',btn:'Give the first view',done:'First view recorded. Procurement can start the RFP',fields:[radio('mat','Is it material?',['Material','Not material']),note],fx:(db,r,v)=>patch(db,r.id,{material:v.mat==='Material'})},
  {key:'rfp',phase:1,role:'proc',name:'RFP and shortlist',note:'Normal buying process',btn:'Record the shortlist',done:'Shortlist recorded',fields:[{name:'vendor',label:'Preferred vendor',kind:'text',required:true},{name:'pr',label:'PR number in your buying system',kind:'text'}],fx:(db,r,v)=>patch(db,r.id,{vendor:v.vendor,pr:v.pr||r.d.pr})},
  {key:'dd',phase:1,role:'proc',name:'Due diligence',note:'AI reads the vendor’s papers',btn:'Send to Risk',done:'Sent to Risk',fields:[pdf,note]},
  {key:'clear',phase:1,role:'risk',name:'Clear the vendor',note:'Risk decides, not Procurement',btn:'Clear the vendor',back:4,done:'Vendor cleared'},
  {key:'board',phase:1,role:'board',name:'Board approves',note:'Material only',btn:'Approve',back:5,skip:small,done:'Approved by the Board'},
  {key:'bnm',phase:1,role:'risk',name:'BNM approval',note:'Material only, before signing',btn:'Record BNM’s approval',skip:small,done:'BNM approval recorded. Next, the exit plan',fields:[{name:'receipt',label:'BNM reference',kind:'text',required:true},note]},
  {key:'exit',phase:2,role:'bu',name:'Write the exit plan',note:'Before signing',btn:'Save the exit plan',done:'Exit plan saved',fields:[{name:'note',label:'If this vendor stops tomorrow, what do we do?',kind:'area',required:true}],fx:(db,r,v)=>patch(db,r.id,{exit:v.note})},
  {key:'contract',phase:2,role:'proc',name:'Agree the contract',note:'Legal drafts',btn:'Send the draft',done:'Draft sent for the clause check',fields:[pdf,note]},
  {key:'clauses',phase:2,role:'risk',name:'Check the clauses',note:'AI finds what is missing',btn:'All clauses are there',back:9,done:'Clauses accepted. You can sign'},
  {key:'sign',phase:2,role:'proc',name:'Sign and issue the PO',note:'Upload the signed PDF',btn:'Record the signature',done:'Signed. The register is filled',fields:[{name:'po',label:'PO number',kind:'text',required:true},{name:'end',label:'Contract ends',kind:'date',required:true,initial:today(730)},pdf],
   fx:(db,r,v)=>add(patch(db,r.id,{po:v.po}),{id:uid(),page:'vendors',ref:'VEN-'+(n%100+10),title:r.d.vendor||'New vendor',bu:r.bu,stage:2,trail:[],d:{service:r.title,material:r.d.material,ends:v.end,po:v.po,exit:r.d.exit,score:null}})},
  {key:'take',phase:2,role:'bu',name:'Take over the service',note:'Handover checklist',btn:'Handover complete',done:'Done. The first review date is set'}]},
 {page:'vendors',label:'Vendors',icon:'library',one:'vendor',title:'Vendor register',text:'Every outsourced service, ready if BNM asks for the register.',steps:[
  {key:'score',role:'bu',name:'Unit scores the vendor',note:'Service, incidents, tests',btn:'Give the score',done:'Score sent to Risk',fields:[radio('score','How did the vendor perform?',['Good','Fair','Weak']),{name:'note',label:'Why',kind:'area',required:true}],fx:(db,r,v)=>patch(db,r.id,{score:v.score})},
  {key:'re',role:'risk',name:'Risk reassesses',note:'Concentration and exit plan',btn:'Finish the review',done:'Review finished',back:0,fields:[radio('out','Outcome',['Continue','Continue with an issue','Prepare to exit']),note],fx:(db,r,v)=>v.out==='Continue'?patch(db,r.id,{outcome:v.out}):add(patch(db,r.id,{outcome:v.out}),issue(v.out==='Prepare to exit'?'Start the exit plan: '+r.title:'Vendor action plan: '+r.title,r.bu,'Vendor review '+r.ref,'Risk decided: '+v.out.toLowerCase()+'. '+(v.note||''),['vendors',r.id]))}]},
 {page:'oplan',label:'Yearly plan',icon:'calendar',one:'plan',title:'Yearly outsourcing plan',text:'New and renewed deals for the year, approved by the Board and sent to BNM.',steps:[
  {key:'prep',role:'risk',name:'Prepare the plan',note:'Filled from the register and the sourcing plan',btn:'Send to the Board',done:'Sent to the Board',fields:[note]},
  {key:'board',role:'board',name:'Board approves',note:'Before it is sent',btn:'Approve',back:0,done:'Approved'},
  {key:'send',role:'risk',name:'Send to BNM',note:'Within 3 months after year end',btn:'Record as sent',done:'Recorded as sent',fields:[{name:'receipt',label:'BNM reference',kind:'text',required:true}]}]},

 {page:'aplan',label:'Plan',icon:'calendar',one:'plan',title:'Audit plan',text:'Highest risk first, and kept fresh during the year.',steps:[
  {key:'draft',role:'audit',name:'Draft the plan',note:'From the ranked areas',btn:'Send to the Audit Committee',done:'Sent to the Audit Committee',fields:[note]},
  {key:'ac',role:'board',name:'Audit Committee approves',note:'And every later change',btn:'Approve',back:0,done:'Plan approved'}]},
 {page:'audits',label:'Audits',icon:'search',one:'audit',title:'Audits',text:'Evidence already approved in Noventra is pulled in. Audit still checks it against the original.',phases:['Prepare','Test and agree','Report'],steps:[
  {key:'scope',phase:0,role:'audit',name:'Set the scope',note:'AI drafts the test steps',btn:'Tell the unit',done:'The unit is told',fields:[note]},
  {key:'evid',phase:0,role:'bu',name:'Unit gives the rest',note:'Only what is missing',btn:'Send the evidence',done:'Evidence sent',fields:[pdf,note]},
  {key:'test',phase:1,role:'audit',name:'Test the controls',note:'All records, not a sample',btn:'Finish testing',done:'Testing finished',fields:[note]},
  {key:'find',phase:1,role:'audit',name:'Draft the finding',note:'Rating and cause',btn:'Send to the unit',done:'Draft finding sent',fields:[{name:'title',label:'Finding',kind:'text',required:true,initial:'Access of leavers removed late'},radio('sev','Rating',['Low','Medium','High'],'Medium'),note],fx:(db,r,v)=>patch(db,r.id,{finding:v.title,sev:v.sev})},
  {key:'resp',phase:1,role:'bu',name:'Unit responds',note:'Action, owner, date',btn:'Send the response',done:'Response sent',fields:[{name:'note',label:'What we will do',kind:'area',required:true},{name:'by',label:'By when',kind:'date',required:true,initial:today(45)}],fx:(db,r,v)=>patch(db,r.id,{action:v.note,by:v.by})},
  {key:'hod',phase:1,role:'hod',name:'HOD approves',note:'Commits the unit',btn:'Approve the response',back:4,done:'Response approved'},
  {key:'issue',phase:2,role:'audit',name:'Issue the report',note:'After the quality check',btn:'Issue the report',done:'Report issued and the finding is open',fx:(db,r)=>r.d.finding?add(db,{id:uid(),page:'findings',ref:'FND-'+(n%100+20),title:r.d.finding,bu:r.bu,stage:0,due:r.d.by||today(45),trail:[],d:{from:r.ref+' · '+r.title,sev:r.d.sev,action:r.d.action}}):db},
  {key:'ac',phase:2,role:'board',name:'Audit Committee reviews',note:'Straight from Audit',btn:'Note the report',done:'Reviewed'}]},
 {page:'findings',label:'Findings',icon:'alert',one:'finding',title:'Audit findings',text:'Followed until Audit itself closes them.',steps:[
  {key:'fix',role:'bu',name:'Unit fixes',note:'Upload the proof',btn:'Send the fix',done:'Sent to the HOD',fields:[pdf,{name:'note',label:'What was done',kind:'area',required:true}]},
  {key:'hod',role:'hod',name:'HOD approves',note:'The fix is real',btn:'Approve',back:0,done:'Approved. Audit validates'},
  {key:'aud',role:'audit',name:'Audit validates',note:'Audit closes, not the unit',btn:'Close the finding',back:0,done:'Closed by Internal Audit'}]},

 {page:'topics',label:'Topics',icon:'filter',one:'topic',title:'What matters',text:'The topics worth measuring, each with a target and an owner.',steps:[
  {key:'pick',role:'sus',name:'Sustainability proposes',note:'AI drafts the long list',btn:'Send to Management',done:'Sent to Management',fields:[note]},
  {key:'mgmt',role:'mgmt',name:'Management agrees',note:'Topic and target',btn:'Agree',back:0,done:'Agreed. The Board approves next'},
  {key:'board',role:'board',name:'Board approves',note:'Topic, target, limit',btn:'Approve',back:0,done:'Approved. Data requests open by themselves'}]},
 {page:'esgdata',label:'Data',icon:'upload',one:'figure',title:'ESG data',text:'Units upload bills and files. AI reads the figures and people check them.',steps:[
  {key:'up',role:'bu',name:'Unit uploads',note:'AI reads the figure',btn:'Send the figure',done:'Sent to the HOD',fields:[{name:'val',label:'Figure',kind:'text',required:true,help:'Read by AI from the file. Correct it if it is wrong.'},pdf,note],fx:(db,r,v)=>patch(db,r.id,{val:Number(String(v.val).replace(/[^\d.]/g,''))||r.d.val})},
  {key:'hod',role:'hod',name:'HOD approves',note:'Figure and proof',btn:'Approve',back:0,done:'Approved'},
  {key:'sus',role:'sus',name:'Sustainability verifies',note:'Source and method',btn:'Verify',back:0,done:'Verified. It counts in the report'}]},
 {page:'esgrep',label:'Report',icon:'reports',one:'report',title:'Sustainability report',text:'Drafted from verified figures. No claim goes out without proof.',steps:[
  {key:'check',role:'sus',name:'Check every claim',note:'AI flags missing proof',btn:'Claims are checked',done:'Sent to Management',fields:[note]},
  {key:'assure',role:'mgmt',name:'Outside assurance',note:'Scope 1 and 2 first',btn:'Record the assurance',back:0,done:'Assurance recorded',fields:[{name:'firm',label:'Who checked it',kind:'text',required:true},pdf]},
  {key:'board',role:'board',name:'Board approves',note:'The whole report',btn:'Approve',back:0,done:'Approved'},
  {key:'pub',role:'mgmt',name:'Publish',note:'With the annual report',btn:'Mark as published',done:'Published. The figures are locked'}]},

 {page:'packs',label:'Board pack',icon:'file',one:'pack',title:'Board pack',text:'What changed and what needs a decision, before any chart.',steps:[
  {key:'explain',role:'bu',name:'Owners explain',note:'Red and overdue only',btn:'Send the explanations',done:'Sent to Risk and Compliance',fields:[note]},
  {key:'chal',role:'risk',name:'Risk and Compliance check',note:'True and complete',btn:'Confirm the draft',back:0,done:'Draft confirmed'},
  {key:'mgmt',role:'mgmt',name:'Management approves',note:'Then the figures are locked',btn:'Approve and lock',back:1,done:'Locked and sent to the Board'},
  {key:'board',role:'board',name:'Board decides',note:'Approve, ask or accept',btn:'Record the decision',done:'Decision recorded, with an owner and a date',fields:[radio('dec','Decision',['Approve','Ask for more','Accept the risk']),{name:'note',label:'Decision in words',kind:'area',required:true}],fx:(db,r,v)=>add(db,{id:uid(),page:'decisions',ref:'DEC-'+(n%100+10),title:v.note.slice(0,90),bu:'Technology',stage:0,due:today(30),trail:[],d:{from:r.title,kind:v.dec}})}]},
 {page:'decisions',label:'Decisions',icon:'check',one:'decision',title:'Board decisions',text:'Each decision has an owner and is followed to the end.',steps:[
  {key:'act',role:'bu',name:'Owner acts',note:'Upload the proof',btn:'Send the proof',done:'Sent for checking',fields:[pdf,{name:'note',label:'What was done',kind:'area',required:true}]},
  {key:'ver',role:'risk',name:'Risk verifies',note:'Done as decided',btn:'Verify',back:0,done:'Verified. It drops off the next pack'}]},
 {page:'urgent',label:'Urgent',icon:'bell',one:'item',title:'Between meetings',text:'Serious news does not wait for the next meeting.',steps:[
  {key:'mgmt',role:'mgmt',name:'Management decides',note:'The same day',btn:'Decide',done:'Decision recorded',fields:[radio('tell','Tell the Board now?',['Yes, today','No, next pack']),{name:'note',label:'Message or reason',kind:'area',required:true}],fx:(db,r,v)=>patch(db,r.id,{tell:v.tell,msg:v.note})},
  {key:'board',role:'board',name:'Board replies',note:'The reply is kept',btn:'Reply',skip:r=>r.d.tell==='No, next pack',done:'Reply recorded',fields:[{name:'note',label:'Reply',kind:'area',required:true}]}]},

 {page:'rules',label:'Rules',icon:'library',one:'change',title:'Rule changes',text:'One changed paragraph, and everything it touches.',phases:['Understand','Agree','Do and prove'],steps:[
  {key:'conf',phase:0,role:'comp',name:'Confirm the change',note:'Beside the original wording',btn:'Confirm the change',done:'Confirmed. Every owner is told',fields:[radio('real','Is it a real change?',['Yes','No, same meaning']),note]},
  {key:'own',phase:1,role:'bu',name:'Owners accept or adjust',note:'Controls, clauses, tests',btn:'Accept the plan',done:'Sent to the HOD',fields:[note]},
  {key:'hod',phase:1,role:'hod',name:'HOD approves',note:'The unit’s plan',btn:'Approve',back:1,done:'Approved'},
  {key:'chk',phase:1,role:'comp',name:'Check the plan',note:'Nothing left out',btn:'The plan is complete',back:1,done:'Plan complete'},
  {key:'send',phase:1,role:'comp',name:'Send the plan to BNM',note:'Where the rule asks',btn:'Record as sent',done:'Recorded as sent. The tasks are open',fields:[{name:'receipt',label:'BNM reference',kind:'text',required:true}]},
  {key:'do',phase:2,role:'bu',name:'Do it and upload',note:'PDF proof',btn:'Send the proof',done:'Proof sent',fields:[pdf,note]},
  {key:'ver',phase:2,role:'comp',name:'Verify',note:'Against the new wording',btn:'Verify',back:5,done:'Verified. All modules are updated'}]},
 {page:'issues',label:'Issues',icon:'alert',one:'issue',title:'Control issues',text:'One list for every module. Overdue items go to the HOD first, then to the Head of Risk.',steps:[
  {key:'open',role:'bu',name:'Issue owner opens it',note:'What happened, and the cause if known',btn:'Open this issue',done:'Issue opened. Now add the action plans',fields:[pick('owner','Issue owner',STAFF.map(x=>x[0]),'Only one person owns the issue.'),{name:'what',label:'What happened?',kind:'area',required:true,help:'In your own words. The reason the system opened it stays as it is.'},{name:'cause',label:'Root cause, if you know it',kind:'area',help:'You can leave it empty now. You confirm it before the issue is closed.'}],fx:(db,r,v)=>patch({...db,recs:db.recs.map(x=>x.id===r.id?{...x,due:today(14)}:x)},r.id,{owner:v.owner,what:v.what,cause:v.cause,acts:[]})},
  {key:'plan',role:'bu',name:'Action plans registered',note:'One or more, each with an owner',btn:'Register the action plans',intro:'After this, nobody can change or remove a plan. You can still add another one, or ask the HOD for more time.',ready:r=>acts(r).length?'':'Add at least one action plan first',done:'Registered. The owners are told',fx:(db,r)=>{const last=acts(r).map(a=>a.due).sort().pop();return patch({...db,recs:db.recs.map(x=>x.id===r.id?{...x,due:last}:x)},r.id,{locked:today()})}},
  {key:'fix',role:'bu',name:'Action owners finish',note:'Each one sends proof',btn:'Send for approval',ready:r=>acts(r).some(a=>!a.done)?plansDone(r)+' of '+acts(r).length+' action plans are done':'',done:'Sent to the HOD',fields:[{name:'cause',label:'Root cause, confirmed',kind:'area',required:true,help:'Filled from what you wrote at the start. Correct it if you now know more.'},note],fx:(db,r,v)=>patch(db,r.id,{cause:v.cause})},
  {key:'hod',role:'hod',name:'HOD approves',note:'Every plan is really done',btn:'Approve',back:2,done:'Approved'},
  {key:'risk',role:'risk',name:'Risk verifies',note:'Then it closes',btn:'Close the issue',back:2,done:'Closed'}]}];
export const spec=(p:string)=>SPECS.find(s=>s.page===p);
/** Pages that are not a list of records. */
export const OTHER:Record<string,{label:string;icon:string}>={links:{label:'Links',icon:'spark'},bnmfile:{label:'BNM file',icon:'shield'}};
export const MODULES:Module[]=[
 {key:'bcm',name:'Business continuity',short:'Continuity',icon:'shield',text:'Impact, plans, tests and disruptions',pages:['bia','plans','tests','disrupt']},
 {key:'tech',name:'Technology risk',short:'Technology',icon:'settings',text:'Systems, evidence, outages and changes',pages:['systems','evidence','outages','changes']},
 {key:'out',name:'Outsourcing',short:'Outsourcing',icon:'grid',text:'Requests, vendors and the yearly plan',pages:['requests','vendors','oplan']},
 {key:'aud',name:'Internal audit',short:'Audit',icon:'search',text:'Plan, audits and findings',pages:['aplan','audits','findings']},
 {key:'esg',name:'ESG',short:'ESG',icon:'sun',text:'Topics, data and the report',pages:['topics','esgdata','esgrep']},
 {key:'brd',name:'Board reporting',short:'Board',icon:'reports',text:'Pack, decisions and urgent news',pages:['packs','decisions','urgent']},
 {key:'rul',name:'Rules and links',short:'Rules',icon:'library',text:'Rule changes, links and the BNM file',pages:['rules','links','bnmfile']}];
export const moduleOf=(page:string)=>MODULES.find(m=>m.key===page||m.pages.includes(page));

export const stepsOf=(r:Rec)=>spec(r.page)!.steps;
export const current=(r:Rec):Step|null=>stepsOf(r)[r.stage]||null;
export const holder=(r:Rec):Who|null=>current(r)?.role||null;
/** Moves to the next step that applies to this record. */
export function nextStage(r:Rec){const s=stepsOf(r);let i=r.stage+1;while(s[i]?.skip?.(r))i++;return i}

const by=(w:Who)=>person(w).who;
/** Builds a believable history for a record that is already part of the way. */
const dayWord=(n:number)=>day(today(n));
function rec(page:string,ref:string,title:string,bu:string,stage:number,d:Bag={},due?:number):Rec{
 const st=spec(page)!.steps,base:Rec={id:ref,page,ref,title,bu,stage,due:due===undefined?undefined:today(due),trail:[],d};
 const past=st.slice(0,stage).filter(s=>!s.skip?.(base));
 base.trail=past.map((s,i)=>({step:s.name,decision:'done',by:by(s.role),at:new Date(Date.now()-(d.ago||0)*864e5-(past.length-i)*52*36e5).toISOString()}));
 if(d.why==='Yearly review'&&d.next)base.trail.unshift({step:d.why,decision:'opened by itself',by:'Noventra',at:new Date(Date.parse(d.next)-60*864e5).toISOString()});return base}
const ok=(what:string,where:string)=>({what,where,ok:true}),miss=(what:string,where:string)=>({what,where,ok:false});
export const LIMIT={one:120,year:240};
export function seed():Db{return {recs:[
 rec('bia','BIA-01','E-wallet payments','Operations',2,{plain:'Customers pay shops and friends from the app.',why:'Yearly review',prev:[8,4],approved:today(-340),next:today(25),mtd:4,rto:2,sys:['Payment switch',2],ven:['CloudHost Asia',8],grow:[['1 hour',1],['4 hours',3],['1 day',4],['3 days',5]],ai:'Drafted from last year’s answers, 3 incidents and the system list. Payment volume grew 31%, so the impact after 4 hours moved from Medium to High.',src:['BIA 2025','Outage OUT-03','System list']}),
 rec('bia','BIA-02','Card reload','Finance',0,{plain:'Customers add money with a card.',why:'Yearly review',prev:[24,8],approved:today(-330),next:today(35),mtd:24,rto:8,sys:['Card gateway',4],ven:['PayLink',6],grow:[['1 hour',1],['4 hours',2],['1 day',3],['3 days',4]],ai:'Drafted from last year’s answers. Nothing big has changed since then.',src:['BIA 2025']},9),
 rec('bia','BIA-03','Customer hotline','Customer Service',4,{plain:'Customers call us for help, day and night.',ago:303,approved:today(-303),next:today(62),mtd:8,rto:4,sys:['Call system',2],ven:['CallDesk',4],grow:[['1 hour',2],['4 hours',3],['1 day',4],['3 days',4]],ai:'',src:[]}),
 rec('bia','BIA-04','Merchant settlement','Finance',1,{plain:'Shops receive their money at the end of the day.',why:'Yearly review',prev:[24,12],approved:today(-345),next:today(20),mtd:24,rto:12,sys:['Settlement engine',16],ven:['CloudHost Asia',8],grow:[['1 hour',1],['4 hours',1],['1 day',4],['3 days',5]],ai:'Drafted from last year’s answers and 1 loss event.',src:['BIA 2025','Loss event LE-14']}),
 rec('plans','DRP-01','Payment switch recovery plan','Technology',2,{kind:'Disaster recovery plan',service:'E-wallet payments',why:'Yearly review',approved:today(-350),next:today(15),doc:{name:'Payment switch recovery plan.pdf',ver:'1.3',date:today(-6),old:[['1.2','In force. Approved '+dayWord(-350)],['1.1','Replaced']],parts:[['When to use this plan',['The payment switch is down and will not be back within 30 minutes.','Goal: payments work again within 2 hours.']],['Who decides and who acts',['Head of Technology decides to move to the second site.','Switch team lead carries out the move.','Head of Customer Service tells customers.']],['Steps to switch to the second site',['1. Stop new payments and show the notice in the app.','2. Check that the copy at the second site is up to date.','3. Ask CloudHost Asia to move the traffic.','4. Make 10 test payments.','5. Open payments again and watch for 1 hour.']],['How to go back',['1. Wait until the first site has been stable for 24 hours.','2. Go back at night, using the same steps.','3. Compare all payments between the two sites.']]],call:[['Head of Technology','Ext. 201'],['Switch team lead','Ext. 214'],['CloudHost Asia, office hours','Support portal'],['CloudHost Asia, outside office hours','']]},parts:[ok('Who decides and who acts','Page 2'),ok('Steps to switch to the second site','Page 5'),ok('How to go back','Page 9'),miss('Vendor contact outside office hours','Not found')]}),
 rec('plans','BCP-02','Hotline continuity plan','Customer Service',0,{kind:'Business continuity plan',service:'Customer hotline',why:'Yearly review',approved:today(-335),next:today(30),doc:{name:'Hotline continuity plan, draft.pdf',ver:'2.1',ai:true,date:today(-2),old:[['2.0','In force. Approved '+dayWord(-335)]],parts:[['When to use this plan',['The hotline office or its phones cannot be used.','Goal: calls are answered again within 4 hours.']],['Who decides and who acts',['Head of Customer Service decides.','Shift leads call their teams.']],['Work from another place',['1. Agents take their laptops home or go to the second office.','2. CallDesk takes the calls until our team is ready.','3. Shift leads check that every line works.']],['Least number of staff',[]]],call:[['Head of Customer Service','Ext. 305'],['CallDesk duty manager','Ext. 390']]},parts:[ok('Who decides and who acts','Draft'),ok('Work from another place','Draft'),miss('Least number of staff','You need to fill this')]},14),
 rec('plans','CMP-01','Crisis management plan','Risk',3,{kind:'Crisis management plan',service:'Whole company',ago:200,approved:today(-200),next:today(165),doc:{name:'Crisis management plan.pdf',ver:'3.0',date:today(-200),old:[['2.4','Replaced']],parts:[['When to use this plan',['An event threatens customers’ money, their data or the company’s name.']],['Crisis team and deputies',['Chief Executive leads. The Chief Risk Officer is the deputy.','Technology, Operations, Compliance, Legal and Communications join.']],['Messages to customers and BNM',['Communications writes the message. The Chief Executive approves it.','Compliance tells BNM on time, whatever stage the crisis is at.']]],call:[['Chief Executive','Ext. 101'],['Chief Risk Officer','Ext. 110']]},parts:[ok('Crisis team and deputies','Page 1'),ok('Messages to customers and BNM','Page 4')]}),
 rec('tests','TST-01','Payment switch live run','Technology',1,{service:'E-wallet payments',how:'Live run on a business day',rto:2,actual:3.1}),
 rec('tests','TST-02','Hotline call tree','Customer Service',0,{service:'Customer hotline',how:'Desk exercise',rto:4,actual:null},12),
 rec('tests','TST-03','Settlement from backup','Finance',3,{service:'Merchant settlement',how:'Live run on a business day',rto:12,actual:7.5,verdict:'Passed'}),
 rec('disrupt','DIS-01','Payment switch is down','Technology',0,{from:'Incident INC-88',began:52,suggest:3,why:'All e-wallet payments stopped. 8% of customers are affected. It fits level 3.',level:null,rto:2}),
 rec('disrupt','DIS-02','Flood at the hotline office','Customer Service',5,{from:'Incident INC-71',began:20160,suggest:1,why:'One office closed, service moved.',level:1,rto:4,actual:2.5}),

 rec('systems','SYS-01','Payment switch','Technology',3,{critical:true,vendor:'CloudHost Asia',age:'3 years',runs:'E-wallet payments',end:'Supported until 2029'}),
 rec('systems','SYS-02','Customer app','Technology',3,{critical:true,vendor:'In-house',age:'2 years',runs:'E-wallet payments',end:'Supported'}),
 rec('systems','SYS-03','Card gateway','Technology',2,{critical:null,vendor:'PayLink',age:'5 years',runs:'Card reload',end:'Support ends in 7 months',ai:'Looks critical: it carries every card reload, and the service target is 8 hours.',src:['BIA-02 Card reload']}),
 rec('systems','SYS-04','Settlement engine','Finance',1,{critical:null,vendor:'CloudHost Asia',age:'6 years',runs:'Merchant settlement',end:'Supported until 2028'}),
 rec('evidence','EVD-01','Vulnerability assessment, quarter 4','Technology',2,{rule:'RMiT Appendix 5',often:'Every quarter',file:'VA Q4 2026.pdf',checks:[ok('Right period','Cover, October to December 2026'),ok('All critical systems','Page 3'),miss('Signed by the tester','No signature found')]},3),
 rec('evidence','EVD-02','Penetration test','Technology',0,{rule:'RMiT Appendix 5',often:'Every year',checks:[]},21),
 rec('evidence','EVD-03','Cyber drill','Technology',1,{rule:'RMiT 11.16',often:'Every year',file:'Cyber drill 2026.pdf',checks:[ok('Right period','Page 1, November 2026'),ok('Senior management took part','Page 2'),ok('Lessons are listed','Page 8')]}),
 rec('evidence','EVD-04','Data centre assessment','Technology',3,{rule:'RMiT 14.1',often:'Every 3 years',file:'Data centre 2025.pdf',checks:[ok('Independent assessor','Page 1')]}),
 rec('outages','OUT-03','Payment switch','Technology',0,{system:'Payment switch',mins:52,live:true,hit:8,when:'Today'}),
 rec('outages','OUT-02','Customer app','Technology',1,{system:'Customer app',mins:140,live:false,hit:12,when:'9 days ago'}),
 rec('outages','OUT-01','Payment switch','Technology',3,{system:'Payment switch',mins:95,live:false,hit:3,when:'4 months ago',cause:'A certificate expired. Dates are now watched.'}),
 rec('changes','CHG-01','Move app backups to public cloud','Technology',2,{kind:'Cloud',route:'Consult BNM first',why:'First use of public cloud for a critical system.',rule:'RMiT Part C, 17',risks:['Data location','Leaving the provider','Who holds the keys'],ai:'Drafted from the proposal and the vendor’s certificates.',src:['Proposal','ISO 27001 certificate']}),
 rec('changes','CHG-02','AI chat helper in the app','Customer Service',1,{kind:'AI',route:'Not needed',why:'Answers general questions only. It gives no advice and sees no account data.',rule:'RMiT Appendix 9',risks:['Wrong answers','Customer data in chats'],ai:'Drafted from the proposal.',src:['Proposal']}),
 rec('changes','CHG-03','New reload partner','Operations',4,{kind:'Digital service',route:'Not needed',why:'Same service, new partner.',rule:'RMiT Part C, 16',risks:['Partner outage'],ai:'',src:[]}),

 rec('requests','ORQ-01','Backup hosting for the payment switch','Technology',5,{plain:'We need a second site to run the payment switch if the first one fails.',isout:'Yes. A vendor would run a service we would otherwise run ourselves.',material:true,vendor:'CloudHost Asia',cost:'RM 1.8 million a year',pr:'PR-20418',dd:[ok('Capacity and track record','Company profile, page 6'),ok('Finances','Audited accounts 2025'),ok('Controls','SOC 2 report, page 14'),miss('Continuity: back in 8 hours, we need 2','SOC 2 report, page 31'),ok('Location: Malaysia and Singapore','Contract draft, schedule 2'),ok('Access for us, auditors and BNM','Contract draft, clause 11'),ok('Data protection','ISO 27001 certificate'),miss('Subcontractors are not named','Not found in 6 documents'),miss('Concentration: already runs 2 critical systems','Vendor register')]}),
 rec('requests','ORQ-02','Extra call centre agents at peak times','Customer Service',10,{plain:'Agents from outside to answer calls during campaigns.',isout:'Yes. The vendor talks to our customers for us.',material:false,vendor:'CallDesk',cost:'RM 240,000 a year',pr:'PR-20377',exit:'Move the calls back to our own team within 2 weeks. The scripts stay ours.',dd:[ok('Capacity and track record','Company profile'),ok('Data protection','ISO 27001 certificate')],clauses:[ok('Audit rights','Clause 9.2'),ok('Access for BNM','Clause 9.4'),ok('Data only for this service','Clause 6'),ok('Continuity','Clause 12'),miss('Subcontracting needs our consent','Not found'),ok('Ending the contract','Clause 15')]}),
 rec('requests','ORQ-03','Payroll processing','Finance',1,{plain:'A company to calculate salaries and send payslips every month.',isout:'Yes. It is a regular task done for us, and it uses staff data.',material:null,cost:'RM 96,000 a year'}),
 rec('requests','ORQ-04','Penetration testing','Technology',13,{plain:'A specialist to test our systems once a year.',isout:'Yes.',material:false,vendor:'SecureTest',cost:'RM 180,000 a year',pr:'PR-20190',po:'PO-88121'}),
 rec('vendors','VEN-01','CloudHost Asia','Technology',0,{service:'Hosting of the payment switch',material:true,ends:today(236),score:null,news:'Reported an outage in Singapore last week. It lasted 3 hours.',exit:'Move to the second site within 30 days.',sla:'99.2% against 99.9%',inc:2},-4),
 rec('vendors','VEN-02','CallDesk','Customer Service',2,{service:'Customer hotline',material:false,ends:today(410),score:'Good',outcome:'Continue',exit:'Move calls to our own team.',sla:'96% against 95%',inc:0}),
 rec('vendors','VEN-03','SecureTest','Technology',2,{service:'Penetration testing',material:false,ends:today(150),score:'Good',outcome:'Continue',exit:'Use another tester.',sla:'On time',inc:0}),
 rec('vendors','VEN-04','PayLink','Finance',1,{service:'Card reload gateway',material:true,ends:today(520),score:'Weak',exit:'Switch to the second gateway in 10 days.',sla:'98.1% against 99.5%',inc:3}),
 rec('oplan','OPL-27','Outsourcing plan 2027','Risk',0,{rows:[['CloudHost Asia','Renew','Material','Quarter 3'],['Backup hosting','New','Material','Quarter 1'],['SecureTest','Renew','Not material','Quarter 2'],['Payroll processing','New','To decide','Quarter 2']]},88),

 rec('aplan','APL-27','Audit plan 2027','Internal Audit',0,{q:[['Cyber security','Outsourcing'],['Business continuity tests'],['ESG figures','Reload reconciliation'],['Compliance function']],rank:[['Outsourcing',92,'2 material vendors with weak service, 1 breach'],['Cyber security',88,'Critical risk, 1 missing signature'],['Business continuity tests',81,'1 failed live run'],['ESG figures',55,'First year of reporting'],['Reload reconciliation',48,'2 small losses']],suggest:'Move “Business continuity tests” to quarter 1. The payment switch missed its target and is down today.'},12),
 rec('audits','AUD-01','User access audit','Technology',2,{have:14,need:17,rows:1284,odd:23,sum:'AI read all 1,284 access records. 23 leavers still had access more than one day after their last day.',steps:['Every leaver loses access within one day','Every new access has an approval','Powerful access is reviewed each quarter']}),
 rec('audits','AUD-02','Vendor management audit','Finance',0,{have:9,need:12,rows:0,odd:0,steps:['Every vendor in the register has a contract','Material vendors are reviewed every year','The PO came after the clearance']},18),
 rec('audits','AUD-03','Reload reconciliation audit','Finance',8,{have:6,need:6,rows:365,odd:0,sum:'All 365 daily reconciliations were complete.',steps:['Done every day','Differences are explained']}),
 rec('findings','FND-07','Backup tests are not recorded','Technology',2,{from:'AUD-00 · Data backup audit',sev:'Medium',action:'Record every test in Noventra.'},6),
 rec('findings','FND-08','Two vendor contracts have no BNM access clause','Finance',0,{from:'AUD-00 · Contract audit',sev:'High',action:'Amend both contracts.'},-3),

 rec('topics','TOP-01','Climate and energy','Technology',3,{group:'Environment',target:'30% less emissions by 2030',why:'Data centres use the most energy.',score:[5,4]}),
 rec('topics','TOP-02','Fair access to payments','Operations',2,{group:'Social',target:'All key screens usable with a screen reader',why:'Customers with disabilities raised it most often.',score:[4,5]}),
 rec('topics','TOP-03','Vendor conduct','Procurement',1,{group:'Governance',target:'All material vendors sign the code of conduct',why:'Vendors handle customer data and critical systems.',score:[4,4]}),
 rec('topics','TOP-04','Staff training','Human Resources',0,{group:'Social',target:'24 hours a person each year',why:'Named in the staff survey.',score:[3,3],ai:'Suggested from the staff survey and what similar companies report.',src:['Staff survey 2026']}),
 rec('esgdata','ESG-01','Electricity, quarter 4','Technology',2,{val:182400,unit:'kWh',last:141200,scope:2,odd:'29% higher than last quarter. Is a second meter included?',file:'TNB bills Q4.pdf'}),
 rec('esgdata','ESG-02','Generator diesel, quarter 4','Operations',0,{val:1240,unit:'litres',last:1180,scope:1,file:'Diesel receipts.pdf'},8),
 rec('esgdata','ESG-03','Training hours, quarter 4','Human Resources',1,{val:5.2,unit:'hours a person',last:4.9,file:'Training log.pdf'}),
 rec('esgdata','ESG-04','Vendor emissions 2026','Procurement',3,{val:640,unit:'tonnes CO2e',last:655,scope:3,file:'Vendor answers.pdf'}),
 rec('esgrep','REP-26','Sustainability report 2026','Sustainability',0,{claims:[ok('We used 6% less electricity than in 2025','ESG-01, verified figures'),ok('All staff had training in 2026','ESG-03, training log'),miss('Our data centre runs on green energy','No proof found. Add the certificate or remove the claim'),ok('Two of three material vendors signed the code','Vendor register')]},40),

 rec('packs','PCK-01','Board pack, January 2027','Risk',1,{lines:[['Continuity','red','The payment switch took 3.1 hours to come back in the test. The target is 2.'],['Technology','red','The customer app was down for 140 minutes. The limit for one incident is 120.'],['Outsourcing','amber','CloudHost Asia ends in 8 months and its review is late.'],['Audit','amber','1 finding is overdue: contracts without a BNM access clause.'],['ESG','green','Data for the 2026 report is on time.'],['Rules','amber','1 rule change is waiting for owners.']],asks:['Approve backup hosting with CloudHost Asia, or ask for a second vendor','Accept the payment switch target of 2 hours until the retest']},11),
 rec('packs','PCK-00','Board pack, October 2026','Risk',4,{lines:[['Continuity','green','All tests passed.'],['Technology','amber','1 outage of 95 minutes.']],asks:['Approve the 2027 risk appetite']}),
 rec('decisions','DEC-04','Find a second hosting vendor for critical systems','Procurement',0,{from:'Board pack, October 2026',kind:'Ask for more'},9),
 rec('decisions','DEC-03','Review staff access every quarter','Technology',1,{from:'Board pack, October 2026',kind:'Approve'}),
 rec('urgent','URG-01','Payment switch down, 8% of customers affected','Technology',0,{from:'Outage OUT-03',why:'More than 5% of customers are affected and a critical service has stopped.',draft:'The payment switch stopped at 14:34 today. About 8% of customers cannot pay. The team is moving to the second site. BNM will be told within the 2-hour limit. Next update at 17:00.'},0),

 rec('rules','RUL-01','Penetration tests twice a year','Compliance',1,{policy:'Technology rule, new version',old:['Carry out a penetration test ','at least once a year','.'],neu:['Carry out a penetration test ','at least every six months','.'],page:54,left:62,hits:[['Control','Penetration testing of critical systems','Once a year → every 6 months','Technology','Change'],['SOP','IT Security SOP, section 4.2','Still says “once a year”','Technology','Change'],['Control test','Penetration test evidence','Yearly → half-yearly','Technology','Change'],['Contract','SecureTest, clause 7.1','Pays for one test a year','Procurement','Change'],['Risk','Cyber attack on the payment app','Rate again','Risk','Look again'],['Audit plan','Cyber security audit','Add the new frequency','Internal Audit','Look again'],['KRI','Security tests overdue','The limit still fits','Risk','No change']]}),
 rec('rules','RUL-02','Tell BNM about the first public cloud','Compliance',0,{policy:'Technology rule, new version',old:['Consult the Bank ','before using','  public cloud for critical systems.'],neu:['Consult the Bank ','at least 3 months before using',' public cloud for critical systems.'],page:71,left:62,hits:[['Change','Move app backups to public cloud','Consultation needs an earlier date','Technology','Change'],['SOP','Cloud policy, section 2','No time limit written','Technology','Change']]}),
 rec('issues','ISS-31','Customer app outage above 120 minutes','Technology',0,{from:'Outage OUT-02',why:'The service was down for 140 minutes. The limit for one incident is 120.',src:['outages','OUT-02']},4),
 rec('issues','ISS-29','An expired certificate stopped payments','Technology',2,{from:'Outage OUT-01',why:'The payment switch was down for 95 minutes.',src:['outages','OUT-01'],owner:'Ravi Menon',what:'A security certificate ran out at night, so the switch refused every payment.',cause:'Nobody was watching the end dates.',locked:today(-40),acts:[
  {id:'a1',text:'List every certificate with its end date',owner:'Tan Hui Min',unit:'Technology',due:today(-20),done:today(-24),note:'All 46 certificates are listed.',file:'Certificate list.pdf'},
  {id:'a2',text:'Send an alert 60 days before a certificate ends',owner:'Ravi Menon',unit:'Technology',due:today(6)},
  {id:'a3',text:'Ask vendors for the end dates of their certificates',owner:'Kavitha Nair',unit:'Procurement',due:today(-2),ext:{to:today(12),why:'Two of nine vendors have not replied.'}}]},6),
 rec('issues','ISS-28','Settlement engine cannot meet the service target','Finance',3,{from:'Chain check, BIA-04',why:'The settlement engine needs 16 hours. The service is promised back in 12.',src:['bia','BIA-04'],owner:'Zul Ariffin',what:'The backup is restored from tape, so it takes too long.',cause:'The engine has no second copy that is ready to run.',locked:today(-60),acts:[
  {id:'a1',text:'Set up a second copy of the engine',owner:'Ravi Menon',unit:'Technology',due:today(-10),done:today(-12),note:'The second copy is running.',file:'Second copy.pdf'},
  {id:'a2',text:'Test the settlement from the second copy',owner:'Zul Ariffin',unit:'Finance',due:today(-3),done:today(-4),note:'It took 7.5 hours.',file:'Settlement test.pdf'}]},14),
 rec('issues','ISS-22','PayLink action plan','Finance',4,{from:'Vendor review VEN-04',why:'Risk decided: continue with an issue. Service was 98.1% against 99.5%.',src:['vendors','VEN-04'],owner:'Zul Ariffin',what:'Card reloads failed on three evenings in October.',cause:'PayLink did not add capacity before a campaign.',locked:today(-70),acts:[
  {id:'a1',text:'PayLink adds capacity before each campaign',owner:'Kavitha Nair',unit:'Procurement',due:today(-15),done:today(-16),note:'Agreed in writing.',file:'PayLink letter.pdf'},
  {id:'a2',text:'Check a weekly service report',owner:'Zul Ariffin',unit:'Finance',due:today(-8),done:today(-9),note:'4 weekly reports are in.',file:'Weekly reports.pdf'}]},-2)],
 links:[
 {id:'L1',policy:'Risk Management in Technology',para:'10.32',sg:'S',text:'Limits on unplanned downtime of critical systems',control:'Downtime monitoring of critical systems',owner:'Technology',why:'Both speak about minutes of downtime for critical systems.',state:'suggested'},
 {id:'L2',policy:'Risk Management in Technology',para:'11.16',sg:'S',text:'A cyber drill every year',control:'Yearly cyber drill',owner:'Technology',why:'Same activity and same frequency.',state:'suggested'},
 {id:'L3',policy:'Business Continuity Management',para:'9.9',sg:'S',text:'Impact assessment at least once a year',control:'Yearly business impact assessment',owner:'Risk',why:'Same activity and same frequency.',state:'linked'},
 {id:'L4',policy:'Business Continuity Management',para:'10.5',sg:'S',text:'Telling BNM within the time limit',control:'Incident notice to BNM',owner:'Risk',why:'The control names the same time limits.',state:'linked'},
 {id:'L5',policy:'Electronic Money',para:'18.2',sg:'S',text:'BNM approval before a material outsourcing deal',control:'Hold on contract and PO',owner:'Risk',why:'The control stops signing until BNM has approved.',state:'suggested'},
 {id:'L6',policy:'Electronic Money',para:'18.6',sg:'S',text:'A plan if the vendor stops suddenly',control:'Exit plan before signing',owner:'Risk',why:'Both ask for a plan to end or replace a vendor.',state:'suggested'},
 {id:'L7',policy:'Risk Management in Technology',para:'14.2',sg:'S',text:'Network assessment every three years',control:'',owner:'',why:'No control in the library speaks about network assessments.',state:'none'}]}}

/* ---------- starting a new record ---------- */
const UNITS=['Operations','Finance','Customer Service','Technology','Risk','Procurement'];

const names=(db:Db,page:string)=>[...new Set(db.recs.filter(r=>r.page===page).map(r=>r.title))];
const make=(page:string,pre:string,title:string,bu:string,due:number|undefined,d:Bag):Rec=>{const id=uid();return {id,page,ref:pre+'-'+(n%100+10),title,bu,stage:0,due:due===undefined?undefined:today(due),trail:[],d}};
const NONE='None',LATER='Not in the list yet';
/** Recovery hours already recorded for a system or a vendor, from other services. */
const known=(db:Db,k:'sys'|'ven',name:string)=>db.recs.find(r=>r.page==='bia'&&r.d[k]?.[0]===name)?.d[k][1]??null;
export type Start={btn:string;text:string;any?:boolean;fields:(db:Db)=>Field[];make:(db:Db,v:Values)=>Rec};
export const START:Record<string,Start>={
 bia:{btn:'Start a new BIA',text:'For a service that has no impact assessment yet. You set the impact and the targets next.',fields:db=>[{name:'title',label:'Service',kind:'text',required:true},{name:'plain',label:'What does it do for customers?',kind:'area',required:true},pick('bu','Business unit',UNITS),pick('sys','Main system it runs on',[...names(db,'systems'),LATER]),pick('ven','Main vendor it depends on',[...names(db,'vendors'),NONE])],
  make:(db,v)=>make('bia','BIA',v.title,v.bu,30,{plain:v.plain,why:'New service',mtd:null,rto:null,grow:TIMES.map(t=>[t,0]),sys:[v.sys,known(db,'sys',v.sys)],ven:[v.ven,known(db,'ven',v.ven)],ai:'',src:[]})},
 plans:{btn:'Start a new plan',text:'Choose the service it protects. You upload the plan next.',fields:db=>[{name:'title',label:'Plan name',kind:'text',required:true},pick('kind','Kind of plan',['Business continuity plan','Disaster recovery plan','Crisis management plan']),pick('service','Service it protects',[...names(db,'bia'),'Whole company']),pick('bu','Business unit',UNITS)],
  make:(_,v)=>make('plans','PLN',v.title,v.bu,30,{kind:v.kind,service:v.service,why:'New plan',doc:{ver:'1.0',date:today()},parts:[miss('Who decides and who acts','Not written yet'),miss('Steps to bring the service back','Not written yet'),miss('How to go back','Not written yet'),miss('People and vendors to call','Not written yet')]})},
 tests:{btn:'Plan a test',text:'Choose the service. The target comes from its impact assessment.',fields:db=>[{name:'title',label:'Test name',kind:'text',required:true},pick('service','Service',db.recs.filter(r=>r.page==='bia'&&r.d.rto).map(r=>r.title)),pick('how','How',['Desk exercise','Live run on a business day']),{name:'by',label:'Test date',kind:'date',required:true,min:today(),initial:today(30)}],
  make:(db,v)=>{const b=db.recs.find(r=>r.page==='bia'&&r.title===v.service)!;return {...make('tests','TST',v.title,b.bu,undefined,{service:v.service,how:v.how,rto:b.d.rto,actual:null}),due:v.by}}},
 systems:{btn:'Add a system',text:'One list, used by continuity, outsourcing and audit.',fields:db=>[{name:'title',label:'System',kind:'text',required:true},pick('bu','Owner',UNITS),pick('vendor','Vendor',['In-house',...names(db,'vendors')]),pick('runs','Service that runs on it',[...names(db,'bia'),NONE]),{name:'age',label:'Age',kind:'text',required:true},{name:'end',label:'Support ends',kind:'text',required:true}],make:(_,v)=>make('systems','SYS',v.title,v.bu,14,{critical:null,vendor:v.vendor,age:v.age,runs:v.runs,end:v.end})},
 changes:{btn:'Propose a change',text:'A new or changed service, cloud or AI use.',fields:()=>[{name:'title',label:'Change',kind:'text',required:true},pick('kind','Kind',['Digital service','Cloud','AI','System change']),{name:'why',label:'What changes, and why?',kind:'area',required:true},pick('bu','Business unit',UNITS)],make:(_,v)=>make('changes','CHG',v.title,v.bu,14,{kind:v.kind,why:v.why,route:'Technology risk decides',rule:'Not checked yet',risks:[],ai:'',src:[]})},
 requests:{btn:'Raise a request',text:'In plain words. You do not need to know if it is outsourcing.',fields:()=>[{name:'title',label:'What do you need?',kind:'text',required:true},{name:'plain',label:'What will the vendor do for us?',kind:'area',required:true},{name:'cost',label:'Expected cost',kind:'text',required:true},pick('bu','Business unit',UNITS)],make:(_,v)=>make('requests','ORQ',v.title,v.bu,undefined,{plain:v.plain,cost:v.cost,material:null,isout:'In the real system, AI answers this from the text of your request.'})},
 issues:{btn:'Report an issue',text:'Anyone can report one. The unit that owns it then adds the cause and the plan.',any:true,fields:()=>[{name:'title',label:'Issue',kind:'text',required:true},{name:'what',label:'What happened?',kind:'area',required:true},pick('bu','Unit that must fix it',UNITS)],make:(_,v)=>make('issues','ISS',v.title,v.bu,5,{from:'Reported by hand',what:v.what})}};
/** Opens an approved impact assessment or plan again. The approved one stays in force until the new one is approved. */
export const REVIEW:Record<string,{btn:string;done:string}>={bia:{btn:'Start the review',done:'Review started. Update the impact and the targets'},plans:{btn:'Update the plan',done:'New version started. The approved one stays in force'}};
export const WHY=['Yearly review','Big change','After an incident','Another reason'];
/** Opens a review 60 days before its date, without anyone asking. */
export const wake=(db:Db):Db=>db.recs.filter(r=>REVIEW[r.page]&&!current(r)&&r.d.next&&r.d.next<=today(60)).reduce((a,r)=>{const o=reopen(a,r,WHY[0]);return {...o,recs:o.recs.map(x=>x.id===r.id?{...x,trail:[...x.trail,{step:WHY[0],decision:'opened by itself',by:'Noventra',at:new Date().toISOString()}]}:x)}},db);
export function reopen(db:Db,r:Rec,why:string):Db{const up=(x:string)=>{const [a,b]=x.split('.').map(Number);return a+'.'+(b+1)};
 return patch({...db,recs:db.recs.map(x=>x.id===r.id?{...x,stage:0,due:today(30)}:x)},r.id,r.page==='bia'?{why,prev:[r.d.mtd,r.d.rto]}:{why,doc:{...r.d.doc,ver:up(r.d.doc.ver),date:today(),old:[[r.d.doc.ver,'In force. Approved '+day(r.d.approved)],...(r.d.doc.old||[]).map((o:string[])=>[o[0],'Replaced'])]}})}
/* ---------- reminders ---------- */
const plus=(d:string,n:number)=>new Date(Date.parse(d)+n*864e5).toISOString().slice(0,10);
export type Note={on:string;who:string;what:string};
/** Who is told, and when. Every date can be set by the client in Setup. */
export function reminders(r:Rec):Note[]{
 const chase=(due:string,who:string,what:string,before:number[]):Note[]=>[...before.map(n=>({on:plus(due,-n),who,what:what+': '+n+(n===1?' day left':' days left')})),{on:due,who,what:what+': due today'},{on:plus(due,1),who:'Head of department',what:what+': overdue'},{on:plus(due,15),who:'Head of Risk',what:what+': still overdue'}];
 if(REVIEW[r.page]&&r.d.next)return [{on:plus(r.d.next,-60),who:'Business unit and HOD',what:'The review opened by itself'},...chase(r.d.next,'Business unit','Yearly review',[30,14,7])];
 if(r.page!=='issues'||!current(r))return [];
 if(r.stage===0)return r.due?[{on:plus(r.due,-5),who:'Business unit',what:'New issue. Open it within 5 days'},...chase(r.due,'Business unit','Open the issue',[2])]:[];
 return r.stage===2?acts(r).filter(a=>!a.done).flatMap(a=>chase(a.due,a.owner,a.text,[14,7,1])).sort((a,b)=>a.on.localeCompare(b.on)):[]}
