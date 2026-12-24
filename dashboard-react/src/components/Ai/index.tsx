import {useEffect,useRef,useState,type ReactNode} from 'react';
import {Icon,StatusPill} from '../Shared';
import {errorText,setFocus,type PageContext} from '../Workflow/lib';

export type AiSource={ref:string;kind:string;title:string;page?:number|null;id?:string|null};
export type AiReply<T>={request_id:string;question?:string|null;output:T;sources:AiSource[];model?:string;feedback?:string|null;created_at?:string};
export type Point={text:string;refs:string[]};
export const canAsk=(ctx?:PageContext):ctx is PageContext=>!!ctx?.ai&&ctx.permissions.includes('intelligence_ask');
export const Badge=({text='AI suggestion'}:{text?:string})=><span className="nv-ai-badge"><Icon name="spark" size={12}/>{text}</span>;

/** One AI request at a time. An answer that arrives after the person moved on is dropped. */
export function useAi<T>(ctx:PageContext|undefined,task:string){
 const [reply,setReply]=useState<AiReply<T>|null>(null),[busy,setBusy]=useState(false),[error,setError]=useState('');const seq=useRef(0);useEffect(()=>()=>{seq.current++},[]);
 async function ask(input:Record<string,unknown>){const n=++seq.current;setBusy(true);setError('');try{const r=await ctx!.ai!<T>(task,input);if(n!==seq.current)return null;setReply(r);return r}catch(e){if(n===seq.current)setError(errorText(e));return null}finally{if(n===seq.current)setBusy(false)}}
 return {reply,busy,error,ask,setReply,clear(){seq.current++;setReply(null);setError('');setBusy(false)}};
}
export function AiButton({busy,onClick,children,primary}:{busy:boolean;onClick:()=>void;children:ReactNode;primary?:boolean}){return <button type="button" className={'nv-btn nv-btn--ai'+(primary?' nv-btn--primary':'')} disabled={busy} onClick={onClick}><Icon name="spark" size={16}/>{busy?'The AI is reading…':children}</button>}
export function Refs({refs,sources}:{refs:string[];sources:AiSource[]}){return <>{refs.map(r=>{const s=sources.find(x=>x.ref===r);return s&&<abbr key={r} className="nv-ai-ref" title={s.title+(s.page?', page '+s.page:'')}>{r}</abbr>})}</>}
const PAGE:Record<string,string>={action:'remediation',cet:'cet',issue:'issues',clause:'regulatory',internal:'gap',figures:'home'};
/** The sources the answer really used, each with a way to open it. */
export function Sources({refs,sources,ctx}:{refs:string[];sources:AiSource[];ctx?:PageContext}){const used=sources.filter(s=>refs.includes(s.ref));if(!used.length)return null;
 return <div className="nv-ai-sources"><h4 className="text-label">Where this comes from</h4><ul>{used.map(s=>{const page=PAGE[s.kind];return <li key={s.ref}><b className="nv-ai-ref">{s.ref}</b><span>{s.title}{s.page?', page '+s.page:''}</span>{ctx&&page&&ctx.canPage(page)&&['action','cet','issue'].includes(s.kind)&&s.id&&<button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>{setFocus(s.id!);ctx.go(page)}}>Open<span className="nv-sr"> {s.title}</span></button>}</li>})}</ul></div>}
export function Points({points,sources}:{points:Point[];sources:AiSource[]}){return <>{points.map((p,i)=><p className="text-body" key={i}>{p.text} <Refs refs={p.refs} sources={sources}/></p>)}</>}
/** Tells us which answers are wrong. Nothing else changes. */
export function Feedback({ctx,reply}:{ctx:PageContext;reply:AiReply<unknown>}){const [f,setF]=useState(reply.feedback||''),[error,setError]=useState('');
 async function send(x:string){setError('');try{await ctx.call('ai_feedback_v1',{p_request_id:reply.request_id,p_feedback:x});reply.feedback=x;setF(x)}catch(e){setError(errorText(e))}}
 return <div className="nv-row nv-ai-feedback" role="group" aria-label="Was this answer right?">{f?<StatusPill label={f==='not_correct'?'Marked as not correct':f==='used'?'Used':'Marked as helpful'} tone={f==='not_correct'?'warning':'success'}/>:<><span className="text-caption nv-muted">Was this right?</span><button type="button" className="nv-btn nv-btn--sm" onClick={()=>void send('helpful')}>Yes</button><button type="button" className="nv-btn nv-btn--sm" onClick={()=>void send('not_correct')}>No</button></>}{error&&<span className="nv-error-text" role="alert">{error}</span>}</div>}
export function AiPanel({title,children,note='Drafted by AI. Check it before you use it.',onClose}:{title:string;children:ReactNode;note?:string;onClose?:()=>void}){return <section className="nv-panel nv-ai-panel nv-stack" aria-label={title} aria-live="polite"><div className="nv-card-head"><div><Badge text="AI"/><h3 className="text-headline">{title}</h3></div>{onClose&&<button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={onClose}>Hide</button>}</div>{children}<p className="text-caption nv-muted">{note}</p></section>}
const Items=({title,items}:{title:string;items:string[]})=>items.length?<div><h4 className="text-label">{title}</h4><ul className="nv-ai-list">{items.map((x,i)=><li key={i}>{x}</li>)}</ul></div>:null;
const Fail=({error}:{error:string})=>error?<p className="nv-error-text" role="alert">{error}</p>:null;

/** Remediation: what the action means, in plain words. */
export function ExplainAction({ctx,id}:{ctx:PageContext;id:string}){const ai=useAi<{meaning:string;steps:string[];evidence:string[];watch_out:string;refs:string[]}>(ctx,'explain_action');if(!canAsk(ctx))return null;const o=ai.reply?.output;
 return <div className="nv-stack nv-no-print">{!o&&<div><AiButton busy={ai.busy} onClick={()=>void ai.ask({id})}>Explain this action</AiButton></div>}<Fail error={ai.error}/>{o&&ai.reply&&<AiPanel title="This action in plain words" onClose={ai.clear}><p className="text-body">{o.meaning}</p><Items title="What to do" items={o.steps}/><Items title="Proof you could attach (PDF)" items={o.evidence}/>{o.watch_out&&<p className="text-body"><b>Answer this comment too:</b> {o.watch_out}</p>}<Sources refs={o.refs} sources={ai.reply.sources}/><Feedback ctx={ctx} reply={ai.reply}/></AiPanel>}</div>}
/** Control Issues: questions that lead to the root cause, and a draft with blanks. */
export function PrepareIssue({ctx,id,onUse}:{ctx:PageContext;id:string;onUse:(cause:string,plan:string)=>void}){const ai=useAi<{questions:string[];root_cause:string;plan:string;refs:string[]}>(ctx,'issue_draft');if(!canAsk(ctx))return null;const o=ai.reply?.output;
 return <div className="nv-stack">{!o&&<div><AiButton busy={ai.busy} onClick={()=>void ai.ask({id})}>Help me prepare</AiButton></div>}<Fail error={ai.error}/>{o&&ai.reply&&<AiPanel title="Prepare the root cause and plan" note="The AI does not know the real cause. Answer the questions and fill in every [blank]." onClose={ai.clear}><Items title="Ask yourself" items={o.questions}/><div><h4 className="text-label">Draft root cause</h4><p className="text-body">{o.root_cause}</p></div><div><h4 className="text-label">Draft plan</h4><p className="text-body">{o.plan}</p></div><Sources refs={o.refs} sources={ai.reply.sources}/><div className="nv-row"><button type="button" className="nv-btn nv-btn--primary" onClick={()=>{void ctx.call('ai_feedback_v1',{p_request_id:ai.reply!.request_id,p_feedback:'used'}).catch(()=>{});onUse(o.root_cause,o.plan)}}>Use this draft</button></div></AiPanel>}</div>}
/** Library: a summary of the document and the units it affects. */
export function DocumentSummary({ctx,id}:{ctx:PageContext;id:string}){const ai=useAi<{summary:string;obligations:Point[];deadlines:Point[];units:{name:string;why:string;refs:string[]}[];shortened?:boolean}>(ctx,'document_summary');if(!canAsk(ctx))return null;const o=ai.reply?.output,s=ai.reply?.sources||[];
 const ref=(r:string[])=><span className="nv-muted text-caption"> {r.map(x=>s.find(y=>y.ref===x)?.title.replace('Clause','clause')).filter(Boolean).slice(0,6).join(', ')}</span>;
 return <div className="nv-stack">{!o&&<div><AiButton busy={ai.busy} onClick={()=>void ai.ask({id})}>Summarise with AI</AiButton></div>}<Fail error={ai.error}/>{o&&ai.reply&&<AiPanel title="Summary of this document" note={(o.shortened?'Only the first 400 clauses were read. ':'')+'Drafted by AI from the clauses. The document itself is the rule.'} onClose={ai.clear}><p className="text-body">{o.summary}</p>
  {([['Main duties',o.obligations],['Time limits',o.deadlines]] as [string,Point[]][]).map(([t,l])=>l.length>0&&<div key={t}><h4 className="text-label">{t}</h4><ul className="nv-ai-list">{l.map((p,i)=><li key={i}>{p.text}{ref(p.refs)}</li>)}</ul></div>)}
  {o.units.length>0&&<div><h4 className="text-label">Business Units it may affect</h4><ul className="nv-ai-list">{o.units.map(u=><li key={u.name}><b>{u.name}</b>: {u.why}{ref(u.refs)}</li>)}</ul></div>}<Feedback ctx={ctx} reply={ai.reply}/></AiPanel>}</div>}
/** Reports: a draft the person edits. Only the edited text is printed. */
export function ReportSummary({ctx,from,to,text,onText}:{ctx:PageContext;from:string;to:string;text:string;onText:(t:string)=>void}){const ai=useAi<{points:Point[]}>(ctx,'report_summary');if(!canAsk(ctx))return null;
 async function draft(){const r=await ai.ask({from,to});if(r)onText(r.output.points.map(p=>p.text).join('\n\n'))}
 return <div className="nv-stack"><div><AiButton busy={ai.busy} onClick={()=>void draft()}>{text?'Draft the summary again':'Draft a summary with AI'}</AiButton></div><Fail error={ai.error}/>{ai.reply&&text&&<div className="nv-field"><label className="nv-label" htmlFor="rp-ai">Management summary</label><textarea id="rp-ai" className="nv-textarea" rows={9} maxLength={4000} value={text} onChange={e=>onText(e.target.value)}/><span className="nv-help">Check the figures and change the text. It is printed at the top of the report. Clear the box to leave it out.</span></div>}</div>}

export type GapSuggestion={outcome:string;section_ref:string|null;control:string;gap:string;reason:string;check:string;sureness:string;refs:string[]};
const OUT:Record<string,string>={compliant:'Compliant',partially_compliant:'Partially compliant',non_compliant:'Non-compliant',not_enough_information:'Not enough information'};
export function GapPanel({ctx,reply,onShow,onUse}:{ctx:PageContext;reply:AiReply<GapSuggestion>;onShow:(sectionId:string)=>void;onUse:()=>void}){const o=reply.output,s=reply.sources.find(x=>x.ref===o.section_ref);
 return <AiPanel title={'AI suggests: '+(OUT[o.outcome]||o.outcome)} note="A suggestion, not a decision. You record the result and another person confirms it."><p className="text-body">{o.reason}</p>
  {o.control&&<p className="text-body"><b>What the policy says:</b> {o.control}</p>}{o.gap&&<p className="text-body"><b>Gap:</b> {o.gap}</p>}{o.check&&<p className="text-body"><b>Still check:</b> {o.check}</p>}
  <p className="text-caption nv-muted">How sure the AI is: {o.sureness}{s?' · Based on '+s.title+(s.page?', page '+s.page:''):''}</p>
  <div className="nv-row"><button type="button" className="nv-btn nv-btn--primary" onClick={onUse}>Use in my assessment</button>{s?.id&&<button type="button" className="nv-btn" onClick={()=>onShow(s.id!)}>Show this section</button>}<Feedback key={reply.request_id} ctx={ctx} reply={reply}/></div></AiPanel>}
