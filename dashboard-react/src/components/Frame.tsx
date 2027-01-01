import {useEffect,useState,type ReactNode} from 'react';
import {Icon} from './Shared';
import {ORM_PAGES,isOrmPage} from './Orm/pages';

export interface FrameProps {
 activePage:string;
 pages?:unknown[];
 permissions:string[];
 roleLabel:string;
 clientName?:string;
 onNavigate:(page:string)=>void;
 onSignOut:()=>void;
 /** The module switch (Compliance, Operational Risk) and the pages of the module that is open. */
 switcher?:ReactNode;
 dock?:readonly {page:string;label:string;icon:string}[];
}
const destinations=[
 {page:'home',label:'Dashboard',icon:'home'},
 {page:'regulatory',label:'Library',icon:'library'},
 {page:'gap',label:'Gap assess',icon:'gap'},
 {page:'remediation',label:'Remediation',icon:'remediation'},
 {page:'cet',label:'CET',icon:'cet'},
 {page:'issues',label:'Issues',icon:'alert'},
 {page:'reports',label:'Reports',icon:'reports'}
] as const;
const extras=[
 {page:'registers',label:'Registers'},
 {page:'links',label:'Links'},
 {page:'reminders',label:'Reminders'},
 {page:'ai',label:'Intelligence'},
 {page:'builder',label:'Builder'},
 {page:'audit',label:'Audit log'},
 {page:'setup',label:'Setup'}
];
const ICONS:Record<string,string>={registers:'grid',links:'check',setup:'settings',audit:'search',reminders:'bell',builder:'filter',ai:'spark'};
/** Pages that belong to one module only. The others (Issues, Reminders, Audit log, Setup) are shared. */
const COMPLIANCE=['home','regulatory','gap','remediation','cet','reports','ai','builder','links'];
const store={get:()=>{try{return sessionStorage.getItem('nv-module')||''}catch{return ''}},set:(m:string)=>{try{sessionStorage.setItem('nv-module',m)}catch{/* private window */}}};
let lastModule=store.get();
const remember=(m:string)=>{if(m!==lastModule){lastModule=m;store.set(m)}};
type Mod='compliance'|'orm'|'continuity'|'technology';
const MODULES:{key:Mod;label:string;icon:string;on:(p:FrameProps)=>boolean;has:(page:string)=>boolean}[]=[
 {key:'compliance',label:'Compliance',icon:'library',on:p=>COMPLIANCE.some(x=>allowed(p,x)),has:x=>COMPLIANCE.includes(x)},
 {key:'orm',label:'Operational Risk',icon:'bolt',on:p=>allowed(p,'orm'),has:isOrmPage},
 {key:'continuity',label:'Continuity',icon:'shield',on:p=>allowed(p,'continuity'),has:x=>x==='continuity'},
 {key:'technology',label:'Technology Risk',icon:'clock',on:p=>allowed(p,'technology'),has:x=>x==='technology'}];
/** Which module is open: the page decides, and a shared page stays in the module the person came from. */
function moduleOf(p:FrameProps):Mod{const on=MODULES.filter(m=>m.on(p)),own=on.find(m=>m.has(p.activePage));if(own)remember(own.key);return on.find(m=>m.key===lastModule)?.key||on[0]?.key||'compliance'}
function ModuleSwitch({props}:{props:FrameProps}){const on=MODULES.filter(m=>m.on(props));if(on.length<2)return null;const now=moduleOf(props);
 const open=(k:Mod)=>{remember(k);props.onNavigate(k==='compliance'?([...destinations.map(d=>d.page as string)].find(p=>p!=='issues'&&allowed(props,p))||'issues'):k)};
 if(on.length>2)return <div className="nv-select-wrap orm-switch nv-module"><select className="nv-select" aria-label="Module" value={now} onChange={e=>open(e.target.value as Mod)}>{on.map(m=><option key={m.key} value={m.key}>{m.label}</option>)}</select></div>;
 return <div className="nv-segmented orm-switch" role="radiogroup" aria-label="Module">{on.map(m=><label key={m.key}><input type="radio" name="nv-module" checked={now===m.key} onChange={()=>open(m.key)}/><span>{m.label}</span></label>)}</div>}
function allowed(props:FrameProps,page:string){
 const list=props.pages||[];const keys=list.map(p=>typeof p==='string'?p:typeof p==='object'&&p!==null?String((p as {key?:string;page?:string;page_key?:string}).key||(p as {page?:string}).page||(p as {page_key?:string}).page_key||''):'').filter(Boolean);
 return props.permissions.includes('page:'+page)&&(!keys.length||keys.includes(page));
}
/** The logo comes from modules/brand.js, the same drawing as on the sign-in page. */
type Brand={icon:(move:string)=>string;word:(ink?:string,short?:boolean)=>string};
type Theme={get:()=>string;set:(mode:string)=>void};
function ThemeButton(){
 const theme=(window as unknown as {NoventraTheme?:Theme}).NoventraTheme,[mode,setMode]=useState(theme?.get()||'light');
 useEffect(()=>{const on=(e:Event)=>setMode((e as CustomEvent<string>).detail);window.addEventListener('noventra-theme',on);return()=>window.removeEventListener('noventra-theme',on)},[]);
 if(!theme)return null;const next=mode==='dark'?'light':'dark',label=next==='dark'?'Dark mode':'Light mode';
 return <button type="button" className="nv-btn nv-btn--ghost nv-theme" title={label} aria-label={'Switch to '+label.toLowerCase()} onClick={()=>theme.set(next)}><Icon name={next==='dark'?'moon':'sun'}/></button>
}
export function AppBar({props}:{props:FrameProps}){
 const brand=(window as unknown as {NoventraBrand?:Brand}).NoventraBrand,[mark]=useState(()=>brand?.icon('soft')||''),[name]=useState(()=>brand?.word('currentColor',true)||'');
 const initials=props.roleLabel.split(/\s+/).filter(Boolean).map(x=>x[0]).join('').slice(0,2).toUpperCase()||'N';
 return <header className="nv-appbar"><div className="nv-brand">{brand?<><span className="nv-mark nv-mark--logo" aria-hidden="true" dangerouslySetInnerHTML={{__html:mark}}/><span className="nv-brand-name"><span dangerouslySetInnerHTML={{__html:name}}/>{props.clientName&&<span className="nv-client">{props.clientName}</span>}</span></>:<><span className="nv-mark" aria-hidden="true">N</span><span>Noventra{props.clientName&&<span className="nv-client"> · {props.clientName}</span>}</span></>}</div>{props.switcher||<ModuleSwitch props={props}/>}<div className="nv-row"><span className="nv-pill nv-pill--plain">{props.roleLabel}</span><span className="nv-avatar" aria-label={props.roleLabel}>{initials}</span><ThemeButton/><button type="button" onClick={props.onSignOut} className="nv-btn nv-btn--ghost">Sign out</button></div></header>
}
export function Dock({props}:{props:FrameProps}){
 const [showMore,setShowMore]=useState(false);
 useEffect(()=>{if(!showMore)return;const key=(e:KeyboardEvent)=>{if(e.key==='Escape')setShowMore(false)};document.addEventListener('keydown',key);return()=>document.removeEventListener('keydown',key)},[showMore]);
 const mod=props.dock?'compliance':moduleOf(props),orm=mod!=='compliance',own=MODULES.find(m=>m.key===mod)!;
 const few=[{page:mod as string,label:own.label,icon:own.icon},{page:'registers',label:'Registers',icon:'grid'},{page:'issues',label:'Issues',icon:'alert'}].filter(x=>allowed(props,x.page));
 const main=(props.dock||(mod==='orm'?ORM_PAGES.filter(x=>x.page!=='issues'||allowed(props,'issues')):orm?few:null)||destinations.filter(x=>allowed(props,x.page))).map(x=>({page:x.page as string,label:x.label as string,icon:x.icon as string}));
 // People with few pages (such as the administrator) get them directly in the dock.
 const spare=props.dock?[]:extras.filter(x=>allowed(props,x.page)&&!(orm&&COMPLIANCE.includes(x.page))&&!main.some(m=>m.page===x.page));const direct=!!props.dock||main.length+spare.length<=5;
 const permitted=direct?[...main,...spare.map(x=>({...x,icon:ICONS[x.page]||'info'}))]:main;
 // CET and Reports are in the dock on wide screens and in this menu on phones.
 const other=[...permitted.slice(4).map(x=>({page:x.page as string,label:x.label as string,icon:x.icon as string,narrow:true})),...(direct?[]:spare.map(x=>({...x,icon:ICONS[x.page]||'info',narrow:false})))];
 return <div className="nv-dock-wrap">
  <nav className="nv-dock" aria-label="Main navigation">
   {permitted.map((d,i)=><button type="button" key={d.page} className={'nv-dock-entry '+(i>=4?'nv-dock-wide-only':'')} aria-current={props.activePage===d.page?'page':undefined} onClick={()=>{setShowMore(false);props.onNavigate(d.page)}}><Icon name={d.icon} size={22}/><span>{d.label}</span></button>)}
   {other.length?<button type="button" aria-haspopup="menu" aria-expanded={showMore} aria-current={!direct&&extras.some(x=>x.page===props.activePage)?'page':undefined} className={'nv-dock-entry '+(other.every(x=>x.narrow)?'nv-dock-narrow-only':'')} onClick={()=>setShowMore(p=>!p)}><Icon name="more" size={22}/><span>More</span></button>:null}
  </nav>
  {showMore&&<div className="nv-dock-more nv-glass" role="menu" aria-label="More destinations">{other.map(d=><button type="button" role="menuitem" className={d.narrow?'nv-dock-narrow-only':undefined} key={d.page} onClick={()=>{setShowMore(false);props.onNavigate(d.page)}}><Icon name={d.icon}/>{d.label}</button>)}<button type="button" role="menuitem" onClick={()=>setShowMore(false)}><Icon name="close"/>Close menu</button></div>}
 </div>;
}
