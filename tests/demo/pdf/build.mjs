// Writes demo-evidence/<file id>.pdf for the made-up company. Needs pdf-lib 1.17.1 and rows.json (result of rows.sql as one JSON list).
import * as L from 'pdf-lib'; import fs from 'node:fs'; import { make } from './gen.mjs';
const out = new URL('../../../demo-evidence/', import.meta.url); fs.rmSync(out, { recursive: true, force: true }); fs.mkdirSync(out);
const rows = JSON.parse(fs.readFileSync(process.argv[2])), size = [];
for (const r of rows) { const b = await make(L, r); fs.writeFileSync(new URL(r.id + '.pdf', out), b); size.push([r.id, b.length]); }
console.log(JSON.stringify(size));
