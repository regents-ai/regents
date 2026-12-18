defmodule RegentsWeb.Autolaunch.FeatureAvailabilityTest do
  use ExUnit.Case, async: false

  alias RegentsWeb.Autolaunch.{OpenApi, ToolManifest}

  test "swap and payment independently follow their feature switches across discovery surfaces" do
    for key <- [:agent_swaps, :agent_payments] do
      previous = Application.fetch_env(:regents, key)

      on_exit(fn ->
        case previous do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    for {swap, payment} <- [{:off, :on}, {:on, :off}] do
      Application.put_env(:regents, :agent_swaps, swap)
      Application.put_env(:regents, :agent_payments, payment)
      offered = MapSet.new(ToolManifest.tools(), & &1["name"])
      catalog = Map.new(ToolManifest.catalog()["tools"], &{&1["name"], &1})
      contract = OpenApi.document()

      for {name, enabled} <- [{"swap", swap}, {"payment", payment}] do
        tool = "autolaunch_#{name}_prepare"
        path = "/api/agent/v1/autolaunch/tokens/{token_id}/#{name}/steps"
        status = if enabled == :on, do: "available", else: "unavailable"

        assert MapSet.member?(offered, tool) == (enabled == :on)
        assert catalog[tool]["availability"] == status
        assert contract["paths"][path]["post"]["x-availability"] == status
        assert catalog[tool]["authentication"] == "siwa_per_request"
        assert catalog[tool]["pairing_required"]
      end
    end
  end
end
