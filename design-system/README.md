Noventra is an AI-powered GRC platform for Malaysian banks and financial institutions. The look is calm, premium and iOS-inspired: frosted-glass cards over soft colour washes, a bottom dock instead of a sidebar, large confident page titles, generous spacing. Keep that direction. Do not turn screens into a conventional enterprise dashboard with a left sidebar, dense grey tables and boxed panels.

Users are BU owners, HODs, Compliance officers, the Head of Compliance (HoC), senior management and auditors. Everything they read must hold up under audit, so the interface is precise, quiet and explicit about who decided what.

## Content fundamentals

- Write plainly, in sentence case: "Confirm and assign to BU", "Record submission". Button labels start with a verb.
- Name roles exactly: BU owner, HOD, Compliance, Head of Compliance (short form HoC only in tight spaces such as pills and chart axes).
- Keep regulatory terms intact: BNM, PD (policy document), S (Standard, mandatory), G (Guidance), CET (control effectiveness testing), CIM (Control Issue), Management meeting, BRMC, Responsibility Map.
- Say who acted and when: "HOD verified · 12 Jan 2027 · Farid Ismail". Never write a passive sentence that hides the actor.
- Mark AI output as AI, every time: the `AI suggested` badge, the AI verdict half of the verdict pair, the "AI summary" label. Add "Check the records before acting" under any AI summary.
- Dates are Malaysia time, written `31 Jan 2027` (day, short month, four-digit year). Times add `MYT`: `22:12 MYT`. Ranges use an en dash: `1 Jan 2026 – 17 Dec 2026`. Use `Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Kuala_Lumpur' })`.
- Use real Malaysian BU names in samples (Retail Banking, Islamic Banking, SME Banking, Cards & Payments, Treasury & Markets, Group Operations, IT Operations, Information Security) and label sample data with the `Sample data` pill.
- No emoji, no exclamation marks, no filler statistics.

## Visual foundations

**Colour.** Ground every page in `bg` with the three washes `bg-tint-blue`, `bg-tint-violet` and `bg-tint-teal` (use `.nv-canvas`). Put content on `glass` cards, never directly on a wash. Text is `ink`; secondary text and small grey labels are `ink-secondary` (darkened from #738198, which failed contrast, to #55657c: 5.3:1 or better on every light ground). `accent` (#2f6d9f, darkened from #397eb3 so white text on it passes 5.5:1) is for primary buttons, the active dock item, selected segments and one highlight series in a chart. Use `link` for inline links.

**Status colour.** Each status has a soft fill and an ink for text on it: `success-soft`/`success-ink`, `warning-soft`/`warning-ink`, `danger-soft`/`danger-ink`, `info-soft`/`info-ink`, `ai-soft`/`ai-ink`, `neutral-soft`/`neutral-ink`. Solid marks use `success`, `warning`, `danger`, `ai` with their `on-*` text. Violet (`ai`) means AI or "awaiting HOD" and nothing else. Colour is never the only signal: every status pill carries an icon and words, and every chart has labels, a legend, gaps between segments and a hatch for Not applicable.

**Charts.** `chart-compliant` (Compliant, Pass) is the darkest series, `chart-partial` and `chart-noncompliant` are mid-tone, and `chart-na` is always hatched. Fail lines are dashed with square points; Pass lines are solid with round points. Heatmaps step through `heat-0` to `heat-5` and print the number in every cell (`ink` on 0–3, `ink-inverse` on 4–5).

**Type.** One family, the system UI stack (`--font-sans`: -apple-system, Segoe UI, Inter fallback). No web fonts are loaded. Page titles are `text-title-1` (44px, weight 685, tight tracking), dropping to `text-title-2` under 640px. The dashboard hero line is `text-display`. Above each title sits a `text-eyebrow` (11px, uppercase, 1.5px tracking, `ink-secondary`). Body is `text-body` (14px, line height 1.65). Card titles are `text-headline`. Numbers use `text-metric` or `text-metric-lg` with tabular figures.

**Spacing and layout.** A 4px base (`space-1` to `space-16`). Content is centred at `size-content` (1220px) with `space-10` sides on desktop and `space-4` on phones. Glass cards pad `space-6`. Keep `space-12` above the page title and `space-16` clearance above the dock. Detail pages use a queue on the left (`nv-split-side`) and a detail card on the right (`nv-split-main`); they stack on phones.

**Glass, radius, elevation.** Glass cards: `glass` fill, 1px `glass-border`, backdrop blur `blur-card` with saturate(1.4), `shadow-card`, `radius-xl`. The dock, sheets and tooltips use `glass-strong` because they sit over busy content. Radii: `radius-sm` controls, `radius-md` inner panes and queue items, `radius-lg` metric tiles, `radius-xl` cards, `radius-2xl` dock and sheets, `radius-pill` pills and chips. Raise a card to `shadow-raised` only on hover of an interactive card. No coloured left-border cards.

**Motion.** Quick and quiet: `duration-fast` for hover and press, `duration-base` for segments and chips, `duration-slow` for sheets and toasts, all on `ease-standard`. Under `prefers-reduced-motion` every animation and transition stops; skeletons go flat.

**States.** Every component and widget has default, hover, focus, disabled, loading (skeleton, `aria-busy`), empty (says why, offers the next step) and error (says what failed, offers Retry, and leaves the rest of the page working).

## Iconography

Line icons on a 24px grid, 1.75px stroke, round caps and joins, drawn inline as SVG with `currentColor` so they follow the text colour. Use them at 20px (22px in the dock, 13–14px in pills). Noventra supplied no icon set; the icons in the previews are stand-ins drawn for this system, so swap them for the product's own set if one exists. The brand mark is the letter N on a rounded square filled with a `brand-navy` to `brand-steel` gradient (`.nv-mark`). No logo file was supplied, so the mark is set in type.

## Accessibility guidelines

- **Contrast (WCAG 2.1 AA).** Text holds 4.5:1 on its ground in both themes, including 11–12px grey labels (`ink-secondary`). Control borders (`control-border`), focus rings, icons that carry meaning and chart marks hold 3:1. Each colour token's note states its ratio.
- **Touch targets.** Every hit target is at least 44 × 44px (`size-touch`). Segments and chips that render shorter sit inside a 44px row.
- **Keyboard.** Everything works with Tab, Shift+Tab, Enter, Space and Esc. Focus is a solid 2px `focus-ring` outline with a 2px offset, never removed. Sheets trap focus, close on Esc and return focus to what opened them. Chart segments, heatmap cells and tiles are focusable buttons that open the same drill-down as a click.
- **Status without colour.** Pills pair an icon and words; escalation badges show L0/L1/L2 and who holds the item; clause tags show S or G in a filled or outlined disc; charts use labels, line styles, point shapes and hatching.
- **Dates.** Malaysia time, `31 Jan 2027`, and `MYT` on times.
- **Phone width (under 640px).** The dock spans the width with four destinations plus More; titles drop to `text-title-2`; metric tiles go two across; queue and detail, source panes and approval trails stack; segmented choices go full width; sheets open from the bottom; tables scroll inside their card. See the Phone width card.
- **Read-only audit.** Auditors see the same screens with actions disabled (not hidden), a read-only banner, and a note that their drill-downs are logged.

## Components

Components are plain CSS classes in `components/bundle.css` (prefix `nv-`); there is no JavaScript bundle. Each component card shows the markup and every state. Mark up controls with real `<button>`, `<a href>`, `<input>`, `<select>`, `<label>` and `<fieldset>`. The screen cards (Gap Assessment, Remediation, CET Testing, Control Issues, Board & Management meeting Reports, Phone width) show the system applied, and the Compliance dashboard card is a working home screen with sample data.
