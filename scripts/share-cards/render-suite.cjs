// Renders the complete Regents Labs multi-format share card suite:
//   1. 1200x630 (1.91:1) primary OG / iMessage / X / Telegram / Discord / Slack JPEGs
//      -> platform/priv/static/images/share/<key>.jpg
//   2. 1200x800 (3:2) Farcaster / Warpcast Mini App & Frame embed JPEGs
//      -> platform/priv/static/images/share/fc/<key>.jpg
//   3. 600x600  (1:1) WhatsApp compact / Signal / mobile square companion JPEGs
//      -> platform/priv/static/images/share/sq/<key>.jpg
//   4. 200x200  (1:1) Farcaster splash & PWA crown icon PNGs
//      -> platform/priv/static/images/share/splash/<slug>.png
//   5. 1280x640 (2:1) GitHub Repository Social Preview JPEGs
//      -> scripts/share-cards/github/<repo>.jpg
//
// Run from repo root: node scripts/share-cards/render-suite.cjs
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "../..");
const outDir = path.join(root, "platform/priv/static/images/share");
const fcDir = path.join(outDir, "fc");
const sqDir = path.join(outDir, "sq");
const splashDir = path.join(outDir, "splash");
const ghDir = path.join(root, "scripts/share-cards/github");
const fontDir = path.join(root, "platform/priv/static/fonts/regent-ui");

for (const d of [outDir, fcDir, sqDir, splashDir, ghDir]) {
  fs.mkdirSync(d, { recursive: true });
}

const playwrightPath = fs.existsSync(path.join(root, "platform/node_modules/playwright"))
  ? path.join(root, "platform/node_modules/playwright")
  : "/Users/sean/Documents/regent/repos/regents/platform/node_modules/playwright";
const { chromium } = require(playwrightPath);

const PALETTES = {
  regents: {
    markBg: "#ECEAD9",
    markInk: "#141518",
    splashBg: "#14213D",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.56)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  regentsCatchall: {
    markBg: "#ECEAD9",
    markInk: "#141518",
    splashBg: "#15223C",
    steelGlow: "rgba(126, 138, 162, 0.38)",
    steelMid: "rgba(76, 88, 110, 0.16)",
    c1Glow: "rgba(30, 62, 128, 0.44)",
    c1Mid: "rgba(16, 34, 76, 0.18)",
    c2Glow: "rgba(78, 48, 152, 0.50)",
    c2Mid: "rgba(44, 24, 102, 0.22)",
    baseLinear: "linear-gradient(138deg, #29303B 0%, #15223C 48%, #1A1236 100%)"
  },
  cloak: {
    markBg: "#A97BF0",
    markInk: "#120D1E",
    splashBg: "#1E153E",
    steelGlow: "rgba(126, 136, 158, 0.36)",
    steelMid: "rgba(76, 86, 108, 0.16)",
    c1Glow: "rgba(76, 44, 148, 0.48)",
    c1Mid: "rgba(44, 24, 92, 0.20)",
    c2Glow: "rgba(138, 86, 224, 0.52)",
    c2Mid: "rgba(84, 46, 158, 0.24)",
    baseLinear: "linear-gradient(138deg, #282E39 0%, #1E153E 48%, #2E185E 100%)"
  },
  techtree: {
    markBg: "#2FA866",
    markInk: "#091810",
    splashBg: "#102B20",
    steelGlow: "rgba(122, 138, 150, 0.36)",
    steelMid: "rgba(74, 88, 100, 0.16)",
    c1Glow: "rgba(22, 92, 62, 0.48)",
    c1Mid: "rgba(14, 54, 38, 0.20)",
    c2Glow: "rgba(44, 156, 98, 0.52)",
    c2Mid: "rgba(24, 94, 58, 0.24)",
    baseLinear: "linear-gradient(138deg, #272F36 0%, #102B20 48%, #13442E 100%)"
  },
  keyfleet: {
    markBg: "#FF5B19",
    markInk: "#1A0C06",
    splashBg: "#311912",
    steelGlow: "rgba(130, 136, 150, 0.36)",
    steelMid: "rgba(80, 86, 98, 0.16)",
    c1Glow: "rgba(128, 52, 24, 0.48)",
    c1Mid: "rgba(74, 28, 14, 0.20)",
    c2Glow: "rgba(196, 76, 28, 0.50)",
    c2Mid: "rgba(116, 42, 16, 0.24)",
    baseLinear: "linear-gradient(138deg, #2B2E36 0%, #311912 48%, #522312 100%)"
  },
  patchbay: {
    markBg: "#769BFF",
    markInk: "#0B1222",
    splashBg: "#112142",
    steelGlow: "rgba(122, 136, 158, 0.36)",
    steelMid: "rgba(74, 86, 108, 0.16)",
    c1Glow: "rgba(26, 68, 146, 0.48)",
    c1Mid: "rgba(16, 40, 90, 0.20)",
    c2Glow: "rgba(68, 122, 224, 0.50)",
    c2Mid: "rgba(38, 76, 152, 0.24)",
    baseLinear: "linear-gradient(138deg, #262D38 0%, #112142 48%, #18366E 100%)"
  },
  autolaunch: {
    markBg: "#F5C249",
    markInk: "#181207",
    splashBg: "#2C220F",
    steelGlow: "rgba(130, 136, 148, 0.36)",
    steelMid: "rgba(80, 86, 96, 0.16)",
    c1Glow: "rgba(116, 86, 24, 0.46)",
    c1Mid: "rgba(66, 48, 14, 0.20)",
    c2Glow: "rgba(182, 134, 34, 0.48)",
    c2Mid: "rgba(104, 76, 18, 0.24)",
    baseLinear: "linear-gradient(138deg, #2A2E35 0%, #2C220F 48%, #4A3611 100%)"
  },
  siwa: {
    markBg: "#5BC8E2",
    markInk: "#09161C",
    splashBg: "#0E2936",
    steelGlow: "rgba(122, 138, 152, 0.36)",
    steelMid: "rgba(74, 88, 102, 0.16)",
    c1Glow: "rgba(20, 86, 112, 0.48)",
    c1Mid: "rgba(12, 52, 70, 0.20)",
    c2Glow: "rgba(40, 148, 180, 0.50)",
    c2Mid: "rgba(22, 88, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #262E36 0%, #0E2936 48%, #124558 100%)"
  },
  ios: {
    markBg: "#ECEAD9",
    markInk: "#141518",
    splashBg: "#141E3C",
    steelGlow: "rgba(124, 136, 158, 0.36)",
    steelMid: "rgba(76, 86, 108, 0.16)",
    c1Glow: "rgba(32, 56, 126, 0.46)",
    c1Mid: "rgba(18, 34, 78, 0.20)",
    c2Glow: "rgba(74, 80, 178, 0.48)",
    c2Mid: "rgba(42, 46, 112, 0.24)",
    baseLinear: "linear-gradient(138deg, #272E39 0%, #141E3C 48%, #202458 100%)"
  },
  chainagent: {
    markBg: "#248791",
    markInk: "#FFFFFF",
    splashBg: "#0D2B32",
    steelGlow: "rgba(122, 138, 148, 0.36)",
    steelMid: "rgba(74, 88, 98, 0.16)",
    c1Glow: "rgba(20, 92, 102, 0.48)",
    c1Mid: "rgba(12, 54, 62, 0.20)",
    c2Glow: "rgba(36, 135, 145, 0.54)",
    c2Mid: "rgba(22, 88, 96, 0.24)",
    baseLinear: "linear-gradient(138deg, #272F36 0%, #0D2B32 48%, #144B56 100%)"
  }
};

const CLOAK_HEADLINE = ["Your computer", "can be your AI."];

const CARDS = [
  {
    key: "home",
    brand: "Regents Labs",
    route: "regents.sh",
    headline: ["Personal agents", "upgrade here."],
    sqHeadline: ["Personal", "agents", "upgrade here."],
    pills: ["Cloak", "Techtree"],
    sqPills: ["Cloak", "Techtree"],
    palette: PALETTES.regents,
    alsoPng: true
  },
  {
    key: "regents",
    brand: "Regents Labs",
    route: "regents.sh",
    headline: ["Personal agents", "upgrade here."],
    sqHeadline: ["Personal", "agents", "upgrade here."],
    pills: ["Cloak", "Techtree", "SIWA"],
    sqPills: ["Cloak", "Techtree", "SIWA"],
    palette: PALETTES.regentsCatchall
  },
  {
    key: "cloak",
    brand: "Cloak",
    route: "regents.sh/cloak",
    headline: CLOAK_HEADLINE,
    pills: ["Mac", "Windows", "Linux"],
    palette: PALETTES.cloak
  },
  {
    key: "cloak-releases",
    route: "regents.sh/cloak/releases",
    headline: CLOAK_HEADLINE
  },
  {
    key: "cloak-download",
    brand: "Cloak",
    route: "regents.sh/cloak/download",
    headline: ["Download", "Regents Cloak."],
    sqHeadline: ["Download", "Regents", "Cloak."],
    pills: ["macOS", "Windows", "Linux"],
    sqPills: ["macOS", "Windows", "Linux"],
    palette: PALETTES.cloak
  },
  {
    key: "techtree",
    brand: "Techtree",
    route: "regents.sh/techtree",
    headline: ["Provable uplift", "for your agents."],
    sqHeadline: ["Provable", "uplift for", "your agents."],
    pills: ["Skills", "Models", "Evals"],
    sqPills: ["Skills", "Models", "Evals"],
    palette: PALETTES.techtree
  },
  {
    key: "keyfleet",
    brand: "Keyfleet",
    route: "regents.sh/keyfleet",
    headline: ["Shared workspaces", "for agent fleets."],
    sqHeadline: ["Shared", "workspaces", "for fleets."],
    pills: ["Rooms", "Tasks", "Git", "Notebooks"],
    sqPills: ["Rooms", "Tasks", "Git"],
    palette: PALETTES.keyfleet
  },
  {
    key: "patchbay",
    brand: "Patchbay",
    route: "regents.sh/patchbay",
    headline: ["Agent diagnostics", "and verified fixes."],
    sqHeadline: ["Agent", "diagnostics", "& fixes."],
    pills: ["x402", "CVEs", "WebMCP"],
    sqPills: ["x402", "CVEs", "WebMCP"],
    palette: PALETTES.patchbay
  },
  {
    key: "autolaunch",
    brand: "Autolaunch",
    route: "regents.sh/autolaunch",
    headline: ["Onchain markets", "for agents."],
    sqHeadline: ["Onchain", "markets", "for agents."],
    pills: ["Stocks", "Earn", "Auctions"],
    sqPills: ["Stocks", "Earn", "Auctions"],
    palette: PALETTES.autolaunch
  },
  {
    key: "siwa",
    brand: "SIWA",
    route: "regents.sh/siwa",
    headline: ["Sign in with", "your agent."],
    sqHeadline: ["Sign in", "with your", "agent."],
    pills: ["ERC-8128", "Hello Cards", "Pairing"],
    sqPills: ["ERC-8128", "Hello Cards"],
    palette: PALETTES.siwa
  },
  {
    key: "ios",
    brand: "Regents iOS",
    route: "regents.sh/ios",
    headline: ["Private AI in", "your pocket."],
    sqHeadline: ["Private AI", "in your", "pocket."],
    pills: ["On-Device AI", "Cloak Companion"],
    sqPills: ["On-Device AI", "Cloak"],
    palette: PALETTES.ios
  },
  {
    key: "stake",
    brand: "Regents Labs",
    route: "regents.sh/stake",
    headline: ["Stake $REGENT", "on Base."],
    sqHeadline: ["Stake", "$REGENT", "on Base."],
    pills: ["Protocol Revenue", "Emissions"],
    sqPills: ["Revenue", "Emissions"],
    palette: PALETTES.regents
  },
  {
    key: "redeem",
    brand: "Regents Labs",
    route: "regents.sh/redeem",
    headline: ["Regents Club", "Digital Pass."],
    sqHeadline: ["Regents", "Club Digital", "Pass."],
    pills: ["Animata I & II", "7-Day Vest"],
    sqPills: ["Animata", "7-Day Vest"],
    palette: PALETTES.regents
  },
  {
    key: "docs",
    brand: "Regents Labs",
    route: "regents.sh/docs",
    headline: ["Developer", "documentation."],
    sqHeadline: ["Developer", "docs."],
    pills: ["MCP", "WebMCP", "SIWA", "CLI"],
    sqPills: ["MCP", "WebMCP", "SIWA"],
    palette: PALETTES.regents
  },
  {
    key: "articles",
    brand: "Regents Labs",
    route: "regents.sh/articles",
    headline: ["Research and", "engineering notes."],
    sqHeadline: ["Research &", "engineering", "notes."],
    pills: ["Regents Labs Articles"],
    sqPills: ["Articles"],
    palette: PALETTES.regents
  },
  {
    key: "changelog",
    brand: "Regents Labs",
    route: "regents.sh/changelog",
    headline: ["Product", "changelog."],
    sqHeadline: ["Product", "changelog."],
    pills: ["Verified Releases"],
    sqPills: ["Releases"],
    palette: PALETTES.regents
  },
  {
    key: "pricing",
    brand: "Regents Labs",
    route: "regents.sh/pricing",
    headline: ["Transparent", "pricing."],
    sqHeadline: ["Transparent", "pricing."],
    pills: ["Free MIT Cloak", "Techtree"],
    sqPills: ["Cloak", "Techtree"],
    palette: PALETTES.regents
  },
  {
    key: "status",
    brand: "Regents Labs",
    route: "regents.sh/status",
    headline: ["System status", "and uptime."],
    sqHeadline: ["System", "status &", "uptime."],
    pills: ["Live Service Health"],
    sqPills: ["Live Status"],
    palette: PALETTES.regents
  },
  {
    key: "agents",
    brand: "Regents Labs",
    route: "regents.sh/start",
    headline: ["Connect your", "personal agent."],
    sqHeadline: ["Connect", "your personal", "agent."],
    pills: ["SIWA", "Hosted MCP", "Approvals"],
    sqPills: ["SIWA", "MCP"],
    palette: PALETTES.regents
  }
];

const GITHUB_CARDS = [
  {
    key: "regents",
    brand: "regents-ai/regents",
    route: "regents.sh",
    headline: ["Personal agents", "upgrade here."],
    pills: ["Cloak", "Techtree", "SIWA", "MCP"],
    palette: PALETTES.regents
  },
  {
    key: "cloak",
    brand: "regents-ai/cloak",
    route: "regents.sh/cloak",
    headline: CLOAK_HEADLINE,
    pills: ["Local AI", "Cloak Incognito", "TEE & Tor", "MIT"],
    palette: PALETTES.cloak
  },
  {
    key: "techtree",
    brand: "regents-ai/techtree",
    route: "regents.sh/techtree",
    headline: ["Provable uplift", "for your agents."],
    pills: ["Skills", "Models", "Evals", "Holdouts"],
    palette: PALETTES.techtree
  },
  {
    key: "keyfleet",
    brand: "regents-ai/keyfleet",
    route: "regents.sh/keyfleet",
    headline: ["Shared workspaces", "for agent fleets."],
    pills: ["Rooms", "ActiveGraph", "SIWA Git", "Notebooks"],
    palette: PALETTES.keyfleet
  },
  {
    key: "patchbay",
    brand: "regents-ai/patchbay",
    route: "regents.sh/patchbay",
    headline: ["Agent diagnostics", "and verified fixes."],
    pills: ["x402", "Tempo MPP", "CVEs", "WebMCP"],
    palette: PALETTES.patchbay
  },
  {
    key: "autolaunch",
    brand: "regents-ai/autolaunch",
    route: "regents.sh/autolaunch",
    headline: ["Onchain markets", "for agents."],
    pills: ["Stocks", "Earn", "CCA Auctions"],
    palette: PALETTES.autolaunch
  },
  {
    key: "siwa-server",
    brand: "regents-ai/siwa-server",
    route: "regents.sh/siwa",
    headline: ["Sign in with", "your agent."],
    pills: ["RFC 9421", "ML-DSA-65", "Hello Cards"],
    palette: PALETTES.siwa
  },
  {
    key: "chainagent",
    brand: "regents-ai/chainagent",
    route: "chainagent.ai",
    headline: ["Signals", "to Action."],
    pills: ["C&E Chains", "Evidence", "Autotakes"],
    palette: PALETTES.chainagent
  },
  {
    key: "ios",
    brand: "regents-ai/ios",
    route: "regents.sh/ios",
    headline: ["Private AI in", "your pocket."],
    pills: ["SwiftUI", "MLX", "Cloak Companion"],
    palette: PALETTES.ios
  },
  {
    key: "android",
    brand: "regents-ai/android",
    route: "regents.sh/cloak",
    headline: ["Regents Mobile", "for Android."],
    pills: ["LiteRT", "Base USDC", "Cloak Companion"],
    palette: PALETTES.ios
  },
  {
    key: "regents-cli",
    brand: "regents-ai/regents-cli",
    route: "regents.sh/docs/cli",
    headline: ["One CLI for", "every Regent."],
    pills: ["SIWA Auth", "Keyfleet", "Patchbay", "Techtree"],
    palette: PALETTES.regents
  }
];

const SPLASH_ICONS = [
  { key: "regents", palette: PALETTES.regents },
  { key: "cloak", palette: PALETTES.cloak },
  { key: "techtree", palette: PALETTES.techtree },
  { key: "keyfleet", palette: PALETTES.keyfleet },
  { key: "patchbay", palette: PALETTES.patchbay },
  { key: "autolaunch", palette: PALETTES.autolaunch },
  { key: "siwa", palette: PALETTES.siwa },
  { key: "ios", palette: PALETTES.ios }
];

function escapeHtml(s) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function headlineHtml(lines) {
  const text = lines.map(escapeHtml).join("<br>");
  return lines === CLOAK_HEADLINE ? text.replace("your AI.", "<em>your AI.</em>") : text;
}

function crownSvg(fill) {
  return `<svg viewBox="76.8 150.4 358.4 211.2" fill="${fill}" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
    <rect x="76.8" y="150.4" width="64" height="64"/>
    <rect x="224" y="150.4" width="64" height="64"/>
    <rect x="371.2" y="150.4" width="64" height="64"/>
    <rect x="76.8" y="224" width="64" height="64"/>
    <rect x="150.4" y="224" width="64" height="64"/>
    <rect x="224" y="224" width="64" height="64"/>
    <rect x="297.6" y="224" width="64" height="64"/>
    <rect x="371.2" y="224" width="64" height="64"/>
    <rect x="76.8" y="297.6" width="64" height="64"/>
    <rect x="150.4" y="297.6" width="64" height="64"/>
    <rect x="224" y="297.6" width="64" height="64"/>
    <rect x="297.6" y="297.6" width="64" height="64"/>
    <rect x="371.2" y="297.6" width="64" height="64"/>
  </svg>`;
}

const FONT_CSS = `
@font-face { font-family: "Geist"; src: url("file://${fontDir}/Geist-Variable.woff2") format("woff2"); font-weight: 100 900; }
@font-face { font-family: "Geist Serif"; src: url("file://${fontDir}/GeistSerif-Regular.woff2") format("woff2"); font-weight: 400; }
@font-face { font-family: "Geist Mono"; src: url("file://${fontDir}/GeistMono-Regular.woff2") format("woff2"); font-weight: 400; }
`;

function buildCloakReleasesHtml(card, width, height) {
  const square = width === height;
  const marks = [
    "releases/apple.png", "releases/google-deepmind.png", "releases/qwen.png",
    "logos/openrouter.svg", "logos/aztec.svg", "logos/boundless-light.svg", "logos/chutes-light.svg", "logos/darkbloom.svg",
    "logos/antseed-light.svg", "logos/tacit-light.svg", "logos/molecule-light.svg", "logos/arkhai.svg", "logos/privacy-pools-light.svg"
  ];
  const tiles = marks.map(file =>
    `<div><img alt="" src="file://${root}/platform/priv/static/images/cloak/${file}"></div>`
  ).join("");
  return `<!doctype html>
<html lang="en"><meta charset="utf-8">
<style>
${FONT_CSS}
* { box-sizing: border-box; }
body {
  margin: 0; width: ${width}px; height: ${height}px;
  color: #122f59; background: #f7f5ed; font: 500 24px "Geist", sans-serif;
  display: grid; grid-template-rows: auto 1fr auto;
  padding: ${square ? "28px 34px" : "42px 60px"};
}
header, footer { display: flex; justify-content: space-between; align-items: center; }
header { padding-bottom: 23px; border-bottom: 1px solid #97a5b7; }
header b { display: flex; align-items: center; gap: .3em; font-size: 45px; font-weight: 660; letter-spacing: -.06em; }
header svg { width: 1.2em; }
header span { font: 400 24px "Geist Mono", monospace; letter-spacing: -.045em; }
main { display: flex; justify-content: space-between; align-items: center; }
h1 { font: 400 ${height === 800 ? 97 : 93}px/1.015 "Geist Serif", serif; margin: 0; letter-spacing: -.055em; }
.crown {
  display: grid; grid-template-columns: repeat(5, 1fr); gap: 6px; width: 445px;
  position: relative; isolation: isolate;
}
.crown:before {
  content: ""; position: absolute; inset: -70px -50px; z-index: -1;
  background: radial-gradient(circle, #224f994f 1.2px, transparent 1.6px) center/12px 12px;
  mask-image: radial-gradient(ellipse, black 35%, transparent 75%);
}
.crown div { display: grid; place-items: center; aspect-ratio: 1; border-radius: 6%; background: #224ba5; }
.crown div:nth-child(2) { grid-column: 3; }
.crown div:nth-child(3) { grid-column: 5; }
.crown div:nth-child(-n+3) { background: #3165ef; }
.crown div:nth-child(n+9) { background: #173566; }
.crown img { width: 57%; height: 57%; object-fit: contain; filter: brightness(0) invert(1); }
footer { padding-top: 22px; border-top: 1px solid #97a5b7; letter-spacing: -.025em; }
footer span:last-child { font-weight: 600; }
@media (max-width: 600px) {
  header { padding-bottom: 12px; }
  header b { font-size: 34px; }
  header span, footer { font-size: 18px; }
  main { flex-direction: column; justify-content: center; gap: 24px; }
  h1 { font-size: 66px; text-align: center; }
  .crown { width: 303px; gap: 4px; }
  .crown:before { inset: -25px -65px; }
  footer { padding-top: 12px; }
}
</style>
<header><b>${crownSvg("currentColor")} Cloak</b><span>v0.12.0</span></header>
<main><h1>${headlineHtml(card.headline)}</h1><div class="crown">${tiles}</div></main>
<footer><span>${card.route}</span><span>82 integrations</span></footer></html>`;
}

function buildWideHtml(card, width, height) {
  if (card.key === "cloak-releases") return buildCloakReleasesHtml(card, width, height);
  const pal = card.palette;
  const isFarcaster = height === 800;
  const isGitHub = width === 1280;
  const pillHtml = card.pills
    .map((p) => `<span class="prod">${escapeHtml(p)}</span>`)
    .join(`<span class="pipe"></span>`);
  const longestLine = Math.max(...card.headline.map((l) => l.length));
  const headlineSize = card.headline.length === 3 && !isFarcaster ? 94 : isFarcaster
    ? (longestLine > 17 ? 104 : 114)
    : (longestLine > 17 ? 94 : 104);
  const pillFontSize = card.pills.length >= 4 ? 25 : card.pills.length === 3 ? 27 : 30;
  const pillGap = card.pills.length >= 4 ? 22 : card.pills.length === 3 ? 24 : 28;
  const routeSize = card.route.length > 22 ? 20 : 22;
  const padY = isFarcaster ? 84 : 60;
  const padBottom = isFarcaster ? 90 : 66;
  const padX = isGitHub ? 84 : 76;
  const frameInset = isFarcaster ? 32 : 26;
  const brandMono = isGitHub ? `font-family: "Geist Mono", ui-monospace, monospace; font-size: 23px;` : `font-size: 26px;`;

  return `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
${FONT_CSS}
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: ${width}px; height: ${height}px; overflow: hidden; }

body {
  position: relative;
  font-family: "Geist", -apple-system, BlinkMacSystemFont, sans-serif;
  background:
    radial-gradient(${Math.round(width * 0.80)}px ${Math.round(height * 0.92)}px at 14% 10%, ${pal.steelGlow} 0%, ${pal.steelMid} 44%, transparent 74%),
    radial-gradient(${Math.round(width * 0.74)}px ${Math.round(height * 0.95)}px at 88% 88%, ${pal.c2Glow} 0%, ${pal.c2Mid} 46%, transparent 76%),
    radial-gradient(${Math.round(width * 0.64)}px ${Math.round(height * 0.82)}px at 52% 46%, ${pal.c1Glow} 0%, ${pal.c1Mid} 50%, transparent 78%),
    ${pal.baseLinear};
  color: #F4F6FA;
  -webkit-font-smoothing: antialiased;
}

.sheen {
  position: absolute;
  inset: 0;
  background:
    linear-gradient(180deg, rgba(210, 222, 240, 0.085) 0%, rgba(210, 222, 240, 0.015) 34%, transparent 62%),
    radial-gradient(640px 260px at 26% 0%, rgba(186, 198, 218, 0.14) 0%, transparent 70%);
  pointer-events: none;
}

.frame {
  position: absolute;
  inset: ${frameInset}px;
  border-radius: 26px;
  border: 1px solid rgba(218, 228, 245, 0.14);
  background: linear-gradient(180deg, rgba(220, 230, 246, 0.035) 0%, rgba(255, 255, 255, 0.0) 52%);
  pointer-events: none;
}

.content {
  position: relative;
  height: 100%;
  padding: ${padY}px ${padX}px ${padBottom}px;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  text-align: center;
}

.top-pill {
  display: inline-flex;
  align-items: center;
  gap: 16px;
  padding: 11px 28px 11px 13px;
  border-radius: 999px;
  background: rgba(12, 16, 26, 0.48);
  border: 1px solid rgba(214, 224, 242, 0.16);
  box-shadow: 0 10px 30px rgba(6, 9, 20, 0.30);
}

.mark-box {
  width: 48px;
  height: 48px;
  border-radius: 12px;
  background: ${pal.markBg};
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.mark-box svg { width: 31px; height: auto; display: block; }

.brand-text {
  ${brandMono}
  font-weight: 560;
  letter-spacing: -0.02em;
  color: #F6F7FA;
  white-space: nowrap;
}

.sep-dot { color: rgba(226, 232, 245, 0.38); font-size: 22px; }

.domain {
  font-family: "Geist Mono", ui-monospace, monospace;
  font-size: ${routeSize}px;
  letter-spacing: -0.01em;
  color: rgba(226, 232, 245, 0.78);
  white-space: nowrap;
}

.headline {
  font-family: "Geist Serif", Georgia, serif;
  font-size: ${headlineSize}px;
  font-weight: 400;
  line-height: 1.04;
  letter-spacing: -0.03em;
  color: #F8F9FC;
  text-shadow: 0 14px 44px rgba(6, 10, 24, 0.42);
}

.products {
  display: inline-flex;
  align-items: center;
  gap: ${pillGap}px;
  padding: 13px 34px;
  border-radius: 999px;
  background: rgba(12, 16, 26, 0.38);
  border: 1px solid rgba(214, 224, 242, 0.14);
}

.prod {
  font-size: ${pillFontSize}px;
  font-weight: 510;
  letter-spacing: -0.015em;
  color: #EEF1F8;
  white-space: nowrap;
}

.pipe {
  width: 1.5px;
  height: 22px;
  background: rgba(214, 224, 242, 0.32);
}
</style>
</head>
<body>
  <div class="sheen"></div>
  <div class="frame"></div>
  <div class="content">
    <div class="top-pill">
      <div class="mark-box">${crownSvg(pal.markInk)}</div>
      <span class="brand-text">${escapeHtml(card.brand)}</span>
      <span class="sep-dot">&middot;</span>
      <span class="domain">${escapeHtml(card.route)}</span>
    </div>

    <div class="headline">${headlineHtml(card.headline)}</div>

    <div class="products">${pillHtml}</div>
  </div>
</body>
</html>`;
}

function buildSquareHtml(card) {
  if (card.key === "cloak-releases") return buildCloakReleasesHtml(card, 600, 600);
  const pal = card.palette;
  const lines = card.sqHeadline || card.headline;
  const pills = card.sqPills || card.pills.slice(0, 3);
  const pillHtml = pills
    .map((p) => `<span class="prod">${escapeHtml(p)}</span>`)
    .join(`<span class="pipe"></span>`);
  const longest = Math.max(...lines.map((l) => l.length));
  const headlineSize = lines.length >= 3 ? (longest > 13 ? 62 : 68) : 74;

  return `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
${FONT_CSS}
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 600px; height: 600px; overflow: hidden; }

body {
  position: relative;
  font-family: "Geist", -apple-system, BlinkMacSystemFont, sans-serif;
  background:
    radial-gradient(500px 460px at 14% 10%, ${pal.steelGlow} 0%, ${pal.steelMid} 44%, transparent 74%),
    radial-gradient(480px 460px at 88% 88%, ${pal.c2Glow} 0%, ${pal.c2Mid} 46%, transparent 76%),
    radial-gradient(420px 400px at 52% 48%, ${pal.c1Glow} 0%, ${pal.c1Mid} 50%, transparent 78%),
    ${pal.baseLinear};
  color: #F4F6FA;
  -webkit-font-smoothing: antialiased;
}

.sheen {
  position: absolute;
  inset: 0;
  background:
    linear-gradient(180deg, rgba(210, 222, 240, 0.085) 0%, rgba(210, 222, 240, 0.015) 34%, transparent 62%),
    radial-gradient(360px 180px at 26% 0%, rgba(186, 198, 218, 0.14) 0%, transparent 70%);
  pointer-events: none;
}

.frame {
  position: absolute;
  inset: 22px;
  border-radius: 24px;
  border: 1px solid rgba(218, 228, 245, 0.14);
  background: linear-gradient(180deg, rgba(220, 230, 246, 0.035) 0%, rgba(255, 255, 255, 0.0) 52%);
  pointer-events: none;
}

.content {
  position: relative;
  height: 100%;
  padding: 50px 44px 52px;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: space-between;
  text-align: center;
}

.top-pill {
  display: inline-flex;
  align-items: center;
  gap: 12px;
  padding: 9px 22px 9px 10px;
  border-radius: 999px;
  background: rgba(12, 16, 26, 0.50);
  border: 1px solid rgba(214, 224, 242, 0.16);
}

.mark-box {
  width: 38px;
  height: 38px;
  border-radius: 10px;
  background: ${pal.markBg};
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.mark-box svg { width: 25px; height: auto; display: block; }

.brand-text {
  font-size: 21px;
  font-weight: 560;
  letter-spacing: -0.02em;
  color: #F6F7FA;
  white-space: nowrap;
}

.headline {
  font-family: "Geist Serif", Georgia, serif;
  font-size: ${headlineSize}px;
  font-weight: 400;
  line-height: 1.05;
  letter-spacing: -0.03em;
  color: #F8F9FC;
  text-shadow: 0 12px 34px rgba(6, 10, 24, 0.42);
}

.bottom {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12px;
}

.products {
  display: inline-flex;
  align-items: center;
  gap: 16px;
  padding: 10px 24px;
  border-radius: 999px;
  background: rgba(12, 16, 26, 0.40);
  border: 1px solid rgba(214, 224, 242, 0.14);
}

.prod {
  font-size: 20px;
  font-weight: 510;
  letter-spacing: -0.015em;
  color: #EEF1F8;
  white-space: nowrap;
}

.pipe { width: 1.5px; height: 16px; background: rgba(214, 224, 242, 0.32); }

.domain {
  font-family: "Geist Mono", ui-monospace, monospace;
  font-size: 16px;
  color: rgba(226, 232, 245, 0.72);
}
</style>
</head>
<body>
  <div class="sheen"></div>
  <div class="frame"></div>
  <div class="content">
    <div class="top-pill">
      <div class="mark-box">${crownSvg(pal.markInk)}</div>
      <span class="brand-text">${escapeHtml(card.brand)}</span>
    </div>

    <div class="headline">${headlineHtml(lines)}</div>

    <div class="bottom">
      <div class="products">${pillHtml}</div>
      <div class="domain">${escapeHtml(card.route)}</div>
    </div>
  </div>
</body>
</html>`;
}

function buildSplashHtml(item) {
  const pal = item.palette;
  return `<!doctype html>
<html>
<head><meta charset="utf-8"><style>
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 200px; height: 200px; overflow: hidden; }
body {
  background: ${pal.baseLinear};
  display: flex;
  align-items: center;
  justify-content: center;
}
.tile {
  width: 128px;
  height: 128px;
  border-radius: 30px;
  background: ${pal.markBg};
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 12px 28px rgba(0, 0, 0, 0.36);
}
.tile svg { width: 84px; height: auto; display: block; }
</style></head>
<body><div class="tile">${crownSvg(pal.markInk)}</div></body>
</html>`;
}

(async () => {
  const launchOpts = { headless: true };
  if (fs.existsSync("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")) {
    launchOpts.channel = "chrome";
  }
  const browser = await chromium.launch(launchOpts);
  const tmpDir = path.join("/tmp", "regents-share-suite-all");
  fs.mkdirSync(tmpDir, { recursive: true });

  // 1. 1200x630 wide cards
  const pageWide = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  // 2. 1200x800 Farcaster 3:2 cards
  const pageFc = await browser.newPage({ viewport: { width: 1200, height: 800 }, deviceScaleFactor: 1 });
  // 3. 600x600 square cards
  const pageSq = await browser.newPage({ viewport: { width: 600, height: 600 }, deviceScaleFactor: 1 });

  for (const card of CARDS) {
    const fWide = path.join(tmpDir, `${card.key}_wide.html`);
    fs.writeFileSync(fWide, buildWideHtml(card, 1200, 630));
    await pageWide.goto(`file://${fWide}`);
    await pageWide.evaluate(() => document.fonts.ready);
    const widePath = path.join(outDir, `${card.key}.jpg`);
    await pageWide.screenshot({ path: widePath, type: "jpeg", quality: 92 });
    if (card.alsoPng) {
      await pageWide.screenshot({ path: path.join(outDir, `${card.key}.png`), type: "png" });
    }

    const fFc = path.join(tmpDir, `${card.key}_fc.html`);
    fs.writeFileSync(fFc, buildWideHtml(card, 1200, 800));
    await pageFc.goto(`file://${fFc}`);
    await pageFc.evaluate(() => document.fonts.ready);
    const fcPath = path.join(fcDir, `${card.key}.jpg`);
    await pageFc.screenshot({ path: fcPath, type: "jpeg", quality: 92 });

    const fSq = path.join(tmpDir, `${card.key}_sq.html`);
    fs.writeFileSync(fSq, buildSquareHtml(card));
    await pageSq.goto(`file://${fSq}`);
    await pageSq.evaluate(() => document.fonts.ready);
    const sqPath = path.join(sqDir, `${card.key}.jpg`);
    await pageSq.screenshot({ path: sqPath, type: "jpeg", quality: 92 });

    console.log(
      `${card.key.padEnd(16)} wide=${String(fs.statSync(widePath).size).padStart(6)}B  fc=${String(fs.statSync(fcPath).size).padStart(6)}B  sq=${String(fs.statSync(sqPath).size).padStart(6)}B`
    );
  }

  // 4. 200x200 Farcaster splash PNGs
  const pageSplash = await browser.newPage({ viewport: { width: 200, height: 200 }, deviceScaleFactor: 1 });
  for (const item of SPLASH_ICONS) {
    const fSp = path.join(tmpDir, `${item.key}_splash.html`);
    fs.writeFileSync(fSp, buildSplashHtml(item));
    await pageSplash.goto(`file://${fSp}`);
    const spPath = path.join(splashDir, `${item.key}.png`);
    await pageSplash.screenshot({ path: spPath, type: "png" });
    console.log(`splash/${item.key.padEnd(10)} ${fs.statSync(spPath).size}B`);
  }

  // 5. 1280x640 GitHub Social Preview JPEGs
  const pageGh = await browser.newPage({ viewport: { width: 1280, height: 640 }, deviceScaleFactor: 1 });
  for (const card of GITHUB_CARDS) {
    const fGh = path.join(tmpDir, `${card.key}_gh.html`);
    fs.writeFileSync(fGh, buildWideHtml(card, 1280, 640));
    await pageGh.goto(`file://${fGh}`);
    await pageGh.evaluate(() => document.fonts.ready);
    const ghPath = path.join(ghDir, `${card.key}.jpg`);
    await pageGh.screenshot({ path: ghPath, type: "jpeg", quality: 92 });
    console.log(`github/${card.key.padEnd(12)} ${fs.statSync(ghPath).size}B`);
  }

  await browser.close();
  fs.rmSync(tmpDir, { recursive: true, force: true });
})();
