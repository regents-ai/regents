# Regents Visual Style Standard (`STYLE.md`)

This guide defines the target visual standard for onboarding screens, empty states, setup flows, choice cards, and product pages across `regents.sh` (web), complementing the canonical `design-system` tokens and [telemetry-cards-and-motion.md](telemetry-cards-and-motion.md).

## Visual Standard: Calm Editorial Developer-Tool Style (Light + Dark Mode)

Model onboarding, setup, workspace choice, and empty-state screens on a calm editorial developer-tool aesthetic: generous whitespace, crisp 1px hairlines (no heavy drop shadows), high-contrast typography hierarchy, quiet tinted surface separation, and first-class Human + Coding Agent paths.

### 1. Typography Trio
- **Page headline:** Editorial serif display (`24–28px`, regular/medium weight, tight tracking `-0.02em`) paired with a single muted 1-line subtitle (`13–14px`) below and at most ONE quiet accent text link on the far top-right (`Read the docs ↗`, no box or pill).
- **Card headers & body:** Clean system/geometric sans (`15–16px` medium-semibold card title + `13–14px` muted 1–2 line description, `1.5` line-height).
- **Command & terminal blocks:** Crisp monospace (`12.5–13.5px`) with muted `# 1. ...` numbered step comments, subtle accent `$` prompt marker (soft mint/emerald), high-contrast command text, and subtle right-aligned per-command copy icons.

### 2. Dual-Mode Surface, Border & CTA Token Matrix (Light + Dark Parity)
Design every screen simultaneously for **both Light Mode and Dark Mode** using semantic design tokens (`var(--color-*)`, `var(--hairline)`, `var(--radius-*)`, never hardcoded hex/rgb literals in stylesheets — verified by `node scripts/check-css-tokens.mjs platform`):

| Surface / Element | Light Mode | Dark Mode | Craft Rule |
| --- | --- | --- | --- |
| **Outer canvas** | Crisp white / cool off-white (`#FFFFFF` / `#FAFAFC`) | Deep neutral ink (`#0E0F14` / `#111218`) | Flat, airy, zero busy gradients or mesh blobs |
| **Primary / Featured card** | Whisper-tinted surface (`#F7F5FF` or `#F4F6FB`) + `1px` soft-accent hairline (`#E3DDFB` / `#DCE3F5`) | Subtle lifted tinted charcoal (`#171826` / `#151824`) + `1px` whisper-accent hairline (`rgba(167,139,250,0.22)` / `rgba(96,165,250,0.22)`) | `14–16px` radius, `24–28px` padding, **zero heavy shadows** |
| **Secondary / Neutral card** | Pure white (`#FFFFFF`) + `1px` cool gray hairline (`#E5E7EB`) | Elevated obsidian (`#14151C`) + `1px` neutral hairline (`rgba(255,255,255,0.09)`) | Same radius & padding; equal height with bottom-aligned CTAs |
| **Card header icon tile** | `32×32px` rounded-square (`8px` radius), `#FFFFFF` / `#F8FAFC` fill + `1px` `#E5E7EB` hairline | `32×32px` rounded-square, `rgba(255,255,255,0.05)` fill + `1px` `rgba(255,255,255,0.10)` hairline | Crisp `16–18px` monochrome icon inside; never oversized colorful gradient squares |
| **Embedded terminal / code well** | Deep slate-indigo recessed block (`#1E1B32`) + muted top chrome bar (`#26223D`) + `1px` border | Deeper recessed ink well (`#0A0B10`) + subtle top chrome bar (`#141520`) + `1px` `rgba(255,255,255,0.09)` hairline | Distinct recessed contrast in BOTH modes; optional quiet segmented switcher (`MACOS / LINUX` \| `WINDOWS`) inside chrome bar |
| **Primary CTA button** | Solid dark-ink full-width button (`#1F242D` bg, `#FFFFFF` text) — or single native accent blue on Settings sheets | Crisp inverted light-ink full-width button (`#F4F4F6` bg, `#111218` text) — or single native accent blue on Settings sheets | `40–44px` height, `10px` radius, anchored to card bottom via spacer; **one** solid primary CTA per card |
| **Secondary / Agent action button** | Clean outlined pill/rounded button (`#FFFFFF` bg, `1px` `#E2E5EC` border, `#18181B` text) | Clean outlined pill/rounded button (`rgba(255,255,255,0.04)` bg, `1px` `rgba(255,255,255,0.14)` border, `#F4F4F6` text) | Leading overlapping mini brand/agent icons + short action label (`Copy agent prompt`) + trailing copy icon |
| **Checklist bullets & inline links** | `15–16px` solid brand accent check circles + quiet inline accent text links (`Read the docs ↗`, `Learn more →`) | Slightly brightened dark-mode accent (`>= 4.5:1` contrast against dark card) for check circles & links | Max **3** concise 1-line bullets per card; never walls of text |
| **Bottom callout footer** | Full-width `1px` hairline top border + single muted 1-line sentence with inline accent link (`... →`) | Full-width `1px` `rgba(255,255,255,0.08)` top border + muted 1-line sentence with inline accent link | Never wrap secondary cross-links in loud colored alert banners |

### 3. Layout Rhythm & Human + Agent Duality
- **Two balanced choices over cluttered dashboards:** Present primary workflows as at most 2 equal-height, generous-padding cards side by side on desktop (`>= 720px`) stacking cleanly to 1 column at narrow widths (`320–640px`), with bottom-aligned CTAs.
- **Breathing room is a feature:** Keep generous vertical negative space inside benefit-list cards rather than stuffing extra metadata widgets, charts, or status badges into empty space.
- **Native Human + Coding Agent pairing:** Whenever a screen shows terminal/CLI/setup steps, pair the recessed terminal block with a quiet `"Using a coding agent?"` sub-row offering a 1-click outlined `Copy agent prompt` button (with crisp monochrome agent icons) so humans and agents share the exact same calm surface.
- **Strict restraint on pills & chrome:** Reserve segmented pills strictly for real mode/OS switchers (like `MACOS / LINUX | WINDOWS` in a terminal bar). Keep status tags, metadata, and helper links as plain muted text or hairline-separated rows.
