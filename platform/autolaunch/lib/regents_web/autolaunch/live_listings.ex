defmodule RegentsWeb.Autolaunch.LiveListings do
  @moduledoc false
  use Phoenix.Component

  import Phoenix.LiveView,
    only: [assign_async: 3, attach_hook: 4, connected?: 1, push_patch: 2, start_async: 3]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.MarketCard
  alias RegentsWeb.Autolaunch.{HomeMarket, PublicDocuments, UsdValue}

  @page_size 25

  def mount_list(socket, path, session, extra \\ []) do
    {:ok,
     socket
     |> assign(PublicDocuments.page(path))
     |> assign([client_tag: Map.fetch!(session, "client_tag")] ++ extra)
     |> paged()}
  end

  def admit(socket) do
    if connected?(socket),
      do: Limits.spend(:autolaunch_list_reads, socket.assigns.client_tag),
      else: :ok
  end

  def spend(socket, reads) do
    case admit(socket) do
      :ok ->
        {:ok, Enum.reduce(reads, socket, fn {k, r}, s -> start_read(s, k, r) end)}

      :limited ->
        {:limited, Enum.reduce(reads, socket, fn {k, _}, s -> refused(s, k) end)}
    end
  end

  def read(options, cursor) do
    with {:ok, page} <- HomeMarket.read(options, cursor),
         {:ok, creators} <- Regents.Autolaunch.HomeMarket.creators(page.records),
         do: {:ok, Map.put(page, :creators, creators)}
  end

  def initial_read(read) do
    task = Task.Supervisor.async_nolink(Regents.Autolaunch.TaskSupervisor, read)

    case Task.yield(task, :infinity) do
      {:ok, result} -> result
      {:exit, reason} -> {:error, reason}
    end
  end

  def assign_initial(socket, key, read) do
    result =
      case initial_read(read) do
        {:ok, %{^key => value}} -> AsyncResult.ok(value)
        {:error, reason} -> AsyncResult.failed(AsyncResult.loading(), {:error, reason})
      end

    assign(socket, key, result)
  end

  def paged(socket) do
    socket
    |> assign(
      options: nil,
      records: [],
      creators: %{},
      loading: true,
      failed: false,
      append: false,
      next_cursor: nil,
      has_more: false,
      visible_limit: @page_size
    )
    |> attach_hook(:listings, :handle_async, &answered/3)
  end

  def filtered(socket, options, reads \\ [])
  def filtered(%{assigns: %{options: options}} = socket, options, _reads), do: socket

  def filtered(%{assigns: %{options: nil}} = socket, options, reads) do
    socket = assign(socket, :options, options)
    reads = [{:rates, fn -> {:ok, UsdValue.rates()} end} | reads]

    case spend(socket, reads) do
      {:ok, socket} -> put_page(socket, initial_read(fn -> read(options, nil) end))
      {:limited, socket} -> assign(socket, loading: false, failed: true)
    end
  end

  def filtered(socket, options, _reads), do: socket |> assign(:options, options) |> load(false)

  def load(socket, append?) do
    %{options: options, next_cursor: next_cursor} = socket.assigns
    cursor = if append?, do: next_cursor

    socket =
      if append?,
        do: socket,
        else:
          assign(socket,
            records: [],
            has_more: false,
            next_cursor: nil,
            visible_limit: @page_size
          )

    socket = assign(socket, :append, append?)

    case admit(socket) do
      :ok ->
        socket
        |> assign(loading: true, failed: false)
        |> start_async(:listings, fn -> read(options, cursor) end)

      :limited ->
        assign(socket, loading: false, failed: true)
    end
  end

  def filtered?(o), do: o.q != "" or o.chain != "all" or o.x or o.ens or o.github

  def handle_list_event("filter", params, socket, path, keys) do
    changes =
      params
      |> Map.take(keys)
      |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)

    {:noreply, push_patch(socket, to: HomeMarket.path(socket.assigns.options, changes, path))}
  end

  def handle_list_event("load-more", _, %{assigns: %{loading: false, has_more: true}} = s, _, _),
    do: {:noreply, load(s, true)}

  def handle_list_event("show_more_records", _, socket, _, _) do
    limit = Map.get(socket.assigns, :visible_limit, @page_size)
    {:noreply, assign(socket, :visible_limit, limit + @page_size)}
  end

  def handle_list_event("retry", _, %{assigns: %{failed: true, loading: false}} = s, _, _),
    do: {:noreply, load(s, s.assigns.append)}

  def handle_list_event(_, _, socket, _, _), do: {:noreply, socket}

  def subscribe(socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Regents.PubSub, "autolaunch:listings")
    socket
  end

  def taken(socket), do: assign(socket, :listings_reread_timer, nil)

  def schedule(socket) do
    if socket.assigns[:listings_reread_timer] do
      socket
    else
      assign(socket, :listings_reread_timer, Process.send_after(self(), :reread_listings, 500))
    end
  end

  def reread(%{assigns: %{options: nil}} = socket), do: socket

  def reread(%{assigns: %{options: options, records: records}} = socket) do
    count = max(length(records), 24)

    start_async(socket, :listings, fn ->
      with {:ok, page} <- HomeMarket.reread(options, count),
           {:ok, creators} <- Regents.Autolaunch.HomeMarket.creators(page.records),
           do: {:ok, Map.put(page, :creators, creators)}
    end)
  end

  attr :kind, :string, required: true
  attr :title, :string, required: true
  attr :s, :map, required: true
  attr :clear_patch, :string, required: true
  slot :top
  slot :header_action
  slot :unfiltered_empty, required: true

  def list_page(assigns) do
    ~H"""
    <div class="autolaunch-page market-list-page" id={"#{@kind}-list"}>
      {render_slot(@top)}
      <header class="market-list__header">
        <h1 id={"#{@kind}-list-title"}>{@title}</h1>
        {render_slot(@header_action)}
      </header>
      <MarketCard.list_tools kind={@kind} options={@s.options} />
      <section
        id={"#{@kind}-market"}
        class="market-list"
        aria-labelledby={"#{@kind}-list-title"}
        aria-busy={to_string(@s.loading)}
      >
        <p :if={@s.loading} class="visually-hidden" role="status">Loading {@kind}</p>
        <MarketCard.market_list
          :if={@s.records != [] or @s.loading}
          kind={@kind}
          directory_options={@s.options}
          creators={@s.creators}
          records={@s.records}
          rates={@s.rates}
          loading={@s.loading}
          limit={Map.get(@s, :visible_limit, 25)}
          more_event="show_more_records"
        />
        <.list_feedback
          noun={@kind}
          failed={@s.failed}
          append={@s[:append] || false}
          loading={@s.loading}
          has_more={@s.has_more}
          empty={!@s.loading && !@s.failed && @s.records == []}
        >
          <:empty_state>
            <%= if filtered?(@s.options) do %>
              <h2>No matching {@kind}</h2>
              <p>Try a different search, or clear your filters.</p>
              <.link patch={@clear_patch} class="rg-button rg-button--secondary">Clear filters</.link>
            <% else %>
              {render_slot(@unfiltered_empty)}
            <% end %>
          </:empty_state>
        </.list_feedback>
      </section>
    </div>
    """
  end

  attr :noun, :string, required: true
  attr :failed, :boolean, required: true
  attr :append, :boolean, required: true
  attr :loading, :boolean, required: true
  attr :has_more, :boolean, required: true
  attr :empty, :boolean, required: true
  attr :error_class, :string, default: nil
  attr :empty_class, :string, default: "market-list__empty"
  attr :more_class, :string, default: "market-list__more"
  attr :retry_label, :string, default: "Retry"
  attr :empty_error, :string, default: nil
  slot :empty_state, required: true

  def list_feedback(assigns) do
    ~H"""
    <Regent.Primitives.notice :if={@failed} tone="error" class={@error_class}>
      <p>
        {if @append,
          do: "More #{@noun} could not be loaded. The ones shown are still here.",
          else: @empty_error || "#{String.capitalize(@noun)} are unavailable right now."}
      </p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">{@retry_label}</Regent.Primitives.button>
    </Regent.Primitives.notice>
    <div :if={@empty} class={@empty_class} role="status">{render_slot(@empty_state)}</div>
    <div :if={@has_more && !@failed} class={@more_class}>
      <Regent.Primitives.button phx-click="load-more" disabled={@loading} variant="secondary">
        {if @loading, do: "Loading…", else: "Load more"}
      </Regent.Primitives.button>
    </div>
    """
  end

  defp start_read(socket, key, read),
    do:
      assign_async(socket, key, fn -> with {:ok, value} <- read.(), do: {:ok, %{key => value}} end)

  defp refused(socket, key),
    do: assign(socket, key, AsyncResult.failed(AsyncResult.loading(), {:error, :limited}))

  defp answered(:listings, _, %{assigns: %{loading: false}} = socket), do: {:halt, socket}
  defp answered(:listings, {:ok, result}, socket), do: {:halt, put_page(socket, result)}

  defp answered(:listings, _, socket),
    do: {:halt, assign(socket, loading: false, failed: true)}

  defp answered(_, _, socket), do: {:cont, socket}

  defp put_page(socket, {:ok, page}) do
    %{append: append, records: records, creators: creators} = socket.assigns
    merged = if append, do: Enum.uniq_by(records ++ page.records, & &1.id), else: page.records
    limit = Map.get(socket.assigns, :visible_limit, @page_size)

    assign(socket,
      records: merged,
      creators: if(append, do: Map.merge(creators, page.creators), else: page.creators),
      next_cursor: page.next_cursor,
      has_more: page.has_more,
      visible_limit: if(append, do: max(limit, length(merged)), else: @page_size),
      loading: false,
      failed: false
    )
  end

  defp put_page(socket, _), do: assign(socket, loading: false, failed: true)
end
