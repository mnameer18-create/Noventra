/* Single RPC boundary for the existing HTML shell and future React screens.
 * Every browser call uses the signed-in Supabase client. No direct table access.
 * Missing RPCs must fail clearly unless explicitly registered as synthetic UI mocks. */
(function (root) {
  'use strict';
  const allowed = new Set([
    'get_my_access_v1','get_phase9_dashboard_v1','save_phase9_dashboard_layout_v1',
    'get_phase3_7_workspace_v1','get_regulatory_library_v2','review_regulatory_clause_v2',
    'get_gap_assessment_workspace_v2','review_gap_finding_v2','create_remediation_from_gap_v1',
    'review_remediation_evidence_live_v1','request_remediation_extension_live_v1',
    'review_remediation_extension_live_v1','verify_remediation_closure_live_v1',
    'record_cet_test_result_live_v1','review_cet_item_live_v1','complete_cet_assessment_live_v1',
    'get_secure_upload_context_v1','register_secure_upload_v1','get_regulatory_upload_status_v1',
    'get_phase8_builder_workspace_v1','save_form_template_v1','publish_form_template_v1',
    'save_workflow_template_v1','publish_workflow_template_v1','get_phase10_intelligence_history_v1',
    'review_phase10_intelligence_response_v1','get_workflow_errors_v1','acknowledge_workflow_error_v1',
    'admin_list_users_v1','admin_set_user_role_v1','get_bnm_source_archive_v1',
    'get_bnm_source_clause_candidates_v1','get_dashboard_relationships_v1'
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
