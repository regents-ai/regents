defmodule RegentsWeb.Autolaunch.ConvertLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [spend_page_read: 1, wallet_auth: 1]

  alias Regents.Autolaunch.Pool
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias RegentsWeb.Autolaunch.Paths

  @shown [filter: [auction: [hidden: false]]]
  @concurrency 4
  @read_timeout Application.compile_env!(:regents, :convert_read_timeout)

  def mount(_params, _session, socket),
    do:
      {:ok,
       socket
       |> assign(RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/convert"))
       |> load(true)}

  def handle_event("reload", _, socket) do
    if spend_page_read(socket) == :ok,
      do: {:noreply, load(socket, false)},
      else: {:noreply, socket}
  end

  def handle_info(:reload_pool, socket), do: {:noreply, load(socket, false)}

  def render(assigns) do
    assigns =
      assign(assigns,
        auth: wallet_auth(assigns),
        chains: [
          {"convert-base",
           if(Regents.Autolaunch.Lab.test_chain?(), do: "Base test network", else: "Base"),
           if(Regents.Autolaunch.Lab.test_chain?(), do: "test", else: "base"), assigns.base,
           assigns.base_names, StocksLab.configured?()},
          {"convert-robinhood",
           if(RobinhoodLab.test_chain?(), do: "Robinhood test network", else: "Robinhood Chain"),
           if(RobinhoodLab.test_chain?(), do: "test", else: "robinhood"), assigns.robinhood,
           assigns.robinhood_names, RobinhoodLab.configured?()}
        ]
      )

    ~H"""
    <article id="autolaunch-convert" class="autolaunch-page">
      <header class="autolaunch-heading">
        <Regent.Structure.section_bar>
          <h1 class="rg-section-bar__label">REGENT Fees</h1>
        </Regent.Structure.section_bar>
        <div>
          <Regent.Primitives.button phx-click="reload" variant="secondary">Refresh</Regent.Primitives.button>
        </div>
      </header>
      <.chain
        :for={{id, title, ac, rows, names, open?} <- @chains}
        id={id}
        title={title}
        address_chain={ac}
        rows={rows}
        pending_names={names}
        open?={open?}
        auth={@auth}
      />
    </article>
    """
  end

  defp chain(assigns) do
    ~H"""
    <section id={@id} class="autolaunch-convert" aria-label={@title}>
      <h2 class="autolaunch-convert__title">{@title}</h2>
      <p :if={!@open?}>Memestock launches are not open on this network yet.</p>
      <%= if @open? && @rows.loading && is_nil(@rows.result) && is_list(@pending_names) && @pending_names != [] do %>
        <p class="autolaunch-convert__muted autolaunch-convert__wallet" role="status">
          Reading converter wallet…
        </p>
        <div :for={name <- @pending_names} class="autolaunch-convert__row" aria-hidden="true">
          <h3 class="autolaunch-convert__name">
            <span class="autolaunch-convert__pending-name">{name}</span>
          </h3>
          <p class="autolaunch-convert__muted">Reading fees…</p>
        </div>
      <% end %>
      <p :if={@open? && (@rows.failed || is_nil(@pending_names)) && is_nil(@rows.result)} role="alert">
        The launches could not be read just now.
      </p>
      <p :if={
        @open? &&
          (@rows.result == [] || (@rows.loading && @pending_names == [] && is_nil(@rows.result)))
      }>
        No Memestock token has graduated yet.
      </p>
      <p :if={converter(@rows.result)} class="autolaunch-convert__muted autolaunch-convert__wallet">
        Converter wallet
        <Regent.Primitives.address
          id={"#{@id}-converter"}
          address={converter(@rows.result)}
          chain={@address_chain}
        />
      </p>
      <p
        :if={is_list(@rows.result) && @rows.result != [] && !converter(@rows.result)}
        class="autolaunch-convert__muted autolaunch-convert__wallet"
      >
        Converter wallet unavailable.
      </p>
      <% all_rows = @rows.result || [] %>
      <% visible_rows = Enum.take(all_rows, 25) %>
      <div :for={row <- visible_rows} id={"#{row.id}-row"} class="autolaunch-convert__row">
        <h3 class="autolaunch-convert__name">
          <.link navigate={row.href}>{row.name} · {row.symbol}</.link>
        </h3>
        <p :if={match?({:ok, _}, row.pool)} class="autolaunch-convert__muted" title={waiting_exact(row.pool)}>
          {waiting(row.pool)}
        </p>
        <p :if={match?({:error, _}, row.pool)} class="autolaunch-convert__muted" role="alert">
          This launch's fees could not be read just now.
        </p>
        <.live_component
          :if={match?({:ok, _}, row.pool)}
          module={RegentsWeb.Autolaunch.ConvertComponent}
          id={row.id}
          title={"REGENT's share of #{row.symbol}"}
          launch={row.launch}
          pool={elem(row.pool, 1)}
          {@auth}
        />
      </div>
      <p :if={length(all_rows) > length(visible_rows)} class="autolaunch-convert__muted">
        Showing top {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(length(visible_rows))} of {RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_int(length(all_rows))} launches by waiting fees.
      </p>
    </section>
    """
  end

  defp load(socket, reset?),
    do: Enum.reduce([:base, :robinhood], socket, &load_chain(&2, &1, reset?))

  defp load_chain(s, chain, reset?) do
    tokens = chain_tokens(chain)

    s
    |> assign(if(chain == :base, do: :base_names, else: :robinhood_names), names(tokens))
    |> assign_async(
      chain,
      fn -> with {:ok, t} <- tokens, do: {:ok, %{chain => chain_rows(chain, t)}} end,
      reset: reset?
    )
  end

  defp names({:ok, tokens}), do: Enum.map(tokens, &"#{&1.name} · #{&1.symbol}")
  defp names({:error, _}), do: nil

  defp chain_tokens(:base) do
    if StocksLab.configured?() do
      with {:ok, tokens} <- Regents.Autolaunch.list_tokens(actor: nil, query: @shown),
           do:
             {:ok,
              Enum.filter(tokens, &match?(%{auction: %{kind: :stocks, state: :graduated}}, &1))}
    else
      {:ok, []}
    end
  end

  defp chain_tokens(:robinhood) do
    if RobinhoodLab.configured?() do
      with {:ok, tokens} <- Regents.Autolaunch.list_listed_tokens(actor: nil, query: @shown),
           do: {:ok, Enum.filter(tokens, &RobinhoodLab.chain?(&1.auction.chain_id))}
    else
      {:ok, []}
    end
  end

  defp chain_rows(chain, tokens) do
    {reader, key_fn} =
      if chain == :base,
        do: {&Pool.read(&1.auction, history?: false), &"convert-base-#{&1.auction.id}"},
        else:
          {&Pool.read_robinhood(&1.auction, history?: false),
           &"convert-robinhood-#{&1.auction.auction_address}"}

    tokens
    |> Task.async_stream(reader,
      max_concurrency: @concurrency,
      timeout: @read_timeout,
      on_timeout: :kill_task
    )
    |> Enum.zip_with(tokens, fn
      {:ok, pool}, t -> build_row(chain, key_fn.(t), t, pool)
      {:exit, :timeout}, t -> build_row(chain, key_fn.(t), t, {:error, :timeout})
    end)
    |> Enum.sort_by(&waiting_amount/1, {:desc, Decimal})
  end

  defp build_row(chain, id, t, pool),
    do: %{
      id: id,
      name: t.name,
      symbol: t.symbol,
      href: Paths.token(t.auction),
      launch: %{chain: chain, auction: t.auction},
      pool: pool
    }

  defp waiting_amount(%{pool: {:ok, p}}), do: Decimal.new(p.fees.regent.accrued)
  defp waiting_amount(_), do: Decimal.new(-1)
  defp waiting({:ok, p}),
    do:
      "#{RegentsWeb.Autolaunch.Components.AutolaunchHelpers.compact_amount(p.fees.regent.accrued)} #{p.currency.symbol} waiting"

  defp waiting_exact({:ok, p}), do: "#{p.fees.regent.accrued} #{p.currency.symbol} waiting"

  defp converter(rows) when is_list(rows) do
    Enum.find_value(rows, fn
      %{pool: {:ok, p}} -> p.fees.regent.converter
      _ -> nil
    end)
  end

  defp converter(_), do: nil
end
