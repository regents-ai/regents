# Key-art service

Draws a revealed key's card as a 767×959 PNG for the site's picture job
(`Regents.Keyfleet.Keys.DrawPicture`). It runs on its own small private Fly machine,
`keyfleet-key-art`, and only the site talks to it.

- `page/still.ts` bundles the original drawing modules in [key_card/](key_card/)
  and draws the card off screen, so the picture is the same card the Key Lab and
  the early-access page's roller show.
- `server.mjs` keeps one headless Chromium (CPU rendering, no graphics chip) and
  answers as soon as it starts, while the browser is still starting, so the draw
  that wakes a stopped machine is answered once the browser is up:
  - `GET /healthz`: 200 once the browser is up, 503 while it starts.
  - `POST /draw` with JSON `{"seed", "top_line", "table"}`: 200 and the PNG;
    400 and `{"error": <reason>}` for a body that is not JSON with those three
    strings; 422 and `{"error": <reason>}` for a seed that is not 32 bytes of
    lowercase hex, an empty top line or a table other than
    `0xa0a1e42883778c77dcefbf4e7ef64267271158935a622f9582697ff14a4864fe`.
- The same seed, table and top line always give the same bytes on one kind of
  machine. Mac and Linux pictures differ in about 1% of pixels (letter edges);
  compare renders on the same operating system and architecture.

## Run it on this computer

Start in `platform/keyfleet/`. The renderer reads the same [trait table](../priv/trait_tables/) as the website. Install the browser version pinned by Playwright before starting the service.

```sh
cd key-art
npm ci
npm run typecheck
npm run build
npx playwright-core install chromium --only-shell
PORT=4890 npm start
```

The site has no default renderer URL. In another terminal, start Phoenix
from `platform/` with the IPv6 loopback address so its picture jobs can reach
the renderer.

```sh
KEY_ART_URL='http://[::1]:4890' mix phx.server
```

Restart any separate picture worker with the same `KEY_ART_URL`.
`npm run typecheck` checks the page against the site's TypeScript settings.

## The homepage's shuffle

`shuffle.mjs` draws the hundred Keys the homepage's next Key card shuffles
through when a mouse points at it, and writes them as one looping animated
WebP, ten cards a second:

```sh
cd key-art
node shuffle.mjs ../static/images/keyfleet/home/next-key-shuffle.webp
```

The cards are real Keys from the trait table, of no fleet's deck, from fixed
seeds unlike the thirty turning cards lower on the homepage. Each is drawn
whole with the site's card code on the graphics chip at 1200×1500, its key
reaching past its card, cut out of the studio and kept at 480×600. It needs
`npm ci` here and libwebp's `cwebp` and `webpmux`. A WebP
is the one animated picture with transparency every current browser shows in
a plain image; at this size it is about 1.9 MB, so the page loads it only under
a mouse, once its dust shows.

## Independent image

From `platform/keyfleet/`, run `docker build -f key-art/Dockerfile .`. The private renderer has its own release. The website job reads `KEY_ART_URL` at startup. Keep the current service address until a separately approved release has been verified.
