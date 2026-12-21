# Rollback points

Every commit below is part of `main`'s history. To inspect or restore one: `git checkout <commit>` or, on GitHub, open `https://github.com/mnameer18-create/aegis-grc/tree/<commit>`.

These replaced the former backup branches on 1 Dec 2026.

| Rollback point | Commit | Date | Description |
|---|---|---|---|
| `phase2-live-ai` | `75b6731d7f` | 24 Nov 2026 20:03 | Add global sign out control to Phase 2 app |
| `phase3-rag-mvp` | `2c00a721d6` | 24 Nov 2026 20:13 | Add Phase 3 RAG MVP setup guide |
| `noventra-canonical-pre-ios-restore-2026-11-29` | `c9a296c08b` | 29 Nov 2026 12:07 | fix: rebuild canonical Noventra UI from clean source |
| `noventra-ui-ios-v0.4` | `8a04fffb77` | 29 Nov 2026 21:59 | docs: lock Noventra v0.4 visual direction and version control |
| `noventra-ui-ios-v0.4.1` | `7c09154f2c` | 29 Nov 2026 22:03 | docs: record Noventra v0.4.1 branding update |
| `noventra-ui-ios-v0.4.3` | `bcfe2afc18` | 29 Nov 2026 22:38 | docs: record Noventra v0.4.3 dashboard restoration |
| `noventra-pre-phase7-2026-11-29` | `bcfe2afc18` | 29 Nov 2026 22:38 | docs: record Noventra v0.4.3 dashboard restoration |
| `noventra-pre-phase345-integration-2026-11-29` | `9276015537` | 29 Nov 2026 23:00 | docs(phase7): record deployment and controlled test |
| `noventra-pre-phase8-2026-11-30` | `cc603005b7` | 29 Nov 2026 15:49 | Refresh Noventra v0.6 integration overview |
| `noventra-pre-phase9-2026-11-30` | `f1a1659ce1` | 30 Nov 2026 08:45 | Update Noventra overview for Phase 8 completion |
| `noventra-pre-phase10-2026-11-30` | `491e177aa1` | 30 Nov 2026 20:30 | Verify Phase 9 acceptance |
| `v0.9.0` (Phase 10 complete) | `9837a468b5` | 30 Nov 2026 22:03 | Last commit of the former development branch `noventra-phase1-foundation` |
| `v0.9.1` (Phases 3–7 live) | `a9e182c1d9` | 1 Dec 2026 | Native live Phase 3–7 workspaces with authenticated, audited actions |
| `main-legacy-2026-11-29` | `2caa4624e5` | 29 Nov 2026 22:38 | Previous `main` line (v0.3/v0.4 publish commits) |
| `v0.10.0` (role-based access) | `6ba6c4a` | 1 Dec 2026 | Roles, permissions and Business Unit scoping (migrations 019–020) |
| `v0.10.1-candidate` | `4ceb790a67` | 1 Dec 2026 | Reg Library / Gap Assessment cleanup candidate; migration 021 and updated n8n exports pending independent assurance/live deployment verification |
| `v0.10.1` (Reg Library & Gap cleanup, gate passed with conditions) | `436032d` + `5462158` | 1 Dec 2026 | Migrations 021–022 applied; n8n AI Gap Assessment Engine and Secure Upload Intake republished (previous n8n versions kept in each workflow's version history) |
| `v0.10.2-ready-for-assurance` | `279ebacabe` | 1 Dec 2026 | H3: replaced nine Remediation/CET browser prompts with seven iOS-style in-app sheets; preserves raw database refusal messages inside sheets; same RPCs and permissions; no backend changes; pending Claude assurance |
| `v0.10.2-c3c4` (error alerting + regulatory retrieval) | `c03f23e` | 2 Dec 2026 | Migrations 023–026 applied; Error Alerts attached to all 7 Noventra workflows; 37 clause chunks loaded. Rollback: clear Error Workflow in each workflow's settings; delete chunks where `metadata->>'source'='regulatory_clause'`; earlier function bodies are in 013 (Phase 10 context) and 001 (match_regulatory_chunks) |
| `v0.11.0` (React Dashboard, internal live test) | `48634cd36bb1a07b70c96ed457454e2b6f7e4c28` | 8 Dec 2026 | React+TypeScript Dashboard with existing Noventra blue/white shell, live dashboard RPC, source-backed perspectives, no duplicate sidebar; GitHub Pages deployed successfully. Rollback to pre-React main `202f5032ae3433d82106f259a943677fc8de7d51` if critical defect. Independent client release remains HOLD. |
| `v0.11.1-design-preview` (design system preview, sample data) | `a1b0ed0` | 17 Dec 2026 | Adds static `design-system/` site (tokens, component CSS, flow v8 screens, interactive dashboard; sample data only, not connected to Supabase/n8n). App files untouched. Status 🟡 (sample-data screens). Rollback: delete `design-system/`, or return to `3cd945c4da1f7a8cfd54949f11000663f20f6cb6`. |

Note (22 Dec 2026): migrations 027–033 and the 006 quoting fix are on `main` via the clean replacement for PR #9 (verified on Dev `noventra-dev`). 027–031 match the live database; 032–035 applied to `aegis-ai-test` on 22 Dec (Dev and Live schema-identical; rollback of 032: re-create 003 ingest and 010 claim functions and drop the two triggers; 033: drop the four empty tenant tables). Rollback for the repo: revert that merge commit. PR #7's n8n workflow and `index.html` changes are set aside under the n8n freeze.
