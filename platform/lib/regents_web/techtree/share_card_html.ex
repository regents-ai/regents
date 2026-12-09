defmodule RegentsWeb.Techtree.ShareCardHTML do
  @moduledoc """
  Standalone HTML views for Techtree's special social share links
  (`/techtree/share/:kind/:id` and `/techtree/share/p/:token`) and their
  zero-JS embeddable video player (`/player`).

  The share link emits OpenGraph video tags (`og:type="video.other"`,
  `og:video`, `og:video:secure_url`) and X Player Card tags
  (`twitter:card="player"`, `twitter:player`, `twitter:player:stream`) so
  pasting the link into X, Discord, Telegram, or Slack embeds the animated
  card directly without downloading and re-uploading it, while opening the
  link shows the looping video alongside one-click MP4/GIF downloads and
  a link back to the full verified proof.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Endpoint

  def page(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html
      lang="en"
      data-product="techtree"
      data-brand="techtree"
      data-theme="dark"
      data-techtree-share-page
    >
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <title>{@story.title} · Techtree</title>
        <meta name="description" content={@story.alt} />
        <meta
          name="robots"
          content={if @story.private_link?, do: "noindex, nofollow", else: "index, follow"}
        />
        <link rel="canonical" href={@share_url} />
        <meta property="og:type" content="video.other" />
        <meta property="og:site_name" content="Techtree · Regents Labs" />
        <meta property="og:title" content={"#{@story.title} (#{@story.delta_pill})"} />
        <meta property="og:description" content={@story.alt} />
        <meta property="og:url" content={@share_url} />
        <meta property="og:image" content={@poster_url} />
        <meta property="og:image:type" content="image/png" />
        <meta property="og:image:width" content="1200" />
        <meta property="og:image:height" content="630" />
        <meta property="og:image:alt" content={@story.alt} />
        <meta property="og:video" content={@video_url} />
        <meta property="og:video:secure_url" content={@video_url} />
        <meta property="og:video:type" content="video/mp4" />
        <meta property="og:video:width" content="1080" />
        <meta property="og:video:height" content="1350" />
        <meta name="twitter:card" content="player" />
        <meta name="twitter:site" content="@regents_sh" />
        <meta name="twitter:title" content={"#{@story.title} (#{@story.delta_pill})"} />
        <meta name="twitter:description" content={@story.alt} />
        <meta name="twitter:image" content={@poster_url} />
        <meta name="twitter:image:alt" content={@story.alt} />
        <meta name="twitter:player" content={@player_url} />
        <meta name="twitter:player:width" content="480" />
        <meta name="twitter:player:height" content="600" />
        <meta name="twitter:player:stream" content={@video_url} />
        <meta name="twitter:player:stream:content_type" content="video/mp4" />
        <link rel="icon" type="image/svg+xml" sizes="any" href={~p"/favicon.svg?v=2"} />
        <link rel="stylesheet" href={Endpoint.static_path("/assets/js/app.css")} />
        <script defer type="module" src={Endpoint.static_path("/assets/js/app.js")}>
        </script>
      </head>
      <body class="tt-share-page-body">
        <main id="techtree-share-card-page" class="tt-share-page">
          <header class="tt-share-page__bar">
            <a href={~p"/techtree/results"} class="tt-share-page__brand">
              <span class="tt-share-page__dot" aria-hidden="true"></span>
              <span>Techtree · Regents Labs</span>
            </a>
            <a
              :if={@story.source_path}
              href={@story.source_path}
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">Inspect full evidence</span>
            </a>
          </header>

          <section class="tt-share-page__grid" aria-labelledby="share-card-heading">
            <div class="tt-share-page__media">
              <video
                id="techtree-share-video"
                class="tt-share-page__video"
                autoplay
                loop
                muted
                playsinline
                controls
                preload="auto"
                poster={@story.poster_path}
                width="1080"
                height="1350"
              >
                <source src={@story.video_path} type="video/mp4" />
              </video>
            </div>

            <aside class="tt-share-page__panel">
              <p class="tt-share-page__eyebrow">{@story.eyebrow}</p>
              <h1 id="share-card-heading" class="tt-share-page__title">{@story.title}</h1>
              <p class="tt-share-page__sub">{@story.subtitle}</p>

              <dl class="tt-share-page__kpis">
                <div>
                  <dt>{elem(@story.kpi_top, 0)}</dt>
                  <dd class="tt-share-page__kpi-accent">{elem(@story.kpi_top, 1)}</dd>
                </div>
                <div>
                  <dt>{elem(@story.kpi_bottom, 0)}</dt>
                  <dd>{elem(@story.kpi_bottom, 1)}</dd>
                </div>
              </dl>

              <div class="tt-share-page__link-box">
                <label for="share-permalink-field" class="tt-share-page__label">
                  Social share link (embeds animated card automatically)
                </label>
                <div class="tt-share-page__link-row">
                  <input
                    id="share-permalink-field"
                    type="text"
                    class="tt-share-page__input"
                    value={@share_url}
                    readonly
                  />
                  <Regent.Primitives.copy_button
                    id="copy-share-permalink"
                    text={@share_url}
                    variant="secondary"
                  >
                    Copy link
                  </Regent.Primitives.copy_button>
                </div>
              </div>

              <div class="tt-share-page__actions">
                <a
                  id="share-page-open-x"
                  href={@x_intent_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="rg-button rg-button--primary"
                >
                  <span class="rg-button__label">Post on X</span>
                </a>
                <a
                  id="share-page-download-mp4"
                  href={"#{@story.video_path}?download=1"}
                  download={"#{@story.filename_base}.mp4"}
                  class="rg-button rg-button--secondary rg-button--no-arrow"
                >
                  <span class="rg-button__label">Download MP4</span>
                </a>
                <a
                  id="share-page-download-gif"
                  href={"#{@story.gif_path}?download=1"}
                  download={"#{@story.filename_base}.gif"}
                  class="rg-button rg-button--secondary rg-button--no-arrow"
                >
                  <span class="rg-button__label">Download GIF</span>
                </a>
              </div>

              <p class="tt-share-page__hint">
                Paste the share link on X, Discord, Telegram, or Slack to embed the animated video
                directly, or download the 1080×1350 MP4 / looping GIF above.
              </p>
            </aside>
          </section>
        </main>
      </body>
    </html>
    """
  end

  def player(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>{@story.title} · Techtree</title>
        <meta name="robots" content="noindex, nofollow" />
        <style>
          html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #0C1410; overflow: hidden; }
          video { display: block; width: 100%; height: 100%; object-fit: contain; background: #0C1410; }
        </style>
      </head>
      <body>
        <video
          autoplay
          loop
          muted
          playsinline
          controls
          preload="auto"
          poster={@story.poster_path}
        >
          <source src={@story.video_path} type="video/mp4" />
        </video>
      </body>
    </html>
    """
  end
end
