import {useEffect,useRef,useState,type KeyboardEvent} from 'react';
/** The charts of the design system Dashboard. Every bar, point and cell opens the records behind it. */
let tip:HTMLDivElement|null=null;
function showTip(title:string,rows:string[],x:number,y:number){
 if(!tip){tip=document.createElement('div');tip.className='nv-tooltip';tip.setAttribute('role','tooltip');document.body.appendChild(tip)}
 const b=document.createElement('b');b.textContent=title;tip.replaceChildren(b,...rows.map(r=>{const d=document.createElement('div');d.textContent=r;return d}));tip.style.display='block';
 const w=tip.offsetWidth,h=tip.offsetHeight;let top=y-h-12;if(top<8)top=y+18;tip.style.left=Math.min(Math.max(8,x+14),window.innerWidth-w-8)+'px';tip.style.top=top+'px'}
export function hideTip(){if(tip)tip.style.display='none'}
function hint(title:string,rows:string[],open?:()=>void){return {onMouseMove:(e:{clientX:number;clientY:number})=>showTip(title,rows,e.clientX,e.clientY),onMouseLeave:hideTip,onBlur:hideTip,
 onFocus:(e:{currentTarget:Element})=>{const r=e.currentTarget.getBoundingClientRect();showTip(title,rows,r.left+r.width/2,r.top)},onClick:open&&(()=>{hideTip();open()})}}
/** SVG shapes are not buttons, so Enter and Space are added. */
function mark(title:string,rows:string[],label:string,open:()=>void){return {...hint(title,rows,open),tabIndex:0,role:'button','aria-label':label,style:{cursor:'pointer'},onKeyDown:(e:KeyboardEvent)=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();hideTip();open()}}}}
function useWidth(start:number){const ref=useRef<HTMLDivElement>(null),[w,setW]=useState(start);useEffect(()=>{const el=ref.current;if(!el)return;const o=new ResizeObserver(()=>{if(el.clientWidth)setW(el.clientWidth)});o.observe(el);return()=>{o.disconnect();hideTip()}},[]);return [ref,w] as const}
export function Legend({items,top=12}:{items:{label:string;cls:string}[];top?:number}){return <div className="nv-legend" style={{marginTop:top}}>{items.map(l=><span key={l.label}><i className={l.cls}/>{l.label}</span>)}</div>}

export type Seg={key:string;label:string;value:number;cls:string;open:()=>void};
export function Stacked({rows,legend}:{rows:{label:string;sub?:string;segs:Seg[]}[];legend:{label:string;cls:string}[]}){return <><div className="nv-chart" style={{display:'flex',flexDirection:'column',gap:6}}>{rows.map(r=>{const t=r.segs.reduce((a,s)=>a+s.value,0);
 return <div key={r.label+r.sub} className="dash-stack"><div style={{minWidth:0}}><div className="dash-stack-label" title={r.label}>{r.label}</div>{r.sub&&<div className="text-caption nv-muted">{r.sub}</div>}</div>
  <div className="nv-stackbar">{r.segs.filter(s=>s.value>0).map(s=><button type="button" key={s.key} className={s.cls} style={{flex:s.value+' 1 0'}} aria-label={`${r.label}, ${r.sub||''}, ${s.label}: ${s.value}`} {...hint(r.label,[`${s.label}: ${s.value} (${Math.round(s.value/t*100)}%)`],s.open)}/>)}</div>
  <div className="nv-num text-caption nv-muted" style={{textAlign:'right'}}>{t}</div></div>})}</div><Legend items={legend}/></>}

export function Heat({rows,cols,value,open,label}:{rows:string[];cols:string[];value:(r:number,c:number)=>number;open:(r:number,c:number)=>void;label:string}){
 const max=Math.max(1,...rows.flatMap((_,r)=>cols.map((_,c)=>value(r,c)))),band=(v:number)=>v?Math.min(5,Math.max(1,Math.ceil(v/max*5))):0;
 return <><div className="nv-heat" role="group" aria-label={label} style={{gridTemplateColumns:`minmax(100px,1.4fr) repeat(${cols.length},minmax(44px,1fr))`}}><div/>{cols.map(c=><div key={c} className="nv-heat-h" style={{justifyContent:'center'}}>{c}</div>)}
  {rows.map((r,ri)=>[<div key={r+ri} className="nv-heat-h">{r}</div>,...cols.map((c,ci)=>{const v=value(ri,ci);return <button type="button" key={r+c+ri} className={'h'+band(v)} aria-label={`${r}, ${c}: ${v}`} {...hint(r,[`${c}: ${v} open gaps`],()=>open(ri,ci))}>{v}</button>})])}</div>
  <div className="nv-legend" style={{marginTop:10}}>Fewer <span style={{display:'inline-flex',gap:3}}>{[0,1,2,3,4,5].map(b=><i key={b} style={{width:18,height:12,borderRadius:3,margin:0,background:`var(--heat-${b})`,boxShadow:b?undefined:'inset 0 0 0 1px var(--line)'}}/>)}</span> More · numbers shown in every cell</div></>}

export function Bars({groups,height=150,label,legend}:{groups:{label:string;bars:Seg[]}[];height?:number;label:string;legend?:{label:string;cls:string}[]}){
 const [ref,W]=useWidth(320),H=height,pad=26,max=Math.max(1,...groups.flatMap(g=>g.bars.map(b=>b.value))),gw=(W-8)/groups.length,per=groups[0]?.bars.length||1,bw=Math.min(34,(gw-16)/per);
 return <><div className="nv-chart" ref={ref}><svg width="100%" height={H} viewBox={`0 0 ${W} ${H}`} role="group" aria-label={label}>{[0,1,2,3].map(i=>{const y=pad+(H-pad*2)*i/3;return <line key={i} className="nv-axis" x1="0" x2={W} y1={y} y2={y}/>})}
  {groups.map((g,gi)=>{const x0=4+gi*gw+(gw-bw*per-4*(per-1))/2;return <g key={g.label}>{g.bars.map((b,bi)=>{const h=(H-pad*2)*b.value/max,x=x0+bi*(bw+4),y=H-pad-h;return <g key={b.key}><rect className={b.cls} x={x} y={y} width={bw} height={Math.max(h,1)} rx="6" {...mark(g.label,[`${b.label}: ${b.value}`],`${g.label}, ${b.label}: ${b.value}`,b.open)}/><text x={x+bw/2} y={y-6} textAnchor="middle" className="nv-num" style={{fill:'var(--ink)',fontWeight:700}}>{b.value}</text></g>})}<text x={4+gi*gw+gw/2} y={H-6} textAnchor="middle">{g.label}</text></g>})}</svg></div>{legend&&<Legend items={legend} top={8}/>}</>}

export function Line({labels,series,label,height=170}:{labels:string[];series:{name:string;color:string;values:number[];dash?:boolean;square?:boolean;open:(i:number)=>void}[];label:string;height?:number}){
 const [ref,W]=useWidth(480),H=height,pl=28,pr=10,pt=14,pb=24,max=Math.ceil(Math.max(1,...series.flatMap(s=>s.values))/4)*4;
 const X=(i:number)=>pl+(W-pl-pr)*i/Math.max(1,labels.length-1),Y=(v:number)=>pt+(H-pt-pb)*(1-v/max),every=W<420?2:1;
 return <><div className="nv-chart" ref={ref}><svg width="100%" height={H} viewBox={`0 0 ${W} ${H}`} role="group" aria-label={label}>{[0,1,2,3,4].map(i=>{const v=max*i/4,y=Y(v);return <g key={i}><line className="nv-axis" x1={pl} x2={W-pr} y1={y} y2={y}/><text x={pl-6} y={y+4} textAnchor="end" className="nv-num">{v}</text></g>})}
  {labels.map((l,i)=>i%every===0&&<text key={l+i} x={X(i)} y={H-6} textAnchor="middle">{l.slice(0,3)}</text>)}
  {series.map(s=><g key={s.name}><path d={s.values.map((v,i)=>(i?'L':'M')+X(i).toFixed(1)+' '+Y(v).toFixed(1)).join(' ')} fill="none" style={{stroke:s.color}} strokeWidth="2.5" strokeLinejoin="round" strokeLinecap="round" strokeDasharray={s.dash?'6 5':undefined}/>
   {s.values.map((v,i)=>{const m=mark(labels[i],[`${s.name}: ${v}`],`${labels[i]}, ${s.name}: ${v}`,()=>s.open(i)),style={...m.style,fill:'var(--surface)',stroke:s.color};return s.square?<rect key={i} x={X(i)-4.5} y={Y(v)-4.5} width="9" height="9" rx="2" strokeWidth="2.5" {...m} style={style}/>:<circle key={i} cx={X(i)} cy={Y(v)} r="4.5" strokeWidth="2.5" {...m} style={style}/>})}</g>)}</svg></div>
  <div className="nv-legend" style={{marginTop:8}}>{series.map(s=><span key={s.name}><svg width="22" height="10" aria-hidden="true" style={{display:'inline-block',width:22,verticalAlign:'middle',marginRight:6}}><line x1="1" x2="21" y1="5" y2="5" style={{stroke:s.color}} strokeWidth="2.5" strokeDasharray={s.dash?'5 3':undefined}/>{s.square?<rect x="7" y="1" width="8" height="8" rx="2" style={{fill:'var(--surface)',stroke:s.color}} strokeWidth="2"/>:<circle cx="11" cy="5" r="3.5" style={{fill:'var(--surface)',stroke:s.color}} strokeWidth="2"/>}</svg>{s.name}</span>)}</div></>}

export function Donut({segs,center,label}:{segs:(Seg&{color:string})[];center:string;label:string}){const total=segs.reduce((a,s)=>a+s.value,0),size=150,r=size/2-12,c=2*Math.PI*r;let off=0;
 return <div className="nv-chart" style={{display:'flex',gap:20,alignItems:'center',flexWrap:'wrap'}}><svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} role="group" aria-label={label} style={{width:size,flex:'none'}}><circle cx={size/2} cy={size/2} r={r} fill="none" strokeWidth="22" style={{stroke:'var(--neutral-soft)'}}/>
  {segs.filter(s=>s.value>0).map(s=>{const len=s.value/total*c,gap=len>4&&len<c?3:0,at=off;off+=len;const m=mark(s.label,[`${s.value} of ${total} ${center}`],`${s.label}: ${s.value}`,s.open);return <circle key={s.key} cx={size/2} cy={size/2} r={r} fill="none" strokeWidth="22" strokeDasharray={`${Math.max(0,len-gap)} ${c}`} strokeDashoffset={-at} transform={`rotate(-90 ${size/2} ${size/2})`} {...m} style={{...m.style,stroke:s.color}}/>})}
  <text x="50%" y="48%" textAnchor="middle" className="nv-num" style={{fontSize:28,fontWeight:700,fill:'var(--ink)'}}>{total}</text><text x="50%" y="62%" textAnchor="middle" style={{fontSize:12,fill:'var(--ink-secondary)'}}>{center}</text></svg>
  <div className="nv-legend" style={{flexDirection:'column',alignItems:'flex-start',gap:8,fontSize:13,color:'var(--ink)'}}>{segs.map(s=><span key={s.key}><i className={s.cls}/>{s.label} <b className="nv-num">{s.value}</b></span>)}</div></div>}
