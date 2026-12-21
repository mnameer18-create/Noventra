-- 034 — Explicit function grants (Dev/Live alignment, 22 Dec 2026).
-- Newer Supabase projects grant EXECUTE on new public functions to service_role by default;
-- the live project (aegis-ai-test) does not. These functions are browser wrappers (called as
-- `authenticated`, permission-checked inside), internal helpers or trigger functions, so the
-- server role never needs to call them directly. Making the grant explicit keeps every
-- environment identical regardless of project defaults. No change on aegis-ai-test.
do $$
declare sig text;
begin
  foreach sig in array array[
    -- browser wrappers: authenticated only
    'acknowledge_workflow_error_v1(bigint,text)','admin_list_users_v1()','admin_set_user_role_v1(uuid,text,text)',
    'complete_cet_assessment_live_v1(uuid,text)','create_remediation_from_gap_v1(uuid,uuid,text,text,date,text)',
    'get_gap_assessment_workspace_v2(uuid)','get_my_access_v1()','get_phase10_intelligence_history_v1(integer)',
    'get_phase3_7_workspace_v1()','get_phase8_builder_workspace_v1()','get_phase9_dashboard_v1(uuid,jsonb)',
    'get_regulatory_library_v2(uuid,boolean)','get_secure_upload_context_v1()','get_workflow_errors_v1(boolean)',
    'publish_form_template_v1(uuid)','publish_workflow_template_v1(uuid)','record_cet_test_result_live_v1(jsonb)',
    'register_secure_upload_v1(jsonb)','request_remediation_extension_live_v1(uuid,date,text)',
    'review_cet_item_live_v1(uuid,text,text)','review_gap_finding_live_v1(uuid,text,text)','review_gap_finding_v2(uuid,text,text)',
    'review_phase10_intelligence_response_v1(uuid,text,text)','review_regulatory_clause_live_v1(uuid,text,text,text)',
    'review_regulatory_clause_v2(uuid,text,text,text,text)','review_remediation_evidence_live_v1(uuid,text,text)',
    'review_remediation_extension_live_v1(uuid,text,text)','save_form_template_v1(jsonb)','save_phase9_dashboard_layout_v1(jsonb)',
    'save_workflow_template_v1(jsonb)','verify_remediation_closure_live_v1(uuid,text)','get_regulatory_upload_status_v1(uuid)',
    -- internal helpers and *_core_v1 bodies: no direct caller
    'current_app_bu()','current_app_role()','require_action_in_scope(uuid)','require_app_permission(text[])',
    'user_has_app_permission(uuid,text)','get_phase3_7_workspace_core_v1()','get_phase8_builder_workspace_core_v1()',
    'get_secure_upload_context_core_v1()','publish_form_template_core_v1(uuid)','publish_workflow_template_core_v1(uuid)',
    'register_secure_upload_core_v1(jsonb)','save_form_template_core_v1(jsonb)','save_workflow_template_core_v1(jsonb)',
    -- trigger functions
    'enforce_maker_checker()','link_remediation_business_unit()','preserve_ai_proposed_outcome()','prevent_audit_event_mutation()',
    'check_secure_regulatory_reviewer()','protect_completed_regulatory_job()','noventra_prevent_config_mutation()'
  ] loop
    execute format('revoke execute on function public.%s from service_role', sig);
  end loop;
end $$;
