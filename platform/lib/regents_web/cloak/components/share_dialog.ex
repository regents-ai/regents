defmodule RegentsWeb.Cloak.Components.ShareDialog do
  @moduledoc """
  Cloak's UTM-free, zero-auto-post `Share on X` modal component, modeled after
  `RegentsWeb.Autolaunch.Components.ShareDialog`.

  Presents:
  - Live `1200×630` dynamic PNG card preview
  - Editable X post text (syncs live to `https://x.com/intent/post?text=...`)
  - One-click **Copy image** (writes PNG to clipboard via `ClipboardItem` with graceful fallback)
  - One-click **Copy link** (copies the clean canonical URL without UTM params)
  - Optional **Download film (MP4)** link when a `ShareFilm` URL is attached
  - Primary **Open X to share** intent link (never auto-posts)
  """

  use Phoenix.Component

  attr :id, :string, required: true
  attr :title, :string, default: "Share on X"
  attr :eyebrow, :string, default: "Regents Cloak · Share card"
  attr :label, :string, default: "Share on X"
  attr :message, :string, required: true
  attr :url, :string, required: true
  attr :image, :string, required: true
  attr :image_alt, :string, default: "Preview of the 1200×630 Cloak share card"
  attr :film_url, :string, default: nil
  attr :film_label, :string, default: "Download film (MP4)"
  attr :button_class, :string, default: "cloak-share-trigger"

  def share_dialog(assigns) do
    assigns =
      assign(assigns,
        intent_url: "https://x.com/intent/post?" <> URI.encode_query(%{text: assigns.message})
      )

    ~H"""
    <div
      id={@id}
      class="ck-share"
      data-cloak-share
      data-cloak-share-default-message={@message}
    >
      <button
        id={"#{@id}-open"}
        type="button"
        class={@button_class}
        aria-haspopup="dialog"
        aria-controls={"#{@id}-dialog"}
        data-cloak-share-open
      >
        <svg
          class="ck-share__icon"
          viewBox="0 0 16 16"
          fill="none"
          stroke="currentColor"
          stroke-width="1.6"
          stroke-linecap="round"
          stroke-linejoin="round"
          aria-hidden="true"
        >
          <path d="M8 2.5v7.5" />
          <path d="M5 5.5 8 2.5l3 3" />
          <path d="M3 10.5v2a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1v-2" />
        </svg>
        <span>{@label}</span>
      </button>

      <dialog
        id={"#{@id}-dialog"}
        class="ck-share__dialog"
        aria-labelledby={"#{@id}-title"}
      >
        <div class="ck-share__box">
          <div class="ck-share__head">
            <div>
              <p class="ck-share__eyebrow">{@eyebrow}</p>
              <h2 id={"#{@id}-title"} class="ck-share__title">{@title}</h2>
            </div>
            <button
              type="button"
              class="ck-share__close"
              aria-label="Close share dialog"
              data-cloak-share-close
            >
              Close
            </button>
          </div>

          <div class="ck-share__preview-wrap">
            <img
              class="ck-share__preview"
              src={@image}
              alt={@image_alt}
              width="1200"
              height="630"
              loading="lazy"
              data-cloak-share-preview
            />
          </div>

          <div class="ck-share__field">
            <label for={"#{@id}-link"} class="ck-share__label">Clean link (no tracking parameters)</label>
            <div class="ck-share__link-row">
              <input
                id={"#{@id}-link"}
                type="text"
                class="ck-share__input"
                value={@url}
                readonly
                data-cloak-share-link
              />
              <button
                type="button"
                class="ck-share__btn"
                data-cloak-share-copy-link
              >
                <span data-cloak-share-copy-link-label>Copy link</span>
              </button>
            </div>
          </div>

          <div class="ck-share__field">
            <label for={"#{@id}-message"} class="ck-share__label">Post text (editable before opening X)</label>
            <textarea
              id={"#{@id}-message"}
              class="ck-share__message"
              rows="3"
              data-cloak-share-message
            >{@message}</textarea>
          </div>

          <div class="ck-share__actions">
            <a
              href={@intent_url}
              target="_blank"
              rel="noopener noreferrer"
              class="ck-share__btn ck-share__btn--primary"
              data-cloak-share-post
            >
              <span>Open X to share</span>
              <span aria-hidden="true">↗</span>
            </a>

            <button
              type="button"
              class="ck-share__btn"
              data-cloak-share-copy-image={@image}
            >
              <span data-cloak-share-copy-image-label>Copy image</span>
            </button>

            <a
              href={@image}
              download="cloak-share-card.png"
              class="ck-share__btn ck-share__btn--quiet"
            >
              Download PNG
            </a>

            <a
              :if={is_binary(@film_url) and @film_url != ""}
              href={@film_url}
              download
              class="ck-share__btn ck-share__btn--quiet"
            >
              {@film_label}
            </a>
          </div>

          <p class="ck-share__status" role="status" aria-live="polite" data-cloak-share-status hidden>
          </p>
        </div>
      </dialog>
    </div>
    """
  end
end
