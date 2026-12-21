# First frontend PR — design system integration (review-only)

**Branch:** `ui-design-system-v1`  |  **Backend:** unchanged  |  **n8n:** unchanged

## Scope
- Loads the approved `design-system/tokens.css` and `design-system/components/bundle.css` after legacy screen styles, followed by a non-destructive app-shell stylesheet.
- Updates the live sign-in, header and bottom dock to use the premium glass/tint tokens and accessible focus/keyboard treatment. Existing screens and React dashboard mount remain unchanged.
- Keeps the current `get_my_access_v1` permissions gate; dock pages also respect the backend `pages` field (when present). BU scope stays enforced by existing RPCs. No frontend change to maker-checker or approval logic.
- Routes all 20 pre-existing shell RPC calls through `src/api/client.js`, with the approved allowlist and explicit errors for unapproved calls.
- Adds environment-specific public browser configuration in `src/api/environment.js`. GitHub Pages/main continues to use `aegis-ai-test` staging until an approved deployment-config change. `noventra-dev` values are intentionally unset: it cannot silently connect to staging or another project.
- Preserves existing **working** secure-storage upload and AI webhook calls; adds none.
- Introduces an opt-in synthetic mock adapter for future UI-only screens. **No mocked functions currently used on live screens**. UI mock screens MUST display `Sample data` before they ship.

## Manual acceptance tests — still required
1. Sign in using real test accounts for BU owner, HOD, Compliance, Head of Compliance and Auditor; capture screenshots of each home screen and dock. Validate available pages against `get_my_access_v1`.
2. Test focus order and keyboard tabbing on sign-in and dock, especially at 375 px mobile width. Confirm 44px targets, contrast and accessible labels.
3. Verify every previously existing page loads and its existing RPC actions still work; inspect browser console and network tab for errors.
4. Confirm no direct `rest/v1/<table>` fetch, no service-role keys, and no newly introduced n8n webhook requests.
5. Validate the existing React dashboard build and Playwright smoke test before a merge.
6. Check sign-out, session expiry and denied-access behavior. Ensure backend messages surface in existing error sheets (not success toasts).

## Known issues / questions for Claude
- The user specifies environment names `noventra-dev` and `aegis-ai-test`, but `noventra-dev` publishable deployment configuration was not supplied. Please provide its public URL and publishable key through deployment configuration **without adding secret keys**.
- Existing secure-upload browser code still calls Supabase Storage directly (not a table), and existing approved webhooks. Is this exception to the “RPC data access only” rule acceptable pending the migration?
- Some existing errors in legacy screens render toasts rather than iOS-style sheets. This PR preserves behavior; a dedicated error-sheet UX improvement may need its own accepted UI task.
- The current login has no high-confidence role screenshots because this agent did not have authenticated role accounts in a browser. **Do not call first-PR acceptance passed based only on static tests.**
- Design system previews include flow v8 screens but this PR deliberately does not wire their not-yet-approved backend actions.

## Validation run
- Static syntax checks of frontend API scripts and existing app IIFE: PASS.
- Source checks: 20 `api.rpc` calls, 0 `sb.rpc`, 0 `sb.from`, no hard-coded Supabase project values in `index.html`.
- New repo contract tests: `node --test tests/ui-shell-contract.test.mjs` (must execute in CI / checkout).
- React build: `cd dashboard-react && npm ci && npm run build && npm run test:smoke` (not yet executed in this environment).

**Review recommendation:** NOT VERIFIED until visual/role regression and the React build pass. No merge to `main`.
