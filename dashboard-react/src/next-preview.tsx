import {useCallback,useEffect,useRef,useState} from 'react';
import {createRoot} from 'react-dom/client';
import {AppBar,Dock} from './components/Frame';
import {useToast,type PageContext} from './components/Workflow/lib';
import {ModuleMenu,NextPage,PAGES,PEOPLE,dockOf,type Api} from './components/Next';
import {person,seed,wake,type Db,type Who} from './components/Next/data';
import './dashboard.css';
import './components/Orm/orm.css';
// Clickable sample: made-up records only. No Supabase client, address or key.
/** Goes up whenever the shape of a record changes, so clicks saved by an older version are dropped instead of breaking the page. */
const SHAPE=3;
type Saved={v:number;db:Db;role:Who;page:string};
const fresh=()=>wake(seed());
type Hot={ready?:(f:(d:Partial<Saved>)=>void)=>void;snapshot?:(f:()=>Saved)=>void;data?:Partial<Saved>};
const hot=(window as unknown as {claude?:{hot?:Hot}}).claude?.hot;
const hash=()=>{const p=location.hash.slice(1);return PAGES.includes(p)?p:'home'};
function Sample({saved}:{saved:Partial<Saved>}){
 const [db,setDb]=useState<Db>(()=>saved.db||fresh()),[role,setRole]=useState<Who>(saved.role||'bu'),[at,setAt]=useState({page:location.hash?hash():saved.page||'home',id:'',n:0}),toast=useToast(),state=useRef<Saved>({v:SHAPE,db,role,page:at.page});state.current={v:SHAPE,db,role,page:at.page};
 useEffect(()=>{hot?.snapshot?.(()=>state.current);const f=()=>setAt(a=>hash()===a.page?a:{page:hash(),id:'',n:a.n+1});addEventListener('hashchange',f);return()=>removeEventListener('hashchange',f)},[]);
 const go=useCallback((page:string,id='')=>{setAt(a=>({page,id,n:a.n+1}));location.hash=page;window.scrollTo({top:0})},[]);
 const ctx:PageContext={role,permissions:[],email:'sample',committees:[],call:async()=>{throw new Error('Sample only')},uploadPdf:async f=>({storage_path:'sample',file_name:f.name}),openFile:async()=>{throw new Error('This is a sample. There is no real file.')},go,canPage:()=>true,reloadAccess:async()=>{}};
 const api:Api={db,role,ctx,set:setDb,go,say:toast.show,as:w=>{setRole(w);toast.show('Now you see it as '+person(w).label)},focus:at.id};
 return <><div className="orm-sample"><span className="nv-sample">Sample data</span><label>See it as<select value={role} onChange={e=>setRole(e.target.value as Who)}>{PEOPLE.map(p=><option key={p.value} value={p.value}>{p.label}</option>)}</select></label><button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>{setDb(fresh());go('home');toast.show('Sample reset')}}>Start again</button></div>
  <div className="nv-canvas"><div className="nv-page"><AppBar props={{activePage:at.page,permissions:[],roleLabel:person(role).label,onNavigate:go,onSignOut:()=>toast.show('This is a sample. There is no sign-in'),switcher:<ModuleMenu at={at.page} go={go} live={m=>toast.show(m+' is in the live system. It is not part of this sample')}/>}}/><main><NextPage api={api} at={at}/></main></div><Dock props={{activePage:at.page,permissions:[],roleLabel:'',onNavigate:go,onSignOut:()=>{},dock:dockOf(at.page)}}/></div>{toast.node}</>;
}
const root=createRoot(document.getElementById('root')!),start=(d?:Partial<Saved>)=>root.render(<Sample saved={d?.v===SHAPE?d:{role:d?.role,page:d?.page}}/>);
if(hot?.ready)hot.ready(start);else start(hot?.data);
