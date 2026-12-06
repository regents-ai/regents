import assert from "node:assert/strict"
import test from "node:test"
import {createWalletClient, custom} from "viem"
import {getCapabilities} from "viem/actions"

const SIGNER = "0x0000000000000000000000000000000000000042"
const BASE_HEX = "0x2105"

async function supportsAtomic(response) {
  const provider = {
    async request({method}) {
      if (method === "wallet_getCapabilities") return response
      throw new Error(`unexpected method ${method}`)
    },
  }
  try {
    const capabilities = await getCapabilities(
      createWalletClient({account: SIGNER, transport: custom(provider, {retryCount: 0})}),
      {chainId: 8453},
    )
    return (
      capabilities.atomic?.status === "supported" ||
      capabilities.atomic?.status === "ready" ||
      capabilities.atomicBatch?.supported === true
    )
  } catch {
    return false
  }
}

test("EIP-5792 capability detection accepts v2 supported/ready and v1 atomicBatch", async () => {
  assert.equal(await supportsAtomic({[BASE_HEX]: {atomic: {status: "supported"}}}), true)
  assert.equal(await supportsAtomic({[BASE_HEX]: {atomic: {status: "ready"}}}), true)
  assert.equal(await supportsAtomic({[BASE_HEX]: {atomicBatch: {supported: true}}}), true)
  assert.equal(await supportsAtomic({[BASE_HEX]: {atomic: {status: "unsupported"}}}), false)
  assert.equal(await supportsAtomic({}), false)
})
