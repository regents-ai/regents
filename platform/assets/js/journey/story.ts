/**
 * The scroll journey's motion (RegentsWeb.Components.Journey): chapters of words beside
 * one sticky stage. A product writes only its story; `journeyHook(story)` makes its hook.
 *
 * One timeline of fixed length, scrubbed by the scroll, tells the story on the stage.
 * Each chapter starts the moment its words reach their line and takes the share of the
 * timeline that its words take of the scroll. The hook names the chapter in view on the
 * section, for the stylesheet, and builds the timeline. Everything is measured when the
 * hook mounts and again when the stage changes size, never while scrolling.
 *
 * At the top of the scroll the picture is exactly as the page drew it. Anime.js shows a
 * tween's starting value as soon as the tween is added, so the first tween on each
 * property of each element starts from the value the page drew.
 *
 * With less motion asked for, the story is not built: the hook only names the chapter
 * in view, and the stylesheet shows that chapter's still.
 */
import {createScope, createTimeline, onScroll, type Scope, type Timeline} from "animejs"
import {still} from "../hooks/motion/shared"

// The timeline's length. Every chapter's start and length are times on it.
export const LENGTH = 10_000

// A chapter's place on the timeline, and the label the timeline gives it.
export type Chapter = {start: number; length: number; end: number; label: string}

// What a story gets to tell itself with.
export type Scene = {
  // The section.
  root: HTMLElement
  // The sticky stage.
  stage: HTMLElement
  // The product's picture, at its own size before the stage scales it to fit.
  picture: HTMLElement
  // Screen pixels per picture pixel.
  fit: number
  // The scrubbed timeline, LENGTH long. Its onUpdate is the story's to use.
  timeline: Timeline
  // Chapter n, counted from 1 as the section's chapter attribute counts.
  chapter: (n: number) => Chapter
}

// Adds the product's tweens to the timeline; may return what takes them down again.
export type Story = (scene: Scene) => void | (() => void)

type JourneyHook = {el: HTMLElement; scope?: Scope; resized?: ResizeObserver; calm?: MutationObserver; due?: number}

const all = (root: ParentNode, selector: string) => [...root.querySelectorAll<HTMLElement>(selector)]
const px = (value: string) => Number.parseFloat(value) || 0

// What the story scrolls in: the product shell's own pane under its bar, or the page.
const paneOf = (root: HTMLElement) => root.closest<HTMLElement>("#app-shell-scroller")

export function journeyHook(story: Story) {
  return {
    mounted(this: JourneyHook) {
      const root = this.el
      const stage = root.querySelector<HTMLElement>(".journey__stage")!
      const scope = createScope({root, mediaQueries: {reduced: "(prefers-reduced-motion: reduce)"}})

      this.scope = scope.add(() => {
        const follow = chapters(root)
        if (still(root)) return follow
        const stop = build(root, stage, story)
        return () => {
          stop()
          follow()
        }
      })

      // A new stage size moves every box, so the story is measured and built again: in the
      // next frame, since built inside the observer's own pass its scroll watcher would start
      // observing mid-pass, which the browser reports as a page error.
      let size = `${stage.clientWidth}x${stage.clientHeight}`
      this.resized = new ResizeObserver(() => {
        const next = `${stage.clientWidth}x${stage.clientHeight}`
        if (next === size) return
        size = next
        cancelAnimationFrame(this.due ?? 0)
        this.due = requestAnimationFrame(() => scope.refresh())
      })
      this.resized.observe(stage)

      // A page's own Less motion switch stops the story as the system setting does.
      this.calm = new MutationObserver(() => scope.refresh())
      this.calm.observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ["data-motion"]})
    },

    destroyed(this: JourneyHook) {
      cancelAnimationFrame(this.due ?? 0)
      this.resized?.disconnect()
      this.calm?.disconnect()
      this.scope?.revert()
    },
  }
}

// The section names the chapter whose words stand on their line, for the stylesheet.
// Above the first chapter's line, the first chapter leads, as the page draws it.
function chapters(root: HTMLElement) {
  const line = px(getComputedStyle(root.querySelector(".journey__copy")!).top)
  const pane = paneOf(root)
  const top = pane?.getBoundingClientRect().top ?? 0
  const height = pane?.clientHeight ?? innerHeight
  const watched = all(root, ".journey__chapter")
  const first = watched[0]
  const watch = new IntersectionObserver(entries => {
    for (const entry of entries) {
      const chapter = (entry.target as HTMLElement).dataset.chapter
      if (entry.isIntersecting && chapter) root.dataset.chapter = chapter
    }
    if (first.getBoundingClientRect().top - top > line) root.dataset.chapter = first.dataset.chapter
  }, {root: pane, rootMargin: `${-line}px 0px ${-(height - line - 1)}px 0px`})
  for (const chapter of watched) watch.observe(chapter)
  return () => watch.disconnect()
}

function build(root: HTMLElement, stage: HTMLElement, story: Story) {
  root.dataset.scrub = ""
  const track = root.querySelector<HTMLElement>(".journey__track")!
  const picture = stage.querySelector<HTMLElement>(".journey__picture")!
  const fit = picture.getBoundingClientRect().width / picture.offsetWidth

  // The stage sticks from when the track's top reaches the stage's line until the
  // track's end reaches the stage's foot. A chapter starts when its words reach theirs.
  const top = px(getComputedStyle(stage).top)
  const line = px(getComputedStyle(root.querySelector(".journey__copy")!).top)
  const distance = Math.max(1, track.offsetHeight - stage.offsetHeight)
  const trackTop = track.getBoundingClientRect().top
  const starts = all(track, ".journey__chapter").map(chapter => {
    const share = (top + chapter.getBoundingClientRect().top - trackTop - line) / distance
    return Math.min(1, Math.max(0, share)) * LENGTH
  })
  const at = [...starts, LENGTH]
  const chapter = (n: number): Chapter => ({
    start: at[n - 1],
    end: at[n],
    length: at[n] - at[n - 1],
    label: `chapter-${n}`,
  })

  const timeline = createTimeline({
    defaults: {ease: "linear"},
    autoplay: onScroll({
      container: paneOf(root) ?? undefined,
      target: track,
      enter: {container: top, target: "top"},
      leave: {container: top + stage.offsetHeight, target: "bottom"},
      sync: 0.5,
    }),
  })
  starts.forEach((start, i) => timeline.label(`chapter-${i + 1}`, start))
  timeline.add({duration: 1}, LENGTH - 1)

  const done = story({root, stage, picture, fit, timeline, chapter})

  return () => {
    done?.()
    // The outlines the light ran round (motion.ts `runRim`).
    for (const run of all(stage, ".journey-run")) run.remove()
    delete root.dataset.scrub
  }
}
