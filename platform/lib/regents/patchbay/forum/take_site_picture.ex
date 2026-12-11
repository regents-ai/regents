defmodule Regents.Patchbay.Forum.TakeSitePicture do
  @moduledoc """
  The `:take_picture` action of `Regents.Patchbay.Forum.Site`: has the screenshot
  machine take a picture of the site's page (`screenshot_source_url`: its
  front page, or the page its catalog entry names), keeps it, and points the
  site's card at it.

  The screenshot machine runs the browser, holds no keys and reaches only
  public sites; Patchbay receives nothing from it but the image.

  A page that answers with an error status has refused the picture, and
  asking again within a minute gets the same answer, so that is the outcome
  and the next try waits a day. The earlier picture is forgotten, so the card
  never shows a page that now fails, except after a 429: that is the site
  asking us to slow down, not a failing page. Any other picture that does not
  come back is an error (`Regents.Patchbay.Forum.PictureNotTaken`), and its job tries
  again with Oban's backoff.
  """

  use Ash.Resource.ManualUpdate

  require Logger

  alias Regents.Patchbay.Forum.PictureNotTaken
  alias Regents.Patchbay.Forum.SiteScreenshot

  @max_bytes 3 * 1024 * 1024

  @impl true
  def update(changeset, _opts, _context) do
    site = changeset.data

    case shoot(site.screenshot_source_url) do
      {:ok, image} -> keep(site, image)
      {:error, {:page_status, 429} = reason} -> slowed(site, reason)
      {:error, :page_failed = reason} -> slowed(site, reason)
      {:error, {:page_status, _status} = reason} -> refused(site, reason)
      {:error, reason} when reason in [:invalid_url, :non_public_address] -> refused(site, reason)
      {:error, reason} -> not_taken(site, reason)
    end
    |> logged()
  end

  @doc """
  A WebP picture of the page at `page_url`, or why none came back: the error
  status the page itself answered with (`{:page_status, 403}`), `:page_failed`
  when the live screenshot machine could not load the page, the machine's
  status, `:not_a_picture`, why the call ended (`:timeout`), or the exception
  Req raised. A listed site's picture is taken with it too
  (`Regents.Patchbay.Forum.Changes.TakeListedSitePicture`).
  """
  @spec shoot(String.t()) :: {:ok, binary()} | {:error, term()}
  def shoot(page_url) do
    with :ok <- validate_public_url(page_url) do
      page_url |> shot_request_options() |> Req.post() |> handle_shot_response()
    end
  end

  defp shot_request_options(page_url) do
    [
      url: Application.fetch_env!(:regents, :shots_url) <> "/shot",
      headers: shots_headers(),
      json: %{url: page_url},
      # Longer than cold Chromium start (~28-33 s) plus the 40 s per-picture
      # watchdog on patchbay-shots so Oban never sends the next site behind a
      # stuck page before the machine finishes or restarts.
      receive_timeout: 90_000,
      retry: false,
      decode_body: false,
      # The machine's private address on Fly is IPv6 only.
      connect_options: [transport_opts: [inet6: true]]
    ]
  end

  defp shots_headers do
    case Application.get_env(:regents, :shots_token) do
      token when is_binary(token) and token != "" -> [{"x-shots-token", token}]
      _ -> []
    end
  end

  defp handle_shot_response(
         {:ok,
          %Req.Response{
            status: 200,
            body: <<"RIFF", _size::binary-size(4), "WEBP", _::binary>> = image
          }}
       )
       when byte_size(image) <= @max_bytes,
       do: {:ok, image}

  defp handle_shot_response({:ok, %Req.Response{status: 200}}), do: {:error, :not_a_picture}

  # The page answered with an error status, so the machine took no picture of it.
  defp handle_shot_response({:ok, %Req.Response{status: 422, body: body}}),
    do: decode_page_status(body)

  # A live screenshot machine reporting that the target page could not be
  # loaded (distinct from a Fly proxy 502 when the machine itself crashed).
  defp handle_shot_response({:ok, %Req.Response{status: 502} = response}) do
    if Req.Response.get_header(response, "x-shots-result") == ["page-failed"],
      do: {:error, :page_failed},
      else: {:error, {:status, 502}}
  end

  defp handle_shot_response({:ok, %Req.Response{status: status}}), do: {:error, {:status, status}}

  # Why the call ended, such as :timeout.
  defp handle_shot_response({:error, %Req.TransportError{reason: reason}}), do: {:error, reason}
  defp handle_shot_response({:error, exception}), do: {:error, exception}

  defp validate_public_url(page_url) do
    with {:ok, uri} <- RegentHttp.Public.uri(page_url),
         {:ok, _ip} <- RegentHttp.Public.resolve_public_ip(uri.host) do
      :ok
    end
  end

  defp decode_page_status(body) do
    case Jason.decode(body) do
      {:ok, %{"page_status" => status}} when is_integer(status) and status in 100..599 ->
        {:error, {:page_status, status}}

      _other ->
        {:error, {:status, 422}}
    end
  end

  # Patchbay's own job: there is no actor for policies to check.
  defp keep(site, image) do
    now = DateTime.utc_now()

    with {:ok, _picture} <-
           SiteScreenshot
           |> Ash.Changeset.for_create(:store, %{site_id: site.id, image: image, captured_at: now})
           |> Ash.create(authorize?: false) do
      site
      |> Ash.Changeset.for_update(:record_screenshot, %{
        screenshot_path: "/site-screenshots/#{site.id}?at=#{DateTime.to_unix(now)}",
        screenshot_captured_at: now
      })
      |> Ash.update(authorize?: false)
    end
  end

  # As in keep/2: Patchbay's own job, with no actor for policies to check.
  # `patchbay_app.forum_site_screenshots` is delete-protected in Postgres, so
  # keep it append/upsert-only and clear the site's active screenshot pointer
  # (`:forget_picture`); `SiteScreenshotController` refuses forgotten pointers.
  defp refused(site, reason) do
    warn(site, reason)

    site
    |> Ash.Changeset.for_update(:forget_picture, %{})
    |> Ash.update(authorize?: false)
  end

  # As in keep/2.
  defp slowed(site, reason) do
    warn(site, reason)

    site
    |> Ash.Changeset.for_update(:picture_failed, %{})
    |> Ash.update(authorize?: false)
  end

  defp not_taken(site, reason) do
    warn(site, reason)
    {:error, PictureNotTaken.exception(reason: reason)}
  end

  # A site that is slow or failing leaves no picture; that is a site's doing,
  # not Patchbay's, so it is a warning that carries why.
  defp warn(site, reason) do
    error = PictureNotTaken.exception(reason: reason)
    Logger.warning("#{site.origin}: " <> Exception.message(error))
  end

  # The trigger leaves logging here, so a failure of Patchbay's own is still an
  # error, named by its kind and the start of its message.
  defp logged({:error, %PictureNotTaken{}} = not_taken), do: not_taken

  defp logged({:error, error} = failed) do
    Logger.error(
      "A site's picture could not be kept: " <> String.slice(Exception.message(error), 0, 600),
      error_type: inspect(error.__struct__)
    )

    failed
  end

  defp logged(updated), do: updated
end
