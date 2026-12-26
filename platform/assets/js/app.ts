import "../css/app.css"
import "../vendor/regent_ui/blog.mjs"
import "../vendor/regent_ui/confirm.mjs"
// An open pill menu closes on Escape or a tap outside it, iPhones included.
import "../vendor/regent_ui/pill_select.mjs"
// The arrow keys of the site bar's product menu (`Regent.Site.bar`).
import "../vendor/regent_ui/product_menu.mjs"
import "../vendor/regent_ui/tip.mjs"

import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/regents"

import {composeHooks, type Hook} from "./hook_composition"
import {
  browserCsrfToken,
  holdAdoptionWhileLeaving,
  holdSocketDuringCookieRotation,
  installAccountAuthLazyLoader,
  installCrossTabCsrf,
  installSignInLater,
  retireRefusedSession,
  signInOpensLater,
  type PinnedSocket,
} from "./auth_lazy"
import {installAppSidebar} from "./app_sidebar"
import {installAvatarFallback, preserveAvatarFallbackState} from "./avatar_fallback"
import {installCookieConsent} from "./cookie_consent"
import {
  installImageFallbacks,
  preserveImageFallbackState,
  sweepBrokenImages,
} from "./image_fallbacks"
import {InfiniteScroll} from "./hooks/infinite_scroll"
import {
  CloakDownloadHub,
  CloakIntegrations,
  CloakOsDownload,
  CloakStage,
  installCloakDownloadHub,
  installCloakIntegrations,
  installCloakOsDownload,
  installCloakStage,
} from "./hooks/cloak_stage"
import {CopyCommand} from "./hooks/copy_command"
import {DatascapeHero} from "./hooks/datascape_hero"
import {DocsGalleryInteractive, DocsHeroInteractive, DocsHeroShader} from "./hooks/docs_hero"
import {PaperMap} from "./hooks/paper_map"
import {HeroChevron} from "./hooks/hero_chevron"
import {HomeHeroWords} from "./hooks/home_hero_words"
import {FooterArt} from "./hooks/footer_art"
import {installPublicHeader, MarketingPage} from "./hooks/marketing_page"
import {MotionCount, MotionList, MotionNote, MotionRefusal, MotionStep, MotionTick} from "./hooks/motion/moments"
import {MotionCascade, MotionTabs, ShellViews} from "./hooks/motion/reveals"
import {MotionPanels} from "./hooks/motion/slides"
import {TelemetryDeck} from "./hooks/motion/telemetry_deck"
import {SemanticGrid} from "./hooks/semantic_grid"
import {MotionTravel} from "./hooks/motion/travel"
import {WorkspaceSearch} from "./hooks/workspace_search"
import {InfoDialog} from "./hooks/info_dialog"
import {IosHeroShader, IosMatrixShader, IosSplashInteractive} from "./hooks/ios_splash"
import {LabBlocks} from "./hooks/lab_blocks"
import {OnchainSteps} from "./hooks/onchain_steps"
import {StakeFunding} from "./hooks/stake_funding"
import {OrderTrackToken} from "./hooks/order_track_token"
import {PaperPicks} from "./hooks/paper_picks"
import {PublicName} from "./hooks/public_name"
import {SentList} from "./hooks/sent_list"
import {SiwaActivityChart} from "./hooks/siwa_activity_chart"
import {SiwaControl} from "./hooks/siwa_control"
import {SiwaHalo} from "./hooks/siwa_halo"
import {SiwaRefreshList, SiwaReveal, SiwaSegment} from "./hooks/siwa_motion"
import {mountSwarmVerifyPage, SwarmVerifyPlayground} from "./hooks/swarm_verify_playground"
import {MenuAgents} from "./hooks/menu_agents"
import {installMobileQr, MobileQrSignIn} from "./hooks/mobile_qr"
import {ThemeSwitch} from "./hooks/theme_switch"
import {Tour} from "./hooks/tour"
import {ValueCard} from "./hooks/value_card"
import {ResearchScrollCue} from "./hooks/research_scroll_cue"
import {mountMotion} from "./motion"
import {installAgentMessage} from "./agent_message"
import {installAgentTools} from "./agent_tools"
import {installCopyButtons} from "./copy_buttons"
import {Docs} from "./docs"
import {installChangelog} from "./changelog"
import {installLiteratureChart} from "./literature_chart"
import {installStatusBoard} from "./status_board"
import {installTabNotifications} from "./tab_notifications"
import {installWebMcpReadiness} from "./hooks/webmcp_readiness"
import {installProductWebMcpTools} from "./product_webmcp"
import {installPublicTools} from "./public_tools"
import {arriveAt, installShellPanels} from "./shell_panels"
import {VerifiedConnections} from "./hooks/verified_connections"
import {installVisitLog} from "./visit_log"
import {installThemeSwitchFallback, syncTheme} from "./theme"
// Cloak's 4-mode scroll journey (`RegentsWeb.Cloak.Journey`).
import {CloakJourney} from "./cloak/journey"
// SIWA's 4-chapter scroll journey (`RegentsWeb.Siwa.Journey`).
import {SiwaJourney} from "./siwa/journey"
// Techtree's pages (`RegentsWeb.Techtree`): the Docs' Copy page control, the
// Results page's agent-version strip, enquiry focus management, and journey demo.
import {AgentVersions} from "./techtree/agent_versions"
import {TechtreeArchitectureMap} from "./techtree/architecture_map"
import {SkillsInstantCheckout} from "./techtree/skills_instant_checkout"
import {EnquiryForm} from "./techtree/enquiry_form"
import {TechtreeAscent} from "./techtree/ascent"
import {TechtreeGlow} from "./techtree/hero_glow"
import {TechtreeDemo, TechtreeJourney} from "./techtree/journey"
import {CopyCommandPage, CopyCommandPageView} from "./techtree/page_copy"
import {installTechtreeShareDialogs} from "./techtree/share_dialog"
import {UpliftProcess, UpliftProcessField} from "./techtree/uplift_process"
// Keyfleet's pages (`RegentsWeb.Keyfleet`): their frame, with its phone menu and the
// bar while the next page loads, and the hooks their markup names.
import {keyfleetHooks, installKeyfleet} from "./keyfleet"
import {KeyfleetDemo, KeyfleetJourney} from "./keyfleet/journey"
import {KeyfleetShell} from "./keyfleet/shell_behavior"
// Autolaunch's pages (`RegentsWeb.Autolaunch`): the phone menu of its frame and its hooks.
import {autolaunchHooks} from "./autolaunch"
import {AutolaunchDemo, AutolaunchJourney} from "./autolaunch/journey"
// Patchbay's pages (`RegentsWeb.Patchbay`): Escape closing an open section, the
// home page's live list, a post's live thread and its counting times, and the
// WebMCP guide's status line.
// Their copy buttons and other motion are the site's own above.
import {installEscape} from "./patchbay/escape"
import {PatchbayFileLoader} from "./patchbay/file_loader"
import {PatchbayHero} from "./patchbay/hero_hook"
import {PatchbayDemo, PatchbayJourney} from "./patchbay/journey"
import {MotionArrivals} from "./patchbay/motion_arrivals"
import {MotionThread} from "./patchbay/motion_thread"
import {PostForm} from "./patchbay/post_form"
import {PatchbayRelativeTime} from "./patchbay/relative_time"
import {claimWalletBenchHistory, mountWalletBench} from "./patchbay/wallet_bench"
import {mountWebMCPStatus} from "./patchbay/webmcp_status"

const isErrorPage = document.documentElement.hasAttribute("data-error-page")
const isStaticSharePage = document.documentElement.hasAttribute("data-techtree-share-page")

// First, so an error anywhere below is reported too (skipped on static error/share pages without a CSRF token).
if (!isErrorPage && !isStaticSharePage) installVisitLog()
installAppSidebar()
installAvatarFallback()
installCookieConsent()
installPublicHeader()
installTechtreeShareDialogs()

type ShellHook = Hook & {
  el: HTMLElement
  cleanup?: () => void
  destination?: string
}

// Live navigation keeps the document, so each page restates its theme
// (theme.ts); every theme switch follows what it shows.
window.addEventListener("phx:page-loading-stop", syncTheme)
window.addEventListener("popstate", syncTheme)
window.addEventListener("pageshow", syncTheme)

// The element the address's #fragment names, such as the Agents page's pairing box.
const hashTarget = () => {
  let id: string
  try {
    id = decodeURIComponent(window.location.hash.slice(1))
  } catch {
    return null
  }
  return id ? document.getElementById(id) : null
}

const shellBehavior: Hook = {
  mounted(this: ShellHook) {
    const shell = this.el
    const scroller = () => shell.querySelector<HTMLElement>("#app-shell-scroller")
    this.destination = shell.dataset.destination

    const onKeydown = (event: KeyboardEvent) => {
      // An open account or apps menu takes Escape itself, before any section behind it.
      // Otherwise Escape closes the last open section a person can see, inside the open
      // window when one is open; a window with none open inside closes itself.
      if (event.key === "Escape" && !shell.querySelector(":popover-open")) {
        const layer = [...shell.querySelectorAll<HTMLDialogElement>("dialog:modal")].at(-1) ?? shell
        const openDetails = [...layer.querySelectorAll<HTMLDetailsElement>("details[open]")]
          .filter(details => details.checkVisibility())
          .at(-1)

        if (openDetails) {
          openDetails.removeAttribute("open")
          openDetails.querySelector<HTMLElement>("summary")?.focus()
          event.preventDefault()
          return
        }
      }

    }

    const onHistoryNavigation = () => {
      const section = hashTarget()
      if (section) arriveAt(section)
      else scroller()?.scrollTo({top: 0})
    }

    // A link to another page's #fragment: what the #fragment names is reached
    // here, after the page has started at its top.
    const onNavigate = () => {
      const named = hashTarget()
      if (named) arriveAt(named)
    }

    shell.addEventListener("keydown", onKeydown)
    window.addEventListener("popstate", onHistoryNavigation)
    window.addEventListener("phx:navigate", onNavigate)
    // A page opened at a #fragment starts at what it names, otherwise at its top.
    const opened = hashTarget()
    if (opened) arriveAt(opened)
    else scroller()?.scrollTo({top: 0})
    shell.dataset.behaviorReady = "true"

    this.cleanup = () => {
      shell.removeEventListener("keydown", onKeydown)
      window.removeEventListener("popstate", onHistoryNavigation)
      window.removeEventListener("phx:navigate", onNavigate)
    }
  },

  // A page reached from another starts at its top. This runs as the new page is
  // drawn, before its own parts start, so a part one of them brings into view as
  // it starts (the Stake page's guided tour) stays in view. LiveView hands it the
  // shell as the server has just drawn it.
  beforeUpdate(this: ShellHook, next: unknown) {
    const destination = (next as HTMLElement).dataset.destination ?? ""
    if (this.destination !== destination) {
      this.el.querySelector<HTMLElement>("#app-shell-scroller")?.scrollTo({top: 0})
    }
  },

  updated(this: ShellHook) {
    this.destination = this.el.dataset.destination
    this.el.dataset.behaviorReady = "true"
  },

  destroyed(this: ShellHook) {
    this.cleanup?.()
  },
}

// Design composes presentation behavior here; the Ash-owned behavior remains first.
const showcaseHooks = window.location.pathname.startsWith("/showcase")
  ? (await import("./showcase")).hooks : {}
const labHooks = window.location.pathname === "/animations"
  ? (await import("./motion_lab")).hooks : {}
// ErrorTracker supplies encoded JSON in a text node on its occurrence page.
function formatErrorContext(this: {el: HTMLElement}) {
  try {
    this.el.textContent = JSON.stringify(JSON.parse(this.el.textContent ?? ""), null, 2)
  } catch {
    // Leave the original occurrence visible if its context cannot be parsed.
  }
}

const hooks = {
  JsonPrettyPrint: {mounted: formatErrorContext, updated: formatErrorContext},
  ...showcaseHooks,
  ...labHooks,
  ...colocatedHooks,
  ...keyfleetHooks,
  ...autolaunchHooks,
  WorkspaceSearch,
  AgentVersions,
  CopyCommand,
  CloakDownloadHub,
  CloakIntegrations,
  CloakOsDownload,
  CloakStage,
  CopyCommandPage,
  CopyCommandPageView,
  DatascapeHero,
  PaperMap,
  Docs,
  DocsGalleryInteractive,
  DocsHeroInteractive,
  DocsHeroShader,
  EnquiryForm,
  HeroChevron,
  HomeHeroWords,
  InfiniteScroll,
  InfoDialog,
  IosHeroShader,
  IosMatrixShader,
  IosSplashInteractive,
  KeyfleetShell,
  LabBlocks,
  FooterArt,
  MarketingPage,
  MotionArrivals,
  MotionCascade,
  MotionCount,
  MotionList,
  MotionNote,
  MotionPanels,
  MotionRefusal,
  MotionStep,
  MotionTabs,
  MotionTick,
  MotionThread,
  MotionTravel,
  MenuAgents,
  MobileQrSignIn,
  OnchainSteps,
  StakeFunding,
  OrderTrackToken,
  PaperPicks,
  AutolaunchDemo,
  AutolaunchJourney,
  CloakJourney,
  KeyfleetDemo,
  KeyfleetJourney,
  PatchbayFileLoader,
  PatchbayDemo,
  PatchbayHero,
  PatchbayJourney,
  PatchbayRelativeTime,
  PostForm,
  PublicName,
  ResearchScrollCue,
  SentList,
  SiwaActivityChart,
  SiwaControl,
  SiwaHalo,
  SiwaJourney,
  SiwaRefreshList,
  SiwaReveal,
  SiwaSegment,
  SwarmVerifyPlayground,
  TelemetryDeck,
  SemanticGrid,
  TechtreeArchitectureMap,
  SkillsInstantCheckout,
  TechtreeAscent,
  TechtreeDemo,
  TechtreeGlow,
  TechtreeJourney,
  ShellBehavior: composeHooks(shellBehavior, ShellViews),
  ThemeSwitch,
  Tour,
  UpliftProcess,
  UpliftProcessField,
  ValueCard,
  VerifiedConnections,
  WatchdogSites: MotionList,
}
if (isErrorPage || isStaticSharePage) {
  syncTheme()
  installThemeSwitchFallback()
  if (isStaticSharePage) installCopyButtons()
} else {
  if (!browserCsrfToken()) throw new Error("Missing CSRF token")

  // Sign in and refresh renew the session and rotate its CSRF state, so every
  // connection and reconnection reads the token the browser holds now.
  const liveSocket = new LiveSocket("/live", Socket, {
    longPollFallbackMs: 2500,
    params: () => ({_csrf_token: browserCsrfToken()}),
    hooks,
    dom: {
      onBeforeElUpdated(fromEl: Element, toEl: Element) {
        // Keep the reader’s disclosure state while LiveView updates the contents.
        if (fromEl.id === "activate-connection-options" || fromEl.hasAttribute("data-pb-open-kept")) {
          toEl.toggleAttribute("open", fromEl.hasAttribute("open"))
        }
        // Keep the workspace sidebar's collapse/mobile drawer state across LiveView patches.
        if (fromEl.id === "workspace-bar") {
          for (const attr of ["data-collapsed", "data-mobile-open"]) {
            const val = fromEl.getAttribute(attr)
            if (val !== null) toEl.setAttribute(attr, val)
          }
        } else if (fromEl.id === "workspace-sidebar-toggle") {
          for (const attr of ["aria-expanded", "aria-label"]) {
            const val = fromEl.getAttribute(attr)
            if (val !== null) toEl.setAttribute(attr, val)
          }
        }
        preserveAvatarFallbackState(fromEl, toEl)
        preserveImageFallbackState(fromEl, toEl)
      },
      onNodeAdded(node: Node) {
        if (node instanceof HTMLElement) sweepBrokenImages(node)
      },
    },
  })

  // Installed before the first connect, so even the page's opening attempt is
  // subject to the barrier. `types.d.ts` describes only the LiveSocket surface
  // this application calls, so the transport entry point is named at the cast.
  holdSocketDuringCookieRotation(liveSocket.getSocket() as PinnedSocket)
  holdAdoptionWhileLeaving()
  // Started before the first connect, so a page rendered for a refused cookie
  // holds its socket until that cookie is retired.
  void retireRefusedSession()
  mountSwarmVerifyPage()
  // The Wallet Bench dialog's Back and Forward steps are not page visits, so
  // its listener goes in before LiveView's.
  claimWalletBenchHistory(window)
  liveSocket.connect()
  // Where the site only reads, nobody signs in: Sign in says so, and Privy never loads.
  if (signInOpensLater()) installSignInLater()
  else installAccountAuthLazyLoader()
  syncTheme()
  installThemeSwitchFallback()
  installMobileQr()
  installPublicTools()
  installWebMcpReadiness()
  installProductWebMcpTools()
  installCrossTabCsrf()
  installCopyButtons()
  installImageFallbacks()
  installAgentMessage()
  installAgentTools()
  installChangelog()
  installLiteratureChart()
  installStatusBoard()
  installCloakOsDownload()
  installCloakDownloadHub()
  installCloakIntegrations()
  installCloakStage()
  installTabNotifications()
  installShellPanels()
  installEscape()
  installKeyfleet()
  mountWalletBench()
  mountWebMCPStatus()
  mountMotion(document)
  window.liveSocket = liveSocket
}
