// Renders the tasteful 1200x630 gradient social / iMessage share card for regents.sh (/).
// Produces both JPEG (primary fast-loading og:image, <90 KB -> ~65 KB in Apple LinkPresentation)
// and PNG fallback.
// Run from repo root: node scripts/share-cards/render-home.cjs
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "../..");
const playwrightPath = fs.existsSync(path.join(root, "platform/node_modules/playwright"))
  ? path.join(root, "platform/node_modules/playwright")
  : "/Users/sean/Documents/regent/repos/regents/platform/node_modules/playwright";
const { chromium } = require(playwrightPath);

const htmlPath = path.join(__dirname, "home.html");
const outJpg = path.join(root, "platform/priv/static/images/share/home.jpg");
const outPng = path.join(root, "platform/priv/static/images/share/home.png");

(async () => {
  const launchOpts = { headless: true };
  if (fs.existsSync("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")) {
    launchOpts.channel = "chrome";
  }
  const browser = await chromium.launch(launchOpts);
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  await page.goto(`file://${htmlPath}`);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: outJpg, type: "jpeg", quality: 92 });
  await page.screenshot({ path: outPng, type: "png" });
  const fonts = await page.evaluate(() => [...document.fonts].filter((f) => f.status === "loaded").map((f) => f.family));
  await browser.close();
  console.log(
    "Rendered:",
    outJpg, fs.statSync(outJpg).size, "bytes |",
    outPng, fs.statSync(outPng).size, "bytes |",
    "fonts:", [...new Set(fonts)].join(", ")
  );
})();
