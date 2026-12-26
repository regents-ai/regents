import {usePrivy} from "@privy-io/react-auth"
import {
  type Asset, type BuildActionCallsContext, SpiceFlowProvider, assetPositionId,
  getChainIdsByNetwork, relayerService, useSpiceAccount, useSpiceSupply,
} from "@spicenet-io/spiceflow-ui"
import React, {useCallback, useLayoutEffect, useRef, useState} from "react"
import {createRoot} from "react-dom/client"
import {type Address, type Hash, formatEther, formatUnits, isHash} from "viem"
import {base} from "viem/chains"
import {activeEthereumWallet} from "../wallet_actions/connected_wallet"
import {
  type FundingReview, type Order, checkCapacity, confirmCredit, matchesOrder,
  regent, staking, stakingCalls, stakingOrder,
} from "./order"
import {liquidityVenues, needsNewQuote, quoteRegent} from "./regent_pool"

const rpc: Record<number, string> = {
  1: "https://ethereum-rpc.publicnode.com",
  56: "https://bsc-dataseed.bnbchain.org",
  137: "https://polygon.drpc.org",
  143: "https://rpc.monad.xyz",
  4114: "https://rpc.mainnet.citrea.xyz",
  4663: "https://rpc.mainnet.chain.robinhood.com",
  8453: base.rpcUrls.default.http[0],
  42161: "https://arb1.arbitrum.io/rpc",
  99901: "https://rpc.elysium.kinetiq.xyz",
}
const chains = getChainIdsByNetwork("mainnet").filter(id => rpc[id])
const same = (a: string | undefined, b: string) => a?.toLowerCase() === b.toLowerCase()
const units = (raw: bigint, token: {symbol: string; decimals: number}) =>
  `${formatUnits(raw, token.decimals)} ${token.symbol}`

type Props = {
  order: Order
  current: () => boolean
  lock: (active: boolean) => void
  report: (hash: Hash) => Promise<void>
}

export function mountFunding(
  node: HTMLElement, review: FundingReview, current: Props["current"], lock: Props["lock"], report: Props["report"],
) {
  const order = stakingOrder(review)
  const root = createRoot(node)
  root.render(
    <SpiceFlowProvider network="mainnet" mode="7702" privy="spicenet" liquidityVenues={liquidityVenues}
      supportedChainIds={chains} rpcOverrides={rpc} apiUrl="https://tx-submission-api.spicenet.io">
      <FundingAccount order={order} current={current} lock={lock} report={report} />
    </SpiceFlowProvider>,
  )
  return () => root.unmount()
}

function FundingAccount(props: Props) {
  const {ready, authenticated, user, login, logout} = usePrivy()
  const {externalAddress, embeddedAddress} = useSpiceAccount()
  const {signer} = props.order
  if (!ready) return <output>Checking your wallet…</output>
  if (!authenticated) return <>
    <p>Use the same wallet with Spice Flow. Your Spicenet account and embedded wallet are shared across participating apps.</p>
    <button className="rg-button" type="button" onClick={() => login()}>Connect to Spice Flow</button>
  </>
  const linked = (address: Address, embedded: boolean) => user?.linkedAccounts.some(account =>
    account.type === "wallet" && account.chainType === "ethereum" && same(account.address, address) &&
    (account.connectorType === "embedded") === embedded)
  if (!same(externalAddress, signer) || !linked(signer, false) ||
      !embeddedAddress || same(embeddedAddress, signer) || !linked(embeddedAddress, true)) return <>
    <p>Connect the staking wallet {signer} to Spice Flow to continue.</p>
    <button type="button" className="rg-button" onClick={() => void logout()}>Switch Spice Flow account</button>
  </>
  return <Funding {...props} key={embeddedAddress} embedded={embeddedAddress} />
}

function Funding({order, embedded, current, lock, report}: Props & {embedded: Address}) {
  const [source, select] = useState<Asset | null>(null)
  const [problem, setProblem] = useState("")
  const [credited, setCredited] = useState(false)
  const [sending, setSending] = useState(false)
  const submitting = useRef(false)
  const {signer, receiver, amount, key} = order
  const paymentAmount = formatUnits(amount, regent.decimals)
  const buildActionCalls = useCallback((output: bigint, ctx: BuildActionCallsContext) =>
    stakingCalls(order, output, ctx), [order])

  async function preflight() {
    const wallet = activeEthereumWallet()
    if (!current() || !wallet || !same(wallet.address, signer)) throw new Error("Reconnect the staking wallet.")
    const [accounts, chain] = await Promise.all([
      wallet.provider.request({method: "eth_accounts"}),
      wallet.provider.request({method: "eth_chainId"}),
      checkCapacity(order),
    ])
    if (!current() || !Array.isArray(accounts) || !same(accounts[0], signer) || Number(chain) !== base.id)
      throw new Error("Switch the staking wallet to Base and check the quote again.")
  }

  const flow = useSpiceSupply({
    destinationToken: regent, recipient: receiver, sourceChains: chains, sourceWallet: "external",
    balances: {external: true, embedded: false}, amountDirection: "output", paymentAmount,
    selectedAsset: source && {asset: source, amount: paymentAmount},
    maxSlippage: 0.01, resolveExactOutputSwap: quoteRegent,
    actionExecution: {wallet: "external", recoveryKey: key}, buildActionCalls,
    async beforeSubmit(review) {
      if (!ready || !review.feeQuote || review.operationKey !== flow.operationKey ||
          review.feeQuote !== flow.feeQuote || !same(flow.assets.externalAddress, signer) ||
          !same(flow.assets.embeddedWalletAddress, embedded))
        throw new Error("The wallet or quote changed. Review the updated cost.")
      await preflight()
      if (needsNewQuote(flow.quote.exactOutputSwap)) {
        flow.quote.refreshQuote()
        throw new Error("This swap is expiring. Review the new quote and fees before funding.")
      }
    },
    async onSuccess(hash) {
      if (!isHash(hash)) throw new Error("Waiting for the Base stake receipt.")
      await confirmCredit(order, hash)
      await report(hash)
      setCredited(true)
    },
  })
  const {assets, fees, quote, status} = flow
  const choices = assets.selectable.filter(a => a.location === "external" && a._source === "wallet" &&
    same(a.owner, signer) && chains.includes(a.chainId) && a.balance > 0n && !a.balanceStatus && !a.balanceError &&
    !(a.chainId === base.id && same(a.address, regent.address)))
  const selected = source && choices.find(a => assetPositionId(a) === assetPositionId(source))
  const {sourceSpendCap: cap, preview, externalGasReserve: reserve} = fees
  const busy = sending || status.isExecuting || status.finalizing || status.refreshingExternalAction
  const resume = status.canResumeExternalAction
  const pending = status.pending || !!status.submissionStatus || status.sourceFundingStopped || resume
  const locked = busy || pending || !!status.finalizationError
  useLayoutEffect(() => lock(locked), [lock, locked])
  useLayoutEffect(() => () => lock(false), [lock])
  const insufficient = flow.amount.isInsufficientBalance || (selected && cap !== undefined && cap > selected.balance)
  const ready = !!selected && !!preview && fees.ready && cap !== undefined && cap > 0n &&
    fees.destinationAmount === amount && !insufficient && !fees.externalGasUnavailable &&
    !quote.isQuoting && !quote.quoteError && !fees.error && !assets.error
  const error = problem || status.finalizationError || status.recoveryError || status.error ||
    status.sourceFundingNotice || (!pending && (fees.error || quote.quoteError || assets.error ||
      (fees.externalGasUnavailable && "Base gas is unavailable.") ||
      (insufficient && "Not enough to cover the stake and fees.") ||
      (source && !selected && !assets.loading && "Choose an available source.")))

  async function submit() {
    if (submitting.current || busy || !current() || !flow.canExecute || (!resume && (!ready || pending))) return
    submitting.current = true
    setSending(true)
    setProblem("")
    try {
      if (resume) {
        const action = status.activity.actions.find(a => a.actionId === status.actionId && same(a.user, embedded))
        if (!action || !matchesOrder(order, await relayerService.getExternalExecution(action.actionId)))
          throw new Error("The pending transaction belongs to a different stake.")
        await preflight()
        await flow.resumeExternalAction()
      } else await flow.submitPay()
    } catch (reason) {
      setProblem(reason instanceof Error ? reason.message : "Check the transaction status before trying again.")
    } finally {
      submitting.current = false
      setSending(false)
    }
  }

  if (credited) return <output>Stake verified for {receiver}.</output>
  return <>
    <p>Fund the full {units(amount, regent)} on Base. Existing REGENT will stay in your wallet.</p>
    <p>Wallet {signer} will approve exactly {units(amount, regent)} for {staking} and stake for {receiver}.</p>
    {!pending && !status.finalizationError && <>
      <label>Pay from
        <select value={selected ? assetPositionId(selected) : ""} disabled={busy}
          onChange={event => {
            setProblem("")
            select(choices.find(a => assetPositionId(a) === event.target.value) ?? null)
          }}>
          <option value="">{assets.loading ? "Checking balances…" : choices.length ? "Select a token and network" : "No eligible balances"}</option>
          {choices.map(a => <option key={assetPositionId(a)} value={assetPositionId(a)}>
            {units(a.balance, a)} · {a.displayChainName ?? a.chainId}
          </option>)}
        </select>
      </label>
      {ready && preview && selected && cap !== undefined ? <>
        <p>Pay up to <strong>{units(cap, selected)}</strong> on {selected.displayChainName ?? selected.chainId} ({selected.address})</p>
        <p>Spice Flow fee {units(preview.spicenetFee, preview)} · Network fees {units(preview.gasFee + (preview.bridgeFee ?? 0n), preview)}</p>
        {reserve && reserve.nativeAmount > 0n && <p>Base gas top-up {formatEther(reserve.nativeAmount)} ETH</p>}
        {reserve?.fundingSource && <p>Extra gas funding {units(reserve.fundingSource.amount, reserve.fundingSource.asset)} on chain {reserve.fundingSource.asset.chainId}</p>}
        {reserve && <p>Base gas budget for approval and stake {formatEther(reserve.transactionGas * BigInt(reserve.currentTransactions))} ETH</p>}
        <p>Your wallet shows the final gas charge. If you stop after funding, REGENT stays in your wallet.</p>
      </> : selected && !error && <output>Checking the quote and fees…</output>}
    </>}
    {(busy || pending || status.recoveryChecking) && <output>{status.statusMsg || "Checking the original stake…"}</output>}
    {error && <p role="alert">{error}</p>}
    {status.finalizationError ?
      <button type="button" className="rg-button" disabled={busy} onClick={flow.retryFinalization}>Check stake receipt</button> :
      status.recoveryError || (pending && !resume) ?
        <button type="button" className="rg-button" disabled={busy} onClick={() => void flow.refreshStatus()}>Check status</button> :
        <button type="button" className="rg-button stake-submit" disabled={busy || !flow.canExecute || (!resume && !ready)}
          onClick={() => void submit()}>{resume ? "Continue funded stake" : "Fund and stake"}</button>}
  </>
}
