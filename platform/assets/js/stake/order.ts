import type {AcceptedActionStatus, BuildActionCallsContext} from "@spicenet-io/spiceflow-ui"
import {
  type Address, type Hash, type TransactionReceipt, createPublicClient, decodeFunctionData,
  erc20Abi, http, isAddress, isAddressEqual, keccak256, parseAbi, parseEventLogs, parseUnits,
  stringToHex, zeroAddress,
} from "viem"
import {base} from "viem/chains"
import manifest from "../../../contracts/base-mainnet.json" with {type: "json"}
import type {Review} from "../hooks/onchain_steps"
import type {TransactionStep} from "../wallet_actions/send_step"

const contract = manifest.contracts.regent_revenue_staking
export const staking = contract.address as Address
export const regent = {
  address: contract.onchain_constants.stake_token as Address, chainId: base.id, symbol: "REGENT", decimals: 18,
}
export const baseClient = createPublicClient({chain: base, transport: http(base.rpcUrls.default.http[0])})
const abi = parseAbi([
  "function stake(uint256 amount, address receiver)",
  "function paused() view returns (bool)",
  "function stakeToken() view returns (address)",
  "function totalStaked() view returns (uint256)",
  "function revenueShareSupplyDenominator() view returns (uint256)",
  "function stakedBalance(address receiver) view returns (uint256)",
  "event StakeUpdated(address indexed account, uint256 newStakeBalance, uint256 totalStaked)",
])

export type FundingReview = Pick<Review, "id" | "inputs" | "signer" | "chain"> & {
  approval: TransactionStep
  stake: TransactionStep
}

// Only the server's stake step can carry a resolved, acknowledged receiving address.
// The local wallet's standing approval is never part of a funding order.
export function stakingOrder({approval, stake, signer, chain, inputs}: FundingReview) {
  const approved = decodeFunctionData({abi: erc20Abi, data: approval.data})
  const decoded = decodeFunctionData({abi, data: stake.data})
  if (approved.functionName !== "approve" || decoded.functionName !== "stake") throw new Error("Invalid stake.")
  const [spender, limit] = approved.args
  const [amount, receiver] = decoded.args
  if (chain.chain_id !== base.id || inputs.action !== "stake" ||
      approval.step !== "approve" || stake.step !== "stake" ||
      !isAddressEqual(approval.to, regent.address) || !isAddressEqual(stake.to, staking) ||
      BigInt(approval.value) !== 0n || BigInt(stake.value) !== 0n ||
      !isAddressEqual(spender, staking) || limit !== amount ||
      !amount || !/^\d+(?:\.\d{1,18})?$/.test(inputs.amount.trim()) ||
      amount !== parseUnits(inputs.amount.trim(), regent.decimals) ||
      isAddressEqual(receiver, zeroAddress) || isAddressEqual(receiver, staking) ||
      (inputs.for_other === "true"
        ? inputs.acknowledged !== "true" || !inputs.receiver.trim() ||
          (isAddress(inputs.receiver.trim(), {strict: false}) &&
            !isAddressEqual(receiver, inputs.receiver.trim() as Address))
        : inputs.for_other !== "false" || !isAddressEqual(receiver, signer))) {
    throw new Error("Check the staking wallet, amount and receiver again.")
  }
  const calls = [approval, stake].map(({to, data}) => ({to, data, value: 0n}))
  const key = keccak256(stringToHex([base.id, staking, signer, stake.data].join(":").toLowerCase()))
  return {signer, receiver, amount, calls, key}
}

export type Order = ReturnType<typeof stakingOrder>

export function stakingCalls(order: Order, output: bigint, ctx: BuildActionCallsContext) {
  if (output !== order.amount || ctx.chainId !== base.id || !isAddressEqual(ctx.destinationToken, regent.address) ||
      !ctx.executorAddress || !isAddressEqual(ctx.executorAddress, order.signer) ||
      !ctx.beneficiary || !isAddressEqual(ctx.beneficiary, order.receiver)) {
    throw new Error("The funding quote no longer matches this stake.")
  }
  return order.calls
}

export function matchesOrder(order: Order, saved: NonNullable<AcceptedActionStatus["externalExecution"]>) {
  return saved.recoveryKey === order.key && saved.chainId === base.id &&
    saved.executor.toLowerCase() === order.signer.toLowerCase() &&
    saved.inputToken.toLowerCase() === regent.address.toLowerCase() &&
    BigInt(saved.inputAmount) === order.amount && saved.calls.length === order.calls.length &&
    order.calls.every(({to, data}, i) => saved.calls[i].to.toLowerCase() === to.toLowerCase() &&
      saved.calls[i].data.toLowerCase() === data.toLowerCase() && BigInt(saved.calls[i].value) === 0n)
}

export async function checkCapacity(order: Order) {
  const call = {address: staking, abi}
  const [paused, token, total, capacity, code] = await Promise.all([
    baseClient.readContract({...call, functionName: "paused"}),
    baseClient.readContract({...call, functionName: "stakeToken"}),
    baseClient.readContract({...call, functionName: "totalStaked"}),
    baseClient.readContract({...call, functionName: "revenueShareSupplyDenominator"}),
    baseClient.getCode({address: order.signer}),
  ])
  if (paused || !isAddressEqual(token, regent.address) || total + order.amount > capacity)
    throw new Error("Base staking is paused or cannot accept that amount.")
  if (code && code !== "0x" && !/^0xef0100[0-9a-f]{40}$/i.test(code))
    throw new Error("This wallet cannot resume funded staking. Use the local REGENT option.")
}

export function creditedBalance(order: Order, hash: Hash, receipt: TransactionReceipt) {
  if (receipt.status !== "success" || receipt.transactionHash !== hash ||
      !receipt.to || !isAddressEqual(receipt.to, staking) || !isAddressEqual(receipt.from, order.signer)) return
  const pulled = parseEventLogs({abi: erc20Abi, eventName: "Transfer", logs: receipt.logs})
    .some(({address, args}) => isAddressEqual(address, regent.address) && isAddressEqual(args.from, order.signer) &&
      isAddressEqual(args.to, staking) && args.value === order.amount)
  const update = parseEventLogs({abi, eventName: "StakeUpdated", logs: receipt.logs})
    .find(({address, args}) => isAddressEqual(address, staking) && isAddressEqual(args.account, order.receiver))
  if (pulled && update && update.args.newStakeBalance >= order.amount) return update.args.newStakeBalance
}

export async function confirmCredit(order: Order, hash: Hash) {
  const receipt = await baseClient.getTransactionReceipt({hash})
  const credited = creditedBalance(order, hash, receipt)
  const error = new Error("Could not verify the receiver’s stake on Base. Check the receipt before staking again.")
  if (!credited) throw error
  const balance = await baseClient.readContract({
    address: staking, abi, functionName: "stakedBalance", args: [order.receiver], blockNumber: receipt.blockNumber,
  })
  if (balance === credited) return

  // A block read includes any later stake, withdrawal or compound for this receiver.
  const updates = await baseClient.getContractEvents({
    address: staking, abi, eventName: "StakeUpdated", args: {account: order.receiver},
    blockHash: receipt.blockHash, strict: true,
  })
  const last = updates.at(-1)
  if (!last || last.transactionIndex <= receipt.transactionIndex || last.args.newStakeBalance !== balance) throw error
}
