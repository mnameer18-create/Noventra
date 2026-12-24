import {useEffect,useRef,useState} from 'react';
import {States,StatusPill} from '../Shared';
import {Gate,PageHead,moment,useLoad,type PageContext} from '../Workflow/lib';
import {AiButton,Badge,Feedback,Points,Sources,useAi,type AiReply,type Point} from '.';
type Answer={found:boolean;points:Point[];next_steps:string[]};
type Overview={enabled:boolean;history:AiReply<Answer>[];usage?:{spent_usd:number;limit_usd:number;requests:number;not_correct:number}|null};
const COMPANY=['Which items are overdue, and which should Compliance look at first?','What do our policy documents require for reporting incidents?','Which Business Unit has the most open work?','Which control tests failed and what is still open?'];
const UNIT=['What is overdue in my Business Unit?','What must I do first this week?','Which control tests are coming up?'];
export default function Intelligence({ctx}:{ctx:PageContext}){
 const load=useLoad<Overview>(ctx,'get_ai_overview_v1'),ai=useAi<Answer>(ctx,'ask');const [q,setQ]=useState(''),[old,setOld]=useState<AiReply<Answer>|null>(null);const top=useRef<HTMLElement|null>(null);
 const unit=['bu_head','bu_maker'].includes(ctx.role||''),shown=old||ai.reply,u=load.data?.usage;
 useEffect(()=>{if(ai.reply)void load.reload()},[ai.reply?.request_id]);
 async function send(){const text=q.trim();if(!text||ai.busy)return;setOld(null);ai.setReply(null);await ai.ask({question:text})}
 return <div className="nv-wf"><PageHead eyebrow="Noventra Intelligence" title="Ask Noventra" text={unit?'Ask about the actions, control tests and issues of your Business Unit. Every answer shows the records it used.':'Ask about your policy documents, gaps, actions, control tests and issues. Every answer shows the records it used.'}/>
  <Gate load={load} title="Noventra Intelligence">{load.data&&(!load.data.enabled?<section className="nv-glass"><States state="empty" title="The AI assistant is switched off" detail="The Head of Compliance can switch it on in Setup."/></section>:<div className="nv-split nv-ai-layout">
   <div className="nv-split-main nv-stack"><section className="nv-glass nv-stack" aria-label="Your question"><div className="nv-field"><label className="nv-label" htmlFor="ai-q">Your question</label><textarea id="ai-q" className="nv-textarea" rows={3} maxLength={2000} value={q} onChange={e=>setQ(e.target.value)} onKeyDown={e=>{if(e.key==='Enter'&&(e.ctrlKey||e.metaKey)){e.preventDefault();void send()}}}/></div>
     <div className="nv-row">{(unit?UNIT:COMPANY).map(x=><button type="button" key={x} className="nv-chip" onClick={()=>{setQ(x);document.getElementById('ai-q')?.focus()}}>{x}</button>)}</div>
     <div><AiButton primary busy={ai.busy} onClick={()=>void send()}>Ask</AiButton></div>{ai.error&&<p className="nv-error-text" role="alert">{ai.error}</p>}</section>
    <section ref={top} className="nv-glass nv-stack" aria-label="Answer" aria-live="polite">{ai.busy&&!old?<States state="loading" title="Answer"/>:!shown?<States state="empty" title="No question yet" detail="Write a question, or choose one of the examples."/>:<>
     <div><span className="nv-row"><Badge text="AI answer"/>{!shown.output.found&&<StatusPill label="Not found in Noventra" tone="warning"/>}</span><h2 className="text-headline">{shown.question}</h2>{shown.created_at&&<p className="text-caption nv-muted">Asked {moment(shown.created_at)}. The records may have changed since.</p>}</div>
     <Points points={shown.output.points} sources={shown.sources}/>
     {shown.output.next_steps.length>0&&<div><h3 className="text-label">Suggested next steps</h3><ul className="nv-ai-list">{shown.output.next_steps.map((x,i)=><li key={i}>{x}</li>)}</ul></div>}
     <Sources refs={shown.output.points.flatMap(p=>p.refs)} sources={shown.sources} ctx={ctx}/><Feedback key={shown.request_id} ctx={ctx} reply={shown}/>
     <p className="text-caption nv-muted">The AI helps you find and read records. It does not approve, close or change anything.</p></>}</section></div>
   <aside className="nv-glass nv-split-side nv-glass--tight nv-stack" aria-label="Your recent questions"><h2 className="text-headline">Your recent questions</h2><p className="nv-muted text-caption">Only you see this list. Questions are kept in the audit record.</p>{load.data.history.length?<ul className="nv-queue">{load.data.history.map(h=><li key={h.request_id}><button type="button" className={'nv-qitem'+(shown?.request_id===h.request_id?' is-selected':'')} onClick={()=>{setOld(h);if(window.innerWidth<900)top.current?.scrollIntoView({block:'start'})}}><span className="nv-qitem-title">{h.question}</span><span className="nv-qitem-meta">{moment(h.created_at)}</span></button></li>)}</ul>:<p className="nv-muted text-callout">No question yet.</p>}
    {u&&<div className="nv-panel"><h3 className="text-label">AI use this month</h3><p className="text-body">US${Number(u.spent_usd).toFixed(2)} of US${u.limit_usd} · {u.requests} request{u.requests===1?'':'s'}{u.not_correct?' · '+u.not_correct+' marked not correct':''}</p></div>}</aside></div>)}</Gate></div>;
}
