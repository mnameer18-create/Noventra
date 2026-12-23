# Noventra PR A — Shared frame + Dashboard

Release gate: **NOT VERIFIED / NOT BUILT**. Review-only. Base: latest `main` at branch creation. Do not merge until independent review and required checks pass.

## Rebuilt from approved design system

- `design-system/components/Dashboard/index.html`: the live Dashboard's previous Emerald sidebar, KPI markup and charts are replaced by a React dashboard using `nv-header`, `nv-glass`, `nv-metric`, `nv-chart`, `nv-queue`, `nv-dock`, iOS-style `nv-sheet`, and `nv-toast`.
- `design-system/components/Dock/index.html`: React app bar, desktop seven destinations plus More, and compact mobile four destinations plus More. All destinations are permission-filtered using `get_my_access_v1` `pages` and `permissions`.
- 19 approved component patterns under `dashboard-react/src/components/Shared.tsx`: GlassCard, MetricTile, StatusPill, ClauseTag, QueueItem, FilterChips, Select, Sheet, Toast, ApprovalTrail, UploadDropZone, SourceCompare, AIVerdict, EscalationBadge, Donut, StackedBar, LineTrend, Heatmap, States.
- `index.html` keeps sign-in/out, auth/session, existing non-dashboard modules and `src/api/client.js`; the shared header and navigation are now owned by the existing React IIFE bridge.
- Removed `dashboard-react/src/Dashboard.tsx` (old Emerald render tree), replaced `dashboard-react/src/dashboard.css` (18,071 bytes of old theme) with the design system's tokens/bundle and token-only layout, removed the old `home()` dashboard render and 28 old dashboard CSS rules from `index.html`.
- Frontend source only. No changes to `supabase/`, `n8n/`, database, auth secrets or external script loading.
- Removed the hard-coded `Complete` claims from the unrebuilt Reports and Audit log pages. Until PR E those pages now show truthful empty states rather than invented implementation results.

## Real data mapping and no invented metrics

| Dashboard element | Source from approved RPC | Notes |
|---|---|---|
| Regulatory requirements | `get_phase9_dashboard_v1.metrics.regulatory_total` | Period filtered by backend; pending uses `regulatory_pending`. |
| Gap findings / outcome donut | `gap_total`, `gap_compliant`, `gap_partial`, `gap_non_compliant` | If any status fields absent, chart is omitted, not synthesized. |
| Remediation / overdue | `actions_open`, `actions_closed`, `actions_overdue` | No totals from capped lists. |
| CET score and indicators | `cet_score`, `cet_total`, `cet_reviewed`, `cet_ineffective` | Reviewed and ineffective can overlap, labelled accordingly. |
| Pending decisions / evidence | `pending_decisions`, `evidence_pending` | Only backend aggregates. |
| Monthly chart | `trend[].month/findings/actions/closed` | Real six-month RPC. |
| Layout / filter / Save | `catalog`, `items`, `layouts`, `active_layout`, `filters`; `save_phase9_dashboard_layout_v1` | Uses returned allowed widgets and backend acknowledgement. |
| Source-linked drill | `get_dashboard_relationships_v1.links` | Maximum recent links; no organisation-wide totals inferred. Backend enforces all module page grants. |
| Recent documents / actions | Authorised `get_regulatory_library_v2` / `get_phase3_7_workspace_v1` in existing shell | Labelled **Recent records only**, not totals. |
| Authorised navigation | `get_my_access_v1.pages/permissions` | BU scoping remains backend enforced; the UI also locks the BU filter to the `get_my_access_v1.business_unit.name` value when `scope='business_unit'`, but does not claim that client-side filtering is a security boundary. |

## BACKEND NEEDED — not displayed as live results

1. **Dashboard filter panel**: policy-document ID, S/G classification, accountable senior officer, severity, status. Expected backend input: `p_filters` with these keys (exact names to be defined). Expected output: `get_phase9_dashboard_v1` filtered `metrics/trend`, plus available filter options scoped to user.
2. **Heatmap / drill-down**: time-bucketed BU-by-severity aggregates and scoped record IDs for each visual segment. Expected input: period, business unit, dimension, category. Expected output: buckets `{label,period,value,record_ids}`, privacy/role scoped.
3. **Control Issue Management and responsibility mapping**: no CIM records, senior-officer ownership maps or CET escalation levels in current dashboard RPC. Expected authenticated role-scoped read-only API with source links and statuses, schema subject to Claude.
4. **Report export**: Board/BRMC/MARCC exports cannot be shown as working actions; expected server-side authorised export RPC returning a signed download descriptor or file artifact with audit event.
5. **Cross-page filtering**: current module navigation accepts only a page key. To open a prefiltered findings queue or exact item securely, backend/UI contract needs an approved scoped navigation record selector.

## Preview

`dashboard-react/preview.html` is a **synthetic-only** React Dashboard with a visible `Sample data` pill; its screen selector embeds the approved design-system previews for other not-yet-connected flow screens, including CIM. It contains **no Supabase client**, credentials or live requests. These additional screens are **preview references**, not implementation of PRs B–E.

## Screenshots

- Desktop 1366px, design vs reconstructed live Dashboard: **NOT CAPTURED**.
- Phone 390px, design vs reconstructed live Dashboard: **NOT CAPTURED**.
- Role-specific sign-in/dock screenshots: **NOT CAPTURED**.
- Reason: no browser session with approved synthetic test roles/checkout was available for side-by-side captures. Claude must run the build and screenshot suite before approving.

## Tests performed and not performed

- Inspected all approved design-system component `index.html` files and the canonical tokens/bundle.
- Inspected migration 012 `get_phase9_dashboard_v1` exact metric names and layout contract and migration 031 source relationships.
- Source integration preserves existing `api.rpc` shell calls; no direct table calls or new n8n calls intentionally introduced.
- Updated Playwright smoke assertions for `nv-` components, customisation, Esc and 1366/390 viewport.
- **NOT BUILT** — npm build/typecheck not executed in this tool environment; generated `modules/react-dashboard.js` and CSS are **not updated** in this branch. The PR is intentionally unmergeable until Claude builds and commits the resulting verified single-bundle artifacts.
- **NOT TESTED** — Playwright, console, end-to-end login, full per-role navigation, keyboard, WCAG contrast and screenshot similarity. No claim of passing acceptance.

## Questions for Claude before merge

1. Is the existing `get_phase9_dashboard_v1` implementation correctly BU-scoped for BU roles? Migration 012 uses an optional `business_unit` filter; confirm permission enforcement in later migrations before client release.
2. Does `get_my_access_v1.pages` always contain plain page keys or `key/page/page_key` properties? Confirm exact shape and expand the adapter safely if needed.
3. Is the current direct Supabase Storage API for **existing** uploads acceptable as an unchanged exception to the RPC-only table rule? No new storage calls were added.
4. Reports and Audit log now use honest interim empty states instead of hard-coded `Complete`. Confirm that the eventual audited read-only activity feed and report export can be delivered in PR E.
5. Confirm the role-scoping of `get_phase9_dashboard_v1`: frontend sends the current BU name as a filter for BU roles; the database must independently enforce BU restrictions even for direct RPC callers.
6. Confirm the shape and scope of `get_dashboard_relationships_v1.links`, and whether it is appropriate for visible recent-record links on the home screen.
7. Confirm preview availability and whether design-system embedded iframes work under the configured GitHub Pages base path; no live Supabase data permitted.

**No PR B work will begin before this PR has been reviewed and merged.**
