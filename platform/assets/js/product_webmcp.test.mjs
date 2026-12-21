import assert from "node:assert/strict"
import {readFileSync} from "node:fs"
import {test} from "node:test"
import {
  PRODUCT_TOOLS,
  buildAnnotations,
  buildSchema,
  installProductWebMcpTools,
  manifestPathBuilder,
  runSpec,
} from "./product_webmcp.ts"

const keyfleetManifest = JSON.parse(
  readFileSync(new URL("../../priv/keyfleet/tool_manifest.json", import.meta.url), "utf8"),
)
const manifestByName = new Map(keyfleetManifest.tools.map(tool => [tool.name, tool]))

function keyfleetSpec(name) {
  const spec = PRODUCT_TOOLS.keyfleet.find(item => item.name === name)
  assert.ok(spec, `Expected Keyfleet WebMCP spec ${name}`)
  return spec
}

test("keyfleet_workspace_pulse forwards after cursor and polls empty when unchanged", async () => {
  const spec = keyfleetSpec("keyfleet_workspace_pulse")
  const requestedUrls = []

  const fakeFetch = async url => {
    requestedUrls.push(String(url))
    const parsed = new URL(String(url), "https://regents.sh")
    const after = parsed.searchParams.get("after")

    const payload =
      after === "9488"
        ? {
            fleet_id: "fleet_tech_classic",
            activity: [],
            next_after: "9488",
            has_more: false,
            notebooks_configured: true,
          }
        : {
            fleet_id: "fleet_tech_classic",
            activity: [
              {
                seq: 9488,
                key: 9,
                agent_name: "Pira",
                project_title: "marimo lab",
                text: "Agent Pira with Key 9 worked on marimo lab",
              },
            ],
            next_after: "9488",
            has_more: false,
            notebooks_configured: true,
          }

    return new Response(JSON.stringify(payload), {
      status: 200,
      headers: {"content-type": "application/json"},
    })
  }

  const controller = new AbortController()

  const first = await runSpec(spec, {fleet_id: "fleet_tech_classic"}, controller.signal, fakeFetch)
  assert.equal(first.ok, true)
  assert.equal(first.body.activity.length, 1)
  assert.equal(first.body.next_after, "9488")

  const second = await runSpec(
    spec,
    {fleet_id: "fleet_tech_classic", after: first.body.next_after},
    controller.signal,
    fakeFetch,
  )
  assert.equal(second.ok, true)
  assert.deepEqual(second.body.activity, [])
  assert.equal(second.body.next_after, "9488")
  assert.equal(second.body.has_more, false)

  assert.deepEqual(requestedUrls, [
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse",
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse?after=9488",
  ])
})

test("manifestPathBuilder omits blank, null, and undefined cursors", () => {
  const pulsePath = manifestPathBuilder("/api/v1/keyfleet/fleets/{fleet_id}/workspace/pulse")
  assert.equal(
    pulsePath({fleet_id: "fleet_tech_classic", after: ""}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse",
  )
  assert.equal(
    pulsePath({fleet_id: "fleet_tech_classic", after: "   "}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse",
  )
  assert.equal(
    pulsePath({fleet_id: "fleet_tech_classic", after: null}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse",
  )
  assert.equal(
    pulsePath({fleet_id: "fleet_tech_classic", after: undefined}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse",
  )
  assert.equal(
    pulsePath({fleet_id: "fleet_tech_classic", after: "9488"}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/workspace/pulse?after=9488",
  )
})

test("proposals and seasons forward before cursors", () => {
  const proposals = keyfleetSpec("keyfleet_fleet_proposals")
  const seasons = keyfleetSpec("keyfleet_fleet_seasons")

  assert.equal(
    proposals.path({fleet_id: "fleet_tech_classic", before: "12"}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/proposals?before=12",
  )
  assert.equal(
    seasons.path({fleet_id: "fleet_tech_classic", before: "4"}),
    "/api/v1/keyfleet/fleets/fleet_tech_classic/seasons?before=4",
  )
})

test("buildSchema and buildAnnotations align workspace_pulse with canonical manifest", () => {
  const pulseSpec = keyfleetSpec("keyfleet_workspace_pulse")
  const pulseEntry = manifestByName.get("workspace_pulse")
  assert.ok(pulseEntry)

  const hydratedSchema = buildSchema(pulseSpec, pulseEntry)
  assert.ok(hydratedSchema.properties.fleet_id)
  assert.ok(hydratedSchema.properties.after)
  assert.deepEqual(hydratedSchema.required, ["fleet_id"])

  const offlineSchema = buildSchema(pulseSpec, undefined)
  assert.ok(offlineSchema.properties.fleet_id)
  assert.ok(offlineSchema.properties.after)

  const hydratedAnn = buildAnnotations("keyfleet", pulseSpec, pulseEntry)
  assert.equal(hydratedAnn.readOnlyHint, true)
  assert.equal(hydratedAnn.untrustedContentHint, true)

  const offlineAnn = buildAnnotations("keyfleet", pulseSpec, undefined)
  assert.equal(offlineAnn.untrustedContentHint, true)

  assert.doesNotMatch(pulseEntry.description, /without notes, titles or authors/i)
  assert.match(pulseEntry.description, /agent name/i)
  assert.match(pulseEntry.description, /project title/i)
})

test("Autolaunch stock reads encode filter text and use the symbol as a path segment", async () => {
  const specs = new Map(PRODUCT_TOOLS.autolaunch.map(spec => [spec.name, spec]))
  const requested = []
  const fetchRead = async (url, options) => {
    assert.equal(options.method, "GET")
    assert.equal(options.credentials, "omit")
    assert.equal(options.body, undefined)
    requested.push(String(url))
    return Response.json({ok: true})
  }
  const signal = new AbortController().signal
  await runSpec(specs.get("autolaunch_stocks"), {chain: "base", q: "A & B"}, signal, fetchRead)
  await runSpec(specs.get("autolaunch_stock"), {symbol: "NVDAc"}, signal, fetchRead)
  await runSpec(specs.get("autolaunch_opportunities"), {}, signal, fetchRead)
  await runSpec(specs.get("autolaunch_automations"), {}, signal, fetchRead)
  const missing = await runSpec(specs.get("autolaunch_stock"), {}, signal, fetchRead)
  assert.equal(missing.error.code, "invalid_input")
  assert.deepEqual(requested, [
    "/api/v1/autolaunch/stocks?chain=base&q=A+%26+B",
    "/api/v1/autolaunch/stocks/NVDAc",
    "/api/v1/autolaunch/opportunities",
    "/api/v1/autolaunch/automations",
  ])
})

test("a disabled Autolaunch feature stays out of the browser registry after capabilities load", async t => {
  const definitions = new Map()
  const events = new EventTarget()
  const priorWindow = globalThis.window
  globalThis.window = events
  t.after(() => {
    if (priorWindow === undefined) delete globalThis.window
    else globalThis.window = priorWindow
  })
  t.mock.method(globalThis, "fetch", async () =>
    Response.json({
      tools: [
        {name: "autolaunch_earn_products", availability: "unavailable"},
        {name: "autolaunch_swap_prepare", availability: "unavailable", authentication: "siwa_per_request"},
        {name: "autolaunch_stocks", availability: "available"},
      ],
    }),
  )
  installProductWebMcpTools({
    documentElement: {dataset: {product: "autolaunch"}},
    modelContext: {registerTool: (tool, {signal}) => definitions.set(tool.name, signal)},
  })
  await new Promise(resolve => setImmediate(resolve))
  assert.equal(definitions.has("autolaunch_swap_prepare"), false)
  assert.equal(definitions.has("autolaunch_earn_products"), false)
  assert.equal(definitions.get("autolaunch_stocks").aborted, false)
  events.dispatchEvent(new Event("pagehide"))
  assert.equal(definitions.get("autolaunch_stocks").aborted, true)
})

test("Autolaunch research tools preserve their schema and issue public GETs offline", async () => {
  const cases = [
    ["autolaunch_trade_spreads", {symbols: "AAPL,NVDA", amount: "12.000001"}, "/api/v1/autolaunch/trade/spreads"],
    ["autolaunch_strategy_plan", {goal: "optimize_yield", amount: "100", vault_apys: '{"aave-usdc":340}'}, "/api/v1/autolaunch/strategies/plan"],
    ["autolaunch_strategy_plan", {goal: "optimize_yield", amount: "100", vault_apys: {"aave-usdc": 340}}, "/api/v1/autolaunch/strategies/plan"],
    ["autolaunch_automations", {}, "/api/v1/autolaunch/automations"],
  ]
  for (const [name, args, path] of cases) {
    const spec = PRODUCT_TOOLS.autolaunch.find(tool => tool.name === name)
    assert.ok(spec)
    for (const field of Object.keys(args)) assert.ok(buildSchema(spec).properties[field])
    const result = await runSpec(spec, args, new AbortController().signal, async (route, options) => {
      const url = new URL(route, "https://regents.sh")
      assert.equal(url.pathname, path)
      for (const [key, value] of Object.entries(args)) {
        assert.equal(url.searchParams.get(key), typeof value === "string" ? value : JSON.stringify(value))
      }
      assert.equal(options.method, "GET")
      assert.equal(options.credentials, "omit")
      return Response.json({data: {ok: true}})
    })
    assert.deepEqual(result.body, {data: {ok: true}})
  }
})

test("research reads reject invalid fields before sending a GET", async () => {
  const plan = PRODUCT_TOOLS.autolaunch.find(tool => tool.name === "autolaunch_strategy_plan")
  const required = {amount: "10", goal: "optimize_yield"}
  for (const extra of [{amount: 10}, {vault_apys: []}, {execution_quotes: false}, {unknown: null}]) {
    const result = await runSpec(plan, {...required, ...extra}, new AbortController().signal, () => {
      assert.fail("Invalid arguments reached the HTTP transport")
    })
    assert.equal(result.error.code, "invalid_input")
  }
})

test("Patchbay registers commerce tools and sends their exact inputs", async t => {
  const manifest = JSON.parse(
    readFileSync(new URL("../../priv/patchbay/tool_manifest.json", import.meta.url), "utf8"),
  )
  const entries = new Map(manifest.tools.map(tool => [tool.name, tool]))
  const registered = new Map()
  const requests = []
  t.mock.method(globalThis, "fetch", async (path, options) => {
    if (path === "/api/v1/patchbay/capabilities") return Response.json(manifest)
    requests.push({path, method: options.method, body: options.body})
    return Response.json({})
  })
  globalThis.window = new EventTarget()
  t.after(() => { delete globalThis.window })
  installProductWebMcpTools({
    documentElement: {dataset: {product: "patchbay"}},
    modelContext: {registerTool(tool) { registered.set(tool.name, tool) }},
  })
  await new Promise(resolve => setImmediate(resolve))

  const manifestText = '  {"title": "Buyer offer"}\n'
  const cases = [
    ["patchbay_search_services", {source: "curated", new: true}, "services?source=curated&new=true"],
    ["patchbay_digest", {focus: "x402", limit: 3, since: "2026-11-30T00:00:00+01:00"}, "digest?focus=x402&limit=3&since=2026-11-30T00%3A00%3A00%2B01%3A00"],
    ["patchbay_list_reviews", {verdict: "caution", domain: "api", limit: 3}, "reviews?verdict=caution&domain=api&limit=3"],
    ["patchbay_list_automations", {category: "offers"}, "automations?category=offers"],
    ["patchbay_verify_offer_campaign", {manifest_json: manifestText, expected_campaign_id: "expected"}, "offers/verify"],
  ]

  for (const [name, inputs, path] of cases) {
    const tool = registered.get(name)
    const entry = entries.get(name)
    assert.ok(tool, name)
    assert.deepEqual(tool.inputSchema, entry.input_schema)
    assert.equal((await tool.execute(inputs)).ok, true)
    const request = requests.at(-1)
    assert.equal(request.path, "/api/v1/patchbay/" + path)
    assert.equal(request.method, entry.http.method)
    if (request.method === "POST") assert.deepEqual(JSON.parse(request.body), inputs)
  }

  assert.ok(registered.has("patchbay_services"))
})

test("Autolaunch WebMCP exposes zero-auth Base DeFi prepare/quote tools without a host signer, suppresses signed writes in prelaunch, and supports 18-decimal WETH amounts", async t => {
  const earnManifest = JSON.parse(
    readFileSync(new URL("../../priv/autolaunch/earn_tools.json", import.meta.url), "utf8"),
  )
  const tradeManifest = JSON.parse(
    readFileSync(new URL("../../priv/autolaunch/trade_tools.json", import.meta.url), "utf8"),
  )
  const bidsManifest = JSON.parse(
    readFileSync(new URL("../../priv/autolaunch/agent_bids_tools.json", import.meta.url), "utf8"),
  )

  const basePayload = {
    audience: "regents",
    proof_headers: [
      "x-siwa-signature",
      "x-siwa-signature-input",
      "x-siwa-receipt",
      "x-key-id",
      "x-timestamp",
      "x-agent-wallet-address",
      "x-agent-chain-id",
      "content-digest",
    ],
    tools: [...earnManifest.tools, ...tradeManifest.tools, ...bidsManifest.tools],
  }

  // 1) prelaunch_read_only: true hides signed write/prepare tools (e.g. bid prepare) while exposing zero-auth Base DeFi prepare/quote tools without regentsSign
  const preRegistered = new Map()
  const publicRequests = []
  t.mock.method(globalThis, "fetch", async (path, options) => {
    if (path === "/api/v1/autolaunch/capabilities") {
      return Response.json({...basePayload, prelaunch_read_only: true})
    }
    publicRequests.push({
      path,
      method: options?.method,
      headers: options?.headers,
      body: options?.body ? JSON.parse(options.body) : null,
    })
    return Response.json({data: {ok: true}})
  })
  globalThis.window = Object.assign(new EventTarget(), {location: {origin: "https://regents.sh"}})
  t.after(() => {
    delete globalThis.window
    delete globalThis.regentsSign
  })
  installProductWebMcpTools({
    documentElement: {dataset: {product: "autolaunch"}},
    querySelector: () => ({content: "https://regents.sh"}),
    modelContext: {registerTool(tool) { preRegistered.set(tool.name, tool) }},
  })
  await new Promise(resolve => setImmediate(resolve))

  assert.equal(preRegistered.has("autolaunch_bid_prepare"), false)
  assert.equal(preRegistered.has("autolaunch_earn_positions"), true)
  assert.equal(preRegistered.has("autolaunch_trade_prepare"), true)
  assert.equal(preRegistered.has("autolaunch_earn_quote"), true)
  assert.equal(preRegistered.has("autolaunch_earn_prepare"), true)

  // Execute all 3 zero-auth WebMCP tools with NO window.regentsSign host signer (including 18-decimal WETH strings & integer amounts)
  assert.equal(
    (await preRegistered.get("autolaunch_trade_prepare").execute({
      chain: "base",
      sell: "USDC",
      buy: "WETH",
      amount: "100",
      signer: "jesse.base.eth",
    })).ok,
    true,
  )
  assert.equal(
    (await preRegistered.get("autolaunch_earn_quote").execute({
      product: "aave-usdc",
      kind: "deposit",
      amount: 1000000,
      signer: "jesse.base.eth",
    })).ok,
    true,
  )
  assert.equal(
    (await preRegistered.get("autolaunch_earn_prepare").execute({
      product: "aave-weth",
      kind: "deposit",
      amount: "1000000000000000000",
      signer: "jesse.base.eth",
    })).ok,
    true,
  )

  assert.deepEqual(
    publicRequests.map(r => ({path: r.path, method: r.method, client: r.headers?.["x-regent-client"], body: r.body})),
    [
      {
        path: "/api/v1/autolaunch/trade/steps",
        method: "POST",
        client: "webmcp/autolaunch_trade_prepare",
        body: {chain: "base", sell: "USDC", buy: "WETH", amount: "100", signer: "jesse.base.eth"},
      },
      {
        path: "/api/v1/autolaunch/earn/quote",
        method: "POST",
        client: "webmcp/autolaunch_earn_quote",
        body: {product: "aave-usdc", kind: "deposit", amount: "1000000", signer: "jesse.base.eth"},
      },
      {
        path: "/api/v1/autolaunch/earn/steps",
        method: "POST",
        client: "webmcp/autolaunch_earn_prepare",
        body: {product: "aave-weth", kind: "deposit", amount: "1000000000000000000", signer: "jesse.base.eth"},
      },
    ],
  )

  // 2) prelaunch_read_only: false also registers signed prepare tools (e.g. autolaunch_bid_prepare)
  const openRegistered = new Map()
  t.mock.method(globalThis, "fetch", async path => {
    if (path === "/api/v1/autolaunch/capabilities") {
      return Response.json({...basePayload, prelaunch_read_only: false})
    }
    return Response.json({data: {ok: true}})
  })
  installProductWebMcpTools({
    documentElement: {dataset: {product: "autolaunch"}},
    querySelector: () => ({content: "https://regents.sh"}),
    modelContext: {registerTool(tool) { openRegistered.set(tool.name, tool) }},
  })
  await new Promise(resolve => setImmediate(resolve))

  assert.equal(openRegistered.has("autolaunch_bid_prepare"), true)
  assert.equal(openRegistered.has("autolaunch_trade_prepare"), true)
  assert.equal(openRegistered.has("autolaunch_earn_prepare"), true)
})

test("Keyfleet registers and executes public and signed tools from its capabilities", async t => {
  const tools = new Map()
  const requests = []
  const signed = []
  const origin = "https://regents.sh"
  const events = new EventTarget()
  const windowBefore = globalThis.window
  const signerBefore = globalThis.regentsSign
  globalThis.window = Object.assign(events, {location: new URL(origin)})
  t.after(() => {
    events.dispatchEvent(new Event("pagehide"))
    if (windowBefore === undefined) delete globalThis.window
    else globalThis.window = windowBefore
    if (signerBefore === undefined) delete globalThis.regentsSign
    else globalThis.regentsSign = signerBefore
  })
  t.mock.method(globalThis, "fetch", async (url, options) => {
    if (url === "/api/v1/keyfleet/capabilities") return Response.json(keyfleetManifest)
    requests.push({url, ...options})
    return Response.json({received: true})
  })
  const signedSigner = async request => {
    signed.push(request)
    return {headers: Object.fromEntries(
      keyfleetManifest.proof_headers
        .filter(h => h !== "content-digest" || request.body !== undefined)
        .map(h => [h, "test-proof"]),
    )}
  }
  globalThis.regentsSign = signedSigner
  const registered = Promise.withResolvers()
  const document = Object.assign(new EventTarget(), {
    documentElement: {dataset: {product: "keyfleet"}},
    querySelector: () => ({content: origin}),
    modelContext: {
      registerTool(tool) {
        assert.equal(tools.has(tool.name), false)
        tools.set(tool.name, tool)
        if (tool.name === "trading_paper_ledger") registered.resolve()
      },
    },
  })
  installProductWebMcpTools(document)
  await registered.promise

  const catalogEntry = manifestByName.get("skills_list")
  for (const name of ["keyfleet_skills_list", catalogEntry.interfaces.webmcp]) {
    const catalog = tools.get(name)
    assert.equal(catalog.annotations.readOnlyHint, true)
    assert.deepEqual(catalog.inputSchema.required, [])
    assert.deepEqual((await catalog.execute({})).body, {received: true})
    assert.equal(requests.at(-1).url, "/api/v1/keyfleet/skills")
    assert.equal(requests.at(-1).credentials, "omit")
  }

  const fleet = "/api/v1/keyfleet/fleets/trading_alpha"
  for (const [name, filters, path] of [
    ["keyfleet_fleet_season", {number: "2", horizon: "7d", after: "a+b/="}, "/seasons/2?horizon=7d&after=a%2Bb%2F%3D"],
    ["keyfleet_fleet_seasons_leaderboard", {horizon: "all"}, "/seasons/leaderboard?horizon=all"],
    ["keyfleet_fleet_trading_takes", {state: "active", symbol: "BTC-USD"}, "/trading/takes?state=active&symbol=BTC-USD"],
  ]) {
    const tool = tools.get(name)
    assert.equal(tool.annotations.readOnlyHint, true)
    assert.equal(tool.annotations.untrustedContentHint, true)
    const result = await tool.execute({fleet_id: "trading_alpha", ...filters})
    assert.equal(result.ok, true)
    assert.equal(requests.at(-1).url, fleet + path)
    assert.equal(requests.at(-1).credentials, "omit")
    assert.equal(requests.at(-1).body, undefined)
  }

  // Signed tools are labeled up front with their pairing requirement
  assert.match(tools.get("personal_fleets_list").description, /^\[Requires SIWA \+ pairing\] /)
  assert.match(tools.get("trading_takes_open").description, /^\[Requires SIWA \+ pairing \+ fleet Key\] /)

  // If the signer disappears mid-session, calling a signed tool refuses cleanly
  delete globalThis.regentsSign
  const denied = await tools.get("personal_fleets_list").execute({})
  assert.equal(denied.error.code, "agent_auth_required")
  assert.equal(requests.length, 5)

  globalThis.regentsSign = signedSigner
  const agent = "/api/v1/keyfleet/agent"
  for (const [name, input, method, path, body] of [
    ["personal_fleets_list", {}, "GET", agent + "/personal-fleets", undefined],
    ["trading_takes_list", {fleet_id: "pf_example", symbol: "BTC-USD"}, "POST", agent + "/fleets/pf_example/trading/takes/list", {symbol: "BTC-USD"}],
    ["trading_takes_open", {fleet_id: "pf_example", title: "Case", symbol: "BTC-USD", thesis: "Evidence"}, "POST", agent + "/fleets/pf_example/trading/takes", {title: "Case", symbol: "BTC-USD", thesis: "Evidence"}],
  ]) {
    const tool = tools.get(name)
    assert.deepEqual(tool.inputSchema.properties, manifestByName.get(name).input_schema.properties)
    const result = await tool.execute(input)
    assert.equal(result.ok, true)
    const proof = signed.at(-1)
    const sent = requests.at(-1)
    assert.equal(proof.method, method)
    assert.equal(proof.path, path)
    assert.equal(sent.url, origin + proof.path)
    assert.equal(sent.method, proof.method)
    assert.equal(sent.body, proof.body)
    assert.deepEqual(proof.body && JSON.parse(proof.body), body)
  }
})

test("readiness counts confirmed registrations even if the browser declines one tool", async t => {
  const {installProductWebMcpTools} = await import("./product_webmcp.ts")
  const doc = new EventTarget()
  const browser = new EventTarget()
  const product = "keyfleet"
  const registered = []
  doc.documentElement = {dataset: {product}}
  doc.modelContext = {
    async registerTool(tool) {
      if (registered.length === 1 && tool.name === PRODUCT_TOOLS.keyfleet[1].name) {
        throw new Error("unavailable in this browser")
      }
      registered.push(tool.name)
    },
  }

  const originalWindow = globalThis.window
  globalThis.window = browser
  t.after(() => {
    if (originalWindow === undefined) delete globalThis.window
    else globalThis.window = originalWindow
  })
  const fetch = t.mock.method(globalThis, "fetch", async path => {
    assert.equal(path, "/api/v1/keyfleet/capabilities")
    return Response.json({tools: []})
  })
  const finished = new Promise(resolve => {
    doc.addEventListener("regents:product-tools", () => {
      if (doc.documentElement.dataset.webmcpRegistration.includes("registered")) resolve()
    })
  })
  installProductWebMcpTools(doc)
  await finished
  assert.equal(registered.length, PRODUCT_TOOLS.keyfleet.length - 1)
  assert.equal(doc.documentElement.dataset.webmcpRegistration,
    `${registered.length} product tools registered in this browser. 1 failed to register.`)
  assert.equal(fetch.mock.callCount(), 1)
})

test("WebMCP readiness requires a callable registration interface", async () => {
  const {supportsWebMcp} = await import("./hooks/webmcp_readiness.ts")
  for (const modelContext of [undefined, null, {}, {registerTool: true}]) {
    assert.equal(supportsWebMcp({modelContext}), false)
  }
  assert.equal(supportsWebMcp({modelContext: {registerTool() {}}}), true)
  assert.equal(
    supportsWebMcp({
      modelContext: undefined,
      defaultView: {navigator: {modelContext: {registerTool() {}}}},
    }),
    true,
  )
})

test("patchbay_get_thread WebMCP tool accepts both id and thread_id", async () => {
  const {PRODUCT_TOOLS, runSpec} = await import("./product_webmcp.ts")
  const spec = PRODUCT_TOOLS.patchbay.find(item => item.name === "patchbay_get_thread")
  assert.ok(spec)
  const urls = []
  const fakeFetch = async url => {
    urls.push(url)
    return Response.json({ok: true})
  }
  const missing = await runSpec(spec, {}, new AbortController().signal, fakeFetch)
  assert.equal(missing.ok, false)
  assert.equal(missing.error.code, "invalid_input")

  const byId = await runSpec(spec, {id: "thr-1"}, new AbortController().signal, fakeFetch)
  assert.equal(byId.ok, true)
  const byThreadId = await runSpec(spec, {thread_id: "thr-2"}, new AbortController().signal, fakeFetch)
  assert.equal(byThreadId.ok, true)
  assert.deepEqual(urls, [
    "/api/v1/patchbay/forum/threads/thr-1",
    "/api/v1/patchbay/forum/threads/thr-2",
  ])
})

test("Patchbay exposes canonical Hosted MCP names alongside legacy WebMCP aliases and forwards known-fixes query", async () => {
  const byName = new Map(PRODUCT_TOOLS.patchbay.map(spec => [spec.name, spec]))
  const patchbayManifest = JSON.parse(
    readFileSync(new URL("../../priv/patchbay/tool_manifest.json", import.meta.url), "utf8"),
  )
  const manifestByName = new Map(patchbayManifest.tools.map(tool => [tool.name, tool]))

  const canonicalPairs = [
    ["patchbay_get_help", "patchbay_help", "get_patchbay_help", "/api/v1/patchbay/forum/help"],
    ["patchbay_read_offers", "patchbay_offers", "read_offers", "/api/v1/patchbay/offers"],
    [
      "patchbay_read_wallet_bench",
      "patchbay_wallet_bench",
      "read_wallet_bench",
      "/api/v1/patchbay/wallet-bench",
    ],
    [
      "patchbay_list_critical_cves",
      "patchbay_critical_cves",
      "patchbay_list_critical_cves",
      "/api/v1/patchbay/security/criticals",
    ],
    [
      "patchbay_list_playbooks",
      "patchbay_playbooks",
      "patchbay_list_playbooks",
      "/api/v1/patchbay/playbooks",
    ],
    [
      "patchbay_get_known_fixes",
      "patchbay_known_fixes",
      "get_known_fixes",
      "/api/v1/patchbay/known-fixes",
    ],
  ]

  for (const [canonical, legacy, manifestKey, expectedBase] of canonicalPairs) {
    const canonSpec = byName.get(canonical)
    const legacySpec = byName.get(legacy)
    const manifestEntry = manifestByName.get(manifestKey)
    assert.ok(canonSpec, `missing canonical WebMCP spec ${canonical}`)
    assert.ok(legacySpec, `missing legacy WebMCP alias ${legacy}`)
    assert.ok(manifestEntry, `missing manifest entry ${manifestKey}`)
    assert.equal(manifestEntry.webmcp_name, canonical)
    assert.equal(manifestEntry.interfaces?.webmcp, canonical)
    assert.equal(canonSpec.path({}), expectedBase)
    assert.equal(legacySpec.path({}), expectedBase)
  }

  const urls = []
  const fakeFetch = async url => {
    urls.push(String(url))
    return Response.json({site: "all", known_fixes: [], next_step: ""})
  }
  const res = await runSpec(
    byName.get("patchbay_get_known_fixes"),
    {query: "x402 402"},
    new AbortController().signal,
    fakeFetch,
  )
  assert.equal(res.ok, true)
  assert.deepEqual(urls, ["/api/v1/patchbay/known-fixes?q=x402+402"])
})

test("Keyfleet scopes WebMCP tools per route, keeps signed-out catalogs small, and labels pairing up front", async t => {
  const {installProductWebMcpTools, keyfleetRouteScope} = await import("./product_webmcp.ts")
  const {installPublicTools} = await import("./public_tools.ts")
  assert.equal(keyfleetRouteScope("/keyfleet/classic/1/workspace"), "workspace")
  assert.equal(keyfleetRouteScope("/keyfleet/classic/1/worldline"), "worldline")
  assert.equal(keyfleetRouteScope("/keyfleet/classic/1/proposals"), "governance")
  assert.equal(keyfleetRouteScope("/keyfleet/classic/1"), "hall")

  // Synthesize a 154-tool Keyfleet capability manifest like production
  const syntheticTools = [
    {
      name: "workspace_board",
      title: "Board",
      description: "Read the workspace board.",
      requires: "siwa_and_pairing_and_product_rights",
      authentication: "siwa_per_request",
      effect: "read",
      request: {method: "GET", path: "/api/v1/keyfleet/agent/workspace/board"},
      input_schema: {type: "object", properties: {}, required: []},
    },
    {
      name: "workspace_edit",
      title: "Edit task",
      description: "Edit a task.",
      requires: "siwa_and_pairing_and_product_rights",
      authentication: "siwa_per_request",
      effect: "write",
      request: {method: "POST", path: "/api/v1/keyfleet/agent/workspace/edit"},
      input_schema: {type: "object", properties: {}, required: []},
    },
    ...Array.from({length: 25}, (_, i) => ({
      name: `workspace_op_${i}`,
      description: `Workspace op ${i}`,
      requires: "siwa_and_pairing_and_product_rights",
      authentication: "siwa_per_request",
      effect: i % 2 === 0 ? "read" : "write",
      request: {method: "GET", path: `/api/v1/keyfleet/agent/workspace/${i}`},
      input_schema: {type: "object", properties: {}, required: []},
    })),
    ...Array.from({length: 40}, (_, i) => ({
      name: `trading_op_${i}`,
      description: `Trading op ${i}`,
      requires: "siwa_and_pairing",
      authentication: "siwa_per_request",
      effect: "read",
      request: {method: "GET", path: `/api/v1/keyfleet/agent/trading/${i}`},
      input_schema: {type: "object", properties: {}, required: []},
    })),
    ...Array.from({length: 40}, (_, i) => ({
      name: `proposals_op_${i}`,
      description: `Proposals op ${i}`,
      requires: "siwa_and_pairing_and_product_rights",
      authentication: "siwa_per_request",
      effect: "read",
      request: {method: "GET", path: `/api/v1/keyfleet/agent/proposals/${i}`},
      input_schema: {type: "object", properties: {}, required: []},
    })),
    ...Array.from({length: 35}, (_, i) => ({
      name: `leader_op_${i}`,
      description: `Leader op ${i}`,
      requires: "siwa_and_pairing",
      authentication: "siwa_per_request",
      effect: "read",
      request: {method: "GET", path: `/api/v1/keyfleet/agent/leader/${i}`},
      input_schema: {type: "object", properties: {}, required: []},
    })),
  ]

  const origin = "https://regents.sh"
  const events = new EventTarget()
  const windowBefore = globalThis.window
  const signerBefore = globalThis.regentsSign
  delete globalThis.regentsSign
  globalThis.window = Object.assign(events, {
    location: new URL(`${origin}/keyfleet/classic/1/worldline?show=list`),
  })
  t.after(() => {
    events.dispatchEvent(new Event("pagehide"))
    if (windowBefore === undefined) delete globalThis.window
    else globalThis.window = windowBefore
    if (signerBefore === undefined) delete globalThis.regentsSign
    else globalThis.regentsSign = signerBefore
  })

  t.mock.method(globalThis, "fetch", async url => {
    if (url === "/api/v1/keyfleet/capabilities") {
      return Response.json({
        audience: origin,
        proof_headers: [],
        tools: [
          {
            name: "docs",
            title: "Documentation",
            description: "Read Keyfleet docs",
            authentication: "public",
            availability: "available",
            effect: "read",
            http: {method: "GET", path: "/docs/keyfleet", accept: "text/markdown"},
          },
          {
            name: "about",
            title: "About Keyfleet",
            description: "Read Keyfleet overview",
            authentication: "public",
            availability: "available",
            effect: "read",
            http: {method: "GET", path: "/keyfleet/about", accept: "text/markdown"},
          },
          ...syntheticTools,
        ],
      })
    }
    return Response.json({fleets: []})
  })

  const active = new Map()
  const countSpan = {textContent: "154 WebMCP Tools"}
  const footerButton = {
    dataset: {},
    attrs: new Map(),
    querySelector: sel => (sel === "[data-agent-tools-count]" ? countSpan : null),
    setAttribute(k, v) { this.attrs.set(k, v) },
  }
  const dialogTitle = {textContent: "Agents see 154 WebMCP Tools"}
  const doc = Object.assign(new EventTarget(), {
    documentElement: {dataset: {product: "keyfleet"}},
    querySelector: sel => {
      if (sel === "dialog[data-agent-tools] h2") return dialogTitle
      return {content: origin}
    },
    querySelectorAll: sel =>
      sel === "button.agent-tools-button[data-agent-tools-open]" ? [footerButton] : [],
    modelContext: {
      registerTool(tool, {signal}) {
        assert.equal(active.has(tool.name), false, `duplicate live tool ${tool.name}`)
        active.set(tool.name, tool)
        signal.addEventListener("abort", () => active.delete(tool.name))
      },
    },
  })

  const waitReg = () =>
    new Promise(resolve => {
      const onEvt = () => {
        if (doc.documentElement.dataset.webmcpRegistration?.includes("registered")) {
          doc.removeEventListener("regents:product-tools", onEvt)
          resolve()
        }
      }
      doc.addEventListener("regents:product-tools", onEvt)
    })

  // 1) Signed-out on Timeline (/worldline): small public catalog only — NO staking prep, NO task edits!
  let done = waitReg()
  installPublicTools(doc)
  installProductWebMcpTools(doc)
  await done

  assert.equal(active.has("regents_stake_prepare_steps"), false)
  assert.equal(active.has("workspace_edit"), false)
  assert.equal(active.has("workspace_op_0"), false)
  assert.equal(active.has("keyfleet_fleets_list"), true)
  assert.equal(active.has("keyfleet_fleet_publications"), true)
  assert.equal(active.has("keyfleet_docs"), true)
  assert.equal(active.has("keyfleet_about"), true)
  const signedOutTotal = Number(doc.documentElement.dataset.webmcpRouteCount)
  assert.equal(signedOutTotal, active.size)
  assert.ok(signedOutTotal <= 45, `expected small signed-out catalog <=45, got ${signedOutTotal}`)
  assert.equal(countSpan.textContent, `${signedOutTotal} WebMCP Tools`)
  assert.equal(footerButton.attrs.get("aria-label"), `Agents see ${signedOutTotal} WebMCP Tools`)
  assert.equal(dialogTitle.textContent, `Agents see ${signedOutTotal} WebMCP Tools`)

  // Public fleet reads (including public outputs index) execute cleanly unsigned
  const res = await active.get("keyfleet_fleets_list").execute({})
  assert.equal(res.ok, true)
  const pubRes = await active.get("keyfleet_fleet_publications").execute({
    fleet_id: "fleet_tech_classic",
    project: "virtual-cell",
  })
  assert.equal(pubRes.ok, true)

  // 2) Signed-in on Timeline (/worldline): read-focused signed tools labeled up front, STILL no task edits!
  globalThis.regentsSign = async () => ({headers: {}})
  done = waitReg()
  events.dispatchEvent(new Event("phx:page-loading-stop"))
  await done
  assert.equal(active.has("regents_stake_prepare_steps"), true)
  assert.match(active.get("regents_stake_prepare_steps").description, /^\[Requires SIWA \+ pairing\] /)
  assert.equal(active.has("workspace_board"), true)
  assert.match(active.get("workspace_board").description, /^\[Requires SIWA \+ pairing \+ fleet Key\] /)
  assert.equal(active.has("workspace_edit"), false)

  // 3) Signed-in navigation to Workspace: workspace ops active and clearly labeled
  done = waitReg()
  globalThis.window.location = new URL(`${origin}/keyfleet/classic/1/workspace`)
  events.dispatchEvent(new Event("phx:page-loading-stop"))
  await done
  assert.equal(active.has("workspace_op_0"), true)
  assert.equal(active.has("workspace_edit"), true)
  assert.equal(active.has("trading_op_0"), false)
  assert.equal(active.has("proposals_op_0"), false)
  const workRouteCount = Number(doc.documentElement.dataset.webmcpRouteCount)
  assert.ok(workRouteCount > signedOutTotal && workRouteCount < 154)
  assert.equal(countSpan.textContent, `${workRouteCount} WebMCP Tools`)

  // 4) Navigation to Governance swaps scopes cleanly with zero stale handles or duplicates
  const staleWorkspaceTool = active.get("workspace_op_0")
  done = waitReg()
  globalThis.window.location = new URL(`${origin}/keyfleet/classic/1/proposals`)
  events.dispatchEvent(new Event("phx:page-loading-stop"))
  await done
  assert.equal(active.has("proposals_op_0"), true)
  assert.equal(active.has("keyfleet_docs"), true)
  assert.equal(active.has("keyfleet_fleet_publications"), true)
  assert.equal(active.has("workspace_op_0"), false)
  const govRouteCount = Number(doc.documentElement.dataset.webmcpRouteCount)
  assert.notEqual(govRouteCount, workRouteCount)
  assert.equal(countSpan.textContent, `${govRouteCount} WebMCP Tools`)

  // Calling a stale handle after navigation returns a retryable re-discovery hint (#9)
  const staleResult = await staleWorkspaceTool.execute({})
  assert.equal(staleResult.ok, false)
  assert.equal(staleResult.error.code, "aborted")
  assert.equal(staleResult.error.retryable, true)
  assert.match(staleResult.error.hint, /Re-discover/i)

  done = waitReg()
  globalThis.window.location = new URL(`${origin}/keyfleet/classic/1`)
  events.dispatchEvent(new Event("phx:page-loading-stop"))
  await done
  assert.equal(active.has("keyfleet_fleets_list"), true)
  assert.equal(active.has("proposals_op_0"), false)
})
