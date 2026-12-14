# Techtree 3-Rail Agent Payment Examples

Zero-dependency, 60-second runnable examples for **Techtree Skill Uplift** (`--lane skills`) and **Techtree Environment Uplift** (`--lane environments`) across all supported payment rails:

| Rail | Protocol | Endpoint | Currency | Auth Required |
| --- | --- | --- | --- | --- |
| `$0` Dry-run probe | Validation + HTTP 402 | `POST /api/v1/techtree/<lane>/uplift` | `$0` | None |
| Stripe MPP (SPT) | MPP `method="stripe"` + Shared Payment Token (`spt_...`) | `POST /api/v1/techtree/<lane>/uplift/mpp` | USD | None |
| Tempo MPP | MPP `method="tempo"` pull charge (`wevm/mppx`) | `POST /api/v1/techtree/<lane>/uplift/mpp` | USDC.e (`eip155:4217`) | None |
| Base x402 v2 | x402 exact EIP-3009 (`@x402/fetch`) | `POST /api/v1/techtree/<lane>/uplift/x402` | USDC (`eip155:8453`) | None |
| Stripe Checkout | Hosted Checkout Session (card / Apple Pay / Link) | `POST /api/v1/techtree/<lane>/uplift/stripe` | USD | None |

Every settled call returns a signed `status_token`, `tracking_url`, `status_url`, `events_url`, and `package_download_url` with SHA-256 package verification and automatic full refund protection on failure or no-gain.

## Quickstart (Zero Dependencies)

### TypeScript (Node 22+ / Bun / Deno)

```bash
# 1. $0 dry-run validation + inspect live HTTP 402 challenges (Skills or Environments)
node examples/techtree-3rail-payments/typescript/uplift-agent.ts --lane skills --rail probe
node examples/techtree-3rail-payments/typescript/uplift-agent.ts --lane environments --rail probe

# 2. Pay with a Stripe Shared Payment Token (method="stripe", e.g. minted via Stripe link-cli)
STRIPE_SPT=spt_test_... \
  node examples/techtree-3rail-payments/typescript/uplift-agent.ts --lane skills --rail stripe-spt

# 3. Create a browser Stripe Checkout Session (card / Apple Pay / Link)
node examples/techtree-3rail-payments/typescript/uplift-agent.ts --lane environments --rail stripe-checkout

# 4. Point at a local dev host instead of https://regents.sh
TECHTREE_ORIGIN=http://127.0.0.1:4000 \
  node examples/techtree-3rail-payments/typescript/uplift-agent.ts --lane environments --rail probe
```

### Python (Python 3.10+, Standard Library Only)

```bash
# 1. $0 dry-run validation + live HTTP 402 challenge inspection
python3 examples/techtree-3rail-payments/python/uplift_agent.py --lane skills --rail probe
python3 examples/techtree-3rail-payments/python/uplift_agent.py --lane environments --rail probe

# 2. Pay with a Stripe Shared Payment Token (method="stripe")
STRIPE_SPT=spt_test_... \
  python3 examples/techtree-3rail-payments/python/uplift_agent.py --lane environments --rail stripe-spt

# 3. Create a hosted Stripe Checkout Session
python3 examples/techtree-3rail-payments/python/uplift_agent.py --lane skills --rail stripe-checkout

# 4. Poll an order and verify its delivered .tar.gz SHA-256
python3 examples/techtree-3rail-payments/python/uplift_agent.py \
  --poll-url https://regents.sh/api/v1/techtree/skills/uplift/<order-id> \
  --status-token <status_token> \
  --out ./delivered-package.tar.gz
```

## Crypto Agent SDK Notes

- **Tempo MPP (`mppx`)**: Use `Mppx.create({ methods: [tempo({ account })] })` against `POST /api/v1/techtree/<lane>/uplift/mpp` (or pass `TEMPO_RAW_TX=0x...` to `--rail tempo-mpp` to submit a pre-signed pull transaction directly).
- **Base x402 (`@x402/fetch`)**: Wrap `fetch` with `wrapFetchWithPayment` + `registerExactEvmScheme` against `POST /api/v1/techtree/<lane>/uplift/x402` (or pass `X402_PAYMENT_SIGNATURE=<base64>` to `--rail base-x402`).
- **Idempotency**: Both scripts attach a stable UUID in `Idempotency-Key` so retrying after a network timeout recovers the exact `201 Created` receipt without double-charging.
