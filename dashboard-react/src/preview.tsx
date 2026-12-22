import {useState} from 'react';
import {createRoot} from 'react-dom/client';
import Dashboard from './components/Dashboard';
import {AppBar,Dock} from './components/Frame';
import {Select} from './components/Shared';
import type {DashboardData,DashboardProps} from './types';
import './dashboard.css';

// Every value on this page is synthetic. No Supabase client, URL or credentials.
const metrics={
 regulatory_total:148,regulatory_pending:23,gap_total:42,gap_compliant:18,gap_partial:11,gap_non_compliant:13,
 gap_pending:7,actions_open:26,actions_closed:12,actions_overdue:6,evidence_pending:9,pending_decisions:14,
 cet_total:36,cet_reviewed:31,cet_ineffective:4,cet_score:86
};
const catalog=[
 {widget_key:'regulatory_requirements',name:'Regulatory requirements',allowed_sizes:['compact','wide','full'] as ('compact'|'wide'|'full')[]},
 {widget_key:'gap_findings',name:'Gap findings'},
 {widget_key:'remediation_actions',name:'Remediation actions'},
 {widget_key:'cet_effectiveness',name:'CET effectiveness'},
 {widget_key:'pending_decisions',name:'Pending decisions'},
 {widget_key:'overdue_actions',name:'Overdue actions'},
 {widget_key:'evidence_review',name:'Evidence review'},
 {widget_key:'compliance_trend',name:'Compliance trend',allowed_sizes:['wide','full'] as ('wide'|'full')[]}
];
const startData:DashboardData={
 metrics, catalog,generated_at:'2026-12-17T14:12:00.000Z',
 trend:[{month:'Jul',findings:9,actions:4,closed:2},{month:'Aug',findings:12,actions:6,closed:3},{month:'Sep',findings:7,actions:8,closed:5},{month:'Oct',findings:14,actions:10,closed:8},{month:'Nov',findings:10,actions:9,closed:7},{month:'Dec',findings:6,actions:5,closed:4}],
 items:[{widget_key:'regulatory_requirements',size:'compact'},{widget_key:'gap_findings',size:'compact'},{widget_key:'remediation_actions',size:'compact'},{widget_key:'cet_effectiveness',size:'compact'},{widget_key:'pending_decisions',size:'wide'},{widget_key:'overdue_actions',size:'compact'},{widget_key:'evidence_review',size:'compact'},{widget_key:'compliance_trend',size:'wide'}],
 filters:{period_days:365,business_unit:''},layouts:[],active_layout:null
};
const route:{id:string;label:string;preview:string}[]=[
 {id:'home',label:'Dashboard',preview:'Dashboard'},
 {id:'regulatory',label:'Regulatory Library',preview:'GapAssessment'},
 {id:'gap',label:'Gap assessment',preview:'GapAssessment'},
 {id:'remediation',label:'Remediation',preview:'Remediation'},
 {id:'cet',label:'CET',preview:'CETTesting'},
 {id:'cim',label:'Control Issues (design only)',preview:'ControlIssues'},
 {id:'reports',label:'Reports (design only)',preview:'Reports'},
 {id:'dock',label:'Bottom dock',preview:'Dock'},
 {id:'audit',label:'Audit components (design only)',preview:'ApprovalTrail'}
];
const permissionList=['home','regulatory','gap','remediation','cet','reports','reminders','ai','builder','audit','users'].map(p=>'page:'+p);
function Preview(){
 const [page,setPage]=useState('home');
 const [data,setData]=useState<DashboardData>(startData);
 const [notice,setNotice]=useState('');
 const frame={activePage:page,pages:permissionList.map(p=>p.replace('page:','')),permissions:permissionList,roleLabel:'Head of Compliance',onNavigate:setPage,onSignOut:()=>setNotice('Preview only. There is no signed-in session.')};
 const navigation:DashboardProps['onNavigate']=p=>setPage(p);
 const documents=[{id:'demo-bcm',title:'Business Continuity Management',review_status:'pending_review'},{id:'demo-rmit',title:'Risk Management in Technology',review_status:'verified'}];
 const actions=[{id:'demo-a',action_title:'Review the recovery evidence',status:'in_progress',due_date:'2027-01-18',owner_business_unit:'IT Operations'},{id:'demo-b',action_title:'Evaluate payment systems controls',status:'open',due_date:'2027-02-10',owner_business_unit:'Cards & Payments'}];
 return <div className="nv-canvas" data-preview-only="true"><div className="nv-page">
   <div className="nv-row nv-preview-banner"><span className="nv-sample">Sample data</span><strong>Design preview · Synthetic records only · No backend connection</strong></div>
   <div className="nv-preview-menu"><Select label="Preview screen" value={page} onChange={setPage} options={route.map(r=>({value:r.id,label:r.label}))}/></div>
   {page==='home'?<>
     <AppBar props={frame}/>
     <Dashboard data={data} permissions={permissionList} relationships={[]} roleLabel="Head of Compliance" previewMode businessUnits={[{name:'IT Operations'},{name:'Cards & Payments'}]} regulatoryDocuments={documents} remediationActions={actions} onNavigate={navigation}
       onRefresh={async()=>setData(d=>({...d,loadError:false}))}
       onSave={async p=>setData(d=>({...d,items:p.items,filters:p.filters,active_layout:{id:'preview',name:p.name},layouts:[{id:'preview',name:p.name}]}))}
       onChangeLayout={async()=>{}} onApplyFilters={async f=>setData(d=>({...d,filters:f}))}/>
     <Dock props={frame}/>
   </>:<section className="nv-glass" aria-label="Design-only screen">
     <p className="nv-muted">This screen is an approved design-system preview, not a connected live feature.</p>
     <iframe className="nv-preview-screen" title={route.find(r=>r.id===page)?.label||'Design preview'} src={'../design-system/components/'+(route.find(r=>r.id===page)?.preview||'GapAssessment')+'/index.html'} sandbox="allow-scripts"/>
   </section>}
   {notice&&<p role="status" className="nv-muted">{notice}</p>}
 </div></div>;
}
createRoot(document.getElementById('root')!).render(<Preview/>);
