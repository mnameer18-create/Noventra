import {chromium} from 'playwright-core';
import {spawn,spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';

const chrome=process.env.CHROME_BIN||['google-chrome','chromium'].map(x=>spawnSync('which',[x],{encoding:'utf8'}).stdout.trim()).find(Boolean);
if(!chrome)throw Error('Chrome not installed');
const server=spawn('python3',['-m','http.server','5180','--bind','127.0.0.1','--directory','..'],{stdio:'ignore'});
try{
 let ok=false;for(let i=0;i<40;i++){try{const r=await fetch('http://127.0.0.1:5180/index.html');await r.arrayBuffer();ok=r.ok;if(ok)break}catch{}await new Promise(r=>setTimeout(r,300))}
 assert(ok,'Cannot load Noventra root index.html');
 const browser=await chromium.launch({executablePath:chrome,headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage({viewport:{width:1366,height:920}});
  const errs=[];page.on('pageerror',e=>errs.push(e.message));
  await page.addInitScript(()=>{
   const pages=['home','regulatory','gap','remediation','cet','ai','reports'];
   const permissions=pages.map(p=>'page:'+p);
   const dashboard={as_of:'2026-12-23T12:00:00Z',today:'2026-12-23',scope:'all',regulator:'BNM',units:[{id:'u',name:'Operations'}],documents:[{id:'doc1',title:'BCM - Test Document'}],items:[{kind:'gap',id:'g',title:'Synthetic gap',pd:'doc1',type:'S',bu:'u',posture:'non_compliant',status:'compliance',created:'2026-12-01',level:null,extensions:[]}],tests:[],issues:[],submissions:[],escalation:{hod:1,head:15},layouts:[]};
   const workspace={regulatory:{documents:[{id:'doc1',title:'BCM - Test Document',clause_count:13,pending_review_count:3}],clauses:[{id:'c1',document_title:'BCM - Test Document',clause_number:'8.1',classification:'S'}]},
    gap:{findings:[{id:'f1',regulatory_clause_id:'c1',finding_summary:'Synthetic test gap',status:'pending'}],assessments:[],internal_documents:[],business_units:[]},
    remediation:{actions:[{action_id:'a1',action_title:'Synthetic recovery testing',status:'open',severity:'high',effective_due_date:'2026-12-28'}]},
    reminders:{queue:[],rules:[]},cet:{assessments:[],items:[]}};
   window.supabase={createClient(){return {
     auth:{getSession:async()=>({data:{session:{user:{id:'demo-test-user',email:'tester@example.test'}}}}),signOut:async()=>({error:null}),signInWithPassword:async()=>({data:{user:{email:'tester@example.test'}},error:null})},
     rpc:async(name,args)=>{
      let data=null;
      if(name==='get_my_access_v1')data={permissions,default_page:'home',role_label:'Head of Compliance'};
      else if(name==='get_dashboard_records_v1')data={...dashboard};
      else if(name==='get_phase3_7_workspace_v1')data=workspace;
      else if(name==='get_regulatory_library_v2')data=workspace.regulatory;
      else if(name==='get_gap_assessment_workspace_v2')data=workspace.gap;
      else if(name==='get_secure_upload_context_v1')data={regulatory_documents:[],remediation_actions:[]};
      else if(name==='get_phase8_builder_workspace_v1')data={};
      return {data,error:null};
     },
     storage:{from(){return {upload:async()=>({error:null})}}}
   }}};
  });
  await page.route('**/modules/vendor/supabase-js*',r=>r.abort());
  await page.goto('http://127.0.0.1:5180/index.html',{waitUntil:'domcontentloaded'});
  try{await page.locator('.nv-dash h1').waitFor({timeout:10000})}catch(e){
   console.error('INTEGRATION DEBUG',JSON.stringify(await page.evaluate(()=>({
    ready:document.readyState,bundle:typeof (window).NoventraDashboard?.mountPage,
    bundleStatus:(window).__noventraReactBundleStatus,
    bodyClass:document.body.className,
    html:document.body.innerText.slice(0,1100),
    appHidden:document.getElementById('app-root')?.className,
    navigation:document.getElementById('dock')?.innerText.slice(0,250)
   })),null,2),'PAGE ERRORS',errs);
   throw e;
  }
  assert.match(await page.locator('.nv-dash h1').innerText(),/Compliance overview/);
  assert.equal(await page.locator('.dash-w').count(),10,'Ten widgets');
  assert.equal(await page.locator('.nv-appbar').count(),1,'One React app bar');
  assert.equal(await page.locator('.nv-dock').count(),1,'One React bottom dock');
  assert.equal(await page.locator('.ne-sidebar').count(),0,'No old Emerald sidebar');
  assert.equal(await page.locator('#dock [aria-current="page"]').count(),1,'Current page marked for assistive technology');
  await page.getByRole('button',{name:'Open priority queue'}).click();
  await page.getByRole('dialog',{name:'Priority queue'}).waitFor();
  await page.keyboard.press('Escape');
  assert.equal(await page.getByRole('dialog').count(),0,'Escape closes iOS-style sheet');
  await page.locator('#dock').getByRole('button',{name:/Library/}).click();
  await page.locator('#view').getByText(/Regulatory Library/i).first().waitFor({timeout:5000});
  assert.equal(await page.locator('.nv-dash').count(),0,'Dashboard unmounts for another module');
  assert.equal(await page.locator('.nv-appbar').count(),1,'App bar remains across pages');
  await page.locator('#dock').getByRole('button',{name:/Dashboard/}).click();
  await page.locator('.nv-dash h1').waitFor({timeout:5000});
  await page.setViewportSize({width:390,height:844});
  await page.waitForTimeout(200);
  assert((await page.evaluate(()=>document.documentElement.scrollWidth-window.innerWidth))<=1,'390px viewport must not scroll horizontally');
  const bg=()=>page.evaluate(()=>getComputedStyle(document.documentElement).getPropertyValue('--bg').trim()),light=await bg();
  await page.getByRole('button',{name:'Switch to dark mode'}).click();
  assert.notEqual(await bg(),light);assert.equal(await page.evaluate(()=>localStorage.getItem('noventra-theme')),'dark');
  await page.getByRole('button',{name:'Switch to light mode'}).click();assert.equal(await bg(),light);
  await page.locator('.nv-appbar').getByRole('button',{name:'Sign out'}).click();
  await page.getByRole('heading',{name:'Sign in'}).waitFor({timeout:5000});
  if(!await page.locator('.nv-lockup .nvl').count())throw new Error('Sign-in has no logo');
  assert.equal(await page.locator('.nv-dash').count(),0);
  assert.equal(errs.length,0,JSON.stringify(errs));
  console.log('PASS: authenticated-shell mock / nv Dashboard, ten widgets, React frame, dock, sheet, 390px layout, navigation and sign-out');
 }finally{await browser.close()}
}finally{server.kill('SIGTERM')}
