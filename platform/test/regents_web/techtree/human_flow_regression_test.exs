defmodule RegentsWeb.Techtree.HumanFlowRegressionTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext
  alias Regents.Account.Actors.Human
  alias Regents.Techtree.Factory.PilotInvoice
  alias Regents.Techtree.Watchdog
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.AdminPilotsLive
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.WatchdogLive

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  test "WatchdogLive remove_address deletes the route cleanly without WithClauseError" do
    GoldenPathDB.in_rollback(fn ->
      account = GoldenPathDB.seed_human_account()
      actor = %Human{human_account_id: account.id, wallet_addresses: [account.wallet_address]}

      {:ok, host} =
        Watchdog.add_host("watchdog-remove-regression.example", %{ownership_method: :dns_txt},
          actor: actor
        )

      {:ok, route} =
        Watchdog.add_route(host.id, %{url: "https://watchdog-remove-regression.example/health"},
          actor: actor
        )

      socket = %Phoenix.LiveView.Socket{
        endpoint: Endpoint,
        assigns: %{
          __changed__: %{},
          access_context: %AccessContext{principal: {:human, account}, capabilities: MapSet.new()},
          notice: nil,
          field_errors: %{},
          hosts_read: %RegentsWeb.Read{},
          routes_read: %RegentsWeb.Read{},
          leaving: []
        }
      }

      {:noreply, updated} =
        WatchdogLive.handle_event("remove_address", %{"id" => route.id}, socket)

      assert updated.assigns.notice == %{
               message: "Address removed.",
               shown?: true,
               tone: :success
             }

      assert {:error, _} = Watchdog.get_route(route.id, actor: actor)
    end)
  end

  test "Skill Uplift package download routes accept application/gzip and text/html without 406" do
    order_id = Ash.UUID.generate()

    for path <- [
          "/api/v1/techtree/skills/uplift/#{order_id}/package",
          "/api/v1/techtree/skills/uplift/x402/#{order_id}/package"
        ],
        accept <- ["application/gzip", "text/html,application/xhtml+xml,*/*;q=0.8"] do
      conn =
        :get
        |> conn(path)
        |> Map.put(:host, "regents.sh")
        |> put_req_header("accept", accept)
        |> Endpoint.call(Endpoint.init([]))

      refute conn.status == 406,
             "Expected #{path} with Accept: #{accept} not to fail with 406 Not Acceptable"

      assert conn.status == 401
    end
  end

  test "AdminPilotsLive keeps the open order intact when another order broadcasts PubSub updates" do
    open_order = %{id: Ash.UUID.generate(), state: :running}
    other_id = Ash.UUID.generate()

    socket = %Phoenix.LiveView.Socket{
      endpoint: Endpoint,
      assigns: %{
        __changed__: %{},
        live_action: :show,
        order: open_order,
        notice: nil,
        receipt_order_id: nil
      }
    }

    {:noreply, after_update} =
      AdminPilotsLive.handle_info({:pilot_order_updated, other_id}, socket)

    assert after_update.assigns.order == open_order

    {:noreply, after_payment} =
      AdminPilotsLive.handle_info({:pilot_payment_verified, other_id}, socket)

    assert after_payment.assigns.order == open_order
    assert after_payment.assigns.receipt_order_id == other_id
    assert after_payment.assigns.notice == {"info", "Payment received for another pilot."}
  end

  test "PilotInvoice.verify/2 rejects non-Base rails explicitly instead of querying Base RPC" do
    tx = "0x" <> String.duplicate("a", 64)

    assert {:error, tempo_msg} = PilotInvoice.verify(%{rail: "tempo"}, tx)
    assert tempo_msg =~ "Base Mainnet only"
    assert tempo_msg =~ "tempo"

    assert {:error, arc_msg} = PilotInvoice.verify(%{rail: "arc"}, tx)
    assert arc_msg =~ "Base Mainnet only"
    assert arc_msg =~ "arc"
  end
end
