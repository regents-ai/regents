# Keyfleet Contracts v2: Classic v2 (Socialist Bleed) & Influencer Fleets

`contracts/src/v2/` introduces two governance-free, immutable fleet architectures designed to coexist cleanly alongside v1 (`contracts/src/*.sol`) without modifying any v1 contract or v1 test:

1. **Classic v2 Socialist Bleed** (`KeyfleetSocialistTreasury`, `KeyfleetNoGovernanceVotes`, `KeyfleetSocialistDeployers`) — drop-in replacements for v1 `KeyfleetTreasury` and `KeyfleetVotes` plugged directly into unmodified `KeyfleetFactory`, `KeyfleetManager`, `KeyfleetKeys`, and `KeyfleetRewards`.
2. **Influencer Fleets** (`KeyfleetInfluencer`, `KeyfleetInfluencerFactory`) — standalone sovereign-creator fleets with a permanent non-sellable Genesis Key #1, shallow quadratic USDC bonding curve, exact `2% / 2% / 1%` fee routing on every buy and sell, pull-over-push rewards, and non-blocking `$REGENT` staker fee flushing.

---

## Contract Sizes (EIP-170 Limit: 24,576 B)

| Contract | Runtime Size | Runtime Margin | Initcode Size | Initcode Margin |
|---|---:|---:|---:|---:|
| `KeyfleetSocialistTreasury` | 8,007 B | 16,569 B | 9,384 B | 39,768 B |
| `KeyfleetNoGovernanceVotes` | 2,502 B | 22,074 B | 3,380 B | 45,772 B |
| `KeyfleetSocialistTreasuryDeployer` | 9,874 B | 14,702 B | 10,005 B | 39,147 B |
| `KeyfleetNoGovernanceVotesDeployer` | 3,870 B | 20,706 B | 4,001 B | 45,151 B |
| `KeyfleetInfluencer` | 10,749 B | 13,827 B | 12,800 B | 36,352 B |
| `KeyfleetInfluencerFactory` | 15,028 B | 9,548 B | 15,514 B | 33,638 B |

All v2 contracts and deployers are compiled with `solc 0.8.26` (`optimizer = true`, `optimizer_runs = 200`) and sit well below the 24,576-byte Spurious Dragon limit.

---

## 1. Classic v2: Socialist Bleed Treasury

### Architecture & Deployment Wiring

Classic v2 reuses unmodified v1 `KeyfleetFactory`, `KeyfleetKeys`, `KeyfleetManager`, `KeyfleetRewards`, `KeyfleetShards`, and `KeyfleetRegentBuyer`. To deploy a Socialist v2 factory, supply the two v2 CREATE2 deployers in `KeyfleetFactory.Config`:

| `KeyfleetFactory.Config` Slot | Deployer | Deployed Contract |
|---|---|---|
| `managerDeployer` | `KeyfleetManagerDeployer` (v1) | `KeyfleetManager` |
| `votesDeployer` | `KeyfleetNoGovernanceVotesDeployer` (v2) | `KeyfleetNoGovernanceVotes` |
| `treasuryDeployer` | `KeyfleetSocialistTreasuryDeployer` (v2) | `KeyfleetSocialistTreasury` |
| `rewardsDeployer` | `KeyfleetRewardsDeployer` (v1) | `KeyfleetRewards` |

Both v2 constructors read `KeyfleetWiring.read()` from the factory's transient wiring slot and enforce `KeyfleetWiring.requireSelf(...)`, preventing standalone or spoofed deployments.

- **`KeyfleetNoGovernanceVotes`** preserves exact ABI compatibility for the three hooks called by unmodified `KeyfleetManager`:
  - `KEY_MATURITY() -> 2 days` (`uint64`)
  - `enrollKey(uint256 tokenId)` (`onlyManager`, checks `KEYS.fleetOf(tokenId) == FLEET_ID`)
  - `onKeyMoved(uint256 tokenId)` (`onlyManager`, checks `KEYS.fleetOf(tokenId) == FLEET_ID`)
  - Every v1 governance entrypoint (`propose`, `castBallot`, `castBallotBySig`, `cancel`, `execute`, `setEditsRestricted`, `present`, `presentBySig`, `sweepExpired`) unconditionally reverts with `GovernanceDisabled()`.
- **`KeyfleetSocialistTreasury`** removes every discretionary and governance spending path (`executeBatch`, `pay`, `advance`, `returnAdvance`, `runVotedSplit`, `setDailySplitBps`, `admitOusd`, `approveLitCreateWallet`, `revokeLitCreateWallet`, `IERC1271`).
  - Retains `depositProtocolShare(uint256 amount)` (`onlyManager`, `nonReentrant`, exact `forceApprove` + zero leftover allowance verification) so `KeyfleetManager.sendProtocolShare()` continues routing protocol fees to `REGENT_STAKING`.
  - Sets the identical transient storage flag slot (`SPLIT_IN_PROGRESS = 0xd9aca5cd3a42e97768814a58347bfab1c7bcba20bf1fb9c47c8b9d767310a900`) checked by unmodified `KeyfleetRewards.onlySplit`.

### Bleed Mathematics & Schedule Non-Drift

- **Immutable Rate:** `DAILY_BLEED_BPS = 100` (`1.00%` / day), `BPS_DENOMINATOR = 10_000`, `SPLIT_INTERVAL = 1 days`.
- **Zero Minimum Balance Floor:** Unlike v1's `0.05 ETH` / `100 token` thresholds, bound assets (`NATIVE` ETH, `REGENT`, `USDC`, and optional bound `launchToken`) bleed all the way down until `perKey == 0` and immediately resume bleeding whenever revenue replenishes the treasury.
- **Anchor & Maturity Guard:**
  - Before the first run, `anchorTimestamp() = firstMintAt + KEY_MATURITY` (`firstMintAt + 2 days`), so Day 1 opens at `firstMintAt + 3 days` and zero days are burned before Key #1 matures.
  - `runDailySplit()` reverts `SplitNotDue(opensAt)` before `anchor + 1 days` and defensively reverts `NoMatureKeys()` without advancing `lastRunAt` if `MANAGER.matureKeys() == 0`.
- **Closed-Form Multi-Day Catch-Up ($1 - 0.99^{\Delta d}$):**
  - Missed days are never skipped. When `elapsedDays = (block.timestamp - anchor) / 1 days >= 1`, a single call applies `daysApplied = min(elapsedDays, MAX_CATCHUP_DAYS)` (`MAX_CATCHUP_DAYS = 365`, keeping gas bounded `O(log d)`). Larger gaps catch up cleanly across consecutive calls in the same block.
  - Exact fixed-point retention in `RAY = 1e27` (`DAILY_RETENTION_RAY = 0.99 * 1e27`):
    $$\text{retainedScale}(d) = \lceil 0.99^d \cdot 10^{27} \rceil \quad (\text{binary exponentiation with } \texttt{Math.Rounding.Ceil})$$
    $$\text{retainedBalance} = \left\lceil \frac{\text{balance} \cdot \text{retainedScale}(d)}{10^{27}} \right\rceil, \qquad \text{bleedAmount} = \text{balance} - \text{retainedBalance}$$
  - For $d = 1$, `balance - ceil(balance * 99 / 100) == floor(balance * 100 / 10_000)` identically for every `uint256 balance`.
  - Rounding retained balance **up** guarantees `bleedAmount <= balance` always (zero underflow or over-transfer risk).
  - Equal distribution: `perKey = bleedAmount / matureKeys`, `allocated = perKey * matureKeys` (sub-key rounding dust remains in the treasury).
- **Exact Whole-Day Watermark:** `lastRunAt` advances to `anchor + daysApplied * 1 days` (not `block.timestamp`), preserving sub-day remainders so keeper latency never drifts the daily cadence.

### Trust Model & External Call Safety

- **Zero Governance / Zero Admin / Zero Pause / Zero Upgradeability:** Once deployed, funds can only leave `KeyfleetSocialistTreasury` via `runDailySplit()` into `KeyfleetRewards` (and the pass-through `depositProtocolShare()` called atomically by `KeyfleetManager`).
- **Pull-Over-Push Solvency:** Key holders claim via `KeyfleetRewards.claim(...)`. A holder that rejects ETH cannot block `runDailySplit()`, other holders' claims, or its own ERC-20 claims.
- **Malicious / Fee-on-Transfer / Gas-Griefing Token Isolation:** ERC-20 transfers use `trySafeTransfer` with the EIP-150 63/64 gas guard (`SplitOutOfGas`). If a bound token reverts, it emits `SplitTransferFailed` and is skipped without blocking ETH, `REGENT`, or `USDC`. After transfer, `perKey` is capped by `(REWARDS.balanceOf - REWARDS.backed) / keys` so fee-on-transfer tokens can never break `KeyfleetRewards` solvency.
- **`bindLaunchToken(uint256 id)` Trust Note:** Because `KeyfleetSocialistTreasury` has no governance (`executeBatch`), it cannot originate an `AUTOLAUNCH.launch()` call itself. `bindLaunchToken(id)` is therefore permissionless and binds once to any `Graduated` launch on the pinned `AUTOLAUNCH` factory whose `launched.treasury == address(this)` and whose subject is non-zero and distinct from `USDC` and `REGENT`. The first graduated Autolaunch naming the treasury occupies the single `launchToken` slot (graduating a launch on Autolaunch requires funding a full auction raise whose vesting and raise shares accrue to this treasury).

---

## 2. Influencer Fleets (`KeyfleetInfluencer` & `KeyfleetInfluencerFactory`)

### Overview & Genesis Key Invariant

An Influencer Fleet is a standalone sovereign-creator key market with **zero DAO treasury, zero governance, zero pause, and zero upgradeability**:

- **Permanent Non-Sellable Creator Genesis Key #1:**
  - `MIN_TOTAL_KEYS = 1`
  - `totalKeys() = 1 + paidSupply >= 1`
  - `keysOf(account) = paidKeysOf[account] + (account == creator ? 1 : 0)`
  - The Genesis Key is never stored in `paidKeysOf`, so `creator` can never sell or `transferPaidKeys` it. It ensures `totalKeys() >= 1` always (no division by zero on holder fees, even when `paidSupply == 0`).
- **2-Step Creator Sovereignty Transfer:** `proposeCreator(newCreator)` (`onlyCreator`) + `acceptCreator()` (`onlyPendingCreator`, `nonReentrant`). Both old and new creators are settled before Genesis Key #1 moves. The creator can update `Profile` metadata (`setProfile`), but can never access `curveReserve`, alter curve/fee constants, or block subscriber sells.
- **Paid Key Transfers & Agent Delegation:**
  - `transferPaidKeys(to, amount)` settles both sender and receiver before moving balances.
  - `setDelegate(agent, authorized)` grants read/participation access (`hasDelegatedAccess`) and lets the delegate invoke `claimRewardsFor(holder)`, which pays strictly to `holder` and never lets delegates sell/transfer keys or redirect rewards.

### Shallow Quadratic Bonding Curve

For 0-indexed paid subscriber step $s \in \{0, 1, \dots, \text{MAX\_PAID\_SUPPLY} - 1\}$ (`MAX_PAID_SUPPLY = 1_000_000`):

$$P(s) = \text{BASE\_PRICE} + \text{QUAD\_SLOPE} \cdot s^2$$

Exact closed-form cumulative reserve for $n = \text{paidSupply}$ paid keys (`R(0) = 0`):

$$R(n) = \sum_{s=0}^{n-1} P(s) = n \cdot \text{BASE\_PRICE} + \text{QUAD\_SLOPE} \cdot \frac{(n - 1) \cdot n \cdot (2n - 1)}{6}$$

Because $(n - 1)n(2n - 1)$ is always an exact multiple of $6$, dividing by $6$ before multiplying by `QUAD_SLOPE` introduces **zero rounding error** and stays overflow-free up to `MAX_PAID_SUPPLY = 1_000_000`.

- **Principal Symmetry:**
  - Buy `amount` keys from supply $n$: $\text{principal} = R(n + \text{amount}) - R(n)$
  - Sell `amount` keys from supply $n$: $\text{principal} = R(n) - R(n - \text{amount})$
  - Batch buys/sells (`buy(k)`) and sequential buys/sells (`buy(1)` × $k$) produce identical principal and preserve `curveReserve == R(paidSupply)` identically.
- **Parameter Bounds (6-decimal USDC):**
  - `BASE_PRICE`: `[100_000, 1_000_000_000]` (`$0.10` to `$1,000.00`) — factory default `1_000_000` (`$1.00`)
  - `QUAD_SLOPE`: `[100, 1_000_000]` (`$0.0001` to `$1.00` per $s^2$) — factory default `10_000` (`$0.01`)
- **Default Curve Checkpoints (`$1.00` base, `$0.01` slope):**

| Paid Key # | Step $s$ | Marginal Price $P(s)$ | Cumulative Reserve $R(s+1)$ |
|---:|---:|---:|---:|
| Key #1 | 0 | $1.00 | $1.00 |
| Key #2 | 1 | $1.01 | $2.01 |
| Key #10 | 9 | $1.81 | $12.85 |
| Key #50 | 49 | $25.01 | $454.25 |
| Key #100 | 99 | $99.01 | $3,383.50 |

### Exact 5% Fee Table (Buy & Sell)

Every buy adds 5% to `principal` (`totalCost = principal + creatorFee + holdersFee + stakersFee`), and every sell deducts 5% from `principal` (`netPayout = principal - creatorFee - holdersFee - stakersFee`):

| Recipient | Constant | Rate | Routing |
|---|---|---:|---|
| Sovereign Creator | `CREATOR_FEE_BPS` | **2.00%** (`200 bps`) | Pull credit: `claimableUsdc[creator] += creatorFee`, `rewardsBacking += creatorFee` |
| Active Key Holders | `HOLDERS_FEE_BPS` | **2.00%** (`200 bps`) | Index distribution (`PRECISION = 1e27`) into `rewardPerKeyIndex`, `rewardsBacking += holdersFee` |
| `$REGENT` Stakers | `STAKERS_FEE_BPS` | **1.00%** (`100 bps`) | Non-blocking queue: `stakersFeeOwed += stakersFee`, flushed via permissionless `flushStakerFees()` |
| **Total Fee** | — | **5.00%** (`500 bps`) | Round-trip buy/sell always loses ~10% in fees; zero arbitrage extraction possible |

- **Anti-Self-Dealing Guarantees:**
  - On `buyKeys`: `holdersFee` is distributed across **pre-buy** `totalKeys()` before `receiver` is settled and minted new keys, so incoming keys never dilute existing holders or capture their own entry fee.
  - On `sellKeys`: `msg.sender` is settled and sold keys are burned **first**, then `holdersFee` is distributed across **post-burn** `totalKeys() >= 1`, so exiting keys earn nothing from their own exit while remaining loyal holders (and Genesis Key #1) earn the exit fee.

### Security & Solvency Guarantees

1. **Exact Reserve Identity:** `curveReserve == reserveAt(paidSupply)` holds after every transaction, unwinding cleanly to `paidSupply == 0`, `curveReserve == 0`.
2. **Exact Solvency Invariant:** `USDC.balanceOf(address(this)) >= curveReserve + rewardsBacking + stakersFeeOwed` holds after every state transition (with exact equality absent unsolicited donations, which are isolated in `surplusUsdc()`).
3. **Unamplified Scaled Reward Conservation:** Each account stores both `userIndex[account]` and an unamplified sub-unit remainder `userRemainder[account] < 1e27`. Settling advances `userIndex[account]` to `rewardPerKeyIndex` while preserving `userRemainder[account]`. Consequently, changing a wallet's key count never amplifies prior fractional remainders, and the scaled liability invariant holds by induction:
   $$\sum_{a} \Big(\text{claimableUsdc}[a] \cdot 10^{27} + \text{userRemainder}[a] + \text{keysOf}(a) \cdot (\text{rewardPerKeyIndex} - \text{userIndex}[a])\Big) \le \text{rewardsBacking} \cdot 10^{27}$$
   Total claimed + claimable USDC can never exceed `rewardsBacking` by even 1 atomic unit.
4. **Reentrancy, Fee-on-Transfer & Griefing Immunity:**
   - All value-moving and key-mutating entrypoints (`buyKeys`, `sellKeys`, `transferPaidKeys`, `claimRewards`, `claimRewardsFor`, `flushStakerFees`, `acceptCreator`) use `ReentrancyGuardTransient` and strict CEI.
   - `buyKeys` enforces exact USDC balance-delta receipt (`received == totalCost`).
   - `sellKeys` never calls `creator` or `REGENT_STAKING`; a blacklisted/reverting `creator` or paused `REGENT_STAKING` contract can never block subscriber exits.
   - `flushStakerFees()` verifies reported receipt, actual USDC balance delta, and zero residual allowance (`StakingDepositFailed`).
