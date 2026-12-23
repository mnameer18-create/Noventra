import {chromium} from 'playwright-core';
import {readFileSync} from 'node:fs';
import {spawn,spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';

const chrome=process.env.CHROME_BIN||['google-chrome','chromium'].map(x=>spawnSync('which',[x],{encoding:'utf8'}).stdout.trim()).find(Boolean);
if(!chrome)throw Error('Chrome executable is unavailable');
const server=spawn('python3',['-m','http.server','5185','--bind','127.0.0.1','--directory','..'],{stdio:'ignore'});
const base='http://127.0.0.1:5185';
try{
 let ready=false;for(let i=0;i<40;i++){try{ready=(await fetch(base+'/dashboard-react/preview.html')).ok;if(ready)break}catch{}await new Promise(r=>setTimeout(r,300))}
 assert(ready,'Compiled preview not accessible from repository root');
 const browser=await chromium.launch({executablePath:chrome,headless:true,args:['--no-sandbox']});
 try{
  for(const width of [1366,390]){
   const page=await browser.newPage({viewport:{width,height:940}});
   const errors=[],external=[];
   page.on('pageerror',e=>errors.push(e.message));
   page.on('request',r=>{if(/supabase\.co|hostingersite\.com|api\.openai\.com/.test(r.url()))external.push(r.url())});
   await page.goto(base+'/dashboard-react/preview.html?screen=regulatory',{waitUntil:'networkidle'});
   try{await page.getByRole('heading',{name:'Policy documents'}).waitFor({timeout:10000})}catch(e){
     console.error('PREVIEW DEBUG',JSON.stringify(await page.evaluate(()=>({
       url:location.href,title:document.title,html:document.body.innerText.slice(0,1200),
       scripts:[...document.scripts].map(x=>x.src),root:document.getElementById('root')?.innerHTML.slice(0,450),
       ready:document.readyState
     })),null,2),'PAGE ERRORS:',errors);
     throw e;
   }
   assert(await page.getByText('Sample data').first().isVisible(),'Sample data badge visible on preview');
   assert.equal(await page.locator('.nv-library .nv-qitem').count(),2,'Both sample documents appear');
   const query=page.getByRole('textbox',{name:'Search documents'});
   await query.fill('Continuity');
   assert.equal(await page.locator('.nv-library .nv-split-side .nv-qitem').count(),1,'Document search filters items');
   await query.fill('');
   await page.getByRole('button',{name:/Risk Management in Technology/}).first().click();
   await page.getByRole('button',{name:'Review clause'}).first().click();
   await page.getByRole('dialog',{name:/Review clause/}).waitFor();
   const clauseReason=page.getByRole('textbox',{name:/Reason/});
   await clauseReason.click();await page.keyboard.type('Manual review');
   assert.equal(await clauseReason.inputValue(),'Manual review','Clause sheet must retain focus while typing');
   await page.keyboard.press('Escape');
   assert.equal(await page.getByRole('dialog').count(),0,'Sheet closes on Escape');
   assert((await page.evaluate(()=>document.documentElement.scrollWidth-window.innerWidth))<=1,'Library overflows at '+width+'px');
   await page.screenshot({path:'../modules/prb-library-react-'+width+'.png',fullPage:true});
   await page.goto(base+'/dashboard-react/preview.html?screen=gap',{waitUntil:'networkidle'});
   await page.getByRole('heading',{name:'Gap Assessment'}).waitFor({timeout:12000});
   assert.equal(await page.locator('.nv-gap .nv-compare .nv-source').count(),2,'Real source comparison layout');
   assert(await page.getByText(/Confidence:/).first().isVisible(),'AI confidence visible');
   assert((await page.evaluate(()=>document.documentElement.scrollWidth-window.innerWidth))<=1,'Gap overflows at '+width+'px');
   await page.screenshot({path:'../modules/prb-gap-react-'+width+'.png',fullPage:true});
   await page.getByRole('button',{name:'Record Compliance decision'}).click();
   await page.getByRole('dialog',{name:'Compliance decision'}).waitFor();
   await page.getByRole('button',{name:'Save decision'}).click();
   await page.getByText('Select a Compliance decision.').waitFor();
   await page.getByRole('combobox',{name:'Human decision'}).selectOption('partially_compliant');
   await page.getByRole('button',{name:'Save decision'}).click();
   const reason=page.getByRole('textbox',{name:/Decision reason/});
   await reason.waitFor();
   await reason.click();
   await page.keyboard.type('Reviewed and accepted on documented internal control evidence.');
   assert.equal(await reason.inputValue(),'Reviewed and accepted on documented internal control evidence.','Typing keeps focus throughout review');
   await page.getByRole('button',{name:'Save decision'}).click();
   await page.getByText('Compliance decision saved').waitFor();
   assert.equal(await page.getByRole('button',{name:'Create action'}).count(),1,'Action offered for confirmed material gap');
   await page.goto(base+'/design-system/components/GapAssessment/index.html',{waitUntil:'networkidle'});
   await page.screenshot({path:'../modules/prb-gap-design-'+width+'.png',fullPage:true});
   const original=readFileSync('../modules/prb-gap-design-'+width+'.png').toString('base64');
   const rebuilt=readFileSync('../modules/prb-gap-react-'+width+'.png').toString('base64');
   const compare=await browser.newPage({viewport:{width:width*2+48,height:900}});
   await compare.setContent('<html><head><style>body{margin:0;padding:16px;background:#eef3f8;font-family:Arial,sans-serif}main{display:flex;gap:16px;align-items:flex-start}figure{margin:0;width:'+width+'px;flex:none}figcaption{padding:8px 0;font-size:15px;font-weight:700}img{width:100%;height:auto;display:block}</style></head><body><main><figure><figcaption>Approved design · '+width+'px</figcaption><img src="data:image/png;base64,'+original+'"></figure><figure><figcaption>PR B rebuilt · '+width+'px</figcaption><img src="data:image/png;base64,'+rebuilt+'"></figure></main></body></html>');
   await compare.screenshot({path:'../modules/prb-gap-side-by-side-'+width+'.png',fullPage:true});
   await compare.close();
   assert.deepEqual(errors,[],'No browser JS exceptions at '+width);
   assert.deepEqual(external,[],'No Supabase, n8n or OpenAI access from synthetic preview');
   await page.close();
  }
  process.stdout.write('PASS: compiled offline synthetic preview, document search, clause review, gap source comparison, AI confidence, manual decision validation, 1366/390 screenshots\n');
 }finally{await browser.close()}
}finally{server.kill('SIGTERM')}
