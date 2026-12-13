import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {execFileSync} from 'node:child_process';

const workflow = JSON.parse(readFileSync(new URL('../n8n/workflows/Noventra_Secure_Upload_Intake_v1.json', import.meta.url)));
const nodes = Object.fromEntries(workflow.nodes.map(n => [n.id, n]));
const job = {id:'12345678',storage_path:'maker/regulatory/sample.pdf',file_name:'sample.pdf'};
function run(id, items, refs = {}) {
  const api = values => ({first:()=>values[0], all:()=>values});
  const fn = new Function('$input','$',nodes[id].parameters.jsCode);
  return fn(api(items), name => api(refs[name]));
}
function prepare(pages, count = pages.length, checksum = 'a'.repeat(64)) {
  const source = run('reg-normalize',[{json:{text:pages,numpages:count,checksum_sha256:checksum}}],{
    [nodes['claim-job'].name]:[{json:job}], [nodes['upload-webhook'].name]:[{json:{body:{}}}]
  });
  const batches = run('reg-batches',source);
  const refs = {[nodes['reg-batches'].name]:batches,[nodes['reg-normalize'].name]:source};
  const responses = batches.map(({json:{rows,batch_index}},i) => {
    const blocks = rows.map(({id,text})=>({first:id,last:id,kind:text.startsWith('continued')?'continue':
      text.startsWith('Cover')?'other':'start',...(text.startsWith('(a)')?{parent:'1.1'}:{})}));
    return {pairedItem:{item:i},json:{choices:[{finish_reason:'stop',message:{content:JSON.stringify({batch_index,blocks})}}]}};
  });
  return {responses, assemble:()=>run('reg-prepare',responses,refs)[0].json};
}
// A valid multipage PDF with a page tree, independent content streams, font and cross-reference table.
function regulatoryPdf(count) {
  const objects = ['<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count '+count+' /Kids ['+Array.from({length:count},(_,i)=>(4+i*2)+' 0 R').join(' ')+'] >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'];
  for(let page=1;page<=count;page++) {
    const stream='BT /F1 11 Tf 36 700 Td ('+(page%2?'S':'G')+' '+page+'.1 Policy wording for page '+page+'.) Tj ET\n';
    objects.push('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents '+(objects.length+2)+' 0 R >>',
      '<< /Length '+stream.length+' >>\nstream\n'+stream+'endstream');
  }
  let file='%PDF-1.4\n';
  const offsets=[0];
  for(const [i,obj] of objects.entries()) {offsets.push(file.length);file+=(i+1)+' 0 obj\n'+obj+'\nendobj\n';}
  const xref=file.length;
  file+='xref\n0 '+offsets.length+'\n0000000000 65535 f \n';
  for(const offset of offsets.slice(1)) file+=String(offset).padStart(10,'0')+' 00000 n \n';
  return Buffer.from(file+'trailer\n<< /Size '+offsets.length+' /Root 1 0 R >>\nstartxref\n'+xref+'\n%%EOF\n');
}
test('366-page PDF, every source line and page reaches the RPC payload',()=>{
  const pdf=regulatoryPdf(366);
  const pages=execFileSync('pdftotext',['-layout','-','-'],{input:pdf,encoding:'utf8'}).trimEnd().split('\f');
  assert.equal(pages.length,366);
  const {responses,assemble}=prepare(pages,366,createHash('sha256').update(pdf).digest('hex'));
  assert.ok(responses.length>1);
  responses.reverse();
  const result=assemble();
  assert.equal(result.metadata.processed_page_count,366);
  assert.equal(result.clauses.length,366);
  result.clauses.forEach((c,i)=>{
    assert.equal(c.requirement_text,pages[i].trim());
    assert.deepEqual([c.page_start,c.page_end,c.classification,c.review_status],[i+1,i+1,i%2?'G':'S','review_required']);
  });
});
test('continuations, exact repeated clauses, conflicting duplicates and lettered subclauses',()=>{
  const {clauses}=prepare(['Cover\nS 1.1 Main text','continued on page two\n(a) Child','G 2.2 Guidance','G 2.2 Guidance']).assemble();
  assert.equal(clauses.length,3);
  assert.deepEqual([clauses[0].page_start,clauses[0].page_end,clauses[0].requirement_text],[1,2,'S 1.1 Main text\ncontinued on page two']);
  assert.equal(clauses[1].clause_number,'1.1(a)');
  assert.equal(clauses[1].classification,'unclassified');
  assert.deepEqual(clauses[2].metadata.repeated_spans,[[4,4]]);
  assert.throws(()=>prepare(['S 1.1 First','G 1.1 Other']).assemble(),/Conflicting/);
});
test('missing page, blank page and joined parser output',()=>{
  for(const [pages,count] of [[['one'],2],[['one',' '],2],['joined',1]]) assert.throws(()=>prepare(pages,count),/PDF/);
});
test('missing response, malformed JSON, truncation, forged identity and incomplete line coverage abort ingestion',()=>{
  const cases=[
    r=>r.pop(), r=>r[0].json.choices[0].message.content='{',
    r=>r[0].json.choices[0].finish_reason='length',
    r=>r[0].pairedItem.item=3,
    r=>r[0].json.choices[0].message.content='{"batch_index":0,"blocks":[]}',
    r=>r[0].json.choices[0].message.content='{"batch_index":0,"blocks":[{"kind":"other","first":1,"last":1}]}'
  ];
  for(const change of cases){const {responses,assemble}=prepare(['S 1.1 Text']);change(responses);assert.throws(assemble);}
});
test('claim precedes protected storage read; denied read cannot reach ingest on error output',()=>{
  const outputs=id=>workflow.connections[nodes[id].name].main;
  assert.deepEqual(outputs('verify-user')[0].map(x=>x.node),[nodes['claim-job'].name]);
  assert.equal(nodes['claim-job'].onError,undefined);
  assert.match(nodes['reg-download'].parameters.url,/\$json.storage_path/);
  assert.doesNotMatch(nodes['reg-download'].parameters.url,/signed_url/);
  for(const id of ['reg-download','reg-extract','reg-digest','reg-normalize','reg-batches','reg-prepare','reg-store']){
    assert.equal(nodes[id].onError,'continueErrorOutput');
    assert.deepEqual(outputs(id)[1].map(x=>x.node),[nodes['reg-failed'].name]);
  }
  assert.equal(outputs('reg-failed')[0][0].node,nodes['reg-error-response'].name);
  assert.equal(nodes['reg-error-response'].parameters.options.responseCode,422);
});
test('cross-batch continuation retains the first page and all source text',()=>{
  const firstPage=['Cover', ...Array(158).fill('Cover'), 'S 3.2 First fragment'].join('\n');
  const {responses,assemble}=prepare([firstPage,'continued fragment\nG 4.1 Separate clause']);
  assert.equal(responses.length,2);
  assert.deepEqual(assemble().clauses.map(c=>[c.page_start,c.page_end,c.requirement_text]),[
    [1,2,'S 3.2 First fragment\ncontinued fragment'],[2,2,'G 4.1 Separate clause']
  ]);
});
test('standalone S marker and source lines take precedence over free-form model fields',()=>{
  const {responses,assemble}=prepare(['S\n7.1\nOriginal PDF text']);
  responses[0].json.choices[0].message.content=JSON.stringify({batch_index:0,blocks:[
    {kind:'start',first:1,last:3,classification:'G',page_start:100,requirement_text:'invented'}
  ]});
  const c=assemble().clauses[0];
  assert.deepEqual([c.clause_number,c.classification,c.page_start,c.requirement_text],['7.1','S',1,'S\n7.1\nOriginal PDF text']);
});
