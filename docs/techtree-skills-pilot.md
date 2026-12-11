# Running factory orders

Sean manages Skills, Evals, Environments, Models, Forecasting, and Model Climb orders in the [pilot desk](/admin/techtree/pilots). Only the signed-in founder can approve, start, release, log outreach, or record a refund there. The desk uses the existing admin allowlist plus the single founder identity configured with `TECHTREE_PILOT_FOUNDER_PRIVY_ID`.

Customers can select **Improve a Skill** on [Techtree](/techtree) or in the Cloak menu. Both open the [Skills service page](/techtree/services/skills), where a signed-in customer uploads a Skill to start the [card promotion](#skills-card-promotion). For the other services, use **Prepare order** beside an enquiry in the pilot desk to carry its contact details and goal into the private order.

1. Open an intake for the customer’s Regent account, or select their existing request. Choose the lane, model tier if applicable, and record the agreed result. Record the call if one took place.
2. Prepare the invoice and request for materials. Send the client the desk’s draft and their private order link, then record that it was sent. Their invoice specifies their paying wallet, the treasury on Base, the maximum charge and the refund terms. A customer can upload materials and authorize payment independently.
3. Relay the customer’s signed authorization for the exact USDC invoice amount through the gas sponsor. The signed request can be retrieved privately from the desk. The site watches the order-specific USDC authorization for a matching transfer. A verified receipt appears in the desk for Sean to confirm, including after reconnecting. The authenticated relay can also submit a known hash at `POST /api/v1/techtree/factory/orders/{id}/charge/confirm`. Resubmitting the same hash is safe.
4. Download the materials, check them against the invoice’s requirements, and approve the exact archive you reviewed. Replacing the archive before the run starts clears that approval.
5. Start Uplift Factory from the order and choose a compute allowance up to the lane maximum below. Ask which model the Skill will be used with most — default and recommended is `gemini-4-neon` (`high` effort), alongside `claude-opus-5-5`, `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, and latest open-weight `inkling-2-mini` / `qwen4-35b-a3b`. The factory runs decoupled Frontier Teacher/Proposer optimization (`gepa_pareto` primary + `microsoft_skillopt` fallback with protected-rule non-regression guards) and emits both the revised `SKILL.md` and coupled `Initial Env` → `Final Env` evaluation snapshots. The report states whether progress leveled off, all variants were tested, or the remaining budget ended the search. A Skills starting score of at least 90% produces a rerunnable baseline before any rewrite.
6. Review the staged report, write an explanation, and choose whether to include the customer-safe trace of steps, trials and measurements (internal compute costs and budget caps stay private in the desk). The desk shows when the complete trace exceeds its 2 MiB limit. Release the handoff to the customer’s account and send the prepared message and private link. The customer can rerun the delivered report for every completed outcome.

## Skills card promotion

The customer pays only our cost, up to a maximum they see before paying. The page tells them before purchase that the result may be to keep their original Skill.

1. The customer signs in and uploads one `.tar.gz` (up to 5 MB) holding `SKILL.md` beside a `cases/` folder with at least three JSON cases (classic `{prompt, answer, wrong}` or `Skill2Env` rubric `{prompt, checks}`), OR opts into **Auto-synthesize Initial Env via Skill2Env** (`synthesize_env: true`) to upload a bare `SKILL.md` archive alongside an optional `preferred_model`, `target_effort` (`high` default for frontier targets), `repo_url` (`Repo2RLEnv`), and `traces/*.jsonl` (`NeMo-Relay`). The order appears in the desk as **Skills promo**, in intake.
2. Under **2. Card quote**, enter the maximum charge and paste a Stripe Payment Link made for this order: fixed price in USD, one completed purchase, total equal to the maximum including any tax. The customer’s order page then shows the maximum and **Pay by card**.
3. When Stripe shows the Checkout session as paid, record its session ID, the order reference Stripe carried and the paid amount. The desk refuses an amount that differs from the quote. Recording the same receipt twice is safe.
4. Approve the payment, download and approve the materials, then start Uplift Factory with a compute allowance no higher than the quote.
5. Review the staged report, write the explanation and enter **Actual cost (USD)**. The final price is the actual cost or the quote, whichever is lower; the desk shows the refund due. Card orders have no shareable trace.
6. Issue any refund in Stripe to the original card, then record the Stripe refund ID and amount. A valid diagnostic costs the customer at most $20. An order that cannot produce a valid report is refunded in full.

If the customer cancels after a quote, deactivate the Stripe link. A payment that completed anyway is recorded the same way and shows as a full refund due; the order cannot start.

## Adoption

The riskiest outcome is a customer who likes the result and never uses it. Every managed pilot order (`skills`, `evals`, `environments`, `models`, `forecasting`, and `model_climb`) collects the answers that show whether it was used.

- **Before the work.** The customer’s order page asks for the Workflow the deliverable serves, their Setup (agent, harness, runtime, and model), the Owner who will install the result, and the Target that would make them adopt it — plus two optional intake fields: what failure costs today (`adoption_failure_cost`) and what could still block deployment if the target bar is met (`adoption_blocker`). Read these in the desk’s **Adoption** block before choosing cases and settings. A missing Owner is the main warning sign.
- **With the result.** Every delivered project page across all six lanes carries an adoption card: version or artifact choice, tested setup compatibility, installation step, changes, tradeoffs, rollback and the check to rerun. Agents read the same card, `ADOPTION.md`, and any `SKILL.md.patch` (`skill_patch`) from the project and package answers, and all delivered pilot project pages link straight to **Report adoption** on the delivering order.
- **After delivery.** The order page asks for a Status (using the delivered result, using the test only, or not using it) and **Next job**: the event that would bring them back, such as a model change or a new failure. Ask for these in the delivery message; the project page links to them.
- **Handling & Contribution-per-Job.** Under **Handling & Contribution** on any order, record your total minutes: intake, setup, review, packaging and support. Closed orders and the desk summary compute Founder Contribution-per-Job (net receipts minus accounted compute minus handling time at `$150/hr` = `$2.50/min`). Only the founder sees this.

The desk separates **Qualified Outreach** (`Regents.Techtree.Factory.Outreach`, with a 5-second inline logger and stage dropdown across `contacted`, `replied`, `committed`, `pilot_opened`, and `declined`) from **Orders Requested** (`Regents.Techtree.Factory.Order`), and tracks the **5 / 3 / 1 Commercial Pilot DoD Scoreboard** (`Paid Pilots: X / 5`, `Independently Adopted: Y / 3`, `Repeat Paid Teams: Z / 1`, and `Negative-Result Diagnostics Paid`).

## Factory prices and compute ceilings

| Lane | Maximum charge | Maximum compute spend |
| --- | ---: | ---: |
| Skills | $149 | $10 |
| Evals | $399 | $30 |
| Environments | $899 | $75 |
| Models, standard | $1,490 | $60 |
| Models, large MoE | $2,990 | $250 |
| Forecasting | $1,790 | $50 |
| Model Climb | $2,490 | $250 |

Before sending a non-Skills invoice, enter the amount retained for a valid diagnostic. The price, diagnostic fee and resulting refund are fixed for that order. Evals purchases a working evaluation suite and its results. An environment requires the agreed number of verified tasks. Model and Forecasting improvement is decided on held-out data.

## Manual refunds for the Skills pilot

| Outcome | Refund | Final cost |
| --- | ---: | ---: |
| Demonstrated improvement | $0 | $149 |
| Starting score at least 90%, no improvement, or inconclusive comparison | $129 | $20 |
| Founder closes the paid order before starting, or the run fails before a valid report | $149 | $0 |

For a refund due, review the original paying wallet and the amount. Sean signs the return from the order’s treasury and uses a sponsor to submit it, then verifies and records the transaction hash in the desk. The app keeps a refund due until it verifies the transfer. A client can still receive and rerun a report while the refund is pending. Retrying uses the same order-specific authorization nonce.

## Operating settings

The Base USDC treasury is set with `TECHTREE_SKILLS_PILOT_TREASURY`. The factory uses its existing authenticated site bridge. Each invoice freezes the treasury and the payer. On the factory machine, set the personal Colab budget policy for the T4 in `UPLIFT_FACTORY_SKILLS_COLAB_POLICY`. Models uses `UPLIFT_FACTORY_MANAGED_MODEL_COLAB_POLICIES`, keyed by `L4` for standard and `H100` for large MoE. Each policy records a current maximum rate and billable runtime. The factory reserves the maximum cost of a session before it starts. If a session cannot fit inside the remaining allowance, the factory requests no additional credits. The Models runner also needs the pinned base weights locally for the baseline and final comparison. A local disposable chain, local response fixture and benchmark archive can exercise the workflow without using client funds or Colab credits.
