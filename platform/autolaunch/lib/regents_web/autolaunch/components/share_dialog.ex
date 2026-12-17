defmodule RegentsWeb.Autolaunch.Components.ShareDialog do
  @moduledoc false
  use Phoenix.Component
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  alias RegentsWeb.Autolaunch.{Paths, ShareCard, ShareVideo}
  alias RegentsWeb.Autolaunch.ShareCard.Draw

  attr :id, :string, required: true
  attr :message, :string, required: true
  attr :image, :string, required: true
  attr :video, :string, default: nil
  attr :video_name, :string, default: "autolaunch.mp4"
  attr :video_mine, :string, default: nil
  attr :mine_label, :string, default: "Mine"
  attr :label, :string, default: "Share on X"
  attr :rest, :global
  slot :account

  def share_dialog(assigns) do
    ~H"""
    <div id={@id} class="share-x" phx-hook=".ShareDialog">
      <Regent.Primitives.button
        type="button"
        variant="secondary"
        aria-haspopup="dialog"
        data-share-open
        {@rest}
      >{@label}</Regent.Primitives.button>
      <dialog
        id={"#{@id}-dialog"}
        class="share-x__dialog"
        aria-labelledby={"#{@id}-title"}
        {RegentsWeb.Motion.panel("sheet", ["open"])}
      >
        <div class="share-x__box">
          <h2 id={"#{@id}-title"} class="share-x__title">Share on X</h2>
          {render_slot(@account)}
          <img
            :if={RegentsWeb.Autolaunch.Components.AutolaunchHelpers.present?(@image)}
            class="share-x__preview"
            src={@image}
            alt="The picture X shows with your post"
            width="1200"
            height="630"
            loading="lazy"
            data-img-fallback="hide"
          />
          <label for={"#{@id}-message"} class="share-x__label">Your post</label>
          <textarea id={"#{@id}-message"} class="share-x__message" rows="3" data-share-message>{@message}</textarea>
          <label :if={@video && @video_mine} class="share-x__mine"><input
            type="checkbox"
            data-share-mine
          /><span>{@mine_label}</span></label>
          <p :if={@video && @video_mine} class="share-x__note">
            On, your video also shows what your wallet holds here.
          </p>
          <div class="share-x__actions">
            <a
              href={intent(@message)}
              target="_blank"
              rel="noopener noreferrer"
              class="rg-button rg-button--primary"
              autofocus
              data-share-post
            >
              <span class="rg-button__label">Open X to share</span>
            </a>
            <button
              :if={@video}
              type="button"
              class="rg-button rg-button--secondary"
              data-share-video={@video}
              data-share-video-mine={@video_mine}
              data-share-video-name={@video_name}
              disabled
            >
              <span class="rg-button__label" data-share-video-label>Preparing your video…</span>
            </button>
            <button type="button" class="rg-button rg-button--secondary" data-share-close><span class="rg-button__label">Close</span></button>
          </div>
          <p :if={@video} class="share-x__note" role="status" data-share-video-status hidden></p>
          <p :if={@video} class="share-x__note" data-share-video-note hidden></p>
        </div>
      </dialog>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".ShareDialog">
      const videos = new Map()
      const phone = () => window.matchMedia("(pointer: coarse)").matches
      const unmade = "Your video couldn't be made just now. Try again in a moment."
      class Unanswered extends Error {}
      const unanswered = async (r) => {
        if (r.status === 503) return "The site couldn't reach its records just now. Try again in a moment."
        return (await r.json().catch(() => ({}))).message || unmade
      }
      const want = (address, name) => {
        const kept = videos.get(address)
        if (kept && kept.state !== "failed") return kept
        const video = {state: "waiting", words: "", why: "", file: null, watchers: new Set()}
        videos.set(address, video)
        const tell = () => video.watchers.forEach((w) => w(video))
        const until = Date.now() + 5 * 60 * 1000
        const ask = () => fetch(address, {credentials: "same-origin"}).then(async (r) => {
          if (r.status === 200) return r.blob()
          if (r.status === 202 && Date.now() < until) {
            const {ahead} = await r.json()
            video.words = ahead > 0 ? `${ahead} ${ahead === 1 ? "video" : "videos"} ahead of yours` : "Making your video now"
            tell()
            await new Promise((res) => setTimeout(res, 2000))
            return ask()
          }
          throw new Unanswered(await unanswered(r))
        })
        ask()
          .then((blob) => { video.file = new File([blob], name, {type: "video/mp4"}); video.state = "ready"; video.words = "" })
          .catch((e) => { video.state = "failed"; video.why = e instanceof Unanswered ? e.message : unmade; video.words = "" })
          .finally(tell)
        return video
      }
      export default {
        mounted() {
          const dialog = this.el.querySelector("dialog")
          const message = dialog.querySelector("[data-share-message]")
          const post = dialog.querySelector("[data-share-post]")
          const button = () => this.el.querySelector("[data-share-video]")
          const mine = () => this.el.querySelector("[data-share-mine]")
          this.mineOn = false
          const address = (el) => this.mineOn && el.dataset.shareVideoMine ? el.dataset.shareVideoMine : el.dataset.shareVideo
          this.show = () => {
            const video = this.video, el = button()
            if (mine()) mine().checked = this.mineOn
            if (!el || !video) return
            const label = el.querySelector("[data-share-video-label]")
            const status = this.el.querySelector("[data-share-video-status]")
            const note = this.el.querySelector("[data-share-video-note]")
            el.disabled = video.state === "waiting"
            label.textContent = video.state === "ready" ? (phone() ? "Share video" : "Download video") : video.state === "failed" ? "Try the video again" : "Preparing your video…"
            status.textContent = video.words; status.hidden = !video.words
            note.textContent = video.why; note.hidden = video.state !== "failed"
          }
          this.prepare = () => {
            const el = button()
            if (!el) return
            if (this.video) this.video.watchers.delete(this.show)
            this.video = want(address(el), el.dataset.shareVideoName)
            this.video.watchers.add(this.show)
            this.show()
          }
          const handOver = () => {
            if (!this.video || this.video.state === "failed") return this.prepare()
            const file = this.video.file
            if (!file) return
            if (phone() && navigator.canShare && navigator.canShare({files: [file]})) {
              navigator.share({files: [file], text: message.value}).catch(() => {})
            } else {
              const a = document.createElement("a")
              a.href = URL.createObjectURL(file); a.download = file.name; a.click()
              setTimeout(() => URL.revokeObjectURL(a.href), 1000)
            }
          }
          if (button() && videos.has(address(button()))) this.prepare()
          this.el.addEventListener("change", (e) => { if (e.target.matches("[data-share-mine]")) { this.mineOn = e.target.checked; this.prepare() } })
          this.el.addEventListener("click", (e) => {
            if (e.target.closest("[data-share-open]")) { this.mineOn = false; dialog.showModal(); this.prepare() }
            if (e.target.closest("[data-share-video]")) handOver()
          })
          dialog.addEventListener("click", (e) => { if (e.target.closest("[data-share-post], [data-share-close]") || e.target === dialog) dialog.close() })
          message.addEventListener("input", () => { post.href = "https://x.com/intent/post?" + new URLSearchParams({text: message.value}) })
        },
        updated() { this.show && this.show() },
        destroyed() { if (this.video) this.video.watchers.delete(this.show) }
      }
    </script>
    """
  end

  defp intent(message), do: "https://x.com/intent/post?" <> URI.encode_query(%{text: message})

  attr :id, :string, required: true
  attr :auction, :map, required: true
  attr :account_control, :map, required: true

  def share_launch(assigns) do
    {now, a} = {DateTime.utc_now(), assigns.auction}
    {symbol, chain} = {Draw.plain(a.token_symbol), Draw.chain_name(Draw.chain(a))}

    assigns =
      assign(assigns,
        message: launch_message(a, symbol, chain),
        image:
          if(a.state == :graduated,
            do: ShareCard.token_image_url(a, now),
            else: ShareCard.auction_image_url(a, now)
          ),
        video: ShareVideo.url(a, wallet(assigns.account_control), now),
        video_name: "#{symbol}-autolaunch.mp4"
      )

    ~H"""
    <.share_dialog
      id={@id}
      label="Share"
      message={@message}
      image={@image}
      video={@video}
      video_name={@video_name}
    />
    """
  end

  attr :id, :string, required: true
  attr :kind, :atom, required: true, values: [:covered_calls, :exposure]
  attr :subject, :string, required: true
  attr :account_control, :map, required: true

  def share_market(assigns) do
    {now, kind, subject} = {DateTime.utc_now(), assigns.kind, assigns.subject}
    w = wallet(assigns.account_control)

    assigns =
      assign(assigns,
        message: market_message(kind, subject),
        image: ShareCard.market_image_url(kind, subject, now),
        video: ShareVideo.market_url(kind, subject, nil, now),
        video_mine: w && ShareVideo.market_url(kind, subject, w, now),
        mine_label: if(kind == :covered_calls, do: "My calls", else: "My holdings"),
        video_name:
          if(kind == :covered_calls,
            do: "#{subject}-covered-calls-autolaunch.mp4",
            else: "after-hours-autolaunch.mp4"
          )
      )

    ~H"""
    <.share_dialog
      id={@id}
      label="Share"
      message={@message}
      image={@image}
      video={@video}
      video_mine={@video_mine}
      mine_label={@mine_label}
      video_name={@video_name}
    />
    """
  end

  defp wallet(%{kind: :signed_in, wallet: w}) when is_binary(w), do: w
  defp wallet(%{kind: :signed_in, wallet_address: w}) when is_binary(w), do: w
  defp wallet(_), do: nil

  defp launch_message(%{state: :graduated} = a, s, c),
    do: "$#{s} on Autolaunch (#{c}). #{Paths.token_url(a)}"

  defp launch_message(%{state: :failed} = a, s, c),
    do: "$#{s}'s auction on Autolaunch (#{c}) did not graduate. #{Paths.auction_url(a)}"

  defp launch_message(%{state: :ended} = a, s, c),
    do: "$#{s}'s auction on Autolaunch (#{c}) has ended. #{Paths.auction_url(a)}"

  defp launch_message(%{state: :created} = a, s, c),
    do: "$#{s}'s auction opens soon on Autolaunch (#{c}). #{Paths.auction_url(a)}"

  defp launch_message(a, s, c),
    do: "$#{s} is in its auction on Autolaunch (#{c}). #{Paths.auction_url(a)}"

  defp market_message(:covered_calls, symbol) do
    meta = ShareCard.market_meta(:covered_calls, symbol)
    "#{meta.title}: #{AutolaunchHelpers.stock_sentence(:base, symbol)}. #{meta.url}"
  end

  defp market_message(:exposure, series) do
    meta = ShareCard.market_meta(:exposure, series)
    "#{meta.title} (Base). #{meta.url}"
  end
end
