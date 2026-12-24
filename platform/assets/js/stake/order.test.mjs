import assert from "node:assert/strict"
import test from "node:test"
import {
  decodeAbiParameters, decodeFunctionData, encodeAbiParameters, encodeEventTopics, encodeFunctionData,
  erc20Abi, getAddress, maxUint256, parseAbi, parseAbiParameters, zeroAddress,
} from "viem"
import {UNIV4_BASE_CONFIG, createExactOutputRegistry} from "@spicenet-io/spiceflow-ui"
import {baseClient, creditedBalance, matchesOrder, regent, staking, stakingCalls, stakingOrder} from "./order.ts"
import {quoteRegent} from "./regent_pool.ts"

const owner = "0x1111111111111111111111111111111111111111"
const receiver = "0x2222222222222222222222222222222222222222"
const amount = 1000000000000000001n
const abi = parseAbi([
  "function stake(uint256 amount,address receiver)",
  "event StakeUpdated(address indexed account,uint256 newStakeBalance,uint256 totalStaked)",
])
function review(recipient = receiver, allowance = amount) {
  return {
    signer: owner, chain: {chain_id: 8453},
    inputs: {
      action: "stake", for_other: String(recipient !== owner), amount: "1.000000000000000001",
      receiver: recipient, acknowledged: "true",
    },
    approval: {to: regent.address, step: "approve", value: "0x0",
      data: encodeFunctionData({abi: erc20Abi, functionName: "approve", args: [staking, allowance]})},
    stake: {to: staking, step: "stake", value: "0x0",
      data: encodeFunctionData({abi, functionName: "stake", args: [amount, recipient]})},
  }
}
const order = stakingOrder(review())
const context = {executorAddress: owner, beneficiary: receiver, destinationToken: regent.address, chainId: 8453}

test("retains every unit, the signer and a separately acknowledged beneficiary", () => {
  const calls = stakingCalls(order, amount, context)
  assert.equal(order.receiver.toLowerCase(), receiver)
  assert.equal(order.signer, owner)
  assert.deepEqual(calls.map(c => [c.to, c.value]), [[regent.address, 0n], [staking, 0n]])
  assert.deepEqual(decodeFunctionData({abi: erc20Abi, data: calls[0].data}).args, [staking, amount])
  assert.deepEqual(decodeFunctionData({abi, data: calls[1].data}).args, [amount, receiver])
  assert.equal(stakingOrder(review(owner)).receiver, owner)
})

test("blocks mismatched approval, chain, amount, recipient, action or signer", () => {
  for (const bad of [review(receiver, maxUint256), review(receiver, amount - 1n), review(zeroAddress), review(staking)])
    assert.throws(() => stakingOrder(bad))
  for (const inputs of [{acknowledged: "false"}, {receiver: owner}, {amount: "1"}, {for_other: "false"}, {action: "unstake"}])
    assert.throws(() => stakingOrder({...review(), inputs: {...review().inputs, ...inputs}}))
  for (const bug of [{executorAddress: receiver}, {beneficiary: owner}, {chainId: 1}, {destinationToken: owner}])
    assert.throws(() => stakingCalls(order, amount, {...context, ...bug}))
  assert.throws(() => stakingCalls(order, amount - 1n, context))
})

test("resume requires the original exact calls and owner, independent of any fresh quote", () => {
  const saved = {recoveryKey: order.key, chainId: 8453, inputToken: regent.address,
    executor: owner, inputAmount: String(amount), calls: order.calls}
  assert.ok(matchesOrder(order, saved))
  for (const change of [{executor: receiver}, {chainId: 1}, {inputAmount: "2"}, {calls: [...order.calls].reverse()},
    {recoveryKey: stakingOrder(review(owner)).key}, {calls: [order.calls[0], {...order.calls[1], value: "1"}]}])
    assert.equal(matchesOrder(order, {...saved, ...change}), false)
})

test("a delivery receipt or a different receiver cannot complete the stake", () => {
  const hash = "0x" + "ab".repeat(32)
  const pull = {address: regent.address, topics: encodeEventTopics({abi: erc20Abi, eventName: "Transfer",
    args: {from: owner, to: staking}}), data: encodeAbiParameters(parseAbiParameters("uint256"), [amount])}
  const credit = {address: staking, topics: encodeEventTopics({abi, eventName: "StakeUpdated", args: {account: receiver}}),
    data: encodeAbiParameters(parseAbiParameters("uint256,uint256"), [amount + 3n, amount + 4n])}
  const receipt = {status: "success", transactionHash: hash, from: owner, to: staking, logs: [pull, credit]}
  assert.equal(creditedBalance(order, hash, receipt), amount + 3n)
  for (const change of [{status: "reverted"}, {from: receiver}, {transactionHash: "0x00"}, {logs: [pull]},
    {logs: [credit]}, {logs: [pull, {...credit, address: owner}]}])
    assert.equal(creditedBalance(order, hash, {...receipt, ...change}), undefined)
  assert.equal(creditedBalance(stakingOrder(review(owner)), hash, receipt), undefined)
})

test("SDK exact output route bounds both approvals and the Base swap and pays the routing account", async t => {
  const usdc = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  const mock = t.mock.method(baseClient, "simulateContract", async () => ({result: [1000000n, 633000n]}))
  const intent = {tokenIn: usdc, tokenOut: regent.address, amountOut: amount, maxSlippage: 0.01}
  const registry = createExactOutputRegistry({customVenues: [{name: "REGENT", chainIds: [8453], resolve: quoteRegent}]})
  const result = await registry.getQuote(intent, 8453, owner)
  const [approve, permission, swap] = result.calls
  assert.equal(mock.mock.calls[0].arguments[0].args[0].path[1].fee, 8388608)
  assert.deepEqual(decodeFunctionData({abi: erc20Abi, data: approve.data}).args, [getAddress(UNIV4_BASE_CONFIG.permit2), 1010000n])
  assert.equal(permission.to, UNIV4_BASE_CONFIG.permit2)
  const permit = decodeFunctionData({abi: parseAbi(["function approve(address,address,uint160,uint48)"]), data: permission.data})
  assert.equal(permit.args[1].toLowerCase(), UNIV4_BASE_CONFIG.universalRouter)
  assert.equal(permit.args[2], 1010000n)
  assert.equal(swap.to, UNIV4_BASE_CONFIG.universalRouter)
  const {args: [command, [payload]]} = decodeFunctionData({
    abi: parseAbi(["function execute(bytes,bytes[],uint256)"]), data: swap.data,
  })
  assert.equal(command, "0x10")
  const [actions, [, settlement, output]] = decodeAbiParameters(parseAbiParameters("bytes,bytes[]"), payload)
  assert.equal(actions, "0x090c0e")
  assert.equal(decodeAbiParameters(parseAbiParameters("address,uint256"), settlement)[1], 1010000n)
  assert.deepEqual(decodeAbiParameters(parseAbiParameters("address,address,uint256"), output), [regent.address, owner, 0n])
  assert.equal(await quoteRegent(intent, 1, owner), null)
  assert.equal(await quoteRegent({...intent, maxSlippage: 0.02}, 8453, owner), null)
  assert.equal(await quoteRegent({...intent, tokenIn: owner}, 8453, owner), null)
  mock.mock.mockImplementation(async () => { throw new Error("unavailable") })
  await assert.rejects(registry.getQuote(intent, 8453, owner))
})
