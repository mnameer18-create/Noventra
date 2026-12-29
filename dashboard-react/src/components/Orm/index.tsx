import {useCallback,useState} from 'react';
import type {PageContext} from '../Workflow/lib';
import {ROLES,seed,type Db,type Role} from './store';
import type {Api} from './parts';
import Overview,{todos} from './Overview';
import Events from './Events';
import Kris from './Kris';
import Bnm from './Bnm';
import Rcsa from './Rcsa';
import Projects from './Projects';
import Business from './Business';
import OrmIssues from './OrmIssues';
export const ORM_PAGES=[{page:'orm',label:'Overview',icon:'home'},{page:'events',label:'Loss events',icon:'bolt'},{page:'kri',label:'KRIs',icon:'reports'},{page:'bnm',label:'BNM reports',icon:'upload'},{page:'rcsa',label:'RCSA',icon:'shield'},{page:'projects',label:'Projects',icon:'grid'},{page:'bra',label:'Business risk',icon:'library'},{page:'issues',label:'Issues',icon:'alert'}];
/** Operational Risk screens on made-up records. The database replaces `useOrmSample` later; the screens stay. */
export function useOrmSample(){
 const [db,setDb]=useState<Db>(seed),[at,setAt]=useState({page:'orm',id:'',n:0});
 const change=useCallback((f:(d:Db)=>Db)=>setDb(f),[]),go=useCallback((page:string,id='')=>{setAt(a=>({page,id,n:a.n+1}));window.scrollTo({top:0})},[]);
 return {db,change,go,at,reset:()=>setDb(seed())};
}
export function OrmPage({api,at}:{api:Api;at:{page:string;n:number}}){const P=({orm:Overview,events:Events,kri:Kris,bnm:Bnm,rcsa:Rcsa,projects:Projects,bra:Business,issues:OrmIssues} as Record<string,(p:{api:Api})=>React.ReactNode>)[at.page]||Overview;return <P key={at.page+at.n+api.role} api={api}/>}
export {ROLES,todos};export type {Role,Api,PageContext};
