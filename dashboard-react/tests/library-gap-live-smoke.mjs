import {chromium} from 'playwright-core';
import {spawn,spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';

const executablePath=process.env.CHROME_BIN||['google-chrome','chromium'].map(n=>spawnSync('which',[n],{encoding:'utf8'}).stdout.trim()).find(Boolean);
if(!executablePath)throw Error('Chromium unavailable');
const server=spawn('python3',['-m','http.server','5186','--bind','127.0.0.1','--directory','..'],{stdio:'ignore'});
try{
 let ready=false;
 for(let i=0;i<40;i++){try{ready=await fetch('http://127.0.0.1:5186/index.html').then(async r=>{await r.arrayBuffer();return r.ok});if(ready)break}catch{}await new Promise(resolve=>setTimeout(resolve,300))}
 assert(ready,'App shell not served');
 const browser=await chromium.launch({executablePath,args:['--no-sandbox'],headless:true});
 try{
  const page=await browser.newPage({viewport:{width:1366,height:920}});
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(()=>{
    const grants=['home','regulatory','gap','remediation','cet','reports'].map(x=>'page:'+x).concat(['clause_review','gap_review','finding_create']);
    const docs=[{id:'a',title:'Technology risk document A',document_code:'PD-A',clause_count:1,pending_review_count:1},{id:'b',title:'Business Continuity document B',document_code:'PD-B',clause_count:1,pending_review_count:1}];
    const clauses={
      a:[{id:'cla',document_id:'a',clause_number:'1.1',requirement_text:'Document A clause',classification:'S',review_status:'review_required',applicability_status:'pending_review'}],
      b:[{id:'clb',document_id:'b',clause_number:'2.1',requirement_text:'Document B clause',classification:'G',review_status:'ai_extracted',applicability_status:'pending_review',guidance_text:'Document B guidance'}]
    };
    const assessments=[{assessment_id:'ga',title:'Compliance assessment'}];
    const findings=[
      {id:'fg',assessment_id:'ga',status:'pending_review',outcome:'not_assessed',ai_proposed_outcome:'non_compliant',ai_confidence:0.85,
       finding_summary:'Missing periodic evidence',clause_number:'1.1',classification:'S',regulatory_document_title:'Technology risk document A',requirement_text:'Evidence shall be maintained.',regulatory_page_start:12,internal_document_title:'Technology policy',internal_section_number:'4.1',internal_page_start:5,internal_source_text:'Records are reviewed.'}
    ];
    const remediation={actions:[]};
    const phase=()=>({regulatory:{documents:docs,clauses:clauses.a},gap:{assessments,findings,business_units:[{id:'bu1',name:'IT Operations'}]},remediation,reminders:{queue:[],rules:[]},cet:{assessments:[],items:[]}});
    const tick=ms=>new Promise(resolve=>setTimeout(resolve,ms));
    window.supabase={createClient(){return {
     auth:{getSession:async()=>({data:{session:{user:{id:'synthetic-user',email:'qa@example.test'},access_token:'fake-qa'}}}),signOut:async()=>({error:null}),signInWithPassword:async()=>({data:{user:{email:'qa@example.test'}},error:null})},
     rpc:async (name,args)=>{
       let data=null;
       if(name==='get_my_access_v1')data={pages:grants.filter(x=>x.startsWith('page:')).map(x=>x.slice(5)),permissions:grants,default_page:'regulatory',role_label:'Compliance Manager'};
       else if(name==='get_phase3_7_workspace_v1')data=phase();
       else if(name==='get_regulatory_library_v2'){
          const id=args?.p_document_id||'a';await tick(id==='a'&&args?.p_document_id?400:20);
          data={documents:docs,selected_document_id:id,clauses:clauses[id]||[]};
       }
       else if(name==='get_gap_assessment_workspace_v2')data={assessments,selected_assessment_id:'ga',findings:[...findings],business_units:[{id:'bu1',name:'IT Operations'}]};
       else if(name==='review_regulatory_clause_v2')data={ok:true};
       else if(name==='review_gap_finding_v2'){findings[0]={...findings[0],status:'confirmed',outcome:args.p_outcome,reviewer_comment:args.p_rationale};data={ok:true}}
       else if(name==='create_remediation_from_gap_v1'){remediation.actions.push({action_id:'created1',action_title:args.p_action_title,status:'open',owner_business_unit:'IT Operations',priority:args.p_priority,due_date:args.p_due_date});findings[0]={...findings[0],remediation_action_id:'created1'};data={ok:true,action_id:'created1'}}
       else if(name==='get_remediation_workflow_v1')data={counts:{open:remediation.actions.length},actions:remediation.actions.map(a=>({action_id:a.action_id,title:a.action_title,description:'',severity:a.priority,status:a.status,business_unit:a.owner_business_unit,due_date:a.due_date,effective_due_date:a.due_date,days_overdue:0,submissions:[],extensions:[],old_evidence:[],available_actions:[]}))};
       else if(name==='get_dashboard_records_v1')data={as_of:'2026-12-23T12:00:00Z',today:'2026-12-23',scope:'all',regulator:'BNM',units:[],documents:[],items:[],tests:[],issues:[],submissions:[],escalation:{hod:1,head:15},layouts:[]};
       else if(name==='get_secure_upload_context_v1')data={regulatory_documents:[],remediation_actions:[]};
       else if(name==='get_phase10_intelligence_history_v1')data=[];
       else if(name==='get_phase8_builder_workspace_v1')data={};
       return {data,error:null};
     },
     storage:{from(){return {upload:async()=>({error:null})}}}
    }}};
  });
  await page.route('**/modules/vendor/supabase-js*',r=>r.abort());
  await page.goto('http://127.0.0.1:5186/index.html',{waitUntil:'domcontentloaded'});
  await page.locator('.nv-dash h1').waitFor({timeout:15000});
  await page.locator('#dock').getByRole('button',{name:/Library/}).click();
  await page.getByRole('heading',{name:'Policy documents'}).waitFor({timeout:10000});
  const docList=page.locator('.nv-library .nv-split-side');
  await docList.getByRole('button',{name:/Technology risk document A/}).click();
  await docList.getByRole('button',{name:/Business Continuity document B/}).click();
  await page.getByText('Document B clause').waitFor({timeout:6000});
  await page.waitForTimeout(550);
  assert.equal(await page.getByText('Document B clause').count(),1,'Fast selection B persists after slower A reply');
  assert.equal(await page.getByText('Document A clause').count(),0,'Old A response cannot overwrite selected B');
  await page.locator('#dock').getByRole('button',{name:/Gap assess/}).click();
  await page.getByRole('heading',{name:'Gap Assessment'}).waitFor();
  assert.match(await page.locator('.nv-verdict-who').innerText(),/Pending Compliance decision/,'Pending AI-imported result is never human verdict');
  await page.getByRole('button',{name:'Record Compliance decision'}).click();
  await page.getByRole('button',{name:'Save decision'}).click();
  await page.getByText('Select a Compliance decision.').waitFor();
  await page.getByRole('combobox',{name:'Human decision'}).selectOption('partially_compliant');
  const reason=page.getByRole('textbox',{name:/Decision reason/});
  await reason.click();await page.keyboard.type('Compliance reviewer checked internal evidence');
  assert.equal(await reason.inputValue(),'Compliance reviewer checked internal evidence');
  await page.getByRole('button',{name:'Save decision'}).click();
  await page.getByRole('button',{name:'Create action'}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Record Compliance decision'}).count(),0,'Confirmed decision cannot be changed');
  await page.getByRole('button',{name:'Create action'}).click();
  await page.getByRole('combobox',{name:'Business Unit'}).selectOption('bu1');
  const title=page.getByRole('textbox',{name:'Action title'});
  await title.fill('');await title.click();await page.keyboard.type('Resolve missing evidence');
  assert.equal(await title.inputValue(),'Resolve missing evidence');
  const desc=page.getByRole('textbox',{name:'Action description'});
  await desc.click();await page.keyboard.type('Document the missing approvals');
  assert.equal(await desc.inputValue(),'Document the missing approvals');
  await page.getByLabel('Due date').fill('2027-03-12');
  await page.getByRole('button',{name:'Create action',exact:true}).last().click();
  await page.locator('#dock').getByRole('button',{name:/Remediation/}).click();
  await page.getByRole('heading',{name:'Resolve missing evidence'}).first().waitFor({timeout:7000});
  assert.deepEqual(errors,[],'No browser errors in real shell mocked-RPC journey');
  console.log('PASS: last-click-wins, AI-vs-human, explicit decision, sheet typing, confirmed lock, create action and Remediation refresh');
  await page.close();
 }finally{await browser.close()}
}finally{server.kill('SIGTERM')}
