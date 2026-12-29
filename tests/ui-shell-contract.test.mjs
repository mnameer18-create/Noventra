import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs, { readFileSync } from 'node:fs';
import vm from 'node:vm';

const shell=readFileSync(new URL('../index.html',import.meta.url),'utf8');
const apiScript=readFileSync(new URL('../src/api/client.js',import.meta.url),'utf8');
const envScript=readFileSync(new URL('../src/api/environment.js',import.meta.url),'utf8');
const style=readFileSync(new URL('../modules/app-design-system.css',import.meta.url),'utf8');

test('shell routes approved RPC calls through one API and no direct table reads',()=>{
  assert.equal(shell.includes('sb.rpc('),false);
  assert.equal(shell.includes('sb.from('),false);
  assert.match(shell,/api\.rpc\('get_my_access_v1'/);
  assert.match(shell,/src\/api\/client\.js/);
  assert.match(shell,/design-system\/tokens\.css/);
  assert.match(shell,/design-system\/components\/bundle\.css/);
  assert.match(shell,/modules\/app-design-system\.css/);
  assert.match(readFileSync(new URL('../dashboard-react/src/components/Frame.tsx',import.meta.url),'utf8'),/aria-current/);
});
test('environment scripts initialise before shell startup',()=>{
  assert.ok(shell.indexOf('src/api/environment.js')<shell.indexOf('(async()=>'));
  assert.ok(shell.indexOf('src/api/client.js')<shell.indexOf('(async()=>'));
  assert.doesNotMatch(shell,/const SUPABASE_URL='https:\/\//);
});
test('environment will not silently connect an unconfigured dev deployment',()=>{
  const w={NOVENTRA_DEPLOYMENT_CONFIG:{environment:'dev'}};
  vm.runInNewContext(envScript,{window:w});
  assert.throws(()=>w.NoventraEnvironment.validate(),/configuration is missing/);
});
test('API adapter rejects arbitrary RPC and preserves backend errors',async()=>{
  const w={};vm.runInNewContext(apiScript,{window:w});
  const calls=[];const client={rpc:async(name,args)=>{calls.push([name,args]);return {data:null,error:{message:'RLS denied'}}}};
  const api=w.NoventraAPI.create(client);
  const denied=await api.rpc('unapproved_admin_action',{});
  assert.match(denied.error.message,/not allowed/);
  assert.equal(calls.length,0);
  const result=await api.rpc('get_my_access_v1');
  assert.equal(result.error.message,'RLS denied');
  assert.equal(calls.length,1);
});
test('mock adapter explicitly marks synthetic records',async()=>{
  const w={};vm.runInNewContext(apiScript,{window:w});
  const api=w.NoventraAPI.create({rpc:()=>{throw Error('must not call real service')}},{
    mockEnabled:true,mocks:{get_dashboard_records_v1:{title:'Synthetic example'}}
  });
  const result=await api.rpc('get_dashboard_records_v1');
  assert.equal(result.data.__sample_data,true);
  assert.equal(result.sampleData,true);
});
test('design system supplies focus, mobile navigation and reduced motion',()=>{
  assert.match(style,/focus-visible/);
  assert.match(style,/prefers-reduced-motion/);
  assert.match(style,/max-width:640px/);
});
test('every database call made by the screens is on the allowed list',()=>{
  const allowed=new Set(apiScript.match(/'[a-z0-9_]+_v\d+'/g).map(x=>x.slice(1,-1)));
  const walk=d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(e=>e.isDirectory()?walk(d+'/'+e.name):[d+'/'+e.name]);
  const root=new URL('../dashboard-react/src',import.meta.url).pathname;
  const used=walk(root).filter(f=>/\.tsx?$/.test(f)).flatMap(f=>[...fs.readFileSync(f,'utf8').matchAll(/['"`]([a-z][a-z0-9_]+_v\d+)['"`]/g)].map(m=>m[1]));
  assert.ok(used.length>40);
  assert.deepEqual([...new Set(used)].filter(n=>!allowed.has(n)),[]);
});
