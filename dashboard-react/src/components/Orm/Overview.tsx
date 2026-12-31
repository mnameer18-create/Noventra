import {PageHead,StatusPill,day,plural,today} from '../Workflow/lib';
import {Icon} from '../Shared';
import {Bars,Donut,Legend} from '../Dashboard/charts';
import {APPETITE,MY_UNIT,RM,canSee,colour,eventDone,netOf,periods,threeAmbers,type Role} from './store';
import {daysBetween} from './deadlines';
import {BandPill,KriPill,Matrix,left,urgency,type Api} from './parts';
import {bnmItems} from './Bnm';
import {mine as myEvent} from './Events';
import {kriHolder} from './Kris';
import {riskHolder} from './Rcsa';
import {projectHolder} from './Projects';
import {braHolder} from './Business';
import {issueHolder} from './OrmIssues';
type Todo={page:string;id:string;title:string;what:string;due?:string|null};
export function todos(api:Api):Todo[]{const {db,role}=api,see=(bu:string)=>canSee(role,bu),me=(r:Role|null)=>r===role;return [
 ...db.events.filter(e=>see(e.bu)&&myEvent(e,role)).map(e=>({page:role==='re'||role==='so'?'bnm':'events',id:e.id,title:e.ref+' · '+e.title,what:'Loss event'})),
 ...(role==='re'||role==='so'?bnmItems(db).filter(i=>i.kind==='kri'&&i.stage===role).map(i=>({page:'bnm',id:i.id,title:i.title,what:'KRI report',due:i.due})):[]),
 ...(db.issueTasks?.map(t=>({page:'issues',id:t.id,title:t.title,what:'Control Issue: '+t.what.replace(/^./,c=>c.toLowerCase()),due:t.due}))||db.issues.filter(i=>see(i.bu)&&me(issueHolder(i))).map(i=>({page:'issues',id:i.id,title:i.ref+' · '+i.title,what:'Control Issue',due:i.due}))),
 ...db.kris.filter(k=>see(k.bu)&&me(kriHolder(k))).map(k=>({page:'kri',id:k.id,title:k.no+' · '+k.name,what:'KRI figure'})),
 ...db.risks.filter(r=>see(r.bu)&&me(riskHolder(r))).map(r=>({page:'rcsa',id:r.id,title:r.ref+' · '+r.title,what:'RCSA'})),
 ...db.projects.filter(p=>see(p.bu)&&me(projectHolder(p))).map(p=>({page:'projects',id:p.id,title:p.ref+' · '+p.title,what:'Project risk',due:p.live?null:p.golive})),
 ...db.bras.filter(b=>see(b.bu)&&me(braHolder(b))).map(b=>({page:'bra',id:b.id,title:b.ref+' · '+b.title,what:'Business risk'}))]}
export default function Overview({api}:{api:Api}){
 const {db,role}=api,own=role==='bu'||role==='hod',ev=db.events.filter(e=>canSee(role,e.bu)),ks=db.kris.filter(k=>canSee(role,k.bu)&&k.status!=='setup'),rs=db.risks.filter(r=>canSee(role,r.bu)),bnm=bnmItems(db).filter(i=>i.stage!=='submitted'&&(!own||i.kind==='kri'||i.e?.bu===MY_UNIT)),mine=todos(api);
 const soon=bnm.filter(i=>i.due&&daysBetween(today(),i.due)<=3),red=ks.filter(k=>colour(k)==='red'),over=rs.filter(r=>r.rl*r.ri>APPETITE),n=soon.length+red.length+over.length;
 const months=periods('monthly',5),inMonth=(d:string,i:number)=>{const x=new Date(today()+'T12:00:00Z');return new Date(Date.UTC(x.getUTCFullYear(),x.getUTCMonth()-(4-i),1)).toISOString().slice(0,7)===d.slice(0,7)};
 const sum=(i:number,f:(e:typeof ev[number])=>number)=>Math.round(ev.filter(e=>e.cls==='actual'&&inMonth(e.detected,i)).reduce((a,e)=>a+f(e),0)/1000);
 const kc=(c:string)=>ks.filter(k=>colour(k)===c).length,go=api.go,gross=ev.reduce((a,e)=>a+e.gross,0),net=ev.reduce((a,e)=>a+netOf(e),0);
 return <div className="nv-wf nv-dash"><PageHead eyebrow={'Operational risk · as of '+day(today())} title="Operational risk" text={own?'Events, indicators and risks of '+MY_UNIT+'.':'Events, indicators and risks across the company. Choose any figure to open the records behind it.'}/>
  <div className="nv-row"><button type="button" className="nv-btn" onClick={()=>go('events','new')}><Icon name="bolt"/>Report an event</button></div>
  <section className="nv-glass dash-hero"><div><h2 className="text-headline">Needs attention</h2><div className="text-display orm-hero-n">{n?plural(n,'item')+' need'+(n===1?'s':'')+' attention':'Nothing urgent today'}</div><div className="nv-row"><button type="button" className="nv-chip" onClick={()=>go('bnm')}>{soon.length} BNM due in 3 days</button><button type="button" className="nv-chip" onClick={()=>go('kri')}>{red.length} red KRI{red.length===1?'':'s'}</button><button type="button" className="nv-chip" onClick={()=>go('rcsa')}>{over.length} above appetite</button></div></div></section>
  <div className="dash-grid orm-grid">
   <section className="nv-glass dash-w" style={{gridColumn:'span 7'}}><div className="nv-card-head"><h2 className="text-headline">Next BNM deadlines</h2><button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>go('bnm')}>All reports</button></div><ol className="orm-line">{bnm.slice(0,5).map(i=><li key={i.id}><button type="button" onClick={()=>go('bnm',i.id)}><span className="orm-date"><b className="nv-num">{i.due?day(i.due).split(' ')[0]:'—'}</b><span>{i.due?day(i.due).split(' ')[1]:'No date'}</span></span><span className="orm-link-t"><b>{i.title}</b><span className="text-caption nv-muted">{i.kind==='kri'?'KRI report':i.sub}</span></span><StatusPill label={i.due?left(i.due):'Clock not started'} tone={urgency(i.due)}/></button></li>)}</ol></section>
   <section className="nv-glass dash-w" style={{gridColumn:'span 5'}}><div className="nv-card-head"><h2 className="text-headline">Waiting for me</h2><span className="text-caption nv-muted">{plural(mine.length,'item')}</span></div>{mine.length?<ul className="orm-line">{mine.slice(0,5).map(t=><li key={t.page+t.id}><button type="button" onClick={()=>go(t.page,t.id)}><span className="orm-link-t"><b>{t.title}</b><span className="text-caption nv-muted">{t.what}{t.due?' · due '+day(t.due):''}</span></span><Icon name="chevron" size={18}/></button></li>)}</ul>:<p className="text-callout nv-muted">Nothing is waiting for you.</p>}</section>
   <section className="nv-glass dash-w" style={{gridColumn:'span 7'}}><div className="nv-card-head"><h2 className="text-headline">Losses, RM thousand</h2><span className="text-caption nv-muted">By month detected</span></div><Bars height={270} label="Losses by month" legend={[{label:'Gross loss',cls:'nv-fill-muted'},{label:'Net loss',cls:'nv-fill-non'}]} groups={months.map((m,i)=>({label:m,bars:[{key:'g',label:'Gross, RM thousand',value:sum(i,e=>e.gross),cls:'nv-fill-muted',open:()=>go('events')},{key:'n',label:'Net, RM thousand',value:sum(i,netOf),cls:'nv-fill-non',open:()=>go('events')}]}))}/><p className="text-callout">{RM(gross)} gross, {RM(net)} after recoveries. {plural(ev.filter(e=>!eventDone(e)).length,'event')} still open.</p></section>
   <section className="nv-glass dash-w" style={{gridColumn:'span 5'}}><h2 className="text-headline orm-h">Key risk indicators</h2><Donut center="indicators" label="KRI results" segs={[['red','Red','--danger'],['amber','Amber','--warning'],['green','Green','--success'],['none','No result yet','--control-border']].map(([k,l,c])=>({key:k,label:l,value:kc(k),cls:'orm-k-'+k,color:`var(${c})`,open:()=>go('kri')}))}/><ul className="orm-line">{red.slice(0,3).map(k=><li key={k.id}><button type="button" onClick={()=>go('kri',k.id)}><span className="orm-link-t"><b>{k.name}</b><span className="text-caption nv-muted">{k.value}{k.unit}{threeAmbers(k)?', amber three times in a row':', limit '+k.red+k.unit}</span></span><KriPill k={k}/></button></li>)}</ul></section>
   <section className="nv-glass dash-w" style={{gridColumn:'span 7'}}><div className="nv-card-head"><h2 className="text-headline">Risks today</h2><button type="button" className="nv-btn nv-btn--ghost nv-btn--sm" onClick={()=>go('rcsa')}>Open RCSA</button></div><Matrix label="Risks today by likelihood and impact" count={(l,i)=>rs.filter(r=>r.rl===l&&r.ri===i).length} pick={()=>go('rcsa')}/></section>
   <section className="nv-glass dash-w" style={{gridColumn:'span 5'}}><h2 className="text-headline orm-h">Highest risks</h2><ul className="orm-line">{[...rs].sort((a,b)=>b.rl*b.ri-a.rl*a.ri).slice(0,5).map(r=><li key={r.id}><button type="button" onClick={()=>go('rcsa',r.id)}><span className="orm-link-t"><b>{r.title}</b><span className="text-caption nv-muted">{r.bu}</span></span><BandPill l={r.rl} i={r.ri}/></button></li>)}</ul></section>
  </div></div>;
}
export {Legend};
