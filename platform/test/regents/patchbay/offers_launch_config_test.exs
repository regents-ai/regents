defmodule Regents.Patchbay.OffersLaunchConfigTest do
  use ExUnit.Case, async: false

  alias Regents.Patchbay.Offers
  alias Regents.Patchbay.Offers.{Publisher, Scanner}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Patchbay.OffersController

  @test_private_key "0x" <> String.duplicate("11", 32)
  @test_head_hash "0x" <> String.duplicate("ab", 32)

  defmodule FakeOffersClient do
    @behaviour Regents.Patchbay.Offers.Client

    @agent __MODULE__.State

    def start_state(head_number) do
      state = %{
        head: %{number: head_number, hash: "0x" <> String.duplicate("ab", 32)},
        ranges: []
      }

      case Agent.start_link(fn -> state end, name: @agent) do
        {:ok, _pid} ->
          :ok

        {:error, {:already_started, _pid}} ->
          Agent.update(@agent, fn _ -> state end)
          :ok
      end
    end

    def log_ranges do
      Agent.get(@agent, fn %{ranges: ranges} -> Enum.reverse(ranges) end)
    end

    @impl true
    def chain_id, do: {:ok, 8453}

    @impl true
    def head, do: {:ok, Agent.get(@agent, & &1.head)}

    @impl true
    def block_hash(_number), do: {:ok, "0x" <> String.duplicate("ab", 32)}

    @impl true
    def logs(_market, _topics, from, to) do
      Agent.update(@agent, fn state -> %{state | ranges: [{from, to} | state.ranges]} end)
      {:ok, []}
    end

    @impl true
    def call(_to, _data), do: {:ok, "0x"}
  end

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    previous = Application.fetch_env(:regents, Offers)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:regents, Offers, value)
        :error -> Application.delete_env(:regents, Offers)
      end
    end)

    :ok
  end

  test "Scanner.pass/3 clamps read_forward to Offers.from_block/0 even when a cursor starts below it" do
    market = "0x" <> Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)
    from_block = 66_139_323
    head_block = 66_139_330

    FakeOffersClient.start_state(head_block)

    put_offers_env(market_address: market, from_block: 0, publisher_private_key: nil)

    _cursor =
      Offers.open_cursor!(
        %{chain_id: 8453, market: market, next_block: 0},
        actor: %{role: :system}
      )

    put_offers_env(market_address: market, from_block: from_block, publisher_private_key: nil)

    assert :ok == Scanner.pass(FakeOffersClient, 8453, market)
    assert FakeOffersClient.log_ranges() == [{from_block, head_block}]

    cursor = Offers.get_cursor!(8453, market)
    assert cursor.next_block == head_block + 1
    assert cursor.head_block == head_block
    assert cursor.head_block_hash == @test_head_hash
  end

  test "OffersController.read_offers/0 reflects Publisher.open?/0 in next_step" do
    market = "0x" <> Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)

    put_offers_env(market_address: market, from_block: 66_139_323, publisher_private_key: nil)
    refute Publisher.open?()

    assert {:ok, closed} = OffersController.read_offers()
    assert closed.next_step == "Paid placements are closed. Try an example in the free sandbox."

    put_offers_env(
      market_address: market,
      from_block: 66_139_323,
      publisher_private_key: @test_private_key
    )

    assert Publisher.open?()

    assert {:ok, open} = OffersController.read_offers()
    assert open.next_step == "Open a slot on the Offers page to buy from your signed-in wallet."
  end

  test "OffersController.markdown_document/0 uses the closed step while no market is configured" do
    put_offers_env(market_address: nil, from_block: 0, publisher_private_key: nil)

    markdown = OffersController.markdown_document()
    assert markdown =~ "Paid placements are closed. Try an example in the free sandbox."
    assert markdown =~ "regents call patchbay_read_offers --scope patchbay"
  end

  defp put_offers_env(overrides) do
    current = Application.get_env(:regents, Offers, [])
    Application.put_env(:regents, Offers, Keyword.merge(current, overrides))
  end
end
