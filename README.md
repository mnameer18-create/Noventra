# Noventra Compliance v0.11.1

AI-first compliance management in an iOS-style liquid-glass product shell. Powered by AI.

**Live app:** https://mnameer18-create.github.io/aegis-grc/ (GitHub Pages, served from `main`). Sign-in required.

## Repository layout

| Path | Contents |
|---|---|
| `index.html` | The canonical Noventra application (single page shell) |
| `dashboard-react/` | React + TypeScript dashboard (v0.11.0), built by CI and loaded by `index.html` |
| `design-system/` | Design system preview for flow v8, sample data only, not connected: https://mnameer18-create.github.io/aegis-grc/design-system/ |
| `modules/` | Legacy standalone pages, **not referenced by `index.html`** (kept for reference; candidates for `archive/`) |
| `supabase/migrations/` | Ordered database schema and functions `001`–`033`. `027`–`031` match the live database; `032`–`033` verified on Dev only (see `docs/MIGRATION_RECONCILIATION_V21.md`) |
| `supabase/functions/` | Edge Function source |
| `n8n/workflows/` | n8n workflow exports (no secrets) |
| `docs/BUILD_TRACKER.md` | Master build tracker with verified phase status |
| `docs/TEST_USERS.md` | Test logins, roles and what each can see and do |
| `docs/ASSURANCE.md` | Independent assurance findings, actions and decision log |
| `docs/DEVELOPMENT_RULES.md` | How changes are made, reviewed and released |
| `docs/ROLLBACK_POINTS.md` | Releases and rollback points with commit IDs |
| `docs/phases/` | Phase-by-phase build records |
| `archive/` | Superseded pages and the v0.3 demo. Not part of the app. |

## Architecture

Browser (`index.html`) → Supabase Auth → Supabase RPCs (`auth.uid()` checked) and protected n8n webhooks (JWT verified in the workflow) → OpenAI via server-side credentials → Supabase tables with append-only `audit_events`.

- Database: Supabase project `aegis-ai-test`, the only environment. RLS is on for every table; the browser has no direct table access.
- Automation & AI orchestration: n8n on Hostinger.
- Files: private bucket `noventra-compliance-files` (25 MB limit, MIME allowlist).
- Secrets stay in Supabase and n8n. Only the Supabase publishable key appears in the browser, which is by design.

## Status

v0.10.1 is a consolidation candidate for the Regulatory Library and Gap Assessment experience. Phases 3 and 4 are intentionally 🟡 pending independent assurance and live deployment verification of migration 021 and the updated n8n workflow exports. Phases 5 and 7 remain 🟡 under their existing acceptance gates. Phases 1, 2, 6, 8, 9 and 10 remain verified at their prior gates; Phase 12 remains in progress.

See `docs/BUILD_TRACKER.md` and `docs/ASSURANCE.md` for the governing status. No new phase is advanced by this release.


## Versions

Every release and rollback point is listed with its commit in `docs/ROLLBACK_POINTS.md` (v0.9.1 = live Phase 3–7 consolidation). All of them are part of `main`'s history.

Design baseline: the iOS-style direction (liquid-glass surfaces, soft gradients, floating dock, rounded sheets, subtle motion) is preserved unless explicitly approved otherwise.
