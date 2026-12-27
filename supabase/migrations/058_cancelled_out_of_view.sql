-- 058: a cancelled assessment, a cancelled action and the ended control test of a cancelled assessment no longer show in the lists. Nothing is deleted.
begin;
do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('public.get_gap_assessment_workspace_v2(uuid)','on dd.id=a.regulatory_document_id order by coalesce(','on dd.id=a.regulatory_document_id where a.status<>''cancelled'' order by coalesce('),
    ('public.get_gap_assessment_workspace_v2(uuid)','group by a.id,d.id,v.version_label','where a.status<>''cancelled'' group by a.id,d.id,v.version_label'),
    ('public.get_remediation_workflow_v1(uuid)','where (p_action_id is null or a.id=p_action_id) and','where a.status<>''cancelled'' and (p_action_id is null or a.id=p_action_id) and'),
    ('public.get_cet_cycle_workspace_v1()','where not v_scoped or s.business_unit_id=v_bu order by s.status=''retired''','where (not v_scoped or s.business_unit_id=v_bu) and not (s.status=''retired'' and exists (select 1 from public.gap_assessment_findings f0 join public.gap_assessments a0 on a0.id=f0.assessment_id where f0.id=s.finding_id and a0.status=''cancelled'')) order by s.status=''retired''')) v(f,a,b) loop
    d := pg_get_functiondef(x.f::regprocedure); continue when position(x.b in d)>0;
    if (length(d)-length(replace(d,x.a,'')))/length(x.a)<>1 then raise exception '% is not as expected', x.f; end if;
    execute replace(d,x.a,x.b);
  end loop;
end $$;
notify pgrst, 'reload schema';
commit;
