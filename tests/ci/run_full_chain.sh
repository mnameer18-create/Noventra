#!/usr/bin/env bash
# 1. Applies every migration to an empty database and runs the automation tests.
# 2. Second database: upgrade from 035 with reminders sent by the old engine, then rollback, then forward again.
# Uses the standard PG* environment variables and creates two databases.
# NO_PGVECTOR=1 replaces vector columns with text (local use only).
set -euo pipefail
cd "$(dirname "$0")/../.."
q() { PGOPTIONS="-c client_min_messages=warning" psql -X -q -v ON_ERROR_STOP=1 "$@" >/dev/null; }
apply() {
  local sql; sql="$(sed -E '/create extension if not exists pg_cron/d' "$1")"
  if [ "${NO_PGVECTOR:-}" = 1 ]; then
    sql="$(printf '%s' "$sql" | sed -E '/create extension if not exists vector/d; s/extensions\.vector(\([0-9]+\))?/text/g; /regulatory_chunks_embedding_hnsw_idx/,/;/d; s/c\.embedding <=> query_embedding/length(c.embedding)/g')"
  fi
  printf '%s' "$sql" | PGOPTIONS="-c search_path=public,extensions -c client_min_messages=warning" psql -X -q -v ON_ERROR_STOP=1 >/dev/null || { echo "FAILED $1"; exit 1; }
}
fresh() { PGDATABASE=postgres q -c "drop database if exists $1" -c "create database $1"; export PGDATABASE=$1; q -f tests/ci/supabase_stub.sql; }

fresh noventra_ci
for f in supabase/migrations/*.sql; do apply "$f"; done
for t in tests/automation_foundation.sql tests/automation_reminder_engine.sql tests/compliance_workflow_v8.sql tests/dates_reminders_overview.sql tests/client_setup.sql tests/upload_and_assessment.sql tests/review_fixes_047.sql tests/feedback_049.sql tests/full_test_050.sql tests/ai_service_051.sql tests/person_names_057.sql tests/cancelled_058.sql tests/operational_risk_062.sql tests/add_person_063.sql tests/issue_structure_064.sql tests/shared_base_065.sql tests/continuity_technology_066.sql; do q -f "$t"; echo "PASS $t"; done

fresh noventra_ci_upgrade
for f in supabase/migrations/0[0-2]*.sql supabase/migrations/03[0-5]*.sql; do apply "$f"; done
q -f tests/ci/upgrade_1_old_engine.sql
apply supabase/migrations/036_*.sql; apply supabase/migrations/037_*.sql
q -f tests/ci/upgrade_2_new_engine.sql; echo "PASS upgrade from 035"
q -f supabase/rollback/036_037_restore_n8n_reminders.sql
q -f tests/ci/upgrade_3_after_rollback.sql; echo "PASS rollback"
apply supabase/migrations/037_*.sql
q -f tests/ci/upgrade_4_forward_again.sql; echo "PASS forward again"
q -f tests/ci/upgrade_5_before_038.sql
for n in 1 2; do apply supabase/migrations/038_*.sql; apply supabase/migrations/039_*.sql; done   # twice: must be re-runnable
q -f tests/ci/upgrade_6_after_038.sql; echo "PASS 038-039 on existing data"
q -f tests/ci/upgrade_6b_before_040.sql
for n in 1 2; do for f in supabase/migrations/0[4-5][0-9]_*.sql supabase/migrations/06[0-4]_*.sql; do apply "$f"; done; done
for m in 065 066; do for n in 1 2; do apply supabase/migrations/${m}_*.sql; done; done   # adds a module that 060 does not know, so it is repeated on its own
q -f tests/ci/upgrade_7_after_042.sql; echo "PASS 040-066 on existing data"
