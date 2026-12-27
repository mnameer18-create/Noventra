import {chromium} from 'playwright-core';
import {spawn,spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';

const executablePath=process.env.CHROME_BIN||['google-chrome','chromium'].map(n=>spawnSync('which',[n],{encoding:'utf8'}).stdout.trim()).find(Boolean);
if(!executablePath)throw Error('Chromium unavailable');
const server=spawn('python3',['-m','http.server','5187','--bind','127.0.0.1','--directory','..'],{stdio:'ignore'});
try{
 let ready=false;
 for(let i=0;i<40;i++){try{ready=await fetch('http://127.0.0.1:5187/index.html').then(async r=>{await r.arrayBuffer();return r.ok});if(ready)break}catch{}await new Promise(resolve=>setTimeout(resolve,300))}
 assert(ready,'App shell not served');
 const browser=await chromium.launch({executablePath,args:['--no-sandbox'],headless:true});
 try{
  const ctx=await browser.newContext({viewport:{width:1366,height:680}});const page=await ctx.newPage();
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await ctx.addInitScript(()=>{
    window.supabase={createClient(){
     const grants=['home','regulatory','gap'].map(x=>'page:'+x).concat(['gap_review','internal_upload'],sessionStorage.getItem('noai')?[]:['intelligence_ask']);
     const assessments=[{assessment_id:'first',title:'Testing'},{assessment_id:'second',title:'Sample assessment'}];
     const user=()=>sessionStorage.getItem('who')||'u1';
     const rows=id=>Array.from({length:id==='second'?14:2},(_,i)=>({id:id+i,assessment_id:id,status:i===13?'pending_review':'to_assess',assessor_outcome:i===13?'compliant':null,manual:true,outcome:'not_assessed',clause_number:id==='second'?'4.'+(i+1):'1.'+(i+1),classification:'S',regulatory_document_title:'Sample rule',regulatory_page_start:2,requirement_text:'Access must be removed within one working day, number '+i}));
     const sections=[{id:'s1',document_id:'d1',number:'2.1',title:'Accounts',content:'Managers approve accounts.',page_start:1},{id:'s2',document_id:'d1',number:'2.2',title:'Leavers',content:'Access is removed within five working days.',page_start:1}];
     const gap=id=>({assessments,selected_assessment_id:id,findings:rows(id),business_units:[],internal_documents:[{id:'d1',title:'Sample policy'}],internal_library:[{id:'d1',title:'Sample policy'}],internal_sections:sections,suggestions:rows(id).map(f=>({finding_id:f.id,section_id:'s2',score:.6}))});
     const tip=id=>({finding_id:id,request_id:'r'+id,sources:[{ref:'S2',kind:'internal',title:'Sample policy, section 2.2',page:1,id:'s2'}],output:{outcome:'partially_compliant',section_ref:'S2',control:'Removed in five days.',gap:'Five days, the rule allows one.',reason:'The time limit is longer.',check:'Check the records.',sureness:'high',refs:['S2'],parts:[{requirement:'Remove access',status:'met',section_ref:'S2',quote:'Access is removed',note:''},{requirement:'Within one working day',status:'partly',section_ref:'S2',quote:'within five working days',note:'Five days, not one'}],read:{sections:84,documents:2,twice:true}}});
     window.__gapCalls=[];
     return {auth:{getSession:async()=>({data:{session:{user:{id:user(),email:user()+'@example.test'},access_token:'x'}}}),signOut:async()=>({error:null})},
      functions:{invoke:async(_,{body})=>{await new Promise(r=>setTimeout(r,30));window.__asked=(window.__asked||0)+1;return {data:{...tip(body.input.id),output:{...tip(body.input.id).output,outcome:'compliant'}},error:null}}},storage:{from:()=>({})},
      rpc:async(name,args)=>{let data=null;
       if(name==='get_my_access_v1')data={pages:['home','regulatory','gap'],permissions:grants,default_page:'gap',role_label:'Compliance Manager'};
       else if(name==='get_phase3_7_workspace_v1')data={regulatory:{documents:[],clauses:[]},gap:{assessments:[],findings:[]},remediation:{actions:[]},reminders:{queue:[],rules:[]},cet:{assessments:[],items:[]}};
       else if(name==='get_gap_assessment_workspace_v2'){const id=args?.p_assessment_id;window.__gapCalls.push(id);if(id&&!assessments.some(a=>a.assessment_id===id))return {data:null,error:{message:'Assessment not found'}};data=gap(id||'first')}
       else if(name==='get_ai_gap_suggestions_v1'){await new Promise(r=>setTimeout(r,150));data=args.p_assessment_id==='second'?rows('second').slice(1).map(f=>tip(f.id)):[]}
       else if(name==='get_dashboard_records_v1')data={as_of:'2026-12-23T12:00:00Z',today:'2026-12-23',scope:'all',regulator:'BNM',units:[],documents:[],items:[],tests:[],issues:[],submissions:[],escalation:{hod:1,head:15},layouts:[]};
       else if(name==='get_regulatory_library_v2')data={documents:[],clauses:[]};
       else if(name==='ai_feedback_v1'){window.__rated=args;data=null}
       else data={};
       return {data,error:null}}}}};
  });
  await ctx.route('**/modules/vendor/supabase-js*',r=>r.abort());
  const open=async()=>{await page.goto('about:blank');await page.goto('http://127.0.0.1:5187/index.html#/gap',{waitUntil:'domcontentloaded'});await page.getByRole('heading',{name:'Gap Assessment'}).waitFor({timeout:15000});await page.locator('.nv-gap .nv-qitem').first().waitFor()};
  const chosen=()=>page.getByRole('combobox',{name:'Assessment'}).evaluate(e=>e.selectedOptions[0].text);
  const seen=l=>l.evaluate(e=>{const r=e.getBoundingClientRect();return r.top>=-1&&r.top<innerHeight*.6});
  await open();
  assert.equal(await chosen(),'Testing','Without a last choice the first assessment opens');
  assert.equal(await page.getByRole('button',{name:'Ask the AI to compare'}).count(),1);
  await page.getByRole('combobox',{name:'Assessment'}).selectOption({label:'Sample assessment'});
  await page.locator('.nv-gap-tip').getByText('AI: Partially compliant').first().waitFor();
  assert.equal(await page.locator('.nv-gap-tip').count(),12,'The AI result shows on each clause it has checked');
  const words=async()=>assert(!/\b(strong|possible|weak) match|compares wording/i.test(await page.locator('.nv-gap').innerText()),'No strength labels');await words();
  assert.equal(await page.locator('.nv-qitem',{hasText:'Closest section: 2.2'}).count(),1,'Words are shown only where the AI has not checked');
  assert.equal(await page.locator('.nv-qitem',{hasText:'Closest section'}).filter({hasText:'AI:'}).count(),0,'Never both on one clause');
  assert.match(await page.locator('.nv-gap-source').innerText(),/1 of 14 clauses assessed, 13 to do/);
  const tally=page.getByRole('group',{name:'AI results'});assert.match((await tally.innerText()).replace(/\s+/g,' '),/Partially compliant 12 Not checked by AI 1/);
  await tally.getByRole('button',{name:/Not checked/}).click();assert.equal(await page.locator('.nv-qitem').count(),1);assert.equal(await page.getByRole('combobox',{name:'Finding status'}).inputValue(),'ai:unchecked');
  await tally.getByRole('button',{name:/Not checked/}).click();assert.equal(await page.locator('.nv-qitem').count(),14);
  if(process.env.SHOT){await page.evaluate(()=>scrollTo(0,0));await page.screenshot({path:process.env.SHOT+'-top.png'})}
  // A clause low in the list
  const low=page.locator('.nv-qitem').nth(11);await low.scrollIntoViewIfNeeded();await low.click();await page.waitForTimeout(900);
  const title=page.getByRole('heading',{name:'AI suggests: Partially compliant'});
  assert(await seen(page.locator('.nv-gap-detail').getByText('Clause 4.12',{exact:true})),'The clause that was clicked is on the screen');
  if(process.env.SHOT)await page.screenshot({path:process.env.SHOT+'-0.png'});
  assert(await seen(title),'The AI result is on the screen without scrolling');
  assert(await low.evaluate(e=>{const r=e.getBoundingClientRect();return r.top>=0&&r.bottom<=innerHeight}),'The clicked clause stays visible in the list');
  assert(await page.evaluate(()=>document.querySelector('.nv-ai-panel').getBoundingClientRect().top<document.querySelector('.nv-compare').getBoundingClientRect().top),'The AI result comes before the texts');
  if(process.env.SHOT)await page.screenshot({path:process.env.SHOT+'-1.png'});
  await page.getByText(/The AI read all 84 sections of 2 documents\. It looked twice.*word for word.*AI’s own confidence: high \(please check\)/).waitFor();
  const parts=page.getByRole('list',{name:'Each part of the clause'});assert.match(await parts.innerText(),/Met[\s\S]*“Access is removed”[\s\S]*section 2\.2, page 1[\s\S]*Partly[\s\S]*Five days, not one/);
  const rate=page.getByRole('group',{name:'Was this AI answer correct?'});await rate.getByRole('button',{name:'No'}).click();await rate.getByText('Marked as not correct').waitFor();
  assert.equal(await page.evaluate(()=>window.__rated.p_feedback),'not_correct');assert.equal(await rate.getByRole('button').count(),0);
  // Show this section, also after the person looked at another one
  await page.getByRole('combobox',{name:'Policy section'}).selectOption('s1');
  await page.getByRole('button',{name:'Show this section'}).click();await page.waitForTimeout(900);
  const src=page.locator('.nv-source.is-shown');
  assert.match(await src.innerText(),/five working days/,'The section that the AI used is shown and marked');
  assert(await src.evaluate(e=>{const r=e.getBoundingClientRect();return r.top>=0&&r.top<innerHeight*.75}),'The section is on the screen');
  if(process.env.SHOT)await page.screenshot({path:process.env.SHOT+'-2.png'});
  await page.waitForTimeout(3000);assert.equal(await src.count(),0,'The mark goes away');
  // An assessment that a person already filled in comes before the AI
  await page.locator('.nv-qitem').nth(13).click();await page.waitForTimeout(700);
  assert(await page.evaluate(()=>document.querySelector('.nv-gap-verdict').getBoundingClientRect().top<document.querySelector('.nv-ai-panel').getBoundingClientRect().top),'The human assessment comes first once it exists');
  // Check all clauses: cost first, then every clause has a result
  await page.getByRole('combobox',{name:'Assessment'}).selectOption({label:'Testing'});await page.getByText('Closest section: 2.2').first().waitFor();await words();
  await page.getByText(/Optional\. About US\$0\.0\d and 1 minute/).waitFor();assert.equal(await page.getByRole('group',{name:'AI results'}).count(),0);await page.getByRole('button',{name:'Check 2 clauses with the AI'}).click();
  await page.locator('.nv-gap-tip').getByText('AI: Compliant').nth(1).waitFor();assert.equal(await page.evaluate(()=>window.__asked),2);assert.equal(await page.getByRole('button',{name:/clauses with the AI/}).count(),0);
  await page.getByRole('combobox',{name:'Assessment'}).selectOption({label:'Sample assessment'});await page.locator('.nv-gap-tip').getByText('AI: Partially compliant').first().waitFor();
  await open();
  assert.equal(await chosen(),'Sample assessment','The last assessment opens again');
  await page.evaluate(()=>sessionStorage.setItem('who','u2'));await page.reload();await page.locator('.nv-gap .nv-qitem').first().waitFor();
  assert.equal(await chosen(),'Testing','Another person does not get this choice');
  await page.evaluate(()=>{sessionStorage.removeItem('who');localStorage.setItem('noventra-last-assessment',JSON.stringify({user:'u1',id:'deleted'}))});await page.reload();await page.locator('.nv-gap .nv-qitem').first().waitFor();
  assert.equal(await chosen(),'Testing','An assessment that is gone falls back to the first one');
  assert.equal(await page.locator('.nv-error-text').count(),0);
  // Without the AI module, similar wording is the only help
  await page.evaluate(()=>{localStorage.removeItem('noventra-last-assessment');sessionStorage.setItem('noai','1')});await page.reload();await page.locator('.nv-gap .nv-qitem').first().waitFor();
  assert.match(await page.locator('.nv-gap').innerText(),/Closest section: 2\.2/);await words();assert.equal(await page.getByText(/\bAI\b/).count(),0,'No AI words when the AI is not available');
  await page.evaluate(()=>sessionStorage.removeItem('noai'));await page.reload();await page.locator('.nv-gap .nv-qitem').first().waitFor();
  for(const [w,h] of [[1040,700],[900,700],[390,800]]){await page.setViewportSize({width:w,height:h});await page.getByRole('combobox',{name:'Assessment'}).selectOption({label:'Sample assessment'});await page.locator('.nv-gap-tip').getByText('AI: Partially compliant').first().waitFor();
   const l=page.locator('.nv-qitem').nth(10);await l.scrollIntoViewIfNeeded();await l.click();await page.waitForTimeout(1000);
   assert(await seen(page.locator('.nv-gap-detail').getByText('Clause 4.11',{exact:true})),'Clause on the screen at '+w);
   assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'No sideways scrolling at '+w);
   if(process.env.SHOT)await page.screenshot({path:process.env.SHOT+'-'+w+'.png'});
   await page.getByRole('combobox',{name:'Assessment'}).selectOption({label:'Testing'});}
  assert.deepEqual(errors,[]);
  console.log('PASS: last assessment, clause in view, AI result first, show section, phone to desktop');
 }finally{await browser.close()}
}finally{server.kill('SIGTERM')}
