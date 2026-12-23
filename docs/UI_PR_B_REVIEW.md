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
