/** Turns the lines of a PDF into numbered clauses, word for word. No AI and nothing summarised. */
export type Line={text:string;page:number};
export type Clause={clause_number:string;section_title:string|null;requirement_text:string;page_start:number;page_end:number;classification:'S'|'G'|'unclassified'};
export type Parsed={/** Repeated lines taken out as headers or footers. */removed:string[];/** Lines that look like a clause number but were not used, and numbers that jump. Shown to the person who checks. */warnings:string[];clauses:Clause[];marks:boolean;method:'numbered'|'simple'|'pages'};
const NUM=/^(?:([SG])\s+)?(\d{1,3}(?:\.\d{1,3}){1,3}[A-Z]{0,2})\.?(?:\s+(.*))?$/,HEAD=/^(\d{1,3})\.?\s+([A-Z][^.;:]{2,90})$/,PART=/^(PART|APPENDIX|ANNEX|SCHEDULE|Part|Appendix|Annex|Schedule)\s+([A-Z]|\d{1,2}|[IVX]{1,5})\b[:.\s–-]*(.{0,100})$/;
const nums=(s:string)=>s.split('.').map(n=>parseInt(n,10)),suffix=(s:string)=>/[A-Z]+$/.exec(s)?.[0]||'';
/** A cross-reference at the start of a line ("9.48 which comes into effect") must not start a clause. */
export function follows(prev:string|null,cur:string,text='',marked=false,before=''){
 if(!marked&&/^([a-z,;)]|and\b|or\b)/.test(text)&&/^(which|and|or|of|above|below|to|in|is|are|shall|must|for|as|with|under|that|[,;)])/.test(text))return false;
 if(!prev)return true;const a=nums(prev),b=nums(cur);let i=0;while(i<a.length&&i<b.length&&a[i]===b[i])i++;
 if(i===a.length&&i===b.length)return suffix(cur)>suffix(prev);if(i===b.length)return false;
 const step=b[i]-(a[i]??0),sure=marked||(/^[“"'(]?[A-Z]/.test(text)&&!/\b(paragraphs?|sections?|clauses?|and|or|to|with|under|of|in)$/i.test(before));
 return step>0&&step<=(i===0?4:sure?15:3)&&b.slice(i+1).every(n=>n<=2)}
const LIST=/^(\([a-z0-9]{1,4}\)|[•●▪–-]\s)/i;
export function cleanLines(lines:Line[],pages:number,removed?:Map<string,string>):Line[]{
 const drop=(l:Line)=>{removed?.set(l.text.replace(/\d+/g,'#'),l.text.trim());return false};
 const norm=(s:string)=>s.replace(/\d+/g,'#').trim(),seen=new Map<string,Set<number>>();for(const l of lines){const k=norm(l.text);if(!seen.has(k))seen.set(k,new Set());seen.get(k)!.add(l.page)}
 const leader=(t:string)=>/([.…]\s?){4,}\s*\d{1,4}$|…\s*\d{1,4}$/.test(t),dots=new Map<number,number>();for(const l of lines)if(leader(l.text))dots.set(l.page,(dots.get(l.page)||0)+1);
 const toc=new Set([...dots].filter(([,n])=>n>=6).map(([p])=>p));for(let p=1;p<=Math.min(pages,8);p++){const on=lines.filter(l=>l.page===p);if(on.some(l=>/^(table of )?contents$/i.test(l.text.trim()))&&on.filter(l=>/\s\d{1,3}$/.test(l.text)).length>=4)toc.add(p)}
 // Headers and footers: the same line at the top or bottom of at least two pages and half of the document, also when it is short.
 const edges=new Map<string,Set<number>>(),edge=new Set<Line>();for(let p=1;p<=pages;p++){const on=lines.filter(l=>l.page===p&&l.text.trim());for(const l of new Set([...on.slice(0,2),...on.slice(-2)])){edge.add(l);const k=norm(l.text);if(!edges.has(k))edges.set(k,new Set());edges.get(k)!.add(p)}}
 const running=(l:Line)=>{if(!edge.has(l)||NUM.test(l.text.trim())||LIST.test(l.text.trim()))return false;const n=edges.get(norm(l.text))!.size;return pages>=2&&n>=Math.max(2,pages/2)};
 return lines.filter(l=>{const t=l.text.trim();if(!t||toc.has(l.page)||leader(t))return false;if(running(l))return drop(l);if(/^(page\s*)?\d{1,4}(\s*(of|\/)\s*\d{1,4})?$/i.test(t))return false;const n=seen.get(norm(t))!.size;return pages>=4&&n>=Math.max(3,pages*0.5)&&t.length<140&&!NUM.test(t)&&!LIST.test(t)?drop(l):true});
}
const ROMAN=['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'];
const order=(x:string)=>/^\d/.test(x)?+x:ROMAN.includes(x)&&x!=='I'&&x!=='V'&&x!=='X'?ROMAN.indexOf(x)+1:x==='I'?-1:x.charCodeAt(0)-64;
/** Long text is cut at the end of a line so that each part can be read and reviewed. */
function parts<T extends Clause>(c:T,max:number):T[]{if(c.requirement_text.length<=max)return [c];const out:T[]=[];const t=c.requirement_text;const span=c.page_end-c.page_start;for(let i=0;i<t.length;){let end=Math.min(t.length,i+max);if(end<t.length){const cut=Math.max(t.lastIndexOf('\n',end),t.lastIndexOf('. ',end)+1,t.lastIndexOf('; ',end)+1);if(cut>i+max/2)end=cut;else{const sp=t.lastIndexOf(' ',end);if(sp>i+max/2)end=sp}}const at=(n:number)=>c.page_start+Math.floor(span*n/t.length);out.push({...c,clause_number:c.clause_number+(out.length?', part '+(out.length+1):''),requirement_text:t.slice(i,end).trim(),page_start:at(i),page_end:end>=t.length?c.page_end:at(end)});i=end}return out.filter(x=>x.requirement_text)}
export function parseClauses(raw:Line[],pages:number):Parsed{
 const removed=new Map<string,string>(),lines=cleanLines(raw,pages,removed),capsAnnex=lines.some(l=>/^(APPENDIX|ANNEX|SCHEDULE)\s+\S{1,4}\b/.test(l.text)),firstOf=new Map<number,number>();lines.forEach((l,i)=>{if(!firstOf.has(l.page))firstOf.set(l.page,i)});
 // Every line that starts with a clause number, to see whether the numbers a jump would skip still come later.
 const numbered=lines.flatMap((l,i)=>{const m=NUM.exec(l.text.trim());return m&&(m[1]||!/^[a-z,;)]/.test(m[3]||''))?[{i,n:nums(m[2])}]:[]}),marksUsed=lines.filter(l=>NUM.exec(l.text.trim())?.[1]).length>=3;
 const less=(a:number[],b:number[])=>{for(let i=0;i<Math.max(a.length,b.length);i++){const x=a[i]??0,y=b[i]??0;if(x!==y)return x<y}return false};
 const fits=(last:string|null,cur:string,text:string,marked:boolean,before:string,at:number)=>{if(!follows(last,cur,text,marked,before))return false;if(!last)return true;
  const a=nums(last),b=nums(cur);let i=0;while(i<a.length&&i<b.length&&a[i]===b[i])i++;const step=(b[i]??0)-(a[i]??0);if(step<=1&&b.slice(i+1).every(n=>n<=1))return true;
  if(step>3&&marksUsed&&!marked)return false;return !numbered.some(x=>x.i>at&&less(a,x.n)&&less(x.n,b))};
 const run=(simple:boolean)=>{
  const out:(Clause&{mark?:string})[]=[];let section:string|null=null,last:string|null=null,annex=0,cur:(Clause&{mark?:string})|null=null,tag:string|undefined,appendix=false;
  const start=(n:string,text:string,page:number,mark?:string)=>{cur={clause_number:n,section_title:section,requirement_text:text,page_start:page,page_end:page,classification:'unclassified',mark:mark||tag};tag=undefined;out.push(cur)};
  for(let i=0;i<lines.length;i++){const l=lines[i],t=l.text.replace(/\s+/g,' ').trim(),before=(lines[i-1]?.text||'').trim();
   if(/^[SG]$/.test(t)){const next=lines[i+1]?.text.trim()||'';if(NUM.test(next)||!cur)tag=t;else{const c=cur as unknown as {mark?:string};if(!c.mark)c.mark=t}continue}
   const p=PART.exec(t);if(p&&t.length<110&&!/^(of|in|and|to|which|for|or|based|is|are|on|as)\b/.test(p[3])){
    if(/^part$/i.test(p[1])){if(!appendix&&(p[1]==='PART'||!p[3]||/^[A-Z]/.test(p[3]))){section=t;cur=null;continue}}
    else{const n=order(p[2]),next=n===annex+1||(n===-1&&annex===0)||(n===-1&&annex===8),top=i-(firstOf.get(l.page)||0)<4;
     if(next&&(out.length>0||annex>0)&&(capsAnnex?p[1]===p[1].toUpperCase():top&&!/[.,;]$/.test(t))){annex++;appendix=true;section=t;start(p[1][0]+p[1].slice(1).toLowerCase()+' '+p[2],p[3]||t,l.page);continue}}}
   if(!appendix){
    const m=simple?/^(?:([SG])\s+)?(\d{1,3})[.)]\s+(.+)$/.exec(t):NUM.exec(t);
    if(m&&!simple){const again=NUM.exec(m[3]||'');if(again&&fits(last,again[2],again[3]||'',!!(m[1]||tag),before,i)&&(!fits(last,m[2],m[3]||'',!!m[1],before,i)||(last&&nums(again[2])[0]===nums(last)[0]&&nums(m[2])[0]!==nums(last)[0]))){m[2]=again[2];m[3]=again[3]}}
    if(m&&(simple?+m[2]===(last?+last:0)+1:fits(last,m[2],m[3]||'',!!(m[1]||tag),before,i))){if(!simple&&last){const x=nums(last),y=nums(m[2]);if(x.length===y.length&&x.slice(0,-1).join()===y.slice(0,-1).join()&&y[y.length-1]-x[x.length-1]>1)warnings.push(`The numbers jump from ${last} to ${m[2]} on page ${l.page}.`)}last=m[2];start(m[2],m[3]||'',l.page,m[1]);continue}
    if(m&&!simple&&last&&/^[A-Z“]/.test(m[3]||'')&&!out.some(c=>c.clause_number===m[2])&&nums(m[2]).join()!==nums(last).join())warnings.push(`“${t.slice(0,60)}” on page ${l.page} looks like a clause but was kept inside ${last}.`);
    const h=!simple&&HEAD.exec(t);if(h&&(!last||(+h[1]>nums(last)[0]&&+h[1]<=nums(last)[0]+4))){section=h[1]+' '+h[2];cur=null;continue}}
   if(cur){const c=cur as unknown as Clause;c.requirement_text+=(c.requirement_text?(appendix||/^(\([a-z0-9]{1,4}\)|•|[ivx]+\.|-\s)/.test(t)?'\n':' '):'')+t;c.page_end=l.page}
  }
  return out.map(c=>({...c,requirement_text:c.requirement_text.trim()})).filter(c=>c.requirement_text.length>2)};
 const warnings:string[]=[];let method:Parsed['method']='numbered',list=run(false);if(list.filter(c=>/^\d/.test(c.clause_number)).length<3){const s=run(true);if(s.filter(c=>/^\d/.test(c.clause_number)).length>=3){list=s;method='simple'}else list=[]}
 if(!list.length){method='pages';for(let p=1;p<=pages;p++){const text=lines.filter(l=>l.page===p).map(l=>l.text.trim()).join(' ');let n=0;for(let i=0;i<text.length;){let end=Math.min(text.length,i+1200);if(end<text.length){const dot=text.lastIndexOf('. ',end);if(dot>i+400)end=dot+1}const part=text.slice(i,end).trim();if(part.length>2)list.push({clause_number:`Page ${p}, part ${++n}`,section_title:null,requirement_text:part,page_start:p,page_end:p,classification:'unclassified'});i=end}}}
 const marks=list.filter(c=>(c as {mark?:string}).mark).length>=3;
 return {removed:[...removed.values()].slice(0,12),method,marks,warnings:method==='numbered'?warnings:[],clauses:list.flatMap(x=>parts(x,/^(Appendix|Annex|Schedule)/.test(x.clause_number)?6000:12000)).map(({...c})=>{const k=c as Clause&{mark?:string},t=k.requirement_text;const classification=marks?(k.mark as 'S'|'G'|undefined)||'unclassified':/\b(must|shall|may not)\b/i.test(t)?'S':/\b(should|may|encouraged|recommended)\b/i.test(t)?'G':'unclassified';delete k.mark;return {...k,classification}})};
}
