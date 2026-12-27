import {DocumentSummary} from '../Ai';
import {useMemo,useState,useRef} from 'react';
import {GlassCard,ClauseTag,StatusPill,Sheet,Select,States,Toast} from '../Shared';
import {AddDocument,BulkConfirm,EffectiveDate,byNumber,type DatedDocument} from '../Workflow/LibraryTools';
import {ClauseMap,ClauseTable} from '../Workflow/LibraryViews';
import type {PageContext} from '../Workflow/lib';

export type DocumentRecord={id:string;title:string;document_code?:string;version_label?:string;effective_date?:string|null;effective_date_status?:string;marks_suggested?:boolean;added_by_me?:boolean;effective_dates_found?:DatedDocument['effective_dates_found'];storage_path?:string|null;status?:string;ingestion_status?:string;clause_count?:number;pending_review_count?:number;is_test_data?:boolean};
export type ClauseRecord={reviewed_at?:string|null;id:string;document_id:string;clause_number?:string;clause_title?:string;section_title?:string;page_start?:number|null;page_end?:number|null;classification?:string;requirement_text?:string;guidance_text?:string;review_status?:string;applicability_status?:string;applicability_rationale?:string};
export type RegulatoryWorkspace={documents:DocumentRecord[];clauses:ClauseRecord[];selected_document_id?:string|null};
export const words=(v?:string|null)=>{if(!v)return 'Not recorded';const map:Record<string,string>={ai_extracted:'Awaiting review',review_required:'Awaiting review',pending_review:'Awaiting review',not_assessed:'Not assessed',partially_applicable:'Partially applicable',partially_compliant:'Partially compliant',non_compliant:'Non-compliant',not_applicable:'Not applicable'};return map[v]||String(v).replaceAll('_',' ').replace(/^./,c=>c.toUpperCase())};
export function myDate(value?:string|null){if(!value)return 'Not recorded';const d=new Date(value+'T12:00:00Z');return Number.isNaN(d.getTime())?'Not recorded':new Intl.DateTimeFormat('en-GB',{day:'numeric',month:'short',year:'numeric',timeZone:'Asia/Kuala_Lumpur'}).format(d)}
type Props={workspace:RegulatoryWorkspace;error?:string;permissions:string[];onSelect:(id:string)=>Promise<void>;onReview:(p:{p_clause_id:string;p_review_status:string;p_applicability_status:string;p_classification:string;p_rationale:string|null;p_seen_at:string|null})=>Promise<void>;onUpload:()=>void;onRetry:()=>Promise<void>;ctx?:PageContext};
const clasOptions=[{value:'S',label:'S — Standard'},{value:'G',label:'G — Guidance'},{value:'unclassified',label:'S or G not set'}];
const appOptions=[{value:'pending_review',label:'Pending review'},{value:'applicable',label:'Applicable'},{value:'partially_applicable',label:'Partially applicable'},{value:'not_applicable',label:'Not applicable'}];
type LibraryView='cards'|'table'|'map';
const VIEWS:[LibraryView,string,string][]=[['cards','Cards','Read each clause in full and confirm it.'],['table','Table','One line per clause, to check the whole document and export it.'],['map','Map','Follow a clause to its gap result, action and control test.']];
let lastView:LibraryView='cards';
export default function RegulatoryLibrary({workspace,error,permissions,onSelect,onReview,onUpload,onRetry,ctx}:Props){
 const [view,setView]=useState<LibraryView>(lastView);const shown=ctx?view:'cards';
 const [adding,setAdding]=useState(false),[picked,setPicked]=useState<string[]>([]);
 const [search,setSearch]=useState(''),[clauseSearch,setClauseSearch]=useState(''),[classification,setClassification]=useState(''),[reviewFilter,setReviewFilter]=useState('');
 const [selected,setSelected]=useState<string|null>(null),[loadingDocument,setLoadingDocument]=useState(false),[loadError,setLoadError]=useState(''),[review,setReview]=useState<ClauseRecord|null>(null),[decision,setDecision]=useState('confirmed'),[tag,setTag]=useState('unclassified'),[app,setApp]=useState('applicable'),[reason,setReason]=useState(''),[busy,setBusy]=useState(false),[message,setMessage]=useState(''),[formError,setFormError]=useState('');
 const allowed=(p:string)=>permissions.includes(p);const selectionSeq=useRef(0);
 const docs=(workspace.documents||[]).filter(x=>(!search||[x.title,x.document_code,x.version_label].join(' ').toLowerCase().includes(search.toLowerCase())));
 const active=docs.find(x=>x.id===(selected||workspace.selected_document_id))||docs[0];
 const rows=useMemo(()=>((workspace.clauses||[]).filter(x=>x.document_id===active?.id)).filter(x=>(!classification||x.classification===classification)&&(!reviewFilter||(reviewFilter==='awaiting_review'?['review_required','ai_extracted'].includes(x.review_status||''):x.review_status===reviewFilter))&&(!clauseSearch||[x.clause_number,x.clause_title,x.requirement_text,x.guidance_text,x.section_title].join(' ').toLowerCase().includes(clauseSearch.toLowerCase()))).sort((a,b)=>byNumber(a.clause_number,b.clause_number)),[workspace.clauses,active?.id,classification,reviewFilter,clauseSearch]);
 const selectable=active?.added_by_me?[]:rows.filter(x=>['review_required','ai_extracted'].includes(x.review_status||''));
 const open=(x:ClauseRecord)=>{setReview(x);setDecision('confirmed');setTag(x.classification||'unclassified');setApp(x.applicability_status==='pending_review'?'applicable':x.applicability_status||'applicable');setReason(x.applicability_rationale||'');setFormError('')};
 const needsReason=()=>!!review&&(app==='not_applicable'||tag!==review.classification||decision==='rejected'||(['confirmed','rejected'].includes(review.review_status||'')&&(decision!==review.review_status||app!==review.applicability_status)));
 async function save(){if(!review)return;const rationale=reason.trim();if(needsReason()&&!rationale){setFormError('Provide a reason for this decision.');return}setBusy(true);setFormError('');try{await onReview({p_clause_id:review.id,p_review_status:decision,p_applicability_status:app,p_classification:tag,p_rationale:rationale||null,p_seen_at:review.reviewed_at||null});setReview(null);setMessage('Clause review saved')}catch(e){setFormError(e instanceof Error?e.message:String(e))}finally{setBusy(false)}}
 async function choose(id:string){const seq=++selectionSeq.current;setSelected(id);setPicked([]);setLoadingDocument(true);setLoadError('');try{await onSelect(id)}catch(e){if(seq===selectionSeq.current)setLoadError(e instanceof Error?e.message:String(e))}finally{if(seq===selectionSeq.current)setLoadingDocument(false)}}
 return <div className="nv-library">
 <div className="nv-header"><div className="text-eyebrow">Regulatory Library</div><h1 className="text-title-1">Policy documents</h1><p className="text-body">Published requirements, split into clauses. See them as cards, as a table or as a map. The source text stays unchanged.</p></div>
 <div className="nv-row nv-library-toolbar">
   <div className="nv-field"><label className="nv-label" htmlFor="library-search">Search documents</label><input id="library-search" className="nv-input" value={search} onChange={e=>setSearch(e.target.value)} placeholder="Title or document code"/></div>
   <Select label="Clause type" value={classification} onChange={setClassification} options={[{value:'',label:'All types'},...clasOptions]}/>
   <Select label="Review status" value={reviewFilter} onChange={setReviewFilter} options={[{value:'',label:'All statuses'},{value:'awaiting_review',label:'Awaiting review'},{value:'confirmed',label:'Confirmed'},{value:'rejected',label:'Rejected'}]}/>
   <div className="nv-field"><label className="nv-label" htmlFor="clause-search">Search clauses</label><input className="nv-input" id="clause-search" value={clauseSearch} onChange={e=>setClauseSearch(e.target.value)} placeholder="Clause number or text"/></div>
   {allowed('regulatory_upload')&&<button className="nv-btn nv-btn--primary" type="button" onClick={()=>ctx?setAdding(true):onUpload()}>Add Policy Document</button>}
 </div>
 {(error||loadError)&&<States state="error" title="Unable to load the Regulatory Library" detail={loadError||error} onRetry={async()=>{if(loadError&&selected)await choose(selected);else await onRetry()}}/>}
 {!error&&<div className="nv-split nv-library-layout">
  <GlassCard compact className="nv-split-side" title="Policy documents">
   <div className="nv-card-head"><h2 className="text-headline">Documents</h2><StatusPill label={docs.length+' shown'}/></div>
   {!docs.length?<States state={workspace.documents?.length?'filtered-empty':'empty'} title={workspace.documents?.length?'No matching documents':'No documents yet'} detail={workspace.documents?.length?'Clear the document search to see all documents.':'Upload a policy document to start the library.'} onRetry={workspace.documents?.length?()=>{setSearch('');setClauseSearch('');setClassification('');setReviewFilter('')}:undefined}/>:
   <ul className="nv-queue">{docs.map(d=><li key={d.id}><button type="button" className={'nv-qitem '+(active?.id===d.id?'is-selected':'')} aria-current={active?.id===d.id?'true':undefined} onClick={()=>choose(d.id)}><span className="nv-qitem-title">{d.title}</span><span className="nv-qitem-meta">{d.document_code||'Document code not recorded'} · {d.version_label||'Version not recorded'} · {d.clause_count??'—'} clauses · {d.pending_review_count??'—'} awaiting review</span>{d.is_test_data&&<span className="nv-sample">Sample data</span>}</button></li>)}</ul>}
  </GlassCard>
  <GlassCard className="nv-split-main" title="Regulatory clauses">
   {!active?<States state="empty" title="Select a policy document" detail="Choose a document to review its clauses."/>:<>
   <div className="nv-card-head"><div><div className="text-eyebrow">Selected document</div><h2 className="text-headline">{active.title}</h2><p className="nv-muted">{active.document_code||'Document code not recorded'}</p></div><StatusPill label={active.clause_count&&active.pending_review_count===0?'Reviewed':words(active.ingestion_status||active.status)} tone={active.clause_count&&active.pending_review_count===0?'success':'info'}/></div>
   {ctx&&!!active.clause_count&&<DocumentSummary key={'ai-'+active.id} ctx={ctx} id={active.id}/>}
   {ctx?<EffectiveDate key={active.id} doc={active} ctx={ctx} onChanged={async m=>{setMessage(m);await choose(active.id)}}/>:<dl className="nv-library-date"><dt>Effective date</dt><dd>{myDate(active.effective_date)}</dd></dl>}
   {active.marks_suggested&&<p className="nv-panel" role="note">Standard and Guidance were suggested from the wording, because this document does not mark them. Check each one before you confirm.</p>}
   {active.added_by_me&&<p className="nv-muted">You added this document, so a different person confirms its clauses.</p>}
   {ctx&&active.storage_path&&<button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>ctx.openFile(active.storage_path!).catch(e=>setLoadError(e instanceof Error?e.message:String(e)))}>Open original PDF</button>}
   {ctx&&<div className="nv-lib-views"><fieldset className="nv-segmented"><legend>Show clauses as</legend>{VIEWS.map(([k,l])=><label key={k}><input type="radio" name="library-view" checked={view===k} onChange={()=>{lastView=k;setView(k)}}/><span>{l}</span></label>)}</fieldset><span className="text-caption nv-muted">{VIEWS.find(v=>v[0]===view)![2]}</span></div>}
   {ctx&&shown==='cards'&&allowed('clause_review')&&!loadingDocument&&selectable.length>0&&<div className="nv-row"><button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>setPicked(selectable.slice(0,200).map(x=>x.id))}>Select all shown ({Math.min(200,selectable.length)})</button></div>}
   {ctx&&shown==='cards'&&picked.length>0&&<BulkConfirm ids={picked} ctx={ctx} onClear={()=>setPicked([])} onDone={async m=>{setPicked([]);setMessage(m);await choose(active.id)}}/>}
   {loadingDocument&&<States state="loading" title="Document clauses"/>}
   {!loadingDocument&&!(error||loadError)&&!rows.length?<States state="filtered-empty" title="No matching clauses" detail="No clauses match these filters, or this document has no extracted clauses." onRetry={()=>{setSearch('');setClauseSearch('');setClassification('');setReviewFilter('')}}/>:
   !loadingDocument&&!(error||loadError)&&shown==='table'?<ClauseTable key={active.id} rows={rows} docId={active.id} title={active.title} ctx={ctx!} onOpen={allowed('clause_review')&&!active.added_by_me?open:undefined}/>:
   !loadingDocument&&!(error||loadError)&&shown==='map'?<ClauseMap key={active.id} rows={rows} docId={active.id} ctx={ctx!} onReview={allowed('clause_review')&&!active.added_by_me?open:undefined}/>:
   !loadingDocument&&!(error||loadError)?<div className="nv-stack">{rows.map(c=><article className="nv-pane nv-lib-card" key={c.id}><div className="nv-card-head"><div className="nv-row">{ctx&&allowed('clause_review')&&selectable.some(x=>x.id===c.id)&&<input type="checkbox" className="nv-wf-check" aria-label={'Select clause '+(c.clause_number||'')} checked={picked.includes(c.id)} onChange={e=>setPicked(p=>e.target.checked?[...p,c.id]:p.filter(i=>i!==c.id))}/>}<strong>Clause {c.clause_number||'Not numbered'}</strong><ClauseTag classification={c.classification}/><StatusPill label={words(c.review_status)} tone={c.review_status==='confirmed'?'success':c.review_status==='rejected'?'danger':'warning'}/></div><span className="nv-muted text-caption nv-lib-where">{c.section_title||c.clause_title||'Section not recorded'} · Page {c.page_start??'not recorded'}{c.page_end!=null&&c.page_end!==c.page_start?'–'+c.page_end:''}{' · '}{words(c.applicability_status)}</span>{allowed('clause_review')&&!active.added_by_me&&<button className="nv-btn nv-btn--ghost nv-btn--sm" type="button" onClick={()=>open(c)}>Review<span className="nv-sr"> clause {c.clause_number}</span></button>}</div><p className="nv-library-requirement">{c.requirement_text||'Source requirement text not yet extracted'}</p>{c.guidance_text&&<p className="nv-library-requirement"><strong>Guidance:</strong> {c.guidance_text}</p>}{c.applicability_rationale&&<p className="nv-muted">Reason: {c.applicability_rationale}</p>}</article>)}</div>:null}
   </>}
  </GlassCard>
 </div>}
 {review&&<Sheet dirty={!busy&&(!!reason.trim()||tag!==(review.classification||'')||(['confirmed','rejected'].includes(review.review_status||'')&&needsReason()))} title={'Review clause '+(review.clause_number||'')} onClose={()=>setReview(null)} footer={<div className="nv-row"><button className="nv-btn nv-btn--ghost" type="button" onClick={()=>setReview(null)}>Cancel</button><button className="nv-btn nv-btn--primary" disabled={busy} type="button" onClick={save}>{busy?'Saving…':'Save decision'}</button></div>}>
 <p className="nv-library-requirement">{review.requirement_text||'Source text unavailable'}</p>
 <Select label="Review decision" value={decision} onChange={setDecision} options={[{value:'confirmed',label:'Confirm'},{value:'rejected',label:'Reject'}]}/>
 <Select label="Clause type" value={tag} onChange={setTag} options={clasOptions}/>
 <Select label="Applicability" value={app} onChange={setApp} options={appOptions.filter(x=>x.value!=='pending_review')}/>
 <div className="nv-field"><label htmlFor="clause-reason" className="nv-label">Reason {needsReason()?'(required)':'(optional)'}</label><textarea id="clause-reason" className="nv-textarea" value={reason} onChange={e=>setReason(e.target.value)}/></div>
 {formError&&<p className="nv-error-text" role="alert">{formError}</p>}
 </Sheet>}
 {adding&&ctx&&<AddDocument ctx={ctx} onClose={()=>setAdding(false)} onDone={async(m,id)=>{setAdding(false);setMessage(m);await onRetry();await choose(id)}}/>}
 {message&&<div className="nv-toast-region"><Toast message={message} kind="success" onClose={()=>setMessage('')}/></div>}
 </div>
}
