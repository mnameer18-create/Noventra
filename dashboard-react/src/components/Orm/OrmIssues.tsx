import {useState} from 'react';
import {Due,Facts,FileRow,FormSheet,History,PageHead,Queue,Returned,StatusPill,States,Tiles,severityTone,today,words,type FormSpec} from '../Workflow/lib';
import {daysBetween} from './deadlines';
import {canSee,entry,put,type Issue,type Role} from './store';
import {LinkRow,Steps,Waiting,flow,type Api} from './parts';
export const issueHolder=(i:Issue):Role|null=>i.status==='closed'?null:i.status==='open'?'bu':i.status==='hod'?'hod':i.verifier;
export const late=(i:Issue)=>i.status==='closed'?0:Math.max(0,daysBetween(i.due,today()));
const label=(i:Issue)=>i.status==='open'?(i.cause?'Being fixed':'Awaiting BU'):i.status==='hod'?'Awaiting HOD':i.status==='verify'?(i.verifier==='risk'?'Awaiting Risk':'Awaiting Compliance'):'Closed';
export default function OrmIssues({api}:{api:Api}){
 const {db,role}=api,[filter,setFilter]=useState('all'),[sel,setSel]=useState(api.focus),[form,setForm]=useState<FormSpec|null>(null);
 const all=db.issues.filter(i=>canSee(role,i.bu)),test:Record<string,(i:Issue)=>boolean>={all:()=>true,me:i=>issueHolder(i)===role,open:i=>i.status!=='closed',kri:i=>i.from==='KRI breach',le:i=>i.from==='Loss event',late:i=>late(i)>0},items=all.filter(test[filter]),i=items.find(x=>x.id===sel)||items[0],n=(k:string)=>all.filter(test[k]).length;
 return <div className="nv-wf"><PageHead eyebrow="Control Issue management" title="Control Issues" text="One list for every issue. The operational risk ones come from a red KRI or a loss event."/>
  <Tiles active={filter} onPick={setFilter} items={[{key:'me',label:'Waiting for me',value:n('me')},{key:'open',label:'Open issues',value:n('open')},{key:'kri',label:'From a KRI breach',value:n('kri')},{key:'le',label:'From a loss event',value:n('le')},{key:'late',label:'Overdue',value:n('late')}]}/>
  <div className="nv-split"><Queue title="Issue queue" items={items} idOf={x=>x.id} selected={i?.id} onSelect={setSel} empty="No issue matches this filter." render={x=><><span className="nv-qitem-top"><StatusPill label={label(x)} tone={x.status==='closed'?'success':late(x)?'danger':'info'}/><StatusPill label={words(x.severity)} tone={severityTone(x.severity)}/></span><span className="nv-qitem-title">{x.ref} · {x.title}</span><span className="nv-qitem-meta"><span>{x.from}</span>{x.status!=='closed'&&<Due date={x.due} overdue={late(x)}/>}</span></>}/>
  {i?<Detail key={i.id} i={i} api={api} open={setForm}/>:<section className="nv-glass nv-split-main"><States state="empty" title="Nothing selected" detail="Choose an issue."/></section>}</div>
  {form&&<FormSheet spec={form} ctx={api.ctx} onClose={()=>setForm(null)} onDone={m=>{setForm(null);api.say(m)}}/>}</div>;
}
function Detail({i,api,open}:{i:Issue;api:Api;open:(f:FormSpec)=>void}){
 const {role}=api,upd=(f:(x:Issue)=>Issue)=>api.change(d=>({...d,issues:put(d.issues,i.id,f)}),['',{}]);
 const step=(ok:boolean,to:Issue['status'],s:string,title:string,submit:string,done:string):FormSpec=>({title,submit,danger:!ok,done,fields:[{name:'c',label:'Comment',kind:'area',required:!ok}],run:async v=>upd(y=>({...y,status:to,trail:[...y.trail,entry(role,s,ok?(to==='closed'?'closed':'approved'):'returned',v.c)]}))});
 return <section className="nv-glass nv-split-main nv-stack nv-wf-detail" id="nv-detail" aria-label="Issue detail">
  <div><span className="nv-row"><StatusPill label={label(i)} tone={i.status==='closed'?'success':'info'}/><StatusPill label={i.from}/></span><h2 className="text-title-3">{i.ref} · {i.title}</h2></div>
  <Facts items={[['Business Unit',i.bu],['Severity',<StatusPill label={words(i.severity)} tone={severityTone(i.severity)}/>],['Target date',<Due date={i.due} overdue={late(i)}/>],['Checked by',i.verifier==='risk'?'Risk':'Compliance']]}/>
  <LinkRow icon={i.link.page==='kri'?'reports':'bolt'} title={'Open '+i.link.ref} text={'Where this issue came from: '+i.from} onOpen={()=>api.go(i.link.page,i.link.id)}/>
  {i.status==='open'&&<Returned trail={i.trail}/>}
  {i.cause&&<div className="nv-wf-two"><div><h3 className="text-headline">Root cause</h3><p className="text-body">{i.cause}</p></div><div><h3 className="text-headline">Fix and prevention</h3><p className="text-body">{i.action}</p></div></div>}
  {i.file&&<FileRow file={{file_name:i.file,storage_path:'sample'}} ctx={api.ctx} label="Evidence"/>}
  <div><h3 className="text-headline">Approval trail</h3><Steps label="Approval trail" steps={flow([{step:'bu',role:'BU owner',note:'Fix it and send the PDF'},{step:'hod',role:'HOD',note:'Verify or return'},{step:i.verifier,role:i.verifier==='risk'?'Risk':'Compliance',note:'Close or return'}],i.trail,i.status==='closed'?null:i.status==='open'?'bu':i.status==='verify'?i.verifier:'hod')}/></div>
  <Waiting role={role} now={issueHolder(i)} bu={i.bu}/>
  <div className="nv-row">{role==='bu'&&i.status==='open'&&<button type="button" className="nv-btn nv-btn--primary" onClick={()=>open({title:'Send the fix',submit:'Send to HOD',done:'Fix sent to the HOD',fields:[{name:'cause',label:'Root cause',kind:'area',required:true,initial:i.cause||''},{name:'action',label:'What was fixed, and what stops it happening again?',kind:'area',required:true,initial:i.action||''},{name:'file',label:'Evidence',kind:'pdf',help:'Needed in the real system. Optional in this sample.'}],run:async(v,f)=>upd(y=>({...y,cause:v.cause,action:v.action,file:f?.file_name||y.file,status:'hod',trail:[...y.trail,entry(role,'bu','submitted')]}))})}>Send the fix</button>}
   {role==='hod'&&i.status==='hod'&&<><button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(step(true,'verify','hod','Verify the fix','Verify and send on','Verified. Now with '+(i.verifier==='risk'?'Risk':'Compliance')))}>Verify</button><button type="button" className="nv-btn" onClick={()=>open(step(false,'open','hod','Return to the BU owner','Return','Returned to the BU owner'))}>Return with comment</button></>}
   {role===i.verifier&&i.status==='verify'&&<><button type="button" className="nv-btn nv-btn--primary" onClick={()=>open(step(true,'closed',i.verifier,'Close the issue','Close issue','Issue closed'))}>Close issue</button><button type="button" className="nv-btn" onClick={()=>open(step(false,'open',i.verifier,'Return to the BU owner','Return','Returned to the BU owner'))}>Return with comment</button></>}</div>
  <History entries={i.trail}/></section>;
}
