/** BNM ORR deadlines for loss events: ORR policy document (30 Jan 2026), Table 2 and Table 3. The earliest date applies (16.9, 16.11). */
export type Kind='cyber'|'downtime'|'robbery'|'breach'|'shariah'|'payment_fraud'|'other_fraud'|'other';
export type Cls='actual'|'potential'|'near_miss';
export const KINDS:{value:Kind;label:string;help:string}[]=[
 {value:'payment_fraud',label:'Payment fraud',help:'Card, e-wallet, transfer or cash withdrawal fraud'},
 {value:'other_fraud',label:'Other fraud',help:'Staff fraud, forgery, false applications'},
 {value:'cyber',label:'Cyber incident',help:'Hacking, malware, denial of service'},
 {value:'downtime',label:'Critical system down',help:'Business disruption or system failure'},
 {value:'breach',label:'Customer information breach',help:'Customer data lost, sent or seen by the wrong person'},
 {value:'robbery',label:'Robbery',help:'Self-service terminal, or RM 200,000 and above'},
 {value:'shariah',label:'Shariah non-compliance',help:'Possible breach of a Shariah requirement'},
 {value:'other',label:'Other loss or error',help:'Processing errors, penalties, damage'}];
export const CLASSES:{value:Cls;label:string;help:string}[]=[{value:'actual',label:'Actual',help:'It happened'},{value:'potential',label:'Potential',help:'A loss is likely, not yet certain'},{value:'near_miss',label:'Near miss',help:'It was stopped in time'}];
let DAYS:string[]|null=null;export const setHolidays=(d:string[])=>{DAYS=d};
const HOLIDAYS=['12-25','01-01','05-01','08-31','09-16']; // Fixed national dates only in the sample. The client's own calendar replaces this list.
const at=(d:string)=>new Date(d+'T12:00:00Z'),iso=(d:Date)=>d.toISOString().slice(0,10);
export function addDays(d:string,n:number){const x=at(d);x.setUTCDate(x.getUTCDate()+n);return iso(x)}
export function addWorkingDays(d:string,n:number){const x=at(d);while(n>0){x.setUTCDate(x.getUTCDate()+1);if(x.getUTCDay()%6&&!(DAYS?DAYS.includes(iso(x)):HOLIDAYS.includes(iso(x).slice(5))))n--}return iso(x)}
export function daysBetween(a:string,b:string){return Math.round((at(b).getTime()-at(a).getTime())/864e5)}
export function next15(d:string){const x=at(d);return iso(new Date(Date.UTC(x.getUTCFullYear(),x.getUTCMonth()+1,15,12)))}
export type Rule={why:string;rule:string;date:string|null;ref:string;wait?:string};
export type EventFacts={kind:Kind;cls:Cls;detected:string;confirmed?:string|null;tabled?:string|null;loss:number;impact:string;newMo?:boolean};
export function rulesFor(e:EventFacts):Rule[]{
 const r:Rule[]=[],c=e.confirmed||null,wait=c?undefined:'Starts when Risk confirms the event';
 if(e.kind==='cyber'||e.kind==='downtime'){if(e.cls==='actual'||(e.kind==='cyber'&&e.cls==='near_miss'))r.push({why:e.kind==='cyber'?'Cyber incident':'Critical system failure',rule:'14 days after confirmation',date:c&&addDays(c,14),ref:'Table 3',wait})}
 else if(e.kind==='robbery'&&e.cls!=='potential')r.push({why:'Robbery',rule:'1 working day after confirmation',date:c&&addWorkingDays(c,1),ref:'Table 3',wait});
 else if(e.kind==='breach'&&e.cls==='actual')r.push({why:'Customer information breach',rule:'1 working day after the investigation goes to the Board',date:e.tabled?addWorkingDays(e.tabled,1):null,ref:'Table 3',wait:e.tabled?undefined:'Starts when the investigation is tabled to the Board'});
 else if(e.kind==='shariah')r.push({why:'Shariah matter detected',rule:'1 working day after confirmation',date:c&&addWorkingDays(c,1),ref:'Table 3',wait});
 else if(e.kind==='payment_fraud'&&e.cls!=='potential')r.push({why:'Payment fraud',rule:'15th of the month after detection',date:next15(e.detected),ref:'Table 3'});
 else if(e.kind==='other_fraud')r.push({why:'Fraud, not payment related',rule:'15th of the month after detection',date:next15(e.detected),ref:'Table 3'});
 else if(e.kind==='other'&&e.cls==='actual'&&(e.loss>0||e.impact==='medium'||e.impact==='high'))r.push({why:e.loss>0?'Other actual loss':'No money lost, but the impact is medium or high',rule:'15th of the month after detection',date:next15(e.detected),ref:'Table 3'});
 if(e.impact==='high'&&e.cls==='actual')r.push({why:'High reputational impact',rule:'1 working day after confirmation',date:c&&addWorkingDays(c,1),ref:'Table 2',wait});
 if(e.loss>=1e6&&e.cls!=='near_miss')r.push({why:'Loss of RM 1 million or more',rule:'2 working days after confirmation',date:c&&addWorkingDays(c,2),ref:'Table 2',wait});
 if(e.newMo)r.push({why:'New modus operandi, not seen in 3 years',rule:'2 working days after confirmation',date:c&&addWorkingDays(c,2),ref:'Table 2',wait});
 return r.sort((a,b)=>(a.date||'9999').localeCompare(b.date||'9999'));
}
