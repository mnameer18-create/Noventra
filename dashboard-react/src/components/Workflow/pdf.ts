import type {Line} from './clauses';
type Item={str:string;transform:number[];width:number};
/** Reads the text of a PDF in the browser. The file itself is not sent anywhere by this step. */
export async function readPdf(file:File,progress?:(p:number,n:number)=>void):Promise<{pages:number;lines:Line[];title:string;sha256:string;emptyPages:number}>{
 const data=await file.arrayBuffer();const sha256=[...new Uint8Array(await crypto.subtle.digest('SHA-256',data))].map(b=>b.toString(16).padStart(2,'0')).join('');
 const base=new URL('modules/vendor/pdfjs/',document.baseURI).href;const lib=await import(/* @vite-ignore */ base+'pdf.min.mjs');lib.GlobalWorkerOptions.workerSrc=base+'pdf.worker.min.mjs';
 let doc;try{doc=await lib.getDocument({data:new Uint8Array(data.slice(0)),isEvalSupported:false,enableXfa:false}).promise}catch(e){throw new Error((e as {name?:string}).name==='PasswordException'?'This PDF is locked with a password. Upload an unlocked copy.':'This file could not be read as a PDF.')}
 if(doc.numPages>600)throw new Error('This PDF has more than 600 pages. Please split it first.');
 const lines:Line[]=[];let emptyPages=0;
 for(let p=1;p<=doc.numPages;p++){progress?.(p,doc.numPages);const page=await doc.getPage(p),content=await page.getTextContent();const rows:{y:number;items:Item[]}[]=[];
  for(const it of content.items as Item[]){if(!it.str?.trim())continue;const y=it.transform[5];let r=rows.find(x=>Math.abs(x.y-y)<3);if(!r){r={y,items:[]};rows.push(r)}r.items.push(it)}
  if(!rows.length)emptyPages++;
  rows.sort((a,b)=>b.y-a.y);for(const r of rows){r.items.sort((a,b)=>a.transform[4]-b.transform[4]);let text='',end:number|null=null;for(const it of r.items){const gap=end==null?0:it.transform[4]-end;text+=(end!=null&&gap>1&&!text.endsWith(' ')&&!it.str.startsWith(' ')?' ':'')+it.str;end=it.transform[4]+it.width}lines.push({text:text.replace(/\s+/g,' ').trim(),page:p})}page.cleanup()}
 const meta=await doc.getMetadata().catch(()=>null);const title=String((meta?.info as {Title?:string})?.Title||'').trim();const pages=doc.numPages;await doc.destroy();
 return {pages,lines,title:/^(microsoft word|untitled)/i.test(title)?'':title,sha256,emptyPages};
}
