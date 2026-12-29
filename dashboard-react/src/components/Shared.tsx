import React, {useEffect, useId, useRef, useState, type ReactNode} from 'react';

/** Approved design-system building blocks. Only nv- classes and design tokens. */
export type Tone='info'|'success'|'warning'|'danger'|'ai'|'plain'|'sev-critical'|'sev-high'|'sev-medium'|'sev-low';
export function Icon({name,size=20}:{name:string;size?:number}){
 const paths:Record<string,ReactNode>={
 home:<><path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/></>,
 library:<><path d="M5 4.5A1.5 1.5 0 0 1 6.5 3H19v15H6.5A1.5 1.5 0 0 0 5 19.5z"/><path d="M5 19.5A1.5 1.5 0 0 0 6.5 21H19v-3"/></>,
 gap:<><rect x="3" y="4" width="7.5" height="16" rx="2"/><rect x="13.5" y="4" width="7.5" height="16" rx="2"/></>,
 remediation:<><path d="M4 5h16v15H4z"/><path d="M8 10h8M8 14h5"/></>,
 cet:<><circle cx="12" cy="12" r="9"/><path d="m8 12 2.5 2.5L16 9"/></>,
 reports:<><path d="M5 20V4h14v16"/><path d="M8 16v-5m4 5V8m4 8v-3"/></>,
 more:<><circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/></>,
 plus:<path d="M12 5v14M5 12h14"/>,
 bolt:<path d="M13 2 4.5 14H11l-1 8 8.5-12H12z"/>,
 bell:<><path d="M5 17h14l-2-3V9a5 5 0 0 0-10 0v5zM10 20h4"/></>,
 search:<><circle cx="10.5" cy="10.5" r="7.5"/><path d="m16 16 5 5"/></>,
 grip:<>{[6,12,18].map(y=><React.Fragment key={y}><circle cx="9" cy={y} r="1.2"/><circle cx="15" cy={y} r="1.2"/></React.Fragment>)}</>,grid:<>{[[4,4],[13,4],[4,13],[13,13]].map(([x,y])=><rect key={x+'-'+y} x={x} y={y} width="7" height="7" rx="1.5"/>)}</>,
 shield:<><path d="M12 3 5 5.8v5.7c0 4.6 3 7.9 7 9.5 4-1.6 7-4.9 7-9.5V5.8z"/><path d="M9 12l2.2 2.2L15.5 10"/></>,clock:<><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></>,circle:<circle cx="12" cy="12" r="7.5"/>,
 uturn:<><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></>,slash:<><circle cx="12" cy="12" r="8.5"/><path d="M6 6l12 12"/></>,lock:<><rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/></>,
 eye:<><path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/></>,x:<path d="M6 6l12 12M18 6 6 18"/>,chevronLeft:<path d="M15 6l-6 6 6 6"/>,
 file:<><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5M8.5 13h7M8.5 16.5h5"/></>,
 close:<><path d="m5 5 14 14M19 5 5 19"/></>,chevron:<path d="m9 6 6 6-6 6"/>,arrow:<path d="M4 12h16m-7-7 7 7-7 7"/>,
 download:<><path d="M12 3v12m-5-5 5 5 5-5M4 17v4h16v-4"/></>,
 filter:<><path d="M4 5h16l-6 7v6l-4 2v-8z"/></>,
 upload:<><path d="M12 16V3m-5 5 5-5 5 5M4 16v5h16v-5"/></>,
 calendar:<><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 10h18"/></>,
 check:<path d="m4 12 5 5L20 6"/>,
 alert:<><path d="M12 3 2 21h20z"/><path d="M12 9v5m0 3v.3"/></>,
 info:<><circle cx="12" cy="12" r="9"/><path d="M12 11v6m0-10v.4"/></>,
 moon:<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4 8.5 8.5 0 1 0 20 14.5z"/>,
  sun:<><circle cx="12" cy="12" r="4"/><path d="M12 2v2.5M12 19.5V22M2 12h2.5M19.5 12H22M4.9 4.9l1.8 1.8M17.3 17.3l1.8 1.8M4.9 19.1l1.8-1.8M17.3 6.7l1.8-1.8"/></>,
 spark:<><path d="m12 2 2.5 7.5L22 12l-7.5 2.5L12 22l-2.5-7.5L2 12l7.5-2.5z"/></>,
 settings:<><circle cx="12" cy="12" r="3.5"/><path d="m12 2 1.5 3 3 .7 2.6-1.4 2 3.5-2.1 2.1v3l2.1 2.1-2 3.5-2.6-1.4-3 .7L12 21l-1.5-3-3-.7-2.6 1.4-2-3.5L5 13v-3L2.9 7.8l2-3.5 2.6 1.4 3-.7z"/></>
 };
 return <svg className="nv-icon" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{paths[name]||paths.info}</svg>;
}
export function GlassCard({children,compact=false,className='',title}:{children:ReactNode;compact?:boolean;className?:string;title?:string}){return <section className={'nv-glass '+(compact?'nv-glass--tight ':'')+className} aria-label={title}>{children}</section>}
export function StatusPill({label,tone='plain'}:{label:string;tone?:Tone}){return <span className={'nv-pill nv-pill--'+tone}>{tone.startsWith('sev-')?<i className="nv-sev-dot" aria-hidden="true"/>:<Icon name={tone==='danger'?'alert':tone==='success'?'check':'info'} size={14}/>}{label}</span>}
export function ClauseTag({classification}:{classification?:string}){return classification==='S'||classification==='G'?<span className={'nv-clause nv-clause--'+classification.toLowerCase()} role="img" aria-label={classification==='S'?'Standard, mandatory':'Guidance'}><b>{classification}</b>{classification==='S'?'Standard':'Guidance'}</span>:<span className="nv-clause nv-clause--none">S or G not set</span>}
export function Select({label,value,onChange,options}:{label:string;value:string;onChange:(v:string)=>void;options:{value:string;label:string}[]}){const id=useId();return <div className="nv-field"><label className="nv-label" htmlFor={id}>{label}</label><div className="nv-select-wrap"><select id={id} className="nv-select" value={value} onChange={e=>onChange(e.target.value)}>{options.map(x=><option key={x.value} value={x.value}>{x.label}</option>)}</select></div></div>}
export function Sheet({title,children,onClose,footer,wide,eyebrow,dirty}:{wide?:boolean;dirty?:boolean;eyebrow?:string;title:string;children:ReactNode;onClose:()=>void;footer?:ReactNode}){
 const ref=useRef<HTMLDivElement>(null);const prior=useRef<HTMLElement|null>(null);const [asking,setAsking]=useState(false);const leave=()=>{if(dirty)setAsking(a=>!a);else onClose()};const close=useRef(leave);close.current=leave;
 useEffect(()=>{prior.current=document.activeElement as HTMLElement;ref.current?.focus();function key(e:KeyboardEvent){if(e.key==='Escape'){e.preventDefault();close.current()}if(e.key==='Tab'){const items=Array.from(ref.current?.querySelectorAll<HTMLElement>('button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),a[href]')||[]);if(!items.length)return;const first=items[0],last=items[items.length-1],at=document.activeElement;if(!ref.current?.contains(at)||at===ref.current){e.preventDefault();(e.shiftKey?last:first).focus()}else if(e.shiftKey&&at===first){e.preventDefault();last.focus()}else if(!e.shiftKey&&document.activeElement===last){e.preventDefault();first.focus()}}}const back=()=>setAsking(true);document.addEventListener('noventra-leave',back);document.addEventListener('keydown',key);return()=>{document.removeEventListener('noventra-leave',back);document.removeEventListener('keydown',key);prior.current?.focus()}},[]);
 return <div className="nv-scrim" onMouseDown={e=>{if(e.target===e.currentTarget)leave()}}><div className={'nv-sheet'+(wide?' nv-sheet--wide':'')} role="dialog" aria-modal="true" aria-label={title} data-unsaved={dirty?true:undefined} ref={ref} tabIndex={-1}><header className="nv-sheet-head"><div>{eyebrow&&<span className="text-eyebrow">{eyebrow}</span>}<h2>{title}</h2></div><button type="button" className="nv-btn nv-btn--icon" aria-label="Close" onClick={leave}><Icon name="close"/></button></header><div className="nv-sheet-body">{children}</div>{asking?<footer className="nv-sheet-foot nv-sheet-ask" role="alertdialog" aria-label="Close without saving?"><span>Close without saving? What you entered will be lost.</span><div className="nv-row"><button type="button" className="nv-btn" autoFocus onClick={()=>{setAsking(false);ref.current?.querySelector<HTMLElement>('.nv-sheet-body input,.nv-sheet-body textarea,.nv-sheet-body select')?.focus()}}>Keep editing</button><button type="button" className="nv-btn nv-btn--destructive" onClick={onClose}>Close</button></div></footer>:footer&&<footer className="nv-sheet-foot">{footer}</footer>}</div></div>;
}
export function Toast({message,kind='info',onClose}:{message:string;kind?:'success'|'info'|'error';onClose?:()=>void}){const done=useRef(onClose);done.current=onClose;useEffect(()=>{if(kind==='error')return;const t=setTimeout(()=>done.current?.(),5000);return()=>clearTimeout(t)},[message,kind]);return <div className={'nv-toast nv-toast--'+kind} role={kind==='error'?'alert':'status'}>{message}{onClose&&<button type="button" onClick={onClose} className="nv-toast-action">Dismiss</button>}</div>}
export function SourceCompare({sourceTitle,sourceText,controlTitle,controlText}:{sourceTitle:string;sourceText:string;controlTitle:string;controlText:string}){return <div className="nv-compare"><div className="nv-source"><div className="nv-source-head">{sourceTitle}</div><p>{sourceText}</p></div><div className="nv-source"><div className="nv-source-head">{controlTitle}</div><p>{controlText}</p></div></div>}
export function AIVerdict({aiText,humanText}:{aiText:string;humanText?:string}){return <div className="nv-verdict"><div className="nv-verdict-ai"><span className="nv-ai-badge">AI-generated</span><p>{aiText}</p><small>Check the records before acting</small></div><div className="nv-verdict-who"><strong>Human decision</strong><p>{humanText||'Not yet reviewed'}</p></div></div>}
export function States({state,title,detail,onRetry}:{state:'loading'|'empty'|'filtered-empty'|'error';title:string;detail?:string;onRetry?:()=>void}){return state==='loading'?<div className="nv-state" role="status" aria-busy="true"><div className="nv-skel"/><p>Loading {title.toLowerCase()}…</p></div>:<div className={'nv-state '+(state==='error'?'nv-state--error':'')} role={state==='error'?'alert':'status'}><span className="nv-state-icon"><Icon name={state==='error'?'alert':'info'}/></span><strong className="nv-state-title">{title}</strong><p className="nv-state-text">{detail}</p>{onRetry&&<button type="button" className="nv-btn nv-btn--ghost" onClick={onRetry}>{state==='error'?'Retry':'Reset filters'}</button>}</div>}
