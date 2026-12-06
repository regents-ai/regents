// Interactive causal-chain highlighter for the Swarm Observatory SVG lineage
// map (`#work-lineage`). Hovering or focusing any node traces its full
// upstream and downstream path across Goals, Tasks, Findings/Dead Ends, and
// Proofs while dimming unrelated branches.

type Hook = {
  el: HTMLElement
  _cleanup?: () => void
  mounted?: () => void
  updated?: () => void
  destroyed?: () => void
}

function bindLineage(root: HTMLElement): () => void {
  const nodes = Array.from(root.querySelectorAll<SVGGraphicsElement>("[data-node-id]"))
  const edges = Array.from(root.querySelectorAll<SVGPathElement>(".obs-edge[data-from][data-to]"))

  const out = new Map<string, string[]>()
  const inc = new Map<string, string[]>()

  for (const edge of edges) {
    const from = edge.dataset.from
    const to = edge.dataset.to
    if (!from || !to) continue
    out.set(from, [...(out.get(from) ?? []), to])
    inc.set(to, [...(inc.get(to) ?? []), from])
  }

  function trace(startId: string): Set<string> {
    const seen = new Set<string>([startId])
    for (const adj of [out, inc]) {
      const queue = [startId]
      while (queue.length > 0) {
        const cur = queue.shift()!
        for (const next of adj.get(cur) ?? []) {
          if (!seen.has(next)) {
            seen.add(next)
            queue.push(next)
          }
        }
      }
    }
    return seen
  }

  function highlight(nodeId: string) {
    const chain = trace(nodeId)
    root.dataset.lineageActive = "true"
    for (const node of nodes) {
      const id = node.dataset.nodeId
      if (id && chain.has(id)) {
        node.dataset.chain = id === nodeId ? "selected" : "active"
      } else {
        delete node.dataset.chain
      }
    }
    for (const edge of edges) {
      const from = edge.dataset.from
      const to = edge.dataset.to
      if (from && to && chain.has(from) && chain.has(to)) {
        edge.dataset.chain = "active"
      } else {
        delete edge.dataset.chain
      }
    }
  }

  function clear() {
    delete root.dataset.lineageActive
    for (const node of nodes) delete node.dataset.chain
    for (const edge of edges) delete edge.dataset.chain
  }

  const listeners: Array<() => void> = []

  for (const node of nodes) {
    const id = node.dataset.nodeId
    if (!id) continue
    const onEnter = () => highlight(id)
    const onLeave = () => clear()
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") clear()
    }
    node.addEventListener("mouseenter", onEnter)
    node.addEventListener("focus", onEnter)
    node.addEventListener("mouseleave", onLeave)
    node.addEventListener("blur", onLeave)
    node.addEventListener("keydown", onKeyDown)
    listeners.push(() => {
      node.removeEventListener("mouseenter", onEnter)
      node.removeEventListener("focus", onEnter)
      node.removeEventListener("mouseleave", onLeave)
      node.removeEventListener("blur", onLeave)
      node.removeEventListener("keydown", onKeyDown)
    })
  }

  return () => {
    clear()
    for (const off of listeners) off()
  }
}

export const WorkLineage: Hook = {
  mounted(this: Hook) {
    this._cleanup = bindLineage(this.el)
  },
  updated(this: Hook) {
    this._cleanup?.()
    this._cleanup = bindLineage(this.el)
  },
  destroyed(this: Hook) {
    this._cleanup?.()
  },
}
