-- 042 — One read-only function for the Dashboard charts that had no data: posture by policy document, open gaps by unit and
-- severity, where work is waiting, overdue by escalation level, CET results by month, control issues and extensions.
-- Counts cover all records, not the newest ones. Overlapping figures are never presented as parts of a whole.
begin;

create or replace function public.get_compliance_overview_v1(p_business_unit_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.malaysia_today();
begin
  perform public.require_app_permission('page:home');
  if p_business_unit_id is not null and not exists (select 1 from public.business_units where id=p_business_unit_id) then raise exception 'Business Unit not found'; end if;
  return (
  with act as (
    select a.id, a.severity, a.status, a.owner_business_unit_id bu, coalesce(a.revised_due_date,a.due_date) due, s.stage sub, x.stage ext, x.past_effective_date past, c.classification cls
      from public.remediation_actions a
      left join public.remediation_submissions s on s.action_id=a.id and s.stage in ('hod_review','compliance_review')
      left join lateral (select e.stage,e.past_effective_date from public.remediation_date_extensions e where e.action_id=a.id and e.status='pending' order by e.requested_at desc limit 1) x on true
      left join public.gap_assessment_findings f on f.id=a.finding_id left join public.regulatory_clauses c on c.id=f.regulatory_clause_id
     where a.status not in ('closed','cancelled') and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id)
  ), tests as (
    select t.*, s.business_unit_id bu from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where p_business_unit_id is null or s.business_unit_id=p_business_unit_id
  ), iss as (
    select i.*, public.control_issue_deadline(i.status,i.due_date,i.created_at) deadline from public.control_issues i where p_business_unit_id is null or i.business_unit_id=p_business_unit_id
  ), late as (   -- every overdue item once, with the highest level already alerted for its current due date
    select w.kind, coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
             where r.entity_type=w.kind and r.entity_id=w.id and r.due_date=w.due and r.status='sent'),0) lvl
      from (select 'remediation_action' kind,id,due from act union all select 'cet_test',id,due_date from tests where status='due'
            union all select 'control_issue',id,deadline from iss where status<>'closed') w where w.due < v_today
  ), latest as (select distinct on (g.regulatory_document_id) g.id, g.regulatory_document_id doc from public.gap_assessments g order by g.regulatory_document_id, g.created_at desc, g.id)
  select jsonb_build_object(
    'as_of', now(), 'business_unit_id', p_business_unit_id,
    -- Gap assessments belong to the organisation, so this part does not change with the unit filter.
    'posture_by_document', (select coalesce(jsonb_agg(j order by j->>'title'),'[]'::jsonb) from (
        select jsonb_build_object('document_id',d.id,'title',d.title,'document_code',d.document_code,'assessment_id',l.id,'total',count(f.id),
          'compliant',count(f.id) filter (where f.outcome='compliant'),'partially_compliant',count(f.id) filter (where f.outcome='partially_compliant'),
          'non_compliant',count(f.id) filter (where f.outcome='non_compliant'),'not_applicable',count(f.id) filter (where f.outcome='not_applicable'),
          'not_assessed',count(f.id) filter (where coalesce(f.outcome,'not_assessed')='not_assessed'),
          'awaiting_confirmation',count(f.id) filter (where coalesce(f.status,'draft') not in ('confirmed','remediated'))) j
        from latest l join public.regulatory_documents d on d.id=l.doc left join public.gap_assessment_findings f on f.assessment_id=l.id group by d.id,l.id) q),
    'open_actions_by_unit', (select coalesce(jsonb_agg(j order by j->>'business_unit'),'[]'::jsonb) from (
        select jsonb_build_object('business_unit_id',a.bu,'business_unit',coalesce(b.name,'No Business Unit'),'total',count(*),'low',count(*) filter (where a.severity='low'),
          'medium',count(*) filter (where a.severity='medium'),'high',count(*) filter (where a.severity='high'),'critical',count(*) filter (where a.severity='critical'),
          'not_rated',count(*) filter (where coalesce(a.severity,'') not in ('low','medium','high','critical')),'overdue',count(*) filter (where a.due<v_today)) j
        from act a left join public.business_units b on b.id=a.bu group by a.bu,b.name) q),
    'open_actions_by_requirement', (select jsonb_build_object('standard',count(*) filter (where cls='S'),'guidance',count(*) filter (where cls='G'),'not_tagged',count(*) filter (where coalesce(cls,'') not in ('S','G'))) from act),
    -- Who has to act next. Each open item is counted once.
    'waiting_for', (select jsonb_agg(jsonb_build_object('step',s.step,'label',s.label,'remediation',s.rem,'cet',s.cet,'issues',s.iss,'total',s.rem+s.cet+s.iss) order by s.o) from (values
        (1,'bu','BU owner',(select count(*) from act where sub is null and ext is null)::int,(select count(*) from tests where status='due' and (kind='retest' or due_date<=v_today+30))::int,(select count(*) from iss where status in ('awaiting_bu','open'))::int),
        (2,'hod','HOD',(select count(*) from act where sub='hod_review' or (sub is null and ext='hod'))::int,0,(select count(*) from iss where status='hod_review')::int),
        (3,'compliance','Compliance',(select count(*) from act where sub='compliance_review' or (sub is null and ext='compliance'))::int,(select count(*) from tests where status='submitted')::int,(select count(*) from iss where status='compliance_review')::int),
        (4,'head_compliance','Head of Compliance',(select count(*) from act where sub is null and ext='head_compliance')::int,
           (select count(*) from public.cet_schedules s where s.status='retirement_requested' and (p_business_unit_id is null or s.business_unit_id=p_business_unit_id))::int,0)) s(o,step,label,rem,cet,iss)),
    'overdue_by_level', (select jsonb_build_object('total',count(*),'not_escalated',count(*) filter (where lvl=0),'hod',count(*) filter (where lvl=1),'head_compliance',count(*) filter (where lvl=2),
        'remediation',count(*) filter (where kind='remediation_action'),'cet',count(*) filter (where kind='cet_test'),'issues',count(*) filter (where kind='control_issue')) from late),
    'cet_by_month', (select jsonb_agg(jsonb_build_object('month',to_char(m,'YYYY-MM'),'passed',(select count(*) from tests t where t.status='passed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m),
        'failed',(select count(*) from tests t where t.status='failed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m)) order by m)
        from generate_series(date_trunc('month',v_today::timestamp)-interval '11 months',date_trunc('month',v_today::timestamp),interval '1 month') m),
    'cet', (select jsonb_build_object('due_30_days',count(*) filter (where status='due' and due_date between v_today and v_today+30),'overdue',count(*) filter (where status='due' and due_date<v_today),'awaiting_review',count(*) filter (where status='submitted')) from tests),
    'issues', (select jsonb_build_object('open',count(*) filter (where status<>'closed'),'closed',count(*) filter (where status='closed'),'repeat_open',count(*) filter (where status<>'closed' and is_repeat),
        'overdue',count(*) filter (where status<>'closed' and deadline<v_today),'low',count(*) filter (where status<>'closed' and severity='low'),'medium',count(*) filter (where status<>'closed' and severity='medium'),
        'high',count(*) filter (where status<>'closed' and severity='high'),'critical',count(*) filter (where status<>'closed' and severity='critical')) from iss),
    'extensions', (select jsonb_build_object('pending',count(*) filter (where ext is not null),'hod',count(*) filter (where ext='hod'),'compliance',count(*) filter (where ext='compliance'),'head_compliance',count(*) filter (where ext='head_compliance'),
        'past_effective_date',count(*) filter (where ext is not null and past),
        'approved_12_months',(select count(*) from public.remediation_date_extensions e join public.remediation_actions a on a.id=e.action_id where e.status='approved' and e.reviewed_at>=now()-interval '12 months' and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id))) from act),
    'documents', (select jsonb_build_object('total',count(*),'effective_date_to_confirm',count(*) filter (where effective_date_status in ('detected','check','entered')),'effective_date_not_stated',count(*) filter (where effective_date_status='not_stated')) from public.regulatory_documents where status='active')));
end $$;
revoke all on function public.get_compliance_overview_v1(uuid) from public, anon, authenticated, service_role;
grant execute on function public.get_compliance_overview_v1(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
