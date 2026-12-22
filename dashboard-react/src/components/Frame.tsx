import React,{useState} from 'react';
import {Icon} from './Shared';

export interface FrameProps {
 activePage:string;
 pages?:unknown[];
 permissions:string[];
 roleLabel:string;
 onNavigate:(page:string)=>void;
 onSignOut:()=>void;
}
const destinations=[
 {page:'home',label:'Dashboard',icon:'home'},
 {page:'regulatory',label:'Library',icon:'library'},
 {page:'gap',label:'Gap assess',icon:'gap'},
 {page:'remediation',label:'Remediation',icon:'remediation'},
 {page:'cet',label:'CET',icon:'cet'},
 {page:'reports',label:'Reports',icon:'reports'}
] as const;
const extras=[
 {page:'reminders',label:'Reminders'},
 {page:'ai',label:'Intelligence'},
 {page:'builder',label:'Builder'},
 {page:'audit',label:'Audit log'},
 {page:'users',label:'Users'}
];
function allowed(props:FrameProps,page:string){
 const list=props.pages||[];const keys=list.map(p=>typeof p==='string'?p:typeof p==='object'&&p!==null?String((p as {key?:string;page?:string;page_key?:string}).key||(p as {page?:string}).page||(p as {page_key?:string}).page_key||''):'').filter(Boolean);
 return props.permissions.includes('page:'+page)&&(!keys.length||keys.includes(page));
}
export function AppBar({props}:{props:FrameProps}){
 const initials=props.roleLabel.split(/\s+/).filter(Boolean).map(x=>x[0]).join('').slice(0,2).toUpperCase()||'N';
 return <header className="nv-appbar"><div className="nv-brand"><span className="nv-mark" aria-hidden="true">N</span><span>Noventra</span></div><div className="nv-row"><span className="nv-pill nv-pill--plain">{props.roleLabel}</span><span className="nv-avatar" aria-label={props.roleLabel}>{initials}</span><button type="button" onClick={props.onSignOut} className="nv-btn nv-btn--ghost">Sign out</button></div></header>
}
export function Dock({props}:{props:FrameProps}){
 const [showMore,setShowMore]=useState(false);
 const permitted=destinations.filter(x=>allowed(props,x.page));
 const other=[...destinations.slice(4),...extras].filter(x=>allowed(props,x.page));
 return <div className="nv-dock-wrap">
  <nav className="nv-dock" aria-label="Main navigation">
   {permitted.map((d,i)=><button type="button" key={d.page} className={'nv-dock-entry '+(i>=4?'nv-dock-wide-only':'')} aria-current={props.activePage===d.page?'page':undefined} onClick={()=>{setShowMore(false);props.onNavigate(d.page)}}><Icon name={d.icon} size={22}/><span>{d.label}</span></button>)}
   {extras.some(x=>allowed(props,x.page))||other.length?<button type="button" aria-haspopup="menu" aria-expanded={showMore} className="nv-dock-entry" onClick={()=>setShowMore(p=>!p)}><Icon name="more" size={22}/><span>More</span></button>:null}
  </nav>
  {showMore&&<div className="nv-dock-more nv-glass" role="menu" aria-label="More destinations">{other.concat(extras.filter(x=>allowed(props,x.page)&&!other.some(y=>y.page===x.page))).map(d=><button type="button" role="menuitem" key={d.page} onClick={()=>{setShowMore(false);props.onNavigate(d.page)}}>{d.label}</button>)}<button type="button" role="menuitem" onClick={()=>setShowMore(false)}>Close menu</button></div>}
 </div>;
}
