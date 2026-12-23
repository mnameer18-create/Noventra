import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const ts=createRequire(new URL('../dashboard-react/package.json',import.meta.url))('typescript');
const js=ts.transpileModule(readFileSync(new URL('../dashboard-react/src/components/Workflow/match.ts',import.meta.url),'utf8'),{compilerOptions:{module:'ESNext',target:'ES2022'}}).outputText;
const {matchLevel}=await import('data:text/javascript;base64,'+Buffer.from(js).toString('base64'));
test('wording match levels',()=>{assert.deepEqual([.2,.2277,.2999,.3,.4999,.5,.7,1].map(s=>matchLevel(s).label.split(' ')[0]),['Weak','Weak','Weak','Possible','Possible','Strong','Strong','Strong']);assert.equal(matchLevel(.29).weak,true);assert.equal(matchLevel(.3).weak,false)});
