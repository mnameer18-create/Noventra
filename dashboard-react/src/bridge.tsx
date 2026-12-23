import React from 'react';
import {createRoot,type Root} from 'react-dom/client';
import Dashboard from './components/Dashboard';
import RegulatoryLibrary, {type RegulatoryWorkspace} from './components/RegulatoryLibrary';
import GapAssessment, {type GapWorkspace} from './components/GapAssessment';
import {AppBar,Dock,type FrameProps} from './components/Frame';
import './dashboard.css';
import type {DashboardProps} from './types';

// A single self-contained browser bundle. React takes over the Dashboard,
// app bar and dock. Legacy pages continue to mount into #view until their PRs.
let root:Root|null=null,element:HTMLElement|null=null;
let headerRoot:Root|null=null,headerElement:HTMLElement|null=null;
let dockRoot:Root|null=null,dockElement:HTMLElement|null=null;
export function mount(node:HTMLElement,props:DashboardProps):void {
 if(element!==node){root?.unmount();root=createRoot(node);element=node}
 root!.render(<React.StrictMode><Dashboard {...props}/></React.StrictMode>);
}
export function unmount():void {root?.unmount();root=null;element=null}
export function mountFrame(header:HTMLElement,dock:HTMLElement,props:FrameProps):void{
 if(headerElement!==header){headerRoot?.unmount();headerRoot=createRoot(header);headerElement=header}
 if(dockElement!==dock){dockRoot?.unmount();dockRoot=createRoot(dock);dockElement=dock}
 headerRoot!.render(<React.StrictMode><AppBar props={props}/></React.StrictMode>);
 dockRoot!.render(<React.StrictMode><Dock props={props}/></React.StrictMode>);
}
export function unmountFrame():void{headerRoot?.unmount();dockRoot?.unmount();headerRoot=null;dockRoot=null;headerElement=null;dockElement=null}

export type LibraryBridgeProps={
 workspace:RegulatoryWorkspace;error?:string;permissions:string[];
 onSelect:(id:string)=>Promise<void>;onReview:(p:{p_clause_id:string;p_review_status:string;p_applicability_status:string;p_classification:string;p_rationale:string|null})=>Promise<void>;
 onUpload:()=>void;onRetry:()=>Promise<void>;
};
export type GapBridgeProps={
 workspace:GapWorkspace;error?:string;permissions:string[];
 onSelect:(id:string)=>Promise<void>;onDecision:(p:{p_finding_id:string;p_outcome:string;p_rationale:string|null})=>Promise<void>;
 onCreate:(p:{p_finding_id:string;p_business_unit_id:string;p_action_title:string;p_action_description:string;p_due_date:string;p_priority:string})=>Promise<void>;
 onInternalUpload:()=>void;onRetry:()=>Promise<void>;
};
export function mountLibrary(node:HTMLElement,props:LibraryBridgeProps):void{
 if(element!==node){root?.unmount();root=createRoot(node);element=node}
 root!.render(<React.StrictMode><RegulatoryLibrary {...props}/></React.StrictMode>);
}
export function mountGap(node:HTMLElement,props:GapBridgeProps):void{
 if(element!==node){root?.unmount();root=createRoot(node);element=node}
 root!.render(<React.StrictMode><GapAssessment {...props}/></React.StrictMode>);
}
