import {useCallback,useMemo,useState} from 'react';
import {Gate,setFocus,takeFocus,useLoad,useToast,type PageContext} from '../Workflow/lib';
import {ROLES,fromServer,roleOf,seed,type Db,type Role,type Workspace} from './store';
import type {Api,Reply} from './parts';
import './orm.css';
import Overview,{todos} from './Overview';
import Events from './Events';
import Kris from './Kris';
import Bnm from './Bnm';
import Rcsa from './Rcsa';
import Projects from './Projects';
import Business from './Business';
import OrmIssues from './OrmIssues';
/** Operational Risk screens on made-up records. The database replaces `useOrmSample` later; the screens stay. */
export function useOrmSample(){
 const [db,setDb]=useState<Db>(seed),[at,setAt]=useState({page:'orm',id:'',n:0});
 const change=useCallback(async(f:(d:Db)=>Db)=>{setDb(f);return null},[]),go=useCallback((page:string,id='')=>{setAt(a=>({page,id,n:a.n+1}));window.scrollTo({top:0})},[]);
 return {db,change,go,at,reset:()=>setDb(seed())};
}
export function OrmPage({api,at}:{api:Api;at:{page:string;n:number}}){const P=({orm:Overview,events:Events,kri:Kris,bnm:Bnm,rcsa:Rcsa,projects:Projects,bra:Business,issues:OrmIssues} as Record<string,(p:{api:Api})=>React.ReactNode>)[at.page]||Overview;return <P key={at.page+at.n+api.role} api={api}/>}
/** The real pages: one read feeds all of them, and every action is a database call that checks the person again. */
export function OrmLive({ctx,page}:{ctx:PageContext;page:string}){
 const load=useLoad<Workspace>(ctx,'get_orm_workspace_v1'),toast=useToast(),[at,setAt]=useState(()=>({page,id:takeFocus(),n:0})),db=useMemo(()=>load.data&&fromServer(load.data),[load.data]);
 if(at.page!==page)setAt(a=>({page,id:takeFocus(),n:a.n+1}));
 const api:Api|null=load.data&&db&&{db,role:roleOf(load.data.role),who:load.data.me,ctx,focus:at.id,say:toast.show,
  change:async(_,[name,args])=>{const p=args.p as Record<string,unknown>|undefined;const r=await ctx.call<Reply>(name,p?{...args,p:JSON.parse(JSON.stringify(p))}:args);await load.reload();return r},
  go:(to,id='')=>{if(to===at.page){setAt(a=>({page:to,id,n:a.n+1}));window.scrollTo({top:0})}else{setFocus(id);ctx.go(to)}}};
 return <><Gate load={load} title="Operational risk">{api&&<OrmPage api={api} at={at}/>}</Gate>{toast.node}</>}
export {ORM_PAGES} from './pages';export {ROLES,todos};export type {Role,Api,PageContext};
