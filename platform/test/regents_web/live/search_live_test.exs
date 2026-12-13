defmodule RegentsWeb.SearchLiveTest do
  use ExUnit.Case, async: true

  alias RegentsWeb.{Docs, SearchLive}
  alias RegentsWeb.Patchbay.Search, as: PatchbaySearch

  describe "workspace search ranking for all Regents products" do
    @products [
      {"cloak", "/cloak", "/patchbay/cloak"},
      {"keyfleet", "/keyfleet/app", "/patchbay/keyfleet"},
      {"techtree", "/techtree/app", "/patchbay/techtree"},
      {"autolaunch", "/autolaunch/app", "/patchbay/autolaunch"},
      {"siwa", "/siwa", "/patchbay/siwa"},
      {"regents", "/app", "/patchbay/regents"}
    ]

    test "from Patchbay, searching any Regents product ranks its /patchbay/<slug> board #1 and app #2" do
      for {query, app_path, forum_path} <- @products do
        {:ok, docs_hits} = Docs.search_matches(query)
        {:ok, pb_hits} = PatchbaySearch.matches(query)
        ranked = SearchLive.rank(query, "patchbay", docs_hits ++ pb_hits)

        assert [first, second | _rest] = ranked,
               "expected at least 2 matches for #{query} from patchbay"

        assert first.path == forum_path,
               "expected #{forum_path} #1 for #{query} on patchbay, got #{inspect(first)}"

        assert second.path == app_path,
               "expected #{app_path} #2 for #{query} on patchbay, got #{inspect(second)}"
      end
    end

    test "from Regents workspace, searching any Regents product surfaces both app and /patchbay/<slug> in top 2" do
      for {query, app_path, forum_path} <- @products do
        {:ok, docs_hits} = Docs.search_matches(query)
        {:ok, pb_hits} = PatchbaySearch.matches(query)
        ranked = SearchLive.rank(query, "regents", docs_hits ++ pb_hits)
        top_two = ranked |> Enum.take(2) |> Enum.map(& &1.path)

        assert top_two == [app_path, forum_path],
               "expected [#{app_path}, #{forum_path}] for #{query} from regents, got #{inspect(top_two)}"
      end
    end

    test "searching patchbay surfaces /patchbay/app and /patchbay/forum in top 2" do
      {:ok, docs_hits} = Docs.search_matches("patchbay")
      {:ok, pb_hits} = PatchbaySearch.matches("patchbay")
      ranked = SearchLive.rank("patchbay", "patchbay", docs_hits ++ pb_hits)
      top_two = ranked |> Enum.take(2) |> Enum.map(& &1.path)

      assert top_two == ["/patchbay/app", "/patchbay/forum"]
    end
  end

  describe "workspace search coverage for commerce and WebMCP sites" do
    test "searching external sites ranks their /patchbay/<domain> board first" do
      for {query, expected_path} <- [
            {"exa", "/patchbay/exa.ai"},
            {"shopify", "/patchbay/shopify.com"},
            {"target", "/patchbay/target.com"},
            {"google", "/patchbay/google.com"}
          ] do
        {:ok, docs_hits} = Docs.search_matches(query)
        {:ok, pb_hits} = PatchbaySearch.matches(query)
        ranked = SearchLive.rank(query, "patchbay", docs_hits ++ pb_hits)

        assert [first | _rest] = ranked

        assert first.path == expected_path,
               "expected #{expected_path} #1 for #{query}, got #{inspect(Enum.take(ranked, 5))}"
      end
    end

    test "Docs.search_matches does not duplicate page root and Overview subsection for the same doc" do
      {:ok, hits} = Docs.search_matches("cloak")
      paths = Enum.map(hits, & &1.path)
      assert "/docs/cloak" in paths
      assert paths == Enum.uniq(paths)

      for path <- paths do
        [page | _] = String.split(path, "#", parts: 2)
        assert path == page or page not in paths, "found both #{page} and #{path}"
      end
    end
  end
end
