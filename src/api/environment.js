/* Noventra environment boundary — browser publishable credentials only.
 * GitHub Pages/main points to staging (aegis-ai-test). Never silently use a second environment.
 * The requested noventra-dev project needs its public endpoint and publishable key configured
 * before its frontend is used. Do not place any service-role key here. */
(function (root) {
  'use strict';
  const defaults = {
    staging: {
      name: 'Staging · aegis-ai-test',
      supabaseUrl: 'https://ekndgnhiivfoczewmgpz.supabase.co',
      supabasePublishableKey: 'sb_publishable_idd-JynLjOlmeEY4_lXQGQ_mTDg-8R1',
      uploadBucket: 'noventra-compliance-files',
      existingAiWebhook: 'https://woolly-mediumblue-frog-03.hostingersite.com/webhook/noventra-intelligence-v1',
      existingUploadWebhook: 'https://woolly-mediumblue-frog-03.hostingersite.com/webhook/noventra-secure-upload-intake-v1'
    },
    dev: {
      name: 'Development · noventra-dev',
      supabaseUrl: '',
      supabasePublishableKey: '',
      uploadBucket: 'noventra-compliance-files',
      existingAiWebhook: '',
      existingUploadWebhook: ''
    }
  };
  // An explicit deployment config can override defaults; never infer environment from a user-controlled URL parameter.
  const supplied = root.NOVENTRA_DEPLOYMENT_CONFIG || {};
  const environment = supplied.environment || 'staging';
  if (!Object.prototype.hasOwnProperty.call(defaults, environment)) {
    throw new Error('Unknown Noventra environment: ' + environment);
  }
  const config = Object.freeze({ ...defaults[environment], ...supplied, environment });
  root.NoventraEnvironment = {
    config,
    validate() {
      if (!/^https:\/\/[^/]+\.supabase\.co$/.test(config.supabaseUrl) ||
          !/^sb_publishable_/.test(config.supabasePublishableKey)) {
        throw new Error('Noventra ' + environment + ' configuration is missing its Supabase project URL or publishable key. No backend connection was attempted.');
      }
      return config;
    }
  };
})(window);
