// Renders the 1200x630 OpenGraph share card for https://regents.sh/ios.
// Run from repository root: node scripts/share-cards/render-ios.cjs
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "../..");
const { chromium } = require(path.join(root, "platform/node_modules/playwright"));
const outPng = path.join(root, "platform/priv/static/images/share/ios.png");

(async () => {
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage({
    viewport: { width: 1200, height: 630 },
    deviceScaleFactor: 1,
  });

  await page.goto(`file://${__dirname}/ios.html`);
  await page.evaluate(() => document.fonts.ready);

  const loadedFonts = await page.evaluate(() =>
    [...document.fonts].filter((f) => f.status === "loaded").map((f) => f.family)
  );
  if (!loadedFonts.includes("Geist") || !loadedFonts.includes("Geist Mono")) {
    throw new Error(`Expected Geist + Geist Mono fonts to load, got: ${loadedFonts.join(", ")}`);
  }

  fs.mkdirSync(path.dirname(outPng), { recursive: true });
  await page.screenshot({ path: outPng });
  await browser.close();

  console.log("PNG:", outPng, fs.statSync(outPng).size, "bytes");
})();
