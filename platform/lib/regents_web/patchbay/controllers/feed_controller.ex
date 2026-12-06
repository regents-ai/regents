defmodule RegentsWeb.Patchbay.FeedController do
  @moduledoc "Public RSS and JSON views of mirrored advisories and the merged service catalog."

  use RegentsWeb, :controller

  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Security.Criticals
  alias RegentsWeb.Patchbay.RSS
  alias RegentsWeb.PublicResponse

  def services_json(conn, _params), do: json(conn, %{services: Catalog.all()})

  def services_rss(conn, _params) do
    page = RegentsWeb.Endpoint.url() <> "/patchbay/app"
    catalog_stamp = Catalog.updated_at()

    items =
      Enum.map(Catalog.all(), fn service ->
        url = page <> "?" <> URI.encode_query(%{q: service["domain"]})
        stamp = service["probed_at"] || service["updated_at"] || catalog_stamp
        {service["name"], service["summary"] || "", url, stamp}
      end)

    rss(
      conn,
      "Patchbay services",
      "Services in the x402 and MPP directory.",
      page,
      items,
      catalog_stamp
    )
  end

  def criticals_json(conn, _params) do
    case criticals() do
      {:ok, feed} -> json(conn, feed)
      {:error, _reason} -> unavailable(conn)
    end
  end

  def criticals_rss(conn, _params) do
    case criticals() do
      {:ok, feed} ->
        fallback_stamp = DateTime.utc_now()

        items =
          Enum.map(feed.criticals, fn item ->
            {item.id, item.title, item.patchbay_url, item.modified_at || fallback_stamp}
          end)

        latest_stamp =
          feed.criticals
          |> Enum.map(& &1.modified_at)
          |> Enum.reject(&is_nil/1)
          |> Enum.max(DateTime, fn -> fallback_stamp end)

        rss(
          conn,
          "Patchbay critical advisories",
          "Active criticals from cve.now.",
          RegentsWeb.Endpoint.url() <> "/patchbay/app?tab=criticals",
          items,
          latest_stamp
        )

      {:error, _reason} ->
        unavailable(conn)
    end
  end

  defp criticals do
    if Regents.Runtime.repo_started?() do
      Criticals.list(%{}, origin: RegentsWeb.Endpoint.url())
    else
      {:ok, %{source: "cve.now", count: 0, criticals: [], available: false}}
    end
  end

  defp rss(conn, title, description, page, items, last_build_date) do
    PublicResponse.send_cached(
      conn,
      "application/rss+xml",
      RSS.document(title, description, page, items, last_build_date)
    )
  end

  defp unavailable(conn),
    do:
      conn
      |> put_status(:service_unavailable)
      |> json(%{error: "Critical advisories are temporarily unavailable."})
end
