// Renders Cloak Download Hub's dedicated 1200x630 social share card PNG.
// Run from repo root: node scripts/share-cards/render-cloak-download.cjs
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "../..");
const playwrightPath = fs.existsSync(path.join(root, "platform/node_modules/playwright"))
  ? path.join(root, "platform/node_modules/playwright")
  : "/Users/sean/Documents/regent/repos/regents/platform/node_modules/playwright";
const { chromium } = require(playwrightPath);
const outPng = path.join(root, "platform/priv/static/images/share/cloak-download.png");

(async () => {
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  await page.goto(`file://${__dirname}/cloak-download.html`);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForFunction(() => [...document.images].every((img) => img.complete && img.naturalWidth > 0));
  const fonts = await page.evaluate(() => [...document.fonts].filter((f) => f.status === "loaded").map((f) => f.family));
  await page.screenshot({ path: outPng });
  await browser.close();
  console.log("Rendered:", outPng, fs.statSync(outPng).size, "bytes; fonts:", [...new Set(fonts)].join(", "));
})();
