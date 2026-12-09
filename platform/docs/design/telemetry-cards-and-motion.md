# Telemetry Cards, Tonal Variance, and Motion Guide

This guide defines the card surface, subtle color-variance, micro-telemetry, and motion
standard shared across **Techtree**, **Keyfleet**, and **Autolaunch** (both their
marketing overview pages and app surfaces).

It translates the crisp frontier-telemetry deck aesthetic — distinct tonal card surfaces,
minimal geometric marks, left-to-right real-data tracks, and tabular-nums figure reveals —
directly into Regents' existing product palettes and token-purity contract.

## 1. Canonical Ownership

| Layer | Canonical owner |
| --- | --- |
| Tonal card tokens & surface variance CSS | `platform/assets/css/components/telemetry_cards.css` |
| Geometric glyphs, sparklines & bar tracks | `RegentsWeb.Components.TelemetryCard` (`platform/lib/regents_web/components/telemetry_card.ex`) |
| First-sight stagger, SVG line-draw, bar sweep & count-up | `TelemetryDeck` hook (`platform/assets/js/hooks/motion/telemetry_deck.ts`) |
| Token purity verifier (`0` violations) | `node scripts/check-css-tokens.mjs platform` |

Never fork a parallel card-tone or card-animation system inside a single product stylesheet.

## 2. Keep Each Product's Palette — Add Subtle Card-to-Card Variance

Multi-card grids should never read as twelve identical flat white or black rectangles.
At the same time, every product keeps its own established palette in both light and dark
themes. Derive all card variance exclusively via `color-mix(in oklab, ...)` from canonical
tokens in `design_system_tokens.css`.

Apply `data-card-tone="1"` through `"6"` (or `TelemetryCard.tone_for(index)`) on cards inside
grids, lists, and decks:

| Tone | Techtree (`Canopy`) | Keyfleet (`Platform`) | Autolaunch (`Autolaunch`) |
| --- | --- | --- | --- |
| `1` | Canopy Forest / Lime (`--palette-canopy-*`) | Tangerine Warm (`--palette-tangerine-*`) | Tangerine (`--palette-tangerine-*`) |
| `2` | Canopy Emerald (`--palette-canopy-emerald`) | Powder Blue (`--palette-powder-blue` / `--color-info`) | Robinhood Emerald (`--color-success` / `--palette-chain-robinhood`) |
| `3` | Lattice Teal (`--color-category-7`) | Sea Emerald (`--color-success`) | Base Cobalt (`--palette-chain-base` / `--palette-cell-rise`) |
| `4` | Slate Cobalt (`--color-category-8`) | Cornflower (`--palette-cornflower`) | Powder Seam (`--color-info` / `--palette-cell-seam`) |
| `5` | Warm Ochre (`--color-category-3`) | Amber (`--color-warning`) | Warm Peach (`--palette-tangerine-peach*`) |
| `6` | Violet (`--color-category-5`) | Charcoal / Platinum (`--palette-charcoal` / `--palette-platinum`) | Signal Ochre (`--color-category-3` / `--color-warning`) |

### Surface Depth & Contrast Rules

- **Directional tonal wash:** Tinted cards use a gentle `155deg in oklab` wash (`7%` light /
  `12%` dark) fading smoothly into `--color-surface`, paired with a tonal `1px` edge
  (`24–30%` `--tc-accent` mixed into `--hairline`) and a crisp `inset 0 1px 0` top sheen.
- **Spotlight break (`data-card-variant="spotlight"`):** Use sparingly (at most one card per
  band) to create a high-contrast deep tonal anchor using the product's own deep surface
  (`--tc-spot-bg`).
- **Dark instrument cards (`ValueCards`, `HomeProducts`):** Mix `10%` of each card's own
  accent tint into the top-left of its obsidian card surface so dark grids carry subtle
  temperature variance instead of uniform flat black.
- **Contrast floor:** Body text and headings must maintain `>= 4.5:1` contrast in both light
  and dark modes. Never wash a light card past `12%` saturation behind muted text.
- **Cascade discipline:** Product card rules that want tonal washes should set
  `background-color` (not the `background` shorthand) on `:hover` so the directional tonal
  gradient stays intact.

## 3. Card Anatomy & Micro-Telemetry Rules

Organize multi-metric or showcase cards into three calm zones:

1. **Top micro-telemetry line (`.rg-tcard__top`):**
   - Left: a short, plain sentence-case caption (`Held-out pass rate`, `DEX router`,
     `Free · Private`) — never uppercase monospace `// 01 — MODULE ACTIVE` eyebrows.
   - Right: one 22×22 geometric glyph via `<TelemetryCard.glyph kind={...} />` cycling
     across four monochrome+accent families: `:bars`, `:matrix`, `:orbit`, `:triad`.
2. **Real-data visual (optional, data-backed only):**
   - Use `<TelemetryCard.bar_track rows={...} />` for bounded comparisons (e.g. Original vs
     Revised held-out pass rate, Keys claimed vs supply, Frontier vs Baseline speedup).
   - Use `<TelemetryCard.sparkline points={...} />` only when plotting genuine ordered
     observations (never decorative sine waves or fabricated trends).
3. **Middle identity & bottom anchor:**
   - Display heading (`--font-family-title`), 1–2 plain-spoken sentences, tabular-nums
     headline figure (`font-variant-numeric: tabular-nums`, optionally marked
     `data-telemetry-count` for first-sight reveal), and a quiet bottom action link whose
     arrow glides `translateX(3px)` on desktop pointer hover.

## 4. Motivated Motion Budget (`TelemetryDeck`)

Attach `phx-hook="TelemetryDeck"` on LiveView card grids (or `data-telemetry-deck` on
server-rendered static grids).

| Motion element | Trigger | Properties & curve | Duration |
| --- | --- | --- | --- |
| Card arrival cascade (`[data-tcard]`, max 12) | First intersection | `opacity` + `translateY(10px) scale(0.988) -> none`, `cubic-bezier(0.23, 1, 0.32, 1)` | `280ms` (non-uniform `~38–42ms` stagger) |
| SVG sparkline draw (`[data-telemetry-line]`) | First intersection | `stroke-dashoffset: 1 -> 0` (`pathLength="1"`) + endpoint dot settle | `620ms` ease-out |
| Bar sweep (`[data-telemetry-bar]`) | First intersection | GPU `transform: scaleX(0) -> scaleX(1)` (`transform-origin: left`) | `540ms` ease-out |
| Headline figure count-up (`[data-telemetry-count]`) | First intersection | `tabular-nums` quartic ease-out roll to exact server string | `580ms` |
| Desktop hover lift (`[data-card-interactive]`) | `@media (hover: hover) and (pointer: fine)` | `transform: translateY(-2px)`, `--shadow-md`, tonal border brighten | `200ms` `--ease-out` |
| Tactile press (`:active`) | Pointer active | `transform: scale(0.988)` (or `var(--active-scale)`) | `140ms` `--ease-out` |

### Hard Motion Guardrails

- **Never hide SSR content in CSS:** Server HTML always renders at full opacity and exact
  truth. `TelemetryDeck` animates via WAAPI `fill: "backwards"` only after intersecting.
- **LiveView patch safety:** `TelemetryDeck.beforeUpdate` cancels any in-flight number roll
  and restores exact server text before LiveView diffs the DOM.
- **Reduced motion (`prefers-reduced-motion: reduce`):** Drops all spatial lifts, stagger
  translations, line draws, bar sweeps, and number rolls; preserves tonal card variance and
  crisp color/border state feedback.
- **No unmotivated animation:** Never animate 100+/day keyboard actions, form typing, or
  static status badges (no fake pulsing green dots on static labels).
- **No emojis in controls or headings:** Use `<TelemetryCard.glyph />` or `Regent.Icons`.
