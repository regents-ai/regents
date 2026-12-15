import type {Hook} from "../hook_composition"

type HomeHeroWordsHook = Hook & {
  el: HTMLElement
  cleanup?: () => void
}

const DEFAULT_GLITCH_WORDS = ["Personal", "Persistent", "Private", "Sovereign"]
const DEFAULT_ROLL_WORDS = ["upgrade", "uplift", "collaborate", "work"]

const GLITCH_INTERVAL_MS = 1500
const GLITCH_SWAP_MS = 95
const GLITCH_DURATION_MS = 220

const ROLL_INTERVAL_MS = 2500
const ROLL_DURATION_MS = 260

function parseWords(raw: string | undefined, fallback: string[]): string[] {
  if (!raw) return fallback
  const parsed = raw
    .split(",")
    .map(word => word.trim())
    .filter(Boolean)
  return parsed.length > 1 ? parsed : fallback
}

export const HomeHeroWords: Hook = {
  mounted(this: HomeHeroWordsHook) {
    const glitchEl = this.el.querySelector<HTMLElement>("[data-hero-glitch]")
    const glitchTextEl = this.el.querySelector<HTMLElement>("[data-hero-glitch-text]")
    const rollEl = this.el.querySelector<HTMLElement>("[data-hero-roll]")
    const rollCurrentEl = this.el.querySelector<HTMLElement>("[data-hero-roll-current]")
    const rollOutEl = this.el.querySelector<HTMLElement>("[data-hero-roll-out]")

    if (!glitchEl || !glitchTextEl || !rollEl || !rollCurrentEl || !rollOutEl) return

    const glitchWords = parseWords(this.el.dataset.glitchWords, DEFAULT_GLITCH_WORDS)
    const rollWords = parseWords(this.el.dataset.rollWords, DEFAULT_ROLL_WORDS)

    let glitchIndex = 0
    let rollIndex = 0
    let running = false

    let glitchCycleTimer: number | null = null
    let glitchSwapTimer: number | null = null
    let glitchEndTimer: number | null = null
    let rollCycleTimer: number | null = null
    let rollEndTimer: number | null = null

    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")

    const clearTimers = () => {
      if (glitchCycleTimer !== null) window.clearTimeout(glitchCycleTimer)
      if (glitchSwapTimer !== null) window.clearTimeout(glitchSwapTimer)
      if (glitchEndTimer !== null) window.clearTimeout(glitchEndTimer)
      if (rollCycleTimer !== null) window.clearTimeout(rollCycleTimer)
      if (rollEndTimer !== null) window.clearTimeout(rollEndTimer)
      glitchCycleTimer = null
      glitchSwapTimer = null
      glitchEndTimer = null
      rollCycleTimer = null
      rollEndTimer = null
    }

    const clearTransientStates = () => {
      delete glitchEl.dataset.glitching
      delete rollEl.dataset.rolling
      rollOutEl.textContent = ""
    }

    const resetStatic = () => {
      glitchIndex = 0
      rollIndex = 0
      const firstGlitch = glitchWords[0] ?? "Personal"
      const firstRoll = rollWords[0] ?? "upgrade"
      glitchTextEl.textContent = firstGlitch
      glitchEl.dataset.text = firstGlitch
      rollCurrentEl.textContent = firstRoll
      clearTransientStates()
    }

    const stepGlitch = () => {
      if (!running) return
      const nextIndex = (glitchIndex + 1) % glitchWords.length
      const nextWord = glitchWords[nextIndex]

      glitchEl.dataset.glitching = "true"

      glitchSwapTimer = window.setTimeout(() => {
        glitchSwapTimer = null
        if (!running) return
        glitchIndex = nextIndex
        glitchTextEl.textContent = nextWord
        glitchEl.dataset.text = nextWord
      }, GLITCH_SWAP_MS)

      glitchEndTimer = window.setTimeout(() => {
        glitchEndTimer = null
        delete glitchEl.dataset.glitching
      }, GLITCH_DURATION_MS)

      glitchCycleTimer = window.setTimeout(stepGlitch, GLITCH_INTERVAL_MS)
    }

    const stepRoll = () => {
      if (!running) return
      const prevWord = rollWords[rollIndex]
      const nextIndex = (rollIndex + 1) % rollWords.length
      const nextWord = rollWords[nextIndex]

      delete rollEl.dataset.rolling
      rollOutEl.textContent = prevWord
      rollCurrentEl.textContent = nextWord
      rollIndex = nextIndex

      // Force a reflow once so the discrete slot-roll animation restarts crisply.
      void rollEl.offsetWidth
      rollEl.dataset.rolling = "true"

      rollEndTimer = window.setTimeout(() => {
        rollEndTimer = null
        delete rollEl.dataset.rolling
        rollOutEl.textContent = ""
      }, ROLL_DURATION_MS)

      rollCycleTimer = window.setTimeout(stepRoll, ROLL_INTERVAL_MS)
    }

    const stop = () => {
      running = false
      clearTimers()
      clearTransientStates()
    }

    const start = () => {
      if (reducedMotion.matches || document.hidden || running) return
      running = true
      glitchCycleTimer = window.setTimeout(stepGlitch, GLITCH_INTERVAL_MS)
      rollCycleTimer = window.setTimeout(stepRoll, ROLL_INTERVAL_MS)
    }

    const onVisibilityChange = () => {
      if (document.hidden) stop()
      else start()
    }

    const onReducedMotionChange = () => {
      if (reducedMotion.matches) {
        stop()
        resetStatic()
      } else {
        start()
      }
    }

    document.addEventListener("visibilitychange", onVisibilityChange)
    reducedMotion.addEventListener("change", onReducedMotionChange)

    if (reducedMotion.matches) {
      resetStatic()
    } else {
      start()
    }

    this.cleanup = () => {
      stop()
      document.removeEventListener("visibilitychange", onVisibilityChange)
      reducedMotion.removeEventListener("change", onReducedMotionChange)
    }
  },

  destroyed(this: HomeHeroWordsHook) {
    this.cleanup?.()
  },
}
