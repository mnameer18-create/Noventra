#!/usr/bin/env bash
# Applies every migration to an empty PostgreSQL database, then runs the database tests.
# Uses the standard PG* environment variables. NO_PGVECTOR=1 replaces vector columns with text (local use only).
set -euo pipefail
cd "$(dirname "$0")/../.."
q() { psql -X -q -v ON_ERROR_STOP=1 "$@" >/dev/null; }
q -f tests/ci/supabase_stub.sql
for f in supabase/migrations/*.sql; do
  sql="$(sed -E '/create extension if not exists pg_cron/d' "$f")"
  if [ "${NO_PGVECTOR:-}" = 1 ]; then
    sql="$(printf '%s' "$sql" | sed -E '/create extension if not exists vector/d; s/extensions\.vector(\([0-9]+\))?/text/g; /regulatory_chunks_embedding_hnsw_idx/,/;/d; s/c\.embedding <=> query_embedding/length(c.embedding)/g')"
  fi
  printf '%s' "$sql" | PGOPTIONS="-c search_path=public,extensions -c client_min_messages=warning" q -f - || { echo "FAILED $f"; exit 1; }
done
for t in tests/automation_foundation.sql tests/automation_reminder_engine.sql; do
  PGOPTIONS="-c client_min_messages=warning" q -f "$t"; echo "PASS $t"
done
