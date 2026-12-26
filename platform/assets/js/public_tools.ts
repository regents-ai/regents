// WebMCP (document.modelContext): the read tools every regents.sh page offers.
// Every tool is described once, in priv/tool_manifest.json; this file adds only
// the request each one makes. None of them opens a wallet. A signed tool takes only
// its input; the agent's browser host signs the exact request (window.regentsSign),
// so no key, signature or receipt passes through the page.
import rawManifest from "../../priv/tool_manifest.json" with {type: "json"}
import {Refused, signedTools, type SignedOperation} from "../vendor/regent_agent_access/signed_tools.ts"
import {resolveModelContext} from "./hooks/webmcp_readiness.ts"
import {report, visitId} from "./visit_log.ts"

type ToolManifest = {
  audience: string
  proof_headers: readonly string[]
  tools: Entry[]
}

const manifest = rawManifest as ToolManifest

type Json = null | boolean | number | string | Json[] | {[key: string]: Json}
type Input = Record<string, string>
type Property = {type: string; enum?: string[]; description?: string}
type Schema = {
  type: "object"
  properties: Record<string, Property>
  required: string[]
  additionalProperties: false
}
type Annotations = {readOnlyHint: boolean; untrustedContentHint: boolean; consequentialHint: boolean}
type Entry = {
  name: string
  title: string
  description: string
  input_schema: Schema
  annotations: Annotations
  requires: "none" | "siwa" | "siwa_and_pairing"
  authentication: string
}
type Failure = {
  ok: false
  error: {
    code: "invalid_input" | "aborted" | "network_error" | "invalid_response"
    message: string
  }
}

type Tool = {
  name: string
  title: string
  description: string
  inputSchema: Schema
  annotations: Annotations
  execute(input: unknown, client?: unknown): Promise<unknown>
}
type ModelContext = {registerTool(tool: Tool, options: {signal: AbortSignal}): Promise<void> | void}
type Request = {path: string; accept: "application/json" | "text/markdown"}

const json = "application/json"
// The pages regents_about reads, by the manifest's page names.
const pages: Record<string, string> = {
  about: "/about",
  contact: "/contact",
  docs: "/docs",
  "docs-limits": "/docs/limits",
  "docs-errors": "/docs/errors",
  "docs-products": "/docs/products",
  "docs-reading": "/docs/reading",
  "docs-profiles": "/docs/profiles",
  "docs-pairing": "/docs/pairing",
  "docs-agent-reads": "/docs/agent-reads",
  "docs-webmcp": "/docs/webmcp",
  "docs-claims": "/docs/claims",
  "docs-staking": "/docs/staking",
  "docs-contracts": "/docs/contracts",
  "docs-changes": "/docs/changes",
  "docs-trust-boundaries": "/docs/trust-boundaries",
  "docs-cloak": "/docs/cloak",
  "docs-cloak-reference": "/docs/cloak/reference",
  "docs-cloak-install": "/docs/cloak/install",
  "docs-cloak-wallets": "/docs/cloak/wallets",
  "docs-siwa": "/docs/siwa",
  "docs-mcp": "/docs/mcp",
  "docs-cli": "/docs/cli",
  "docs-cutover": "/docs/cutover",
  "docs-keyfleet": "/docs/keyfleet",
  "docs-patchbay": "/docs/patchbay",
  "docs-techtree": "/docs/techtree",
  "docs-autolaunch": "/docs/autolaunch",
  start: "/start",
  privacy: "/privacy",
  terms: "/terms",
}
const requests: Record<string, (input: Input) => Request> = {
  regents_stake_summary: () => ({path: "/api/v1/staking/summary", accept: json}),
  regents_health: () => ({path: "/api/v1/health", accept: json}),
  regents_docs_search: input => ({path: `/api/v1/docs/search?${new URLSearchParams({query: input.query})}`, accept: json}),
  regents_docs_read: input => ({path: `/api/v1/docs/read?${new URLSearchParams({path: input.path})}`, accept: json}),
  regents_about: input => ({path: pages[input.page], accept: "text/markdown"}),
  regents_products: () => ({path: "/api/v1/products", accept: json}),
  regents_product: input => ({path: `/api/v1/products/${encodeURIComponent(input.slug)}`, accept: json}),
  list_regents_webmcp_tools: () => ({path: "/api/v1/site-tools/regents", accept: json}),
  list_patchbay_webmcp_tools: () => ({path: "/api/v1/site-tools/patchbay", accept: json}),
  list_autolaunch_webmcp_tools: () => ({path: "/api/v1/site-tools/autolaunch", accept: json}),
  list_techtree_webmcp_tools: () => ({path: "/api/v1/site-tools/techtree", accept: json}),
  list_keyfleet_webmcp_tools: () => ({path: "/api/v1/site-tools/keyfleet", accept: json}),
  list_all_webmcp_tools: () => ({path: "/api/v1/site-tools", accept: json}),
  get_siwa_connection_help: () => ({path: "/api/v1/site-tools/siwa", accept: json}),
  regents_public_profile: input => ({path: `/api/v1/regents/${encodeURIComponent(input.slug)}`, accept: json}),
  regents_research_list: input => ({path: readingList("papers", input), accept: json}),
  regents_research_map: input => ({path: readingList("papers/map", input), accept: json}),
  regents_research_paper: input => ({path: `/api/v1/reading/papers/${encodeURIComponent(input.id)}`, accept: json}),
  regents_articles_list: input => ({path: readingList("articles", input), accept: json}),
  regents_article: input => ({path: `/api/v1/reading/articles/${encodeURIComponent(input.slug)}`, accept: json}),
  regents_literature: () => ({path: "/api/v1/reading/literature", accept: json}),
}

function readingList(collection: "papers" | "papers/map" | "articles", input: Input): string {
  const query = new URLSearchParams(input).toString()
  return `/api/v1/reading/${collection}${query ? `?${query}` : ""}`
}

function failure(code: Failure["error"]["code"], message: string): Failure {
  return {ok: false, error: {code, message}}
}

const invalidInput = () => failure("invalid_input", "Use the documented fields and values.")
const cancelled = () => ({
  ok: false as const,
  error: {
    code: "aborted" as const,
    retryable: true,
    hint: "This tool handle was invalidated by navigation or cancellation. Re-discover current tools from document.modelContext and retry without persisting browser-generated handle suffixes.",
    message: "The read was cancelled.",
  },
})

// Reasons that mean the tool itself is set up wrongly, not the agent's input.
const siteFaults = new Set(["invalid_operation", "invalid_path", "invalid_request_header", "unsupported_field_type"])

// The signing transport refuses with a reason such as "missing_field:title".
// The agent reads it in words; the reason itself stays in details.
const invalid = (error: unknown) => {
  const reason = error instanceof Error ? error.message : String(error)
  return {ok: false, error: {
    code: "invalid_request",
    message: explain(reason),
    hint: siteFaults.has(reason.split(":", 1)[0])
      ? "Use another way in, such as the API, and tell the site's team."
      : "Check the input against this tool's schema, then call the tool again.",
    details: {reason},
  }}
}

function explain(reason: string): string {
  const [kind, field] = reason.split(":", 2)
  switch (kind) {
    case "invalid_input": return "Send an object of named fields."
    case "missing_field": return `${field} is required.`
    case "invalid_field": return `${field} is not a field of this tool, or is not the kind of value it takes.`
    case "invalid_path_field": return `${field} must be a name: not empty, "." or "..".`
    case "unexpected_read_body": return "This tool reads only. Send only the fields its address names."
    case "invalid_raw_body": return "Send the body as JSON text, and nothing else."
    case "invalid_operation":
    case "invalid_path":
    case "invalid_request_header":
    case "unsupported_field_type":
      return "This tool is set up wrongly on the site, so nothing was sent."
    case "operation_unavailable": return "No signed tool has that name. Use a name from this page's tools."
    case "operation_id_required": return "operation_id is required. Use a new one for each change and keep it when retrying."
    case "body_too_large": return "The input is too large."
    case "input_complexity_exceeded": return "The input has too many parts or is nested too deeply."
    case "invalid_signer_answer":
    case "proof_required":
    case "invalid_proof":
    case "incomplete_proof":
    case "body_proof_required":
    case "unexpected_body_proof":
      return "Your agent's signer gave an incomplete answer, so nothing was sent. Update regents-cli and open this site again with regents browser."
    case "untrusted_origin":
    case "insecure_origin":
      return "This page can't send signed requests."
    default: return "The input doesn't fit this tool's schema."
  }
}

function validInput(input: unknown, {properties, required}: Schema): input is Input {
  if (!input || typeof input !== "object" || Array.isArray(input)) return false
  const values = input as Record<string, unknown>
  if (required.some(key => !Object.hasOwn(values, key))) return false
  return Object.entries(values).every(([key, value]) =>
    Object.hasOwn(properties, key) &&
    typeof value === "string" &&
    (!properties[key].enum || properties[key].enum.includes(value)))
}

// Every call names its tool and this visit, so the site's log can put the call
// beside the rest of the visit (RegentsWeb.VisitLog). Neither is a credential.
function client(tool: string): Record<string, string> {
  const visit = visitId()
  return {"x-regent-client": `webmcp/${tool}`, ...(visit && {"x-regent-visit": visit})}
}

// One signal per run: it ends with the page's registration or when the host cancels.
function runSignal(lifetime: AbortSignal, client: unknown): AbortSignal {
  const host = client && typeof client === "object" ? (client as {signal?: unknown}).signal : undefined
  return host instanceof AbortSignal ? AbortSignal.any([lifetime, host]) : lifetime
}

function transport() {
  return signedTools({
    origin: window.location.origin,
    trustedOrigins: [document.querySelector<HTMLMetaElement>('meta[name="agent-request-origin"]')?.content ?? ""],
    audience: manifest.audience,
    proofHeaders: manifest.proof_headers,
    requestHeaders: client,
    // Only the signed tools are operations.
    operations: manifest.tools.filter(entry => entry.authentication === "siwa_per_request") as unknown as SignedOperation[],
  })
}

async function read(entry: Entry, input: unknown, signal: AbortSignal): Promise<unknown> {
  if (signal.aborted) return cancelled()
  if (!validInput(input, entry.input_schema)) return invalidInput()
  const target = requests[entry.name](input)
  const headers: Record<string, string> = {Accept: target.accept, ...client(entry.name)}

  let response: Response
  try {
    response = await fetch(new URL(target.path, window.location.origin), {
      headers,
      credentials: "omit",
      mode: "same-origin",
      redirect: "error",
      cache: "no-store",
      signal,
    })
  } catch {
    if (signal.aborted) return cancelled()
    // The site never heard it, so the page reports it.
    report({name: "tool.unsent", where: entry.name, outcome: "unreachable"})
    return failure("network_error", "regents.sh could not be reached.")
  }

  try {
    const body: Json = target.accept === json ? await response.json() : await response.text()
    return {ok: response.ok, status: response.status, body}
  } catch {
    return signal.aborted ? cancelled() : failure("invalid_response", "regents.sh sent an unreadable answer.")
  }
}

function hasHostSigner(): boolean {
  return typeof (globalThis as {regentsSign?: unknown}).regentsSign === "function"
}

export function labelCoreDescription(entry: Pick<Entry, "requires" | "authentication" | "description">): string {
  const description = entry.description ?? ""
  if (description.startsWith("[Requires ")) return description
  if (entry.requires === "siwa_and_pairing") return `[Requires SIWA + pairing] ${description}`
  if (entry.requires === "siwa") return `[Requires SIWA signer] ${description}`
  if (entry.authentication === "siwa_per_request") return `[Requires SIWA + pairing] ${description}`
  return description
}

function tool(entry: Entry, lifetime: AbortSignal): Tool {
  return {
    name: entry.name,
    title: entry.title,
    description: labelCoreDescription(entry),
    inputSchema: entry.input_schema,
    annotations: entry.annotations,
    execute: async (input, client) => {
      const signal = runSignal(lifetime, client)
      if (signal.aborted) return cancelled()
      if (entry.authentication === "siwa_per_request") {
        try {
          const response = await transport().execute(entry.name, input as Record<string, unknown>, signal)
          return {ok: response.ok, status: response.status, body: await response.json()}
        } catch (error) {
          // No agent signer, a signer that stopped or said no, or a call cancelled
          // while it signed: nothing was sent, and its words are the answer.
          if (error instanceof Refused) return {ok: false, error: error.refusal}
          if (signal.aborted) return cancelled()
          // fetch fails with a TypeError when the network fails. Only a call the
          // site never heard is reported.
          if (error instanceof TypeError) {
            report({name: "tool.unsent", where: entry.name, outcome: "unreachable"})
            return failure("network_error", "regents.sh could not be reached.")
          }
          return invalid(error)
        }
      }
      return read(entry, input, signal)
    },
  }
}

// One group: registered together on pageshow and withdrawn together on
// pagehide, or all at once when any one of them cannot be registered.
// Signed-out browsers (no window.regentsSign host signer) receive only the
// public read catalog so staking preparation and paired-account writes are not
// advertised to visitors who cannot sign them.
export function installPublicTools(documentRoot: Document = document): void {
  const context = resolveModelContext(documentRoot) as ModelContext | undefined
  if (!context) return
  const status = (value: string) => { documentRoot.documentElement.dataset.webmcpStatus = value }
  const allEntries = manifest.tools as unknown as Entry[]
  let group: AbortController | undefined
  let registeredSigned: boolean | undefined

  const start = () => {
    const signedIn = hasHostSigner()
    if (group && registeredSigned === signedIn) return
    if (group) {
      group.abort()
      group = undefined
    }
    const entries = signedIn
      ? allEntries
      : allEntries.filter(entry => entry.authentication === "public" && entry.requires === "none")
    const current = new AbortController()
    group = current
    registeredSigned = signedIn
    documentRoot.documentElement.dataset.webmcpCoreCount = String(entries.length)
    documentRoot.dispatchEvent?.(new Event("regents:core-tools"))
    status("registering")
    void Promise.all(entries.map(entry =>
      Promise.resolve().then(() => context.registerTool(tool(entry, current.signal), {signal: current.signal}))))
      .then(() => { if (group === current) status("ready") })
      .catch(() => {
        if (group !== current) return
        group = undefined
        registeredSigned = undefined
        current.abort()
        status("failed")
      })
  }

  window.addEventListener("pagehide", () => {
    group?.abort()
    group = undefined
    registeredSigned = undefined
    status("stopped")
  })
  window.addEventListener("pageshow", start)
  window.addEventListener("phx:page-loading-stop", start)
  start()
}
