import {chromium} from 'playwright-core';
import {spawn,spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';

const browserPath=process.env.CHROME_BIN||['google-chrome','chromium'].map(n=>spawnSync('which',[n],{encoding:'utf8'}).stdout.trim()).find(Boolean);
if(!browserPath)throw new Error('Chromium/Chrome executable missing');
const server=spawn(process.execPath,['node_modules/vite/bin/vite.js','--host','127.0.0.1','--port','5177','--strictPort'],{stdio:'ignore'});
try{
 let available=false;
 for(let i=0;i<40;i++){
   try{const res=await fetch('http://127.0.0.1:5177/preview.html');if(res.ok){available=true;break}}catch{}
   await new Promise(resolve=>setTimeout(resolve,300));
 }
 assert(available,'Vite preview server failed to start');
 const browser=await chromium.launch({executablePath:browserPath,args:['--no-sandbox'],headless:true});
 try{
  for(const width of [1366,390]){
   const page=await browser.newPage({viewport:{width,height:850}});
   const errors=[];page.on('pageerror',e=>errors.push(e.message));
   await page.goto('http://127.0.0.1:5177/preview.html',{waitUntil:'networkidle'});
   await page.getByRole('heading',{name:'Compliance overview'}).waitFor();
   assert.equal(await page.locator('.nv-sample').count(),1,'Sample data marker is always visible');
   assert.equal(await page.locator('.nv-metric').count()>=4,true,'Metric tiles render');
   assert.equal(await page.locator('.nv-dock').count(),1,'Responsive dock renders');
   assert.equal(await page.locator('.ne-sidebar').count(),0,'Legacy Emerald sidebar removed');
   assert.equal(await page.locator('.nv-dock [aria-current="page"]').count(),1,'Active page is declared');
   await page.getByRole('button',{name:'Customise'}).click();
   const dialog=page.getByRole('dialog',{name:'Customise dashboard'});
   await dialog.waitFor();
   await page.keyboard.press('Escape');
   assert.equal(await dialog.count(),0,'Escape closes customisation sheet');
   await page.getByRole('button',{name:'Customise'}).click();
   const layoutName=page.getByRole('textbox',{name:'Layout name'});
   await layoutName.click();await layoutName.fill('');await page.keyboard.type('Monthly compliance report');
   assert.equal(await layoutName.inputValue(),'Monthly compliance report','Dashboard customisation input keeps focus while typing');
   await page.getByRole('button',{name:'Save layout'}).click();
   await page.waitForTimeout(150);
   assert.equal(await page.getByRole('dialog').count(),0,'Success closes sheet');
   const overflow=await page.evaluate(()=>document.documentElement.scrollWidth-window.innerWidth);
   assert(overflow<=1,'Horizontal overflow at '+width+'px: '+overflow);
   assert.deepEqual(errors,[],'No browser exceptions at '+width+'px');
   await page.close();
  }
  process.stdout.write('PASS: nv Dashboard, responsive dock, sample marker, customisation, keyboard sheet, responsive viewport and console checks\n');
 }finally{await browser.close()}
}finally{server.kill('SIGTERM')}
