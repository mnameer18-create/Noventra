import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const ts=createRequire(new URL('../dashboard-react/package.json',import.meta.url))('typescript');
const js=ts.transpileModule(readFileSync(new URL('../dashboard-react/src/components/Dashboard/data.ts',import.meta.url),'utf8'),{compilerOptions:{module:'ESNext',target:'ES2022'}}).outputText;
const d=await import('data:text/javascript;base64,'+Buffer.from(js).toString('base64'));
const r=(x)=>({kind:'gap',id:'1',title:'t',status:'open',created:'2026-03-01',bu:'a',severity:null,level:null,...x});
test('filters are strict and never hide a test that is still due',()=>{const m=(x,f)=>d.matches(r(x),{...d.NO_FILTERS,...f},b=>b==='a'?'COO':null);
 assert.equal(m({},{severity:'high'}),false);assert.equal(m({level:0},{status:'overdue'}),true);assert.equal(m({},{status:'overdue'}),false);assert.equal(m({bu:'b'},{officer:'COO'}),false);
 assert.equal(m({},{from:'2026-04-01'}),true);assert.equal(m({status:'closed'},{from:'2026-04-01'}),false);assert.equal(m({},{to:'2026-02-01'}),false);assert.equal(m({kind:'cet',status:'due',created:'2020-01-01'},{from:'2026-04-01'}),true);assert.equal(m({kind:'cet',status:'passed',decided:'2026-05-01',created:'2020-01-01'},{from:'2026-04-01'}),true)});
test('each role sees its own work, most overdue first',()=>{const all=[r({id:'o',action_id:'x',due:'2027-01-10'}),r({id:'late',action_id:'y',due:'2026-12-01',level:1}),r({id:'h',action_id:'z',status:'hod'}),r({id:'c',action_id:'w',status:'compliance'}),r({id:'n',status:'not_assessed'}),r({id:'g',status:'compliance'}),r({id:'t',kind:'cet',status:'due',due:'2027-01-01'}),r({id:'far',kind:'cet',status:'due',due:'2027-06-01'})];
 const q=x=>d.myQueue(x,all,'2026-12-23').map(i=>i.id).join();assert.equal(q('bu_maker'),'late,t,o');assert.equal(q('bu_head'),'h');assert.equal(q('compliance_executive'),'n,g');assert.equal(q('compliance_manager'),'c,g');assert.equal(q('admin'),'')});
test('months, quarters and ranges',()=>{assert.equal(d.lastMonths('2026-01-15')[0],'2025-02');assert.deepEqual(d.lastQuarters('2026-02-01',2).map(q=>q.label+q.from+q.to),['Q4 20252025-10-012025-12-31','Q1 20262026-01-012026-03-31']);assert.equal(d.monthEnd('2028-02-03'),'2028-02-29');assert.equal(d.presetRange('half','2026-12-23').from,'2026-07-01');assert.equal(d.daysBetween('2026-12-20','2026-12-23'),3)});
test('a CSV cell cannot start a formula',()=>{assert.equal(d.csvCell('=1+1'),'"\'=1+1"');assert.equal(d.csvCell('a "b"'),'"a ""b"""');assert.equal(d.csvCell(-3),'"-3"')});

test('the compliance position ignores severity, status and dates, and follows the assessed unit',()=>{const f=(x)=>({...d.NO_FILTERS,...x});const row=r({posture:'compliant',status:'verified',bu:'b',assessed_bu:'a'});
 assert.equal(d.inPosition(row,f({severity:'high',status:'overdue',from:'2026-12-01'}),()=>null),true);assert.equal(d.inPosition(row,f({bu:'a'}),()=>null),true);assert.equal(d.inPosition(row,f({bu:'b'}),()=>null),false)});
test('an open gap needs an action or a confirmed gap',()=>{assert.equal(d.openGap(r({status:'compliance',posture:'not_assessed'})),false);assert.equal(d.openGap(r({status:'open',action_id:'x'})),true);assert.equal(d.openGap(r({status:'compliance',posture:'non_compliant'})),true)});
