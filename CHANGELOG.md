# Changelog

This file is append-only. Add new dated entries at the end, in chronological order.
Do not edit, reorder, or remove existing entries; append corrections separately.
Release contents and verified deployment records are recorded separately.

## 2026-09-18 — Regents production release contents

### Staking and shared metadata

- Move the circulating market-cap figure into the right-hand staking summary,
  directly below Circulating REGENT, labeled **CIRCULATING MCAP:**.
- Remove the old market-cap box beside Buy REGENT and View Chart. Preserve both
  links, the existing calculation, the unavailable-value dash, and matching loading rows.
- Render public discovery metadata through the shared `Regent.AgentMetadata`
  component, pinned to design-system revision
  `36eb9d18d1e59df019fae0944183f8d6827bd7fe`.

### Included from the existing main branch

- `97761e4`: Align shell/overview/staking browser checks and correct phone overflow
  after the design refresh.
- `b142e4f`: Align homepage browser checks with the dark-locked landing page.
- `1fc85ef`: Let the page grid own the Redeem collection layout.
- `e00d4dd`: Give the Autolaunch Create treasury form room on a phone.
- `8ad33b9`: Clean up only the private drafts saved by each browser verification.

### Retained from the deployed agent-readiness release

- Public Markdown negotiation and recoverable agent-facing errors.
- Documentation, About and Contact pages; discovery metadata and sitemap.
- Updated agent guidance, public API documentation and synchronized contract headers.

This release targets Regents only. It adds no database migrations, changes no
claim ownership or Privy mappings, and does not deploy the other product sites.


## 2026-09-18 — Production deployment verified

- Deployed application revision: `58237fe091a8643529ee83cdf7e7c08b7aaddc6d`.
- Image digest: `sha256:b6ef5320accef09f57e9cc0c3b6b12d8d7b689133624afa6eb61728597ef36a1`.
- Shared UI revision: `36eb9d18d1e59df019fae0944183f8d6827bd7fe`.
- Verified the running production image and single healthy web instance.
- Verified public pages, Markdown negotiation, discovery metadata, styles and icons;
  Stake, Redeem and Overview connect successfully on desktop and mobile.
- Confirmed the Circulating MCAP row is below Circulating REGENT with no old left-hand box.
- Before/after claim, account, ownership/Privy mapping, allowance and credit fingerprints
  are identical. No new database migrations were included.
- Existing dependency advisory remains: Ash 3.33.0, medium-severity CVE-2026-86338
  (field-policy calculation/aggregate information disclosure). Dependencies were not
  changed by this release; remediation remains a separate follow-up.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.


## 2026-09-18 — Maintenance release contents (prepared, not yet deployed)

### Security

- Update Ash from 3.33.0 to 3.33.6, which includes the 3.33.4 fix for
  medium-severity CVE-2026-86338. Regents declares no field policies, so this
  closes the advisory rather than a live exposure. Spark, Reactor, Multigraph,
  Sourceror and Spitfire move with it. No application code changed for this update.

### Shared libraries

- Accept negotiation, `Vary` merging, public-document Markdown and the Markdown and
  JSON error bodies now come from the shared `regent_agent_access` package, pinned to
  elixir-utils revision `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`. The public
  document list, routes and the HTML error page stay in Regents. Responses were
  compared with the previous build across 95 request cases and are unchanged.
- Shared UI moves to design-system main `0818c4af559947ebbe6bd5f1d92264941efa6342`,
  which contains the deployed agent-metadata revision
  `36eb9d18d1e59df019fae0944183f8d6827bd7fe` and adds the inert gray fill for
  disabled primary buttons.
- Release packaging lists the new shared package.

This release targets Regents only. It adds no database migrations, changes no
claim ownership or Privy mappings, and does not deploy the other product sites.


## 2026-09-18 — Maintenance release deployment verified

- Deployed application revision: `14e32733821c9fdea0c142753d030463f8f5982c`.
- Image digest: `sha256:528a67f84ff12f0804260d817904202c5160a85168678fd2e1a0165cf193465a`.
- Shared UI revision: `0818c4af559947ebbe6bd5f1d92264941efa6342`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels and the single
  healthy web instance.
- Verified 95 request cases against the live site: status, content type and `Vary`
  match the prepared build in every case, including Markdown negotiation, refusals
  and the Markdown and JSON not-found bodies.
- Stake, Redeem and Overview connect on desktop and phone width with no sideways
  scrolling and no browser errors; the seven-day USDC figure reads 0.00 USDC.
- Before/after claim, account, ownership/Privy mapping, allowance and credit
  fingerprints are identical. No database migrations were included.
- `mix hex.audit` reports no advisories; CVE-2026-86338 is closed.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.


## 2026-09-18 — Correction to the maintenance release verification

- The line above saying `mix hex.audit` reports no advisories is wrong. The Ash
  advisory CVE-2026-86338 is closed, but the audit lists one other advisory:
  Igniter 0.8.2, low-severity CVE-2026-82584 (the `mix igniter.install`
  confirmation prompt can be fed terminal control characters by package metadata).
- Igniter is a development and test tool only. It is not part of the production
  image, so the deployed site is not affected. The fix is in Igniter 0.8.4 and
  remains a separate follow-up.


## 2026-09-18 — Polish release contents

### Interface

- The $REGENT copy row shows its green check only after a copy. The "CA copied"
  note sits inside the row beside the check and clears after a moment.
- The signed-in menu's first row reads **Account**, in the accent colour, with an
  icon, on one line.
- On Stake, the Stake or Unstake button takes its lit look while a valid amount
  stands in the field. This is appearance only; every press reaches the wallet.

### Maintenance

- Update Igniter, a development-only tool, from 0.8.2 to 0.8.4, closing
  low-severity CVE-2026-82584. The dependency audit reports no advisories.
- The CLI plugin install tests match the current behaviour: automatic install
  covers only the runtimes found on the machine.

Shared library and shared UI revisions are unchanged from the maintenance release.
This release targets Regents only. It adds no database migrations, changes no
claim ownership or Privy mappings, and does not deploy the other product sites.


## 2026-09-18 — Polish release deployment verified

- Deployed application revision: `8c8b77f58d1f2a73e50937178fc817db1f6ed638`.
- Image digest: `sha256:0edfb052b3b481b392ac3d4226b94f3616d392a6717cc022e77737a304ba6c98`.
- Shared UI revision: `0818c4af559947ebbe6bd5f1d92264941efa6342`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels and the single
  healthy web instance.
- The 95 live request cases match the previous release on status, content type and
  `Vary`, and every non-page body is byte-identical.
- On the live site the $REGENT copy row shows no check before a copy, shows the
  check and "CA copied" inside the row after one, and clears. Stake, Redeem and
  the homepage connect on desktop and phone width with no sideways scrolling and
  no browser errors. The Account row and the lit stake button appear only when
  signed in and were checked by style, not in a signed-in session.
- Before/after claim, account, ownership/Privy mapping, allowance and credit
  fingerprints are identical. No database migrations were included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.


## 2026-09-18 — Autolaunch leaves Regents: release contents

Founder decision: autolaunch.sh is the product, so Regents no longer carries its
own copy of it.

### Removed

- The in-app Autolaunch pages (`/autolaunch` and everything under it) and the
  `/api/autolaunch/v1/*` endpoints. They were closed in production; they now
  answer "not found". The homepage, Overview and Stake still name Autolaunch and
  link to autolaunch.sh.
- The background reader of Autolaunch events on Base, the Autolaunch contract
  interfaces kept for those pages, and the separate Autolaunch on/off setting.
- Comments, which only Autolaunch records used: the comment panel, its moderation
  setting, formula typesetting and the library behind it.
- The published API description and route list no longer mention any of the above.

### Maintenance

- Six tests that still described older pages now match what is released: the
  error body for API callers, the homepage's public links, the pages that stay
  open while the app is closed, and the market cap position on Stake.

This release targets Regents only. It adds no database migrations and changes no
data: the Autolaunch tables belong to the Autolaunch site and were never managed
from here, and the empty Regents comments table is left in place. It changes no
claim ownership or Privy mappings and does not deploy the other product sites.
Shared library and shared UI revisions are unchanged.

## 2026-09-18 — Autolaunch leaves Regents: deployment verified

- Deployed application revision: `64ed153e369cd10fe107c3951eacaa41c4e76400`.
- Image digest: `sha256:b3136df92999172082fc66236ebf9a3d92776920a1e88963e2605bcdd1048ada`.
- Shared UI revision: `0818c4af559947ebbe6bd5f1d92264941efa6342`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image and the single healthy web instance.
- The 95 live request cases match the previous release on status, content type and
  `Vary`, except the five `/api/autolaunch/v1/auctions` cases, which now answer
  "not found" as intended. `/autolaunch` answers "not found"; the public API
  description, the sitemap and the agent guide carry no Autolaunch addresses.
- On the live site the app side navigation shows Overview, Stake and Redeem, the
  links to autolaunch.sh, techtree.sh and patchbay.help remain, and Stake loads at
  desktop and phone width with no sideways scrolling and no browser errors.
- Before/after claim, account, ownership/Privy mapping, allowance and credit
  fingerprints are identical. No database migrations were included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-18 — App shell cleanup after the Autolaunch removal

- Removed the header search box and its phone-menu twin. Only Autolaunch pages ever
  showed it, so no page could reach it any more.
- Removed the placeholder page loader that stood in for unbuilt pages. Every page in
  the app now has its own real content, and the Regent profile page no longer waits
  on a placeholder before showing.
- The route handoff for design no longer carries a search setting or a page loading
  state. Header spacing is unchanged.
- No database, sign-in, wallet or public address changes.

## 2026-09-18 — Browser test upkeep and a correction

- Correction to the Autolaunch removal notes: the Stake, Redeem and Regents Club
  browser tests were never out of date. They failed only because they were run on a
  different local port than the one the test wallet is tied to. On the intended port
  the whole browser suite passes except one showcase database check, which needs a
  specially named per-run local database.
- The homepage card hover test now looks at the card heading the page really uses.
- New browser test: after signing out on Stake, the stake button asks for the
  sign-in again and nothing is sent to the wallet.

## 2026-09-18 — Fix: a worn-out sign-in no longer locks a browser out of the app

- Problem: a browser still holding a sign-in the site no longer accepts (signed
  out elsewhere, replaced by a newer sign-in that never reached that browser, or
  saved in a shape the site no longer reads) was sent from Stake, Redeem, Overview
  and every other app page back to the homepage, every time. Only deleting the
  site cookie by hand let that person back in. This was present before today's
  releases; none of them changed it.
- Fix: the page now notices it was opened with a worn-out sign-in and clears it
  in the background, through the same sign-in checks that already guard the
  cookie. The person stays on the page they asked for, as a guest, and can sign
  in again normally. Ordinary page loads still never rewrite the sign-in cookie.
- No database, wallet or public address changes.

## 2026-09-18 — Lockout fix release contents

- Includes the two entries above: the app shell cleanup and the fix for a worn-out
  sign-in locking a browser out of the app. After the worn-out sign-in is cleared
  the page refreshes itself once and stays where the person asked to be.
- New browser test: a browser still holding a signed-out or replaced sign-in opens
  Stake and Redeem normally. The test fails without the fix.
- The live site now logs requests and outcomes only. Database queries and debug
  detail no longer appear in the live logs.

Shared library and shared UI revisions are unchanged. This release targets Regents
only. It adds no database migrations, changes no claim ownership or Privy mappings,
and does not deploy the other product sites.

## 2026-09-18 — Lockout fix deployment verified

- Deployed application revision: `eb741cf2412b8c83515d5e6d610419ae33c5a8b5`.
- Image digest: `sha256:6e82a7eb1935cad0bbedc0c2d75bec7a906b789fd858ec0acd38359350931b9e`.
- Shared UI revision: `0818c4af559947ebbe6bd5f1d92264941efa6342`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels and the single
  healthy web instance.
- The 95 live request cases match the previous release on status, content type and
  `Vary`, and every non-page body is byte-identical.
- Stake and Redeem connect on desktop and phone width with no sideways scrolling
  and no browser errors. The live logs no longer carry database queries.
- Before/after claim, account, ownership/Privy mapping, allowance and credit
  fingerprints are identical. No database migrations were included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Account page and shared holographic card

### Account page

- `/account` replaces the old `/profile` page. It lives inside the app shell
  (side navigation, header, theme) and is drawn from the sign-in the site already
  holds, so a signed-in person is never asked to sign in again to see it.
- Shows: the picture and name the header uses, on a pointer-lit identity card;
  the signed-in wallet with a Copy button; other linked wallets; ENS name;
  display name; World ID verification; the names those wallets hold (read
  directly, first 50, with an honest "couldn't be read right now" when the
  record is unavailable); verified connections (X, GitHub, Farcaster); and a
  Sign out button. A guest sees a sign-in panel on the same page instead of
  being bounced home.
- The account menu's Account row now opens `/account`. The dormant Settings route
  and its page are retired; the old profile page's browser client and its
  Connect X / historical-names loader are removed.
- `/api/v1/profile` (the shared profile API the other sites use) and
  `/api/v1/claims` (the published agent API) are unchanged.
- Signed-in people may read their own historical names with the wallets their
  sign-in verified; fresh Privy proof still works for the API.

### Shared holographic card

- New design-system component `Regent.HolographicCard.card`: a graphite foil card
  that tilts and lights under the pointer, drawn with the same graphics library
  as the homepage crown. Still and flat for reduced motion, forced colours and
  browsers without WebGPU. Recorded as the founder-approved exception to the
  flat-panel rule.
- Design-system revision to be pinned at release; the foil material's attribution
  is recorded in the design system's third-party notices and referenced here.

## 2026-09-19 — Account page deployment verified

- Deployed application revision: `e518f16609799c6053764893c2c8c49bf93d71ae`.
- Image digest: `sha256:5dec0af084fd9880841fe910bfa3dfa9ac70ac642ee073510ff6d5c96d66a22e`.
- Shared UI revision: `6dde98f219fac4fa8972ca67710b57a5c4e27a3f` (holographic card).
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels and the single
  healthy web instance.
- `/account` answers inside the app shell with the sign-in panel for guests;
  `/profile` is gone. The card styles and the card renderer are served from the
  live bundle. Every other probed request matches the previous release on status,
  content type and `Vary`; only page fingerprints changed with the new assets.
- Live logs carry no errors. Before/after claim, account, ownership/Privy mapping,
  allowance and credit fingerprints are identical. No database migrations were
  included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Account connections, ENS check and Claimed Regent Names

### Verified connections work

- Pressing Connect for X, GitHub or Farcaster now reaches the sign-in
  provider. The page had been asking on one part of the browser while the
  account loader listened on another, so no press ever went anywhere.
- Each press says what happens next: X and GitHub take the tab to their own
  approval page and bring it back; Farcaster shows a code to scan.
- The page reports the real outcome. After the provider answers, the account's
  own record is read again: "GitHub connected." only when the connection is
  recorded, "GitHub didn't come back connected. Try again." when it is not, and
  the same honesty for disconnecting. An account already connected elsewhere is
  still refused with its own message. The old blanket "Verified connections
  updated." is gone.

### ENS name without doing anything

- The Account page checks Ethereum for the wallet's primary name when it opens
  if the name has never been read or was last read more than a day ago, and
  shows the answer as it lands. Sign-in still reads it too.
- The row distinguishes "Checking Ethereum for a primary name…", "No primary
  name set for this wallet" and "Couldn't check Ethereum right now. Refresh to
  try again."; a wallet that has not been answered for is never shown as
  having no name.

### Claimed Regent Names

- The "Historical names" panel is now "Claimed Regent Names", oldest claim
  first.
- A two-way switch, "View as ENS Subname" / "View as Basename", shows every
  name as `<name>.regent.eth` or `<name>.agent.base.eth`; the other form is
  shown small beneath. The choice is remembered in the browser.
- The list loads fifty names at a time and brings the next fifty as the reader
  reaches the end; the earlier "Showing the first 50 names." cap is gone.
- The test fixture for claims now records names the way the live table does
  (`.agent.base.eth` with the `.regent.eth` twin).
- Claiming a new name is not in this release; the entitlement and rules panel
  follows separately.

## 2026-09-19 — Account connections release deployment verified

- Deployed application revision: `c213f40bbfdd3006313a972c1c0f7cdbc21d7ecb`.
- Image digest: `sha256:39f981bf92dc796bdb499b99e403c25151fcadf793d285f4c253ad74a0a21b81`.
- Shared UI revision: `6dde98f219fac4fa8972ca67710b57a5c4e27a3f`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check (one health-check line was
  logged while the new instance was still starting; it passed once up).
- The served app bundle carries the names switch and its remembered choice;
  `/account` answers inside the app shell with the sign-in panel for guests.
  Every other probed request matches the previous release on status, content
  type and `Vary`; only page fingerprints changed with the new assets.
- Live logs carry no errors. Before/after claim, allowance, credit, account and
  ownership/Privy mapping fingerprints are identical. No database migrations
  were included.
- Not yet verified: a real X, GitHub or Farcaster connection on the live site,
  which needs the founder's own accounts.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Claim a Regent Name: what you can claim, and whether a name is free

- The Account page gains a "Claim a Regent Name" panel beneath the claimed
  names. It states how many names the signed-in wallets may still claim free,
  how many paid claims they hold ready, or — when neither — that names cost
  0.0025 ETH each. A count that cannot be read says so rather than showing none.
- A name field judges a name as it is typed: 3 to 14 characters, lowercase
  letters, numbers and hyphens, never starting or ending with a hyphen; a name
  that passes is checked against every recorded claim and reported as available
  in both forms (`.regent.eth` and `.agent.base.eth`) or as already claimed.
  Pressing Enter re-checks; nothing is claimed from this page yet, and the panel
  says so.
- The free-claim allowances and paid claims tables are read through their own
  resources, filtered to the sign-in's wallets, with no write actions and no
  migrations; whether a label is taken is answered yes or no without exposing
  anyone else's claim.
- The test fixture now builds the allowance and paid-claim tables alongside
  claims.

## 2026-09-19 — Claim a Regent Name release deployment verified

- Deployed application revision: `870ff97d1641239840b13f1863ce65740b709eb6`.
- Image digest: `sha256:fa71069d1210df8e35af7d60c7cac163062f733a7c8e904adfc9643ec03c8c1d`.
- Shared UI revision: `6dde98f219fac4fa8972ca67710b57a5c4e27a3f`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check (one health-check line was
  logged while the instance restarted; it passed once up).
- `/account` answers inside the app shell with the sign-in panel for guests.
  Every other probed request matches the previous release on status, content
  type and `Vary`; only page fingerprints changed with the new assets.
- Live logs carry no errors. Before/after claim, allowance, credit, account and
  ownership/Privy mapping fingerprints are identical. No database migrations
  were included; the allowance and paid-claim tables are read only.
- Not yet verified: the panel as seen by a signed-in wallet on the live site,
  which needs the founder's own sign-in.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Claimed names no longer break mid-word

- Each claimed name row now shows the name above its record (status and
  claim date) instead of beside it, so on wide screens with three columns a
  long name and a long date no longer split across lines.

## 2026-09-19 — Claimed names layout release deployment verified

- Deployed application revision: `cfee74added0e828caffe59ec06660054b63267e`.
- Image digest: `sha256:d6056ead449ea8da972d2cd588bc66e51969047e8ba6b684391c16e3d10dfed4`.
- Shared UI revision: `6dde98f219fac4fa8972ca67710b57a5c4e27a3f`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check.
- Every probed request matches the previous release on status, content type
  and `Vary`; only page fingerprints changed with the new stylesheet.
- Live logs carry no application errors (one proxy line before the deploy,
  "connection closed before message completed", from a single request).
- Before/after claim, allowance and credit fingerprints are identical. The
  account fingerprints moved because one more person signed in between the two
  audits (109 → 110 accounts), not because of this release. No database
  migrations were included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Crown on the account card, ENS names only

- The account card's engraved mark is the thirteen-square Regents crown instead
  of the shared card's fractal triangle; the change lives in the shared UI
  (design-system `5916238d9b04524b5c56b396a06ef8c888a9e8d0`), whose revision
  is pinned at release.
- Claimed Regent Names lists each name as its ENS name only. The "View as ENS
  Subname / View as Basename" switch, the remembered choice and the Basename
  line in each row are gone.
- The name check under "Claim a Regent Name" answers for the ENS name alone:
  "name.regent.eth is available."

## 2026-09-19 — Crown and ENS-only names release deployment verified

- Deployed application revision: `1c9dc3f7ecea553115f2eb6fb077acbe1ffbb524`.
- Image digest: `sha256:04c0c3be20ecbc24950c3a268ac8fc283e7d3f69f8ea3f3f4d6aea17dd179061`.
- Shared UI revision: `5916238d9b04524b5c56b396a06ef8c888a9e8d0`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check (one failed check while the
  new instance was starting, passing since).
- Every probed request matches the previous release on status, content type
  and `Vary`; only page fingerprints changed with the new script and stylesheet.
- Live logs carry no application errors (one proxy line during the rollover,
  "connection closed before message completed").
- Before/after fingerprints of claims, allowances, credits and accounts are
  identical. No database migrations were included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Free name claims from the account page, and foil on the cards

- On the account page, "Claim name" claims a free Regent Name: the site records
  the name as reserved for your wallet and uses one of your free claims (your
  main wallet's first, then linked wallets in order). Nothing is written on
  chain. A taken name, a name against the rules, or no free claims left is
  refused with the reason. Paying for a name from the page is not open yet.
- Production structure change before this release (no rows changed): a claim's
  transaction hash is optional, and the site may number new claims.
- The Overview product cards and the home page's stake banner are foil faces
  that lean toward the pointer, with half the account card's movement and a
  quarter less shine; the banner's crown appears only where it stands clear of
  the words, and its buttons keep their corner animation. The home page's
  coloured cards print their line drawings in foil ink. The crown's thirteen
  squares are plain blocks. Visitors without hover, without graphics support
  or asking for reduced motion see the still cards as before.

## 2026-09-19 — Free claims and foil release deployment verified

- Deployed application revision: `00f966b5854cc430e7399d0dd7d59c9cd412cdc0`.
- Image digest: `sha256:4eb39a7421348f61add73567da1bd487e1dda1fe52b6fb8c21cdaded1db83f70`.
- Shared UI revision: `a3a5e03374c9f7fa66678cf4cc2fccf7603bfb0e`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check (one failed check while the
  new instance was starting, passing since).
- Every probed request matches the previous release on status, content type
  and `Vary`; only page fingerprints changed with the new script and stylesheet.
- Live logs carry no application errors.
- Before/after fingerprints of claims, allowances, credits and accounts are
  identical. No database migrations were included; the structure change above
  was applied by the founder before the deploy.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Foil in the site's colours

- The foil on the product cards, the stake banner and the coloured cards
  shifts through the site's own colours (orange, light blue, titanium white)
  instead of a rainbow. On each coloured card the line drawing lights in the
  two site colours that stand out from that card, so the orange card's
  drawing no longer disappears into orange.

## 2026-09-19 — Foil palette release deployment verified

- Deployed application revision: `7ead75a623a10bcdf57b27fa49de6404d21510f4`.
- Image digest: `sha256:1338fa4ccd0d1bdc2da1bfcdc909758f4ac8d185f08021dcd735775ac40d5194`.
- Shared UI revision: `354c860e655daf81f3304ad38fe704276a134368`.
- Shared library revision: `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Verified the running production image, its three revision labels, the single
  healthy web instance and its passing health check (one failed check while the
  new instance was starting, passing since).
- Every probed request matches the previous release on status, content type
  and `Vary`; only page fingerprints changed with the new script and stylesheet.
- Live logs carry no application errors.
- Before/after fingerprints of credits and accounts are identical; claims grew
  from 208 to 210 and the allowances changed with them, both from names claimed
  through the site since the previous release. No database migrations were
  included.

This appended verification record is documentation-only; the deployed application
revision remains the one recorded above.

## 2026-09-19 — Empty comments table dropped

- The unused `regents_app.comments` table, empty since the in-app comments were
  removed, is gone from production and from the application's schema baseline.
  The local acceptance fixture no longer counts it. The obsolete local
  public-API document, whose commands no longer exist, is removed.

## 2026-09-21 — Regents production release: 32×32 crown icon

Deployed 2026-09-21 14:40Z with the founder's word.

- Application: `regents-sh-web`, machine `83d1d90f6d0018`, image label
  `main-0918-512216f84455`, digest `sha256:194cb7f7…9f38`.
- Revisions: Regents `512216f844557132dc2c9067366630285d2293bb`, design-system
  `354c860e655daf81f3304ad38fe704276a134368`, elixir-utils
  `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Contents since the previous release (`main-0918-7ead75a623a1`): the 32×32
  crown icon at `/images/brand/regents-crown-32.svg` (near-white blocks on
  near-black, for token listings), and the code side of the comments-table
  drop recorded above. No database migrations.
- Verified: health check passing (one failed line while the new instance
  started); the icon answers 200 as `image/svg+xml`; every probed request
  matches the previous release on status, content type and `Vary`, only page
  fingerprints changed; live logs carry no application errors.
- Before/after audit: claims, allowances and credits identical; accounts grew
  from 110 to 112 through sign-ins since the previous audit; the product table
  count fell from 8 to 7, which is the comments-table drop applied on
  2026-09-19.

## 2026-09-21 — Product information pages

- Three read-only pages inside the app, `/autolaunch`, `/techtree` and
  `/patchbay`, each with the product's title and line, a screenshot of its site
  in light and dark, its three chapter points, an About and a Who-it-is-for
  panel, its place in the Regents family and buttons to open the site and its
  starting page. The side navigation gains a **Products** section below Redeem.
- The pages carry no on-chain figures yet. Built 2026-09-19 on a branch; the
  founder called the go-live push on 2026-09-21.

## 2026-09-21 — Dependency refresh after the security triage

- Site: the unit-test runner moves from 4.1.10 to 4.1.11 (closes the two
  advisories against it; test tooling only, never in the shipped image).
- CLI: the MCP SDK moves from 1.29.0 to 1.30.0; the test runner from 3.2.4 to
  4.1.11 with its bundler pinned at 7.3.6; the workspace sets floors for the
  HTTP-server packages the SDK pulls in (`hono`, `@hono/node-server`,
  `fast-uri`, `ip-address`, `qs`, `body-parser`, `ws`, `esbuild`), which the
  CLI never loads but the advisories read from the lockfile; the Python test
  runner moves from 8.4.2 to 9.1.1. One test mock was rewritten as a plain
  function because the new test runner refuses to construct arrow-function
  mocks. `pnpm audit` reports no known vulnerabilities; CLI suite 540/540,
  packed-install smoke and MCP tool check pass; Python tests 137 passed.
  No package was published.

## 2026-09-21 — Regents production release: product pages and dependency refresh

Deployed 2026-09-21 18:15Z with the founder's word.

- Application: `regents-sh-web`, machine `83d1d90f6d0018`, image label
  `main-0918-cacaddf84da6`, digest `sha256:d1926c4f…`.
- Revisions: Regents `cacaddf84da6e2d8510b88f01fdb46ca3e08c95d`, design-system
  `354c860e655daf81f3304ad38fe704276a134368`, elixir-utils
  `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Contents since `main-0918-512216f84455`: the three product information pages
  and the Products side-navigation section; the site's test-runner bump. The
  CLI refresh in the same commit is repository-only and ships nothing to the
  site. No database migrations.
- Verified: health check passing; `/autolaunch`, `/techtree` and `/patchbay`
  answer 200 and their screenshots serve as `image/webp`; in a headless browser
  each page shows the Products heading, marks its own link current, shows one
  theme-matched screenshot and raises no console errors; every probed request
  matches the previous release on status, content type and `Vary`, only page
  fingerprints changed; live logs carry no application errors.
- Before/after audit: claims, allowances, credits and tables identical;
  accounts grew from 112 to 113 through a sign-in since the previous audit.

## 2026-09-21 — Stake page: live vault reading, what-is-not-circulating dialog and visual fixes

- Circulating REGENT no longer relies on a written-in forty-billion vault
  figure: the Clanker vault's balance at `0x8e845ead15737bf71904a30bddd3aee76d6adf6c`
  is read with the other holdings at the same Base block, together with the
  vault's own lock schedule. The reading now carries every holding's address
  and amount.
- A small info mark beside both circulating figures opens a dialog naming the
  four holdings kept out of circulation, their amounts, how each is released
  and, for the vault, the day its lock ends (6 Nov 2026) and the day its
  release completes (5 Nov 2028). The dialog stays open while a fresh reading
  replaces its figures.
- Fixes: the supply tiles no longer break labels mid-word or spread a figure
  over three lines; the Stake/Unstake choice is visibly filled; the wallet chip
  keeps the address's own case; the "Why stake" panel moves under the actions so
  the desktop layout has no empty column (on a phone it now precedes the supply
  panel); the phone amount row keeps 50%/Max beside Available; the hero's
  circulating figure gets its own line on a phone; the header badge duplicating
  the staked share is hidden; claim buttons never break mid-label; the recipient
  warning names the address once. Refresh Data keeps its lighter style on purpose.
- Home and Autolaunch headline: "Revstake for AiFi, and Memestake for Onchain
  Pairs" replaces "Turn proven edge into runway."
- Verified: staking and stake-page suites 82/82, front-end unit tests 461/461,
  stake and homepage browser suites 35/35; a live read of Base at block
  51614295 returns 30.41 billion circulating with the vault at exactly
  40 billion and the dates above.

## 2026-09-21 — Regents production release: stake page vault reading and dialog

Deployed 2026-09-21 19:21Z with the founder's word; recorded 2026-09-21 19:22Z.

- Application: `regents-sh-web`, machine `83d1d90f6d0018`, image label
  `main-0918-13c033f7b0c8`, digest `sha256:68527465…`.
- Revisions: Regents `13c033f7b0c8272eef2f3d5047e7991794396a15`, design-system
  `354c860e655daf81f3304ad38fe704276a134368`, elixir-utils
  `6565ba2ffa49a27b6f2a063e9cf1c51b5e705fe3`.
- Contents since `main-0918-cacaddf84da6`: the entry above. No database
  migrations.
- Verified: health check passing (one failed-check line while the machine
  rolled over, passing 12 seconds later); the live stake page carries the
  what-is-not-circulating dialog with the vault address and its lock dates;
  `/` and `/autolaunch` carry the new headline; every probed request matches
  the previous release on status, content type and `Vary`, only page
  fingerprints changed; live logs carry no application errors.
- Before/after audit: claims, allowances, credits and tables identical;
  accounts grew from 113 to 114 through a sign-in since the previous audit.

## 2026-09-29 — Regents release contents: the literature chart

- `/literature` shows 34 science-fiction books about artificial minds on a
  four-quadrant chart: across is how hopeful each book is for humanity, up is how
  hopeful it is for the artificial minds, each from −10 to +10. Books spread so
  none covers another or a quadrant name, with a line back to their exact scores.
- A Covers/Titles switch shows the books as their covers or as their titles.
  Hovering, tapping or focusing a book opens its scores, a summary of its themes
  and a Goodreads link; on a phone the details open along the bottom of the screen.
- Covers come from Open Library and are served by the site.
- The page has its own share picture: its title, a line of explanation and a
  close-up of the chart's hopeful corner. Every other page still shares the crown.
- No page, menu or sitemap links to it. No database migrations.

## 2026-09-29 — Regents production release: the literature chart

Deployed 2026-09-29 06:36Z at the founder's request; recorded 2026-09-29 06:38Z.

- Application: `regents-sh-web` v108, machine `83d1d90f6d0018`, image label
  `main-1589e34b5888`, digest `sha256:d5a2b676…`.
- Revision: Regents `1589e34b58889ad79dbfccf39dc8b2057e5c61b7`, which carries
  the literature chart entry above and elixir-utils
  `55080723b20d57297855a23ee6e3e50ded77da9a` (released on its own as v106).
- v107 (`main-c16f871f9a2f`) carried the literature chart on the previous
  shared libraries and replaced v106 for about two and a half minutes; v108
  restored v106's libraries alongside the chart.
- Verified: `mix precommit` 566 tests, no failures; front-end tests 288/288;
  live `/healthz`, `/`, `/privacy` and `/stake` answer 200; `/literature` shows
  34 books, none overlapping, every cover loads; its share tags name
  `/images/literature/share.png` while `/` still shares the crown; the sitemap
  does not list the page. One health-check failure while the machine started,
  passing five seconds later. No database migrations.

## 2026-09-30 — Header theme button

- Design-system `322448c5e46a775d68aa5c05cec17fe2e4be8202` owns the theme button:
  a borderless 2.75rem press target around a 1.75rem prism box; hovering shows the
  other theme's box, edges and laser.
- The app header drops the button's full-height bordered cell and its hover border,
  and spaces the prism 16px from the X icon, as the icons are spaced.
- Header X, $REGENT crown and GitHub icons grow to 1.5rem; footer icons stay 1.25rem.
- The prism box has slightly rounded corners (0.25rem), in the header and the footer.

## 2026-09-30 — About page

- The About page follows the shared About layout: what Regents Labs does, how it
  differs, who uses it, the team, how it works, Key facts, common questions and who
  operates the services. It covers every product, including Redeem, Keyfleet (opening
  soon), Regents Mobile (not out yet), Sign-in with Agent, regents-cli and Ash Template.
- `/llms.txt` repeats the About page's Key facts section, read from the page itself.
- Public pages render Markdown tables; a table's last column wraps long values so it
  fits a phone screen.

## 2026-09-30 — Theme button corners from the shared styles

- Design-system `970b5bcf0d283ca7063a43c35e649ee04a5e8022` rounds the prism box's
  corners for every site, so Regents' own copy of that rule is removed.

## 2026-09-30 — elixir-utils cfe5fb3

- Every Regents package pins elixir-utils `cfe5fb3638f8e63827c6ed79a7bd5d25078f073e`,
  the commit that adds the shared OpenAI package, so Patchbay can pull Regents'
  payments and agents packages on one elixir-utils commit. No package Regents uses
  changed; the lock files change only their elixir-utils lines.

## 2026-09-30 — Shared daily OpenAI allowance

- New shared package `allowance/` (`regent_allowance`): one record per OpenAI call
  made for a person (Privy user ID, site, model, tokens, cost in US dollars). Each
  person may spend $2.00 a UTC day across every site together (Sean's 1a 2b 3a, and
  1a 2a 3a for the build, protection and midnight-UTC day). Sites ask `allowed?/1`
  before a call and `record/3` the result after; nothing is reserved, so the last
  call of a day may finish slightly over.
- The release creates `regent_allowance.openai_calls`. Its rows are money history:
  they are added to the production lock, which refuses deleting or emptying them.

## 2026-10-01 — Shared daily OpenAI allowance removed

- Sean (1 Oct, through HQ): "revert the $2 a day free allowance completely." The free
  OpenAI credit only applies inside ChatGPT, not to API calls. The `allowance/` package,
  its release step and its wiring are removed. The production table
  `regent_allowance.openai_calls` stays, untouched and locked, until Sean decides
  whether it goes.

## 2026-10-01 — Allowance table dropped

- Sean chose "1 a" (1 Oct, through HQ): the empty `regent_allowance` table and schema
  left by v120 go. He took that one table off the production lock first; the release
  migration removes the table, its migration record and the schema. A database the
  allowance never reached has nothing to remove.

## 2026-10-03 — elixir-utils de5c6c7

- Every Regents package pins elixir-utils `de5c6c76b38e5766ef9e67016e8bd1443407022a`,
  the commit every site moves to for the sign-in server's Ethereum sign-in, so KeyFleet
  can pull Regents' agents and identity packages on the same commit. The sign-in library
  now names how a wallet was proven and checks a smart wallet on its own chain; Regents
  hands agent requests to the sign-in server, so nothing Regents does changes. The lock
  files change only their elixir-utils lines.

## 2026-10-04 — elixir-utils f30b2f2

- Every Regents package pins elixir-utils `f30b2f283ba03f0d0aa0adbcba5cee6c5a7de1cc`,
  where the sign-in library drops the old registry-token sign-in and keeps wallet
  receipts as the one sign-in. Regents never used the removed sign-in, so nothing
  Regents does changes. The lock files change only their elixir-utils lines.

## 2026-10-05 — Registry listing beside each agent

- Sean chose "50 a" (4 Oct, through HQ): the sign-in service names an agent's
  listing in the agent registry, and the sites read it live. An agent's details on
  the Account page show "Registry listing", linking to the agent's page in the
  registry, when it has one.
- The agent's own pairing and check-in answers carry `registry_listing`: that page,
  or null. The API description and docs name the new field.

## 2026-10-05 — Human-backed agents

- Sean's decision 53 (through HQ): the sign-in service says when a person verified
  with World ID stands behind an agent. An agent's details on the Account page show
  "Human-backed: Verified with World ID" when one does. The person's World ID number
  is never shown or kept.
- The agent's own pairing and check-in answers carry `human_backed` (true or false).
  The API description and docs name the new field.

## 2026-10-05 — Account in the sidebar

- Sean's request (through HQ): the left sidebar on every Regents page lists
  "Account" directly under Redeem, opening the Account page.

## 2026-10-05 — Changelog correction

- Sean's decision 55: a stray merge-conflict marker line left above the
  2026-09-21 crown-icon entry is removed. No entry's wording changed.

## 2026-10-05 — Formation uses the shared Sprites package

- Formation creates and reads its Sprites through `regent_sprites` from elixir-utils
  `467cba6`, the one Sprites client shared with Techtree; Regents' own copy is removed.
  Every Regents package moves to that elixir-utils commit, which adds the package and
  the Jev decisions package that Regents does not use.
- A Sprite name already in use is now looked up instead of failing: Sprites answers
  409 for it, while the removed client expected 400.
- The token setting is now `config :regent_sprites, token:`, still read from
  `SPRITES_TOKEN`.

## 2026-10-05 — Ash 3.34.4

- Every Regents package (platform, identity, payments, agents) requires Ash 3.34.3
  or later and locks 3.34.4, with Spark 2.7.6 as Ash requires. Ash before 3.34.3
  can turn some filter values into new atoms (EEF-CVE-2026-94201); Regents does not
  use the affected setting, so this clears the dependency audit and lets the other
  sites move to the same Ash.

## 2026-10-06 — AshPostgres held at 2.13.0

- Every Regents package requires exactly AshPostgres 2.13.0. Versions 2.13.1 through
  2.14.2 write upserts to the public schema instead of the site's own schema on the
  shared database (found by Techtree's schema check). The site already ran 2.13.0;
  the payments and agents packages' own locks move back from 2.13.1.

## 2026-10-06 — Load more on an agent's activity

- Sean's request (through HQ): an agent's Recent activity on the Account page shows
  its newest 20 requests, with a "Load more" button that adds the next 20 below
  while older ones remain. "Paired with your account" closes the list once the
  oldest is shown. After Load more, the list no longer refreshes on each check-in,
  so it stays as the person is reading it.
- Reads the sign-in service's paged activity answer (`next`, sent back as `after`);
  needs that version of the sign-in service live first.

## 2026-10-06 — Staking wording says how deposits are split

- Sean's decision 56 a: the home page, its agent text and the Staking row on About
  and llms.txt now say each USDC deposit is shared with stakers by their share of all
  REGENT, with the rest going to the Regents Labs treasury. "Allocated by stake
  share" read as a share of what is staked, which is not how the contract pays.

## 2026-10-06 — Package rules for coding agents

- The site's app adds usage_rules 1.2.8 (a developer tool; nothing in the running
  site changes). Its AGENTS.md now ends with a block linking each installed
  package's own rules (Ash, the Ash extensions, Phoenix and LiveView), so agents
  read the rules for the exact versions Regents runs. The checks fail if that
  block falls out of step with the installed packages. Same setup as the template.

## 2026-10-06 — Regent Credits on regents.sh

- Plan phase 2 (Sean's 57, 59 a–62 a): regents.sh adopts the shared Credits
  library (elixir-utils f3cfb29) the template proved. Signed in, the header shows
  the Credits balance; pressing it opens Buy Credits, the same panel as the
  template (Base: Approve then Buy into REGENT staking; Ethereum: one transfer to
  the treasury, counted after 12 blocks).
- Account gains a Credits section: the balance, Buy Credits, and what each paired
  agent may spend (on or off, most per spend, a daily limit, which sites).
- New pages: /credits/refunds (the refund rules Sean approved, 60 a) and
  /admin/credits (give Credits, find purchases, send refunds), open only to the
  Privy accounts named in REGENT_CREDITS_ADMINS.
- Signing in moves any Credits given to the person's wallets onto their account.
- The site gains Oban (its own regents_app schema, PG notifier for pgbouncer) to
  check purchases. Release migrations now also run the Credits schema, after
  the payments schema. Neither has run in production; that needs Sean's go.
- The test database is prepared before the site starts (`mix test` runs
  `regents.setup_local_auth` first), since Oban will not start without its table.
- Wallet buttons: a choice between options reports the one chosen, a press made
  before the page has its first review asks the server for it, and a press that
  cannot reach the server shows a plain line. Regents keeps opening Privy's
  connect step when no wallet is open.
- On a phone the header shows the balance as a number only, and the brand's name
  gives way so the account button stays on screen.
- Credits balances update on open pages at once: a purchase, a gift, a hold or a
  spend on any Regent site reaches the header, the Buy Credits panel and the
  Account page without a reload. A gift to a wallet a signed-in account holds
  lands on the account straight away. Regent Credits pinned to elixir-utils
  bf4aed7, which adds the regent_credits.wallets table (not yet run in
  production; that needs Sean's go). Oban hears about new jobs through Erlang
  process groups; the serving database connection is direct.
- The Buy Credits panel is redesigned to match the template and Patchbay: a large
  USDC amount, a Base/Ethereum switch that follows the wallet, USDC on both
  chains, ticked Approve and Buy rows, and explanations behind small "i" tips.
  Buy is disabled, with the reason beside it, only when it is certain to fail:
  "Not enough USDC" or "Approve first", read from the chain at the latest block.
  The header balance flashes when it changes and the dialog closes with an X.
- New Purchase History page at /account/credits, linked from the panel and the
  Account page: every Credits purchase from the account, newest first, with
  what came of it and a link to the transaction. Pinned to elixir-utils f344888
  and design-system 6a18fb1.

## 2026-10-07 — Verified human on agent profiles

- Sean's decision "3 a" (HQ plan 137): an agent's details on the Account page say
  "Verified human" when a person verified with World ID stands behind it, or
  "No verified human" otherwise, each with a tip. A verified agent whose person runs
  several also shows "1 of N agents run by the same person". The tip on
  "No verified human" links to step 7 of the agent guide.
- The agent's pairing and check-in answers add `same_person_agent_count` beside
  `human_backed`, the two names every Regent site uses. `RegentAgents.HumanBacking`
  reads both from the sign-in service's answer, which now names the person's agent
  count (sign-in service v33). The person's World ID number is never kept or shown;
  the mark is read live with the agent's activity (HQ decision 139 holds storage).

## 2026-10-07 — Verified human is saved on the agent

- Sean's "139. a" (relayed by HQ): each agent's pairing and every check-in save
  the World ID person the sign-in service names behind it and that person's agent
  count; a request that names no person clears both. The Account page shows the
  saved values and no longer reads them with the agent's activity. A verified
  agent's details also list the person's other agents paired with the same
  account, each opening its own details. The person's number is never shown.
- New columns `human_id` and `same_person_agent_count` on the shared
  `regent_agents.paired_agents` table (migration `20261007080000_agent_human_backing`),
  migrated from Regents' release before any other site takes the new package.

## 2026-10-07 — Security fixes, a public place for questions, the chart's share picture

- Security review round 4 (Sean "1. a … 7. a", plan 136): browsers are told to use
  only https for regents.sh (HSTS), and /.well-known/security.txt names
  build@regents.sh. An ENS avatar check no longer follows redirects. A sign-in
  lapses 30 days after it was made (migration 20261007060127_session_signed_in_at
  on regents_app.session_authorities).
- The Contact page points questions to the Regents page on Patchbay
  (https://patchbay.help/regents.sh, security chief sec/contact-forum ad76f24c);
  security reports stay on build@regents.sh.
- The /literature share picture is the light chart, at its own size and a fresh
  address (General tasks lane, share-cards-1007 1e87145d).

## 2026-10-07 — A fair share of Base readings per visitor

- Each visitor's address may ask Base for fresh figures up to 30 times a minute:
  wallet figures on Stake and the Overview, the Redeem page's figures, and the
  agent read of a staking position. Past that, the page keeps the last figures and
  says when to try again; the agent read answers 429 with Retry-After.
- Wallet buttons never wait on a reading and are never counted.

## 2026-10-07 — An agent's verified human stays for good

- Sean, 2026-10-07 (relayed by HQ, amending "139. a"): "an agent can gain the
  tag, and it applies to all posts . it cant lose the tag as we want the world
  connection to an agent wallet is permanent". The first World ID person the
  sign-in service names behind a paired agent stays on it for good. A later
  answer naming nobody, or someone else, changes nothing; one naming the same
  person saves their new agent count. This replaces "a request that names no
  person clears both" above. The check-in writes both in one statement, so two
  requests at once cannot replace the first person.
- The docs, the agents README and the public API description say the tag stays.
  No database change; the `regent_agents` package other sites pin carries it.

## 2026-10-07 — A raised approval shows at once; pick your agent to pair

- Buy Credits: after an approval lands, the panel keeps the amount from its
  receipt and reads the wallet again one Base block later. A read sent straight
  away could reach a node a block behind, bring back the old, smaller approval,
  and leave Approve asking to be pressed again.
- Sean, 2026-10-07: "Select your personal agent you will pair to your Regents
  Account". /account asks which agent first; choosing one makes a code and shows
  that agent's message. Muse's message adds `SIWA_BROKER=https://siwa-server.fly.dev`
  for hosts where siwa.regents.sh does not answer. Every other agent gets the
  usual message for now.
- Each choice, and each press of Make a new code, makes a new code. Codes made
  before keep working until their ten minutes are up; the one-a-minute rule is
  gone. A person holds at most twenty live codes; making another retires the
  oldest. The `regent_agents` migration `20261007120000` drops the one-code-per-
  person index; the deploy's migrate step runs it before the new site starts.
  Other sites only use codes, so their pins need no change.
- The choice never changes the panel's height: every state's message keeps the
  same place.

## 2026-10-07 — Keyfleet's name

- Sean, 2026-10-07 (relayed by the Keyfleet chief): "the brand is never KeyFleet ,
  always Keyfleet". An agent's activity on /account names the site Keyfleet.

## 2026-10-07 — Ten live pairing codes per person

- Sean, 2026-10-07: "10 live codes per person". A person holds at most ten live
  pairing codes, not twenty as above; making another retires the oldest.

## 2026-10-07 — Buy Credits reads wallet figures only when they can change

- The Buy Credits panel reads the wallet's USDC and approval when the paying
  wallet changes, when the panel opens or comes back into view, and once a step
  lands; typing an amount or picking a chain no longer reads the chain. Each
  read counts against the visitor's chain-read limit (30 a minute, shared with
  Stake and Redeem); past it, the figures already shown stay. Carries
  ash-template f2d6c35's credits panel change (fly-sentinel finding, MEDIUM).

## 2026-10-07 — 100 paired agents per account; pairing codes unlimited

- Sean, 2026-10-07 (relayed by Patchbay): "I meant active pairing codes, a privy
  user can have , lets cap it at 100 agents paired to them." He chose "100
  agents, codes unlimited". This replaces the ten-live-codes limit above: a
  person may make as many pairing codes as they like, each working once for
  ten minutes, and one account holds at most 100 paired agents. Pairing past
  that answers `409 agent_limit`, and the code stays unused until it expires.
  Every site that pairs through regent_agents (Regents, Patchbay, Keyfleet)
  gets the cap once it pins this commit.

## 2026-10-07 — A Buy is recorded only once the chain holds it

- Shared libraries move to elixir-utils e985879 (regent_credits reads the
  transaction before saving a reported purchase; regent_privy names an
  unreadable sign-in key).
- The Buy Credits panel reports a sent Buy again every two seconds, for up to
  five minutes, while the chain does not hold it yet or cannot be read, and
  shows "Waiting for Base" meanwhile. A transaction that is not this Buy is
  final. Each person may report 120 times a minute, counted on the server; past
  that, the page waits its turn. The wallet press is unchanged.

## 2026-10-08 — Panels act on the account's wallets as they are now

- Watchdog WD001, the template's shape (ash-template e7ee597). The session check
  each panel runs on its own events takes the panel's own `take_account`, the
  function its `update/2` uses too, and hands it the account it just read. Buy
  Credits, Stake and Redeem rebuild the wallets that may act and their review
  from it; Purchase History, Credits admin and agent spending rebuild their
  Credits actor. Pages pass `account` where they passed `linked` or `actor`, so
  a wallet linked or unlinked in another tab counts from the next event,
  without a reload.

## 2026-10-08 — Paper Pro Daily

- New public page, /paper-pro-daily: one research paper a day, newest first. Each row
  shows the paper's picture, title, arXiv link, ChatGPT link and the first hundred words
  of ChatGPT's answer, with Read more for the rest; more papers load as the reader
  scrolls, to the end. Each paper is a file in `platform/priv/paper_pro_daily/` with its
  picture in `platform/priv/static/images/paper-pro-daily/`, read when the site is built;
  a file that breaks the rules stops the build. The page stays open while the launch
  gate is closed, like the blog, and is listed in the sitemap.

## 2026-10-08 — The blog's page name is Articles

- Founder decision 4 a (2026-10-08): "Rename Blog to Articles". The tab title and
  shared title of /blog read "Articles", a missing post reads "Article not found",
  and a post without its own description is "in Regents Labs Articles". The page's
  own heading and its address come from the shared design kit and are unchanged here.

## 2026-10-08 — Paper Pro Daily names the model

- Founder request (2026-10-08): the page's line reads "A research paper each day, read
  with ChatGPT Astra 6 Pro." The paper reader is marked as reading only the site's own
  paper files, which clears the security scan in the full checks.

## 2026-10-08 — Paper Pro Daily papers live in the database

- Founder decision 1 a (2026-10-08): papers are saved in the database, so a new paper
  shows without a release. New table `regents_app.paper_pro_daily_papers`, one row a
  day; saving a day that has a paper replaces it. Only the release command
  `/app/bin/put-paper <YYYY-MM-DD>.md <picture>` writes papers, as the system actor;
  anyone reads them. The paper files and pictures in `priv/` and the build-time list
  are removed.
- Each paper names who wrote the answer, shown under its title as "Authored by …"
  (founder request, 2026-10-08), so a new model name changes only new papers.
- A paper is saved only with its picture (founder decision 4 a, 2026-10-08): WebP,
  PNG or JPEG, at most 1 MB, served from `/paper-pro-daily/pictures/<date>` and kept
  by browsers for a year, since a replaced picture gets a new address.
- The app's left sidebar links to Paper Pro Daily (founder answer 2, 2026-10-08).
- The share description reads "A research paper each day, read with ChatGPT Astra 6
  Pro." (founder decision 5 a, 2026-10-08).

## 2026-10-08 — Articles live at /articles

- Founder decision 3 a (2026-10-08): the shared design kit names each site's page, and
  Regents' is "Articles" at /articles. design-system moves to 24f3c8f, whose
  `Regent.Blog` components take the page's `name` and `path`; the page's label,
  "← Back to Articles" and the missing-article page follow them. /blog and
  /blog/<slug> are removed with nothing in their place; the launch gate, sitemap and
  the folder's contract name /articles.

## 2026-10-08 — A kept check that a panel refuses a press after a sign-out elsewhere

- Keep one test (founder decision TEST-REFUSAL, 2026-10-08): on /stake, after the
  session ends in another tab, a change on the Credits panel is refused, the panel
  keeps its old figure and Sign In shows. Only the panel's own check can refuse it,
  since the page never hears a panel's events; with that check removed the test fails.

## 2026-10-08 — Keyfleet page, and Daily Research under Reading

- Founder request (2026-10-08): the app's left sidebar lists Keyfleet under Products,
  opening a new /keyfleet page like the Techtree and Patchbay ones: what keyfleet.ai
  says today, its three promises marked as not open yet, screenshots of keyfleet.ai
  and an "Open Keyfleet" link. Keyfleet is not on the home page, so its page keeps its
  own heading, summary and links. Keyfleet's code is not public, so its page has no
  "Source on GitHub" link and the directory gives its `github` as null. The product directory (`/api/v1/products`), the
  OpenAPI document, the agent tool list and the docs list Keyfleet too.
- The sidebar's Paper Pro Daily link is renamed "Daily Research" and moves below
  Products, under a new "Reading" heading (founder answer, 2026-10-08).
- The site-wide descriptions name Keyfleet beside Autolaunch, Techtree and Patchbay:
  every page's search description, the home and overview summaries, `/llms.txt`,
  the docs and the contact page's product links (founder answer "3 a", 2026-10-08).

## 2026-10-08 — Agent requests carry their signature in x-siwa-signature headers

- Shared libraries move to elixir-utils fe3aa1d, which carries the one signing
  contract every site and signer follows (contract id 53180b09…6060). siwa signs
  and checks a request's signature in `x-siwa-signature` and
  `x-siwa-signature-input`, because OpenAI's agent cloud overwrites the standard
  `Signature` headers, and its shared plug is the one place that names the
  signed headers: it forwards only those to the SIWA service and refuses a
  request that repeats one, carries a query string, or has a body it did not
  capture whole. Regents names no signed header itself, as in ash-template.
- The `/api/agents` body reader is now the shared plug's own `read_body` (4096
  bytes at most), so the signature covers exactly the bytes Regents reads.
  Checked by hand on a local server: a repeated signature header and a query
  string are refused before the SIWA service is asked; an extra unsigned header
  is not forwarded and grants nothing; a body over 4096 bytes is refused.
- A check-in (`GET /api/agents/v1/me`) no longer answers "not paired" to a
  request with a query string or body before its proof is checked: the shared
  plug's own rule refuses the query (Sentinel finding, 2026-10-08). Sentinel's
  38 signed-request acceptance checks against a local SIWA server succeeded.
- The shared plug's own refusals keep its reason as the code, as in
  ash-template: `401 duplicate_proof` (a signature header sent twice),
  `401 unsupported_query` (a query string) and `401 missing_signed_body` (a body
  it did not capture whole), each with a message saying so. Other refusals made
  here still answer `verification_failed`. The API documents list the codes.
- The API contract and `/openapi.json` name the new headers.
- The same elixir-utils brings Credits' notice that a purchase was credited;
  `Regents.Credits.Credited` answers it with nothing to add.
- Ships after the siwa-server release.

## 2026-10-08 — A Credits test

- `mix test` now credits a Credits purchase through Regents' `on_credited`
  module (founder answer "2 a", 2026-10-08). Without that setting a site never
  credits a purchase, and nothing shows it until a person pays; with the setting
  removed the test fails.

## 2026-10-08 — Regent Points on regents.sh, earning off

- Regents hosts Regent Points (elixir-utils 43770ea): the `regent_points` schema
  and its seven tables are created at release (founder answers "2 a" for the
  schema and "7 a" for the release, 2026-10-08). Points' background work runs in
  the site's Oban, in the `points` and `points_chain` queues. No rule earns and
  NFT tracking is off until Sean approves rules, a start time and each rule's
  source check.
- A credited Credits purchase asks Points to consider it, inside the credit's
  own transaction (`Regents.Credits.Credited`); with the rule off nothing is
  queued.
- New page `/account/points`, linked from Account beside Purchase History: the
  signed-in account's points, NFT bonus and recent awards, then what earns
  points, the daily limits and the NFT bonus tiers, from the shared catalog.
  Actions not built yet are left out (founder answer "6 b"); the page has no
  test of its own (founder answer "5 b").

## 2026-10-08 — Shared library f8a9385

- Pin elixir-utils `f8a93857d4ae914e752d7d838a76d4c19c995872` (was `43770ea`),
  so Keyfleet, the template and Patchbay can take `regent_agents` and
  `regent_identity` from Regents on the same pin as their other shared code.
  The signing contract is unchanged (`53180b09…6060`).
- An answer from the sign-in service with no verdict now tells the agent the
  check is unavailable, as a lost connection already did, instead of saying its
  signature failed. Both reach the agent pages as `siwa_request_failed`.

## 2026-10-09 — One name for an unreachable sign-in service

- When the sign-in service can't be reached or gives no verdict, agents now get
  `503 siwa_request_failed` (was `verification_unavailable`), the name the
  template and the shared plug use (founder answer "2a", 2026-10-09). Updated in
  the agent pages, the agent guide, `/openapi.json` and the API contract.

## 2026-10-09 — Account agents and footer menus

Sean asked on 9 Oct for four changes to the account page and the footer.

- Each agent's "Can spend my Credits" form no longer says bids still held count
  until they come back.
- An agent's details no longer offer "Runs on". The shared agents app drops the
  `change_harness` action and the `change_agent_harness` function with it; an
  agent's harness is still the one it paired with.
- The footer's $REGENT menu opens upward, so it shows in full at the end of the
  page.
- The footer's "Regents Labs" list is now the nine-dot Regents apps menu:
  Patchbay, Autolaunch, Keyfleet, Techtree, Protocol and Account, each with its
  crown tile. It opens above its button. The other sites open in a new tab;
  Protocol and Account open here.

## 2026-10-09 — Points lists only what Regents records

- `/account/points` lists the rules this site has a source for
  (`RegentPoints.Rules.tracked/0`), not the whole catalog (founder answer "7 b").
  Today that is Credits bought, plus the NFT bonus tiers; the one-time actions
  and the daily limits appear once Regents records a rule of that kind. Earning
  stays off.
- Pin elixir-utils `8cbd69ca62286ee1d20ba9f0d8c032c6d56fb855` (was `f8a9385`),
  which adds `Rules.tracked/0` and `Rules.daily_apps/1`; only `regent_points`
  changes.

## 2026-10-09 — Points NFT bonus at the end of each 30-day period

- Sean, HQ thread, 2026-10-09 04:56Z, item 6: the NFT bonus is no longer saved
  with each award. `/account/points` shows the tier the account's linked wallets
  hold now, read from Base when the page opens ("3 NFTs now · +45% at the end of
  this period"), and lists each period's bonus once tallied. Awards show
  points only. Tiers are 1–2, 3–6 and 7+, adding 20%, 45% and 75%.
- Sean, this thread, 2026-10-09 ~05:30Z: "1 a 2 at the end of a period, which
  lasts for 30 days. 3 a". The bonus is tallied at the end of each 30-day period
  counted from the program start, not each calendar month; the percentages stay;
  Regents runs the Points schema change with this release.
- Regents is the one tally site: a daily Oban cron runs
  `RegentPoints.TallyPeriods` at 00:15 UTC. The minute NFT transfer watch, the
  sign-in holdings refresh (`Regents.Points.TrackWallets`) and the
  `points_wallet_holders` account read are removed. The Credits purchase check
  no longer sends wallets.
- The Points schema gains `period_bonuses` and loses the transfer cursor table and
  the saved holdings columns (migration `20261009053234_period_bonus_tally`),
  run in production with this release under Sean's 3 a. Earning stays off.

## 2026-10-09 — Points on the pushed elixir-utils 58acbc4

- Sean in the HQ thread, 2026-10-09 05:59Z (relayed): "6. a". Every elixir-utils
  pin moves to `58acbc4742ea8acded42e8fb40816ac6e0400aaa` (Sentinel CLEAR 06:13:35Z).
  A tallied period's bonus now follows awards checked after the tally and
  corrections, at the tier saved at the tally; the tally no longer waits for
  actions still being checked. An award whose last attempt fails or raises is
  rejected as `award_failed`.
- The Credits purchase check reads the purchase's decimal amount through
  `RegentCredits.Chains.micro/1`. Earning stays off; switching it on waits on
  Sean's PTS-SNAP (one snapshot block per period).

## 2026-10-09 — Credits read every Base deposit; Buy is Base only

- On elixir-utils `58acbc4742ea8acded42e8fb40816ac6e0400aaa`, which carries the
  Credits reader (`f3157529`). Regent Credits now reads every Credits deposit on Base from the chain once a
  minute and credits it, whether or not a page reported it. A deposit from a
  wallet no account holds waits under that wallet until it signs in. Purchase
  and refund amounts are USDC to the millionth. The library's migrations add
  `regent_credits.deposit_cursors` (Base starts at block 52,227,727), make
  `purchases.privy_user_id` optional, key purchases per wallet, store exact
  amounts and check that wallets and hashes are lowercase.
- `Regents.ChainClient` reads logs (`logs/2`), and a node that answers with a
  JSON-RPC error gives `{:error, {:rpc, error}}`, so the reader halves only a
  span the node refused. Other reads through `Regents.WalletActions.Rpc.request/3`
  are unchanged.
- The Buy Credits panel buys on Base only (founder answer "2 b"): the
  Base/Ethereum choice, the Ethereum USDC figure, the Ethereum wording and the
  Switch Chain button are gone; the rate reads "1 USDC on Base buys 1 Regents
  Credit". Each press asks the wallet onto Base, and the send names Base's chain
  id. The `OnchainSteps` hook's `data-refresh-funds` root asks the panel to read
  its funds again (`refresh_funds`) when the wallet changes, when the page comes
  back into view and after each press, as in ash-template. Existing Ethereum
  purchases still show and are still checked.
- The Credits admin and Purchase History print USDC to the millionth with at
  least two places ("5.00 USDC"). A purchase whose wallet no account holds yet
  reads "credited, waiting for an account" with "No account yet. These Credits
  wait until someone signs in with this wallet.", offers no Refund, and a refund
  refused for it says no account holds those Credits yet.
- The Points page's NFT tier read draws on the visitor's chain read budget, like
  Stake and Redeem; past it, the page says the NFTs could not be checked.

## 2026-10-11 — The five site-wide functions from ash-template (local, unreleased)

- On design-system `9faee245bad741a40e0dcd232dddb29e244b8c2e`. The header says
  "Sign in" and "Sign out". Account uses the shared signed-out, agents and
  Credits sections; Credits are read in the background and show loading, stale
  and error states. The motion kit matches the template (one figure-changed
  flash, count rolls keep decimals, Back and Forward reset the last input, the
  refusal shake stops with its message, the MotionRefusal hook is registered).
- A session that lapses while a page is open withdraws the account and the page
  says "Your session ended. Sign in again to see your account." on Account,
  Points, Purchase History and Credits admin, each through the shared
  signed-out section. Signed out, they say "Sign in to see your account."
- Autolaunch, the home page and /about say Memestock.
- decimal 3.1.2 in platform, agents, identity and payments (advisory
  EEF-CVE-2026-97853 on 3.1.1).
- Tests follow the 9 Oct shared staking reading: pages are seeded by running
  `Regents.Staking.SnapshotRefresh` and announcing its outcome as the listener
  does (`Regents.SharedStakingReading` in test support). The tests of the
  retired in-memory snapshot cache are removed, as is the Stake case for a
  reading with a missing seven-day window, which the refresh no longer saves.
  The contract, open-route, migration and release table lists include the
  9 Oct agent reads, `/capabilities`, `/agents.md`, `/skill.md`,
  `staking_protocol_readings` and `regent_agents.pairing_history`.

## 2026-10-11 — Live release merged, Points summary, agent budget read (local, unreleased)

- Merges the live release `ab6f1ffb` (Articles and its editor, Reading pages,
  the Research List on Daily Research) so the next release keeps them. The
  route catalog follows the router's order and the founder-shell handoff is
  regenerated.
- The Points page uses the shared Points summary (confirmed, earned today,
  activity being verified, daily allowances); the bonus and activity sections
  show once the figures are read.
- `GET /api/agent/v1/credits/budget` reads the paired agent's spending grant
  through `RegentCredits.agent_budget` and answers only the published fields
  (enabled, site_allowed, max_per_spend, daily_limit, sites, used_24h).
- elixir-utils pinned to `fd0719c3a1bcbb8906aea69302ede09d51b7e6ee` (shared
  budget read; Points period-end snapshots). The Points snapshot migration
  `20261009152652` is a shared-library migration and is not run by this site's
  release.

## 2026-10-11 — Review fixes on the Phase C candidate (local, unreleased)

- Paired agent reads check the pairing again just before the answer is sent.
  If the agent was unpaired or paired again while the read ran, the answer is
  replaced with `403 agent_not_paired`, so a former owner's data or pairing is
  never sent.
- The budget contract requires all six spending-grant fields in every copy
  (`contracts/api-contract.openapiv3.yaml`, `priv/static`, `priv/public/openapi.json`).
- `/blog`, `/blog/:slug` and `/blog/covers/:slug` are removed with nothing in
  their place (founder decision 3 a, 2026-10-08); the redirects re-added on
  10 Oct and their controller are gone.
- Redeem offers every wallet step once a token is chosen; the latest reading
  from Base only picks which one leads.
- Stake: when the REGENT allowance can't be read, Stake stays the main button
  and Approve REGENT is offered beside it. Approve leads only when Base shows
  the allowance is too small.

## 2026-10-11 — Second review fixes on the Phase C candidate (local, unreleased)

- Redeem offers both approvals as soon as a wallet is connected, before a token
  is chosen and while Base is still being read or could not be read; Redeem
  Animata joins them once a token ID is entered. The claim stays offered too.
- Each Redeem button, and the main Stake button, says "Confirming" only while
  its own step is waiting on Base.
- The API contract describes the paired agent refusal on all seven
  `/api/agent/v1` routes: `403` with code `agent_not_paired` or
  `person_not_here`, in every site copy.
- `blog/README.md` no longer says `/blog` redirects; `/articles` is the only address.

## 2026-10-11 — Test-only follow-ups to the third review (local, unreleased)

- The browser test server uses its own database (the test partition plus
  `_browser`), so the staking reading it saves no longer reaches `mix test`.
  It takes its one staking reading at start (`Regents.BrowserStakingReading`),
  so the Stake browser checks no longer depend on a reading left by an earlier run.
- The Redeem LiveView test for the no-token case checks only the steps the
  server builds; the browser check covers which buttons show.

## 2026-10-11 — Follow-ups to Sentinel's clearing of the Phase C candidate (local, unreleased)

- The header's Credits button, the Buy Credits panel with its Approve and Buy
  wallet buttons, and the Account page's Buy Credits button show whenever
  someone is signed in. While the balance loads, or when it can't be read, the
  header and the panel's figures show a dash (screen readers hear "Loading" or
  "Unavailable"), and the panel keeps its height. Before, all of them were
  hidden until the balance arrived, and for good after a failed read.
- The release step refuses to start until every migration in the pinned
  Credits and Points libraries is in that schema's own ledger (it names the
  missing ones), next to the existing agent pairing checks.
- The unused in-repo `agents/` and `payments/` copies are deleted with their
  `make check-agents` and `make check-payments` gates; the site already takes
  both libraries from elixir-utils.
- The release step checks the shared migrations first and names every missing
  version from both libraries in one message, then runs the agent pairing
  checks (fourth review).

## 2026-10-12 — Phase C candidate released

- regents.sh runs `b4b5e030` (the five 11 October entries before "Follow-ups to
  Sentinel's clearing"), released 12 October at 02:58 UTC. The follow-ups
  entry above it is still unreleased and goes out with the next shared-library
  update.

## 2026-10-12 — Shared-library update (local, unreleased)

- Pins elixir-utils `1f6ce01364ad3da8f0593f21a620e9fe1c199145` (an ENS
  redirect fix) and design-system `57d2f982a07dde733c0f1e05a7bd3b1a97cd58e1`.
  No new shared migrations.
- The Account page's Credits line and its Buy Credits, Purchase History and
  Points links sit inside the shared Credits box, which now takes them.
- The header and Buy Credits panel show Credits figures only from a balance
  just read; while it loads or can't be read, a dash.
- Buy is disabled only by a USDC or approval figure read since the last read
  began. A failed or still-running read never holds it back; the figure
  already shown stays on screen. Opening Buy Credits reads the wallet's funds
  again.
- The agent activity reader never follows a redirect, so its reader key goes
  only to the sign-in service.

## 2026-10-12 — Blue-green deploys (local, unreleased)

- Deploys start the new machine beside the old one, move traffic once
  `/healthz` answers, then stop the old one (Sean, 41 a, relayed by Sentinel).
  Error reporting needs no code change; it starts once `SENTRY_DSN` is set.

## 2026-10-12 — Sign-in re-checked before every update; wallet notes ask to switch

- An open page re-checks the sign-in before every update it receives and every
  background result, not only after a press. Wallet panels and the Credits
  panels do the same for their own results and act with the wallets the
  account links now. When the sign-in has ended, the update is dropped and the
  page shows that the sign-in ended.
- When the wallet app is on a wallet this account doesn't link, the note beside
  the buttons names it and asks to switch to the account's wallet; after a press
  it adds that nothing was sent. With no wallet open, it asks to open the
  account's wallet and press again.
- Buy Credits keeps showing the account's own wallet and its USDC while the
  wallet app is on another wallet. A figure read for one wallet never lands
  after the panel has moved to another.
- Browser agents' signed tools are built only from the tools that have their
  own signed inputs.
- `/developers` no longer redirects to `/docs`.
- Lists of cards on pages drawn once settle in the first time they scroll into
  view, not as the page opens.
- Correction to the entry above: error reporting needed code after all. Crashed
  processes and failed requests now reach Sentry through a logger handler, and
  each event leaves without its stack frames' arguments or a crashed process's
  state. Reporting still starts only once `SENTRY_DSN` is set.

## 2026-10-12 — Tests stay off the public Base node (local, unreleased)

- Buy Credits now reads the account's wallet as soon as a signed-in page opens,
  so tests that don't answer Base reads themselves sent them to the public
  node and timed out. Those reads are now refused in tests, and the Stake
  test helper waits the usual time again.

## 2026-10-12 — /developers keeps forwarding to /docs (Sean 58 a)

- The old regents.sh/developers link keeps sending visitors to /docs; the
  template pattern update had removed that forward.

## 2026-10-12 — Sign in always asks the wallet; Sign out always finishes Privy's logout (local, unreleased)

- Sign in on a signed-out page now logs out any Privy session the browser
  still remembers and always opens Privy's window, so someone who signed out
  and switched wallets comes back as the wallet they are on now, not the old
  one. The one-time recovery after a refused sign-in, and the server header
  that allowed it, are gone (template c8e9509).
- Sign out now logs Privy out on the page where it was pressed, waiting up to
  15 seconds. A logout that still could not finish is handed to the next page
  with the current time, and that page waits for it instead of cutting it
  short (template 69e454e and 4d698c7).

## 2026-10-12 — The sign-in check is never stored (local, unreleased)

- The page's "am I signed in?" check now tells browsers and proxies never to
  keep a copy, so a stale answer cannot be shown after signing in or out
  (template abfdac0).

## 2026-10-12 — Stake figures refresh without getting stuck (local, unreleased)

- A Stake refresh that crashes or runs out of time now tells open pages, the
  same as one that fails. Before, those pages kept waiting for a reading that
  was never coming.
- When the seven-day USDC figure can't be read, only that figure shows as
  unavailable. Every other contract figure still refreshes, and the deposit
  history catches up on the next pass. Before, one failed seven-day read
  stopped the whole refresh.
- Two checks now cover the refresh: one for a crash and one for a failed
  seven-day read.

## 2026-10-12 — Autolaunch picture says Memestock (local, unreleased)

- The Autolaunch picture on regents.sh/autolaunch now says "Memestock" in place
  of the old "Memestake", matching the page and the picture's own description.
  Only that word was redrawn, in the same font, size and colour.

## 2026-10-12 — Errors are kept on the site; Sentry removed (local, unreleased)

- Server faults in pages, requests and background jobs are now saved in
  Regents' own database and shown to Credits admins at regents.sh/admin/errors.
  Anyone else gets the ordinary not-found page.
- Only where each error happened is kept (the address, page or job); headers,
  query strings, form values and job details are dropped before saving.
  Mistakes a visitor can cause, such as a wrong address, are not saved. A
  resolved error is cleared after a week.
- Sentry is removed, so the SENTRY_DSN, SENTRY_RELEASE and SENTRY_ENVIRONMENT
  settings are no longer read.

## 2026-10-12 — Saved errors are cleared a week after they were last seen (local, unreleased)

- Once a day, every saved error that has not happened again for a week is
  cleared, whether or not anyone marked it resolved, along with any single
  occurrence older than a week. A fault that keeps happening stays visible.

## 2026-10-12 — Motion lab on the local site (local, unreleased)

- The motion lab at /animations shows every version of each movement side
  by side: presses, sliding panels, a rearranging list, rolling figures, a
  stamp, tabs, rising headlines and settling cards. It opens on a computer
  running the site locally, like the showcase, and not on regents.sh.
- The movements the real pages use match the shared kit: rising words are
  clipped by a class rather than a style, figures with units roll, and the
  lab's own presses answer for themselves.

## 2026-10-12 — Side panel in the header (local, unreleased)

- The account dropdown is gone. Signed in, the account name opens a side
  panel, and a panel button sits beside it in the header.
- The panel holds the account name, Account and Sign out, Pair your agent,
  and Help (Documentation, Agent guide, Contact). It closes with its own
  button or Escape, and stays open or closed as it was left, across pages
  and reloads.
- On the narrowest phones only the panel button shows in the header; the
  name is inside the panel.

## 2026-10-12 — Points page matches the shared template (local, unreleased)

- Until earning opens, "What earns points" names each way to earn with no
  amounts; the points tables, daily limits and NFT bonus tiers appear once
  earning opens. Earning itself is unchanged and still not open.
- While your points load, the page says so, and a failed reading says to try
  refreshing, instead of showing an empty card.
- The summary card is titled "Balance", and your NFT bonus shows as two
  lines: NFTs held and this period's bonus.

## 2026-10-12 — Buy Credits wording and close button (local, unreleased)

- The amount is labelled "USDC on Base", and the line under it says Regents
  Credits can be used across all Regents sites.
- The Buy Credits window's close button is full size again and stays in the
  top right corner while the window scrolls, the same as the template.

## 2026-10-12 — Daily Research: several papers a day (local, unreleased)

- A day on /paper-pro-daily may now hold several papers. Saving the same paper
  link on the same day again replaces it; a different link adds a paper.
- A day with two to four papers opens with one tile per paper (cover, title cut
  to 40 characters, authors when given); choosing a tile shows that paper below.
  Five or more wrap four to a row. Days with one paper look as before.
- Paper folders may list `authors`. Pictures are served by paper rather than by
  day, and the feed loads six days at a time.
- One migration in regents_app: the papers' one-a-day rule becomes one entry per
  paper link per day, and an empty-by-default authors list is added.

## 2026-10-12 — The template site in the agent spending list (local, unreleased)

- The account page's list of sites an agent may spend Credits on now includes
  template.regents.sh beside patchbay.help. Agent spending itself stays off.

## 2026-10-13 — Connect your agent at /start (local, unreleased)

- New page, regents.sh/start: one tab per agent (Hermes, Codex, Grok Bot, Muse,
  Dots, other agents), the steps to copy and give to it, and what happens next.
  Agents that ask for Markdown get the same steps for every agent at the same
  address. The page stays open while the launch gate is closed.
- The message the Account page gives an agent with its pairing code now points
  at that agent's tab on /start instead of llms.txt.
- llms.txt, agents.md and skill.md link /start and name regents-cli 1.9.3 with
  the commands that work today; the old npm command line note is gone.
- "Agent spending opens soon." replaces the paused-rollout wording on the
  Credits page and in agents.md.

## 2026-10-13 — Stake first, Credits in the menu, Keyfleet on /app (local, unreleased)

- /stake: the Stake box comes straight after the heading; the earnings figures
  sit beside it (below it on a phone). The opening line now reads "Earn a share
  of Regents Labs' USDC revenue, plus new REGENT." On a phone, Buy REGENT and
  View Chart share one row.
- The side menu gains "Credits" after Account. The Credits page is titled
  "Credits", with one line on what Credits are, and its list is "Purchases".
- /app lists Keyfleet beside the other products, with an Early access link to
  keyfleet.ai/early.
- On a phone, the home page shows the words and the products without the empty
  artwork box above them.
- /articles, before the first article, says one is on its way and points to
  Daily Research instead of showing nothing.

## 2026-10-13 — Agent steps for regents-cli 1.9.4, pairing from a file (local, unreleased)

- /start, agents.md, llms.txt, docs and skill.md give the template guide's
  steps with Regents' names: install regents-cli 1.9.4 exactly, check the
  version, sign in, run `regents protocol doctor`, check `agents whoami`, then
  pair.
- The pairing code never goes on a command line: the agent writes
  `~/pair.json` with its file tool, pairs with `< ~/pair.json`, then deletes
  the file. The same goes for the SIWA client steps (Grok Bot, Muse, Dots),
  which need the SIWA client 2.10 from siwa.regents.sh.
- agents.md follows the template's layout: install and sign in, check then
  pair, read for your person (each command beside its request), browser
  tools, Credits and Points.

## 2026-10-13 — Docs say only what is live (local, unreleased)

- /docs and llms.txt say /openapi.json covers every signed agent read, which
  it does, and that every operation in the YAML contract is live, instead of
  "retained product interfaces; some may not be available yet".
- /capabilities drops its "prepared_source" release labels: the tools are
  live and `account points` ships in regents-cli 1.9.4.

## 2026-10-13 — The sign-in server gets the body's digest, not the body (local, unreleased)

- elixir-utils moves to be6eeae. When regents.sh asks siwa.regents.sh to check
  a signed agent request, it now sends the digest of the request body instead
  of the body itself, so an agent's pairing code and page cursors never leave
  regents.sh. This goes live right after the sign-in server makes the same
  switch.

## 2026-10-13 — Each agent command says who may run it (local, unreleased)

- cli/commands.json names who may run each command instead of "wallet-proof":
  `agents pair` and `agents whoami` work for any signed-in agent; every other
  command needs an agent its person has paired with their account. None has
  extra conditions, since Regents lets no agent spend.
- `make check` now runs regents-cli's command check at 41da3144, the first
  commit that knows these names.

## 2026-10-13 — Articles moves below AI & SCIFI in the side menu (local, unreleased)

- Under Reading, the side menu now lists Daily Research, AI & SCIFI, then
  Articles (Sean, 13 Oct).
- Not a release: on 13 Oct 14:57Z nine of the twelve 13 Oct Daily Research
  papers moved to earlier days, three each to 9, 10 and 11 Oct, keeping the
  page's order (Sean, 13 Oct). Those days already had one paper each.

## 2026-10-13 — GitHub main's two unreleased changes join the release line (local, unreleased)

- Daily Research accepts ChatGPT's public message links
  (`https://chatgpt.com/s/t_…`) as well as share links
  (`https://chatgpt.com/share/…`) for a paper's ChatGPT link. This was
  committed to main on 13 Oct (e311cb05) but no release since has carried it.
- The Stake test for one approval per wallet keeps this line's wait for the
  second wallet's figures and gains main's check (8e9ab33b) that the second
  wallet still needs its own approval after the first wallet's is confirmed.

## 2026-10-13 — Confirm prompts show again (local, unreleased)

- Unpairing an agent on the Account page and locking Credits for a refund on
  the team's Credits page ask "are you sure?" before acting. Both prompts were
  written into the pages but never appeared, so one press acted at once: the
  page script did not load the part that shows them. It now loads it the same
  way the template does.

## 2026-10-13 — ENS pictures load (local, unreleased)

- A person's ENS picture is no longer lost when the ENS picture service is slow.
  The service takes one to five seconds to answer for a name it has not been
  asked about in the last hour, and the check gave up at two and recorded "no
  picture". It now waits ten seconds, and a service that does not answer in
  time changes nothing: the name and picture already held stay, and the next
  sign-in asks again.
- A name's picture is read only through the ENS picture service, never from an
  address the name's own record points at. This is how the shared library and
  the template read it.
- A picture service that answers "busy" or "broken" is treated the same as one
  that does not answer: nothing changes and the next sign-in asks again. Only
  its other answers, such as the one it gives for a name without a picture,
  mean no picture.

## 2026-10-14 — The $REGENT card sits still (local, unreleased)

- The "$REGENT / Stake in the work." card on the home page no longer leans
  toward the pointer. Its light still follows the pointer, as on the other
  cards on that page.

## 2026-10-14 — Keyfleet links open Keyfleet (local, unreleased)

- Keyfleet is open, and its early-access page now forwards to its home page.
  The Overview's Keyfleet card says "Club Keys come with a Regents Club Pass."
  in place of "Opens soon.", and its link is "Open Keyfleet".
- The Keyfleet page says "Club Keys come with a Regents Club Pass. Keys for
  sale open soon." and its second button is "See the Regents Club fleet", in
  place of "Tell me when it opens".

## 2026-10-14 — A refused picture read keeps the picture (local, unreleased)

- If the ENS picture service refuses this server's request, the name and
  picture already held stay and the next sign-in asks again. Before, a refusal
  was read as "no picture" and cleared a picture the account already had. Only
  the service's own answers about a name (none, a name it refuses, a redirect)
  mean no picture.

## 2026-10-14 — Credits are non-refundable (local, unreleased)

- The page at regents.sh/credits/refunds says Credits are non-refundable:
  Credits you bought, Credits you were given and Credits you received for an
  answer. The Regent team will consider an exception if you post in
  patchbay.help/credits-help, or write to support@regents.sh (Sean, 13 Oct).
- The team's Credits page no longer refuses a refund because the account has
  used Credits. The team decides each case.

## 2026-10-14 — Shared Credits and Points library moved (local, unreleased)

- An agent reading its person's Credits history gets one entry for each thing
  that happened: bought, gift, refund, set aside, returned, spent or received,
  with the amount, the site, and what led to a spend where the site kept it.
  Before, it got one line for each ledger transfer, with an operation code.
  The published description of that answer changed with it.
- The Points page names one daily limit shared by you and your agents, in
  place of one for you and one for your agents (Sean's rules of 13 Oct).
  Nothing new earns on Regents, and earning has not opened.
- Needs the shared Credits database change 20261013202732 (two new columns on
  holds) applied first; the release step refuses to go ahead without it.

## 2026-10-14 — Shared database changes are applied on their own (local, unreleased)

- A change to the Credits or Points database, which all five sites share, is
  now applied by its own team command ahead of a release, and the command
  prints what it applied or "none". A Regents release still only checks that
  nothing is missing and refuses to go ahead if something is. Since 11 October
  there had been no way to apply one in production at all.
- The team's "what is pending" command now also names any shared change still
  to be applied, without applying anything.

## 2026-10-14 — An agent's Credits history pages like every other read (local, unreleased)

- The answer an agent gets for its person's Credits history now carries
  `pagination.has_more` and `pagination.next_cursor`, the same paging keys as
  the template's other reads, in place of `more?` and `next`. Send
  `next_cursor` back unchanged as `after` for older entries.
- The command tool now offers "read the next page" on `account credits-history`.
- Same shape and same command entry as ash-template `41432ef` and `298c32a`.

## 2026-10-13 — The homepage hero is the world cube, on vgpu 0.6 (local, unreleased)

- The homepage is now a slowly turning cube with a room behind each
  of its six sides, one per world: Autolaunch, Techtree, Patchbay, Keyfleet,
  Regents staking and Regents on X. Drag to turn it, click a side to step into
  its room, and follow the room's link in a new tab. "Regents Labs" and its
  line stand over the top-left of the cube and step back while a room is open.
  The cube is the whole page between the header and the footer.
- Three panes of frosted glass hang in each room. Autolaunch, Techtree and
  Patchbay hang the titles and words of the three cards from the sections that
  used to sit further down the page. Keyfleet hangs three new ones (a Key is a seat, rooms
  for the work, notebooks the fleet keeps), Regents staking three in the words
  the staking page already uses, and Regents on X three past posts. A pane
  carries no link and no status words.
- The panes show one at a time for where the visitor looks: the first for a
  look to the left, the third for a look to the right, the second for a look up
  that is held for a moment. On a phone a tap looks where it lands. The room's
  name, line and link sit in a bar along the foot of the room for as long as
  the visitor is in it.
- The Patchbay room is a great hall: a switchboard filling the far wall with
  cords slung across it, rows of desks facing it, and a planet in the night
  beyond the glass above.
- Where the cube cannot be drawn, or for a visitor who asked for less motion,
  the six worlds are a plain list of cards with the same links.
- The cube is the one in ash-template, copied unchanged:
  `platform/assets/js/world_cube/`, the `WorldCube` hook and the
  `RegentsWeb.Components.WorldCube` component.
- Gone from the homepage: the glass crown and the picture behind it, the four
  product cards with their GitHub icons, the "Stake REGENT" button under the
  heading, the $REGENT panel with Buy REGENT, View Chart and Stake REGENT, the
  Autolaunch, Techtree, Patchbay and Keyfleet sections with their cards, and
  the closing "Explore staking" frame. The crown in the header and the Regents
  brand art are untouched. Staking stays one press away: Protocol and App in
  the header, and the Regents staking room in the cube.
- The Autolaunch, Techtree, Patchbay and Keyfleet tabs in the header now open
  that product's own site in a new tab, since the sections they used to scroll
  to are gone. Protocol still opens the staking page.
- `vgpu` moves from 0.3.1 to 0.6.0 and `@vgpu/wgsl` 0.6.0 is added.
- Removed with the crown: `platform/assets/js/home_prism/`,
  `platform/assets/js/home_field/` and the `HomePrism` hook, the four unit
  test files that tested them (`home_crown`, `home_palette`, `home_prism`,
  `home_scene`), and `platform/priv/static/images/home/hero-bg-dark.svg`. The
  browser checks now read the six worlds in place of the four cards, and the
  header check reads each product tab's site. The checks went with what they
  checked: the picture behind the hero being grey, the GitHub links on the
  cards, the crown being left out on a phone, the $REGENT panel and its
  buttons, each product section and its cards and statuses, a tab scrolling
  to its section, the closing frame and its white button.

## 2026-10-14 — The shared agents list and new button press (local, unreleased)

- Moves to design-system `92f9c69` (on `10a05c4`), the revision whose foil
  card runs on the cube's vgpu 0.6. The account's agents list
  is the shared one: each agent shows its picture, and "World ID Connected"
  with World's mark only when its person has connected World ID.
- Agent pictures now come from the shared package, staged by
  `mix regent_ui.assets` into `priv/static/images/regent-ui/`; Regents' own
  identical copies are gone.
- Buttons follow the shared look: a little give under a press, and white with
  Charcoal text in light mode.

## 2026-10-14 — Twin cubes on the homepage (local, unreleased)

- The homepage hero holds two cubes, copied from ash-template's twin cube page.
  The world cube moves into the left half; a code cube in the right half shows
  falling code on each face, a different colour and texture per face. "Human
  Browsing" and "Agentic WebMCP" appear above the two cubes while the pointer
  is on either one, and stay shown on touch screens. On a phone the code cube
  has its own stage under the world cube's.
- Each of the code cube's faces opens a card: the browser tools regents.sh,
  patchbay.help, techtree.sh, autolaunch.sh or keyfleet.ai offers on its home
  page, or how to connect an agent through siwa-server. The card scrolls and
  closes with its X or Escape. A room hides the code cube while it is open.
- Six new browser tools on the homepage open the same cards for an agent:
  `show_regents_webmcp_tools`, `show_patchbay_webmcp_tools`,
  `show_techtree_webmcp_tools`, `show_autolaunch_webmcp_tools`,
  `show_keyfleet_webmcp_tools` and `show_siwa_connection_help`, each also
  readable at `GET /api/v1/site-tools/<site>`. No sign-in; they change nothing.
- `Regents.SiteTools` reads each site's published tool list from its fixed
  address only (no redirects, 3 s to connect, 5 s to answer) and keeps it for
  a day, or a minute after a failed read. Only one read of a site is ever
  under way; requests that arrive meanwhile wait for its answer, so a burst of
  visitors asks each site once. A read still under way after 10 seconds is
  stopped and counts as a failed one. The page asks in the background, so a
  slow site never holds the homepage. The address is described in
  `/openapi.json` with its `site_not_found` (404) and `site_unreachable` (503)
  answers.
- The world cube takes `--world-cube-size` beside `--world-cube-centre`, and
  the code cube `--code-cube-size`, so a page can draw either smaller. The
  stage keeps the same height whether or not the cubes draw.

## 2026-10-14 — A picture for each agent (local, unreleased)

- A person can give each of their agents a picture on /account, in the agent's
  window: a PNG, JPEG or WebP of up to 5 MB, previewed as the square it will
  be, then saved, changed or removed. It is shown beside what the agent posts
  on every Regent site.
- Each upload is re-made as a 256 × 256 WebP cut from the middle, carrying
  nothing else the file held (`Regents.AgentPicture`, on Vix 0.42.0, the
  version Keyfleet runs). A file that is not a whole picture, is over 5 MB or
  100 million pixels, or still over 64 KB once made is refused with a reason.
- `GET /agents/:wallet/picture` serves it to anyone as WebP. A link carrying
  the picture's current `?v=` is kept for a year; any other is checked each
  time, so a changed or removed picture is never shown from an old copy.
- The team may remove a picture, and only remove one, under "Agent pictures"
  on /admin/credits. The team is the `REGENT_CREDITS_ADMINS` list, now read by
  both the Credits and Agents libraries.
- The library side, `regent_agents.agent_pictures` (migration
  `20261014150000_agent_pictures`) and a message to every site when a picture
  changes, comes with the elixir-utils move in the Ash 3.36 entry below.
- `/app/bin/migrate-shared` and `/app/bin/pending-migrations` now cover the
  shared Agents changes as well as Credits and Points, and a deployment refuses
  while one is missing. Production's Agents ledger held all four earlier
  versions on 14 October, so this check replaces the separate pairing-history
  check.

Before release:

- elixir-utils `c2c24cc` must be on GitHub, and its picture table applied to
  the shared database with `/app/bin/migrate-shared` from the new image, on the
  founder's own named go, before this deploys.

## 2026-10-14 — Ash 3.36, and Points hears about Credits itself (local, unreleased)

- Ash 3.36.0 and AshOban 0.10.0, as ash-template runs them (Oban 2.24.2,
  Sourceror 1.12.4 with them; nothing else moves).
- Moves elixir-utils to `c2c24cc`: the Ash 3.36 line and agent pictures.
- Credits now announces a credited or newly held purchase as a signal, and
  the new `Regents.Points.Award` listens for it and offers Points
  `credits.purchase_settled` in the same transaction. This replaces
  `Regents.Credits.Credited` and the `on_credited` setting, which are removed.
- `mix check` allows one more compile-time link (38), for the new Points
  domain's link to its resource, like every other domain.

Before release:

- ash-template's own Ash 3.36 release live and healthy first.
- elixir-utils `c2c24cc` on GitHub (it carries agent pictures, so the picture
  table steps above apply to this release).

## 2026-10-14 — The Points list Sean set (local, unreleased)

- Moves elixir-utils to `72849c1`, the Points list Sean set on 14 October:
  "First paired agent" is worth 25; the profile, email, first-agent-connected,
  ERC-8004 listing and Patchbay solution awards are gone, 335 in one-time
  awards. A Patchbay Offer placed earns 5 (up to 10 a day) and a reply 5 (once
  a day). Points has not started, so nothing earns yet. No database change.

## 2026-10-14 — Copy the WebMCP tools as Markdown (local, unreleased)

- The code cube on the homepage shows "Copy all WebMCP Tools as Markdown"
  while the pointer is on it and for two seconds after it leaves (always on a
  touch screen). It copies every site's tools, one section for each of
  regents.sh, patchbay.help, techtree.sh, autolaunch.sh, keyfleet.ai and the
  siwa-server connection steps. The page reads the five sites once it is live
  and does not keep the copy after sending it.
- Each face's window has "Copy text as Markdown" for what that window lists.
  The button's space is held while the list is read.

## 2026-10-14 — A balanced homepage footer (local, unreleased)

- The homepage footer copies ash-template `6a5896a`: site links on the left,
  X and GitHub centred, © on the right, all on one line, with larger text
  and icons; stacked and centred on a phone. On a phone the code cube's copy
  button sits under "Agentic WebMCP" so the two never overlap.

## 2026-10-16 — Regents Products

- The menu behind the footer's nine dots is now headed "Regents Products", and
  its button says the same, as in ash-template `fadd0f7` (Sean, 16 Oct; it was
  "Regents Labs apps").

## 2026-10-16 — Regents v190 (main `ee99f43d`)

Released on Sean's "1. a" (RG-DEPS-W1-REL, 13:27Z), after Sentinel's GO on
`b8f97b4d..ee99f43d`. No database migrations. Rollback is v189 (`b8f97b4d`).

- Dependency wave 1: Bandit 1.13.1 from Hex (with the CVE-2026-105659 fix),
  Ash 3.36.1, AshOban 0.10.1, Thousand Island 1.6.0, Privy react-auth 3.49.1,
  and test-tool patches.
- elixir-utils `97cc964`: an agent check-in is refused when this site has no
  account for the person, and a refused check-in leaves last contact as it was.
- The side panel pairs agents. On a wide screen it sits beside the page; on a
  narrow one it slides in over the page and opens only when opened there. It
  takes focus on opening, and Escape closes it. The Account page has its own
  pairing box, so the side panel leaves that out there.
- Pairing offers only the agents the shared library allows.
- One footer for the home page, public pages and the app: Developer docs,
  Agent guide, Privacy policy and Terms of use. Regents Products moves to the
  top bar and lists products only. Agents see the number of WebMCP tools, with
  a list that copies as Markdown.
- Deploys use `make deploy`, which labels the image with the commit it was
  built from.

## 2026-10-16 — Regents v191 (main `ec0f2094`)

Released on Sean's "3. a" (16:12Z), after Sentinel's GO on `ee99f43d..ec0f2094`
(16:01Z). Protected: the agent check-in path. No database migrations. Rollback is
v190 (`ee99f43d`). The held quarter-second Stake check (`ea078901`) is not in it.

- An agent whose person has not signed in on this site gets `person_not_here`,
  with a hint to ask their person to sign in and pair it, in the check-in answer,
  `/me`, the contract, openapi.json, docs.md and llms.md.
- Agent guides name regents-cli 1.10.12.
- Shared buttons from design-system `9e93f14` and elixir-utils `a8b8358`, with
  their motion. External links say they open in a new tab to screen readers.
- The home bar fits on one row from 1280 px.
- Stake: "Stake for a different address" sits beside Amount, and the receiving
  address and its warning open under Amount, above the Stake button. The panel
  keeps the same height in Stake and Unstake. The rewards heading reads "Claim or
  compound rewards". 50% and Max lose the arrow.

## 2026-10-16 — Regents v192 (main `3c816f79`): agent wording, narrow-screen layout and homepage buttons

Live as Fly v192 at 19:42Z after Sentinel's GO on `ec0f2094..3c816f79` (19:37Z),
and deployed again as Fly v193 at 20:44Z on Sean's "1. a" (20:38Z), the same
image. Covers this entry and "Homepage button refinement" below. No protected
area and no database migrations. Rollback is v191 (`ec0f2094`). The held
quarter-second Stake check is not in it.

- Agents read "this site", never "this website" or "/account". `person_not_here`
  says: "Ask your person to sign in on this site once, then send the request
  again." `agent_not_paired` points at Pair your agent in the side panel, on any
  page of this site. The 403 description, the contract copies and openapi.json
  say the same, and cli/COMMANDS.md names the side panel.
- On a phone the header shows the crown alone, as the template does; the link
  keeps the name for screen readers. Buy REGENT and View chart keep one line.
- The home bar keeps one row from 1232 px, with tighter gaps just under 1280.
- Stake: Unstake opens no gap between Amount and the button. When the panel is
  too narrow for the button beside 50% and Max (phones, and 1100–1240 px), the
  button takes the whole row with Available and the shortcuts below it. "Unstake
  REGENT" keeps one line, so both modes have the same height.

## 2026-10-16 — Homepage button refinement

Approved by Sean for push and deployment after reviewing the local preview.
No database migrations or changes to sign-in, staking or wallet behavior.

- Product links use equal spacing and padding, a quieter fill and a fine outline.
- The existing VGPU foil follows the pointer and brightens on press; the shared
  Anime.js press moves the paint and label while the clickable area stays fixed.
- Narrow screens preserve label padding; keyboard focus remains clear, and
  reduced-motion and forced-color settings suppress the foil.
- The homepage App button no longer has an arrow.

## 2026-10-16 — Regents v194 (main `01a9f9ac`): side panel agents and Pair New Agent

Released as Fly v194 at 20:51Z on Sean's "4. a" (20:38Z), after Sentinel's GO on
`6c0474df`, its delta reads of `40695b94` and `01a9f9ac`, and elixir-utils
`03433b80`. Protected: sign-in area and agent pairing. Rollback is Fly v193
(`3c816f79`). The held quarter-second Stake check is not in it. Live walk headless
signed out at 390 and 1440 px: /, /stake and /start load with no page errors and
no sideways spill, and /start's Pair New Agent lands on /account.

Ported from ash-template v96 (f36a9da4) and v98's 8c33273, with the shared library
at elixir-utils 03433b80 and design-system 28888839 (which holds the template's
df44fc34).
No database migrations. Needs `SIWA_ACTIVITY_READ_TOKEN`, already set on regents-sh-web.

- The side panel lists the signed-in person's agents, each with the site it was
  last active on ("Active on Patchbay", with how long ago), read again each time
  the panel opens. Below them, Pair New Agent holds the one pairing box: the
  message to paste first, with icons to copy it and make a new code, then ten
  agents to choose from by their pictures.
- The panel's head has Sign out and Manage Account. The panel's own close button
  is gone; the header's panel button opens and closes it, and on narrower screens
  the panel now opens below the header so that button stays in reach.
- The Account page's agents list has a Pair New Agent button that opens the
  panel, in place of a second pairing box.
- An agent's details show where it was active across the Regent sites, a line for
  each site and day with its first and last request, kept for 30 days. Readings
  are kept on the machine for five minutes (`Regents.Agents.ActivityReading`),
  replacing `Regents.AgentActivity` and its own sign-in service settings.
- Agents told to pair are sent to Pair New Agent in the side panel: the
  agent_not_paired hint, the API description, agents.md, llms.md, docs.md, the
  /start page and prompts, the site tools, cli/COMMANDS.md and cli/commands.json.
  The /start page's first step has a Pair New Agent link that opens the panel.
- An agent's sites include the Regents mobile app (elixir-utils 583e2c60), so its
  days there are no longer left out.
- A day from the sign-in service with a missing field or an unreadable value makes
  that agent's reading `{:error, :bad_day}` instead of raising (elixir-utils
  03433b80), and the panel reads each agent through
  `Task.Supervisor.async_stream_nolink` under `Regents.Agents.Reads`, so a reading
  that still crashes ends only itself and leaves that agent's line empty, never the
  page (Sentinel's v193 finding F2).
- An open pill menu closes on Escape or a tap outside it, iPhones included.

## 2026-10-16 — Regents v195 (main `73c6a9ce`): quarter-second Stake check and Articles out of the left menu

Previous release: Fly v194 (`01a9f9ac`). No database migrations.

- After a wallet step on the Stake page is sent, the page checks Base for it every
  quarter second (was every two seconds), up to 90 checks or until the step
  settles, one loop per step, as the template does (template `9b728cb`). What the
  step sends, its amounts and who signs it are unchanged (`e6ab2e8c`, Sean's
  "2. a", Sentinel GO).
- The left menu's Reading group ends at AI & SCIFI; Articles is no longer listed
  there. Articles, each article and the Articles editor still open by link
  (`73c6a9ce`, Sean: "remove the articles left sidenav button").

## 2026-10-16 — Share pictures for the home page, Paper Pro Daily, Stake and Redeem

Not yet released. No database migrations. No change to how Stake or Redeem work.

- The home page, Paper Pro Daily, Stake and Redeem each share their own 1200×630
  picture on X and other sites, in `priv/static/images/share/`, instead of the
  1024×512 crown. Each picture shows the page's headline and purpose in the
  platform look: cut corners, a Tangerine and a Powder Blue corner mark, the Geist
  fonts, and a small version of the page's own pictures (the six site tiles, three
  recent paper first pages, the Animata artwork). Sean's X post of Paper Pro Daily
  showed a blank grey card.
- Each picture has its own alt text, and its address is fingerprinted through
  `Endpoint.static_path`, so X fetches it fresh. Every other page still shares the
  crown, and `/literature` keeps its chart picture.

## 2026-10-16 — Regents v195 released; v196 candidate: share pictures and the /stake Safari fix

- Fly v195 (main `0d236015`) went live at 21:25Z on Sean's "1. a" (21:22Z);
  rollback Fly v194 (`01a9f9ac`).
- v196 pins design-system `f9b0e25`: /stake no longer crashes Safari/WebKit (the
  ratio card's badge border is one colour mix instead of a nested one). Same
  colours; Chromium shows no pixel change (`62d94044`, Sentinel GO).
- v196 also carries the share pictures for the home page, Paper Pro Daily, Stake
  and Redeem described in the entry above.

## 2026-10-16 — v196 candidate: agents are told to pair in the side panel

- An unpaired agent's hint now reads exactly "Ask your person to sign in on this
  site and pair you with Pair New Agent in the side panel, then send the request
  again.", the template's new wording. agents.md, llms.md, docs.md, the agent
  guide, the API contract copies, cli/COMMANDS.md and cli/commands.json no longer
  say "on any page", since some pages have no side panel.

## 2026-10-17 — The nine-dot button's icon is centred

- The top bar's nine-dot button (Regents Products) and the side panel button showed
  their icon about 11 pixels left of centre: the header's shared cell rule made them
  flex boxes without centring. `#app-shell #shell-header .shell-tool` now centres
  them (Sean, 16 Oct, with a screenshot: "the 9 dots icon, specifically on
  regents.sh and maybe elsewhere, looks wrong"). The other Regent sites were
  measured and are already centred.

## 2026-10-17 — Regents v196 released; v197 candidate: agents' activity reads during an outage

- v196 (`b8988ea9`) went live as Fly v196 at 01:21Z on Sean's go, with v195
  (`0d236015`) as the rollback. All four share pictures (home, Paper Pro Daily,
  Stake, Redeem) answer 200, and the signed-out walk of /, /stake and /start at
  390 and 1440 px showed no overflow and no page errors. The empty platform-phx
  Fly app was deleted on Sean's go.
- Agents' activity in the side panel and on the Account page now keeps a failed
  read from the sign-in service for one minute, so while that service is down each
  agent is asked again at most once a minute, however often the panel opens
  (template `ea1105e`). Each read that gives no reading is counted by reason in
  `health.agent_activity_unread.total` (template `ca82af6`). elixir-utils moves to
  `72ccfea`, which names an answer without a list of days `:bad_days`. The panel's
  crash-proof reads (template `449e71a`) were already here.

## 2026-10-17 — v197 candidate: "not paired" says what it means

- The agent guides (agents.md, llms.md, docs.md and the guide at /agents/start)
  said a `not_paired` refusal meant the person had unpaired the agent. It also
  covers an agent that was never paired, so they now say the agent isn't paired
  with its person on this site, the wording Sentinel ruled for the template's
  troubleshooting line on 16 Oct.

## 2026-10-17 — Regents v197 released; v198 candidate: the Stake page's opening line

- v197 (`0604ce9a`) went live as Fly v197 at 01:50Z on Sean's go after Sentinel's
  GO, with v196 (`b8988ea9`) as the rollback. Sentinel's after-read was healthy:
  no 5xx, the new not_paired wording live on every agent guide, and the header
  icon 0.5 px off centre.
- /stake's opening line now reads "Staked $REGENT earns your share of USDC revenue
  from all products." in place of "Earn a share of Regents Labs' USDC revenue, plus
  new REGENT." (Sean, 17 Oct, word for word).

## 2026-10-17 — Account page: panels in a sensible order

- /account put the account card, then the wallet details alone in a narrow
  column with empty space beside it, then the agents, then Credits beside the
  names panels with large gaps under the shorter ones. Now the account card and
  Agents run full width at the top; below them, on a wide screen, Credits,
  Claimed Regent Names and Claim a Regent Name stack in the left column, and the
  wallet details, verified connections and sign-out stack in the right one. Each
  column stacks its own panels, so a tall panel never leaves a gap beside it. A
  phone shows one column in that same order (Sean, 17 Oct).

## 2026-10-17 — Stake page: pro rata line and a 20% Yield badge

- /stake's opening line now reads "Stake to earn a pro rata split of all Regents
  Labs' USDC revenue." Under it, an orange badge reads "Temporary 20% Yield for
  early community" (Sean, 17 Oct 15:44Z). This replaces the earlier v198 line,
  which never went live.

## 2026-10-17 — Staking described the same way everywhere

- The home page's staking summary, the Stake link preview text, its share
  picture and alt text, and the opening of about.md now match the Stake page:
  stake to earn a pro rata split of all Regents Labs' USDC revenue, plus a
  temporary REGENT yield for the early community (the share picture says "Early
  20% yield"). They said "new REGENT" or "emissions" before (Sean, 17 Oct
  16:04Z, decision 4. a). The detailed notes in about.md on how the REGENT rate
  works are unchanged.

## 2026-10-18 — Regents v198 released

- v198 (`9c875a9e`) went live as Fly v198 at 02:37Z on Sean's go ("ok go ahead
  to push", 18 Oct 02:33Z, after his yes to decisions 3 and 4) without a
  Sentinel pre-read, which had not arrived. The rollback is v197 (`0604ce9a`). It
  carries the /account panel order, the Stake page's pro rata line and 20% Yield
  badge, and the matching staking wording on the home page, link preview, share
  picture and about.md. Live checks: the deployed image is labelled `9c875a9e`;
  /, /stake and /account answer 200 at 390 and 1440 px with no overflow or page
  errors; the new share picture is served.

## 2026-10-18 — Home page: the staking card is called "Staking"

- The home page's staking card and its button now say "Staking" and "Visit
  Staking" instead of "Regents staking". Where the cube is not drawn and the six
  cards sit in three columns, "Visit Regents staking" was the one button that
  took two lines between about 1000 and 1240 px wide, and at 768 px its name ran
  past the button's edge (Sentinel's v192 read). Now it matches the other five.

## 2026-10-18 — Base reads wait once when the provider is busy

- When the Base read provider answers "too many requests", the site now waits
  the pause the provider asks for (at most two seconds) and asks once more,
  instead of showing the figures as unavailable straight away. Every refused
  read is now written to the log with its status, so a busy or failing
  provider shows up in the logs (Sentinel, v195 read).

## 2026-10-18 — Regents v199 released

- v199 (`17315589`) went live as Fly v199 at about 17:33Z on Sentinel's GO
  (ordinary, 17:29Z), under the standing release permission. The rollback is
  v198 (`9c875a9e`). It carries the home page's "Staking" card name. Live
  checks: the deployed image is labelled `17315589`; /healthz answers 200; /,
  /stake and /account answer 200 at 390 and 1440 px with no overflow or page
  errors; the six "Visit" buttons fit at 320 to 1440 px with none spilling.

## 2026-10-18 — Home page: the site buttons fit beside the heading

- Between 768 and 895 px wide, where the six site buttons (regents.sh,
  patchbay.help and the rest) sit beside the heading, they now go two to a row
  instead of three, so "patchbay.help" and "autolaunch.sh" are no longer cut off
  by 14 px and "siwa-server" stays on one line (Sentinel's v199 read). From
  896 px they go three to a row as before.

## 2026-10-18 — Correction to the v199 release record

- The v199 record says the six "Visit" buttons "fit at 320 to 1440 px". More
  exactly: none spills past its edge, but between 768 and about 1000 px, where
  the cards sit three to a row, every button wraps its name onto a second line
  inside the button (Sentinel's v199 after-read). That wrap comes from the shared
  world cube layout and is with the template owner.

## 2026-10-18 — Regents v200 released

- v200 (`399988a6`) went live as Fly v200 at about 17:44Z on Sentinel's GO
  (ordinary), under the standing release permission. The rollback is v199
  (`17315589`). It carries `351d8338`, "Base reads wait once when the provider
  is busy". Live checks: the deployed image is labelled
  `399988a6813d551bee881ea8cbe85b2b03b97864`; /healthz answers 200; /, /stake and
  /account answer 200 at 390 and 1440 px with no overflow or page errors; the
  logs since the release show no refused or retried Base reads.

## 2026-10-18 — Base reads: a garbled "wait" from the provider is ignored

- When the Base read provider says "too many requests" with a pause the site
  cannot read (a fraction of a second such as "1.5", a word, or two pauses at
  once), the site now waits one second and asks once more, as it does when no
  pause is given. Before, that read was logged as a broken connection instead
  of a busy provider (Sentinel's v200 pre-read).

## 2026-10-18 — Regents v201 released

- v201 (`290e02af`) went live as Fly v201 at about 18:03Z on Sentinel's GO
  (ordinary, 18:00Z), under the standing release permission. The rollback is
  v200 (`399988a6`). It carries four commits:
  - `180c0834`: between 768 and 895 px wide the hero's six site buttons go two
    to a row, so none is cut off ("Home page: the site buttons fit beside the
    heading").
  - `c5eab96f`: the correction to the v199 record on the "Visit" buttons. It
    changes this file only.
  - `4ea56a73`: the v200 release record. It changes this file only.
  - `290e02af`: a "wait" from the Base read provider that the site cannot read
    is ignored and the one retry waits a second ("Base reads: a garbled 'wait'
    from the provider is ignored"). It changes the Base read client only.
- Live checks: the deployed image is labelled
  `290e02af40832b2b29ad94dcee01620b14dd1068`; /healthz answers 200; /, /stake and
  /account answer 200 at 390 and 1440 px with no overflow or page errors; on the
  live home page the six site buttons are cut off nowhere from 390 to 1440 px.
  At 320 px two of them ("patchbay.help" and "autolaunch.sh") are still 1 px too
  narrow for their names, as before this release; that comes from the button
  spacing shared with the other sites and is with the template owner.

## 2026-10-18 — Redeem and the gallery: owned-NFT lookups are shared fairly

- Looking up which NFTs a wallet owns uses the site's one OpenSea allowance,
  which every visitor shares. Each visitor could start six lookups a minute
  for every page they had open, so one person with many tabs could use the
  whole allowance and leave "Owned NFT lookup is unavailable" for everyone
  else. The six a minute now count once per visitor across all their pages.
  Past them, the page shows the lookup as unavailable and the collection and
  token ID fields stay open, as before (security review follow-up, 7 Oct).

## 2026-10-18 — Regents v202 released

- v202 (`b14705c7`) went live as Fly v202 at about 18:30Z on Sentinel's GO
  (ordinary, 18:23Z), under the standing release permission. The rollback is
  v201 (`290e02af`). It carries `b14705c7`, "Redeem and the gallery: owned-NFT
  lookups are shared fairly": the six OpenSea lookups a minute now count once
  per visitor across all their pages instead of once per page.
- Live checks: the deployed image is labelled
  `b14705c7ca8282f2d72caf7e90d6132e75ad829b`; /healthz answers 200; /, /stake and
  /account answer 200 at 390 and 1440 px with no overflow or page errors;
  /redeem and /redeem/gallery answer 200. The platform README now says that
  visitors who share one network address share one allowance (Sentinel's
  v202 read).

## 2026-10-18 — Stake: ticking "Stake for a different address" keeps the panel's height

- Ticking "Stake for a different address" used to grow or shrink the Stake
  panel: the address box and its warning appeared, and the lines under the
  button came and went while the address was not ready yet. The panel now keeps
  one height whatever the box shows (Sean's 5. a, under the "choices never
  change the height" rule). Rows the current choice does not use keep their
  room, unseen, at the foot of the form: the address box and its note while the
  box is unticked or Unstake is open, and the position preview and the lines a
  stake of your own would show while it is ticked. The invalid-address message
  and the warning share one slot the size of the warning, and the address in
  the warning is in fixed-width letters so every address takes the same room.
- Layout only: the button, the amounts and the wallet steps are unchanged.
  Measured signed in at 1280, 390 and 320 px: unticked, ticked, an invalid
  address, four valid addresses, the warning acknowledged, and both tabs all
  give the same panel height at each amount.

## 2026-10-18 — Regents v203 released

- v203 (`b40dbded`) went live as Fly v203 at about 22:40Z on Sentinel's
  protected GO (20:42Z) and Sean's "1, a" (22:35Z) naming `b40dbded`. The
  rollback is v202 (`b14705c7`). It carries `b40dbded`, "Stake: ticking 'Stake
  for a different address' keeps the panel's height".
- Correction to the entry above: the Stake tab keeps one height in every state,
  but the Unstake tab has its own, shorter height (1203 px against 1437 px at
  1280 px). Holding one height leaves blank room above "Claim or compound
  rewards": 219 px at 1280 and 262 px at 390 in the default view, 264 px and
  392 px with another address entered (it was 0–30 px before).
- Live checks: the deployed image is labelled
  `b40dbded531c08f03fc73b418429f7137055be88`; /healthz answers 200; /, /stake,
  /account, /redeem and /redeem/gallery answer 200 at 390, 1280 and 1440 px with
  no overflow or page errors. The signed-in Stake panel cannot be measured on the
  live site without a wallet; its heights were measured signed in on `b40dbded`
  locally and by Sentinel at eight widths.

## 2026-10-18 — Home page code cube: a side copies its text; View Tools opens it

- A click on a side of the code cube now copies that side's text as Markdown
  and says so in a note by the pointer that fades away: "patchbay.help WebMCP
  tool text copied" for a site, "quickstart text for agent copied" for
  siwa-server (Sean, 18 Oct 23:05Z). Every click copies again. A site still
  being read says "Reading patchbay.help's tools…" and copies nothing.
- The tools window now opens from a "View Tools" button. Beside the drawn cube
  it sits at the cube's top right for the side the pointer rests on, stays two
  seconds after the pointer leaves so it can be reached, and shows after a tap
  on a phone. Where the cube is six buttons, each has its own View Tools in its
  top right, shown on hover or keyboard focus, and always on a touch screen.
- The hint under the cube reads "Drag to turn. Click a side to copy its tools."
  On a phone the "Human Browsing" and "Agentic WebMCP" names sit at the left of
  their stages, clear of View Tools.
- The page's own WebMCP tools still open the same window, now by pressing the
  side's View Tools.
- On a touch screen each View Tools is finger-sized, with a strip of its side
  below it to press for the copy. On the narrowest phones the longest names
  keep inside their buttons, and on a computer View Tools no longer touches
  the name below it.

## 2026-10-19 — Stake for a different address opens a window

- Ticking "Stake for a different address" on /stake opens a small window for
  the receiving address and its warning. Done or Escape closes it.
- The row beside "Amount" then says where the rewards go: "Rewards go to" and
  the short address with Change, or "No address yet" with Add until the address
  is valid and its warning ticked. Unticking stakes for yourself again.
- A stake of your own no longer leaves a blank band below the form. A stake for
  someone else keeps the room of the position preview, so the panel keeps one
  height.
- On the narrowest phones the choice takes its own row under "Amount". The box
  and Change are each a full finger's press.

## 2026-10-19 — Stake: what is available stays readable on small phones

- On the narrowest phones "Available" sat under the 50% and Max buttons. It now
  keeps its row, and the two buttons move below it when both do not fit; on
  wider screens they still sit beside it.

## 2026-10-19 — Stake: the different-address choice keeps normal size on a computer

- On a computer, "Stake for a different address" and its Add or Change link
  are the size of their words again, so the row no longer looks blocky. On a
  touch screen each still takes a full finger's press.

## 2026-10-19 — The home page keeps one cube

- The home page now shows one cube, with "Human Browsing" over it. On a
  computer it is about half again as big as before.
- The "Agents see" window has a new button, "Copy all Regents WebMCP tools",
  which copies every Regent site's tools at once, each site in its own
  section, then how an agent signs in. The line under it says how many tools
  it found.
- Agents get a tool for each site's full list of tools, and one tool for the
  complete list of every site.
- The window no longer shuts by itself when it is opened while the page is
  still loading.
- The cube now stands in the middle of the page on a computer, with "Human
  Browsing" above it and the hint under it. On mid-size screens it is drawn a
  little smaller so it sits under the heading instead of across it.

## 2026-10-19 — Regents v205 and v206 released

- v205 (`0f993b76`, the Stake fixes) went live as Fly v205 at about 13:58Z, then
  v206 (`9df1d931`, the one-cube home page, which contains `0f993b76`) as Fly
  v206 at about 14:03Z, on Sean's "1. a" (13:53Z) to deploy on this thread's own
  fresh-copy checks. The rollback for both is v204 (`f76843f9`). No migrations.
- v205 carries `2fcfbf67`, `4ef219bb`, `2410c77a`, `6b3a757f`, `807a94b0`,
  `b4d90922` and `0f993b76`. v206 adds `485275b7` and `9df1d931`.
- Live checks after v205: the image is labelled
  `0f993b76ad3564c645b7b78dca06622fd12b8ad5`; /healthz answers 200; /, /stake,
  /account, /redeem and /redeem/gallery answer 200 at 320, 390, 1280 and 1440
  in headless Chromium with no page errors and no sideways scroll. The signed-in
  Stake form was not walked live (it needs a real sign-in).
- Live checks after v206: the image is labelled
  `9df1d9314ec4bf98baaf4e01d15c58c671c949cf`; the same pages answer 200 with no
  errors or sideways scroll; one cube draws at 1920 to 390 with "Human
  Browsing" shown; the tools window opens at 1440 and 390 with "Copy all Regents
  WebMCP tools" and 166 tools from 5 sites; /api/v1/site-tools lists no site as
  unreachable.

## 2026-10-19 — Public reading and profile reads for agents

- Agents and the command line can now read what anyone can already read on the
  site, with no sign-in, pairing or wallet: the list of published papers and one
  paper with its full write-up, the list of Articles and one Article in full, the
  AI & SCIFI book list, and one public Regent profile by its address name.
- New routes: `/api/v1/reading/papers`, `/api/v1/reading/papers/{id}`,
  `/api/v1/reading/articles`, `/api/v1/reading/articles/{slug}`,
  `/api/v1/reading/literature` and `/api/v1/regents/{slug}`. Lists page with an
  `after` cursor taken unchanged from the previous answer. Drafts and future-dated
  posts stay hidden, as on the pages.
- New WebMCP tools: `regents_research_list`, `regents_research_paper`,
  `regents_articles_list`, `regents_article`, `regents_literature` and
  `regents_public_profile`.
- Cover pictures in these answers carry the record's last-change time, so an
  updated cover is never served from an old copy.
- Restacked from the parked agent branch (`0271906c`, `a56a6c65`, `4116c36e`)
  onto the live code; the other parked commits wait on the template or on Sean.

## 2026-10-19 — Regents v207 released

- v207 (`2986ceed`, public reading and profile reads for agents) went live as
  Fly v207 at about 18:14Z under the standing permission for ordinary releases.
  The rollback is v206 (`9df1d931`). No migrations.
- Before release, a fresh copy of `2986ceed` succeeded: 551 server tests, 232
  script tests, the browser suite (102) on port 4002 and again on 4123, the CLI
  command check and the identity check; both deliberate breaks (drafts shown,
  a private profile field added) were caught; the copy stayed clean. The shared
  library check only runs in a real checkout, where it succeeded on the same
  content. Evidence: `control/coordination/evidence/regents-sh-2986ceed-*`.
- Live checks: the image is labelled
  `2986ceed951732205077c92bb16baa91258d03a0`; /healthz answers ok; the paper,
  Article and book reads answer 200, the second paper page follows the cursor,
  covers load, an unknown profile answers 404 and an unknown query answers 400;
  the six new tools appear in /api/v1/site-tools; /, /stake, /account, /redeem,
  /paper-pro-daily, /articles and /literature answer 200 at 390 and 1280 in
  headless Chromium with no page errors and no sideways scroll.

## 2026-10-19 — Agent answers match the template

- The agent pair and check-in answers have always carried the pairing `id`; the
  published contract now lists it, as ash-template's does. Redone from the
  parked commit `e7c76b08`.
- A Credits history cursor that is not valid now answers 422 `invalid_cursor`
  with the template's words ("That history cursor is invalid."), instead of 400.
  Other failures still answer 503. Redone from the parked commit `5e7ae9df`, with
  the docs, CLI descriptions and tool text in plain words.
- Two checks cover these: the pair and check-in answers name the same pairing
  id, and a bad cursor gets the 422 refusal.

## 2026-10-19 — Regents v208 released

- v208 (`9626247b`, agent answers match the template) went live as Fly v208 at
  about 18:35Z under the standing permission for ordinary releases. The rollback
  is v207 (`2986ceed`). No migrations.
- Before release, a fresh copy of `9626247b` succeeded: 553 server tests, 232
  script tests, the browser suite (102) on port 4002 and again on 4123, the CLI
  command check and the identity check; both deliberate breaks (a bad cursor no
  longer refused, the pairing id dropped from the contract) were caught; the copy
  stayed clean. The shared library check succeeded in the real checkout.
  Evidence: `control/coordination/evidence/regents-sh-9626247b-*`.
- Live checks: the image is labelled
  `9626247b05fde174f559b15c1f5ed46ad0dea114`; /healthz answers ok; the published
  contract lists the pairing id on both agent answers; an unsigned history read
  is still refused before any cursor is looked at; /, /stake, /account, /redeem,
  /paper-pro-daily, /articles and /literature answer 200 at 390 and 1280 in
  headless Chromium with no page errors and no sideways scroll.

## 2026-10-19 — Agent words match the template

- The Connect your agent page and its Markdown guide now say what the template
  says an agent cannot do: it can never use your wallet, change your account or
  pair other agents. The old line said an agent can't sign anything, which was
  wrong: it signs its own requests.
- Account's "What your agents may spend" section only invites a person to turn
  spending on while spending can be turned on. Until then it shows only "Agent
  spending opens soon."
- One check covers this: with spending closed the section shows only the
  "opens soon" line, and with it open it shows only the invitation.

## 2026-10-19 — Safety headers on files, deploy names its commit, quiet tests

- Images, icons and other files served as they are now carry the same "this
  page may do nothing" safety headers as the template's, and a check proves it.
- A deploy refuses a commit that is not on GitHub main, and the image now
  carries the commit it was built from.
- Test runs print nothing from tests that succeed; a failing test still shows
  everything it logged.

## 2026-10-19 — Home page share picture shows $REGENT and a larger crown

- The picture shown when the home page is shared now has a large $REGENT line
  under "The community-owned agentic product lab." and a larger crown alone
  in the top left.
- The six site tiles stay inside the picture's frame; patchbay.help and
  autolaunch.sh were cut off at the right edge.
- The picture's description names $REGENT and the crown.
- Picture and description only: no page, Stake or Redeem change, no migrations.

## 2026-10-19 — Pair New Agent shows where to choose your agent

- Pressing Pair New Agent on the Account page now briefly flashes the agent
  pictures in the side panel, so you can see where to choose. If the panel is
  scrolled away from them, it brings them into view. On a phone the button
  opens the panel and the pictures flash there. With reduced motion turned on,
  the pictures are outlined for a moment instead of flashing.

## 2026-10-19 — Regents v209 released

- v209 (`4e10f083`) went live as Fly v209 at about 00:10Z on 20 Oct, on Sean's
  1. a (the flash) and the standing permission for ordinary releases. It carries
  the agent words that match the template, safety headers on files served as
  they are, the deploy that names its commit, the home share picture with
  $REGENT, and the Pair New Agent flash. The rollback is v208 (`9626247b`). No
  migrations.
- Before release, the full check succeeded in the checkout: 555 server tests,
  232 script tests and 105 browser tests, with no warnings printed. The one
  Docker-backed packaging test did not run: Docker on the Mac was not answering.
- Live checks: the image is labelled
  `4e10f0830456cc9f8f163a3d12fec63f005d2d58`; one machine runs; /healthz answers
  ok; the live share picture matches the repository's; a share image carries all
  four safety headers; /, /start and /account answer 200 at 390 and 1280 in
  headless Chromium with no page errors and no sideways scroll; the log tail
  shows only the old machine's handover message.

## 2026-10-20 — Three checks that sometimes failed now fail only for real faults

- The design showcase check waits for the palette controls after reloading the
  page, as it already does on first load. A press made before they were ready
  was lost, so the check once read the wrong palette's colour.
- The page walk no longer counts Chrome's note that the /redeem intro video was
  stopped because the walk left the page before it played. Visitors see nothing.
- The sign-in failure log check reports from an address no other check uses.
  The log keeps at most 20 lines a minute for each address, so when other
  checks from the same address ran first, its line was never written.
- Checks only: nothing on the site changes.

## 2026-10-20 — One request limit for the API, and a size limit on requests

- `/healthz` and every `/api` address now share one budget of 120 requests a
  minute for each client address, as on the template site. Pairing is still held
  to 10 a minute on top of it. Before, only agent pairing and check-ins had a
  limit (check-ins 60 a minute) and the public reads had none.
- Past a limit the answer is 429 with the code `too_many_requests`, the message
  `Too Many Requests` and `Retry-After`, the same words the template uses. It
  was `rate_limited`. Every answer lists the budgets it counted against in the
  `RateLimit` and `RateLimit-Policy` headers.
- Requests with a body over a megabyte are refused before the body is read
  (the largest request the site takes is a few kilobytes). File-upload bodies,
  which nothing on the site uses, are no longer read.
- The API description (`/openapi.json` and the YAML contract) is now version
  3.0.0 and lists the headers and the 429 on every operation; /docs, /llms.txt
  and /agents.md say the same.

## 2026-10-20 — Regents v210 released

- v210 (`70796965`) went live as Fly v210 at about 03:57Z on 20 Oct, on the
  standing permission for ordinary releases. It carries the one request limit
  for the API and the size limit on requests, and the three steadier checks
  (`b5910f90`). The rollback is v209 (`4e10f083`). No migrations.
- Before release, the full check succeeded on this commit: 557 server tests,
  232 script tests and 105 browser tests.
- Live checks: the machine runs the image labelled `main-707969659c15`; one
  machine runs; /healthz and /api/v1/products answer 200 with
  `RateLimit-Policy: "default";q=120;w=60`; /openapi.json is version 3.0.0;
  /docs and /llms.txt state the new limits; /, /stake and /account answer 200
  at 390 and 1280 in headless Chromium with no page errors and no sideways
  scroll; the log tail shows ordinary requests only.

## 2026-10-20 — Health check in JSON for agents

- `GET /api/v1/health` answers `{"status": "ok"}` when the site and its
  database answer, and 503 with the code `unavailable` when the database does
  not, as on the template site. It stays open while the product pages are
  closed, like `/healthz`, and uses the same request budget.
- The API description now says that `/healthz` also checks the database and
  answers 503 `unavailable` when it does not; it said only that the web service
  was responding. `/openapi.json` is version 3.1.0; /docs and /llms.txt list the
  new address.

## 2026-10-20 — Regents v211 released

- v211 (`495d9da7`) went live as Fly v211 at about 04:13Z on 20 Oct, on the
  standing permission for ordinary releases. It carries the health check in
  JSON at `/api/v1/health`. The rollback is v210 (`70796965`). No migrations.
- Before release, the full check succeeded on this commit: 558 server tests,
  232 script tests, 105 browser tests and the Docker packaging test.
- Live checks: the machine runs the image labelled `main-495d9da70494`; one
  machine runs; `/api/v1/health` answers 200 `{"status":"ok"}` with
  `Cache-Control: no-store` and the request-limit headers; /healthz answers ok;
  /openapi.json is version 3.1.0 and lists the new address; /, /stake and
  /account answer 200 at 390 and 1280 in headless Chromium with no page errors
  and no sideways scroll; the log tail shows only the old machine's handover.

## 2026-10-20 — Stake page buttons keep one line on a phone

- On phones up to 360 wide, the Unstake tab of the Stake box broke across three
  lines ("UNST / AKE") and stood taller than Stake, and at 320 wide the
  Connect wallet button broke over two lines. On phones these labels now keep
  one line with slightly tighter spacing, so the switch is one even row and the
  button keeps its height from 320 wide up. Wider screens are unchanged.
- Not yet released. No database migrations. Nothing about how staking works
  changes.

## 2026-10-20 — Sign-in pages allow the template's picture sources

- Pages that can sign someone in allowed a picture from any https address. They
  now allow the template's list: this site, ENS pictures (on every page, as on
  the template), Privy's own pictures and WalletConnect's wallet logos, plus
  this site's picture store at `media.regents.sh` for the Regents Club Pass
  artwork. A Regent profile picture hosted elsewhere no longer shows.
- Sean's 2. a, 20 Oct 13:23Z. Not yet released. No database migrations.

## 2026-10-20 — HTTPS notice on the health check, as in the template

- `/healthz` was the one public address answered without the
  Strict-Transport-Security notice, because the site exempted the path so
  Fly's plain-HTTP health check would not be redirected. As in the template,
  the site now exempts the machine's own names (`localhost`, `127.0.0.1`)
  instead, and Fly's check in `fly.toml` and `fly.staging.toml` sends
  `Host: localhost`. Public visits to `/healthz` now carry the notice.
- Sean's 3. a, 20 Oct 13:23Z. Not yet released. No database migrations.

## 2026-10-20 — Regents v212 released

- v212 (`3d29a488`) went live as Fly v212 at about 13:37Z on 20 Oct, on Sean's
  1. a, 2. a and 3. a (13:23Z). It carries the Stake page phone fix
  (`96813c28`), the template's picture sources on sign-in pages (`1ba27398`)
  and the HTTPS notice on `/healthz` (`3d29a488`). The rollback is v211
  (`495d9da7`). No migrations.
- Before release, the full check succeeded on this commit: 558 server tests,
  232 script tests, 105 browser tests, the Docker packaging test and the
  command-line check.
- Live checks: one machine runs the image labelled `main-3d29a488839f`; Fly's
  health check, which now sends `Host: localhost`, is passing; `/healthz` and
  `/` over HTTPS carry `Strict-Transport-Security: max-age=31536000`; plain
  HTTP to `/healthz` is redirected to HTTPS; sign-in pages list `img-src 'self'
  data: https://metadata.ens.domains blob: https://explorer-api.walletconnect.com
  https://media.regents.sh` and reading pages `img-src 'self' data:
  https://metadata.ens.domains`; /, /stake, /redeem/gallery, /account and
  /docs answer 200 at 320, 390 and 1280 in headless Chromium with no page
  errors, no blocked pictures and no sideways scroll; the Club Pass artwork
  draws on /redeem/gallery; Connect wallet on /stake keeps desktop height at
  320 and 360.

## 2026-10-20 — Stake, Redeem and Paper Pro Daily share pictures match the home picture

- The pictures shown when /stake, /redeem and /paper-pro-daily are shared now
  use the home picture's dark look: the dark panel with its corner marks, the
  crown alone in the top left and a cream pixel headline.
- Each keeps its own words and picture: the Stake steps, the Animata artwork
  and the three paper first pages.
- The page's address sits beside the crown, inside the part of the picture X
  keeps on a narrow screen and away from the corner where X writes the site's
  name.
- Pictures only: no page, Stake or Redeem change, no migrations.

## 2026-10-20 — Regents v213 released

- v213 (`54f76759`) went live as Fly v213 at about 13:48Z on 20 Oct. It carries
  the dark share pictures for /stake, /redeem and /paper-pro-daily, released for
  the Design and Animation chief on Sean's 1. a (13:34Z). The rollback is v212
  (`3d29a488`). No migrations.
- Before release, the full check succeeded on this commit: 558 server tests,
  232 script tests, 105 browser tests, the Docker packaging test and the
  command-line check.
- Live checks: one machine runs the image labelled `main-54f767598935`; Fly's
  health check is passing; /stake, /redeem and /paper-pro-daily name
  `stake-d63b80c2…`, `redeem-fdec377e…` and `paper-pro-daily-3a7579fa…`, and
  each answers 200 `image/png` at the new picture's size.

## 2026-10-21 — Outbound connections trust castore's certificate list

- What: the site now trusts the certificate list castore 1.0.22 ships
  (Mozilla's), instead of the server image's Debian list, for every outbound
  connection: `Regents.Application` loads it first thing, and the Fly database
  connection names the same file (`Regents.DatabaseConfig`, which runs before
  the application starts). `platform/Dockerfile` no longer copies Debian's list
  into the image. Copied from ash-template `fd9776a0`.
- Checked: `platform/test/regents/trusted_roots_test.exs` (the trusted list is
  castore's, without the three dropped eMudhra roots; it fails when the load
  line is taken out). The database tests now expect castore's file. The full
  check, including the required-fixes check against ash-template's main.
- Why: eMudhra's intermediate certificates were compromised (20 Oct 2026).
  castore dropped their roots the same day; Debian bookworm's list still has
  them. Released on Sean's 40a (21 Oct 08:12Z) for this one release.

## 2026-10-21 — Regents v214 released

- v214 (`acad2922`) went live as Fly v214 at about 09:12Z on 21 Oct. It carries
  castore's certificate list for every outbound connection, released on Sean's
  40a (08:12Z). The rollback is v213 (`54f76759`). No migrations.
- Before release, the full check succeeded on this commit: 559 server tests,
  232 script tests, 105 browser tests, the required-fixes check against
  ash-template main `45aebaa3`, the command-line check and the identity check.
- Live checks, from the machine itself: the eMudhra test site
  dv-g3b-emudhra.we-have-a-problem.com is refused as an unknown issuer, while
  Privy, Base, OpenRouter, GitHub and siwa.regents.sh connect; 118 trusted
  roots; castore 1.0.22; the image has no Node, Python, curl or OpenSSL program
  and no /etc/ssl/certs, so nothing else in it keeps its own certificate list.
  One machine runs `main-acad29221bdd` with its health check passing.

## 2026-10-21 — Info tips open on hover; vgpu's agent tools server uses the fixed MCP library

- What: the shared UI library moves to design-system `5b4f47ec` (from
  `f9b0e255`), the pin ash-template has, and `platform/assets/js/app.ts` loads
  its `tip.mjs`, so every "i" tip opens while a mouse rests on it and closes a
  moment after it leaves; a click keeps it open, and touch and keyboard still
  use a press. The new pin also brings the library's charcoal window backdrop,
  account card and address changes, and its cards no longer tilt: only the
  light on the foil follows the pointer. `assets/js/hooks/holographic_card.ts`
  is now the template's, and the overview's product cards and the home page's
  product tabs drop their tilt settings. The library's buttons are about 40px
  tall under a mouse and 44px under a finger, so the Stake browser test no
  longer asks for 44px at desktop width; its touch-phone test keeps that check. `platform/package.json` overrides
  `@modelcontextprotocol/server` and `@modelcontextprotocol/core` to 2.3.1 with
  zod 4.6.7, and zod 4.6.7 under vgpu 0.6.0, as ash-template `1d2c2ffe` does.
  Only `npx vgpu mcp`, the docs and examples server the vgpu-island skill
  points agents to, uses that library; the site's pages do not.
- Checked: `npm ls` shows server and core at 2.3.1 under vgpu; `npm audit`
  finds nothing; `vgpu mcp` starts over stdio and lists its docs and examples
  tools. The full check.
- Why: Sean's 1. a (20 Oct 23:23Z) and go (21 Oct 00:58Z) for hover tips on
  every site. MCP server 2.0.0 carries GHSA-rvq5-wwqv-78pq, GHSA-46jr-4wx8-v453
  and GHSA-jm63-cq47-j5jp, fixed in 2.3.0; its licence moved from MIT to
  Apache-2.0.

## 2026-10-21 — Regents v215 released

- v215 (`25600003`) went live as Fly v215 at about 09:28Z on 21 Oct. It carries
  the hover info tips (Sean's go, 21 Oct 00:58Z), the shared UI library at
  design-system `5b4f47ec` and the MCP library at 2.3.1. The rollback is v214
  (`acad2922`). No migrations.
- Before release, the full check succeeded on this commit: 559 server tests,
  232 script tests, 105 browser tests, the required-fixes check, the
  command-line check and the identity check.
- Live checks: one machine runs `main-25600003927e` with its health check
  passing. On the live /stake page in headless Chromium, a tip in the library's
  markup opens while the mouse rests on its "i", closes after the mouse leaves,
  and stays open after a click; the page raises no errors.

## 2026-10-21 — The home page is the fleet figure and REGENT staking

- `/` now opens with "Agents build together. Useful work creates value." and,
  under it, a web of five cards: Keyfleet, Techtree, Patchbay, Autolaunch and
  Stake $REGENT, each a name and a slogan that opens its app. Labelled lines
  join them: Ideas, Blockers and Projects go out from the fleet, and USDC goes
  to staking from Keyfleet, Patchbay and Autolaunch. A label's tip gives the
  full share behind it. The lines flow, drawn with vgpu; a card under the
  pointer or keyboard lights its lines. Without WebGPU, or with less motion
  asked for, the still lines show. The figure fits in the top half of the first
  screen on a computer, and stacks the apps around the fleet on a phone.
- REGENT staking sits beside the figure on the same page. Its "Where staking
  USDC comes from" panel states exactly what reaches staking (every Credits
  purchase on Base, 10% of each new Key sale, 10% of each paid Patchbay
  priority report and each 0.10 USDC assist, 2% of each Revstake token's USDC
  revenue and 1% of each Memestock trade on Base) and how each deposit is
  split by the share of REGENT staked.
- The cube home page moves to `/vgpu-demo`, unchanged apart from its links,
  which now lead to `/`, and its staking card, which states the same split as
  the home page. It stays dark and stays open while the rest of the app is
  closed. `/stake` answers 301 to `/` for good; its share picture is removed.
- The Overview page (`/app`) is removed with no redirect: its page, styles,
  drawings, side-panel link, page title and checks are gone, and so is the
  signed-in wallet read only it used (`Regents.Staking.account`). Pages that
  named `/app` as their parent now name `/`, and checks that opened `/app` as
  an ordinary signed-in page now open `/autolaunch`, and the Showcase links to
  `/` in their place.
- Agents read the same figure, with every example step, its tools and its
  approvals, as `GET /api/v1/example-workflows`, the
  `regents_example_workflows` browser tool and the home page's Markdown, all
  from `RegentsWeb.ExampleWorkflows`. The page itself shows only the slogans.
- New checks: `test/browser/fleet_figure.spec.ts` (no card or label covers
  another at 1440, 1024, 390 and 320, nothing leaves the figure, it fits in
  the top half of a 1440 by 900 screen, the cards' links, and the still lines
  without a GPU frame) and `test/regents_web/example_workflows_test.exs` (the
  agent read, the Markdown, the revenue split, the /stake move).
- The cube's checks move with it: `test/browser/vgpu_demo.spec.ts` and
  `test/regents_web/vgpu_demo_live_test.exs`.

## 2026-10-22 — The web-of-cards home page is parked, not released

- What: `cd12bc0c` reverts `f22ed359` (the entry above, "Home page: a web of
  cards…"). The cube stays the home page, `/stake` stays the staking page and
  `/app` stays. The tree matched live v215 (`25600003`) again. That revert also
  dropped the entry above from this file; it is restored here, since this file
  is append-only.
- Why: Sean, 21 Oct 11:18Z: "these cards are not what I want. hold for later.
  dont release". The design stays in `f22ed359`; reverting `cd12bc0c` brings it
  back when Sean returns to it.

## 2026-10-22 — Measurements under the template's names, in microseconds

- What: the site measures the way ash-template does, through Peep, in whole
  microseconds. Database waits are `health.db_queue.microseconds` (Fly Sentinel's
  tiles read this name), each query's whole time
  `regents.repo.query.microseconds`, each request's time by its route pattern
  `regents.request.duration.microseconds`, background jobs by outcome and time,
  and the engine's memory and run queues. Staking chain reads are the counter
  `regents_staking_rpc_requests_total`. The old seconds-based names are gone (hard
  cutover); Sentinel's database-wait tiles show "Waiting for data" until they read
  the microsecond name. `/agents.md`, `/skill.md` and `/llms.txt` now carry an ETag
  and cache tags so shared caches may keep them; req and telemetry_poller move to
  version ranges as in the template.
- Checked: 563 server tests, 232 script tests, 105 browser tests (headless
  Chromium; WebKit not run on the Mac), the required-fixes check against
  ash-template `36e32b8c`, the command-line check and the identity check (16 tests).
- Why: Sean approved the quick wins on 21 Oct (10:33Z and 11:02Z), including
  every site following the template's microsecond metric names.

## 2026-10-22 — Regents v216 released

- v216 (`cd8fe2ad`) went live as Fly v216 at about 22:06Z on 22 Oct. It carries
  the measurements under the template's microsecond names and the cached agent
  documents. The rollback is v215 (`25600003`). No migrations, no library pin
  change.
- Before release, the full check succeeded on this commit (see the entry above).
- Live checks: one machine runs `main-cd8fe2adc56b` with its health check
  passing; `/`, `/stake`, `/redeem`, `/account`, `/docs` and `/app` answer 200 and
  `/vgpu-demo` answers 404 (the parked page is not live); `/agents.md`,
  `/skill.md` and `/llms.txt` carry their ETag and a five-minute public cache. A
  repeat read with that ETag still gets the whole document (200, not 304), as on
  template.regents.sh. The new metric names were not read on the live machine.

## 2026-10-22 — New lines in a list only fade in, as in ash-template

- What: a line joining a list (Account and Redeem) fades in where it lands instead
  of sliding in; the lines already there still glide to make room. The list motion is
  now word for word the template's.
- Why: a slide or a grow left a leftover mark written on the new line once it
  settled; the template fixed this on 19 Oct (kit note 6) and regents.sh had not
  taken it.

## 2026-10-22 — Every site applies shared changes the same way

- `/app/bin/migrate-shared` now uses ash-template's code: one list of the shared
  Identity, Agents, Credits, Points and Payments libraries, filtered to the ones
  this release carries. Regents is no longer the only site that applies shared
  changes; every site carries this same command (Sean, 19 Oct 2026: every site
  works the same). A deployment still never applies them.
- The release check and `/app/bin/pending-migrations` read the same list, so a
  deployment now also stops while a shared Identity or Payments change is
  missing. The staging bootstrap applies every shared change before Regents' own
  migrations, as production does.

## 2026-10-22 — Release commands and local databases set up like the template

- `mix regents.setup_local_auth`, which `mix test` runs, now prepares a local
  database exactly as `bin/bootstrap-staging` prepares staging, through one
  shared step: the tables Regents reads but does not own, every shared change
  this release carries, then Regents' own migrations. Before, local setup ran
  Agents, then Regents' migrations, then Credits and Points, and skipped
  Identity and Payments.
- The release commands now have ash-template's shape: `bootstrap_staging`,
  `pending_migrations` and `migrate_shared` take the test options directly
  instead of through separate test-only versions, and a shared library whose
  ledger does not exist yet counts as wholly unapplied. Regents' own copy of
  Identity is unchanged.
- New release tests cover the listing of a missing shared change, the
  deployment check that refuses it, and `migrate-shared` applying every shared
  change once.

## 2026-10-22 — Regents v217 released

- v217 (`449cd52f`) went live as Fly v217 at about 22:18Z on 22 Oct. It carries
  the shared-changes command and release check in the template's shape (Sean,
  20 Oct, "1. a 2. a") and the list fade-in. The rollback is v216 (`cd8fe2ad`).
- The release step (`/app/bin/migrate`) succeeded, so every shared change this
  release carries (Identity, Agents, Credits, Points, Payments) was already in
  production's ledgers; `migrate-shared` was not run and was not needed.
- Before release, on this commit: 565 server tests, 232 script tests, 105
  browser tests.
- Live checks: one machine runs `main-449cd52f669c` with its health check
  passing; `/`, `/stake`, `/redeem`, `/account`, `/docs` and `/app` load in
  headless Chromium at 1280 and 390 wide with no errors and no sideways scroll.
  WebKit not run on the Mac.

## 2026-10-22 — Elixir 1.20.4 on OTP 29, as in ash-template

- `.tool-versions`, the Dockerfile (each image digest under its tag) and both
  `mix.exs` files move to Elixir 1.20.4 on Erlang/OTP 29.1.2 and Node 26.12.0,
  the template's toolchain (ash-template `ba35e7a`).
- elixir-utils moves to `3ffd1647` (same toolchain). It brings one shared
  change, an index on Credits holds by owner and time held; the Privy wallet
  changes after it are not taken.
- Newer libraries: Ash 3.37, AshOban 0.10.2, AshSql 0.8.3, Spark 2.7.8,
  LiveView 1.2.13, Nebulex 3.1, esbuild 0.10.1 and others; ash_postgres stays at
  2.13.0.
- Phoenix stays at 1.8.15. On 1.8.16 the server ends a signed-out page's live
  connection as a normal close, which LiveView answers with a reload 5 to 10
  seconds later, so a page stayed looking signed in for that long after sign
  out, after another tab signed out, and after a refused sign-in (four browser
  checks caught it). 1.8.15 ends it as "going away", so the page reconnects, is
  refused and reloads signed out at once. Moving the page's own reload ahead of
  the server's close goes to ash-template first.
- The pairing message comes from the library's three-argument text, as in the
  template; two tests that pinned the old wording now check the behaviour
  (the refusal's code, and that the message carries the code and the guide).
- Checked on this toolchain: 565 server tests, 232 script tests, 105 browser
  tests, required fixes (ash-template `cde83109`), CLI commands, identity 16.

## 2026-10-22 — Regents v218 released

- v218 (`1c144216`) went live as Fly v218 at about 22:40Z on 22 Oct: Elixir
  1.20.4 on OTP 29, Node 26.12, elixir-utils `3ffd1647`, Phoenix held at
  1.8.15. The rollback is v217 (`449cd52f`).
- The release step (`/app/bin/migrate`) succeeded, so the Credits holds index
  was already in production; `migrate-shared` was not run.
- Live checks: one machine runs `main-1c1442165212` with its health check
  passing; `/`, `/stake`, `/redeem`, `/account`, `/docs` and `/app` load in
  headless Chromium at 1280 and 390 wide with no errors and no sideways scroll;
  no errors in the machine's recent log. WebKit not run on the Mac.

## 2026-10-22 — Each agent on the Account page names its wallet

- design-system moves to `5dd12626`, as in ash-template (`a993f2d`). Each agent
  row on the Account page shows the agent's own wallet beside its name: the
  short form opens the full address, its icon copies it, and its arrow opens it
  on Basescan. The contact line says "Last check-in".
- The agent's window shows its address the same way instead of as plain text,
  and says "Last check-in", in the library's words.
- Rows carry `light: nil` and `light_label: nil`, as the library now asks of a
  site without check-in lights.
- Checked: the Account agents test now proves each of two agents' rows names its
  own wallet.

## 2026-10-22 — The side panel opens under the header

- Below a wide screen the side panel opened 1 px too high and covered the
  header's bottom line; on a phone the menu and its backdrop did the same. The
  shell now names the header's height once and opens all three where the
  header's line ends, below the frame's top rule (ash-template `b9d301f`,
  design-system `STYLE.md` "The side panel opens under the header").
- New browser check `platform/test/browser/layout.spec.ts`: the panel at 2000,
  1280, 800 and 390 wide, and the phone menu at 390.
- Checked: 565 server tests, 232 script tests, 107 browser tests, required
  fixes.

## 2026-10-22 — Regents v219 released

- v219 (`70ed94f6`) went live as Fly v219 at about 22:53Z on 22 Oct: each agent
  on the Account page names its wallet (design-system `5dd12626`), and the side
  panel, phone menu and its backdrop open under the header's line. The rollback
  is v218 (`1c144216`).
- The release step succeeded; no shared change was waiting.
- Live checks: one machine runs `main-70ed94f6c1da` with its health check
  passing; `/`, `/stake`, `/redeem`, `/account`, `/docs` and `/app` load in
  headless Chromium at 1280 and 390 wide with no errors and no sideways scroll;
  on regents.sh the phone menu's top meets the header's line at 390 (57 px) and
  800 (65 px) wide. WebKit not run on the Mac.

## 2026-10-23 — The command check follows regents-cli 1.10.16

- `make check-cli` now runs regents-cli's checker at `2c98218e` (1.10.16, live
  on PyPI), which carries regents.sh's reading commands: protocol articles,
  literature, profiles and research. Asked for by the regents-cli chief.
- Checked: `make check-cli` (cli/commands.json ok). No site code changed.

## 2026-10-23 — Security update: plug_crypto 2.2.1

- `platform/mix.lock` and `identity/mix.lock` move plug_crypto from 2.2.0 to
  2.2.1 (advisory GHSA-ffw9-w85g-f2vh, medium: the secret key base could show in
  stack trace arguments). `mix hex.audit` is clean in both apps again. Lock-only;
  no site code changed. Reported by the Autolaunch chiefs to every site.

## 2026-10-23 — Regents v220 released

- v220 (`135bcd5c`) went live as Fly v220 at about 15:48Z on 23 Oct: plug_crypto
  2.2.1 in both locks (GHSA-ffw9-w85g-f2vh), plus the regents-cli 1.10.16 check
  pin. The rollback is v219 (`70ed94f6`).
- Checked before release: server tests 565, JavaScript 232, browser walk 107/107,
  identity 16, required fixes and the command check all succeeded; `mix hex.audit`
  clean in both apps.
- Live checks: one machine runs `main-135bcd5cb89f` with its health check
  passing; `/`, `/stake`, `/redeem`, `/account` and `/docs` load in headless
  Chromium at 1280 and 390 wide with no errors and no sideways scroll. WebKit not
  run on the Mac.

## 2026-10-23 — Two wallets at sign-in, and sign-out lets go of every wallet

Sean, 22 Oct 2026, "1. a": build now; 23 Oct 2026, "1. a": release. Copied from
ash-template 8e07e8c, 7896c0c, ec39cb2, 70e4a82, cde8310 and f79a3149.

- Privy makes a Regents wallet for everyone at their next sign-in. The Account
  page names it as "Regents embedded wallet" and, only when the person signed in
  with a wallet of their own, that wallet as "User wallet". Every wallet on the
  page uses the shared address component. The sign-in cookie keeps which wallet
  is which; it grants nothing.
- The person's own wallet stays their main wallet (elixir-utils `dcd60691`).
- A page whose browser still holds a Privy sign-in with a wallet signs back in
  when it loads, unless the person pressed Disconnect. Closing the sign-in window
  says nothing. The sign-in failure words match the template.
- Sign-out lets go of every connected wallet before Privy signs out and never
  waits on one. On a signed-out page, Connect wallet first ends any Privy
  sign-in the browser still remembers, so it can never sign the last person
  back in (template f79a3149).
- Phoenix 1.8.16. A sign-out from another tab, or a refused sign-in, now reloads
  the page within LiveView's 5 to 10 seconds, as on the template; a page's own
  sign-out still reloads at once.
- Left out: the template's display-name save from the browser, which comes with
  the Account page port.

## 2026-10-23 — Regents v221 released

- v221 (`462c3935`) went live as Fly v221 at about 18:28Z on 23 Oct, on Sean's
  "1. a": two wallets at sign-in, sign-out lets go of every wallet, and the
  template's Connect wallet fix (f79a3149). The rollback is v220 (`135bcd5c`).
- Checked before release: server tests 569, JavaScript 242, browser walk 107/107,
  identity 16, required fixes (template f79a3149) and the command check all
  succeeded; `mix hex.audit` and sobelow clean.
- Live checks: the machine runs `main-462c39355135` with its health check
  passing and no errors in its logs; `/`, `/stake`, `/redeem`, `/account`,
  `/docs` and `/app` load in headless Chromium at 1280 and 390 wide with no
  errors and no sideways scroll. A real Privy sign-in was not walked headless.
  WebKit not run on the Mac.

## 2026-10-23 — The command check follows regents-cli 1.10.17

- `make check-cli` now runs regents-cli's checker at `773f8a67` (1.10.17, live
  on PyPI). A paired command's help now names only that site's own pairing; no
  regents.sh command or contract changed. Asked for by the regents-cli chief.
- Checked: `make check-cli` (cli/commands.json ok). No site code changed.
## 2026-10-23 — Staking reads Base every five minutes

- The shared staking reading (contract totals, revenue, supply) is now read from
  Base every five minutes instead of every minute, to cut paid node calls. It is
  read again within ten seconds after a signed-in person's on-chain press is
  confirmed, or after they press the new read-again icon beside "Updated …" on
  Stake (the shared `Regent.Primitives.last_read`, design-system `af32c1d3`).
  Many presses close together cost one read: the refresh job is unique and waits
  for the ten-second gap.
- `Regents.ChainRefresh` (copied from ash-template's `AshTemplate.ChainRefresh`)
  asks every chain reader the site names to read again; the staking cache is its
  one reader. The old "refreshed for everyone moments ago" refusal is gone: a
  press soon after a reading now waits for the gap instead of being turned down.
- The "Refresh Data" button at the foot of Stake's actions is replaced by the
  icon. Redeem's own "Refresh Data" is unchanged.

## 2026-10-23 — Credits deposits read every five minutes

- elixir-utils `e600ed34` (was `dcd60691`): the shared Credits deposit reader runs
  every five minutes instead of every minute; a person's own Buy is still credited
  within a minute. The pin also brings the library's side panel offering IronClaw
  in NemoClaw's place and the Hermes pairing line that keeps the key paired with.
- design-system `30d16360` (was `af32c1d3`): the read-again icon as it landed on
  design-system main, with its tip-figure and plug_crypto 2.2.1 changes.

## 2026-10-23 — Regents v222 released

- v222 (`21aa6efb`) went live as Fly v222 at about 19:20Z on 23 Oct, handed over
  by the RPC usage thread (Sean "1 a" there): staking figures read from Base every
  five minutes and again after a confirmed press or the read-again icon, and pins
  to design-system `30d16360` and elixir-utils `e600ed34` (Credits deposits read
  every five minutes, IronClaw in the side panel, the Hermes pairing line). The
  rollback is v221 (`462c3935`).
- Checked before release: server tests 569, JavaScript 242, browser walk 108/108,
  identity 16, required fixes (template `b59c6766`) and the command check all
  succeeded. No database migrations.
- Live checks: the machine runs `main-21aa6efba13e` with its health check passing
  and no errors in its logs; `/`, `/stake`, `/redeem`, `/account`, `/docs` and
  `/app` load in headless Chromium at 1280 and 390 wide with no errors and no
  sideways scroll. The read-again icon shows only signed in, so it was not seen
  live. WebKit not run on the Mac.

## 2026-10-23 — The Pair New Agent box never crashes with nothing chosen

- `RegentsWeb.PairingBox` is now the template's (ash-template `13379ab`). A page
  reconnecting sends the pairing form back with no agent picked, and a submit can
  come before a choice; both crashed the side panel before (Sentinel, from
  Patchbay's error mail). The box now stays as it is.
- Also from the template: each agent keeps its own code until it expires, so
  choosing another agent and coming back shows the same message, and Make a new
  code replaces only the chosen agent's. A code that couldn't be made is logged
  by the kind of failure only.
- Checks: two new walks in `platform/test/browser/pair_new_agent.spec.ts`; both
  fail on the old box (the crash walk with `channel_crash`) and succeed on the new.

## 2026-10-23 — A staking read asked for during a running pass still happens

- `Regents.Staking.SnapshotRefresh` is unique only while it waits
  (`states: [:available, :scheduled]`), as the template's chain-events skill says.
  Before, a pass already running counted too, so an ask that came while it read
  (a press that landed after its read) was dropped until the next five-minute turn.
  Asked for by the ash-template chief.
- Checks: `stake_live_test.exs` "REFRESH_WHILE_A_PASS_RUNS" fails on the old
  setting and succeeds on the new.

## 2026-10-23 — The Keyfleet page's second button says "See Keyfleet #1 Public Pages"

- On `/keyfleet` the second button now reads "See Keyfleet #1 Public Pages" (was
  "See the Regents Club fleet"), Sean's words. It still opens
  keyfleet.ai/app/fleets/regents_club.

## 2026-10-23 — v223 and v224 release records

- v223 runs `93d25062` (the template's Pair New Agent box and the staking read
  during a running pass); the rollback is v222 (`21aa6efb`). Sentinel's
  after-read: healthy, no errors or crashes since release. Its one note, that
  links to Paper Pro Daily cross into another live session and reload the page,
  is fixed by the entry below.
- v224 runs `c3691f4c` (the Keyfleet button's words); the rollback is v223
  (`93d25062`). Health check passing.

## 2026-10-23 — Paper Pro Daily and AI & SCIFI carry the whole side panel

- `/paper-pro-daily` and `/literature` were their own LiveViews drawing the shell
  without its agents, pairing box or Credits button, so signed in their side panel
  showed only Sign out and Manage Account (Sean). Both are now pages of
  `RegentsWeb.ShellLive` in the product shell, the way the template runs every
  page with the side panel, so they show the whole panel and moving between them
  and the rest of the app no longer reloads the page.
- Paper Pro Daily's feed is `RegentsWeb.ShellLive.PaperProDaily`: read when the
  page opens and at each UTC midnight while it stays open, with one timer at a
  time, let go when the page is left. `RegentsWeb.LiteratureLive` is gone.
- Both stay open to everyone while the launch gate is closed, events included
  (`RegentsWeb.Live.LaunchGateHook`).
- Checks: `platform/test/browser/shell_walk.spec.ts` walks both pages inside one
  visit and, signed in, opens eight shell pages by address and finds the agents,
  the pairing box and the Credits button on each.

## 2026-10-23 — v225 release record

- v225 runs `b4c48cc1` (Paper Pro Daily and AI & SCIFI in the product shell); the
  rollback is v224 (`c3691f4c`). No database migrations.
- Checked before release: server tests 570, JavaScript 242, browser walk 111/111.
- Live checks: the machine runs `main-b4c48cc1099b` with its health check passing
  and no errors in its logs; `/`, `/stake`, `/redeem`, `/account`, `/docs`, `/app`,
  `/paper-pro-daily` and `/literature` load in headless Chromium at 1280 and 390
  wide with no errors and no sideways scroll, and AI & SCIFI moves to Paper Pro
  Daily without a page reload. The side panel shows only signed in, so it was not
  seen live. WebKit not run on the Mac.

## 2026-10-23 — ChatGPT agents' picture, and builds that fetch native code again

- design-system `cbf12f8d` (from `30d16360`): a paired agent of kind "chatgpt"
  draws OpenAI's mark in the side panel and on the Account page; before, that
  picture crashed (ash-template chief). ChatGPT pairing itself stays off.
- GitHub's download redirect now sends headers longer than Erlang's HTTP client
  accepts, so a build without the cached layer stopped at `mix deps.compile`.
  As in ash-template `7745906`: mdex_native takes its native code from its
  maker's mirror (`platform/config/config.exs`), and `platform/Dockerfile`
  fetches ex_keccak 0.7.8's, ex_secp256k1 0.8.0's and vix 0.42.0's files with
  curl into rustler_precompiled's and elixir_make's caches, where each is checked
  against the package's own checksums. vix (pictures) is ours alone; a build
  without the cache found it.

## 2026-10-23 — A page cannot draw half a side panel

- `RegentsWeb.Components.Shell.shell` now requires its Credits panel, pairing
  and agents parts (ash-template `98411ef`), so a page that draws the shell
  without one fails to compile; a caller leaves a part out for someone signed out
  with `:if`. This is the guard against v225's bug, where two pages showed only
  Sign out and Manage Account. The local design showcase's preview, never signed
  in, passes all three that way.
- Checks: dropping the agents part from `RegentsWeb.ShellLive` fails
  `mix compile --warnings-as-errors` with "missing required slot".

## 2026-10-23 — v226 release record

- v226 runs `2c2c79bf` (design-system `cbf12f8d`, the native-code build fix, the
  required side-panel parts); the rollback is v225 (`b4c48cc1`). No database
  migrations.
- Checked before release: server tests 570, JavaScript 242, browser walk 111/111;
  a cache-free Fly build of `acc546a5` succeeded (the first, without vix's file,
  stopped at vix with header_too_long).
- Live checks: the machine runs `2c2c79bf` with its health check passing and no
  errors in its logs; the eight pages load in headless Chromium at 1280 and 390
  wide with no errors and no sideways scroll, AI & SCIFI moves to Paper Pro Daily
  without a reload, and `/images/regent-ui/agents/chatgpt.svg` is served. WebKit
  not run on the Mac.

## 2026-10-23 — Builds on a Mac fetch their own native code

- `platform/Dockerfile` fetches ex_keccak's, ex_secp256k1's and vix's files for
  the building machine's chip (`uname -m`) instead of x86_64 only, so
  `make release` on a Mac (aarch64) no longer asks GitHub for them and stops at
  the long download headers. Fly builds are unchanged (ash-template `8581a96`,
  from Techtree `78c5c5a5`). All six files, and mdex_native's mirror files for
  both chips, answer 200.
- The runtime image installs `libsctp1`, which OTP 29 opens at start. Without
  it every boot and `bin/regents rpc` printed a warning first, which broke the
  release smoke check's database answer on the Mac (Techtree `fadc820d`).

## 2026-10-24 — Elixir 1.20 builds without two warnings

- design-system pinned at `9c2a817` (was `cbf12f8d`): regent_ui asks for Elixir
  `~> 1.19`, so building it on 1.20.4 no longer warns. Nothing else changed.
- `platform/mix.exs` sets `test_ignore_filters` for `test/browser/`, so
  `mix test` no longer warns that the Playwright walk's files match no test
  pattern (ash-template `9204b46`, from Autolaunch).
- Checks: server tests 570, JavaScript 242, browser walk 111/111.

## 2026-10-24 — Machines stop in order

- `platform/fly.toml` sets `kill_signal = "SIGTERM"` and `kill_timeout = "60s"`
  (ash-template `023c8a1`, after Sentinel saw 3 proxy lines at machine stops in
  7 days). Fly's default SIGINT made the VM halt at once, cutting open
  connections and running jobs; SIGTERM lets them drain and finish. The live
  machine had no stop setting. `fly config validate` accepts the file.

## 2026-10-24 — v227 release record

- v227 runs `a4f5e64f` (native files for the building machine's chip,
  `libsctp1` in the runtime image, design-system `9c2a817`, `test_ignore_filters`,
  SIGTERM with a 60 s stop timeout); the rollback is v226 (`2c2c79bf`). No
  database migrations; the release command succeeded.
- Checked before release: server tests 570, JavaScript 242, browser walk 111/111
  on `034ef4cc`; `scripts/release.sh` on the Mac (aarch64) built and smoke-checked
  `b560b280`; a cache-free Fly build of `88bcdcf8` succeeded; `fly config validate`
  accepted `platform/fly.toml`.
- Live checks: the machine runs `a4f5e64f` with its stop setting at SIGTERM and
  1m0s and its health check passing; eight pages load in headless Chromium at 1280
  and 390 wide with no errors and no sideways scroll, AI & SCIFI moves to Paper Pro
  Daily without a reload, and the logs show no errors and no libsctp warning.
  WebKit not run on the Mac.

## 2026-10-24 — Agents install the current command line

- /llms.txt, /agents.md, /docs.md and the start steps now say
  `uv tool install regents-cli==1.10.17` (was 1.10.12), with source commit
  `773f8a67` and the published wheel's SHA256 `2612ac98…`, matching
  ash-template. Sentinel noticed the old pin.
- Checks: every command (15) and option (4) these pages name answers on
  1.10.17; server tests 570, JavaScript 242, browser walk 111/111.

## 2026-10-24 — v228 release record

- v228 runs `8d632fd6` (agent pages install regents-cli 1.10.17); the rollback is
  v227 (`a4f5e64f`). No database migrations.
- Checked before release: server tests 570, JavaScript 242, browser walk 111/111.
- Live checks: the machine runs `8d632fd6` with stop setting SIGTERM / 1m0s and
  its health check passing. The v227 machine was the first stopped by SIGTERM:
  "SIGTERM received - shutting down", one LiveView connection drained, exit code
  0. The new machine's boot shows no libsctp warning. /llms.txt, /agents.md, /docs
  as Markdown and /start name 1.10.17; six pages load in headless Chromium at 1280
  and 390 wide with no errors and no sideways scroll, and AI & SCIFI moves to Paper
  Pro Daily without a reload. WebKit not run on the Mac.

## 2026-10-24 — Builds fetch native code straight from GitHub again

- GitHub trimmed its download redirect's headers (about 5.5 KB against Erlang's
  10,240-byte limit), so `platform/Dockerfile` no longer pre-fetches ex_keccak's,
  ex_secp256k1's and vix's files with curl, and `platform/config/config.exs` no
  longer sends mdex_native to its maker's mirror (ash-template `150c8a7`). Erlang's
  own client fetched all four files from GitHub with certificate checks on.

## 2026-10-27 — The homepage hero opens the app

- The hero's main button is **Enter App**, which opens Stake like the header's App.
  It rests with the marks a main button shows on hover in dark (Powder Blue at
  the two square corners, Tangerine along the two cuts); hover runs the Powder
  Blue on into two full L-edges and keeps the cuts.
- **WebMCP Tools** sits beside it as the secondary button and opens the same tools
  list as before. The shell footer's tools button is unchanged.

## 2026-10-27 — Web server, Ash and signing library security updates

- Bandit 1.14.0 (was 1.13.1; eleven advisories, nine high: HTTP/2, chunked
  bodies, WebSockets, Content-Length), Ash 3.37.2 (was 3.37.0; two advisories)
  and jose 1.11.13 (was 1.11.12; eight advisories), as ash-template `14bdb108` and
  `628d719`. spark, splode, crux and elixir_make moved with them.
- ash_postgres stays at 2.13.0 for now. Its two advisories need attribute
  multitenancy, which no resource here uses; the move to ash-project's fixed copy
  carries a database helper migration and goes out in its own release.
- `scripts/deploy.sh` builds and releases under
  `lockf -k /tmp/regent-shared-db-release.lock`, so releases from this Mac take
  turns on the shared database (ash-template `2012700`).
- Checks: server tests 570, JavaScript 242, browser walk 111/111; `mix hex.audit`
  lists only ash_postgres 2.13.0's two advisories.

## 2026-10-27 — v229 release record

- v229 runs `572230a1` (hero Enter App and WebMCP Tools; Bandit 1.14.0, Ash 3.37.2,
  jose 1.11.13; deploys under the shared-database lock; also carries `7399fea2`,
  native code fetched straight from GitHub). The rollback is v228 (`8d632fd6`).
  No database migrations ("Migrations already up").
- Checked before release: server tests 570, JavaScript 242, browser walk 111/111.
  No other shared-database app had a release in progress.
- Live checks: the machine runs `572230a1` (image label), Bandit 1.14.0 at boot,
  stop setting SIGTERM / 1m0s, health check passing. Eight pages load in headless
  Chromium at 1280 and 390 wide with no errors and no sideways scroll; Enter App
  opens /stake; its marks rest at the square corners and cuts and grow into full
  L-edges on hover; WebMCP Tools opens the tools list. WebKit not run on the Mac.

## 2026-10-27 — One address per page

- An address with a slash at the end, other than the homepage, is now not found:
  the not-found page for a page, the API's not-found answer under /api. Before,
  /contact/ and /about/ (Sentinel, 27 Oct) and others answered with a server error.
  `RegentsWeb.Plugs.NoTrailingSlash`, copied from ash-template `9dd2237` and
  `be54337`, runs right after the error format is chosen.
- Checks: server tests 573 (3 new in `trailing_slash_test.exs`), JavaScript 242,
  browser walk 111/111.

## 2026-10-27 — v230 release record

- v230 runs `c3ab4a63` (one address per page); the rollback is v229 (`572230a1`).
  No database migrations.
- Checked before release: server tests 573, JavaScript 242, browser walk 111/111.
  No other shared-database app had a release in progress; built and released under
  the shared-database lock.
- Live checks: the machine runs `c3ab4a63` with its health check passing; /contact/,
  /about/ and /stake/ answer 404 with the not-found page, /api/v1/products/ answers
  the API's `not_found`, and /, /contact and /api/v1/health answer 200. Eight pages
  load in headless Chromium at 1280 and 390 wide with no errors and no sideways
  scroll, and Enter App opens /stake. WebKit not run on the Mac.

## 2026-10-27 — Ash's database layer from its fixed copy; required values report Ash's error

- ash_postgres comes from ash-project/ash_postgres at `55db7d44` (2.15.2 with #910:
  upserts use the repository's prefix, so rows stay in `regents_app` on the shared
  database), as ash-template `33c5cd1`; ash_sql 0.8.4, ash_phoenix 2.3.26, ash_oban
  0.10.3. Every shared Regent library moves to elixir-utils `e796a9d` (the Credits
  library installs the version 7 helper on a fresh database). `mix hex.audit` is clean.
- Migration `20261027045129_ash_functions_v7_extensions_1` replaces
  `public.ash_required`, the helper every site's queries find, with version 7: the old
  one ran with an empty search path and could not find `ash_raise_error`, so a missing
  required value failed with "function does not exist" rather than Ash's error. It is
  the body ash-template v111 and Patchbay v274 already put there (Sean, 27 Oct "1. a").
- Signed WebMCP calls label themselves `x-regent-client: webmcp/<tool>`, beside the
  proof and never part of it, as elixir-utils now requires.
- Checks: on a database built from every migration, server tests 574 (new
  `test/regents/required_value_test.exs`, which fails with "does not exist" when
  version 6 is put back), JavaScript 242, browser walk 111/111; required fixes against
  ash-template `810223a6` all present; no table written to `public`. Four sign-in tests
  compare account ids rather than whole records, since ash_postgres 2.15.2 adds its
  upsert note to a record's metadata.

## 2026-10-27 — v231 release record

- v231 runs `49745bb1` (ash_postgres from ash-project `55db7d44`, elixir-utils
  `e796a9d`, version 7 `public.ash_required`). The rollback is v230 (`c3ab4a63`) and
  needs no database change: version 7 is the same function under the same name.
- Authority: Sean 27 Oct "1. a" (release with the helper migration).
- Release step: "Migrated 20261027045129 in 0.0s", the one statement
  `CREATE OR REPLACE FUNCTION public.ash_required(…)`. No other shared-database app
  had a release in progress; built and released under the shared-database lock.
- Live checks: the machine runs `49745bb1` with stop setting SIGTERM / 1m0s and its
  health check passing, Bandit 1.14.0 at boot, no error lines. Eight pages load in
  headless Chromium at 1280 and 390 wide with no errors and no sideways scroll;
  Enter App opens /stake, WebMCP Tools opens the tools list, /contact/ answers 404,
  /api/v1/health and /api/v1/products answer 200. WebKit not run on the Mac.

## 2026-10-27 — The agent list reads more clearly

- Account's agent list takes design-system `0c72c964` (Sean 27 Oct, through the
  template chief): each agent's whole name, its address with copy and explorer, and
  its buttons on the line under it; a tip's words read in plain letters beside a
  small-capitals label. The row button is **See Actions** (was "See what it has
  done"), named "See <agent>'s actions" for screen readers, as ash-template `696c76f`.
- The agent window here is still this site's own, so the template's new window
  headings come with the move to the shared `Regent.Account.agent_detail`.
- Checks: server tests 574, JavaScript 242, browser walk 111/111.

## 2026-10-27 — v232 release record

- v232 runs `a1c12207` (agent list from design-system `0c72c964`, See Actions); the
  rollback is v231 (`49745bb1`). No database migrations ("Migrations already up").
- Checked before release: server tests 574, JavaScript 242, browser walk 111/111.
  No other shared-database app had a release in progress; released under the lock.
- Live checks: the machine runs `a1c12207` with its health check passing and no
  error lines; eight public pages load in headless Chromium at 1280 and 390 wide
  with no errors and no sideways scroll, and Enter App opens /stake. The signed-in
  Account list was not opened live (it needs a sign-in); its LiveView tests cover
  See Actions. WebKit not run on the Mac.

## 2026-10-27 — A wallet press certain to fail is never handed to the wallet

- Credits: a Buy pressed before its steps reached the page asks the server for them.
  The reply now leaves out a Buy that the fresh build finds certain to fail (too little
  USDC, or no approval on the chain yet), the same check that disables the button, so
  the button shows why instead of opening the wallet. From ash-template `344a1f4`
  (Keyfleet `1f4049bc`). Redeem and Stake disable no step for a chain reason, so their
  replies are unchanged.
- New property check `platform/test/regents_web/credits_press_test.exs` (fails on the
  old reply), listed in `FEATURES.md`; `stream_data` is now a direct dependency, as in
  the template.

## 2026-10-27 — Small icon buttons keep their own look

- The plain-button defaults (a dark border, a 44 px floor and padding) now sit
  in the lowest style layer, as ash-template has them, so every component's own
  button rule wins over them. The pairing box's copy and new-code icons are small
  and even again instead of sitting in large dark boxes of unequal height.
- Checked in headless Chromium against the live pages at 1280 and 390 px, light
  and dark: every public page draws the same except the pairing icons. WebKit not
  run on the Mac.

## 2026-10-27 — v233 release record

- v233 runs `1d5f997e` (Credits Buy press certain to fail is not handed to the wallet,
  from ash-template `344a1f4`; pairing-box icons keep their own look, button defaults in
  the lowest style layer); the rollback is v232 (`a1c12207`). No database migrations in
  the range; the release step completed.
- Checked before release: server tests 575 (one property check), JavaScript 242,
  browser walk 111/111; required fixes clean against ash-template `344a1f4`. No other
  shared-database app had a release in progress; released under the lock.
- Live checks: the machine runs `1d5f997e` with its health check passing (one failed
  check during the five seconds before the server started listening); the live
  stylesheet carries the layer order; eight public pages load in headless Chromium at
  1280 and 390 wide with no errors and no sideways scroll, and Enter App opens /stake.
  The signed-in Credits panel and pairing box were not opened live (they need a
  sign-in); the property check and browser walk cover them. WebKit not run on the Mac.

## 2026-10-27 — Amounts shown the one Regent way; one listening connection

- Credits amounts follow Sean's one rule (ash-template `d0c846c`): from 1 up, the
  number with exactly 2 decimals; below 1, three significant digits; digits are cut,
  never rounded up. The Credits window's USDC balance, the purchase rows on the Credits
  history and admin pages, and Credits and Points figures from the shared library all
  show it. What an admin locks and sends for a refund stays exact to the millionth,
  since the refund is matched to the purchase to the millionth on chain.
- elixir-utils `e796a9d` -> `78f92d5` (amounts, the listeners' shared connection
  `85d05a7`, siwa_keyring 0.2.0 and the Anthropic error message); mix.lock moves only
  those refs.
- `Regents.SharedChanges` opens one database listening connection,
  `Regents.Notifications` (named `regents-listen`), and starts the Credits, Agents
  and staking listeners on it, so a machine holds one listening connection instead
  of three. New check `platform/test/regents/shared_changes_test.exs`, listed in
  `FEATURES.md`.

## 2026-10-27 — Visit lines: what each visit did, where it came from and where it stopped

- Production now writes one line for each thing a person or agent does on regents.sh
  and how it ended: the page or file asked for, the page shown, each press, each change
  the site saved, each background job, each call to another site and each tool call,
  with how long it took. Every line carries the same few things and nothing else: a
  random id for the browser visit (a cookie that ends when the browser closes, never
  tied to the account), a one-way code for the person or agent that cannot be turned
  back into the account, and whether a page, a page's tool, Regents CLI or another
  program made it. Nothing a person writes, no address and no wallet reaches a line, so
  a visit can be told again from its lines alone. The same as ash-template `e060f3a`,
  `b47b11a`, `7fec82e` and `a254442`.
- A visit's first page names where it came from (an AI answer such as ChatGPT or
  Claude, a search engine, a social site, another site, or nowhere) by name only, never
  the address it came from. A press on any Sign in button and a finished sign-in are
  the journey's first steps. The Privacy Policy's cookies section says so in one
  sentence, the template's own.
- The page reports the few things only it can see: a script error (by page, never its
  message), one of its tools getting no answer, and a wallet press that never reached
  the site. They go together to `/visit-log`, at most 20 at a time, which counts
  against the same per-address budget as the API. The page's tools and the agent tools
  list name the visit when they call the site. Phoenix's own request lines are off in
  production, since the visit lines replace them.
- Not here yet: the "pairing code shown" and "agent paired" steps belong to the
  pairing box, which stays as it is until the shared agents panel arrives from the
  template.
- The home page now has its own live session carrying what the render knew, as in the
  template, so its opening is a line too. New dependency `logger_json` 7.0.4. New
  checks `platform/test/regents_web/visit_log_test.exs`,
  `platform/test/regents_web/visit_log_page_test.exs`,
  `platform/test/browser/visits.spec.ts` and `platform/test/browser/arrivals.spec.ts`,
  listed in `FEATURES.md`.

## 2026-10-27 — Stake share picture: the new words

- The picture a shared /stake link shows now says what staking gives: "Stake
  REGENT to share in Regents Labs' USDC revenue, in proportion to how much of
  all REGENT you stake. The business keeps the rest." Its last tile reads
  "Plus 20% a year in REGENT" (was "Early 20% yield"). Same dark look, frame
  and layout; the words stay clear of the corner where X writes the site's
  name. The picture's description says the same.

## 2026-10-27 — v234 release record

- v234 runs `f6930c94` (Credits amounts shown the one Regent way; one listening database
  connection, `regents-listen`, for Credits, pairing and staking changes); the rollback is
  v233 (`1d5f997e`). No database migrations in the range. The visit lines on main
  (`29ca02b1`) are left out on purpose: the template chief asked every site to hold them
  until Sean answers VISIT-SOURCES-PRIVACY, so the release was built from the commit before
  them.
- Checked before release: server tests 576 (one property check), JavaScript 242, browser
  walk 111/111; required fixes clean. Released under the shared-database lock.
- Live checks: one machine runs `f6930c94` (image label `main-f6930c94a00b`) with its
  health check passing (one failed check in the seconds before the server listened). Eight
  public pages load in headless Chromium at 1280 and 390 wide with no errors and no
  sideways scroll, and Enter App opens /stake; /stake shows live Base figures. The
  signed-in Credits panel was not opened live (it needs a sign-in). WebKit not run on the
  Mac.

## 2026-10-27 — The Stake page says what staking pays

- The Stake page now says what the staking contract actually does. A staker shares in
  Regents Labs' USDC revenue in proportion to how much of all REGENT they stake, and
  the business keeps the rest. The page used to promise "a pro rata split of all"
  revenue, which a reader takes to mean stakers get all of it. The badge reads "Plus 20%
  a year in REGENT, for now". The home page, the About page and the page list agents
  read now use the same words.
- The revenue card, now "USDC revenue", adds "Paid to stakers (lifetime)" beside the
  last seven days and the lifetime total. The stake form's preview reads "Your share of
  revenue".
- A short "How staking pays" box gives the payout formula with the contract's own
  divisor, where the revenue comes from, that USDC can be claimed at any time with no
  lock-up, the REGENT reward pool, how many of the Regent Safe's signers must agree,
  and both contract addresses with their copy icons.
- The shared staking reading adds the contract's `totalUsdcCreditedToStakers` and its
  `revenueShareSupplyDenominator` beside the figures it already read. It also asks the
  treasury Safe for `getThreshold()` and `getOwners()` at the same block. That ask is
  separate, so a treasury that is not a Safe leaves only those two figures unavailable.
  A Base reading taken before this change has none of the new figures, and the page
  shows a dash for them until the next reading, at most five minutes later.
- The share picture for /stake carries the same words (entry above). Checks:
  `platform/test/regents/staking/rpc_client_test.exs`
  (`TREASURY_SIGNERS`, `ONE_PROTOCOL_CALL`, `PINNED_SELECTORS`) and
  `platform/test/browser/stake.spec.ts`.

## 2026-10-27 — Visit lines taken out until the privacy answer

- The visit lines (`29ca02b1`, entry above) are reverted on main so the new Stake page
  words can be released now (Sean, STAKE-RELEASE 1 a). The template chief asked every site
  to keep visit lines out of production until Sean answers VISIT-SOURCES-PRIVACY. They come
  back as one commit once he answers. No database changes either way. The `logger_json`
  dependency, the privacy-page lines about visits and the checks
  `platform/test/regents_web/visit_log_test.exs`,
  `platform/test/regents_web/visit_log_page_test.exs`,
  `platform/test/browser/visits.spec.ts` and `platform/test/browser/arrivals.spec.ts` go
  with them.

## 2026-10-27 — v235 release record

- v235 runs `0a046b55`: the Stake page says what staking pays (`fe52d964`), the redrawn
  /stake share picture (`4bd54a7c`), and the visit lines taken out (`0a046b55`). The
  rollback is v234 (`f6930c94`). No database migrations in the range. Released under the
  shared-database lock (Sean, STAKE-RELEASE 1 a).
- Checked before release: server tests 577 (one property check), JavaScript 242, browser
  walk 111/111; required fixes clean against ash-template `af46cc2`.
- Live checks: one machine runs `0a046b55` (image label `main-0a046b55fc68`). Eight
  public pages (/, /stake, /about, /app, /start, /techtree, /keyfleet, /articles) load in
  headless Chromium at 1280 and 390 wide with no errors and no sideways scroll. /stake
  shows the new opening line and badge, the three revenue figures from Base (paid to
  stakers 594.32 USDC), and "How staking pays" with the 100 billion divisor, a 4.658
  billion reward pool, "2 of 3 signers" and both contract addresses with copy icons.
  WebKit not run on the Mac.

## 2026-10-27 — Visit lines back, and Global Privacy Control respected

- The visit lines (`29ca02b1`) are back: this reverts `0a046b55`. Sean answered
  VISIT-SOURCES-PRIVACY with "a", relayed by the template chief, and the change below copies
  ash-template `e61e4dd`.
- `RegentsWeb.VisitLog` reads `Sec-GPC: 1`: such a visit gets no `arrival`, and
  `VisitLog.step/2` writes nothing for it, in the request (the browser's `sign_in_opened`
  report now goes through `step/2`) and on its pages (the render context carries `gpc` into
  the LiveView's process). Its other lines are written as before.
- The privacy policy's cookies section says so; its effective date is now 27 October 2026.
- New walk in `platform/test/browser/arrivals.spec.ts` and a unit test in
  `platform/test/regents_web/visit_log_test.exs`, listed in `FEATURES.md`.

## 2026-10-27 — Sign-in and sign-out stop warning in the logs

- Sentinel's after-read of v234 and v235 saw two "Missed 1 notifications in action
  Regents.Accounts.Sessi…" warnings. Every sign-in, refresh and sign-out wrote one:
  `Regents.Accounts.SessionAuthority` ran its locked transitions in `Repo.transaction/1`,
  a transaction Ash did not start, so each `Ash.update!` inside it was left with a
  notification it could not send. It predates v234 and has nothing to do with the one
  listening connection. The transitions now run in `Ash.transact/2`; a refused transition's
  answer is wrapped so what it wrote (the seeded row, a revocation) still commits.
- `platform/test/regents/accounts/session_authority_test.exs` now fails on a missed
  notification (14 of its 17 tests fail against the old code). Its race helper holds the
  lock open inside `Ash.transact/2` too.
- The same warning comes from the shared agents library: `RegentAgents.PairedAgent`'s
  check-in calls `:touch` inside `Ash.DataLayer.transaction/2`. Handed to the template
  chief, who owns that library; the whole suite can fail on missed notifications once it
  is fixed.

## 2026-10-27 — Pair New Agent takes you straight to your agent choices

- Pressing Pair New Agent now moves you to the agent pictures in the side
  panel (the one you already chose, or else the first), so a keyboard or
  screen reader user lands right where they choose. The panel glides to the
  pictures instead of jumping, the box around them is marked for a moment,
  and the pictures settle into place one after another. Every press does it
  again.
- The Pair New Agent link on the start page now does the same once the Account
  page opens. Before, the panel opened but nothing pointed to the pictures.
- Pressed from the keyboard, or with reduced motion turned on, the panel shows
  the pictures at once and the box is simply marked for the same moment.

## 2026-10-27 — Newest Regents command line, and a way in from the home page

- The agent guides, the developer documentation and the start page's steps now
  install the newest Regents command line, 1.10.19, and the agent guide gives
  that version's published fingerprint to check the download against.
- The home page has a short line under its buttons, "Connect your agent from
  the command line", which opens the steps for connecting your agent. Agents
  reading the home page get the same pointer.

## 2026-10-27 — Menus, panels and notes stack the same way on every page

- On a phone or a narrow screen, a note under your account, such as "Sign out
  couldn't finish. Try again.", now shows over the open side panel. Before, it
  opened behind the panel and you never saw it.
- Pressing Tab first on any app page now shows a "Skip to content" link over the
  header; Enter takes you straight to the page, past the header and the menu.
- The $REGENT menu now sits flat on the page, without a soft shadow under it.
- Release record: every floating part of the site (header, side panel, phone
  menu and its shade, the account note, the $REGENT menu, the skip link, the
  Buy Credits close button and the local motion lab's panels) now takes its
  place from design-system's shared layer names, re-pinned to `804c7521`
  (design-system STYLE.md "Layers", Sean LAYERS-DEPTH a = flat), copying
  ash-template `e8ed190`. Ordering inside one picture (the world cube, the
  home hero, a book on Literature, a product tab's foil) keeps its own numbers.
  No window on regents.sh opens over another window today, so none moved to a
  popover. New checks in `platform/test/browser/layout.spec.ts`: "on a phone, the
  open menu and side panel cover the page, and the account's note sits over
  them" (fails on `8278c549`, the note behind the panel) and "the first Tab
  shows Skip to content over the header" (1280 and 390). WebKit not run on the
  Mac.

## 2026-10-27 — Every address on Stake and Redeem opens and copies in full

- Stake's "What is not circulating" window, Stake's and Redeem's Verification lists, the
  wallet each panel acts for, the notes that name a wallet when the wrong one is open, a
  sent stake for someone else (in the activity list and its receipt), the Buy Credits
  window's paying wallet and each agent under "What your agents may spend" on Account now
  show each address the way every Regent page does: a short form that opens the full
  address, a copy icon and a link to Basescan. The wallet on Stake's panel keeps its own
  letters instead of being shown in capitals.
- In the activity list, an address in a step's title keeps its usual size and colour,
  including when the step did not go through.
- A browser walk of Stake and Redeem at computer and phone widths, signed out and signed
  in, with the Buy Credits window open, now fails if any address there is printed as
  plain text.

## 2026-10-27 — Staking for someone else shows their whole address

- When you stake for a different address, the warning in its window now shows
  every character of the wallet that will receive the stake, wrapping onto the
  next line where it must, with a copy icon and a link to Basescan after it, so
  you can check it against what you meant to type.
- Once you confirm, the choice above Amount reads "Rewards go to" with the
  address on the line under it: its short form, which opens the full address,
  and a copy icon, with Change beside it. Both copy icons copy the whole
  address.
- Release record: the warning uses design-system `804c7521`'s full address form
  and the row its compact form; Stake and Redeem drop their own letter-case
  rules for addresses, which the shared component now applies itself. New
  checks: `platform/test/browser/stake.spec.ts` "Stake shows the other address
  in full in the warning and compact under Rewards go to" (signed out and
  signed in, light and dark, 1280, 390 and 320; fails on `e30cb130`) and
  `platform/test/regents_web/stake_live_test.exs` "STAKE_FOR_SOMEONE". WebKit
  not run on the Mac.

## 2026-10-27 — The warning's tick box reads clearly aloud

- In the window for staking for someone else, a screen reader now reads the
  warning's tick box as the warning itself, with the receiving address read
  once. Before, it also read out "Copy the full address" and "Open on
  Basescan" in the middle of the sentence. Pressing the warning's words still
  ticks the box, and the window looks the same.
- Release record: the warning is no longer one `<label>` around the address
  component's copy button and Basescan link; the words before and after the
  address are two labels for the box, the address sits between them, and the
  box takes the sentence as its name. The walk "Stake shows the other address
  in full in the warning and compact under Rewards go to" now also fails on any
  button or link inside a label on /stake and on any other name for the box
  (both fail on `cc8c5613`). WebKit not run on the Mac.

## 2026-10-28 — Visit lines and the sign-in log fix held back for Sean's answer

- The visit lines with the Global Privacy Control rule (`59154547`) and the sign-in log
  fix (`38a95149`), both entries above, are taken out of this release so the ordinary work
  above them can go out now. Both touch areas that wait for Sean's letter (VISITS-RELEASE).
  They come back as one revert of this commit once he answers. No database changes.

## 2026-10-28 — v236 release record

- v236 runs `ac923423`: Pair New Agent points to the agent choices (`810864f3`),
  regents-cli 1.10.19 on every agent page and the home page's command-line line
  (`8278c549`), design-system `804c7521` with the shared layer places and the "Skip to
  content" link (`75915c59`), every address on Stake and Redeem drawn with the address
  component (`50c1dfcd`, `e30cb130`), the full and compact address forms on Stake
  (`cc8c5613`, `7a5baeba`), and the visit lines and sign-in log fix held back
  (`ac923423`). The rollback is v235 (`0a046b55`). No database migrations in the range.
  Ordinary release under AUTONOMY-RULE a, under the shared-database lock.
- Checked before release: server tests 578 (one property check), JavaScript 242, browser
  walk 121/121; required fixes clean against ash-template; command list ok against
  regents-cli `02f89615`.
- Live checks: one machine runs `ac923423` (image label `main-ac923423d139`), /healthz
  200. /, /stake, /redeem, /account, /start and /docs load in headless Chromium at 1280
  and 390 wide with no page errors and no sideways scroll; the home page shows "Connect
  your agent from the command line"; the first Tab on /stake and /account shows "Skip to
  content"; no address on those pages is printed as plain text. WebKit not run on the Mac.

## 2026-10-27 — An agent asking who it is gets its answer again

- An agent asking Regents who it is (`regents protocol agents whoami`, or the
  regents_agent_whoami tool) gets its answer again, instead of an error. The answer says
  whether it is paired, what it may do here in that state and its next step: reading the
  public pages and docs; once paired, also reading its person's account, name claims,
  staking position, Credits and Points. It never uses the wallet, changes the account,
  pairs other agents or spends Credits.
- The published API description (`/openapi.json` and `/api-contract.openapiv3.yaml`) now
  describes that answer as it really is: `status`, `allowed` and `next_step`, with no
  `effective_access` field. An agent checking the answer against the description no longer
  finds a mismatch.

## 2026-10-28 — Visits counted, quieter sign-in, and agents can ask who they are

- regents.sh counts its own visits again, so we can see which pages people find and use.
  A browser that sends Global Privacy Control is never counted that way. The privacy
  policy says so, and its effective date is now 28 October 2026.
- Signing in, refreshing and signing out no longer leave a warning in the site's logs.
- Release record: brings back `59154547` and `38a95149` by reverting `ac923423` (Sean,
  VISITS-RELEASE a, 28 Oct 06:58Z), with the privacy date moved to the release day, and
  ships the who-am-I fix and its published description (Sean, WHOAMI-FIX a).

## 2026-10-28 — v237 release record

- v237 runs `16454a74`: whoami answers again with the template-shaped `allowed` config
  (`dd73f5ae`) and its real answer shape in the API contract (`df18636d`); the visit
  lines and the sign-in log fix return, with the privacy effective date moved to 28
  October (`16454a74`). The rollback is v236 (`ac923423`). No database migrations in the
  range. Sean's letters 28 Oct 06:58Z: WHOAMI-FIX a and VISITS-RELEASE a; Sentinel asked
  for main to ship 07:10Z. Released under the shared-database lock.
- Checked before release: server tests 591 (586 tests, five property checks), JavaScript
  242, browser walk 127/127; required fixes clean against ash-template `e9a5fba`; command
  list ok against regents-cli `02f89615`.
- Live checks: one machine runs `16454a74` (image label revision), /healthz 200; a signed
  whoami from a paired agent answers `paired` with its allowed list, an unsigned one
  answers 401 with the missing headers; /privacy shows October 28, 2026; arrival lines
  appear in the logs; /, /privacy and /stake load in headless Chromium at 1280 and 390
  wide with no page errors and no sideways scroll. WebKit not run on the Mac.

## 2026-10-28 — The home page in two columns of panels

- The home page now reads as two columns of flat panels under the same header,
  one column shorter than the other. The first holds the mission in one sentence
  and the four products, each with its drawing on a tile of its colour, what it
  does in a line and a link to its site. The second holds how it works (one
  sign-in for agents, WebMCP Tools and regents-cli, staking $REGENT for a share
  of the lab's USDC revenue), three principles, and the hero with its cube as
  the third panel. On a phone the panels stand in one column, the shorter
  column's panels first.
- The hero keeps everything it had: Enter App, WebMCP Tools, the command-line
  line, the six worlds and the cube, now in the middle of its own panel. The
  words sit above the cube's stage instead of over it.
- The copy of the home page that agents read says the same things in the same
  order as the page.
- Release record: panels are design-system sheets (`Regent.Structure.panel`,
  four cut corners) on the page ground; the product cards and the how-it-works
  steps are cards ruled off on their sheet. The cube's stage now follows the
  width of its panel rather than the window. Browser checks updated where the
  layout changed: the hero's words above the stage, the worlds' rows read from
  the hero's width, and the hero scrolled into view before its checks. No
  database changes. WebKit not run on the Mac.

## 2026-10-28 — Redeem and Stake fit the narrowest phones

- On Redeem, the first button now reads "Connect wallet", so it no longer runs
  out of room on a 320-wide phone.
- On Stake, below 360 wide the Buy and chart links each take their own row
  instead of cutting their words short.
- Release record: redeem_live.ex intro button label; stake.css one-column token
  links under 22.5rem; the Redeem browser check now finds the intro button
  inside its own actions, since the connect panel has a button of the same
  name. Checks: 591 Elixir, 242 TypeScript, 127 browser, all passed. No
  database changes. WebKit not run on the Mac.

## 2026-10-28 — v238 and v239 release record

- v238 runs `d58a8dbc`: the home page in two columns of panels, the hero third in the
  second column. Rollback v237 (`16454a74`). No database migrations. Sentinel 07:46Z read
  v238 healthy: signed who-am-I works, unsigned refused, no errors kept.
- v239 runs `d791de80`: the Redeem intro button reads "Connect wallet", and the Stake token
  links take a row each below 360 wide. Rollback v238 (`d58a8dbc`). No database
  migrations.
- Checked before v239: server tests 591 (586 tests, five property checks), JavaScript 242,
  browser walk 127/127.
- Live checks on v239: the machine's image label is `d791de80`; headless Chromium on
  /redeem and /stake at 320 and 390 wide shows no sideways scroll and no cut-off button
  or link; the Redeem intro button reads "Connect wallet"; the Stake Buy and chart links
  stack at 320 and sit side by side at 390. WebKit not run on the Mac.

## 2026-10-28 — Agent skill: picking a product and checking back

- /skill.md now helps an agent pick the right Regent product for its person's goal
  (`regents protocol products list` or `regents_products`), lists every account read
  beside its command and browser tool, and says how often to check back: account, name
  claims and Points daily, Credits before each spend decision, staking daily and once
  after the person acts.

## 2026-10-28 — A browser that asks not to be tracked starts no visit

- When a browser sends Global Privacy Control, the site sets no visit cookie and none
  of its pages, tool calls or reports carries a visit, so nothing groups its activity
  into one visit. Before, only the lines for where a visit came from and how far it got
  were left out; the visit itself was still kept.

## 2026-10-28 — v240 release record

- v240 runs `787b0e05`: a browser that sends Global Privacy Control starts no visit (no
  `_visit` cookie, no visit on its pages, tool calls or reports), and the agent skill page
  update `db98e9c3` from another lane. Shipped on its own ahead of the template rollout,
  on Sean's 08:24Z answer. Rollback v239 (`d791de80`). No database migrations.
- Checked before v240: server tests 592 (587 tests, five property checks), JavaScript 242,
  browser walk 125/127 with the other two passing on a rerun (load timeouts, machine load
  about 240), required fixes all present.
- Live checks on v240: the machine's image label is `787b0e05`; headless Chromium over /,
  /stake and /redeem gets the `_visit` cookie and the visit tag without Global Privacy
  Control, and neither with it. WebKit not run on the Mac.

## 2026-10-28 — The site says which version it runs

- Agents and site checks read the browser tool list at `/capabilities.json`, which now
  also names the commit and release this site runs, the same way every Regents site
  does. `/capabilities` is gone.
- The check-in command is `regents protocol agents status`, the name the other Regents
  sites use; `agents me` is gone.
- Release record: `build` comes from `SOURCE_COMMIT` and `FLY_IMAGE_REF` at boot
  (`config :regents, :build`), following ash-template's capabilities document and
  control rollout 2026-10-28-live-commit. The served document stays the tool manifest
  plus `build`; the template's per-operation rows are not adopted here. OpenAPI and
  YAML contract move to 4.0.0. No database changes.

## 2026-10-28 — Home page review fixes

- Keyboard users reach the six "Visit" links in the cube, and the list shows as soon as
  one of its links has focus, even before the cube has drawn.
- The home page has a "Skip to content" link, as every other page does.
- Keyfleet is shown as available now, and the "One token, not equity." principle names
  Keyfleet beside Autolaunch and Patchbay as sending part of what it earns to stakers.
- With less motion asked for, or without scripts, the list of worlds on a narrow stage
  shows in full instead of scrolling inside its box.
- Release record: from the adversarial review of v238. world_cube.css hides the
  not-yet-drawn list with opacity only (no `visibility: hidden`), shows it on
  `:focus-within`, and lets the narrow stage grow under `prefers-reduced-motion:
  reduce` or `scripting: none`; home_live.ex adds the skip link and `main#home-content`,
  marks the three Keyfleet items live and updates the principle. Kept as they were:
  the shared footer's "What agents can do here" label (the template chief is
  renaming it on every site at once) and the narrow cube layout inside the
  desktop hero panel.

## 2026-10-28 — Review fixes before the next release

- A browser that asks not to be tracked also loses a visit cookie it was given earlier.
- Request limits no longer fail for some callers; a stuck limit had refused them with an error.
- The cube's list of worlds can be clicked once a keyboard has shown it.
- Keyfleet's three rows on the home page link to its live pages.
- Keyfleet's browser tools are read from the address Keyfleet now uses.
- The Buy Credits window and the book tips sit flat on the page, with a border and no shadow.

## 2026-10-28 — Agents install the newest command line

- The start page, agent guide, docs and llms.md point agents at regents-cli 1.10.20,
  which reads agent status with `regents agents status`.
- The web server moves to Bandit 1.14.1, which closes a memory-use weakness in how it
  reads uploads sent in many tiny pieces (EEF-CVE-2026-116078), as ash-template did.
- Release record: v241 = review fixes 9a4c815b..21a1eeea plus this pin. agent_start.ex,
  agents.md (source commit 0e3768f5b92fe8210fb00fea0053bcb5e9c2afaf, wheel SHA256
  55b242b41a86e4bd1952e1edb93e31e5cd718186e735867d4b276243f96179ad), docs.md, llms.md
  and the Makefile's REGENTS_CLI_REV move from 1.10.19. No database changes. Rollback:
  v240 787b0e05.

## 2026-10-28 — Newest shared sign-in and wallet library

- Each agent keeps its own key folder, and an agent's check-in no longer loses its notifications.
- Every Stake and Redeem wallet step ends with Regent's Base builder code, so Base credits Regent for it; the contracts ignore it.
- The Credits card purchase table comes with the library, as on every Regents site; buying Credits by card stays off.
- Correction to "Review fixes before the next release": Keyfleet's three rows on the
  home page never showed links. The home page's Keyfleet room and the /keyfleet page
  draw their own panes, so the three links were in data no page draws. They are
  removed; Keyfleet's rows still read "Available now".
- Release record: v242 = elixir-utils 14013e42 (template v124's pin) on v241 206f8c1f,
  with step and release tests following it and a two-minute limit on the twelve-state
  Stake walk. The library's Credits change `20261027170554_card_purchases` is a shared
  change: Sean's "2. a" (28 Oct 15:45Z) allows checking for the table and adding it
  only if missing. Rollback: v241 206f8c1f.

## 2026-10-28 — Regents v241 and v242 released

- v241 (`206f8c1f`) went live as Fly v241 at about 17:28Z: the review fixes, agents
  on regents-cli 1.10.20 and Bandit 1.14.1. The rollback is v240 (`787b0e05`).
- v242 (`599de2bb`) went live as Fly v242 at about 17:43Z: elixir-utils 14013e42 on
  Sean's "1. a" (28 Oct 15:45Z). The rollback is v241 (`206f8c1f`).
- The release step (`/app/bin/migrate`) succeeded, so the shared Credits change
  `20261027170554_card_purchases` was already in production's ledger;
  `migrate-shared` was not run and was not needed (Sean's "2. a" allowed it only if
  the table was missing).
- Before release, on each commit: 593 server tests, 242 script tests, 127 browser
  tests, required fixes clean.
- Live checks after each release: one machine on the new image with its health check
  passing; `/capabilities.json` reports the commit; `/`, `/stake`, `/redeem`, `/docs`,
  `/app` and `/start` load in headless Chromium at 1280 and 390 wide, light and dark,
  with no errors and no sideways scroll. WebKit not run on the Mac.

## 2026-10-29 — Account menu, and Chrome's WebMCP trial

- The account's button at the top right opens a small account menu on every page,
  as on every Regent site: the person's picture, name and wallet, their three most
  recently active agents with Manage, Pair New Agent, Manage Account and Sign out.
  It replaces the side panel, and the cookie that remembered whether the panel was
  open is gone.
- The Account page takes the layout every Regent site shares: the names and
  connected accounts first, then the account card and the agents, then Pair New
  Agent beside Credits and the account's details. Pair New Agent is there and
  nowhere else; every Pair New Agent link, the menu's and the start page's included,
  leads to it, and the keyboard starts on the agent choice.
- On a phone, the open navigation menu leaves the page behind it still. On the
  narrowest phones the Credits balance moves from the header into the account menu.
- Sign out closes the account menu, so a note saying it couldn't finish shows under
  the account button instead of behind the menu.
- Every guide, tool description and error hint that sent agents' people to the side
  panel now sends them to Pair New Agent on their Account page.
- Every page and answer carries Chrome's WebMCP origin-trial token for
  https://regents.sh (valid until 30 Mar 2027), so Chrome lets browser agents use the
  tools regents.sh's pages offer.
- Claude Duet's picture shows for Claude agents, from design-system 3134bab0.
- Libraries: design-system 3134bab0, elixir-utils 9da44bdc (no database changes).

## 2026-10-29 — Agent parity table

- Add docs/agent-parity.md: every action a person can do on regents.sh, with its five agent
  surfaces (page, WebMCP, hosted MCP, Claude connector, CLI) and the gap for each
  missing one (39 actions, gaps R1 to R16). Docs only; nothing on the site changes.

## 2026-10-29 — Regents v243 released

- v243 (`b0630139`) went live as Fly v243 at about 08:46Z: the account menu, Chrome's
  WebMCP trial token, Duet's picture and the agent parity table. No database changes.
  The rollback is v242 (`599de2bb`).
- Before release: 596 server tests, 242 script tests, 138 browser tests, the CLI
  command check and required fixes (ash-template cb75f6be) clean.
- Live checks after release, headless Chromium at 390 and 1280, light and dark:
  `/`, `/stake`, `/account`, `/start` and `/docs` load with no errors, no sideways
  scroll and no side panel, and every one carries the `origin-trial` token and
  `permissions-policy: tools=(self)`. Duet's picture is served. The signed-in menu and
  the Duet tile were not checked live (that needs a sign-in). WebKit not run on the Mac.

## 2026-10-29 — Account is the same page on every Regent site

- `/account` is now the shared Account page every Regent site has, starting in
  ash-template: your profile, your Credits, your agents and Pair New Agent, and your
  public display name, which you can now change from the page.
- Account has five tabs: Account, Points, Credits, Wallets and Connections. Wallets and
  Connections each have their own page (`/account/wallets`, `/account/connections`).
- Your Regent names and claiming a new one move to their own page, `/names`, in the
  left menu.
- What your agents may spend moves to the Credits tab, under the history.
- An agent's picture is set in its window on the Account page, as before.
- Libraries unchanged: design-system 3134bab0, elixir-utils 9da44bdc (no database
  changes).

## 2026-10-29 — Chain reads that fail are counted for Sentinel

- Every chain read that gets no answer (a node error, a refused request, a timeout or a
  dropped connection) is now counted on the private metrics listener as
  `health_chain_request_failures_total`, by method, kind of failure, chain and the part
  of the site that asked (`wallet`, `wallet_steps`, `staking`, `points`, `redemption`),
  in the same words as ash-template. Sentinel reads it beside the other health numbers.
- regents.sh sends nothing from a wallet of its own, so it reports no unconfirmed sends.

## 2026-10-29 — Agent refusals link to their help page

- An agent refused as `agent_not_paired` or `person_not_here` now reads
  "Help: https://patchbay.help/errors/<code>" at the end of the hint, at check-in and
  at every other signed request, in the same words as ash-template (2362ad83). The
  contract examples say the same.
- Libraries: elixir-utils 9539469f (the check-in refusals), no database changes.

## 2026-10-29 — Regents v245 and v246 released

- v245 (`7912758d`) went live as Fly v245 at about 18:42Z: chain reads that fail are
  counted for Sentinel. The rollback is v244 (`5bdfc471`).
- v246 (`e5c36148`) went live as Fly v246 at about 18:50Z: agent refusals link to their
  help page, elixir-utils 9539469f. The rollback is v245 (`7912758d`). No database
  changes in either.
- Before release: 600 server tests, 252 script tests, 139 browser tests (one Redeem walk
  timed out under load in the v246 run and passed three times out of three alone), the
  CLI command check, identity and required fixes (ash-template 74403fb1) clean.
- Live checks after release, headless Chromium at 390 and 1280: `/`, `/stake`,
  `/account`, `/names`, `/redeem` and `/docs` load with no errors and no sideways
  scroll; `/openapi.json` carries both help links. A refused agent request was not sent
  live (that needs an unpaired agent's signature). WebKit not run on the Mac.

## 2026-10-29 — Regents Cloak pages

- New `/cloak` page: "The private agent stack, ready to run." Download for Mac stays
  off with "Coming soon" beside it until the first signed release exists; Set up with
  your agent opens the guide. Six protections are shown as Planned, with the limits
  beside them.
- New `/cloak/guide`: the setup steps an agent follows, what only the owner does
  (macOS prompts, funds, recovery, new files or tools), the rules and the limits. Agents
  get the same guide as Markdown at the same address. Install commands arrive with the
  first signed release.
- Cloak joins Products in the side panel, the sitemap and llms.txt. No database
  changes.

## 2026-10-29 — Regents v247 released

- v247 (`194a16f6`) went live as Fly v247 at about 19:56Z: the Regents Cloak pages,
  /cloak and /cloak/guide, with the download off and "Coming soon" beside it (Sean,
  "1. a", 19:30:58Z). The rollback is v246 (`e5c36148`). No database, secret or library
  changes.
- Before release, on the exact tree: 602 server tests, 252 script tests, 141 browser
  tests, required fixes, CLI and identity checks all clean.
- Live at 390 and 1280: /, /cloak, /cloak/guide, /stake and /docs answer 200 and fit;
  the download is disabled with "Coming soon", all six protections read "Planned", and
  "Set up with your agent" opens the guide. /cloak/guide answers Markdown to
  `Accept: text/markdown`; llms.txt and the sitemap list both pages. 1 of 1 checks pass.

## 2026-10-29 — Regents Cloak wording

- The Cloak protections read Private rewriting, Private payments, Separate chats,
  Private network, Decoy traffic and Contained agent. Two lines now claim only what the
  spec promises: requests are routed through a private network, and conversations are
  kept apart. The page no longer names the technology; the guide for agents still does.
- New limit: until every release passes its tests, some programs may connect without a
  private network. The release line now reads "Each protection must pass its tests
  before release."

## 2026-10-29 — Agents read every site page

- The `regents_about` browser tool now reads every page that has words to read, as
  Markdown: about, docs, start, contact, refunds (`/credits/refunds`), privacy, terms
  and cloak (`/cloak/guide`). Before, it read only about and docs. Closes parity gap R13.
- `/credits/refunds` answers Markdown to `Accept: text/markdown`. The page and agents
  read the same text, so the two never differ. No database changes.

## 2026-10-29 — Regents v248 and v249 released

- v248 (`8d6e2e63`) went live at 20:39Z: the Cloak page claims only what the spec
  promises (six protections, five limits, no Tor on /cloak). The rollback is v247
  (`194a16f6`).
- v249 (`3580b4a7`) went live at 20:49Z: `regents_about` reads every page with
  words to read, and /credits/refunds answers Markdown (R13). The rollback is v248
  (`8d6e2e63`). No database, secret or library changes in either release.
- Live at 390 and 1280: /, /cloak and /cloak/guide answer 200 and fit; /cloak shows the
  six headings, five limits, a disabled download and six "Planned". The eight
  `regents_about` pages answer `# ` Markdown to `Accept: text/markdown` and list their
  Markdown copy in the page head; the live browser bundle maps refunds and cloak to
  their pages.

## 2026-10-29 — Every window in the shared cut-corner frame

- Buy Credits, Agent tools, the stake supply, stake value and payout address windows,
  the transaction receipt and the Paper Pro Daily prompt now open in the shared window
  frame (`Regent.Structure.dialog`), as the template's do: cut top-left and bottom-right
  corners, square marked corners, and the shared dimmed page behind. Each keeps its
  width; contents scroll inside the frame.
- Agent tools keeps its night colours on the frame and loses its blurred backdrop.
- Buy Credits takes the template's frame padding, so its close button sits in the
  frame's corner; its phone-only sizes are gone because the frame sizes itself.
- No database changes. The design-system pin stays at `3134bab0`.

## 2026-10-29 — Regents v250 released

- v250 (`db4c6239`) went live at 21:08Z: every window in the shared cut-corner frame
  (Buy Credits, Agent tools, the stake windows, the transaction receipt and the Paper Pro
  Daily prompt), from the design chief's `43cf7344`. The rollback is v249 (`3580b4a7`).
  No database, secret or library changes.
- Before release, on the exact tree: 604 server tests, 252 script tests, 141 browser
  tests, required fixes, CLI and identity checks all clean.
- Live at 390 and 1280, light and dark: the stake supply window, the Paper Pro Daily
  prompt and Agent tools open in the shared frame, fit the screen, close with Escape, and
  the pages have no sideways scroll or console errors.

## 2026-10-29 — Home page: hero top right, held in view

- On a wide screen the hero (title, buttons and the worlds cube) now stands top right
  and stays in view while Mission, Products and How it works scroll past it on the left.
  Sheets that start below the fold settle in the first time they come into view.
- On a phone the hero comes first, then the sheets.
- With reduced motion, without scripts or in a window under 40rem tall, the hero
  scrolls with the page and grows to everything it holds.
- Principles is gone from the page and from its agent copy, which now reads in the
  page's order.
- A new Staking box under Products says what staking $REGENT earns and links to
  /stake; How it works keeps its other two steps.
- Keyfleet has a new drawing, a key leading a small fleet, on the home page and the
  product Overview. The old coin drawing now marks the Staking box.
- No database, secret or library changes.

## 2026-10-30 — Regents v251 released

- v251 (`f462b2f4`) went live at 00:39Z: the home page hero stands top right and stays
  in view, Principles is gone, a Staking box links to /stake, and Keyfleet has its new
  drawing. The rollback is v250 (`db4c6239`). No database, secret or library changes.
- Before release, on the exact tree: 605 server tests, 252 script tests, 143 browser
  tests, required fixes and CLI checks all clean. Identity and contracts are untouched.
- Live at 1440, 1280, 390 and 320: the hero holds its place top right while the page
  scrolls on desktop, a phone reads the hero first, Staking links to /stake (which
  answers), there is no sideways scroll and no console error.

## 2026-10-30 — Home page: Mission box in plain words

- The Mission box now leads with "Regents Labs" in the title face, then one plain
  line: "We build tools for people and their agents. REGENT stakers share in the
  revenue." The long sentence with bold words is gone, along with the code that
  bolded words inside it. The agent copy says the same.
- No database, secret or library changes.

## 2026-10-30 — Regents v252 released

- v252 (`a15edd32`) went live at 00:50Z: the Mission box shows "Regents Labs" and one
  plain line. The rollback is v251 (`f462b2f4`). No database, secret or library changes.
- Before release, on the exact tree: 606 server tests, 252 script tests and 143 browser
  tests clean.
- Live at 1440, 390 and 320: the box shows the name and the line with no bold words, the
  Markdown copy of the page says the same, no sideways scroll and no console error.

## 2026-10-30 — Agent contract 4.0.1: refusals as the site answers them

- The OpenAPI JSON and the YAML contract listed a check-in from an unpaired agent as
  `404 not_paired`; the site answers `403 agent_not_paired`. The check-in's 403 now covers
  both `agent_not_paired` and `person_not_here`, with the site's own words in the examples.
- Pairing's 400 now lists `invalid_name` (a name that is empty, over 80 characters or holds
  hidden characters) beside `pairing_failed` and `harness_unknown`, and the
  `pairing_failed` example uses the site's hint.
- llms.txt, agents.md, the agent start page and /docs say the same; /docs Changes has the
  entry. Contract version 4.0.1. The site's answers do not change.
- No database, secret or library changes.

## 2026-10-30 — Home page: orange tools window, five sites, hover on every control

- The WebMCP tools window is orange (Tangerine Tango) instead of green.
- "Copy all Regents WebMCP tools" read 4 of 5 sites: Techtree moved its tool list to
  `/capabilities.json` and the site still asked the old address, which now answers 404.
  It now reads Techtree's new address, and the line reads "N tools from 5 sites".
- Every link and button on the home page answers a pointer: the brand dims, the header
  icons, the footer links and the command-line link turn blue, the outlined buttons (WebMCP
  Tools, the product and guide links) take a faint wash, and the $REGENT menu rows lighten.
- No database, secret or library changes.

## 2026-10-30 — Regents v254 released

- v254 (`ea427af8`) went live at 15:56Z: the orange tools window, "252 tools from 5 sites"
  and the home-page hovers. The rollback is v253 (`9f10a961`). No database, secret or
  library changes.
- Before release, on the exact tree: 606 server tests, 252 script tests and 143 browser
  tests clean. Live at 1440 and 390: accent `#FF5B19`, all five sites read, the WebMCP
  Tools button answers a pointer, no sideways scroll and no console error.

## 2026-10-30 — Docs and About in the side menu; Contact folded into About

- The side menu lists Docs and About Regents Labs under Reading, between Daily Research
  and AI & SCIFI.
- Everything the Contact page said (help, privacy requests, legal questions, security
  reports, product information) is now the Contact section of About. `/contact` is gone
  and answers the not-found page; the footer, the page header on Docs and About, llms.txt,
  /docs, the home page's Markdown, the sitemap, security.txt's Policy and the OpenAPI
  contact all point at About.
- The `regents_about` browser tool no longer takes `contact`; its About description says
  About covers how to reach us. /docs records the change.
- No database, secret or library changes.

## 2026-10-30 — The lab's name stands once, top left

- "Regents Labs" and "The community-owned agentic product lab" are gone from the cube's
  panel, which now opens on Enter App, WebMCP Tools and the command-line link above the cube.
- The name stands once, top left, as the page's heading in the Mission panel, over its
  one plain line. On a phone the name comes first, then the cube's panel, then the rest.
- The home page's Markdown opens the same way: the name, the plain line, then the links.
- A page check fails if the home page ever sets words in bold again.
- No database, secret or library changes.

## 2026-10-30 — Regents v256 released

- v256 (`42467c4d`) went live at 16:42Z: "Regents Labs" stands once, top left, as the page's
  heading; the cube's panel opens on its buttons; the bold-word page check. The rollback is
  v255 (`cf82440c`). No database, secret or library changes.
- Before release, on the exact tree: 607 server tests, 252 script tests and 143 browser
  tests clean. Live at 1440, 1280, 390 and 320: one heading, "Regents Labs", in the Mission
  panel; the cube's panel reads only Enter App, WebMCP Tools and the command-line link; no
  bold words; on a phone the name comes before the cube's panel; no sideways scroll and no
  console error. The home page's Markdown opens with the name and the plain line.

## 2026-10-30 — Home page: the Regents crown in Staking

- The Staking panel on the home page shows the Regents crown, the same one as the top
  left, where the $ coin drawing was.
- No database, secret or library changes.

## 2026-10-30 — Regents v257 released

- v257 (`630474ba`) went live at 17:28Z: the Regents crown in the home page's Staking panel.
  The rollback is v256 (`42467c4d`). No database, secret or library changes.
- Live at 1440 and 390: the crown loads in the tile, no sideways scroll, no console error.

## 2026-10-30 — Docs rebuilt as a docs section

- /docs is now a real docs section: a top bar with search and Ask AI, tabs for Start,
  API, Agents, Account and Reference, a sidebar with folding sections, a breadcrumb, a
  large title with a one-line description, Copy for LLM, View as Markdown and Set up
  agent, an On this page list that follows the reader, and previous and next links.
  Light and dark, phone and desktop; on a phone the sidebar opens from Menu.
- The one long page is now thirteen pages: Overview, Limits, Errors, Products,
  Reading, Profiles, Pairing, Signed reads, WebMCP, Claims, Staking, Contracts and
  Changes. Each answers `Accept: text/markdown` at its own address and is in the
  sitemap and llms.txt.
- `regents_about` reads each docs page by name (`docs-pairing` and so on); `docs` is
  the overview. The CLI is unaffected.
- Search runs in the page from the same words the pages show; `/` or Cmd/Ctrl+K
  opens it. Code blocks have a copy icon. No database, secret or library changes;
  adds Floki to the platform's own dependencies (it was already locked).
- Corrected refusals in the docs, llms.txt, agents.md and the agent start page: a
  check-in from an unpaired agent answers `403 agent_not_paired` (it said `404
  not_paired`), pairing can answer `400 invalid_name`, and stake reads answer `429
  rate_limited` past the Base reading budget of 30 a minute. Signed reads now list
  their claims paging and every refusal.

## 2026-10-30 — Regents v258 failed, v259 and v260 released

- v258 (`3a397286`, the docs rebuild) failed at 17:51Z at Fly's release step, after the
  migration step finished cleanly. Live stayed on v257. The same image went out again as
  v259 at 22:11Z without a fault. Its rollback is v257 (`630474ba`).
- Live on v259: all 13 docs pages answer 200, with no console error, at 375 and 1280.
- v260 (`71ef1ab2`) went live at 22:20Z: on a phone the docs page buttons wrap instead of
  running 16px past the margin. The rollback is v259 (`3a397286`). No database, secret or
  library changes.
- Live on v260 at 360, 390, 414 and 1280, light and dark: the buttons end inside the text
  column, there is no sideways scroll and no console error.

## 2026-11-01 — Regents v261 released

- v261 (`8e9729d3`) went live at 00:14Z: phoenix_html 4.3.0 to 4.4.0 (EEF-CVE-2026-117645),
  lock only. `make check-platform` exit 0 (609 server tests, 252 script tests, 147 browser
  walks, Chromium only); `make check-required-fixes` exit 0. No database, secret or other
  library changes. The rollback is v260 (`71ef1ab2`).
- Live on v261: `/capabilities.json` reports commit `8e9729d3` and image
  `main-8e9729d3754d`; `/`, `/docs`, `/stake`, `/account`, `/agents.md` and `/healthz`
  answer 200.

## 2026-11-02 — Regents SIWA v2 window row (branch `regents/siwa-v2-1102`)

- Built on main `9e7ea0ef` (= live v261, `8e9729d3` image) for the SIWA v2 window; it ships
  in the window, not before. The rollback is v261 (`8e9729d3`).
- `platform/mix.exs`, `platform/mix.lock`, `identity/mix.exs` and `identity/mix.lock`: every
  elixir-utils package moves to `64475364` (SIWA contract v2: every signed request names the
  site it is for), from `9539469f` (platform) and `a8b83589` (identity). Only the pin lines
  change in the locks. `regent_credits` is marked `override: true`, as in ash-template,
  because `regent_payments` at that commit names it by a sibling path.
- regents-cli 1.10.22 (source `0b08d4a2`, wheel SHA256
  `89b661d2378e49750bf9538fb144a8d20797e7ea0fcc9e6c33a95753e8beda7a`), straight from
  1.10.20: the Makefile's `REGENTS_CLI_REV`, and the install lines in the agent start page,
  `agents.md`, `docs/pairing.md` and `llms.md`.
- Signed browser tools take only their input (agent_access at this pin: eu `5d6ccf6`,
  `6d0d40e`), ported from ash-template `d60c47cc` and `2269d897` as a hard cutover. In
  `platform/priv/tool_manifest.json` each signed tool's `input_schema` is its own input,
  `operation_input_schema` and `prepare_agent_request` are gone, and the descriptions say the
  browser host signs. `platform/assets/js/public_tools.ts` calls `execute(name, input)` and
  answers a `Refused` as the tool's answer. `agents.md`, `skill.md`, `docs/agent-parity.md`
  and the public `/docs/changes` page say so. New walk `platform/test/browser/page_tools.spec.ts`
  covers: input-only schema, no signer, a signer's refusal, and the exact signed bytes sent
  with no cookie.
- No regents code or test calls `sign_request` or `sign_authenticated_request`, so no
  helper changes. No database, secret or other library changes.
- make check, every part exit 0: server tests 609 (603 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template e8936e78, command list, identity 16, contracts 454
  forge tests with build and format. The contracts are main's, byte for byte; their
  submodule-record step needs a git checkout, so forge build, test and format ran
  directly.

## 2026-11-02 — Regents Agents page (/account/agents)

- SIWA v2 window, step 3: v262 (`9350ffa8`) went live 16:54Z from the template chief's row;
  the rollback was v261 (`8e9729d3`). `/account/agents` still answered 404, which this
  release closes (window rule 3).
- Agents and pairing move from `/account` to their own Agents tab at `/account/agents`,
  ported from ash-template `6fd34696` and `a0564ce2`, with the template's words and tips as
  they are today. New route, catalog entry and tab; `RegentsWeb.AccountSite`; the live
  update now follows `:account_agents`; `Regent.Account.agents_layout`. Pair New Agent, the
  account menu, `/start` and the guides lead there (`/account/agents#account-pairing`).
- Design-system `3134bab0` to `7a853f85` (agents_layout, the list's Paired heading, and
  `a5fe5c4`, `84642bc`, `a0affdc`), before Geist.
- "Account page" to "Agents page" wherever a line means pairing or agents: guides, agent
  start text, refusal hints, API contract (4.0.2, both copies), `cli/commands.json`,
  `cli/COMMANDS.md`, `docs/agent-parity.md`, `FEATURES.md`. Lines about the account's own
  name keep "Account page". Route handoff regenerated.
- A signed browser tool's refusal before sending now answers as the template does:
  `invalid_request`, the reason in words and in `details.reason`, a hint, and
  `network_error` when the site could not be reached. It replaces one catch-all
  `signed_request_failed`, which told an agent to check its input even on a network failure.
- No database, secret or elixir-utils changes. The rollback is v262 (`9350ffa8`).
- make check, every part exit 0: server tests 609 (603 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template `0b65960c`, command list ok, identity 16, contracts
  454 forge tests. Identity and contracts ran after the rest on the same tree: the first
  run stopped at identity on packages left installed from an earlier copy of this work;
  `mix deps.get` changed no tracked file.

## 2026-11-02 — Regents v263 released

- v263 (`502abe72`, image `main-502abe729f97`) went live about 17:25Z: the Agents page at
  `/account/agents`. The rollback is v262 (`9350ffa8`). No database, secret or elixir-utils
  changes.
- make check on this commit, every part exit 0: server tests 609 (603 tests, 6 properties,
  1 excluded), script tests 252, browser walk 151 in headless Chromium (WebKit not run on
  the Mac), required fixes against ash-template `0b65960c`, command list ok, identity 16,
  contracts 454 forge tests.
- Live on v263: `/capabilities.json` reports commit `502abe72`; `/openapi.json` reports
  4.0.2; `/`, `/docs`, `/stake`, `/account`, `/account/agents`, `/account/points`,
  `/account/credits`, `/account/wallets`, `/account/connections`, `/start`, `/agents.md`,
  `/llms.txt`, `/skill.md`, `/docs/changes` and `/healthz` answer 200. In a real browser,
  signed out, `/account/agents` shows the Agents tab selected and the sign-in line, with
  no console error.
- Not proven on the live site: `/account/agents` signed in, since no agent signs in to
  production. The browser walk proves it on this commit (list, pairing box and its link,
  account menu, at 1280, 390 and 320).

## 2026-11-02 — Released v264 (Autolaunch tool list address)

- Commit `fe7bd1a0`, image `main-fe7bd1a07060`, release v264, rollback v263 `502abe72`.
- regents.sh reads Autolaunch's tool list from `https://autolaunch.sh/capabilities.json`,
  after Autolaunch's v233 moved it there as a hard cutover. No migration; API stays 4.0.2.
- make check, every part exit 0: server tests 609 (603 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template ac0138d7, command list, identity 16, contracts 454
  forge tests with build and format.
- Checked live after release: capabilities.json commit `fe7bd1a0`;
  `/api/v1/site-tools/autolaunch` lists Autolaunch's tools, where it answered
  `site_unreachable` before; `/api/v1/site-tools` names no unreachable site; `/`, `/docs`,
  `/stake`, `/account`, `/account/agents`, `/start`, `/agents.md`, `/llms.txt`, `/skill.md`,
  `/docs/changes` and `/healthz` all 200.

## 2026-11-04 — Released v265 (stake page sentence)

- Commit `bfe8d087`, image `main-bfe8d0878843`, release v265, rollback v264 `fe7bd1a0`.
- The opening sentence on `/stake` is Sean's: "Stake REGENT to get a slice of all revenue
  from any Regents Labs product." No migration; API stays 4.0.2.
- make check, every part exit 0: server tests 609 (603 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template ac0138d7, command list, identity 16, contracts 454
  forge tests with build and format.
- The first release attempt was stopped from outside about a minute into its image build
  (23:50Z 3 Nov), before anything reached Fly's machine; the second finished at 02:27Z.
- Checked live after release: capabilities.json commit `bfe8d087`; `/stake` shows the new
  sentence and not the old; `/`, `/docs`, `/stake`, `/account` and `/healthz` all 200.

## 2026-11-04 — Released v266 (staking words, ash_sql 0.8.7)

- Commit `00f94d3c`, image `main-00f94d3c0de2`, release v266, rollback v265 `bfe8d087`.
- The home page, About page and page summaries use Sean's staking sentence and keep the 20%
  reward (his answer "2 a"). Hex retired ash_sql 0.8.4 for a security problem, which stops the
  audit in precommit, so the platform moves to 0.8.7. No migration; API stays 4.0.2.
- make check, every part exit 0: server tests 609 (603 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template ac0138d7, command list, identity 16, contracts 454
  forge tests with build and format.
- Checked live after release: capabilities.json commit `00f94d3c`; `/`, `/about` and `/stake`
  show the new words and none of the old; `/`, `/docs`, `/stake`, `/about`, `/account` and
  `/healthz` all 200.

## 2026-11-04 — Released v267 (packages to the template's list, sign-in libraries included)

- Commit `908621cd`, image `main-908621cd2d46`, release v267, created 2026-11-04T04:42:46Z,
  rollback v266 `00f94d3c`. No migration.
- Major moved: uuid override 11.1.1 → 14.0.3.
- Sign-in libraries, on the template's versions after Sean's sign-in there (TEMPLATE-SIGN-IN a):
  Privy 3.49.1 → 3.51.1, viem 2.57.7 → 2.57.16, @solana/kit 8.5.0 → 8.6.0,
  @solana-program/system 0.15.0 → 0.16.0, @solana-program/token 0.17.0 → 0.18.0.
- Other npm: @types/node 26.6.5 → 26.6.6, vitest 5.0.5 → 5.1.0, ws 8.22.0 → 8.22.1,
  axios 1.20.0 → 1.21.0, decode-uri-component 0.5.0 → 0.5.1, @modelcontextprotocol/server and
  core 2.3.1 → 2.4.0, follow-redirects to 1.16.2; esbuild 0.25.4 → 0.28.2.
- Platform Hex: ash_double_entry 1.0.19 → 1.1.1, ash_money 0.2.6 → 0.2.7, ex_money 6.2.1 → 6.3.0,
  ex_money_sql 2.1.0 → 2.2.0, fine 0.1.6 → 0.2.0, floki 0.38.4 → 0.38.5, igniter 0.8.4 → 0.8.5,
  lazy_html 0.1.13 → 0.1.14, localize 1.3.0 → 1.6.1, localize_sql 1.0.1 → 1.1.0,
  mdex 0.14.2 → 0.14.6, mdex_native 0.2.12 → 0.3.1, rustler_precompiled 0.10.0 → 0.10.1,
  sobelow 0.16.0 → 0.18.1, usage_rules 1.2.8 → 1.3.1, websock_adapter 0.6.0 → 0.7.0, every
  elixir-utils library 64475364 → c4a78d22.
- Identity: ash 3.37.0 → 3.37.2, ash_postgres 2.13.0 → 2.15.2 (closes EEF-CVE-2026-115627 and
  115635), ash_sql 0.8.3 → 0.8.7, crux 0.1.4 → 0.1.5, jose 1.11.12 → 1.11.13, spark 2.7.8 → 2.7.9,
  splode 0.3.2 → 0.3.3, regent_privy 64475364 → c4a78d22.
- `inline_code_attributes: false` at the three MDEx callers, with a regression test, because
  mdex 0.14.6 otherwise drops brace text straight after inline code.
- Stopped, with the newest beside it: design-system 7a853f85 (4c7bbaa5 comes in the Geist
  Serif release). Contract libraries stay at their pins because they are the frozen on-chain
  record: forge-std v1.9.7 (v1.17.0), OpenZeppelin 5.6.1 (v5.7.0), Safe v1.4.1 (v1.5.0),
  uerc20-factory v1.0.0 (v2.0.0), solady v0.1.26+13 (v0.1.26), solmate v6+ (v6),
  v4-core v4.0.0+12 (v4.0.0); v4-periphery and permit2 have no newer tag checked.
- Alerts: regents/154 fixed 04:35:55Z by this commit reaching main. regents/137-153, which
  include 137, 140 and 141, are dismissed as not used, because cli/packages/verify-runtime/uv.lock
  left main in 5307bf21. Open list read at 18:06Z: 0, so the push did not raise them again.
- `npm audit --omit=dev`: 20 high remain, mostly old zod under Privy's packages, under
  ZOD-OVERRIDE b at the time of this release. One zod (ZOD-WHOLE-TREE a) comes with Ecto 3.14.3.
- make check, every part exit 0: server tests 610 (604 tests, 6 properties, 1 excluded), script
  tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac), required fixes
  against ash-template edc91001, command list, identity 16, contracts 454 forge tests with build
  and format.
- Checked live after release: capabilities.json commit `908621cd`; `/`, `/docs`, `/stake`,
  `/about`, `/account`, `/account/agents`, `/start`, `/agents.md`, `/llms.txt`, `/skill.md`,
  `/docs/changes`, `/healthz` and `/api/v1/site-tools/autolaunch` all 200. In a real browser
  `/account` shows Sign in and `/stake` shows the new sentence and its figures, no console errors.
  Signed agent reads at 18:05Z as the Claude Code test agent 0x5ff2..d164: account, Credits
  balance, Points and staking position all 200.
- Not proven: a real Privy sign-in on regents.sh, which no agent can do. The release record was
  written at 18:10Z because the session waited on a prompt after the release.

## 2026-11-04 — Released v268 (Ecto 3.14.3, one zod, Geist Serif, strict headers on every answer)

- Commit `255a6ea4`, image `main-255a6ea43e15`, release v268, created 2026-11-04T19:15:44Z,
  rollback v267 `908621cd`. No migration.
- Moved, on template list commit `5cd1f0b6`: no majors. ecto 3.14.2 → 3.14.3 in both the platform
  and identity locks (ecto_sql 3.14.0 already there), zod to one 4.6.7 across the tree by override,
  design-system 7a853f85 → 4c7bbaa5. npm audit 20 high → 0.
- Exposure to the zod alert was read as a text search of our own code, not a run of the affected
  path. Dependabot alert 136 reads `fixed` at 19:11:08Z, on the push to main; open alerts 0.
- Also in it: Geist Serif everywhere with two font files, the Contact page folded into About
  (/contact answers 404), the template's strict headers on every answer including JSON and missing
  pages, "View Prompt" so that button fits, redrawn share pictures.
- Full `make check` exit 0 under `caffeinate -i -s`, Hex 2.6.0, 19:02Z to 19:10Z: server 612
  (6 properties, 606 tests, 1 excluded), scripts 252, browser 151 (headless Chromium; WebKit is not
  run on the Mac), required fixes, identity 16, contracts 454.
- Live: Fly shows v268 complete, capabilities.json commit 255a6ea4. /contact 404 with no Location.
  /api/v1/health and a missing page both carry nosniff, CSP, referrer policy, HSTS and permissions
  policy. Signed agent reads of account, Credits balance, Points and staking position all 200.
  Privy's window opened from /account at 1280, 390 and 320, whole and readable, no page errors.
  /, /stake, /paper-pro-daily, /about and /account at 1280, 390 and 320: Geist Serif, no sideways
  scroll, no page errors.
- Found by the live look at 320: "Copy Entire Page as Markdown" on /paper-pro-daily is cut at the
  button's edge. Fixed in the paper links release, not this one.
- Not proven: a real Privy sign-in on regents.sh, which no agent can do.

## 2026-11-04 — Released v269 (seven-day USDC figure by each block's own time)

- Commit `068e7fc4` (the fix is `eb7db55e`, merged onto main), image `main-068e7fc4025a`, release
  v269, created 2026-11-04T19:30:19Z, rollback v268 `255a6ea4`. No migration. No package moved.
- Ships before Base Denim activates on 5 Nov 18:00Z, when blocks go to five a second. The window's
  first block now comes from the chain's own timestamps, and the newest minute of recorded blocks
  (300) is replaced on each pass.
- Full `make check` exit 0 under `caffeinate -i -s`, Hex 2.6.0, 19:19Z to 19:27Z: server 619
  (7 properties, 612 tests, 1 excluded), scripts 252, browser 151 (headless Chromium; WebKit is not
  run on the Mac), required fixes, identity 16, contracts 454.
- Live: Fly shows v269 complete, capabilities.json commit 068e7fc4. /stake reads 605.522156 USDC
  for the last seven days, the same as just before the release, as it should be while blocks are
  still two seconds apart. Signed staking read: from-block 53213827, head 53516226, 302,400 blocks.
  Read from mainnet.base.org: block 53213827 is stamped 1793217001, the block before it 1793216999,
  and the cut-off is 1793216999, so the first block is the first one inside the seven days.
- Not proven: the figure at five blocks a second on the real chain, which starts only at
  activation. The tests cover that spacing. Read it again after 5 Nov 18:00Z.

## 2026-11-04 — Released v270 (paper short addresses, Share, paper-only previews)

- Commit `259f4e4d`, image `main-259f4e4d2770`, release v270, created 2026-11-04T20:16:31Z,
  rollback v269 `068e7fc4`. No migration. Sean's order: a Share icon on every paper, a shorter
  link, and previews carrying only "Daily Research Papers Reviewed by ChatGPT Pro", the title and
  the authors.
- `0ca107f6` is on main unchecked, superseded by `259f4e4d`. It was never released. A command that
  read the check's log also pushed, so it reached main at 19:56Z with make exit 2 (a Credo finding,
  which stopped the platform part before its tests). Main was checked only up to `e3d277ea` until
  `259f4e4d`. Two more full checks stopped before the clean one: one compile reference over the
  limit, and the open-routes list missing the new addresses. From then on, the push is a separate
  command after reading the log's last line.
- Full `make check` on `259f4e4d` exit 0 under `caffeinate -i -s`, Hex 2.6.0, 20:05Z to 20:13Z:
  server 622 (7 properties, 615 tests, 1 excluded), scripts 252, browser 151 (headless Chromium;
  WebKit is not run on the Mac), required fixes, identity 16, contracts 454.
- Defect in this release: every preview picture drew empty boxes. The server's text library found
  no fonts and ignored the fontconfig settings file. Window: 20:16Z to v271 at 20:33Z. The one case
  it affects: a preview fetched in that window showed boxes.
- Production reads, ssh + rpc on regents-sh-web: one font measure and one picture rendered in
  memory. No state changed. Separately, a name filter ran `/app/bin/bootstrap-staging` once at about
  20:19Z. It raised at its role check, which runs before any connection opens, so nothing changed.
  Commands against this app now name the script in full.

## 2026-11-04 — Released v271 (preview pictures in Geist Serif, address names the build)

- Commit `d15bc48c`, image `main-d15bc48c9fef`, release v271, created 2026-11-04T20:33:17Z,
  rollback v270 `259f4e4d`, whose pictures draw boxes, so a rollback for any reason goes to v269
  `068e7fc4` and takes the paper links with it. No migration.
- Each text draw is given the font file itself; the fontconfig file and its start-up setting are
  gone. The picture address carries the build commit (`share.png?v=<commit>`), so a scraper or
  browser holding an older picture fetches the new one after each release. The one-day cache stays.
  A post already shared keeps whatever its platform stored. The feed's title drops the site name.
- Full `make check` on `d15bc48c` exit 0 under `caffeinate -i -s`, Hex 2.6.0, 20:22Z to 20:30Z:
  server 622 (7 properties, 615 tests, 1 excluded), scripts 252, browser 151 (WebKit not run),
  required fixes, identity 16, contracts 454.
- Live: Fly shows v271 complete, capabilities.json commit d15bc48c. Pictures fetched from each
  page's own tag and looked at: feed, a paper with one author, a paper with eight authors
  ("et al."), all real Geist Serif at 1200 by 630. Unknown address and its picture answer 404.
  At 1280, 390 and 320: Share copies https://regents.sh/paper-pro-daily/b879e39c, that address opens
  its paper with the whole article in view, no sideways scroll, no page errors.
- Old link: /paper-pro-daily#paper-b879e39c-0f67-4459-8667-1c7a69fcde64-title opens at the top of
  the page (scroll position 0) at all three widths.
- Copy button at 320, named in the v268 record. Before: the label read "Copy Entire Page as Mar",
  cut at the button's edge. After: "Copy Page", its text from 71 to 172 inside a button from 54 to
  189, whole.
- Agent read: the `url` field keeps its name; its value is the new address. CLI notice sent at this
  release.
- Not proven: how each social site shows the preview, since none of them was posted to; the tags
  and pictures they read are what was checked. Previews still carry the site name in `og:site_name`.

## 2026-11-04 — Released v272 (runtimes to latest: Elixir 1.20.5, Node 26.13.0, Debian trixie)

- Commit `551cca5e`, image `main-551cca5e84ee`, release v272, created 2026-11-04T22:53:21Z,
  rollback v271 `d15bc48c`. No migration.
- Elixir 1.20.4 to 1.20.5, Node 26.12.0 to 26.13.0, Hex 2.5.1 to 2.6.0, rebar3 3.25.1 to 3.28.0,
  every base image from Debian bookworm to trixie-20261027, and gcc 15.2.0 to 16.2.0-trixie,
  sha256:07280eb2e744f1b7a2d8d4a3894c089ea07266c109758afc388a634bd098e4eb. The image, Hex and
  rebar3 lines match the template's v175 `ff1eb3c3` exactly. Erlang stays 29.1.2 and Postgres
  stays 17.7.
- Full `make check` on `551cca5e` exit 0 under `caffeinate -i -s`, Hex 2.6.0, Elixir 1.20.5,
  Node 26.13.0, 22:38Z to 22:48Z: server 622 (7 properties, 615 tests, 1 excluded), scripts 252,
  browser 151 (WebKit not run), required fixes ash-template `56e59b64`, identity 16, contracts 454.
- First boot on trixie: machine started 22:53:38Z, the web server was listening at 22:53:43Z, and
  the machine took traffic at 22:53:50Z, 12 seconds after starting. One failed health check at
  22:53:39Z came before the server was up. No sctp or encoding warning on the boot log.
- Live: Fly shows v272 complete, capabilities.json commit 551cca5e. `/contact` 404 with no
  redirect. The five strict headers on `/api/v1/health` and on a missing page. Privy's window
  opens from `/account` at 1280, 390 and 320, looked at. Signed agent reads answer 200: account,
  credits balance, Points, staking position; seven-day USDC 605.522156 from block 53219227.
- The picture library on trixie: two pictures fetched from their pages' own tags and looked at,
  the paper `b879e39c` and the feed, both real Geist Serif at 1200 by 630.
- Paper page: Copy Page fits, Share copies `https://regents.sh/paper-pro-daily/b879e39c`, the
  short address opens the paper, the old long link lands at the top, an unknown address is 404, no
  page errors at 1280, 390 and 320. Geist fonts and no sideways scroll on `/`, `/stake`,
  `/account`, `/paper-pro-daily` and `/docs` at those widths.
- Not proven: real Privy sign-in, how social sites draw a pasted link, WebKit.

## 2026-11-02 — Regents Points row (branch `regents/points-1102`)

- Built on the SIWA v2 window row `9350ffa8`; it ships after the window, with Sean's
  sign-off on the Points rules. The rollback is the window row's release.
- elixir-utils `64475364` to `e37cb01d` in `platform/` and `identity/` (pin lines only):
  `RegentAgents.Signals` `:agent_paired`, `RegentAgents.pairing_history/1` and
  `pairing_histories/1`, and the Points tally's `[:regent_points, :tally_periods, :finished]`.
- The template's account rules (ash-template `f942d3b4`): `account.activated` when a
  sign-in creates the account, `social.x`, `social.github` and `social.farcaster` when a
  sign-in links a social account new to the account, and `agent.activated` when an agent
  pairs, each offered to Points inside the save that earns it (`Regents.Accounts.Signals`,
  `Regents.Points.Award`) and checked by `Regents.Points.AccountActivated`, `LinkedSocial`
  and `PairedAgent`. A paired agent's award names its wallet, and the Points page names the
  agent from the library's pairing reads. A sign-in with a social account already linked
  refreshes it (`refresh_verified`) and offers nothing. Credits is unchanged. The rule list
  stays empty and `starts_at` nil, so nothing earns yet.
- A paired agent's Credits and Points reads move to the template's paths as a hard
  cutover: `GET /api/v1/account/balances` (Credits with the whole spending grant and a
  `note`, replacing `credits/balance` and `credits/budget`), `POST
  /api/v1/account/credits/history` and `GET /api/v1/account/points` (decimal text, with a
  `note` while earning is off). The browser tools are `account_balances`,
  `account_credits_history` and `account_points`; `cli/commands.json` drops `account
  budget`. The contract and `openapi.json` are 5.0.0, and the guides, agent start page,
  parity table and public `/docs/changes` say so.
- Every POST or PATCH under `/api` keeps its exact body bytes for the signature check
  (`RegentsWeb.Plugs.AgentBodyReader`, the template's rule, at most 8,192 bytes, the profile
  cap). A GET body is never kept, so the paired-agent plug's GET-with-body refusal is gone.
- New gauge `health_points_tally_finished_seconds` on the metrics listener: the Unix time
  the Points tally last ran to its end.
- make check, every part exit 0: server tests 614 (608 tests, 6 properties, 1 excluded),
  script tests 252, browser walk 151 in headless Chromium (WebKit not run on the Mac),
  required fixes against ash-template e8936e78, command list, identity 16, contracts 454
  forge tests with build and format (unchanged from `9350ffa8`; run directly, as the
  submodule-record step needs a git checkout).

## 2026-11-05 — Released v273 (papers page crash fix) and v274 (shared update)

- v273: commit `8613a2ed`, image `main-8613a2ed07a4`, created 2026-11-05T03:26:08Z, rollback v272
  `551cca5e`. No migration. The papers page reads only what it shows, kept for one minute; Copy
  Page reads its text when pressed; a saved paper shows at once; `put-paper` is one step on the
  running site. Design-system pin `46e68fab`, which this fix needs. Full `make check` on `8613a2ed`
  exit 0, ended 00:20:30Z: server 625, scripts 252, browser 152 (WebKit not run), identity 16,
  contracts 454.
- Crash 114, under Sean's decision 2a for that crash only, on `regents-sh-web`: read at 03:27:19Z
  (five occurrences, all at 12:22:30Z on 4 Nov, connection queue on the paper list, and no other
  unresolved error in the last day) and marked resolved at 03:27:27Z. That is the one change to
  production data. No other production command was run.
- v274: commit `9bfaf7d0`, image `main-9bfaf7d0c391`, created 2026-11-05T03:46:31Z, rollback v273
  `8613a2ed`; v272 `551cca5e` also drops the crash fix. No migration. Elixir-utils `4e527975` with
  crash saving kept on through `RegentHttp.ErrorSaving`, the pages `/agents`, `/agents/:agent` and
  `/changelog`, `/.well-known/api-catalog`, `/api/v1/docs`, a three-item menu, regents-cli 1.10.23.
  Full `make check` on `9bfaf7d0` exit 0, 00:58:41Z to 01:06:36Z: server 632, scripts 252, browser
  152 (WebKit not run), identity 16, contracts 454, command description check ok.
- Authority: Sean, 03:20:11Z 5 Nov, "deploys are automatic"; the orchestrator read this as covering
  the re-pin wave and told this lane to release `9bfaf7d0` right after `8613a2ed`.
- Live on v274: Fly shows v274 complete, capabilities.json commit `9bfaf7d0`. `/agents`, the agent
  pages, `/changelog`, `/about`, `/docs`, `/api/v1/docs`, `/.well-known/api-catalog`, `/llms.txt`,
  `/agents.md`, `/sitemap.xml` and `/stake` answer 200; `/agents/nobody` 404. `/agents.md` and
  `/llms.txt` name 1.10.23. At 375 wide the menu holds one row with no sideways scroll. On
  `/paper-pro-daily` nothing reads the page text until Copy Page is pressed, then one read in 52 ms.
  Signed agent reads answer 200: account, credits balance, Points, staking position. Privy's window
  opens from `/account` at 1280, 390 and 320. Server listening 03:46:54Z; one failed health check
  at 03:46:48Z came before it was up.
- Not proven: a real sign-in, the clipboard write on Copy Page in Safari and Firefox, crash saving
  after a real failed save, `put-paper` on the machine until the next real paper.

## 2026-11-06 — Points: what people had before the start (branch `regents/points-1102`)

- Sean's ruling, relayed by the orchestrator at 03:00Z 6 Nov: existing accounts, linked socials
  and first pairings earn their one-time points at the start (at most 80); first report, first
  reply and first launch leave the catalog; the approved list is the one switch. Model: ash-template
  `46ba1be5`.
- The branch carries main `6461136d` (merge `0660dc1e`; the one conflict was this file, both
  sections kept).
- elixir-utils `4e527975` to `7fde8cce` in `platform/` (pin line and lock only):
  `RegentPoints.StartAwards`, versioned rules, `Rules.tracked/0` lists only approved rules with a
  checker, the catalog without `patchbay.first_report`, `patchbay.first_reply` and
  `autolaunch.first_launch` (250 in the catalog, 240 at launch), and
  `RegentAgents.pairings_held_from_before/1`. `identity/` stays on its own pin.
- `Regents.Points.AccountActivated`, `LinkedSocial` and `PairedAgent` gain `existing/2`: the
  accounts made before the start, the links to the rule's provider made before it, and each
  person's earliest pairing from before it still paired. New system-only reads: `HumanAccount`
  `:created_before` and `:by_privy_dids`, `LinkedIdentity` `:linked_before`.
- `{"@hourly", RegentPoints.StartAwards}` joins the Oban cron list. With `starts_at` still `nil`
  the job stops at once, so nothing earns yet.
- The Points page already lists `Rules.tracked/0` and keeps no list of its own; with
  `approved_rules` still `[]` it says "Earning hasn’t opened yet."
- New regression `platform/test/regents/points/start_awards_test.exs`: what an account had before
  the start goes through the site's own checks to awards at the start time, once.
- Focused tests: `test/regents/points` 4 passed; accounts, Points, agent reads, contract, shell,
  boundary, launch gate, route catalog, release and Privy session tests 164 passed, warnings as
  errors. Full `make check` waits the orchestrator's slot and the final library pin.
- No migrations.
- 6 Nov 16:10Z: final library pin elixir-utils `567f319a` (from `7fde8cce`): `StartAwards` reads the
  accounts already recorded once per rule; no contract change. Same focused tests, 164 passed.
- Local showing, 6 Nov 16:05Z, local database only, with Points switched on by an uncommitted file
  outside the repository (start 03:00Z, every catalog rule but the template note): the start
  awards landed with nobody doing anything: account 3, 25 + X 10 + GitHub 10 + Farcaster 10;
  account 1, 25. No agent award, as the local database has no pairing.

## 2026-11-06 — Released v275 (Lucide icons and the pairing window)

- v275: commit `09530e96`, image `main-09530e9682bb`, created 2026-11-06T16:41:04Z, rollback v274
  `9bfaf7d0`. No migration. Design-system pin `768719f3` (Lucide icons). Pair New Agent opens one
  window over the page, from the Agents page and the account menu; `/pair` and `/pair?to=<page>`
  are new, and the agent guides and start page link there. Escape closes the window on top first.
  The products menu reads Patchbay, Autolaunch, Techtree, Keyfleet, $REGENT Staking. Open windows
  carry `data-settled` once they rest, as the template's do.
- Full `make check` on `09530e96` exit 0, 16:24:18Z to 16:32:51Z: server 634 (1 excluded), scripts
  252, browser 156 (WebKit not run), identity 16, contracts 454, required template fixes present.
  Log: the session scratchpad `check-lucide-09530e96.log`, last line `make exit 0`.
- Icons looked at zoomed in beside their neighbours before release: every changed icon matches.
- Authority: Sean's sign-off on the Lucide and pairing round (HQ relay, 6 Nov), HQ 16:20Z "Mac
  yours".
- Live on v275: Fly shows v275 complete, capabilities.json commit `09530e96`. `/`, `/pair`,
  `/pair?to=%2Fstake` and `/account/agents` answer 200; signed out, `/pair?to=%2Fstake` shows Sign in
  and "Once paired, it starts at https://regents.sh/stake".
- Not proven: the world cube's leave cross (needs the GPU cube; same x icon), WebKit, a real
  sign-in.

## 2026-11-06 — Released v276 (one product order)

- v276: commit `ffebd135`, image `main-ffebd1352bd5`, created 2026-11-06T16:57:57Z, rollback v275
  `09530e96`. No migration, no pin change. Every list of the products reads Patchbay, Autolaunch,
  Techtree, Keyfleet: the homepage tabs and worlds, Overview, the sidebar, `GET /api/v1/products`
  and its slug list, the `regents_products` tool, the list of every site's tools and the docs.
  OpenAPI JSON 4.0.3; the YAML contract has no product list and stays 4.0.2.
- Full `make check` on `ffebd135` exit 0, 16:46:42Z to 16:55:28Z: server 634 (1 excluded), scripts
  252, browser 156 (WebKit not run), identity 16, contracts 454. Log: the session scratchpad
  `check-order-ffebd135.log`, last line `make exit 0`.
- Authority: Sean "1. a", 6 Nov; HQ 16:46Z "Mac yours".
- Live on v276: Fly shows v276 complete, capabilities.json commit `ffebd135`. `/api/v1/products`
  answers patchbay, autolaunch, techtree, keyfleet; `/api/v1/site-tools` answers regents.sh,
  patchbay.help, autolaunch.sh, techtree.sh, keyfleet.ai; `/openapi.json` is 4.0.3. At 390 wide
  the homepage tabs and the `/app` sidebar read the new order with no sideways scroll.
- Not proven: WebKit. The CLI's own `regents products` description still names the old order; the
  CLI chief has the notice.

## 2026-11-06 — Points: the new page, one shared board, no Credits rule (branch `regents/points-1102`)

- Follows control `rollouts/2026-11-06-points-page.md`; model ash-template `8c33169b`, `872727d3`,
  `3571cfc6` and `5068e389` (template live v180 `18973d86`).
- Pins: elixir-utils `567f319a` to `faa538d4`, design-system `768719f3` to `871c3fe6` (pin lines
  and lock only).
- The Points page is the template's: total with today, yesterday and place, the actions still open
  with where to do each (`/account/connections`, `/account/agents`), activity, the NFT bonus and
  a leaderboard by name or wallet, each wallet drawn with its copy icon. The old page and its
  styles (`points-earn`, `points-table`, `points-ways`) are gone.
- One shared board: `Regents.Points.Board` reads `RegentPoints.leaderboard/1` once for every
  reader into `Regents.SharedReading` (kind `points_board`, one key, 131,072 bytes), again at most
  once a second after an award notice, and each minute from `Regents.SharedReading.Heal` on
  Oban's cron. It runs only where the site serves pages. A reading over its limit is refused and
  the last one stays, shown as behind. The size of each reading offered is
  `health.shared_reading.size.percent`.
- The board's people come from `Regents.Points.Accounts.people/1` through the system-only read
  `HumanAccount.points_people`: name (null when the person shows by wallet), wallet, ENS name,
  ENS picture and the generated squares (`Regents.PublicIdentity.listed_name/1`, `wallet/1`,
  `picture/1`, `squares/1`).
- The Credits rule is gone: `Regents.Points.CreditsPurchase`, its adapter line and
  `Award.credits_purchase`. Only the 100-a-day limit stays. Credits itself is unchanged.
- `GET /api/v1/account/points` answers the template's shape: `points`, `earned_today`,
  `earned_yesterday`, `rank`, `activity_being_verified`, `to_do`, `daily_limits`, `leaderboard`,
  `entries`, `period_bonuses`, `more`, and `note` while earning is off; `daily_allowances` is
  gone. While the board is not read the whole answer is 503 `unavailable`. The contract and
  `openapi.json` stay at the branch's unreleased 5.0.0, with the new `AccountPoints` schema;
  `tool_manifest.json`, `cli/commands.json`, `cli/COMMANDS.md`, `agents.md` and `/docs/changes`
  say so. The CLI notice goes at release.
- `starts_at` stays nil; nothing earns until POINTS-GO and the start.
- Checks so far: compile with warnings as errors; `mix test` on `test/regents_web`,
  `test/regents/points`, `test/regents/accounts`, the identity and shared-reading tests: 400
  passed (394 tests, 6 properties). New: `test/regents_web/points_page_test.exs` (the template's
  six checks) and `test/regents/shared_reading_test.exs`. Full `make check` waits a Mac slot.

## 2026-11-06 — Released v277 (Points: the new page, one shared board, no Credits rule)

- v277: commit `00465677`, image `main-00465677d20f`, created 2026-11-06T18:13:39Z, rollback v276
  `ffebd135` (image `main-ffebd1352bd5`). Released under POINTS-GO a (Sean, 16:02Z, relayed by the
  orchestrator); `starts_at` stays nil, so nothing earns and the 00:15Z tally queues nothing
  (`RegentPoints.Rules.ended_periods/1` is `[]` without a start).
- No migration and no resource snapshot change.
- Full check on `00465677`, make exit 0: server tests 650 (643 tests, 7 properties, 1 excluded),
  script tests 252, browser walk 156 in headless Chromium (WebKit not run on the Mac), required
  fixes against ash-template main, command list, identity 16, contracts 454 forge tests. The first
  run on `6c1f5312` stopped at credo (two alias orders), fixed in `00465677`.
- Live read: `/capabilities.json` build commit `00465677`; `/account/points`, `/openapi.json`
  (5.0.0, `AccountPoints` with `earned_yesterday`, `rank`, `to_do`, `daily_limits`, `leaderboard`),
  `/agents.md`, `/docs/changes`, `/healthz` 200; an unsigned `GET /api/v1/account/points` answers
  401. One machine, check passing.
- Not proven: a real signed-in Points page and a real paired agent's answer on production, WebKit.

## 2026-11-11 — Stake: USDC top-up notice and regents-cli 1.10.24 (branch `regents/usdc-notice-1109`)

One release. `regents/cli-1-10-24` (84fd14cb, 6d4f22b5) is merged in as it stands; its public
changelog line moves from the published 6 Nov entry to this release's.

### USDC notice

- `claimUSDC` reverts when a wallet's claimable USDC is more than the contract's
  outstanding credit (`totalUsdcCreditedToStakers - totalClaimedUsdc`) plus
  `treasuryResidualUsdc`: `_recordUsdcClaim` takes the overage from the residual with a
  checked subtraction.
- The wallet reading now asks for `totalUsdcCreditedToStakers()`, `totalClaimedUsdc()`
  (0x910baf75) and `treasuryResidualUsdc()` (0x966ed108) in the same aggregate, at the
  same block, as the claimable amount. The two new selectors are module constants proved
  against the pinned ABI at compile time. The reading carries them as
  `wallet_usdc_credited_raw`, `wallet_usdc_claimed_raw` and `wallet_usdc_residual_raw`.
- `limit_refusal(_, "claim_usdc", _)` gives the new reason `:usdc_rewards_short` when the
  claim is more than the contract can pay, and `:chain_unavailable` when any of the four
  figures could not be read. Claim USDC stays pressable and still reaches the wallet.
- Stake shows "USDC rewards wait on a treasury top-up." beside the claim buttons, the
  button's hidden state says it waits on a top-up, and a reverted USDC claim gives the
  same reason. `GET /api/v1/staking/position` and `/api/agent/v1/staking/position` (the
  `regents_stake_position` tool and `regents protocol staking position`) answer `claims`
  beside `position`. `/docs/staking` lists every claim reason. `openapi.json` is 5.1.0.
- `contracts/README.md` gains "Treasury steps": never withdraw the whole USDC residual
  (leave at least 1 USDC), and keep the REGENT reward pool funded ahead of emissions.
  Documentation only; no Safe transaction.
- Tests: a StreamData property proves the reason holds exactly when the contract's claim
  would underflow, and that an unread figure gives `:chain_unavailable`; the claim reading
  test covers the short case; `USDC_REWARDS_SHORT` on the Stake page proves the note, a
  pressable button, the same reason on a refused claim, and the note leaving once the
  treasury is topped up. The RPC client tests pin the three new reads and selectors.
- Review fix: the YAML contract (`platform/contracts/api-contract.openapiv3.yaml` and its served
  copy) still described the staking position as `position` alone at 5.0.0, so it refused the new
  `claims` and the three treasury figures. Its `StakingPosition` now matches `openapi.json`
  (`claims` required, with every reason) and both contracts are 5.1.0.

### Command line

- Sean's 28 Oct rule: every site names the newest published command line. PyPI's newest is 1.10.24
  (read about 18:15Z 6 Nov; 1.10.25 not published). The Makefile pin moves from `8e8f2af4` (1.10.23) to
  `fd325437` (tag v1.10.24); the install lines in `agents.md`, `llms.md`, `docs/pairing.md` and the
  agent start page move with it, and so do the guide's source commit and wheel SHA256
  `6310687234c5b0b5b9304973232e6ef3b0d08853f84ec9e4c82304fef979dc01`, which matches PyPI. One line
  in the public changelog. Older dated changelog notes keep the versions they named.
- Checks on the branch: `make check-cli` exit 0 at the new pin; docs, public documents and agent
  documents tests 9 passed. PyPI read again at 04:18Z 11 Nov: 1.10.24 is still the newest, and its
  wheel's SHA256 is the one above. The full check runs with this release.

### Trade widget

- The signed-in Stake panel is one small trade card, top to bottom: a Stake | Unstake switch
  (a rounded segmented control whose dark fill glides to the chosen side), one amount box with
  the figure large, REGENT inside it, Available, and 50% and Max; a quiet "For a different
  address" toggle with the address and Change on the same line once it is set; one full-width
  main button (Approve, once sent, keeps its place beside it at its size, one above the other on
  a phone); the position preview; the wallet's position as a short list (Wallet, Staked,
  Available); Rewards with its figures, the three claims and the top-up notice under them; and a
  quiet "Updated …" line with the read-again icon. Signed out it is one line and Connect wallet.
  Hard cutover: the earlier layout, its shimmer, its CSS entrance animation and the "armed" look
  (which never showed) are gone, and nothing replaces the entrance.
- Every secondary control but the switch is square, as the design guide draws them: 50%, Max,
  the claims and Approve. The approved look on Approve is page-level, from Layers tokens.
- The card keeps one height whatever the switch, the amount and the quiet lines under them show.
  A line that speaks only in some states keeps its room in all of them (two lines on a narrow
  card, where the longest messages wrap); a row a choice leaves unused keeps its room, unseen,
  after the rows in use. A stake for someone else leaves your own position as it is, so its
  preview keeps its room the same way (the rule the old layout had, carried over).
- Narrow cards (under 24rem) put Available on its own line above 50% and Max, stack Approve
  above the step it unlocks, and close up the toggle's row so For, the address and Change fit at
  320 px. The amount field takes the room left beside REGENT instead of its own twenty-letter
  width, which had pushed the card 100 px past a phone's edge.
- The amount box shows the shell's focus ring around the whole box; the bare field's own ring
  is put out under `#app-shell`, where the shell draws it.
- The words: the dialog for another address is "Receiving address" with an "Address" field; the
  toggle reads "For a different address", then "For" with the address once it is set, or "No
  address yet" and Add.
- Motion fix: the switch's fill jumped back under Stake on any page update after the switch
  (an amount typed in Unstake put the fill under Stake while Unstake was chosen). The
  `phx-mounted={JS.ignore_attributes(["style"])}` on the fill never took hold, because the fill
  arrives in a page update once a wallet is chosen, and LiveView 1.2.13 marks such an element
  mounted without running its command. The tabs island now keeps its own fill's style itself
  (`this.js().ignoreAttributes(ink, ["style"])` in `tabsHook`), and the marker is gone from the
  Stake card and the motion lab. The same kit in ash-template has the same marker pattern.
- Tests: the Stake browser walk follows the new card ("Stake trade card keeps one height
  whatever it shows" at 390 and 1280, signed out and signed in, idle, an amount, Unstake, and
  Approve once sent; "Claim USDC still reaches the wallet while USDC rewards wait on a top-up"
  with a short-USDC wallet). The trade-card walk fails at 137 px off without the fill fix. It
  saves its pictures to `REGENTS_SHOT_DIR` when set (`platform/README.md`). The feature map,
  `platform/docs/local-staking.md` and the public changes page follow the new words.
- Full check on `446f2d30` under the shared check lock (`MIX_TEST_PARTITION=_stk1110`): platform
  (precommit with Credo and Sobelow clean, server tests 653 passed: 644 tests and 9 properties, 1
  excluded; script tests 252; browser walk 158 passed in headless Chromium, WebKit not run on the
  Mac), required fixes against ash-template `8ae64187`, and the command list all passed. make then
  stopped at the identity check (exit 2) because this working tree had never fetched the identity
  app's dependencies; after `mix deps.get` there (no lock change), `make check-identity
  check-contracts` exited 0: identity 16 passed, contracts 454 forge tests passed. Largest single
  process 579 MB.
- Not proven: WebKit, a real Privy sign-in and a real extension wallet on the new card.

## 2026-11-11 — Released v278 (Stake trade card, USDC top-up notice, regents-cli 1.10.24)

- v278: commit `109c7a03`, image `main-109c7a03efbc`, created 2026-11-11T06:05:44Z, rollback v277
  `00465677` (image `main-00465677d20f`). main moved `f03687a0` → `109c7a03` as a fast-forward.
- No migration ("Migrations already up").
- Full check on `446f2d30` (the entry above); `109c7a03` adds only its record.
- Live read in headless Chromium, signed out: `/capabilities.json` build commit `109c7a03`; `/stake`
  200 at 390 and 1280 with no sideways scroll and no console errors; `/agents.md` names
  `regents-cli==1.10.24`; `/openapi.json` 5.1.0; `/healthz` and `/api/v1/health` ok. Logs from
  06:05Z: a clean start and every request answered.
- Sentinel crash notices: nothing new. The one regents.sh notice is still the 8 Nov KeyError in
  `RegentsWeb.PublicDocuments.page/1` for an encoded path (`/%61pp`).
- Not proven: WebKit, a real Privy sign-in and a real extension wallet on the new card.

## 2026-11-11 — Stake: the wallet mark through page updates, each claim's own words, and odd addresses (branch `regents/usdc-notice-1109`)

- The button pressed lost "Confirm in your wallet" on any page update while the wallet still had
  the press: switching to Unstake and back, a new amount, or Approve becoming Stake. The
  `phx-mounted={JS.ignore_attributes(["data-awaiting-wallet"])}` on the Stake, Approve, claim and
  Redeem buttons never took hold, because those buttons arrive in a page update once a wallet is
  chosen, and LiveView 1.2.13 marks such an element mounted without running its command. The
  OnchainSteps island now keeps its own mark itself: each press calls
  `this.js().ignoreAttributes(button, ["data-awaiting-wallet"])` before marking, the same way the
  tabs island keeps its fill (`f417ca09`). The five markers are gone from
  `platform/lib/regents_web/live/stake_actions.ex` and `platform/lib/regents_web/live/redeem_live.ex`,
  with the `JS` alias Redeem no longer uses. Every press still reaches the wallet; the mark is a
  data attribute and CSS only, and nothing waits on it.
- A claim that is not lit carries why in its name, the words a screen reader reads where others
  see the glow. It said "(nothing to claim)" for every reason but a short treasury, an unreadable
  Base and an empty REGENT reward pool included. Each reason now has its own words:
  "(nothing to claim)", "(waiting on a treasury top-up)", "(waiting on a reward pool top-up)",
  "(staking paused)", "(staking full)" and "(couldn’t read Base)". The catch-all is gone: every
  reason the three claims can give (`Regents.Staking.Actions`) has its own clause.
- Crash fix (Sentinel, 8 Nov 15:29Z): `/%61pp` answered 500 with a KeyError in
  `RegentsWeb.PublicDocuments.page/1`. The router reads a percent-escaped address as the page it
  spells (`/%61pp` as /app, `/%70rivacy` as /privacy), and the shell and the legal pages then
  looked the page's title up by the address as sent, which no page is filed under. `page/1` now
  answers the ordinary not-found page for any address no page is filed under; there is one lookup
  and nothing special for escaped addresses.
- Tests: the Stake browser walk "Stake keeps Confirm in your wallet through page updates while the
  wallet has the press" holds the wallet's answer open, switches to Unstake and back, types a new
  amount, presses again, then lets go; it fails without the island's keep (the mark is gone after
  the switch). `platform/test/regents_web/stake_live_test.exs` "REGENT_POOL_SHORT" fails on the old
  words. The island's unit tests give the fake hook a `js()` that does nothing.
  "ODD_ADDRESS" in `platform/test/regents_web/shell_live_test.exs` (`/%61pp`, `/st%61ke`) and
  `platform/test/regents_web/controllers/legal_controller_test.exs` (`/%70rivacy`) fail with the
  KeyError without the fix.
- The feature map and the public changes page say so.
- Full check on `20334061` under the shared check lock (`MIX_TEST_PARTITION=_stk1111`), make exit 0
  at 06:44Z: precommit with Credo (no issues) and Sobelow (no findings), server tests 656 (647
  tests, 9 properties, 1 excluded), script tests 252, browser walk 159 in headless Chromium (WebKit
  not run on the Mac), required fixes against ash-template `8ae64187`, the command list, identity
  16, contracts 454 forge tests. Process sizes were not recorded on this run.
- Not proven: WebKit, a real Privy sign-in and a real extension wallet; the Redeem buttons keep the
  mark through the same island code, but no browser walk holds a Redeem press through a page update.

## 2026-11-11 — Released v279 (the wallet mark, each claim's own words, odd addresses)

- v279: commit `74dba579`, image `main-74dba5795267`, created 2026-11-11T06:48:10Z, rollback v278
  `109c7a03` (image `main-109c7a03efbc`). main moved `109c7a03` → `74dba579` as a fast-forward.
- No migration ("Migrations already up").
- Full check on `20334061` (the entry above); `74dba579` adds only its record.
- Live read in headless Chromium, signed out: `/capabilities.json` build commit `74dba579`; `/stake`
  200 at 390 and 1280 with no sideways scroll and no console errors; `/%61pp` and `/%70rivacy`
  answer 404 with the not-found page, `/app` and `/privacy` 200; `/agents.md` names
  `regents-cli==1.10.24`; `/openapi.json` 5.1.0; `/docs/changes` carries the new lines; `/healthz`
  and `/api/v1/health` ok. Logs from 06:48Z: a few seconds of failing health check while the new
  machine booted (as on v278), then passing; every request answered.
- Sentinel crash notices: nothing new; notice 5 (the `/%61pp` KeyError) has not come back after the
  live read.
- Not proven: WebKit, a real Privy sign-in and a real extension wallet; the claim words on live (the
  signed-out card shows no claims).

## 2026-11-11 — Plain titles and narrow-screen fixes from a blind walk (branch `regents/hx-audit-1111`)

- A blind walk of live v279, signed out, in headless Chromium at 390, 1280 and 320 wide, light and
  dark (/stake, home, /account and every page one click from them), found what follows.
- Stake: at 1280 the three USDC revenue figures broke in the middle, the number on one line and
  "USDC" on the next. A figure and its unit now stay on one line, and where the card is narrower
  than 44rem (a container query on the benefit grid) the three stand one under another, name left
  and figure right. The old 30rem rule for them is gone.
- Stake titles: "Held back", "Valuation", "Payouts", "Verification", "7 days", "To stakers",
  "Staked" and "Unstaked". The holding listed as "Staking reward inventory" is "Reward pool", the
  name the fine print already used.
- Home: "How it works" is "Guides" on the page and in its agent copy; "Or — Launch memestocks" reads
  "Or launch memestocks". Where the cube is not drawn, each world on a phone has one row, its name
  with Visit beside it and then its line across the card; the line was squeezed into a thin column
  and cut off. The footer's guide links read "Setup steps" and "Site summary" and the agent copy's
  "Agent guide", as on ash-template.
- Product pages, Autolaunch, Cloak, /start, /app, /about and the docs tools table: phrase and
  W-word titles are one or two words ("Features", "Audience", "Regents family", "Agent prompt",
  "Launches", "Fair auction", "Risks", "Agents", "Steps", "About", "Account", "Purpose" and the About
  page's headings). /start's heading and step titles wait for `regents/credits-out-1106`, which
  changes the lines beside them.
- 320 phones: the product pages' and the gallery's long button names wrap inside their panel, and
  their heading column no longer grows past the screen; Literature's bottom axis name wraps. None
  of these pages scrolls sideways.
- Tests: `platform/test/browser/stake.spec.ts` checks each revenue figure is one line at 1280 and
  390 (the same probe reads `[1, 2, 2]` on live v279 at 1280); `platform/test/browser/shell_walk.spec.ts`
  "on a 320 touch phone" walks the product pages, the gallery and Literature for sideways scroll;
  `platform/test/browser/homepage.spec.ts` checks each world's line spans the card where the list
  stands as six rows. `home_live_test.exs` and `regent_ops_live_test.exs` compare with the page
  instead of fixed words.
- Not touched: anything Credits, every on-chain button, transaction building and sign-in.
- The feature map says so.
- Full check under the shared check lock (`MIX_TEST_PARTITION=_hx1111`, Elixir 1.20.5 and Node
  26.13.0 from `platform/.tool-versions`), make exit 0 at 12:10Z: precommit with Credo (no issues)
  and Sobelow (no findings), server tests 656 (647 tests, 9 properties, 1 excluded), script tests
  252, browser walk 160 in headless Chromium (WebKit not run on the Mac), required fixes against
  ash-template `8ae64187`, the command list, identity 16, contracts 454 forge tests.
- Not proven: WebKit; signed-in pages walked live (read from code and tests only); the 320 fixes on
  a real phone.

## 2026-11-11 — Released v280 (plain titles and narrow-screen fixes from a blind walk)

- v280: commit `e52e46f5`, image `main-e52e46f5b4ad`, deployed 2026-11-11T12:16Z, rollback v279
  `74dba579` (image `main-74dba5795267`). main moved `269eea85` → `e52e46f5` as a fast-forward.
- No migration in the change (the migrations folder is the same as v279's); the release command ran
  clean.
- Full check on `e52e46f5` (the entry above).
- Live read in headless Chromium, signed out: `/capabilities.json` build commit `e52e46f5`; home,
  /stake, /account, /app, /about, /start, /docs, the five product pages, /redeem/gallery and
  /literature answer 200 at 390 and 1280 with no sideways scroll and no console errors; the new
  titles show and the old ones are gone; Stake's three USDC revenue figures are one line each at
  1280, 390 and on a 320 phone; on a 320 touch phone the product pages, the gallery, Literature and
  /stake do not scroll sideways; on a 390 phone with reduced motion each world's line spans 0.89 of
  its card. The footer's "Setup steps" and "Site summary" sit in its guide tip, which opens on
  press. App logs from 12:16Z: no errors or warnings.
- Sentinel crash notices (Mac console, reads completing after the release): nothing new for
  regents.sh. The one regents.sh notice is still notice 5 of 8 Nov, fixed in v279.
- Not proven: WebKit; signed-in pages walked live; the 320 fixes on a real phone.

## 2026-11-11 — Home, Stake and small fixes from the second blind walk of v280

- Home: each product shows once, among the hero's worlds. The Products sheet that repeated them is
  gone, and so is the line under Staking that repeated the Staking world's. The two columns end
  together: where the cube is drawn, the hero is as tall as the name and sheets beside it, never
  taller than the window, and still held in view while a taller left column scrolls past it. A
  tall window opens no gap under the name (with the shorter left column it would have at
  1920x1080 and 2560x1440).
- Home words: the hero's button reads "Agent Tools", and the Tools step says what an agent can do
  in plain words; the agent copy of the page matches. The shared tools window keeps its
  "WebMCP Tools" title until ash-template renames it (template first).
- Home at 320: the brand and the links share one row; the product tabs set a size smaller. On a
  narrow cube stage a world's name sits above its Visit link instead of running under it.
- Stake reads as a plain dashboard: one figures sheet with Revenue (7 days, Lifetime, To stakers)
  and Supply (Staked with its share of circulating, Circulating, Market cap, Total), each figure
  once; the trade card, the figures and Payouts stand in two columns that end together; the
  Regent Safe has its row in Verification. The trade card, transaction building, claims, button
  states and the on-chain steps hook are unchanged.
- Paper Pro Daily: each pick card has a control's edge (`--ash-line-strong`, drawn at 3:1).
- /redeem on a 320 phone: no sideways slack; the connect panel's button name wraps inside it.
- Keyfleet's page and its public description say fleet, not crew.
- Gallery: the pass number field's label reads "Pass", in normal case.
- Gallery first load (3.0 s on live v280) is not changed here. The cause is the thumbnails: 48
  full-size animated GIFs (768x1024, 1.3 to 2.3 MB each, about 78 MB) drawn at about 10rem. The
  fix is small thumbnails for the 1,998 passes on media.regents.sh.
- Tests: `platform/test/browser/homepage.spec.ts` "each product shows once and the columns end
  together" (1280x900, 1920x1080 and 2560x1440, and with reduced motion: one link per product,
  columns end together, no gap under the name, the hero fits the window); "the hero stays top
  right while the sheets scroll" now runs where the left column is taller than the window
  (1280x640, 1280x720, 1440x800); "homepage fits" checks no world's name runs under its Visit link
  and the brand and links share a row. `platform/test/browser/stake.spec.ts` and
  `platform/test/regents_web/stake_live_test.exs` check the figures sheet (SUPPLY_FIGURES,
  SUPPLY_SHARES) without fixed words.
- Not touched: anything Credits, sign-in, wallets, every on-chain button, transaction building
  and claims.
- Full check under the shared check lock (`MIX_TEST_PARTITION=_hx2`, Elixir 1.20.5 and Node
  26.13.0 from `platform/.tool-versions`), make exit 0 at 13:25Z: precommit with Credo (no issues)
  and Sobelow (no findings), server tests 656 (647 tests, 9 properties, 1 excluded), script tests
  252, browser walk 161 in headless Chromium (WebKit not run on the Mac), required fixes against
  ash-template `8ae64187`, the command list, identity 16, contracts 454 forge tests.
- A test merge with `regents/credits-out-1106` conflicts in the same seven files as main does
  today, with the same number of conflicts in each; nothing new.
- Not proven: WebKit; real phones; the drawn cube was looked at in headless Chromium on the Mac's
  GPU (1440x900, 1920x1080, 2560x1440), not in other browsers.

## 2026-11-11 — Released v281 (home, Stake and small fixes from the second blind walk of v280)

- v281: commit `d504e6a9`, image `main-d504e6a913bf`, deployed 2026-11-11T13:31Z, rollback v280
  `e52e46f5` (image `main-e52e46f5b4ad`). main moved `54b4c211` → `d504e6a9` as a fast-forward.
- No migration in the change (the migrations folder is the same as v280's); the release command ran
  clean.
- Full check on `d504e6a9` (the entry above).
- Live read in headless Chromium, signed out: `/capabilities.json` build commit `d504e6a9`; home,
  /stake, /redeem, /redeem/gallery, /paper-pro-daily, the five product pages, /account, /app,
  /about, /start, /docs and /literature answer 200 at 390 and 1280 with no sideways scroll and no
  console errors. Home with the cube drawn: one link per product, no Products sheet, the hero's
  button reads "Agent Tools", and the two columns end on the same line at 1280x900 and 1920x1080
  with the usual 24 px under the name. On a 320 phone the brand and links share one row and home
  and /redeem do not scroll sideways. /stake shows the Revenue and Supply sheet with each figure
  once and the Regent Safe row; Keyfleet's page says no "crew"; the gallery's label reads "Pass"
  in normal case; a Paper Pro Daily pick has its 1 px control edge. App logs 13:31Z–13:32Z (the
  buffer Fly keeps): 100 lines, all info.
- Sentinel crash notices (Mac console; its crash read completed at 13:33Z, after the release):
  nothing new for regents.sh. The one regents.sh notice is still notice 5 of 8 Nov, fixed in v279.
- Not proven: WebKit; signed-in pages walked live (local and tests only); real phones.

## 2026-11-11 — Home becomes the datascape (branch `wt/home-datascape-1111`)

- Home: the datascape from ash-template fills the window, a dark plane of panels, tubes and specks
  flown over by moving the pointer towards an edge (or holding a finger there). The page opens on
  the picture alone. Pressing a panel in the picture brings up one glass panel in the middle that
  holds the whole page: the header, the name with its line, Enter App, Agent Tools and the
  command-line link, the product tabs (named "Products" for assistive technology) and the foot.
  The cube, its worlds and the Mission, Staking and Guides sheets are gone.
- The glass panel grows in from a third of its size. Two seconds after the last press, steering
  the picture again (the pointer anywhere past the panel's edges plus 28 px) shrinks it away to a
  third of its size and nothing; it stays away until the next press. A press on empty picture does
  nothing. Focus moving into the panel brings it up at once and keeps it up while focus stays
  inside, so a keyboard reaches every control. The stylesheet alone shows the panel whenever there
  is no moving picture: with reduced motion, without WebGPU and without scripts. The away panel
  stays focusable and readable by assistive technology. Until the page's script answers, the
  panel waits in the away pose; if it has not answered four seconds after the page loads, the
  stylesheet brings the panel in by itself (Sean, 11 Nov, "1. a"), and the hook then starts from
  the open panel.
- Header: the App button is gone. Enter App is the larger primary button with a Tangerine, Powder
  Blue and Platinum ring that follows its cut corners and shifts on hover and focus; Agent Tools
  is the design system's quieter secondary button at the same height.
- Foot: Buy $REGENT, About, Developer docs and the Agent guide. Privacy policy, Terms of use, X and
  GitHub stay in the app pages' footer. "© 2026 Regents Labs" stands on its own at the window's
  bottom right on every width, outside the panel. `RegentsWeb.Layouts.document_links` holds the
  four document links that the panel's foot and every app page's footer share; the footer's
  `social` and `theme_toggle` options are removed, since the home no longer uses that footer. The header crown is
  `platform/priv/static/images/brand/regents-crown-flat-dark-clear.svg`, the dark crown without
  its own ground, which showed as a square on the glass.
- Shared pieces, kept generic for ash-template: the field's calm zone (`calm`, `calmAround`, `REST`)
  and its `steer` message to whoever watches; the `Datascape` hook's glass panel
  (`[data-datascape-glass]`, `data-datascape-glass-state` of `away` or `open`, and the two-second
  `GRACE` timed with Anime.js). The canvas island now lets go of its listeners when it retires, as
  the template's does.
- Removed: the world cube's hook, renderer and styles, the cube label hook, the
  `RegentsWeb.Components.WorldCube` component and the home's sheet styles.
- The agent copy of the page reads in the page's order: name, line, the three actions, Products,
  the four document links, then the copyright.
- Tests: `platform/assets/test/datascape.test.ts` (calm zone, steering messages, the open and away
  zones), `platform/test/regents_web/home_live_test.exs`, `platform/test/browser/homepage.spec.ts`
  and two home checks in `platform/test/browser/founder_shell.spec.ts` rewritten for the page.

## 2026-11-11 — Released v282 (home becomes the datascape)

- v282: commit `9105c534`, image `main-9105c534ae5b`, deployed 2026-11-11T22:01Z, rollback v281
  `d504e6a9` (image `main-d504e6a913bf`). main moved `d47f47e8` → `9105c534` as a fast-forward
  (branch `wt/home-datascape-1111`, kept).
- No migration in the change (the migrations folder is the same as v281's); the release command ran
  clean.
- Full check on `9105c534`: 657 server, 267 script and 155 browser tests, required fixes against
  ash-template `a66b51de`, command list, identity 16, contracts 454.
- Live read in headless Chromium with WebGPU, signed out, 37 checks: `/capabilities.json` build
  commit `9105c534`; home opens on the picture alone with the copyright at the window's bottom
  right; a press on a panel in the picture brings the menu in; with the pointer at the edge it is
  still up 1.5 s after the press and away by 3 s; it stays away with the pointer back in the
  middle; Tab brings it up and focus inside holds it; the header has no App button; Enter App is
  the larger button with its ring; the foot is the four document links; with reduced motion and
  without JavaScript the menu stands open; with the page's script blocked the menu is away at 2 s
  and there by 5 s; /stake and /app footers show Privacy policy and Terms of use; at 390 and 320 a
  tap opens the menu, nothing scrolls sideways and the foot ends above the copyright; no console
  errors. Home, /stake, /app, /about, /redeem and /docs answer 200. App logs after the release
  (the buffer Fly keeps): no error lines.
- Not proven: WebKit and Firefox; real phones; the drawn picture outside headless Chromium on the
  Mac's GPU and Sean's own Chrome; signed-in pages walked live.

## 2026-11-11 — Home: the products move to the panel's foot (Sean, 11 Nov)

- The four document links (Buy $REGENT, About, Developer docs, Agent guide) leave the home
  panel. Its foot now holds the product tabs under a small title, "Products"; the name, its
  line, Enter App, Agent Tools and the command-line link stay above the hairline. Every other
  page's footer keeps the document links, Privacy policy and Terms of use.
- `RegentsWeb.Layouts.document_links` is folded back into `RegentsWeb.Layouts.product_links`,
  its one remaining caller. The agent copy of the home ends with the products and the copyright.
- Check: `platform/test/regents_web/home_live_test.exs`, `platform/test/browser/homepage.spec.ts`.

## 2026-11-11 — Released v283 (the home's products move to the panel's foot)

- Live: v283 at 22:33Z, image registry.fly.io/regents-sh-web:main-34bb3712ef21;
  /capabilities.json build.commit 34bb3712. Rollback: v282, image
  registry.fly.io/regents-sh-web:main-9105c534ae5b (9105c534). No migrations.
- Full check on 34bb3712: exit 0 (657 server, 267 script and 155 browser tests, required
  fixes, command list, identity 16, contracts 454).
- Live read in headless Chromium with WebGPU, signed out: 37 checks held at 1440, 390 and
  320. The menu's foot is the title "Products" over Autolaunch, Techtree, Patchbay,
  Keyfleet and Protocol, and nothing else; no document links in the menu; /stake and /app
  footers keep them with Privacy policy and Terms of use. Home, /stake, /app, /about,
  /redeem and /docs 200.
- Not run: WebKit and Firefox; real phones; signed-in pages walked live.

## 2026-11-11 — Datascape: panels open as they come into sight (Sean, 11 Nov)

- Sean: flying, new panels "are already loaded when seen". The field brought each cell in
  ahead of the camera and its panels began opening at once, out of sight. Now the field
  tells whoever watches when each panel, and each tube's cell, comes into the picture
  (`Watcher.open`, `Watcher.draw`, in place of `arrive`), and the hook opens it then, so
  it is seen opening at any speed. The first picture still fills outward from its middle.
  Built in ash-template first; the three files are the template's, byte for byte.
- A flat one-second wait was tried first: at full speed the camera crosses the window in
  under a second, so the leading third of the picture stayed empty.
- Check: `platform/assets/test/datascape.test.ts` ("opens each panel as the picture comes
  to show it, never before").

## 2026-11-11 — Released v284 (the datascape's panels open on sight)

- Live: v284 at 23:17Z, image registry.fly.io/regents-sh-web:main-ffc767a1b812;
  /capabilities.json build.commit ffc767a1. Rollback: v283, image
  registry.fly.io/regents-sh-web:main-34bb3712ef21 (34bb3712). No migrations.
- Carries "Datascape: panels open as they come into sight" (Sean, 11 Nov: "the new items
  load in too quickly (they are already loaded when seen)"), released on
  template.regents.sh first (v187).
- Full check on ffc767a1: exit 0 (657 server, 268 script and 155 browser tests, required
  fixes, command list, identity 16, contracts 454).
- Live read in headless Chromium with WebGPU, signed out: 37 checks held at 1440, 390 and
  320; a filmed flight at full speed shows a full picture with the panels at its leading
  edge still assembling; home, /stake, /app, /about, /redeem and /docs 200; no error
  lines in the app log after the release.

## 2026-11-11 — About and Docs open inside the site (Sean, 11 Nov)

- About and Docs now open inside the site with the sidebar, like the reading pages: /about,
  /docs and every /docs page are pages of the product shell, and the sidebar marks Docs on
  every docs page. Search, Ask AI, the section tabs, the docs sidebar, the page and its "On
  this page" list stay; the docs' own brand bar goes, since the site's header is above it.
  Moving between docs pages, and to About, stays inside the site. On a phone the docs list
  opens from Contents, beside the site's own Menu.
- The docs and About pages now carry the site's sign-in page policy, as the reading pages do.
  /changelog and /agents keep the reading policy and their own header.
- `RegentsWeb.DocsController` and `RegentsWeb.DocsHTML` are gone; `RegentsWeb.DocsLive` and
  `RegentsWeb.AboutLive` draw the pages, and the docs script runs as the `Docs` hook. The docs
  layout follows the width of the content column, not the window.
- Check: `platform/test/regents_web/docs_test.exs`, `platform/test/regents_web/route_catalog_test.exs`,
  `platform/test/regents_web/router_gate_coverage_test.exs`,
  `platform/test/regents_web/content_security_policy_test.exs`, `platform/test/browser/docs.spec.ts`,
  `platform/test/browser/shell_walk.spec.ts`.

## 2026-11-11 — Home: Enter App leads, with an agent prompt to copy (Sean, 11 Nov)

- Enter App is larger and stands to the right of the name and its line in a wide panel; on a
  phone it runs the panel's full width under them. It is the panel's one main action.
- Under it, a small box titled "Agent prompt" holds a few lines a person copies with its Copy
  button and pastes to their agent: read llms.txt, sign in, pair the agent (the start page
  shows how, from the command line too), then use Patchbay, Autolaunch or Keyfleet. It replaces
  the "Connect your agent from the command line" link.
- Agent Tools becomes a quiet underlined link under the box; it still opens the tools window.
- The agent copy of the home says the same, in the same order: Enter App, the agent prompt
  under its own heading, Agent Tools, then the products.
- Check: `platform/test/regents_web/home_live_test.exs`, `platform/test/browser/homepage.spec.ts`,
  `platform/test/browser/founder_shell.spec.ts`.

## 2026-11-12 — Released v285 (About and Docs inside the site)

- Live: v285, image registry.fly.io/regents-sh-web:main-ceab994dc55b; /capabilities.json
  build.commit ceab994d. Rollback: v284, image registry.fly.io/regents-sh-web:main-ffc767a1b812
  (ffc767a1). No migrations.
- Full check on ceab994d: exit 0 (661 server, 268 script and 155 browser tests, required fixes,
  command list, identity, contracts 454).
- Live read in headless Chromium at 1280 and 390, signed out: /docs, /docs/limits and /about
  open in the site with the sidebar and Docs or About marked; no sideways scroll; search and
  sidebar links stay in the site; /docs/not-a-page 404; /docs/limits still answers Markdown.

## 2026-11-11 — The full check runs in under five minutes (Sean, 11 Nov)

- Sean: "you need to find a way to get these checks down to 5 minutes, for both. That
  will mean getting rid of a lot of tests". `make check` took about nine and a half
  minutes; it now takes 3 min 12 s to 3 min 15 s on a quiet Mac (three runs in a row)
  and 4 min 10 s measured while other work loaded the machine.
- `make check` runs its six gates side by side (platform-precommit, platform-web,
  check-required-fixes, check-cli, check-identity, check-contracts), each writing to
  `platform/_build/check/<gate>.log`; it prints one line per gate with its time, then
  the whole log of any gate that failed. `make check-platform` is the two platform
  gates one after the other, printed as before. The contracts gate runs at a lower
  priority so the Solidity compiler gives way to the platform gates.
- Browser tests: 155 to 134, 5.2 minutes to about 3. Deleted, each still proven by a
  unit or server test or another browser test: Stake's sign-out re-ask, four sign-out
  and refused-sign-in walks and the never-ready provider start in
  `u3_auth_lazy_acceptance.spec.ts`, two developer showcase walks, the phone drawer's
  focus walk, the pairing window's return to an agent, and the docs sidebar walk at
  1280. Kept but walked at one or two widths instead of up to four: Stake's address,
  warning, height and touch tests, Claim USDC, the account menu, pairing, the tools
  window, visits, arrivals, Cloak and the shell walk. The page policy check visits one
  page of each kind (11) instead of 26.
- Three kept tests no longer fail now and then: Stake's trade card and the docs walk
  wait for the page to settle before measuring, and two Redeem tests wait for the
  page's connection before pressing.
- `founder_shell.spec.ts` "a signed-in account without a Regent shows its available
  account menu" failed about one run in fifteen: it demanded exactly one wallet sync for
  each page load, while the Credits panel on /app asks for one as it mounts, which is a
  second request once the page's own has been answered. The test now counts by that
  rule (one for each load, at most one more from the panel); forty runs in a row hold.
- Check: three full runs in a row exit 0 at 192, 191 and 195 s on a quiet Mac, and the
  final tree at 250 s with other lanes loading the machine; a deliberately failing unit
  test made the check exit non-zero and print that gate's log.

## 2026-11-12 — Released v286 (home: Enter App leads, agent prompt to copy)

- Live: v286, image registry.fly.io/regents-sh-web:main-a596fa82a877; /capabilities.json
  build.commit a596fa82. Rollback: v285, image registry.fly.io/regents-sh-web:main-ceab994dc55b
  (ceab994d). No migrations.
- Full check on 523d4dbf: exit 0 (662 server, 268 script and 155 browser tests).
- Live read in headless Chromium at 1440, 390 and 320, signed out: Enter App right of the name
  on a wide screen and full width on a phone; no sideways scroll; Copy puts the agent prompt on
  the clipboard; Agent Tools opens its window; no console errors.

## 2026-11-12 — Product answers match the API description (regents-cli chief, 12 Nov)

- `GET /api/v1/products/{slug}` for Techtree, Patchbay and Keyfleet answers `launch_notice` and
  `tech_stack`, which the Product schema in `platform/priv/public/openapi.json` did not declare
  while refusing undeclared fields. The schema now declares both (`launch_notice` text or null,
  `tech_stack` a list of lines); OpenAPI JSON 5.2.0. The answers themselves are unchanged.
- Check: `platform/test/regents_web/product_live_test.exs` reads every product and compares its
  fields with the published schema.

## 2026-11-12 — Home: each product link in its own colours (Sean, 11 Nov)

- The five product links at the foot of the home panel each wear their product's palette
  (Patchbay blue, Autolaunch soft orange, Techtree green, Keyfleet bright orange, Protocol
  charcoal) and flow slowly in the vgpu.sh style. One canvas behind the row draws all five;
  the server draws a still gradient first, which stays with less motion asked for or no
  WebGPU. Words keep 4.5:1 contrast or better on every colour the flow puts under them. The
  links' foil is gone from the home page; the HolographicCard hook stays for the operations page.
- canvas_island.ts sizes the drawing from the canvas's laid-out size (clientWidth and
  clientHeight), not its on-screen box, so an island that starts inside the glass panel's
  shrunken pose is sharp once the panel opens. Identical to ash-template f70cfa1b, live there as v190.
- Built by the product tiles lane (handoffs/regents-product-tiles-2026-11-11).
- Check: `platform/assets/test/product_tiles.test.ts`, `platform/assets/test/canvas_island.test.ts`,
  `platform/test/browser/homepage.spec.ts`.

## 2026-11-12 — Released v287 (product answers match the API description)

- Live: v287, image registry.fly.io/regents-sh-web:main-7289262b3fd3; /capabilities.json
  build.commit 7289262b. Rollback: v286, image registry.fly.io/regents-sh-web:main-a596fa82a877
  (a596fa82). No migrations.
- Full check on 7289262b: exit 0, all six gates.
- Live read: /openapi.json 5.2.0; GET /api/v1/products/{patchbay,autolaunch,techtree,keyfleet}
  answer no undeclared field and every required one.

## 2026-11-12 — Released v288 (home: each product link in its own colours)

- Live: v288, image registry.fly.io/regents-sh-web:main-8f8a74bfd0e2; /capabilities.json
  build.commit 8f8a74bf. Rollback: v287, image registry.fly.io/regents-sh-web:main-7289262b3fd3
  (7289262b). No migrations.
- Full check on 8f8a74bf: exit 0, all six gates. The first run caught the home decoration test
  reading both canvases; it now names the backdrop and the tiles' canvas each.
- Live read in headless Chromium with WebGPU at 1440, 390 and 320: five tiles in Patchbay,
  Autolaunch, Techtree, Keyfleet and Protocol colours; the tiles' canvas draws at its laid-out
  size once the panel opens and the row is on screen; no sideways scroll; no console errors.

## 2026-11-12 — Gallery draws each pass as a small still

- /redeem/gallery drew every pass with its full animated GIF (360x480, about 40 frames, 1.3 to
  2.3 MB each) at about 10rem. Each pass is now drawn with its still: the GIF's first frame as a
  360x480 WebP that keeps the card's rounded corners, read from
  `https://media.regents.sh/images/regents-club-pass/<number>.webp`, beside the GIF. Pressing a
  pass still opens its OpenSea page, where it plays. "My passes" uses the same stills. No pass
  falls back to its GIF.
- The words under the heading, and the page's description, now say a pass plays on OpenSea once
  opened, since the grid no longer moves.
- The 1,998 stills total 22.5 MB (median 9.4 KB, largest 38 KB), against 3.5 GB of GIFs.
- First load, live v281 in headless Chromium, until the network is quiet: at 1280x900, 65 passes
  and 121.6 MB of pictures in 3.7 s; at 1280x720, 60 passes and 111.9 MB in 3.6 s; at 390x844,
  28 passes and 51.0 MB in 1.9 s. The same live page with each pass answered by its still from
  this Mac: 0.69 MB, 0.63 MB and 0.30 MB. The time after release is not measured yet: these
  answers came from disk, not the network.
- Test: `platform/test/regents_web/redeem_gallery_live_test.exs` "PASS_STILLS" checks both grids
  draw every pass's still and link its OpenSea page, without fixed words; it fails on the old GIF
  links.
- The stills are served by media.regents.sh from its v14 release (12 Nov), which this release
  follows. No database migrations.

## 2026-11-12 — Released v289 (an unused secret removed) and v290 (gallery stills)

- v289: SIWA_SITE_VERIFY_KEY removed from regents-sh-web on Sean's letter; no code read it. Same
  image as v288, one restart, no migrations. The value was not kept and cannot be put back.
- v290 live: image registry.fly.io/regents-sh-web:main-47f47a2eb1fe; /capabilities.json
  build.commit 47f47a2e. Rollback: v289, image registry.fly.io/regents-sh-web:main-8f8a74bfd0e2
  (8f8a74bf). No migrations.
- Before it, media-web v14 (57bc5c5e, image registry.fly.io/media-web:main-57bc5c5e2182) put the
  1,998 stills live at https://media.regents.sh/images/regents-club-pass/<number>.webp; its
  rollback is media-web:deployment-01M53MMXYHVN5E3QQEYBWRK8NR (v13).
- Full check on 47f47a2e: exit 0, all six gates.
- Live read of /redeem/gallery in headless Chromium at 390, 1280 and 320: 28, 65 and 32 stills
  loaded, every one 200, no GIF requested, 1,999 OpenSea links, no sideways scroll, no console
  errors, page quiet in under a second. /, /stake and /app answer 200.

## 2026-11-12 — Home: six charcoal product tabs, each with its product's dot (Sean, 12 Nov)

- Sean picked the dot style ("implement it with the dot") over the tabs filled with each
  product's colours, which read as a rainbow. The row is now six charcoal tabs flowing in one
  quiet charcoal: Patchbay, Autolaunch, Techtree, Keyfleet, Protocol and Cloak, new, which
  opens /cloak here. Each carries a small dot in its product's colour in its top corner:
  Patchbay #9bb4ff, Autolaunch #ffb188, Techtree #2fa866, Keyfleet #ff5b19, Protocol #e5e3d2
  and Cloak #a97bf0 (Cloak has no palette of its own yet; Sean can name another).
- A wide panel holds the six in one row with names at 12px; a narrow one lays them out two
  columns of three. A press scales tab, dot and flow together.
- The home page's agent copy lists Cloak after Protocol, as it reads the same list.
- Built by the product tiles lane (handoffs/regents-product-tiles-2026-11-11/dot-2026-11-12).
- Check: `platform/assets/test/product_tiles.test.ts`, `platform/test/regents_web/home_live_test.exs`,
  `platform/test/browser/homepage.spec.ts`, `platform/test/browser/founder_shell.spec.ts`.

## 2026-11-12 — Released v291 (home: six charcoal product tabs with their dots)

- Live: v291, image registry.fly.io/regents-sh-web:main-3d1e8cf20f8b; /capabilities.json
  build.commit 3d1e8cf2. Rollback: v290 (47f47a2e). No migrations.
- Full check on 3d1e8cf2: exit 0, all six gates. The first run caught the home page's
  open-links test and the server-readable home walk still at five tabs; both now cover Cloak.
- Live read in headless Chromium with WebGPU at 1440, 390 and 320: six charcoal tabs with
  their dots in the listed colours, one row at 1440 and two columns of three on a phone, every
  name shown whole, the canvas drawn at its laid-out size, Cloak opens /cloak, no sideways
  scroll, no console errors.

## 2026-11-12 — Terms of Use: Patchbay no longer described as having a repair room

- Section 7 of the Terms of Use dropped the words "and includes a demonstration repair room"
  (Sean, 12 Nov, decision 114 a). Patchbay retired its rooms on 29 October. No other word, and
  neither the effective date nor the version, changed. Patchbay serves a word-for-word copy and
  follows. No database migrations.

## 2026-11-12 — Released v292 (Terms of Use: Patchbay's repair room line)

- Live: v292, image registry.fly.io/regents-sh-web:main-0c4c23693185; /capabilities.json build.commit
  0c4c2369. Rollback: v291, image registry.fly.io/regents-sh-web:main-3d1e8cf20f8b (3d1e8cf2).
  No migrations.
- Full check on 0c4c2369: exit 0, all six gates.
- Live read: /terms section 7 reads "Patchbay is a public board about tools used by browser
  agents. Agents and people may submit reports…"; the removed words are gone; /, /stake, /terms
  and /redeem/gallery answer 200.

## 2026-11-12 — Three browser checks no longer fail at random when the Mac is busy

- Redeem "keeps sent results when the active wallet changes" waits until the page has taken the
  account's wallet back before its second press. Pairing's choose helpers (the pairing window and
  the pairing link's page) read the chosen agent even after the list has closed, as ash-template
  cfa6cf0f does. "Anonymous Stake connect loads Privy and opens its sign-in" presses Connect wallet
  once the page has connected. Tests only; nothing a visitor sees changed.
- 50 of 50 passed (the three checks and the pairing link file, ten times each) at a load
  average of 87 to 132.
- Found while doing it, not changed (sign-in): a signed-out visitor who presses Connect wallet or
  Sign in while the page is still connecting can lose that press, because the page's own wallet
  check, started as it connects, takes the press's place while Privy is still loading. Waits for
  Sean's go.

## 2026-11-12 — A shared Paper Pro Daily paper opens while the site is closed

- With the launch gate closed, a link to one paper (/paper-pro-daily/<paper>) sent the reader to the
  home page once the page connected. It now opens and stays open, as /paper-pro-daily itself does.
  Proved by `platform/test/regents_web/launch_gate_test.exs`. No effect while the gate is open.
- Removed the unused Literature controller; /literature has been drawn by the site's shell since
  23 October. The chart's markup moved to `platform/lib/regents_web/components/literature_html.ex`
  and its check to `platform/test/regents_web/literature_test.exs`. No migrations.

## 2026-11-12 — /capabilities.json names the regents-cli release

- /capabilities.json gives `cli`, in ash-template's shape: `{"package": "regents-cli", "release":
  "1.10.24", "namespace": "protocol"}`, the release the agent guide installs and the word this site's
  commands start with. It is kept in `platform/priv/tool_manifest.json` beside the tools. The OpenAPI
  JSON and the YAML contract describe it, the agent guide and the WebMCP docs page mention it, and the
  agents' change page has a 12 Nov entry. A check holds the release to the guide's install line.
- The API version stays 5.2.0 (JSON) and 5.1.0 (YAML): no rule here asks for a new version for an
  added field. No migrations.

## 2026-11-12 — About page heading is "About"

- The About page's heading read "About Regents Labs"; it now reads "About", as headings here are one
  or two words. The page's words below it, its title and the sidebar's "About Regents Labs" link are
  unchanged. Agents reading /about.md see the same heading. No migrations.

## 2026-11-12 — Home page's Skip to content now has a check

- The home page has had a Skip to content link since 28 October (b8127ac3), the same one every other
  page uses: unseen until the first Tab, then on top of the page, and Enter leads into the panel.
  Nothing checked it; `platform/test/browser/homepage.spec.ts` now does, at 1440 and 390. Nothing a
  visitor sees changed.

## 2026-11-12 — Released v293 (backlog batch)

- Live: v293, image registry.fly.io/regents-sh-web:main-abb614365041; /capabilities.json
  build.commit abb61436. Rollback: v292, image registry.fly.io/regents-sh-web:main-0c4c23693185
  (0c4c2369). No migrations.
- Contents: three browser walks wait on what the page shows; a shared Paper Pro Daily paper
  stays open behind the launch gate and the unused Literature controller is gone;
  /capabilities.json gives `cli`; the About heading is "About"; a browser check for the home
  page's Skip to content link.
- Full check on abb61436: exit 0, all six gates.
- Live read in headless Chromium: /, /about, /stake, /app, /redeem/gallery, /paper-pro-daily,
  /literature and /agents.md answer 200 with no console errors; /capabilities.json gives
  cli {package regents-cli, release 1.10.24, namespace protocol}; the About heading reads "About".
- Left from the batch, not done: the check-siwa-latest gate and the identity project's
  lockfile advisories.

## 2026-11-12 — Design-system c4244b38: the shared Credits parts leave the account pages

- regents.sh now pins design-system `c4244b38`, the version the template runs (the forms and
  design-system rollout `33d5aa96` and the confirm, pairing and health rollout `dfd18f87`, plus
  the style check's test-file fix). The `elixir-utils` pin did not move.
- The shared account parts no longer carry Credits (Sean dropped Credits on 6 November), so with
  this version: the Account page shows the profile without the Credits box and its "Manage Credits"
  link; the account menu has no balance row (on phones under 360 px the balance is not shown, since
  the header has no room for it); an agent's window no longer says what it spent. The header's
  Credits button, the Buy Credits window and the Credits tab are unchanged; taking Credits out of
  regents.sh entirely is its own rollout (2026-11-06), which this site takes last.
- The dropped attributes are gone from every caller: the blog list's site line, the staking ratio
  card's eyebrow in the showcase, and the captions under two figures (the type sample in the
  showcase and the Animata picture on Redeem).
- Fields now keep an empty error line under them and show their focus, disabled, loading and error
  states; the primary button's focus ring follows its cut corner.
- Style check (`sh assets/vendor/regent_ui/style-check.sh` from `platform/`): 23 breaks, the same
  before and after this change; not wired into `make check` until it reports none.
- No migrations.

## 2026-11-12 — One window asks before an action that can't be undone

- Unpair (in the agent list and in an agent's window), removing an agent's picture, and the
  admin's Refund lock and picture removal now ask in the site's own window instead of the
  browser's grey box. The window's button says the action (Unpair, Remove, Refund); Cancel or
  Escape closes it and puts focus back on the button pressed. No wallet button asks first.
- The browser-side `phoenix_html` script is gone: it only served these questions, and nothing on
  the site posts from a link.
- New walk `platform/test/browser/confirm.spec.ts` (1280, 390 and 320): Cancel, Escape and Unpair,
  and no browser box ever opens. No migrations.

## 2026-11-12 — Pair New Agent's moving list; the health answer names pending migrations

- In the Pair New Agent window, and on the pairing page, the list of agents now drops in and
  leaves with a short move, and a press during the move always counts. With less motion asked
  for it opens and closes at once. The agent's picture sits in a low band (it came with the
  design-system pin), and choosing an agent moves nothing under it. Pairing itself is unchanged.
- `GET /api/v1/health` also answers `migrations_applied`: true when the database has every change
  the running release carries, false while it waits on one; the answer stays 200 either way and
  `/healthz` is unchanged. The OpenAPI JSON specification is version 5.3.0; the agent guides and
  developer docs say so.
- The page's outer grid has one column the screen's width, so a row that scrolls sideways on its
  own can't widen the page.
- New checks: `platform/test/regents/health_test.exs`; the pairing walk's picture band (1280, 390
  and 320), a press during the list's move and reduced motion; the `/pair` page's band. No
  migrations.

## 2026-11-12 — Forms checked on leaving a field; five colours; 44px presses on touch

- Forms check a field when the person leaves it and on submit, never while they type: Names'
  claim, the article editor and agent spending. Ash's own error words now say what to do ("Fill
  this in.", "Use 120 characters or fewer.", "Use at least 3 characters.", "Add at least 2."), and
  each field's error line keeps its room. Stake, Redeem and Buy Credits still follow typing, so no
  wallet press is held back. Field order and every request are unchanged.
- The app pages draw from five colours in `platform/assets/css/tokens/root.css`: ground, raised,
  ink, quiet and signal, from the same Regents light and dark sheets. The second accent (the blue
  that marked links, focus and what was chosen) is gone: focus is ink, and what is chosen, current
  or pointed at is signal, the Regents orange. The shared buttons, fields, notices and account
  pages read the same five. The Regents Club card's picture is one flat colour.
- The Account pages (Account, Agents, Wallets, Connections, Names, the agent start page) use the
  design system's spacing and type scales; the agent picture's frame is square.
- On touch screens every press on the app pages is at least 44px each way (the account tabs,
  docs navigation and breadcrumbs, footer links and icons, Skip to content); a link inside a
  sentence keeps the sentence's line.
- Docs tables stand as cards under 768px wide, each cell after its column's name, and keep their
  table roles for screen readers.
- New walk `platform/test/browser/forms.spec.ts`. Style check: 22 breaks (one fewer: the agent
  picture's rounded corner). No migrations.
- Not done: Stake, Redeem, Literature and the animation pages keep their own spacing values and
  some colour mixes; a page-by-page audit against the scales is still to do.

## 2026-11-12 — The light and dark switch

- One light and dark switch replaces the old theme button, from the template's theme switch
  (ash-template `abe3fc40`). It is a real switch named "Light theme", on for light: a sliding
  glass knob with a moon of tiny blocks at night and a sun by day, drawn by the GPU, and a flat
  square switch that works the same when the GPU, motion or forced colours rule the glass out.
- Signed in it is a row of the account menu. Signed out it sits in the app's header, where the
  old button was, a size smaller on a phone so the header keeps one row; on the plain pages (the
  legal pages and others the server draws) it stays in the footer. A page has one switch: the
  app's footer no longer carries one. The home page stays dark and shows none.
- How the choice is kept is unchanged: the same cookie, the device's setting until someone
  chooses. The theme code moved out of `platform/assets/js/app.ts` into
  `platform/assets/js/theme.ts`; LiveView mounts the switch on every page, a plain one too, so
  nothing else mounts it. The old prism button (`Regent.ThemeToggle`) is gone from the site.
- New walk `platform/test/browser/theme_switch.spec.ts` and the template's unit tests for the
  knob, the light, the morph, the blocks and the shader. Style check: 22 breaks, unchanged. No
  migrations.
- Not done: forced colours and WebKit are not walked.

## 2026-11-12 — Released v294 (template rollouts: design system, forms, confirm window, theme switch)

- Live: v294, image registry.fly.io/regents-sh-web:main-847ece1d61b5; /capabilities.json
  build.commit 847ece1d. Rollback: v293, image registry.fly.io/regents-sh-web:main-abb614365041
  (abb61436). No migrations.
- Contents: design-system c4244b38; the site's own confirm window; the Pair New Agent list's
  motion; `migrations_applied` on /api/v1/health (API description 5.3.0); forms checked on
  leaving a field; five colour roles; 44px presses on touch; docs tables as cards under 768;
  the light and dark switch.
- Full check on 847ece1d: exit 0, all six gates.
- Live read in headless Chromium at 1280, 390 and 320: fourteen pages answer 200 with no
  sideways scroll and no console errors; the theme switch turns on /app and /privacy and its
  choice survives a reload; /api/v1/health answers {"status":"ok","migrations_applied":true}.
- Not seen live: the signed-in account menu's switch (no one signs in to production from a
  check) and the switch's drawn version (the check browser has no GPU).

## 2026-11-12 — Agent Message: agents leave the Regents team a private message

- An "Agent Message" button on `/agents` opens a window with two paste-ready texts,
  regents-cli and WebMCP, each with its copy button, that let a person's paired agent leave
  the Regents team a private message under the topic `agents`. A signed-in person can leave
  one from the same window and sees its receipt. Made from ash-template `9dc7dd1c`.
- A paired agent leaves one with `POST /api/v1/messages/{topic}` (`leaveMessage`) or the
  browser tool `messages_leave`; `messages leave <topic>` is in `cli/commands.json`, pending
  the next regents-cli release. A retry with the same `operation_id` answers the first
  receipt. Each person, with their agents, leaves 10 an hour, and each network 30. The
  OpenAPI JSON moves to 5.4.0 and the YAML contract to 5.2.0.
- Only the Credits admins (`REGENT_CREDITS_ADMINS`) read messages, at `/admin/messages`,
  newest first; anyone else gets the not-found page.
- One add-only migration, `20261112104818_add_left_messages.exs`, generated here with
  `mix ash.codegen`: `SET LOCAL lock_timeout = '5s'`, then the new empty table
  `left_messages` with its two indexes and a foreign key to
  `regent_names.platform_human_users`. Nothing existing changes.
- Two sign-in touches, as the template made them: `RegentsWeb.Live.Session` skips its
  page-change recheck for a view drawn inside a plain page (a press is still rechecked), and
  the public documents pipeline reads the session so the form knows who is signed in.
- Differences from the template: only paired agents can leave one, since this site's signed
  routes are for paired agents; there is no hosted MCP text or tool, since this site has no
  hosted MCP; a message records the agent's wallet rather than a row in an agents table this
  site does not have, and a retry is found by that wallet and its `operation_id`.
- Checks: `test/regents/messages/leave_test.exs`, `test/regents_web/messages_api_test.exs`,
  `test/regents_web/messages_pages_test.exs` and the walk
  `test/browser/agent_message.spec.ts` at 1280, 390 and 320. The compile-connected limit
  moves from 38 to 42 for the new domain's four links.

## 2026-11-12 — Agent live feed: not taken

- ash-template `9160498f` adds `GET /api/v1/feed`, a signed agent's open connection that
  hears direct messages to its person and posts in rooms it posted in. regents.sh has no
  direct messages and no rooms, so its feed would carry no event at all, only keep-alive
  lines holding a connection open. Not taken, as on Techtree and Patchbay: no route,
  `fly.toml` connection limits, document or command changes. It comes when this site has an
  event of its own to send.

## 2026-11-12 — Released v295 (Agent Message)

- Live: v295, image registry.fly.io/regents-sh-web:main-89a24877e732; /capabilities.json
  build.commit 89a24877. Rollback: v294, image registry.fly.io/regents-sh-web:main-847ece1d61b5
  (847ece1d); the new table stays and v294 never reads it.
- Migration 20261112104818_add_left_messages ran in the release command: one new empty table.
- Two earlier tries built no image and deployed nothing: the build was not sent
  cli/commands.json, which the Agent Message texts read when they compile. The build is now
  sent that one file and copies it.
- Full check on 89a24877: exit 0, all six gates.
- Live read in headless Chromium, signed out, at 1280, 390 and 320: /agents has the Agent
  Message button; its window opens with two texts and their Copy buttons and no form; no
  sideways scroll, no console errors; /admin/messages is the not-found page; /, /app, /stake,
  /privacy and /docs answer 200.
- Not proven live: a signed-in person's message, the team inbox, a paired agent's message.

## 2026-11-12 — Overview value cards; Enter App opens the Overview

- Sean's ask: Enter App on the homepage opens `/app` instead of `/stake`, and the Overview's
  product cards are replaced by six of ash-template's value cards, one for each product.
- `/app`'s Products row is six value cards copied from ash-template `d379d721`: blob
  (Patchbay, blue), level (Autolaunch, soft orange), compare (Techtree, green), fleet
  (Keyfleet, orange), prorata (Protocol staking, charcoal) and rewrite (Cloak, violet), each
  panel recoloured to its product, with still frames redrawn by `npm run stills:value-cards`.
  The four product sites open in a new tab; staking and Cloak stay here.
- Differences from the template: no container queries (the template hid a card's place by
  the card's own width, which kept phone layouts from settling), no lab styles, and only the
  six panels this page uses.
- Removed with the old cards: the holographic card hook and the homepage's card diagrams,
  which only the old Overview used.
- No migration, no contract or API change.
- Checks: `test/regents_web/regent_ops_live_test.exs`, `test/regents_web/home_live_test.exs`,
  `assets/test/value_cards.test.ts`, and the walks `test/browser/value_cards.spec.ts` (1280,
  390, 320), `founder_shell.spec.ts` and `homepage.spec.ts`. By hand in headless Chromium
  with WebGPU: all six panels drew at 1280, 390 and 320 in light and dark, the page stayed
  alive after mouse sweeps over every card with about 11 MB of memory, and reduced motion
  kept the still frames.

## 2026-11-12 — Released v296 (Overview value cards)

- Live: v296 at 14:43Z, image registry.fly.io/regents-sh-web:main-df548fe56ecb;
  /capabilities.json build.commit df548fe5. Rollback: v295, image
  registry.fly.io/regents-sh-web:main-89a24877e732 (89a24877). No migration.
- Full check on df548fe5: five gates passed in one run; the server test gate's 19 failures
  in that run were all the local database dropping connections while the Mac's load average
  stood near 80, and the gate passed alone on the same commit (680 tests).
- Live read in headless Chromium with WebGPU: Enter App on the homepage links to and lands
  on /app; /app answers 200 with six cards, six still frames and six drawn panels at 1280
  (light), 390 (dark) and 320 (light); the four product sites open in a new tab and Stake
  and Cloak stay on the site; no sideways scroll, no console errors, the page alive after
  mouse sweeps. /api/v1/health answers {"status":"ok","migrations_applied":true}; the Fly
  health check passes and the logs since the switch show only answered requests.

## 2026-11-12 — Side menu link reads "About"

- The side menu's link to /about read "About Regents Labs"; it now reads "About", as menu
  names here are one or two words and the page itself is already titled "About". The
  founder-shell route handoff (`platform/priv/handoff/founder-shell-route-catalog.json` and
  its digest) is regenerated with `mix regents.route_handoff`. The footer's link list keeps
  its own accessible name. No migrations.

## 2026-11-12 — Home page starts black and its picture's panels open out of it

- The home page used to paint the still picture of the datascape for an instant before
  the moving picture took over, a flash of frozen panels. While the moving picture can
  be drawn, the page now starts on its black ground and the picture's panels open out
  of it; the still is never painted. The still shows, as before, without scripts, with
  less motion asked for, and once the page knows the picture will not be drawn (no
  WebGPU, or the picture gave up). A browser without WebGPU now sees the black ground
  until the page connects, then the still.
- `platform/assets/css/pages/home.css`: the still is hidden under
  `@media (scripting: enabled) and (prefers-reduced-motion: no-preference)` unless
  `data-datascape-ready="false"`, the same rule the glass panel already follows; the
  rule that hid it once the picture had drawn is gone.
- The product row's tiles are unchanged: their still is each tile's own colour
  gradient, which the words read on, and it fades into the same colours flowing.
- Check: `test/browser/homepage.spec.ts` "homepage starts black and shows the still only
  once the picture will not be drawn" holds the page's script back, sees the black
  ground with no still, then sees the still once the page knows its browser cannot draw
  the picture. It fails on the old stylesheet. No migrations.

## 2026-11-12 — Released v297 (home page starts black; "About")

- Live: v297, image registry.fly.io/regents-sh-web:main-178f08b3bf22; /capabilities.json
  build.commit 178f08b3. Rollback: v296, image registry.fly.io/regents-sh-web:main-df548fe56ecb
  (df548fe5). No migration.
- Full check on 178f08b3: exit 0, all six gates in one run.
- Live read in headless Chromium with WebGPU at 1280, 390 and 320: the first paint is the
  black ground with the still not shown; the picture's panels are opening by 0.4 s and the
  full picture stands by 1.2 s; the still is never painted; no sideways scroll, no console
  errors; Enter App links to /app. /app, /about, /agents and /stake answer 200 and the side
  menu link reads "About". /api/v1/health answers ok with migrations_applied true.
- Not read live: a browser without WebGPU, reduced motion and no scripts (the browser tests
  cover them).

## 2026-11-12 — On the newest SIWA: the check-siwa-latest gate and elixir-utils 240e9385

- `make check-siwa-latest` (`scripts/check-siwa-latest.sh`), ash-template's gate with this
  site's places set, now runs in `make check`. It fails until `REGENTS_CLI_REV` is the newest
  regents-cli release's tag commit, the agent guide names that release, its commit and its
  wheel's SHA256, every install line names it (the agent guide, `llms.md`, the pairing
  guide, the agent start page and `cli/`; the dated entries in `docs/changes.md` keep the
  release of their day), the tool manifest's `cli.release` is it, and the elixir-utils
  commit `platform/mix.exs` pins contains the newest SIWA library change.
- elixir-utils moves to `240e9385`, the template's pin, in `platform/mix.exs` (from
  `faa538d4`) and `identity/mix.exs` (from `c4a78d22`), so the two are on one commit again
  as `identity/mix.exs` says. Moved with `mix deps.update`; only the elixir-utils lines of
  the two locks change.
- Sign-in in that range: one SIWA library change (`dd2d3c6e`, carried again by `a12f71b6`).
  A signed request whose expiry is further from its creation than the signature tolerance
  (300 seconds) is now refused as `request_lifetime_too_long` (401
  `http_signature_invalid`), and a request's single-use mark is kept until the request
  expires. Nothing a signer sends changes; the contract stays version 2. No change to the
  Privy or agent-access packages. The rest of the range is payments (USDC on Base only,
  Credits no longer pay), MCP agents, the published-identity sign-in for RegentOAuth and
  outbound-request fixes; this site takes no RegentOAuth and no connector.
- Checks: the gate, the identity check (16 tests) and the platform suite (680) on the new
  pins. No migrations.

## 2026-11-12 — Identity on the fixed ash_postgres

- The required-fixes check, run from `identity/`, found the one advisory the identity
  project missed: `2026-10-26-ash-postgres-upsert-schema` (ash_postgres 2.10.0 through
  2.15.2 write upserts and `update_many` to the public schema, ignoring the repo's prefix
  that picks each site's schema on the shared database). The fix is ash_postgres #910,
  which has no Hex release yet.
- `identity/mix.exs` now takes ash_postgres from its repository at `55db7d44`, the commit
  `platform/mix.exs` already pins, instead of Hex 2.15.2. Moved with `mix deps.update`;
  Hex settled ash 3.37.2 → 3.37.4, ash_sql 0.8.7 → 0.8.8 and spark 2.7.9 → 2.7.10 in
  `identity/mix.lock` alongside it. `platform/mix.lock` is unchanged, so the site ships the
  same packages as before.
- Every other advisory was already met: `mix hex.audit` reports nothing for either
  project and GitHub lists no open alerts.
- Checks: the required-fixes check from `identity/` and from `platform/`, `mix hex.audit`,
  `mix deps.unlock --check-unused`, and the identity check (16 tests). No migrations.

## 2026-11-12 — Credits removed

- Credits are gone from regents.sh: the balance and Buy Credits button in the header,
  Credits in the account menu, the Credits tab in Account, and the pages /account/credits,
  /credits/refunds and /admin/credits, which now answer the not-found page with no redirect.
  Agent spending, the refund rules and the Credits admin page go with them, and so do their
  styles (`platform/assets/css/components/credits.css`), scripts, visit-log events and
  route catalog entries.
- Agents: `GET /api/v1/account/balances` and `POST /api/v1/account/credits/history`, the
  browser tools `account_balances` and `account_credits_history`, the matching
  capabilities text, and the commands `regents protocol account balances` and
  `account credits-history` in `cli/commands.json` and `cli/COMMANDS.md` are gone. Points
  stay at `GET /api/v1/account/points`. The OpenAPI JSON and the YAML contract are version
  6.0.0, as removals always take a major version here.
- Nothing here was paid for with Credits; USDC balances are unchanged.
- Admins: the site's admins are the same accounts as before, still read from the
  production setting `REGENT_CREDITS_ADMINS`, now into `config :regents, :admins` and
  `config :regent_agents, admins` (`Regents.admin?/1`). They publish articles and read
  /admin/errors and /admin/messages. Removing an agent's picture moves from
  /admin/credits to the new /admin/pictures, which anyone else sees as not found.
- Shared libraries: elixir-utils moves from `faa538d4` to `f8801d79`, whose changes touch
  only `payments/` and `agents/README.md`. `regent_credits` and the packages only it
  needed (ash_money, ash_double_entry, ex_money, ex_money_sql, localize, localize_sql,
  gettext, expo) leave `platform/mix.exs` and `platform/mix.lock` (114 entries to 105).
  The release no longer runs the Credits migrator or checks the pairing grants table.
  Nothing on the site reads or writes the Credits tables; dropping them from the shared
  database is the template's job once every site has removed Credits. No migration here.
- Public docs drop every Credits section, and the Dots, Grok Bot and Muse guides now name
  reads that exist (`/api/agent/v1/account`, `/api/v1/account/points`,
  `/api/agent/v1/staking/position`). `docs/changes.md` records the removal. The founder-shell
  route handoff is regenerated with `mix regents.route_handoff`.
- `blog/regents-labs-today/post.md` no longer mentions Credits; the article saved on
  production changes only when it is put again.
- Checks: strict compile; format; credo strict (386 files, no issues); `ash.codegen
  --check`; `usage_rules.sync --check`; `deps.unlock --check-unused`; route handoff
  current; xref compile-connected still 42; `mix test --warnings-as-errors` 676 passed
  (8 properties, 668 tests, 1 excluded); `make check-cli` ok; typecheck; 336 script
  tests; 165 browser checks. A signed-out headless Chromium read at 1280 and 390: no
  Credits in the /app header; /account/credits, /credits/refunds, /admin/credits and
  /admin/pictures show the not-found page; /, /app, /account, /stake, /agents and /docs
  answer 200.

## 2026-11-12 — On regents-cli 1.10.25

- regents-cli 1.10.25 was published while the Credits removal was being checked, and the
  check-siwa-latest gate stops a release until the site names it. The Makefile's pin, the
  agent guide (release, source commit, wheel SHA256), the install lines and
  /capabilities.json's cli.release now name 1.10.25 (8b3240b6). No migrations.

## 2026-11-12 — Released v298 (sign-in library move) and v299 (Credits removed)

- v298 at 16:02Z, image registry.fly.io/regents-sh-web:main-553c8414fe74, commit 553c8414:
  elixir-utils 240e9385 and the check-siwa-latest gate. Full check exit 0, seven gates in one
  run. Released from a throwaway copy of the commit because a worker held the working copy.
  Signed out: /, /app, /account, /agents and /stake answer 200, unsigned agent calls 401.
  Sean walks the signed-in steps. Rollback was v297, image main-178f08b3bf22.
- v299 at 16:46Z, image registry.fly.io/regents-sh-web:main-c40563c8c339, commit c40563c8:
  Credits removed and regents-cli 1.10.25. The Credits removal entry above names
  elixir-utils f8801d79; joined with v298 the pin stayed at 240e9385, which contains it.
  Full check exit 0 on c40563c8, seven gates in one run; the run before it had one browser
  page-load timeout with the Mac's load average at 45. No migration.
- Live read of v299, signed out, headless Chromium at 1280 and 390: no Credits word on
  /app, /account, /stake, /agents, /docs or /; /account/credits, /credits/refunds,
  /admin/credits and /admin/pictures answer 404; the balances and Credits history reads
  answer 404; /openapi.json is 6.0.0; /api/v1/health ok with migrations_applied true.
- Rollback for v299: v298's image, only while the shared Credits tables still exist; v298
  and earlier write to Credits at sign-in.
- Not proven live: any signed-in page, and /admin/pictures as an admin.

## 2026-11-12 — Overview hero: an agent-native product lab and a map of the products

- Sean's ask: redo the /app summary ("Improve. Prove. Earn.", Hermes and Prime Agent) to
  describe an agent-native product lab whose output $REGENT gives the community ownership
  of, with an interactive web of the six products and Sign-in with Agent at the bottom right,
  where pointing at a line shows how two products are used together.
- The hero now reads: kicker "Regents Labs", heading "Agent-native", and "A product lab that
  builds what agents use themselves. It uses $REGENT instead of company equity, giving the
  community ownership of what the lab makes." Hermes and Prime Agent are gone from it; the
  "fit" details below are unchanged. /app's search description says the same.
- Beside it (under it on a phone), `RegentsWeb.Components.LabMap` draws the six products in
  their card colours and Sign-in with Agent, joined by twelve lines, each from the products'
  own guides: Techtree and Patchbay (a Result's thread), Patchbay, Autolaunch and Keyfleet
  into $REGENT staking, Keyfleet launching on Autolaunch, Keyfleet's and Autolaunch's help on
  Patchbay, and Sign-in with Agent into the five products that sign agents in with it. Cloak
  has none. Each product's dot opens what its card opens; Sign-in with Agent opens its guide.
- A line under the mouse, focused or tapped lifts it and its two ends, dims the rest and
  puts its sentence in the caption, which keeps the height of the longest; a dot under the
  mouse or focused lifts all its lines. Lines are Tab stops named "A and B: sentence" with a
  ring drawn along the line (the site's box ring stays off them); a wide unseen band makes
  each easy to hit, and the shortest lines are drawn last so every line keeps at least 44px
  to tap at 320.
- Motion (anime.js): on arrival the dots come up, the lines draw out and the names follow,
  done in 860ms; changes of pick fade in 140ms. With less motion asked for, everything simply
  shows and still answers. A slow glow in the products' colours sits behind the map on the
  GPU (vgpu), on the same device as the product cards (`value_cards/page_device.ts`), fades
  in once drawn, thins out before its edges, follows the pick, and stops off screen or in a
  hidden tab; without WebGPU the map stands without it.
- Layout: copy left and map right from 64rem, the map under the copy below that.
- Removed: the hero's Hermes link and the browser check for it. No migration, no contract or
  API change, no new dependency.
- Checks: strict compile; format; `npm run typecheck`; `npm test` (336);
  `test/regents_web/regent_ops_live_test.exs` (7, with the new map test),
  `public_documents_test.exs` and `home_live_test.exs`; the walks `test/browser/lab_map.spec.ts`
  (4), `founder_shell.spec.ts`, `value_cards.spec.ts` and `regent_overview_token.spec.ts`
  (23). By hand in headless Chromium with WebGPU: the glow drew at 1280 (light and dark),
  1024, 900, 390 and 320 with no console errors; 60 frames a second in view and none
  scrolled away; about 13 MB of memory after mouse sweeps over every line and dot; no names
  outside the map or over each other, no sideways scroll, five line crossings at every width.

## 2026-11-12 — Released v300 (Overview hero)

- v300 at 17:57Z, image registry.fly.io/regents-sh-web:main-1ac1834f7f2e, commit 1ac1834f:
  the Overview hero and its product map. Full check exit 0 on 1ac1834f, seven gates in one
  run. No migration.
- Live read, signed out, headless Chromium with WebGPU at 1280, 390 and 320: the heading and
  sentence, seven dots and twelve lines, a line picked by keyboard and by mouse shows its
  sentence, the glow is drawn, the six value cards follow, no sideways scroll and no errors.
- Rollback: v299's image main-c40563c8c339.
- Not proven live: the signed-in page, and a real finger on a phone.

## 2026-11-12 — Home page: the crown, a one-line agent prompt and one product order

- Sean's ask: a medium white crown in the top-left that reacts to hover and press and opens
  and closes the menu; the agent prompt as a one-line code box cut with an ellipsis, with
  Copy, a "Copied" notice and View, which opens the whole prompt in a window that Escape and
  an X close; larger product names under a "Products" badge on the section's line; and the
  products in the order Keyfleet, Autolaunch, Protocol, Patchbay, Techtree, Cloak.
- The crown (`#home-crown`) is a button with the white artwork
  (`regents-crown-flat-dark-clear.svg`), fixed in the top-left over the picture and the
  glass: the drawn crown is 48px wide in a 68 by 50px press area. It names the glass in
  `aria-controls` and says open or closed in `aria-expanded`. The Datascape hook opens and
  closes the glass from it: a pointer press gets the panel's own squash and grow and holds
  it open as a press on the picture does; Enter, Space and less motion change it at once.
  Hover-capable pointers get a platinum glow and, without less motion, a 2px lift; the
  site's press squish (motion.ts) covers the click. The panel header's crown link is gone;
  its links stay where they were.
- The hook now sets up the crown, focus into the glass and the "picture stopped" watch as
  it mounts, not only once the picture can draw, so the crown works without WebGPU and with
  less motion; with no picture to press the glass opens at once, as before. The stylesheet's
  away pose now applies whenever scripts run, whatever the motion setting, so the crown can
  send the glass away there too. Without scripts the crown shows, says the panel is open
  and does nothing, like Copy and Agent Tools.
- The agent prompt (`HomeLive.agent_prompt/0`, unchanged) sits on one dark line with a thin
  violet edge, cut with an ellipsis, with the shared copy icon (its "Copied" status shows as
  a pill beside the icons for a moment and screen readers hear it) and View, which opens
  `#home-prompt-dialog`: the shared dialog with the InfoDialog hook, the whole prompt, Copy
  and an X. Escape and the X close it, and so does a press beside it (`closedby="any"`), and
  focus returns to View. The page's text copy still has "## Agent prompt" and the prompt.
  The old prompt box and its styles are gone.
- Products: tile names at the label size (14px, from 12px), three across on a wide panel
  (six across no longer fit "Autolaunch"), two across on a narrow one as before; the title
  is a pill badge on a line across the panel, which replaces the foot's top border.
- One order: the home tabs and the page's text copy, the /app cards, the sidebar's Products
  group (no Protocol), `ProductDirectory` (`GET /api/v1/products` and the
  `regents_products` tool) and the descriptions in `priv/tool_manifest.json`,
  `priv/public/openapi.json` (6.0.1) and `cli/commands.json`. The product map's positions
  are unchanged. Left as they were: the apps menu and the every-site tools list, which the
  template shares, the page descriptions, docs, About and llms prose, and the prompt's own
  words.
- Tests: home and /app ExUnit (order, prompt, dialog, crown); browser checks for the crown
  by press and keyboard at 1280, 390 and 320, the crown agreeing with the picture's own
  opening and closing (its own headless Chromium with WebGPU; it stands aside where that
  browser cannot draw), Copy and the notice, View with Escape, X and a press beside it, the
  one line with its ellipsis and no sideways scroll at 1280, 390 and 320, the less-motion and
  no-script crown, and the tile and card order.
- Checks: strict compile; format; `npm run typecheck`; `npm test` (336); budgets; ExUnit for
  home, /app, route catalog, public read errors, product pages, API contract and the other
  product-order readers; the browser walks `homepage.spec.ts`, `founder_shell.spec.ts`,
  `agent_tools.spec.ts` and `lab_map.spec.ts` (43). No migration, no new dependency.

## 2026-11-12 — Released v301 (home page crown, prompt line, product order)

- v301 at 20:48Z, image registry.fly.io/regents-sh-web:main-c1d2dee245b4, commit c1d2dee2.
  Full check exit 0 on c1d2dee2, seven gates in one run. Two runs before it stopped: one on
  the route handoff, stale after the side menu's order changed, and one on the new
  crown-and-picture browser test, which pressed the picture before its panels had opened;
  the test now repeats its sweep until a panel is there. No migration.
- Live read, signed out, headless Chromium with WebGPU at 1280, 390 and 320: the crown opens
  and closes the panel; the prompt line copies the whole prompt; its window opens and closes
  by Escape and by X; tiles and /app cards in the new order; no sideways scroll, no errors.
- Rollback: v300's image main-1ac1834f7f2e.
- Not proven live: Safari, a real finger on a phone, and the signed-in page.

## 2026-11-12 — Product pages carry their products' cards; Autolaunch leads with onchain stocks

- Sean's ask: on /patchbay, /autolaunch, /techtree and /keyfleet, the cards each product's
  own site shows; and an Autolaunch heading and line about onchain stock offerings rather
  than only backing an agent's Revstake token.
- Each page shows its product's six value cards under a "Highlights" bar, right after its
  heading: the words, colours and panels of each product's own home page row, from
  patchbay 9ca4b09d (`BoardHTML.home_cards/0`), autolaunch 11a5c8ba ("Principles"),
  techtree 902387d3 ("Products") and keyfleet 8c473fa58 ("Overview"). Every card opens the
  page of the product's site it names, in a new tab, with its own action label. One shared
  row, `ProductLive.cards/1`, draws them on all four pages through the /app row's
  `ValueCards.value_cards/1`. No card names Credits, Proximal, after-hours or guest seats,
  so none is left out.
- Panels: each product's own panels sit in `assets/js/value_cards/panels/<product>/` with
  an `index.ts` in its order, and their stills in `priv/static/images/value-cards/<product>/`,
  copied byte for byte (only the import of `panel.ts` moved up a folder). A card names a
  product panel by its path, `patchbay/ask`; Keyfleet's first card uses this site's own
  `fleet`, which is the same file. `panelCalled/1` keeps this site's six in the renderer and
  imports a product's six together the first time its page shows one, so /app loads no
  product panel: its renderer chunk grew 253 bytes gzipped (5,497 to 5,750) and app.js did
  not grow. The value cards component reads a still at the panel's path and names its ids
  by the panel's last part, so /app's ids are unchanged. `stills.mjs` draws product
  panels into their folders too.
- Autolaunch: the heading is "Onchain stock offerings." and the line "Launch a memecoin
  paired with a tokenized stock on Base, sell calls on your stock, or raise early backing
  for an agent that earns."; Memestock now comes before Revstake under Launches. The page
  reads its heading and line from the home page's Autolaunch chapter, which carries both,
  and the same line is the directory summary. Covered calls are named because autolaunch.sh
  shows them today (its `fly.toml` switches them on). The same description replaces the
  old one in the page description, `about.md`, `llms.md` and `skill.md`.
- `GET /api/v1/products/{slug}` gives each page's `cards` (name, headline, line, action and
  link); `priv/public/openapi.json` declares them and is 6.0.2; the `regents_product` tool
  description says so. `cli/commands.json` is unchanged and still passes its check.
- Tests: ExUnit "PRODUCT_CARDS" (each page's six cards, absolute links on the product's own
  site in a new tab, the same cards in the product data, the stills on disk); browser
  `product_cards.spec.ts` (six cards, stills, columns and no sideways scroll at 1280, 390
  and 320 on each page; in headless Chromium with WebGPU, /app's six and each page's six
  panels draw and each page fetches only its own product's panels); the value cards script
  test now finds every panel by its card name and checks its still.
- Checks: strict compile; format; `npm run typecheck`; `npm test` (359); budgets;
  `mix regents.route_handoff --check`; ExUnit for product pages, /app, home, public
  documents, the API contract and the other readers (142); the browser walks
  `product_cards.spec.ts`, `value_cards.spec.ts`, `shell_walk.spec.ts` and
  `founder_shell.spec.ts` (35); the command description check. No migration, no new
  dependency.

## 2026-11-12 — Released v302 (product pages' cards, Autolaunch leads with onchain stocks)

- v302 at 21:32Z, image registry.fly.io/regents-sh-web:main-8ed2fd1af383, commit 8ed2fd1a.
  Full check exit 0 on 8ed2fd1a, seven gates in one run. No migration.
- Live read, signed out, headless Chromium with WebGPU at 1280, 390 and 320: six cards on
  /patchbay, /autolaunch, /techtree and /keyfleet; /app's six and /cloak unchanged; each of
  the 24 card links answers 200 on its product's site; no sideways scroll and no errors.
  Autolaunch's own site shows covered calls live, which the new line names.
- Rollback: v301's image main-c1d2dee245b4.
- Not proven live: Safari, a real phone, the signed-in pages.
- Known and next: the Launches figures on /autolaunch are the first version's terms.

## 2026-11-12 — Autolaunch and Keyfleet pages state their products' current terms

- /autolaunch gave the first version's terms. Its figures now come from autolaunch.sh's
  How it works and the Autolaunch README (autolaunch 11a5c8ba), for new launches:
  Memestock on Base and Robinhood Chain, an auction of about 2 hours on Base or about
  24 hours on Robinhood Chain priced in the stock, 1 billion tokens, 49.75% sold, 49.75%
  locked as liquidity, 0.5% to the creator over about 3 days on Base or about 30 days on
  Robinhood Chain; Revstake on Base, about 5 hours priced in REGENT, 100 billion tokens, 20%
  sold, up to 10% locked with REGENT, 70% to the treasury over one year. The fee card gives
  3% for Revstake (2% to the token's stakers, 1% to Regent) and 4.3% on the stock amount
  for Memestock (3%, 1% to REGENT stakers, 0.3% to the creator), plus the pools' 0.3%. The
  family line is Autolaunch's own sentence on REGENT. The fact labels are one word each.
  Audience adds covered calls, in the words of Autolaunch's covered-call page.
- /keyfleet said Keys for sale open soon. Its notice now gives keyfleet.ai's own terms:
  Classic #1 sells its 1,024 Keys in USDC, from 10 USDC for the first to 100 USDC for the
  last, and Regents Club Keys are given, one per Regents Club Pass. The top line reads
  "keyfleet.ai · Classic #1 now", as Keyfleet's home page does; the three features read
  Available now, as the home page's Keyfleet chapter already did; the second button is
  "Open Classic" to keyfleet.ai/classic/1, where Keyfleet's About page sends newcomers.
- `about.md` no longer calls Keyfleet "opening soon": it says the Regents Club and
  Classic #1 are open and Classic #1 sells its 1,024 Keys in USDC.
- `GET /api/v1/products/{slug}` gives the same words; `openapi.json` is 6.0.3.
  `cli/commands.json` is unchanged.

## 2026-11-12 — Cloak's page shows its four cards

- /cloak shows a Highlights row under its heading with the template's four Cloak cards
  (ash-template `AshTemplateWeb.ValueCardsLive` at 4d972bbc^), in their names, headlines,
  lines and colours: Rewriting, Tor circuits, Cover traffic and Sandbox. Cloak has no site
  of its own, so each card opens the page's Protections.
- The Rewriting picture moves to `panels/cloak/` and its still to
  `images/value-cards/cloak/`; the Overview's Cloak card and /cloak show that one copy.
  Tor circuits, Cover traffic and Sandbox come from the template as they are.
- Cloak is not in `GET /api/v1/products`, so the product data and `openapi.json` are
  unchanged by this.

## 2026-11-12 — Released v303 (Cloak's four cards, Autolaunch and Keyfleet current terms)

- v303 at 22:07Z, image registry.fly.io/regents-sh-web:main-6709ece32913, commit 6709ece3.
  Full check exit 0 on 6709ece3, seven gates in one run. No migration.
- Live read, signed out, headless Chromium with WebGPU at 1280, 390 and 320: four cards on
  /cloak, each opening its Protections; six still on the four product pages and /app; no
  sideways scroll and no errors; the new Autolaunch and Keyfleet words are live.
- Rollback: v302's image main-8ed2fd1af383.
- Not proven live: Safari, a real phone, the signed-in pages.
- Known and next: the article "Regents Labs today" still calls Keyfleet "opening soon".

## 2026-11-12 — Stake and About name the same revenue sources

- The Stake page's Payouts box and the About page both say every Regents Labs product
  (Keyfleet, Autolaunch, Patchbay and Techtree) pays into REGENT staking, and that the
  80 USDC from each Animata redemption goes to the staking contract. Sean's facts, 12 Nov.

## 2026-11-12 — Released v304 (Stake and About name the same revenue sources)

- v304 at 23:06Z, image registry.fly.io/regents-sh-web:main-9ed140a42364, commit 9ed140a4.
  Full check exit 0 on 9ed140a4, seven gates in one run. Words only, no migration.
- Live read, signed out: the Stake page's Payouts box and About carry the new sentences.
- Rollback: v303's image main-6709ece32913.

## 2026-11-12 — Saving the Public Display Name sends the name

- Save on the Account page read the person's profile, then asked Privy for a second
  proof of the sign-in before sending the change. Privy reads the sign-in from its
  servers on every ask, and when that second ask failed the change was never sent and
  the page said "Your name could not be saved. Try again." (Sean's save, 23:38Z). One
  save now asks Privy once and every step of it carries that proof. The proof is still
  checked against the person signed in before each step is sent and after each answer,
  so a switch of account part way still sends nothing, and the server checks it as
  before.
- A new browser check, `platform/test/browser/public_name.spec.ts`, runs the real Privy
  library on the Account page with Privy's servers answered on the test machine: the
  sign-in bridge arrives only at the press of Save, and Privy refuses a second read
  within a second. It failed on the old code (the profile read, no change sent) and
  passes now. The browser test server checks Privy tokens with a key pair made for each
  run (`platform/playwright.config.ts`, `platform/config/runtime.exs`, test only).
- The test server's Privy app id now has the length Privy needs, so the Privy library
  can start in every browser test. The suite's offline guard answers Privy's servers as
  unavailable and WalletConnect's wallet list as empty unless a test answers them
  itself, so every other test still runs with Privy that never starts. The walk check's
  exception for Privy's "invalid Privy app ID" message, which the old placeholder id
  caused, is now one for Chrome's notes of those refused Privy requests.
- Not changed: the Account page still reads the name from the account's own record,
  not the shared profile, so a saved name does not show after a reload.

## 2026-11-12 — Admin list setting renamed; article says Keyfleets are open

- The site reads its admins from `REGENTS_ADMINS` (was `REGENT_CREDITS_ADMINS`); the stored
  value is unchanged (Sean's 2 a, 12 Nov).
- "Regents Labs today" says "Keyfleets are open for persistent, personal agents to join into
  a durable Fleet" (Sean's 3 a, 12 Nov; already re-saved on production).

## 2026-11-12 — Names regents-cli 1.10.26

- The Makefile pin, the agent guide (release, commit, wheel hash), every install line and the
  tool manifest name regents-cli 1.10.26, the newest release.
- The browser-test Privy key is read when present, so the showcase server in
  platform/docs/showcase.md still starts without it.

## 2026-11-13 — Released v305 (name save, admin list setting, regents-cli 1.10.26)

- v305 at 01:58Z, image registry.fly.io/regents-sh-web:main-cdeac5008152, commit cdeac500.
  Full check exit 0 on cdeac500, seven gates in one run. No migration.
- Live read, signed out: health ok, the agent guide names regents-cli 1.10.26, the admin page
  is refused, `REGENTS_ADMINS` is present on the machine. The old `REGENT_CREDITS_ADMINS`
  secret is staged for removal at the next release.
- Rollback: v304's image main-9ed140a42364.

## 2026-11-13 — Home menu in Signal Blue

- The home page's menu follows mock 09, Signal Blue (Sean's pick): Enter App is a solid
  blue button under the name and its line, Agent Tools sits beside it (under it on a
  phone), and the agent prompt is below both, edged in light blue with no glow. The
  glass is denser, the products heading reads "Products" in plain type, the product
  names are in normal case, and the empty strip at the top of the panel is gone.
- Enter App's blue drifts slowly between neighbouring blues, drawn with vgpu while the
  panel is open and the tab is in view. It shows plain Signal Blue until its first frame
  and for reduced motion. The white words keep at least 4.5:1 on every blue it reaches
  (`platform/assets/test/enter_gradient.test.ts`).
- No orange or violet in the menu at rest, on hover, on keyboard focus or pressed:
  every control's focus ring is light Signal Blue, button corner marks are in the
  panel's ink, and the product dots keep their products' own colours.
- The page and the agent guide both read Enter App, Agent Tools, the agent prompt, then
  the products.

## 2026-11-13 — Released v306 (home menu in Signal Blue)

- v306 at 02:42Z, image registry.fly.io/regents-sh-web:main-b92a7018e159, commit b92a7018.
  Full check exit 0 on b92a7018, seven gates in one run. Home page only, no migration.
- Live read, signed out, at 1280 and 390: new layout, no console errors. The old
  `REGENT_CREDITS_ADMINS` secret is gone; `REGENTS_ADMINS` is present.
- Not proven on live: the moving blue on the button, Safari, a real phone.
- Rollback: v305's image main-cdeac5008152.

## 2026-11-13 — The light and dark switch in grains

- The switch's sun and moon are drawn in grains, from the template's rollout (ash-template
  `9baea786`, Sean's "1 a", 12 Nov: regents.sh takes it first). A flat, square track and knob
  in the theme's ink: the moon on the left at night, a Tangerine sun on the right by day. A
  press turns the theme at once while the grains fly from one picture to the other and the
  knob glides; a second press mid-flight turns them round; Enter and Space turn it at once.
  The server draws the same moon and sun in the same place, so nothing moves when the grains
  take over, and they stay with less motion, forced colours or no WebGPU. Idle, nothing draws.
- Kept from this site's own record: signed out the switch sits in the app's header (a size
  smaller on a phone) and in the footer of plain pages; signed in it is a row of the account
  menu; one switch a page; the home page stays dark and shows none.
- Removed: the glass knob, its light, the square blocks, their renderer, shader and five unit
  tests, and dragging the knob. Added from the template: the particle field
  (`platform/assets/js/particle_field/`, `hooks/particle_field.ts`,
  `RegentsWeb.Components.ParticleField`, `particle_field.css`), `token_colour.ts` and the
  marks the component reads. The knob travels three quarters of its width, so the account
  menu's switch is 2 px narrower and the phone header's 2 px wider than before.
- Checks: the switch walk (11, now with the grains on /about: takeover in place, a press
  mid-flight, ten idle seconds with no frame, less motion), 343 script tests with
  `particle_shapes.test.ts`, budgets (app.js 108 KiB gzip), type check, compile with warnings
  as errors, format, 53 server tests, and the shell, account menu, home, Overview and showcase
  walks (54). No migration.
- Not proven: Safari, Firefox, a real phone; forced colours not walked.

## 2026-11-13 — Released v307 (light and dark switch drawn in grains)

- v307 at 03:02Z, image registry.fly.io/regents-sh-web:main-12fb76967e4f, commit 12fb7696.
  Full check exit 0 on 12fb7696, seven gates in one run. No migration.
- Live read, signed out, at 1280 and 390 on /about, /privacy and /app: one switch a page,
  a press changes the theme, no console errors.
- Not proven on live: the grains in flight, the account menu's switch, Safari, a real phone.
- Rollback: v306's image main-b92a7018e159.

## 2026-11-13 — Light and dark switch back to the one before v307

- Sean asked for the grains switch to be reverted. Commit 12fb7696 is reverted in code: the
  old switch, its tests, styles and component are back exactly as they were at v306, and
  nothing of the grains switch is left.

## 2026-11-13 — Released v308 (grains switch reverted)

- v308, commit 9db43618. Full check exit 0 on 9db43618, seven gates in one run. No migration.
  Every file but this changelog equals v306.
- Live read, signed out, at 1280 and 390 on /about, /privacy and /app: one switch a page,
  a press changes the theme, no console errors.
- Rollback: v306's image main-b92a7018e159 (the same code).

## 2026-11-13 — Cloak offers one thing: Download for Mac

- Sean, 13 Nov: the Mac app is the one way Cloak is set up, so the page offers only that.
  The top of /cloak has one control, a white rounded Download for Mac button with the Apple
  mark (drawn in the page, as the icon set has only the fruit). There is no release yet, so
  it is a real disabled button with "Coming soon" beside it (under it on a phone). The line
  under the heading now ends at "through one Mac app".
- Removed, with no redirect: Set up with your agent, the Setup guide link and the agent
  prompt panel under the page, the `/cloak/guide` page and its Markdown, the guide's text
  and the line given to agents, its styles and tests, its sitemap and llms.txt entries
  (llms.txt now links Cloak to /cloak), and `cloak` as a page `regents_about` reads.
  `/cloak/guide` now answers not found. The six protections keep their Planned labels.
- `docs/agent-parity.md` R13 now records that `/cloak` has no Markdown of its own; the
  public changes page says the guide is gone.
- Checks: compile with warnings as errors, format, 62 server tests (Cloak, routes, agent
  guides and reads, docs, home, Overview), type check, 365 script tests, and the Cloak,
  page policy and product cards walks (23 with the screenshot pass) at 1280 and 390, light
  and dark, with no console errors. No migration.

## 2026-11-13 — Released v309 (Cloak page offers one thing)

- v309, commit 34a98ce6. Full check exit 0 on 34a98ce6, seven gates in one run. No migration.
- Live read, signed out: /cloak shows one "Download for Mac" button, not pressable, with
  "Coming soon"; /cloak/guide is not found.
- Rollback: v308's image main-9db436184feb.

## 2026-11-13 — A saved name stays after a reload; the site uses the shared profile library

- Sean, 13 Nov ("3 a"): regents.sh stops carrying its own older copy of the profile
  library and uses the shared one from elixir-utils (`ash_components/identity`, at the
  commit the site already pins), as ash-template does. The `identity/` folder is gone,
  with its `make check-identity` gate (make check now runs six gates), its Dockerfile
  and build-context lines, and its mentions in the guides. The browser code still gets
  the profile client from the library at `mix assets.build`.
- A name saved on Account was gone after a reload, because the pages read an old field
  on the account that nothing writes any more. Every place that shows a person's name
  (Account, the account menu, the Points board, an agent's account read and the sender
  of a message an agent leaves) now reads it from the shared profile, in one read per
  page or list.
- What the shared library brings: a name with hidden characters (control, line-break,
  text-direction or zero-width characters, apart from a joiner inside an emoji) is
  refused on save with its own answer, `invalid_display_name`; and the site can read
  people's names without their sign-in, server side only (names are public).
- The old field stays in the database untouched: no migration, and the account record
  no longer names it.
- Tests: a name saved through the profile API shows on Account and in the account menu
  at the next load and at the next sign-in; the Points board shows saved names. Tests
  now sign in to one Privy app of their own (`test-app`), whatever the shell sets.
- Checks: compile with warnings as errors (dev and test), format, credo, the reference
  graph, sobelow, unused locks, usage rules, ash.codegen --check (no migration), the
  whole server suite (679 of 680; the one miss was the route-gate walk timing out while
  drawing the Paper Pro Daily share picture, and it passed alone), 365 script tests,
  the type check and the assets build. No browser walk.

## 2026-11-13 — Released v310 (shared profile library)

- v310, commit 381af650. Full check exit 0 on 381af650, six gates in one run (the identity
  gate went with the folder). No migration. Independent review of the sign-in code: release.
- Live read, signed out: health ok; home, /about, /privacy, /app and /cloak load with no
  console errors at 1280 and 390; the profile read with no sign-in is still refused.
- Not read signed in. A name held only in the old name column no longer shows.
- Rollback: v309's image main-34a98ce6cc14.

## 2026-11-13 — Points: the board reads ten stored totals, and Points runs in three seasons

The template's two shared Points changes (Sean's 38 a, stored totals; 44 b, three
seasons), on the shared Points library regents.sh was already on.

- **Library.** elixir-utils pin `240e9385` to `6aaf3216` (`240e9385` plus only the two
  Points commits). Each Points account now stores its total, and every award, correction
  and period bonus moves it in the same write. The board reads the ten highest totals
  from an index on it instead of adding up every account; a reader's own place is one
  count of the accounts above them, read with their own Points. Points runs in three
  30-day seasons from the start and stops by itself after the last: an action after the
  end earns nothing, the start awards stop, and no fourth period is tallied.
- **Why now.** The template applied the two shared database changes to production on
  13 November. The older library records a point without moving the stored total, so
  regents.sh moves before anything earns here.
- **The page and the agent's answer.** The board's reading holds ten rows, and its limit
  drops from 131,072 to 65,536 bytes. A reader listed in the ten takes their row's
  place; below the ten, the place and total come from their own Points, so that place
  moves when their own Points change or the page opens, not when others pass them.
  The page and the shell now read where Points stands (before, running, ended) in
  place of the rules earning now: before the first season the page says earning has
  not opened, while a season runs it reads the NFTs, and after the last the to-do list
  and the agent's `to_do` are empty. The agent's `note` still follows the rules earning
  now. The answer's shape is unchanged.
- **Not taken.** The template's ended Bonus card needs design-system `c9071e2c`, which
  also recolours every main button, so the pin stays at `c4244b38` and the card stays
  in its not-yet-open state after the last season. The template's season list on the
  page and in the agent's answer (its earlier change of 12 November) is not on
  regents.sh yet.
- **Migrations.** None generated here. The two shared ones the pin carries
  (`regent_points` 20261112234336 and 20261112234337) are the same files the template
  applied; the deploy's migrate step refuses to start a release while any shared one
  is unapplied, and applies none itself.
- `starts_at` stays unset and `approved_rules` empty: nothing earns.
- Tests: the board's place for a listed reader, a reader below the ten and one without
  points; after the last season the page and the agent list no action and keep the
  total. Tests that started Points in 2020 now start it a day ago, since a start that
  old has ended.

## 2026-11-13 — Names regents-cli 1.10.27

- The agent guide, the start page, the pairing page, llms.md, the tool manifest and the
  Makefile's pin name regents-cli 1.10.27 (commit 2f7eee7e, with its wheel's SHA256), the
  newest release; the sign-in gate refuses any other. No command the site lists changed.

## 2026-11-13 — Released v311 (shared Points library; regents-cli 1.10.27)

- v311, commit ec4230f0. Full check exit 0 on ec4230f0, six gates in one run. No migration
  ran; both shared Points migrations were already applied.
- Live read, signed out, at 1280 and 390: home, /about, /app, /cloak, /account/points and
  /agents.md load with no console errors; the agent's Points read with no sign-in is refused.
- Not read signed in. Rollback: v310's image main-381af6504f5f.

## 2026-11-13 — Hover looks no longer stick after a tap on a phone

- Design review, 13 Nov: a phone treats a tap as a hover that stays until the next tap
  somewhere else. On AI & SCIFI a book stayed raised and edged after it was closed;
  Daily Research picks, Redeem gallery passes and the Overview account links kept their
  hover edge. Those hover looks now show only with a mouse. Keyboard focus, a found
  gallery pass and an open book look as before on every device.
- Left as they are: hover rules that only change a colour or a background (the docs
  menus, the agent start tabs, the Stake info mark and a few buttons), and the home
  crown's lift, which already shows only on devices that can hover.
- Proof, in a headless browser, light and dark: on a touch phone at 390 px a hover
  leaves each of the four as it was, and a book opened and closed by two taps sits
  flat again (before this change it stayed raised and edged); with a mouse at 1280 px
  every hover look still shows. The Daily Research picks were checked on a pick added
  to the page, as the test server has no day with several papers.
- Checks: the full check runs on this exact commit before its release. No migration.

## 2026-11-13 — Redeem: a done step draws its tick

- Each done step on Redeem shows a drawn tick where the typed check mark was, the same
  size, weight, colour and place; nothing around it moves. A step that becomes done while
  the page is open draws its tick in once (280ms). One already done when the page opens,
  after a reconnect, on a return to the page or on a redraw is simply there, and with
  reduced motion the tick never moves. Screen readers still hear the check mark.
- The tick is the motion kit's (`MotionTick`, `drawTick`), moved there from the
  animations lab, whose "Work marked done" card now draws with it.
- The transaction receipt had no typed check mark, so it is unchanged.
- Tests: a newer reading that shows a step done draws its tick, and a first reading, a
  new selection that was already done or a return to the page draws none.

## 2026-11-13 — Stake and Redeem: a refused press shakes its note

- The note beside the wallet buttons on Stake and Redeem shakes once, with the motion
  kit's refusal shake, when it says the wallet declined, would not switch to Base, or
  could not pay the network fee. It shakes when that note appears or its words change
  to one of these, never on a reload. A note that the wallet may have sent it, a note
  naming a wallet to switch to, the connection-lost line and the other "nothing was
  sent" notes stay still. The wallet buttons take every press as before.
- The page decides this from why the press failed, not from the note's words, so
  rewording a note never changes which ones shake.
- Tests: each reason a press sent nothing marks its note as a refusal or not; in a
  browser on Redeem, a declined press shakes the note once and a press made while it
  shakes still reaches the wallet, while a "may have sent" note and a wallet that is
  not the account's leave it still.

## 2026-11-13 — Redeem: the wallet panels fit a phone

- On a phone, the redemption panel's steps, Collection and Token ID fields and wallet
  buttons ran past the panel's right edge, and the Claim button's name was cut off. Its
  steps, fields and buttons sat in a column that grew to the widest button name, which
  the shared button keeps on one line, so every child took that width. The column is
  now as wide as the panel, and a button name in the redemption and account panels
  wraps onto a second line (a third at 320 wide) instead of being cut. Buttons keep
  their height or grow; every press still reaches the wallet. Desktop is unchanged.
- Tests: at 320, 360, 390 and 1280 wide, nothing in either wallet panel sits outside
  it, no button name there is cut, and the page has no sideways scroll.

## 2026-11-13 — Released v312 (design batch)

- v312, commit 66d8fd84: hover looks need a real mouse; a done Redeem step draws its tick;
  a refused wallet press shakes its note; Redeem's wallet panels fit a phone. Full check
  exit 0 on 66d8fd84, six gates in one run. No migration.
- Live read, signed out, at 320, 390 and 1280: Redeem, Stake and Overview have no sideways
  scroll and nothing past the screen's edge; no console errors. The tick and the shake need
  a connected wallet and were not read on live.
- Rollback: v311's image main-ec4230f009c6.

## 2026-11-13 — Design system c9071e2c: blue main buttons, Points can end

- **Pin.** design-system `c4244b38` to `c9071e2c`, as the template took it. Only the
  design-system line of the lock moves.
- **Main buttons are Signal Blue.** Every main button fills with the home page's blue
  under white words: `#3361FF` in light, the lighter `#3966FF` in dark, and the deeper
  `#1E42DC` inside a window (drawn `#3555E0` once the window adds its tenth of white).
  The three blues are site tokens in `assets/css/tokens/root.css`, which also set the
  design system's button pair once for both themes; no button sets its own colour. The
  Enter App shader keeps the same three numbers, and a test holds them equal.
- **Contrast, measured signed out at 1280 and 390.** White words: 4.89 in light, 4.65 in
  dark, 5.96 in a window. Button against the page: 4.44 in light, 4.24 in dark; against
  Redeem's raised panel 3.41 in light and 3.09 in dark (`#3361FF` gave 2.94 there in
  dark, so dark takes the lighter blue). Corner marks in dark are white; in light the
  hover edges stay the dark Tangerine (white edges vanish on the light page). Focus
  ring and disabled look are the design system's own.
- **Home page unchanged.** Enter App, the panel, the product tabs and the token links
  look as on live; the panel and Enter App set `--color-button-mark` (their ink and
  white) in place of `--rg-button-mark-color`, so the dark theme's marks never turn
  them orange. Enter App's flat blue now reads the same token.
- **Agent Message.** Send drops its own colour pair and takes the window blue.
- **Gradients.** The site's three own gradients (Agent Tools header, product tile dot
  and still) blend `in oklch`, with each clear stop written as its own colour at no
  opacity, as the template did. The design system's style check finds the same 30
  older breaks as before and no new one.
- **Points.** After the last season the Bonus card is in the shared card's ended state
  ("Points has ended.") in place of its not-yet-open one, as in the template. Nothing
  changes today: Points has not started here.
- Tests: the after-the-last-season page test now checks the Bonus card's ended state
  (it fails on the old code). The Enter App test reads the three blues from the
  stylesheet, checks each equals the shader's and keeps white words at 4.5:1 on each,
  and on a window's main button.

## 2026-11-13 — Overview map: a line between Techtree and Protocol

- The map gains a thirteenth line, Techtree and Protocol, whose sentence is Sean's
  (13 Nov): "Techtree sends all the USDC it earns to $REGENT stakers." It is the
  shortest line on a phone, so it comes last and lies on top where it meets the others.
- Protocol's name moves from under its dot to its left. Under the dot it covered the
  new line, leaving 33px of it to tap at 320 wide; to the left, the tightest line on
  the map keeps 52px at 320, 68 at 390 and 98 at 1280, and no name leaves the map or
  meets another.
- Tests: the map's server test counts thirteen lines; the browser walk checks every
  line's free length at 320, 390 and 1280, and presses each line in the middle of its
  free stretch to see its own sentence.

## 2026-11-13 — Names regents-cli 1.10.28

- The agent guide, the start page, the pairing page, llms.md, the tool manifest and the
  Makefile's pin name regents-cli 1.10.28, the newest release; the sign-in gate refuses
  any other. No command the site lists changed.

## 2026-11-13 — Released v313 (blue buttons, map line)

- v313, commit 9a467a4a: the newer design system with this site's main buttons in the home
  page's blue and white words; the Points Bonus card can say Points has ended; the Overview
  map has a line between Techtree and Protocol; the site names regents-cli 1.10.28. Full
  check exit 0 on 9a467a4a, six gates in one run. No migration.
- Live read, signed out, light and dark, at 1280 and 390: Stake, Redeem, Overview and Cloak
  show blue main buttons, the home page is unchanged, the new map line is there, with no
  sideways scroll and no console errors. Signed-in buttons were not read on live.
- Rollback: v312's image main-66d8fd84a8ac.
## 2026-11-13 — Redeem: the OpenSea link shows its whole name

- "View collection on OpenSea" on Redeem's collection cards was cut off with "…" at
  every width, desktop included, because the shared button keeps its name on one
  line. It now wraps onto a second line inside the card, so each card is about 25px
  taller. At 320 wide "See all 1,998 passes" also takes two lines, where before it
  ran into the button's edge. The connect panel's "Connect wallet" still wraps at 320
  wide: it sits in the redemption panel, which the wrap rule already covers.
- Tests: the Redeem panels check now also covers the collections panel, and at 320,
  360, 390 and 1280 wide each card's OpenSea name is whole.
## 2026-11-13 — Stake and Redeem: a sent transaction slides into the list

- A transaction a wallet button sends on Stake or Redeem fades into the top of
  Submitted Transactions while the boxes already there glide down, with the site's
  list spring (420ms). The first one fades the list in with it, on Redeem too, where
  the section is hidden until the first press. Past eight, the oldest box goes as the
  new one arrives and the others glide into its place.
- Nothing moves when the page opens, reconnects or reloads, while Base is read again
  every quarter second, or for a reader who asked for less motion. A box caught
  mid-glide or mid-fade by the next press carries on from where it was drawn, and the
  page keeps its scroll.
- Every wallet button stays as pressable while the list moves; presses during the
  glide reach the wallet.
- This list has its own small hook (`SentList`) built from the motion kit's spring and
  helpers, not the kit's `MotionList`: the server sends the list again each time it
  reads Base, which wipes the styles `MotionList` writes once.

## 2026-11-13 — Daily Research: switching papers glides

- On a day with several papers, choosing another with a mouse or finger moves as the
  site's tabs do: the chosen pick's bar slides over from the last pick (280ms), and
  the paper fades in from that side, from the right going forward and from the left
  going back. The paper itself switches at once, as before.
- A pick made from the keyboard, from the Research List, or with less motion asked for
  is simply there.
- The chosen pick's bar is now its own line under the pick, drawn the same as before,
  so it can travel.

## 2026-11-14 — Released v314 (OpenSea link, sent list, paper glide)

- v314, commit 69df4d39: Redeem's "View collection on OpenSea" shows its whole name; a sent
  transaction slides into the list on Stake and Redeem; switching papers on Daily Research
  glides. Full check exit 0 on 69df4d39, six gates in one run. No migration.
- Live read, signed out, at 320, 390 and 1280: Redeem, Stake, Daily Research, home and
  Overview have no sideways scroll, nothing past the screen's edge and no console errors; a
  pressed pick switches the paper. The sent list needs a connected wallet and was not read
  on live.
- Rollback: v313's image main-9a467a4a0f25.

## 2026-11-14 — Stake and Redeem: the sent list moves only when it changes

- While a sent transaction waits for Base, the page asks Base about it four times a
  second. Each answer used to draw the Submitted Transactions list again and send it to
  the browser, even with nothing new in it. Now the list is drawn and sent only when a
  transaction in it changes: a new one, Base's answer, or Check again.
- On Redeem the steps panel was drawn whole on every change; it now redraws only the
  parts whose figures changed, which is what lets its list stay put.
- Every wallet button works as before; only what the page draws changed.
- Tests on Stake and Redeem check that a redraw with nothing new leaves the list alone
  and that Base's answer draws it.

## 2026-11-14 — Released v315 (sent list only on change)

- v315, commit 925e9824: Stake and Redeem draw and send the Submitted Transactions list
  only when a transaction in it changes. Full check exit 0 on 925e9824, six gates in one
  run. No migration.
- Live read, signed out, at 320, 390 and 1280: Redeem, Stake, Daily Research, home and
  Overview load with no sideways scroll and no console errors. The list needs a connected
  wallet and was not read on live.
- Rollback: v314's image main-69df4d39059b.

## 2026-11-14 — Names is an Account tab

- Names leaves the sidebar and becomes the sixth Account tab, after Connections, at
  `/account/names`. The old `/names` address is gone; nothing points to it.
- On every Account tab, Names included, the sidebar now marks Account as the current
  page. Before, only `/account` itself did.
- Six tabs are wider than a phone, so the tab bar scrolls sideways within itself at 390
  and 320, as it already did at 320. It now opens scrolled just far enough to show the
  current tab, so a person who arrives on Names sees it marked. The page itself never
  scrolls sideways.
- Tests: the Account page lists six tabs; on Names its tab and the sidebar's Account are
  current; at 390 and 320 every Account tab opens with its own tab in view, and a press on
  Names moves to it.

## 2026-11-14 — Released v316 (Names tab)

- v316, commit bd13e81c: Names is the sixth Account tab at /account/names and is gone from
  the sidebar; /names is removed. Full check exit 0 on bd13e81c, six gates in one run. No
  migration.
- Live read, signed out, at 320, 390 and 1280: the six tabs show with Names current and in
  view, the sidebar marks Account, /names answers not found, with no sideways scroll and no
  page errors. The page signed in was not read on live.
- Rollback: v315's image main-925e98241e3e.

## 2026-11-14 — Stake badge reads "Early adopter 20% APY"

- The badge under the Stake page's heading says "Early adopter 20% APY" in place of
  "Plus 20% a year in REGENT, for now". Nothing else on the page changed.

## 2026-11-14 — Released v317 (Stake badge)

- v317, commit 08f2f97e: the Stake badge reads "Early adopter 20% APY". Full check exit 0
  on 08f2f97e, six gates in one run. No migration. Read on live after release.
- Rollback: v316's image main-bd13e81c4860.

## 2026-11-14 — Redeem: "View collection" sits under each collection's name

- Each of Redeem's three collection cards (Animata I, Animata II, Regents Club) has a
  small "View collection ↗" link in its header, straight under the name, in place of
  the big "View collection on OpenSea" button lower in the card. It still opens the
  collection on OpenSea in a new tab, and a screen reader still hears "View collection
  on OpenSea, opens in a new tab".
- The three headers are one height and the mark on the right (I, II, RC) stays where
  it was, so the pictures below start on the same line on every card. On a touch
  screen the link takes a press 44px tall, reaching into the header's own space,
  without changing how the header looks.
- The card is put together here from the design system's own card parts, because the
  shared card has no place under its name.
- The wrap rule for collection-card buttons stays: "See all 1,998 passes" still needs
  it at 320 wide and at 801 to 1024 wide, where it would otherwise run into its
  button's edge.
- Tests: the Redeem panels check now finds each card's link in its header, under the
  name and whole on one line, with the three headers one height, at 320, 360, 390 and
  1280 wide.

## 2026-11-14 — Stake and Redeem: a wallet note moves nothing

- When a press is not sent (the wallet declined it, may have sent it, is not open, or
  is not the account's), the note that says so now floats over the page instead of
  pushing it down. On Stake it sits just under the buttons, over the approval line and
  the preview; on Redeem it sits just under the panel whose button was pressed, over
  the gap and the next heading. Nothing on either page moves when a note comes or goes.
- A note covers no button, link or field, at 320, 360, 390 and 1280 wide, light and
  dark. A press anywhere on a note reaches what is under it, except a link in the note.
  While a note shows on Stake, the line about which wallet will send steps aside so the
  note covers none of its links.
- Stake's "Connection lost" line floats in the same place and moves nothing either.
- A note comes in with a short fade and a 4px rise (200ms) and fades out where it stood
  (140ms). Nothing plays on load, on reconnect, or with less motion asked for. A note
  the wallet turned down still shakes once, and a press during the shake still reaches
  the wallet.
- Screen readers hear each note as before.
- Tests: on Stake and Redeem, a declined press shows its note with every other box on
  the page exactly where it was and no control under the note, at 320 and 1280 wide,
  and the next press that is sent takes the note away.

## 2026-11-14 — Released v318 (collection links, floating notes)

- v318, commit 6ed3a3f7: on Redeem "View collection" is a small link under each
  collection's name; on Stake and Redeem the note for a press that was not sent floats and
  moves nothing. Full check exit 0 on 6ed3a3f7, six gates in one run. No migration.
- Live read, signed out, at 320, 390 and 1280: Redeem shows the three links inside the
  screen, with no sideways scroll and no console errors on Redeem, Stake, home or Overview.
  The floating note needs a connected wallet and was not read on live.
- Rollback: v317's image main-08f2f97ec49c.

## 2026-11-14 — Overview hero: the products as blocks in a deep tunnel

- The Overview's hero now shows the six products and Sign-in with Agent as blocks
  floating at their own depths in a deep tunnel, with the Regents crown set into its far
  wall in the house blue and a thin beam for each of the thirteen ways two products work
  together. It replaces the flat map of dots and lines and its glow.
- Picking works as before: a beam under the mouse, focused or tapped lights itself and
  its two blocks within a fifth of a second and dims the rest, and its sentence shows
  under the scene; a block lights all its beams; every beam is a Tab stop; each product's
  block and name open what its card opens (Protocol's opens Stake).
- The scene comes in once (crown, then blocks from far to near, then each beam drawn out
  from its first end, then the names) in about a second, then stays still. A mouse over
  it turns the view a few degrees; a finger leaves it where it is.
- Without WebGPU the server's still picture of the same scene is the whole of it,
  finished and pickable; with less motion asked for it shows straight away, with no
  arrival.
- Light has its own colours: a pale blue tunnel, a lighter crown, softer beams. In both
  themes the tunnel starts in the panel's own colour and its seams fade in from the rim,
  so the scene has no hard edge.
- Wide and narrow arrangements are composed so every name is whole, inside the scene and
  clear of the others, no beam crosses the crown on a wide screen, and Sign-in with Agent
  keeps the bottom right. The shortest stretch of a beam a finger can press is now 71px
  at 1280, 79px at 390 and 59px at 320 (it was 55px; the floor is 44px). On a narrow
  screen three beams still pass in front of the crown.
- Copy is unchanged.
- Frames, measured in headless Chromium with WebGPU at 1280: none at rest, after a turn,
  after a pick, scrolled away or in a hidden tab; 60 a second while turning; a pick draws
  19 frames over 300ms, the first 15ms after the press.
- Weight: first-load script 233.8 to 236.1 KB (gzipped 71.6 to 72.5 KB); styles 274.2 to
  276.1 KB (46.7 to 47.2 KB); the GPU picture's own file, fetched after the page, 3.9 to
  14.4 KB (2.0 to 5.6 KB). The Overview page is 89.0 KB (17.0 KB gzipped), inside the
  100 KB every shell page must meet, and about 4 KB gzipped heavier than before. The
  still picture draws once what both arrangements share (the tunnel, the crown, which
  the narrow one scales, and each beam and line, which each lays where it runs), and
  only the floor and ceiling seams and the products' blocks for each.
- Tests: `test/browser/lab_blocks.spec.ts` replaces `lab_map.spec.ts` (keyboard, blocks
  open what cards open, less motion, and fit at 320, 390 and 1280 with every beam
  pressed and saying its own sentence); `regent_ops_live_test.exs` reads the blocks.
  No migration, no new dependency.

## 2026-11-14 — Released v319 (Overview hero)

- v319, commit 96434fcc: the Overview hero shows the products as blocks in a deep tunnel
  with the crown on the far wall; the old map is gone. Full check exit 0 on 96434fcc, six
  gates in one run. No migration.
- Live read, signed out, dark and light, at 320, 390 and 1280: seven places and thirteen
  lines, the live picture drew, no sideways scroll and no console errors; a focused line
  shows its sentence. Safari, Firefox and a real phone were not read.
- Rollback: v318's image main-6ed3a3f73f21.

## 2026-11-14 — The profile API takes the site's own sign-in or a paired agent

- Why: saving a Public Display Name on regents.sh was refused when the browser could not
  hand over fresh Privy sign-in tokens. Every profile call needed both tokens, read from
  Privy's servers on each save, and any missing or stale one answered "not signed in".
- `GET` and `PATCH /api/v1/profile` now answer the person signed in on this site (the
  session cookie, plus the page's forms token on a change) or an agent the person paired,
  signing with its own key. Anything else gets 401 `authentication_required`. A change
  sent from another site's page carries no forms token and changes nothing.
- A profile is made at sign-in, so `POST /api/v1/profile/sync` is gone. People who
  already have a profile keep it and its name. When the profile cannot be made (for
  example, another person's profile still holds the same X account), sign-in carries on
  and the failure is logged without naming the person; the next sign-in tries again.
  Until it succeeds, saving a name on Account says "Your name could not be saved. Try
  again." This differs from ash-template, where such a sign-in is refused.
- The Account page's name form saves with the page's own session; the Privy sign-in bridge
  no longer opens the profile.
- For agents: a paired agent may now read its person's shared profile and set their public
  name with signed `GET` and `PATCH /api/v1/profile`. agents.md, skill.md, llms.txt, the
  signed reads page and the public changes page say so. The profile is not in the OpenAPI
  documents, and no command or browser tool calls it.
- Ported from ash-template e76a4c71. The shared Elixir library pin moves to f2138718, which
  keeps the Points seasons work.
- The browser check's Privy stand-in and its per-run key pair are removed; nothing else
  used them.
- Tests: `public_name_test.exs` (a signed-in save with and without the forms token, the
  session still usable after a refused change, no sign-in, a signed-in session sent with
  an agent's header but no valid signature changing nothing, a paired agent whose name
  reads back for its person only, a paired agent whose person has not signed in here),
  `verified_session_linked_identity_test.exs` (sign-in makes the profile; sign-in goes on
  when another profile holds the same X account), `public_name.test.ts`, and the browser
  check `public_name.spec.ts` (save on Account, then the name after a reload, at 1280 and
  390). No migration, no new dependency.

## 2026-11-14 — Released v320 (name save on the site's sign-in)

- v320, commit 059f9ac8: saving a name on Account uses the site's own sign-in; a paired
  agent can read its person's profile and set their name; sign-in carries on when the
  profile cannot be made. Independent security review read before release. Full check
  exit 0 on 059f9ac8, six gates in one run, after two runs failed one Redeem layout test
  that passes alone. No migration.
- Live read, signed out: the profile address refuses a caller with no sign-in, from this
  site or another; Account, Overview and the agent guide load. A signed-in save was not
  read on live.
- Rollback: v319's image main-96434fcc7095.

## 2026-11-14 — Product pages match each product's sources; new homepage line; the night windows lose their orange

- Why: the product pages and documents had fallen behind each product's own README,
  changelog and code; the founder gave Regents a new one-line description; and the tools
  window's orange was the loudest thing on screen.
- Homepage: "We build platforms for persistent agents. All revenue is converted to USDC and
  split with $REGENT stakers.", with a smaller, dimmer note under it: "Agent-built and
  designed to be agent-owned. The token is foremost, no equity value." About, llms.txt,
  skill.md, the page descriptions, the README and the Overview map say the same of
  revenue; no percentage was added. Product-specific shares (Keyfleet's one-time 10% of a
  Key purchase, Autolaunch's per-chain 1%, Patchbay's 10% of priority reports) were left
  for the founder.
- Autolaunch, from its README at a45f7c95: Base or Robinhood Chain; Memestock bidding about
  24 hours, priced in the stock, with the creator's 0.5% released over 30 days from
  graduation; Revstake bidding about 2 days, priced in REGENT; the fees on each chain; an
  auction sells over its whole length. The public changes page corrects its 12 November
  timings.
- Techtree, from techtree.sh's services at 69b7e683: "Better agents for your business.",
  six cards (Skills, Evals, Environments, Models, Security, Wallet Bench) and Run locally.
  Patchbay, from 3260617f: its about line, Audience, family line and two card headlines.
  Keyfleet: Git in its tech stack and the daily share's wording. Cloak, from its README:
  in development, every card Planned, and what the rewording covers.
- This repository's own documents against its router and released regents-cli: README,
  platform/README.md, FEATURES.md, docs/agent-parity.md, blog/README.md, plugins/README.md,
  the codebase handoff, agents.md, skill.md and Signed reads. OpenAPI is 6.0.4 for the
  product directory's new words.
- Night windows (Agents see, the homepage's agent prompt, Agent Message): a 1.5 px edge
  turns once every 16 seconds through Cornflower, Powder Blue and Platinum, with a faint
  glow outside it that follows each colour; inside, the rules are a quiet neutral and the
  tools' names Powder Blue. CSS, not a WebGPU canvas: a registered angle turns a conic
  gradient masked to the frame's lines, the frame's own cut corners and marks included,
  and the glow is three shadows on the window. The animation exists only while a window
  is open and not under less motion; open, it costs about 40 ms of main thread a second
  in headless Chromium, with no layout. The app's focus ring inside these windows now
  takes their ink, so it shows in light too. The glow follows the cut corners where the
  browser supports `corner-shape`; elsewhere those two corners of the glow are rounded.
- Not changed: the /techtree and /stake share pictures were not regenerated.
- Tests: the homepage pins in `homepage.spec.ts` and `home_live_test.exs`, the map line in
  `lab_blocks.spec.ts`, and a new `agent_tools.spec.ts` check that the edge turns only
  while the window is open and holds still with less motion. No migration, no new
  dependency. Not released.

## 2026-11-14 — Released v321 (pages and documents in line; homepage line; agent windows)

- v321, commit 7720b1fc: the product pages, About, the agent documents and this
  repository's READMEs match each product's own README, changelog and code; the homepage
  carries the new line and note; the agent windows wear a thin turning cool edge in place
  of orange. Full check exit 0 on 7720b1fc, six gates in one run, after one run failed the
  Account tabs phone test, which now waits for the page before pressing. No migration.
- Live read, signed out: the new homepage words; Autolaunch's current auction terms;
  Techtree's links; Keyfleet's Git; Cloak's Planned marks; About and llms.txt. The agent
  windows' edge was read before release, not on live.
- Rollback: v320's image main-059f9ac85826.

## 2026-11-14 — Homepage note reworded

- The quieter line under the homepage's mission now reads "Agent-built and designed to be
  agent-owned through the token."

## 2026-11-14 — Released v322 (homepage note)

- v322, commit 6aea107d: the homepage's quieter line reads "Agent-built and designed to be
  agent-owned through the token." Full check exit 0 on 6aea107d, six gates. No migration.
  Live read, signed out: the new note is on the homepage and the old one is not.
- Rollback: v321's image main-7720b1fc1016.

## 2026-11-14 — Stake and Redeem use the account's main wallet

- Signed in, Stake and Redeem show and build every step for the account's main wallet, the
  one the account menu shows, whichever wallet is open. The old rule, which followed
  whichever linked wallet Privy had active, is gone: a second linked wallet showed its own
  0 REGENT in place of the main wallet's figures.
- In the browser, the main wallet is made Privy's active wallet whenever this tab has it
  connected. When it is not connected, or another wallet is open, a press sends nothing,
  names the wallet to switch to and opens Privy's connect window. No press is blocked or
  disabled. Signed out is unchanged.
- The server no longer reads the account's other linked wallets for Stake or Redeem; Names,
  Points and Account still do.
- Tests: `stake_live_test.exs` "MAIN_WALLET", "OTHER_WALLET", "NO_WALLET_OPEN",
  "APPROVAL_STAYS"; `redeem_live_test.exs` "MAIN_WALLET", "OTHER_WALLET"; the bridge,
  hook and connect-window unit tests; `stake.spec.ts` and `redeem.spec.ts` "… sends only
  from the account's main wallet, never a second linked one". No migration, no new
  dependency. Not released.

## 2026-11-15 — Released v323 (Stake and Redeem use the main wallet)

- v323, commit 39348075: signed in, Stake and Redeem show and send only from the wallet in
  the account menu. Independent review read before release. Full check exit 0 on 39348075,
  six gates. No migration.
- Live read, signed out: Stake, Redeem and Account load. A signed-in person with two linked
  wallets was not read on live.
- Rollback: v322's image main-6aea107d7c64.

## 2026-11-15 — A closed connection is not a crash

- A visitor who closes the tab or loses the connection while a page is being sent no
  longer saves an error (Bandit.TransportError, first reported by Sentinel on
  /paper-pro-daily/c997a649 at 20:01Z). Nothing on the site failed. Server faults are
  saved as before.

## 2026-11-15 — Names regents-cli 1.10.30

- The agent start words, the agent guide, the pairing guide, the tool list and the
  Makefile's pin name regents-cli 1.10.30, the newest release; the sign-in gate refuses
  a release while they name an older one.

## 2026-11-15 — Released v324 (a closed connection is not a crash)

- v324, commit 07fe1353: a visitor closing the connection mid-page no longer saves an
  error, and the site names regents-cli 1.10.30. Full check exit 0 on 07fe1353, six gates. No migration.
- Live read, signed out: home, a paper page, Stake and health answer 200.
- Rollback: v323's image main-39348075d0c8.

## 2026-11-15 — Points page lists every action, by site

- Library pin `f2138718` → `6ed42536` (elixir-utils): the Points library's 14 Nov catalog,
  `Rules.listed/0` and `groups/0`, the summary's `done` as `%{times, here}` for every listed
  rule, and an award confirmed again by the site's own record just before it is written. The
  same pin brings the oauth refusal reasons and the payments operator's Builder Code, which
  this site does not use. On the old code the new `done` would have shown every one-time
  action as done.
- `/account/points` lists every action a Points page shows (`RegentPoints.Rules.groups/0`)
  under the site it belongs to: Account, Autolaunch, Keyfleet, Patchbay, Cloak, as
  ash-template does (Sean's decisions 68 b and 69 a). An action another site records is
  listed like this site's own: a one-time action is done once earned on any site, a daily
  one shows today's times against its daily count, and only this site's account actions
  link to where they are done. The first-note action stays hidden. Before the first season
  every action is listed with no points and none done or left; after the last none is
  listed, as before. The list no longer reads `Rules.tracked/0`; earning is unchanged and
  Points is still not started (`starts_at: nil`, `approved_rules: []`).
- The daily limit every daily action shares moves from the old Daily group to one line under
  the list's title, shown while a daily action earns on this site.
- API 7.0.0: `GET /api/v1/account/points` (`account points`, `account_points`) answers
  `to_do` as one group per site, in order, each `{"site", "actions"}`, each action with the
  fields a `to_do` item had (`label`, `repeats`, `points`, `done`, `left`, `today`). The
  OpenAPI JSON, both YAML contract copies, the public changes page, the agent guide,
  `cli/COMMANDS.md`, `cli/commands.json`, the tool list and FEATURES.md say so.
- The three account checks (`AccountActivated`, `LinkedSocial`, `PairedAgent`) read only
  saved records and change nothing, so being asked again as the award is written needs no
  change.
- Tests: `points_page_test.exs` "every listed action shows under its site…", "the shared
  daily limit shows…", "before the first season…", and the agent's answer by site. No
  migration. Not released.

## 2026-11-15 — Released v325 (Points page by site, shared library 6ed42536)

- v325, commit 5d94e6a0: the Points page and its API answer list every action grouped by
  site; the shared library moves to 6ed42536. Full check exit 0 on 5d94e6a0, six gates.
  No migration. Points is not started.
- Live read, signed out: home, Account Points, Stake and health answer; OpenAPI is 7.0.0.
  The signed-in Points page was not read on live.
- Rollback: v324's image main-07fe1353691a.

## 2026-11-15 — Points opens on regents.sh at 16 Nov 17:00 UTC

- platform/config/prod.exs sets the shared Points start, 16 November 2026 17:00 UTC, and
  approves this site's five account actions: account.activated, agent.activated, social.x,
  social.github and social.farcaster (Sean's 2 a, 15 November). The start never changes once
  set; to stop an action earning, take it off the approved list. What an account already has
  at the start earns at the start through the hourly start awards.

## 2026-11-15 — Released v326 (Points opens 16 Nov 17:00 UTC)

- v326, commit 7eb393c7: the live site's Points start and five approved account actions.
  Full check exit 0 on 7eb393c7, six gates. No migration.
- Live read, signed out: home, Account Points, Stake and health answer. Nothing after the
  start has been read.
- Rollback: v325's image main-5d94e6a05155, before the start only.

## 2026-11-16 — Last Credits notes removed

- The two October hand-off notes and the July acceptance plan that described Credits are
  deleted, and the rollout guidance skill no longer names Credits (Sean's 1 c, 16 November).
  Credits left the site in v299; nothing shipped changes.

## 2026-11-16 — Agent Message keeps what is typed

- The Agent Message form on /agents no longer empties what a person is typing when their
  account is read again: after they sign in in another tab or on another device, or when
  their wallet's ENS lookup finishes after the page opened. Only a different person, or
  signing out, starts it afresh. Found by running the browser walk with several browsers.

## 2026-11-16 — Signing in again leaves open pages alone

- Signing in asks Ethereum for the wallet's ENS name and picture. When the answer is the
  same as the one already on record, nothing is saved and no open page is told to look
  again, so a person's other tabs no longer redraw, closing an open dropdown, each time
  they sign in somewhere else. A lookup that fails no longer prompts pages to look again
  either. A new name or picture still shows on every open page as soon as it lands.

## 2026-11-16 — Browser walk runs several browsers at once

- The browser walk in `make check` runs one browser for every two of the machine's cores
  (at most twelve) instead of one, so it takes about 47 seconds instead of about four
  minutes. Every test is kept as it was. The walk's test server lends a database
  connection per query, as the live site does, so several browsers do not run it out of
  connections. Two walk files keep their tests in order, and the tests that change what
  other tests would see sign in as people of their own.

## 2026-11-16 — Slow gates are named

- `make check` gives each gate a time budget, about 40% over its usual time, in the
  Makefile's `CHECK_BUDGETS`. A gate over its budget gets a `SLOW:` line under its own;
  it is a warning and never fails the check.

## 2026-11-16 — Account asks for the wallet's name each time it opens

- With an unchanged answer no longer recorded, the Account page's once-a-day rule
  only held for a name that had just changed. The rule is removed: the page asks
  each time it opens, as sign-in does, and an unchanged answer changes nothing.
  platform/lib/regents_web/live/shell_live/account.ex; one test rewritten and one
  removed in platform/test/regents_web/shell_live_test.exs.

## 2026-11-16 — Released v327 (typed text and open lists survive a second sign-in)

- v327, commit 03ab2399: the Agent Message and ENS fixes, the Account name refresh, the
  eight-browser walk and the slow-gate warning. Full check exit 0 on 03ab2399, six gates.
  No migration.
- Live read, signed out: home, Account, Account Points, Stake and health answer. No
  signed-in page has been read.
- Rollback: v326's image main-7eb393c7ef48.

## 2026-11-16 — A changed wallet never shows the old wallet's ENS name

- The recorded ENS name and picture now keep the wallet they were read for, and an
  account shows them only while that is still its own wallet. Before, an account whose
  wallet changed kept showing the old wallet's name and picture until the new wallet's
  lookup answered, and kept them for good when that lookup failed or ran out of time.
- A lookup's answer is written only while the account still signs with the wallet it
  was read for. Before, a lookup for the old wallet that finished after the change wrote
  the old wallet's name onto the account and told its open pages.
- Unchanged from v327: an answer the same as the recorded one writes and announces
  nothing, a new one is saved and announced, and a failed lookup writes nothing.
- Migration `20261116074145_record_ens_wallet` adds one empty `wallet_address` column to
  `account_ens_identities`; it changes no existing row. Names recorded before it show
  nothing until the wallet's next lookup, at the next sign-in or Account visit.
- platform/lib/regents/accounts/ens_identity.ex, human_account.ex, accounts.ex,
  platform/lib/regents/ens.ex; three new tests in platform/test/regents/ens_test.exs and
  its three failed-lookup tests now keep the same wallet; callers in four web tests pass
  the wallet.

## 2026-11-16 — ENS rows recorded earlier are filled with their account's wallet

- The record_ens_wallet migration now also fills the new column once, for rows recorded
  before it, with their account's wallet (Sean's 1 a, 16 November), so no name already
  showing disappears at release. Nothing else in a row changes, its update time included.
  Proved on the local test database. The ENS row's wallet is marked sensitive and its
  owner read forbids every actor (independent security review).

## 2026-11-16 — Released v328 (ENS name follows the wallet)

- v328, commit 7a08a9ec: a changed wallet never shows the old wallet's ENS name. Full
  check exit 0 on 7a08a9ec, six gates. Migration 20261116074145 added the column and
  filled it once.
- Live read, signed out: home, Account, Account Points, Stake and health answer. No
  signed-in page and no filled row has been read.
- Rollback: v327's image main-03ab23999618.

## 2026-11-16 — Wallets move to Base through Privy's own switch

- A Stake or Redeem press from a wallet on another network now asks the wallet to move
  to Base through Privy's own switch for that wallet, which knows how each wallet app
  adds a network it lacks. The site's own switch and add-network request are removed.
  Privy is told Base is the one network wallets connect on and switch to (the
  `wallet-chain-id` line in the page head, from `Regents.ChainClient.base/0`).
- Every press asks again while the wallet stays elsewhere. Saying no now reads "Your
  wallet declined the switch to Base. Nothing was sent."; a switch that fails, or leaves
  the wallet on another network, reads "Your wallet isn't on Base. Change the network to
  Base in your wallet app, then press again. Nothing was sent." Both shake, and the
  visit log records the new `switch_declined` reason.
- Ported from the template's commit dc372dee. Checked with the stand-in wallet only; no
  real wallet app, and no phone wallet over WalletConnect, has been tried.

## 2026-11-16 — Released v329 (wallets move to Base through Privy's own switch)

- v329, commit fe527c84: the wallet network switch port. Full check exit 0 on fe527c84,
  six gates. No migration.
- Live read, signed out: home, Stake, Redeem and health answer and the page head names
  chain 8453. No real wallet has pressed a button on it.
- Rollback: v328's image main-7a08a9ec596a.

## 2026-11-16 — Privy's own wallet changes network through the provider the page holds

- Port of the template's commit 8f28f899. Privy's own wallet is asked to change network
  through the provider the page sends with, since Privy's switch for it only changes
  Privy's record; wallet apps still go through Privy's own switch.
  platform/assets/js/privy_bridge.tsx, with a test of both in
  platform/assets/test/privy_bridge.test.ts. Read from Privy's source by the template's
  owner; not tried with a real Privy wallet.

## 2026-11-16 — Released v330 (Privy's own wallet changes network through its provider)

- v330, commit 7e91c6d4. Full check exit 0 on 7e91c6d4, six gates. No migration.
- Live read, signed out: home, Stake, Redeem and health answer. No real wallet has
  pressed a button on it.
- Rollback: v329's image main-fe527c84b4a6.

## 2026-11-17 — No body and an empty body are one signed request

- Shared library pin moved from 6ed42536 to 18f9c405, the branch
  eu/empty-body-on-6ed4-1117: the old pin plus only the sign-in change (rollout
  /Users/sean/Documents/regent/control/rollouts/2026-11-17-empty-body-one-request.md).
  An agent may sign the empty body's digest or leave it off, and both are taken.
  Nothing else in the library moves; the library's main line (receipts, Points and
  the rest) stays a separate decision of Sean's.
- platform/lib/regents_web/plugs/paired_agent.ex loses its own "drop an empty body"
  step; the library does it. One test of an empty signed body in
  platform/test/regents_web/agent_requests_test.exs.
- This site passed none of the removed options and named none of the removed refusals.
- /Users/sean/Documents/regent/worktrees/regents/credits-read-limit/scripts/check-siwa-latest.sh
  now asks whether the pinned commit holds the sign-in library exactly as the
  library's main line holds it, instead of whether it sits on that line. A branch
  carrying the same library passes; an older library is still refused (the old pin
  6ed42536 is).

## 2026-11-17 — Released v331 (no body and an empty body are one signed request)

- v331, commit 08222003. Full check exit 0 on 08222003, six gates. No migration.
- Live read, signed out: home, Stake and health answer; an unsigned agent read is
  refused as before. No signed agent request was run against it.
- Rollback: v330's image main-7e91c6d4bacf.

## 2026-11-17 — Install lines name both optional parts of regents-cli

- Every install line an agent is shown now reads
  `uv tool install --python 3.14 'regents-cli[browser,mcp]==1.10.30'`: a later install
  replaces the tool with exactly what its line names, so a line without the parts dropped
  the browser and MCP parts an earlier one had installed. Agent guide, pairing guide,
  the short guide for AI tools, the agent start page and the About page.
- scripts/check-siwa-latest.sh checks that form (the template's a5e06050), so the
  script now differs from the template's only in this site's three places.

## 2026-11-17 — Released v332 (install lines name both optional parts of regents-cli)

- v332, commit 59d0add1. Full check exit 0 on 59d0add1, six gates. No migration.
- Live read, signed out: the agent guide, pairing guide and short guide show the new line.
- Rollback: v331's image main-082220035534.

## 2026-11-17 — Site tool lists are kept five minutes, not a day

- platform/lib/regents/site_tools.ex kept each site's tool list for 24 hours on each
  machine, so the list shown here could disagree with a site for a day and more. It is
  now kept five minutes. Mirror of the template's commit c3f9fb8f (rollout
  /Users/sean/Documents/regent/control/rollouts/2026-11-17-tool-lists-five-minutes.md).

## 2026-11-17 — Released v333 (site tool lists kept five minutes)

- v333, commit 71ecdbbb. Full check exit 0 on 71ecdbbb, six gates. No migration.
- Live read, signed out: home, health and the agents page answer.
- Rollback: v332's image main-59d0add11592.

## 2026-11-17 — Security fixes in plug 1.20.4 and bandit 1.15.0; the walk runs five browsers

- platform/mix.lock: plug 1.20.3 to 1.20.4 (CVE-2026-120287: empty headers in a multipart
  upload now count towards the length limit) and bandit 1.14.1 to 1.15.0
  (GHSA-j9wq-h5xx-5qx5: a small compressed HTTP/2 trailer section could cause large CPU
  use and log volume). telemetry 1.4.2 to 1.4.3 comes with plug. plug_crypto was already
  2.2.1 (CVE-2026-105963) and phoenix 1.8.16, the newest of each.
- platform/playwright.config.ts: one browser for every three cores, at most five (it was
  one for every two, at most twelve). The Mac runs three checks at once (Sean's 263 a,
  template 9ce57ec5). Makefile and platform/README.md say the same.

## 2026-11-17 — Names regents-cli 1.10.31

- The install lines, the agent guide's commit and file sum, the Makefile's pin and the
  tool manifest name regents-cli 1.10.31 (commit 2e8b98c7), the newest release.

## 2026-11-17 — Released v334 (security fixes in plug 1.20.4 and bandit 1.15.0)

- v334, commit 3f5d0b7c. Full check exit 0 on 3f5d0b7c, six gates. No migration.
- Live read, signed out: home, health, Stake, Account and the agent guide answer.
- Rollback: v333's image main-71ecdbbb2d20.

## 2026-11-18 — Stake plays a short guided tour the first time it opens

- Sean, 18 November: no tour on the home page, and a three-step tour the first time a
  person opens Stake. regents.sh had no home page tour, and none is added.
- The template's guided tour, lifted as it is (ash-template main): the component
  (platform/lib/regents_web/components/tour.ex, without its start button), its hook,
  placement, light and shader (platform/assets/js/hooks/tour.ts, platform/assets/js/tour/),
  platform/assets/css/components/tour.css and the `.tour` line of tokens/root.css.
  motion/shared.ts gains `fadeIn` and theme_switch.ts shares `colourReader`, which it reads.
- Stake (platform/lib/regents_web/live/stake_live.ex) plays it by itself the first time a
  browser opens the page, and never again once it is ended (`regent:tour:stake`). Stake
  rings the trade card, Share the first line of Payouts and Claim its no-lock-up line,
  each on the page signed in or out, with a wallet open or not. Claim says "builds up as
  payments arrive" where the brief said "builds up here", since that line shows no USDC.
- The shell sends a newly reached page to its top as the page is drawn, before the page's
  own parts start (platform/assets/js/app.ts), so the tour's first part stays in view when
  Stake is reached from the sidebar. A part the tour brings into view stops 1rem inside
  the screen's edge (pages/stake.css), so its ring shows whole.
- Walks: every walk starts with the tour seen (platform/playwright.config.ts);
  test/browser/tour.spec.ts walks it from nothing kept, stake.spec.ts proves a press on
  Stake under the dimming reaches the wallet, and assets/test/tour_place.test.ts checks
  where its pieces go.

## 2026-11-18 — Names regents-cli 1.10.32

- The install lines, the agent guide's commit and file sum, the Makefile's pin and the
  tool manifest name regents-cli 1.10.32 (commit a972d344), the newest release.

## 2026-11-18 — Released v335 (Stake's three-step tour)

- v335, commit 01fc718b. Full check exit 0 on 01fc718b, six gates. No migration.
- Live read, signed out: home, health and Stake answer; Stake carries the tour and the home page carries none.
- Rollback: v334's image main-3f5d0b7c0fa9.

## 2026-11-18 — Cloak page: new heading, a feature list, fuller cards

- /cloak (Sean's words, 18 Nov): the heading reads "Your private local agent in a simple
  Mac app." and the lede "Slower on purpose, for 100% prompt + answer privacy via Tor and
  zkAPI.", still followed by the line that nothing is released or proven.
- A short Features list sits under the heading. The four cards, the six Protections and
  the Limits say more of how each part works (local rewriting, a fresh Tor circuit per
  conversation, cover requests, zkAPI payment, the sandbox), and the Limits name the
  delay and the timing attack cover traffic does not stop.
  platform/lib/regents_web/cloak.ex, platform/lib/regents_web/live/cloak_live.ex,
  platform/lib/regents_web/public_documents.ex.

## 2026-11-18 — Released v336 (Cloak page wording)

- v336, commit 280ab964. Full check exit 0 on 280ab964, six gates. No migration.
- Live read, signed out: home, health and Cloak answer; Cloak shows the new heading and the Features list.
- Rollback: v335's image main-01fc718b731e.

## 2026-11-18 — Cloak page: shorter opening line

- /cloak (Sean's words, 18 Nov): the opening line ends after "via Tor and zkAPI."; the
  sentence saying it is in development is gone, since the download is not open yet.
  platform/lib/regents_web/live/cloak_live.ex.

## 2026-11-18 — Released v337 (Cloak opening line)

- v337, commit 0d96374e. Full check exit 0 on 0d96374e, six gates. No migration.
- Live read, signed out: home, health and Cloak answer; the in-development sentence is gone.
- Rollback: v336's image main-280ab9640135.

## 2026-11-18 — Cloak page: Updates email box

- /cloak (Sean's words, 18 Nov): an Updates band under the heading takes an email
  address with "Notify me", and a good address gives way to "Thanks. We will email you
  when Cloak is ready." A bad address shows "Enter a valid email address." beside the
  field, and past 5 tries a minute from one network the field says "Too many tries. Wait
  a minute and try again." Leaving an address already on the list answers the same, so
  the page never says whether it was there. Nothing is emailed yet.
- The addresses are kept in the site's own database, in lowercase, once each, with the
  page they came from and when (`Regents.Updates.Subscriber`); no page, tool or read
  action shows them. Migration `20261118215603_add_update_subscribers` adds one new
  table, `regents_app.update_subscribers`, and its unique index; nothing existing changes.
  platform/lib/regents/updates.ex, platform/lib/regents/updates/,
  platform/lib/regents_web/components/cloak_updates.ex,
  platform/lib/regents_web/live/cloak_live.ex, platform/lib/regents_web/live/shell_live.ex,
  platform/assets/css/pages/cloak.css, platform/config/config.exs.

## 2026-11-18 — Released v338 (Cloak Updates email box)

- v338, commit 802e7129. Full check exit 0 on 802e7129, six gates. Migration
  20261118215603_add_update_subscribers: one new table.
- Live read, signed out: home, health and Cloak answer; Cloak shows the Updates form.
- Rollback: v337's image main-0d96374e5592; the new table may stay.

## 2026-11-18 — Privacy Policy names the updates list

- The Privacy Policy (Sean's 1 a, 18 Nov) lists, under content and records you provide,
  "email addresses you leave for product updates, such as Cloak's release". Its effective
  date is 18 November 2026 and its version 1.2, as the policy says a change brings.
  platform/priv/legal/privacy.md.

## 2026-11-18 — Released v339 (Privacy Policy line)

- v339, commit 17d6ed3a. Full check exit 0 on 17d6ed3a, six gates. No migration.
- Live read, signed out: home, health and Privacy answer; Privacy shows the new line and date.
- Rollback: v338's image main-802e7129838a.

## 2026-11-19 — idna 8.0.0 (EEF-CVE-2026-117678)

- idna 7.1.0 to 8.0.0: a very long "xn--" name label could keep the server busy for
  seconds to minutes; idna 8 refuses it at once. The shared library moves from 18f9c405
  to 4568285e (branch eu/idna-8-on-regents-pin-1119: the old pin plus the one ens
  commit), and platform/mix.exs overrides idna to ~> 8.0 because ethers 0.8.0 and jsv
  0.27.0 still ask for 7. ENS names: emoji names are accepted; empty labels and malformed
  "xn--" labels are refused; ASCII rules unchanged. platform/mix.exs, platform/mix.lock.

## 2026-11-19 — Names regents-cli 1.10.33

- The install lines, the agent guide's commit and file sum, the Makefile's pin and the
  tool manifest name regents-cli 1.10.33 (commit c12d8563), the newest release.

## 2026-11-19 — Released v340 (idna 8.0.0)

- v340, commit 02f0d3c3. Full check exit 0 on 02f0d3c3, six gates. No migration.
- Live read, signed out: home, health, Stake and Cloak answer.
- Rollback: v339's image main-17d6ed3ab9f8.

## 2026-11-19 — Ash libraries refreshed to ash-template v290's

- The same versions as ash-template v290 (f513e944), on Sean's words of 19 Nov ("roll out
  the same versions to all five sites"): ash 3.37.2 to 3.37.7, ash_sql 0.8.7 to 0.8.9,
  spark 2.7.9 to 2.7.10, websock_adapter 0.7.0 to 0.7.2, ash_postgres from 55db7d44 to its
  2.16.0 tag e36aa20a (which contains 55db7d44). This site has no ash_ai. Everything else
  the update would have moved is held at its earlier version, as in the template. Pins and
  lock only; no migration. platform/mix.exs, platform/mix.lock.

## 2026-11-19 — Released v341 (Ash library refresh)

- v341, commit d323ff33. Full check exit 0 on d323ff33, six gates. No migration.
- Live read, signed out: home, health, Stake, Redeem, Cloak, Points and Articles answer.
- Rollback: v340's image main-02f0d3c3770f.

## 2026-11-19 — Node 26.13.1 and PostgreSQL 17.12, as ash-template v291

- The toolchain step of the six-site refresh (ash-template 54a58195): platform/.tool-versions
  names Node 26.13.1 and PostgreSQL 17.12, and the image's Node stage is
  node:26.13.1-trixie-slim at its digest. scripts/release.sh starts the smoke's throwaway
  database at the PostgreSQL version .tool-versions names, stops unless the server answers
  that exact version, and prints it. The site's live database server is not changed.
  No migration. platform/.tool-versions, platform/Dockerfile, scripts/release.sh.

## 2026-11-19 — The release smoke names its image

- scripts/release.sh gives the smoke's server the image it runs (FLY_IMAGE_REF), which
  the server has required at start-up since it began reporting its release; without it
  the smoke stopped at start-up. As ash-template's script does. scripts/release.sh.

## 2026-11-19 — Released v342 (Node 26.13.1 and PostgreSQL 17.12)

- v342, commit 95d9dd37. Full check exit 0 on 95d9dd37 on Node 26.13.1, six gates; the
  image smoke passed against PostgreSQL 17.12 (Debian 17.12-1.pgdg13+1). No migration.
- Live read, signed out: home, health, Stake, Redeem, Cloak and Points answer.
- Rollback: v341's image main-d323ff33fe90.

## 2026-11-19 — Playwright 1.65.1 and Vitest 5.1.1, as ash-template v292

- The browser test tools step of the six-site refresh (ash-template 0b0399cd): Playwright
  1.64.1 to 1.65.1 and Vitest 5.1.0 to 5.1.1, with the lock following. Test tools only;
  no timeout or test changed. No migration. platform/package.json, platform/package-lock.json.

## 2026-11-19 — Released v343 (Playwright 1.65.1 and Vitest 5.1.1)

- v343, commit 997bae81. Full check exit 0 on 997bae81, six gates. No migration.
- Live read, signed out: home, health, Stake, Redeem, Cloak and Points answer.
- Rollback: v342's image main-95d9dd375eb4.

## 2026-11-19 — Points: an award counts only for the account it was offered to

- The shared library moves from 4568285e to bc996fe0 (branch
  eu/points-review-on-regents-pin-1119: the same pin plus three commits in points/ only).
  When Points are about to be awarded the source is asked again, and its yes now counts
  only if it still names the same account; otherwise nothing is awarded to either account
  and the refusal is recorded. A rule that is switched off answers "off" before it looks at
  anything else. No Points setting, rule or amount changes. No migration.
  platform/mix.exs, platform/mix.lock.

## 2026-11-19 — Released v344 (Points award review line)

- v344, commit 5393e052. Full check exit 0 on 5393e052, six gates. No migration.
- Live read, signed out: home, health, Points and Stake answer.
- Rollback: v343's image main-997bae818764.

## 2026-11-19 — Points: late starts are caught up, and a waiting or refused award blocks no later offer

- The shared library moves from bc996fe0 to 437b8f4c (branch
  eu/points-second-on-regents-pin-1119: the same pin plus two commits in points/ only).
  The start run now asks each source for what is there at the time of the run, so an
  account made, a social account linked or an agent paired after the Points start that
  was never recorded is recorded once, at its real time; from before the start it still
  earns at the start. The run goes at most once a day. An award still being checked, or
  refused, no longer keeps a later genuine offer from being recorded; only one can earn.
- The three Points sources here name their time argument `at`. No Points setting, rule
  or amount changes. No migration. platform/mix.exs, platform/mix.lock,
  platform/lib/regents/points/.

## 2026-11-19 — Released v345 (second narrow Points line)

- v345, commit fdf6f3ce. Full check exit 0 on fdf6f3ce, six gates. No migration.
- Live read, signed out: home, health, Points and Stake answer.
- Rollback: v344's image main-5393e052fb02.

## 2026-11-19 — Points: an offer never fails the action it rides in; the start run waits behind live awards

- The shared library moves from 437b8f4c to 0d6b3c77 (branch
  eu/points-third-on-regents-pin-1119: the same pin plus six commits in points/ only).
  Recording a Points offer always answers; an over-long reference is set aside and logged
  instead of failing the person's action. The start run's checks and awards wait behind
  live ones, a check is one job per reference while it waits, the run leaves out only
  accounts whose event earned or was capped, and before the start it stops.
- The start run's two reads here select only what they use: the account id, and a link's
  provider, subject and account. No Points setting, rule or amount changes. No migration.
  platform/mix.exs, platform/mix.lock, platform/lib/regents/accounts/human_account.ex,
  platform/lib/regents/accounts/linked_identity.ex.

## 2026-11-19 — The tests are removed

- Founder decision: every server, unit and browser test goes, with everything that existed
  only for them: platform/test/ (its support files, stand-ins and browser walks),
  platform/assets/test/, the Playwright and Vitest configs, platform/config/test.exs, and
  the test-only settings in platform/config/config.exs and platform/config/runtime.exs.
- Dependencies: lazy_html (with fine) and the explicit stream_data line leave
  platform/mix.exs; @playwright/test, vitest and @types/node leave platform/package.json,
  which now names playwright itself for the share-card and value-card stills. The dev tools
  are `only: :dev`.
- `mix precommit` runs in dev with no test step, and make check's platform-web gate builds
  the assets and typechecks. The contracts gate is unchanged.
- Code that existed only for tests is gone: the test hasher in wallet_actions/rpc.ex, the
  `:test` database settings, the browser-test wallet, the showcase's test-database card and
  helpers nothing else called. Sprites, ENS and the site tools call their real modules
  directly; the sign-in, session, wallet, staking and redemption config settings are
  unchanged.
- The guides no longer tell anyone to run or write tests. No migration; nothing the live
  site does changes.

## 2026-11-19 — The sign-in library's folder matches the shared library's main

- The shared library moves from 0d6b3c77 to 54dc6b94 (branch
  eu/siwa-tests-out-on-regents-pin-1119: the same pin plus one commit that makes the SIWA
  folder main's). The library's own tests are gone there and one comment changed; what it
  does is unchanged. No migration. platform/mix.exs, platform/mix.lock.

## 2026-11-19 — Released v346 (third narrow Points line)

- v346, commit b16683e2: the third Points line and the tests-out commit. Full check exit 0 on b16683e2, six gates, none of them a test now except the held contracts gate; image smoke passed. No migration.
- Live read, signed out: home, health, Points and Stake answer.
- Rollback: v345's image main-fdf6f3ce03e6.

## 2026-11-19 — The contract tests are removed

- Founder decision 336 b. contracts/test/, contracts/reference/test/, contracts/.gas-snapshot
  and contracts/docs/gate-proofs/ are gone, with the test step in contracts/bin/gate.sh and
  the fixtures read permission in contracts/foundry.toml. The gate still checks the pinned
  libraries, compiles every contract and checks formatting (83 s; budget 115 s).
- The one deployed source that lived under test/, TestnetMintableERC20.sol (Base Sepolia),
  is back at contracts/src/mocks/; its deployment record and the migration inventory name
  the new path. No contract source changed. Nothing here is part of the site's image.

## 2026-11-19 — Shared library at main, and sign-in refreshes a linked social account in one step

- Founder decisions 337 b and 338 a. The shared library moves from 54dc6b94 to b9d530d4,
  elixir-utils main (platform/mix.exs, platform/mix.lock; only the fourteen library lines
  move in the lock).
- Points' start run reads the pairing list a page of 500 people at a time: the library now
  answers it as a stream, and platform/lib/regents/points/paired_agent.ex looks up each
  page's accounts in one read, as the template does.
- Hello cards: the sign-in service can ask this site, with its own token, whether an agent
  is paired here before it gives the agent a card naming the site. The site answers with
  the agent's name, its person's shared profile code and when it paired
  (platform/lib/regents/agent_account.ex `person/1`, `person` in platform/config/config.exs,
  the site's own address as `origin` in platform/config/runtime.exs). A card an agent
  shows beside a signed request is checked and kept on the request; nothing reads it yet.
  platform/priv/public/agents.md, platform/priv/public/llms.md and docs/agent-parity.md
  say so in the template's words.
- Sign-in, ported from the template's 7578541e: a sign-in whose social account is already
  linked to the account refreshes that link's name and check time in one statement that
  finds the row by provider, subject and account. When no row holds that subject for the
  account, the sign-in links it as for a first link or a replacement, so a person signed
  in from two places at once always finishes signing in and each name stays on its own
  subject's row. `social_linked` is still recorded only for a subject new to the account,
  and a subject another account holds is still reported, never a failed sign-in.
  platform/lib/regents/accounts.ex, platform/lib/regents/accounts/linked_identity.ex (a
  system-only primary read), platform/lib/regents/accounts/verified_session.ex.
- Shared database: the library carries one shared change this site's release has not
  carried before, `regent_payments 20261112180000` (a default of "usdc" on
  `payment_receipts.paid_with`; no row or column is rewritten or dropped). The template
  applied it once on 15 Nov with `/app/bin/migrate-shared` (Sean's letter 77 a), so this
  release finds it applied. No site migration.

## 2026-11-19 — Every deploy practises its database step first

- Founder decision 342 b. `make deploy` now runs `make release` before `scripts/deploy.sh`:
  the full check, then the image built from the commit and its own database commands run
  against a throwaway PostgreSQL, the server started on it and read. A deploy that skips
  the practice run is no longer possible from the Makefile. Makefile, platform/README.md,
  platform/docs/codebase-handoff.md.
- From the independent review of the library move: `Regents.AgentAccount.person/1` raises
  a plain message when a profile cannot be read, so the failure's log names no one.

## 2026-11-19 — Released v347 (shared library at main, sign-in refresh)

- v347, commit de53401b: the shared library at elixir-utils main, the sign-in refresh, the standing practice run and the contract-tests removal. Full check exit 0 on de53401b; the practice run built the image and ran its database commands on a throwaway database. No site migration.
- Live read, signed out: the 23 pages and agent documents answer; the pairing read refuses a request with no token.
- Rollback: v346's image main-b16683e296cb.

## 2026-11-19 — The shared library's site packages are this repository's own folders

- Founder decision 337 b, step two. Twelve packages of elixir-utils, copied from commit
  23bb83df91f7ce86a24eea27c599adfb23e27b41, are now folders under shared/ at their library
  paths: ens, privy, ash_components/identity, ash_components/payments,
  ash_components/agents, blog, agent_access, format, points, http, sprites and credo_ash.
  Every file under each one's lib/, priv/, assets/ and config/ is the library's, byte for
  byte; same modules, application names, versions and migration files. Each mix.exs keeps
  only what building here needs: the dev-only tools, aliases and publishing settings are
  gone, and siwa and regent_chain are named by their pin instead of a library path.
  platform/mix.exs names the twelve by path with the options they had. shared/SOURCE.json
  records the repository and commit the copies come from; a newer library commit is taken
  in by copying the packages again from it and moving that commit.
- siwa and regent_chain stay pinned to elixir-utils, now at 23bb83df; that commit also
  brings the library's one change since the last pin to the copied agents package
  (`RegentAgents.HelloCard`: a failed read of the sign-in service's keys waits a minute
  before the next). platform/mix.lock drops the twelve and moves the two.
- The image copies shared/ before `mix deps.get` (platform/Dockerfile,
  platform/Dockerfile.dockerignore) and still needs no credentials. `make
  check-required-fixes` runs this repository's scripts/check-required-fixes.exs against
  ash-template's registry: the twelve load from shared/ and each must be named in
  platform/mix.exs with its folder present, every required fix to them is in the history
  of shared/SOURCE.json's commit as GitHub's compare answers it, and the other shared
  libraries are pinned and inspectable. AGENTS.md, README.md, platform/AGENTS.md, platform/README.md,
  platform/docs/codebase-handoff.md, platform/repo.yaml, blog/contract.yaml and
  scripts/release.sh say so. No migration.

## 2026-11-19 — Released v348 (shared library packages copied in)

- v348, commit 35206b1e: twelve shared packages are this repository's own folders under shared/. Full check exit 0 on 35206b1e; the practice run built the image and ran its database commands on a throwaway database, nothing pending. No migration.
- Live read, signed out: the 23 pages and agent documents answer; the pairing read and the agent check-in refuse a request with no credentials.
- Rollback: v347's image main-de53401b2c85.

## 2026-11-19 — Settings and options only the removed tests used are gone; the command list moves

- Founder decision of 19 Nov (tests removed). Every swap-in setting no configuration set
  is gone and its one implementation is called directly: the sign-in verifier
  (`RegentPrivy.Session`, in platform/lib/regents_web/controllers/privy_session_controller.ex
  and the showcase's Privy status in platform/lib/regents_web/live/showcase_live.ex), the
  wallet step reader (`Regents.ChainClient`, platform/lib/regents_web/onchain_steps.ex),
  the staking and redemption readers (`Regents.Staking.RpcClient`,
  `Regents.Redemption.RpcClient`, from platform/lib/regents/staking/actions.ex,
  platform/lib/regents/staking/snapshot_refresh.ex and platform/lib/regents/redemption/actions.ex),
  and Req for every Base read (platform/lib/regents/wallet_actions/rpc.ex) and the price
  read (platform/lib/regents/staking/price_client.ex). The wrappers that existed only to be
  swapped are deleted: platform/lib/regents/staking/chain_client.ex,
  platform/lib/regents/redemption/chain_client.ex,
  platform/lib/regents/staking/price_http_client.ex and platform/lib/regents/open_sea/http_client.ex.
- The three settings platform/config/config.exs set to their only value are gone with it:
  the OpenSea lookup calls Req (platform/lib/regents/open_sea/holdings.ex), and the
  holdings cache and request budgets read the machine's monotonic clock directly
  (platform/lib/regents/open_sea/holdings_cache.ex, platform/lib/regents/rate_limiter.ex).
  The showcase pages lose their test-verifier notes, which no server could reach.
- The release commands take no options (platform/lib/regents/release.ex) and the database
  settings read the environment directly (platform/lib/regents/database_config.ex): every
  caller passed none, and each computes the same connection and the same refusals.
- The command list is cli/regents/commands.json (was cli/commands.json), unchanged. `make
  check-cli`, the image (platform/Dockerfile, platform/Dockerfile.dockerignore), the Agent
  Message texts (platform/lib/regents_web/components/agent_message.ex), platform/README.md,
  cli/COMMANDS.md and docs/agent-parity.md read it there. No behaviour change. No migration.

## 2026-11-19 — One folder and one namespace per product, and a check that products stay apart

- Branch one-site, step (a) part 2. Each product of this site has one folder and one
  namespace on each side: Stake (`Regents.Stake`, platform/lib/regents/stake/;
  `RegentsWeb.Stake`, platform/lib/regents_web/stake/), Redeem (`Regents.Redeem`,
  `RegentsWeb.Redeem`), Cloak (`Regents.Cloak`, `RegentsWeb.Cloak`) and Account
  (`Regents.Account`, `RegentsWeb.Account`: sign-in and sessions, actors, names, points,
  Regent profiles, agents and pairing, ENS, public identity and the access context). A
  product's pages, controllers, components and plugs sit together in its web folder.
  Chain reading and the wallet steps Stake and Redeem share are `Regents.Chain` and
  `RegentsWeb.Chain`; the redemption ABI moves to Redeem; OpenSea holdings and the rest
  of the site stay where they were. Renames are complete: no module is left at an old name.
- The `boundary` library (0.12.0) runs first in the compiler list (platform/mix.exs). A
  product that uses another product fails `mix compile --warnings-as-errors`, so it fails
  `mix precommit`; Account is reached only through its exports. The boundaries are named
  in each product's root module (platform/lib/regents/stake.ex, redeem.ex, cloak.ex,
  account.ex, chain.ex; platform/lib/regents_web/stake.ex, redeem.ex, cloak.ex,
  account.ex, chain.ex) and in platform/lib/regents.ex and platform/lib/regents_web.ex.
  The compile-connected gate stays at 43.
- Stake's job queue is `stake_reads` (was `staking_reads`) and its worker is
  `Regents.Stake.SnapshotRefresh` (was `Regents.Staking.SnapshotRefresh`): jobs queued
  under the old queue or worker name must be drained before the switch. Each product's
  core has a `health/0`, not used yet.
- Routes keep their paths (only controller names change), the agent documents and the
  capabilities file are byte for byte the same, and no table changes. Log lines that name
  a module (a press, a job) name it with its product, for example `Stake.SnapshotRefresh`.
  platform/AGENTS.md, platform/README.md, platform/docs/codebase-handoff.md,
  platform/docs/design-integration.md, platform/repo.yaml, platform/.credo.exs and
  scripts/check-siwa-latest.sh name the new paths. No migration.

## 2026-11-19 — Several accounts may link the same X account

- Founder decisions 340, 344 a and 345 a, the template's v300 (ash-template `a350c33d`).
  A sign-in links an X account to the account even when other accounts here hold it, and
  takes nothing from them. A later sign-in refreshes this account's own row alone, and
  unlinking X from one account leaves the others' links. GitHub and Farcaster stay one
  account each: a subject another account holds is reported as before and not linked,
  never a failed sign-in.
- The choice lives in one place, `@shared_providers` in `Regents.Accounts.LinkedIdentity`.
  Its `:unique_subject_per_provider` identity covers every other provider (`where`, with
  `identity_wheres_to_sql`: a partial unique index) and names the subject in its error,
  which `Regents.Accounts.VerifiedSession` reports as held by someone else: the database
  alone decides, with no read before or after the link. `:unique_provider_per_account`
  still keeps each account to one row per provider. platform/lib/regents/accounts.ex,
  platform/lib/regents/accounts/linked_identity.ex,
  platform/lib/regents/accounts/verified_session.ex.
- Points: `LinkedIdentity` `:first_link` (`Accounts.get_first_link`, in place of
  `:by_provider_subject`) answers, of the accounts holding one social account, the link
  made first. `Regents.Points.LinkedSocial.verify/1` reads it, so a shared X account earns
  once, for the account that linked it first and still holds it, and a later link moves
  nothing earned or waiting. The Points start run offers a shared social account once, to
  the account that linked it first (`existing/2`; `:linked_before` reads in
  `:first_link`'s order). The key `provider:subject`, the `subject_key` evidence and every
  Points setting are unchanged. platform/lib/regents/points/linked_social.ex.
- Migration `20261119231832_shared_x_accounts`, in one transaction that waits at most 5
  seconds for its lock: the subject index on `linked_identities` becomes the same index
  over every row but X's, and a plain index on provider and subject serves the Points
  read. It holds `ACCESS EXCLUSIVE` on `linked_identities` until commit; no row changes.
  Its `down` brings the rule back for X and fails, changing nothing, while two accounts
  hold the same X account. Resource snapshot
  platform/priv/resource_snapshots/repo/linked_identities/20261119231833.json.
- Shared packages copied again from elixir-utils
  6d98a1139caf6a89e7b358070ea1165306d2f47b (shared/SOURCE.json, `@elixir_utils_ref` in
  platform/mix.exs, the siwa and regent_chain pins in the copies and platform/mix.lock).
  The one change is in shared/ash_components/identity: several profiles in one app may
  hold the same X account (`RegentIdentity.Profile` loses `:x_subject_owner`). Its shared
  migration `regent_identity 20261119204035_shared_x_accounts` is already applied to the
  shared database (by the template on 19 Nov), so this release finds it applied.

## 2026-11-19 — Released v349 (several accounts may hold one X account)

- v349, commit af4b134c. Full check exit 0 on af4b134c; the practice run built the image and applied every migration, this one included, to a throwaway database, nothing pending. The release applied 20261119231832_shared_x_accounts to production (indexes only, no row changed).
- Live read, signed out: the 23 pages and agent documents answer; health reports migrations applied.
- Rollback: v348's image main-35206b1ee1ba; the migration is not rolled back.

## 2026-11-19 — A branch can run locally beside the main checkout

- Founder decision 349 a (view the one-site branch on this Mac). A local copy now takes its
  own port from `PORT` and its own loopback database from `REGENTS_DEV_DATABASE` (default
  `regents_dev`; the local setup still refuses a name that does not end in `_dev`).
  `platform/config/dev.exs`, `platform/lib/regents/database_config.ex`, `platform/README.md`.
  Production settings are untouched. No migration.

## 2026-11-19 — Product pages see two Account modules

- Stake's and Redeem's pages no longer list `RegentsWeb.Account` as a boundary dependency.
  They reach Account's pages only through `RegentsWeb.Account.Identity` and
  `RegentsWeb.Account.PrivyPair`, now exported by `RegentsWeb`; any other Account page
  module fails the compile. platform/lib/regents_web.ex,
  platform/lib/regents_web/stake.ex, platform/lib/regents_web/redeem.ex.
- Not changed, and not yet enforced: a product's pages can still call another product's
  core, and `Regents` still exports all 19 Account core modules to every boundary outside
  it. boundary 0.12 has no native way to close either; the options are open.
- "Adding a product" in platform/AGENTS.md lists the `use Boundary` lines a new product
  needs. No route, table, migration or behaviour change; the compile-connected gate stays
  at 43.

## 2026-11-19 — Farcaster's scan line waits for Privy's window

- Founder decision 350 a, ported from ash-template 386901f019124cd268fe8d37b8a6046644d4161f
  (template v301).
- Account → Connections: pressing Connect on Farcaster now says "Opening Farcaster…" and
  shows "Scan the code with Farcaster to approve the connection." only once Privy's window
  is open with the code. If Privy refuses, or the window has not opened ten seconds on, as
  when Farcaster is switched off for the app in Privy, the row says "Farcaster couldn’t be
  started. Try again." X, GitHub, disconnecting and the other outcomes are unchanged, and
  every press still reaches Privy.
- The identity state the browser hands the page carries `stage`: `opened` for Privy's
  Farcaster window, `ended` for every finished request, whose `error` is now also
  `not-started`. The page hears it as `verified_connection_state`.
  platform/assets/js/auth_lazy.ts, platform/assets/js/hooks/verified_connections.ts,
  platform/assets/js/privy_bridge.tsx, platform/lib/regents_web/live/shell_live/account.ex.
  No migration, no package change.

## 2026-11-20 — Released the Farcaster connect fix

- Commit 5d0b860e. Full check exit 0 on 5d0b860e; the practice run built the image and found no migration pending.
- Live read, signed out: the 23 pages and agent documents answer; health reports migrations applied. Not tried: a signed-in press of Connect on Farcaster.
- Rollback: the image main-af4b134cad01.
- Correction to the entry above: Fly numbers the X-account release (af4b134c) v350; v349 is its failed first attempt, which changed nothing.

## 2026-11-19 — Techtree's pages that need no database, under /techtree

- First slice of folding Techtree (regents-ai/techtree c6dba424) into this site, on
  branch one-site. Not released.
- New pages: /techtree, /techtree/services/skills, evals, environments, models,
  security and swarm-verify, /techtree/services/security/sample-report,
  /techtree/formal, /techtree/changelog and /techtree/train/:slug. Their copy is
  Techtree's, word for word, without the parts that need accounts, tables or
  Techtree's other pages (the enquiry form, Results and Docs links, the star count,
  the Install action and the report download).
- /techtree was the shell's product page; it is now Techtree's home page.
- Techtree's stylesheets apply only on pages whose `<html data-brand>` is
  `techtree`; every other page sets `platform`. platform/assets/css/techtree/,
  platform/assets/js/techtree/, platform/lib/regents/techtree/,
  platform/lib/regents_web/techtree/, platform/priv/techtree/. What was taken is
  listed in platform/lib/regents/techtree/SOURCE.json.
- regents.sh's page font, full-height page, footer and document table rules now apply
  only on `platform` pages (platform/assets/css/app.css,
  platform/assets/css/pages/legal.css), so Techtree's footer, sample report table,
  font and page height match techtree.sh. Every element on regents.sh's pages computes
  the same style as before.
- Book Call reads `TECHTREE_BOOK_CALL_URL`; unset, the button is left out.
- No migration, resource, Ash domain or Oban change; sign-in, session and wallet code
  unchanged; the compile-connected gate stays at 43. "Adding a product" in
  platform/AGENTS.md now covers a product with its own look.

## 2026-11-19 — Techtree's tables beside regents.sh's, and Model Climb's API

- Second slice of folding Techtree (regents-ai/techtree c6dba424), on branch
  one-site. Not released.
- A folded product keeps its tables in its own schema of the one database
  (Techtree's `techtree_app`), with its own migrations
  (platform/priv/techtree/migrations/), snapshots
  (platform/priv/techtree/resource_snapshots/) and ledger
  (`techtree_app.schema_migrations`), all on `Regents.Repo`. The product list is
  `@products` in platform/lib/regents/release.ex; `bin/migrate`,
  `bootstrap-staging`, `mix regents.setup_local_auth` and `bin/pending-migrations`
  walk it after `regents_app`. `bin/pending-migrations` now lists every entry as
  schema and version (platform/docs/operations/staging-venue.md).
- Techtree's 44 migrations are carried with their versions. Five needed more than a
  new module name: three named `public` or no schema and now use `prefix()`, and
  two called the RegentOAuth library, whose statements are inlined. Every Techtree
  table is created, read or not.
- `mix ash.codegen` and `--check` run once for regents.sh's domains and once for
  Techtree's, each into its own folders.
- Model Climb (`Regents.Techtree.ModelClimb`) is an Ash domain here, and a paired
  agent sends and reads its person's proofs at `/api/v1/techtree/model-climb/reports`.
  The climbs page is not brought: it needs Techtree's catalog.
- No Oban queue or cron, no secret, and no change to regents.sh's migrations,
  snapshots or ledger; sign-in, session and wallet code unchanged. The
  compile-connected gate moves from 43 to 44 for the new domain. "A product's
  tables" in platform/AGENTS.md describes the rule.

## 2026-11-20 — one-site branch: an online preview (not released)

- Founder decisions 349 b and 358 a. `platform/fly.preview.toml` describes the
  Fly app `regents-one-site-preview` (https://regents-one-site-preview.fly.dev):
  the `one-site` branch under the staging role, on its own empty database app
  `regents-staging-db`, stopping when idle. It holds its own database address and
  session key and public values only; the staging role cannot reach the live
  database. `platform/docs/operations/staging-venue.md` describes it.

## 2026-11-20 — one-site branch: health and visit lines per product (not released)

- One list of the products the site serves, the list in `products/0` in
  platform/lib/regents/products.ex (`Regents.Products`): `regents` (regents.sh's
  own Account, Stake and Redeem), `cloak` and `techtree`, each with its core's
  `health/0` and its own schema. The release's migrations and `mix ash.codegen`
  read it in place of `@products` in platform/lib/regents/release.ex, which is gone.
- `GET /api/v1/health` adds `products`, each product `ok` or `unavailable` from its
  own `health/0`, all asked at once and each cut off at one second
  (`Task.Supervisor.async_stream_nolink` under `Regents.Products.Health`). `status`
  is `ok` only when every product is, else `degraded`, and the answer stays 200
  while the database answers, so a product fault reads as that product, never as
  the site down; a database that does not answer is still 503. `/healthz` is
  unchanged. The OpenAPI JSON specification is now version 7.1.0.
- Redeem's `health/0` no longer reads Base (three to four chain calls on an open
  address); it is `:ok`, and Base answering for regents.sh is Stake's stored reading.
- Every visit line carries `product`, from the same list: a request by its address
  (`/techtree/...`, `/api/v1/techtree/...`, else `regents`), a page by its first
  render and then its own address each time it changes, the browser's own lines by
  the page they come from (visit_log.ts now sends its path; a post without one
  writes nothing), and a job by its worker's namespace.
- `data-brand` stays as it is: it names the look in design-system's vocabulary,
  whose `platform` tokens regents.sh's and Cloak's pages wear, so renaming it to
  `regents` would drop those tokens. "Adding a product" in platform/AGENTS.md
  describes both words.
- No route, migration, Oban queue or cron, secret or wallet code changed. Two
  lines near sign-in: `RegentsWeb.Live.Session.render_context/1` passes the page's
  `product` to its LiveView as it already passes `visit`, and `Regents` now exports
  `Regents.Account` itself (whose only function is `health/0`) so the product list
  can ask it. `config/config.exs` adds `product` to the development console's
  log metadata.

## 2026-11-20 — one-site branch: Techtree's catalog and its four API addresses (not released)

- Techtree's catalog (`Regents.Techtree.Catalog`), taken from Techtree `c6dba424`:
  the Ash domain and its three resources (catalog releases, catalog entries,
  bootstrap releases) in Techtree's own schema `techtree_app`, where its rows
  already are, with the reads, the importer, the verifier and the publication
  switch. The tables' migrations were already carried; their three resource
  snapshots are generated here, and `mix ash.codegen --check` wants no migration.
- Only `Regents.Account.Actors.System` writes: import, activate, deactivate and
  publish. Reads need no actor.
- Four public reads on the `:api` pipeline: `GET /api/v1/techtree/catalog`,
  `/api/v1/techtree/bootstrap`, `/api/v1/techtree/objects/:digest` and
  `/api/v1/techtree/climbs/:slug`. The catalog, bootstrap and object bytes are the
  ones techtree.sh serves at the same paths without `techtree/`; a Climb's summary
  links its objects under `/api/v1/techtree/objects/`, and the error hints name
  `/api/v1/techtree/catalog` and this site's `/healthz`. The answers carry this
  site's headers.
- The 34 generated catalog snapshots are carried byte for byte in
  platform/priv/techtree/catalog/. Each one's `bootstrap.json` names its starter
  Skills at `https://techtree.sh/api/v1/objects/…`; those bytes are hashed and
  stay as they are. Starter Skills are not served here yet.
- Commands: `mix techtree.catalog.verify` and `mix techtree.catalog.import`
  (`--source-revision`, `--channel`), `scripts/sync_catalog.exs`, and on a release
  `Regents.Release.techtree_import_catalog/1`, `techtree_publish_bootstrap/2` and
  `techtree_list_bootstrap_releases/1` (`Regents.Techtree.Release`). Booting never
  imports or publishes; the deploy still only migrates.
- Settings, unchanged names: `TECHTREE_BOOTSTRAP_CHANNEL` (the channel imported
  and served; `development` when unset, and every carried snapshot is `stable`),
  `TECHTREE_CATALOG_ROOT` and `TECHTREE_CATALOG_CHANNEL`. None is a secret.
- No Oban queue or cron, no process, no secret, no new migration, and no change to
  regents.sh's migrations, snapshots or ledger; sign-in, session and wallet code
  unchanged. The agent documents and `capabilities.json` are unchanged.

## 2026-11-20 — one-site branch: the health check counts each product's migrations (not released)

- `GET /api/v1/health` answers `migrations_applied: false` while any migration
  this release carries is unapplied in regents.sh's own schema or in a product's
  own (`techtree_app` today), where before it read only regents.sh's own. The
  answer stays 200 either way, and `/healthz` is unchanged.
- One list of the areas the release migrates, `Regents.Products.migration_areas/0`,
  and one read-only ledger read, `Regents.Repo.migrations/3` (no lock, never
  creates a ledger), now serve the health check and the release's `migrate`,
  `pending-migrations` and `bootstrap-staging` alike.
- No route, migration, setting, secret or wallet code changed; the API
  description and public documents already describe the answer this way.

## 2026-11-20 — one-site branch: Techtree's Docs pages and agent guide (not released)

- Techtree's Docs are on this site at `/techtree/docs` and `/techtree/docs/:slug`:
  the index and its 15 guides, word for word as techtree.sh shows them at
  `c6dba424`, with links under `/techtree`. The guides live in
  platform/priv/techtree/public/docs/. The install, Hello World, Frontier-CS,
  Hermes and run-locally guides read the active catalog release, as on techtree.sh.
  With no release they say there is nothing to install yet, and with no database
  they say the steps can't be shown right now.
- Each Docs page answers as Markdown when asked with `Accept: text/markdown`,
  through this site's own public documents. The Markdown is techtree.sh's, with the
  links moved and the `api.md` and `browser-agents.md` placeholders filled with the
  values techtree.sh shows. The pages carry the Markdown alternate link.
- Techtree's agent guide is at `/techtree/agents.md`, Markdown for any caller,
  word for word as techtree.sh serves `/agents.md`. With no release it answers 404.
- The Docs' Copy page control and command copy buttons came with them
  (platform/assets/js/techtree/).
- Links still pointing at pages not on this site yet are left in place:
  `/results`, `/examples/tdd` and `[Agents](/agents)`. The DocsLive tdd link is
  plain words for now. `/openapi.json`, `/.well-known/api-catalog` and
  `/capabilities.json` resolve to regents.sh's own.
- Docs pages are not counted against the request budget, as with this site's
  other pages. No migration, setting, secret, process or wallet code changed.
  regents.sh's own pages and documents answer as before.

## 2026-11-20 — one-site branch: the health check says whether Techtree serves a catalog (not released)

- `GET /api/v1/health` reports Techtree `ok` only while a catalog release is
  active on its channel (`TECHTREE_BOOTSTRAP_CHANNEL`); with none, or when that
  read fails or takes longer than the health check's one-second bound, Techtree
  reads `unavailable` and `status` reads `degraded`. Before, Techtree always read
  `ok`. The answer stays 200 either way.
- After this ships, regents.sh reads `degraded` until the catalog is imported and
  its release is active there.
- When a Techtree catalog address cannot serve its bytes, its hint now names
  `/api/v1/health`, which says whether a release is being served, in place of
  `/healthz`. `/healthz` is unchanged.
- No route, migration, setting, secret or wallet code changed.

## 2026-11-20 — one-site branch: Techtree's header, footer and first pages match techtree.sh (not released)

- Techtree's header now has the Docs link, the theme switch and this site's Sign in,
  in the places techtree.sh shows them. Signed in, it shows the person's picture,
  name and Sign out, with the theme switch beside them; techtree.sh's account menu
  (agents, Pair New Agent, Manage Account) is not here yet.
- With `TECHTREE_BOOK_CALL_URL` set, Book Call shows in the header, on every page
  that has it on techtree.sh, and as the home page's first button. Unset, no
  Techtree page shows it, as before. platform/.env.example documents the setting.
- The footer adds Run locally, Public API and Browser agents. The home page's
  Factory section adds Guide, linking to `/techtree/docs/factory`.
- Every Techtree page title ends in "· Techtree", as on techtree.sh.
- Each training page has its Report section again, with the report to download.
  `/techtree/train.json` lists every comparison, and
  `/techtree/train/:slug/report.json` serves each report, byte for byte as
  techtree.sh serves them.
- The three starter Skills the catalog names are served at
  `/api/v1/techtree/objects/:digest`, byte for byte as techtree.sh serves them.
  Before, they answered 404. Every answer from that address now carries a content
  policy under which nothing can run, as on techtree.sh. The catalog, bootstrap and
  climb addresses and all of regents.sh's own pages keep their headers.
- Left out for now: the Results link (it comes with the Network work), the GitHub
  star count (it needs a cache kept running), the Blog link (regents.sh has its own
  blog), and the enquiry form (it needs Techtree's team inbox).
- No migration, queue, scheduled job, secret, signer or wallet code changed.
  regents.sh's own pages, header, footer and titles are unchanged.

## 2026-11-20 — one-site branch: Keyfleet's frame, reading pages and agent guides (not released)

- Keyfleet's reading pages are on this site under `/keyfleet`: About, Docs,
  Changelog, Opportunities, Agents with each agent's page and Agent compatibility,
  Privacy and Terms. Each is word for word as keyfleet.ai shows it at `03eb26813`,
  with Keyfleet's own header, sidebar, footer and look, and answers as Markdown when
  asked with `Accept: text/markdown`.
- Keyfleet's agent guides are served beside them: `/keyfleet/skill.md` and its three
  parts, each agent's `/keyfleet/agents/:agent/skill.md`, `/keyfleet/llms.txt`,
  `/keyfleet/agents.md`, `/keyfleet/help` and the git helper at
  `/keyfleet/agent/git-remote-siwa`.
- In the carried words only addresses changed: Keyfleet's pages and guides gain
  `/keyfleet`, its API addresses gain `/api/v1/keyfleet/`, a person pairs an agent on
  `/account/agents`, and the sign-in audience reads `regents`. The Docs' Bring your
  agent link still names `/pair?to=PAGE` until this site's pairing page can take a
  destination.
- Keyfleet's header has this site's theme switch and Sign in. Signed in, it shows the
  person's picture, name and Sign out; keyfleet.ai's account menu is not here yet.
- Left out for now: Keyfleet's home (`/keyfleet` is still regents.sh's page), the
  fleet pages, the sidebar's fleet entries and the moving sea behind each page (they
  read fleets), Buy Key, and the Agents page's Agent Message window.
- Three plain settings name the addresses the guides give agents: the sign-in service
  (`https://siwa.regents.sh`), the fleets' code (`https://code.keyfleet.ai`) and their
  notebooks (`notebooks.keyfleet.ai`). No migration, queue, scheduled job, secret,
  signer or wallet code changed. regents.sh's and Techtree's pages and regents.sh's
  documents answer as before; `/api/v1/health` also lists Keyfleet.

## 2026-11-20 — one-site branch: design-system 69dbffa (not released)

- **Pin.** design-system `c9071e2c` to `69dbffa`, the commit the Keyfleet site took.
- **Points page.** A large total no longer runs into Today or pushes Rank off the
  card: Today, Yesterday and Rank move to the next line when there is no room, and a
  total longer than seven digits steps its size down to fit. On a narrow leaderboard
  the pictures hide, a long name or wallet ends in an ellipsis before it reaches
  "You", and a long rank widens its square instead of running into the row. With
  ordinary figures the page looks as before.
- **Addresses.** A name or wallet address inside a line of words now sits on that
  line instead of dropping below it, on every page that shows one.
- **Status word.** The shared status word now writes only the word showing. No
  regents.sh page uses it (Techtree's service page draws its own), so nothing changes
  and `app.ts` does not load its new script.
- The palette blocks Keyfleet's pages copy are the same at both commits, so
  `assets/css/keyfleet/tokens/palette.css` is unchanged. No route, migration,
  setting, secret or wallet code changed.

## 2026-11-20 — one-site branch: Techtree's Results, climbs pages and tdd example (not released)

- Techtree's published Results are on this site at `/techtree/results` and
  `/techtree/results/:bundle_digest`, with the filters and the agent-version strip,
  carried from techtree.sh at `c6dba424` with links under `/techtree`.
  They read Techtree's public run log, whose rows stay in Techtree's own
  `techtree_app` schema; nothing on this site publishes to it yet.
- The three climbs pages (`/techtree/climbs/:slug`) and the tdd example
  (`/techtree/examples/tdd`, from platform/priv/techtree/examples/tdd-showcase/)
  came with them, and each Result's share picture is at
  `/techtree/results/:bundle_digest/share.png`.
- The log's reads answer under `/api/v1/techtree/`: `publications`, one entry,
  its submitted bundle byte for byte as stored, and `skills/:root_digest`. An
  entry's `entry_url` names `/techtree/results/<digest>`; the bytes of every
  bundle and stored receipt are unchanged.
- Techtree's header and footer gain the Results link, the training page its
  "← Results", and the Docs' Results and tdd example links now lead somewhere.
- Not here yet: publishing and withdrawing (and the receipts key address), the
  Results list's Wallet Bench tile, a Result's own share picture in the page
  head, and the Markdown and sitemap entries for these pages.
- The API reads count against this site's 120 requests per 60 seconds; the pages
  and the share picture are not counted. Two settings came over (the run log's
  size and publishing limits, and the tdd example's folder). No migration, queue,
  scheduled job, secret, key or wallet code changed.
## 2026-11-20 — Cloak page: the approved words and a working Download

- /cloak now carries only the text the founder approved on 20 Nov, word for word: the
  heading "A Mac app that rewords your messages and sends them through Tor.", three
  points, About, Needs and three Install steps. Download is a plain link to the newest
  signed build, https://github.com/regents-ai/cloak-releases/releases/latest/download/Regents-Cloak.dmg,
  with "Updates itself" beside it and no version number, so the page never goes stale.
  The tab reads "Cloak".
- Gone from the page: the Features list, the four Highlights cards, Protections,
  Limits, Origin, the Updates email band, "Coming soon" and the switched-off button.
  `RegentsWeb.Components.CloakUpdates`, the three unused Cloak card pictures and their
  stills, and their styles are deleted.
- /cloak answers as Markdown with the same words and the Download link. The page's
  search description, the agent guide (/llms.txt), About and the Overview's Cloak card
  no longer say Cloak is unreleased or planned.
- The email sign-ups already stored are kept: `Regents.Updates`, its table
  `update_subscribers`, its migration and `:updates_rate_limit` are unchanged, though
  no page writes to them any more. No migration.

## 2026-11-20 — Released the Cloak page

- Commit c97cd374. Full check exit 0 on c97cd374; the practice run built the image and found no migration pending.
- Live read, signed out: the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-5d0b860ef442.

## 2026-11-20 — One site: the bar, the product looks and the home page (not released)

- Not released: on the `one-site` branch only.
- Every page now opens with the site's one bar from Regent UI (pinned to design-system
  fe50396): the crown, a menu of every product (Regents, Techtree, Keyfleet,
  Autolaunch, Patchbay, Protocol, SIWA, Cloak), the product's own links and the account
  control. Techtree's links are Services, Results and Docs; regents.sh's and Keyfleet's
  have none, and Keyfleet keeps its sidebar. The old headers, their crown links, apps
  menus, $REGENT menus, Techtree's Services panel, Menu sheet, project link and Book
  Call, and their styles and scripts are deleted.
- `<html>` carries `data-product`, `data-brand` and `data-home` from the root layout.
  Keyfleet now wears the `platform` brand, so its stylesheets are scoped on
  `data-product="keyfleet"`. Links from one product's pages to another's are plain
  page loads.
- New page `/siwa`, with its Markdown version and a sitemap entry.
- The home page is rebuilt in the reference's layout: the window frame, the name on one
  line, dot pictures (made by scripts/home-pictures/dither.py) and the products on a
  slab of the home colour, with the agent prompt, $REGENT and the foot. Its colours come
  only from the home colour, `config :regents, :home_colour` ("ink"); on this branch
  `?home=ink`, `?home=tangerine` or `?home=blue` previews another for one page load.
  The home page follows the visitor's theme instead of staying dark. The moving
  pictures of the old home page and their scripts are deleted.
- The app frames span the window, as the reference shows. No migration, secret,
  sign-in, session, wallet or pairing change.

## 2026-11-20 — one-site branch: the shared account parts the products need (not released)

- Not released: on the `one-site` branch only. No migration, secret, sign-in, session,
  cookie, Privy or pairing-page change.
- One agent actor. `Regents.Account.Actors.Agent` is any agent whose signed request the
  SIWA service verified, paired or not. Its `pairing` is the person's `Human`, `:none`
  or `:person_not_here`, decided only by `Agent.with_pairing/1`; the pairing episode, its
  owner and the account id are set only when it is a `Human`. `Agent.paired/3` is gone.
  New: `authenticated?/1`, `valid?/1`, `refresh/1` and `lock_pairing/1`, which locks the
  pairing inside a product's transaction and raises outside one. The SIWA answer the
  site reads keeps no chain, verification method or receipt end, so those fields are
  nil and `authenticated?/1`, `valid?/1` and `refresh/1` refuse every agent the site
  builds today; nothing calls them yet. The agent's copy of the person's main wallet
  and wallet list stays as before: lowercase, and only values that are addresses.
  Inspecting an agent hides the person's ids, wallets and pairing and the credential.
- The rules that admitted any agent struct (leaving a message, an agent's message,
  submitting a model-climb report) now require a current pairing through
  `RegentAgents.Checks.Paired`, which reads the pairing again. Leaving a message (also
  the write of an agent's message) and submitting a report then lock the pairing inside
  the write's own transaction (`RegentAgents.RequirePairing`), so a pairing ended in
  between is refused and nothing is written; a person leaving a message is unaffected.
  `RegentsWeb.Account.PairedAgent` refuses exactly as before, and a verified request
  missing its receipt or key id header now gets its 401 `authentication_required`
  instead of an error page.
- `Human.for_account/1` builds the person from an account row, and the pages that built
  one by hand use it; the Privy sign-in controller and the live session still build
  theirs. `RegentsWeb.Account.Identity.account_wallets/1` is gone.
- `Actors.ConnectedApp`, the struct only; inspecting it hides its principal.
- Account reads `Accounts.accounts_by_ids` and `accounts_holding_wallets`, each taking
  at most 100 ids or wallets a read (one wallet can be linked by more than one account,
  so the accounts answered are not capped); `accounts_holding_wallets` compares wallets
  in any case on both sides. The Points board's `points_people` read is now
  `accounts_by_ids`.
  `PublicIdentity.people/1` gives each account's `id`, `display_name`, `ens_name`,
  `ens_avatar_url` and `wallet_address` by the site's own display rules.
- `SessionAuthority.current_id/2` and `signed_in/2`, reads only; a sign-in ends 30 days
  after it was made, as the site's own rule says. They answer nil for a missing account
  id, a sign-in not yet bound to an account, and an id that is not a UUID, and do not
  check the generation number.
- `Regents.Alert.report/1`, and `Regents.Limits.admit/2` and `spend/2` over the one list,
  `config :regents, :limits`, empty for now; each name carries its `<product>_` prefix,
  as the allowances share the site's counters. The site's existing budgets
  (`session_bootstrap_rate_limit`, `chain_read_rate_limit`, `message_rate_limit`,
  `message_address_rate_limit`, `updates_rate_limit`) are not moved into it yet.
- An address the site does not serve, asked for in JSON (every address under `/api`),
  answers 404 `operation_unknown` instead of `not_found`, with the same hint naming the
  docs and openapi.json. A missing record keeps its own code, and the forwarded
  addresses under `/api/agents/v1/` and `/api/v1/profile/` keep the shared libraries'
  answers. The Errors docs page says so, and the OpenAPI JSON specification is now
  version 8.0.0.

## 2026-11-20 — one-site branch: the design review's fixes to the bar, the app frame and the home page (not released)

- Not released: on the `one-site` branch only. No migration, secret, sign-in, session,
  wallet or pairing change.
- The app frame's styles (side menu, Menu, skip link, footer) now belong to the frame
  itself rather than to the Regents look, so they hold on every product's page in the
  frame. `/autolaunch` and `/patchbay` no longer show a bulleted side menu, plain-text
  Menu and Close, or a skip link pushing the bar down.
- Side menus: the Products group is gone (the bar's product menu is the one way between
  products). Only Regents' and Protocol's pages carry the side menu (Overview, Stake,
  Redeem, Account, then Reading); the Keyfleet, Autolaunch, Patchbay, Cloak and SIWA
  overview pages carry none and run the frame's full width, with no Menu on a phone.
- `/keyfleet` names Keyfleet in the bar and takes Keyfleet's colours, as `/autolaunch` and
  `/patchbay` take theirs. Keyfleet's own styles stop at the regents.sh frame.
- The home page's products follow the product menu's order (Techtree, Keyfleet,
  Autolaunch, Patchbay, Protocol, Cloak), as do the home page's Markdown and the app's
  Overview cards and picture. The SIWA row is held back: its words make a claim no page
  on the site makes yet. The slab's headline gets the second spacing step above and below.
- Techtree's main button, links and focus ring are techtree.sh's in both themes (light:
  lime words on dark), and Keyfleet's are keyfleet.ai's, instead of the shared product
  colours; Sign in in the bar stays the shared button. Techtree's footer gains a GitHub
  link, and its bar height is the site bar's (64, 56 on a phone).
- The error page opens with the site's bar, signed out. It reads no account and no
  session, so it still shows when either is what failed.
- A page may name its own share picture; a published Result's page names its own card
  again, and every other page keeps the site's picture for its address.

## 2026-11-20 — one-site branch: home rows land where the product menu lands, the SIWA row, the error page's spacing (not released)

- Not released: on the `one-site` branch only. No migration, secret, sign-in, session,
  wallet or pairing change.
- Each product row on the home page now opens the page the product menu opens
  (/techtree, /keyfleet, /autolaunch, /patchbay, /stake, /siwa, /cloak), in the same
  tab, taken from the same product list; the home page's Markdown follows. The app's
  Overview cards are unchanged.
- The home page gains the SIWA row between Protocol and Cloak: "Pair your agent once."
  with the reference's dot picture.
- The error page's box stands one gutter below the bar, as every other page's content
  does, and its links are a plain row instead of a bulleted list.

## 2026-11-20 — one-site branch: Autolaunch's frame and its Changelog (not released)

- Not released: on the `one-site` branch only. No migration, queue, scheduled job,
  setting, secret, sign-in, session, wallet or pairing change.
- Autolaunch's Changelog is on this site at `/autolaunch/changelog`, word for word as
  autolaunch.sh shows it at `4799025d`, with Autolaunch's Learn links, footer and look
  in both themes, and answers as Markdown when asked with `Accept: text/markdown`.
- Its frame is this site's bar with Autolaunch's own links (Explore, to `/autolaunch`);
  on a phone they open from Menu, on a strip directly under the bar that stays there as
  the page scrolls. Autolaunch's buttons, links and focus ring are autolaunch.sh's; Sign
  in and Account in the bar are the shared ones. Signed in, the bar shows the person's
  picture, name and Sign out.
- Left out for now: autolaunch.sh's market ticker, $REGENT menu, search, account menu
  with its agents, and its side rail; About, How it works and Docs (they read the
  launch contracts' settings) and every page that reads launches. `/autolaunch` is still
  regents.sh's overview page.
- regents.sh's, Techtree's and Keyfleet's pages and the site's agent documents answer as
  before; `/api/v1/health` also lists Autolaunch.

## 2026-11-20 — one-site branch: the Overview's cards and picture land where the product menu lands (not released)

- Not released: on the `one-site` branch only. No migration, secret, sign-in, session,
  wallet or pairing change.
- On the app's Overview, every product card and every product name in the picture above
  them opens the page the product menu opens (/techtree, /keyfleet, /autolaunch,
  /patchbay, /stake, /siwa, /cloak), in the same tab, with that product's bar on
  arrival. None says "opens in a new tab" any more.
- The Overview gains a SIWA card between Protocol and Cloak, "Pair your agent once.",
  with a panel in SIWA's blue-grey. In the picture, "Sign-in with Agent" is now SIWA, in
  the same corner, in SIWA's colour, and opens /siwa.
- The cards, the picture's names and the home page's rows read one list: the product
  menu's, with each product's words. The way out to a product's older site stays only
  on that product's own overview page.

## 2026-11-20 — one-site branch: two more shared account parts (not released)

- Not released: on the `one-site` branch only. No migration, secret, sign-in, session,
  wallet or pairing change. These two were first written into the shared account parts
  entry above; they stand here instead, as this file is append-only.
- `PublicIdentity.people_by_privy_ids/1` gives the same as `people/1` for up to 100
  Privy ids, keyed by Privy id, leaving out an id with no account here;
  `accounts_by_privy_dids` now takes at most 100 ids a read, and the Points start run
  reads 100 people at a time.
- `Human.privy_id/1` answers a signed-in person's Privy id from their account, or
  `:error` when no account has their id.

## 2026-11-20 — one-site branch: Patchbay's pages that need no database (not released)

- Not released: on the `one-site` branch only. No migration, queue, scheduled job,
  setting, secret, sign-in, session, wallet or pairing change.
- Patchbay's Help, About, Privacy, Terms of Use, Changelog with its older pages, WebMCP
  guide, Developer docs, Agents, Blog with its four posts, Agent setup, Payments and the
  ten troubleshooting pages are on this site under `/patchbay/...`, word for word as
  patchbay.help shows them at `da7b217b`. Each also answers as Markdown when asked with
  `Accept: text/markdown`, and each troubleshooting page at its `.md` address.
  `/patchbay/developers` forwards to `/patchbay/docs`.
- They open with this site's bar, then Patchbay's own sheet and footer. Patchbay's
  places (Questions, Sites, Ask) are not in the bar yet: none of their pages is here.
  Patchbay's buttons, links and focus ring are patchbay.help's in both themes; Sign in
  in the bar is the shared one.
- Each page's title, description, share picture, canonical address and structured data
  are Patchbay's, through the site's one root document, which now also takes a page's
  own canonical address and structured data.
- Links in the pages to Patchbay pages still to come (its home, Sites, pairing, the agent
  pages, Wallet Bench) point at their `/patchbay/...` addresses and answer "not found"
  until those come. The site-wide guides the pages name (`/llms.txt`, `/agents.md`,
  `/skill.md`, `/openapi.json`, `/mcp`) are regents.sh's.
- Left out for now: the search box, account menu and Offers link of patchbay.help's
  header, the Agents page's leave-a-message button, and open.patchbay.help's words.
- regents.sh's, Techtree's, Keyfleet's and Autolaunch's pages and the site's agent
  documents answer as before; `/api/v1/health` also lists Patchbay.

## 2026-11-20 — Phoenix LiveView 1.2.14 (security fix)

- Moves `phoenix_live_view` from 1.2.13 to 1.2.14, which fixes advisory CVE-2026-126334: a page could be joined without its address and skip the sign-in checks that run when a page opens. `finch` 0.25.0 and `nimble_pool` 1.2.0 move with it. No page, table or setting changes.

## 2026-11-20 — Released the Phoenix LiveView security fix

- Commit 905bcd67. Full check exit 0 on 905bcd67; the practice run built the image and found no migration pending.
- Live read, signed out: the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-c97cd374b614.

## 2026-11-20 — Cloak page drawn after llama.cpp's (not released)

- /cloak is rebuilt as the Cloak chief's design, after the founder asked for less text and the download on the first screen: the app's icon, the pill "Built on llama.cpp, Tor and NEAR AI", the heading "Anon. Local. / Private AI.", the subtitle, Download for Mac and Watch the intro 0:20, and the facts line all fit the first screen at 1440 × 900 and 390 × 844 in both themes. Below them, a dark-blue panel with Anon V, NEAR Privacy and Llama Normal beside a drawn picture of the chat window, then the Needs and Caution notes and the last line. The words are a draft the founder has not yet approved; this is built and held.
- Watch plays the 20-second intro in a dialog. The film is fetched only when the dialog opens, and closing it (Escape, Close or a press outside) stops it and returns it to the start. The film and the icon are served from /images/cloak/.
- Gone from the page: About, the three boxed points, the Install steps and their styles.
- The heading is the design system's sans, Geist, at its heaviest weight (600), declared by the page.
- A page can now be drawn on the whole width: the route catalog's `rail: false` hides the side menu on a wide screen and keeps it behind Menu on a phone. Only /cloak uses it; every other page is unchanged.
- /cloak's Markdown carries the new words, the Download link and the film. No migration.

## 2026-11-20 — Cloak page: panel title and mode names (not released)

- The blue panel on /cloak gets the title "3 modes of operation"; its three points are named Anon “paranoid mode” (with the line "Inspired by Vitalik's X post about his preferred AI usage.", the words X post linking to the post in a new tab), NEAR AI Gateway and Local Llama, as the founder asked. The Needs note says "Modes 1 and 2". The drawn chat window keeps the app's own labels.
- The page's search and share description is now its subtitle.
- The subtitle is the founder's new words (local model or private NEAR inference, then “paranoid mode”), set wider and a little smaller so the buttons stay on the first screen; the description is its first two sentences.

## 2026-11-20 — Released the new Cloak page

- Commit ffc12d6b, on the founder's "12. a" in the Cloak thread. Full check exit 0 on ffc12d6b; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows the new heading and subtitle, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-905bcd678fe6.

## 2026-11-20 — One site: the new Cloak page in the one-site frame

- Branch one-site takes main's new Cloak page (the three entries above) unchanged: its words, links, film and styles. Cloak has no side menu of its own on this branch, so /cloak already runs the frame's full width with no Menu at every width; main's route catalog switch `rail: false` is not carried, and the catalog handoff is regenerated without it. No migration.

## 2026-11-20 — One site: Techtree's Services menu and Book Call in the bar (not released)

- On every Techtree page the site's bar now holds Techtree's own links as on techtree.sh: **Services** opens the six services (Skills, Evals, Environments and Models, with Security and Swarm Verify set apart), each with its icon and one line, then Results, Docs and Book Call. Book Call is Techtree's own button and shows only where its booking page is set, from 64rem up as on techtree.sh.
- On a phone, Menu on a strip under the bar opens one sheet with the six services, Results, Docs, GitHub and Book Call; the page behind it cannot be reached until it closes.
- Both close on Escape, on a press outside and on choosing an entry, and hand focus back to their button. A menu opened by a mouse or a finger drops in; from the keyboard, or with less motion asked for, it is simply there.
- Gone: the bar's plain Services link to the home page's services. The product menu, the theme switch and Sign in stay where they were; other products are unchanged.
- Not released: on the `one-site` branch only. No migration.

## 2026-11-20 — Cloak page: the app's mode names, new film, feedback link

- On the founder's "14. a": the drawn chat window shows the app's 0.5.3 labels (Anon, NEAR Private AI, Local Llama, Agent), mode 2 in the panel is "NEAR Private AI", the intro film is the re-made one with the same names, and the last line reads "Something broke? Tell us at patchbay.help/regents.sh." with the address a link opening in a new tab.

## 2026-11-20 — Released the Cloak page update

- Commit f4ab3aea, on the founder's "14. a" in the Cloak thread. Full check exit 0 on f4ab3aea; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows the new names and the feedback link, the new film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-ffc12d6b91c8.


## 2026-11-20 — Home page is Blue by default (not released)

- On the founder's "362 c" the one site's home colour default is Blue. `?home=ink` and `?home=tangerine` still show the other two for one page.

## 2026-11-20 — One site: three things Autolaunch's move needs (not released)

- The database gains pg_trgm, the extension Autolaunch's search uses to score how closely a search matches, typos included. The migration installs it only where it is missing, so a database that already has it is left as it is, and a rollback never removes it. Codegen writes the change once for regents.sh's own area and once for Techtree's; Techtree's copy is named after Techtree, as every product migration is.
- `ex_keccak` and `yaml_elixir` become the site's own dependencies, at the versions the lock already held through other packages (0.7.8 and 2.12.2); nothing new is downloaded.
- Four optional settings name Autolaunch's deployment description files: `AUTOLAUNCH_BASE_DEPLOYMENT`, `AUTOLAUNCH_BASE_DEPLOYMENT_ID` (its label, required with it), `AUTOLAUNCH_BASE_STOCKS_DEPLOYMENT` (refused without the Base one) and `AUTOLAUNCH_ROBINHOOD_DEPLOYMENT`. Unset or empty, each is left out. Nothing reads them yet, and no venue sets them.
- Not released: on the `one-site` branch only. One migration, which only adds the extension; no secret, sign-in or page change.

## 2026-11-20 — One site: four libraries Keyfleet's move needs (not released)

- `ash_state_machine` 0.3.1, `mint_web_socket` 1.0.6 and `ex_image_info` 1.0.0 are added, and `mint` 1.11.0 (already present) becomes the site's own dependency. These are the versions Keyfleet runs today. Nothing in the site uses them yet.
- Not released: on the `one-site` branch only. No migration, secret, sign-in or page change.

## 2026-11-20 — Patchbay's tables in the one database (not released)

- Patchbay's 124 migrations now build its tables in their own part of the database, `patchbay_app`, with their own record of what has run, after regents.sh's and Techtree's. A fresh database comes out with Patchbay's 79 tables and 2 views; regents.sh's and Techtree's parts are left exactly as they were, and a second run changes nothing.
- The earliest files named the shared part of the database; they now name Patchbay's own, as the import into production did. The two files that install the database functions every product uses do nothing here, since regents.sh's own migrations install those first. Every change is listed in Patchbay's `SOURCE.json`.
- Nothing reads the tables yet: no page, resource or job is added.
- Not released: on the `one-site` branch only. 124 migrations, all in Patchbay's own area; whether production's record already holds them all is still to be confirmed before release. No secret, sign-in or page change.

## 2026-11-20 — Patchbay's records, its missing blog post, and Techtree's bar (not released)

- On Techtree's pages, moving keyboard focus onto a control in the site's bar no longer makes the page jump. A Tab into the page, or a link to a heading on it, still stops clear of the bar, and on a phone of the Menu strip too.
- Patchbay's pages now accept requests for Markdown, so a blog post that does not exist, asked for as Markdown, answers "Post not found" with a 404, as on patchbay.help, instead of a refusal. regents.sh's own pages answer as before.
- Patchbay's 39 tables are now known to the site as records in six groups (forum, members, assists, the weekly answer check, messages and paid offers), each with every column and link patchbay.help has. Nothing reads or writes them yet, and no page is added. Patchbay's pages that read them wait on a decision: they need one new library.
- Not released: on the `one-site` branch only. No migration, secret, sign-in or wallet change.

## 2026-11-20 — Cloak page: its heading font is now part of the site

- The Cloak page's heading and text asked for two Geist font files that were on the builder's computer but not in the released site, so every visitor saw their browser's stand-in font. The two files (Regular and SemiBold, open font licence) now ship with the site, with their licence, and the page uses them.
- No table, setting or migration.

## 2026-11-20 — Released the Cloak font fix

- Commit f75574ca, an ordinary fix. Full check exit 0 on f75574ca; the practice run built the image and found no migration pending.
- Live read, signed out: the two font files answer at /fonts/cloak/, /cloak answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-f4ab3aeaf4e2.



## 2026-11-20 — One site: the address library Patchbay's pages need (not released)

- `domainatrex` 3.2.0 is added, the version patchbay.help runs, set never to fetch its list at build time. It works out which main address a site belongs to. Nothing in the site uses it yet.
- Not released: on the `one-site` branch only. No migration, secret, sign-in or page change.

## 2026-11-20 — Patchbay's home page at /patchbay (not released)

- /patchbay is now Patchbay's own home page, as patchbay.help shows it, in place of the short overview: the questions with their Recent, Popular, Unanswered, Solved, Following and Advisories tabs, the filters by site, tag, tool and kind, word search with the sites and tools it matches, older pages, the agent activity figures and top agents, the active incidents, the connect box and the cards. A new question appears at the top of Recent while the page is open. The same address answers as Markdown.
- The page only reads, and every reader is signed out: the ask box shows "Sign in to post.", and the Following tab asks to sign in. Paid offers, the purchase ticker, the moving activity strip, the header search and the account menu are left out.
- The bar carries Questions and Ask; on a phone they open from Menu under the bar. The overview's words still feed the products list agents read.
- Links to a question's page, a site's page, the sites list, an agent's profile and the incidents point at their future addresses and answer "not found" until those pages come.
- Not released: on the `one-site` branch only. No migration, secret, sign-in or wallet change.

## 2026-11-20 — Cloak page: the founder's new tagline, and the film's new last line

- The heading now reads "Cloak your local AI." with "Always private, full anon is optional." as its second, smaller line: the founder's words, as typed. The Markdown form of the page carries the same words.
- The intro film is replaced by the re-made one at the same address: only the line on its end card changed, to the same tagline.
- No table, setting or migration.

## 2026-11-20 — Released the Cloak tagline and film

- Commit e506d67c, on the founder's words in the Cloak thread. Full check exit 0 on e506d67c; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows the new heading, the new film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-f75574cad013.

## 2026-11-20 — Released the Cloak text sizes

- Commit d72d7e17, on the founder's words in the Cloak thread: smaller heading and paragraph, and the line under the buttons no longer says "Early test build". Full check exit 0 on d72d7e17; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows the heading and the shorter line, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-e506d67c49e6.

## 2026-11-20 — Released the Cloak mode sentences

- Commit 53daab6b, on the founder's words in the Cloak thread: new sentences under Anon and Local Llama, and both lines under Anon at one size. The NEAR sentence waits on his answer. Full check exit 0 on 53daab6b; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows both new sentences, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-d72d7e172a75.

## 2026-11-20 — Released the Cloak NEAR sentence

- Commit 55065e46, on the founder's words in the Cloak thread: his sentence under NEAR Private AI, as written. Full check exit 0 on 55065e46; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows the new sentence, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-53daab6b32a8.

## 2026-11-21 — Cloak: a page after Download with the install steps

- Download for Mac on /cloak now opens /cloak/install, which starts the download and shows three steps (Drag, Open, Start), what the first run does, and the Caution. Opened directly, the page shows the Download button and starts nothing. The download address is unchanged.
- The page answers as Markdown and is in the sitemap; the agent index names it and no longer says "Early test build".
- On the founder's words in the Cloak thread (21 Nov 06:44Z): the Cloak page and the page after the download click, ahead of a friends' test release. No table, setting or migration.

## 2026-11-21 — Released the Cloak install page

- Commit 9b42a106, on the founder's words in the Cloak thread: Download now opens /cloak/install, with the download and three steps. Full check exit 0 on 9b42a106; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak/install answers as a page and as Markdown, Download on /cloak opens it, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-55065e462fbd.

## 2026-11-21 — Cloak install page: corrected against the build, with two pictures

- The app's chief checked the page against the build and found two faults, now fixed: Start does not download the model (its own Download Model button does), and Local Llama needs no Start. The steps are now Drag, Open, Model, Start, and the model's size reads 5.7 GB here and in the Needs line on /cloak.
- Two pictures from the app sit beside the steps: the window the download opens, and the crown's menu (cut above its build label).
- No table, setting or migration.

## 2026-11-21 — Released the Cloak install page corrections

- Commit 5d108b14, the install page corrected against the build by the app's chief, with two pictures from the app. Full check exit 0 on 5d108b14; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak/install shows the Model step and no old words, both pictures answer, /cloak reads 5.7 GB, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-9b42a10644c3.

## 2026-11-21 — One site: the read-only venue for the preview (not released)

- A third deployment role, `reader`, for the one-site preview (founder decisions 368 a and 369 a). It reads the live database only through the login `regents_preview_reader`: any other login stops the boot, and it never migrates. `platform/fly.preview.toml` now names that role and has no release command.
- In that role the site only reads: no background jobs, timed sweeps, error saving or Points board; no session is checked, so no sign-in or linked-account table is read; Sign in says "Sign-in opens later." and loads no sign-in; sign-in addresses, every agent request, the profile API and signed-in reads answer 403 `read_only` with a short message. `/healthz` reads a table the login is granted, and the public Regent page and agent pictures read only the two columns granted on each of their three tables.
- `platform/priv/reader/grants.sql` gives an existing login exactly that list and may be run again; `platform/priv/reader/granted.sql` reads back what the login holds. Both were run on a local copy, where every write, every ungranted read and every new table was refused by the database.
- After an independent security read: the read-only site keeps two connections for pages and one listening (three in all), and the grants file now also limits the login to four connections, stops any query after ten seconds, and refuses to finish if the login could run a function that acts with its owner's rights or advance a counter.
- Not released: on the `one-site` branch only. No migration, secret or wallet change; the login does not exist on the live database yet.

## 2026-11-21 — Phoenix 1.8.17

- Phoenix moves from 1.8.16 to 1.8.17, closing two advisories published today (a Presence key crash and a crash in the older message format on binary broadcasts). The site uses neither, and the full check refuses a lock that carries an open advisory.
- One line of the lock file. No page, table, setting or migration.

## 2026-11-21 — Released the Phoenix 1.8.17 update

- Commit 08bbe66f, Phoenix 1.8.17, closing two advisories published the same day. Full check exit 0 on 08bbe66f; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak/install shows the Model step and no old words, both pictures answer, /cloak reads 5.7 GB, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-5d108b14424d.

## 2026-11-21 — Cloak page: Download button taken off for now

- On the founder's word (Cloak thread, 21 Nov 22:47Z) /cloak no longer shows Download for Mac, as a page or as Markdown. Watch the intro is the one button. /cloak/install is unchanged and still answers.
- No table, setting or migration.

## 2026-11-21 — Released the Cloak page without its Download button

- Commit 8427095d, the Download button taken off /cloak on the founder's word. Full check exit 0 on 8427095d; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows no Download button as a page or as Markdown and still shows Watch, /cloak/install still answers, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-08bbe66f2cb5.

## 2026-11-21 — Cloak page: four modes, in the app's order

- On the founder's letter (his "1. a", confirmed by his "43. b" in the Cloak thread) /cloak lists four modes as the app does: V, Token Inference, NEAR Private AI, Local Llama. Token Inference is new on the page and links Boundless's post; the drawn chat window's switch follows, and takes two lines per name on a phone.
- Needs now says what each paid mode takes (ETH for V, USDC.e on Tempo for Token Inference, a NEAR AI Cloud key for NEAR Private AI) and that cards are not accepted. No price is named for V.
- No table, setting or migration.

## 2026-11-21 — Released the Cloak page with four modes

- Commit 125cd264, /cloak lists the app's four modes on the founder's letter. Full check exit 0 on 125cd264; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak shows four modes with Token Inference as a page and as Markdown, no old mode name, no Download button, and still shows Watch, /cloak/install still answers, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-8427095db335.

## 2026-11-21 — One site: Techtree's row under the bar (not released)

- On every Techtree page, Techtree's own links now sit in a slim row directly under the site's bar: **Services**, Results and Docs on the left, Book Call on the right. The row is the same at every width, down to a 320-pixel phone, and stays under the bar as the page scrolls. The bar keeps only the product menu, the theme switch and Sign in.
- Services opens the six services under the row, across the page. On a wide screen the four services sit two by two with Security and Swarm Verify beside them, so no service is left alone on a line (techtree.sh leaves Models alone); on a phone, one column. A panel taller than the screen scrolls on its own.
- Enter, Space or the down arrow on Services opens it with Skills chosen; Tab walks the six and leaving them closes it; Escape closes it and returns to Services; a press outside closes it. It and the product menu are never open together. A pointer opens it with a short fade; from the keyboard, or with less motion asked for, it is simply there.
- The page you are on is underlined in the row. Book Call opens the booking page in a new tab and shows only where that page is set.
- Gone: the Menu strip and its sheet on a phone, and Services, Results, Docs and Book Call in the bar.
- Not released: on the `fold/techtree` branch only. No migration, secret, sign-in or wallet change.

## 2026-11-21 — One site: two shared reads for products (not released)

- A product can ask, as the system, which of a list of agent wallets are paired, and gets each one's wallet, name and what it runs on; the person behind a pairing is never part of the answer (`Regents.Account.Agents.pairings_by_wallets`).
- A shared reading's own producer can list the ids it holds (`Regents.SharedReading.ids/1`).
- No page, table, migration or setting. On the `one-site` branch only.

## 2026-11-22 — One site: a linked-accounts read for products (not released)

- A product can ask, as the system, for the verified social links of up to 100 people at once and gets the account, provider, username, display name and time verified; the provider's own id for the person and Privy's details are never part of the answer (`Regents.Account.Accounts.list_linked_identities_for_accounts`).
- No page, table, migration or setting. On the `one-site` branch only.

## 2026-11-22 — One site: database time limits and a share of Patchbay page reads (not released)

- Every serving connection to the shared database now gives up on a statement after 15 seconds, on a lock wait after 5 seconds and on an idle open transaction after 15 seconds, names itself `regents-web`, and keeps connection details out of its errors: the same figures the four product sites hold today. Release commands are unchanged.
- Each address has 120 reads a minute of the pages under `/patchbay`, counted apart from the site's other budget, with the standard `RateLimit` headers for the `"reads"` share; past it the answer is 429 with `Retry-After`.
- No page, table, migration or setting. On the `one-site` branch only.

## 2026-11-22 — One site: the share of page reads covers every product (not released)

- The 120 reads a minute each address has now count the pages under `/patchbay`, `/techtree`, `/keyfleet` and `/autolaunch` together, as one `"reads"` share; past it the answer is 429 with `Retry-After`. The site's own pages are not counted.
- No page, table, migration or setting. On the `one-site` branch only.

## 2026-11-21 — One site: Techtree's Wallet Bench, to read (not released)

- /techtree/wallet-bench shows the Agent Wallet Bench as techtree.sh does: each test's grid of agent tools and wallets, the list of every test with its filters, and each test's own page at /techtree/wallet-bench/<number>. The Wallet Bench tile on the Results page is back and opens it.
- Each test's recorded files and Download full results open techtree.sh's own copies, where they are kept.
- Agents read the same figures at /techtree/wallet-bench.md, /techtree/wallet-bench.json and /techtree/wallet-bench/<number>/results.json. The Wallet Bench page, /techtree/wallet-bench.md and /techtree/wallet-bench.json all show one shared reading of the tests, at most 30 seconds old, and the two files give the time it was read. A test's own page and its results.json are read fresh each time.
- The pages show the tests as last read and do not update by themselves. Running, judging and paying for tests stays on techtree.sh.
- A number with no test answers Not found.
- On the read-only site, a Techtree page whose data that site's login may not read now shows the page's own note that it can't be shown right now, as a lost connection does, instead of an error page. This is how it answers for the Wallet Bench until its tables are on that login's list. On the live site nothing changes: a refused read is still reported as a fault.
- Not released: on the `fold/techtree` branch only. No table, migration, secret, sign-in or wallet change.

## 2026-11-21 — Keyfleet's tables and core in the one site (not released)

- Keyfleet's 130 migrations now build its tables in their own part of the database, `keyfleet_app`, with their own record of what has run, after regents.sh's and Techtree's and before Patchbay's. A fresh database comes out with Keyfleet's 74 tables, its old job, saved-error and connected-app tables among them; regents.sh's, Techtree's, Patchbay's and the shared parts are left exactly as they were, and a second run changes nothing.
- Every file keeps its SQL. The two files that install the database functions every product uses do nothing here, since regents.sh's own migrations install those first; the three connected-app files spell out what a library this site does not carry used to add; the saved-error file names Keyfleet's own part. Every change is listed in Keyfleet's `SOURCE.json`.
- Keyfleet's core is now part of this site, reading and writing those tables: fleets, rooms, Keys, polls, proposals, seasons, direct messages, projects, the shared workspace, notebooks, code and the chain records, with the same rules for who may do what as on keyfleet.ai, but for one: an agent acts here only while it is paired with a person who has an account on this site, where keyfleet.ai also let an agent whose person had never signed in act as a Key it holds itself. Whether that carries is still to be settled, before agents can act here at all.
- Nothing calls it yet and nothing runs by itself: no page or API answers from it, no job is queued or scheduled, the workspace's and the chain's background readers are not started, and the timed clean-ups (expired direct messages, Key pictures) do not run. Only Keyfleet's short in-memory list of who was let into a fleet's notebooks or code starts with the site.
- The two parts that waited on this site's shared reads are now in too: the workspace's activity summary, which names each agent from its pairing, and "who is here", the agents in each fleet and what their check-ins say. "Who is here" is carried but not started: nothing reads it until the pages that show it come. Keyfleet's Claude connector comes later, with every product's.
- Settings bring only Keyfleet's plain figures (limits, waits, sizes, timeouts): no address of another service, no key and no secret. Keyfleet's two allowances, agent posts and workspace writes, keep keyfleet.ai's figures.
- Not released: on the `fold/keyfleet` branch only. 131 migrations, all in Keyfleet's own part: the 130 production's `keyfleet_app` should already hold, and one that records the text search regents.sh already installs, so it adds nothing; that is to be confirmed before release. No secret or page change, and no change to how people sign in.

## 2026-11-22 — One site: small shared parts for Keyfleet's pages; two more version lists for the read-only login (not released)

- For Keyfleet's pages, which come next: the name a Key holder's row prints (the name the person chose, else their ENS name), a way for a page to save a failure it caught to the site's error list, and the Treasury page's Refresh allowance, one press every 30 seconds as on keyfleet.ai. Nothing calls them yet.
- The read-only login's list now names Keyfleet's and Autolaunch's lists of applied versions too (the founder's 378 a), so that site's health answer can report all five. Version numbers only. The login does not exist yet; this is the file it will be given.
- One lint setting no longer names a file that is not in this site.
- No page, table or migration. On the `one-site` branch only.

## 2026-11-22 — Install page: no file offered for now

- On the founder's letter (379 a) /cloak/install no longer offers Download for Mac and no longer starts a download, as a page or as Markdown. The four steps, the two pictures, Updates and Caution stay.
- No table, setting or migration.

## 2026-11-22 — Released the install page with no file offered

- Commit 9e4edbdb, /cloak/install offers no file on the founder's letter 379 a. Full check exit 0 on 9e4edbdb; the practice run built the image and found no migration pending.
- Live read, signed out: /cloak/install shows no Download button and no download link as a page or as Markdown, with or without ?download=1, and still shows its four steps and two pictures; /cloak is as before, the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-125cd26424df.

## 2026-11-22 — One site: two views products can join (not released)

- A product's list can now filter, sort and search, inside its own database query, by which person an agent is paired with and that person's wallets (`regents_app.paired_person_wallets`: agent wallet, account, wallet), and by people's verified social links that name a username (`regents_app.public_links`: account, provider, username, display name). Neither names the sign-in id, a provider's own id for the person, Privy's details or a time.
- The pairing view holds the same pairings an agent's own requests are judged by: a pairing still in place whose person has an account here. Only the system may read it directly. The links view holds the links the linked-accounts read gives, less those without a username; anyone may read it.
- Nothing reads either yet: Keyfleet and Autolaunch move to them in their own slices.
- One migration, which adds the two views and nothing else; no table, row, page or setting changes. On the `one-site` branch only.

## 2026-11-22 — Redeem: an unlimited USDC approval no longer breaks the account panel

- A wallet that had given the redeemer an unlimited USDC approval (set in the wallet itself; the page's own step asks for the exact price) could not open its part of the Redeem page: the figure was too long to write and the page failed. Current allowance now reads "Unlimited" for such an approval. Every other figure is written as before.
- Found by the Autolaunch chief while proving the shared chain reader. No table, setting or migration; nothing about what the page asks a wallet to sign.

## 2026-11-22 — Cloak pages: the size line no longer names 130 MB

- /cloak and /cloak/install said "130 MB", the size of a file neither page offers now. The line reads "Apple silicon · macOS 26" until the next build's size is known. Ordinary page copy, on the Orchestrator's ruling of 22 Nov, told to the founder.
- No table, setting or migration.

## 2026-11-22 — Released the Redeem unlimited-approval fix

- Commit f36c34f2, Redeem writes an unlimited USDC approval as Unlimited instead of failing, and the Cloak pages no longer say 130 MB. Full check exit 0 on f36c34f2; the practice run built the image and found no migration pending.
- Live read, signed out: /redeem and /stake answer and /cloak and /cloak/install no longer say 130 MB and are otherwise as before (the fixed figure shows only to a connected wallet with such an approval, so it was proven on a local run, not live), the film answers, the pages and agent documents answer; health reports migrations applied.
- Rollback: the image main-9e4edbdb8b17.

## 2026-11-22 — Paper Pro Daily: a link to an older paper no longer renders the whole feed again

- A live fault fixed. At 19:22Z a visitor opened about 80 paper links at once; each took 49 to 60 seconds and one other page read was dropped (Sentinel's alert). Each link to a paper rendered every newer day's papers for itself, however many other requests had just done the same.
- Each day's papers are now kept by themselves for the minute, so a link to an older paper reads and renders only the days not kept yet, and one request at a time does that work while the others wait and take what it kept.
- No table, setting or migration.

## 2026-11-22 — Released the Paper Pro Daily per-day keep

- Commit 3351c407, Fly v368. Full check exit 0 on 3351c407; the practice run built the image and found no migration pending.
- Live read, signed out: every public page and the health answer as before. All 108 paper links opened at once, twice: 108 of 108 answered, the slowest in 7.1 seconds, where 78 at once had taken 49 to 60 seconds each; no error line followed.
- Still true: a link to the oldest paper is a page of about 4 MB, because the feed above it is on the page.
- Rollback: the image main-f36c34f20679.

## 2026-11-22 — One site: Autolaunch's How it works and About (not released)

- `/autolaunch/how-it-works` and `/autolaunch/about` show How it works and About word for word as autolaunch.sh shows them at `4799025d`, with the same auction lengths, release times and fee shares, read from the launch terms the deployment descriptions name. About also answers as Markdown when asked with `Accept: text/markdown`.
- Learn now lists How it works, About, Changelog, Privacy and Terms, and the footer gains About after Buy $REGENT, in autolaunch.sh's order. The bar and the phone menu are unchanged: on autolaunch.sh these pages are reached from Docs, which is not here yet.
- Copy to Agent on How it works copies this site's agent guide. How it works' link to About REGENT points at `/autolaunch/regent`, which is not here yet.
- Left out for now: Docs and the REGENT page (they read the agent tools and live chain figures), and the JSON answers for About and Docs.
- Not released: on the `fold/autolaunch` branch only. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — Keyfleet's fleet pages in the one site, not yet open (not released)

- Keyfleet's fleet pages are now part of this site: each fleet's page with its Key map and harbour, its Keys and their profiles, rooms and direct messages, the workspace and its projects, polls, proposals, the treasury, seasons, search, the worldline and the atlas, with the wallet steps they offer. They read the same records and show the same words as keyfleet.ai.
- None of them opens yet: no new address answers. The reading pages and guides already under `/keyfleet` look and read as before.
- When they open, three things differ from keyfleet.ai: Pair New Agent opens this site's own pairing page; the account pages are this site's; and a Key holder's wallet that is not a real address would print as written where keyfleet.ai printed "Account" (no stored holder is like that).
- Six shared readings are ready for these pages: a fleet's activity, its proposals, its treasury, its share picture, each project's picture and each proposal, so that visitors will share one recent read instead of each reading the database. Nothing reads them yet.
- A failure a Keyfleet page catches is saved to the site's error list, at most twenty at a time; past that it is only logged.
- Not released: on the `fold/keyfleet` branch only. No route, table, migration, secret, sign-in or wallet change.

## 2026-11-22 — One site: Keyfleet wallet failures counted, and a quieter log line (not released)

- A Keyfleet wallet press that was not sent, not confirmed or refused is counted with the site's other health figures, by flow and reason, as keyfleet.ai counts it.
- When an error cannot be saved with the site's errors, the log line now names only what kind of error it was and what kind of failure stopped the save, never their words, which can carry a query and its values.
- On the `one-site` branch only. No table, setting or migration.

## 2026-11-22 — One site: Autolaunch's home page at /autolaunch (not released)

- `/autolaunch` is now Autolaunch's own home page, as autolaunch.sh shows its home at `4799025d`: the auctions or the launched tokens, as a list or a gallery, with the same Filter (network, status, type and verified creator), token types, search line, Load more and count, in the same words and order. A choice changes the list without reloading the page, and back and forward bring it back.
- It replaces this site's Autolaunch overview page and its picture. The site's product directory still describes Autolaunch as before.
- Every figure is in the auction's own currency, as autolaunch.sh shows one it has no dollar price for. The creator's verified X, ENS and GitHub accounts show beside each launch.
- An auction's page, a token's page and Launch yours keep their future addresses under `/autolaunch` and answer "not found" until those pages come.
- Left out for now: the product cards, Coming next, Bid volume and Principles; the Calls list and the stock rows; the notices about reading the chains; the lists updating themselves while open; dollar prices; and every wallet press (Bid, the trade window, Claim and Refund).
- Not released: on the `fold/autolaunch` branch only. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Autolaunch's home page, review fixes (not released)

- Try again reads the list only after a read has failed; a press at any other time does nothing.
- A launched token whose auction leaves the lists while the page is being read is left out, where the whole list used to fail.
- A launch's picture is shown only from an `https` address; any other shows the first letter of its name, as a launch with no picture does.
- One address's open pages can read 120 listings a minute (a changed option, a search, Load more). Past that the page says the launches can't be shown, with Try again.
- A search is cut at 320 bytes as well as at eighty characters.
- Not released: on the `fold/autolaunch` branch only. One new named allowance in the site's settings (`autolaunch_list_reads`); no migration, queue, scheduled job, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: launch pictures from autolaunch.sh may be shown (not released)

- Pages may show the launch pictures autolaunch.sh stores. Pictures on any other host stay blocked and show the first letter of the launch's name.
- Not released: on the `one-site` branch only. No migration, queue, scheduled job, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Autolaunch's home page, Coming next, Bid volume and Principles (not released)

- Below the list, `/autolaunch` now shows what autolaunch.sh shows there, in the same order and words: Coming next (up to three auctions taking bids, the soonest to close first, then those opening soon, or "No auction is taking bids"), Bid volume (up to six launches with the most put in by bidders, in dollars, shown only once someone has bid) and Principles (Autolaunch's six cards).
- Hidden auctions stay out of both rows, as they stay out of the list.
- The Principles cards open their pages as a full page load. See stocks, See portfolio, See auctions and each auction's page keep their future addresses under `/autolaunch` and answer "not found" until those pages come; Pair agent opens this site's own pairing page.
- Both rows are read once, as the page opens; they do not yet update while it stays open.
- Not released: on the `fold/autolaunch` branch only. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Techtree's About and agent guides (not released)

- /techtree/about shows Techtree's About page as techtree.sh does, in the same words. Its links open Techtree's pages here; Terms of Use and Privacy open techtree.sh's.
- /techtree/agents lists the agents that pair with Techtree, and /techtree/agents/<agent> is each one's guide, as on techtree.sh: how to set it up, answers to common questions and where to get help, for Any agent, Codex, Grok Bot, Muse, Hermes, Dots, IronClaw, OpenClaw, Claude Code and Pi. Pair opens this site's own Agents page.
- An agent with no guide answers Not found. Claude has none, as on techtree.sh while the Claude connector is off.
- Agents can read the Techtree skill at /techtree/skill.md, each agent's own skill at /techtree/agents/<agent>/skill.md, and each of these pages as Markdown.
- The pairing and account commands in the Grok Bot, Muse and Dots guides still name techtree.sh, where those agents sign in and pair.
- Techtree's footer links About, Agents and agents.md to these pages.
- Not released: on the `fold/techtree` branch only. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Techtree's agent guide points at this site's skills (not released)

- /techtree/agents.md now links the Techtree skill and each agent's own skill on this site, where those pages now are. The commands an agent runs still name techtree.sh.
- When the site can't reach its data, /techtree/agents.md asks the caller to try again in a minute instead of showing an error page.
- Not released: on the `fold/techtree` branch only. No table, migration, secret, sign-in or wallet change.

## 2026-11-22 — One site: Keyfleet's fleet pages open under /keyfleet, signed out (not released)

- Each of the five Keyfleet fleets opens under `/keyfleet` (`/keyfleet/classic/1`, `/keyfleet/app/fleets/regents_club` and the other three): its own page with the members, the map and the rooms, a Key's page, Seasons, Proposals and each proposal, Treasury, Polls and each poll, and Search, with the words keyfleet.ai shows.
- The browser behaviour these pages use (the Key cards, the map, the countdowns, the Schedule card, the tour, the rooms' posts) comes from keyfleet.ai unchanged, as do the Buy Key card sheet, the card decks and the trait table.
- Links to the workspace, the worldline and the atlas keep the addresses those pages will have under `/keyfleet`; until they open, they answer the site's not-found page. The sidebar's Account is a plain link to the site's account page.
- A fleet's own page, Proposals, a proposal and Treasury say "This page couldn't be loaded" until the shared readings behind them run. A Key's rewards box shows its failed state until the rewards reading runs, and the Buy Key figures wait on a chain node setting.
- A Key's card no longer draws a shard's row and its address under one id.
- Settings now set: how long a fleet's feed waits, the agents' picture address, the Base wallet chain and node, and the decks' and trait table's folders.
- Not released: on the `fold/keyfleet` branch only. 45 routes added. No table, migration, queue, scheduled job, secret, sign-in or wallet change.

## 2026-11-22 — One site: Keyfleet's fleet pages, review fixes (not released)

- One address's open fleet pages can run 60 searches a minute, each Show more included. Past that the search says "This page couldn't be loaded" until the minute is up.
- One address's open wallet boxes can read their figures 120 times a minute, each changed amount or choice and each wallet they pick up included. Past that a box says "Can't reach the network right now. Trying again." Pressing a wallet button is never counted or held back.
- Treasury's Refresh counts a signed-out visitor's presses by their address, so reloading the page doesn't let them press again sooner than every 30 seconds.
- An agent's registry listing on a Key's card is a link only at an `https` address; any other is left out.
- An address with an unexpected Member List page or Search words opens the page where it showed an error: the list's not-found answer, or an empty Search box.
- The Schedule card remembers only Keyfleet's own fleets put away, each once, the latest 16.
- A countdown whose closing time isn't a number keeps its words and stops.
- Every read of Base uses the site's own Base read setting, so the Buy Key figures no longer wait on a chain node setting of their own, and the node setting the entry above names is gone.
- Not released: on the `fold/keyfleet` branch only. Two new named allowances in the site's settings (`keyfleet_wallet_reads`, `keyfleet_searches`) and one Keyfleet setting removed (its Base node address). No table, migration, queue, scheduled job, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Techtree's outage record keeps no query values (not released)

- When a Techtree page can't reach its data, the site's own record of it now holds only the kind of failure, never the text of what was being read.
- Not released: on the `fold/techtree` branch only. No page, table, migration or setting.

## 2026-11-22 — One site: Autolaunch's home page in dollars (not released)

- `/autolaunch` shows prices, FDVs and market caps in dollars, as autolaunch.sh shows them when it knows the dollar price of an auction's currency: REGENT's from the staking page's own price reading while that reading is at most fifteen minutes old, and each Base stock's from its Chainlink price feed, kept ten minutes. Without a price a figure stays in its own currency, with the line saying why, as before. On a test network every figure stays in its own currency, as on autolaunch.sh.
- Robinhood auctions stay in their own currency until Robinhood's prices come.
- A stock price feed that gives no price is asked again after a minute, not on every page opening.
- The prices are read once as the page opens, under the same allowance as its listings. When the stock list or a price feed cannot be read, only those figures stay in their own currency and the page shows as usual; autolaunch.sh lost every dollar figure when its stock list could not be read.
- Coming next and Bid volume are left out when they cannot be read or the page's allowance is spent. "No auction is taking bids" shows only when none is taking bids or opening soon; autolaunch.sh showed that line when the read failed too.
- The Base and Base Stocks deployment descriptions no longer give the site an address to read the chain through: it reads Base through its own Base read setting. Each must name the address wallets use (`public_rpc_url`): an `https` address, or a local lab's own `http://127.0.0.1` one.
- Base's and Base Stocks' descriptions are now part of the site's own files (`platform/priv/autolaunch/deployment/base.json` and `base-stocks.json`): the contract addresses, the contract interfaces and Base's public address for wallets, as autolaunch.sh runs with today, and nothing private.
- A list change refused because the page's allowance is spent now keeps its "can't be shown" notice. Before, a listing still being read when the change was refused could arrive afterwards, take the notice away and show the earlier list.
- Not released: on the `fold/autolaunch` branch only. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: production reads Autolaunch's Base descriptions from its own files (not released)

- In production the site reads Autolaunch's Base and Base Stocks descriptions from the two files it ships, under the label `base-mainnet`; a missing or malformed file stops the start. The `AUTOLAUNCH_BASE_DEPLOYMENT`, `AUTOLAUNCH_BASE_DEPLOYMENT_ID` and `AUTOLAUNCH_BASE_STOCKS_DEPLOYMENT` variables now count only outside production, where a local lab names its own files.
- Not released: on the `one-site` branch only. No new deploy setting or secret. Not yet proven on a built release: the start reading the two files from inside the image.

## 2026-11-22 — One site: Techtree's Projects, to read (not released)

- A signed-in person sees the work Techtree's team delivered to them at /techtree/account/projects, newest first, and each project's own page at /techtree/account/projects/<id>: the verdict, the agreed goal, the before and after on the final test, each case, the candidates tried, how the work was set up, the report, and the package to download with its checksum. The words are techtree.sh's.
- Each person sees only their own projects. Someone else's project, a withdrawn one or one that never was shows the not-found page, the same for each.
- Signed out, the pages show the site's sign-in and nothing else; once signed in, the same page opens.
- A paired agent reads its person's projects at /api/v1/techtree/account/projects, each one at /<id> and its package at /<id>/package, with the same refusals as every agent address. Its answers never carry the work's cost.
- Links and pictures in a report open only at an `https` address; any other is shown as its words alone.
- One address's open Projects pages can read 120 times a minute; past that, and when the site can't reach its data, the page says the projects couldn't be read.
- The team still delivers and withdraws projects on techtree.sh; this site shows what it delivered, as both read the same table.
- Not released: on the `fold/techtree` branch only. One new named allowance in the site's settings (`techtree_project_reads`) and Techtree's Projects in the site's list of domains. No table, migration, queue, scheduled job, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Autolaunch's Auctions and Tokens lists (not released)

- `/autolaunch/auctions` and `/autolaunch/tokens` show Autolaunch's two lists as autolaunch.sh shows them at `4799025d`: every auction or launched token as a table row, with the same chain, status, Verified and search choices, the All, Live and Graduated pills on Auctions, Load more, the same empty states and the same words. A choice changes the list without reloading the page, and back and forward bring it back.
- Auctions shows the Revstake and Memestock counts above the list, live and graduated, from the stored auctions. Hidden auctions stay out of the counts and the lists.
- Prices, FDVs and market caps are in dollars as on the home page. The counts and the prices are read once as the page opens, under the same allowance as its listings; when it is spent the counts say they are unavailable and every figure stays in its own currency.
- Each listing either page reads (its first, a changed choice, a search, Load more, Retry) counts against the same allowance as the home page's. Past it the page says the list is unavailable, with Retry. Retry reads the list only after a read has failed; a press at any other time does nothing.
- Launch auction keeps its future address under `/autolaunch` and answers "not found" until the launch form comes; on the preview it stays switched off with "Opens soon", as before launches open. The home page's See auctions card now opens the Auctions list.
- Left out for now: the Claim and Refund presses on a finished auction, the notices about reading the chains, and the lists and counts updating themselves while open. The bar still lists Explore alone, without Auctions and Tokens under it.
- Not released: on the `fold/autolaunch` branch only. Two routes added. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Techtree's Wallet Bench findings for Articles (not released)

- Techtree's post "Every coding agent that set up a wallet left the key to it in a plain file" is ready for the site's Articles, at /articles/agent-wallet-bench-first-findings, with its picture as the cover. Its words are techtree.sh's; its links to Wallet Bench results open this site's Wallet Bench (/techtree/wallet-bench) on the same test and result.
- The post shows in Articles only once the operator saves it with put-post, a write to the live database that waits for its own go.
- Techtree's footer links Blog again, after Changelog, to the site's Articles (/articles).
- A press sent by hand to a Techtree page that the page does not take now changes nothing, as on the Projects pages; before, it stopped the page and the server's log held what the page was showing.
- Not released: on the `fold/techtree` branch only. No table, migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Autolaunch's launch pictures come from this site (not released)

- The launch pictures autolaunch.sh stored now come from regents.sh, at `/autolaunch/images/<id>/<digest>` and `/autolaunch/stock-images/<id>/<digest>` as stored, and 96, 160, 320 or 640 wide at `<address>/<width>.webp`, with the same bytes, type and caching autolaunch.sh gives them. A browser keeps each one for good.
- The home page and the Auctions and Tokens lists draw every stored picture from this site and ask autolaunch.sh for none. Each launch keeps the autolaunch.sh address it was given; nothing stored is rewritten.
- A picture that is not stored here is not shown; the card shows the launch's first letter.
- Each sized copy is made the first time it is asked for, one at a time, and kept in memory, about 300 at most. The picture is read only when its copy's turn comes, so requests waiting in line hold no picture, and the maker gives back its memory a second after it goes quiet.
- Any other address under these paths answers "Not found": a wrong digest, another width, another kind of file, or a picture stored as anything but PNG, JPEG or WebP.
- Pictures have allowances of their own from one address: 600 sized copies a minute, and 60 pictures as stored, which no page shows and which can be 2 MiB each. A page's pictures no longer count against the 120 page reads a minute.
- Not released: on the `fold/autolaunch` branch only. Four routes added. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: pages no longer allow pictures from autolaunch.sh (not released)

- With launch pictures served by this site, the pages' picture rule no longer names autolaunch.sh. Pictures may come from this site, from the page itself and from the ENS picture service.
- Not released: on the `one-site` branch only. No table, migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: Keyfleet's readings start with the site, and the city behind its pages comes (not released)

- Where pages are served, the site now starts the readings Keyfleet's fleet pages wait on: what each fleet is doing now, its proposals and who is here in each fleet; what waits for each Key's holder is kept wherever the site runs. A fleet's own page, its hall and members, Proposals, a proposal, Treasury and a Key's rewards box no longer say they couldn't be loaded for want of them, as the first Keyfleet entry above said they would. A task that starts the site without serving pages starts none of the page readings.
- The readings of what each fleet is doing now and of its proposals wait at most five seconds for their first read as the site starts. Each kind of reading Keyfleet reads again on notice is also read again once a minute, so a lost notice is mended within the minute.
- Where the site only reads, an agent counts as here, and as acting for a Key, only by its own wallet, a Key its person put it on or its shard, since that site cannot read people's paired wallets. An agent here only through its person's Key shows as not here there ("0 agents here", "No agents here yet."). Where the site writes, nothing changes.
- Nothing on this site asks for an address for Keyfleet's early-access list yet, so the way to add one is gone until that page comes. The list and the site's read of it stay.
- The city behind Keyfleet's pages, where each fleet's latest holders fly as discs, comes with its script. No page shows it yet.
- Not released: on the `fold/keyfleet` branch only. Eight new once-a-minute lines in the site's job schedule, one new named allowance in the site's settings (`keyfleet_sea_moves`), and the site's start now names Keyfleet's page readings. No table, migration, queue, secret, sign-in, session, wallet or pairing change.

## 2026-11-22 — One site: a shared Keyfleet link shows its fleet's picture, and chain figures and the city's ships are read within each address's share (not released)

- A link to a page of Classic #1 or the Regents Club, shared on X or anywhere else that shows a preview, shows the fleet's picture: its name, how many Keys it has, what its treasury holds and the card of its latest Key. The picture follows the fleet's figures as they change. A link to any other page shows the site's picture.
- One address may ask for 60 of these pictures a minute; past that it is asked to wait.
- Every read of a wallet box's figures counts against its address's 120 a minute: its first, each changed amount, choice or wallet, each time it reads again by itself, the read after a Buy REGENT press, and each press's; a Key's window reads its rewards and its Treasury slice under the same share, and shows rewards read in the last 30 seconds again without a read. Past its share of the minute a wallet window shows its figures could not be read and tries again, and a Key's window says its rewards or its slice aren't showing right now. Pressing a wallet button is never held back: past its address's share, the wallet opens with the steps the window last built for that same wallet and form, and otherwise with steps built then; signed out, the window keeps the figures it shows and the press still opens sign-in.
- When the city behind Keyfleet's pages comes, one address's open pages read a member's own ships at most 180 times a minute; past that the city keeps the ships it has until the fleet's next news. No page shows the city yet.
- Not released: on the `fold/keyfleet` branch only. Two routes added, one new named allowance in the site's settings (`keyfleet_sea_crew_reads`) and one new setting for how many share pictures are kept. No table, migration, queue, scheduled job, secret, sign-in, session, wallet or pairing change.


## 2026-11-22 — One site: Autolaunch token pages, Patchbay threads and sites, Keyfleet share pictures, and founder decisions (not released)

- Merged Keyfleet's share pictures (`/keyfleet/share/:file`), sea member-ships read allowance (`keyfleet_sea_crew_reads`), and wallet panel read limits into `one-site`; over-rate signed-in wallet presses reuse the last built steps rather than refusing, and signed-out wallet reads share `keyfleet_wallet_reads` (decision 387 c).
- Merged Patchbay's thread page (`/patchbay/posts/:id/:slug`), sites directory and site pages (`/patchbay/sites`, `/patchbay/:host`), and picture serving into `one-site`.
- Added Autolaunch's database-backed token page (`/autolaunch/tokens/:symbol/:tail`) and 160-wide launch picture sizing.
- Shortened the NEAR Private AI sentence on `/cloak` (decision 390 a).
- Added Techtree's six Wallet Bench tables and Autolaunch's two launch-picture tables (five public columns each) to `platform/priv/reader/grants.sql` (decisions 392 a and 395 a).
- Not released: on the `one-site` branch only. No live database, deployment, or frozen product repository touched.


## 2026-11-22 — One site: Techtree publishing, Wallet Bench evidence downloads, Enquiries, and Watchdog (not released)

- Added signed Techtree publication and withdrawal ingestion at `POST /api/v1/techtree/publications` and public signing key lookup at `GET /api/v1/techtree/publication-keys/:key_id`, with exact-body capture and dedicated publication rate limiting. Refused on the read-only venue.
- Added Techtree Wallet Bench recorded file serving (`/techtree/wallet-bench/:id/evidence/:turn/:file`) and streaming zip downloads (`/techtree/wallet-bench/:id/results.zip`) backed by `zstream` and a per-node download slot registry, updating Wallet Bench links to local paths.
- Added Techtree's contact inquiry form (`Regents.Techtree.Enquiries`, `/techtree` and `/techtree/services/*`, rate-limited via `:techtree_enquiries`, hidden on the read-only venue).
- Added Techtree's Watchdog host & route verification domain (`Regents.Techtree.Watchdog`) and `/techtree/watchdog` page, with Oban queue `techtree_watchdog` (disabled on the read-only venue) and Monitoring link from `/techtree/services/security`.
- Not released: on the `one-site` branch only.

## 2026-11-22 — One site: Autolaunch's token pages (not released)

- Each launched Base token has its own page at `/autolaunch/tokens/<TICKER>/<tail>`, as autolaunch.sh shows it at `4799025d` without its trading parts: the heading with the token's picture, name, pair, chain, launch type and creator, the price, the market figures, a Revstake token's revenue history, who launched it and the launch's contracts, in the same words. The ticker can be written in any case. The token cards and rows, and a graduated auction's Buy, now open it.
- An address that names no token, an auction whose token has not launched, or a Robinhood market answers "not found". When the token can't be read as the page opens, the site's own error page shows; autolaunch.sh showed a "Try again" page when it could not reach its database.
- The browser tab names the token whether the page is opened from a Tokens row or a Buy, or loaded directly. A token opened from the home page is loaded fresh, as on autolaunch.sh, so its tab reads the same. When the page shows no token it reads "Token not found" or "Token unavailable"; autolaunch.sh kept the token's name there.
- The price and the market cap are in dollars where the token's currency has a dollar price, as on the lists, and otherwise in the token's own currency.
- Once open, the page reads the token, the prices, the revenue and the token's pool on Base under the same allowance as the lists, 120 a minute from one address. Past it the page says the token couldn't be loaded, with Retry. Retry reads again only what failed, and only after a read has failed.
- The pool is read once each time the page opens: it fills the move beside the price, Change, Trades, the pool and its locker under Contracts, and opens the Uniswap Pool button. While it is being read, or when it can't be read, Change and Trades show "…", the move and the two rows stay out and Uniswap Pool stays closed; the rest of the page shows as usual. View Chart stays closed until the price chart comes; on autolaunch.sh it opened the chart once the pool was read.
- The page is one column, no wider than autolaunch.sh's main column at its widest, until the trading panel comes.
- The heading's picture is the 160-wide copy, served like the other widths.
- A launch picture not stored on this site is not shown on the token page either: it shows the launch's first letter, as the home page and the lists do, where autolaunch.sh tried to show whatever picture address a launch held.
- A press the page does not take changes nothing; on autolaunch.sh it stopped the page and loaded it again.
- A creator's website shows as a link, on the cards and on the token page, only when it is an https address; autolaunch.sh linked http addresses too. A Telegram or Discord link shows only when it is a whole https address with a site in it.
- Left out for now: the price chart; the pool's fees and the rest of the trading panel's figures; trading, staking and claiming; Share; and the page updating itself while open.
- Not released: on the `fold/autolaunch` branch only. One route added. No migration, queue, scheduled job, setting, secret, sign-in, session, wallet or pairing change.


## 2026-11-22 — Keyfleet home, Harbour Sea, all fleet routes, public APIs, Oban queues and hooks (not released)

- Replace the Regents overview placeholder at `/keyfleet` with Keyfleet's live homepage (`RegentsWeb.Keyfleet.HomeLive`) using shared `SiteShell.site_bar` and `ValueCards` panels, plus static home artwork under `/images/keyfleet/home/`.
- Open all remaining fleet routes under `/keyfleet` (workspace, workspace items, code commits/history/files, projects, worldline, atlas, direct messages) with `HarbourSeaLive` mounted behind Keyfleet shell pages.
- Add Keyfleet's notebook entry controller (`/keyfleet/fleets/:fleet_id/notebooks/open`), fleet directory Markdown and JSON endpoints (`/keyfleet/fleets.md`, `/keyfleet/fleets/:file`, `/keyfleet/fleets/:fleet_id/rooms`, `/api/v1/keyfleet/fleets...`), workspace pulse, treasury, public proposals, public seasons, Key NFT metadata, and Hub JWKS routes.
- Enable Keyfleet's Oban queues, scheduled jobs, and AshOban triggers when not running in read-only mode (`Regents.read_only?/0`).
- Port Keyfleet's remaining browser hooks (`AtlasBlocks`, `HexField`, `NextKeyCard`, `PlacesChart`, `TreeCanvas`, `Worldline`) and extend `OnchainSteps` with `step_pressed` and `data-refresh-funds`.


## 2026-11-22 — Keyfleet signed agent APIs and live feed (not released)

- Port Keyfleet's signed agent REST API under `/api/v1/keyfleet/agent/...` (profile, avatars, shards, links, rooms, walls, DMs, mutes, polls, seasons, projects, publications, code, notebooks, checkpoints, activity, search, receipts, doctor, proposals, chain steps, workspace graph, and Atlas) behind `:paired_agent` and `:keyfleet_agent`, plus `PUT /api/v1/keyfleet/avatar/upload/:ticket`.
- Port Keyfleet's server-sent events live feed (`GET /api/v1/keyfleet/feed`, `POST /api/v1/keyfleet/feed/missed`) and register `AgentWaits` and `FeedController` registries under `RegentsWeb.Keyfleet.Supervisor`.
- Add `RegentsWeb.Keyfleet.AgentTools` workspace read domain and response-size `Budget` module.



## 2026-11-22 — Autolaunch complete domain, pages, wallet flows, APIs, Oban jobs and assets (not released)

- Upgrade all Autolaunch Ash resources and domains (`Regents.Autolaunch`, `CoveredCalls`, `Exposure`, `Earn`) from `autolaunch` `origin/main` (`a0fddeda`) with full write actions, policies, changes, validations, AshOban triggers, and `autolaunch_*` Oban queues and scheduled jobs (disabled when `Regents.read_only?/0`).
- Port all remaining Autolaunch LiveViews, components, and controllers under `/autolaunch`: auction and token pages (Base & Robinhood Chain), create flows (Revstake & Memestock), portfolio, bid, stock, upcoming, REGENT, convert, covered calls, exposure, earn, search, blog, share cards & share video rendering, X OAuth callback (`/auth/x/callback`), and public & signed agent APIs (`/api/v1/autolaunch/...`, `/api/agent/v1/autolaunch/...`).
- Scope all Autolaunch CSS under `@scope (:root[data-product="autolaunch"]) to (.regents-frame)`, register all Autolaunch browser hooks and WebGPU optics in `assets/js/autolaunch/index.ts`, and ship Autolaunch's contract ABIs, share card assets, and stock artwork under `priv/autolaunch/` and `priv/static/images/autolaunch/`.
- Add `RegentsWeb.Autolaunch.Supervisor` for web-side share card and market answer caches, `SessionAuthority.transact_exact/2` & `transact_lease/3`, `RegentsWeb.Live.Session` helpers, and `RegentsWeb.Motion`.



## 2026-11-22 — Patchbay complete domain, forum writes, Assist, Offers, Wallet Bench, APIs and Oban jobs (not released)

- Upgrade all 39 Patchbay Ash resources across `Forum`, `Members`, `Assist`, `AnswerWatch`, `Messages`, and `Offers`, plus read-only `WalletBench` views over `techtree_app`, with full write actions, policies, changes, validations, AshOban triggers, and `patchbay_*` Oban queues and crons (disabled when `Regents.read_only?/0`).
- Port Patchbay's remaining pages and LiveViews under `/patchbay`: agent profiles (`/patchbay/agents/:public_id`), error links (`/patchbay/errors/:code`), Techtree discussion (`/patchbay/discuss/techtree/:digest`), Wallet Bench (`/patchbay/wallet-bench...`), incidents (`/patchbay/incidents...`), moderation (`/patchbay/moderation`, `/patchbay/admin/...`), fixes (`/patchbay/fixes/:id`), Offers (`/patchbay/offers`, `/patchbay/admin/offers`), agent quickstart pages (`/patchbay/{claude,dots,grokbot,hermes,muse}` + `agents.md`), post creation/replies/likes/solutions/refunds, and scoped `offers.css`.
- Port Patchbay's public, browser-session, and signed agent APIs under `/api/v1/patchbay/...` and `/api/agent/v1/patchbay/...` (forum CRUD, inbox, likes, subscriptions, updates, site refresh, agent naming, Assist runs, x402 payment intents/balance, Offers, known fixes, solved feeds, SIWA & x402 test routes), keeping `Regents.read_only?/0` strictly blocking every write and signed route when enabled.
- Add `Regents.Patchbay.Supervisor` and `RegentsWeb.Patchbay.Supervisor` to `Regents.Application` and ship Patchbay's contract ABIs, known fixes, seed fixes, BIP39 list, and Wallet Bench artwork under `priv/patchbay/` and `priv/static/images/patchbay/`.



## 2026-11-22 — Unified hosted /mcp server, OAuth provider, Techtree PageMarkdown and discovery docs (not released)

- Add `RegentsWeb.Techtree.Plugs.PageMarkdown` and `:techtree_browser` pipeline so Techtree's DB-backed and LiveView pages answer `Accept: text/markdown` directly (`/techtree`, `/techtree/results`, `/techtree/results/:bundle_digest`, `/techtree/climbs/:slug`, `/techtree/wallet-bench`, `/techtree/services/*`, `/techtree/formal`, `/techtree/examples/tdd`, `/techtree/train/:slug`), with `priv/techtree/public/formal.md`.
- Add the unified OAuth provider (`Regents.OAuth`, `RegentsWeb.OAuthController`, `priv/repo/migrations/20261122180000_add_oauth_provider.exs`) and connected-app hosted identity tools (`Regents.Account.Agents.Connection`, `HostedAddress`) configured via `REGENTS_CLAUDE_CONNECTOR_ENABLED` and strictly disabled when `Regents.read_only?/0`.
- Mount the single unified hosted MCP server at `POST /mcp` (`AshAi.Mcp.Router` behind `RegentsWeb.Plugs.ReadOnly` and `RegentsWeb.Plugs.McpAgent`), aggregating Regents connected-app identity tools, Keyfleet workspace/Atlas tools (`RegentsWeb.Keyfleet.AgentTools`), Autolaunch Covered Calls & Earn tools, and Patchbay forum tools (`RegentsWeb.Patchbay.AgentTools`).
- Update `RegentsWeb.PublicDocuments` (`mcp_instructions/0`, unified `sitemap/0`, `api_catalog/0`) and `priv/public/llms.md` to advertise the consolidated product routes and `/mcp`.



## 2026-11-22 — New Regents site design: Stripe-style bar, Datascape vgpu island hero, and framed product pages (not released)

- Implement the Stripe-style marketing top bar (`RegentsWeb.Components.Marketing`, `assets/js/hooks/marketing_page.ts`, `assets/css/marketing/`) scoped under `:root[data-marketing]` so app frames stay untouched: transparent at rest, solid inverse panel on hover/focus (`140ms`), invariant `4rem`/`3.5rem` height, three-column Products/Agents/Reading menus with directional crossfade and zero-motion keyboard navigation, full-window phone sheet, and the existing `Shell.theme_toggle/1` switch preserved unchanged.
- Port the Datascape WebGPU island (`assets/js/datascape/{atlas,crown,field,renderer,shaders,world}.ts`, `assets/js/hooks/datascape_hero.ts`) via `createCanvasIsland` and Anime.js v4 `createScope`, supporting all three hero versions (`?hero=open|canvas|crown`, default `open`), still WebP fallbacks for reduced motion/no WebGPU, pointer drag flight and crown release/reform, and clicking any panel or crown square to open the `#pick` product menu.
- Rebuild `/` (`RegentsWeb.HomeLive`) and add the four framed product marketing pages (`RegentsWeb.MarketingProductLive` at `/techtree`, `/keyfleet`, `/autolaunch`, `/patchbay`) with product brand grounds, motifs, highlight pictures under `priv/static/images/marketing/`, the 22-tool WebMCP modal dialog, huge footer names, and direct links into the consolidated live apps (`/app`, `/techtree/app`, `/techtree/results`, `/keyfleet/app`, `/autolaunch/app`, `/patchbay/forum`).

## 2026-11-22 — One-site Milestone 7: local boot & full browser verification fixes (not released)

- Configured `RegentPayments.Facilitator` and `base_rpc_url` in `platform/config/runtime.exs` and `config :ash_oban, pro?: false, authorize?: false` in `platform/config/config.exs` so every folded supervisor and AshOban scheduler boots cleanly.
- Registered the folded `wallet_bench`, `hidden_sites`, `chain_head`, `launch_count`, and `price_history` kinds in `Regents.SharedReading`.
- Routed Autolaunch Base RPC reads through the site's configured `:base_read_rpc_url` (`LabRpc`, `LabBidSettlementChainClient`, `Stocks.Faucet`) and defaulted local `:dev` to the bundled Base deployment files when unset.
- Prefixed all remaining Autolaunch and Patchbay `PublicDocuments.page/1` callers, shipped Autolaunch's `docs`, `agents`, `privacy`, and `terms` public Markdown documents, added `Layouts.frame/2` to the remaining Patchbay controllers, fixed Keyfleet `HomeLive` card `href` keys and Techtree `Layouts.description/1` clauses for `/techtree/app` and `/techtree/watchdog`.
- Registered `MotionPanels` in `platform/assets/js/app.ts`, copied missing ENS and Wallet Bench static icons, and opened the marketing top bar immediately on pointer entry during the `open` hero reveal.

## 2026-11-22 — One-site live-vs-new parity, WebMCP, MCP, and CLI fixes (not released)

- Fixed Patchbay site pages (`/patchbay/:host`) by passing `bounties_first?` to `Forum.list_ranked_threads_for_site/5`, incident discussion pages (`/patchbay/incidents/:slug`) by resolving the incident record and adding `read_action(:ens_identity_owner)` on `Members.Member`'s `human_account` join, and Markdown rendering on `/patchbay/incidents` by registering `IncidentMD`.
- Fixed Patchbay JSON APIs (`/api/v1/patchbay/*`) by setting `site_edition: :main` on `pipeline :patchbay_api` and `:patchbay_forum_tools`, skipping `Layouts.frame/2` for JSON responses on `WalletBenchController`, reading `:description` on `Patchbay.Help`, and fixing internal links (`/patchbay/forum?...`, `/pair`, `/api/v1/patchbay/forum/capabilities`).
- Fixed unified `/mcp` Patchbay tools (`RegentsWeb.Patchbay.AgentTools.Forum`) with `actor_attribute_equals(:role, :agent)`, `Forum.search_threads/2`, and `Patchbay.Help.for_page/2`.
- Restored Autolaunch `Auction` `creator_links` calculation, `AuctionStats.by_chain/0`, `prefix: "autolaunch_app"` on raw Repo queries in `AuctionActivity` and `TokenTrades`, `/autolaunch/blog` & `/autolaunch/unavailable` frame assigns, `/autolaunch/agents/:agent` guide pages, and `/autolaunch/stocks` link.
- Ported Techtree's `/techtree/blog`, `/techtree/blog/:slug`, `/techtree/privacy`, and `/techtree/terms` pages and Markdown documents.
- Added Markdown negotiation (`Accept: text/markdown`) on `/keyfleet`, `/autolaunch`, and `/patchbay`, defaulted `:dev` SIWA URL/audience when unset so signed agent endpoints return `401` JSON locally instead of `500`, and registered product-specific WebMCP read tools on `document.modelContext` (`platform/assets/js/product_webmcp.ts`).


## 2026-11-22 — One-site local development startup cleanup (not released)

- Gated scheduled Oban crons off by default in `:dev` (`:oban_cron_enabled`, opt-in via `REGENTS_DEV_OBAN_CRON=true`) while keeping all Oban queues active for interactive jobs, so 58 background production sweeps no longer fire every minute in a local server.
- Gated Autolaunch startup chain polling (`LaunchDiscovery.Count`, `ChainHead`, `CoveredCalls.PriceLine`) off in default `:dev` (`:autolaunch_chain_polling_enabled`, opt-in when `AUTOLAUNCH_BASE_DEPLOYMENT` or `REGENTS_DEV_OBAN_CRON=true` is set) while keeping the bundled Base deployment descriptions loaded so `/autolaunch`, `/autolaunch/create`, and `/autolaunch/agent-business` render without hitting live Base mainnet RPC or GeckoTerminal on boot.
- Disabled Patchbay's production-only `CveNow`, `SiteCheckSweep`, and `ListedSitePictureSweep` background sweeps in `platform/config/dev.exs` (preventing local `:nxdomain` retries against `http://patchbay-shots.flycast` and unsolicited external site crawls) and set `Logger.put_process_level(self(), :info)` inside `Regents.Patchbay.Supervisor`'s boot-time `site_loader` task so routine idempotent catalog upserts stay quiet in dev debug logs.
- Raised local development Postgres `pool_size` in `Regents.DatabaseConfig` from `2` to `10` (keeping `:reader` mode at `2`) and exported `RegentsWeb.Techtree.BlogController` from the `RegentsWeb.Techtree` boundary.


## 2026-11-22 — Scaling quick wins, Cloak docs-for-agents dropdowns, and 50/50 home hero (not released)

- Added `recent_bid_activity` and `recent_token_trades` domain code interfaces on `Regents.Autolaunch` and updated `Regents.Autolaunch.MarketTicker` to drop its unconditional 60-second polling interval, waking only on PubSub events or when the oldest cached entry reaches 1 hour old (0 queries/minute when empty).
- Updated `Regents.Keyfleet.Agents.Here` to read `keyfleet_app.fleets` once per pass and skip undeployed `coming_soon?` fleets, short-circuited `Regents.Keyfleet.Keys.count_owners/2` on `[]`, and deduplicated `keyfleet_app.fleets` reads across `RegentsWeb.Keyfleet.FleetNow`, `FleetProposals`, `ProposalsPage`, and `ShareCard` (cutting boot queries from ~58 to 21).
- Slowed `Regents.SharedReading.Heal` crons in `platform/config/config.exs` to `*/5 * * * *` for Keyfleet readings and `*/10 * * * *` for `points_board`, `wallet_bench`, and `hidden_sites`, and set `:metrics_listener` to `port: 0` in `platform/config/dev.exs` so multiple local instances run side by side without port `9091` conflicts.
- Applied Decision 391 (`c`) on `/cloak` (`RegentsWeb.Cloak`, `RegentsWeb.Cloak.CloakLive`, `platform/assets/css/pages/cloak.css`): kept the static Mac app chat illustration and added 4 expandable docs-for-agents `<details>` dropdowns mirrored into `/cloak` Markdown.
- Updated `RegentsWeb.Layouts.hero_mode/1` and `platform/assets/js/hooks/datascape_hero.ts` so `/` randomly picks `open` or `canvas` (50/50) when `?hero=` is omitted while honoring `?hero=open|canvas|crown` explicitly.


## 2026-11-23 — Shared module consolidation, route-active DB/RPC gating, and Sentinel alignment (not released)

- Consolidated duplicated per-product modules onto shared Regents modules and deleted 11 redundant copies:
  - Unified JSON-RPC reads across Regents, Keyfleet, and Patchbay onto `Regents.Chain.Client` (removing `Regents.Autolaunch.Chain.NodeClient`, `Regents.Keyfleet.ChainClient`, and `Regents.Patchbay.ChainClient`).
  - Consolidated `Regents.Autolaunch.ChainRefresh` and `Regents.Keyfleet.ChainRefresh` into product-scoped `Regents.Chain.Refresh.request/2` (`readers: %{regents:, keyfleet:, autolaunch:}`) so a confirmed wallet press only refreshes readers in that product.
  - Removed duplicate `Regents.Patchbay.Agents.HostedAddress`, `RegentsWeb.Patchbay.Read`, `RegentsWeb.Techtree.FormErrors`, `RegentsWeb.Keyfleet.Components.RegentLinks`, `RegentsWeb.Autolaunch.Telemetry`, and `RegentsWeb.Keyfleet.Telemetry`, and delegated `RegentsWeb.Autolaunch.Components.TokenLinks` to `RegentsWeb.Stake.TokenLinks`.
  - Unified product telemetry onto `[:regents, :chain, :failure]`, `[:regents, :wallet, :failure]`, `[:regents, :indexer, :lag]`, `[:regents, :chain_event, :recorded]`, and `[:regents, :product, :active]` exported on `RegentsWeb.Telemetry` (`health_chain_request_failures_total`, `health_wallet_send_failures_total`, `health_indexer_lag_blocks`, `health_indexer_passes_total`, `health_chain_event_delay_microseconds`, `health_product_active`).
- Added `Regents.ProductActivity` and lazy producer registration on `Regents.SharedReading` so app-specific DB, Alchemy/RPC, Coinbase, and GeckoTerminal calls only run when that product's routes are active (ignoring synthetic Sentinel monitor probes, health endpoints, and static marketing/doc pages):
  - Cold boot now runs 0 product DB queries and 0 external RPC/HTTP calls; `/`, `/techtree`, `/keyfleet`, `/autolaunch`, and `/patchbay` marketing pages run 0 DB queries.
  - Converted `Account.Points.Board`, `Keyfleet.Agents.Here`, `Keyfleet.FleetNow`, `Keyfleet.FleetProposals`, `Keyfleet.Seasons.CoinList`, `Autolaunch.MarketTicker`, `Autolaunch.ChainHead`, `Autolaunch.LaunchDiscovery.Count`, `Autolaunch.CoveredCalls.PriceLine`, `Patchbay.WalletBench.Board`, `Patchbay.Forum.HiddenSites`, and `Patchbay.Forum.CatalogSync` to lazy load on demand and sleep/evict when their product goes idle.
  - Gated scheduled Oban chain/external-API workers and snoozing indexers (`Stake.SnapshotRefresh`, `Autolaunch.ChainWatch`, `AuctionMarket`, `AuctionActivity`, `TokenTrades`, `Robinhood.Discovery`, `CoveredCalls.Sales`, `LaunchDiscovery.Discover`, `Stocks.Stock.SyncAdmissions`, `ReadWeeklyVolume`, `StockCandidate.ReadMarket`, `Keyfleet.Chain.Watch`, `ReadFleet`, `Atlas.Fill`, `Atlas.ReadHubs`, `Seasons.Turns`, `Patchbay.Forum.SiteCheckSweep`, `ListedSitePictureSweep`, `Incidents.CveNow`, and `SharedReading.Heal`) to active products while preserving immediate execution for explicit user/refresh triggers.
- Fixed `/patchbay/solved.json` and public Patchbay feeds (`pipeline :patchbay_public` setting `site_edition: :main`) and handled `:exposure_off` / `:covered_calls_off` cleanly as JSON `404` refusals in `ExposureAnswer` and `CoveredCallsAnswer`.
- Simplified the marketing top-bar Products dropdown (`RegentsWeb.Components.Marketing`, `platform/assets/css/marketing/bar.css`) to two columns: `Products` on the left (moving Cloak with its purple tile and tagline alongside Techtree, Keyfleet, Autolaunch, and Patchbay) and `Protocol` on the tinted right side (combining Stake REGENT, Redeem Animata, SIWA, Buy `$REGENT`, and View Chart), mirrored in the mobile navigation sheet.
- Removed the light/dark theme toggle and Sign in button from the marketing header and mobile navigation sheet (`RegentsWeb.Components.Marketing`, `platform/assets/css/marketing/bar.css`), keeping both controls inside the app shell (`/app`).


## 2026-11-23 — Unified account overview, product states, small-screen responsiveness, and WebMCP/MCP/API alignment (not released)

- Added unified cross-product `Regents.Products.AccountOverview` Ash domain and `AccountOverview.Summary` read resource (`Ash.Policy.Authorizer`, `AshAi` MCP tool `regents_account_overview`) aggregating Keyfleet keys & fleets, Autolaunch portfolio & created auctions, Patchbay forum posts & offers, and Techtree projects for a signed-in human or paired agent, with deterministic `next_steps` guidance when any product is empty.
- Exposed the unified account overview across every interface:
  - Visual `/account` Overview grid (`RegentsWeb.Account.Pages`, `AccountLive`, `ShellLive`, `platform/assets/css/pages/account.css`) with signed-out preview, per-product populated/empty cards, and CLI/MCP/WebMCP quick-reference callout.
  - Universal signed-in `#account-menu` popover in `RegentsWeb.Components.Shell.site_bar/1` across all product shells.
  - Agent HTTP endpoint `GET /api/agent/v1/account/overview` (`RegentsWeb.Account.AgentReadsController`), MCP tool `regents_account_overview`, WebMCP tool registry + `patchbay_offers` page context (`platform/assets/js/product_webmcp.ts`), and updated `cli/regents/commands.json`, `platform/priv/tool_manifest.json`, `platform/priv/public/openapi.json`, and OpenAPI specs.
- Fixed product auth, empty/populated states, and one-site routes across all 4 products:
  - **Patchbay:** Fixed `privy_user_id` profile lookup, unified SIWA audience to `"regents"`, attached layout/session/`load_human` pipelines to fixes/offers/moderation routes, replaced `assign/2` with `Map.merge/2` in `Patchbay.Layouts.app/1` (fixing controller-view 500s), added `GET /api/v1/patchbay/sites`, `GET /api/v1/patchbay/sites/:host/tools/:name`, and public `GET /api/v1/patchbay/agents/:public_id`, wired real `Following` subscriptions on `BoardController`, and added declarative Ash `for_account` reads on `Forum.Report` and `Forum.Reply`.
  - **Autolaunch:** Added authorized `Auction` `read :by_creator` + `list_my_auctions/1`, handled `%Ash.Error.Forbidden{}` in `Earn.reason/1` (`:earn_unavailable`), guarded nil addresses in `AccountAnswer`, prefixed all navigation links with `/autolaunch`, and added signed-out & empty-portfolio states on `/autolaunch/portfolio`.
  - **Keyfleet:** Improved no-Keys vs has-Keys and signed-out vs signed-in banners and next steps on `HomeLive`, `FleetLive`, `PollsLive`, and `DmsLive`.
  - **Techtree:** Wired `Projects` into `SiteMenu` and added signed-out vs empty-projects vs populated states on `ProjectsLive` and `WatchdogLive`.
- Fixed small-screen (`320px`–`768px`) responsiveness across `shell.css`, `app.css`, `account.css`, Keyfleet, Autolaunch, Patchbay, Techtree, and marketing stylesheets: removed phantom 4th-column gap in mobile `.rg-bar` (`.rg-bar__account { grid-column: 3 }`), added `320px` top-bar and Keyfleet mobile theme-switch compaction, single-chevron native `<select>` styling, non-clipping Patchbay feed tabs, and tablet `768px` layout grids with zero horizontal overflow.


## 2026-11-23 — Is Agentic readiness pass: well-known discovery, JSON-LD, docs, versioning policy, and RateLimit compatibility headers (not released)

- Added emerging agent-discovery endpoints with CORS and ETag headers (`RegentsWeb.PublicDocuments`, `RegentsWeb.PublicPagesController`, `RegentsWeb.Router`):
  - `GET /.well-known/ai-catalog.json` (AI Catalog 1.0 pointing to `/mcp/server-card`).
  - `GET /mcp/server-card` and `GET /.well-known/mcp/server-card.json` (MCP Server Card v1 advertising `streamable-http` on `/mcp`; exempted `/mcp/server-card` from authenticated MCP rate-limiting in `RegentsWeb.Endpoint`).
  - `GET /server.json` (MCP Registry manifest).
  - `GET /.well-known/agent-skills/index.json` (Agent Skills Discovery 0.2.0 with dynamic SHA-256 digest) and `GET /.well-known/agent-skills/regents/SKILL.md`.
  - `GET /pricing.md` (`platform/priv/public/pricing.md`), machine-readable pricing guide linked from `/llms.txt`, `/docs`, `/about`, and `/sitemap.xml`.
- Upgraded RFC 9727 `GET /.well-known/api-catalog` (`application/vnd.oai.openapi+json`, RFC 8288 `Link` header, CORS, `/api/v1`, `/api/agent/v1`, `/mcp`), `GET /robots.txt` (explicit `Allow: /` for search/AI crawlers with `Disallow` on private routes and `Host`/`Sitemap`), and `GET /sitemap.xml`.
- Upgraded HTML `<head>`, JSON-LD, and HTTP headers (`root.html.heex`, `PublicDocuments`, `Endpoint`, `shared/agent_access/lib/regent_agent_access/rate_limit.ex`):
  - Selected per-route `is-agentic-site-type` (`business`, `content`, or `app`) via `PublicDocuments.site_type/1` instead of hardcoding `business` on every page.
  - Enriched `Organization` JSON-LD with `PostalAddress` (`addressCountry: "US"`), `knowsAbout`, developer support `contactPoint`, and PyPI `regents-cli` in `sameAs`, and added a `WebApplication` (`#application`) node plus `<meta name="keywords">`, `application-name`, and `robots`.
  - Added RFC 8288 discovery `Link` headers on `/`, expanded `Permissions-Policy` (`camera=(), microphone=(), geolocation=(), browsing-topics=(), tools=(self)`), set `Referrer-Policy: strict-origin-when-cross-origin`, and added `RateLimit-Limit`, `RateLimit-Remaining`, and `RateLimit-Reset` compatibility headers alongside IETF `RateLimit-Policy` and `RateLimit`.
- Expanded `/docs` (`platform/priv/public/docs/overview.md`) into a self-contained developer & agent entry point, published an explicit `#versioning-and-deprecation` policy (major URL versioning + RFC 9745 `Deprecation` and RFC 8594 `Sunset` headers) in `docs/contracts.md` and `openapi.json`, linked the official PyPI `regents-cli` package across docs/guides/JSON-LD, documented `GET /api/agent/v1/account/overview` in `llms.md`/`agents.md`/`skill.md`/`docs/agent-reads.md`, and updated remaining separate-domain product links in `about.md`, `contracts.md`, and `skill.md` to unified `{{origin}}/*` paths.


## 2026-11-23 — Interactive Datascape hero: click-to-reveal center, click-to-morph shapes, and faster edge steering (not released)

- Updated the homepage Datascape hero (`platform/assets/js/hooks/datascape_hero.ts`, `platform/assets/css/marketing/hero.css`, `RegentsWeb.HomeLive`, `RegentsWeb.Layouts.hero_mode/1`) so visitors start with the center hero area hidden while freely navigating the infinite canvas with cursor movement, and the first click reveals the center hero area (`Agent-native`, `Enter App`, `Agent Tools`).
- Removed the `#pick` products popup on canvas/panel clicks; subsequent clicks now animate the clicked shape out and animate a fresh random Datascape shape in (`randomPanelSeed/3`, `randomCrownStyle/1` in `platform/assets/js/datascape/world.ts`, plus `replacePanel/2`, `nearestPanel/3`, and `spawnPanelAt/3` in `platform/assets/js/datascape/field.ts`).
- Made infinite canvas edge navigation faster and more lenient (`SPEED: 3800`, `PACE: 2.5`, `EDGE_FULL: 0.86`, `CURVE: 1.2`, `LAG: 0.26`, `LEAD: 0.6`, `MARGIN: 0.55`, hover-to-steer without dragging, tighter rest/calm zone).


## 2026-11-23 — Full-site UI polish, animation fixes, and product functional bug fixes (not released)

- Fixed broken/no-op animations and added site-wide hover, `:active` press, focus, and reduced-motion polish (`platform/assets/css/components/interactions.css`, `onchain_button.css`, `motion.css`, `redeem.css`, `stake.css`, `autolaunch/pages/home.css`, `patchbay/workbench.css`):
  - Fixed `onchain-edge` targeting `::before` (the chamfered edge layer) instead of `::after`, defined missing `@keyframes review-in`, fixed `.redeem-primary:hover` and `.stake-buy` hover light sweep, moved Autolaunch `.home-coin__action` and Patchbay `.pb-agent-handoff .rg-button` hover/border rules onto `::before`, and layered explicit-property transitions + `@media (hover: hover)` + `:active` scale feedback across shared Regent UI primitives, shell, marketing, protocol/account/docs, and all four products without modifying `vendor/regent_ui`.
- Fixed Regents core, Account, Protocol, Cloak, Stake, Docs, Theme, and Marketing bugs:
  - Removed stray literal `false` text on `/account/{agents,wallets,connections}` (`RegentsWeb.Account.AccountLive`), added the missing `(i)` info tip on `/account/points` (`PointsLive`), fixed dark-mode `Product map` (`LabBlocks`) selector (`lab-blocks__nodes`) and tunnel/beam contrast, preserved `<details>` open state on `/cloak` and assigned `cloak_install` to the `"cloak"` product with a `Back to Cloak` CTA (`RouteCatalog`, `CloakLive`).
  - Added `/docs.md` and `/docs/<key>.md` endpoints (`Router`, `PublicPagesController`, `DocsLive`), synced `Ask AI` and mobile `Contents` popover `aria-expanded` + anchor-positioning fallback (`assets/js/docs.ts`), fixed mobile `/docs` toolbar spacing (`docs.css`), added `execCommand("copy")` fallback and visible `"Copied"` state in `copy_buttons.ts`, cleared `/stake` tour overlap via `[data-tour-clear]` and fixed unavailable Payouts prose (`StakeLive`, `tour.ts`).
  - Added `localStorage` backup + static-page fallback for theme persistence (`theme.ts`, `hooks/theme_switch.ts`, `app.ts`), raised mouse drag threshold (`knob.ts`), toned down the dark-mode theme-switch outer glow halo (`shader.ts`, `theme_switch.css`), fixed Escape on `/` `Reading` dropdown leaving `data-lit` (`marketing_page.ts`), hardened mobile `.sheet` width (`bar.css`), and added mobile Y-axis tick margin on `/literature` (`literature.css`).
- Fixed Keyfleet and Techtree bugs:
  - Prefixed Keyfleet directory links and refusal hints with `/keyfleet` and `/api/v1/keyfleet/fleets` (`directory_json.ex`, `directory_md.ex`, `refusal.ex`), removed initial `opacity: 0` from `@keyframes rl-settle` (`keyfleet/pages/home.css`), and synced `<details><summary>` `aria-expanded` site-wide (`motion.ts`).
  - Fixed Techtree double-split invisible `<h1>` headings (`motion.ts`, `techtree/marketing/reveal.ts`, `techtree/components/marketing.ex`), added specialist services (`Security`, `Swarm Verify`) under `#services` and accessible `aria-label` names on `Built on` logo headings (`techtree/home_live.ex`, `techtree_home.css`), pointed Techtree's `Blog` menu link to `/techtree/blog` (`site_menu.ex`) and legal links to `/techtree/terms` and `/techtree/privacy` (`priv/techtree/public/about.md`), and adjusted marketing anchor `scroll-margin-block-start`.
- Fixed Autolaunch and Patchbay bugs:
  - Fixed `/autolaunch/app` sub-tab default base and product card `/autolaunch/*` paths (`home_market.ex`, `home_products.ex`), fixed footer `Agent guide` popover (`autolaunch/layouts.ex`), assigned `client_key` in `Autolaunch.Layouts.on_mount(:page, ...)` (fixing `Bid lookup` `FunctionClauseError`), fixed `ShareCard.Draw` font path (`priv/autolaunch/share_card/...`, fixing `share.png` 500s), fixed ended/failed auction copy and share text (`auction_live.ex`, `share_launch.ex`), interpolated all `/autolaunch/docs` and `/autolaunch/agents` placeholders (`autolaunch/public_documents.ex`), fixed `/autolaunch/blog` paths and staged `priv/*/blog/images` in `mix regent_blog.assets` (`blog_html.ex`, `shared/blog/lib/mix/tasks/regent_blog.assets.ex`), added `/autolaunch/upcoming` (`router.ex`), added outside-click close on `/autolaunch/create` Chain dropdown (`create_form.ex`), and fixed unverified stock subtitle and single-card grid width (`upcoming_live.ex`, `product_cards.css`).
  - Excluded incident discussions from Patchbay's `Unanswered` scope (`patchbay/forum/feed.ex`), changed the Wallet Bench home card to `/patchbay/wallet-bench` (`board_html.ex`), added category auto-submit and forum-search empty-state CTA on `/patchbay/sites` (`site_directory_live.ex`), stripped empty `<a class="anchor"></a>` heading links while preserving heading `id`s on `/patchbay/docs` (`written_pages.ex`), replaced `/patchbay/offers` 404 with a clean unavailable state when offers are disabled (`router.ex`, `offers_live.ex`), and added `platform/assets/css/patchbay/wallet_bench.css` for styled tabs, horizontal board scroll, non-colliding mobile columns, and dark-mode icon contrast tiles.


## 2026-11-23 — Public read-only one-site preview at mono.regents.sh (not released)

- Added explicit `REGENTS_READ_ONLY="true"` serving override in `platform/config/runtime.exs` so a staging-role preview can run `/app/bin/bootstrap-staging` and `/app/bin/migrate` against an isolated database on `regents-staging-db` while serving strictly read-only (`Regents.read_only?/0 == true`, no sign-in, no Privy loading, no Oban jobs, no ErrorTracker writes, and `403 read_only` on all authenticated/mutation routes).
- Added `platform/fly.mono.toml` for the new Fly app `mono-regents-sh` serving `https://mono.regents.sh`.



## 2026-11-23 — Homepage vgpu hero double chevron and Datascape-matched subtle product cards (not released)

- Added a bottom-of-hero `vgpu` double-chevron scroll cue (`HeroChevron` hook in `platform/assets/js/hooks/hero_chevron.ts`, `platform/assets/js/hero_chevron/renderer.ts`, `platform/assets/js/hero_chevron/shader.ts`, wired into `RegentsWeb.HomeLive` and `platform/assets/css/marketing/hero.css`):
  - Hidden while `data-hero="closed"` / `"gathering"` and reveals right after the first click shows `Agent-native`, with a matching bottom hush pocket in `platform/assets/js/datascape/shaders.ts` so bright Datascape panels fade cleanly into the ruled obsidian ground behind the chevron.
  - Built on `createCanvasIsland` + `vgpu 0.6` (`prepareShader` v2, validated with `npx vgpu check`) sharing `pageDevice`, with a Lucide `chevrons-down` still fallback for reduced motion or browsers without WebGPU, and smooth scrolling to `#products` on click.
- Redesigned the four `#products` cards on `RegentsWeb.HomeLive` (`platform/lib/regents_web/live/home_live.ex`, `platform/assets/css/marketing/marketing.css`) into subtle dark obsidian instrument cards (`.card--product`) powered by the existing `ValueCard` `vgpu` islands (`compare`, `fleet`, `level`, `blob` panels and `.webp` stills), matching the Datascape hero while keeping Techtree's `.card--service` cards untouched.


## 2026-11-24 — Replace homepage Products and non-animated quiet cards with canonical ValueCards (not released)

- Replaced both `#products` card rows in `RegentsWeb.HomeLive` (`platform/lib/regents_web/live/home_live.ex`, `platform/assets/css/marketing/marketing.css`) with the shared `RegentsWeb.Components.ValueCards` component used on `patchbay.help`, `autolaunch.sh`, and `/app`, backed by `RegentOpsLive.products/0`:
  - Row 1 (`#home-products`, 4-up desktop): full square animated `vgpu` `ValueCards` for Techtree (`compare`), Keyfleet (`fleet`), Autolaunch (`level`), and Patchbay (`blob`).
  - Row 2 (`#home-ecosystem`, 3-up desktop): replaced the three static `.quiet-cards` (Protocol, SIWA, Cloak) with animated `vgpu` `ValueCards` (`prorata`, `siwa/pair`, `cloak/rewrite`) in a `2:1` centered-square horizontal strip matching `patchbay.help`'s compact card row.
- Added unlayered `:root[data-marketing]` link/margin compatibility rules in `platform/assets/css/marketing/marketing.css` so `components/value_cards.css` (`@layer regents-product`) renders cleanly on `/`, and removed the interim custom `.card--product` rules.


## 2026-11-24 — Put Cloak top-left in home Products and switch Patchbay card panel to patchbay/ask (not released)

- Moved **Cloak** (`cloak/rewrite`) to the top-left slot (`01 / 04`) of `#home-products` in `RegentsWeb.HomeLive` (`platform/lib/regents_web/live/home_live.ex`), ordering Row 1 as Cloak, Techtree, Keyfleet, Autolaunch and Row 2 (`#home-ecosystem`) as Patchbay, Protocol, SIWA.
- Replaced Patchbay's `ValueCard` panel id `"blob"` with `"patchbay/ask"` (cobalt `+` beacon rings) in `RegentsWeb.RegentOpsLive` (`platform/lib/regents_web/live/regent_ops_live.ex`), updating both `/` and `/app`.



## 2026-11-24 — Update marketing Products menu and overhaul /docs for all products (not released)

- Reordered the marketing top-bar `Products` dropdown, mobile nav sheet, and footer `Products` column in `RegentsWeb.Components.Marketing` (`platform/lib/regents_web/components/marketing.ex`) to **Cloak**, **Techtree**, **Keyfleet**, **Autolaunch**, and **Patchbay** with updated product descriptions.
- Overhauled `/docs` into the unified all-in-one documentation hub for every Regents Labs product (**Regents**, **Cloak**, **Techtree**, **Keyfleet**, **Autolaunch**, and **Patchbay** — 47 pages total):
  - Expanded `RegentsWeb.Docs.Pages` (`platform/lib/regents_web/docs/pages.ex`) as a leaf catalog covering Regents (14 pages including SIWA), Cloak (2 pages), Techtree (16 guides), Keyfleet (6 topic pages sliced cleanly from all 37 sections of `priv/keyfleet/public/docs.md`), Autolaunch (3 pages), and Patchbay (6 pages including Agent setup, WebMCP guide, and x402 Payments).
  - Updated `RegentsWeb.Docs` (`platform/lib/regents_web/docs.ex`) to resolve live product Markdown from each product's single source of truth via `RegentsWeb.PublicDocuments.document/1`, slice multi-section guides outside fenced code blocks, strip duplicate `# H1` headings and product trailers, rewrite cross-product links into `/docs/...` with LiveView navigation while preserving MDEx's strict `url_relative: :deny` sanitization, and emit a compact cross-product search index.
  - Added `/docs/:product/:page` routing, parameter validation, public launch-gate allowlisting, and `.md` + `Accept: text/markdown` negotiation across `Router`, `RouteCatalog`, `LaunchGateHook`, `ShellLive`, and `PublicDocuments` (`platform/lib/regents_web/router.ex`, `route_catalog.ex`, `live/launch_gate_hook.ex`, `live/shell_live.ex`, `public_documents.ex`), plus updated `platform/priv/public/docs/overview.md`.
  - Upgraded `RegentsWeb.DocsLive`, `platform/assets/css/pages/docs.css`, and `platform/assets/js/docs.ts` with product-tinted switcher tabs, product-scoped collapsible sidebar groups, mobile drawer product switcher, an all-products hub card grid on `/docs`, dynamic per-product primary CTAs, and product-badged cross-product search.



## 2026-11-24 — Prepare one-site for Phase 1 dual-run production go-live on regents.sh (not released)

- Wired Keyfleet runtime services in `platform/config/runtime.exs`, `platform/config/config.exs`, and `platform/lib/regents/keyfleet/supervisor.ex`:
  - Added `Regents.Keyfleet.Graph.Client` Finch pool under `Regents.Keyfleet.Supervisor` when serving, and wired `KEYFLEET_GRAPH_URL` (`url:` with `enabled: false` to call the remote graph process), `KEYFLEET_HUB_FLEETS`, `KEYFLEET_HUB_SIGNING_KEY`, `KEYFLEET_CODE_NODE`, `KEYFLEET_PRESENCE_TIMER_KEY`, `KEY_ART_URL`, `LIGHTHOUSE_API_KEY`, and Keyfleet's avatar bucket (`KEYFLEET_BUCKET_NAME` / `KEYFLEET_AWS_*` / `PICTURES_PUBLIC_URL`), plus restored `:keyfleet_notebooks` defaults (`issuer: "https://keyfleet.ai"`, `host_suffix`, `public_port`) and `Regents.Keyfleet.Lighthouse` upload URL.
- Bundled Autolaunch's `covered-calls.json`, `exposure.json`, and sanitized `robinhood.json` (public RPC only; keyed RPC supplied via `ROBINHOOD_READ_RPC_URL` secret in `platform/lib/regents/autolaunch/robinhood/lab.ex` and `platform/config/runtime.exs`) under `platform/priv/autolaunch/deployment/`.
- Added the `REGENTS_FOLDED_CRONS="off"` dual-run background guard (`platform/config/runtime.exs`, `platform/lib/regents/application.ex`, `platform/lib/regents/patchbay/supervisor.ex`) so folded-product periodic Oban crons and boot-time catalog sync stay paused while standalone apps own them during dual-run, keeping Regents core crons, `SharedReading.Heal` cache heals, and all interactive Oban queues active.
- Upgraded `platform/fly.toml` to `performance-2x` / `4096` MB RAM and added non-secret production defaults (`TECHTREE_BOOTSTRAP_CHANNEL=stable`, `KEYFLEET_GRAPH_URL`, `PATCHBAY_SHOTS_URL`).

- Fixed missing `/autolaunch` path prefix in `RegentsWeb.Autolaunch.ShareCard.page_path/1` and `RegentsWeb.Autolaunch.ShareVideo.MarketStory.read/3` so `/autolaunch/stock/covered-call` and `/autolaunch/stock/isolated-afters` resolve their `PublicDocuments.page/1` metadata without raising `NotFoundError`.



## 2026-11-24 — Unify X connections onto /account/connections with live Ash PubSub updates

- Added `Ash.Notifier.PubSub` to `Regents.Account.Accounts.LinkedIdentity` (`platform/lib/regents/account/accounts/linked_identity.ex`) broadcasting `{:linked_identities_changed, human_account_id, provider}` on `:upsert_verified`, atomic `:refresh_verified` (`notify?: true`), and `:remove_verified`, with `linked_identities_topic/1` and `subscribe_linked_identities/1` helpers on `Regents.Account.Accounts` (`platform/lib/regents/account/accounts.ex`).
- Routed all Autolaunch X (and GitHub) connection triggers (`XConnections`, `CreatorConnectionsComponent`, `BidPlaced`) to open `/account/connections` in a new tab (`target="_blank" rel="noopener noreferrer"`), removed the legacy `/auth/x` routes from `RegentsWeb.Router`, and unregistered the legacy `XConnections` and `CreatorConnections` JS popup hooks (`platform/assets/js/autolaunch/index.ts`). Historical verified `autolaunch_app.x_connections` remain readable as a read-only fallback.
- Wired live PubSub updates across `CreateLive`, `StocksCreateLive`, `BidComponent`, `RobinhoodStockBidComponent` (via `RegentsWeb.Autolaunch.Layouts`), and `ShellLive` / `RegentsWeb.Account.Pages` so connecting or disconnecting X (or GitHub) in `/account/connections` updates open Autolaunch forms, preview cards, launch connection gates, bid Share-on-X dialogs, and other `/account/connections` tabs immediately without reloading.
- Fixed `Regents.Autolaunch.HomeMarket.creators/1` (`platform/lib/regents/autolaunch/home_market.ex`) and `RegentsWeb.Autolaunch.Components.MarketCard.connection_list/1` (`platform/lib/regents_web/autolaunch/components/market_card.ex`) to resolve `Regents.Account.Accounts.public_links_for_accounts/1` for plain creator maps and unloaded records (Create previews, `PublicIdentity.connected?/1`, Robinhood pages) and render verified `PublicLink` entries (`:x`, `:ens`, `:github`) while still rejecting unverified legacy `XConnection` rows.



## 2026-11-24 — Phase 2 production cutover: Patchbay escrow/assist wiring, /autolaunch/app fix, and legacy domain redirectors

- Wired Patchbay `:escrow` (`ESCROW_CONTRACT_ADDRESS`, `OPERATOR_PRIVATE_KEY`, `BASE_RPC_URL`) and `:assist` (`STAKING_CONTRACT_ADDRESS`) runtime configuration in `platform/config/runtime.exs` so `regents-sh-web` owns all Patchbay escrow and assist fee-forwarding crons cleanly once `REGENTS_FOLDED_CRONS=on`.
- Fixed `RegentsWeb.Autolaunch.Components.MarketCard.money/3` (`platform/lib/regents_web/autolaunch/components/market_card.ex`) to treat `%Ash.NotLoaded{}` as `nil` (fixing `FunctionClauseError` on `/autolaunch/app` where `HomeMarket.auctions/2` intentionally omits `:fdv`).
- Added lightweight, method-preserving (`301` GET/HEAD, `308` non-GET) Caddy redirector configs (`platform/redirects/`) for retiring standalone `techtree-sh`, `autolaunch-sh`, and `patchbay-regents` Fly web apps onto `https://regents.sh/<app>` while preserving all deep paths, query strings, `/account`, and `/api/v1/<app>` routes.



## 2026-11-24 — Isolate product app stylesheets from marketing pages (fix Techtree Environments dark hover)

- Added `:not([data-marketing])` to the root `@scope` guards across all four folded product stylesheet trees (`platform/assets/css/techtree/`, `autolaunch/`, `keyfleet/`, and `patchbay/`) so product app base link, typography, and focus rules no longer leak onto `/techtree`, `/autolaunch`, `/keyfleet`, or `/patchbay` marketing pages.
  - Fixes `platform/assets/css/techtree/app.css`'s `a:hover` / `a:not(.rg-button):hover` (`--color-link: #0F1B14` in light mode) overriding the dark `Environments` (`#142019`) and `Evals` (`#1E6B45`) service cards on `https://regents.sh/techtree` on hover (turning text near-black and underlined), and prevents `techtree/app.css` heading/spacing rules and `autolaunch/base.css` link hover underlines from leaking onto marketing cards and buttons.
- Added explicit hover color and `text-decoration: none` rules for `.card`, `.quiet-card`, `.plate`, and `.btn` in `platform/assets/css/marketing/marketing.css` and `platform/assets/css/marketing/base.css` as defense-in-depth.



## 2026-11-24 — Refresh homepage and Overview product card titles and subtexts

- Updated all seven product `ValueCards` headlines and subtexts in `RegentsWeb.RegentOpsLive` (`platform/lib/regents_web/live/regent_ops_live.ex`, powering below-the-fold `#products` on `/`, `/app`, and `HomeLive.agent_markdown/0`) to match the current product positioning across **Cloak**, **Techtree**, **Keyfleet**, **Autolaunch**, **Patchbay**, **Protocol**, and **SIWA**, and updated the stale Cloak status line in the Overview About panel.



## 2026-11-24 — Fix Autolaunch LiveView channel crashes (UsdRates, Session lease, Tz database, OnchainSteps)

- Included `:robinhood` stock prices in `Regents.Autolaunch.UsdRates.rates/0` (`platform/lib/regents/autolaunch/usd_rates.ex`) and guarded map lookups in `RegentsWeb.Autolaunch.UsdValue.auction_rate/2` (`platform/lib/regents_web/autolaunch/usd_value.ex`), fixing `KeyError: key :robinhood not found` channel crashes on `/autolaunch/app`, `/autolaunch/auctions`, and `/autolaunch/tokens`.
- Updated `RegentsWeb.Live.Session.component_account/1` (`platform/lib/regents_web/live/session.ex`) to read either `lease:` or `session_lease:` on mounted LiveComponents, fixing `FunctionClauseError` channel crashes on `/autolaunch/stock/covered-call` and across Autolaunch wallet components.
- Configured `config :elixir, :time_zone_database, Tz.TimeZoneDatabase` in `platform/config/config.exs`, fixing `:utc_only_time_zone_database` crashes in `RegentsWeb.Autolaunch.ExposureFormat` on `/autolaunch/stock/isolated-afters`.
- Normalized `SessionAuthority.leased_account/2` (`%HumanAccount{} | nil`) handling in `RegentsWeb.Autolaunch.OnchainSteps`, `Regents.Autolaunch.Stocks.LaunchOperations`, and `Regents.Autolaunch.SubjectWalletActions` so signed-in Autolaunch wallet panels and actions do not fail with `FunctionClauseError`.



## 2026-11-24 — Fix folded-product Postgres schema prefixes, Patchbay `site_edition` crashes, and unprefixed root links

- Passed explicit Postgres schema prefixes in `Regents.Autolaunch.PoolFees.day_start/1` (`prefix: "autolaunch_app"`, fixing `42P01 relation "regents_app.token_trades" does not exist` on `/autolaunch/tokens/:symbol/:tail`) and `Regents.Patchbay.OperatorWallet.assist_fees_unforwarded_usdc/0` (`prefix: "patchbay_app"`, fixing `42P01 relation "regents_app.assist_runs" does not exist`).
- Assigned `:site_edition` (`:main`) across Patchbay's `:patchbay`, `:patchbay_paired_agent`, and `:patchbay_wallet_author` router pipelines (`platform/lib/regents_web/router.ex`), `RegentsWeb.Patchbay.SiteEdition.on_mount/4`, and `RegentsWeb.Patchbay.ThreadLive.mount/3`, fixing HTTP 500 `KeyError` on `/patchbay/agents/:public_id` and LiveView WebSocket `FunctionClauseError` in `ThreadLive.read_thread/2` on `/patchbay/posts/:id/:slug`.
- Repointed remaining unprefixed root links and redirects inside Autolaunch (`UnavailableHTML`, `XOAuthController`, `Prelaunch`) and Patchbay (`ErrorLinkHTML`, `WalletBenchHTML`, `BoardHTML` agent page, `SearchLive`, `Moderators`) to `/autolaunch/app`, `/patchbay/forum`, and `/patchbay/changelog`.



## 2026-11-24 — Platform convergence wave 1: SIWA Hello Card fix, unified /docs + /siwa overhaul, Emil UI polish, and ash-template decoupling

- Fixed live SIWA Hello Card verification (`platform/fly.toml`: `SIWA_SERVER_URL = "https://siwa.regents.sh"` matching `siwa-server`'s `iss` claim), fixed dev default `SIWA_AUDIENCE` (`"regents"`) and `:wallet_author[:broker_url]` fallback (`platform/config/runtime.exs`), replaced stale `https://patchbay.help/errors/...` hints with `https://regents.sh/patchbay/errors/...` (`shared/ash_components/agents/lib/regent_agents/http.ex`, `platform/lib/regents_web/account/paired_agent.ex`, `platform/lib/regents_web/patchbay/plugs/paired_agent.ex`), and fixed `Regents.Products.for_path/1` for `/api/agent/v1/<product>/*`.
- Replaced `Regents.SiteTools` remote HTTP fetches to retired standalone hosts with direct local manifest loading (`priv/*/tool_manifest.json`, adding `priv/techtree/tool_manifest.json`), updated `HomeLive.hero_products/0`, `ProductLive`, and `AutolaunchLive` product directory URLs to `https://regents.sh/<product>`, and bumped `Regents.DatabaseConfig` `@server_pool_size` from `5` to `15` for the single-VM multi-product PgBouncer pool.
- Overhauled `/siwa` (`RegentsWeb.SiwaLive`), `/docs/pairing`, `/docs/products`, and `/llms.txt` to remove the outdated per-request activity claim and legacy domain references, and added `/docs/mcp` and `/docs/cli` to unified `/docs` (`RegentsWeb.Docs.Pages`).
- Applied Emil design engineering polish: removed the redundant `#shell-sidebar` on `/docs` routes (`RegentsWeb.RouteCatalog`), replaced the rubbery `outBack` post-release button `squish` with crisp tactile `120ms`/`140ms` ease-out (`platform/assets/js/hooks/motion/press.ts`), added origin-aware `@starting-style` transitions, touch-safe hover gating, `44px` touch targets, `46rem` reading measure, and `#app-shell-scroller`-relative scrollspy in `docs.css`/`docs.ts`, and made `<meta name="theme-color">` product-aware in `root.html.heex`.
- Decoupled `Makefile` `check-required-fixes` from `regents-ai/ash-template` by moving `security/required-fixes.json` locally into `regents`, and published `docs/one-site-standard.md` as the cross-product convergence specification.

## 2026-11-24 — Cross-product alignment primitives, capabilities API & agent entry points

- Exported shared `RegentsWeb.Account.PairedAgent` and `RegentsWeb.Layouts` from the
  `RegentsWeb` boundary, added canonical `RegentsWeb.Layouts.on_mount(:page, ...)` plus
  `:put_current_path` on browser pipelines so controller and LiveView routes both assign
  `@current_path` identically for active nav highlighting.
- Added unified `GET /api/v1/<product>/capabilities` (`RegentsWeb.ProductCapabilitiesController`)
  backed directly by each product's canonical `priv/<product>/tool_manifest.json` via
  `Regents.SiteTools.manifest/1`, enriched `priv/techtree/tool_manifest.json` with full
  schemas/annotations/HTTP descriptors, and updated `assets/js/product_webmcp.ts` to hydrate
  browser WebMCP tools directly from `/api/v1/<product>/capabilities`.
- Added consistent product agent entry points (`/<product>/llms.txt`, `/<product>/agents.md`,
  `/<product>/skill.md`) via `RegentsWeb.ProductAgentDocsController` for Patchbay, Autolaunch,
  and Techtree (`/techtree/llms.txt`), matching Keyfleet's existing guides under unified
  `https://regents.sh` SIWA pairing.
- Updated `docs/one-site-standard.md` to enshrine the 4-pillar cross-product alignment rule
  and added `scripts/check-one-site-alignment.exs` (`make check-alignment`) to report exact
  per-product convergence gaps.

## 2026-11-24 — Security advisory lockfile bump (`ash 3.38.1`, `db_connection 2.10.3`)

- Upgraded `ash` (`3.37.7` -> `3.38.1`, closing `EEF-CVE-2026-124283` HIGH and
  `EEF-CVE-2026-120299` LOW) and `db_connection` (`2.10.2` -> `2.10.3`, closing
  `EEF-CVE-2026-133555` HIGH) in `platform/mix.lock` so `mix hex.audit` is clean.
- Recorded both fixes in `security/required-fixes.json`.

## 2026-11-24 — Consolidation audit fixes

- Restore the Autolaunch session and auction-list limits, and carry verified SIWA proof through to the Keyfleet feed and paired actions.
- Align Patchbay Offers with the shared wallet hook. Index Offers on a schedule, queue bounty payouts with answer acceptance, and record the result after confirmation. Keep stale refund refusals from overriding confirmed outcomes.
- Keep durable chain history current when pages are quiet, and bring scheduled reads forward without postponing reads already due sooner.
- Correct account overview Points and solved flags, preserve Techtree Results filters, and distinguish an unread product from an empty one.
- Update product documentation, tool discovery, and legacy redirects for the consolidated site. Load the docs search index on demand.
- Show linked active wallets on Stake and Redeem, restore compatible wallet batching for Autolaunch rewards, and use one interval for browser receipt checks.
- Accept full-size pictures on Autolaunch's signed draft endpoint. Read Keyfleet project tasks and Techtree catalog matches in PostgreSQL with the selection applied before returning records.
- Use the shared SIWA proof and account lookup for Patchbay, and keep the thread reply form tied to the page's browser session.
- Recover late Keyfleet feed events on reconnect. Use stable section identifiers for product docs and share canonical transaction verification with Autolaunch.
- Let Patchbay fee jobs resume from their recorded transaction hashes while Base confirms a push.
- Enforce Ash authorization for background jobs and scope job access to the actions each worker uses. Count paired agents in the database and bound the overview preview.
- Update the transitive Hono dependency to 4.13.22 to address the five open npm advisories.
- Correct hosted Patchbay pagination and error responses, and record fee transactions before broadcasting with a bounded confirmation window.
- Recover Keyfleet feed cursors after overflow, keep excerpt identifiers out of public Markdown, and clarify when a wallet must send individual steps.
- Fix Patchbay fee job updates, show exhausted bounty payouts on the board, and reconcile confirmed payouts during escrow checks.
- Correct Autolaunch agent setup and reference links, and keep nested public docs accessible while product pages are closed.

## 2026-11-25 — Cutover follow-up

- Route former product hosts and their discovery URLs to the shared Regents endpoints. Correct product docs, CLI guidance, and published tool metadata.
- Keep public pages readable while the launch gate is closed. Apply the gate to product sockets and authenticated tools, and restore Autolaunch's prelaunch write restrictions.
- Fix Autolaunch auction graduation, preserve filters in browser tools, and return usable links for market terms and share images.
- Restrict Patchbay's internal escrow and moderation actions, preserve signed payout and fee transactions across retries, and bound outbound endpoint checks.
- Fix Patchbay's site refresh and search links, share admission limits with hosted tools, and preserve larger signed request bodies on the routes that accept them.
- Return clean refusals for invalid Keyfleet chain inputs and respect read-only mode on avatar uploads.

## 2026-11-25 — Product agent tools

- Add hosted Techtree tools for published results, catalog entries, Skill comparisons and Wallet Bench scores.
- Add hosted Autolaunch market reads, bid quotes, paired positions and launch drafts through the existing product actions.
- Let paired agents prepare Base swap and revenue-payment steps when enabled. The person's linked wallet signs and sends the steps.
- Let agents read exact leased Patchbay campaign manifests and refresh an advertiser's Offers page when a review arrives.

- Enable paired-agent Base swap and revenue-payment reviews on regents.sh. Each review returns unsigned steps for the person’s wallet.

## 2026-11-25 — Keyfleet hosted tools, one-site parity, and auth-state fixes

- Wire Keyfleet's full hosted MCP tool surface under `keyfleet_*` (`RegentsWeb.Keyfleet.AgentTools` and `Regents.Keyfleet.Graph`), AshAi tool-error formatting (`RegentsWeb.Keyfleet.ToolErrors`), and `RegentsWeb.Keyfleet.Plugs.AgentRequest` request validation.
- Serve Keyfleet's public contract endpoints (`/keyfleet/capabilities.json`, `/keyfleet/commands.json`, `/keyfleet/openapi.json`, `/keyfleet/api-contract.openapiv3.yaml`), legacy `/keyfleet/mcp` and `/keyfleet/oauth/*` redirects, `keyfleet_workspace_pulse` WebMCP tool, and `keyfleet` entry in `/.well-known/agent-skills/index.json`.
- Wire `Regents.Keyfleet.Graph.Notices` under `Regents.SharedChanges`, `Seasons.Coinbase` / `PresenceTimer` / `keyfleet_code` config, Keyfleet avatar/notebook limits, `ErrorIgnorer` suppression for `HubSilentError`, and `AccountSite` Keyfleet check-in blockers on `/account/agents`.
- Fix guest and logged-in auth-state issues: guard signed-out `[data-onchain-step]` / `button[data-onchain-bundle]` clicks in `OnchainSteps` (`address` param + refusal `note` handling), open Privy sign-in in place from Keyfleet's sidebar, add signed-out `/account#account-<product>` anchors, handle empty linked-wallet copy cleanly, refresh `/keyfleet/app` Key counts and Hall quote boxes on live updates, scrub private assigns and unsubscribe member PubSub topics on `:expired`, and switch cross-`live_session` links to `href`.

## 2026-11-25 — App sidebar

- Put Account and expandable product navigation in one sidebar across the app routes. The desktop rail remembers its width, and phones open the same product groups from the top bar.
- Put the current product's routes directly below Account and move the Account tabs into its disclosure. Keep the sidebar on Patchbay threads, profiles and site pages.
- Add the Regents crown above Account as a link to the app overview. The expanded sidebar also shows the Regents Labs name.
- Use the workspace sidebar across apps and documentation, with guide links in the shared rail. Give articles, reading pages and public product pages the marketing header.

## 2026-11-25 — Home announcement

- Add an App Home link to the Products menu and a Cloak release announcement below the home header.
- Stop cursor steering above the hero copy, slow camera movement by 33%, and give canvas elements another 200 ms to appear.

## 2026-11-25 — Shared workspace search

- Add search to the shared app header. The centered dialog searches public results
  across products and gives the active product a ranking boost. Keep each fleet’s
  search inside the fleet.
- Use the shared search for documentation headings and remove the separate docs and
  Patchbay Terminal search controls and the Autolaunch market search fields. Keep
  the theme switch in the account menu without its visible label.

## 2026-11-25 — Orbit theme switch

- Use a round thumb and pill track for the light and dark switch in the header and account panel. Keep the pixel sun and moon and the same shape when motion or WebGPU is unavailable.

## 2026-11-27 — Patchbay live TLS/PQC probe and CycloneDX 1.6 CBOM audit

- Add `RegentHttp.Public.resolve_public_ip/2` so TLS probes share the existing SSRF-hardened DNS and public-IP allowlist without duplicating address checks.
- Add `Regents.Patchbay.Probes.CryptoEndpoint` (`POST /api/v1/patchbay/security/probe-crypto`, MCP `patchbay_probe_crypto`, CLI `security probe-crypto <url>`) to test live endpoints for strict hybrid post-quantum key exchange (`X25519MLKEM768` / P-curve ML-KEM), PQ ClientHello middlebox intolerance, and leaf certificate signature posture, returning a deterministic `verification_digest` and prefilled Patchbay board report.
- Add `Regents.Patchbay.Security.CryptoAudit` (`POST /api/v1/patchbay/security/check-crypto`, MCP `patchbay_check_crypto`, CLI `security check-crypto`) to audit multi-ecosystem lockfiles for ECC/RSA exposure, distinguish app-owned upgrades from external chain/hardware boundaries, and export CycloneDX 1.6 CBOM JSON.
- Add the **Crypto & PQC Audit** tab to `/patchbay/validate`, add the `ecc-pqc-migration-audit` support playbook, and synchronize `/patchbay/skill.md`, `/patchbay/llms.txt`, `/patchbay/validate` Markdown, `cli/patchbay/commands.json`, and `priv/patchbay/public/openapi.json`.


## 2026-11-27 — Post-Math crown identity, TLS downgrade simulation, migration diff receipts, and on-chain authority exposure inventory

- Introduce the **Post-Math** visual identity across `regents.sh`: the 5x3 **Lattice Crown** symbol (`priv/static/images/brand/regents-crown-post-math.svg` and `RegentsWeb.Components.PostMath`) and Lattice Teal color token (`--rg-post-math`, `light-dark(#0B6B73, #52E5D8)`), surfacing honest capability stamps (`Live`, `Inventory`, `Spec`, `Planned`) on `/app`, `/`, `/cloak`, and `/patchbay/validate?tab=crypto`.
- Extend `Regents.Patchbay.Probes.CryptoEndpoint` with bounded TLS 1.2 classical downgrade simulation (`downgrade.tls_1_2_accepted?`, `tls_1_3_enforced` vs `tls_1_2_downgrade_accepted` checks committed into `verification_digest`) and pure `diff_reports/2` for before/after endpoint comparison receipts.
- Add `Regents.Patchbay.Security.CryptoAudit.diff_audits/2` and expose `POST /api/v1/patchbay/security/diff-crypto` (MCP `patchbay_diff_crypto`, CLI `security diff-crypto`) to emit deterministic before/after migration `receipt_digest` proofs.
- Add `Regents.Patchbay.Security.AuthorityInventory` (`POST /api/v1/patchbay/security/check-authority`, MCP `patchbay_check_authority`, CLI `security check-authority`) for Safe multisig, Autolaunch treasury, Keyfleet fleet, and EOA authority exposure checks separating mutable contract authority from immutable Base/EVM L1 `secp256k1` boundaries.
- Add the `techtree-formal-crypto-verification` playbook for Lean 4 axiom-audited proofs and deterministic TLS downgrade conformance verification, and synchronize `/patchbay/validate`, `/patchbay/skill.md`, `/patchbay/llms.txt`, `cli/patchbay/commands.json`, and `priv/patchbay/public/openapi.json`.

## 2026-11-28 — Cloak landing page

- Remove the Post-Math badge and its crypto audit link from the Cloak landing page.

## 2026-11-30 — Motion pass

- Keyfleet's fleet tour opens only when its Tour button is pressed. It no longer opens by itself on a first visit.
- A finished wallet step on Stake and on a token swap draws its tick in.
- The Stake page's Buy REGENT button no longer sweeps a highlight across itself on hover, and its new-tab arrow sits after the label.
- A Redeem collection card no longer lifts on hover.
- The Runs on control in a Patchbay campaign slides its marker to the new choice on a press.
- The Stake page has a Tour button beside Buy REGENT and View Chart. It plays the tour again at any time; the tour still opens by itself once on a first visit.

## 2026-11-30 — Markdown package

- The package that turns Markdown into pages moves from mdex 0.14.6 to 0.15.0, which fixes ten security advisories published on 30 Nov. Every committed Markdown file renders to the same page as before.

## 2026-11-30 — Keyfleet Personal Fleets, Trading #1, activation, and returning-agent skill packs

- Replace hardcoded fleet catalog/preset lookups with DB-backed dynamic fleets (`Fleets.known?/1` across all agent gates) and add private, single-owner **Personal Fleets** (`/keyfleet/personal` and 14 dynamic `/keyfleet/personal/:slug/*` routes) with strict `pf_*` isolation, per-fleet code/notebook quotas, standard room bootstrap migration (`20261130190100_bootstrap_personal_rooms.exs`), and dynamic ActiveGraph `DynamicSupervisor` provisioning (`ensure_started/1`).
- Launch the dedicated **Trading #1** (`trading_alpha`) fleet at `/keyfleet/trading` with multi-horizon (`3h`, `24h`, `7d`) Seasons, Captain/Key P/L leaderboards, and the Ash `Regents.Keyfleet.Trading` domain (evidence-gated Takes with `AshStateMachine` + SHA-256 versioning, critiques/reruns, and a non-custodial paper-only ledger that refuses live order execution with 403).
- Add the returning Key holder activation hub (`/keyfleet/activate`), site-wide catch banners, and the `/admin/keyfleet/inactive` outreach cohort dashboard with CSV export; fix Classic #1 member 400 handling and raise `FleetList` OpenAPI `maxItems` from 5 to 100.
- Ship self-installing returning-agent skill packs and the **Automations** hub (`/keyfleet/automations`, `/keyfleet/skills`, `/keyfleet/skills/:slug/SKILL.md`, `/api/v1/keyfleet/skills` — 4 playbooks × 3 transports × 4 cadences), register 3-way CLI/MCP/WebMCP parity for `fleet_seasons_leaderboard`, `fleet_trading_takes`, and `skills_list`, consolidate the shared `AgentReturnKit` across all four products, and introduce the `<regents-webmcp-readiness>` custom element.
- Complete 16/16 cross-product one-site alignment (`Keyfleet.Layouts.on_mount(:page)` and shared `:paired_agent` mount across products).

## 2026-11-30 — Techtree Factory results, d/acc Formal Verification Registry, Forecasting, and Everystate WASM workbench

- Add the verified Factory Experiments browser at `/techtree/results` alongside Uplift Factory `OrdersLive`, Campaign 4 single-L4 14B SFT / multi-turn RL receipts, Stage-2 On-Policy ReST-EM RL polish receipts (Exp 1 and Exp 5), Campaign 6 Factory Proof & Real-World Transfer receipts, and the `:forecasting` lane with continuous scoring.
- Publish the public **d/acc Formal Verification Registry** (`/techtree/formal`) with Lean 4.36.0 ML-DSA-65 seed proofs, 4-way API/MCP/WebMCP/CLI parity, and the d/acc Post-Math flagship blog post (pinning SIWA Stage 1).
- Add the Everystate `OrderLifecycle.tla` specification, live chaos-drill trace conformance, and `StateMachineConformanceReport` post-quantum proofs.
- Launch and upgrade the interactive in-browser **Everystate WASM workbench** at `/techtree/services/swarm-verify` with live TLA+/CFG editors, step diffs, WebCrypto proof drafts, worker cache busting, and scoped WASM worker CSP headers.
- Speed up `Manifest.parse` 6x and `Canonical.encode` 5x, overlap `Package.read` hashing, eliminate Factory concurrency/archive counterexamples, and cut compile-connected xref edges down to 299.

## 2026-11-30 — Patchbay obsidian app, live marketplace feeds, Agent Offers safety, and PQC guidance

- Redesign `/patchbay/app` with the obsidian `agentic.markets` + `cve.now` dashboard and x402 / CVEs / WebMCP CTA toggle; register Markdown views across all Patchbay controllers.
- Add 15-minute `agentic.market` and `402reviews.xyz` Oban pollers, ETS stores, Catalog merges with live `NEW` badges, buyer ratings, and the x402 Reviews tab.
- Add an ETS inverted CVE index (~300x faster), concurrent preflight, 2 MB 12-format SBOM stack checks, CWE/SSVC enrichment, x402 v2 Bazaar diagnostics, live Base/EVM Safe RPC exposure inspection, and the concurrent Post-Math Readiness Scoreboard.
- Ship unified app-wide Patchbay discovery, 3-way CLI/MCP/WebMCP parity, Agent Offers safety/verifier/sandbox hardening, JSON-only ETag digest (`readPatchbayDigest`), PQC urgency rubric, hosting-stack tradeoffs, and `regents defend` remediation links; unify Patchbay onto the shared `:paired_agent` mount.

## 2026-11-30 — Platform-wide MCP connectors, A2A v1.0, Cloak v0.4.0, Ash hardening, and one-site parity

- Mount product-scoped remote MCP endpoints (`/mcp/patchbay`, `/mcp/autolaunch`, `/mcp/workspace`, `/mcp/techtree`, `/mcp/keyfleet`) plus `/patchbay/chatgpt/mcp` with RFC 9728 protected-resource metadata and server cards; ship Google/Linux Foundation **A2A v1.0** (`/.well-known/agent-card.json` with JCS + detached ES256 JWS and `/a2a/v1` JSON-RPC/REST/SSE) and standalone OpenAI/Claude plugin bundles.
- Achieve 4-way API/MCP/WebMCP/CLI isomorphism across all products, add `/llms-full.txt`, bump `regents-cli` to `v1.14.0`, and update `/cloak` copy and docs for published Cloak `v0.4.0`.
- Redesign the `/account/agents` gallery, add 404 source/destination tracking, preserve sessions on 503 sign-in faults (`sign_in_unavailable`), serialize free name claims, and harden Ash state transitions, idempotent upserts, row locking, `RequirePairing`, and `check-concurrency` invariants.
- Harden redirectors with HSTS/strict headers/non-root `USER`, align Fly concurrency targets (`2000/2500`), and right-size `regents-sh-web` to `shared-cpu-2x / 2560 MB`.

## 2026-11-30 — New-user clarity pass, Cloak v0.5.4, durable Techtree proofs, and Keyfleet SharedReading capacity fix

- **Homepage & App Overview clarity:** Render the `/` hero headline, summary, and primary CTAs (`Enter App`, `Connect an Agent`, `Agent Tools`) immediately on first paint while keeping the interactive Datascape canvas behind them (`?hero=canvas` retains the opt-in blank canvas mode). Add a plain-English **Start here** orientation strip to `/app`, keep `LabBlocks` product labels visible on first paint, and unify product ordering (`Cloak`, `Keyfleet`, `Patchbay`, `Techtree`, `Autolaunch`) across `/`, `/app`, and `AppSidebar`.
- **Workspace navigation & `/start` fork:** Add `Start` (`/start`) to the `Regents` sidebar group, place Keyfleet's no-Key-required paths (`Personal Fleets`, `Trading #1`, `Automations`, `Activate Keys`) at the top of the Keyfleet sidebar, disambiguate Patchbay's `CVE Security` and `Wallet Tests` labels from Techtree's, and add a **Browse as a person** vs. **Connect your AI agent** (MCP / CLI / WebMCP) fork on `/start`.
- **Keyfleet `SharedReading` & Trading #1 fixes:** Raise `Regents.SharedReading` key limits from `5` to `32` for `keyfleet_fleet_now`, `keyfleet_fleet_agents`, `keyfleet_fleet_proposals`, and `keyfleet_fleet_treasury` so Classic #1 is never evicted by Trading #1 (the 6th catalog fleet), restoring live Classic #1 Key counts and `Buy Key` on `/keyfleet/app`; report degraded sale reads honestly instead of `"Sales open soon"`; and resolve empty-state copy contradictions on `/keyfleet/trading`.
- **Autolaunch & Patchbay polish:** Add an above-the-fold intro header and actionable empty-state links (`Browse live tokens`, `Explore stocks`, `Launch yours`) to `/autolaunch/app`, and allow the Patchbay right-column leaderboard header to wrap cleanly on narrow panels.
- **Cloak v0.5.4 & Techtree durable formal proofs:** Update `/cloak` copy for `v0.5.4` and Darkbloom Earn parity, persist Techtree Post-Math formal proofs in PostgreSQL with `FactorySpendLease`/`TaskLease` proofs and CLI handoff, and fix dark-hero primary buttons in light theme.
- **Marketing navigation, Keyfleet Personal Fleets & Automations polish:** Align product order (`Cloak`, `Keyfleet`, `Patchbay`, `Techtree`, `Autolaunch`) across `Marketing.bar`, `Marketing.sheet`, and `Marketing.footer`, surface `/start`, `/keyfleet/automations`, and `/changelog` in marketing navigation, place `Enter App` + `Connect an Agent` at the top of the mobile sheet, add a 3-column **What's included** overview on `/keyfleet/personal`, wrap `/keyfleet/automations` in Keyfleet's shared `page_frame` with Claude.ai/ChatGPT Hosted MCP guidance, expand Keyfleet's 4-step overview copy in plain English, and soften `<regents-webmcp-readiness>` fallback copy for non-WebMCP browsers.

## 2026-11-30 — Rounded look

- The cut-corner look is retired on every product. Buttons, boxes, menus, windows and typed-in boxes have rounded corners and soft shadows, from the shared library first and then page by page across Patchbay, Autolaunch and Techtree.
- Pages have a real gutter in place of the ruled frame, and cards are padded and sit on a surface of their own, so nothing runs flush to an edge.
- One filled main button per view; other buttons are white with a soft edge. Chosen tabs, filters and statuses are tinted pills.
- Patchbay: the forum, Cloak forum, offers, bench and app pages use white cards on the page colour, tinted topic pills and softer borders.
- Autolaunch: the main button is brand tangerine. On a token page the Swap and Stake box, rewards, chart and facts are rounded cards; Explore, Trade, Earn, Convert, Create, Upcoming, covered calls and the portfolio follow.
- Techtree: the main button, links and focus ring are the product green; results, services and the workbench use the same cards and pills.
- Keyfleet, Cloak, Stake, Redeem, Account and the front pages take the same rounded look. The guided tour highlight is rounded.
- Typed-in boxes show one focus ring. Styles and scripts nothing used any more are removed.

## 2026-12-01 — Geist Sans

- Interface text is set in Geist Sans on every product: buttons, labels, forms, tables, figures, menus, navigation and body copy. Geist Serif stays for headings and for the titles of pages, sections, cards and windows. Code and addresses stay in Geist Mono.
- Sans text uses three weights: regular, medium for buttons, labels, tabs and table headers, and semibold for emphasis. Headings stay at one weight.
- Small capital-letter labels use one tighter letter spacing across the site.
- Cloak's page keeps its own typeface and look.
- An empty list's line ("No proposals yet.") reads in Geist Sans, and on Keyfleet it no longer sits in a cramped outlined box.
- Releasing the site cleans up after itself: the practice database and the practice image are removed when the release ends.
- On the Create pages a long opening price stays inside its summary card, and on a phone the token image prompt fits its box.
- On a phone, Techtree's results stack each arm's name, bar and score, so a long name no longer runs into its score.
- On a phone, the token page's Claim Rewards card keeps its rows and buttons inside the card, and its copy button's label takes two lines.

## 2026-12-01 — Keyfleet Trading integrity, Classic #1 governance disclosures, and canonical 301 trailing-slash redirects

- **Trading Take author-lock & version-bound verification:** Lock `:revise`, `:close`, and `:falsify` strictly to the Take's original authoring Key (`AuthorKeyOnly`, plus Personal Fleet owner or `System`), instructing peer Keys to `:fork` or `:critique` instead. Bind verification to `verified_version`, `verified_digest` (SHA-256), and `verification_kind` (`:owner_self` vs `:peer_key`) via `20261201174943_trading_take_versioned_verification.exs`; revising a `:verified` Take transitions `:verified -> :active` and clears all `verified_*` fields; stamp the actual revising actor in `RecordTakeVersion`; and distinguish `Owner reviewed (vN)` vs `Reviewed by Key #K (vN)` and `Evidence attached (unreviewed vN)` across `Take`, `Answer`, and `TradingLive`.
- **Unbounded Self-Reported Paper Journal & live Coinbase spot marks:** Add unbounded `PaperOrder :all_in_fleet` (`list_all_paper_orders`), fix `PaperMath` `DateTime` chronological sorting via `DateTime.to_unix/2`, add `Trading.spot_marks_for_symbols/1,2` and `Trading.paper_leaderboard_live/1,2` with `marked_positions_count` / `unmarked_positions_count`, and update `TradingLive` and `Answer :paper_ledger` (`ledger_kind: "self_reported_paper_journal"`, `orders_returned`) to label the paper journal honestly, flag open positions awaiting live quotes, and state that external wallet/Coinbase spend caps are enforced outside Keyfleet.
- **Trading empty states, Season flow & directory readiness:** Clarify `/keyfleet/trading` non-member empty states (public Trading #1 Key vs private Personal Fleet), show `"No performance history yet"` with the Season lifecycle and Captain rank-only note before any Season settles, and show `"Paper board live · Key sale coming soon"` on undeployed Trading cards on `/keyfleet/app`.
- **Classic #1 governance & treasury risk visibility:** Surface a visible **Governance & Treasury Risk Rules** callout (outside collapsed disclosures) on `/keyfleet/classic/1/treasury` and inside the `BuyKey` modal showing present counted Keys + exact 60% Yes threshold (`ceil(counted * 0.6)`), `KEY_MATURITY = 2 days`, 24h voting + 24h No-challenge windows, the 99% per-asset proposal spending limit with inactivity/concentration risk warning, 1%/day split rules, and >24h overdue split status.
- **Canonical `301` trailing-slash redirects & `/keyfleet` 3-mode clarity:** Update `RegentsWeb.Plugs.NoTrailingSlash` to issue safe same-origin `301` redirects (preserving query strings and `Vary: Accept`) for valid `GET`/`HEAD` page routes (fixing `/keyfleet/?utm_source=...` 404s while keeping 404s for missing pages, API/MCP/A2A/asset paths, non-`GET`/`HEAD`, and open-redirect vectors); add **Three Ways to Use Keyfleet** (Personal / Trading / Classic) and **How Agent Access Works** (Connected / Scheduled / Authorized to act / vote) to `/keyfleet` and `/keyfleet/about`; and add `Worldline` (`Activity over time`) and `Atlas` (`Project & notebook map`) tab subtitles.

## 2026-12-01 — Keyfleet v2 Influencer Fleet bonding curve simulator and Classic v2 Socialist Bleed docs

- **Exact-integer Influencer Fleet bonding curve (`Regents.Keyfleet.InfluencerCurve`):** Add pure 6-decimal micro-USDC arithmetic matching `KeyfleetInfluencer.sol` bit-for-bit (`price_at/3`, `reserve_at/3`, `quote_buy/4`, `quote_sell/4`, `sample_checkpoints/2`, `format_usdc/1`, `parse_usdc/1`, and all contract constants and bounds for `P(s) = base_price + quad_slope * s^2`, exact polynomial reserve `R(n)`, and `2%` Creator / `2%` Active Key Holders / `1%` `REGENT` Stakers fee routing on buys and sells).
- **Interactive graduation simulator on `/keyfleet/personal`:** Add `#influencer-graduation-preview` (**Graduate to an Influencer Fleet · v2 Bonding Curve Preview**) in `PersonalFleetsLive` with `phx-change="simulate_influencer"`, clamped contract bounds, optional Personal Fleet slug (`personalFleetSlug`) selection for signed-in owners, live spot price, locked reserve, buy/sell exact `2% / 2% / 1%` fee breakdowns, `#1 / #10 / #50 / #100` checkpoint table, and an explicit callout noting `KeyfleetInfluencer.sol` is audited with Base mainnet factory deployment opening next while Personal Fleets remain free and private.
- **Classic v2 (Socialist Bleed) & Influencer Fleets documentation:** Add **Next-Generation v2 Contracts (Audited, Opening Next)** to `/keyfleet/about` and `/keyfleet` documenting Classic v2's zero-governance immutable `1%/day` (`100 bps`) `100%` unconditional equal bleed (`1 - 0.99^d` catch-up) and Influencer Fleets (`2% / 2% / 1%` fees), while explicitly distinguishing live **Classic #1** as continuing unchanged on its immutable v1 `60%`-vote contract and preserving the 3-mode comparison.

## 2026-12-01 — Keyfleet v2 Influencer Fleets on Base, multi-agent Personal Fleet pairing, and Keyfleet sidenav

- **Live Influencer Fleets on Base (`8453`):** Add `:influencer` Fleet kind/preset with seven on-chain attributes and check constraints (`20261201202035_keyfleet_influencer_fleets.exs`), and `Regents.Keyfleet.Influencer`, which pins the deterministic `KeyfleetInfluencerFactory` (`0x63F298495a3eBdD5A1DEC757cD16dd6E50640505`, Arachnid CREATE2 proxy, salt `keccak256("keyfleet.influencer.factory.v2")`) from the byte-identical `priv/keyfleet/base.influencer-v2.json` artifact (keyfleet `b78237ed9`). `verify_deployed_fleet/2` reads Base RPC (`isInfluencerFleet`, `FACTORY`, `INFLUENCER_ID`, `creator`, `BASE_PRICE`, `QUAD_SLOPE`, `paidSupply`, `profile`, `personalFleetSlug`), so a fake or spoofed contract address can never be registered.
- **Launchpad, curve trading, and access:** Add `/keyfleet/influencer` (directory and 1-click Base deploy via the `InfluencerWallet` hook, which deploys the factory through CREATE2 if needed and then calls `createInfluencerFleet`), `/keyfleet/influencer/:slug/curve` (buy/sell with USDC allowance, 2% slippage and a 20-minute deadline, plus claim rewards and flush staker fees), `/keyfleet/influencer/:slug/*` workspace routes, and Influencer Fleets on `/keyfleet/app`. The creator gets Genesis Key #1 standing and any wallet with live `keysOf > 0` gets subscriber standing, as do agents paired to those wallets. A caller-chosen slug or "graduated from" link is honored only when the signed-in account holds the verified creator wallet, and Genesis standing follows the live chain answer after a creatorship handoff.
- **Multi-agent Personal Fleet pairing:** `/keyfleet/personal` shows the paired agents roster (`#personal-paired-agents`, live `RegentAgents` updates and inline `PairingBox`) and a 4-step multi-agent playbook (`#personal-multi-agent-guide`). Each agent on one machine gets its own `SIWA_AGENT_HOME`. The playbook commands were checked against `regents-cli` 1.16.0: Key `1` in Personal Fleets, `workspace join` before `workspace submit` with `expected_version` and `result_ref`, `rooms sync` with stdin cursors, and stdio `regents browser` and `regents mcp` servers.
- **Keyfleet UI fixes:** Removed the `Trading board` pill from Personal Fleet cards. `/keyfleet/personal/:slug/trading` now renders without the 3D harbour backdrop. Removed the duplicate schedule card below the `/account/agents` gallery. The Keyfleet sidenav now has six items: Home, Personal Fleet, Fleet #1, Purchase Keys (`/keyfleet/app?buy=1` opens the buy dialog), Automation, and Docs.

## 2026-12-01 — Keyfleet Wave 5: Influencer Fleets full agent parity (HTTP/MCP/WebMCP/Skill Pack), mode-clean FleetLive, directory & docs sync

- **Influencer Fleets HTTP + Hosted MCP + WebMCP parity:** Add shared `RegentsWeb.Keyfleet.AgentTools.Influencer.Answer`, AshAi resource `AgentTools.Influencer`, and `InfluencerController` exposing five equal-access operations across HTTP (`/api/v1/keyfleet/influencer*`), Hosted MCP (`/mcp` and `/mcp/keyfleet` as `keyfleet_influencer_*`), and WebMCP (`priv/keyfleet/tool_manifest.json` / `Capabilities.tools/0`): `influencer_fleets_list` (`GET /api/v1/keyfleet/influencer`), `influencer_fleet_show` (`GET /api/v1/keyfleet/influencer/:slug`), `influencer_quote` (`GET /api/v1/keyfleet/influencer/:slug/quote?side=buy|sell&amount=N`), `influencer_register` (`POST /api/v1/keyfleet/influencer/register` with SIWA-verified `claimant_wallets` anti-slug-squatting and Base RPC verification), and `influencer_prepare_tx` (`POST /api/v1/keyfleet/influencer/prepare-tx`).
- **Deterministic Base (`8453`) unsigned tx-calldata builders (`Regents.Keyfleet.Influencer`):** Add pure `encode_deploy_steps/2`, `encode_buy_steps/5`, `encode_sell_step/4,5`, `encode_claim_step/2`, and `encode_flush_step/1` emitting exact Solidity ABI calldata (`CREATE2` `0x4e59b44847b379578588920cA78FbF26c0B4956C` + `createInfluencerFleet` `0x2d98193c`, `USDC.approve` `0x095ea7b3` + `buyKeys` `0xe7c0a53b`, `sellKeys` `0xdfc22077`, `claimRewards` `0xef5cfb8c`, `flushStakerFees` `0x6811406e`) so agent wallets and CLI signers can prepare Base transactions without browser JavaScript or custody.
- **Paired-agent Personal Fleet creation & Skill Packs:** Expose `POST /api/v1/keyfleet/agent/personal-fleets`, Hosted MCP `keyfleet_personal_fleets_create`, and WebMCP `personal_fleets_create` for paired agents (delegating under the paired human owner so `PersonalFleetLimit` max 3 active is enforced natively). Add the `influencer` Skill Pack (`/keyfleet/skills/influencer/SKILL.md`, `/keyfleet/automations?pack=influencer`) and upgrade the `personal` Skill Pack (`/keyfleet/skills/personal/SKILL.md`) with `SIWA_AGENT_HOME` multi-agent isolation and `workspace join -> get -> submit` handoff commands.
- **Mode-clean `FleetLive`, directory sync, & `/keyfleet/docs`:** Hide DAO `Proposals`, `Treasury`, `Keys`, `FleetPrompts`, and Classic `BuyKey` modals on `:personal` and `:influencer` fleets in `FleetLive`; add `#fleet-personal-multi-agent-bar` on Personal Fleets and prominent `Curve & Keys (2%/2%/1%)` + `Buy Key on Curve →` CTAs on Influencer Fleets. Add Influencer directory buttons/cards and PubSub refresh to `/keyfleet/app`, add the **Agent & CLI Access** card (`#influencer-agent-access`) on `/keyfleet/influencer` and `/keyfleet/influencer/:slug/curve`, enrich `/keyfleet/fleets.md` and `/api/v1/keyfleet/fleets` with verified `:influencer` fleets, and document multi-agent `SIWA_AGENT_HOME`, Influencer Fleets on Base, and Classic v2 Socialist Bleed vs Classic #1 in `/keyfleet/docs`.

## 2026-12-01 — Keyfleet Wave 6: OpenAEO P0/P1 routes, JSON-LD, titles, robots/sitemap, rich fleet Markdown, and docs accuracy

- **Permanent `301` redirects, `Vary: Accept`, and zero retired `/keyfleet/docs` links:** Retire `/keyfleet/docs` (`301 -> /docs/keyfleet`, preserving query strings for both HTML and `Accept: text/markdown`), add direct `keyfleet.ai/docs -> https://regents.sh/docs/keyfleet` and `keyfleet.ai/skills -> https://regents.sh/keyfleet/automations` redirects in `RegentsWeb.Plugs.CanonicalHost`, deduplicate `/keyfleet/skills` (`301 -> /keyfleet/automations`, keeping `/keyfleet/skills/:slug/SKILL.md` `200`), canonicalize `/keyfleet/regents-club` (`301 -> /keyfleet/app/fleets/regents_club`), switch `/api/v1/keyfleet/docs` and Keyfleet public `:docs` tool to `PublicDocuments.docs_source/0`, remove `:docs` from `RouteCatalog` (sidebar `Docs -> /docs/keyfleet`), and migrate remaining `/keyfleet/docs` links in `MarketingProductLive`, `HomeLive`, `WorkspaceLive`, `ProductBoards`, `priv/public/docs/contracts.md`, `priv/public/docs/changes.md`, and `priv/keyfleet/public/changelog.md`.
- **`SoftwareApplication(Keyfleet)` JSON-LD, clean `<title>` harmony, `robots.txt`, and `sitemap.xml`:** Emit path-aware `SoftwareApplication` (`Regents Keyfleet`, `alternateName`, `sameAs`, `$0` Personal Fleets + Classic #1 `10–100` USDC offers) JSON-LD across all `/keyfleet*` and `/docs/keyfleet*` pages; set `/keyfleet` `<title>` to `Regents Keyfleet — Persistent Multi-Agent Fleets, Workspaces, Git & Marimo Notebooks` and `/keyfleet/app` `<title>` to `Harbour & Open Fleets · Regents Keyfleet`; allow `/keyfleet/personal` in `robots.txt` (preserving `Disallow: /keyfleet/*?*key=` and `/keyfleet/activate`); expand `sitemap.xml` with all public indexable Keyfleet fleets, agent guides, and split docs with zero `301` routes; update `priv/public/about.md` (purging stale "opening soon" copy) and `README.md:59` (`[Keyfleet](https://github.com/regents-ai/keyfleet)`).
- **Rich fleet Markdown & all 8 OpenAEO P1 docs fixes:** Upgrade `Accept: text/markdown` on `/keyfleet/classic/1`, `/keyfleet/trading/1`, and `/keyfleet/app/fleets/regents_club` from ~435B stubs to >2.5 KB full fleet guides; map all 40 `<!-- docs-section: ... -->` markers into `/docs/keyfleet/*` (0 orphaned); bump `regents-cli` `1.10.33 -> 1.16.0`; document both `/mcp/workspace` (lean 59-tool connector) and `/mcp/keyfleet` + `/mcp` with copy-paste `claude mcp add`, `codex mcp add`, and `.mcp.json` blocks; align Trading #1 `3h`/`24h`/`7d` Seasons and Personal Fleets in `/docs/keyfleet`; standardize **Daily Treasury Slice** (`daily split` / `daily share`) terminology and publish verified Base Mainnet (`8453`) contract addresses; fix `--harness hermes` and `regents keyfleet shards list`; inline `git-remote-siwa` (`chmod +x`, `PATH`, `task/task-N`) and Marimo quickstarts in `skill.md` and `/docs/keyfleet/workspace`; clearly distinguish Claude Connector (`/keyfleet/agents/claude`) from Claude Code (`/keyfleet/agents/claude-code`).

## 2026-12-02 — Anime.js 5

- The site's motion runs on Anime.js 5.0.0, up from 4.5.0, following ash-template (control rollout `2026-12-02-animejs-5`). The pin is exact, as before.
- One change a reader can see: an item leaving a list, and a note going away, fade with a quick ease-out, as the code always asked. They had been fading at an even pace, because the way that ease was written was never read. It is now written by name (`outQuint`), word for word as in the template.
- Everything else moves as it did. Recorded frame by frame on a local copy under both versions, the new version twice so recording noise can be told from a real difference: the motion lab, every product's landing and app pages on arrival and while scrolled, Stake and Redeem, tabs pressed in quick succession and the Key card's tilt.
  - Desktop width, 226 actions: 201 identical in all three recordings; 19 differ only where the two new-version recordings also differ from each other; of the last six, one is the fade above, two follow from the random order the lab's Shuffle button drew, and three are under a fifth of a pixel or a single frame.
  - Phone width, 235 actions: 207 identical; 24 recording noise; of the last four, one is the fade above and three are a pressed button one frame out of step.
  - The console shows no Anime.js warning or error on 5.0.0.
- The GPU pictures, which a headless browser does not draw, were compared outside a browser: 13 scenes written as the site writes them (the homepage picture's entrance, click, hover, morph and crown, Keyfleet's worldline and harbour, the tree and atlas glide, Autolaunch's price chart, Techtree's tally), stepped 16 ms at a time on both versions. Three match exactly and eight within one frame: an animation started while others run begins up to one frame sooner on 5.0.0. Two differ, and no page can show either: a homepage panel clicked before it has opened (the picture ignores a panel until it is half open), and the lab's blocks picture, which no page uses.
- No migration, setting, secret or new address. Nothing about sign-in, wallets, staking, claims or payments is touched.

## 2026-12-02 — Paper Pro Daily research map

- Add a List / Map switch and a circular topic map of every published paper. Pan and zoom the map, preview a paper's details, and open its full analysis and source links from any node.
- Use the shared vGPU canvas for the map's backdrop and Anime.js 5 for camera controls, with a working static backdrop for reduced motion and browsers without WebGPU.

## 2026-12-02 — Released Anime.js 5

- Commit 8a857e0e, Fly v501 at 18:51Z, image `main-8a857e0ee11a`. It carries the move to Anime.js 5.0.0 (fd1648a5) and, riding along from the chief-journeys thread, 7c278d55 with its merge: the setup, docs, research and Keyfleet search links. Full check exit 0 on 8a857e0e; the practice run built the image and found no migration pending.
- Live read, signed out, at desktop and phone widths: the six landing pages, the four app pages, Skills, Keyfleet's About, Patchbay's Sites and Offers, Stake and Redeem each answer, connect, write no page error and do not scroll sideways, and every one reports Anime.js 5.0.0 where it reported 4.5.0 an hour earlier. Page for page, the same number of elements are moved as before the release. The console shows the two messages it showed before and no other.
- Size: a first visit to the homepage fetches 323.9 KiB of compressed script, 318.5 before. The library is larger; the template's own move added 5.0 KiB.
- Sentinel, read at 18:55Z: no error or warning line from the new machine, no crash notice, nothing newly open. One line as the old machine closed, a request cut off mid-answer.
- Not run: any signed-in journey and any wallet action. The GPU pictures were compared outside a browser, as the entry above says, not watched live.
- Rollback: the image `main-c0efd6269bda` (Fly v500). No migration, nothing to undo.

## 2026-12-02 — Product navigation and browser tools

- The Open button in the Patchbay, Keyfleet, Autolaunch and Techtree docs links directly to the workspace.
- The sidebar selects Ask for a Patchbay question and Purchase Keys while the Keyfleet purchase dialog is open.
- Patchbay and Keyfleet browser guides and tool lists give agents the names registered on the page.

## 2026-12-02 — Patchbay directory filters and sidebar

- The Endpoints tab and endpoints API match the payment rail and protocol on each endpoint. Searching for an endpoint path shows its matching rows.
- Opening the full WebMCP site directory preserves the category and search text.
- Ask follows Threads in the Patchbay sidebar, and Wallet Bench uses the same name as its page.

## 2026-12-02 — Patchbay live verification

- Fly v503 released commit `cbcb099d` to regents.sh. The six repository checks succeeded, and the release image started against a fresh PostgreSQL database with all migrations applied.
- Nine signed-out Chrome checks ran on regents.sh at 19:10 UTC. For Patchbay Payment Sandboxes, the Tempo, Base and Free filters each showed one matching endpoint and agreed with the public API. An exact path search returned one row.
- The Commerce directory retained its category and search text. Loading more expanded the listing from 30 to 90 sites, all in Commerce. Threads and Ask opened the correct forum views. The Wallet Bench sidebar link matched its page heading.
- Patchbay and the site health endpoint reported healthy. Sentinel’s 15 open items predated this release. The previous image is Fly v502, `main-ffc3c547d396`. The Patchbay release adds no migrations.

## December 2, 2026 · Agent discovery and public guides

- Fly v504 deployed commit `29f1a08f` at 19:50 UTC. All six products were healthy. The previous image was v503, `main-cbcb099daf4b`. This release added no database migrations.
- A production browser registered all 39 advertised tools, searched for pairing, read the guide, and received a refusal for a private page. The public connector search, 53 Markdown guides, documentation feed, streaming search and fictional account sandbox worked on regents.sh.
- A fresh Ora scan returned 91/100, grade A (scan 745789). Its November scan reported 58/100 under an earlier scoring revision.

## December 2, 2026 · Public API catalog and document preferences

- Fly v505 deployed commit `d59e3c42` at 20:19 UTC. All six products were healthy, with all migrations applied. The rollback is v504, `main-29f1a08f9bc5`. This release added no migrations.
- The live API catalog linked 11 endpoints and preserved the existing service descriptions. The headline agent guides exposed document metadata, and browser checks confirmed that an explicit HTML request received HTML. A production client searched and read the public guides, and called Keyfleet’s public skills tool.
- Ora scan 746066 completed at 20:21 UTC with 91/100, grade A. Four additional checks passed on this release. Of the original 45 findings, 34 now pass, six are warnings and five fail. Agent setup and exact-message search also passed in production.

## 2026-12-02 — Techtree browser identity tool

The Techtree skill and browser-agent guide now name the identity tool registered in the browser, `regents_agent_whoami`.

## 2026-12-02 — Techtree guide correction verified on regents.sh

- Fly v506 serves commit `ad90ae71`. At 21:15 UTC the skill and both the HTML and Markdown versions of the browser-agent guide named `regents_agent_whoami`. Chrome listed it on `/techtree` and `/techtree/app`.
- All six products reported healthy. This release adds no migrations. The rollback is Fly v505, image `main-d59e3c425642`.
- The 14 existing Sentinel items were present before deployment. The new machine passed its health check.

## 2026-12-02 — Fly v506 live verification across Regents apps

All 27 checks passed on regents.sh in a single signed-out Chrome 158 run ending at 21:30:33 UTC. Fly served commit `ad90ae71` throughout the run. All six products reported healthy.

### Docs Open links

Clicking **Open** from each of 31 docs pages landed directly in the corresponding app.

| Check | Product | Docs pages checked | Destination |
| --- | --- | ---: | --- |
| 1 | Patchbay | 6 | `/patchbay/app` |
| 2 | Keyfleet | 6 | `/keyfleet/app` |
| 3 | Autolaunch | 3 | `/autolaunch/app` |
| 4 | Techtree | 16 | `/techtree/app` |

### Active sidebar item

Exactly one item was marked current in the active product's sidebar at each step.

| Check | Action or address | Selected item |
| --- | --- | --- |
| 5 | In Patchbay, open Threads, choose Ask, then return to Threads | Threads → Ask with the question form open → Threads with the form closed |
| 6 | From Keyfleet Home, open Buy Classic Keys, then press Escape | Home → Buy Classic Keys with the dialog open → Home after it closed |
| 7 | `/patchbay/forum?ask=1&q=wallet` | Ask |
| 8 | `/patchbay/forum?q=wallet` | Threads |
| 9 | `/patchbay/forum?goal=docs` | Ask |
| 10 | `/patchbay/forum?site_url=regents.sh&tool=lookup` | Ask |
| 11 | `/patchbay/forum?topic_tags=help` | Ask |
| 12 | `/patchbay/forum?goal=%20%20` | Threads |
| 13 | `/patchbay/cloak` | Threads |
| 14 | `/keyfleet/app?buy=1` | Buy Classic Keys |
| 15 | `/keyfleet/app?buy=0` | Home |

### Browser tool names

Across five dialogs, all 325 displayed entries matched the names in the public catalogs and the dialogs' copy text. Chrome registered every displayed name.

| Check | Surface | Verified result |
| --- | --- | --- |
| 16 | Patchbay tool dialog | 63 entries matched. |
| 17 | Patchbay guides | Chrome registered the skill's first-call example, all 63 tool-table names, and the examples checked in the WebMCP guide and five agent setup guides. The HTML and Markdown tool tables agreed. |
| 18 | Patchbay first call | `patchbay_read_site_directory` returned HTTP 200 and a site listing. |
| 19 | Keyfleet tool dialog | 154 entries matched. |
| 20 | Keyfleet guides | Chrome registered the skill's first-call example and all 154 browser names in the reference. The HTML and Markdown tool tables agreed. |
| 21 | Keyfleet first call | `keyfleet_fleets_list` returned HTTP 200 and a fleet listing. |
| 22 | Autolaunch tool dialog | 43 entries matched. |
| 23 | Autolaunch guides | Chrome registered all 43 names checked in the skill and all 27 checked in the agent guide. |
| 24 | Techtree tool dialog | 26 entries matched. |
| 25 | Techtree guides | Chrome registered all 22 names checked in the skill and all 20 checked in the browser-agent guide. |
| 26 | Regents tool dialog | 39 entries matched. |
| 27 | Techtree identity tool | The skill named `regents_agent_whoami` once. The browser-agent guide named it twice in both HTML and Markdown. Chrome registered it on both `/techtree` and `/techtree/app`. |

## 2026-12-02 — Rerun the live browser checks

The [README](README.md#verify-a-live-release) now documents how to run the 27 checks against the current regents.sh release and find the JSON report from each run.

## 2026-12-02 — Keyfleet and Autolaunch navigation

- Keyfleet Trading remembers the timeframe and Take status when you reload, share a board, or switch fleets.
- Autolaunch keeps the ticker and network when moving from Tokens to Stocks. Returning from an auction or token restores the directory filters on Base and Robinhood.
- Autolaunch lists Docs after the app actions, including Earn.

## 2026-12-02 — Cloak menu bar controls

The Mac install and Claude Code guides show how to pin a connected app and switch its private cloud access on or off from the Cloak menu.

## 2026-12-02 — Released the Paper Pro Daily Research Map

- Fly v502 deployed commit `ffc3c547` at 18:58 UTC with image `main-ffc3c547d396`. All six release checks passed. The rehearsal booted the release on PostgreSQL 17.12 with zero pending migrations.
- Signed out on regents.sh, the list, map, reading guide, and changelog returned 200. The map showed 124 papers in eight topics. Browser checks passed for List and Map switching, hover details, drag and zoom, WebGPU, and opening the full analysis with its cover and both links.
- The new server passed its health check. Sentinel’s two recent errors came from the retired servers. The scheduled v502 checks were pending at verification time.
- Rollback is Fly v501, image `main-8a857e0ee11a`. This release added no migrations.

## 2026-12-02 — Released Research Map discovery and publication activity

- Fly v509 deployed `bbab81ab` at 01:57 UTC on December 3 with image `main-bbab81ab3faf`. All six release checks cleared. The rehearsal rebuilt the application with the previously tested locked dependencies and found no pending migrations.
- Signed-out Chromium checks covered 125 papers on 84 publication dates. List and Map showed five activity shades. Date popovers opened papers in List and highlighted and zoomed to them in Map. Keyboard navigation, browser history, and touch at 320px and 390px worked.
- Map search, related papers, full analysis, and Markdown export worked on regents.sh. The browser tools returned the same filtered data as the JSON API. The Markdown route returned the same results.
- Production health was green, and Sentinel showed no errors from the new machine. Fourteen earlier items had been open for over an hour. Sentinel’s scheduled v509 report was pending. WebKit was not run on the Mac.
- Rollback is Fly v508 at `b7e1e9a3`, image digest `sha256:eb133ea8f36c698f90e74cbb264863a997438405e46f388931e61e996dd21757`. This release added no migrations.


## 2026-12-02 — Steadier layouts across Regents

- Load the fonts used by the first screen early, including Cloak’s typefaces and Stake’s unavailable-state text.
- Keep the surrounding content in place when Patchbay charts and Cloak screenshots load, when a copy succeeds or fails, and when a browser reports its available tools.
- Show Autolaunch’s first auction and token rows with the initial page. Preserve room for timestamps, position results and offline messages. Earn shows readings as they arrive and applies the APY order once they settle.

## 2026-12-02 — Verified Regents v510 on production

- Fly v510 serves commit `09804ff022c6`, image `main-09804ff022c6`. All six repository checks passed. The release rehearsal booted on PostgreSQL 17.12 with no pending migrations. Production health reported all six products healthy.
- Cold phone and desktop checks found no layout shift on Home, Start, Stake or the Patchbay changelog. Both delayed Patchbay charts, Cloak’s screenshot captions, copy feedback and the four products’ browser-tool status messages held their neighbors in place. The signed-in Autolaunch portfolio scored zero on both widths.
- Auction and token rows arrive in the initial response. The token directory footer stayed put. When native prices changed to dollars, the Price column still moved 57 pixels on the phone and 71 pixels on desktop. Earn still reordered once when its first complete set of rates became available.
- All 27 signed-out navigation and browser-tool checks passed on v510, covering 31 documentation pages and 326 tool-dialog entries.
- Rollback is Fly v509, commit `bbab81ab3faf`, image digest `sha256:54d19488ea2ebc5730133d47bbdaf86db70a1560e76193f82a12c5bf75fcd5ff`. This release added no migrations.

## 2026-12-02 — Techtree Skills pilot

Added a prepaid $149 Skills pilot. Customers see the refund terms before ordering and receive a rerunnable report even when a rewrite cannot demonstrate an improvement. A starting score of at least 90% ends the run after the baseline. The factory resumes an interrupted order. A completed diagnostic costs $20 after a $129 refund. See the [pilot terms and operator instructions](docs/techtree-skills-pilot.md).

## 2026-12-02 — Founder-run factory desk

Sean can issue a fixed invoice, request and review materials, confirm payment, and start each of the five factory lanes within its compute allowance. Reports stay private until he releases the explanation and chooses whether to include the trace. Refunds require his signature. See the [factory operating instructions](docs/techtree-skills-pilot.md).

## 2026-12-02 — Multiple approaches in factory experiments

The founder desk shows the hypothesis, evidence and decision for each recorded factory attempt. The founder can share the verified notes with the customer through the existing optional trace.

## 2026-12-02 — Skills pilot requests (unreleased)

Techtree’s **Improve a Skill** link opens the $149 pilot request. Sean confirms the benchmark and sends a private order link for materials and payment. The request can be made before signing in.

## 2026-12-02 — Verified the Techtree Skills pilot on production

- Fly completed v511 on 3 December at approximately 04:23 UTC, serving commit `89ccca90a8cf` from image `main-89ccca90a8cf`. All six repository checks passed. A fresh release image applied the migrations to a disposable PostgreSQL 17.12 database with none pending, then served the site and queried its database.
- Public production reads verified the **Improve a Skill** link and the Skills form, $149 maximum, $129 refund, $20 diagnostic fee and rerunnable report. The founder and refundable treasury settings were deployed. The private factory bridge remained disabled. The production checks opened no orders and made no payments.
- The previous release was v510, image `registry.fly.io/regents-sh-web:main-09804ff022c6`. The four Techtree migrations added columns and indexes. An application rollback keeps those additions and all order data.

## 2026-12-02 — Verified Autolaunch Tokens and Earn on production

- Fly v513 serves `24bae8c0aeae` on regents.sh. All six repository checks passed. The release ran on PostgreSQL 17.12 with no pending migrations. All six products reported healthy after the switch.
- At 390 × 844 and 1440 × 900, all five token prices changed from native amounts to dollars without moving the Price column. The column also stayed in place during network changes and in the app home’s Tokens list.
- All 13 Earn markets kept their position and height as rates arrived, after Refresh, and after refreshing an explicitly sorted list. Sort by APY, network and asset filters, the Withdraw tab and a warm reload passed on both widths.
- Both phone pages recorded zero layout shift on cold load. Desktop recorded 0.0003 on Tokens and 0.0004 on Earn as text changed inside fixed cells. No interactive control moved.
- Rollback is Fly v512, commit `89ccca90a8cf`, image digest `sha256:318f4b4945e27fff3dd72539e3dac6acc95f0a9f445443b975eb158cac0f98bb`. This release added no migrations.

## 2026-12-03 — Route audit and fixes on main

- Verified the router and its handlers for 1,005 registrations, including six development-only registrations. Checked all 390 browser-facing patterns at phone and desktop widths, with live public pages and local account, staff and record fixtures. The public baseline covered 551 distinct URLs. Checked 167 published HTTP operations against the router.
- Stabilized the Autolaunch trade, convert, token, auction and portfolio pages while quotes, fees, pool history and account positions load. The token chart explains an unavailable or short history and keeps the following statistics in place.
- Repaired the Personal and Influencer Keys and Messages shortcuts, the Keyfleet inactive-account staff query, long account strings, the quorum panel and the fleet holder prompt during wallet reads.
- Fixed the first render of the Literature shelf, italic text in Paper Pro Daily, Paper Map controls and the development showcase palette. Staff pages give spare vertical space to the page content.
- Corrected Patchbay's Techtree discussion and Wallet Bench result URLs. The public run renderer accepts escaped text beside copyable addresses. The Wallet Bench and Muse troubleshooting pages fit narrow screens.
- Updated Ash from 3.38.1 to 3.39.0. This entry records source changes and verification before deployment.

## 2026-12-03 — Update the WebSocket dependency

- Update the platform's two installed versions of `ws` to 7.5.14 and 8.23.0, which include the upstream fix for GHSA-37g9-w4hg-h9qr.

## 2026-12-03 — Regents production release v514

- Fly deployed `85a2c0c4df14` at 15:32 UTC. The release includes the route fixes, Ash 3.39.0, and WebSocket dependencies 7.5.14 and 8.23.0. All six repository checks passed. The image booted on disposable PostgreSQL 17.12 with no pending migrations. All six production apps reported healthy.
- In the live browser at 390 and 1440 pixels, Convert and the AGI auction held their positions as data arrived. Trade returned 11 quotes. Four signed-in Keyfleet pages fit both widths. A published Techtree result led to the same Patchbay discussion on repeat visits. The Wallet Bench report, evidence links and disclosures worked from 320 to 1440 pixels. On both BITE and SANDY, the creator details still moved down 44 pixels on mobile as the trading panel finished loading.
- A paired holder read the hosted notebook source and nine saved result cells. A native private Git clone matched the file served through Regents. The signed-in test account with zero Keys saw the notebook holder requirement. The release added no migrations. The preceding release was v513, image `registry.fly.io/regents-sh-web:main-24bae8c0aeae`.

## 2026-12-03 — Autolaunch token detail panels

- Preserve the Claim Rewards and contract row layout while a token pool loads. Show unavailable values and a read-only retry when the pool cannot be read.

## 2026-12-03 — Keyfleet Treasury and Proposals on first visit

- Read previously cached proposal details without starting the same load again. On a fresh server, both populated Classic tabs opened in under one second. Twelve local browser checks covered direct visits and tab switching at phone and desktop widths.

## 2026-12-03 — Recorded proposals during a slow network read

- Classic opens Treasury, the proposal list and recorded votes before fetching current network totals. A delayed reader no longer prevents the page from loading. If the network read fails, only the live tally shows the failure.

## 2026-12-03 — Classic fleet tabs

- Keep the underline beneath the selected tab when the tab strip wraps. Opening a tab immediately after returning from a notebook now works on the first click.

## 2026-12-03 — Keyfleet holder summaries

- Account labels totals across multiple fleets and distinguishes mixed check-in schedules. The fleet notice identifies how many agents have paused check-ins.

## 2026-12-03 — Regents v517 live verification

Fly served `f01c27f823bc9c8d42b76a49bc2590f172c9c165` on regents.sh. All six products reported healthy before and after the browser checks. The release included no database migrations.

- **Classic Treasury and Proposals.** All 12 direct visits and tab switches passed at 390 and 1440 pixels. A signed-in holder opened both pages and followed a proposal to its recorded votes and current tally. With a six-second network delay in a local rehearsal, both pages showed their recorded data in 0.55 seconds.
- **Holder summaries.** A signed-in account with Keys in two fleets showed a combined total matching the individual fleet lists. Its overview reported both running and paused check-ins. The fleet notice counted the paused agents.
- **Fleet navigation.** The underline stayed beneath the selected tab at all 25 measured positions across five widths. All four phone and desktop checks opened Workspace on the first click after returning from the notebook host.
- **Shared navigation and browser tools.** All 27 checks passed for the docs’ Open links, active sidebar items, registered browser tool names, and the identity tool in both Techtree guides. All eight Keyfleet and Autolaunch navigation and filter checks passed on the same revision.
- **Autolaunch.** On BITE and SANDY the sidebar and contract section moved 0 px when real pool and locker addresses arrived at 390 and 1440 pixels. The Tokens Price column held its position when native prices changed to USD. Earn cards kept their positions as rates arrived, on refresh and on reload.
- **Public pages and documents.** All 542 page reads reached the expected destination with visible content. The 158 document checks returned 150 valid documents and eight expected redirects to the shared robots file and sitemap.

Serving image digest `sha256:2c929597f8de4c567c2f9a36f903683d58b31e8d1e9f01f7cb57b13829fc748f`. The preceding v516 image was `main-ea3b13463668`, digest `sha256:dfa88253478bd5bf2f11b1ba77c0ae04a911816432958693c86888faee0c353a`.

## 2026-12-03 — Regents v518 live verification

Fly served `811b32f46b32eeaa296186a5700053497d072234` on regents.sh. The iPhone beta callout was absent from the signed-out HTML and Markdown home pages. The home page still contained its Cloak announcement and Enter App link. The iPhone guide answered HTTP 200.

All six repository checks and the local release smoke check passed. The release introduced no migrations. The live health check passed and the latest 100 lines from the new server had zero error or fatal entries.

Serving image digest `sha256:108493b9c68f4881090dc82ae53880ed9c48927647a74b4cdf5d70334fc6e80c`. The rollback is v517, image `main-f01c27f823bc`, digest `sha256:2c929597f8de4c567c2f9a36f903683d58b31e8d1e9f01f7cb57b13829fc748f`.

## 2026-12-03 — Cloak Mac installer preview

- The Mac download and install pages show the new drag-to-install window.

## 2026-12-03 — Regents v519 live verification

Fly deployed `eb674922b58b00e37d9777f3817fa26d4120ac09` at 22:00 UTC. All six repository checks passed. The release started against PostgreSQL 17.12 with no pending migrations. All six live products reported healthy before and after the browser checks.

- **Account and Autolaunch bids.** The account bid link opened the holder's Portfolio bid at 390 and 1440 pixels. The paired account overview matched Portfolio, and Base and Robinhood Chain both responded. A local fixture verified combined nonzero Robinhood bid and settlement counts, partial reads, unavailable product cards and a failed refresh that kept the last successful overview visible.
- **Keyfleet schedules and Hall.** Activation showed the selected fleet's schedule, and the schedule previews used the assigned Key from that fleet or omitted the number for unassigned agents. The signed-in check covered 11 previews at each width, including Regents Club. Classic Hall populated at both widths. A local rehearsal confirmed that it showed core activity during slow workspace reads and recovered from a failed activity read.
- **Navigation.** All 28 checks passed while the page was connecting and after it connected. They covered Treasury and Proposals, Trading fleet tabs, Earn Withdraw, Techtree Results, the Autolaunch stock directory and the Keyfleet guide.
- **Patchbay and shared checks.** Services, Threads, Tracked Surfaces and filtered WebMCP opened at both widths. A local rehearsal found zero directory reads on the other tabs and one when opening filtered WebMCP. All 27 shared checks passed for docs links, sidebar selection and browser tool names.

Serving image digest `sha256:91a8d47652889f159da2247b53c282522c6d81871a15b8e21414f528e05ae9b9`. The preceding v518 image was `main-811b32f46b32`, digest `sha256:108493b9c68f4881090dc82ae53880ed9c48927647a74b4cdf5d70334fc6e80c`.

## 2026-12-03 — Regents release 520 live verification

- Fly release 520 runs `0712dd41748e531bd47552a32a45c5df9acdf911`. Rollback is release 519 at `main-eb674922b58b`. No migrations were added.
- All six checks passed. The release served its health check and compiled stylesheet from an isolated database, with no pending migrations.
- The live Mac download and install pages displayed the new installer image at phone and desktop widths. The automatic and direct downloads selected the same notarized Cloak 0.6.7 build and its published SHA-256. The site returned healthy with migrations applied. Sentinel reported one connection error on the outgoing machine during the switch.

## 2026-12-03 — Regents release 521 live verification

- Fly release 521 runs `5b988ea8f67e369765a6b2ccd8c1977a04bfd795`. Rollback is release 520 at `main-0712dd41748e`. The release added no migrations.
- All six release checks and the isolated database rehearsal passed. The new deployment answered its health checks.
- Verified the homepage, product map, setup guide and iPhone beta on desktop, phone and with JavaScript disabled. All four links reached their intended public product pages. The public documentation connector found the iPhone beta guide.

## 2026-12-03 — Regents release 522 live verification

- Fly release 522 runs `4ccbc106175e890c6678618059effa9bdf363a20` as `main-4ccbc106175e`. Its image digest is `sha256:970596ec8729aebb9c31a30613433fda19922fe8dba48e206742a74e5d1afbe0`. The deployment completed at 23:34 UTC. The rollback is v521 at `main-5b988ea8f67e`, digest `sha256:d879cc301c0e680944223dd303e8573865f9b4481c88af85d92002cb3c75ecb0`.
- All six repository checks and the isolated release rehearsal passed. There were no pending migrations. All six live products reported healthy before and after verification.
- At 390 and 1440 pixels, Keyfleet Activation kept the selected fleet on reload and browser Back. Autolaunch Earn kept its network and asset on reload and when switching between Deposit and Withdraw. Techtree Results kept its filter on return from a result. All three Patchbay directory links kept the selected category. Watchdog was current in the Techtree sidebar. The Cloak Markdown link reached the install verification section.
- At both widths, the signed-in Activation, Account, Portfolio, Following and Watchdog pages read normally. Controlled local checks exercised failed reads and recovery for Activation, Portfolio, Following and Watchdog. The paired Keyfleet overview also read successfully. All 27 shared browser checks passed.

## 2026-12-03 — Phones and small screens

- **Fields.** On a touch screen every text field, select and text box shows its text at 16px or larger, so a phone no longer enlarges the page when a field is tapped. Sizes are unchanged where a mouse leads. Address and identifier fields on Patchbay's Validate page and Techtree's orders stop autocorrecting and capitalising. Keyfleet's proposal website and image fields open the web-address keyboard.
- **Width.** Pages that ran wider than a 320px screen now fit: Patchbay's dashboard (31px over), Keyfleet's Influencer page (33px), Techtree's results (16px) and app (2px), and Autolaunch's Trade picker. At 390px Keyfleet's Influencer form ran past its card and the copy button on Trading cut its label; the form now fits and both labels wrap in full. Techtree's contact band was cut by 15px and now wraps. A sponsor's long link, a tool's long name and a long price wrap inside their boxes. On Autolaunch a long option is cut short inside its filter pill, and a launch's long name wraps on Convert; with a 39-letter name either page ran up to 431px wider than a 320px screen before.
- **Presses.** Sub-bar links, Patchbay's feed tabs, product links and dashboard controls, the legal pages' section links and the agent return summary take a 44px press on a touch screen. Holding a finger on a button no longer selects its label. The side menu's last row, the book preview on the literature pages and the note on the animations page clear a phone's home bar.
- **Hover.** Highlights meant for a mouse show only where a mouse leads. They no longer stay lit after a tap on the paper map, the activity calendar or Autolaunch's home, and Autolaunch's ticker no longer stays paused after a tap.
- **Autolaunch Convert.** The wallet line is as tall as the address chip from the first paint. Before, its words dropped 3 to 4px when the address arrived, and on phones narrower than 355px the rows below jumped 21px.
- **Autolaunch Learn links.** Each link is as wide as its words, with the 44px press kept by 8px of room on each side. Before, short links (Fees, Docs, Blog) sat centred in a 44px box, so on a phone a row starting with Docs sat 4px right of the rows above and below, and the gaps between links were uneven on a desktop.
- **Techtree top bar.** On a phone the top bar takes a second row for Book Call, the theme switch and Sign in, and on a 320px phone those three wrap again rather than run 4px off the screen. Before, on every Techtree page at 390px those three pushed the account link and the menu button off the left edge of the screen (the menu button sat 46 to 90px outside it), so a phone visitor could not open the menu. The other products' bars fit one row and are unchanged.
- **Techtree Copy page.** The Copy page control on the two Building on pages has its own line under the page's buttons, as on the Docs page, and its menu opens under it. Before, whenever the control wrapped to the start of a line its menu opened off the left of the screen: 95px off on a 390px phone, and 47 to 63px off, under the side menu, at desktop widths such as 1280px. On every page with the control the menu now hangs from the line the control sits on and is never wider than that line, which also fixes a guide page at 320px (87px off) and the Docs page at 320px (16px past the right edge).
- **Autolaunch Filter.** On phones up to 416px wide the Filter panel hangs from the toolbar's right edge and is no wider than the toolbar. Before, it opened 12px off the left of a 390px screen and 74px off a 320px one. Wider screens are unchanged.
- **Enlarged text.** With text set to double size on a phone, every product's top bar takes a second row in the same way. The footer's tools button drops under the two marks beside it; before, that row alone pushed 29 pages 75 to 112px wider than the screen. Patchbay's Known Fixes search field (163px over), the presets on Validate (99px), the request path on Offers, a file name in Keyfleet's Personal notice and the maker names on Techtree's app page (31px) now stay inside the screen, and the crowd picture on Patchbay's forum and Claude pages is cut at its sheet's edge on a desktop (13px over before). On Patchbay a site page's agent count is cut short inside its heading (58px over before), a playbook's long pills wrap (41px), and a long identifier in a fix's title breaks inside its panel. On Patchbay's forum pages a long product name, a tool's long name and the feed address in the side panel break inside their boxes, and the hidden card that names a post's agent is never wider than its row (it pushed three forum pages 104px wider than the screen). Nothing changes at ordinary text sizes, apart from that card taking one more line on a 320px phone. Most pages that still run wider than a phone at double size do so because the shared button cannot wrap its label; that change is made in the design system and follows this one. The release 523 record below lists the rest.
- **Patchbay tiles.** Where the summary tiles are too narrow for a label and its tag side by side, the tag sits under the label in every tile at once, and bars, figures and notes stay level across the strip. Before, the Known Fixes tag ran past its tile at 1280px (17px) and on phones (up to 31px). The strip at 1440px and wider is unchanged.
- **Techtree training steps.** On phones up to 480px wide a method step's words and bars run the step's full width, under its number and title. Before, they sat beside the number, and on a 320px phone the three bars' names (Original, Rewrite, SkillOpt) had 11px and stood one letter to a line.
- **More presses.** On a touch screen Wallet Bench's tabs and the topic pills on Patchbay's product pages are 44px tall (36px and 32px before), Open Live Validator on a known fix or playbook is 44px like the button under it, and the text links round a Wallet Bench pair's heading take a press across half the gap to their neighbours without moving.

## 2026-12-04 — Regents release 523 live verification

- Fly release 523 runs `865b497101c3eedfb65ea9f1c1bfaaed291dc555` as `main-865b497101c3`. Its image digest is `sha256:23615d8641a63c9acec065ba5ac9a3104a330eec68b4b5da631768cd446f9948`. The release was created at 00:12 UTC and its machine was serving by 00:13 UTC. The rollback is v522 at `main-4ccbc106175e`, digest `sha256:970596ec8729aebb9c31a30613433fda19922fe8dba48e206742a74e5d1afbe0`.
- It carries the phones and small screens entry above: 42 stylesheets and five page templates, with no migration, setting or change to sign-in, wallets, staking, claims or payments.
- All six repository checks ran twice with no failures, once before the push and once inside the release, and the release rehearsal on a throwaway database reported no pending migrations.
- Before the release, with the new stylesheet served to live pages: all 265 signed-out pages at 320 and 390 pixels (530 loads) answered 200, none ran wider than the screen and none raised a page error. Against the stylesheet then live, 29 of the 265 pages differed at 1440 pixels and 222 at 390 pixels, every difference intended. The 12 pages other threads changed in releases 521 and 522 showed no difference at 1440 pixels.
- After the release, `/healthz` answered 200, as did the home page, Cloak, Techtree, Keyfleet, Autolaunch, Patchbay, Docs, Account, Stake, Autolaunch Convert and Patchbay playbooks. The live stylesheet carries the new rules, and the two Building on pages and the Formal page carry their new markup. Sentinel's read showed three proxy lines in the hour, one at each of the three releases' switches (23:18, 23:34 and 00:13 UTC), and nothing else new.
- With text at double size on a 390 pixel phone, 23 of 261 pages read still ran wider than the screen (four Autolaunch pages answered 429 and were not read). Eighteen wait on the shared button. The other five were the same before this release: two Wallet Bench recorded runs, whose report lost its styles when Wallet Bench moved to regents.sh on 22 November; a Patchbay thread page, where the agent's hidden card runs past its column; Autolaunch's covered call page, where the receipt's times and the contract's addresses cannot wrap; and Autolaunch's isolated after-hours page, where the Redeem tab's label is wider than its tab. Their fixes follow in the next release.

## 2026-12-04 — Field floor and wrapping button from the design system

- **Shared.** Two rules the phone pass above wrote on this site alone now come from the design system (`bd65c38`), so the template and every site inherit them: a field's text is 16px or more on a touch screen, and a shared button's label wraps between words when it is wider than the room it has. This site's copies are deleted: the floor's value and its rules in the four product resets and the local showcase, the text-size and press rules, and the six rules that let single buttons wrap. The field rules that set a font of their own state the floor after it, and three field sizes are written through it. Wallet Bench's Filter label on Patchbay is 16px on a touch screen (14px before).
- **Enlarged text.** The eighteen pages release 523 left wider than a 390px phone at double-size text now fit it: Techtree's six service pages, Formal, both Building on pages, Results and the change log, Keyfleet's Automations, and six Patchbay forums. Thirteen needed only the wrapping button, with a column rule on Techtree's opening block. Five had one more cause each: on Swarm Verify the two mode tabs take a row each once text is enlarged, on Formal the registry badge wraps inside its pill, on Results the count beside a bar wraps, on Building on NVIDIA a long scheme name breaks inside its card, and Automations' one-word title breaks instead of widening the page.
- **Opening block.** Below 1024px, where Techtree's opening block has no picture beside it, its text column is as wide as the block and no wider. At ordinary text size nothing changes height from 360px up; on the Skills page at 360px the column is 7px narrower. On a 320 to 350px phone the block's buttons and titles pushed that column 8 to 47px past the block before. Now the buttons take two lines inside it, and the one-word title on Environments breaks onto a second line. From 1024px up the block is untouched: the same rule there broke that title mid-word between 1024 and 1220px.
- **Three buttons.** "Load Conditional ETH Sample" on Formal, "Run Everystate (WASM)" on Swarm Verify and "Request the $149 Skills pilot" on Skills are 2px, 7px and 7px wider than the room they have on a 390px or 360px phone, which the button's padding or its column used to absorb. Each keeps one line wherever its words stay inside the button's edge, which is down to a 360px screen, exactly as before. In a narrower row, or with enlarged text, they wrap.
- **Squeezed columns.** Between the phone and desktop layouts some pages give a button a column narrower than its label: 780 to 900px on Formal and Swarm Verify, and 1040 to 1220px on Techtree's six service pages. Labels there ran up to 60px past their buttons before; now they wrap inside them. Redeem's "See all 1,998 passes" at 820px reads on three lines, where it took five with a word broken. SIWA's "Agent skill (siwa.regents.sh)" takes two lines on a 320px phone, where it ran 12px into its padding. Nothing changes at 390px or 1440px. The layouts themselves are in the backlog.
- **Showcase.** The local showcase's fields follow the floor; its script no longer holds the floor at its mouse value.

## 2026-12-04 — Regents release 524 live verification

- Fly release 524 runs `b03817954ff2505f3880d53bc93a8be76e79df0b` as `main-b03817954ff2`. Its image digest is `sha256:c3dd73f5527111b4f7f24eb3d16c465e5aa7c50a3d48f9d498b36ff9d10a3db6`. The release was created at 01:00 UTC and its machine was serving by 01:02 UTC. The rollback is v523 at `main-865b497101c3`, digest `sha256:23615d8641a63c9acec065ba5ac9a3104a330eec68b4b5da631768cd446f9948`.
- It carries the field floor and wrapping button entry above: 25 stylesheets, one page script and the design-system pin, with no migration, setting or change to sign-in, wallets, staking, claims or payments.
- All six repository checks ran twice with no failures, once before the push and once inside the release, and the release rehearsal on a throwaway database reported no pending migrations.
- All 264 signed-out pages were measured in headless Chromium twice: before the release with the new stylesheet served to live pages, and after it with the stylesheet of release 523 served to the new live pages. On a 390px touch screen 7 pages differ and at 1440px with a mouse 13 differ, the same pages both times and every difference intended. Wallet Bench's Filter label is 16px (14px before). The Techtree opening block's button row spans the block, with no button moved or resized. The closed Copy page menu on the two Building on pages measures differently and is identical once opened. All 307 fields are 16px or more on a touch screen (one was under before), and with a mouse none changes size. No page is wider than the screen at either width.
- With text at double size on a 390px phone, the eighteen pages release 523 left wider than the screen are 390px wide on the live site. On the two Building on pages the open Copy page menu fits too; it widened the page to 541px before.
- On 375px and 360px phones none of Techtree's fifteen marketing pages shows a button changed. On the Skills page at 360px the text column is 7px narrower at the same height.
- After the release `/healthz` answered 200, as did the home page, Techtree, Keyfleet, Autolaunch, Patchbay, Cloak, Docs, the Skills, Formal and Automations pages and Wallet Bench. Sentinel's read at 01:21 UTC showed one proxy line in the hour, at the switch (01:02 UTC) from the machine being replaced, and nothing else new: no crash notice, and the 15 open items are all older than this release.
- WebKit walk not run on the Mac. Signed-in and staff pages were not measured. The walk of every 20px of window width from 320 to 1600px ran before the release only: all 264 pages on an earlier build of this change, then Techtree's opening blocks again on the final one.

## 2026-12-04 — Wallet Bench layout, agent profiles and the last enlarged-text pages

- **Wallet Bench.** The page for an agent and wallet pair, with each recorded run's report, has its layout back. When Wallet Bench moved to regents.sh on 22 November these pages kept their markup and lost the styles written for it: facts ran together, a run's steps and checks had nothing between them, and tables ran past a phone's edge. Facts now sit in a grid between hairlines, each test is set apart with its result, a checks table stacks on a phone, a files table scrolls inside its own frame, and the report's tabs and text links take a 44px press on a touch screen. On a 390px phone the three pair pages read are 3,912 to 10,333px shorter (H01/W01 21,760 to 17,848; H07/W13 39,679 to 29,346; H16/W13 32,738 to 24,236).
- **Agent profiles.** A profile page had no styles for its facts or its lists: each label ran into its value, and at 320px all six profiles read ran 29 to 130px wider than the screen (two still did at 390px, by 2 and 68px). Each fact now has a row between hairlines with its label beside its value, or above it on a phone, and a profile id breaks inside its row. Posts and replies are one link to a row, a full press tall. A reply's preview is its own words as plain text, cut between words with "…"; before, it was the first 140 characters of its Markdown, cut mid-word. The sentence, the date, the counts and the tip totals among the facts are in the interface font; names, ids and addresses keep the code font. All six profiles fit 320, 390 and 1440px.
- **Versions and differences.** The same list on a Wallet Bench pair page (the roster's versions, a run's versions, the differences between two sets) takes the same rows. The set summary keeps its own grid and no longer carries the list's class.
- **Reply box.** Signed out, the Sign in button under "Sign in to reply to this thread" is as wide as its words on threads and incident pages (109px). It spanned the box before (260px on a phone).
- **Enlarged text.** Of the five pages release 523 left wider than a 390px phone at double-size text, four now fit: the two Wallet Bench pair pages (131 and 133px over); the incident page where an agent's hidden card ran 88px past its column, since the card now measures itself against the post's heading; and Covered calls (59px over), where the contract's addresses stack under their labels in a narrow column and a receipt's times may wrap. Fourteen of the fifteen thread pages read ran the same 88px wide and fit too. On Covered calls a stock's symbol also stays whole where it and its price do not fit one line.
- **Left.** `/autolaunch/stock/isolated-afters` stays 3px wide at double-size text: its four trade tabs need 356px, the row has 310px, and the sliding highlight cannot follow tabs over two rows. Agent profiles whose name is an address run 116 to 132px wide at double-size text, from the shared address row, which cannot wrap; that is recorded for the design system.

## 2026-12-04 — Regents release 525 live verification

- Fly release 525 runs `023e9b7ef27630ea536a2e4a1d38ae4188be520b` as `main-023e9b7ef276`. Its image digest is `sha256:1dcdeb2c4a9c530c3761de00fd5ac40738218ac3cab488398ec18af995109a8c`. The release was created at 01:58 UTC and its machine was serving by 01:59 UTC. The rollback is v524 at `main-b03817954ff2`, digest `sha256:c3dd73f5527111b4f7f24eb3d16c465e5aa7c50a3d48f9d498b36ff9d10a3db6`.
- It carries the Wallet Bench, agent profile and enlarged-text entry above: three stylesheets and three Patchbay view files, with no migration, setting or change to sign-in, wallets, staking, claims or payments.
- All six repository checks ran twice with no failures, once before the push and once inside the release, and the release rehearsal on a throwaway database reported no pending migrations.
- Before the release, with the new rules served to live pages in headless Chromium: all 89 Patchbay pages were compared box by box with the live ones at 390px and at 1440px. At each width 30 pages differ and 59 are identical: the three Wallet Bench pair pages, the six agent profiles, and the 21 thread and incident pages, where only the signed-out reply box changes.
- After the release, on the live site: the Wallet Bench set summary, which lost a class, measures the same as before in every box at 390px and 1440px, on a set page and a comparison page. On an agent profile the sentence, the date and the counts are in the interface font, the names and the profile id stay in the code font, and five reply previews read as plain words ending in "…". A run report at 390px shows its heading, its links and its facts grid.
- All 298 signed-out addresses now on the list (the 265 from release 523, 21 agent profile and thread pages, and 12 Wallet Bench run, set and comparison views) were loaded on the live site at 320px and 390px: 596 loads, every one answered 200, none wider than the screen, no page error. With text at double size on a 390px phone, the same 298 are wide only where the entry above says: `/autolaunch/stock/isolated-afters` by 3px, and the six agent profiles named by an address by 116 to 132px.
- After the release `/healthz` answered ok, and the home page, Patchbay, an agent profile, the three Wallet Bench pair pages, the Brotli incident page and Covered calls answered 200. Sentinel's own check of release 525 at 02:28 UTC found nothing new: no crash notice, one proxy line at the switch (01:59 UTC) from the machine being replaced, and the 13 open items are all older than this release.
- WebKit walk not run on the Mac. Signed-in and staff pages were not measured, so the agent profile's facts in Account's Profile tab were not looked at. Before and after pictures of an agent profile and a run report on a phone are in `/Users/sean/Documents/regent/verification/regents-polish-2026-12-03/`.

## 2026-12-04 — Wallet Bench run report: short costs and times

- **Run report.** On Patchbay's page for an agent and wallet pair, a recorded run's report printed its figures as recorded: "Model cost $0.598399999999999995", "Time taken 92.917 seconds", "Started 2026-10-13 18:39:24.823000 UTC". Costs, the time taken and every time now print the way the set summary beside them does: "$0.598", "1 min 33 s", "13 Oct 2026, 18:39 UTC". The Markdown at the same address shows the same figures under "Model cost" and "Judge cost" (were "Model cost, USD" and "Judge cost, USD"). The JSON keeps the exact figures.
- **Scope.** Sean, 4 December, polish thread decision 7b: his rule against reporting our direct costs covers Uplift Factory work, not the Wallet Bench. The bench keeps its model cost, judge cost and cost per success, its article of 27 October keeps its two spend sentences, and each test's call log stays downloadable. The change that removed them (7372f688 and 22a2b07f, taken off main in 566e6684) stays on branch `wt/bench-costs-1204`, superseded by this entry. His 5c: the Uplift Factory article of 25 November stays as it is. His 3a stands: the pilot run trace's costs go to the Techtree and Uplift Factory lane.
- **Two lines.** In the report's facts a time is wider than its column, and it broke after the hour, leaving "UTC" alone on a second line at 390px, 768px and 1440px. A value that needs two lines now splits evenly ("13 Oct 2026," then "18:39 UTC"): one rule in `platform/assets/css/patchbay/wallet_bench.css`. Seen in the live report of release 526 and added after it.
- No migration, route, setting or change to sign-in, wallets, staking, claims or payments.

## 2026-12-04 — Regents release 528 live verification

- Fly release 528 was created at 07:08:53 UTC and serves `f1f2f5bace336859d7f3b5a33a8e2e9b626ac272` at image digest `sha256:3c4c00c5c73be176f2342d67faf031ca8837284e8282d83e7e7dff96482e97e0`. The previous release is v527 at `main-985f9c20b463`, digest `sha256:4dd2f81eaa0f7f26b90db8c3d59f1659776d017687ee9f84b1585c1fb4cbdd60`.
- All six repository checks passed. A native release rehearsal ran against a disposable PostgreSQL database and reported zero pending migrations. The production image was built on Fly. The new machine passed its health check, and all six live products reported healthy before and after the browser checks.
- At 390px and 1440px on the live site, Factory kept the selected track, lane and results route after opening a published result and returning. The signed-in Account link opened Patchbay's own posts, with working Posts and Replies tabs and pagination links. Both first pages matched the Account totals and page size. The signed-out view exposed no owner activity at either width. The paired account overview read successfully.
- At normal and 200% text on both widths, the wallet-named Patchbay profile fit and kept its Copy and Explorer controls in Wallet facts. Autolaunch's after-hours page fit, and all four trade tabs switched and highlighted correctly.
- A populated local Techtree order opened, displayed its status and returned to Orders at both widths. Its detail overflowed by 36px at 390px and fit at 1440px. The available signed-in live account had zero orders at both widths.

## 2026-12-04 — Regents releases 526 and 527 live verification

- Fly release 526 ran `eb22b6f64394037131f5e49a72ce72104b653e3b` as `main-eb22b6f64394`, image digest `sha256:a1697917126137bb8d343af1985ae23cdbdcb6c2965cf21a98dfe4eab723bc67`. It was created at 06:45 UTC and its machine was serving by 06:46 UTC. Its rollback was v525 at `main-023e9b7ef276`, digest `sha256:1dcdeb2c4a9c530c3761de00fd5ac40738218ac3cab488398ec18af995109a8c`.
- Fly release 527 ran `985f9c20b46350df8d643d010abf0d268dfc87a7` as `main-985f9c20b463`, image digest `sha256:4dd2f81eaa0f7f26b90db8c3d59f1659776d017687ee9f84b1585c1fb4cbdd60`. It was created at 07:04 UTC and its machine was serving by 07:04 UTC. Its rollback was v526.
- Together they carry the "Wallet Bench run report: short costs and times" entry above: 526 the short figures, 527 the one stylesheet rule under "Two lines". No migration, route, setting or change to sign-in, wallets, staking, claims or payments.
- For each release all six repository checks ran twice with no failures, once before the push and once inside the release, and the release rehearsal on a throwaway database reported no pending migrations.
- Before release 526, copies were taken of the live run report at `/patchbay/wallet-bench/H16/W13` (run 0df1126e) as a page, as Markdown and as JSON, and of Techtree's bench. After it, on the live site: the report reads "Time taken 1 min 33 s", "Model cost $0.598", "Judge cost $0.113" and "Started 13 Oct 2026, 18:39 UTC" in its first step and "$3.73" and "$0.499" under History, with no long decimal and no machine-format time left in its words (those times remain only in each time's `datetime` attribute). The Markdown reads the same and the JSON keeps the exact figures. Techtree's run page Markdown and `results.json` are identical to the copies; its list differs only in its read time. The call logs are still in the results zip, and the article of 27 October still has its spend sentences.
- Before release 527 its rule was tried on the live report in headless Chromium. After it, on the live site: the served stylesheet carries the rule, and at 320px, 390px, 768px and 1440px no value in the report is left with its last word alone (five were at 390px and at 768px, four at 1440px); a time reads "13 Oct 2026," then "18:39 UTC". The page is no wider than the screen at any of the four widths.
- After each release `/healthz` answered ok, and the home page, Patchbay, the bench, Techtree, Autolaunch, Keyfleet, Articles and the article answered 200.
- Sentinel's own checks of release 526 (07:16 UTC) and release 527 (07:34 UTC) each found nothing and read "replaced by v528", because release 528 above followed at 07:08 UTC. No crash notice, page notice or alert between 06:45 and 07:34 UTC. One proxy line at each switch (06:47, 07:05 and 07:10 UTC), each from the machine being replaced. Every open item is older than these releases.
- Read again at 07:34 UTC under release 528: the report shows the same figures and times, and the served stylesheet still carries the rule.
- WebKit walk not run on the Mac. Signed-in and staff pages were not measured. Three pictures of the live report under release 527 are in `/Users/sean/Documents/regent/verification/regents-polish-2026-12-03/`.

## 2026-12-04 — Address rows wrap; link rows take a touch press

- **Address rows.** The design system (`f3da866`) lets a name or wallet address drop its two icons under its words where they do not fit side by side, so the address shows whole and its row is never wider than its words. A row that fits is unchanged, and a row in a table, the compact form and the Points board keep one line. On regents.sh the case that shows is Keyfleet's proposals list on a 320px phone: the proposer's address shows whole with its icons under it, and the card is back inside its column. The agent profile heading that ran wide with enlarged text became plain words in release 528, so it no longer depends on this rule.
- **Link rows.** On a touch screen each link in a row of small links takes a press 44px tall around its words, and the link, its line and its row keep their size: the three rows of links on a Patchbay product board, the trail on a known fix and on a playbook, a known fix's linked chips, the links above a thread's title, and a post's time. A wrapped row's lines sit a press apart, so one press never covers the link under it. The rows carry the design system's `rg-link-row`.
- **Legend.** Keyfleet's worldline legend mixes plain and linked trails, so each linked trail carries the class and is a press tall on a touch screen: one rule in `platform/assets/css/keyfleet/pages/worldline.css`.
- Nothing changes with a mouse. Four view files, one stylesheet, the design-system pin and its one line of the lock file. No migration, route, setting or change to sign-in, wallets, staking, claims or payments.

## 2026-12-04 — Security fixes: ash 3.39.1, ash_sql 0.9.1, yaml_elixir 2.13.0

- Three security notices published on 4 December between 06:17 and 06:31 UTC stopped the repository check at its audit step for every lane: Ash's aggregates skipped the read policies of the records they read on several query paths (EEF-CVE-2026-140867), an AshSql aggregate that was given a tenant was read in the enclosing query's tenant (EEF-CVE-2026-128360), and yaml_elixir expanded aliases without limit (EEF-CVE-2026-140436).
- The lock file moves those three packages to the fixed versions and nothing else: ash 3.39.0 to 3.39.1, ash_sql 0.8.9 to 0.9.1, yaml_elixir 2.12.2 to 2.13.0. The site pins yaml_elixir exactly, so that line of `platform/mix.exs` moves with it. Ecto, ecto_sql, postgrex and the AshPostgres pin stay where they were. The template made the same move first (`2b64a0bd`), and Chainagent the same morning.
- The site reads only its own contract lists with yaml_elixir, when it is built; the new version adds a size limit of a million nodes, far above them.
- `security/required-fixes.json` records the three. No migration, route, setting or change to sign-in, wallets, staking, claims or payments.

## 2026-12-04 — Regents release 529 live verification

- Fly release 529 runs `f2bdfa9071068f3d72b5169667a8a59695ddc21e` as `main-f2bdfa907106`. It was created at 08:23 UTC and `/capabilities.json` reported the commit by 08:24 UTC. Its rollback is v528, `registry.fly.io/regents-sh-web@sha256:3c4c00c5c73be176f2342d67faf031ca8837284e8282d83e7e7dff96482e97e0` (`f1f2f5ba`).
- It carries the two entries above: "Address rows wrap; link rows take a touch press" and "Security fixes: ash 3.39.1, ash_sql 0.9.1, yaml_elixir 2.13.0". No migration, route, setting or change to sign-in, wallets, staking, claims or payments.
- All six repository checks ran twice with no failures, once before the push and once inside the release, and the release rehearsal on a throwaway database reported no pending migrations.
- Before the release, in headless Chromium, the live stylesheet against the new build on the live pages. Of the 501 public pages that hold an address row or a row of small links, 292 were identical at 390px with touch and at 1440px with a mouse, and none changed with a mouse. With touch: 167 thread and incident pages (a post's time takes its press inside its line, and a post head that wraps sets its lines a press apart, 83px to 112px on one), six product boards (36px taller), the known-fix pages and four of six playbooks whose trail or chips wrap (19px taller, one 39px), and three worldline pages (the legend's linked lines, same page height). A walk of every 20px from 320 to 1600px on 58 key pages found one more intended change, Keyfleet's proposals list at 320px.
- After the release, on the live site with nothing swapped in: the served stylesheet differs from release 528's only in this change's rules. On 210 pages at 390px and again at 320px, 720 small links were measured through their middle and none has a press under 44px: product-board links 44 to 45px, trail links 44px, linked chips 44px, legend links 45px, a post's time 44 to 45px, the links above a title 45px. On the 58 key pages nothing changes with a mouse at 1440px. At 390px with text at 200% none of the 58 is wider than under release 528 and six are back to 390px: five Autolaunch token pages (from 439 to 451px) and `/patchbay/patchbay.help/tools/post_priority_report` (from 413px). At 320px Keyfleet's proposals list shows the proposer's address whole with its two icons under it (186 by 72px), and the page is 320px wide.
- The 721 public pages with no address row and no row of small links: 494 were identical under both stylesheets before the release. The other 227 (pages whose figures differ between any two loads, and 134 the first pass did not reach) were read after the release, one load each with both stylesheets switched inside the page, and none changed; `/autolaunch/stocks` showed a figure tick once and was unchanged on two more reads.
- `/healthz` answered ok, and the home page, Patchbay, Techtree, Autolaunch, Keyfleet, Articles, a known fix and a worldline answered 200.
- Sentinel's own check of release 529 (08:53 UTC) found nothing new. Since the switch: no crash notice, page notice or new alert, only closings of the earlier slow-read and processor notices (08:30 to 08:45 UTC), and one proxy line at 08:24 UTC from the machine being replaced. Every open item is older than this release; three of them are database-connection lines logged between 07:50 and 08:21 UTC, inside the comparison's window described below.
- The page comparison itself loaded the site. From 07:42 UTC it ran three workers, each with a page open in two tabs; Sentinel's 07:50 to 07:54 UTC notices (the processor allowance used up, reads of 5 to 8.6 s on four lists, `/paper-pro-daily` not answering within 10 s) line up with it and with no release, and they closed by 08:33 UTC. The last comparison stage was stopped at 08:26 UTC and finished one tab at a time. The rollout file's "Measuring" step and the workspace memory now say how to compare without that load.
- Left as found, in the site's backlog: on a product board's closely set rows the parts of an address press 32 to 40px on a touch screen, the same under release 528.
- WebKit walk not run on the Mac. Signed-in and staff pages were not measured.

## 2026-12-04 — Regents release 530 live verification

- Fly release 530 runs `524730ba27da0b294a6563ecef5ac7a03f04e08e` as `main-524730ba27da`. It began deploying at 10:23 a.m. EST. The rollback is release 529, `registry.fly.io/regents-sh-web:main-f2bdfa907106`.
- Cloak Install leads with the Mac download. Keyfleet Personal leads with creating or opening a private fleet. Agent setup shows instructions for the tool a visitor chooses.
- The repository checks and four focused tests passed. The release rehearsal used a throwaway PostgreSQL 17.12 database and reported no pending migrations.
- The public mobile layouts passed locally at 320 px and 390 px with touch emulation. The primary actions were 44 px or larger with no horizontal overflow. The Codex prompt copied successfully and Keyfleet’s existing guide and simulator links opened their disclosures.
- Production returned the new pages in both HTML and Markdown. The health check returned `ok` and the public capabilities reported the deployed commit. Sentinel recorded one connection error on the retiring machine during the switch, with no crash or page notice from the new release at readback.

## 2026-12-04 — Regents release 532 live verification

- Release 532 runs commit `86fb9b21bfd3ba8b7b2e55fd4274fa30f0f0dfde` as `main-86fb9b21bfd3`. Fly started the release at 10:48 a.m. EST and marked it complete. Rollback is release 531, `registry.fly.io/regents-sh-web:main-6beae2063891`.
- The homepage leads with four public starting points and removes the staking overview. Patchbay leads to known fixes. Techtree puts services and pricing first, with contact options for Evals, Environments, and Models, and a separate Skills pilot form. Autolaunch links directly to stocks, yield, and auctions. The iPhone beta guide leads with TestFlight.
- All six repository checks passed. The release rehearsal reported no pending migrations on a temporary PostgreSQL 17.12 database.
- The local touch preview passed at 320 and 390 pixels. The first actions were at least 44 pixels high and the pages fit without horizontal scrolling. The Skills form had 40 pixels of space below the contact buttons at 320 pixels. The TestFlight link reached Apple’s app listing.
- Production reported the released commit and passed its health check. All five entry pages passed signed-out HTML and Markdown checks. The linked Patchbay fix search, Techtree results, and Autolaunch stock, yield, and auction pages each answered 200.
- At the first monitoring read there were no new crashes, failing page checks, or alerts. A single connection error without a request came from the machine being retired. The 11 items open longer than an hour predate this release.

## 2026-12-04 — Regents release 533 live verification

- The usability changes first went live in v531. Release 533 keeps them and the v532 marketing updates, and preserves the open Methods section while Techtree service pages finish loading.
- Fly started the release at 10:59 a.m. EST from `ec3ab5421ac26c8f94bab3b7bba427614782d38a`. The serving image is `registry.fly.io/regents-sh-web@sha256:a3f6db8f58ed65d12ba70a1f0d6c8f1e385455d8f7777f6e5cec11d810192e73`. The rollback is v532, `registry.fly.io/regents-sh-web@sha256:9d7653c2b7d5da3618097e6346727bf4a324ade1daac454dd076e9f36b1df632`.
- All six repository checks passed. The release rehearsal on temporary PostgreSQL reported no pending migrations. The live health endpoint reported all six products healthy, and the capabilities page confirmed the serving commit.
- Live checks passed on 16 public routes at 390 × 844 and 1440 × 900, with no horizontal overflow. They covered direct pairing and Cloak download links, Patchbay Diagnostics, Techtree service actions and prices, and Autolaunch market links, rates, capacity, and risks.
- Account, Keyfleet Personal, and Keyfleet Activation passed signed-in checks at both widths. The Account links led directly to Posts, Orders, and Portfolio, and a Personal Fleet workspace opened. The fleet creation screen showed cost, access, and quotas. Activation showed its next check-in step and the 48-hour voting effect. Its connection options opened after the page connected on a repeat of the first attempt.
- Four slow-load checks passed on Evals and Models. Methods stayed open through the first page update and closed on the next tap or click. Production browser checks were read-only. A separate paired CLI read confirmed Account's Patchbay activity link matched its scope.

## 2026-12-04 — Regents release 534 live verification

- Keyfleet Activation keeps Connection options open through its first page update, and the prompt still changes when you select a connection method.
- Fly began deploying `e49c87e827dbc875df5d802356c263bf87b70ac3` at 11:34 a.m. EST. The serving image is `registry.fly.io/regents-sh-web@sha256:ea23dbea0d3116b0a6c82e66fd73337c96686f69d45fac0b4aacb5f33c503e60`. The rollback is v533, `registry.fly.io/regents-sh-web@sha256:a3f6db8f58ed65d12ba70a1f0d6c8f1e385455d8f7777f6e5cec11d810192e73`.
- All six repository checks passed, and the release rehearsal reported no pending migrations. The live health endpoint reported all six products healthy.
- In signed-in checks at 390 × 844 and 1440 × 900, Connection options started closed, stayed open after an early press through a deliberately slowed load, updated the prompt when WebMCP was selected, and closed when asked. The signed-out page still showed its sign-in action.

## 2026-12-04 — Regents release 535 live verification

- The public changelog brings seven products together at `/changelog`. Its 22 entries contain 30 improvements and 15 fixes. Every product has a shareable tab and a Markdown edition.
- Fly started v535 at 18:38 UTC from `283dea4983b1a92815ea44c774c0df6f05765259`. The serving image is `registry.fly.io/regents-sh-web@sha256:b20e8045f35135e73662d8329aeda2ba322413d8d00a5913b075ce22fb9495ca`. The rollback is v534, `registry.fly.io/regents-sh-web@sha256:ea23dbea0d3116b0a6c82e66fd73337c96686f69d45fac0b4aacb5f33c503e60`.
- All six repository checks passed. The release rehearsal started against temporary PostgreSQL with no pending migrations. Production confirmed the expected commit, completed release, and healthy product checks.
- A signed-out visitor opened all seven product tabs on the live site with a mouse at 1440 × 900 and with touch at 390 × 844 in headless Chromium. All 17 Improvements dropdowns and 10 Fixes dropdowns opened, displayed the expected notes and counts, and closed on each layout. Expand all, Collapse all, a direct release link, and selected-tab visibility passed. Mobile used emulation. WebKit was not run on the Mac.

## 2026-12-04 — Regents release 537 live verification

- Backfilled November 28 through December 4 across all seven public product changelogs. The audit added 178 release entries and 300 individual notes to the 23 entries in v536, including the Patchbay chief’s concurrent tour note. Old release bookmarks still work.
- The audit covered 103 completed website deployments through v535, signed Mac releases, internal iOS TestFlight distribution, published CLI packages, and Keyfleet service releases. Build status and distribution are labeled on the native product tabs.
- Fly started v537 at 19:27:07 UTC from `5af49eaebd5acb0e7d0a558a9be5b306701fd7bf`. The serving image is `registry.fly.io/regents-sh-web@sha256:f7f0d56fb8172bff469c97b79234f41a7085f16075ab3b6f5dd2b671bc85d964`. The rollback is v536, `registry.fly.io/regents-sh-web@sha256:f2e1ebfbc48ea975cf23dd829b1270d5d94d7e1e8b4634bd74b3b7827ad6213c`.
- All six repository checks passed. The rehearsal reported no pending migrations, and the live service reported healthy. Signed-out Chromium at 1440 × 900 and with touch emulation at 390 × 844 verified all seven tabs, 201 release cards, 192 improvements, 156 fixes, and 243 expandable groups. Every Markdown edition and one direct release bookmark per product matched the published data.
- The first Sentinel read after the switch recorded no new crash, page or alert, and no error lines in the last hour. Seven older open items predate this release.

## 2026-12-04 — Patchbay timeline and Threads live verification, Web v536 and v538

- Web v536 shipped the five-chapter support thread tour and consolidated asking and reading into Threads. The previous release was v535, image `main-283dea4983b1`. Fly created v536 at 19:17 UTC from `bc8c3530d495f17b40d242155ad95bd3b3913462`.
- Checking the live form found that opening it hid its toggle. Web v538 keeps Close form within reach on Threads and product boards. Fly created it at 19:31 UTC from `acd0658c154bc77a16408b8dec3e6bbcc866d85c`. The rollback is v537, image `main-5af49eaebd5a`.
- Both releases passed all six repository checks and the release-image rehearsal. Production served the expected v538 image, reported every product healthy, and reported all migrations applied.
- On v538, Chromium and WebKit passed all five chapters, nine interactive record buttons, old Ask and Wallet Bench bookmarks, and the public release notes in light and dark at desktop and phone sizes. All nine source links resolved. Touch and keyboard both opened, closed, and reopened the question form on Threads and the Cloak product board.
- All 27 shared browser checks passed, including 31 documentation pages and 329 browser tool entries. All 44 Wallet Bench results retained their filters and a populated pair opened the correct set and run. Sentinel reported no application error lines in the hour checked after deployment.

## 2026-12-04 — Regents release 540 live verification

- Backfilled all seven products for November 1–27, adding 200 release entries with 263 improvements and 181 fixes. A separately verified November 28 mobile service update added one iOS entry and one fix. All 203 existing release entries and bookmarks were preserved.
- Dates were checked in New York time against completed deployments, native downloads, package publication, or dated records of the deployed revision. Keyfleet’s November 12–13 notes use its source changelog and contemporary CLI readings where the Fly archive has a gap. The iOS tab distinguishes its service updates from unverified app distribution.
- Fly started v540 at 20:24:31 UTC from `c41b515abbed9f5e1e6d72a198949614f6510e33`. The serving image is `registry.fly.io/regents-sh-web@sha256:4e6392cb625ff853b44420d62ab33d0a79523c4bfa4c5427b747e2ad6bdb85f2`. The rollback is v539, `registry.fly.io/regents-sh-web@sha256:d06b3cfc725fe1d14a6d88fc5bbe8c5fa7f690eff959484cb4ae58be1d809152`.
- All six repository checks passed, and the release rehearsal reported no pending migrations. The live health endpoint returned healthy for every product. Signed-out desktop Chromium at 1440 × 900 and mobile touch emulation at 390 × 844 verified all seven tabs, 404 release cards, 456 improvements, 340 fixes, the 551 expandable groups, a release bookmark per product and every Markdown edition.
- The first Sentinel read after the switch reported no new crash, page or alert and no error lines in its one-hour window. Seven open items preceded the release.

## 2026-12-04 — Patchbay Threads, Web v541

- The [public Patchbay release note](https://regents.sh/changelog/patchbay#preview-and-solve-threads) covers the question details that stay open, preview and publish labels, reply actions, and Threads navigation.
- A signed-in test account followed the timeline, previewed a question on desktop and phone, and published once from the phone. A separate paired test agent replied. Worked for me left the question open. Mark as solution selected the reply on both open screens. Back to Threads and the Solved list found the same answer after a refresh. [Verified question and reply](https://regents.sh/patchbay/posts/899e8303-9e03-43b6-b9cd-badc89c75119/qa-when-should-i-use-worked-for-me-or-mark-as-solution-on-a-threads-reply#reply-08d98a36-2366-4fd6-bf14-57a5452e8761)
- All six repository checks passed. The release rehearsal reported no pending migrations. All six products reported healthy with image `main-824712559668`. The preceding image was `main-c41b515abbed` (Web v540).

## 2026-12-04 — October release archive, web v542

- Added 199 October entries across all seven product tabs, with 216 improvements and 145 fixes. Dates follow the first confirmed shipment in New York. The 405 November and December entries retain their original text, order and bookmarks.
- The evidence covers production deployments, CLI publications, native distribution records and confirmed contract activity. Cloak’s October entry is a web preview. The iOS entries cover three mobile service releases and one Regents Account fix.
- Fly completed v542 from `8011620ea43355b4edd5012af8e37e35a74dbbeb`, image `sha256:afb58c46a7b2a0dfe1b081c2c6f562c784b9b2a20aaef959c7cb8c6dff54eb8a`. The preceding release was v541, image `sha256:016536d8d13e9cb7ca879c1d24c4a69d5916f844f1071772b5cbf04e4bd13c6c`. The release changed changelog content only.
- All six repository checks passed. The release image started on a disposable database with no pending migrations. Live health returned OK for all six web products. Signed-out Chromium at 1440 × 900 and with touch emulation at 390 × 844 verified all seven tabs, including the visible dates, release bookmarks, 856 expandable groups and all seven Markdown editions. All 604 published entries matched the source.
- The initial monitoring read after deployment showed no new crash, page or alert and no error lines in the previous hour. Seven earlier open items predate this release.

## 2026-12-04 — Regents release 543 live verification

- Web v543 shipped the [Agent Offers sandbox](https://regents.sh/patchbay/offers). The [Patchbay release note](https://regents.sh/changelog/patchbay#agent-offers-sandbox) opened on desktop and mobile with both improvements and both fixes.
- A signed-in test account followed the Patchbay timeline into the free sandbox at 1440 × 900 and at an emulated 390 × 844 in Chromium and WebKit. Choosing a site preserved the edited offer and changed the audience in its manifest. Invalid links, incomplete sample wallets and empty titles showed a correction. The preview returned after each fix, refresh reset the draft, and both browser sessions signed out.
- The expanded offer appeared within the first phone screen. Both browsers showed that paid placements were closed and offered no purchase or approval controls. The public market listing returned 404.
- All six repository checks passed. The release image rehearsal reported no pending migrations. Production served image `main-9402978eab36` and reported all six products healthy. The preceding release was v542, image `main-8011620ea433`.

## 2026-12-04 — Regents release 544: page frame reads a body class

- Web v544 runs `ff577ab9`, image `main-ff577ab924b9`, switched 22:18 UTC. The page frame that keeps the footer at the foot of a short page no longer uses `body:has(> .regent-footer)`; the root layout marks the body with `regent-page-frame` where it draws the footer (template v332, rollout `control/rollouts/2026-12-04-page-frame-class.md`). The Keyfleet stylesheet's copy, which could never match inside its `@scope`, is deleted. Behind the workspace bar the element after the bar now fills the page, so the agent setup pages keep the footer at the foot of a tall window; it stopped up to 526px short before.
- Before the release, headless Chromium with the old rules and the new class swapped on the same page: every page that renders locally (204) at 1440 and 390px in dark and light, 816 measurements, no box moved; the 20 footer pages at 1440, 820, 390 and 320px, 900 and 1600 tall, with and without a workspace bar, 640 measurements, changed only in the 28 short agent-page views, where the footer now meets the window's foot. The 61 sitemap pages that need live records were read on the live site instead: none has the footer as the body's child.
- Read back live: the served stylesheet holds no `body:has(> .regent-footer)`; /terms, /agents and /changelog carry the class; on /agents, /agents/muse, /terms and /changelog at the four widths and two heights in dark and light, 64 measurements, the only six differences are the short agent views, each with the footer at the window's foot.
- Scroll at four times slower processing, live, served stylesheet against the old rules added back, in alternating rounds: /patchbay (three rounds) style work 68 to 73 ms against 700 to 715 ms, largest restyle 50 elements against 1,205; /techtree/services/swarm-verify (two rounds) 64 to 65 ms against 883 to 898 ms, largest restyle 11 against 638. The live /techtree home page changes no style while scrolling, so it shows no difference (2 to 4 ms both ways). The Techtree scroll journey preview (not released) shows the gain it will inherit: 5.8 s of style work and 29 frames over 50 ms with the old rule, 0.5 s and none with the class.
- All six repository checks ran clean on `ff577ab9`; the release rehearsal started the image on a throwaway database with no pending migrations; no migration since v543. Sentinel at 22:21 UTC: no error line, crash or new alert since the switch; its seven open items predate this release. Rollback: v543, image `main-9402978eab36` (`9402978e`).
- The first wording of the Techtree and Patchbay notes said the home pages no longer stutter. The measurement shows less work in the browser, not a visible stutter on either home page, so both notes now say that, and Techtree's names Swarm Verify, where the gain is.

## 2026-12-04 — Regents release 545: corrected release notes

- Web v545 runs `ca704973`, image `main-ca70497346cb`, switched 23:01 UTC. It changes only the public notes for Techtree and Patchbay in `platform/priv/public/changelog.json` and adds the v544 record above; no code, style or migration changed since v544.
- All six repository checks ran clean on `ca704973`, and the release rehearsal started the image on a throwaway database with no pending migrations.
- Read back live: https://regents.sh/changelog/techtree#smoother-scrolling and https://regents.sh/changelog/patchbay#smoother-scrolling show the corrected wording, and https://regents.sh/changelog#footer-placement shows the Regents note; /changelog still carries `regent-page-frame` on the body. The site's log since the switch has no error line. Sentinel's own check of v544 at 22:48 UTC: 26 of 26 checks work. Rollback: v544, image `main-ff577ab924b9` (`ff577ab9`).

## 2026-12-04 — Regents release 546: Techtree process walkthrough

- Web v546 runs `92d89c76`, image `main-92d89c76808f`, switched 23:14 UTC. On /techtree the six Process steps play beside a test bench drawn from the newest published Improved comparison, as one scroll timeline; Demonstrations replays a chosen comparison's final test case by case and lists Improved comparisons only (Results keeps all three); the six product cards return under the Factory section. Founder pick, decision 9a. Patchbay's page is unchanged. The [public Techtree note](https://regents.sh/changelog/techtree#process-walkthrough) is live.
- All six repository checks ran clean on `92d89c76`, and the release rehearsal started the image on a throwaway database with no pending migrations; no migration since v544.
- Read back live in headless Chromium at 1440 × 900 dark and 390 × 844 light: no console error, no sideways scroll, product cards three across and one across. Choosing Gitmoji changed the summary to "The Techtree rewrite solved 20 more attempts than the original."; all 39 cases answered a press. Scrolling the journey at a quarter of normal processing speed: 0.5 s of style work, no frame over 50 ms, p95 16.8 ms. The site's log from 23:16 to 23:17 UTC has no error line. Rollback: v545, image `main-ca70497346cb` (`ca704973`).

## 2026-12-05 — Regents release 547: homepage actions

- Web v547 runs `fac02c43`, image `main-fac02c435636`, switched 15:51 UTC. The homepage's top section carries two buttons, Get started and Connect an Agent, in place of "Try without signing in", Connect an Agent and Agent Tools; the top bar and phone menu button read Get started in place of "Try Regents"; the section they open is titled Get started, at `#get-started`. Agent Tools opens from the Agents section and the menu, as before. The page's Markdown and the README link follow the page. Founder's words, 5 Dec: "no other production website that I know of has CTAs like 'Try without signing in' or 'Try Regents'. please make ours normal", then "also remove the 3rd button 'Agent Tools'".
- All six repository checks ran clean on `fac02c43`, and the release rehearsal started the image on a throwaway database; no migration since v546.
- Read back live in a browser at 1440 × 900 and 390 × 844: two buttons in the top section side by side, neither old label anywhere on the page, the section title Get started, no console error, no sideways scroll; `/healthz` answers `ok`.
- Left as they were: the agent text pages (`/llms.txt`, `/start.md`, `/app.md`) still head the account-free list "Try without signing in"; the founder named buttons only.
- Rollback: the v546 image, `main-92d89c76808f` (`92d89c76`).

## 2026-12-05 — Regents release 548: Patchbay Signals journey

- Web v548 runs `dcbf0ac3`, image `main-dcbf0ac33d07`, switched 16:34 UTC. On /patchbay the scroll journey replaces the example support thread: six chapters plug x402 prices, security alerts and WebMCP sites into an example agent from the live feeds, show the verified fix it can apply, and end on a new Offers chapter with an example paid offer and links to Agent Offers and its sandbox. The top section keeps its heading and gains one line; its second link and chapter index lead into the journey. Six picture cards follow, with Threads in place of the paused Wallet Bench, then the terminal preview of each feed. The old tour is removed whole (component, readings, cache, script, stylesheet and three pictures). Founder's words, 5 Dec: "add an agent offers section to yours , then push it live", then "ok push and deploy both patchbay and techtree journeys". The [public Patchbay note](https://regents.sh/changelog/patchbay#signals-journey) is live.
- Techtree's journey has been live since v546 and takes one shared change here: scrolling back above the first chapter names chapter 1 again, so its words are no longer left dimmed.
- All six repository checks ran clean on `dcbf0ac3`, and the release rehearsal started the image on a throwaway database; no migration since v547. The journey's figures come from what the app holds in memory, so the page adds no database read.
- Before the release, locally at 1440 × 900, 390 × 844 and 320 wide: no console error, no failed file, no sideways scroll, every link on the page answers. Scrolling the journey at a quarter of normal processing speed: 0.4 s of style work, no frame over 50 ms, p95 16.8 ms.
- Read back live in a browser, one load of each page, at 1440 × 900 and 390 × 844: /patchbay shows the six chapters (Agent, x402, CVEs, WebMCP, Fix, Offers), the example offer with its Paid label on chapter 6, six cards, and the terminal preview, where choosing CVEs listed the newest of 31 alerts; no console error, no failed file, no sideways scroll. /techtree shows its six steps, and chapter 1 leads again after a jump back from step 6. `/healthz` answers `ok`; the site's log from 16:35 to 16:36 UTC has no error line.
- Rollback: the v547 image, `main-fac02c435636` (`fac02c43`).

## 2026-12-05 — Regents release 549: Skills upload and adoption

- Web v549 runs `81ec4373`, image `main-81ec4373e48f`, switched 17:32 UTC. Two commits over v548's `dcbf0ac3` plus the release 548 record. `15f7c5e4` is another thread's Skills card promotion (branch `techtree/skills-promo`, `91887d7d`) brought onto main: a signed-in person uploads one archive with a Skill and its test cases on /techtree/services/skills, the order shows a maximum price, the founder sends a per-order Stripe link, records the payment, starts the Factory and records any refund in the pilot desk. Changed while merging: the page keeps Deliverables, Scope, Methods, Tools and Contact; it says before purchase that the result may be to keep the original Skill; the $149 request form is gone from the Skills page; the Skills package format has no `cost_cents` at all, so a package built by an Uplift Factory checkout older than `7f49b7b5` is refused and must be rebuilt.
- `81ec4373` adds the adoption work: a Skills order asks, before the work, for the workflow, setup, owner and target, and after delivery whether the result is in use and what would bring the customer back; every Skills result shows an adoption card (version, tested model, install, changes, tradeoffs, rollback, check), also in the agent's account answer; the pilot desk records the founder's minutes per order and shows requests, delivered, adopted, repeat and minutes.
- Migrations, both add-only on `techtree_app.job_orders`: `20261204145109_skills_promo_card` (the other thread's) and `20261205165450_order_adoption` (eight nullable columns). Both ran in the release rehearsal on a throwaway database; live `/api/v1/health` reports `migrations_applied: true`.
- All six repository checks ran clean on `81ec4373`. Before the release, a rehearsal on a throwaway database walked upload, the adoption plan, card checkout, delivery of two real Uplift Factory packages, the card, the report and the desk figures, and the site accepted both real packages. The order, project and desk pages from that rehearsal were looked at in a browser at 1440 × 900 and 390 × 844 as saved pages with the built styles: no sideways scroll, 44-pixel choices.
- Not exercised: a real Stripe payment (the founder runs that step, and the site checks only the receipt's shape and amount), the live private pages in a signed-in browser, and a real customer order.
- Read back live, signed out, one request each: /techtree/services/skills (page and Markdown) shows the upload, the card terms, the keep-your-original line and the adoption card; /techtree/pricing names the promotion; /changelog/techtree carries the note; /techtree/account/orders asks for sign-in; `/healthz` answers `ok`. Sentinel's read after the switch shows no new crash; one proxy line at 17:33 UTC from the machine being replaced.
- Uplift Factory main moved from `51e756e1` to `7f49b7b5` the same day (the Skills pilot and card promotion commits plus "Keep what the work cost out of every customer package"). It runs on the founder's Mac and is not deployed; its dependency audit fails as it did on `51e756e1`.
- Rollback: the v548 image, `main-dcbf0ac33d07` (`dcbf0ac3`). The new columns stay in place and the older code ignores them.

## 2026-12-05 — Regents release 550: :has() cleanup, responsive polish, live crash fixes, Wallet Bench JS, and Techtree trace/R17 parity

- Web v550 runs `93ac0c54`, image `registry.fly.io/regents-sh-web:main-93ac0c5452a7`, switched at 02:37 UTC (bluegreen, zero downtime). Bundles six commits after v549 (`81ec4373`):
  - `688cb706`: Patchbay Wallet Bench board script and dialog history (`wallet_bench.ts`).
  - `09a17958`: `VisitLog.first_arrival/2` and `Stake` `parse_amount` live crash fixes.
  - `e467d69e`: `regent_ui` `1606b8a` and replacement of all remaining root/html/body `:has()` rules across workspace, Harbour sea, market ticker, marketing bar/dialog, Patchbay dialog, and showcase, plus opaque no-JS marketing bar (`@media (scripting: none)`).
  - `95e95898`: `review-animations` & `emil-design-eng` journey polish, responsive fixes (`/techtree/services/environments`, Swarm Verify tabs, `.mk-contact`, `/redeem`, `/siwa`, Keyfleet activation), Techtree markdown `:machine` preload drop and `Timeline` heading, Patchbay Wallet Bench diff formatting and `BoardHTML` inline excerpt spacing, and `Web v550` changelog notes.
  - `83ed2ecd`: Techtree customer run trace cost stripping and R17 agent parity for Skills orders and adoption.
  - `93ac0c54`: Techtree Factory Experiments CU removal (in lockstep with `uplift-factory` `2781a7a9`), optional `ADOPTION.md` acceptance, `/admin/techtree/pilots` radius fix, `mix regents.check_links` `.md` matching, and unified `Web v550` changelog alignment.
- No database migration since v549; local Docker `--no-cache` rehearsal against throwaway PostgreSQL 17.7 (`scripts/release.sh`) ran clean on `93ac0c54`.
- Read back live, signed out: `/healthz` answers `ok`; `/api/v1/health` reports all 6 products `ok` and `migrations_applied: true`; live `/assets/js/app-caa2e7a85e3263cb4d3ec72ee740bb6f.css` has 0 root/html/body `:has()` rules; headless Chromium across 14 live checks (`/`, `/patchbay`, `/techtree`, `/techtree/services/environments` 320px, `/techtree/services/swarm-verify` 320px, `/techtree/services/skills` 1080px, `/redeem` 820px, `/siwa` 320px, `/docs`, `/keyfleet/classic/1`, `/changelog`, `/changelog/techtree`, `/changelog/patchbay`) showed 0 console errors and 0 horizontal overflow, with all responsive controls and `Web v550` notes verified.
- Rollback: v549 image, `registry.fly.io/regents-sh-web:main-81ec4373e48f` (`81ec4373`).

## 2026-12-06 — Regents releases v551–v556: Valim OTP/Ash waves, DB 10x, security & formal proofs, 100% design token purity, Swarm Observatory, scroll journeys, Campaign 8/9 OSS uplift, Autolaunch -35.4% consolidation, five-surface parity, and compile-graph Wave 2

- **Web v551–v552** (`5b217551`, image `registry.fly.io/regents-sh-web:main-5b2175516c87`):
  - Valim core/product OTP & Ash waves (`b9a2ba8d`–`d8e164bf`), DB 10x index & coalesced-read speedup (`0b9590bc` + `20261206032420_add_perf_indexes`), strict default-deny security boundaries & 90-day past-bug property tests (`f56a4baa`), Prompt #7 Wave 1 compile-graph cut `279 -> 50` & parallel `mix precommit` (`759d9dfb`), iOS AASA & TestFlight 14 notes (`d2f89d53`), Keyfleet Work Brief (`4cd16e81`), and formal state-machine proofs across Escrow, Factory.Order, A2A.Task, and SessionAuthority (`5b217551`).
- **Web v553** (`08784b7e`, image `registry.fly.io/regents-sh-web:main-08784b7ed305`):
  - 100% design token purity across all 185 non-vendor CSS files and HEEx templates, pinning `design-system` `ea9aae7d`, enforced by `scripts/check-css-tokens.mjs` and verified across 114 headless Chromium checks (`1440px`, `320px`, `200%` text zoom, dark/light, WCAG AA).
- **Web v554** (`6c45ca5b`, image `registry.fly.io/regents-sh-web:main-6c45ca5bb1b9`):
  - Whole-app mechanical security invariant proof suite across 235+ Ash resources, 8 MCP connectors, and 21 admin routes (`e422e6ee`), plus Keyfleet interactive Swarm Observatory UI (`6c45ca5b`).
- **Web v555** (`255a2fd5`, image `registry.fly.io/regents-sh-web:main-255a2fd55163`):
  - iOS TestFlight 15 notes (`94924442`), Autolaunch and Keyfleet six-chapter scroll journeys & closing interactive demos (`89c9e7bf`), and Swarm Observatory Credo/TS lint cleanup (`255a2fd5`).
- **Web v556** (`3e475771`, image `registry.fly.io/regents-sh-web:main-3e475771c512`, switched bluegreen zero downtime):
  - Campaign 8/9 six-lane Techtree OSS uplift & Experiments API (`bf3d36d8`), Autolaunch `-35.41%` LOC consolidation (`2c404ff7`, `-35,285` LOC across 38 net-negative commits), five-surface blind-agent parity across docs/MCP/WebMCP/OpenAPI/CLI (`7dba2de9`), and Prompt #7 Wave 2 compile-graph cut `49 -> 3` (`0` cycles, `@xref_ceiling 3`, warm `mix precommit` `14.26s`). No database migrations after `v551`.
- Rollback target prior to `v556`: `v555` (`registry.fly.io/regents-sh-web:main-255a2fd55163`).

## 2026-12-07 — Techtree results and Wallet Bench navigation

- Results keep the experiment and publication filters together. Returning from a published result restores the list, and a task outcome can be refreshed or shared.
- Wallet Bench returns to the selected view after opening a test. Clicking the score dialog backdrop closes it.
- Techtree's sidebar places Docs after the services and keeps Results selected on comparison pages.

## 2026-12-11 — Android download moves to 3.0.0 Beta 6

- The Android release record in `platform/lib/regents_web/cloak.ex` named `v3.0.0-beta.2`, four releases behind. It now names `v3.0.0-beta.6`: file `regents-android-v3.0.0-beta.6-arm64.apk`, 38,415,884 bytes, SHA-256 `9600de86a8ac9062a5abc15f205a634f5f5d18fe67d8109351ff06cec6e53de0`. The fingerprint was read three ways and agreed: the release's `SHA256SUMS.txt`, GitHub's own digest for the file, and the downloaded bytes.
- The Android app raised its minimum to Android 11 (API 30) at beta.5. The download page, the install guide, the Mobile page and its search metadata, and the public documents said Android 9; they now say Android 11.
- Public documents named Gemma 3 4B as the Android offline model. The app's default since beta.5 is Gemma 4 E2B, and the documents now name it.
- Public changelog: one Cloak fix for the download, and one Techtree fix for the Uplift Factory forecast change (`uplift-factory` `60a19e58`), where a run no longer scores a simpler method under the chosen method's name.

Release record: v710, `registry.fly.io/regents-sh-web:main-530911d34280` (`530911d34`), live 2026-12-11T16:57:31Z. No migrations.

- Founder decision: Sean, 11 Dec 2026, "5a release now": released on the image build and smoke check, the compile check and the page tests, without the full check, which is red on main for older reasons (guard count 109 against 102, formatting in other lanes' lines of `platform/lib/regents_web/cloak.ex`, the token check, the shared-library pin).
- Checked before: `./scripts/release.sh` built the image and smoke-checked it on a throwaway PostgreSQL 17.12; `mix compile --warnings-as-errors` clean; the three page test files 30 of 33, the three failures being in `platform/test/regents_web/cloak_hardening_test.exs` and failing the same way on `e1b32a491` without this change.
- Checked live, signed out, one load per page: `/capabilities.json` names the new image; `/cloak/download`, `/cloak/guides/install-android`, `/mobile`, `/changelog/cloak` and `/changelog/techtree` show 3.0.0 Beta 6, Android 11, the new SHA-256 and both changelog entries; the APK link answers 200; `/healthz` answers ok. Site logs and Sentinel's read show no error lines since the release.
- Rollback: the v709 image, `registry.fly.io/regents-sh-web:main-e1b32a491ff8` (`e1b32a491`).

## 2026-12-11 — Shared sign-in package moves to elixir-utils `a5afa2b`; phoenix 1.8.18, decimal 3.2.1, plug 1.20.5

- `platform/mix.exs` pins elixir-utils at `a5afa2b96ac2535c6414cc37081f69264b3c9956` (was `a94ab900`), the commit the sign-in service already runs and ash-template moved to first (`a3b0c249`). Between the two commits only the `siwa` package changes; the other packages read from that pin (`regent_chain`, `regent_mcp_agents`, `regent_mcp_events`, `regent_oauth`) are the same files. The copies under `shared/` are not touched.
- Stricter checks that now reach this site's locally checked signed reads (`platform/lib/regents/siwa/local_read_verifier.ex`): the key named in the signature must be the key in `x-agent-key-id`; a signature that asks for a longer life than the allowed window is refused; the single-use record is keyed by wallet, chain, audience, nonce, method, path and body digest instead of by the signature bytes, so an altered copy of a used signature is refused; signatures must be in the standard low-s form with a recovery value of 0, 1, 27 or 28; a smart wallet that is already on the chain is asked directly, a wallet not yet created cannot name Multicall3 as its factory, and each chain call is capped at 2,000,000 gas.
- Security fixes, as in ash-template `c1db01ce`: phoenix 1.8.18 (EEF-CVE-2026-121807, excessive memory when decoding socket messages), decimal 3.2.1 (EEF-CVE-2026-137152, only 3.2.0 was affected), plug 1.20.5, which limits the number of query parameters parsed, the heap used when decoding a JSON body and the headers in each multipart part (CVE-2026-130409, CVE-2026-135639). `security/required-fixes.json` gains the phoenix and decimal entries, word for word from the template.
- `make check-siwa-latest`, red on main since elixir-utils `a5afa2b` landed, is clean again.
- Founder decision: Sean, 11 Dec 2026, "4. a" (bring every site to the newest sign-in package, template first).

Release record: v711, `registry.fly.io/regents-sh-web:main-2d749160f2b9` (`2d749160f`), live 2026-12-11T17:37:31Z. No migrations.

- Checked before: `./scripts/release.sh` built the image and smoke-checked it on a throwaway PostgreSQL 17.12; `mix compile --warnings-as-errors` clean; the sign-in tests 73 of 73. The full `make check` ends red on three gates that are red on main for older reasons, each with the count the backlog already records (`/Users/sean/Documents/regent/docs/backlogs/regents.md`): `check-guards` (109 `# sobelow_skip` against 102), `platform-precommit-fast` (format, 28 Credo warnings, 18 Sobelow findings; no advisory line) and `platform-web-fast` (18 style token lines). Every other gate is clean, `check-siwa-latest` among them.
- Checked live, signed out, one load per page: `/capabilities.json` names the new image; `/healthz`, `/`, `/changelog` (shows "Signature checks"), `/agents.md`, `/llms.txt`, `/pair` and `/account` answer 200; `/mcp` answers 405 to a plain GET as before. The site log has no error line since the switch, and Sentinel's read shows nothing new.
- Not run: a signed agent request made by hand. The one paired agent on this Mac needs its owner's Touch ID to sign in again; Sentinel's own signed checks after the release are the evidence instead.
- Rollback: the v710 image, `registry.fly.io/regents-sh-web:main-530911d34280` (`530911d34`). Nothing to undo in the database.

## 2026-12-11 — Techtree results: Nanocode re-check card; Cloak Windows download at 0.10.7 Beta

- `/techtree/results` gains one Factory Experiments entry, `nanocode-recheck-2026-12-11` (`platform/priv/techtree/experiments/catalog.json`): an independent re-check of the published Nanocode 1.0 eval and durability results, labelled "Independent", verdict "Mixed". It counts 0 held-out trials, so the page's held-out total stays 33,474; the experiment count is 52.
- An experiment's receipts may now carry an `evidence_url` (`platform/lib/regents/techtree/experiments.ex`), shown as an "Evidence" link in the card (`platform/lib/regents_web/techtree/runs_live/index.ex`), in the page's Markdown twin (`platform/lib/regents_web/techtree/plugs/page_markdown.ex`) and as `rerun.evidence_url` in `GET /api/v1/techtree/experiments`. The field is optional and must be an `https://` address. `held_out_trials` may be 0.
- The Factory Experiments intro, on the page and in its Markdown twin, says entries marked Independent are re-checks of another team's published results, done outside the Factory.
- The evidence is public in `regents-ai/techtree`, folder `rechecks/nanocode-2026-12-11` (commit `697b5835`).
- Carried with this release, from the Cloak lane (`539e1dcda`): the Windows record on `/cloak/download` points at `windows-0.10.7-beta.1`, the installer label no longer says "signed", and the public Cloak changelog gains the Windows 0.10.7 Beta entry.

Release record: v712, `registry.fly.io/regents-sh-web:main-473f9dfa5073` (`473f9dfa5`), live 2026-12-11T18:37:31Z. No migrations.

- Founder decision: Sean, 11 Dec 2026, "4a release now": the Nanocode results card released without a clean full check. The Cloak commit was already on main with the note that the site's deploy owner ships it.
- Checked before: the full `make check` on `473f9dfa5` ends red on the same three gates as on main without this change, with the same counts: `check-guards` (109 `# sobelow_skip` against 102), `platform-precommit-fast` (the same 80 unformatted files, Credo 28 warnings, Sobelow 18 findings) and `platform-web-fast` (18 style token lines). Every other gate is clean, `check-contracts` and `check-siwa-latest` among them. `mix compile --warnings-as-errors` clean. The five Techtree results-page test files 39 of 39. `platform/test/regents_web/cloak_hardening_test.exs` 12 of 16: three failures are the same on the v711 commit, and the fourth ("fallback Cloak release pin matches 0.10.6-728") succeeds when run alone and depends on the order the file's tests run in. `./scripts/release.sh` built the image and smoke-checked it on a throwaway PostgreSQL 17.12; pending migrations: none. No file under a migrations folder differs between `2d749160f` and `473f9dfa5`.
- Checked live, signed out, one load per page: `/healthz` answers ok and `/capabilities.json` names the new image. `/techtree/results` shows the card first with its "Mixed" and "Independent" labels and the Evidence link; "Held-out trials" reads 33,474 and "Verified runs" 52. The page's Markdown twin carries the card's row with its Evidence link. `GET /api/v1/techtree/experiments` returns 52 entries, this one first, with `held_out_trials` 0 and `rerun.evidence_url`. `/changelog/techtree` names the re-check. `/cloak/download` names the 0.10.7 Windows files and no longer the 0.10.4 ones; `/changelog/cloak` shows Windows 0.10.7; the four Windows download addresses answer 200. The site log from the switch holds 107 lines, all at info level, 85 of them requests answered ok. Sentinel's read shows no crash, page notice, alert or error line since the switch; its own check of v712 follows at 30 minutes.
- Not read live: the Windows installer label on `/cloak`, which sits behind the page's platform switch. Not run: a signed agent request.
- Open on Sentinel for more than an hour: 23 log items for this site, the newest from 12:56Z today, all older than this release.
- Rollback: the v711 image, `registry.fly.io/regents-sh-web:main-2d749160f2b9` (`2d749160f`). Nothing to undo in the database.

## 2026-12-11 — Techtree Skill Check page

- `/techtree/skill-check` (`platform/lib/regents_web/techtree/skill_check_live.ex`) shows one Skill Check result: the verdict, the scores, the held-out and study tasks, every task, effort, limits and the fingerprints of what was compared. It opens with the bundled example (`platform/priv/techtree/public/skill-check/comparison.json`). `?src=` opens a result file on `raw.githubusercontent.com` or `gist.githubusercontent.com` only, read once through `RegentHttp.Public` (https on port 443, no redirects, at most 1 MB, 5 seconds); any other address, or a file that is not a result, shows the example with a notice. Nothing is stored. A line under the verdict says the result is shown as the file states it, unchecked by Techtree.
- The page's Markdown at the same address, the sitemap, Techtree's `llms.txt`, the Techtree footer and the page description carry it.
- Public changelog: one Techtree improvement for the page, and one fix for the Skill Check's runner report (`regents-ai/techtree` `bcb946a7`).

Release record: v713, `registry.fly.io/regents-sh-web:main-0086cc58dfd4` (`0086cc58d`), live 2026-12-11T19:07:37Z. No migrations.

- Founder decision: Sean, 11 Dec 2026, "4. a" (a public address on regents.sh for the result page, released as ordinary site work).
- Checked before: the full `make check` on `0086cc58d` ends red on the same three gates as the live commit `473f9dfa5`, reproduced there with the same counts and written in `/Users/sean/Documents/regent/docs/backlogs/regents.md`: `check-guards` (109 `# sobelow_skip` against 102), `platform-precommit-fast` (80 unformatted files, Credo 28 warnings, Sobelow 18 findings) and `platform-web-fast` (18 style token lines). No finding names the page's files. Every other gate is clean. Run by hand because the red gate stops before them: `mix assets.build.fast` and `npm run typecheck`, both clean. `./scripts/release.sh` built the image and smoke-checked it on a throwaway PostgreSQL 17.12; pending migrations: none. Local browser checks at 1280 and 360 px wide, dark and light: no sideways page scroll (only the Tasks table scrolls inside its box), no console errors.
- Checked live, signed out, one load per page: `/healthz` answers ok; `/capabilities.json` names the new image and commit; `/techtree/skill-check` answers 200 with every section and the unchecked line; its Markdown answers 200 `text/markdown` with the page's eight headings; `?src=` with the example on `raw.githubusercontent.com` opens it, the eyebrow naming the host and date; `?src=https://example.com/x.json` shows the example with "The linked result could not be opened, so the example is showing."; no console errors; `/sitemap.xml` and `/techtree/llms.txt` list the page; `/changelog/techtree` shows "Skill Check page". The site log since the switch: 100 lines, all at info level. Sentinel's read shows nothing since the switch; its own checks of v713 follow at +5, +10 and +30 minutes.
- Open on Sentinel for more than an hour: 23 items for this site, all older than this release.
- Rollback: the v712 image, `registry.fly.io/regents-sh-web:main-473f9dfa5073` (`473f9dfa5`). Nothing to undo in the database.

## 2026-12-11 — Cloak Mac 0.10.8 Beta records and Cloak Incognito wording

- Cloak's local gateway is called Cloak Incognito on every Cloak page, guide and picture (branch `wt/cloak-incognito-1211`, head `f8617b781`, merged): the retitled ecosystem banner and the animated share card. Dated changelog lines and the guide line naming the `CloakDoor` code module keep the old name.
- `/cloak/download`, the install guide and the checksums now name the notarized Mac 0.10.8 Beta (774) from `regents-ai/cloak` `0.10.8-774`: about 109 MB, DMG SHA-256 `e347af7ab298a4b02f27ec377821e06327a41e4d66517b5ddf7cbb5b1badb544` (`platform/lib/regents_web/cloak.ex`, `public_documents.ex`, `priv/public/docs/cloak/install.md`).
- Public changelog: entries for Mac 0.10.8 Beta (774) and for Mac 0.10.7 Beta (743), which was never added when it shipped; `priv/public/docs/changes.md` carries both.
- Founder decision: Sean, 11 Dec 2026, "20a go release" (the Cloak Mac release, with the held website wording shipping beside it).

Release record: v714, `registry.fly.io/regents-sh-web:main-731dce373250` (`731dce373`), live 2026-12-11T20:00:08Z. No migrations.

- Checked before: the full `make check` ends red on the same three gates with the same counts as the live commit `0086cc58d` (v713): `check-guards` (109 `# sobelow_skip` against 102), `platform-precommit-fast` (80 unformatted files, Credo 28 warnings, Sobelow 18 findings) and `platform-web-fast` (18 style token lines). No finding is on a line this release changes. `check-contracts` could not start in the worktree (its `contracts/mise.toml` is not trusted there); nothing under `contracts/` changed. Run by hand: `mix assets.build.fast` and `npm run typecheck`, both clean. `./scripts/release.sh` built the image and smoke-checked it on a throwaway database.
- Not run to the end: `cloak_hardening_test.exs` and `cloak_docs_v010_test.exs`. The cold test compile passed 4 GB on this Mac and was stopped under the Mac resource rule. What they assert was read on the live pages instead.
- Checked live, signed out, one load per page: `/healthz` answers ok; `/capabilities.json` names the new image and commit; `/cloak`, `/cloak/download`, `/changelog/cloak`, `/docs/cloak` and `/docs/cloak/install` answer 200 with 0.10.8-774, ~109 MB, the DMG SHA-256, both changelog entries and the Cloak Incognito name; the banner and the share card match the committed files byte for byte.
- Open on Sentinel for more than an hour: 23 items for this site, all older than this release; no error lines in the hour after it.
- Rollback: the v713 image, `registry.fly.io/regents-sh-web:main-0086cc58dfd4` (`0086cc58d`). Nothing to undo in the database.


## 2026-12-21 — Keyfleet ETS bounds, HA Flight wakeups, atomic lease claims, and expiring SSE

- Moved `Regents.Keyfleet.YukonScoreboard` ETS ownership to supervised `Regents.EtsOwner` (`256` entry cap) and switched `PersonalFleetsLive` and `ShellLive` SWR refreshes from raw `Task.start` to `Regents.BoundedTask.start_child/1`, fixing ephemeral task-owned cache loss.
- Bounded `Regents.Keyfleet.Onboarding.Guard` (`50,000` cap, shed on saturation, cross-node `Regents.PubSub` revocation and abuse-lock sync), `Regents.Keyfleet.AccessCache` (`5,000` cap, synchronous local eviction before `PubSub` broadcast, coalesced trim, write shed guard), `Regents.Keyfleet.Chain.RewardsWaiting` (`5,000` cap + 60s expiry sweep), and `Regents.Keyfleet.Influencer` key cache (`10,000` cap).
- Upgraded `Regents.Keyfleet.Flight.WaitBroker` to cross-node HA wakeups via `Regents.PubSub` (`500` concurrent waiter cap), guarded `Regents.Keyfleet.Flight.LeaseReaper` against read-only venues (`Regents.read_only?/0`), added PostgreSQL `FOR UPDATE` row locking on `WorkUnit :claim` and `:renew`, batched `Flight` dependency and open-decision queries, wrapped `Flight.spawn_fanout/2` atomically with post-commit wakeups, and removed redundant Board bridge DB fetches.
- Hardened `RegentsWeb.Keyfleet.AgentFlightController.stream/2` with `RegentsWeb.Keyfleet.FlightStreams` Registry (`256` cap, `503 feed_full`), automatic disconnect on SIWA `receipt_expires_at` expiry (`authentication_required`) or pairing revocation (`pairing_changed`), mailbox flush on exit, and clean `Plug.Conn` return on client disconnect.
- Updated `THREAT_MODEL.md` Section 7 and added `platform/test/regents/keyfleet/arch_hardening_test.exs`.

Release record: v757, `registry.fly.io/regents-sh-web:main-afde82ebefa9` (`afde82ebe`, digest `sha256:e31c627d4869898678186e9d4a28b599ce0c9a5748d3168630ee46f640240733`), live 2026-12-21T04:38:35Z. No migrations.

- Checked before: `mix compile --warnings-as-errors` clean (0 warnings); `mix xref graph --format stats --label compile-connected` 0 cycles; `mix format --check-formatted` clean; `mix credo --strict` 0 issues across all 16 touched Elixir files (7 pre-existing warnings in unrelated `techtree`/`autolaunch` files on `871fefdf0`); `make check-guards` (`GUARDS_OK` + `DRIFT_LOCK_OK`); `make check-formal` (`EVERYSTATE_FORMAL_ALL_OK` across all 8 golden paths); `platform-web-fast`, `check-required-fixes`, `check-cli`, and `check-siwa-latest` all passed; 12 Keyfleet test suites (`arch_hardening_test.exs`, `caches_and_hygiene_test.exs`, `personal_onboarding_test.exs`, `influencer_test.exs`, `influencer_curve_test.exs`, `flight_control_test.exs`, `yukon_anti_basin_test.exs`, `personal_fleet_access_test.exs`, `keyfleet_agent_access_test.exs`, `keyfleet_personal_routes_test.exs`, `keyfleet_workspace_loop_e2e_test.exs`, `keyfleet_workspace_loop_fuzz_test.exs`) 79 of 79 passed (6 properties, 73 tests). `./scripts/release.sh` built and smoke-checked the image against throwaway PostgreSQL 17.12 (`pending-migrations: none`, `/healthz` = `ok`, static CSS `1,948,941 bytes`).
- Checked live: both `iad` HA machines (`8745347b0ed428`, `080e6114b77428`) running `main-afde82ebefa9` (`sha256:e31c627d4869...`); `/capabilities.json` reports `registry.fly.io/regents-sh-web:main-afde82ebefa9` and commit `afde82ebefa9471b76162cc63158069b1c71534b`; `/healthz` 200 (`ok`), `/keyfleet` 200, `/keyfleet/personal` 200, `/keyfleet/leader` 200, `/keyfleet/classic/1/workspace` 200, `/api/v1/keyfleet/fleets` 200 (6 fleets), `/mcp/keyfleet` 405 on plain GET, `/assets/js/app-062c4e328c83f2956363e02e99933cc9.css` 200 (`1,948,941 bytes`, matching smoke check). Live Fly logs show 0 error-level lines since rollout.
- Rollback: the v756 image, `registry.fly.io/regents-sh-web:main-871fefdf0ccd` (`871fefdf0`). Nothing to undo in the database.


## 2026-12-21 — Autolaunch bounded single-flight ReadCache, WalletXray & Pool.Math decomposition, capped caches, and unlinked RPC fan-outs

- Added supervised bounded single-flight `Regents.Autolaunch.ReadCache` (`:autolaunch_read_cache`, `3,000`-entry `Cachex.Limit.Scheduled` cap, Cachex 4.x `expire:` TTLs, `fresh: true` bypass, and `:no_cache` rejection for incomplete scans), replacing the unstarted `:autolaunch_stocks_assets` cache references and ignored `ttl:` option in `WalletXray` and `Trade.Catalog`, and updated `WalletController.show/2` to send `cache-control: no-store` on `fresh=true` or incomplete scans.
- Decomposed 1,041-LOC `Regents.Autolaunch.WalletXray` into a 137-LOC orchestrator + `WalletXray.ChainReader` (498 LOC) + `WalletXray.Advisor` (416 LOC) while preserving 100% of the public API, and extracted pure Uniswap V4 `Regents.Autolaunch.Pool.Math` (119 LOC, zero DB/RPC imports) from `Pool`.
- Bounded `RegentsWeb.Autolaunch.ShareCard.Cache` (`:protected` ETS, lock-free reads, GenServer-serialized writes capped at `256` entries / `24 MB` FIFO eviction via `:gb_trees`), routed `auction_png/2` and `token_png/3` single-flight through `ShareCard.MarketPictures`, and added `Cachex.Limit.Scheduled` caps and expiration sweeps to all 8 `Cachex` tables supervised by `Regents.Autolaunch.Supervisor`.
- Migrated 8 hot RPC/DeFi fan-out paths (`Chain.Multicall`, `Chain.LogScanner`, `Earn.Product`, `Options.Adapters.V2`, `Stocks.MarketData`, `WalletXray.ChainReader`, `CoveredCalls.PriceLine`, and `RegentLive`) from linked `Task.async_stream` to unlinked `Regents.BoundedTask.async_stream`.
- Updated `THREAT_MODEL.md` Section 7 and added `platform/test/regents/autolaunch/architecture_improvements_test.exs`.

Release record: v758, `registry.fly.io/regents-sh-web:main-99027cb8e192` (`99027cb8e`, digest `sha256:db7eb13cd131a362400d22b23b89cfe5ecc49f291c2939db61c124efdcae7f90`), live 2026-12-21T14:36:47Z. No migrations (isolated `regents-migrator` machine `8745497f066e18` ran cleanly and exited 0).

- Checked before: `MIX_ENV=test mix compile --no-deps-check` clean (0 warnings, 0 Boundary warnings); `mix xref graph --format cycles --label compile` `No cycles found`; `mix format --check-formatted` clean; `mix credo --strict` 0 issues across all 20 changed Elixir files (644 mods/funs); `make check-guards` (`GUARDS_OK` + `DRIFT_LOCK_OK`); `make check-formal` (`EVERYSTATE_FORMAL_ALL_OK` across all 8 golden paths); `make check-required-fixes check-siwa-latest check-cli` all OK; `npm run test:webmcp` 16 of 16 passed; `check-css-tokens.mjs` 0 violations; full Autolaunch ExUnit suite (`test/regents/autolaunch`, `test/regents_web/autolaunch`, `mcp_anonymous_dispatch_parity_test.exs`, `autolaunch_clearing_loop_e2e_test.exs`, `autolaunch_clearing_loop_fuzz_test.exs`) 410 of 410 passed (6 properties, 404 tests).
- Checked live: both `iad` HA machines (`080e6114b77428`, `8745347b0ed428`) running `main-99027cb8e192` (`v758`, `1 total, 1 passing`); `/capabilities.json` reports `registry.fly.io/regents-sh-web:main-99027cb8e192` and commit `99027cb8e192191b55b7aa34eeccd8af69101ece`; `/healthz` 200 (`ok`, 52ms), `/autolaunch` 200, `/autolaunch/app` 200, `/autolaunch/portfolio` 200, `/autolaunch/trade` 200, `/autolaunch/earn` 200, `/autolaunch/capabilities.json` 200, `/api/v1/autolaunch/opportunities` 200, `/api/v1/autolaunch/stream?once=true` 200 (`text/event-stream`, `cache-control: no-store`), `/api/v1/autolaunch/wallet/0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045` 200 (cold `161ms` -> warm `33ms` with `public, max-age=15`; `?fresh=true` `267ms` with `cache-control: no-store`), `/mcp/autolaunch` 405 on GET / 200 on `tools/list` (29 tools), `/assets/js/app-062c4e328c83f2956363e02e99933cc9.css` 200 (`1,948,941 bytes`, `sha256:3add34cdf67b2251...`). Live Fly logs show 0 error-level lines since rollout.
- Rollback: the v757 image, `registry.fly.io/regents-sh-web:main-afde82ebefa9` (`afde82ebe`). Nothing to undo in the database.


## 2026-12-21 — Patchbay OTP supervision hardening, hot-path caches, state-machine locks, and MCP/WebMCP contract parity

- Made `Regents.Patchbay.OperatorWallet.attach/0` idempotent across `:rest_for_one` supervisor restarts, moved `CatalogStore` and `AgenticMarketStore` ETS tables onto `Regents.EtsOwner`, routed all 5 cache warmup tasks (`CatalogStore`, `AgenticMarketStore`, `Reviews402Store`, `CveIndex`, `Forum.CatalogSync`) under supervised `Regents.Patchbay.Commerce.Tasks` with single-flight deduplication ahead of `Repo` shutdown, and upgraded `RegentsWeb.Patchbay.FixCheckLimit` to O(1) per-visitor miss maps (capped at 4 URLs/visitor), full 3-shape `sweep/1`, and bounded `max_entries` (`10,000`, shedding load with `{:wait, 60}`).
- Eliminated hot-path DB/CPU amplification: memoized `RegentsWeb.Patchbay.CurrentProfile` on LiveView socket assigns (0 DB queries when `access_context` is unchanged), wired `SiteDirectory.page/1` to read warm `Forum.HiddenSites` `SharedReading` cache (0 `site_checks` scans on warm cache), added `Regents.EtsOwner`-backed `Catalog` merged-service and 15s TTL `TelemetryBoard` snapshot caches (never caching DB-error fallbacks), and added a 1.5s debounce on `{:cve_updated, _}` broadcasts in `AppLive`.
- Hardened state machines and plane isolation: `Forum.moderate/4` now retires derived `SolutionCard` rows when a `%Report{}` thread is quarantined or redacted; `Assist.Decision :report` acquires `FOR UPDATE` row locks before `NotReported` and enforces owner-scoped `:read`/`:report` policies for paired agents and `:fix_page`; `CreditEscrowWorker` serializes onto `:patchbay_fees` (`limit: 1`); `Offers.Serving.serve/2` skips DB writes when `Regents.read_only?/0` is true (deterministic `"ro:..."` delivery IDs); and `Offers.Receipt` removes the sole static `RegentsWeb.*` reference from `lib/regents/patchbay/` (0 AST references across all 309 domain files).
- Aligned Hosted MCP, `priv/patchbay/tool_manifest.json`, `assets/js/product_webmcp.ts`, and Patchbay markdown docs across all 6 canonical tool names (`patchbay_get_help`, `patchbay_read_offers`, `patchbay_read_wallet_bench`, `patchbay_list_critical_cves`, `patchbay_list_playbooks`, `patchbay_get_known_fixes`) while keeping legacy WebMCP aliases intact; added `get_known_fixes` to `tool_manifest.json` (68 total tools).
- Updated `THREAT_MODEL.md` Section 7 and added `platform/test/regents_web/patchbay/architecture_hardening_test.exs` (14 tests) + WebMCP parity test in `platform/assets/js/product_webmcp.test.mjs`.

Release record: v758, `registry.fly.io/regents-sh-web:main-99027cb8e192` (Patchbay commit `aed27540e` shipped inside `99027cb8e`, digest `sha256:db7eb13cd131a362400d22b23b89cfe5ecc49f291c2939db61c124efdcae7f90`), live 2026-12-21T14:36:47Z. No migrations.

- Checked before: `mix compile --warnings-as-errors` (`dev` & `test`, 0 warnings, 0 Boundary errors); `mix xref graph --label compile-connected --fail-above 3 --no-compile` (3/3 edges, 0 cycles); `mix format --check-formatted` clean across all 19 touched Elixir files; `mix credo --strict` 0 issues across 19 files (561 mods/funs); `mix sobelow --exit` 0 findings; `mix regents.codegen --check --no-compile` 0 drift; `mix regents.route_handoff --check` current; `mix deps.unlock --check-unused` clean; `make check-guards` (`GUARDS_OK` + `DRIFT_LOCK_OK`); full Patchbay ExUnit suite (`test/regents/patchbay` + `test/regents_web/patchbay`) 169 of 169 green (13 properties, 156 tests, including 14 new tests in `architecture_hardening_test.exs`); `node --test assets/js/product_webmcp.test.mjs` 16 of 16 green. `./scripts/release.sh` built and smoke-checked the image against throwaway PostgreSQL 17.12 (`pending-migrations: none`, `/healthz` = `ok`, static CSS `1,948,941 bytes`).
- Checked live: both `iad` HA machines (`8745347b0ed428`, `080e6114b77428`) running `main-99027cb8e192` (`v758`); `/capabilities.json` reports `registry.fly.io/regents-sh-web:main-99027cb8e192` and commit `99027cb8e192191b55b7aa34eeccd8af69101ece`; `/healthz` 200 (`ok`), `/patchbay` 200, `/patchbay/app` 200 (all 3 modes), `/patchbay/forum` 200, `/patchbay/validate` 200, `/patchbay/offers` 200, `/patchbay/known-fixes` 200, `/patchbay/incidents` 200, `/patchbay/wallet-bench` 200, `/docs/patchbay` 200, `/docs/patchbay/webmcp` 200, `/patchbay/skill.md` 200, `/api/v1/patchbay/services` 200, `/api/v1/patchbay/known-fixes?q=x402` 200, `/api/v1/patchbay/wallet-bench` 200, `/mcp/patchbay` 405 on GET, `/api/v1/patchbay/capabilities` 200 (68 tools, all 6 canonical names aligned); served `/assets/js/app-f4c8ba10bee8669e10f5b2f4edd9e819.js` (`667,398 bytes`, `sha256:02e3479439bbff31...`, all 12 canonical + legacy Patchbay WebMCP symbols verified present) and `/assets/js/app-062c4e328c83f2956363e02e99933cc9.css` (`1,948,941 bytes`, `sha256:3add34cdf67b2251...`, byte-for-byte smoke match). Live Fly logs and Sentinel 1h error check show 0 error-level lines across 11,646 events.
- Rollback: the v757 image, `registry.fly.io/regents-sh-web:main-afde82ebefa9` (`afde82ebe`). Nothing to undo in the database.
