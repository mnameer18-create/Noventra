import {readFileSync,writeFileSync} from 'node:fs';import {resolve} from 'node:path';
const root=resolve(import.meta.dirname,'../..'),r=p=>readFileSync(resolve(root,p),'utf8'),js=s=>s.replace(/<\/script/gi,'<\\/script');
const html=`<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Noventra next modules sample</title><meta name="claude:search" content="Clickable sample of a governance, risk and compliance app with made-up data. Seven modules: business continuity, technology risk, outsourcing, internal audit, ESG, Board reporting, and rules and links. Choose a role, open a record and take it through its approval steps."><style>${r('.noventra-next-build/next.css')}
${r('modules/dark.css')}</style></head><body><div id="root"></div><script>${js(r('modules/theme.js'))}</script><script>${js(r('modules/brand.js'))}</script><script>${js(r('.noventra-next-build/next.js'))}</script></body></html>`;
writeFileSync(process.argv[2],html);console.log(html.length);
