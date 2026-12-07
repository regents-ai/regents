defmodule Regents.Patchbay.DigestFeedTest do
  use ExUnit.Case, async: false

  import Plug.Conn

  alias Regents.Patchbay.Commerce.{AgenticMarketStore, Reviews402Store}
  alias Regents.Patchbay.DigestFeed
  alias RegentsWeb.Patchbay.CommerceAPIController

  test "the cursor excludes the boundary instant irrespective of offset; limit bounds newer reviews" do
    on_exit(&Reviews402Store.clear/0)
    cutoff = "2026-11-30T00:00:00Z"

    reviews =
      for day <- [2, 1, 0] do
        %{
          "domain" => "review-#{day}.example",
          "created_at" =>
            DateTime.add(~U[2026-11-30 00:00:00Z], day, :day) |> DateTime.to_iso8601()
        }
      end

    {:ok, _} = Reviews402Store.put_snapshot(%{recent: reviews})
    params = %{"focus" => "x402", "limit" => "1", "since" => cutoff}
    feed = DigestFeed.build(params)
    assert [%{"domain" => "review-2.example"}] = feed.x402.recent_reviews
    assert [] == feed.webmcp.tracked_surfaces

    assert [%{"domain" => "review-2.example"}, %{"domain" => "review-1.example"}] =
             DigestFeed.build(%{since: "2026-11-29T19:00:00-05:00"}).x402.recent_reviews

    assert feed.etag == DigestFeed.etag(%{feed | generated_at: "later"})

    {:ok, _} = Reviews402Store.put_snapshot(%{recent: []})
    refute DigestFeed.build(params).etag == feed.etag
  end

  test "a newly synchronized market service is visible before its first probe" do
    on_exit(&AgenticMarketStore.clear/0)

    service = %{
      "slug" => "fresh",
      "name" => "Fresh",
      "domain" => "fresh.example",
      "source" => "agentic.market",
      "external_id" => "fresh",
      "protocols" => ["x402"],
      "endpoints" => []
    }

    synced_at = "2026-12-01T02:00:00Z"
    {:ok, _} = AgenticMarketStore.put_snapshot(%{services: [service], synced_at: synced_at})
    feed = DigestFeed.build(%{focus: "x402", since: "2026-12-01T00:00:00Z"})
    assert [%{"domain" => "fresh.example"}] = feed.x402.top_services
    assert DigestFeed.build(%{focus: "x402", since: synced_at}).x402.top_services == []
  end

  test "returning agents see review and automation commands and unnamed services render safely" do
    on_exit(&Reviews402Store.clear/0)
    {:ok, _} = Reviews402Store.put_snapshot(%{top: [%{"domain" => "rated.example"}]})
    feed = DigestFeed.build(%{focus: "x402"})
    assert "regents call patchbay_list_reviews --scope patchbay -a verdict=use --json" in feed.next_actions
    assert "regents call patchbay_list_automations --scope patchbay --json" in feed.next_actions

    services = [%{"domain" => nil, "name" => "Named API"}, %{}]
    assert DigestFeed.to_markdown(put_in(feed.x402.top_services, services)) =~ "- Named API\n- \n"
  end

  test "conditional reads preserve validators, CORS, and an empty body for weak and list matches" do
    conn = digest(%{}, [])
    [etag] = get_resp_header(conn, "etag")

    for validator <- [etag, "W/" <> etag, ~s("other", W/#{etag}), "*"] do
      response = digest(%{}, [{"if-none-match", validator}])
      assert response.status == 304
      assert response.resp_body == ""
      assert get_resp_header(response, "etag") == [etag]
      assert get_resp_header(response, "access-control-allow-origin") == ["*"]
      assert get_resp_header(response, "cache-control") == ["public, no-cache"]
    end

    markdown = digest(%{}, [{"accept", "text/markdown"}, {"if-none-match", etag}])
    assert markdown.status == 200
    assert String.starts_with?(markdown.resp_body, "# Patchbay Digest")
    assert [md_tag] = get_resp_header(markdown, "etag")
    assert digest(%{"format" => "md"}, [{"if-none-match", md_tag}]).status == 304

    assert digest(%{}, [{"accept", "text/markdown, application/json"}]).resp_body
           |> Jason.decode!()
  end

  defp digest(params, headers) do
    conn = Plug.Test.conn(:get, "/api/v1/patchbay/digest")

    conn =
      Enum.reduce(headers, conn, fn {key, value}, conn -> put_req_header(conn, key, value) end)

    CommerceAPIController.digest(conn, params)
  end
end
