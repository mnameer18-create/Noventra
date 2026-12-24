import {useRef,useState} from 'react';
import {Icon,Sheet,Select,StatusPill} from '../Shared';
import {FormSheet,day,errorText,plural,type FormSpec,type PageContext} from './lib';
import {readPdf} from './pdf';
import {parseClauses,type Parsed} from './clauses';

export type DateFound={kind?:string;paragraph?:string|null;date?:string|null;clause_number?:string|null;page?:number|null;text?:string|null};
export type DatedDocument={id:string;added_by_me?:boolean;effective_date?:string|null;effective_date_status?:string;effective_date_confirmed_at?:string|null;effective_dates_found?:DateFound[]};
const STATUS:Record<string,{label:string;tone:'success'|'warning'|'info'|'plain'}>={confirmed:{label:'Confirmed',tone:'success'},detected:{label:'Read from the document, please confirm',tone:'warning'},check:{label:'Needs a decision',tone:'warning'},entered:{label:'Typed at upload, please confirm',tone:'warning'},not_stated:{label:'No date found in the document',tone:'info'},not_checked:{label:'Not checked yet',tone:'plain'}};
/** The effective date, where it was found, and the button to confirm or correct it. */
export function EffectiveDate({doc,ctx,onChanged}:{doc:DatedDocument;ctx:PageContext;onChanged:(m:string)=>Promise<void>|void}){
 const [open,setOpen]=useState(false);const found=doc.effective_dates_found||[],s=doc.effective_date_status||'not_checked',st=STATUS[s]||STATUS.not_checked;
 const list=!!found.length&&<ul className="nv-wf-found">{found.map((f,i)=><li key={i}><strong>{f.date?day(f.date):'Date not clear'}</strong>{f.paragraph?' for '+(/^para/i.test(f.paragraph)?'':'paragraph ')+f.paragraph:''}<span className="nv-muted"> · {[f.clause_number&&'Clause '+f.clause_number,f.page&&'page '+f.page].filter(Boolean).join(', ')}</span>{f.text&&<q>{f.text}</q>}</li>)}</ul>;
 const spec:FormSpec={title:'Effective date',intro:<><p className="nv-muted">Check the sentence below against the document. Leave the date empty only when the document gives none.</p>{list}</>,submit:'Confirm date',done:'Effective date confirmed',
  fields:[{name:'date',label:'Effective date',kind:'date',initial:doc.effective_date||''},{name:'comment',label:'Comment',kind:'area',help:'Needed when you change the date, or when the date was unclear.',required:v=>s==='check'||(v.date||'')!==(doc.effective_date||'')}],
  run:v=>ctx.call('confirm_document_effective_date_v1',{p_document_id:doc.id,p_effective_date:v.date||null,p_comment:v.comment||null})};
 return <div className="nv-library-date"><div className="nv-row"><span className="text-label nv-muted">Effective date</span><strong>{doc.effective_date?day(doc.effective_date):'Not recorded'}</strong><StatusPill label={st.label} tone={st.tone}/>
  {doc.added_by_me?<span className="nv-muted">A different person confirms this date.</span>:ctx.permissions.includes('clause_review')&&<button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>setOpen(true)}>{s==='confirmed'?'Change date':'Confirm date'}</button>}</div>
  {!!found.length&&<details><summary>Where this was found ({found.length})</summary>{list}</details>}
  {open&&<FormSheet spec={spec} ctx={ctx} onClose={()=>setOpen(false)} onDone={m=>{setOpen(false);void onChanged(m)}}/>}</div>;
}

type Read={file:File;pages:number;sha256:string;emptyPages:number;parsed:Parsed};
const issuer=(t:string)=>/bank negara malaysia|BNM\/RH/i.test(t)?'Bank Negara Malaysia':/securities commission/i.test(t)?'Securities Commission Malaysia':/labuan financial/i.test(t)?'Labuan Financial Services Authority':'';
/** Add a policy document: the PDF is read here, the person checks the result, then the file and its clauses are stored together. */
export function AddDocument({ctx,onClose,onDone}:{ctx:PageContext;onClose:()=>void;onDone:(m:string,id:string)=>void}){
 const [read,setRead]=useState<Read|null>(null),[status,setStatus]=useState(''),[error,setError]=useState(''),[busy,setBusy]=useState(false),[title,setTitle]=useState(''),[code,setCode]=useState(''),[org,setOrg]=useState(''),[version,setVersion]=useState(''),[annex,setAnnex]=useState(true);
 const seq=useRef(0),lock=useRef(false),stored=useRef<{file:File;path:string;name:string}|null>(null);
 async function pick(file?:File){if(!file)return;const n=++seq.current;setRead(null);setError('');if(!/\.pdf$/i.test(file.name)){setError('Only PDF files can be added.');return}if(file.size>25*1024*1024){setError('This file is larger than 25 MB.');return}
  setStatus('Reading the document');
  try{const r=await readPdf(file,(p,t)=>{if(n===seq.current)setStatus(`Reading page ${p} of ${t}`)});if(n!==seq.current)return;const parsed=parseClauses(r.lines,r.pages);
   if(r.emptyPages===r.pages||!parsed.clauses.length){setError('No text was found. This looks like a scanned copy. Please upload the original PDF, where the text can be selected.');return}
   setAnnex(true);setRead({file,pages:r.pages,sha256:r.sha256,emptyPages:r.emptyPages,parsed});setTitle(r.title||file.name.replace(/\.pdf$/i,'').replace(/[_-]+/g,' '));const head=r.lines.slice(0,80).map(l=>l.text).join(' ');setOrg(issuer(head));setCode((/BNM\/RH\/[A-Z]+\s?\d+\s?-\s?\d+/.exec(head)?.[0]||'').replace(/\s?-\s?/,'-'));
  }catch(e){if(n===seq.current)setError(errorText(e))}finally{if(n===seq.current)setStatus('')}}
 const isAnnex=(n:string)=>/^(Appendix|Annex|Schedule)/.test(n),all=read?.parsed.clauses||[],annexCount=all.filter(x=>isAnnex(x.clause_number)).length,c=annex?all:all.filter(x=>!isAnnex(x.clause_number)),count=(k:string)=>c.filter(x=>x.classification===k).length;
 async function save(){if(!read||lock.current)return;if(!title.trim()||!org.trim()){setError('Enter the document title and who issued it.');return}lock.current=true;setBusy(true);setError('');
  try{if(stored.current?.file!==read.file){const f=await ctx.uploadPdf(read.file,'regulatory');stored.current={file:read.file,path:f.storage_path,name:f.file_name}}
   const job=await ctx.call<{job_id:string}>('register_secure_upload_v1',{p_payload:{module_key:'regulatory',storage_path:stored.current!.path,file_name:stored.current!.name,mime_type:'application/pdf',size_bytes:read.file.size,title:title.trim()}});
   const r=await ctx.call<{document_id:string;duplicate?:boolean;clauses_stored:number}>('import_regulatory_document_v1',{p_job_id:job.job_id,p_payload:{title:title.trim(),document_code:code.trim(),source_org:org.trim(),version_label:version.trim(),page_count:read.pages,checksum_sha256:read.sha256,clauses:c,marks_suggested:read.parsed.method!=='numbered'||!read.parsed.marks,appendices_left_out:!annex&&annexCount>0}});
   onDone(r.duplicate?'This file was already in the library':plural(r.clauses_stored,'clause')+' added for review',r.document_id)}
  catch(e){setError(errorText(e))}finally{lock.current=false;setBusy(false)}}
 return <Sheet dirty={!busy&&!!read} title="Add policy document" onClose={onClose} footer={<div className="nv-row"><button type="button" className="nv-btn nv-btn--ghost" onClick={onClose}>Cancel</button><button type="button" className="nv-btn nv-btn--primary" disabled={!read||busy} onClick={save}>{busy?'Saving…':'Add to library'}</button></div>}>
  <div className={'nv-drop'+(read?' is-done':'')} onDragOver={e=>e.preventDefault()} onDrop={e=>{e.preventDefault();void pick(e.dataTransfer.files?.[0])}}><span className="nv-drop-icon"><Icon name={read?'check':'upload'}/></span><div className="nv-drop-body"><span className="nv-drop-title">{read?read.file.name:status||'Drop a PDF here, or choose a file'}</span><span className="text-caption nv-muted">PDF only · up to 25 MB</span><input type="file" aria-label="Policy document PDF" accept=".pdf,application/pdf" disabled={busy} onChange={e=>void pick(e.target.files?.[0])}/></div></div>
  <span className="nv-sr" role="status">{status}</span>
  {read&&<>
   <div className="nv-panel" role="note"><h3 className="text-label">{plural(c.length,read.parsed.method==='pages'?'part':'clause')} found in {plural(read.pages,'page')}</h3><p>{count('S')} Standard, {count('G')} Guidance, {count('unclassified')} not marked. {read.parsed.method==='pages'?'This document has no numbered clauses, so its text was split by page.':read.parsed.marks?'Standard and Guidance were read from the document.':'The document has no Standard or Guidance marks, so they were suggested from words such as “must” and “should”.'} A second person checks every clause.</p>{read.emptyPages>0&&<p>{plural(read.emptyPages,'page')} had no text and may be scanned. Check that nothing is missing.</p>}</div>
   <div className="nv-field"><label className="nv-label" htmlFor="add-title">Document title</label><input id="add-title" className="nv-input" maxLength={300} value={title} onChange={e=>setTitle(e.target.value)}/></div>
   <div className="nv-field"><label className="nv-label" htmlFor="add-org">Issued by</label><input id="add-org" className="nv-input" maxLength={200} value={org} onChange={e=>setOrg(e.target.value)} placeholder="Regulator or issuing body"/></div>
   <div className="nv-grid-2"><div className="nv-field"><label className="nv-label" htmlFor="add-code">Document code (optional)</label><input id="add-code" className="nv-input" maxLength={80} value={code} onChange={e=>setCode(e.target.value)}/></div><div className="nv-field"><label className="nv-label" htmlFor="add-ver">Version (optional)</label><input id="add-ver" className="nv-input" maxLength={80} value={version} onChange={e=>setVersion(e.target.value)}/></div></div>
   {annexCount>0&&annexCount<all.length&&<label className="nv-row nv-wf-tick"><input type="checkbox" className="nv-wf-check" checked={annex} onChange={e=>setAnnex(e.target.checked)}/><span>Include the appendices ({plural(annexCount,'part')})</span></label>}
   {read.parsed.warnings.length>0&&<div className="nv-panel nv-panel--warning" role="note"><h3 className="text-label">Please check {plural(read.parsed.warnings.length,'place')} in the PDF</h3><ul className="nv-wf-preview">{read.parsed.warnings.slice(0,20).map(w=><li key={w}>{w}</li>)}</ul>{read.parsed.warnings.length>20&&<p>And {read.parsed.warnings.length-20} more.</p>}</div>}
   <details><summary>Check the clauses</summary><ul className="nv-wf-preview">{c.slice(0,40).map(x=><li key={x.clause_number}><strong>{x.clause_number}</strong> <span className="nv-muted">page {x.page_start}</span> {x.requirement_text.slice(0,180)}{x.requirement_text.length>180?'…':''}</li>)}</ul>{read.parsed.removed.length>0&&<p className="nv-muted">Left out as page headers or footers: {read.parsed.removed.map(x=>'“'+x.slice(0,80)+'”').join(', ')}</p>}{c.length>40&&<p className="nv-muted">The first 40 are shown. All {c.length} appear in the library.</p>}</details>
  </>}
  {error&&<p className="nv-error-text" role="alert">{error}</p>}
 </Sheet>;
}
export function BulkConfirm({ids,ctx,onDone,onClear}:{ids:string[];ctx:PageContext;onDone:(m:string)=>void;onClear:()=>void}){
 const [app,setApp]=useState('applicable'),[reason,setReason]=useState(''),[busy,setBusy]=useState(false),[error,setError]=useState('');
 async function go(){if(app==='not_applicable'&&!reason.trim()){setError('Write why these clauses do not apply.');return}setBusy(true);setError('');try{const r=await ctx.call<{confirmed:number}>('confirm_regulatory_clauses_v1',{p_clause_ids:ids,p_applicability:app,p_reason:app==='not_applicable'?reason.trim():null});onDone(plural(r.confirmed,'clause')+' confirmed')}catch(e){setError(errorText(e))}finally{setBusy(false)}}
 return <div className="nv-panel nv-wf-bulk"><strong>{plural(ids.length,'clause')} selected</strong><Select label="Applicability" value={app} onChange={setApp} options={[{value:'applicable',label:'Applicable'},{value:'partially_applicable',label:'Partially applicable'},{value:'not_applicable',label:'Not applicable'}]}/>{app==='not_applicable'&&<div className="nv-field"><label className="nv-label" htmlFor="bulk-reason">Reason</label><input id="bulk-reason" className="nv-input" maxLength={500} value={reason} onChange={e=>setReason(e.target.value)}/></div>}<button type="button" className="nv-btn nv-btn--primary" disabled={busy} onClick={go}>Confirm selected</button><button type="button" className="nv-btn nv-btn--ghost" onClick={onClear}>Clear</button>{error&&<p className="nv-error-text" role="alert">{error}</p>}</div>;
}
/** 9.2 comes before 9.10. */
export const byNumber=(a?:string,b?:string)=>String(a||'').localeCompare(String(b||''),'en',{numeric:true});
