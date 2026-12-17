#!/usr/bin/env node
// Enforces 100% design-system token purity across platform/assets/css/:
//   1. Zero hardcoded hex color literals outside assets/css/vendor/**.
//   2. Zero raw rgb()/rgba()/hsl()/hsla() color literals outside assets/css/vendor/**.
//   3. Zero non-token z-index values (every z-index must use var(--rg-layer-*),
//      auto, inherit, or 0).
//   4. Zero non-token border-radius literals (must use var(--radius-*), calc(var(--radius-*)...),
//      0, 50%, or inherit).
//   5. Zero specificity-hack !important rules outside @media (prefers-reduced-motion)
//      and [hidden] display rules.
//   6. Zero inline hex/z-index style= attributes in lib/regents_web/**/*.{ex,heex}.

import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const platformDir = process.argv[2] || "platform";

function siteFiles(folder, ...args) {
  const files = walk(join(platformDir, folder), ...args);
  for (const product of ["autolaunch", "keyfleet"]) {
    const dir = join(platformDir, product, folder);
    if (existsSync(dir)) files.push(...walk(dir, ...args));
  }
  return files;
}

function walk(dir, exts, ignoreDirNames = new Set()) {
  const out = [];
  for (const entry of readdirSync(dir)) {
    if (ignoreDirNames.has(entry)) continue;
    const full = join(dir, entry);
    const st = statSync(full);
    if (st.isDirectory()) {
      out.push(...walk(full, exts, ignoreDirNames));
    } else if (exts.some((ext) => entry.endsWith(ext))) {
      out.push(full);
    }
  }
  return out.sort();
}

function stripCssComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, (match) => match.replace(/[^\n]/g, " "));
}

const failures = [];

for (const file of siteFiles("assets/css", [".css"], new Set(["vendor"]))) {
  const rel = relative(platformDir, file);
  const raw = readFileSync(file, "utf8");
  const clean = stripCssComments(raw);
  const lines = clean.split("\n");

  let inReducedMotion = false;
  let reducedDepth = 0;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const lineNo = i + 1;

    if (/@media\s*\([^)]*prefers-reduced-motion\s*:\s*reduce\)/.test(line)) {
      inReducedMotion = true;
      reducedDepth = 0;
    }
    if (inReducedMotion) {
      for (const ch of line) {
        if (ch === "{") reducedDepth++;
        else if (ch === "}") {
          reducedDepth--;
          if (reducedDepth <= 0) inReducedMotion = false;
        }
      }
    }

    // Rule 1: zero hardcoded hex literals
    const hexMatches = line.match(/#[0-9a-fA-F]{3,8}\b/g);
    if (hexMatches) {
      failures.push(`${rel}:${lineNo}: hex literal (${hexMatches.join(", ")}) — use a canonical design-system token`);
    }

    // Rule 2: zero raw rgb()/rgba()/hsl()/hsla() literals
    const fnColorMatches = line.match(/\b(?:rgba?|hsla?)\(\s*\d[^)]*\)/g);
    if (fnColorMatches) {
      failures.push(`${rel}:${lineNo}: raw color function (${fnColorMatches.join(", ")}) — use color-mix() with canonical tokens`);
    }

    // Rule 3: zero non-token z-index values
    const zMatch = line.match(/z-index\s*:\s*([^;}\n]+)/);
    if (zMatch) {
      const val = zMatch[1].trim();
      const allowed = /^var\(--rg-layer-[a-z0-9-]+\)$/.test(val) || val === "auto" || val === "inherit" || val === "0";
      if (!allowed) {
        failures.push(`${rel}:${lineNo}: non-token z-index (${val}) — use var(--rg-layer-*)`);
      }
    }

    // Rule 4: zero non-token border-radius literals
    const radRe = /border-[a-z-]*radius\s*:\s*([^;}\n]+)/g;
    let rm;
    while ((rm = radRe.exec(line)) !== null) {
      const val = rm[1].trim();
      const singleTok = /^(?:0(?:px)?|50%|inherit|var\(--radius-(?:xs|sm|md|lg|xl|full)\))$/;
      const calcTok = /^calc\(\s*var\(--radius-(?:xs|sm|md|lg|xl|full)\)[^;{}]*\)$/;
      // Split top-level space-separated corners without splitting inside calc(...)
      const corners = [];
      let cur = "";
      let depth = 0;
      for (const ch of val) {
        if (ch === "(") depth++;
        else if (ch === ")") depth--;
        if (/\s/.test(ch) && depth === 0) {
          if (cur) corners.push(cur);
          cur = "";
        } else {
          cur += ch;
        }
      }
      if (cur) corners.push(cur);
      const allowed = corners.length >= 1 && corners.length <= 4 && corners.every((c) => singleTok.test(c) || calcTok.test(c));
      if (!allowed) {
        failures.push(`${rel}:${lineNo}: non-token border-radius (${val}) — use var(--radius-*)`);
      }
    }

    // Rule 5: zero non-a11y !important hacks
    if (/!important/.test(line)) {
      const prevLine = lines[i - 1] || "";
      const isHiddenRule = /\[hidden\]/.test(line) || /\[hidden\]/.test(prevLine);
      if (!inReducedMotion && !isHiddenRule) {
        failures.push(`${rel}:${lineNo}: specificity-hack !important — fix selector specificity instead`);
      }
    }
  }
}

// Rule 6: Inline style= checks in Elixir/HEEx web templates
for (const file of siteFiles("lib/regents_web", [".ex", ".heex"])) {
  const rel = relative(platformDir, file);
  const lines = readFileSync(file, "utf8").split("\n");
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (/style=/.test(line) && (/#[0-9a-fA-F]{3,8}\b/.test(line) || /z-index\s*:/.test(line))) {
      failures.push(`${rel}:${i + 1}: inline style= hex or z-index`);
    }
  }
}

if (failures.length > 0) {
  console.error(`CSS token purity failed (${failures.length} violation(s)):`);
  for (const f of failures) console.error(`  ${f}`);
  process.exit(1);
}

console.log("CSS token purity verified: 0 hardcoded hexes, 0 raw rgb/hsl literals, 0 non-token z-index values, 0 non-token border-radii, 0 !important hacks.");
