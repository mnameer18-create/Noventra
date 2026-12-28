import {useState} from 'react';
import {createRoot} from 'react-dom/client';
import {AppBar,Dock} from './components/Frame';
import {useToast,type PageContext} from './components/Workflow/lib';
import {ORM_PAGES,OrmPage,ROLES,useOrmSample,type Role} from './components/Orm';
import './dashboard.css';
import './components/Orm/orm.css';
// Clickable sample: made-up records only. No Supabase client, address or key.
function Sample(){
 const start=new URLSearchParams(location.hash.slice(1)),[role,setRole]=useState<Role>((start.get('role') as Role)||'bu'),s=useOrmSample(),toast=useToast(),me=ROLES.find(r=>r.value===role)!;
 const ctx:PageContext={role,permissions:[],email:'sample',committees:['Board','Management meeting'],call:async()=>{throw new Error('Sample only')},uploadPdf:async f=>({storage_path:'sample',file_name:f.name}),openFile:async()=>{throw new Error('This is a sample. There is no real file.')},go:s.go,canPage:()=>true,reloadAccess:async()=>{}};
 const api={db:s.db,role,who:me.who,ctx,change:s.change,go:s.go,say:toast.show,focus:s.at.id};
 const frame={activePage:s.at.page,permissions:[],roleLabel:me.label,dock:ORM_PAGES,onNavigate:(p:string)=>s.go(p),onSignOut:()=>toast.show('This is a sample. There is no sign-in'),switcher:<div className="nv-segmented orm-switch" role="radiogroup" aria-label="Module"><label><input type="radio" name="module" checked={false} onChange={()=>toast.show('Compliance is the live system. This sample shows Operational Risk only')}/><span>Compliance</span></label><label><input type="radio" name="module" checked readOnly/><span>Operational Risk</span></label></div>};
 return <><div className="orm-sample"><span className="nv-sample">Sample data</span><label>See it as<select value={role} onChange={e=>{setRole(e.target.value as Role);s.go('orm')}}>{ROLES.map(r=><option key={r.value} value={r.value}>{r.label}</option>)}</select></label><button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>{s.reset();s.go('orm');toast.show('Sample reset')}}>Start again</button></div>
  <div className="nv-canvas"><div className="nv-page"><AppBar props={frame}/><main><OrmPage api={api} at={s.at}/></main></div><Dock props={frame}/></div>{toast.node}</>;
}
createRoot(document.getElementById('root')!).render(<Sample/>);
