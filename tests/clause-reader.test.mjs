// Splitting a PDF's lines into clauses. Synthetic text only.
import test from 'node:test';
import assert from 'node:assert/strict';
import {parseClauses,follows} from '../dashboard-react/src/components/Workflow/clauses.ts';
const L=(...pages)=>pages.flatMap((p,i)=>p.map(text=>({text,page:i+1})));
const nums=r=>r.clauses.map(c=>c.clause_number+(c.classification==='unclassified'?'':c.classification)).join(' ');
test('contents pages, headers and page numbers are left out; marks are read',()=>{
 const r=parseClauses(L(['Page 1 of 4','PART A: OVERVIEW ........5','1. Introduction ………..5','2. Rules ......6','3. More ......7','4. Extra .....8','APPENDIX 1 Forms.......9'],
  ['Page 2 of 4','PART A: OVERVIEW','1. Introduction','1.1 About this policy.','2. Rules','S 2.1 Firms must keep records under paragraph','2.9 of the older policy.'],['Page 3 of 4','S 2.2 Firms must report:','(a) losses; and','(b) near misses.','G 2.3 Firms should test.'],['Page 4 of 4','S 5.1 2.4 Stray number before the clause.','APPENDIX 1 Forms','1.1 Form A']),4);
 assert.equal(nums(r),'1.1 2.1S 2.2S 2.3G 2.4S Appendix 1');assert.equal(r.marks,true);
 assert.equal(r.clauses[1].requirement_text,'Firms must keep records under paragraph 2.9 of the older policy.');assert.equal(r.clauses[2].requirement_text,'Firms must report:\n(a) losses; and\n(b) near misses.');
 assert.deepEqual([r.clauses[1].section_title,r.clauses[1].page_start,r.clauses[2].page_end],['2 Rules',2,3]);assert.match(r.clauses[5].requirement_text,/1\.1 Form A/);
});
test('numbers must follow on',()=>{assert.ok(follows('9.9','9.10'));assert.ok(follows('9.10','10.1'));assert.ok(follows('9.1','9.1.1'));assert.ok(!follows('9.2','9.1'));assert.ok(!follows('9.2','9.40'));assert.ok(!follows('9.2','9.2'))});
test('simple numbering, suggested marks and text with no numbers',()=>{
 const r=parseClauses(L(['Circular','1. This is a notice.','2. Members shall report monthly.','3. Members should keep copies.']),1);assert.equal(r.method+' '+nums(r),'simple 1 2S 3G');assert.equal(r.marks,false);
 const p=parseClauses(L(['Plain text only.','No numbers here.'],['Second page.']),2);assert.equal(p.method+'|'+p.clauses.map(c=>c.clause_number).join('|'),'pages|Page 1, part 1|Page 2, part 1');
 assert.equal(parseClauses([],1).clauses.length,0);
});
test('very long text is cut into parts without losing words',()=>{
 const words=Array.from({length:3000},(_,i)=>'word'+i);const r=parseClauses(L(['1.1 One.','1.2 Two.','1.3 '+words.join(' ')]),1);const parts=r.clauses.filter(c=>c.clause_number.startsWith('1.3'));
 assert.ok(parts.length>1&&parts.every(c=>c.requirement_text.length<=12000));assert.equal(parts.map(c=>c.requirement_text).join(' '),words.join(' '));assert.equal(new Set(r.clauses.map(c=>c.clause_number)).size,r.clauses.length);
});
