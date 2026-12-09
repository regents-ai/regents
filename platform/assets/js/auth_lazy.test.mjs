import assert from "node:assert/strict"
import {test} from "node:test"
import {documentHasSignedInAccount, installAccountAuthLazyLoader} from "./auth_lazy.ts"

function makeFakeDocument({selectors = [], visibilityState = "visible", search = ""} = {}) {
  const listeners = new Map()
  const winListeners = new Map()
  const selectorSet = new Set(selectors)

  const add = (map, type, fn) => {
    const list = map.get(type) ?? []
    list.push(fn)
    map.set(type, list)
  }
  const remove = (map, type, fn) => {
    const list = map.get(type) ?? []
    map.set(type, list.filter(item => item !== fn))
  }
  const dispatch = (map, event) => {
    for (const fn of map.get(event.type) ?? []) fn(event)
    return true
  }

  const defaultView = {
    addEventListener: (type, fn) => add(winListeners, type, fn),
    removeEventListener: (type, fn) => remove(winListeners, type, fn),
    dispatchEvent: event => dispatch(winListeners, event),
  }

  return {
    visibilityState,
    location: {search},
    defaultView,
    querySelector: sel => (selectorSet.has(sel) ? {content: "/assets/js/privy_bridge.js"} : null),
    querySelectorAll: () => [],
    addEventListener: (type, fn) => add(listeners, type, fn),
    removeEventListener: (type, fn) => remove(listeners, type, fn),
    dispatchEvent: event => dispatch(listeners, event),
  }
}

test("documentHasSignedInAccount detects signed-in public-header pages and respects live lapse", () => {
  assert.equal(
    documentHasSignedInAccount(
      makeFakeDocument({selectors: ["meta[name='account-session'][content='signed-in']"]}),
    ),
    true,
  )
  assert.equal(
    documentHasSignedInAccount(makeFakeDocument({selectors: ["#account-menu"]})),
    true,
  )
  assert.equal(
    documentHasSignedInAccount(
      makeFakeDocument({
        selectors: [
          "meta[name='account-session'][content='signed-in']",
          "#account-control [data-account-target='sign-in']",
        ],
      }),
    ),
    false,
  )
  assert.equal(
    documentHasSignedInAccount(
      makeFakeDocument({selectors: ["#account-control [data-account-target='profile']"]}),
    ),
    true,
  )
  assert.equal(documentHasSignedInAccount(makeFakeDocument({selectors: []})), false)
})

test("public-header page with signed-in server session triggers startup provider reconciliation", async () => {
  const requests = []
  const doc = makeFakeDocument({
    selectors: [
      "meta[name='account-session'][content='signed-in']",
      "#account-menu",
    ],
  })

  const dispose = installAccountAuthLazyLoader(doc, async () => ({
    startPrivyBridge: async () => ({
      request: async req => {
        requests.push(req)
      },
      identity: async () => {},
      dispose: () => {},
    }),
  }))

  await new Promise(resolve => setTimeout(resolve, 25))
  dispose()

  assert.deepEqual(requests, ["sync"])
})

test("anonymous public-header page does not trigger startup provider reconciliation", async () => {
  const requests = []
  const doc = makeFakeDocument({selectors: []})

  const dispose = installAccountAuthLazyLoader(doc, async () => ({
    startPrivyBridge: async () => ({
      request: async req => {
        requests.push(req)
      },
      identity: async () => {},
      dispose: () => {},
    }),
  }))

  await new Promise(resolve => setTimeout(resolve, 25))
  dispose()

  assert.deepEqual(requests, [])
})
