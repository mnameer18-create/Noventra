# PR B — Regulatory Library and Gap Assessment (review gate)

Branch: `ui-library-gap` → `main`. **Draft. Do not merge until Claude reviews and signs off.**

## Rebuilt

### Regulatory Library
React: `dashboard-react/src/components/RegulatoryLibrary/index.tsx` rendered by `bridge.mountLibrary`.

- Document list with actual client-side search and select; clauses fetched for the selected `p_document_id`.
- Independent clause-text search, classification and review-status filters.
- Clause number, S/G/unclassified badge, exact requirement text, source page, classification, review status and applicability.
- Read-only effective-date field using `regulatory_documents.effective_date`; `Not recorded` when absent. No editing field added to page.
- Permissioned clause-review sheet: confirm/reject, S/G/unclassified, applicable/partially applicable/not applicable, written reason. Client requires a reason for rejection, NA and classification changes; backend enforces its own rules.
- Existing **regulatory PDF upload** remains in the original secure upload sheet and existing authenticated flow unchanged.

### Gap Assessment
React: `dashboard-react/src/components/GapAssessment/index.tsx` matched against `design-system/components/GapAssessment/index.html`.

- Findings queue at left, chosen finding and source comparison at right (stack at mobile).
- AI label, verbatim AI outcome/confidence and separate human decision.
- Regulatory policy document / clause or section / PDF page and original requirement text; internal document / section / PDF page and internal source text, without generating missing evidence.
- Human decision sheet with rationale required on AI override.
- "Create action" only for a confirmed material gap (partially compliant or non-compliant), with no already-linked action. Business Unit ID selected from the workspace RPC; low/medium/high/critical priority; due today or later.
- Existing **internal PDF upload** remains on the original secure upload sheet.

### Live RPCs and SQL contract
SQL reviewed: `supabase/migrations/021_reg_library_gap_cleanup.sql`, `022_checker_fixes_021.sql`.

| UI operation | Approved RPC | Sent fields |
|---|---|---|
| Library list and chosen document | `get_regulatory_library_v2` | `p_document_id`, `p_include_test=false` |
| Review clause | `review_regulatory_clause_v2` | `p_clause_id,p_review_status,p_applicability_status,p_classification,p_rationale` |
| Gap workspace + assessment | `get_gap_assessment_workspace_v2` | `p_assessment_id` |
| Human finding decision | `review_gap_finding_v2` | `p_finding_id,p_outcome,p_rationale` |
| Create action | `create_remediation_from_gap_v1` | `p_finding_id,p_business_unit_id,p_action_title,p_action_description,p_due_date,p_priority` |

Action visibility driven by `get_my_access_v1.permissions`: `clause_review`, `gap_review`, `finding_create`, `regulatory_upload`, `internal_upload`. Backend independently checks privileges. Text rendered in React, never inserted as HTML. Human-readable status labels, Malaysia dates and meaningful empty/error states.

## Compiled preview

Previously `dashboard-react/preview.html` loaded `/src/preview.tsx`, which GitHub Pages cannot execute. The build now runs `vite build --config vite.preview.config.ts`; static `dashboard-react/preview.html` loads the generated `preview-assets/` JavaScript/CSS locally, with a visible **Sample data** pill. It **does not import or connect to Supabase**. The feature branch CI is configured to commit successful build assets without merging or touching `main`.

The React preview includes interactive synthetic-only Regulatory Library and Gap Assessment. Unsupported future fields are shown **only** as clearly labelled design concepts in the preview. Other not-yet-built screens remain embedded copies of the approved design-system previews.

Both dashboard CSS and JS URLs in `index.html` now use `?v=ui-pr-b-1` to prevent stale assets.

## BACKEND NEEDED (no live stub or invented values)

1. **Policy effective date extraction/confirmation.** Read API should return extracted date, source PDF page, reviewer decision/status, reviewer ID and timestamp; action should record Compliance confirmation with audit event. Current page displays only existing `effective_date` or `Not recorded`. Existing upload metadata form is unchanged, as requested.
2. **AI-suggested Business Unit** for each finding (suggested BU ID, rationale, confidence and acceptance/override event), sourced from authorised BU IDs.
3. **Accountable senior officer** identity/map and permissioned assignment/confirmation for each gap.
4. **BNM submission record** (applicable PD, submission date/reference, Head of Compliance actor and audit event).
5. **Highlighted source matches** with grounded offsets and citations, not model-generated guesses.
6. **PDF-at-page navigation** with authorised signed URL and precise page number; currently only the text page reference is available.
7. **Long-lived upload workflow migration** away from the frozen existing n8n webhook (not changed in PR B).

## Screenshots

- Gap design vs rebuilt, 1366px and 390px: **NOT CAPTURED by this assistant locally.** GitHub workflow `dashboard-react/tests/library-gap-smoke.mjs` is configured to capture `prb-gap-design-1366/390.png` and `prb-gap-react-1366/390.png` as artefacts after successful integration and preview tests.
- Library React, 1366px and 390px: **NOT CAPTURED locally**; same CI script generates `prb-library-react-1366/390.png`. No `design-system/components/RegulatoryLibrary/index.html` exists to compare directly; source parity is against approved common components.

## Tests

- Reviewed SQL inputs/outputs, role permission names and checked that no direct table access/new n8n webhook was introduced.
- Inspected legacy page render code before removal and preserved secure-upload logic and unrelated remediation/CET event handlers.
- Inline shell JavaScript syntax checked through JavaScript compilation; original unrelated named functions retained.
- Build and browser tests are run by GitHub CI. **Manual live UAT, source-document verification and accessibility audit NOT VERIFIED**. Do not treat synthetic preview success as live backend proof.
- CI test assertions: document search; clause review sheet and Escape; two source panels; AI confidence; required AI-override rationale; eligible action; no external Supabase/n8n calls from preview; no horizontal overflow at 1366px or 390px.
- Any missing or failed CI checks are merge blockers; independent Claude review remains mandatory.

## Old code removed

- Legacy `regulatory()` and `gap()` HTML renderers from `index.html` (~10 KB).
- Legacy clause-review, gap-review and finding-creation sheet HTML and form handlers; replaced with React sheets.
- Old document selection and review click handlers.
- 17 page-specific obsolete CSS rules. Shared upload styles and Remediation/CET render/handlers remain.

## Review questions

1. Are `effective_date` and `applicability_status` returned exactly as described in migration 022 in the live environment?
2. Confirm the current finding-action linking semantics: `remediation_action_id` reflects the latest action, but if an old cancelled action exists the UI may require a backend `available_actions` flag to know whether creating a new action is allowed.
3. Confirm actual BU scoping and permissions in live Supabase; client-side controls are not security boundaries.
4. Confirm extraction/confirm policy effective-date roadmap and document metadata provenance.
5. Confirm the unchanged PDF upload form's existing effective-date metadata field remains acceptable until automated extraction and Compliance confirmation are available.

**Stop after PR B. Do not start Remediation or CET.**


## Independent review HOLD — remedial work (23 Dec 2026)

All changes remain on `ui-library-gap`; no merge and no database/n8n changes.

| # | Reviewer finding | Resolution |
|---|---|---|
| 1 | AI result misrepresented as human | Human verdict is displayed only for `confirmed` or `remediated` findings. Pending displays **Pending Compliance decision**. |
| 2 | AI analysis prefilled as reviewer rationale | Decision reason starts blank (or a distinct existing `reviewer_comment`), never `assessor_rationale`. |
| 3 | Closed findings could be reviewed | Review button hidden for confirmed/remediated. Server-side status check and auditable reopen workflow are **BACKEND NEEDED**. |
| 4 | Sheet resets focus per keystroke | Shared Sheet stores the latest `onClose` in a ref; keydown/focus effect mounts once, also protecting Dashboard customise. |
| 5 | Actions did not refresh Remediation | Clause review, finding decision and new action now refresh the approved Phase 3–7 workspace, upload context and dashboard before updating the React view. |
| 6 | `not_assessed` sent to backend | Human decision defaults to an empty selection, requires an explicit allowed outcome. |
| 7 | Document fetch failures appeared empty | A visible error state includes the backend message and Retry; stale clause content is hidden on failed selection. |
| 8 | Workspace fetch failures appeared empty | `state.live.error` is passed to both React pages with Retry. |
| 9 | Invalid clause review filter | One **Awaiting review** filter covers `review_required` and `ai_extracted`. |
| 10 | Slow response superseded later selection | Per-page request sequence counters ignore obsolete RPC results; React loading also ignores stale completions. |
| 11 | Guidance text lost | Shows `guidance_text` even when `requirement_text` exists. |
| 12 | Filter/search/finding/focus lost on save | React roots are reused for same-page updates (`render(true)`); local filter and selected finding state persist. |
| 13 | Version/range/counts/description missing | Document version and awaiting counts, clause page ranges and gap description are displayed. |
| 14 | Error/status jargon | Backend errors use `friendlyError`; `ai_extracted` shows **Awaiting review** and other machine labels are mapped. |
| 15 | Filter reset incomplete | Resets document search, clause search, classification and review status; empty library reads **No documents yet**. |
| 16 | Finding tap on phone | Selecting a finding scrolls to its details on narrow viewports. |
| 17 | Upload title too BNM-specific | **Add policy document**. |
| 18 | Effective date input | Removed from original upload sheet; read-only display says **Not recorded** until automated extraction/confirmation. |
| 19 | CI auto-push | Removed the `ui-library-gap` commit/push step from `react-dashboard-ci.yml`; CI only builds/tests/uploads artifacts. |

### New regression coverage

- Synthetic pending AI verdict is not a human decision; `not_assessed` cannot be saved without selecting a real outcome.
- Real `keyboard.type()` in clause reviewer reason, gap reviewer reason, action title/description, plus the shared Sheet ref fix.
- Synthetic document-selection failure and Gap workspace failure show Retry, rather than false empty states.
- Mock-authenticated shell drives fast B after slow A, validates B persists, creates a real mock-RPC action, and verifies the newly returned action in the existing Remediation page **without refresh**.
- Browser screenshots captured for 1366px and 390px, including Gap design/rebuilt side-by-side composites; CI output is the evidence.

### Build and deployment hold

`npm run build` in GitHub Actions regenerates `react-dashboard.js`/`react-dashboard.css` and compiled `dashboard-react/preview.html` as **verified CI artifacts**, and `index.html` now references `?v=ui-pr-b-hold-2`.

**Important:** Since CI auto-push is deliberately removed, the latest compiled JS/CSS and preview assets are **not automatically committed to the PR branch**. Claude must commit the verified outputs from the successful CI build artifact before merging. A passed build alone does not update GitHub Pages. The release must remain on HOLD until this is complete.

### Additional BACKEND NEEDED

- **Confirmed finding immutability:** `review_gap_finding_v2` must reject changes for `status in ('confirmed','remediated')`, independently of UI state.
- **Audited reopen action:** separate permission-gated RPC requiring an authorised actor, reason, audit event, previous/next status and a clear approved transition. Do not silently repurpose the review RPC.
- Existing PR B source provenance/effective-date verification, AI-suggested BU, senior officer map, BNM submission, source highlighting and authenticated PDF-at-page requirements remain unchanged.
