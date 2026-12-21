import test from 'node:test';
import assert from 'node:assert/strict';
import {readdirSync, readFileSync} from 'node:fs';
import {join} from 'node:path';

const dir = new URL('../supabase/migrations/', import.meta.url);
const files = readdirSync(dir.pathname).filter(name => /^\d{3}_.*\.sql$/.test(name)).sort();

test('repository migration sequence contains the reconciled 027-033 lineage once', () => {
  const names = files.map(name => name.replace(/\.sql$/, ''));
  for (const prefix of ['027_bnm_source_text_staging', '028_bnm_source_archive_readonly_rpc',
    '029_bnm_source_clause_candidate_index', '030_bnm_source_clause_candidates_rpc',
    '031_dashboard_verified_relationships_rpc', '032_secure_regulatory_source_coverage',
    '033_tenant_foundation_staging']) {
    assert.equal(names.filter(name => name === prefix).length, 1, prefix);
  }
  assert.equal(files.some(name => name.startsWith('027_secure_regulatory')), false);
  assert.equal(files.some(name => name.startsWith('032_tenant_foundation')), false);
});

test('migration 032 keeps legacy ingestion callable without secure upload context', () => {
  const sql = readFileSync(new URL('../supabase/migrations/032_secure_regulatory_source_coverage.sql', import.meta.url), 'utf8');
  assert.match(sql, /v_actor_id uuid/);
  assert.match(sql, /created_by,[\s\S]*v_actor_id/);
  assert.match(sql, /actor_user_id,[\s\S]*v_actor_id/);
});

test('tenant foundation is default-deny and does not add legacy tenant claims', () => {
  const sql = readFileSync(new URL('../supabase/migrations/033_tenant_foundation_staging.sql', import.meta.url), 'utf8');
  assert.match(sql, /force row level security/i);
  assert.match(sql, /revoke all on public\.noventra_tenant_settings from public,anon,authenticated/i);
  assert.doesNotMatch(sql, /alter table public\.(regulatory|internal|gap|remediation|evidence|audit)/i);
});
