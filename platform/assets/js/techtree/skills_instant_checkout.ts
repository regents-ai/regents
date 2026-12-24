import type {Hook} from "../hook_composition"
import {activeEthereumWallet, type EthereumProvider} from "../wallet_actions/connected_wallet"

const BASE_CHAIN_ID = 8453
const BASE_CHAIN_HEX = "0x2105"
const BASE_USDC_ADDRESS = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
const JOURNAL_KEY = "regents:techtree:uplift-journal:v1"

type JournalEntry = {
  request_id: string
  created_at: string
  lane: string
  rail: string
  status: "preflight" | "signing" | "settling" | "created" | "failed"
  order_id?: string
  tracking_url?: string
  error?: string
}

type PaymentRequirement = {
  scheme: string
  network: string
  amount: string
  asset: string
  payTo: string
  maxTimeoutSeconds?: number
  extra?: {name?: string; version?: string}
}

type PaymentRequiredPayload = {
  x402Version?: number
  resource?: Record<string, unknown>
  accepts?: PaymentRequirement[]
}

type InjectedEthereum = EthereumProvider & {
  selectedAddress?: string | null
}

type InstantCheckoutHook = Hook & {
  el: HTMLElement
  gen: number
  handleEvent?: (event: string, callback: (payload: Record<string, unknown>) => void) => void
  onClick?: (event: Event) => void
  onFileChange?: (event: Event) => void
}

function getInjectedEthereum(): InjectedEthereum | null {
  const win = window as unknown as {ethereum?: InjectedEthereum}
  return win.ethereum && typeof win.ethereum.request === "function" ? win.ethereum : null
}

function readJournal(): JournalEntry[] {
  try {
    const raw = window.localStorage.getItem(JOURNAL_KEY)
    if (!raw) return []
    const parsed = JSON.parse(raw)
    return Array.isArray(parsed) ? parsed.slice(0, 12) : []
  } catch {
    return []
  }
}

function upsertJournal(entry: JournalEntry): void {
  try {
    const existing = readJournal().filter(item => item.request_id !== entry.request_id)
    const next = [entry, ...existing].slice(0, 12)
    window.localStorage.setItem(JOURNAL_KEY, JSON.stringify(next))
  } catch {
    // Ignore storage refusal in private browsing contexts.
  }
}

function randomBytes32Hex(): string {
  const buf = new Uint8Array(32)
  window.crypto.getRandomValues(buf)
  return "0x" + Array.from(buf, b => b.toString(16).padStart(2, "0")).join("")
}

function encodeBase64Json(obj: unknown): string {
  const utf8 = new TextEncoder().encode(JSON.stringify(obj))
  let bin = ""
  for (const byte of utf8) bin += String.fromCharCode(byte)
  return window.btoa(bin)
}

function decodeBase64Json<T>(raw: string): T {
  const normalized = raw.replace(/-/g, "+").replace(/_/g, "/")
  const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4)
  const bin = window.atob(padded)
  const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
  return JSON.parse(new TextDecoder().decode(bytes)) as T
}

async function resolveWallet(): Promise<{
  address: string
  provider: EthereumProvider
  switchChain: (chainId: number) => Promise<void>
}> {
  const privy = activeEthereumWallet()
  if (privy) return privy

  const injected = getInjectedEthereum()
  if (!injected) {
    throw new Error(
      "No browser Ethereum wallet detected. Click Account Login to use a Privy wallet, install a browser wallet (Coinbase Wallet / MetaMask / Rabby), or run `regents uplift pay` in your terminal.",
    )
  }

  const accounts = (await injected.request({method: "eth_requestAccounts"})) as string[]
  const address = accounts?.[0]
  if (!address || !/^0x[0-9a-fA-F]{40}$/.test(address)) {
    throw new Error("Wallet connection returned no valid Ethereum address.")
  }

  const switchChain = async (chainId: number) => {
    const hexId = "0x" + chainId.toString(16)
    try {
      await injected.request({method: "wallet_switchEthereumChain", params: [{chainId: hexId}]})
    } catch (err: unknown) {
      const code = (err as {code?: number})?.code
      if (code === 4902 && chainId === BASE_CHAIN_ID) {
        await injected.request({
          method: "wallet_addEthereumChain",
          params: [
            {
              chainId: BASE_CHAIN_HEX,
              chainName: "Base",
              nativeCurrency: {name: "Ether", symbol: "ETH", decimals: 18},
              rpcUrls: ["https://mainnet.base.org"],
              blockExplorerUrls: ["https://basescan.org"],
            },
          ],
        })
      } else {
        throw err
      }
    }
  }

  return {address, provider: injected, switchChain}
}

function pickBaseRequirement(payload: PaymentRequiredPayload): PaymentRequirement {
  const accepts = Array.isArray(payload.accepts) ? payload.accepts : []
  const req = accepts.find(
    item =>
      item.network === "eip155:8453" &&
      item.scheme === "exact" &&
      typeof item.asset === "string" &&
      item.asset.toLowerCase() === BASE_USDC_ADDRESS,
  )
  if (!req) {
    throw new Error("Server 402 challenge did not advertise Base Mainnet USDC (eip155:8453).")
  }
  return req
}

function setStatus(root: HTMLElement, tone: "idle" | "busy" | "ok" | "error", text: string): void {
  const box = root.querySelector<HTMLElement>("[data-instant-wallet-status]")
  if (!box) return
  box.dataset.tone = tone
  box.textContent = text
  box.hidden = text.trim() === ""
}

function renderRecentOrders(root: HTMLElement): void {
  const slot = root.querySelector<HTMLElement>("[data-instant-journal]")
  if (!slot) return
  const entries = readJournal().filter(e => e.tracking_url && e.order_id).slice(0, 4)
  if (entries.length === 0) {
    slot.hidden = true
    return
  }
  slot.hidden = false
  const list = slot.querySelector<HTMLElement>("[data-instant-journal-list]")
  if (!list) return
  list.replaceChildren()
  for (const item of entries) {
    const li = document.createElement("li")
    const a = document.createElement("a")
    a.href = item.tracking_url || "#"
    a.className = "text-link"
    a.textContent = `Order ${item.order_id?.slice(0, 8)} (${item.rail}) — open live tracker →`
    li.appendChild(a)
    list.appendChild(li)
  }
}

function readFormPayload(
  root: HTMLElement,
  requestId: string,
): {ok: true; body: Record<string, unknown>} | {ok: false; error: string} {
  const studioMode = root.dataset.studioMode || "uplift"
  const preferredModel =
    root.querySelector<HTMLSelectElement>("#instant-preferred-model")?.value?.trim() ||
    "gemini-4-neon"
  const webhookUrl =
    root.querySelector<HTMLInputElement>("#instant-webhook-url")?.value?.trim() || ""

  if (studioMode === "adoption_gate") {
    const currentMd =
      root.querySelector<HTMLTextAreaElement>("#instant-current-skill-md")?.value?.trim() || ""
    const proposedMd =
      root.querySelector<HTMLTextAreaElement>("#instant-proposed-skill-md")?.value?.trim() || ""
    const targetHarness =
      root.querySelector<HTMLSelectElement>("#instant-target-harness")?.value?.trim() ||
      "claude-code"
    const gateTier =
      root.querySelector<HTMLSelectElement>("#instant-gate-tier")?.value?.trim() || "standard"
    const rawCases =
      root.querySelector<HTMLTextAreaElement>("#instant-gate-cases")?.value?.trim() || ""

    if (currentMd.length < 10 || proposedMd.length < 10) {
      return {
        ok: false,
        error: "Paste both current_skill_md and proposed_skill_md before paying.",
      }
    }
    if (currentMd === proposedMd) {
      return {
        ok: false,
        error: "Edit proposed_skill_md so it differs from current_skill_md before running the gate.",
      }
    }

    const body: Record<string, unknown> = {
      mode: "adoption_gate",
      gate_tier: gateTier,
      current_skill_md: currentMd,
      proposed_skill_md: proposedMd,
      target_model: preferredModel,
      target_harness: targetHarness,
      request_id: requestId,
    }
    if (rawCases) {
      try {
        const parsed = JSON.parse(rawCases)
        if (!Array.isArray(parsed)) {
          return {ok: false, error: "Contrast cases must be a JSON array."}
        }
        body.cases = parsed
      } catch {
        return {ok: false, error: "Contrast cases JSON could not be parsed."}
      }
    }
    if (webhookUrl) body.webhook_url = webhookUrl
    return {ok: true, body}
  }

  const skillMd = root.querySelector<HTMLTextAreaElement>("#instant-skill-md")?.value?.trim() || ""
  const targetEffort =
    root.querySelector<HTMLSelectElement>("#instant-target-effort")?.value?.trim() || "high"
  const repoUrl = root.querySelector<HTMLInputElement>("#instant-repo-url")?.value?.trim() || ""

  if (skillMd.length < 10) {
    return {
      ok: false,
      error: "Paste your SKILL.md (or click a sample Skill) before paying.",
    }
  }

  const body: Record<string, unknown> = {
    skill_md: skillMd,
    synthesize_env: true,
    preferred_model: preferredModel,
    target_effort: targetEffort,
    request_id: requestId,
  }
  if (repoUrl) body.repo_url = repoUrl
  if (webhookUrl) body.webhook_url = webhookUrl
  return {ok: true, body}
}

export const SkillsInstantCheckout: Hook = {
  mounted(this: InstantCheckoutHook) {
    this.gen = 0
    renderRecentOrders(this.el)

    this.handleEvent?.("sync_instant_studio_inputs", payload => {
      const setField = (selector: string, key: string) => {
        const val = payload[key]
        if (typeof val !== "string") return
        const el = this.el.querySelector<HTMLTextAreaElement | HTMLSelectElement>(selector)
        if (el) el.value = val
      }
      setField("#instant-current-skill-md", "current_skill_md")
      setField("#instant-proposed-skill-md", "proposed_skill_md")
      setField("#instant-gate-cases", "cases_json")
      setField("#instant-target-harness", "target_harness")
      setField("#instant-skill-md", "skill_md")
    })

    this.onFileChange = async event => {
      const input = (event.target as Element | null)?.closest<HTMLInputElement>(
        "[data-instant-md-file]",
      )
      if (!input || !input.files?.[0]) return
      const file = input.files[0]
      if (file.size > 512 * 1024) {
        setStatus(this.el, "error", "SKILL.md file exceeds the 512 KB inline limit.")
        return
      }
      try {
        const text = await file.text()
        const textarea = this.el.querySelector<HTMLTextAreaElement>("#instant-skill-md")
        if (textarea) {
          textarea.value = text
          textarea.dispatchEvent(new Event("input", {bubbles: true}))
          setStatus(this.el, "ok", `Loaded ${file.name} (${text.length.toLocaleString()} chars).`)
        }
      } catch {
        setStatus(this.el, "error", "Could not read that Markdown file.")
      } finally {
        input.value = ""
      }
    }

    this.onClick = async event => {
      const btn = (event.target as Element | null)?.closest<HTMLButtonElement>(
        "[data-instant-pay-x402]",
      )
      if (!btn || !this.el.contains(btn)) return
      event.preventDefault()

      const endpoint = this.el.dataset.x402Url || "/api/v1/techtree/skills/uplift/x402"
      const maxAtomic = BigInt(this.el.dataset.maxAtomic || "1000000")
      const priceUsdc = this.el.dataset.priceUsdc || "1.00"
      const myGen = ++this.gen
      const requestId = window.crypto.randomUUID()
      const readRes = readFormPayload(this.el, requestId)

      if (!readRes.ok) {
        setStatus(this.el, "error", readRes.error)
        return
      }
      const payload = readRes.body

      btn.disabled = true
      const originalLabel = btn.textContent || `Pay $${priceUsdc} USDC with wallet`
      btn.textContent = "Validating at $0…"
      setStatus(this.el, "busy", "Step 1/3: Running $0 preflight check…")

      upsertJournal({
        request_id: requestId,
        created_at: new Date().toISOString(),
        lane: "skills",
        rail: "base_x402",
        status: "preflight",
      })

      try {
        const preflightRes = await fetch(endpoint, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            accept: "application/json",
            "idempotency-key": requestId,
          },
          body: JSON.stringify(payload),
        })

        if (this.gen !== myGen) return

        if (preflightRes.status !== 402) {
          const errJson = (await preflightRes.json().catch(() => ({}))) as {
            error?: {message?: string; hint?: string}
          }
          const msg =
            errJson?.error?.message ||
            `Preflight returned HTTP ${preflightRes.status}. Check your SKILL.md and try again.`
          throw new Error(errJson?.error?.hint ? `${msg} ${errJson.error.hint}` : msg)
        }

        const prHeader = preflightRes.headers.get("PAYMENT-REQUIRED")
        const prJson = (await preflightRes.json().catch(() => ({}))) as {
          payment_required?: PaymentRequiredPayload
        }
        const required: PaymentRequiredPayload = prHeader
          ? decodeBase64Json<PaymentRequiredPayload>(prHeader)
          : prJson.payment_required || {}

        const req = pickBaseRequirement(required)
        const amountAtomic = BigInt(req.amount)
        if (amountAtomic <= 0n || amountAtomic > maxAtomic) {
          throw new Error(
            `Refused payment: server requested ${req.amount} atomic USDC, above the $${priceUsdc} cap.`,
          )
        }

        btn.textContent = "Waiting for wallet…"
        setStatus(
          this.el,
          "busy",
          `Step 2/3: Connecting wallet on Base Mainnet for a gasless $${priceUsdc} USDC authorization…`,
        )
        upsertJournal({
          request_id: requestId,
          created_at: new Date().toISOString(),
          lane: "skills",
          rail: "base_x402",
          status: "signing",
        })

        const wallet = await resolveWallet()
        if (this.gen !== myGen) return

        await wallet.switchChain(BASE_CHAIN_ID)
        if (this.gen !== myGen) return

        const nowSec = Math.floor(Date.now() / 1000)
        const timeoutSec = Math.max(60, Math.min(req.maxTimeoutSeconds || 300, 600))
        const authorization = {
          from: wallet.address,
          to: req.payTo,
          value: req.amount,
          validAfter: "0",
          validBefore: String(nowSec + timeoutSec),
          nonce: randomBytes32Hex(),
        }

        const typedData = {
          types: {
            EIP712Domain: [
              {name: "name", type: "string"},
              {name: "version", type: "string"},
              {name: "chainId", type: "uint256"},
              {name: "verifyingContract", type: "address"},
            ],
            TransferWithAuthorization: [
              {name: "from", type: "address"},
              {name: "to", type: "address"},
              {name: "value", type: "uint256"},
              {name: "validAfter", type: "uint256"},
              {name: "validBefore", type: "uint256"},
              {name: "nonce", type: "bytes32"},
            ],
          },
          domain: {
            name: req.extra?.name || "USD Coin",
            version: req.extra?.version || "2",
            chainId: BASE_CHAIN_ID,
            verifyingContract: req.asset,
          },
          primaryType: "TransferWithAuthorization",
          message: authorization,
        }

        const signature = (await wallet.provider.request({
          method: "eth_signTypedData_v4",
          params: [wallet.address, JSON.stringify(typedData)],
        })) as string

        if (this.gen !== myGen) return
        if (!signature || !signature.startsWith("0x")) {
          throw new Error("Wallet did not return a valid EIP-712 signature.")
        }

        btn.textContent = `Settling $${priceUsdc}…`
        setStatus(this.el, "busy", `Step 3/3: Settling $${priceUsdc} USDC on Base and creating your order…`)
        upsertJournal({
          request_id: requestId,
          created_at: new Date().toISOString(),
          lane: "skills",
          rail: "base_x402",
          status: "settling",
        })

        const paymentPayload: Record<string, unknown> = {
          x402Version: 2,
          accepted: req,
          payload: {signature, authorization},
        }
        if (required.resource) paymentPayload.resource = required.resource

        const paidRes = await fetch(endpoint, {
          method: "POST",
          headers: {
            "content-type": "application/json",
            accept: "application/json",
            "idempotency-key": requestId,
            "payment-signature": encodeBase64Json(paymentPayload),
          },
          body: JSON.stringify(payload),
        })

        if (this.gen !== myGen) return
        const paidJson = (await paidRes.json().catch(() => ({}))) as {
          order_id?: string
          status_token?: string
          tracking_url?: string
          error?: {message?: string; hint?: string}
        }

        if (paidRes.status !== 200 && paidRes.status !== 201) {
          const msg =
            paidJson?.error?.message || `Payment failed with HTTP ${paidRes.status}.`
          throw new Error(paidJson?.error?.hint ? `${msg} ${paidJson.error.hint}` : msg)
        }

        const trackingUrl =
          paidJson.tracking_url ||
          (paidJson.order_id && paidJson.status_token
            ? `/techtree/track/${paidJson.order_id}#token=${encodeURIComponent(paidJson.status_token)}`
            : undefined)

        upsertJournal({
          request_id: requestId,
          created_at: new Date().toISOString(),
          lane: "skills",
          rail: "base_x402",
          status: "created",
          order_id: paidJson.order_id,
          tracking_url: trackingUrl,
        })
        renderRecentOrders(this.el)

        setStatus(
          this.el,
          "ok",
          `Order ${paidJson.order_id} created! Redirecting to your live uplift tracker…`,
        )

        if (trackingUrl) {
          window.location.assign(trackingUrl)
        }
      } catch (err: unknown) {
        if (this.gen !== myGen) return
        const message = err instanceof Error ? err.message : "Payment was cancelled or failed."
        upsertJournal({
          request_id: requestId,
          created_at: new Date().toISOString(),
          lane: "skills",
          rail: "base_x402",
          status: "failed",
          error: message,
        })
        setStatus(this.el, "error", message)
      } finally {
        if (this.gen === myGen) {
          btn.disabled = false
          btn.textContent = originalLabel
        }
      }
    }

    this.el.addEventListener("click", this.onClick)
    this.el.addEventListener("change", this.onFileChange)
  },

  updated(this: InstantCheckoutHook) {
    renderRecentOrders(this.el)
  },

  destroyed(this: InstantCheckoutHook) {
    this.gen += 1
    if (this.onClick) this.el.removeEventListener("click", this.onClick)
    if (this.onFileChange) this.el.removeEventListener("change", this.onFileChange)
  },
}
