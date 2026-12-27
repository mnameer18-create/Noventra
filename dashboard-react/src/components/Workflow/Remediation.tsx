import {ExplainAction} from '../Ai';
import {useMemo,useState} from 'react';
import {ClauseTag} from '../Shared';
import {Due,Facts,FileRow,FormSheet,Gate,History,Returned,PageHead,Queue,SearchBox,StatusPill,States,Steps,Tiles,day,severityTone,stepsFrom,today,takeFocus,useLoad,useToast,words,type FileRef,type FormSpec,type PageContext,type TrailEntry} from './lib';

type Submission={submission_id:string;round:number;response_type:string;note?:string;stage:string;submitted_at:string;file?:FileRef;trail:TrailEntry[]};
type Extension={extension_id:string;current_due_date:string;requested_due_date:string;reason:string;status:string;stage:string;past_effective_date?:boolean|null;pd_effective_date?:string|null;trail:TrailEntry[]};
type Action={action_id:string;title:string;description?:string;severity:string;status:string;business_unit?:string;effective_due_date?:string;days_overdue:number;clause_number?:string;classification?:string;document_title?:string;waiting_for?:string|null;submissions:Submission[];extensions:Extension[];old_evidence:{evidence_id:string;title?:string;file_name?:string;storage_path?:string}[];available_actions:string[]};
type Data={counts:Record<string,number>;actions:Action[]};
const FREQ=['monthly','quarterly','half_yearly','yearly'].map(value=>({value,label:words(value)}));
const isDone=(a:Action)=>a.status==='closed'||a.status==='cancelled';
const test:Record<string,(a:Action)=>boolean>={all:()=>true,mine:a=>a.available_actions.length>0,open:a=>!isDone(a),hod:a=>a.submissions[0]?.stage==='hod_review',compliance:a=>a.submissions[0]?.stage==='compliance_review',overdue:a=>a.days_overdue>0,extension:a=>a.extensions.some(x=>x.status==='pending'),closed:a=>a.status==='closed'};
function warning(x:{past_effective_date?:boolean|null;pd_effective_date?:string|null}){return x.past_effective_date?'Warning: the new date is after the policy document takes effect ('+day(x.pd_effective_date)+').':x.past_effective_date==null?'The policy document’s effective date is not recorded.':''}

export default function Remediation({ctx}:{ctx:PageContext}){
 const [landed]=useState(takeFocus);const load=useLoad<Data>(ctx,'get_remediation_workflow_v1');const [filter,setFilter]=useState('all'),[q,setQ]=useState(''),[sel,setSel]=useState(landed),[form,setForm]=useState<FormSpec|null>(null);const toast=useToast();
 const items=useMemo(()=>(load.data?.actions||[]).filter(test[filter]||test.all).filter(a=>!q||[a.title,a.business_unit,a.document_title,a.clause_number].join(' ').toLowerCase().includes(q.toLowerCase())),[load.data,filter,q]);
 const a=items.find(x=>x.action_id===sel)||(sel&&sel===landed&&filter==='all'&&!q?undefined:items[0]);const c=load.data?.counts||{};
 return <div className="nv-wf"><PageHead eyebrow="Remediation" title="Remediation & Evidence" text="The BU owner responds, the HOD checks, Compliance decides. Every step and comment is recorded."/>
  <Gate load={load} title="Remediation">
   <Tiles active={filter} onPick={setFilter} items={[{key:'open',label:'Open actions',value:c.open},{key:'hod',label:'Awaiting HOD',value:c.awaiting_hod},{key:'compliance',label:'Awaiting Compliance',value:c.awaiting_compliance},{key:'overdue',label:'Overdue',value:c.overdue},{key:'extension',label:'Extension requests',value:c.pending_extensions}]}/>
   <div className="nv-split">
    <Queue title={filter==='mine'?'Waiting for me':'Action queue'} items={items} idOf={x=>x.action_id} selected={a?.action_id} onSelect={setSel} empty={filter==='all'&&!q?'Actions appear here when Compliance confirms a gap.':'No action matches this filter.'}
     filters={<><SearchBox label="Search actions" value={q} onChange={setQ}/><div className="nv-chip-row" role="group" aria-label="Show">{[['all','All'],['mine','Waiting for me'],['closed','Closed']].map(([k,l])=><button type="button" key={k} className={'nv-chip'+(filter===k?' nv-chip--active':'')} aria-pressed={filter===k} onClick={()=>setFilter(k)}>{l}</button>)}</div></>}
     render={x=><><span className="nv-qitem-top"><StatusPill label={isDone(x)?words(x.status):'Awaiting '+(x.waiting_for||'BU owner').replace('BU owner','BU')} tone={isDone(x)?'success':'info'}/><StatusPill label={words(x.severity)} tone={severityTone(x.severity)}/></span><span className="nv-qitem-title">{x.title}</span><span className="nv-qitem-meta"><span>{x.business_unit||'No Business Unit'}</span>{!isDone(x)&&<Due date={x.effective_due_date} overdue={x.days_overdue}/>}</span></>}/>
    {a?<Detail key={a.action_id} a={a} ctx={ctx} open={setForm}/>:<section className="nv-glass nv-split-main"><States state="empty" title="Nothing selected" detail={sel?"This action is not in your list. Search for its title, or choose one from the queue.":"Choose an action from the queue."}/></section>}
   </div></Gate>
  {form&&<FormSheet spec={form} ctx={ctx} onClose={()=>setForm(null)} onDone={m=>{setForm(null);toast.show(m);void load.reload()}}/>}{toast.node}</div>;
}
function Detail({a,ctx,open}:{a:Action;ctx:PageContext;open:(f:FormSpec)=>void}){
 const s=a.submissions[0],x=a.extensions[0],can=(n:string)=>a.available_actions.includes(n);
 const respond:FormSpec={title:'Respond to this action',intro:<p>{a.title}</p>,submit:'Send to HOD',done:'Response sent to the HOD',fields:[
   {name:'type',label:'Your response',kind:'radio',required:true,initial:'remediated',options:[{value:'remediated',label:'We have fixed it'},{value:'claimed_compliant',label:'Already compliant'}]},
   {name:'note',label:'What was done, or why it is already compliant',kind:'area',required:true},{name:'file',label:'Evidence',kind:'pdf',required:true}],
  run:(v,f)=>ctx.call('submit_remediation_response_v1',{p_action_id:a.action_id,p_response_type:v.type,p_note:v.note,p_file:f})};
 const hod=(ok:boolean):FormSpec=>({title:ok?'Verify this response':'Return to the BU owner',submit:ok?'Verify and send to Compliance':'Return',danger:!ok,done:ok?'Verified. Now with Compliance':'Returned to the BU owner',fields:[{name:'comment',label:'Comment',kind:'area',required:!ok}],run:v=>ctx.call('review_remediation_hod_v1',{p_submission_id:s.submission_id,p_decision:ok?'verified':'returned',p_comment:v.comment||null})});
 const review:FormSpec={title:'Compliance review',submit:'Save decision',danger:v=>v.decision==='rejected',done:'Decision saved',fields:[
   {name:'decision',label:'Decision',kind:'radio',required:true,options:[{value:'verified',label:'Verified, close'},{value:'verified_cet',label:'Verified, test regularly'},{value:'rejected',label:'Reject'}]},
   {name:'freq',label:'How often should this control be tested?',kind:'select',options:FREQ,required:true,show:v=>v.decision==='verified_cet'},
   {name:'first',label:'First test due',kind:'date',min:today(1),show:v=>v.decision==='verified_cet',help:'Leave empty to use one full cycle from today.'},
   {name:'comment',label:'Comment',kind:'area',required:v=>v.decision==='rejected'}],
  run:v=>ctx.call('review_remediation_compliance_v1',{p_submission_id:s.submission_id,p_decision:v.decision,p_comment:v.comment||null,p_cet_frequency:v.freq||null,p_cet_first_due:v.first||null})};
 const extend:FormSpec={title:'Ask for more time',intro:<p>Current due date: <strong>{day(a.effective_due_date)}</strong>. The request goes to the HOD, then Compliance, then the Head of Compliance.</p>,submit:'Send request',done:'Extension request sent to the HOD',fields:[{name:'date',label:'New due date',kind:'date',required:true,min:[today(1),a.effective_due_date?new Date(Date.parse(a.effective_due_date+'T00:00:00Z')+864e5).toISOString().slice(0,10):''].sort().pop()},{name:'reason',label:'Reason',kind:'area',required:true}],
  run:v=>ctx.call('request_remediation_extension_live_v1',{p_action_id:a.action_id,p_requested_due_date:v.date,p_reason:v.reason})};
 const decideExt=(ok:boolean):FormSpec=>({title:ok?'Approve the extension':'Reject the extension',intro:<><p>New date requested: <strong>{day(x.requested_due_date)}</strong></p>{warning(x)&&<p className="nv-error-text">{warning(x)}</p>}</>,submit:ok?'Approve':'Reject',danger:!ok,done:ok?'Extension approved at your step':'Extension rejected',fields:[{name:'comment',label:'Comment',kind:'area',required:!ok}],run:v=>ctx.call('review_remediation_extension_live_v1',{p_extension_id:x.extension_id,p_decision:ok?'approved':'rejected',p_comment:v.comment||null})});
 const withdraw:FormSpec={title:'Withdraw the extension request',submit:'Withdraw',danger:true,done:'Extension request withdrawn',fields:[{name:'comment',label:'Reason',kind:'area',required:true}],run:v=>ctx.call('withdraw_remediation_extension_v1',{p_extension_id:x.extension_id,p_comment:v.comment})};
 const current=s?({hod_review:'hod',compliance_review:'compliance'} as Record<string,string>)[s.stage]||(/returned|rejected/.test(s.stage)?'bu':null):'bu';const paused=a.extensions.some(e=>e.status==='pending');
 return <section className="nv-glass nv-split-main nv-stack nv-wf-detail" id="nv-detail" aria-label="Action detail">
  <div><StatusPill label={isDone(a)?words(a.status):'Awaiting '+(a.waiting_for||'BU owner').replace('BU owner','BU')} tone={isDone(a)?'success':'info'}/><h2 className="text-title-3">{a.title}</h2><p className="text-callout nv-muted nv-row">{[a.document_title,a.clause_number&&'Clause '+a.clause_number].filter(Boolean).join(' · ')}{a.classification&&<ClauseTag classification={a.classification}/>}</p>{a.description&&<p className="text-body">{a.description}</p>}</div>
  <Facts items={[['Business Unit',a.business_unit||'Not set'],['Due date',a.days_overdue?<Due date={a.effective_due_date} overdue={a.days_overdue}/>:day(a.effective_due_date)],['Severity',<StatusPill label={words(a.severity)} tone={severityTone(a.severity)}/>],['Round',s?String(s.round):'Not started']]}/>
  {!isDone(a)&&<ExplainAction ctx={ctx} id={a.action_id}/>}
  {s&&<section className="nv-panel nv-panel--decision" aria-label="BU response"><h3 className="text-headline">BU response: {words(s.response_type).toLowerCase()}</h3>{s.note&&<p className="text-body">{s.note}</p>}<FileRow file={s.file} ctx={ctx}/></section>}
  {s&&!isDone(a)&&<Returned trail={s.trail}/>}
  {a.old_evidence.map(e=><div key={e.evidence_id} className="nv-panel"><FileRow ctx={ctx} label="Sent before the new process" file={e}/>{can('return_old_evidence')&&<button type="button" className="nv-btn" onClick={()=>open({title:'Return old evidence',intro:<p>The BU owner sends it again with the new form.</p>,submit:'Return',danger:true,done:'Returned to the BU owner',fields:[{name:'comment',label:'Comment',kind:'area',required:true}],run:v=>ctx.call('review_remediation_evidence_live_v1',{p_evidence_id:e.evidence_id,p_decision:'rejected',p_comment:v.comment})})}>Return for new submission</button>}</div>)}
  <div><h3 className="text-headline">Approval trail</h3><Steps label="Approval trail" steps={stepsFrom([{step:'bu',role:'BU owner',note:'PDF and note'},{step:'hod',role:'HOD',note:'If the HOD sent it, the Head of Compliance checks'},{step:'compliance',role:'Compliance',note:'Reject, verify, or verify and test regularly'}],s?.trail||[],isDone(a)||(paused&&current==='bu')?null:current)}/></div>
  {(can('submit_response')||can('hod_review')||can('compliance_review')||can('request_extension'))&&<div className="nv-row">
   {can('submit_response')&&<button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(respond)}>{s?'Respond again':'Respond'}</button>}
   {can('request_extension')&&<button type="button" className="nv-btn" onClick={()=>open(extend)}>Ask for more time</button>}
   {can('hod_review')&&<><button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(hod(true))}>Verify</button><button type="button" className="nv-btn" onClick={()=>open(hod(false))}>Return with comment</button></>}
   {can('compliance_review')&&<button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(review)}>Review and decide</button>}</div>}
  {x&&<div className="nv-wf-divider"><h3 className="text-headline">Extension to {day(x.requested_due_date)}: {words(x.status).toLowerCase()}</h3><p className="text-body">{x.reason}</p>{x.status==='rejected'&&<Returned trail={x.trail}/>}{x.status==='pending'&&warning(x)&&<p className="nv-error-text">{warning(x)}</p>}
   <Steps label="Extension approval" steps={stepsFrom([{step:'request',role:'BU owner',note:'Requested'},{step:'hod',role:'HOD',note:'Approve or reject'},{step:'compliance',role:'Compliance',note:'Accept or reject'},{step:'head_compliance',role:'Head of Compliance',note:'Final approval'}],x.trail.map(t=>t.step==='bu'?{...t,step:'request'}:t),x.status==='pending'?x.stage:null)}/>
   <div className="nv-row">{can('extension_review')&&<><button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(decideExt(true))}>Approve extension</button><button type="button" className="nv-btn" onClick={()=>open(decideExt(false))}>Reject</button></>}{can('withdraw_extension')&&<button type="button" className="nv-btn" onClick={()=>open(withdraw)}>Withdraw request</button>}</div></div>}
  <History entries={[...a.submissions.flatMap(z=>z.trail),...a.extensions.flatMap(z=>z.trail)]}/>
 </section>;
}
