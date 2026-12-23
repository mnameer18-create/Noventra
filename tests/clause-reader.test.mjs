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
test('a footer in a short document does not end up in a clause',()=>{
 const foot='Sample Policy - Page ',r=parseClauses(L(['Title',foot+1],['1.1 One is here.','1.2 Two is','here.',foot+2],['1.3 Three.',foot+3]),3);
 assert.deepEqual(r.clauses.map(c=>c.requirement_text),['One is here.','Two is here.','Three.']);
});
test('deleted, lettered and long number runs stay separate, and jumps are pointed out',()=>{
 const r=parseClauses(L(['S 9.1 One.','S 9.1A Added.','G 9.2 Two.','S 9.7 Seven must stay.','G 9.8 Eight.','S 8.1.2 Old number.','S 10.1.2 Ten two.','S 10.1.10 Ten ten.']),1);
 assert.equal(nums(r),'9.1S 9.1AS 9.2G 9.7S 9.8G 10.1.2S 10.1.10S');assert.ok(r.warnings.some(w=>/9\.2 to 9\.7/.test(w)));assert.ok(r.warnings.some(w=>/8\.1\.2/.test(w)));
 const x=parseClauses(L(['1.1 The bank must follow paragraph','1.4 which applies to all.','1.2 Next.','1.3 The firm must read paragraph','1.9 Of the act.']),1);assert.equal(x.clauses.map(c=>c.clause_number).join(' '),'1.1 1.2 1.3');
 assert.equal(parseClauses(L(['1.1 A firm may not lend.','1.2 A firm may lend.','1.3 Text.']),1).clauses[0].classification,'S');
});
test('a table line or a cross-reference far ahead does not swallow the clauses in between',()=>{
 for(const line of ['9.8 Percent of capital','9.7 Reporting to the board']){
  assert.equal(nums(parseClauses(L(['9.1 The firm must act.',line,...[2,3,4,5,6,7].map(n=>`9.${n} The firm must do ${n}.`)]),1)).replace(/S/g,''),'9.1 9.2 9.3 9.4 9.5 9.6 9.7');
  assert.equal(nums(parseClauses(L(['S 9.1 The firm must act.',line,...[2,3,4,5,6,7].map(n=>`S 9.${n} The firm must do ${n}.`)]),1)).replace(/S/g,''),'9.1 9.2 9.3 9.4 9.5 9.6 9.7')}
 assert.equal(nums(parseClauses(L(['S 9.1 One must.','9.8 Percent of capital','S 10.1 Ten must.','S 10.2 More must.']),1)),'9.1S 10.1S 10.2S');
});
test('list items that repeat at the foot of a page are kept, and removed lines are listed',()=>{
 const f='Policy page ',r=parseClauses(L(['1.1 Do this:','(a) report; and','(b) keep records.',f+1],['1.2 Do that:','(a) check; and','(b) keep records.',f+2],['1.3 Last.',f+3]),3);
 assert.ok(r.clauses.slice(0,2).every(c=>/\(b\) keep records\.$/.test(c.requirement_text)));assert.equal(r.removed.length,1);
});
