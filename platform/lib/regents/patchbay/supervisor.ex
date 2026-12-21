defmodule Regents.Patchbay.Supervisor do
  @moduledoc """
  Patchbay's domain supervision subtree: payments supervisor, Wallet Bench caches
  and board, hidden sites reading, site scan and commerce task supervisors, Assist
  Finch pool, ETS-backed probe/commerce/CVE caches, and lazy WebMCP catalog sync
  (disabled in read-only mode).

  `Regents.Patchbay.Commerce.Tasks` starts ahead of the cache stores and
  `Forum.CatalogSync` so supervisor shutdown stops task producers first and drains
  in-flight background tasks cleanly before `Regents.Repo` stops.
  """
  use Supervisor

  alias Regents.Patchbay.{Assist, Forum, OperatorWallet, WalletBench}

  def start_link(opts \\ []), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    :ok = OperatorWallet.attach()
    serving? = Keyword.get(opts, :serving?, false)
    db_enabled? = Application.get_env(:regents, :database_startup_enabled, false)

    children =
      [
        RegentPayments.Supervisor,
        WalletBench.RunRecords,
        WalletBench.Board.builds(),
        {Task.Supervisor, name: Forum.SiteScan.tasks()},
        {Finch, name: Assist.Target.finch()},
        {Task.Supervisor, name: Regents.Patchbay.Commerce.Tasks},
        {Regents.Patchbay.Probes.CatalogStore, serving?: serving?},
        {Regents.Patchbay.Commerce.AgenticMarketStore, serving?: serving?},
        {Regents.Patchbay.Commerce.Reviews402Store, serving?: serving?},
        {Regents.Patchbay.Security.CveIndex, serving?: serving?, db_enabled?: db_enabled?},
        if(serving? and db_enabled?, do: WalletBench.Board),
        if(serving? and db_enabled?, do: Forum.HiddenSites),
        site_loader(serving?, db_enabled?)
      ]
      |> Enum.reject(&is_nil/1)

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp site_loader(true, true) do
    if not Regents.read_only?() and Application.get_env(:regents, :folded_crons_enabled, true),
      do: Forum.CatalogSync
  end

  defp site_loader(_serving?, _db?), do: nil
end
