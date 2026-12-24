import {UNIV4_BASE_CONFIG, type ExactOutputVenue} from "@spicenet-io/spiceflow-ui"
import {
  type Address, encodeAbiParameters, encodeFunctionData, isAddressEqual, parseAbi, parseAbiParameters, zeroAddress,
} from "viem"
import {baseClient, regent} from "./order.ts"

const usdc = "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
const weth = "0x4200000000000000000000000000000000000006"
const {quoter, permit2, universalRouter} = UNIV4_BASE_CONFIG
const quoterAbi = parseAbi([
  "struct Hop {address intermediateCurrency; uint24 fee; int24 tickSpacing; address hooks; bytes hookData;}",
  "struct Quote {address exactCurrency; Hop[] path; uint128 exactAmount;}",
  "function quoteExactOutput(Quote params) returns (uint256 amountIn, uint256 gasEstimate)",
])
const swap = parseAbiParameters([
  "struct Hop {address intermediateCurrency; uint24 fee; int24 tickSpacing; address hooks; bytes hookData;}",
  "struct ExactOut {address currencyOut; Hop[] path; uint128 amountOut; uint128 amountInMaximum;}",
  "ExactOut params",
])

// The Base REGENT/WETH pool has a dynamic fee and a hook, outside the
// standard hookless tiers. The SDK owns source routing and ERC-20 approval.
export const quoteRegent: ExactOutputVenue["resolve"] = async (intent, chain, recipient: Address) => {
  const {tokenIn, tokenOut, amountOut, maxSlippage = 0.01} = intent
  if (chain !== regent.chainId || !isAddressEqual(tokenOut, regent.address) ||
      (!isAddressEqual(tokenIn, usdc) && !isAddressEqual(tokenIn, weth)) ||
      amountOut <= 0n || maxSlippage < 0 || maxSlippage > 0.01) return null
  const path = [
    ...(isAddressEqual(tokenIn, usdc) ? [{
      intermediateCurrency: usdc, fee: 3000, tickSpacing: 60, hooks: zeroAddress, hookData: "0x",
    } as const] : []),
    {
      intermediateCurrency: weth, fee: 8388608, tickSpacing: 200,
      hooks: "0xd60D6B218116cFd801E28F78d011a203D2b068Cc", hookData: "0x",
    } as const,
  ]
  const {result: [amountIn]} = await baseClient.simulateContract({
    address: quoter, abi: quoterAbi, functionName: "quoteExactOutput",
    args: [{exactCurrency: tokenOut, path, exactAmount: amountOut}],
  })
  if (!amountIn) return null
  const amountInMax = amountIn + amountIn * BigInt(Math.floor(maxSlippage * 10000)) / 10000n
  const deadline = Math.floor(Date.now() / 1000) + 1200
  // V4_SWAP: SWAP_EXACT_OUT, SETTLE_ALL up to the cap, TAKE the output
  // to the SDK's routing account. The stake receiver is a separate address.
  const actions = encodeAbiParameters(parseAbiParameters("bytes, bytes[]"), ["0x090c0e", [
    encodeAbiParameters(swap, [{currencyOut: tokenOut, path, amountOut, amountInMaximum: amountInMax}]),
    encodeAbiParameters(parseAbiParameters("address, uint256"), [tokenIn, amountInMax]),
    encodeAbiParameters(parseAbiParameters("address, address, uint256"), [tokenOut, recipient, 0n]),
  ]])
  return {
    venue: "REGENT · Uniswap v4", amountIn, amountInMax, amountOut,
    calls: [
      {to: permit2, value: 0n, data: encodeFunctionData({
        abi: parseAbi(["function approve(address,address,uint160,uint48)"]), functionName: "approve",
        args: [tokenIn, universalRouter, amountInMax, deadline],
      })},
      {to: universalRouter, value: 0n, data: encodeFunctionData({
        abi: parseAbi(["function execute(bytes,bytes[],uint256) payable"]), functionName: "execute",
        args: ["0x10", [actions], BigInt(deadline)],
      })},
    ],
  }
}
