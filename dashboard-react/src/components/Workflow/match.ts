/** How alike the wording of a clause and a section is. This says nothing about compliance, so people see words and never a percentage. */
export function matchLevel(score:number):{label:string;weak:boolean}{return score>=.5?{label:'Strong match',weak:false}:score>=.3?{label:'Possible match',weak:false}:{label:'Weak match',weak:true}}
