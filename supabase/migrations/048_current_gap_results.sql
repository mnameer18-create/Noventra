-- 048: one definition of "the current result" of a clause for a Business Unit, used by the overview, the reports and the Dashboard tiles (second check of the independent review).
--   * A unit counts once, whether an assessment stored its ID or only its name.
--   * While the newest decision is reopened, the clause shows as not confirmed. The replaced older result does not come back.
-- Safe to run again.
begin;

create or replace function public.current_gap_results()
returns table(clause uuid, outcome text, ok boolean, doc uuid, unit text, finding_created timestamptz, n bigint, newest bigint)
language sql stable security definer set search_path = '' as $$
  with r as (
    select f.regulatory_clause_id clause, f.outcome, coalesce(f.status,'') in ('confirmed','remediated') ok, g.regulatory_document_id doc,
      coalesce(g.business_unit_id::text,(select b.id::text from public.business_units b where lower(b.name)=lower(btrim(g.business_unit)) limit 1),lower(btrim(g.business_unit)),'') unit,
      f.created_at finding_created, g.created_at, g.id gid,
      bool_or(coalesce(f.status,'') in ('confirmed','remediated') or f.reopened_at is not null) over (partition by g.id,f.regulatory_clause_id) decided
      from public.gap_assessments g join public.regulatory_documents d on d.id=g.regulatory_document_id join public.gap_assessment_findings f on f.assessment_id=g.id
     where g.status<>'cancelled' and not public.is_test_document(d.document_code,d.title))
  -- n = 1: counts for this clause and unit. newest = 1: belongs to the unit's latest assessment of the document.
  select clause, outcome, ok, doc, unit, finding_created, dense_rank() over (partition by doc,unit,clause order by decided desc, created_at desc, gid), dense_rank() over (partition by doc,unit order by created_at desc, gid) from r
$$;
revoke all on function public.current_gap_results() from public, anon, authenticated, service_role;

do $$ declare d text; a int; z int; begin
  d := pg_get_functiondef('public.get_compliance_overview_v1(uuid)'::regprocedure);
  if d not like '%current_gap_results()%' then
    a := position('), gap_rows as (' in d); z := position('newest from gap_rows r)' in d);
    if a=0 or z=0 then raise exception 'get_compliance_overview_v1 is not the version this migration expects'; end if;
    execute left(d,a-1)||'), gap_ranked as (select * from public.current_gap_results())'||substr(d,z+length('newest from gap_rows r)'));
  end if;
  d := pg_get_functiondef('public.get_phase9_dashboard_v1(uuid,jsonb)'::regprocedure);
  if d not like '%current_gap_results()%' then
    a := position('from public.gap_assessment_findings f join public.gap_assessments a on a.id=f.assessment_id where f.created_at>=v_since and f.status in (''confirmed'',''remediated'') and (v_bu is null or a.business_unit=v_bu)' in d);
    if a=0 then raise exception 'get_phase9_dashboard_v1 is not the version this migration expects'; end if;
    execute replace(d,'from public.gap_assessment_findings f join public.gap_assessments a on a.id=f.assessment_id where f.created_at>=v_since and f.status in (''confirmed'',''remediated'') and (v_bu is null or a.business_unit=v_bu)',
      'from public.current_gap_results() f where f.n=1 and f.ok and f.finding_created>=v_since and (v_bu is null or f.unit=coalesce(v_unit::text,lower(v_bu)))');
  end if;
  d := pg_get_functiondef('public.save_business_unit_v1(uuid,text,text,text,boolean)'::regprocedure);
  if d not like '%dashboard_preferences%' then
    a := position('      update public.compliance_controls set owner_business_unit=v_name' in d);
    if a=0 then raise exception 'save_business_unit_v1 is not the version this migration expects'; end if;
    execute left(d,a-1)||E'      update public.dashboard_preferences set filters=jsonb_set(filters,''{business_unit}'',to_jsonb(v_name)) where filters->>''business_unit''=b.name;\n'||substr(d,a);
  end if;
end $$;

notify pgrst, 'reload schema';
commit;
