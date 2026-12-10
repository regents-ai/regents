// Renders the complete Regents Labs 1200x630 iMessage / social share card suite.
// Every card uses a restrained gray steel + analogous color 1 + analogous color 2
// atmospheric gradient, Geist Serif hero typography, the architectural Regents crown
// mark, and baseline JPEG (~75-90 KB -> ~65-75 KB in Apple LinkPresentation).
//
// Run from repo root: node scripts/share-cards/render-suite.cjs
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "../..");
const outDir = path.join(root, "platform/priv/static/images/share");
const fontDir = path.join(root, "platform/priv/static/fonts/regent-ui");

const playwrightPath = fs.existsSync(path.join(root, "platform/node_modules/playwright"))
  ? path.join(root, "platform/node_modules/playwright")
  : "/Users/sean/Documents/regent/repos/regents/platform/node_modules/playwright";
const { chromium } = require(playwrightPath);

const CARDS = [
  // Flagship homepage — Gray Steel + Dark Blue + Deep Purple
  {
    key: "home",
    brand: "Regents Labs",
    route: "regents.sh",
    headline: ["Personal agents", "upgrade here."],
    pills: ["Cloak", "Techtree"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.56)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)",
    alsoPng: true
  },
  // Catch-all fallback for any unmatched route — Gray Steel + Dark Blue + Deep Purple
  {
    key: "regents",
    brand: "Regents Labs",
    route: "regents.sh",
    headline: ["Personal agents", "upgrade here."],
    pills: ["Cloak", "Techtree", "SIWA"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(126, 138, 162, 0.38)",
    steelMid: "rgba(76, 88, 110, 0.16)",
    c1Glow: "rgba(30, 62, 128, 0.44)",
    c1Mid: "rgba(16, 34, 76, 0.18)",
    c2Glow: "rgba(78, 48, 152, 0.50)",
    c2Mid: "rgba(44, 24, 102, 0.22)",
    baseLinear: "linear-gradient(138deg, #29303B 0%, #15223C 48%, #1A1236 100%)"
  },
  // Cloak — Gray Steel + Deep Purple + Rich Violet Purple
  {
    key: "cloak",
    brand: "Cloak",
    route: "regents.sh/cloak",
    headline: ["Your computer can", "be your AI."],
    pills: ["Local AI", "Private Cloud", "Private Money"],
    markBg: "#A97BF0",
    markInk: "#120D1E",
    steelGlow: "rgba(126, 136, 158, 0.36)",
    steelMid: "rgba(76, 86, 108, 0.16)",
    c1Glow: "rgba(76, 44, 148, 0.48)",
    c1Mid: "rgba(44, 24, 92, 0.20)",
    c2Glow: "rgba(138, 86, 224, 0.52)",
    c2Mid: "rgba(84, 46, 158, 0.24)",
    baseLinear: "linear-gradient(138deg, #282E39 0%, #1E153E 48%, #2E185E 100%)"
  },
  // Cloak Download — Gray Steel + Deep Purple + Rich Violet Purple
  {
    key: "cloak-download",
    brand: "Cloak",
    route: "regents.sh/cloak/download",
    headline: ["Download", "Regents Cloak."],
    pills: ["macOS", "Windows", "Linux"],
    markBg: "#A97BF0",
    markInk: "#120D1E",
    steelGlow: "rgba(126, 136, 158, 0.36)",
    steelMid: "rgba(76, 86, 108, 0.16)",
    c1Glow: "rgba(76, 44, 148, 0.48)",
    c1Mid: "rgba(44, 24, 92, 0.20)",
    c2Glow: "rgba(138, 86, 224, 0.52)",
    c2Mid: "rgba(84, 46, 158, 0.24)",
    baseLinear: "linear-gradient(138deg, #282E39 0%, #1E153E 48%, #2E185E 100%)"
  },
  // Techtree — Gray Steel + Dark Forest Green + Emerald Green
  {
    key: "techtree",
    brand: "Techtree",
    route: "regents.sh/techtree",
    headline: ["Provable uplift", "for your agents."],
    pills: ["Skills", "Models", "Evals"],
    markBg: "#2FA866",
    markInk: "#091810",
    steelGlow: "rgba(122, 138, 150, 0.36)",
    steelMid: "rgba(74, 88, 100, 0.16)",
    c1Glow: "rgba(22, 92, 62, 0.48)",
    c1Mid: "rgba(14, 54, 38, 0.20)",
    c2Glow: "rgba(44, 156, 98, 0.52)",
    c2Mid: "rgba(24, 94, 58, 0.24)",
    baseLinear: "linear-gradient(138deg, #272F36 0%, #102B20 48%, #13442E 100%)"
  },
  // Keyfleet — Gray Steel + Dark Burnt Rust + Deep Terracotta Orange
  {
    key: "keyfleet",
    brand: "Keyfleet",
    route: "regents.sh/keyfleet",
    headline: ["Shared workspaces", "for agent fleets."],
    pills: ["Rooms", "Tasks", "Git", "Notebooks"],
    markBg: "#FF5B19",
    markInk: "#1A0C06",
    steelGlow: "rgba(130, 136, 150, 0.36)",
    steelMid: "rgba(80, 86, 98, 0.16)",
    c1Glow: "rgba(128, 52, 24, 0.48)",
    c1Mid: "rgba(74, 28, 14, 0.20)",
    c2Glow: "rgba(196, 76, 28, 0.50)",
    c2Mid: "rgba(116, 42, 16, 0.24)",
    baseLinear: "linear-gradient(138deg, #2B2E36 0%, #311912 48%, #522312 100%)"
  },
  // Patchbay — Gray Steel + Dark Navy Blue + Rich Cobalt Blue
  {
    key: "patchbay",
    brand: "Patchbay",
    route: "regents.sh/patchbay",
    headline: ["Agent diagnostics", "and verified fixes."],
    pills: ["x402", "CVEs", "WebMCP"],
    markBg: "#769BFF",
    markInk: "#0B1222",
    steelGlow: "rgba(122, 136, 158, 0.36)",
    steelMid: "rgba(74, 86, 108, 0.16)",
    c1Glow: "rgba(26, 68, 146, 0.48)",
    c1Mid: "rgba(16, 40, 90, 0.20)",
    c2Glow: "rgba(68, 122, 224, 0.50)",
    c2Mid: "rgba(38, 76, 152, 0.24)",
    baseLinear: "linear-gradient(138deg, #262D38 0%, #112142 48%, #18366E 100%)"
  },
  // Autolaunch — Gray Steel + Dark Bronze + Deep Amber Gold
  {
    key: "autolaunch",
    brand: "Autolaunch",
    route: "regents.sh/autolaunch",
    headline: ["Onchain markets", "for agents."],
    pills: ["Stocks", "Earn", "Auctions"],
    markBg: "#F5C249",
    markInk: "#181207",
    steelGlow: "rgba(130, 136, 148, 0.36)",
    steelMid: "rgba(80, 86, 96, 0.16)",
    c1Glow: "rgba(116, 86, 24, 0.46)",
    c1Mid: "rgba(66, 48, 14, 0.20)",
    c2Glow: "rgba(182, 134, 34, 0.48)",
    c2Mid: "rgba(104, 76, 18, 0.24)",
    baseLinear: "linear-gradient(138deg, #2A2E35 0%, #2C220F 48%, #4A3611 100%)"
  },
  // SIWA — Gray Steel + Dark Ocean Teal + Deep Cyan Teal
  {
    key: "siwa",
    brand: "SIWA",
    route: "regents.sh/siwa",
    headline: ["Sign in with", "your agent."],
    pills: ["ERC-8128", "Hello Cards", "Pairing"],
    markBg: "#5BC8E2",
    markInk: "#09161C",
    steelGlow: "rgba(122, 138, 152, 0.36)",
    steelMid: "rgba(74, 88, 102, 0.16)",
    c1Glow: "rgba(20, 86, 112, 0.48)",
    c1Mid: "rgba(12, 52, 70, 0.20)",
    c2Glow: "rgba(40, 148, 180, 0.50)",
    c2Mid: "rgba(22, 88, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #262E36 0%, #0E2936 48%, #124558 100%)"
  },
  // Regents iOS — Gray Steel + Dark Midnight Blue + Deep Slate Indigo
  {
    key: "ios",
    brand: "Regents iOS",
    route: "regents.sh/ios",
    headline: ["Private AI in", "your pocket."],
    pills: ["On-Device AI", "Cloak Companion"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(124, 136, 158, 0.36)",
    steelMid: "rgba(76, 86, 108, 0.16)",
    c1Glow: "rgba(32, 56, 126, 0.46)",
    c1Mid: "rgba(18, 34, 78, 0.20)",
    c2Glow: "rgba(74, 80, 178, 0.48)",
    c2Mid: "rgba(42, 46, 112, 0.24)",
    baseLinear: "linear-gradient(138deg, #272E39 0%, #141E3C 48%, #202458 100%)"
  },
  // Platform secondary routes — Gray Steel + Dark Blue + Deep Purple house palette
  {
    key: "stake",
    brand: "Regents Labs",
    route: "regents.sh/stake",
    headline: ["Stake $REGENT", "on Base."],
    pills: ["Protocol Revenue", "Emissions"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "redeem",
    brand: "Regents Labs",
    route: "regents.sh/redeem",
    headline: ["Regents Club", "Digital Pass."],
    pills: ["Animata I & II", "7-Day Vest"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "docs",
    brand: "Regents Labs",
    route: "regents.sh/docs",
    headline: ["Developer", "documentation."],
    pills: ["MCP", "WebMCP", "SIWA", "CLI"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "articles",
    brand: "Regents Labs",
    route: "regents.sh/articles",
    headline: ["Research and", "engineering notes."],
    pills: ["Regents Labs Articles"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "changelog",
    brand: "Regents Labs",
    route: "regents.sh/changelog",
    headline: ["Product", "changelog."],
    pills: ["Verified Releases"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "pricing",
    brand: "Regents Labs",
    route: "regents.sh/pricing",
    headline: ["Transparent", "pricing."],
    pills: ["Free MIT Cloak", "Techtree"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "status",
    brand: "Regents Labs",
    route: "regents.sh/status",
    headline: ["System status", "and uptime."],
    pills: ["Live Service Health"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  },
  {
    key: "agents",
    brand: "Regents Labs",
    route: "regents.sh/start",
    headline: ["Connect your", "personal agent."],
    pills: ["SIWA", "Hosted MCP", "Approvals"],
    markBg: "#ECEAD9",
    markInk: "#141518",
    steelGlow: "rgba(120, 134, 158, 0.36)",
    steelMid: "rgba(72, 84, 108, 0.16)",
    c1Glow: "rgba(28, 62, 134, 0.44)",
    c1Mid: "rgba(16, 34, 78, 0.18)",
    c2Glow: "rgba(88, 48, 168, 0.54)",
    c2Mid: "rgba(52, 26, 114, 0.24)",
    baseLinear: "linear-gradient(138deg, #272D38 0%, #14213D 48%, #1C1138 100%)"
  }
];

function escapeHtml(s) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function buildHtml(card) {
  const pillHtml = card.pills
    .map((p) => `<span class="prod">${escapeHtml(p)}</span>`)
    .join(`<span class="pipe"></span>`);
  const headlineSize = card.headline.some((l) => l.length > 17) ? 94 : 104;
  const pillFontSize = card.pills.length >= 4 ? 26 : card.pills.length === 3 ? 27 : 30;
  const pillGap = card.pills.length >= 4 ? 22 : card.pills.length === 3 ? 24 : 28;
  const routeSize = card.route.length > 22 ? 20 : 22;

  return `<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
@font-face { font-family: "Geist"; src: url("file://${fontDir}/Geist-Variable.woff2") format("woff2"); font-weight: 100 900; }
@font-face { font-family: "Geist Serif"; src: url("file://${fontDir}/GeistSerif-Regular.woff2") format("woff2"); font-weight: 400; }
@font-face { font-family: "Geist Mono"; src: url("file://${fontDir}/GeistMono-Regular.woff2") format("woff2"); font-weight: 400; }

* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { width: 1200px; height: 630px; overflow: hidden; }

body {
  position: relative;
  font-family: "Geist", -apple-system, BlinkMacSystemFont, sans-serif;
  background:
    radial-gradient(960px 580px at 14% 10%, ${card.steelGlow} 0%, ${card.steelMid} 44%, transparent 74%),
    radial-gradient(880px 600px at 88% 88%, ${card.c2Glow} 0%, ${card.c2Mid} 46%, transparent 76%),
    radial-gradient(760px 520px at 52% 46%, ${card.c1Glow} 0%, ${card.c1Mid} 50%, transparent 78%),
    ${card.baseLinear};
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
  inset: 26px;
  border-radius: 26px;
  border: 1px solid rgba(218, 228, 245, 0.14);
  background: linear-gradient(180deg, rgba(220, 230, 246, 0.035) 0%, rgba(255, 255, 255, 0.0) 52%);
  pointer-events: none;
}

.content {
  position: relative;
  height: 100%;
  padding: 60px 76px 66px;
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
  background: ${card.markBg};
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.mark-box svg {
  width: 31px;
  height: auto;
  display: block;
}

.brand-text {
  font-size: 26px;
  font-weight: 560;
  letter-spacing: -0.02em;
  color: #F6F7FA;
  white-space: nowrap;
}

.sep-dot {
  color: rgba(226, 232, 245, 0.38);
  font-size: 22px;
}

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
      <div class="mark-box">
        <svg viewBox="76.8 150.4 358.4 211.2" fill="${card.markInk}" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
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
        </svg>
      </div>
      <span class="brand-text">${escapeHtml(card.brand)}</span>
      <span class="sep-dot">&middot;</span>
      <span class="domain">${escapeHtml(card.route)}</span>
    </div>

    <div class="headline">${card.headline.map(escapeHtml).join("<br>")}</div>

    <div class="products">${pillHtml}</div>
  </div>
</body>
</html>`;
}

(async () => {
  const launchOpts = { headless: true };
  if (fs.existsSync("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")) {
    launchOpts.channel = "chrome";
  }
  const browser = await chromium.launch(launchOpts);
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });

  const tmpDir = path.join("/tmp", "regents-share-suite-html");
  fs.mkdirSync(tmpDir, { recursive: true });

  for (const card of CARDS) {
    const htmlFile = path.join(tmpDir, `${card.key}.html`);
    fs.writeFileSync(htmlFile, buildHtml(card));
    await page.goto(`file://${htmlFile}`);
    await page.evaluate(() => document.fonts.ready);

    const jpgPath = path.join(outDir, `${card.key}.jpg`);
    await page.screenshot({ path: jpgPath, type: "jpeg", quality: 92 });

    if (card.alsoPng) {
      await page.screenshot({ path: path.join(outDir, `${card.key}.png`), type: "png" });
    }

    const size = fs.statSync(jpgPath).size;
    console.log(`${card.key.padEnd(16)} -> ${String(size).padStart(6)} bytes`);
  }

  await browser.close();
  fs.rmSync(tmpDir, { recursive: true, force: true });
})();
