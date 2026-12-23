import {useEffect,useRef,useState} from 'react';
import {PageHead,SearchBox,States,errorText,moment,words,type PageContext} from './lib';
type Event={id:number;occurred_at:string;action:string;entity_type:string;entity_id?:string;module_key?:string;actor_type:string;actor?:string|null;comment?:string|null;status_before?:string|null;status_after?:string|null;step?:string|null;decision?:string|null};
type Page={events:Event[];has_more:boolean;modules:string[]};
export default function Audit({ctx}:{ctx:PageContext}){
 const [q,setQ]=useState(''),[mod,setMod]=useState(''),[from,setFrom]=useState(''),[to,setTo]=useState(''),[people,setPeople]=useState(true),[rows,setRows]=useState<Event[]>([]),[more,setMore]=useState(false),[mods,setMods]=useState<string[]>([]),[state,setState]=useState<'loading'|'ready'|'error'>('loading'),[error,setError]=useState('');const seq=useRef(0);
 async function get(before?:number){const n=++seq.current;setState('loading');try{const d=await ctx.call<Page>('get_audit_log_v1',{p_module:mod||null,p_search:q||null,p_from:from||null,p_to:to||null,p_before_id:before??null,p_people_only:people});if(n!==seq.current)return;setRows(r=>before?[...r,...d.events]:d.events);setMore(d.has_more);setMods(d.modules);setState('ready')}catch(e){if(n===seq.current){setError(errorText(e));setState('error')}}}
 useEffect(()=>{const t=setTimeout(()=>void get(),q?350:0);return()=>clearTimeout(t)
 // eslint-disable-next-line react-hooks/exhaustive-deps
 },[q,mod,from,to,people]);
 return <div className="nv-wf"><PageHead eyebrow="Audit log" title="Audit log" text="Who did what, and when. Records cannot be changed or deleted. Times are Malaysia time."/>
  <section className="nv-glass nv-stack"><div className="nv-wf-filters"><SearchBox label="Search person, action or comment" value={q} onChange={setQ}/>
   <div className="nv-field"><label className="nv-label" htmlFor="au-m">Area</label><div className="nv-select-wrap"><select id="au-m" className="nv-select" value={mod} onChange={e=>setMod(e.target.value)}><option value="">All areas</option>{mods.map(m=><option key={m} value={m}>{words(m)}</option>)}</select></div></div>
   <div className="nv-field"><label className="nv-label" htmlFor="au-f">From</label><input id="au-f" type="date" className="nv-input" value={from} max={to||undefined} onChange={e=>setFrom(e.target.value)}/></div>
   <div className="nv-field"><label className="nv-label" htmlFor="au-t">To</label><input id="au-t" type="date" className="nv-input" value={to} min={from||undefined} onChange={e=>setTo(e.target.value)}/></div>
   <label className="nv-wf-check"><input type="checkbox" checked={!people} onChange={e=>setPeople(!e.target.checked)}/>Include automatic steps</label></div>
   {state==='error'?<States state="error" title="The audit log could not be loaded" detail={error} onRetry={()=>void get()}/>:!rows.length?<States state={state==='loading'?'loading':'empty'} title={state==='loading'?'Audit log':'No records found'} detail="Try a different search or period."/>:
   <div className="nv-table-wrap" tabIndex={0} role="region" aria-label="Table" aria-busy={state==='loading'}><table className="nv-table"><thead><tr><th scope="col">When</th><th scope="col">Who</th><th scope="col">What</th><th scope="col">Item</th><th scope="col">Comment</th></tr></thead><tbody>{rows.map(e=><tr key={e.id}><td className="nv-num">{moment(e.occurred_at)}</td><td>{e.actor||(e.actor_type==='system'?'Noventra (automatic)':'Not recorded')}</td><td>{e.step&&e.decision?words(e.decision)+' ('+words(e.step)+')':words(e.action)}{e.status_after&&e.status_after!==e.status_before&&<span className="text-caption nv-muted"> · {e.status_before?words(e.status_before)+' to ':''}{words(e.status_after)}</span>}</td><td>{words(e.entity_type)}<span className="text-caption nv-muted"> {e.entity_id?.slice(0,8)}</span></td><td>{e.comment||'—'}</td></tr>)}</tbody></table></div>}
   {more&&state!=='error'&&<button type="button" className="nv-btn" disabled={state==='loading'} onClick={()=>void get(rows[rows.length-1].id)}>{state==='loading'?'Loading…':'Show older records'}</button>}
  </section></div>;
}
