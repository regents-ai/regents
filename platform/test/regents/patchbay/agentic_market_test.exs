defmodule Regents.Patchbay.AgenticMarketTest do
  use ExUnit.Case, async: false

  alias Regents.Patchbay.Commerce.AgenticMarket
  alias Regents.Patchbay.Commerce.AgenticMarketStore
  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.TelemetryBoard

  setup do
    AgenticMarketStore.clear()
    on_exit(fn -> AgenticMarketStore.clear() end)
    :ok
  end

  test "normalize_service converts real agentic.market payloads cleanly and skips malformed records" do
    raw = %{
      "id" => "parallel-ai",
      "name" => "Parallel",
      "description" => "Parallel web search and extraction for agents",
      "domain" => "parallel.ai",
      "providerUrl" => "https://parallel.ai",
      "category" => "Data",
      "networks" => ["Base", "solana:5eykt4usfv8p8njdtrepy1vzqkqzkvdp"],
      "integrationType" => "1P",
      "enriched" => true,
      "isNew" => true,
      "priceSummary" => %{
        "minAmount" => "0.01",
        "maxAmount" => "0.3",
        "avgCostPerTransaction" => "0.106667",
        "avgCostBasis" => "exact",
        "currency" => "USDC"
      },
      "tags" => ["Search", "Data"],
      "endpoints" => [
        %{
          "url" => "https://api.parallel.ai/v1/search",
          "method" => "POST",
          "description" => "Search endpoint",
          "pricing" => %{"amount" => "0.01", "currency" => "USDC", "network" => "eip155:8453"},
          "quality" => %{"l30DaysTotalCalls" => "420", "l30DaysUniquePayers" => "19"}
        }
      ]
    }

    assert {:ok, svc} = AgenticMarket.normalize_service(raw, 1)
    assert svc["slug"] == "parallel-ai"
    assert svc["source"] == "agentic.market"
    assert svc["domain"] == "parallel.ai"
    assert svc["category"] == "data"
    assert svc["verified"] == true
    assert svc["is_new"] == true
    assert svc["avg_price"] == "$0.107"
    assert svc["rails"] == ["base:usdc", "solana:usdc"]
    assert svc["probe_url"] == "https://api.parallel.ai/v1/search"
    assert svc["probe_method"] == "POST"
    assert svc["calls_30d"] == 420
    assert svc["payers_30d"] == 19
    assert length(svc["endpoints"]) == 1

    assert :skip = AgenticMarket.normalize_service(%{"name" => "", "domain" => ""}, 2)
    assert :skip = AgenticMarket.normalize_service("bad", 3)
  end

  test "AgenticMarketStore merges with Catalog without duplicating curated domains and detects newly pulled services" do
    {:ok, exa_live} =
      AgenticMarket.normalize_service(
        %{
          "id" => "api-exa-ai",
          "name" => "Exa",
          "description" => "AI-powered web search",
          "domain" => "api.exa.ai",
          "category" => "Search",
          "networks" => ["Base", "Solana"],
          "enriched" => true,
          "isNew" => false,
          "endpoints" => [
            %{
              "url" => "https://api.exa.ai/contents",
              "method" => "POST",
              "description" => "Contents endpoint",
              "pricing" => %{"amount" => "0.001", "network" => "eip155:8453"}
            }
          ]
        },
        1
      )

    {:ok, parallel_live} =
      AgenticMarket.normalize_service(
        %{
          "id" => "parallel-ai",
          "name" => "Parallel",
          "description" => "Parallel research API",
          "domain" => "parallel.ai",
          "category" => "Data",
          "networks" => ["Base"],
          "enriched" => true,
          "isNew" => true,
          "endpoints" => [
            %{
              "url" => "https://api.parallel.ai/v1/search",
              "method" => "POST",
              "description" => "Search",
              "pricing" => %{"amount" => "0.01", "network" => "eip155:8453"}
            }
          ]
        },
        2
      )

    {:ok, snap1} =
      AgenticMarketStore.put_snapshot(%{services: [exa_live, parallel_live], total: 4957})

    assert snap1.total == 4957
    assert snap1.newly_discovered_ids == ["parallel-ai"]

    all = Catalog.all()
    exa_matches = Enum.filter(all, &(String.downcase(&1["name"]) == "exa"))
    assert length(exa_matches) == 1
    assert hd(exa_matches)["source"] == "curated+agentic.market"
    assert "solana:usdc" in hd(exa_matches)["rails"]

    assert Enum.any?(all, &(&1["slug"] == "parallel-ai" and &1["is_new"] == true))
    assert Catalog.summary().agentic_market_total == 4957

    # Second poll pulls a brand-new service (even if upstream isNew=false); store detects it as newly discovered!
    {:ok, tavily_live} =
      AgenticMarket.normalize_service(
        %{
          "id" => "x402-tavily-com",
          "name" => "Tavily",
          "description" => "Real-time search for agents",
          "domain" => "x402.tavily.com",
          "category" => "Search",
          "networks" => ["Base"],
          "enriched" => true,
          "isNew" => false,
          "endpoints" => [
            %{
              "url" => "https://x402.tavily.com/search",
              "method" => "POST",
              "description" => "Search",
              "pricing" => %{"amount" => "0.01", "network" => "eip155:8453"}
            }
          ]
        },
        3
      )

    {:ok, snap2} =
      AgenticMarketStore.put_snapshot(%{
        services: [exa_live, parallel_live, tavily_live],
        total: 4958
      })

    assert snap2.newly_discovered_ids == ["x402-tavily-com"]

    newest = Catalog.filter(%{"sort" => "newest", "source" => "agentic.market"})
    assert Enum.any?(newest, &(&1["slug"] == "x402-tavily-com" and &1["is_new"] == true))

    board = TelemetryBoard.snapshot()
    assert board.kpis.agentic_market_total == 4958
    assert Enum.any?(board.tickers.x402, &(&1.badge == "NEW" and &1.label == "Tavily"))
  end

  test "Catalog.get/1 returns nil for empty/blank/non-binary input and prefers exact domain over registrable-domain fallback" do
    assert Catalog.get("") == nil
    assert Catalog.get("   ") == nil
    assert Catalog.get(nil) == nil
    assert Catalog.get(123) == nil

    {:ok, root_svc} =
      AgenticMarket.normalize_service(
        %{
          "id" => "alpha-qa-root",
          "name" => "Alpha QA Root",
          "description" => "Featured root service",
          "domain" => "alpha-qa.dev",
          "category" => "Data",
          "networks" => ["Base"],
          "enriched" => true,
          "endpoints" => [
            %{
              "url" => "https://alpha-qa.dev/v1/root",
              "method" => "GET",
              "description" => "Root",
              "pricing" => %{"amount" => "0.01", "network" => "eip155:8453"}
            }
          ]
        },
        1
      )

    {:ok, sub_svc} =
      AgenticMarket.normalize_service(
        %{
          "id" => "alpha-qa-api",
          "name" => "Alpha QA API",
          "description" => "Subdomain service with lower featured rank",
          "domain" => "api.alpha-qa.dev",
          "category" => "Data",
          "networks" => ["Base"],
          "enriched" => true,
          "endpoints" => [
            %{
              "url" => "https://api.alpha-qa.dev/v1/query",
              "method" => "POST",
              "description" => "Subdomain query",
              "pricing" => %{"amount" => "0.02", "network" => "eip155:8453"}
            }
          ]
        },
        50
      )

    {:ok, _snap} = AgenticMarketStore.put_snapshot(%{services: [root_svc, sub_svc], total: 2})

    # Exact domain match wins over higher-ranked sibling sharing the same registrable domain
    assert %{"slug" => "alpha-qa-api", "domain" => "api.alpha-qa.dev"} =
             Catalog.get("api.alpha-qa.dev")

    assert %{"slug" => "alpha-qa-api"} = Catalog.get("  API.ALPHA-QA.DEV ")

    assert %{"slug" => "alpha-qa-root", "domain" => "alpha-qa.dev"} =
             Catalog.get("alpha-qa.dev")

    # Unmatched subdomain falls back to the highest-featured registrable-domain match
    assert %{"slug" => "alpha-qa-root"} = Catalog.get("other.alpha-qa.dev")
    assert %{"slug" => "alpha-qa-root"} = Catalog.get("https://other.alpha-qa.dev/v1")

    # Exact slug still resolves directly
    assert %{"slug" => "alpha-qa-api"} = Catalog.get("alpha-qa-api")
  end
end
