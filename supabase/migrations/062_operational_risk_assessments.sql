-- 062 — Operational Risk, second part: RCSA, project risk, business risk (DEC-052, DEC-054), and get_orm_workspace_v1, the one read for every ORM page.
begin;

create or replace function public.orm_pair(p jsonb, p_what text) returns int[] language plpgsql immutable set search_path to '' as $$
declare a int; b int;
begin
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p)<>2 or p->>0 !~ '^[1-5]$' or p->>1 !~ '^[1-5]$' then raise exception 'Choose %', p_what; end if;
  a := (p->>0)::int; b := (p->>1)::int; return array[a,b]; end $$;
create or replace function public.orm_inherent(r jsonb) returns int[] language sql immutable set search_path to '' as $$ select array[(r->>'l')::int,(select max(value::int) from jsonb_each_text(r->'im'))] $$;
-- Today stays at the rating before controls until a tested control supports a lower one.
create or replace function public.orm_now(r jsonb) returns int[] language sql immutable set search_path to '' as $$ select case when jsonb_typeof(r->'res')='array' then array[(r->'res'->>0)::int,(r->'res'->>1)::int] else public.orm_inherent(r) end $$;
create or replace function public.orm_pts(a int[]) returns int language sql immutable set search_path to '' as $$ select a[1]*a[2] $$;
create or replace function public.orm_proven(c jsonb) returns boolean language sql immutable set search_path to '' as $$ select coalesce(c->>'status','built')<>'planned' and c->>'design' in ('effective','partial') and c->>'works' in ('effective','partial') $$;

-- One full risk: cause, event, result, likelihood, impact by kind. A lower rating today is never accepted from the form.
create or replace function public.orm_clean_risk(p jsonb, p_limit int) returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v jsonb; t int[]; i int[]; k text; x text; v_due date; v_treat jsonb;
begin
  if coalesce(p->>'l','') !~ '^[1-5]$' or jsonb_typeof(p->'im') is distinct from 'object' or p->'im'='{}'::jsonb then raise exception 'Choose a likelihood and at least one impact'; end if;
  for k,x in select * from jsonb_each_text(p->'im') loop if k not in ('fin','svc','cus','reg','rep','saf') or x !~ '^[1-5]$' then raise exception 'An impact is not valid'; end if; end loop;
  i := public.orm_inherent(p); t := public.orm_pair(p->'tgt','a target');
  if public.orm_pts(t)>public.orm_pts(i) then raise exception 'The target cannot be higher than the rating before controls'; end if;
  if jsonb_typeof(p->'treat')='object' then
    v_due := public.orm_date(p->'treat','due'); if coalesce(p->'treat'->>'how','') not in ('reduce','avoid','share','accept') or v_due is null then raise exception 'Add what you will do and a date'; end if;
    if p->'treat'->>'how'='accept' and v_due>public.malaysia_today()+365 then raise exception 'A risk can be accepted for one year at most'; end if;
    v_treat := jsonb_build_object('how',p->'treat'->>'how','action',public.orm_text(p->'treat','action','The action',1000),'due',v_due);
  end if;
  if public.orm_pts(i)>p_limit and v_treat is null then raise exception 'This is above the limit. Add what you will do and a date'; end if;
  v := jsonb_build_object('event',public.orm_text(p,'event','What could happen',300),'cause',public.orm_text(p,'cause','The cause',1000),'effect',public.orm_text(p,'effect','What it leads to',1000),'owner',public.orm_text(p,'owner','The owner',200),
    'l',(p->>'l')::int,'im',(select jsonb_object_agg(e.key,e.value::int) from jsonb_each_text(p->'im') e),'tgt',to_jsonb(t),'reason',public.orm_text(p,'reason','The reason for the rating'),'sure',case when p->>'sure' in ('low','medium','high') then p->>'sure' else 'medium' end);
  return v || jsonb_strip_nulls(jsonb_build_object('loss',nullif(public.orm_number(p,'loss','The possible loss'),0),'treat',v_treat));
end $$;
create or replace function public.orm_clean_test(p jsonb, p_untested boolean) returns jsonb language plpgsql stable security definer set search_path to '' as $$
begin
  if coalesce(p->>'design','') not in ('effective','partial','ineffective') or not (coalesce(p->>'works','') in ('effective','partial','ineffective') or (p_untested and p->>'works'='untested')) then raise exception 'Choose a result for the design and for the working'; end if;
  if p->>'works'='untested' then return jsonb_build_object('design',p->>'design','works','untested','tested',null); end if;
  perform public.require_date(public.orm_date(p,'tested'),public.malaysia_today()-365,public.malaysia_today(),'The test date');
  return jsonb_build_object('design',p->>'design','works',p->>'works','tested',p->>'tested');
end $$;

-- 1. RCSA ------------------------------------------------------------------------------------------------
create or replace function public.orm_risk_v1(p_id uuid, p_action text, p jsonb default '{}') returns jsonb language plpgsql security definer set search_path to '' as $$
declare r public.orm_risks%rowtype; c public.orm_risk_controls%rowtype; v_note text := public.clean_text(p->>'comment'); i int[]; n int[]; v_ap int := (select appetite from public.orm_settings); v_failed boolean; v_treat text; v_due date; v_good boolean; v_bu uuid; v_count int; v_q date := public.orm_period_start('quarterly',public.malaysia_today()); v_next text; v_from date;
begin
  perform public.require_app_permission('page:orm');
  if p_action='quarter' then   -- Risk opens the new quarter: every published risk goes back to its owner, ratings carried forward
    perform public.orm_need('risk_officer');
    for r in select * from public.orm_risks where status='published' and period<v_q for update loop
      update public.orm_risks set status='draft',period=v_q,updated_at=now() where id=r.id; perform public.workflow_log('orm_risk',r.id,'quarter','opened',null,jsonb_build_object('period',v_q)); v_count := coalesce(v_count,0)+1; end loop;
    if v_count is null then raise exception 'Every published risk is already in this quarter'; end if;
    return jsonb_build_object('ok',true,'count',v_count);
  end if;
  if p_id is not null then select * into r from public.orm_risks where id=p_id for update; if not found then raise exception 'Risk not found'; end if; perform public.orm_need_unit(r.business_unit_id); end if;
  if p_action='rate' then
    perform public.orm_need('bu_maker'); v_bu := public.current_app_bu(); if r.id is not null and r.status<>'draft' then raise exception 'This risk is not waiting for the BU owner'; end if;
    i := public.orm_pair(p->'inh','a rating before controls'); n := public.orm_pair(p->'res','a rating for today');
    if public.orm_pts(n)>public.orm_pts(i) then raise exception 'Today''s rating cannot be higher than the rating before controls'; end if;
    v_treat := public.orm_text(p,'treat',null,1000); v_due := public.orm_date(p,'due');
    if public.orm_pts(n)>v_ap and (v_treat is null or v_due is null) then raise exception 'This is above the appetite. Add an action and a date'; end if;
    if r.id is null then
      insert into public.orm_risks(business_unit_id,process,title,cause,effect,il,ii,rl,ri,tl,ti,treat,due,status,period,created_by)
      values (v_bu,public.orm_text(p,'process','The process',200),public.orm_text(p,'title','The risk',300),public.orm_text(p,'cause','The cause',1000),public.orm_text(p,'effect',null,1000),i[1],i[2],n[1],n[2],n[1],n[2],v_treat,v_due,'hod',v_q,auth.uid()) returning * into r;
      if public.clean_text(p->>'control') is not null then insert into public.orm_risk_controls(risk_id,name) values (r.id,public.orm_text(p,'control',null,300)); end if;
    else
      perform public.require_comment(v_note,'rate this risk');
      select bool_or(public.orm_control_result(x)->>'test'='failed') into v_failed from public.orm_risk_controls x where x.risk_id=r.id;
      if public.orm_pts(n)<r.rl*r.ri then
        if v_failed then raise exception 'A control failed, so today''s rating cannot go down'; end if;
        if r.good_quarters<3 then raise exception 'The rating can go down only after three good quarters in a row'; end if; end if;
      update public.orm_risks set il=i[1],ii=i[2],rl=n[1],ri=n[2],tl=least(tl,n[1]),ti=least(ti,n[2]),treat=v_treat,due=v_due,status='hod',updated_at=now() where id=r.id;
    end if;
    perform public.workflow_log('orm_risk',r.id,'bu','submitted',v_note,jsonb_build_object('before',i,'today',n)); return jsonb_build_object('ok',true,'id',r.id);
  end if;
  if r.id is null then raise exception 'Risk not found'; end if;
  if p_action='control' then
    perform public.orm_need('bu_maker'); if r.status<>'draft' then raise exception 'Controls can be added while the BU owner has this risk'; end if;
    if exists (select 1 from public.orm_risk_controls x where x.risk_id=r.id and lower(x.name)=lower(public.clean_text(p->>'name'))) then raise exception 'This control is already listed'; end if;
    insert into public.orm_risk_controls(risk_id,name) values (r.id,public.orm_text(p,'name','The control',300)); perform public.workflow_log('orm_risk',r.id,'bu','control_added',p->>'name'); return jsonb_build_object('ok',true);
  elsif p_action in ('test','link') then
    perform public.orm_need('risk_officer'); select * into c from public.orm_risk_controls where id=nullif(p->>'control','')::uuid and risk_id=r.id for update; if not found then raise exception 'Control not found'; end if;
    if p_action='link' then
      if not exists (select 1 from public.cet_schedules s where s.id=nullif(p->>'schedule','')::uuid and s.business_unit_id=r.business_unit_id and s.status<>'retired') then raise exception 'Choose a control test of this Business Unit'; end if;
      update public.orm_risk_controls set cet_schedule_id=(p->>'schedule')::uuid where id=c.id; perform public.workflow_log('orm_risk',r.id,'risk','test_linked',c.name);
    else
      if c.cet_schedule_id is not null then raise exception 'This control is tested in Compliance. The result comes from there'; end if; if coalesce(p->>'result','') not in ('passed','failed') then raise exception 'Choose a result'; end if;
      perform public.require_date(public.orm_date(p,'date'),public.malaysia_today()-365,public.malaysia_today(),'The test date'); perform public.require_comment(v_note,'record what was checked');
      update public.orm_risk_controls set result=p->>'result',tested_on=public.orm_date(p,'date'),tested_by=auth.uid(),comment=v_note where id=c.id;
      perform public.workflow_log('orm_risk',r.id,'risk','control_'||(p->>'result'),c.name||': '||v_note); end if;
    return jsonb_build_object('ok',true);
  elsif p_action='reopen' then
    perform public.orm_need('risk_officer'); perform public.require_comment(v_note,'open a published risk again'); if r.status<>'published' then raise exception 'This risk is not published'; end if;
    update public.orm_risks set status='draft',updated_at=now() where id=r.id; perform public.workflow_log('orm_risk',r.id,'quarter','opened_again',v_note); return jsonb_build_object('ok',true);
  end if;
  if p_action in ('approve','return_hod') then perform public.orm_need('bu_head'); if r.status<>'hod' then raise exception 'This risk is not waiting for the HOD'; end if; v_next := case p_action when 'approve' then 'risk' else 'draft' end;
  elsif p_action in ('agree','return_risk') then perform public.orm_need('risk_officer'); if r.status<>'risk' then raise exception 'This risk is not waiting for Risk'; end if; v_next := case p_action when 'agree' then 'mgmt' else 'draft' end;
  elsif p_action in ('publish','return_mgmt') then perform public.orm_need('management_approver'); if r.status<>'mgmt' then raise exception 'This risk is not waiting for Management'; end if; v_next := case p_action when 'publish' then 'published' else 'risk' end;
  else raise exception 'Unknown action'; end if;
  if p_action like 'return%' then perform public.require_comment(v_note,'return a risk'); else perform public.orm_new_person('orm_risk',r.id); end if;
  if p_action='publish' then
    v_from := r.period; -- a good quarter: every control tested and working, no loss from this risk, no red KRI
    v_good := coalesce((select bool_and(public.orm_control_result(x)->>'test'='passed') from public.orm_risk_controls x where x.risk_id=r.id),false)
      and not exists (select 1 from public.orm_events e where e.risk_id=r.id and e.class='actual' and e.detected_on>=v_from)
      and not exists (select 1 from public.orm_kris k join public.orm_kri_results q on q.kri_id=k.id where k.risk_id=r.id and q.colour='red' and q.period>=v_from);
    if not exists (select 1 from public.orm_risk_versions x where x.risk_id=r.id and x.period=r.period) then update public.orm_risks set good_quarters=case when v_good then good_quarters+1 else 0 end where id=r.id;
    elsif not v_good then update public.orm_risks set good_quarters=0 where id=r.id; end if;
    insert into public.orm_risk_versions(risk_id,period,il,ii,rl,ri,tl,ti,good,approved_by) values (r.id,r.period,r.il,r.ii,r.rl,r.ri,r.tl,r.ti,v_good,auth.uid())
      on conflict (risk_id,period) do update set il=excluded.il,ii=excluded.ii,rl=excluded.rl,ri=excluded.ri,tl=excluded.tl,ti=excluded.ti,good=excluded.good,approved_by=excluded.approved_by,approved_at=now();
  end if;
  update public.orm_risks set status=v_next,updated_at=now() where id=r.id;
  perform public.workflow_log('orm_risk',r.id,case when p_action in ('approve','return_hod') then 'hod' when p_action in ('agree','return_risk') then 'risk' else 'mgmt' end,
    case p_action when 'approve' then 'approved' when 'agree' then 'verified' when 'publish' then 'published' else 'returned' end,v_note);
  return jsonb_build_object('ok',true,'status',v_next);
end $$;

-- 2. Projects --------------------------------------------------------------------------------------------
create or replace function public.orm_areas() returns text[] language sql immutable set search_path to '' as $$ select array['Fraud','Legal','Operational','Technology','Information security','Financial','Related party','Customer','Project','Reputational','Compliance'] $$;
create or replace function public.orm_project_over(x public.orm_projects) returns text[] language sql stable security definer set search_path to '' as $$
  select coalesce(array_agg(a),'{}') from unnest(public.orm_areas()) a where jsonb_typeof(x.cats->a)='object' and public.orm_pts(public.orm_now(x.cats->a)) > (select (s.project_limits->>a)::int from public.orm_settings s) $$;

create or replace function public.orm_project_v1(p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare x public.orm_projects%rowtype; a text; k jsonb; v jsonb; o int[]; n int[]; v_note text := public.clean_text(p->>'comment'); v_limits jsonb := (select project_limits from public.orm_settings); v_next text; v_need boolean; v_ready boolean; v_ex date; v_word text; v_risk uuid; v_name text; v_count int := 0;
begin
  perform public.require_app_permission('page:orm');
  if p_action='create' then
    perform public.orm_need('bu_maker'); perform public.require_date(public.orm_date(p,'golive'),public.malaysia_today()+1,public.malaysia_today()+1825,'The go-live date');
    insert into public.orm_projects(business_unit_id,title,about,manager,golive,created_by) values (public.current_app_bu(),public.orm_text(p,'title','The project name',200),public.orm_text(p,'about','The purpose',1000),coalesce(public.orm_text(p,'manager',null,200),public.person_label(auth.uid())),public.orm_date(p,'golive'),auth.uid()) returning * into x;
    perform public.workflow_log('orm_project',x.id,'register','registered',null); return jsonb_build_object('ok',true,'id',x.id);
  end if;
  select * into x from public.orm_projects where id=p_id for update; if not found then raise exception 'Project not found'; end if; perform public.orm_need_unit(x.business_unit_id);
  if p_action='rate' then
    perform public.orm_need('bu_maker'); a := p->>'area'; if x.stage<>'assess' then raise exception 'The areas are rated in the first step'; end if; if a is null or not a = any(public.orm_areas()) then raise exception 'Choose a risk area'; end if;
    if coalesce((p->>'na')::boolean,false) then
      v_name := public.orm_text(p,'why','Why the area does not apply',1000);
      update public.orm_projects set cats=cats||jsonb_build_object(a,null),na=na||jsonb_build_object(a,v_name),controls=(select coalesce(jsonb_agg(c),'[]') from jsonb_array_elements(controls) c where c->>'cat'<>a),updated_at=now() where id=x.id;
    else
      v := public.orm_clean_risk(p->'risk',(v_limits->>a)::int); v_name := public.orm_text(p,'control',null,300);
      if exists (select 1 from jsonb_array_elements(x.controls) c where lower(c->>'name')=lower(v_name) and c->>'cat'<>a) then raise exception 'Another area already has a control with this name'; end if;
      update public.orm_projects set cats=cats||jsonb_build_object(a,v),na=na-a,controls=(select coalesce(jsonb_agg(c),'[]') from jsonb_array_elements(controls) c where c->>'cat'<>a)
        ||case when v_name is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('name',v_name,'cat',a,'status','planned','design','untested','works','untested')) end,updated_at=now() where id=x.id;
    end if;
    perform public.workflow_log('orm_project',x.id,'assess',case when coalesce((p->>'na')::boolean,false) then 'not_applicable' else 'rated' end,a||case when v_name is not null then ': '||v_name else '' end,coalesce(v,'{}')); return jsonb_build_object('ok',true);
  elsif p_action='test' then
    perform public.orm_need('bu_maker'); if x.stage<>'build' then raise exception 'Control tests are recorded while the controls are built'; end if;
    select c into k from jsonb_array_elements(x.controls) c where c->>'name'=p->>'name'; if k is null then raise exception 'Control not found'; end if; v := public.orm_clean_test(p,true);
    if v->>'works'<>'untested' and p_file is null then raise exception 'Add the test evidence as a PDF'; end if;
    if p_file is not null then v := v||jsonb_build_object('file',public.accept_workflow_file(p_file,'orm_project',x.id,x.business_unit_id)); end if;
    k := k||v||jsonb_build_object('status','built'); a := k->>'cat';
    update public.orm_projects set controls=(select jsonb_agg(case when c->>'name'=p->>'name' then k else c end) from jsonb_array_elements(controls) c),
      cats=case when public.orm_proven(k) then cats else cats||jsonb_build_object(a,(cats->a)-'res') end,updated_at=now() where id=x.id;   -- a control that fails takes the lower rating away again
    perform public.workflow_log('orm_project',x.id,'build','control_tested',p->>'name',v); return jsonb_build_object('ok',true);
  elsif p_action='again' then
    perform public.orm_need('bu_maker'); a := p->>'area'; if x.stage<>'build' or jsonb_typeof(x.cats->a) is distinct from 'object' then raise exception 'This area cannot be rated again now'; end if;
    if not exists (select 1 from jsonb_array_elements(x.controls) c where c->>'cat'=a and public.orm_proven(c)) then raise exception 'Record a test that works for this area first'; end if;
    n := public.orm_pair(p->'res','a likelihood and an impact'); perform public.require_comment(v_note,'rate again'); if public.orm_pts(n)>public.orm_pts(public.orm_inherent(x.cats->a)) then raise exception 'It cannot be higher than the rating before controls'; end if;
    update public.orm_projects set cats=cats||jsonb_build_object(a,(cats->a)||jsonb_build_object('res',to_jsonb(n),'reason',v_note)),updated_at=now() where id=x.id;
    perform public.workflow_log('orm_project',x.id,'build','rated_again',a||': '||v_note,jsonb_build_object('today',n)); return jsonb_build_object('ok',true);
  elsif p_action='check' then
    perform public.orm_need('risk_officer'); if x.stage<>'prelive' then raise exception 'Risk checks the controls before go-live'; end if;
    select c into k from jsonb_array_elements(x.controls) c where c->>'name'=p->>'name'; if k is null or k->>'works'='untested' then raise exception 'This control is not tested yet'; end if;
    update public.orm_projects set controls=(select jsonb_agg(case when c->>'name'=p->>'name' then c||'{"status":"checked"}' else c end) from jsonb_array_elements(controls) c),updated_at=now() where id=x.id;
    perform public.workflow_log('orm_project',x.id,'prelive','control_checked',p->>'name'); return jsonb_build_object('ok',true);
  elsif p_action not in ('next','return') then raise exception 'Unknown action'; end if;

  case x.stage when 'assess','build','review' then perform public.orm_need('bu_maker'); when 'endorse' then perform public.orm_need('bu_head'); when 'challenge','prelive','handover' then perform public.orm_need('risk_officer');
    when 'compliance' then perform public.orm_need('compliance_manager','head_compliance'); when 'approve','golive','signoff' then perform public.orm_need('management_approver'); else raise exception 'This project is finished'; end case;
  if p_action='return' then
    v_next := case x.stage when 'endorse' then 'assess' when 'challenge' then 'assess' when 'compliance' then 'assess' when 'approve' then 'assess' when 'prelive' then 'build' when 'golive' then 'build' when 'signoff' then 'review' end;
    if v_next is null then raise exception 'This step cannot be returned'; end if; perform public.require_comment(v_note,'return a project');
    update public.orm_projects set stage=v_next,updated_at=now() where id=x.id; perform public.workflow_log('orm_project',x.id,x.stage,'returned',v_note); return jsonb_build_object('ok',true,'stage',v_next);
  end if;
  v_need := jsonb_typeof(x.cats->'Compliance')='object' or jsonb_typeof(x.cats->'Legal')='object'; v_word := case when x.stage in ('assess','build','review') then 'submitted' else 'approved' end;
  if v_word='approved' then perform public.orm_new_person('orm_project',x.id); end if;
  if x.stage='assess' and (select count(*) from unnest(public.orm_areas()) c where x.cats ? c)<11 then raise exception 'Rate all 11 areas to continue'; end if;
  if x.stage='build' and exists (select 1 from jsonb_array_elements(x.controls) c where c->>'status'='planned') then raise exception 'Record a test for every control to continue'; end if;
  if x.stage='review' and public.malaysia_today()<x.live_on+176 then raise exception 'The review opens one week before its date'; end if;
  if x.stage='review' then perform public.require_comment(v_note,'send the review'); end if;
  if x.stage='golive' then
    v_ready := cardinality(public.orm_project_over(x))=0 and not exists (select 1 from jsonb_array_elements(x.controls) c where c->>'status'<>'checked' or not public.orm_proven(c));
    if not v_ready then v_ex := public.orm_date(p,'exception'); if v_ex is null then raise exception 'This project is not ready. An exception needs a reason and an end date'; end if;
      perform public.require_date(v_ex,public.malaysia_today()+1,public.malaysia_today()+90,'The end of the exception'); perform public.require_comment(v_note,'approve an exception'); v_word := 'approved_as_exception'; end if;
  end if;
  if x.stage='handover' then   -- medium or higher, or above its limit: moves to the unit's RCSA once
    foreach a in array public.orm_areas() loop v := x.cats->a;
      if jsonb_typeof(v)='object' and (public.orm_pts(public.orm_now(v))>=9 or a = any(public.orm_project_over(x))) and not exists (select 1 from public.orm_risks q where q.project_id=x.id and q.project_area=a) then
        o := public.orm_inherent(v); n := public.orm_now(v);
        insert into public.orm_risks(business_unit_id,process,title,cause,effect,il,ii,rl,ri,tl,ti,treat,due,status,period,project_id,project_area,created_by)
        values (x.business_unit_id,x.title,v->>'event',v->>'cause',v->>'effect',o[1],o[2],n[1],n[2],(v->'tgt'->>0)::int,(v->'tgt'->>1)::int,v->'treat'->>'action',(v->'treat'->>'due')::date,'draft',public.orm_period_start('quarterly',public.malaysia_today()),x.id,a,auth.uid()) returning id into v_risk;
        insert into public.orm_risk_controls(risk_id,name,result,tested_on) select v_risk,c->>'name',case when public.orm_proven(c) then 'passed' when c->>'works'='untested' then 'not_tested' else 'failed' end,(c->>'tested')::date from jsonb_array_elements(x.controls) c where c->>'cat'=a;
        perform public.workflow_log('orm_risk',v_risk,'quarter','from_project',public.orm_ref('P',x.project_no)||' '||a); v_count := v_count+1; end if; end loop;
  end if;
  v_next := case x.stage when 'assess' then 'endorse' when 'endorse' then 'challenge' when 'challenge' then case when v_need then 'compliance' else 'approve' end when 'compliance' then 'approve' when 'approve' then 'build' when 'build' then 'prelive'
    when 'prelive' then 'golive' when 'golive' then 'handover' when 'handover' then 'review' when 'review' then 'signoff' else 'finished' end;
  update public.orm_projects set stage=v_next,live_on=case when x.stage='golive' then public.malaysia_today() else live_on end,exception_until=coalesce(v_ex,exception_until),updated_at=now() where id=x.id;
  perform public.workflow_log('orm_project',x.id,x.stage,v_word,case when v_ex is not null then 'Ends '||to_char(v_ex,'DD Mon YYYY')||'. ' else '' end||coalesce(v_note,''),jsonb_build_object('moved_to_rcsa',v_count));
  return jsonb_build_object('ok',true,'stage',v_next,'moved',v_count);
end $$;

-- 3. Business risk ---------------------------------------------------------------------------------------
-- Every accepted risk with the rating it has in its own record now. Linked risks are read, never copied, until approval freezes them.
create or replace function public.orm_business_rows(b public.orm_business) returns jsonb language sql stable security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('b',x,'risk',q.risk,'limit',q.lim,'from',q.src,'test',q.test) order by public.orm_pts(public.orm_now(q.risk)) desc),'[]')
  from jsonb_array_elements(b.risks) x, lateral (
    select jsonb_strip_nulls(jsonb_build_object('event',r.title,'cause',r.cause,'effect',coalesce(r.effect,''),'owner',u.name,'l',r.il,'im',jsonb_build_object('fin',r.ii),'res',jsonb_build_array(r.rl,r.ri),'tgt',jsonb_build_array(r.tl,r.ti),'plain',true,'sure','medium',
        'reason','Rated in RCSA '||public.orm_ref('R',r.risk_no)||'.','treat',case when r.treat is not null and r.due is not null then jsonb_build_object('how','reduce','action',r.treat,'due',r.due) end)) risk,
      s.appetite lim, public.orm_ref('R',r.risk_no) src, case when exists (select 1 from public.orm_risk_controls c where c.risk_id=r.id and public.orm_control_result(c)->>'test'='failed') then 'A control does not work' else 'Controls tested in RCSA' end test
      from public.orm_risks r join public.business_units u on u.id=r.business_unit_id, public.orm_settings s where x->'link'->>'page'='rcsa' and r.id=(x->'link'->>'id')::uuid
    union all select p.cats->(x->'link'->>'area'),(s.project_limits->>(x->'link'->>'area'))::int,public.orm_ref('P',p.project_no)||' '||(x->'link'->>'area'),'Controls tested in the project'
      from public.orm_projects p, public.orm_settings s where x->'link'->>'page'='projects' and p.id=(x->'link'->>'id')::uuid and jsonb_typeof(p.cats->(x->'link'->>'area'))='object'
    union all select x->'risk',(s.business_limits->>(x->>'cat'))::int,null,coalesce(x->'control'->>'works','none') from public.orm_settings s where x->'link' is null and jsonb_typeof(x->'risk')='object') q
  where x->>'state'='accepted' $$;

create or replace function public.orm_business_v1(p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare b public.orm_business%rowtype; v_whole boolean := coalesce((p->>'whole')::boolean,false); v_bu uuid; v_note text := public.clean_text(p->>'comment'); r jsonb; x jsonb; n int[]; v_next text; v_step text; v_ruled boolean; v_rows jsonb; v_over int; f text; v_cat text; v_word text;
begin
  perform public.require_app_permission('page:orm');
  if p_action='create' then
    if v_whole then perform public.orm_need('risk_officer'); else perform public.orm_need('bu_maker'); v_bu := public.current_app_bu(); end if;
    insert into public.orm_business(business_unit_id,title,reason,about,owner,period,created_by,rules,risks)
    values (v_bu,public.orm_text(p,'title','What is assessed',200),p->>'reason',public.orm_text(p,'about','The description',1000),coalesce(public.person_label(auth.uid()),'Owner'),to_char(public.malaysia_today(),'YYYY'),auth.uid(),
      (select coalesce(jsonb_agg(jsonb_build_object('name',q.name,'by',q.by_,'kind',q.kind,'applies',null,'why',q.why,'ai',true)),'[]') from (
        select distinct on (lower(d.title)) left(d.title,200) name, coalesce(d.source_org,'BNM') by_, 'Binding policy' kind, 'It is in your Regulatory Library.' why from public.regulatory_documents d where d.ingestion_status='processed'
        union all select 'Personal Data Protection Act 2010','Government','Law','Applies when customer data is held.') q),
      -- suggestions come from the unit's own records; a person accepts, rates or rejects each one
      (select coalesce(jsonb_agg(jsonb_build_object('id',gen_random_uuid(),'cat',q.cat,'state','suggested','ai',q.why,'hint',jsonb_build_object('event',q.title,'cause',coalesce(q.cause,''),'effect',''))),'[]') from (
        select * from (select case e.kind when 'cyber' then 'Cyber security' when 'downtime' then 'Technology' when 'payment_fraud' then 'Fraud' when 'other_fraud' then 'Fraud' when 'breach' then 'Customer' when 'shariah' then 'Regulatory' when 'robbery' then 'Fraud' else 'Operational' end cat,
            'Loss event '||public.orm_ref('LE',e.event_no)||', not linked to any risk yet.' why, e.title, e.cause from public.orm_events e where e.risk_id is null and e.is_recorded and (v_bu is null or e.business_unit_id=v_bu) and e.detected_on>public.malaysia_today()-365 order by greatest(e.gross,e.potential) desc limit 5) a
        union all select 'Operational','KRI '||k.code||' was red.',k.name,null from public.orm_kris k where (v_bu is null or k.business_unit_id=v_bu) and k.risk_id is null and exists (select 1 from public.orm_kri_results z where z.kri_id=k.id and z.status='done' and z.colour='red' and z.period>public.malaysia_today()-120)) q)) returning * into b;
    perform public.workflow_log('orm_business',b.id,'prepare','started',null); return jsonb_build_object('ok',true,'id',b.id);
  end if;
  select * into b from public.orm_business where id=p_id for update; if not found then raise exception 'Assessment not found'; end if; perform public.orm_need_unit(b.business_unit_id);
  if p_action in ('profile','rule','rule_add','risk','reject','link','unlink','test','again') then
    if p_action='rule_add' and b.status='compliance' then perform public.orm_need('compliance_manager','head_compliance');
    else if b.business_unit_id is null then perform public.orm_need('risk_officer'); else perform public.orm_need('bu_maker'); end if; if b.status<>'draft' then raise exception 'This assessment can be changed only while it is being prepared'; end if; end if;
    if p_action='profile' then
      update public.orm_business set profile=(select coalesce(jsonb_object_agg(k,left(p->>k,500)),'{}') from unnest(array['Customers','Products','Channels','Countries','Yearly revenue','Yearly transactions','Main suppliers','Critical services','Data held']) k where public.clean_text(p->>k) is not null) where id=b.id;
    elsif p_action='rule_add' then
      if exists (select 1 from jsonb_array_elements(b.rules) q where lower(q->>'name')=lower(public.clean_text(p->>'name'))) then raise exception 'This rule is already listed'; end if; if coalesce(p->>'kind','') not in ('Law','Binding policy','Guidance','Voluntary standard') then raise exception 'Choose the kind of rule'; end if;
      update public.orm_business set rules=rules||jsonb_build_array(jsonb_build_object('name',public.orm_text(p,'name','The rule',200),'by',public.orm_text(p,'by','Who issued it',100),'kind',p->>'kind','applies',true,'why',public.orm_text(p,'why','Why it applies',1000))) where id=b.id;
    elsif p_action='rule' then
      if p->>'applies' is null or not exists (select 1 from jsonb_array_elements(b.rules) q where q->>'name'=p->>'name') then raise exception 'Rule not found'; end if;
      update public.orm_business set rules=(select jsonb_agg(case when q->>'name'=p->>'name' then q||jsonb_build_object('applies',(p->>'applies')::boolean,'why',public.orm_text(p,'why','Why',1000)) else q end) from jsonb_array_elements(rules) q) where id=b.id;
    elsif p_action='link' then
      for x in select * from jsonb_array_elements(p->'links') loop v_cat := x->>'cat'; if not (select business_limits ? v_cat from public.orm_settings) then raise exception 'Choose a category'; end if;
        if exists (select 1 from jsonb_array_elements(b.risks) q where q->'link'->>'id'=x->>'id' and q->'link'->>'area' is not distinct from x->>'area') then continue; end if;
        if not (exists (select 1 from public.orm_risks q where x->>'page'='rcsa' and q.id=(x->>'id')::uuid and (b.business_unit_id is null or q.business_unit_id=b.business_unit_id)) or exists (select 1 from public.orm_projects q where x->>'page'='projects' and q.id=(x->>'id')::uuid and jsonb_typeof(q.cats->(x->>'area'))='object' and (b.business_unit_id is null or q.business_unit_id=b.business_unit_id))) then raise exception 'This risk belongs to another Business Unit'; end if;
        b.risks := b.risks||jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'cat',v_cat,'state','accepted','link',jsonb_strip_nulls(jsonb_build_object('page',x->>'page','id',x->>'id','area',x->>'area')))); end loop;
      update public.orm_business set risks=b.risks where id=b.id;
    elsif p_action='risk' then
      v_cat := p->>'cat'; if v_cat is null or not (select business_limits ? v_cat from public.orm_settings) then raise exception 'Choose a category'; end if; select q into r from jsonb_array_elements(b.risks) q where q->>'id'=p->>'id';
      if r->'link' is not null then raise exception 'This risk is rated in its own record'; end if;
      x := coalesce(r,jsonb_build_object('id',gen_random_uuid()))-'control'-'risk'||jsonb_build_object('cat',v_cat,'state','accepted','risk',public.orm_clean_risk(p->'risk',(select (business_limits->>v_cat)::int from public.orm_settings)));
      f := public.orm_text(p,'control',null,300); if f is not null then x := x||jsonb_build_object('control',case when r->'control'->>'name'=f then r->'control' else jsonb_build_object('name',f,'design','untested','works','untested') end); end if;
      update public.orm_business set risks=case when r is null then risks||jsonb_build_array(x) else (select jsonb_agg(case when q->>'id'=p->>'id' then x else q end) from jsonb_array_elements(risks) q) end where id=b.id;
    else
      select q into r from jsonb_array_elements(b.risks) q where q->>'id'=p->>'id'; if r is null then raise exception 'Risk not found'; end if;
      if p_action='reject' then if r->>'state'<>'suggested' then raise exception 'Only a suggestion can be rejected'; end if; r := r||jsonb_build_object('state','rejected','why',public.orm_text(p,'why','Why',1000));
      elsif p_action='unlink' then perform public.require_comment(v_note,'remove a risk'); r := null;
      elsif p_action='test' then if r->'control' is null then raise exception 'This risk has no control yet'; end if; if p_file is null then raise exception 'Add the test evidence as a PDF'; end if;
        r := r||jsonb_build_object('control',(r->'control')||public.orm_clean_test(p,false)||jsonb_build_object('file',public.accept_workflow_file(p_file,'orm_business',b.id,b.business_unit_id))); if not public.orm_proven(r->'control') then r := r||jsonb_build_object('risk',(r->'risk')-'res'); end if;
      else if r->'control' is null or not public.orm_proven(r->'control') then raise exception 'Record a control test that works first'; end if; n := public.orm_pair(p->'res','a likelihood and an impact'); perform public.require_comment(v_note,'rate again');
        if public.orm_pts(n)>public.orm_pts(public.orm_inherent(r->'risk')) then raise exception 'It cannot be higher than the rating before controls'; end if; r := r||jsonb_build_object('risk',(r->'risk')||jsonb_build_object('res',to_jsonb(n),'reason',v_note)); end if;
      update public.orm_business set risks=(select coalesce(jsonb_agg(case when q->>'id'=p->>'id' then r else q end) filter (where q->>'id'<>p->>'id' or r is not null),'[]') from jsonb_array_elements(risks) q) where id=b.id;
    end if;
    update public.orm_business set updated_at=now() where id=b.id; perform public.workflow_log('orm_business',b.id,'prepare',case p_action when 'profile' then 'described' when 'rule' then 'rule_decided' when 'rule_add' then 'rule_added' when 'risk' then 'risk_rated' when 'reject' then 'suggestion_rejected' when 'link' then 'risks_linked' when 'unlink' then 'risk_removed' when 'test' then 'control_tested' else 'rated_again' end,coalesce(v_note,p->>'why',p->>'name'),p-'comment');
    return jsonb_build_object('ok',true);
  elsif p_action='reassess' then
    perform public.orm_need('risk_officer'); perform public.require_comment(v_note,'look at this business again'); if b.status<>'published' then raise exception 'This assessment is not published'; end if;
    update public.orm_business set status='draft',version=version+1,last=jsonb_build_object('version',version,'above',(select count(*) from jsonb_array_elements(frozen) q where public.orm_pts(public.orm_now(q->'risk'))>(q->>'limit')::int),'high',(select count(*) from jsonb_array_elements(frozen) q where public.orm_pts(public.orm_now(q->'risk'))>=13)),published_on=null,frozen=null,updated_at=now() where id=b.id;
    perform public.workflow_log('orm_business',b.id,'again','version_started',v_note,jsonb_build_object('version',b.version+1)); return jsonb_build_object('ok',true);
  elsif p_action not in ('next','return') then raise exception 'Unknown action'; end if;

  v_step := case b.status when 'draft' then 'bu' else b.status end; v_ruled := exists (select 1 from jsonb_array_elements(b.rules) q where (q->>'applies')::boolean); v_rows := public.orm_business_rows(b);
  case b.status when 'draft' then if b.business_unit_id is null then perform public.orm_need('risk_officer'); else perform public.orm_need('bu_maker'); end if; when 'hod' then perform public.orm_need('bu_head'); when 'risk' then perform public.orm_need('risk_officer');
    when 'compliance' then perform public.orm_need('compliance_manager','head_compliance'); when 'mgmt' then perform public.orm_need('management_approver'); else raise exception 'This assessment is published'; end case;
  if p_action='return' then
    if b.status='draft' then raise exception 'This step cannot be returned'; end if; perform public.require_comment(v_note,'return an assessment'); update public.orm_business set status='draft',updated_at=now() where id=b.id; perform public.workflow_log('orm_business',b.id,v_step,'returned',v_note); return jsonb_build_object('ok',true,'status','draft');
  end if;
  v_over := (select count(*) from jsonb_array_elements(v_rows) q where public.orm_pts(public.orm_now(q->'risk'))>(q->>'limit')::int);
  if b.status='draft' then
    if (select count(*) from jsonb_object_keys(b.profile))<9 then raise exception 'Describe the business first'; end if;
    if exists (select 1 from jsonb_array_elements(b.rules) q where q->>'applies' is null) then raise exception 'Some rules are not decided'; end if;
    if exists (select 1 from jsonb_array_elements(b.risks) q where q->>'state'='suggested') then raise exception 'Some suggestions are not decided'; end if;
    if jsonb_array_length(v_rows)=0 or jsonb_array_length(v_rows)<(select count(*) from jsonb_array_elements(b.risks) q where q->>'state'='accepted') then raise exception 'Every risk needs a rating'; end if;
  else perform public.orm_new_person('orm_business',b.id); end if;
  if b.status='mgmt' and v_over>0 then perform public.require_comment(v_note,'accept risks above the limit'); end if;
  v_next := case b.status when 'draft' then case when b.business_unit_id is null then case when v_ruled then 'compliance' else 'mgmt' end else 'hod' end when 'hod' then 'risk' when 'risk' then case when v_ruled then 'compliance' else 'mgmt' end when 'compliance' then 'mgmt' else 'published' end;
  v_word := case b.status when 'draft' then 'submitted' when 'hod' then 'approved' when 'risk' then 'verified' when 'compliance' then 'reviewed' else 'published' end;
  update public.orm_business set status=v_next,updated_at=now(),published_on=case when v_next='published' then public.malaysia_today() end,next_review=case when v_next='published' then public.malaysia_today()+365 else next_review end,frozen=case when v_next='published' then v_rows end where id=b.id returning * into b;
  if v_next='published' then insert into public.orm_business_versions(business_id,version,record,approved_by) values (b.id,b.version,to_jsonb(b),auth.uid()); end if;
  perform public.workflow_log('orm_business',b.id,v_step,v_word,v_note,jsonb_build_object('version',b.version,'above_limit',v_over)); return jsonb_build_object('ok',true,'status',v_next);
end $$;

-- 4. One read for every page. BU people get their own unit, plus the events they reported themselves -------------
create or replace function public.get_orm_workspace_v1() returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare v_bu uuid; v_all boolean; v_role text; s public.orm_settings%rowtype; v_month date := date_trunc('month',public.malaysia_today())::date;
begin
  perform public.require_app_permission('page:orm'); v_role := public.current_app_role(); v_all := not public.is_unit_user(); v_bu := public.current_app_bu(); select * into s from public.orm_settings;
  return jsonb_build_object('role',v_role,'me',public.person_label(auth.uid()),'unit',(select name from public.business_units where id=v_bu),
    'units',(select coalesce(jsonb_agg(name order by name),'[]') from public.business_units where is_active),
    'settings',jsonb_build_object('appetite',s.appetite,'issue_from_loss',s.issue_from_loss,'project_limits',s.project_limits,'business_limits',s.business_limits,'holidays',(select coalesce(jsonb_agg(day order by day),'[]') from public.orm_holidays)),
    'quarter',jsonb_build_object('label',public.orm_period_label('quarterly',public.malaysia_today()),'to_open',(select count(*) from public.orm_risks where status='published' and period<public.orm_period_start('quarterly',public.malaysia_today()))),
    'cets',case when v_role='risk_officer' and public.permission_enabled('page:cet') then (select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'title',c.control_title,'bu',u.name) order by c.control_title),'[]') from public.cet_schedules c join public.business_units u on u.id=c.business_unit_id where c.status<>'retired') else '[]'::jsonb end,
    'events',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'ref',public.orm_ref('LE',e.event_no),'title',e.title,'what',coalesce(e.what,''),'bu',u.name,'kind',e.kind,'cls',e.class,'impact',e.impact,'status',e.status,'reporter',public.person_label(e.reported_by),'mine',e.reported_by=auth.uid(),
        'ongoing',e.is_ongoing,'occurred',e.occurred_on,'detected',e.detected_on,'detectedAt',case when (e.reported_at at time zone 'Asia/Kuala_Lumpur')::date=e.detected_on then to_char(e.reported_at at time zone 'Asia/Kuala_Lumpur','HH24:MI') end,'confirmed',e.confirmed_on,'tabled',e.tabled_on,'pl',e.pl_on,'prov',e.provision_on,
        'gross',e.gross,'potential',e.potential,'insurance',e.insurance,'other',e.other_recovery,'causeType',e.cause_type,'cause',case when f.full_ then e.cause end,'action',case when f.full_ then e.action end,'newMo',e.new_mo,'customer',e.customer_info,'recorded',e.is_recorded,'risk',e.risk_id,
        'issue',(select i.id from public.control_issues i where i.source_type='orm_event' and i.source_id=e.id order by i.created_at desc limit 1),'receipt',e.receipt_no,'submittedOn',e.submitted_on,'file',case when f.full_ then public.workflow_file_json(e.file_id) end,'rules',public.orm_rules_of(e),
        'notices',(select coalesce(jsonb_agg(jsonb_build_object('key',n.key,'done',n.done_at) order by n.key),'[]') from public.orm_notices n where n.event_id=e.id),'trail',case when f.full_ then public.workflow_trail('orm_event',e.id) else '[]'::jsonb end) order by e.event_no desc),'[]')
      from public.orm_events e join public.business_units u on u.id=e.business_unit_id, lateral (select v_all or e.business_unit_id=v_bu full_) f where f.full_ or e.reported_by=auth.uid()),
    'kris',(select coalesce(jsonb_agg(jsonb_build_object('id',k.id,'no',k.code,'name',k.name,'why',k.why,'type',k.type,'limitBy',k.limit_by,'limitText',k.limit_text,'cycle',k.cycle,'bu',coalesce(u.name,'Not set'),'unit',k.unit,'amber',k.amber,'red',k.red,'low',k.lower_is_worse,'source',k.source,'waits',k.waits_for,
        'status',case k.status when 'setup' then 'setup' when 'waiting' then 'new' else coalesce(r.status,'enter') end,'value',r.value,'col',r.colour,'comment',r.comment,'file',public.workflow_file_json(r.file_id),'proposal',k.proposal,
        'hist',coalesce(h.vals,'[]'),'labels',coalesce(h.labels,'[]')||jsonb_build_array(public.orm_period_label(k.cycle,o.period)),'before',coalesce(h.cols,'[]'),'due',public.orm_period_due(k.cycle,o.period,k.is_complaint),
        'counted',case k.counted_from when 'downtime_events' then 'Loss events, '||(select count(*) from public.orm_events e where e.kind='downtime' and e.class='actual' and e.detected_on>=o.period and e.detected_on<public.orm_period_next(k.cycle,o.period))||' in this period'
          when 'application_near_miss' then 'Loss events, '||(select count(*) from public.orm_events e where e.kind='other_fraud' and e.class='near_miss' and e.detected_on>=o.period and e.detected_on<public.orm_period_next(k.cycle,o.period))||' in this period'
          when 'audit_findings' then 'Control Issues, '||(select count(*) from public.control_issues i where 'Audit finding'=any(i.tags) and not i.is_repeat and (i.created_at at time zone 'Asia/Kuala_Lumpur')::date>=o.period and (i.created_at at time zone 'Asia/Kuala_Lumpur')::date<public.orm_period_next(k.cycle,o.period))||' in this period' end,
        'risk',k.risk_id,'issue',(select i.id from public.control_issues i where i.source_type='orm_kri' and i.source_id=k.id order by (i.status='closed'),i.created_at desc limit 1),
        'trail',case when k.status='active' and r.id is not null then public.workflow_trail('orm_result',r.id) when k.status='active' then '[]'::jsonb else public.workflow_trail('orm_kri',k.id) end,'changes',public.workflow_trail('orm_kri',k.id)) order by k.type,k.code),'[]')
      from public.orm_kris k left join public.business_units u on u.id=k.business_unit_id cross join lateral (select case when k.status='active' then public.orm_kri_period(k) else public.orm_period_start(k.cycle,public.malaysia_today()) end period) o
      left join public.orm_kri_results r on r.kri_id=k.id and r.period=o.period
      left join lateral (select jsonb_agg(q.value order by q.period) vals, jsonb_agg(public.orm_period_label(k.cycle,q.period) order by q.period) labels, jsonb_agg(q.colour order by q.period) cols from (select * from public.orm_kri_results q where q.kri_id=k.id and q.status='done' and q.period<o.period order by q.period desc limit 5) q) h on true
      where (v_all or k.business_unit_id=v_bu) and (k.status<>'setup' or v_role='risk_officer')),
    'reports',case when v_all then (select coalesce(jsonb_agg(jsonb_build_object('id',l.cycle||'|'||l.is_complaint||'|'||l.period,'title',case when l.is_complaint then 'Complaint KRIs' when l.cycle='monthly' then 'Monthly KRIs' when l.cycle='quarterly' then 'Quarterly KRIs' when l.cycle='half_yearly' then 'Half-yearly KRIs' else 'Yearly KRIs' end,
        'what',jsonb_array_length(coalesce(l.figures,'[]'))||' BNM KRIs','period',public.orm_period_label(l.cycle,l.period),'due',l.due,'cycle',l.cycle,'status',l.status,'ready',l.ready,'ends',public.orm_period_next(l.cycle,l.period),'figures',coalesce(l.figures,'[]'),'receipt',o.receipt_no,'submittedOn',o.submitted_on,'file',public.workflow_file_json(o.file_id),
        'trail',case when l.id is null then '[]'::jsonb else public.workflow_trail('orm_report',l.id) end)),'[]') from public.orm_kri_report_list() l left join public.orm_reports o on o.id=l.id where l.figures is not null) else '[]'::jsonb end,
    'risks',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'ref',public.orm_ref('R',r.risk_no),'bu',u.name,'process',r.process,'title',r.title,'cause',r.cause,'effect',coalesce(r.effect,''),'il',r.il,'ii',r.ii,'rl',r.rl,'ri',r.ri,'tl',r.tl,'ti',r.ti,'treat',r.treat,'due',r.due,'status',r.status,'good',r.good_quarters,
        'period',public.orm_period_label('quarterly',r.period),'project',(select public.orm_ref('P',p.project_no) from public.orm_projects p where p.id=r.project_id),'prev',(select jsonb_build_array(v.rl,v.ri) from public.orm_risk_versions v where v.risk_id=r.id and v.period<r.period order by v.period desc limit 1),
        'controls',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'owner',u.name,'linked',c.cet_schedule_id is not null)||public.orm_control_result(c) order by c.name),'[]') from public.orm_risk_controls c where c.risk_id=r.id),
        'links',(select coalesce(jsonb_agg(q.ref),'[]') from (select public.orm_ref('LE',e.event_no) ref from public.orm_events e where e.risk_id=r.id and e.detected_on>public.malaysia_today()-120 union all select k.code from public.orm_kris k where k.risk_id=r.id and k.status<>'setup') q),'trail',public.workflow_trail('orm_risk',r.id)) order by r.risk_no),'[]')
      from public.orm_risks r join public.business_units u on u.id=r.business_unit_id where v_all or r.business_unit_id=v_bu),
    'projects',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'ref',public.orm_ref('P',x.project_no),'title',x.title,'about',x.about,'bu',u.name,'manager',x.manager,'golive',x.golive,'live',x.live_on,'exception',x.exception_until,'stage_key',x.stage,'cats',x.cats,'na',x.na,
        'controls',(select coalesce(jsonb_agg(c||jsonb_build_object('file',public.workflow_file_json((c->>'file')::uuid))),'[]') from jsonb_array_elements(x.controls) c),'trail',public.workflow_trail('orm_project',x.id)) order by x.project_no desc),'[]')
      from public.orm_projects x join public.business_units u on u.id=x.business_unit_id where v_all or x.business_unit_id=v_bu),
    'bras',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'ref',public.orm_ref('BRA',b.business_no),'title',b.title,'reason',b.reason,'bu',coalesce(u.name,'Whole company'),'owner',b.owner,'period',b.period,'status',b.status,'version',b.version,'about',b.about,'profile',b.profile,'rules',b.rules,'risks',b.risks,
        'published',b.published_on,'next',b.next_review,'frozen',b.frozen,'last',b.last,'trail',public.workflow_trail('orm_business',b.id)) order by b.business_no desc),'[]') from public.orm_business b left join public.business_units u on u.id=b.business_unit_id where v_all or b.business_unit_id=v_bu),
    'issues',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'ref',public.issue_ref(i.issue_no),'title',i.title,'bu',u.name,'severity',i.severity,'verifier',i.verifier,'due',i.due_date,'status',case i.status when 'awaiting_bu' then 'open' when 'hod_review' then 'hod' when 'compliance_review' then 'verify' else i.status end,
        'link',jsonb_build_object('page',case i.source_type when 'orm_kri' then 'kri' else 'events' end,'id',i.source_id,'ref',i.source_ref)) order by i.issue_no desc),'[]') from public.control_issues i join public.business_units u on u.id=i.business_unit_id where i.source_type is not null and (v_all or i.business_unit_id=v_bu)));
end $$;

CREATE OR REPLACE FUNCTION public.audit_item_name(p_type text, p_id text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v uuid;
begin
  if p_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return p_id; end if; v := p_id::uuid;
  return left(case p_type
    when 'remediation_action' then (select action_title from public.remediation_actions where id=v)
    when 'remediation_submission' then (select a.action_title from public.remediation_submissions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'remediation_extension' then (select a.action_title from public.remediation_date_extensions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'remediation_date_extension' then (select a.action_title from public.remediation_date_extensions s join public.remediation_actions a on a.id=s.action_id where s.id=v)
    when 'cet_schedule' then (select control_title from public.cet_schedules where id=v)
    when 'cet_test' then (select s.control_title from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.id=v)
    when 'control_issue' then (select public.issue_ref(issue_no)||' '||title from public.control_issues where id=v)
    when 'orm_event' then (select public.orm_ref('LE',event_no)||' '||title from public.orm_events where id=v)
    when 'orm_kri' then (select code||' '||name from public.orm_kris where id=v)
    when 'orm_result' then (select k.code||' '||k.name from public.orm_kri_results r join public.orm_kris k on k.id=r.kri_id where r.id=v)
    when 'orm_report' then (select 'KRI report '||to_char(period,'Mon YYYY') from public.orm_reports where id=v)
    when 'orm_risk' then (select public.orm_ref('R',risk_no)||' '||title from public.orm_risks where id=v)
    when 'orm_project' then (select public.orm_ref('P',project_no)||' '||title from public.orm_projects where id=v)
    when 'orm_business' then (select public.orm_ref('BRA',business_no)||' '||title from public.orm_business where id=v)
    when 'gap_assessment' then (select d.title||coalesce(', '||g.business_unit,'') from public.gap_assessments g join public.regulatory_documents d on d.id=g.regulatory_document_id where g.id=v)
    when 'gap_assessment_finding' then (select d.title||', clause '||c.clause_number from public.gap_assessment_findings f join public.regulatory_clauses c on c.id=f.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where f.id=v)
    when 'regulatory_clause' then (select d.title||', clause '||c.clause_number from public.regulatory_clauses c join public.regulatory_documents d on d.id=c.document_id where c.id=v)
    when 'regulatory_document' then (select title from public.regulatory_documents where id=v) when 'internal_document' then (select title from public.internal_documents where id=v)
    when 'business_unit' then (select name from public.business_units where id=v) when 'user' then (select email from auth.users where id=v)
    when 'regulator_submission' then (select title from public.regulator_submissions where id=v) when 'secure_upload_job' then (select file_name from public.secure_upload_jobs where id=v)
    when 'automation_setting' then (select setting_key from public.automation_settings where id=v) end,300);
end $function$;

-- 5. The only functions signed-in people may call ---------------------------------------------------------
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname in ('orm_report_event_v1','orm_event_v1','orm_register_kri_v1','orm_kri_v1','orm_bnm_v1','orm_risk_v1','orm_project_v1','orm_business_v1','get_orm_workspace_v1') open_ from pg_proc p where p.pronamespace='public'::regnamespace and (p.proname like 'orm\_%' or p.proname='get_orm_workspace_v1') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role',f.sig); if f.open_ then execute format('grant execute on function %s to authenticated',f.sig); end if; end loop;
end $$;
commit;
