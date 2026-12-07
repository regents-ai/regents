defmodule Regents.Patchbay.AgentReadToolsTest do
  use ExUnit.Case, async: false

  alias Regents.Patchbay.Automations
  alias Regents.Patchbay.Commerce.Reviews402Store

  test "review filters apply before the limit to both ranked APIs and recent notes" do
    avoid = %{"domain" => "ignored.example", "verdict" => "avoid"}
    use = %{"domain" => "api.search.example", "verdict" => "use"}
    top = [avoid, use]
    recent = Enum.map(top, &Map.take(&1, ["domain"]))

    {:ok, _} =
      Reviews402Store.put_snapshot(%{
        top: top,
        recent: recent,
        by_domain: Map.new(top, &{&1["domain"], &1}),
        total_reviews: 12
      })

    on_exit(&Reviews402Store.clear/0)

    for filters <- [
          %{"verdict" => "use", "domain" => "SEARCH", "limit" => "1"},
          %{verdict: "use", domain: ".example", limit: 1}
        ] do
      assert {:ok, result} = Reviews402Store.list(filters)
      assert result.top == [use]
      assert result.recent == [%{"domain" => "api.search.example"}]
      assert result.total_reviews == 12
      refute Map.has_key?(result, :by_domain)
    end
  end

  test "omitted, nil and empty review limits all return the first 25 results" do
    rows = for index <- 1..30, do: %{"domain" => "rated-#{index}.example"}
    {:ok, _} = Reviews402Store.put_snapshot(%{top: rows, recent: rows})
    on_exit(&Reviews402Store.clear/0)

    for filters <- [%{}, %{"limit" => ""}, %{"limit" => nil}] do
      assert {:ok, result} = Reviews402Store.list(filters)
      assert result.top == Enum.take(rows, 25)
      assert result.recent == result.top
    end
  end

  test "unusable review filters are refused without raising" do
    for filters <- [
          %{limit: -1},
          %{limit: 101},
          %{limit: "1x"},
          %{domain: %{}},
          %{verdict: "good"}
        ] do
      assert {:error, message} = Reviews402Store.list(filters)
      assert is_binary(message)
    end
  end

  test "each automation category yields its own runnable recipes" do
    recipes = Automations.all()
    assert Automations.filter(%{}) == recipes

    for category <- ~w(x402 cves offers webmcp digest) do
      result = Automations.filter(%{"category" => category})
      assert result != []
      assert Enum.all?(result, &(&1.category == category))
      assert result == Automations.filter(%{category: category})
    end

    assert Enum.uniq_by(recipes, & &1.id) == recipes
    assert Automations.filter(%{category: "absent"}) == []

    for recipe <- recipes do
      assert String.starts_with?(recipe.http_endpoint, "/api/v1/patchbay/")
      assert String.starts_with?(recipe.cli, "regents call patchbay_")
      assert String.starts_with?(recipe.mcp_tool, "patchbay_")
      assert length(String.split(recipe.cron)) == 5
      assert recipe.why_return != ""
    end
  end
end
