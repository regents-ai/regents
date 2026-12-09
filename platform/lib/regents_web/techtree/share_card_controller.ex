defmodule RegentsWeb.Techtree.ShareCardController do
  @moduledoc """
  Serves Techtree's special social share pages, embeddable video player,
  1200×630 PNG posters, 1080×1350 H.264 MP4 animated cards, and 480×600
  animated GIFs for every successful Techtree output:

  - Public outputs (`/techtree/share/:kind/:id`, where `:kind` is `experiment`,
    `result`, or `train`)
  - Convenience aliases (`/techtree/results/:bundle_digest/share.{mp4,gif}` and
    `/techtree/train/:slug/share.{png,mp4,gif}`)
  - Authenticated owner project downloads (`/techtree/account/projects/:id/share.{png,mp4,gif}`)
  - Opt-in owner-shared signed project links (`/techtree/share/p/:token`)
  """

  use RegentsWeb, :controller

  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Projects
  alias RegentsWeb.{ContentSecurityPolicy, NotFoundError}
  alias RegentsWeb.Techtree.{Outage, ShareCardHTML, ShareMedia}
  alias RegentsWeb.Techtree.ShareCard.Story

  # --- Public share card endpoints -------------------------------------------

  def page(conn, %{"kind" => kind, "id" => id}) do
    story = fetch_public!(kind, id)
    render_share_page(conn, story)
  end

  def player(conn, %{"kind" => kind, "id" => id}) do
    story = fetch_public!(kind, id)
    render_player(conn, story)
  end

  def poster(conn, %{"kind" => kind, "id" => id}) do
    story = fetch_public!(kind, id)
    deliver_poster(conn, story, "public")
  end

  def video(conn, %{"kind" => kind, "id" => id} = params) do
    story = fetch_public!(kind, id)
    deliver_media(conn, story, :mp4, "public", params)
  end

  def gif(conn, %{"kind" => kind, "id" => id} = params) do
    story = fetch_public!(kind, id)
    deliver_media(conn, story, :gif, "public", params)
  end

  # --- Convenience aliases on /results/:digest and /train/:slug --------------

  def result_video(conn, %{"bundle_digest" => digest} = params) do
    story = fetch_public!("result", digest)
    deliver_media(conn, story, :mp4, "public", params)
  end

  def result_gif(conn, %{"bundle_digest" => digest} = params) do
    story = fetch_public!("result", digest)
    deliver_media(conn, story, :gif, "public", params)
  end

  def train_poster(conn, %{"slug" => slug}) do
    story = fetch_public!("train", slug)
    deliver_poster(conn, story, "public")
  end

  def train_video(conn, %{"slug" => slug} = params) do
    story = fetch_public!("train", slug)
    deliver_media(conn, story, :mp4, "public", params)
  end

  def train_gif(conn, %{"slug" => slug} = params) do
    story = fetch_public!("train", slug)
    deliver_media(conn, story, :gif, "public", params)
  end

  # --- Signed opt-in share links for delivered customer projects -------------

  def project_page(conn, %{"token" => token}) do
    story = fetch_project_token!(token)
    render_share_page(conn, story)
  end

  def project_player(conn, %{"token" => token}) do
    story = fetch_project_token!(token)
    render_player(conn, story)
  end

  def project_poster(conn, %{"token" => token}) do
    story = fetch_project_token!(token)
    deliver_poster(conn, story, "public")
  end

  def project_video(conn, %{"token" => token} = params) do
    story = fetch_project_token!(token)
    deliver_media(conn, story, :mp4, "public", params)
  end

  def project_gif(conn, %{"token" => token} = params) do
    story = fetch_project_token!(token)
    deliver_media(conn, story, :gif, "public", params)
  end

  # --- Owner-authenticated media for /techtree/account/projects/:id ----------

  def account_project_poster(conn, %{"id" => id}) do
    story = fetch_owner_project!(conn, id)
    deliver_poster(conn, story, "private")
  end

  def account_project_video(conn, %{"id" => id} = params) do
    story = fetch_owner_project!(conn, id)
    deliver_media(conn, story, :mp4, "private", params)
  end

  def account_project_gif(conn, %{"id" => id} = params) do
    story = fetch_owner_project!(conn, id)
    deliver_media(conn, story, :gif, "private", params)
  end

  # --- Shared rendering & delivery -------------------------------------------

  defp render_share_page(conn, story) do
    share_url = Story.absolute_url(story.share_path)

    conn
    |> put_secure_browser_headers(%{
      "content-security-policy" => ContentSecurityPolicy.reading()
    })
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_layout(false)
    |> put_root_layout(false)
    |> put_view(html: ShareCardHTML)
    |> render(:page,
      story: story,
      share_url: share_url,
      player_url: Story.absolute_url(story.player_path),
      poster_url: Story.absolute_url(story.poster_path),
      video_url: Story.absolute_url(story.video_path),
      x_intent_url: "https://x.com/intent/post?" <> URI.encode_query(%{text: story.post_text})
    )
  end

  defp render_player(conn, story) do
    conn
    |> delete_resp_header("x-frame-options")
    |> put_resp_header("content-security-policy", ContentSecurityPolicy.share_player())
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_layout(false)
    |> put_root_layout(false)
    |> put_view(html: ShareCardHTML)
    |> render(:player, story: story)
  end

  defp deliver_poster(conn, story, reach) do
    case ShareMedia.poster(story) do
      {:ok, png} ->
        conn
        |> put_resp_header("cache-control", "#{reach}, max-age=86400")
        |> put_resp_header("x-content-type-options", "nosniff")
        |> send_download({:binary, png},
          filename: "#{story.filename_base}.png",
          content_type: "image/png",
          disposition: :inline,
          encode: false
        )

      {:error, _reason} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_status(:internal_server_error)
        |> json(%{
          error: "render_failed",
          message: "The share image could not be drawn right now."
        })
    end
  end

  defp deliver_media(conn, story, kind, reach, params) do
    mode = if params["async"] == "1", do: :async, else: :sync
    disposition = if params["download"] == "1", do: :attachment, else: :inline
    {ext, content_type} = media_meta(kind)

    case ShareMedia.fetch(story, kind, mode: mode) do
      {:ok, bytes} ->
        conn
        |> put_resp_header("cache-control", "#{reach}, max-age=86400")
        |> put_resp_header("x-content-type-options", "nosniff")
        |> send_download({:binary, bytes},
          filename: "#{story.filename_base}.#{ext}",
          content_type: content_type,
          disposition: disposition,
          encode: false
        )

      {:waiting, ahead} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("retry-after", "2")
        |> put_status(:accepted)
        |> json(%{ahead: ahead})

      {:error, :busy} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("retry-after", "10")
        |> put_status(:too_many_requests)
        |> json(%{
          error: "render_queue_busy",
          message: "The share media renderer is busy right now. Try again in a few seconds."
        })

      {:error, :render_timeout} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_header("retry-after", "15")
        |> put_status(:service_unavailable)
        |> json(%{
          error: "render_timeout",
          message: "Your animated card is still rendering. Try again in a moment."
        })

      {:error, reason} ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_status(:internal_server_error)
        |> json(%{
          error: to_string(reason),
          message: "Your animated card couldn't be rendered just now. Try again in a moment."
        })
    end
  end

  defp media_meta(:mp4), do: {"mp4", "video/mp4"}
  defp media_meta(:gif), do: {"gif", "image/gif"}

  defp fetch_public!(kind, id) do
    case Story.fetch_public(kind, id) do
      {:ok, story} -> story
      :error -> raise NotFoundError, "no shareable Techtree output exists at that address"
    end
  end

  defp fetch_project_token!(token) do
    case Story.fetch_project_by_token(token) do
      {:ok, story} -> story
      :error -> raise NotFoundError, "that Techtree share link is not available"
    end
  end

  defp fetch_owner_project!(%{assigns: %{current_human_account: nil}}, _id) do
    raise NotFoundError, "no project of yours has that id"
  end

  defp fetch_owner_project!(conn, id) do
    actor = Human.for_account(conn.assigns.current_human_account)

    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %{} = project} <-
           Outage.read(fn -> Projects.get_my_project!(uuid, actor: actor) end),
         {:ok, story} <- Story.from_project(project, owner_media: true) do
      story
    else
      _other -> raise NotFoundError, "no shareable project of yours has that id"
    end
  end
end
