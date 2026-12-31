import {useMemo,useState} from 'react';
import {Gate,PageHead,SearchBox,StatusPill,States,Tiles,day,moment,setFocus,useLoad,words,type PageContext} from './lib';
type Reminder={reminder_id:string;entity_id?:string;entity_type?:string;action_title?:string;message?:string;business_unit?:string;effective_due_date?:string;escalation_level:number;recipient_role?:string;reminder_status:string;item_done?:boolean;sent_at?:string;created_at:string};
type Data={reminders:{queue:Reminder[]}};
const PAGE:Record<string,string>={remediation_action:'remediation',cet_test:'cet',control_issue:'issues',issue_action:'issues',register_contract:'registers',register_vendor:'registers'};
const WHO:Record<string,string>={bu_maker:'BU owner',bu_head:'HOD',head_compliance:'Head of Compliance'};
/** Who received it. A unit without a HOD is covered by the Head of Compliance. */
const to=(r:Reminder)=>r.recipient_role==='head_compliance'?'hoc':r.recipient_role==='bu_head'?'hod':'owner';
export default function Reminders({ctx}:{ctx:PageContext}){
 const load=useLoad<Data>(ctx,'get_phase3_7_workspace_v1');const [filter,setFilter]=useState('all'),[q,setQ]=useState('');const all=load.data?.reminders?.queue||[];
 const rows=useMemo(()=>all.filter(r=>filter==='all'||(filter==='failed'?r.reminder_status==='failed':to(r)===filter)).filter(r=>!q||[r.action_title,r.message,r.business_unit].join(' ').toLowerCase().includes(q.toLowerCase())),[all,filter,q]);
 const n=(f:(r:Reminder)=>boolean)=>all.filter(f).length;
 return <div className="nv-wf"><PageHead eyebrow="Reminders" title="Reminders and escalation" text="Noventra checks due dates every morning. Late items go to the HOD first, then to the Head of Compliance."/>
  <Gate load={load} title="Reminders"><Tiles active={filter} onPick={setFilter} items={[{key:'owner',label:'To BU owner',value:n(r=>to(r)==='owner')},{key:'hod',label:'To HOD',value:n(r=>to(r)==='hod')},{key:'hoc',label:'To Head of Compliance',value:n(r=>to(r)==='hoc')},{key:'failed',label:'Could not be sent',value:n(r=>r.reminder_status==='failed')}]}/>
   <section className="nv-glass nv-stack nv-wf-gap"><SearchBox label="Search reminders" value={q} onChange={setQ}/>{all.length>=200&&<p className="text-caption nv-muted">Showing the latest {all.length} reminders. The numbers above count these.</p>}
    {!rows.length?<States state="empty" title="No reminders" detail={all.length?'No reminder matches this filter.':'Nothing is due soon or overdue.'}/>:<ul className="nv-wf-list">{rows.map(r=>{const page=PAGE[r.entity_type||'remediation_action'];return <li key={r.reminder_id}><div><span className="nv-qitem-top"><StatusPill label={'To '+(WHO[r.recipient_role||'']||'BU owner')} tone={r.escalation_level===2?'danger':r.escalation_level===1?'warning':'info'}/><StatusPill label={words(r.entity_type||'remediation_action')}/>{r.item_done&&<StatusPill label="Done since" tone="success"/>}{r.reminder_status!=='sent'&&<StatusPill label={words(r.reminder_status)} tone={r.reminder_status==='failed'?'danger':'plain'}/>}</span><p className="text-body-strong">{r.message||r.action_title}</p><p className="text-caption nv-muted">{[r.business_unit,'Due '+day(r.effective_due_date),moment(r.sent_at||r.created_at)].filter(Boolean).join(' · ')}</p></div>{ctx.canPage(page)&&<button type="button" className="nv-btn" onClick={()=>{if(page==='registers')setFocus(r.entity_id||'');ctx.go(page)}}>Open {words(r.entity_type||'remediation_action')}</button>}</li>})}</ul>}
   </section></Gate></div>;
}
