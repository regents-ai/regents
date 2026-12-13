import assert from "node:assert/strict"
import {test} from "node:test"
import {CloakDownloadHub, CloakStage, detectBrowserOs} from "./hooks/cloak_stage.ts"
import {SiwaActivityChart} from "./hooks/siwa_activity_chart.ts"
import {pageAsMarkdown} from "./techtree/page_copy.ts"
import {
  getShareMediaWatcherCount,
  installTechtreeShareDialogs,
  syncDialog,
  teardownShareDialog,
} from "./techtree/share_dialog.ts"

// ---------------------------------------------------------------------------
// Minimal DOM test harness for exercising real browser hooks under node:test
// ---------------------------------------------------------------------------

function camelToKebab(prop) {
  return prop.replace(/[A-Z]/g, (m) => `-${m.toLowerCase()}`)
}

class FakeText {
  constructor(text) {
    this.nodeType = 3
    this.textContent = text
    this.parentNode = null
  }
}

class FakeClassList {
  constructor(el) {
    this.el = el
  }
  _set() {
    const raw = this.el.getAttribute("class") || ""
    return new Set(raw.split(/\s+/).filter(Boolean))
  }
  contains(cls) {
    return this._set().has(cls)
  }
  add(...names) {
    const set = this._set()
    for (const n of names) set.add(n)
    this.el.setAttribute("class", Array.from(set).join(" "))
  }
  remove(...names) {
    const set = this._set()
    for (const n of names) set.delete(n)
    this.el.setAttribute("class", Array.from(set).join(" "))
  }
}

class FakeElement extends EventTarget {
  constructor(tagName, attrs = {}) {
    super()
    this.nodeType = 1
    this.tagName = tagName.toUpperCase()
    this._attrs = new Map()
    this._children = []
    this._childNodes = []
    this.parentNode = null
    this.hidden = false
    this.disabled = false
    this.tabIndex = -1
    this.style = {}
    this.value = ""
    this.href = ""
    this.rel = ""
    this.target = ""
    this.alt = ""
    this.isConnected = true
    this.classList = new FakeClassList(this)
    this.dataset = new Proxy(
      {},
      {
        get: (_t, prop) => {
          if (typeof prop !== "string") return undefined
          return this._attrs.get(`data-${camelToKebab(prop)}`)
        },
        set: (_t, prop, value) => {
          if (typeof prop === "string") {
            this._attrs.set(`data-${camelToKebab(prop)}`, String(value))
          }
          return true
        },
        deleteProperty: (_t, prop) => {
          if (typeof prop === "string") {
            this._attrs.delete(`data-${camelToKebab(prop)}`)
          }
          return true
        },
        has: (_t, prop) => {
          if (typeof prop !== "string") return false
          return this._attrs.has(`data-${camelToKebab(prop)}`)
        },
      },
    )

    for (const [k, v] of Object.entries(attrs)) {
      if (k === "hidden") {
        this.hidden = Boolean(v)
      } else if (k === "disabled") {
        this.disabled = Boolean(v)
      } else if (k === "value") {
        this.value = String(v)
        this._attrs.set("value", String(v))
      } else {
        this.setAttribute(k, String(v))
      }
    }
  }

  get children() {
    return this._children
  }

  get childNodes() {
    return this._childNodes
  }

  get textContent() {
    if (this._childNodes.length === 0) return this._text ?? ""
    return this._childNodes.map((c) => c.textContent ?? "").join("")
  }

  set textContent(val) {
    this._text = String(val ?? "")
    this._children = []
    this._childNodes = this._text ? [new FakeText(this._text)] : []
  }

  append(...nodes) {
    for (const n of nodes) {
      const child = typeof n === "string" ? new FakeText(n) : n
      child.parentNode = this
      this._childNodes.push(child)
      if (child.nodeType === 1) this._children.push(child)
    }
    return this
  }

  appendChild(child) {
    return this.append(child)
  }

  setAttribute(name, value) {
    this._attrs.set(name, String(value))
    if (name === "href") this.href = String(value)
    if (name === "rel") this.rel = String(value)
    if (name === "target") this.target = String(value)
    if (name === "hidden") this.hidden = true
  }

  getAttribute(name) {
    return this._attrs.has(name) ? this._attrs.get(name) : null
  }

  hasAttribute(name) {
    return this._attrs.has(name)
  }

  removeAttribute(name) {
    this._attrs.delete(name)
    if (name === "rel") this.rel = ""
    if (name === "target") this.target = ""
    if (name === "hidden") this.hidden = false
  }

  toggleAttribute(name, force) {
    const next = force === undefined ? !this.hasAttribute(name) : Boolean(force)
    if (next) this.setAttribute(name, "")
    else this.removeAttribute(name)
    if (name === "hidden") this.hidden = next
    return next
  }

  contains(other) {
    let cur = other
    while (cur) {
      if (cur === this) return true
      cur = cur.parentNode
    }
    return false
  }

  matches(selector) {
    return selector
      .split(",")
      .map((s) => s.trim())
      .some((part) => matchSimpleSelector(this, part))
  }

  closest(selector) {
    let cur = this
    while (cur && cur.nodeType === 1) {
      if (cur.matches(selector)) return cur
      cur = cur.parentNode
    }
    return null
  }

  querySelectorAll(selector) {
    const out = []
    const walk = (node) => {
      for (const child of node.children) {
        if (child.matches(selector)) out.push(child)
        walk(child)
      }
    }
    walk(this)
    return out
  }

  querySelector(selector) {
    return this.querySelectorAll(selector)[0] ?? null
  }

  focus() {
    this.focused = true
  }

  click() {
    this.dispatchEvent(new Event("click", {bubbles: true}))
  }
}

function matchSimpleSelector(el, selector) {
  let rest = selector.trim()
  if (!rest) return false

  const idMatch = rest.match(/^#([a-zA-Z0-9_-]+)/)
  if (idMatch) {
    if (el.getAttribute("id") !== idMatch[1]) return false
    rest = rest.slice(idMatch[0].length)
  }

  const tagMatch = rest.match(/^([a-zA-Z][a-zA-Z0-9-]*)/)
  if (tagMatch) {
    if (el.tagName.toLowerCase() !== tagMatch[1].toLowerCase()) return false
    rest = rest.slice(tagMatch[0].length)
  }

  while (rest.length > 0) {
    if (rest.startsWith(".")) {
      const m = rest.match(/^\.([a-zA-Z0-9_-]+)/)
      if (!m || !el.classList.contains(m[1])) return false
      rest = rest.slice(m[0].length)
    } else if (rest.startsWith("[")) {
      const m = rest.match(/^\[([a-zA-Z0-9_-]+)(?:="([^"]*)")?\]/)
      if (!m) return false
      const [, attr, expected] = m
      if (expected === undefined) {
        if (!el.hasAttribute(attr)) return false
      } else if (el.getAttribute(attr) !== expected) {
        return false
      }
      rest = rest.slice(m[0].length)
    } else {
      return false
    }
  }
  return true
}

function el(tag, attrs = {}, ...children) {
  const node = new FakeElement(tag, attrs)
  node.append(...children)
  return node
}

function installGlobals(t, overrides) {
  const prev = new Map()
  for (const [key, value] of Object.entries(overrides)) {
    const desc = Object.getOwnPropertyDescriptor(globalThis, key)
    prev.set(key, desc)
    Object.defineProperty(globalThis, key, {
      configurable: true,
      writable: true,
      value,
    })
  }
  t.after(() => {
    for (const [key, desc] of prev.entries()) {
      if (desc === undefined) {
        delete globalThis[key]
      } else {
        Object.defineProperty(globalThis, key, desc)
      }
    }
  })
}

function makeMediaQuery(matches) {
  const target = new EventTarget()
  return Object.assign(target, {matches})
}

// ---------------------------------------------------------------------------
// R20: Download hub recommends iOS on desktop-UA touch iPads & sticks on update
// ---------------------------------------------------------------------------

test("R20: desktop-UA touch iPad selects ios over server data-hub-os=mac, unknown falls back to server, and user override sticks across updated()", (t) => {
  const releases = {
    mac: {
      id: "mac",
      name: "macOS",
      short: "Mac",
      channel: "Beta",
      version: "0.10.10",
      tag: "v0.10.10",
      min_os: "macOS 26+",
      package_label: "DMG",
      signing: "Notarized",
      primary_label: "Download for Mac",
      primary_href: "/cloak/download/mac",
      primary_external: false,
      icon: "apple",
    },
    windows: {
      id: "windows",
      name: "Windows",
      short: "Windows",
      channel: "Beta",
      version: "0.10.10",
      tag: "v0.10.10",
      min_os: "Windows 11",
      package_label: ".exe",
      signing: "Signed",
      primary_label: "Download for Windows",
      primary_href: "https://example.test/win.exe",
      primary_external: true,
      icon: "windows",
    },
    linux: {
      id: "linux",
      name: "Linux",
      short: "Linux",
      channel: "Beta",
      version: "0.10.10",
      tag: "v0.10.10",
      min_os: "Ubuntu 24.04",
      package_label: ".deb",
      signing: "SHA256SUMS",
      primary_label: "Download for Linux",
      primary_href: "https://example.test/linux.deb",
      primary_external: true,
      icon: "linux",
    },
    ios: {
      id: "ios",
      name: "iPhone & iPad",
      short: "iOS",
      channel: "Beta",
      version: "0.10.10",
      tag: "ios",
      min_os: "iOS 18+",
      package_label: "TestFlight",
      signing: "Apple TestFlight",
      primary_label: "Join TestFlight",
      primary_href: "https://testflight.apple.com/join/example",
      primary_external: true,
      icon: "apple",
    },
  }

  function buildHub(serverOs = "mac") {
    const ctaLabel = el("span", {"data-hub-cta-label": ""}, "Download for Mac")
    const cta = el(
      "a",
      {"data-hub-cta": "", href: "/cloak/download/mac"},
      el("span", {"data-hub-cta-icon": "apple"}),
      el("span", {"data-hub-cta-icon": "windows", hidden: true}),
      el("span", {"data-hub-cta-icon": "linux", hidden: true}),
      ctaLabel,
    )
    const osBtns = Object.keys(releases).map((os) =>
      el("button", {"data-hub-os-btn": os, "data-active": String(os === serverOs)}, os),
    )
    const cards = Object.keys(releases).map((os) =>
      el("article", {"data-platform-card": os}),
    )
    const metaOs = el("strong", {"data-hub-meta-os": ""}, "macOS")
    const root = el(
      "section",
      {
        id: "cloak-download-hub",
        "data-hub-os": serverOs,
        "data-hub-releases": JSON.stringify(releases),
      },
      cta,
      metaOs,
      ...osBtns,
      ...cards,
    )
    return {root, cta, ctaLabel, metaOs, osBtns, cards}
  }

  // 1) Touch iPad sending desktop Macintosh UA + MacIntel platform + maxTouchPoints: 5
  installGlobals(t, {
    navigator: {
      userAgent:
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
      platform: "MacIntel",
      maxTouchPoints: 5,
    },
  })
  assert.equal(detectBrowserOs(), "ios")

  const hub = buildHub("mac")
  const hookCtx = {el: hub.root}
  CloakDownloadHub.mounted.call(hookCtx)

  assert.equal(hub.root.dataset.hubOs, "ios")
  assert.equal(hub.ctaLabel.textContent, "Join TestFlight")
  assert.equal(hub.cta.href, "https://testflight.apple.com/join/example")
  assert.equal(hub.metaOs.textContent, "iPhone & iPad")
  assert.equal(hub.cards.find((c) => c.dataset.platformCard === "ios").dataset.recommended, "true")
  assert.equal(hub.cards.find((c) => c.dataset.platformCard === "mac").dataset.recommended, "false")

  // 2) User explicitly clicks Windows tab, then LiveView patches DOM back to server data-hub-os="mac"
  const winBtn = hub.osBtns.find((b) => b.dataset.hubOsBtn === "windows")
  winBtn.click()
  assert.equal(hub.root.dataset.hubOs, "windows")
  assert.equal(hub.ctaLabel.textContent, "Download for Windows")

  // Simulate LiveView patch resetting SSR attributes before updated()
  hub.root.dataset.hubOs = "mac"
  delete hub.root.dataset.hubOsSelected
  CloakDownloadHub.updated.call(hookCtx)

  assert.equal(hub.root.dataset.hubOs, "windows")
  assert.equal(hub.ctaLabel.textContent, "Download for Windows")
  assert.equal(
    hub.cards.find((c) => c.dataset.platformCard === "windows").dataset.recommended,
    "true",
  )

  CloakDownloadHub.destroyed.call(hookCtx)

  // 3) Real non-touch Mac still resolves to mac
  globalThis.navigator = {
    userAgent:
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15",
    platform: "MacIntel",
    maxTouchPoints: 0,
  }
  assert.equal(detectBrowserOs(), "mac")

  // 4) Unknown/empty UA falls back to server data-hub-os="linux"
  globalThis.navigator = {userAgent: "", platform: "", maxTouchPoints: 0}
  assert.equal(detectBrowserOs(), null)

  const unknownHub = buildHub("linux")
  const unknownCtx = {el: unknownHub.root}
  CloakDownloadHub.mounted.call(unknownCtx)
  assert.equal(unknownHub.root.dataset.hubOs, "linux")
  assert.equal(unknownHub.ctaLabel.textContent, "Download for Linux")
  CloakDownloadHub.destroyed.call(unknownCtx)
})

// ---------------------------------------------------------------------------
// R21: SIWA activity chart click pins instead of clearing hover/focus selection
// ---------------------------------------------------------------------------

test("R21: focusing or hovering bar then clicking pins it; second click unpins cleanly", (t) => {
  installGlobals(t, {
    navigator: {},
    window: Object.assign(new EventTarget(), {
      matchMedia: () => makeMediaQuery(true),
      devicePixelRatio: 1,
    }),
    document: Object.assign(new EventTarget(), {hidden: false}),
    getComputedStyle: () => ({direction: "ltr"}),
  })

  const cols = [
    el("div", {
      class: "siwa-chart__col",
      tabindex: "0",
      "data-index": "0",
      "data-day": "2026-12-01",
      "data-verified": "12",
      "data-refused": "1",
      "data-agents": "3",
      "data-verified-pct": "80",
      "data-refused-pct": "10",
    }),
    el("div", {
      class: "siwa-chart__col",
      tabindex: "0",
      "data-index": "1",
      "data-day": "2026-12-02",
      "data-verified": "4",
      "data-refused": "0",
      "data-agents": "1",
      "data-verified-pct": "30",
      "data-refused-pct": "0",
    }),
  ]
  const bars = el("div", {class: "siwa-chart__bars"}, ...cols)
  bars.getBoundingClientRect = () => ({left: 0, right: 200, width: 200})

  const canvas = el("canvas", {"data-siwa-chart-canvas": ""})
  const plot = el("div", {class: "siwa-chart__plot"}, bars, canvas)
  const span = "2026-12-01 – 2026-12-02"
  const readout = el("span", {"data-chart-readout": "", "data-chart-span": span}, span)
  const root = el("div", {id: "siwa-activity-chart"}, plot, readout)

  const hookCtx = {
    el: root,
    js: () => ({ignoreAttributes() {}}),
  }
  SiwaActivityChart.mounted.call(hookCtx)

  const dispatchOnStage = (type, init = {}) => {
    const evt = new Event(type, {bubbles: true, cancelable: true})
    for (const [key, value] of Object.entries(init)) {
      Object.defineProperty(evt, key, {value, configurable: true})
    }
    plot.dispatchEvent(evt)
  }

  // 1) Focus bar 0, then click bar 0: must stay on bar 0 (NOT clear to span!)
  dispatchOnStage("focusin", {target: cols[0]})
  assert.match(readout.textContent, /^2026-12-01 · 12 verified · 1 refused · 3 agents$/)
  assert.equal(readout.dataset.active, "true")

  dispatchOnStage("click", {target: cols[0]})
  assert.match(readout.textContent, /^2026-12-01 · 12 verified · 1 refused · 3 agents$/)
  assert.equal(readout.dataset.active, "true")

  // Blurring out of the chart must retain the pinned bar 0 readout
  dispatchOnStage("focusout", {target: cols[0], relatedTarget: null})
  assert.match(readout.textContent, /^2026-12-01 · 12 verified · 1 refused · 3 agents$/)
  assert.equal(readout.dataset.active, "true")

  // 2) Second click on bar 0 unpins and restores the span fallback
  dispatchOnStage("focusin", {target: cols[0]})
  dispatchOnStage("click", {target: cols[0]})
  assert.equal(readout.textContent, span)
  assert.equal(readout.hasAttribute("data-active"), false)

  // 3) Hover bar 1 -> click bar 1 pins -> hover bar 0 previews -> pointerleave restores pinned bar 1
  dispatchOnStage("pointermove", {pointerType: "mouse", clientX: 150})
  assert.match(readout.textContent, /^2026-12-02 · 4 verified · 0 refused · 1 agent$/)

  dispatchOnStage("click", {target: cols[1]})
  assert.match(readout.textContent, /^2026-12-02 · 4 verified · 0 refused · 1 agent$/)

  dispatchOnStage("pointermove", {pointerType: "mouse", clientX: 25})
  assert.match(readout.textContent, /^2026-12-01/)

  dispatchOnStage("pointerleave")
  assert.match(readout.textContent, /^2026-12-02 · 4 verified · 0 refused · 1 agent$/)

  // 4) Keyboard Enter on focused bar 1 unpins it
  dispatchOnStage("focusin", {target: cols[1]})
  dispatchOnStage("keydown", {key: "Enter", target: cols[1]})
  assert.equal(readout.textContent, span)
  assert.equal(readout.hasAttribute("data-active"), false)

  SiwaActivityChart.destroyed.call(hookCtx)
})

// ---------------------------------------------------------------------------
// R22: pageAsMarkdown preserves <dl><div><dt>/<dd></div></dl> agent commands
// ---------------------------------------------------------------------------

test("R22: pageAsMarkdown preserves grouping <div> pairs inside <dl>, direct <dt>/<dd>, and code blocks", (t) => {
  installGlobals(t, {
    window: {location: {href: "https://regents.sh/techtree/docs"}},
  })

  const root = el(
    "article",
    {"data-markdown-root": ""},
    el("h1", {}, "Techtree Docs"),
    el(
      "section",
      {class: "agent-return"},
      el("h2", {}, "Agent access"),
      el(
        "dl",
        {class: "agent-return__methods"},
        el(
          "div",
          {},
          el("dt", {}, "Hosted MCP"),
          el(
            "dd",
            {},
            el(
              "code",
              {},
              "claude mcp add --transport http regents-techtree https://regents.sh/mcp/techtree",
            ),
          ),
        ),
        el(
          "div",
          {},
          el("dt", {}, "WebMCP"),
          el(
            "dd",
            {},
            "Open this product in a browser with ",
            el("code", {}, "document.modelContext"),
            " and ask your agent to list its tools.",
          ),
        ),
        el(
          "div",
          {},
          el("dt", {}, "CLI"),
          el(
            "dd",
            {},
            el("code", {}, "uv tool install regents-cli"),
            el("br"),
            el("code", {}, "regents tools --scope techtree"),
          ),
        ),
        el(
          "div",
          {"data-markdown-skip": ""},
          el("dt", {}, "Hidden"),
          el("dd", {}, "Should not appear"),
        ),
      ),
      el(
        "details",
        {},
        el("summary", {}, "Install return skill"),
        el("p", {}, "Install the playbook:"),
        el("code", {}, "curl -fsSL https://regents.sh/skills/return.sh | sh"),
      ),
    ),
    el(
      "dl",
      {},
      el("dt", {}, "Release"),
      el("dd", {}, el("code", {}, "v0.10.10")),
      el("dt", {}, "Verify"),
      el("dd", {}, "Run checksum:", el("pre", {}, "shasum -a 256 cloak.dmg")),
    ),
  )

  const md = pageAsMarkdown(root)

  assert.match(
    md,
    /- \*\*Hosted MCP\*\*: `claude mcp add --transport http regents-techtree https:\/\/regents\.sh\/mcp\/techtree`/,
  )
  assert.match(
    md,
    /- \*\*WebMCP\*\*: Open this product in a browser with `document\.modelContext` and ask your agent to list its tools\./,
  )
  assert.match(md, /- \*\*CLI\*\*: `uv tool install regents-cli` `regents tools --scope techtree`/)
  assert.match(md, /- \*\*Release\*\*: `v0\.10\.10`/)
  assert.match(md, /- \*\*Verify\*\*: Run checksum:\n\n```\nshasum -a 256 cloak\.dmg\n```/)
  assert.match(md, /```\ncurl -fsSL https:\/\/regents\.sh\/skills\/return\.sh \| sh\n```/)
  assert.doesNotMatch(md, /Should not appear/)
})

// ---------------------------------------------------------------------------
// Share dialog helper for R23, R24, R25
// ---------------------------------------------------------------------------

function buildShareDialogDom({mp4Url, gifUrl, shareUrl = "https://regents.sh/techtree/share/abc"}) {
  const doc = new EventTarget()
  const openBtn = el("button", {"data-tt-share-open": ""}, "Share")
  const closeBtn = el("button", {"data-tt-share-close": ""}, "Close")
  const poster = el("img", {"data-tt-share-poster": "", src: "/poster.png"})

  const video = el("video", {"data-tt-share-preview-video": "", hidden: true})
  video.paused = true
  video.ended = false
  video.autoplay = true
  video.loadCalls = 0
  video.playCalls = 0
  video.pauseCalls = 0
  video.load = () => {
    video.loadCalls += 1
  }
  video.play = () => {
    video.playCalls += 1
    video.paused = false
    video.dispatchEvent(new Event("play"))
    return Promise.resolve()
  }
  video.pause = () => {
    video.pauseCalls += 1
    video.paused = true
    video.dispatchEvent(new Event("pause"))
  }

  const input = el("input", {"data-tt-share-link": "", value: shareUrl})
  input.selectCalls = 0
  input.select = () => {
    input.selectCalls += 1
  }
  input.setSelectionRange = () => {}

  const copyLabel = el("span", {"data-tt-share-copy-label": ""}, "Copy link")
  const copyBtn = el("button", {"data-tt-share-copy": ""}, copyLabel)

  const mp4Label = el("span", {"data-tt-share-mp4-label": ""}, "Preparing MP4…")
  const mp4Btn = el(
    "button",
    {"data-tt-share-mp4": mp4Url, "data-tt-share-mp4-name": "card.mp4", disabled: true},
    mp4Label,
  )
  const gifLabel = el("span", {"data-tt-share-gif-label": ""}, "Preparing GIF…")
  const gifBtn = el(
    "button",
    {"data-tt-share-gif": gifUrl, "data-tt-share-gif-name": "card.gif", disabled: true},
    gifLabel,
  )
  const statusEl = el("p", {"data-tt-share-status": "", hidden: true})
  const errEl = el("p", {"data-tt-share-error": "", hidden: true})

  const dialog = el(
    "dialog",
    {class: "tt-share__dialog"},
    closeBtn,
    poster,
    video,
    input,
    copyBtn,
    mp4Btn,
    gifBtn,
    statusEl,
    errEl,
  )
  dialog.open = false
  dialog.showModal = () => {
    dialog.open = true
  }
  dialog.close = () => {
    if (!dialog.open) return
    dialog.open = false
    dialog.dispatchEvent(new Event("close"))
  }

  const root = el("div", {"data-techtree-share": ""}, openBtn, dialog)

  const clickTarget = (target) => {
    const evt = new Event("click", {bubbles: true})
    Object.defineProperty(evt, "target", {value: target})
    doc.dispatchEvent(evt)
  }

  return {
    doc,
    root,
    dialog,
    openBtn,
    closeBtn,
    poster,
    video,
    input,
    copyBtn,
    copyLabel,
    mp4Btn,
    gifBtn,
    statusEl,
    clickTarget,
  }
}

const flushMicrotasks = async () => {
  await Promise.resolve()
  await Promise.resolve()
  await new Promise((r) => setImmediate(r))
}

// ---------------------------------------------------------------------------
// R23: Copy link only reports "Copied!" after clipboard write succeeds
// ---------------------------------------------------------------------------

test("R23: copy link shows honest guidance when clipboard is missing or rejects, and Copied! only after resolve", async (t) => {
  t.mock.timers.enable({apis: ["setTimeout"]})

  const ui = buildShareDialogDom({
    mp4Url: "/techtree/share/r23.mp4",
    gifUrl: "/techtree/share/r23.gif",
  })
  const uninstall = installTechtreeShareDialogs(ui.doc)
  t.after(uninstall)

  // 1) Missing navigator.clipboard
  installGlobals(t, {navigator: {}})
  ui.clickTarget(ui.copyBtn)
  assert.equal(ui.input.selectCalls, 1)
  assert.notEqual(ui.copyLabel.textContent, "Copied!")
  assert.match(ui.copyLabel.textContent, /Ctrl\+C|⌘C/i)
  t.mock.timers.tick(3500)
  assert.equal(ui.copyLabel.textContent, "Copy link")

  // 2) Rejected clipboard.writeText
  globalThis.navigator = {
    clipboard: {
      writeText: () => Promise.reject(new Error("permission denied")),
    },
  }
  ui.clickTarget(ui.copyBtn)
  assert.notEqual(ui.copyLabel.textContent, "Copied!")
  await flushMicrotasks()
  assert.notEqual(ui.copyLabel.textContent, "Copied!")
  assert.match(ui.copyLabel.textContent, /Copy failed/i)
  assert.ok(ui.input.selectCalls >= 3)
  t.mock.timers.tick(3500)
  assert.equal(ui.copyLabel.textContent, "Copy link")

  // 3) Pending -> resolved clipboard.writeText: must NOT say "Copied!" before resolve
  let resolveWrite
  let copiedText = null
  globalThis.navigator = {
    clipboard: {
      writeText: (val) => {
        copiedText = val
        return new Promise((resolve) => {
          resolveWrite = resolve
        })
      },
    },
  }
  ui.clickTarget(ui.copyBtn)
  assert.equal(copiedText, "https://regents.sh/techtree/share/abc")
  assert.equal(ui.copyLabel.textContent, "Copy link")

  resolveWrite()
  await flushMicrotasks()
  assert.equal(ui.copyLabel.textContent, "Copied!")
  t.mock.timers.tick(2000)
  assert.equal(ui.copyLabel.textContent, "Copy link")
})

// ---------------------------------------------------------------------------
// R24: Manual preview pause survives GIF updates; closed dialog never plays
// ---------------------------------------------------------------------------

test("R24: preview video autoplays once while open, preserves manual pause across GIF updates, and pauses on close/cancel", async (t) => {
  const mp4Url = "/techtree/share/r24-preview.mp4"
  const gifUrl = "/techtree/share/r24-preview.gif"

  let resolveMp4
  let resolveGif
  t.mock.method(globalThis, "fetch", (url) => {
    const s = String(url)
    if (s.startsWith(mp4Url)) {
      return new Promise((resolve) => {
        resolveMp4 = () => resolve(new Response(new Blob(["mp4-bytes"]), {status: 200}))
      })
    }
    if (s.startsWith(gifUrl)) {
      return new Promise((resolve) => {
        resolveGif = () => resolve(new Response(new Blob(["gif-bytes"]), {status: 200}))
      })
    }
    return Promise.reject(new Error(`unexpected url ${s}`))
  })

  installGlobals(t, {
    window: Object.assign(new EventTarget(), {matchMedia: () => makeMediaQuery(false)}),
  })

  const ui = buildShareDialogDom({mp4Url, gifUrl})
  const uninstall = installTechtreeShareDialogs(ui.doc)
  t.after(() => {
    teardownShareDialog(ui.root, true)
    uninstall()
  })

  // Open dialog -> starts fetching MP4 + GIF
  ui.clickTarget(ui.openBtn)
  assert.equal(ui.dialog.open, true)
  assert.equal(ui.video.playCalls, 0)

  // MP4 finishes -> autoplays ONCE
  resolveMp4()
  await flushMicrotasks()
  assert.equal(ui.video.hidden, false)
  assert.equal(ui.video.loadCalls, 1)
  assert.equal(ui.video.playCalls, 1)
  assert.equal(ui.video.paused, false)

  // User manually pauses the preview video
  ui.video.pause()
  assert.equal(ui.video.paused, true)

  // GIF finishes (triggers watcher -> syncDialog) and extra syncDialog call: must NOT restart video!
  resolveGif()
  await flushMicrotasks()
  syncDialog(ui.root)
  assert.equal(ui.video.playCalls, 1)
  assert.equal(ui.video.paused, true)
  assert.equal(ui.gifBtn.disabled, false)

  // Reopen cycle: verify close AND cancel explicitly pause a playing video
  ui.clickTarget(ui.closeBtn)
  assert.equal(ui.dialog.open, false)
  const playCallsBeforeClosedSync = ui.video.playCalls

  // Closed dialog must NEVER call play() on syncDialog
  syncDialog(ui.root)
  assert.equal(ui.video.playCalls, playCallsBeforeClosedSync)

  // Reopen -> autoplays once -> Escape cancel event explicitly pauses video
  ui.clickTarget(ui.openBtn)
  assert.equal(ui.video.playCalls, playCallsBeforeClosedSync + 1)
  assert.equal(ui.video.paused, false)

  const pauseCallsBeforeCancel = ui.video.pauseCalls
  ui.dialog.dispatchEvent(new Event("cancel", {cancelable: true}))
  assert.equal(ui.video.pauseCalls, pauseCallsBeforeCancel + 1)
  assert.equal(ui.video.paused, true)
})

// ---------------------------------------------------------------------------
// R25: Reopening share dialogs keeps watcher count strictly bounded (1 / 0)
// ---------------------------------------------------------------------------

test("R25: open/close/reopen cycles keep polling watcher count at 1 while open and 0 after close/destroy", async (t) => {
  const mp4Url = "/techtree/share/r25-bounded.mp4"
  const gifUrl = "/techtree/share/r25-bounded.gif"

  t.mock.method(globalThis, "fetch", () =>
    Promise.resolve(new Response(new Blob(["bytes"]), {status: 200})),
  )

  installGlobals(t, {
    window: Object.assign(new EventTarget(), {matchMedia: () => makeMediaQuery(false)}),
  })

  const ui = buildShareDialogDom({mp4Url, gifUrl})
  const uninstall = installTechtreeShareDialogs(ui.doc)
  t.after(() => {
    teardownShareDialog(ui.root, true)
    uninstall()
  })

  for (let i = 0; i < 4; i++) {
    ui.clickTarget(ui.openBtn)
    await flushMicrotasks()
    assert.equal(getShareMediaWatcherCount(mp4Url), 1, `iteration ${i} open mp4 watchers`)
    assert.equal(getShareMediaWatcherCount(gifUrl), 1, `iteration ${i} open gif watchers`)

    // Clicking open again while already open must remain idempotent
    ui.clickTarget(ui.openBtn)
    assert.equal(getShareMediaWatcherCount(mp4Url), 1, `iteration ${i} double-open mp4 watchers`)
    assert.equal(getShareMediaWatcherCount(gifUrl), 1, `iteration ${i} double-open gif watchers`)

    if (i % 2 === 0) {
      ui.clickTarget(ui.closeBtn)
    } else {
      // Backdrop click on <dialog class="tt-share__dialog">
      ui.clickTarget(ui.dialog)
    }
    assert.equal(getShareMediaWatcherCount(mp4Url), 0, `iteration ${i} closed mp4 watchers`)
    assert.equal(getShareMediaWatcherCount(gifUrl), 0, `iteration ${i} closed gif watchers`)
  }

  // Reopen once more and verify explicit teardown/destroy unsubscribes cleanly
  ui.clickTarget(ui.openBtn)
  assert.equal(getShareMediaWatcherCount(mp4Url), 1)
  assert.equal(getShareMediaWatcherCount(gifUrl), 1)
  teardownShareDialog(ui.root, true)
  assert.equal(getShareMediaWatcherCount(mp4Url), 0)
  assert.equal(getShareMediaWatcherCount(gifUrl), 0)
})

// ---------------------------------------------------------------------------
// R26: Reduced-motion Cloak tour still pauses offscreen & on document.hidden
// ---------------------------------------------------------------------------

test("R26: reduced-motion CloakStage pauses manually-started video offscreen and on tab hide without auto-resuming", (t) => {
  let observerCallback = null
  let observedTarget = null
  let disconnected = false

  class FakeIntersectionObserver {
    constructor(cb) {
      observerCallback = cb
    }
    observe(target) {
      observedTarget = target
    }
    disconnect() {
      disconnected = true
    }
  }

  const fakeDoc = Object.assign(new EventTarget(), {hidden: false})
  const fakeWindow = Object.assign(new EventTarget(), {
    innerHeight: 900,
    matchMedia: () => makeMediaQuery(true),
  })

  installGlobals(t, {
    window: fakeWindow,
    document: fakeDoc,
    IntersectionObserver: FakeIntersectionObserver,
    requestAnimationFrame: () => 1,
    cancelAnimationFrame: () => {},
  })

  const video = el("video", {"data-stage-video": ""})
  video.paused = true
  video.currentTime = 0
  video.playCalls = 0
  video.pauseCalls = 0
  video.play = () => {
    video.playCalls += 1
    video.paused = false
    video.dispatchEvent(new Event("play"))
    return Promise.resolve()
  }
  video.pause = () => {
    video.pauseCalls += 1
    video.paused = true
    video.dispatchEvent(new Event("pause"))
  }

  const still = el("img", {"data-stage-still": "", src: "/still-local.png"})
  const toggleLabel = el("span", {"data-toggle-label": ""}, "Pause")
  const toggleBtn = el("button", {"data-stage-toggle": ""}, toggleLabel)
  const tab = el(
    "button",
    {
      "data-stage-tab": "local",
      "data-start": "0",
      "data-finish": "6",
      "data-still": "/still-local.png",
      "data-alt": "Local workspace",
    },
    el("span", {class: "cloak-showcase__tab-bar"}),
  )
  const root = el("div", {id: "cloak-app-stage"}, video, still, toggleBtn, tab)

  const hookCtx = {el: root}
  CloakStage.mounted.call(hookCtx)

  // Observer MUST be attached even under prefers-reduced-motion: reduce
  assert.equal(observedTarget, root)
  assert.equal(typeof observerCallback, "function")
  assert.equal(video.playCalls, 0)
  assert.equal(toggleLabel.textContent, "Play")

  // Scrolling into view must NOT auto-start under reduced motion
  observerCallback([
    {isIntersecting: true, intersectionRatio: 0.6, boundingClientRect: {top: 100, bottom: 700}},
  ])
  assert.equal(video.playCalls, 0)
  assert.equal(video.paused, true)

  // User manually clicks Play
  toggleBtn.click()
  assert.equal(video.playCalls, 1)
  assert.equal(video.paused, false)
  assert.equal(toggleBtn.getAttribute("aria-pressed"), "false")
  assert.equal(toggleLabel.textContent, "Pause")

  // Scrolling offscreen MUST pause the manually started video
  observerCallback([
    {isIntersecting: false, intersectionRatio: 0, boundingClientRect: {top: -800, bottom: -100}},
  ])
  assert.equal(video.paused, true)
  assert.equal(toggleBtn.getAttribute("aria-pressed"), "true")
  assert.equal(toggleLabel.textContent, "Play")

  // Scrolling back into view must NOT auto-resume under reduced motion
  observerCallback([
    {isIntersecting: true, intersectionRatio: 0.6, boundingClientRect: {top: 100, bottom: 700}},
  ])
  assert.equal(video.playCalls, 1)
  assert.equal(video.paused, true)

  // Single click Play resumes immediately
  toggleBtn.click()
  assert.equal(video.playCalls, 2)
  assert.equal(video.paused, false)

  // Hiding the tab MUST pause the manually started video
  fakeDoc.hidden = true
  fakeDoc.dispatchEvent(new Event("visibilitychange"))
  assert.equal(video.paused, true)
  assert.equal(toggleBtn.getAttribute("aria-pressed"), "true")
  assert.equal(toggleLabel.textContent, "Play")

  // Returning to the tab must NOT auto-resume under reduced motion
  fakeDoc.hidden = false
  fakeDoc.dispatchEvent(new Event("visibilitychange"))
  assert.equal(video.playCalls, 2)
  assert.equal(video.paused, true)

  CloakStage.destroyed.call(hookCtx)
  assert.equal(disconnected, true)
})
