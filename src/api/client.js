/* Single RPC boundary for the existing HTML shell and future React screens.
 * Every browser call uses the signed-in Supabase client. No direct table access.
 * Missing RPCs must fail clearly unless explicitly registered as synthetic UI mocks. */
(function (root) {
  'use strict';
  const allowed = new Set([
    'get_my_access_v1','get_dashboard_records_v1','save_dashboard_layout_v2','use_dashboard_layout_v2','add_regulator_submission_v1','close_regulator_submission_v1','set_accountable_officer_v1',
    'get_phase3_7_workspace_v1','get_regulatory_library_v2','review_regulatory_clause_v3',
    'get_gap_assessment_workspace_v2','review_gap_finding_v2','create_remediation_from_gap_v1',
    'review_remediation_evidence_live_v1','request_remediation_extension_live_v1',
    'review_remediation_extension_live_v1','verify_remediation_closure_live_v1',
    
    'get_secure_upload_context_v1','register_secure_upload_v1','get_regulatory_upload_status_v1',
    'get_phase8_builder_workspace_v1','save_form_template_v1','publish_form_template_v1',
    'save_workflow_template_v1','publish_workflow_template_v1',
    'get_workflow_errors_v1','acknowledge_workflow_error_v1',
    'admin_list_users_v1','save_person_v1','get_bnm_source_archive_v1',
    'get_bnm_source_clause_candidates_v1',
    'get_remediation_workflow_v1','submit_remediation_response_v1','review_remediation_hod_v1','review_remediation_compliance_v1','withdraw_remediation_extension_v1',
    'get_cet_cycle_workspace_v1','submit_cet_evidence_v1','review_cet_test_v1','set_cet_frequency_v1','request_cet_retirement_v1','review_cet_retirement_v1','withdraw_cet_retirement_v1',
    'get_orm_workspace_v1','orm_report_event_v1','orm_event_v1','orm_register_kri_v1','orm_kri_v1','orm_bnm_v1','orm_risk_v1','orm_project_v1','orm_business_v1',
    'get_resilience_v1','start_resilience_v1','act_resilience_v1','get_registers_v1','submit_register_v1','decide_register_v1','withdraw_register_v1','plan_contract_v1','get_control_links_v1','save_control_v1','retire_control_v1','decide_control_link_v1','suggest_control_links_v1','save_ai_links_v1',
    'get_control_issues_v1','open_control_issue_v1','submit_control_issue_fix_v1','raise_control_issue_v1','accept_control_issue_v1','risk_review_issue_v1','open_control_issue_v2','save_issue_action_v1','remove_issue_action_v1','register_issue_actions_v1','complete_issue_action_v1','request_issue_extension_v1','review_issue_extension_v1','submit_control_issue_v2','review_control_issue_hod_v1','review_control_issue_compliance_v1',
    'get_report_pack_v1','get_audit_log_v1','get_client_setup_v1','save_client_profile_v1','save_business_unit_v1',
    'get_automation_settings_v1','propose_automation_setting_v1','review_automation_setting_v1','confirm_document_effective_date_v1','reopen_gap_finding_v1','import_regulatory_document_v1','confirm_regulatory_clauses_v1','create_manual_gap_assessment_v1','record_gap_assessment_v1','import_internal_document_v1','add_gap_assessment_source_v1','get_document_links_v1','ai_feedback_v1','get_ai_overview_v1','get_ai_gap_suggestions_v1'
  ]);
  function create(client, options = {}) {
    if (!client || typeof client.rpc !== 'function') throw new Error('A signed-in capable Supabase client is required');
    const mocks = options.mocks || {};
    const mockEnabled = Boolean(options.mockEnabled);
    return Object.freeze({
      async rpc(name, params) {
        if (!allowed.has(name)) {
          return { data: null, error: new Error('RPC not allowed by Noventra frontend contract: ' + name) };
        }
        if (mockEnabled && Object.prototype.hasOwnProperty.call(mocks, name)) {
          // Synthetic data must remain clearly distinguishable in the UI.
          return { data: { ...mocks[name], __sample_data: true }, error: null, sampleData: true };
        }
        try {
          const { data, error } = await client.rpc(name, params);
          return { data, error };
        } catch (error) {
          return { data: null, error };
        }
      },
      isSampleData: mockEnabled,
      allowedRPCs: Object.freeze([...allowed])
    });
  }
  root.NoventraAPI = Object.freeze({ create });
})(window);
