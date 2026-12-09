defmodule RegentsWeb.PaymentStreamPagesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Regents.PaymentStream
  alias RegentsWeb.Stake.StakeLive
  alias RegentsWeb.StatusPage

  setup do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(RegentsWeb.Endpoint) do
      start_supervised!(RegentsWeb.Endpoint)
    end

    PaymentStream.clear_cache()
    :ok = PaymentStream.attach_telemetry()
    on_exit(fn -> PaymentStream.clear_cache() end)
    :ok
  end

  defp sample_stream do
    tempo_tx = "0x" <> String.duplicate("ab", 32)
    base_tx = "0x" <> String.duplicate("cd", 32)
    now = DateTime.utc_now()

    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 1_000_000},
      %{
        order_id: "ord-1",
        lane: :skills,
        payment_reference: "tempo:mpp:usdc_e:" <> tempo_tx,
        payer_wallet: "0x1234567890abcdef1234567890abcdef12345678",
        transaction_hash: tempo_tx,
        paid_at: now
      }
    )

    :telemetry.execute(
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 100_000},
      %{
        id: "rp-1",
        site: "patchbay",
        kind: :agent_tip,
        network: "eip155:8453",
        asset: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
        payer_address: "0xabcdef1234567890abcdef1234567890abcdef12",
        transaction_hash: base_tx,
        settled_at: DateTime.add(now, -60, :second),
        paid_with: "usdc"
      }
    )

    PaymentStream.snapshot()
  end

  test "StakeLive renders the live x402 & MPP payment stream before the staking header" do
    stream = sample_stream()

    html =
      render_component(&StakeLive.page/1,
        lease: %{},
        staking: nil,
        status: :loading,
        payment_stream: stream,
        payment_stream_filter: "all",
        payment_stream_expanded: false
      )

    assert html =~ "id=\"stake-payment-stream\""
    assert html =~ "Live x402 &amp; MPP payment stream"
    assert html =~ "$1.10"
    assert html =~ "MPP · Tempo"
    assert html =~ "x402 · Base"
    assert html =~ "Techtree"
    assert html =~ "Skill Uplift"
    assert html =~ "Patchbay"
    assert html =~ "Agent tip"
    assert html =~ "0x1234…5678"

    {stream_pos, _} = :binary.match(html, "id=\"stake-payment-stream\"")
    {heading_pos, _} = :binary.match(html, "id=\"staking-page-heading\"")
    assert stream_pos < heading_pos
  end

  test "StatusPage renders the x402 & MPP payment stream section with SSE hook" do
    stream = sample_stream()

    html =
      render_component(&StatusPage.page/1,
        feed: {:error, :unavailable},
        payments: stream
      )

    assert html =~ "id=\"status-payments\""
    assert html =~ "data-payments-stream-url=\"/api/v1/status/payments/stream\""
    assert html =~ "Live x402 &amp; MPP Payment Stream"
    assert html =~ "$1.10"
    assert html =~ "MPP · Tempo"
    assert html =~ "x402 · Base"
    assert html =~ "https://explore.tempo.xyz/tx/"
    assert html =~ "https://basescan.org/tx/"
  end

  test "payments SSE stream route uses :public_sse pipeline (never rejects Accept: text/event-stream with 406)" do
    info =
      Phoenix.Router.route_info(
        RegentsWeb.Router,
        "GET",
        "/api/v1/status/payments/stream",
        "regents.sh"
      )

    assert info.plug == RegentsWeb.PublicPagesController
    assert info.plug_opts == :payments_stream
    assert info.pipe_through == [:public_sse]
  end
end
