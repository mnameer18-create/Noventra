/** Everything the Dashboard counts. Each number on the page is the length of a list from this file, so it can always be opened. */
export type Rec={kind:'gap'|'cet'|'cim';id:string;title:string;finding_id?:string;action_id?:string|null;schedule_id?:string;no?:number;clause?:string|null;text?:string|null;pd?:string|null;type?:'S'|'G'|null;bu?:string|null;severity?:string|null;
 posture?:string|null;assessed_bu?:string|null;position_only?:boolean;status:string;created:string;due?:string|null;decided?:string|null;level?:0|1|2|null;frequency?:string;retest?:boolean;extensions?:{on:string;approved:boolean;approved_on?:string|null;status:string}[]};
export type Submission={id:string;pd?:string|null;title:string;regulator:string;due:string;status:'required'|'submitted';submitted_on?:string|null;reference?:string|null};
export type Item={id:string;size:'s'|'m'|'l'};
export type Layout={id:string;name:string;view:View;items:Item[];active:boolean};
export type View='exec'|'queue'|'audit';
export type Records={as_of:string;today:string;scope:'all'|'business_unit';business_unit_id?:string|null;regulator?:string|null;units:{id:string;name:string;officer?:string|null}[];documents:{id:string;title:string;code?:string|null}[];
 client?:string|null;items:Rec[];tests:(Omit<Rec,'status'>&{result:string})[];issues:Rec[];submissions:Submission[]|null;escalation:{hod:number;head:number};layouts:Layout[]};
export type Filters={pd:string;type:string;bu:string;officer:string;severity:string;status:string;from:string;to:string;preset:string};
export const NO_FILTERS:Filters={pd:'',type:'',bu:'',officer:'',severity:'',status:'',from:'',to:'',preset:''};

export const STATUS:Record<string,{label:string;tone:string;icon:string}>={open:{label:'Open',tone:'info',icon:'circle'},awaiting_bu:{label:'Awaiting BU',tone:'info',icon:'circle'},returned:{label:'Returned',tone:'warning',icon:'uturn'},hod:{label:'Awaiting HOD',tone:'ai',icon:'clock'},
 compliance:{label:'Awaiting Compliance',tone:'info',icon:'clock'},head:{label:'Awaiting Head of Compliance',tone:'info',icon:'clock'},verified:{label:'Verified',tone:'success',icon:'shield'},closed:{label:'Closed',tone:'',icon:'lock'},not_applicable:{label:'Not applicable',tone:'outline',icon:'slash'},
 not_assessed:{label:'Not assessed yet',tone:'outline',icon:'circle'},due:{label:'Due',tone:'warning',icon:'clock'},passed:{label:'Passed',tone:'success',icon:'check'},failed:{label:'Failed',tone:'danger',icon:'x'}};
export const POSTURE=[{key:'compliant',label:'Compliant',cls:'nv-fill-compliant'},{key:'remediated',label:'Fixed and verified',cls:'nv-fill-fixed'},{key:'partially_compliant',label:'Partially compliant',cls:'nv-fill-partial'},{key:'non_compliant',label:'Non-compliant',cls:'nv-fill-non'},{key:'not_applicable',label:'Not applicable',cls:'nv-fill-na'},{key:'not_assessed',label:'Not assessed yet',cls:'nv-fill-muted'}];
export const SEVERITY=[{key:'critical',label:'Critical'},{key:'high',label:'High'},{key:'medium',label:'Medium'},{key:'low',label:'Low'}];
const OPEN=['open','awaiting_bu','returned','hod','compliance','head'];
export const isOpen=(r:Rec)=>OPEN.includes(r.status);
export const isOverdue=(r:Rec)=>r.level!=null;
export const withCompliance=(r:Rec)=>r.status==='compliance'||r.status==='head';

/** Tests arrive with a result; the page uses one status list for every kind of record. */
export function records(d:Records):{items:Rec[];tests:Rec[];issues:Rec[]}{return {items:d.items,issues:d.issues,tests:d.tests.map(({result,...t})=>({...t,status:result==='submitted'?'compliance':result}))}}
export function matches(r:Rec,f:Filters,officerOf:(bu?:string|null)=>string|null|undefined,opt:{status?:boolean;dates?:boolean}={}):boolean{
 if(f.pd&&r.pd!==f.pd)return false;if(f.type&&r.type!==f.type)return false;if(f.bu&&r.bu!==f.bu)return false;
 if(f.officer&&officerOf(r.bu)!==f.officer)return false;if(f.severity&&r.severity!==f.severity)return false;
 if(f.status&&opt.status!==false){if(f.status==='overdue'){if(!isOverdue(r))return false}else if(r.status!==f.status)return false}
 // Work that is still open is never hidden by the start of a period: an old overdue item is still overdue. Finished work counts when it was opened, a test when it was decided.
 if((f.from||f.to)&&opt.dates!==false){const waiting=isOpen(r)||isOverdue(r)||r.status==='due'||r.status==='not_assessed',on=r.kind==='cet'?r.decided||r.created:r.created;if((f.to&&!(r.kind==='cet'&&r.status==='due')&&on>f.to)||(f.from&&!waiting&&on<f.from))return false}
 return true}
export const activeFilters=(f:Filters)=>(['pd','type','bu','officer','severity','status'] as const).filter(k=>f[k]).length+(f.from||f.to?1:0);

const by=(a:Rec,b:Rec)=>(b.level??-1)-(a.level??-1)||(a.due||'9999').localeCompare(b.due||'9999');
/** The compliance position is about clauses, so only the document, clause type, unit and officer filters apply to it. A clause belongs to the unit that was assessed, whoever fixes the gap. */
export const inPosition=(r:Rec,f:Filters,officerOf:(bu?:string|null)=>string|null|undefined)=>!!r.posture&&(!f.pd||r.pd===f.pd)&&(!f.type||r.type===f.type)&&(!f.bu||r.assessed_bu===f.bu)&&(!f.officer||officerOf(r.assessed_bu)===f.officer);
/** A gap confirmed by Compliance that is not closed yet. */
export const openGap=(r:Rec)=>isOpen(r)&&(!!r.action_id||['partially_compliant','non_compliant'].includes(r.posture||''));
/** What the signed-in person has to do next. */
export function myQueue(role:string|null,all:Rec[],today:string):Rec[]{const soon=addDays(today,30);
 const mine=(r:Rec)=>{switch(role){
  case 'bu_maker':return r.kind==='cet'?r.status==='due'&&(r.retest||(r.due||'')<=soon):(r.kind==='cim'||!!r.action_id)&&['open','returned','awaiting_bu'].includes(r.status);
  case 'bu_head':return r.status==='hod';
  case 'compliance_executive':return r.status==='not_assessed'||(r.status==='compliance'&&(r.kind==='cet'||!r.action_id)&&r.kind!=='cim');
  case 'compliance_manager':return r.status==='compliance';
  case 'head_compliance':return r.status==='head'||r.status==='compliance';default:return false}};
 return all.filter(mine).sort(by)}
export const priority=(rows:Rec[])=>rows.filter(isOpen).sort((a,b)=>(b.level??-1)-(a.level??-1)||rank(a)-rank(b)||(a.due||'9999').localeCompare(b.due||'9999'));
const rank=(r:Rec)=>{const i=SEVERITY.findIndex(s=>s.key===r.severity);return i<0?9:i};

export function addDays(d:string,n:number){const t=new Date(d+'T00:00:00Z');t.setUTCDate(t.getUTCDate()+n);return t.toISOString().slice(0,10)}
export const daysBetween=(a:string,b:string)=>Math.round((Date.parse(b+'T00:00:00Z')-Date.parse(a+'T00:00:00Z'))/864e5);
export const monthEnd=(d:string)=>new Date(Date.UTC(+d.slice(0,4),+d.slice(5,7),0)).toISOString().slice(0,10);
export function lastMonths(today:string,n=12){const y=+today.slice(0,4),m=+today.slice(5,7)-1;return Array.from({length:n},(_,i)=>new Date(Date.UTC(y,m-(n-1-i),1)).toISOString().slice(0,7))}
export function lastQuarters(today:string,n=4){const q=+today.slice(0,4)*4+Math.floor((+today.slice(5,7)-1)/3);return Array.from({length:n},(_,i)=>{const x=q-(n-1-i),y=Math.floor(x/4),k=x%4;const from=`${y}-${String(k*3+1).padStart(2,'0')}-01`;return {label:`Q${k+1} ${y}`,from,to:monthEnd(`${y}-${String(k*3+3).padStart(2,'0')}-01`)}})}
export function presetRange(k:string,today:string):{from:string;to:string}{const y=today.slice(0,4),m=+today.slice(5,7);
 if(k==='30')return {from:addDays(today,-30),to:today};if(k==='qtd')return {from:lastQuarters(today,1)[0].from,to:today};if(k==='half')return {from:y+(m>6?'-07-01':'-01-01'),to:today};
 if(k==='ytd')return {from:y+'-01-01',to:today};if(k==='12m')return {from:addDays(today,-364),to:today};return {from:'',to:''}}

/** One cell of a CSV file. Text that starts like a formula is made harmless before it reaches Excel. */
export function csvCell(v:unknown){const s=v==null?'':String(v),x=/^[=+\-@\t\r]/.test(s)&&!/^-?\d+(\.\d+)?$/.test(s)?"'"+s:s;return '"'+x.replace(/"/g,'""')+'"'}
