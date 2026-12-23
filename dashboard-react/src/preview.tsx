import {useState} from 'react';
import {createRoot} from 'react-dom/client';
import Dashboard from './components/Dashboard';
import RegulatoryLibrary,{type RegulatoryWorkspace} from './components/RegulatoryLibrary';
import GapAssessment,{type GapWorkspace} from './components/GapAssessment';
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
const sampleLibrary:RegulatoryWorkspace={
 selected_document_id:'pd-a',
 documents:[
  {id:'pd-a',title:'Risk Management in Technology',document_code:'BNM/RMiT',effective_date:null,clause_count:2,pending_review_count:1,ingestion_status:'processed'},
  {id:'pd-b',title:'Business Continuity Management',document_code:'BNM/BCM',effective_date:'2027-01-31',clause_count:1,pending_review_count:1,ingestion_status:'processed'}
 ],
 clauses:[
  {id:'cl-a',document_id:'pd-a',clause_number:'8.2',section_title:'Technology risk',page_start:22,classification:'S',requirement_text:'A financial institution shall establish appropriate technology risk controls.',review_status:'pending_review',applicability_status:'pending_review'},
  {id:'cl-b',document_id:'pd-a',clause_number:'10.1',section_title:'Resilience',page_start:41,classification:'G',requirement_text:'A financial institution should periodically assess recovery capabilities.',review_status:'confirmed',applicability_status:'applicable'},
  {id:'cl-c',document_id:'pd-b',clause_number:'7.4',section_title:'Business continuity',page_start:18,classification:'unclassified',requirement_text:'A financial institution shall maintain an approved business continuity programme.',review_status:'pending_review',applicability_status:'pending_review'}
 ]
};
const sampleGap:GapWorkspace={
 selected_assessment_id:'assessment-1',
 assessments:[{assessment_id:'assessment-1',title:'Technology risk assessment',display_status:'pending_review',regulatory_document_title:'Risk Management in Technology'}],
 business_units:[{id:'bu-ops',name:'IT Operations'},{id:'bu-pay',name:'Cards & Payments'}],
 findings:[
  {id:'finding-1',assessment_id:'assessment-1',clause_number:'8.2',classification:'S',finding_summary:'Review access governance',status:'pending_review',outcome:'not_assessed',ai_proposed_outcome:'non_compliant',ai_confidence:0.82,ai_analysis:'Control coverage needs human validation',requirement_text:'The institution shall maintain appropriate access controls.',regulatory_document_title:'Risk Management in Technology',regulatory_section:'Access management',regulatory_page_start:22,internal_document_title:'Technology Access Standard',internal_section_number:'4.3',internal_page_start:11,internal_source_text:'Access review is performed periodically.'},
  {id:'finding-2',assessment_id:'assessment-1',clause_number:'10.1',classification:'G',finding_summary:'Document recovery testing',status:'confirmed',outcome:'non_compliant',ai_proposed_outcome:'non_compliant',ai_confidence:0.91,requirement_text:'The institution should test recovery arrangements.',regulatory_document_title:'Risk Management in Technology',regulatory_section:'Resilience',regulatory_page_start:41,internal_document_title:'BCM Framework',internal_section_number:'9.2',internal_page_start:27,internal_source_text:'Annual exercises are required.'}
 ]
};
function Preview(){
 const [page,setPage]=useState(new URLSearchParams(window.location.search).get('screen')||'home');
 const [data,setData]=useState<DashboardData>(startData);
 const [library,setLibrary]=useState<RegulatoryWorkspace>(sampleLibrary);
 const [gapData,setGapData]=useState<GapWorkspace>(sampleGap);
 const [notice,setNotice]=useState('');
 const simulation=new URLSearchParams(window.location.search).get('failure')||'';
 const actionPermissions=['clause_review','gap_review','finding_create','regulatory_upload','internal_upload'];
 const frame={activePage:page,pages:permissionList.map(p=>p.replace('page:','')),permissions:permissionList,roleLabel:'Head of Compliance',onNavigate:setPage,onSignOut:()=>setNotice('Preview only. There is no signed-in session.')};
 const navigation:DashboardProps['onNavigate']=p=>setPage(p);
 const documents=[{id:'demo-bcm',title:'Business Continuity Management',review_status:'pending_review'},{id:'demo-rmit',title:'Risk Management in Technology',review_status:'verified'}];
 const actions=[{id:'demo-a',action_title:'Review the recovery evidence',status:'in_progress',due_date:'2027-01-18',owner_business_unit:'IT Operations'},{id:'demo-b',action_title:'Evaluate payment systems controls',status:'open',due_date:'2027-02-10',owner_business_unit:'Cards & Payments'}];
 return <div className="nv-canvas" data-preview-only="true"><div className="nv-page">
   <div className="nv-row nv-preview-banner"><span className="nv-sample">Sample data</span><strong>Design preview · Synthetic records only · No backend connection</strong></div>
   <div className="nv-preview-menu"><Select label="Preview screen" value={page} onChange={setPage} options={route.map(r=>({value:r.id,label:r.label}))}/></div>
   <AppBar props={frame}/>
   {page==='regulatory'&&<RegulatoryLibrary workspace={library} error={simulation==='library'?'Document service temporarily unavailable':undefined} permissions={actionPermissions}
     onSelect={async id=>{if(simulation==='document')throw new Error('Document could not be loaded');setLibrary(x=>({...x,selected_document_id:id}))}}
     onReview={async p=>setLibrary(x=>({...x,clauses:x.clauses.map(c=>c.id===p.p_clause_id?{...c,review_status:p.p_review_status,classification:p.p_classification,applicability_status:p.p_applicability_status,applicability_rationale:p.p_rationale||undefined}:c)}))}
     onUpload={()=>setNotice('Sample data: document upload is available only in the signed-in application.')}
     onRetry={async()=>{}}/>}
   {page==='gap'&&<GapAssessment workspace={gapData} error={simulation==='gap'?'Gap workspace temporarily unavailable':undefined} permissions={actionPermissions}
     onSelect={async id=>setGapData(x=>({...x,selected_assessment_id:id}))}
     onDecision={async p=>setGapData(x=>({...x,findings:x.findings.map(f=>f.id===p.p_finding_id?{...f,status:'confirmed',outcome:p.p_outcome,reviewer_comment:p.p_rationale||undefined}:f)}))}
     onCreate={async p=>setGapData(x=>({...x,findings:x.findings.map(f=>f.id===p.p_finding_id?{...f,remediation_action_id:'sample-action'}:f)}))}
     onInternalUpload={()=>setNotice('Sample data: internal document upload is available only in the signed-in application.')}
     onRetry={async()=>{}}/>}
   {page==='gap'&&<section className="nv-glass" aria-label="Future review fields"><div className="nv-card-head"><h2 className="text-headline">Additional review concepts</h2><span className="nv-sample">Sample data</span></div>
      <p className="nv-muted">Design concepts only. Not available in the signed-in application.</p>
      <dl className="nv-library-date"><dt>AI-suggested Business Unit</dt><dd>IT Operations</dd><dt>Accountable senior officer</dt><dd>Senior Officer (sample)</dd><dt>BNM submission record</dt><dd>Submission recorded (sample)</dd></dl>
      <p>Highlighted comparison concept: <strong>access controls</strong> appear in the regulatory text and the internal document.</p>
      <p className="nv-muted">Future PDF navigation: open the cited source document at page 22.</p>
     </section>}
   {page==='home'?<>
     <Dashboard data={data} permissions={permissionList} relationships={[]} roleLabel="Head of Compliance" previewMode businessUnits={[{name:'IT Operations'},{name:'Cards & Payments'}]} regulatoryDocuments={documents} remediationActions={actions} onNavigate={navigation}
       onRefresh={async()=>setData(d=>({...d,loadError:false}))}
       onSave={async p=>setData(d=>({...d,items:p.items,filters:p.filters,active_layout:{id:'preview',name:p.name},layouts:[{id:'preview',name:p.name}]}))}
       onChangeLayout={async()=>{}} onApplyFilters={async f=>setData(d=>({...d,filters:f}))}/>
   </>:page==='regulatory'||page==='gap'?null:<section className="nv-glass" aria-label="Design-only screen">
     <p className="nv-muted">This screen is an approved design-system preview, not a connected live feature.</p>
     <iframe className="nv-preview-screen" title={route.find(r=>r.id===page)?.label||'Design preview'} src={'../design-system/components/'+(route.find(r=>r.id===page)?.preview||'GapAssessment')+'/index.html'} sandbox="allow-scripts"/>
   </section>}
   <Dock props={frame}/>
   {notice&&<p role="status" className="nv-muted">{notice}</p>}
 </div></div>;
}
createRoot(document.getElementById('root')!).render(<Preview/>);
