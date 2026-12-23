import type {FormSpec,PageContext} from './lib';
const RESULTS=[{value:'compliant',label:'Compliant'},{value:'partially_compliant',label:'Partially compliant'},{value:'non_compliant',label:'Non-compliant'},{value:'not_applicable',label:'Not applicable'}];
const has=(...x:string[])=>(v:Record<string,string>)=>x.includes(v.outcome);
export type ManualFinding={id:string;assessor_outcome?:string|null;existing_control?:string|null;gap_description?:string|null;assessor_rationale?:string|null};
export function assessForm(ctx:PageContext,f:ManualFinding):FormSpec{return {title:'Fill in assessment',submit:'Send for confirmation',done:'Assessment sent. Another person now confirms it.',
 fields:[{name:'outcome',label:'Result',kind:'radio',required:true,options:RESULTS,initial:f.assessor_outcome||''},
  {name:'control',label:'Control in place',kind:'area',required:true,show:has('compliant','partially_compliant'),help:'Name the policy, section or process that meets this clause.',initial:f.existing_control||''},
  {name:'gap',label:'Gap',kind:'area',required:true,show:has('partially_compliant','non_compliant'),help:'What is missing or not working.',initial:f.gap_description||''},
  {name:'reason',label:'Reason for the result',kind:'area',required:true,help:'What you checked.',initial:f.assessor_rationale||''}],
 run:v=>ctx.call('record_gap_assessment_v1',{p_finding_id:f.id,p_outcome:v.outcome,p_existing_control:v.control||null,p_gap_description:v.gap||null,p_rationale:v.reason})}}
export function reopenForm(ctx:PageContext,id:string):FormSpec{return {title:'Reopen decision',submit:'Reopen',done:'Decision reopened',fields:[{name:'reason',label:'Reason',kind:'area',required:true,help:'The earlier decision stays in the audit log. Two people are needed for the new one.'}],run:v=>ctx.call('reopen_gap_finding_v1',{p_finding_id:id,p_reason:v.reason})}}
export function startForm(ctx:PageContext,docs:{id:string;title:string;clauses:number}[],units:{id:string;name:string}[],created:(id:string)=>void):FormSpec{return {title:'New Gap Assessment',submit:'Start assessment',done:'Gap Assessment started',
 fields:[{name:'doc',label:'Policy document',kind:'select',required:true,options:docs.map(d=>({value:d.id,label:`${d.title} (${d.clauses} confirmed clauses)`})),help:docs.length?'Only documents with confirmed clauses are listed.':'No document is ready. Confirm its clauses in the Regulatory Library first.'},
  {name:'unit',label:'Business Unit',kind:'select',required:true,options:units.map(u=>({value:u.id,label:u.name}))},{name:'title',label:'Title',kind:'text',required:true},{name:'scope',label:'Scope (optional)',kind:'area'}],
 run:async v=>{const r=await ctx.call<{assessment_id:string}>('create_manual_gap_assessment_v1',{p_document_id:v.doc,p_business_unit_id:v.unit,p_title:v.title,p_scope:v.scope||null});created(r.assessment_id)}}}
