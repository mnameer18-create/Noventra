import {useCallback,useEffect,useId,useRef,useState,type ReactNode} from 'react';
import {Icon,Sheet,States,StatusPill,type Tone} from '../Shared';

export type FileRef={file_name?:string;storage_path?:string;size_bytes?:number|null;uploaded_by?:string;uploaded_at?:string}|null;
export type TrailEntry={step:string;decision:string;comment?:string|null;by?:string|null;role?:string|null;at:string};
/** What every workflow page needs from the app shell. The shell owns sign-in and storage. */
export interface PageContext{
 role:string|null;permissions:string[];email:string;committees:string[];
 call:<T>(name:string,args?:Record<string,unknown>)=>Promise<T>;
 uploadPdf:(file:File,folder?:'evidence'|'regulatory'|'internal')=>Promise<{storage_path:string;file_name:string}>;
 openFile:(path:string)=>Promise<void>;
 go:(page:string)=>void;canPage:(page:string)=>boolean;reloadAccess:()=>Promise<void>;invite?:(email:string)=>Promise<string>;
 /** Asks the AI service. It never changes a record. */
 ai?:<T>(task:string,input:Record<string,unknown>)=>Promise<{request_id:string;question?:string|null;output:T;sources:{ref:string;kind:string;title:string;page?:number|null;id?:string|null}[]}>;
}
const dateOnly=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'Asia/Kuala_Lumpur'});
const dateTime=new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',hour:'2-digit',minute:'2-digit',timeZone:'Asia/Kuala_Lumpur'});
export function day(v?:string|null){if(!v)return 'Not set';const d=new Date(v.length===10?v+'T12:00:00+08:00':v);return Number.isNaN(d.getTime())?'Not set':dateOnly.format(d)}
export function moment(v?:string|null){if(!v)return '';const d=new Date(v);return Number.isNaN(d.getTime())?'':dateTime.format(d)}
export function today(offset=0){return new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kuala_Lumpur',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date(Date.now()+offset*864e5))}
export function plural(n:number,one:string,many=one+'s'){return n.toLocaleString('en-MY')+' '+(n===1?one:many)}
const WORDS:Record<string,string>={awaiting_bu:'Awaiting BU',hod_accept:'Awaiting HOD',open:'Open',hod_review:'Awaiting HOD',compliance_review:'Awaiting Compliance',half_yearly:'Half-yearly',retirement_requested:'Retirement requested',claimed_compliant:'Claimed compliant',verified_cet:'Verified, tested regularly',head_compliance:'Head of Compliance',bu:'BU owner',hod:'HOD',compliance:'Compliance',bu_head:'HOD',bu_maker:'BU owner',compliance_manager:'Compliance Manager',compliance_executive:'Compliance Executive',cet_test:'CET',remediation_action:'Remediation',control_issue:'Control Issue',register_contract:'Contract',register_vendor:'Vendor',register_system:'System',registers:'Registers',compliance_control:'Control',control_link:'Link',resilience_item:'Continuity and technology',resilience:'Continuity and technology',continuity_service:'Service impact',continuity_plan:'Continuity plan',tech_risk:'Technology Risk Officer',cet:'CET',cet_schedule:'Control testing plan',remediation_submission:'BU response',remediation_extension:'Extension',remediation_date_extension:'Extension',fix_submitted:'Fix sent',submitted:'Evidence sent',pass:'Passed',fail:'Failed',system:'Noventra',cet_test_:'CET',ai:'AI',gap_assessment_finding:'Gap finding',regulatory_document:'Policy document',regulatory_clause:'Clause',automation_setting:'Reminder setting',user_invited:'Person added',user:'Person',operational_risk:'Operational risk',risk:'Risk',mgmt:'Management',re:'BNM report approver',so:'BNM report submitter',reported:'Reported',prepare:'Prepared',risk_officer:'Risk Officer',management_approver:'Management approver',orr_approver:'BNM report approver',orr_submitter:'BNM report submitter',near_miss:'Near miss',quarter:'Quarter',again:'New version',golive:'Go-live decision',prelive:'Check before go-live',bnm_told:'BNM told',accept:'New KRI',assess:'Assessment',endorse:'Sponsor unit head',challenge:'Risk challenge',signoff:'Sign-off',orm_event:'Loss event',orm_kri:'KRI',orm_result:'KRI figure',orm_report:'BNM report',orm_risk:'RCSA risk',orm_project:'Project risk',orm_business:'Business risk'};
export function words(v?:string|null){if(!v)return 'Not recorded';return WORDS[v]||v.replace(/_/g,' ').replace(/^./,c=>c.toUpperCase())}
/** Red for High, amber for Medium, green for Low; Critical is a darker red. The same everywhere. */
export function severityTone(s?:string|null):Tone{return s==='critical'||s==='high'||s==='medium'||s==='low'?`sev-${s}`:'plain'}
export function errorText(e:unknown){const m=e instanceof Error?e.message:String((e as {message?:string})?.message||e);
 if(/failed to fetch|network/i.test(m))return 'No connection to the server. Check your internet and try again.';
 if(/could not find the function|schema cache|not allowed by Noventra/i.test(m))return 'This part of Noventra is not switched on in this environment yet.';
 if(/statement timeout|canceling statement/i.test(m))return 'This took too long. Please try again.';
 if(/jwt|authentication required/i.test(m))return 'Your session has ended. Please sign in again.';
 if(/duplicate key|violates|constraint|invalid input syntax|null value|out of range|value too long|deadlock|could not serialize|PGRST/i.test(m))return 'This could not be saved. Try again. If it happens again, tell your administrator.';return m}

/** Lets one page open a certain record on the next page. */
let focus='';export const setFocus=(id:string)=>{focus=id};export const takeFocus=()=>{const id=focus;focus='';return id};

export function useLoad<T>(ctx:PageContext,name:string,args?:Record<string,unknown>){
 const [data,setData]=useState<T|null>(null),[error,setError]=useState(''),[loading,setLoading]=useState(true);const seq=useRef(0);const key=JSON.stringify(args||{});
 const reload=useCallback(async()=>{const n=++seq.current;setLoading(true);
  try{const d=await ctx.call<T>(name,args);if(n===seq.current){setData(d);setError('')}}
  catch(e){if(n===seq.current)setError(errorText(e))}finally{if(n===seq.current)setLoading(false)}
 // eslint-disable-next-line react-hooks/exhaustive-deps
 },[name,key]);
 useEffect(()=>{void reload();return()=>{seq.current++}},[reload]);
 return {data,error,loading,reload};
}
export function PageHead({eyebrow,title,text,children}:{eyebrow:string;title:string;text:string;children?:ReactNode}){return <div className="nv-header"><div className="text-eyebrow">{eyebrow}</div><h1 className="text-title-1">{title}</h1><p className="text-body">{text}</p>{children}</div>}
export function Gate({load,title,children}:{load:{data:unknown;error:string;loading:boolean;reload:()=>Promise<void>};title:string;children:ReactNode}){
 if(load.error&&!load.data)return <section className="nv-glass"><States state="error" title={title+' could not be loaded'} detail={load.error} onRetry={()=>void load.reload()}/></section>;
 if(!load.data)return <section className="nv-glass"><States state="loading" title={title}/></section>;
 return <>{load.error&&<p className="nv-error-text" role="alert">{load.error} The figures below may be out of date. <button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>void load.reload()}>Try again</button></p>}{children}</>;
}
export function Tiles({items,active,onPick}:{items:{key:string;label:string;value:number}[];active?:string;onPick?:(k:string)=>void}){return <div className="nv-grid-5 nv-wf-tiles">{items.map(x=>onPick?<button type="button" key={x.key} className={'nv-glass nv-metric nv-glass--interactive'+(active===x.key?' is-active':'')} aria-pressed={active===x.key} onClick={()=>onPick(active===x.key?'all':x.key)}><span className="nv-metric-label">{x.label}</span><strong className="nv-metric-value nv-num">{Number(x.value||0).toLocaleString('en-MY')}</strong></button>:<div key={x.key} className="nv-glass nv-metric"><span className="nv-metric-label">{x.label}</span><strong className="nv-metric-value nv-num">{Number(x.value||0).toLocaleString('en-MY')}</strong></div>)}</div>}
export function Facts({items}:{items:[string,ReactNode][]}){return <dl className="nv-wf-facts">{items.map(([k,v])=><div key={k}><dt className="text-label nv-muted">{k}</dt><dd className="text-body-strong">{v}</dd></div>)}</dl>}
export function Due({date,overdue}:{date?:string|null;overdue?:number}){return <span className={'nv-qitem-due'+(overdue?' is-overdue':'')}>{overdue?'Overdue '+plural(overdue,'day')+' · '+day(date):'Due '+day(date)}</span>}
export function FileRow({file,ctx,label}:{file:FileRef|undefined;ctx:PageContext;label?:string}){const [error,setError]=useState(''),[busy,setBusy]=useState(false);if(!file?.storage_path)return null;
 async function open(){setBusy(true);setError('');try{await ctx.openFile(file!.storage_path!)}catch(e){setError(errorText(e))}finally{setBusy(false)}}
 return <div className="nv-drop is-done"><span className="nv-drop-icon"><Icon name="check"/></span><div className="nv-drop-body"><span className="nv-drop-title">{file.file_name||'Evidence.pdf'}</span><span className="text-caption nv-muted">{[label,file.size_bytes?(file.size_bytes/1048576).toFixed(1)+' MB':'',file.uploaded_by,moment(file.uploaded_at)].filter(Boolean).join(' · ')}</span>{error&&<span className="nv-error-text" role="alert">{error}</span>}</div><button type="button" className="nv-btn nv-btn--ghost" disabled={busy} onClick={open}>{busy?'Opening…':'Open PDF'}</button></div>}
export type Step={role:string;state:'done'|'now'|'next'|'rejected';meta?:string};
const STATE={done:'Done',now:'Now',next:'Next',rejected:'Returned'};
export function Steps({steps,label}:{steps:Step[];label:string}){return <ol className="nv-trail" aria-label={label}>{steps.map((s,i)=><li key={i} className={'nv-step nv-step--'+s.state} aria-current={s.state==='now'?'step':undefined}><span className="nv-step-state"><span className="nv-step-dot">{s.state==='done'&&<Icon name="check" size={12}/>}</span>{STATE[s.state]}</span><span className="nv-step-role">{s.role}</span>{s.meta&&<span className="nv-step-meta">{s.meta}</span>}</li>)}</ol>}
/** Builds the approval steps from what was really recorded. */
export function stepsFrom(order:{step:string;role:string;note:string}[],trail:TrailEntry[],current:string|null):Step[]{
 const now=order.findIndex(o=>o.step===current);
 return order.map((o,i)=>{const e=[...trail].reverse().find(t=>t.step===o.step);const bad=e&&/returned|rejected|fail/.test(e.decision);
  if(i===now)return {role:o.role,state:'now',meta:o.note};
  if(e&&(now===-1||i<now))return {role:o.role+' '+words(e.decision).toLowerCase(),state:bad?'rejected':'done',meta:[moment(e.at),e.by].filter(Boolean).join(' · ')};
  return {role:o.role,state:'next',meta:o.note}});
}
export function History({entries}:{entries:TrailEntry[]}){if(!entries.length)return null;const list=[...entries].sort((a,b)=>b.at.localeCompare(a.at));return <details className="nv-wf-history"><summary>History and comments ({list.length})</summary><ul>{list.map((e,i)=><li key={i}><strong>{words(e.step)}: {words(e.decision).toLowerCase()}</strong><span className="text-caption nv-muted">{[moment(e.at),e.by].filter(Boolean).join(' · ')}</span>{e.comment&&<p>{e.comment}</p>}</li>)}</ul></details>}

/** Shown to everyone when the last step sent the item back. */
export function Returned({trail}:{trail:TrailEntry[]}){const e=trail[trail.length-1];if(!e||!/^(returned|rejected)$/.test(e.decision))return null;return <div className="nv-panel nv-panel--danger" role="note"><h3 className="text-label">{words(e.decision)} by {words(e.step)} · {moment(e.at)}</h3><p className="text-body">{e.comment}</p></div>}

export type Field={name:string;label:string;kind:'text'|'area'|'date'|'time'|'select'|'many'|'radio'|'pdf';required?:boolean|((v:Values)=>boolean);options?:{value:string;label:string}[];min?:string;max?:string;help?:string;show?:(v:Values)=>boolean;initial?:string};
export type Values=Record<string,string>&{};
export type FormSpec={title:string;intro?:ReactNode;fields:Field[];submit:string;danger?:boolean|((v:Values)=>boolean);done:string;run:(v:Values,file:{storage_path:string;file_name:string}|null)=>Promise<unknown>};
/** Several choices from a list. The value is the chosen ids, joined with commas. */
function Many({id,described,label,options,value,onChange}:{id:string;described?:string;label:string;options:{value:string;label:string}[];value:string;onChange:(v:string)=>void}){const on=value?value.split(','):[];
 if(!options.length)return <p className="text-callout nv-muted">Nothing to choose from yet.</p>;
 return <div className="nv-many" role="group" aria-label={label} aria-describedby={described}>{options.map((o,i)=><label key={o.value}><input id={i?undefined:id} type="checkbox" checked={on.includes(o.value)} onChange={e=>onChange((e.target.checked?[...on,o.value]:on.filter(x=>x!==o.value)).join(','))}/><span>{o.label}</span></label>)}</div>}
/** Now in Malaysia, as a date and time field writes it. */
export function nowLocal(minutes=0){return new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Kuala_Lumpur',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit'}).format(new Date(Date.now()+minutes*6e4)).replace(' ','T')}
export function FormSheet({spec,ctx,onClose,onDone}:{spec:FormSpec;ctx:PageContext;onClose:()=>void;onDone:(message:string)=>void}){
 const [v,setV]=useState<Values>(()=>Object.fromEntries(spec.fields.map(f=>[f.name,f.initial??'']))),[file,setFile]=useState<File|null>(null),[errors,setErrors]=useState<Record<string,string>>({}),[error,setError]=useState(''),[busy,setBusy]=useState(false);
 const uploaded=useRef<{file:File;ref:{storage_path:string;file_name:string}}|null>(null);const lock=useRef(false);const id=useId();
 const visible=spec.fields.filter(f=>!f.show||f.show(v));const need=(f:Field)=>typeof f.required==='function'?f.required(v):!!f.required;
 const set=(k:string,x:string)=>{setV(p=>({...p,[k]:x}));setErrors(p=>({...p,[k]:''}))};
 async function save(){if(lock.current)return;const bad:Record<string,string>={};
  for(const f of visible){if(f.kind==='pdf'){if(!file&&(need(f)||errors.file)){bad[f.name]=errors.file||'Choose a PDF file.';bad.file=bad[f.name]}}else{const x=(v[f.name]||'').trim();if(need(f)&&!x)bad[f.name]=f.kind==='area'?'Please write a short comment.':'This is required.';else if(x&&f.kind==='date'&&((f.min&&x<f.min)||(f.max&&x>f.max)))bad[f.name]=f.min&&x<f.min?'Choose '+day(f.min)+' or later.':'Choose '+day(f.max)+' or earlier.'}}
  setErrors(bad);if(Object.keys(bad).length){setTimeout(()=>document.getElementById(id+'-'+Object.keys(bad)[0])?.focus(),0);return}
  lock.current=true;setBusy(true);setError('');
  try{let ref=null;if(file){if(uploaded.current?.file!==file)uploaded.current={file,ref:await ctx.uploadPdf(file)};ref=uploaded.current.ref}
   const clean=Object.fromEntries(Object.entries(v).map(([k,x])=>[k,visible.some(f=>f.name===k)?x.trim():''])) as Values;const done=await spec.run(clean,ref);const note=(done as {note?:string}|null)?.note;onDone(spec.done+(note?'. '+note:''))}
  catch(e){setError(errorText(e))}finally{lock.current=false;setBusy(false)}}
 async function pick(f?:File){if(!f)return;setFile(null);if(!/\.pdf$/i.test(f.name)||(f.type&&f.type!=='application/pdf')){setErrors(p=>({...p,file:'Only PDF files are accepted.'}));return}if(f.size>20*1048576){setErrors(p=>({...p,file:'The file is larger than 20 MB.'}));return}const head=f.size?new TextDecoder('latin1').decode(await f.slice(0,1024).arrayBuffer()):'';if(!head.includes('%PDF-')){setErrors(p=>({...p,file:f.size?'This file is not a real PDF. Export it as PDF and choose it again.':'This file is empty. Choose another PDF.'}));return}setErrors(p=>({...p,file:''}));setFile(f)}
 const danger=typeof spec.danger==='function'?spec.danger(v):spec.danger;
 const dirty=!busy&&(!!file||spec.fields.some(f=>(v[f.name]??'')!==(f.initial??'')));
 return <Sheet dirty={dirty} title={spec.title} onClose={()=>{if(!busy)onClose()}} footer={<div className="nv-row"><button type="button" className="nv-btn" disabled={busy} onClick={onClose}>Cancel</button><button type="button" className={'nv-btn '+(danger?'nv-btn--destructive':'nv-btn--primary')} disabled={busy} onClick={save}>{busy?'Saving…':spec.submit}</button></div>}>
  {spec.intro&&<div className="nv-wf-intro">{spec.intro}</div>}
  <div className="nv-stack nv-wf-form">{visible.map(f=>{const fid=id+'-'+f.name,err=errors[f.kind==='pdf'?'file':f.name]||errors[f.name];const label=<>{f.label}{!need(f)&&<span className="nv-muted"> (optional)</span>}</>;const common={id:fid,'aria-invalid':err?true:undefined,'aria-describedby':(err||f.help)?fid+'-h':undefined} as const;
   return <div className="nv-field" key={f.name}>
    {f.kind==='radio'?<><span className="nv-label" id={fid+'-l'}>{f.label}</span><div className="nv-segmented nv-segmented--block" role="radiogroup" aria-labelledby={fid+'-l'}>{f.options!.map((o,i)=><label key={o.value}><input type="radio" id={i===0?fid:undefined} name={fid} value={o.value} checked={v[f.name]===o.value} onChange={()=>set(f.name,o.value)}/><span>{o.label}</span></label>)}</div></>
    :f.kind==='many'?<span className="nv-label" id={fid+'-l'}>{label}</span>:<label className="nv-label" htmlFor={fid}>{label}</label>}
    {f.kind==='area'&&<textarea {...common} className="nv-textarea" rows={4} maxLength={4000} value={v[f.name]} onChange={e=>set(f.name,e.target.value)}/>}
    {f.kind==='text'&&<input {...common} className="nv-input" maxLength={200} value={v[f.name]} onChange={e=>set(f.name,e.target.value)}/>}
    {f.kind==='date'&&<input {...common} type="date" className="nv-input" min={f.min} max={f.max} value={v[f.name]} onChange={e=>set(f.name,e.target.value)}/>}
    {f.kind==='time'&&<input {...common} type="datetime-local" className="nv-input" max={f.max} value={v[f.name]} onChange={e=>set(f.name,e.target.value)}/>}
    {f.kind==='many'&&<Many id={fid} described={common['aria-describedby']} label={f.label} options={f.options||[]} value={v[f.name]} onChange={x=>set(f.name,x)}/>}
    {f.kind==='select'&&<div className="nv-select-wrap"><select {...common} className="nv-select" value={v[f.name]} onChange={e=>set(f.name,e.target.value)}><option value="">Select</option>{f.options!.map(o=><option key={o.value} value={o.value}>{o.label}</option>)}</select></div>}
    {f.kind==='pdf'&&<div className={'nv-drop'+(file?' is-done':'')} onDragOver={e=>e.preventDefault()} onDrop={e=>{e.preventDefault();pick(e.dataTransfer.files?.[0])}}><span className="nv-drop-icon"><Icon name={file?'check':'upload'}/></span><div className="nv-drop-body"><span className="nv-drop-title">{file?file.name:'Drop a PDF here, or choose a file'}</span><span className="text-caption nv-muted">PDF only · up to 20 MB</span><input {...common} type="file" accept=".pdf,application/pdf" onChange={e=>pick(e.target.files?.[0])}/></div></div>}
    {err?<span className="nv-error-text" id={fid+'-h'} role="alert">{err}</span>:f.help&&<span className="nv-help" id={fid+'-h'}>{f.help}</span>}
   </div>})}</div>
  {error&&<p className="nv-error-text" role="alert">{error}</p>}
 </Sheet>;
}
export function Queue<T>({title,items,empty,idOf,selected,onSelect,render,filters}:{title:string;items:T[];empty:string;idOf:(x:T)=>string;selected?:string;onSelect:(id:string)=>void;render:(x:T)=>ReactNode;filters?:ReactNode}){
 const [limit,setLimit]=useState(25);return <section className="nv-glass nv-split-side nv-glass--tight" aria-label={title}><div className="nv-card-head"><h2 className="text-headline">{title}</h2><span className="text-caption nv-muted">{plural(items.length,'item')}</span></div>{filters}
  {!items.length?<States state="empty" title="Nothing here" detail={empty}/>:<ul className="nv-queue">{items.slice(0,limit).map(x=>{const k=idOf(x);return <li key={k}><button type="button" className={'nv-qitem'+(k===selected?' is-selected':'')} aria-current={k===selected?'true':undefined} onClick={()=>{onSelect(k);if(window.innerWidth<900)setTimeout(()=>document.getElementById('nv-detail')?.scrollIntoView({behavior:'smooth',block:'start'}),50)}}>{render(x)}</button></li>})}</ul>}
  {items.length>limit&&<button type="button" className="nv-btn nv-btn--ghost" onClick={()=>setLimit(l=>l+25)}>Show more</button>}</section>}
export function SearchBox({value,onChange,label}:{value:string;onChange:(v:string)=>void;label:string}){const id=useId();return <div className="nv-field nv-wf-search"><label htmlFor={id} className="nv-sr">{label}</label><input id={id} type="search" className="nv-input" placeholder={label} value={value} onChange={e=>onChange(e.target.value)}/></div>}
export function useToast(){const [m,setM]=useState('');useEffect(()=>{if(!m)return;const t=setTimeout(()=>setM(''),5000);return()=>clearTimeout(t)},[m]);return {show:setM,node:<div className="nv-toast-region" aria-live="polite">{m&&<div className="nv-toast nv-toast--success">{m}</div>}</div>}}
export {StatusPill,States,Icon};
