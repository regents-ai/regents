defmodule Regents.Techtree.Supervisor do
  @moduledoc """
  Techtree's core runtime processes: currently the kept Wallet Bench reading
  (`Regents.Techtree.WalletBench.Reading`), refreshed at most every 30 seconds
  and shared across the Wallet Bench page, Markdown view, JSON feed, and hosted
  MCP tool.
  """

  use Supervisor

  def start_link(_opts), do: Supervisor.start_link(__MODULE__, nil, name: __MODULE__)

  @default_arc_facilitator_url "https://x402.arclight.finance"

  @impl true
  def init(nil) do
    # Keep outage submissions alive after the submitting request exits.
    Regents.Techtree.PostMath.Registry.ensure_table()

    arc_url =
      case Application.get_env(:regents, :techtree_arc_x402_facilitator_url) do
        url when is_binary(url) and url != "" -> url
        _ -> @default_arc_facilitator_url
      end

    children = [
      Regents.Techtree.WalletBench.Reading,
      {Finch,
       name: Regents.Techtree.ArcX402Finch,
       pools: %{default: X402.Facilitator.HTTP.secure_pool_opts()}},
      {X402.Facilitator,
       otp_app: :regents,
       name: Regents.Techtree.ArcX402Facilitator,
       url: arc_url,
       finch: Regents.Techtree.ArcX402Finch,
       max_retries: 0}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
