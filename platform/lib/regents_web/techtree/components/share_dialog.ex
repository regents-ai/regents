defmodule RegentsWeb.Techtree.Components.ShareDialog do
  @moduledoc """
  The "Share" button and modal window for any successful Techtree output
  (`RegentsWeb.Techtree.ShareCard.Story`).

  Mirrors Autolaunch's `ShareDialog`, upgraded for Techtree's outputs:
  - Opens a browser modal `<dialog>` that previews the output's animated
    1080×1350 MP4 video inline once rendered (starting with the instant
    1200×630 PNG poster while warming).
  - Surfaces the **Special Social Share Link** (`/techtree/share/...`), which
    emits OpenGraph video and X Player Card tags so pasting the link on X,
    Discord, Telegram, or Slack embeds the animated card automatically without
    downloading and re-uploading.
  - Offers one-click **Open X to share**, **Copy share link**, **Download MP4**
    (or native **Share video** on phones), and **Download GIF**.
  """

  use Phoenix.Component

  alias RegentsWeb.Techtree.ShareCard.Story

  attr :id, :string, required: true
  attr :story, :map, required: true
  attr :label, :string, default: "Share"
  attr :button_class, :string, default: "rg-button rg-button--secondary"

  def share_dialog(assigns) do
    share_url = Story.absolute_url(assigns.story.share_path)

    assigns =
      assign(assigns,
        share_url: share_url,
        intent_url:
          "https://x.com/intent/post?" <> URI.encode_query(%{text: assigns.story.post_text})
      )

    ~H"""
    <div id={@id} class="tt-share" data-techtree-share>
      <button
        id={"#{@id}-open"}
        type="button"
        class={@button_class}
        aria-haspopup="dialog"
        data-tt-share-open
      >
        <span class="rg-button__label">{@label}</span>
      </button>

      <dialog
        id={"#{@id}-dialog"}
        class="tt-share__dialog"
        aria-labelledby={"#{@id}-title"}
      >
        <div class="tt-share__box">
          <div class="tt-share__head">
            <div>
              <p class="tt-share__eyebrow">{@story.eyebrow}</p>
              <h2 id={"#{@id}-title"} class="tt-share__title">Share verified output</h2>
            </div>
            <button
              type="button"
              class="rg-button rg-button--secondary rg-button--no-arrow tt-share__close-icon"
              aria-label="Close share dialog"
              data-tt-share-close
            >
              <span class="rg-button__label">Close</span>
            </button>
          </div>

          <div class="tt-share__stage">
            <img
              :if={is_binary(@story.poster_path) and String.trim(@story.poster_path) != ""}
              class="tt-share__poster"
              src={@story.poster_path}
              alt={@story.alt}
              width="1200"
              height="630"
              loading="lazy"
              data-tt-share-poster
              data-img-fallback="hide"
            />
            <video
              class="tt-share__video"
              autoplay
              loop
              muted
              playsinline
              controls
              width="1080"
              height="1350"
              data-tt-share-preview-video
              hidden
            ></video>
            <p class="tt-share__status" role="status" data-tt-share-status hidden></p>
          </div>

          <div class="tt-share__field">
            <label for={"#{@id}-link"} class="tt-share__label">
              Social share link · embeds animated card directly
            </label>
            <div class="tt-share__link-row">
              <input
                id={"#{@id}-link"}
                type="text"
                class="tt-share__input"
                value={@share_url}
                readonly
                data-tt-share-link
              />
              <button
                type="button"
                class="rg-button rg-button--secondary rg-button--no-arrow"
                data-tt-share-copy
              >
                <span class="rg-button__label" data-tt-share-copy-label>Copy link</span>
              </button>
            </div>
            <p class="tt-share__note">
              Paste this link on X, Discord, Telegram, or Slack — no download and re-upload needed.
              <span :if={@story.private_link?}>
                Only people you share this signed link with can view this summary card; your private
                package and full report stay private.
              </span>
            </p>
          </div>

          <div class="tt-share__field">
            <label for={"#{@id}-message"} class="tt-share__label">Your post</label>
            <textarea
              id={"#{@id}-message"}
              class="tt-share__message"
              rows="3"
              data-tt-share-message
            >{@story.post_text}</textarea>
          </div>

          <div class="tt-share__actions">
            <a
              href={@intent_url}
              target="_blank"
              rel="noopener noreferrer"
              class="rg-button rg-button--primary"
              data-tt-share-post
            >
              <span class="rg-button__label">Open X to share</span>
            </a>
            <button
              type="button"
              class="rg-button rg-button--secondary rg-button--no-arrow"
              data-tt-share-mp4={@story.video_path}
              data-tt-share-mp4-name={"#{@story.filename_base}.mp4"}
              disabled
            >
              <span class="rg-button__label" data-tt-share-mp4-label>Preparing MP4…</span>
            </button>
            <button
              type="button"
              class="rg-button rg-button--secondary rg-button--no-arrow"
              data-tt-share-gif={@story.gif_path}
              data-tt-share-gif-name={"#{@story.filename_base}.gif"}
              disabled
            >
              <span class="rg-button__label" data-tt-share-gif-label>Preparing GIF…</span>
            </button>
            <a
              href={@story.share_path}
              target="_blank"
              rel="noopener noreferrer"
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">Open share page</span>
            </a>
          </div>
          <p class="tt-share__note tt-share__error" data-tt-share-error hidden></p>
        </div>
      </dialog>
    </div>
    """
  end
end
