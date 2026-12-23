import {useEffect,useMemo,useState} from 'react';
import type {DashboardData,DashboardFilters,DashboardProps,ModuleKey,Widget,WidgetSize} from '../../types';
import {GlassCard,MetricTile,StatusPill,Select,Sheet,Toast,Icon,States,Donut,LineTrend,QueueItem} from '../Shared';

type MetricKey= keyof NonNullable<DashboardData['metrics']>;
const specs:{key:string;title:string;metric:MetricKey;extra?:MetricKey;page:ModuleKey}[]=[
 {key:'regulatory_requirements',title:'Regulatory requirements',metric:'regulatory_total',extra:'regulatory_pending',page:'regulatory'},
 {key:'gap_findings',title:'Gap findings',metric:'gap_total',extra:'gap_pending',page:'gap'},
 {key:'remediation_actions',title:'Remediation actions',metric:'actions_open',extra:'actions_closed',page:'remediation'},
 {key:'cet_effectiveness',title:'CET effectiveness',metric:'cet_score',extra:'cet_total',page:'cet'},
 {key:'pending_decisions',title:'Pending decisions',metric:'pending_decisions',page:'gap'},
 {key:'overdue_actions',title:'Overdue actions',metric:'actions_overdue',page:'remediation'},
 {key:'evidence_review',title:'Evidence review',metric:'evidence_pending',page:'remediation'}
];
const fmt=(n:unknown)=>typeof n==='number'&&Number.isFinite(n)?n.toLocaleString('en-MY'):'—';
const date=(s?:string)=>{if(!s)return '';const d=new Date(s);return Number.isNaN(d.getTime())?'':new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'Asia/Kuala_Lumpur'}).format(d)};
function formatMetric(k:MetricKey,m:DashboardData['metrics']){const n=m?.[k];if(typeof n!=='number'||!Number.isFinite(n))return undefined;
 // The service returns 0 when no assessment has been approved; that is "no score", not 0% effective.
 if(k==='cet_score')return n===0&&!m?.cet_reviewed?'No score yet':n.toLocaleString('en-MY',{maximumFractionDigits:1})+'%';return fmt(n)}
const NAMES:Record<string,string>={not_assessed:'Not assessed',partially_compliant:'Partially compliant',non_compliant:'Non-compliant',pending_review:'Pending review',pending_validation:'Under review',in_progress:'In progress'};
export const label=(v?:string)=>{if(!v)return undefined;const t=NAMES[v]||v.replace(/_/g,' ');return t.charAt(0).toUpperCase()+t.slice(1)};
const EXTRA:Partial<Record<MetricKey,string>>={regulatory_pending:'pending review',gap_pending:'pending review',actions_closed:'closed',cet_total:'tests'};
const time=(s:string)=>new Intl.DateTimeFormat('en-GB',{hour:'2-digit',minute:'2-digit',timeZone:'Asia/Kuala_Lumpur'}).format(new Date(s))+' MYT';
const COLORS={compliant:'var(--chart-compliant)',partial:'var(--chart-partial)',non:'var(--chart-noncompliant)',neutral:'var(--chart-na)'};
const metricAvailable=(v:unknown)=>typeof v==='number'&&Number.isFinite(v);
export default function Dashboard({overview,data,permissions,relationships=[],relationshipError,scopeBusinessUnit,onNavigate,onRefresh,onSave,onChangeLayout,onApplyFilters,regulatoryDocuments=[],remediationActions=[],businessUnits=[]}:DashboardProps){
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[toast,setToast]=useState('');
 const [custom,setCustom]=useState(false);
 const [filters,setFilters]=useState<DashboardFilters>(data.filters||{period_days:365,business_unit:''});
 const [name,setName]=useState(data.active_layout?.name||'My dashboard');
 const [items,setItems]=useState<Widget[]>(data.items||[]);
 const m=data.metrics;
 const valid=Boolean(m)&&!data.loadError;
 const can=(p:string)=>permissions.includes('page:'+p);
 useEffect(()=>{setItems(data.items||[]);setFilters(data.filters||{period_days:365,business_unit:''})},[data.items,data.filters]);
 const catalog=useMemo(()=>data.catalog||[],[data.catalog]);
 const defaultVisible:Widget[]=specs.slice(0,4).map(x=>({widget_key:x.key,size:'compact'}));
 const displayItems=items.length?items:((data.items||[]).length?data.items!:defaultVisible);
 const widgets=displayItems.filter(x=>catalog.some(y=>y.widget_key===x.widget_key)||specs.some(y=>y.key===x.widget_key)||x.widget_key==='compliance_trend');
 async function act(op:()=>Promise<void>,success?:string){setBusy(true);setError('');try{await op();if(success)setToast(success)}catch(e){setError(e instanceof Error?e.message:String(e))}finally{setBusy(false)}}
 function mutate(key:string,action:'remove'|'up'|'down'|'size'|'add'){
   setItems(prev=>{const list=[...prev];const i=list.findIndex(x=>x.widget_key===key);
     if(action==='add'){if(i<0&&list.length<12)list.push({widget_key:key,size:'compact'});return list}
     if(i<0)return list;
     if(action==='remove')return list.filter(x=>x.widget_key!==key);
     if(action==='size'){const choices:WidgetSize[]=['compact','wide','full'];const allowed=catalog.find(x=>x.widget_key===key)?.allowed_sizes||choices;
       const index=allowed.indexOf(list[i].size);list[i]={...list[i],size:allowed[(index+1)%allowed.length]||'compact'};return list}
     const other=i+(action==='up'?-1:1);
     if(other>=0&&other<list.length){[list[i],list[other]]=[list[other],list[i]]}
     return list
   });
 }
 const clauseChart=valid&&metricAvailable(m?.gap_compliant)&&metricAvailable(m?.gap_partial)&&metricAvailable(m?.gap_non_compliant)
   ?[{label:'Compliant',value:m!.gap_compliant!,color:COLORS.compliant},{label:'Partial',value:m!.gap_partial!,color:COLORS.partial},{label:'Non-compliant',value:m!.gap_non_compliant!,color:COLORS.non}]:[];
 const generated=(data as DashboardData&{generated_at?:string}).generated_at;
 function widget(w:Widget){
  const spec=specs.find(x=>x.key===w.widget_key);
  if(w.widget_key==='compliance_trend')return <GlassCard title="New gap findings by month"><div className="nv-card-head"><h2 className="text-headline">New gap findings by month</h2></div><LineTrend points={data.trend||[]} series="findings"/></GlassCard>;
  if(!spec)return null;
  const extra=spec.extra&&EXTRA[spec.extra]&&metricAvailable(m?.[spec.extra])?fmt(m?.[spec.extra])+' '+EXTRA[spec.extra]:undefined;
  return <MetricTile label={spec.title} value={valid?formatMetric(spec.metric,m):undefined} detail={valid?extra:undefined} onClick={can(spec.page)?()=>onNavigate(spec.page):undefined}/>;
 }
 return <main className="nv-dashboard" aria-label="Compliance dashboard">
  <div className="nv-header">
   <div className="text-eyebrow">Compliance dashboard {generated?'· as of '+date(generated)+', '+time(generated):''}</div>
   <h1 className="text-title-1">Compliance overview</h1>
   <p className="text-body">Gaps, overdue work and testing in one place. Select a figure to open the page behind it.</p>
  </div>
  <GlassCard compact className="dash-filter-panel" title="Dashboard filters">
    <div className="dash-filters">
      <Select label="Reporting period" value={String(filters.period_days??365)} onChange={v=>setFilters(p=>({...p,period_days:Number(v)}))} options={[{value:'30',label:'Last 30 days'},{value:'90',label:'Last 90 days'},{value:'365',label:'Last 365 days'},{value:'3650',label:'All records'}]}/>
      {scopeBusinessUnit?<div className="nv-field"><label className="nv-label" htmlFor="dashboard-business-unit">Business Unit</label><input className="nv-input" id="dashboard-business-unit" value={scopeBusinessUnit} readOnly/></div>
       :<Select label="Business Unit" value={filters.business_unit||''} onChange={v=>setFilters(p=>({...p,business_unit:v}))} options={[{value:'',label:'All Business Units'},...businessUnits.map(b=>({value:b.name,label:b.name}))]}/>}
      <Select label="Saved layout" value={data.active_layout?.id||''} onChange={id=>act(()=>onChangeLayout(id||null))} options={[{value:'',label:'Default layout'},...(data.layouts||[]).map(x=>({value:x.id,label:x.name}))]}/>
      <div className="nv-row dash-filter-buttons"><button type="button" className="nv-btn nv-btn--primary" onClick={()=>act(()=>onApplyFilters(scopeBusinessUnit?{...filters,business_unit:scopeBusinessUnit}:filters))} disabled={busy}>Apply filters</button><button type="button" className="nv-btn nv-btn--ghost" onClick={()=>act(onRefresh)} disabled={busy} aria-label="Refresh dashboard">Refresh</button></div>
    </div>
  </GlassCard>
  {error&&<div className="nv-dashboard-error" role="alert"><States state="error" title="Action failed" detail={error} onRetry={()=>setError('')}/></div>}
  {data.loadError?<States state="error" title="Dashboard data unavailable" detail="The dashboard could not be loaded. No sample figures have been shown." onRetry={()=>act(onRefresh)}/>:
    !m?<States state="empty" title="No dashboard data" detail="No metrics were returned for this workspace." onRetry={()=>act(onRefresh)}/>:
    <>
     {typeof m.pending_decisions==='number'&&<GlassCard title="Needs attention" className="dash-attention"><h2 className="text-headline">Needs attention</h2>
      <div className="text-display nv-num">{m.pending_decisions===0?'No decisions waiting':fmt(m.pending_decisions)+(m.pending_decisions===1?' decision waiting':' decisions waiting')}</div>
      <div className="nv-chip-row">{([['actions_overdue','Overdue actions','remediation'],['evidence_pending','Evidence to review','remediation'],['gap_pending','Gap findings to review','gap'],['cet_ineffective','Ineffective controls','cet']] as [MetricKey,string,ModuleKey][])
       .filter(([k])=>Boolean(m[k])).map(([k,t,page])=><button type="button" className="nv-chip" key={k} disabled={!can(page)} onClick={()=>onNavigate(page)}>{t} · {fmt(m[k])}</button>)}</div></GlassCard>}
     <div className="nv-dashboard-actions"><h2 className="text-headline">Key figures</h2><button type="button" className="nv-btn nv-btn--ghost" onClick={()=>setCustom(x=>!x)}><Icon name="settings" size={18}/> Customise</button></div>
     <div className="dash-grid">
      {widgets.map(w=>{const rendered=widget(w);if(!rendered)return null;return <div key={w.widget_key} className={'dash-w dash-w--'+w.size}>{rendered}</div>})}
      {clauseChart.length>0&&<div className="dash-w dash-w--wide"><GlassCard title="Gap assessment results"><div className="nv-card-head"><h2 className="text-headline">Gap assessment results</h2>{can('gap')&&<button type="button" className="nv-btn nv-btn--ghost" onClick={()=>onNavigate('gap')}>Open findings</button>}</div><Donut label="Gap findings by result" segments={clauseChart}/></GlassCard></div>}
     </div>
     {relationshipError&&<GlassCard title="Linked records"><States state="error" title="Linked records unavailable" detail={relationshipError} onRetry={()=>act(onRefresh)}/></GlassCard>}
     {overview}
     {!relationshipError&&can('gap')&&can('regulatory')&&relationships.length>0&&<GlassCard title="Recent findings with source">
       <div className="nv-card-head"><h2 className="text-headline">Recent findings with source</h2><StatusPill label="Recent records only"/></div>
       
       <ul className="nv-queue">{relationships.slice(0,5).map((r,i)=><li key={r.finding.id||i}>
         <QueueItem title={(r.clause.document_title||'Regulatory document')+(r.clause.clause_number?' · Clause '+r.clause.clause_number:'')}
           subtitle={(r.finding.finding_summary||'Finding')+(r.clause.page_start?' · Page '+r.clause.page_start:'')}
           status={['confirmed','remediated'].includes(String(r.finding.status))?label(r.finding.outcome):'Waiting for Compliance'} onClick={()=>onNavigate('gap')}/>
         {r.finding.ai_proposed_outcome&&<span className="nv-ai-badge">AI suggested · {label(r.finding.ai_proposed_outcome)}</span>}
       </li>)}</ul>
      </GlassCard>}
     {(can('remediation')&&remediationActions.length>0)&&<GlassCard title="Recent remediation actions"><div className="nv-card-head"><h2 className="text-headline">Recent remediation actions</h2><StatusPill label="Recent records only"/></div><ul className="nv-queue">{remediationActions.slice(0,5).map((a,i)=><li key={a.id||i}><QueueItem title={a.action_title||'Untitled action'} subtitle={[a.owner_business_unit,a.due_date&&'Due '+date(a.due_date)].filter(Boolean).join(' · ')} status={label(a.status)} onClick={()=>onNavigate('remediation')}/></li>)}</ul></GlassCard>}
     {(can('regulatory')&&regulatoryDocuments.length>0)&&<GlassCard title="Recently available documents"><div className="nv-card-head"><h2 className="text-headline">Regulatory documents</h2><StatusPill label="Recent records only"/></div><ul className="nv-queue">{regulatoryDocuments.slice(0,5).map((d,i)=><li key={d.id||i}><QueueItem title={d.title||'Untitled document'} status={label(d.review_status)} onClick={()=>onNavigate('regulatory')}/></li>)}</ul></GlassCard>}
    </>}
  <div className="nv-dashboard-footer nv-muted">AI suggestions need a person's review before any decision.</div>
  {custom&&<Sheet title="Customise dashboard" onClose={()=>setCustom(false)} footer={<div className="nv-row"><button type="button" className="nv-btn nv-btn--ghost" onClick={()=>setCustom(false)}>Cancel</button><button type="button" className="nv-btn nv-btn--primary" disabled={busy||!items.length} onClick={()=>act(async()=>{await onSave({name:name.trim()||'My dashboard',is_default:!!data.active_layout?.is_default,items,filters:scopeBusinessUnit?{...filters,business_unit:scopeBusinessUnit}:filters});setCustom(false)},'Dashboard layout saved')}>Save layout</button></div>}>
   <div className="nv-field"><label className="nv-label" htmlFor="dashboard-layout-name">Layout name</label><input id="dashboard-layout-name" className="nv-input" value={name} onChange={e=>setName(e.target.value)}/></div>
   <p className="nv-muted">Choose widgets and arrange their order. Only you see your saved layout.</p>
   <ul className="nv-dashboard-widget-list">{catalog.map(c=>{const added=items.find(w=>w.widget_key===c.widget_key);return <li key={c.widget_key}><div><strong>{c.name}</strong>{added&&<span className="nv-muted"> · {added.size}</span>}</div><div className="nv-row"><button type="button" className="nv-btn nv-btn--ghost" disabled={!added} onClick={()=>mutate(c.widget_key,'up')} aria-label={'Move '+c.name+' up'}>Up</button><button type="button" className="nv-btn nv-btn--ghost" disabled={!added} onClick={()=>mutate(c.widget_key,'down')} aria-label={'Move '+c.name+' down'}>Down</button><button type="button" className="nv-btn nv-btn--ghost" disabled={!added} onClick={()=>mutate(c.widget_key,'size')}>Size</button><button type="button" className="nv-btn nv-btn--ghost" onClick={()=>mutate(c.widget_key,added?'remove':'add')}>{added?'Remove':'Add'}</button></div></li>})}</ul>
   </Sheet>}
  {toast&&<div className="nv-toast-region"><Toast message={toast} kind="success" onClose={()=>setToast('')}/></div>}
 </main>;
}
