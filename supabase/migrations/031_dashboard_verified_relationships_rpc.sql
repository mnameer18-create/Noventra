-- 031 — Role-gated source-linked compliance relationships for the dashboard.
-- All links use actual database foreign keys, never generated/inferred AI relations.
-- Existing legacy regulatory clauses still require source verification.
begin;
create or replace function public.get_dashboard_relationships_v1()
returns jsonb
language plpgsql stable security definer
set search_path to ''
as $$
declare v_links jsonb;
begin
 perform public.require_app_permission('page:home');
 perform public.require_app_permission('page:regulatory');
 perform public.require_app_permission('page:gap');
 perform public.require_app_permission('page:remediation');
 perform public.require_app_permission('page:cet');
 select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]'::jsonb)
 into v_links
 from (
   select f.created_at,f.id as finding_id,
      f.finding_summary,f.status as finding_status,
      f.outcome as human_outcome,f.ai_proposed_outcome,
      c.id as clause_id,c.clause_number,c.classification,c.page_start,
      c.review_status as clause_review_status,
      d.title as regulatory_document_title,d.document_code,
      (
       select coalesce(jsonb_agg(jsonb_build_object(
        'action_id',a.id,'title',a.action_title,'status',a.status,'severity',a.severity
       ) order by a.created_at),'[]'::jsonb)
       from public.remediation_actions a where a.finding_id=f.id
      ) as remediation_actions,
      (
       select coalesce(jsonb_agg(jsonb_build_object(
        'item_id',i.id,'effectiveness',i.effectiveness_rating,
        'review_status',i.review_status
       ) order by i.created_at),'[]'::jsonb)
       from public.cet_items i
       where i.finding_id=f.id or i.regulatory_clause_id=c.id
      ) as cet_tests
   from public.gap_assessment_findings f
   join public.regulatory_clauses c on c.id=f.regulatory_clause_id
   join public.regulatory_documents d on d.id=c.document_id
   order by f.created_at desc
   limit 30
 ) t;
 return jsonb_build_object('links',v_links,
  'source_verification_note','Legacy clauses are not yet complete authoritative regulator texts; consult staged source PDF pages for verification.');
end;
$$;
revoke all on function public.get_dashboard_relationships_v1() from public,anon,authenticated;
grant execute on function public.get_dashboard_relationships_v1() to authenticated,service_role;
comment on function public.get_dashboard_relationships_v1() is 'Demo dashboard source-finding-action-CET linked records with all-module role permission checks.';
commit;
