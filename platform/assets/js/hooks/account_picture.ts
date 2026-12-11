/**
 * The account's picture (`RegentsWeb.Account.AccountPicture`), on the Account
 * page and its Agents and Wallets pages.
 *
 * The server draws the whole picture; this hook draws it again on the GPU
 * (`account_picture/renderer.ts`). When the page reads a fact again the server
 * sends the new scene, and the picture moves to it in about two thirds of a
 * second: a new agent's or wallet's cube rises from the ground, a gone one
 * sinks, the rest glide round their ring, and the light under the middle eases
 * to what the Points balance now gives. A change the visitor did not see happen
 * (the page was still joining) or one for a visitor who asked for less motion
 * simply shows.
 *
 * Once the GPU picture shows, a mouse over it turns the view a few degrees. A
 * finger or a pen leaves it where it is, and nothing is drawn while nothing moves.
 */
import {createAnimatable, createScope, type AnimatableObject, type Scope} from "animejs"

import type {AccountPictureRenderer, Palette} from "../account_picture/renderer"
import type {Scene} from "../account_picture/scene"
import {createCanvasIsland, type CanvasIslandController} from "../canvas_island"
import {computed} from "../lab_blocks/scene"
import {watchTheme} from "../theme"
import {EASE_OUT, still, watched} from "./motion/shared"

type AccountPictureHook = {
  el: HTMLElement
  scope?: Scope
  island?: CanvasIslandController
  /** The scene as the server last sent it, as sent. */
  sent?: string
  move?: (scene: Scene) => void
}

/** How long a move to a new scene takes, and a turn of the view, in milliseconds. */
const MOVE = 640
const TURN = 400
/** How far a mouse turns the view: to each side, and up or down, in degrees. */
const YAW = 4
const PITCH = 2.5

export const AccountPicture = {
  mounted(this: AccountPictureHook) {
    const root = this.el
    this.sent = root.dataset.scene!
    let scene = JSON.parse(this.sent) as Scene

    let renderer: () => AccountPictureRenderer | undefined = () => undefined
    let nudge = () => {}
    // Each move runs `phase` on by one; `start` is where the current move began.
    const progress = {phase: 0, yaw: 0, pitch: 0}
    let start = -1
    let motion: AnimatableObject | undefined

    const palette = (): Palette => {
      const style = getComputedStyle(root)
      const colour = (name: string) => computed(style.getPropertyValue(name))
      return {
        core: colour("--account-picture-core"),
        agent: colour("--account-picture-agent"),
        wallet: colour("--account-picture-wallet"),
        ring: colour("--account-picture-ring"),
      }
    }

    const follow = () => {
      renderer()?.at(progress.phase - start, progress.yaw, progress.pitch)
      nudge()
    }

    const scope = createScope({root})
    this.scope = scope

    scope.add(() => {
      motion = createAnimatable(progress, {phase: MOVE, yaw: TURN, pitch: TURN, ease: EASE_OUT, onUpdate: follow})

      const events = new AbortController()
      const options = {signal: events.signal}
      // Only a real mouse turns the view, and only the GPU picture turns.
      root.addEventListener("pointermove", (event: PointerEvent) => {
        if (event.pointerType !== "mouse" || root.dataset.accountPictureReady !== "true") return
        const box = root.getBoundingClientRect()
        const x = ((event.clientX - box.left) / box.width) * 2 - 1
        const y = ((event.clientY - box.top) / box.height) * 2 - 1
        motion?.yaw(-x * YAW).pitch(y * PITCH)
      }, options)
      root.addEventListener("pointerleave", () => {
        motion?.yaw(0).pitch(0)
      }, options)

      const stopWatchingTheme = watchTheme(() => {
        renderer()?.paint(palette())
        nudge()
      })
      return () => {
        events.abort()
        stopWatchingTheme()
      }
    })

    this.move = next => {
      scene = next
      const current = renderer()
      if (!current) return
      if (watched(root) && !still(root)) {
        current.aim(next)
        start = progress.phase
        motion?.phase(start + 1)
      } else {
        current.show(next)
        nudge()
      }
    }

    this.island = createCanvasIsland<AccountPictureRenderer>(root, {}, {
      canvasSelector: "[data-account-picture-canvas]",
      readyFlag: "accountPictureReady",
      motionSensitive: true,
      // Drawn only when the scene, the theme or the mouse moves it.
      continuous: false,
      // The cubes' edges are the picture; they stay sharp on a dense screen.
      maxDevicePixelRatio: 2,
      browserLoad: async (canvas, size, onDeviceLost) => {
        const {createAccountPictureRenderer} = await import("../account_picture/renderer")
        return createAccountPictureRenderer(canvas, size, onDeviceLost, scene, palette())
      },
      interact(island) {
        renderer = island.renderer
        nudge = island.nudge
        // A renderer that lands, the first or one after a lost device, shows the scene as it is now.
        island.onReady(() => {
          const current = renderer()
          current?.show(scene)
          current?.at(1, progress.yaw, progress.pitch)
        })
        return () => {
          renderer = () => undefined
          nudge = () => {}
        }
      },
    })
    this.island.mount()
  },
  updated(this: AccountPictureHook) {
    const sent = this.el.dataset.scene!
    if (sent === this.sent) return
    this.sent = sent
    this.move?.(JSON.parse(sent) as Scene)
  },
  disconnected(this: AccountPictureHook) {
    this.island?.pause()
  },
  reconnected(this: AccountPictureHook) {
    this.island?.resume()
  },
  destroyed(this: AccountPictureHook) {
    this.island?.destroy()
    this.scope?.revert()
  },
}
