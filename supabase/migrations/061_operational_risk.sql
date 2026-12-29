-- 061 — Operational Risk (ORM): one connected module (DEC-019 to DEC-031, DEC-049 to DEC-055).
--   Loss events, KRIs, BNM (ORR) reports, RCSA, project risk and business risk, with the shared Control Issues, files, history and audit log.
--   * People never touch the tables: everything goes through the *_v1 functions, which check the module, the role, the Business Unit and that a second person approves.
--   * BNM deadlines: ORR policy document of 30 January 2026, Tables 2, 3 and 5. Nothing is ever sent to BNM by the system.
begin;

-- 1. Settings and reference data -----------------------------------------------------------------------
create table if not exists public.orm_settings (
  singleton boolean primary key default true check (singleton),
  appetite int not null default 12 check (appetite between 1 and 25),
  issue_from_loss numeric not null default 100000 check (issue_from_loss >= 0),
  project_limits jsonb not null default '{"Fraud":8,"Legal":8,"Operational":12,"Technology":8,"Information security":8,"Financial":12,"Related party":4,"Customer":8,"Project":12,"Reputational":8,"Compliance":8}',
  business_limits jsonb not null default '{"Strategic":12,"Credit":8,"Liquidity":8,"Profitability":12,"Operational":12,"Technology":8,"Cyber security":8,"Fraud":8,"AML/CFT and sanctions":4,"Legal":8,"Regulatory":8,"Conduct":8,"Customer":8,"Third party":8,"Concentration":12,"Geopolitical":12,"ESG and climate":12,"People":12,"Reputation":8,"Resilience":8,"Emerging":12}'
);
insert into public.orm_settings default values on conflict do nothing;

create table if not exists public.orm_holidays (day date primary key, name text not null);
-- National holidays with a fixed date only. Movable and state holidays must be added for each client.
insert into public.orm_holidays select make_date(y,m,d), n from generate_series(2026,2030) y, (values (1,1,'New Year'),(5,1,'Labour Day'),(8,31,'National Day'),(9,16,'Malaysia Day'),(12,25,'Christmas Day')) h(m,d,n) on conflict do nothing;

create or replace function public.orm_ref(p text, n bigint) returns text language sql immutable set search_path to '' as $$ select p||'-'||lpad(n::text,greatest(4,length(n::text)),'0') $$;
create or replace function public.orm_add_working_days(p_day date, p_n int) returns date language sql stable security definer set search_path to '' as $$
  select d from (select g::date d, row_number() over (order by g) n from generate_series(p_day+1, p_day+60, interval '1 day') g
    where extract(isodow from g) < 6 and not exists (select 1 from public.orm_holidays h where h.day=g::date)) q where n=p_n $$;

-- 2. Tables --------------------------------------------------------------------------------------------
create table if not exists public.orm_risks (
  id uuid primary key default gen_random_uuid(), risk_no bigint generated always as identity unique,
  business_unit_id uuid not null references public.business_units(id),
  process text not null, title text not null, cause text not null, effect text,
  il int not null check (il between 1 and 5), ii int not null check (ii between 1 and 5), rl int not null check (rl between 1 and 5), ri int not null check (ri between 1 and 5),
  tl int not null check (tl between 1 and 5), ti int not null check (ti between 1 and 5),
  treat text, due date, status text not null default 'draft' check (status in ('draft','hod','risk','mgmt','published')),
  period date not null, good_quarters int not null default 0, project_id uuid, project_area text,
  created_by uuid not null, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (rl*ri <= il*ii), unique (project_id, project_area));
create index if not exists orm_risks_bu_idx on public.orm_risks(business_unit_id, status);
create table if not exists public.orm_risk_controls (
  id uuid primary key default gen_random_uuid(), risk_id uuid not null references public.orm_risks(id) on delete cascade, name text not null,
  cet_schedule_id uuid references public.cet_schedules(id),   -- a control tested in Compliance: its result is read from there
  result text not null default 'not_tested' check (result in ('passed','failed','not_tested')), tested_on date, tested_by uuid, comment text, unique (risk_id, name));
create index if not exists orm_risk_controls_cet_idx on public.orm_risk_controls(cet_schedule_id);
create table if not exists public.orm_risk_versions (
  risk_id uuid not null references public.orm_risks(id) on delete cascade, period date not null, il int not null, ii int not null, rl int not null, ri int not null, tl int not null, ti int not null,
  good boolean not null, approved_by uuid not null, approved_at timestamptz not null default now(), primary key (risk_id, period));

create table if not exists public.orm_events (
  id uuid primary key default gen_random_uuid(), event_no bigint generated always as identity unique,
  business_unit_id uuid not null references public.business_units(id), risk_id uuid references public.orm_risks(id),
  title text not null, what text,
  kind text not null check (kind in ('cyber','downtime','robbery','breach','shariah','payment_fraud','other_fraud','other')),
  class text not null check (class in ('actual','potential','near_miss')), impact text not null default 'low' check (impact in ('low','medium','high')),
  status text not null default 'recording' check (status in ('recording','hod','verify','re','so','submitted','closed')),
  is_ongoing boolean not null default false, customer_info boolean not null default false, new_mo boolean not null default false, is_recorded boolean not null default false,
  occurred_on date not null, detected_on date not null, reported_at timestamptz not null default now(), confirmed_on date, tabled_on date, pl_on date, provision_on date,
  gross numeric(18,2) not null default 0 check (gross >= 0), potential numeric(18,2) not null default 0 check (potential >= 0),
  insurance numeric(18,2) not null default 0 check (insurance >= 0), other_recovery numeric(18,2) not null default 0 check (other_recovery >= 0),
  cause_type text check (cause_type in ('People','Processes','Systems','External events')), cause text, action text,
  file_id uuid references public.workflow_files(id), receipt_no text, submitted_on date, reported_by uuid not null, updated_at timestamptz not null default now(),
  check (insurance + other_recovery <= gross), check (occurred_on <= detected_on));
create index if not exists orm_events_bu_idx on public.orm_events(business_unit_id, status);
create index if not exists orm_events_risk_idx on public.orm_events(risk_id);
create table if not exists public.orm_notices (
  event_id uuid not null references public.orm_events(id) on delete cascade, key text not null check (key in ('cyber','critical','mcipd')), done_at timestamptz, done_by uuid, how text, primary key (event_id, key));

create table if not exists public.orm_kris (
  id uuid primary key default gen_random_uuid(), code text not null unique, name text not null, why text not null,
  type text not null check (type in ('bnm','own')), limit_by text not null default 'company' check (limit_by in ('bnm','value','company')), limit_text text,
  cycle text not null check (cycle in ('monthly','quarterly','half_yearly','yearly')), is_complaint boolean not null default false,
  business_unit_id uuid references public.business_units(id), unit text not null default '', amber numeric, red numeric, lower_is_worse boolean not null default false,
  source text, counted_from text check (counted_from in ('downtime_events','application_near_miss','audit_findings')), risk_id uuid references public.orm_risks(id),
  status text not null default 'setup' check (status in ('setup','waiting','active')), waits_for text check (waits_for in ('risk','hod')), registered_by uuid,
  proposal jsonb, proposed_by uuid, starts_on date, created_at timestamptz not null default now(),
  check (status <> 'active' or (business_unit_id is not null and red is not null and starts_on is not null)));
create index if not exists orm_kris_bu_idx on public.orm_kris(business_unit_id);
create table if not exists public.orm_kri_results (
  id uuid primary key default gen_random_uuid(), kri_id uuid not null references public.orm_kris(id) on delete cascade, period date not null,
  value numeric, comment text, status text not null default 'hod' check (status in ('enter','hod','verify','done')), colour text check (colour in ('green','amber','red')),
  amber numeric, red numeric, file_id uuid references public.workflow_files(id), entered_by uuid, updated_at timestamptz not null default now(), unique (kri_id, period));
create table if not exists public.orm_reports (
  id uuid primary key default gen_random_uuid(), cycle text not null check (cycle in ('monthly','quarterly','half_yearly','yearly')), is_complaint boolean not null, period date not null,
  status text not null default 'so' check (status in ('collecting','so','submitted')), approved_by uuid, figures jsonb, receipt_no text, submitted_on date, file_id uuid references public.workflow_files(id), unique (cycle, is_complaint, period));

create table if not exists public.orm_projects (
  id uuid primary key default gen_random_uuid(), project_no bigint generated always as identity unique, business_unit_id uuid not null references public.business_units(id),
  title text not null, about text not null, manager text not null, golive date not null, live_on date, exception_until date,
  stage text not null default 'assess' check (stage in ('assess','endorse','challenge','compliance','approve','build','prelive','golive','handover','review','signoff','finished')),
  cats jsonb not null default '{}', na jsonb not null default '{}', controls jsonb not null default '[]', created_by uuid not null, updated_at timestamptz not null default now());
create index if not exists orm_projects_bu_idx on public.orm_projects(business_unit_id);
alter table public.orm_risks drop constraint if exists orm_risks_project_id_fkey;
alter table public.orm_risks add constraint orm_risks_project_id_fkey foreign key (project_id) references public.orm_projects(id);

create table if not exists public.orm_business (
  id uuid primary key default gen_random_uuid(), business_no bigint generated always as identity unique, business_unit_id uuid references public.business_units(id),   -- empty = the whole company
  title text not null, reason text not null check (reason in ('Yearly review','Quarterly refresh','New business','Big change','Buying a company')), about text not null, owner text not null, period text not null,
  status text not null default 'draft' check (status in ('draft','hod','risk','compliance','mgmt','published')), version int not null default 1,
  profile jsonb not null default '{}', rules jsonb not null default '[]', risks jsonb not null default '[]', frozen jsonb, last jsonb, published_on date, next_review date, created_by uuid not null, updated_at timestamptz not null default now());
create index if not exists orm_business_bu_idx on public.orm_business(business_unit_id);
create table if not exists public.orm_business_versions (
  business_id uuid not null references public.orm_business(id) on delete cascade, version int not null, record jsonb not null, approved_by uuid not null, approved_at timestamptz not null default now(), primary key (business_id, version));

do $$ declare t text; begin
  foreach t in array array['orm_settings','orm_holidays','orm_risks','orm_risk_controls','orm_risk_versions','orm_events','orm_notices','orm_kris','orm_kri_results','orm_reports','orm_projects','orm_business','orm_business_versions'] loop
    execute format('alter table public.%I enable row level security',t); execute format('revoke all on table public.%I from public, anon, authenticated, service_role',t);
    if t not in ('orm_settings','orm_holidays') then execute format('drop trigger if exists limit_text_length on public.%I',t);
      execute format('create trigger limit_text_length before insert or update on public.%I for each row execute function public.limit_text_length()',t); end if;
  end loop;
end $$;

-- BNM's KRI list (Appendix 16), by type of institution. Banking and insurance complaint KRIs (Tables 67 onward) are not loaded yet.
create or replace function public.orm_load_bnm_kris() returns int language plpgsql security definer set search_path to '' as $$
declare v_type text := (select institution_type from public.client_profile); n int;
begin
  delete from public.orm_kris where type='bnm' and status='setup';   -- not in use yet, so a new type of institution gets its own list
  insert into public.orm_kris(code,name,why,type,limit_by,limit_text,cycle,is_complaint,amber,red,counted_from,unit)
  select 'BNM-'||c,nm,w,'bnm',lb,lt,cy,c like 'C%',null,case when lb='bnm' then 1 end,cf,case c when 'G04' then '%' else '' end from (values
   ('G01','False applications stopped','Applications found to be false and stopped, for example for an account or a facility.','company',null,'monthly','application_near_miss','fi,pii,ma'),
   ('G02','Reprimands from other regulators','Reprimands from other regulators, enforcement agencies or payment system operators.','company',null,'monthly',null,'fi,pii'),
   ('G03','New court cases against the company','New cases where the company received a letter of demand in the quarter.','company',null,'quarterly',null,'fi,pii,ma,pso'),
   ('G04','Staff attrition rate','Permanent staff who left in the quarter, divided by staff at the start of the quarter.','company',null,'quarterly',null,'fi,pii,ma'),
   ('G05','Freeze order names without an earlier STR','Customers named in freeze orders who had no suspicious transaction report before.','company',null,'quarterly',null,'fi,pii,ma'),
   ('G06','New audit findings','Findings from internal or external audit, not raised in the last three years.','company',null,'quarterly','audit_findings','fi,pii,ma,pso'),
   ('G07','New court cases on Shariah non-compliance','New cases with a Shariah non-compliance angle.','company',null,'half_yearly',null,'fi,pii'),
   ('G08','New Shariah-related complaints','Customer complaints on possible Shariah non-compliance.','company',null,'half_yearly',null,'fi,pii'),
   ('T01','Critical services down longer than the recovery time','Times a critical service was down longer than its recovery time objective (RTO).','value','Recovery time objective, set by the company for each service','monthly','downtime_events','fi,pii,ma,pso'),
   ('T02','Network use above 80%','Times network use went above 80%. It can be an early sign of a denial-of-service attack.','bnm','80% of capacity, set by BNM','monthly',null,'fi,pii,ma,pso'),
   ('T03','Slow response from critical services','Times the response time went beyond the agreed service level.','value','Service level (SLA), set by the company for each service','monthly',null,'fi,pii,ma,pso'),
   ('T04','Hacking attempts on IT systems','Attempts such as scans, malware found, phishing aimed at staff, and attacks stopped.','company',null,'monthly',null,'fi,pii,ma,pso'),
   ('T05','Storage or memory use above 80%','Times a critical system used more than 80% of its storage or memory.','bnm','80%, set by BNM','quarterly',null,'fi,pii,ma,pso'),
   ('T06','Batch overruns','Times a batch job on a critical system ran over its time.','company',null,'quarterly',null,'fi,pii,ma,pso'),
   ('T07','Failed disaster recovery tests','Failed disaster recovery tests for critical systems.','company',null,'yearly',null,'fi,pii,ma,pso'),
   ('T08','Disaster recovery tests not done','Disaster recovery tests planned for the year but not done.','company',null,'yearly',null,'fi,pii,ma,pso'),
   ('T09','Core system maintenance not done','Scheduled maintenance of core systems that was not done.','company',null,'yearly',null,'fi,pii,ma,pso'),
   ('T10','Reporting or updating errors of critical systems','Material errors in figures or customer records caused by a system, not by a person.','company',null,'yearly',null,'fi,pii,ma,pso'),
   ('T11','Critical systems past end of life','Critical systems with parts the maker no longer supports, in production and disaster recovery.','company',null,'quarterly',null,'fi,pii,ma,pso'),
   ('T12','Critical systems on unsecured versions','Critical systems on software with known weaknesses not yet patched.','company',null,'quarterly',null,'fi,pii,ma,pso'),
   ('C01','New complaints on sales and marketing','Complaints on mis-selling or misleading conduct.','company',null,'half_yearly',null,'pii,ma'),
   ('C02','New complaints on services','Complaints on delay, no response or unprofessional service.','company',null,'half_yearly',null,'pii,ma'),
   ('C03','New complaints on operations','Complaints on processing errors, refunds, settlement delay or systems offline.','company',null,'half_yearly',null,'pii,ma'),
   ('C04','New complaints on products','Complaints that a product does not meet the need or the agreed terms.','company',null,'half_yearly',null,'pii,ma'),
   ('C05','New complaints on fees and charges','Complaints on unfair or undisclosed fees.','company',null,'half_yearly',null,'pii,ma'),
   ('C06','All complaints received','All complaints from clients of the payment system.','company',null,'half_yearly',null,'pso')
  ) k(c,nm,w,lb,lt,cy,cf,ap)
  where case when v_type in ('bank','islamic_bank','insurer','takaful_operator','dfi') then 'fi' when v_type='emoney_issuer' then 'pii' when v_type='payment_operator' then 'pso' else 'none' end = any(string_to_array(ap,','))
  on conflict (code) do nothing;
  get diagnostics n = row_count; return n;
end $$;
revoke all on function public.orm_load_bnm_kris() from public, anon, authenticated, service_role;

-- 3. Rules the server decides --------------------------------------------------------------------------
create or replace function public.orm_event_rules(p_kind text, p_class text, p_detected date, p_confirmed date, p_tabled date, p_loss numeric, p_impact text, p_new_mo boolean)
returns jsonb language sql stable security definer set search_path to '' as $$
  with w as (select 'Starts when Risk confirms the event'::text t), next15 as (select (date_trunc('month',p_detected)+interval '1 month 14 days')::date d), r(why,rule,date,ref,wait) as (
    select case p_kind when 'cyber' then 'Cyber incident' else 'Critical system failure' end,'14 days after confirmation',p_confirmed+14,'Table 3',case when p_confirmed is null then w.t end from w where (p_kind in ('cyber','downtime') and p_class='actual') or (p_kind='cyber' and p_class='near_miss')
    union all select 'Robbery','1 working day after confirmation',public.orm_add_working_days(p_confirmed,1),'Table 3',case when p_confirmed is null then w.t end from w where p_kind='robbery' and p_class<>'potential'
    union all select 'Customer information breach','1 working day after the investigation goes to the Board',public.orm_add_working_days(p_tabled,1),'Table 3',case when p_tabled is null then 'Starts when the investigation is tabled to the Board' end where p_kind='breach' and p_class='actual'
    union all select 'Shariah matter detected','1 working day after confirmation',public.orm_add_working_days(p_confirmed,1),'Table 3',case when p_confirmed is null then w.t end from w where p_kind='shariah'
    union all select 'Payment fraud','15th of the month after detection',d,'Table 3',null from next15 where p_kind='payment_fraud' and p_class<>'potential'
    union all select 'Fraud, not payment related','15th of the month after detection',d,'Table 3',null from next15 where p_kind='other_fraud'
    union all select case when p_loss>0 then 'Other actual loss' else 'No money lost, but the impact is medium or high' end,'15th of the month after detection',d,'Table 3',null from next15 where p_kind='other' and p_class='actual' and (p_loss>0 or p_impact in ('medium','high'))
    union all select 'High reputational impact','1 working day after confirmation',public.orm_add_working_days(p_confirmed,1),'Table 2',case when p_confirmed is null then w.t end from w where p_impact='high' and p_class='actual'
    union all select 'Loss of RM 1 million or more','2 working days after confirmation',public.orm_add_working_days(p_confirmed,2),'Table 2',case when p_confirmed is null then w.t end from w where p_loss>=1000000 and p_class<>'near_miss'
    union all select 'New modus operandi, not seen in 3 years','2 working days after confirmation',public.orm_add_working_days(p_confirmed,2),'Table 2',case when p_confirmed is null then w.t end from w where p_new_mo)
  select coalesce(jsonb_agg(jsonb_build_object('why',why,'rule',rule,'date',date,'ref',ref,'wait',wait) order by date nulls last),'[]') from r $$;
create or replace function public.orm_rules_of(e public.orm_events) returns jsonb language sql stable security definer set search_path to '' as $$
  select public.orm_event_rules(e.kind,e.class,e.detected_on,e.confirmed_on,e.tabled_on,case when e.class='actual' then e.gross else e.potential end,e.impact,e.new_mo) $$;
create or replace function public.orm_event_verifier(p_kind text) returns text language sql immutable set search_path to '' as $$ select case when p_kind in ('breach','shariah') then 'compliance' else 'risk' end $$;

-- Green, amber or red. Three ambers in a row count as red.
create or replace function public.orm_colour(p_value numeric, p_amber numeric, p_red numeric, p_low boolean, p_before text[]) returns text language sql immutable set search_path to '' as $$
  select case when p_value is null or p_red is null then null when case when p_low then p_value<=p_red else p_value>=p_red end then 'red'
    when p_amber is not null and case when p_low then p_value<=p_amber else p_value>=p_amber end then case when p_before[1:2]=array['amber','amber'] then 'red' else 'amber' end else 'green' end $$;

create or replace function public.orm_period_start(p_cycle text, p_day date) returns date language sql immutable set search_path to '' as $$
  select case p_cycle when 'monthly' then date_trunc('month',p_day) when 'quarterly' then date_trunc('quarter',p_day)
    when 'half_yearly' then date_trunc('year',p_day)+case when extract(month from p_day)>6 then interval '6 months' else interval '0' end else date_trunc('year',p_day) end::date $$;
create or replace function public.orm_period_next(p_cycle text, p_start date, p_n int default 1) returns date language sql immutable set search_path to '' as $$
  select (p_start + p_n*case p_cycle when 'monthly' then interval '1 month' when 'quarterly' then interval '3 months' when 'half_yearly' then interval '6 months' else interval '1 year' end)::date $$;
create or replace function public.orm_period_label(p_cycle text, p date) returns text language sql immutable set search_path to '' as $$
  select case p_cycle when 'monthly' then to_char(p,'Mon') when 'quarterly' then 'Q'||extract(quarter from p) when 'half_yearly' then 'H'||case when extract(month from p)>6 then 2 else 1 end else 'Year' end||' '''||to_char(p,'YY') $$;
-- ORR Table 5: the 15th after the period; the 28th for complaint KRIs.
create or replace function public.orm_period_due(p_cycle text, p date, p_complaint boolean) returns date language sql immutable set search_path to '' as $$
  select public.orm_period_next(p_cycle,p)+case when p_complaint then 27 else 14 end $$;
-- The period people work on: the last one until it is finished and its date has passed, then the current one.
create or replace function public.orm_open_period(p_cycle text, p_starts date, p_complaint boolean, p_last_done boolean) returns date language sql stable security definer set search_path to '' as $$
  select case when prev < p_starts then cur when not coalesce(p_last_done,false) or public.malaysia_today() <= public.orm_period_due(p_cycle,prev,p_complaint) then prev else cur end
    from (select public.orm_period_start(p_cycle,public.malaysia_today()) cur) c, lateral (select public.orm_period_next(p_cycle,cur,-1) prev) x $$;
create or replace function public.orm_kri_period(k public.orm_kris) returns date language sql stable security definer set search_path to '' as $$
  select public.orm_open_period(k.cycle,k.starts_on,k.is_complaint,exists (select 1 from public.orm_kri_results r where r.kri_id=k.id and r.status='done' and r.period=public.orm_period_next(k.cycle,public.orm_period_start(k.cycle,public.malaysia_today()),-1))) $$;

-- A control tested in Compliance (CET) brings its result here, so one control is never rated two ways (DEC-019).
create or replace function public.orm_control_result(c public.orm_risk_controls) returns jsonb language sql stable security definer set search_path to '' as $$
  select case when c.cet_schedule_id is null then jsonb_build_object('test',c.result,'on',c.tested_on,'by','Risk')
    else coalesce((select jsonb_build_object('test',t.status,'on',(t.reviewed_at at time zone 'Asia/Kuala_Lumpur')::date,'by','Compliance') from public.cet_tests t where t.schedule_id=c.cet_schedule_id and t.status in ('passed','failed') order by t.reviewed_at desc limit 1),
      jsonb_build_object('test','not_tested','on',null,'by','Compliance')) end $$;

-- 4. Who may act ----------------------------------------------------------------------------------------
create or replace function public.orm_need(variadic p_roles text[]) returns void language plpgsql stable security definer set search_path to '' as $$
begin
  perform public.require_app_permission('page:orm');
  if not public.current_app_role() = any(p_roles) then raise exception 'Access denied: this step belongs to %', array_to_string(array(select case r when 'bu_maker' then 'the BU owner' when 'bu_head' then 'the HOD' when 'risk_officer' then 'Risk'
     when 'management_approver' then 'the Management approver' when 'orr_approver' then 'the BNM report approver' when 'orr_submitter' then 'the BNM report submitter' when 'head_compliance' then null else 'Compliance' end from unnest(p_roles) r),' or ') using errcode='insufficient_privilege'; end if;
end $$;
create or replace function public.orm_need_unit(p_bu uuid) returns void language plpgsql stable security definer set search_path to '' as $$
begin if public.is_unit_user() and public.current_app_bu() is distinct from p_bu then raise exception 'Access denied: this belongs to another Business Unit' using errcode='insufficient_privilege'; end if; end $$;
-- Nobody approves their own work: not the person who sent it, nor the person who did the step before.
create or replace function public.orm_new_person(p_type text, p_id uuid) returns void language plpgsql stable security definer set search_path to '' as $$
begin
  if auth.uid() in ((select d.actor_user_id from public.workflow_decisions d where d.entity_type=p_type and d.entity_id=p_id and d.decision='submitted' order by d.id desc limit 1),
                    (select d.actor_user_id from public.workflow_decisions d where d.entity_type=p_type and d.entity_id=p_id and d.decision in ('submitted','approved','approved_as_exception','verified','reviewed') order by d.id desc limit 1)) then
    raise exception 'Segregation of duties: another person must do this step' using errcode='check_violation'; end if;
end $$;
create or replace function public.orm_text(p jsonb, p_key text, p_label text, p_max int default 4000) returns text language plpgsql immutable set search_path to '' as $$
declare v text := public.clean_text(p->>p_key);
begin if v is null and p_label is not null then raise exception '% is required', p_label; end if; if length(v)>p_max then raise exception 'The text is too long. Use up to % characters', p_max; end if; return v; end $$;
create or replace function public.orm_number(p jsonb, p_key text, p_label text) returns numeric language plpgsql immutable set search_path to '' as $$
declare v numeric;
begin
  if public.clean_text(p->>p_key) is null then return null; end if;
  begin v := (p->>p_key)::numeric; exception when others then raise exception '% must be a number', p_label; end;
  if v = 'NaN' or v < 0 or v >= 1e14 then raise exception '% must be 0 or more', p_label; end if; return round(v,2);
end $$;
create or replace function public.orm_date(p jsonb, p_key text) returns date language plpgsql stable set search_path to '' as $$
begin return nullif(p->>p_key,'')::date; exception when others then raise exception 'A date is not valid'; end $$;

-- 5. Loss events -----------------------------------------------------------------------------------------
create or replace function public.orm_open_issue(p_title text, p_bu uuid, p_severity text, p_verifier text, p_tags text[], p_type text, p_id uuid, p_ref text, p_why text) returns uuid language plpgsql security definer set search_path to '' as $$
declare v uuid;
begin
  select id into v from public.control_issues where source_type=p_type and source_id=p_id and status<>'closed' limit 1;
  if v is not null then return v; end if;
  insert into public.control_issues(title,tags,severity,is_repeat,business_unit_id,fail_comment,created_by,verifier,source_type,source_id,source_ref)
  values (left(p_title,300),p_tags,p_severity,exists (select 1 from public.control_issues where source_type=p_type and source_id=p_id),p_bu,p_why,auth.uid(),p_verifier,p_type,p_id,p_ref) returning id into v;
  perform public.workflow_log('control_issue',v,'system','created',p_why,jsonb_build_object('source',p_ref,'severity',p_severity)); return v;
end $$;

create or replace function public.orm_report_event_v1(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare e public.orm_events%rowtype; v_loss numeric := coalesce(public.orm_number(p,'loss','The loss'),0); v_bu uuid; v_day date := coalesce(public.orm_date(p,'detected'),public.malaysia_today());
begin
  perform public.require_app_permission('page:orm');
  select id into v_bu from public.business_units where name=p->>'bu' and is_active; if v_bu is null then raise exception 'Choose an active Business Unit'; end if;
  perform public.require_date(v_day,public.malaysia_today()-3650,public.malaysia_today(),'The detection date');
  if coalesce(public.orm_date(p,'occurred'),v_day) > v_day then raise exception 'The event cannot happen after it was detected'; end if;
  insert into public.orm_events(business_unit_id,title,what,kind,class,is_ongoing,customer_info,occurred_on,detected_on,gross,potential,reported_by)
  values (v_bu,public.orm_text(p,'title','A title',200),public.orm_text(p,'what',null),p->>'kind',p->>'cls',coalesce((p->>'ongoing')::boolean,false),coalesce((p->>'customer')::boolean,false),coalesce(public.orm_date(p,'occurred'),v_day),v_day,
    case when p->>'cls'='actual' then v_loss else 0 end,case when p->>'cls'='actual' then 0 else v_loss end,auth.uid()) returning * into e;
  insert into public.orm_notices(event_id,key) select e.id,k from (values ('cyber',e.kind='cyber'),('critical',e.kind in ('robbery','downtime','breach')),('mcipd',e.kind='breach' or e.customer_info)) n(k,need) where need;
  perform public.workflow_log('orm_event',e.id,'reported','reported',null);
  return jsonb_build_object('ok',true,'id',e.id);
end $$;

create or replace function public.orm_event_v1(p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare e public.orm_events%rowtype; v_check text; v_step text; v_file uuid; g numeric; v_risk uuid; v_note text := public.clean_text(p->>'comment'); v_roles text[]; v_next text; v_rules jsonb; v_issue uuid;
begin
  perform public.require_app_permission('page:orm');
  select * into e from public.orm_events where id=p_id for update; if not found then raise exception 'Loss event not found'; end if;
  perform public.orm_need_unit(e.business_unit_id);
  v_check := public.orm_event_verifier(e.kind); v_roles := case v_check when 'risk' then array['risk_officer'] else array['compliance_manager','head_compliance'] end;
  if p_action='record' then
    perform public.orm_need('bu_maker'); if e.status<>'recording' then raise exception 'This event is not waiting for the BU owner'; end if;
    g := coalesce(public.orm_number(p,'gross','The loss'),0);
    if e.class='actual' and coalesce(public.orm_number(p,'ins','Insurance'),0)+coalesce(public.orm_number(p,'oth','Other recovery'),0) > g then raise exception 'The money recovered is more than the gross loss. Check the amounts'; end if;
    if coalesce(p->>'impact','') not in ('low','medium','high') then raise exception 'Choose the impact other than money'; end if;
    if coalesce(p->>'type','') not in ('People','Processes','Systems','External events') then raise exception 'Choose the main cause'; end if;
    if nullif(p->>'risk','') is not null then select id into v_risk from public.orm_risks where id=(p->>'risk')::uuid and business_unit_id=e.business_unit_id; if v_risk is null then raise exception 'Choose a risk of this Business Unit'; end if; end if;
    if greatest(public.orm_date(p,'pl'),public.orm_date(p,'prov')) > public.malaysia_today() then raise exception 'A booking date cannot be in the future'; end if;
    if p_file is not null then v_file := public.accept_workflow_file(p_file,'orm_event',e.id,e.business_unit_id); end if;
    update public.orm_events set gross=case when class='actual' then g else 0 end, potential=case when class='actual' then 0 else g end, insurance=case when class='actual' then coalesce(public.orm_number(p,'ins','Insurance'),0) else 0 end,
      other_recovery=case when class='actual' then coalesce(public.orm_number(p,'oth','Other recovery'),0) else 0 end, impact=p->>'impact', cause_type=p->>'type', cause=public.orm_text(p,'cause','The cause'), action=public.orm_text(p,'action','The prevention'),
      pl_on=public.orm_date(p,'pl'), provision_on=public.orm_date(p,'prov'), is_ongoing=coalesce((p->>'ongoing')::boolean,false), new_mo=coalesce((p->>'newMo')::boolean,false), risk_id=v_risk, file_id=coalesce(v_file,file_id), is_recorded=true, status='hod', updated_at=now() where id=e.id returning * into e;
    perform public.workflow_log('orm_event',e.id,'bu','submitted',null,jsonb_build_object('gross',e.gross,'potential',e.potential,'insurance',e.insurance,'other',e.other_recovery,'impact',e.impact));
    if e.impact<>'low' or g >= (select issue_from_loss from public.orm_settings) then
      v_issue := public.orm_open_issue('Fix the cause: '||e.title,e.business_unit_id,case when e.impact='high' or g>=1000000 then 'high' else 'medium' end,v_check,
        array['Loss event']||case e.kind when 'breach' then array['Customer information breach'] when 'shariah' then array['Shariah non-compliance'] else '{}'::text[] end,'orm_event',e.id,public.orm_ref('LE',e.event_no),'Opened by rule from '||public.orm_ref('LE',e.event_no)||'. '||e.cause); end if;
    return jsonb_build_object('ok',true,'issue',v_issue);
  elsif p_action in ('approve','return_hod') then
    perform public.orm_need('bu_head'); if e.status<>'hod' then raise exception 'This event is not waiting for the HOD'; end if;
    if p_action='return_hod' then perform public.require_comment(v_note,'return an event'); else perform public.orm_new_person('orm_event',e.id); end if;
    v_next := case p_action when 'approve' then 'verify' else 'recording' end; v_step := 'hod';
  elsif p_action='confirm' then
    perform public.orm_need(variadic v_roles); if e.confirmed_on is not null or e.status in ('submitted','closed') then raise exception 'This event is already confirmed'; end if;
    perform public.require_date(public.orm_date(p,'date'),e.detected_on,public.malaysia_today(),'The confirmation date');
    update public.orm_events set confirmed_on=public.orm_date(p,'date'), updated_at=now() where id=e.id;
    perform public.workflow_log('orm_event',e.id,v_check,'confirmed',v_note,jsonb_build_object('confirmed_on',p->>'date')); return jsonb_build_object('ok',true);
  elsif p_action='tabled' then
    perform public.orm_need('compliance_manager','head_compliance'); if e.kind<>'breach' or e.tabled_on is not null then raise exception 'This date is already recorded or not needed'; end if;
    perform public.require_date(public.orm_date(p,'date'),e.detected_on,public.malaysia_today(),'The Board date');
    update public.orm_events set tabled_on=public.orm_date(p,'date'), updated_at=now() where id=e.id;
    perform public.workflow_log('orm_event',e.id,'compliance','board_date',v_note,jsonb_build_object('tabled_on',p->>'date')); return jsonb_build_object('ok',true);
  elsif p_action='notice' then
    perform public.orm_need('risk_officer','compliance_manager','head_compliance'); perform public.require_comment(p->>'how','record how BNM was told');
    update public.orm_notices set done_at=now(), done_by=auth.uid(), how=public.clean_text(p->>'how') where event_id=e.id and key=p->>'key' and done_at is null; if not found then raise exception 'This notice is already recorded'; end if;
    perform public.workflow_log('orm_event',e.id,case when public.current_app_role()='risk_officer' then 'risk' else 'compliance' end,'bnm_told',p->>'how',jsonb_build_object('notice',p->>'key')); return jsonb_build_object('ok',true);
  elsif p_action in ('verify','return_check') then
    perform public.orm_need(variadic v_roles); if e.status<>'verify' then raise exception 'This event is not waiting for this check'; end if; v_step := v_check;
    if p_action='return_check' then perform public.require_comment(v_note,'return an event'); v_next := 'recording';
    else
      if e.confirmed_on is null then raise exception 'Confirm the event first'; end if;
      perform public.orm_new_person('orm_event',e.id); v_rules := public.orm_rules_of(e);
      if e.kind='breach' and e.class='actual' and e.tabled_on is null then raise exception 'Record the date the investigation went to the Board first'; end if;
      v_next := case when jsonb_array_length(v_rules)>0 then 're' else 'closed' end; end if;
  else raise exception 'Unknown action'; end if;
  update public.orm_events set status=v_next, updated_at=now() where id=e.id;
  perform public.workflow_log('orm_event',e.id,v_step,case when p_action='approve' then 'approved' when p_action='verify' then 'verified' else 'returned' end,v_note);
  return jsonb_build_object('ok',true,'status',v_next);
end $$;

-- 6. KRIs ------------------------------------------------------------------------------------------------
create or replace function public.orm_check_limits(p_amber numeric, p_red numeric, p_low boolean) returns void language plpgsql immutable set search_path to '' as $$
begin if p_amber is null or p_red is null then raise exception 'Enter both limits'; end if;
  if p_low and not p_red<p_amber then raise exception 'Red must be lower than amber, because lower is worse'; end if; if not p_low and not p_red>p_amber then raise exception 'Red must be higher than amber'; end if; end $$;

create or replace function public.orm_register_kri_v1(p jsonb) returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_bu uuid; v_risk uuid; k public.orm_kris%rowtype; v_byrisk boolean; v_low boolean := coalesce((p->>'low')::boolean,false); a numeric := public.orm_number(p,'amber','Amber'); r numeric := public.orm_number(p,'red','Red'); v_name text := public.orm_text(p,'name','The name',200); v_dup text;
begin
  perform public.orm_need('bu_maker','risk_officer'); v_byrisk := public.current_app_role()='risk_officer';
  select id into v_bu from public.business_units where name=p->>'bu' and is_active; if v_bu is null then raise exception 'Choose an active Business Unit'; end if; perform public.orm_need_unit(v_bu);
  perform public.orm_check_limits(a,r,v_low);
  select id into v_risk from public.orm_risks where id=nullif(p->>'risk','')::uuid and business_unit_id=v_bu; if v_risk is null then raise exception 'Choose a risk of this Business Unit'; end if;
  perform pg_catalog.pg_advisory_xact_lock(hashtext('orm_kri_code'));
  select code into v_dup from public.orm_kris where lower(name)=lower(v_name) limit 1; if v_dup is not null then raise exception 'This name is already used by %', v_dup; end if;
  insert into public.orm_kris(code,name,why,type,cycle,business_unit_id,unit,amber,red,lower_is_worse,source,risk_id,status,waits_for,registered_by)
  values ('KRI-'||lpad((select coalesce(max(substr(code,5)::int),0)+1 from public.orm_kris where type='own')::text,3,'0'),v_name,public.orm_text(p,'why','What it warns about'),'own',p->>'cycle',v_bu,coalesce(p->>'unit',''),a,r,v_low,public.orm_text(p,'source','The source'),v_risk,'waiting',case when v_byrisk then 'hod' else 'risk' end,auth.uid()) returning * into k;
  perform public.workflow_log('orm_kri',k.id,'register','submitted',public.orm_text(p,'reason','The reason for the limits'),jsonb_build_object('amber',a,'red',r)); return jsonb_build_object('ok',true,'id',k.id);
end $$;

create or replace function public.orm_kri_v1(p_id uuid, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare k public.orm_kris%rowtype; r public.orm_kri_results%rowtype; v_note text := public.clean_text(p->>'comment'); v numeric; v_period date; v_col text; v_file uuid; v_bu uuid; v_issue uuid; v_before text[]; a numeric; d numeric;
begin
  perform public.require_app_permission('page:orm');
  select * into k from public.orm_kris where id=p_id for update; if not found then raise exception 'KRI not found'; end if;
  if k.business_unit_id is not null then perform public.orm_need_unit(k.business_unit_id); end if;
  if p_action='setup' then   -- a BNM KRI gets its owner and limits
    perform public.orm_need('risk_officer'); if k.status<>'setup' then raise exception 'This KRI is already in use'; end if;
    select id into v_bu from public.business_units where name=p->>'bu' and is_active; if v_bu is null then raise exception 'Choose an active Business Unit'; end if;
    if k.limit_by<>'bnm' then a := public.orm_number(p,'amber','Amber'); d := public.orm_number(p,'red','Red'); perform public.orm_check_limits(a,d,false); else d := 1; end if;
    update public.orm_kris set business_unit_id=v_bu, amber=a, red=d, status='active', starts_on=public.orm_period_start(cycle,public.malaysia_today()), registered_by=auth.uid() where id=k.id;
    perform public.workflow_log('orm_kri',k.id,'limits','set_up',v_note,jsonb_build_object('amber',a,'red',d)); return jsonb_build_object('ok',true);
  elsif p_action in ('accept','reject') then
    if k.status<>'waiting' then raise exception 'This KRI is not waiting for approval'; end if;
    if k.waits_for='risk' then perform public.orm_need('risk_officer'); else perform public.orm_need('bu_head'); end if;
    if k.registered_by=auth.uid() then raise exception 'Segregation of duties: another person must do this step' using errcode='check_violation'; end if;
    if p_action='reject' then perform public.require_comment(v_note,'reject a KRI'); perform public.workflow_log('orm_kri',k.id,'accept','rejected',v_note,to_jsonb(k)); delete from public.orm_kris where id=k.id; return jsonb_build_object('ok',true); end if;
    update public.orm_kris set status='active', waits_for=null, starts_on=public.orm_period_start(cycle,public.malaysia_today()) where id=k.id;
    perform public.workflow_log('orm_kri',k.id,'accept','approved',v_note); return jsonb_build_object('ok',true);
  end if;
  if k.status<>'active' then raise exception 'This KRI is not in use yet'; end if;
  if p_action='propose' then
    perform public.orm_need('bu_maker'); if k.limit_by='bnm' then raise exception 'BNM sets this limit. The company cannot change it'; end if; if k.proposal is not null then raise exception 'A proposal is already waiting for Risk'; end if;
    a := public.orm_number(p,'amber','Amber'); d := public.orm_number(p,'red','Red'); perform public.orm_check_limits(a,d,k.lower_is_worse); perform public.require_comment(p->>'reason','propose new limits');
    update public.orm_kris set proposal=jsonb_build_object('amber',a,'red',d,'reason',public.clean_text(p->>'reason')), proposed_by=auth.uid() where id=k.id;
    perform public.workflow_log('orm_kri',k.id,'limits','proposed',p->>'reason',jsonb_build_object('amber',a,'red',d)); return jsonb_build_object('ok',true);
  elsif p_action in ('limits_yes','limits_no') then
    perform public.orm_need('risk_officer'); if k.proposal is null then raise exception 'There is no proposal'; end if; if k.proposed_by=auth.uid() then raise exception 'Segregation of duties: another person must do this step' using errcode='check_violation'; end if;
    update public.orm_kris set amber=case when p_action='limits_yes' then (k.proposal->>'amber')::numeric else amber end, red=case when p_action='limits_yes' then (k.proposal->>'red')::numeric else red end, proposal=null, proposed_by=null where id=k.id;
    perform public.workflow_log('orm_kri',k.id,'limits',case p_action when 'limits_yes' then 'approved' else 'rejected' end,k.proposal->>'reason',jsonb_build_object('from',jsonb_build_object('amber',k.amber,'red',k.red),'to',k.proposal)); return jsonb_build_object('ok',true);
  end if;
  v_period := public.orm_kri_period(k);
  select * into r from public.orm_kri_results where kri_id=k.id and period=v_period for update;
  if p_action='enter' then
    perform public.orm_need('bu_maker'); if r.id is not null and r.status<>'enter' then raise exception 'The figure for this period was already sent'; end if;
    v := public.orm_number(p,'value','The figure'); if v is null then raise exception 'Enter the figure. If nothing happened, enter 0'; end if;
    select array_agg(q.colour) into v_before from (select x.colour from public.orm_kri_results x where x.kri_id=k.id and x.status='done' and x.period<v_period order by x.period desc limit 2) q;
    v_col := public.orm_colour(v,k.amber,k.red,k.lower_is_worse,v_before);
    if v_col in ('amber','red') and v_note is null then raise exception 'A comment is needed when the result is amber or red'; end if;
    insert into public.orm_kri_results(kri_id,period,value,comment,status,colour,amber,red,entered_by) values (k.id,v_period,v,v_note,'hod',v_col,k.amber,k.red,auth.uid())
      on conflict (kri_id,period) do update set value=excluded.value,comment=excluded.comment,status='hod',colour=excluded.colour,amber=excluded.amber,red=excluded.red,entered_by=auth.uid(),updated_at=now() returning * into r;
    if p_file is not null then v_file := public.accept_workflow_file(p_file,'orm_result',r.id,k.business_unit_id); update public.orm_kri_results set file_id=v_file where id=r.id; end if;
    perform public.workflow_log('orm_result',r.id,'bu','submitted',v_note,jsonb_build_object('period',v_period,'value',v,'colour',v_col)); return jsonb_build_object('ok',true,'colour',v_col);
  end if;
  if r.id is null then raise exception 'No figure has been entered yet'; end if;
  if p_action in ('approve','return_hod') then perform public.orm_need('bu_head'); if r.status<>'hod' then raise exception 'This figure is not waiting for the HOD'; end if;
  elsif p_action in ('verify','return_risk') then perform public.orm_need('risk_officer');
    if not (r.status='verify' or (p_action='return_risk' and r.status='done')) then raise exception 'This figure is not waiting for Risk'; end if;
    if r.status='done' and k.type='bnm' and exists (select 1 from public.orm_reports o where o.cycle=k.cycle and o.is_complaint=k.is_complaint and o.period=r.period and o.status<>'collecting') then raise exception 'The BNM report for this period is already approved'; end if;
  else raise exception 'Unknown action'; end if;
  if p_action like 'return%' then perform public.require_comment(v_note,'return a figure'); else perform public.orm_new_person('orm_result',r.id); end if;
  update public.orm_kri_results set status=case p_action when 'approve' then 'verify' when 'verify' then 'done' else 'enter' end, updated_at=now() where id=r.id;
  if p_action='verify' and r.colour='red' then
    v_issue := public.orm_open_issue(k.name||case when k.lower_is_worse then ': below the limit' else ': above the limit' end,k.business_unit_id,'high','risk',array['KRI breach'],'orm_kri',k.id,k.code,
      case when public.orm_colour(r.value,null,r.red,k.lower_is_worse,null)='red' then 'Opened by rule: a red KRI always opens an issue.' else 'Opened by rule: three ambers in a row count as red.' end||' '||public.orm_period_label(k.cycle,r.period)||': '||r.value::float8||k.unit); end if;
  perform public.workflow_log('orm_result',r.id,case when p_action in ('approve','return_hod') then 'hod' else 'risk' end,case p_action when 'approve' then 'approved' when 'verify' then 'verified' else 'returned' end,v_note,jsonb_build_object('period',r.period,'issue',v_issue));
  return jsonb_build_object('ok',true,'issue',v_issue);
end $$;

-- 7. BNM reports: one person approves, another submits. The system only keeps the receipt -----------------------
create or replace function public.orm_kri_report_list() returns table(cycle text, is_complaint boolean, period date, due date, status text, id uuid, figures jsonb, ready boolean) language sql stable security definer set search_path to '' as $$
  with g as (select k.cycle,k.is_complaint,min(k.starts_on) s from public.orm_kris k where k.type='bnm' and k.status='active' group by 1,2),
  p as (select g.cycle,g.is_complaint,public.orm_open_period(g.cycle,g.s,g.is_complaint,exists (select 1 from public.orm_reports o where o.cycle=g.cycle and o.is_complaint=g.is_complaint and o.status='submitted' and o.period=public.orm_period_next(g.cycle,public.orm_period_start(g.cycle,public.malaysia_today()),-1))) period from g
        union select o.cycle,o.is_complaint,o.period from public.orm_reports o)
  select p.cycle,p.is_complaint,p.period,public.orm_period_due(p.cycle,p.period,p.is_complaint),coalesce(o.status,'collecting'),o.id,
    coalesce(o.figures,f.j),coalesce(f.ok,false) and public.malaysia_today()>=public.orm_period_next(p.cycle,p.period)
   from p left join public.orm_reports o on o.cycle=p.cycle and o.is_complaint=p.is_complaint and o.period=p.period and o.status<>'collecting'
   left join lateral (select jsonb_agg(jsonb_build_object('id',k.id,'no',k.code,'name',k.name,'unit',k.unit,'value',r.value,'status',coalesce(r.status,'enter')) order by k.code) j, bool_and(coalesce(r.status,'')='done') ok
     from public.orm_kris k left join public.orm_kri_results r on r.kri_id=k.id and r.period=p.period where k.type='bnm' and k.status='active' and k.cycle=p.cycle and k.is_complaint=p.is_complaint and k.starts_on<=p.period) f on true $$;

create or replace function public.orm_bnm_v1(p_kind text, p_key text, p_action text, p jsonb default '{}', p_file jsonb default null) returns jsonb language plpgsql security definer set search_path to '' as $$
declare e public.orm_events%rowtype; o public.orm_reports%rowtype; q record; v_note text := public.clean_text(p->>'comment'); v_id uuid; v_type text; v_stage text; v_file uuid; v_on date; v_receipt text;
begin
  if p_action='submit' then perform public.orm_need('orr_submitter'); elsif p_action in ('approve','return') then perform public.orm_need('orr_approver'); else raise exception 'Unknown action'; end if;
  if p_action='return' then perform public.require_comment(v_note,'return a report'); end if;
  if p_kind='event' then
    select * into e from public.orm_events where id=p_key::uuid for update; if not found then raise exception 'Loss event not found'; end if; v_id := e.id; v_type := 'orm_event'; v_stage := e.status;
  else
    perform pg_catalog.pg_advisory_xact_lock(hashtext('orm_report'||p_key));
    select * into q from public.orm_kri_report_list() l where l.cycle||'|'||l.is_complaint||'|'||l.period = p_key; if not found then raise exception 'Report not found'; end if;
    v_type := 'orm_report'; v_id := q.id; v_stage := case when q.status='collecting' then case when q.ready then 're' else 'prepare' end else q.status end;
  end if;
  if p_action in ('approve','return') and v_stage<>'re' and not (p_action='return' and v_stage='so' and p_kind='kri') then
    raise exception '%', case when v_stage='prepare' then case when public.malaysia_today()<public.orm_period_next(q.cycle,q.period) then 'The period has not ended yet' else 'Some figures are missing or not verified' end else 'This report is not waiting for approval' end; end if;
  if p_action='submit' and v_stage<>'so' then raise exception 'This report is not ready to submit'; end if;
  if p_action='approve' then
    if p_kind='event' then perform public.orm_new_person('orm_event',e.id);
      if exists (select 1 from public.orm_notices n where n.event_id=e.id and n.done_at is null) then raise exception 'An urgent notice to BNM is not recorded yet'; end if;
      update public.orm_events set status='so',updated_at=now() where id=e.id;
    else insert into public.orm_reports(cycle,is_complaint,period,status,approved_by,figures) values (q.cycle,q.is_complaint,q.period,'so',auth.uid(),q.figures)
        on conflict (cycle,is_complaint,period) do update set status='so',approved_by=auth.uid(),figures=excluded.figures returning id into v_id; end if;
    perform public.workflow_log(v_type,v_id,'re','approved',v_note);
  elsif p_action='return' then
    if p_kind='event' then update public.orm_events set status='verify',updated_at=now() where id=e.id;
    else if v_id is null then raise exception 'Ask Risk to return the figure in the KRI'; end if; update public.orm_reports set status='collecting',figures=null,approved_by=null where id=v_id; end if;
    perform public.workflow_log(v_type,v_id,'re','returned',v_note);
  else
    if (select d.actor_user_id from public.workflow_decisions d where d.entity_type=v_type and d.entity_id=v_id and d.step='re' and d.decision='approved' order by d.id desc limit 1)=auth.uid() then raise exception 'Segregation of duties: another person must submit' using errcode='check_violation'; end if;
    v_receipt := public.orm_text(p,'receipt','The receipt number',100); v_on := public.orm_date(p,'date'); perform public.require_date(v_on,public.malaysia_today()-30,public.malaysia_today(),'The submission date');
    if p_file is not null then v_file := public.accept_workflow_file(p_file,v_type,v_id,e.business_unit_id); end if;
    if p_kind='event' then update public.orm_events set status='submitted',receipt_no=v_receipt,submitted_on=v_on,updated_at=now() where id=e.id;
    else update public.orm_reports set status='submitted',receipt_no=v_receipt,submitted_on=v_on,file_id=v_file where id=v_id; end if;
    perform public.workflow_log(v_type,v_id,'so','submitted',null,jsonb_build_object('receipt',v_receipt,'submitted_on',v_on,'file_id',v_file));
  end if;
  return jsonb_build_object('ok',true);
end $$;

-- Locked here as well, so nothing is open between this migration and 062.
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname in ('orm_report_event_v1','orm_event_v1','orm_register_kri_v1','orm_kri_v1','orm_bnm_v1','orm_risk_v1','orm_project_v1','orm_business_v1','get_orm_workspace_v1') open_ from pg_proc p where p.pronamespace='public'::regnamespace and (p.proname like 'orm\_%' or p.proname='get_orm_workspace_v1') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role',f.sig); if f.open_ then execute format('grant execute on function %s to authenticated',f.sig); end if; end loop;
end $$;
commit;
