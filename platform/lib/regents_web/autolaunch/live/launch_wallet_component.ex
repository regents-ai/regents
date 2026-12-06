defmodule RegentsWeb.Autolaunch.LaunchWalletComponent do
  @moduledoc false

  use RegentsWeb, :live_component

  alias Regents.Autolaunch.{Lab, LaunchActions, LaunchDraft}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.StocksLaunchActions, as: RobinhoodLaunchActions
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions
  alias RegentsWeb.Autolaunch.Components.StockIdentity
  alias RegentsWeb.Autolaunch.{LaunchSteps, OnchainSteps, Paths, TokenDisplay}
  alias RegentsWeb.Live.Session

  @shared_copy %{
    authentication_required: "Sign in to launch from your wallet.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    sign_in_unread: "That did not go through. Try again in a moment.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    launches_paused: "New launches are paused right now.",
    launch_draft_not_found: "This draft is no longer available.",
    launch_draft_unavailable: "This draft could not be read just now."
  }

  @copy %{
    revstake: %{
      chain_unavailable: "Base could not be read just now. Try again in a moment.",
      launch_preparation_unavailable: "Launching from your wallet is not open yet.",
      launch_snapshot_incomplete: "Base gave an incomplete answer. Try again in a moment.",
      launch_treasury_refused:
        "This address cannot be used as a launch treasury. Choose a different one on this draft and try again.",
      strategy_not_bound:
        "This launch factory and its strategy do not match. Nothing was prepared.",
      launch_metadata_incomplete:
        "This draft is missing something the launch needs. Open it and save every field again.",
      agent_treasury_unconfirmed:
        "Your agent chose this treasury. Confirm it beside the launch, then review again.",
      launch_treasury_invalid:
        "This draft's treasury is not a usable address. Copy it from your wallet again and save the draft.",
      treasury_not_verified: "This Safe is not currently verified as a 2-of-3 treasury.",
      treasury_report_missing: "Verify the deployed treasury address before review.",
      treasury_security_changed: "The treasury configuration changed. Verify it again.",
      treasury_source_reorged:
        "The treasury proof block is no longer canonical. Verify it again.",
      treasury_configuration_drift:
        "These transactions were sent before the Safe's current setup. Send new ones from the Safe as it is now, then verify again.",
      treasury_evidence_invalid:
        "These transactions are not the Safe's own. Check each one, then verify again.",
      treasury_observation_recorded: "Treasury observation recorded from canonical Base reads."
    },
    base_stocks: %{
      chain_unavailable: "Base could not be read just now. Try again in a moment.",
      stocks_unavailable: "Stock launches are not open on this site.",
      stock_not_admitted: "This stock token is not admitted for launches right now.",
      launch_metadata_incomplete: "This draft is missing something the launch needs.",
      stock_invalid: "Choose a stock token on the draft.",
      unsupported_stock: "Choose a stock token on the draft."
    },
    robinhood_stocks: %{
      chain_unavailable: "Robinhood could not be read just now. Try again in a moment.",
      invalid_chain_response: "Robinhood gave an incomplete answer. Try again in a moment.",
      robinhood_unavailable: "Robinhood launches are not open on this site.",
      stock_not_admitted: "This stock is not open for launches right now. Choose another.",
      stock_invalid: "Choose a stock for this launch.",
      launch_metadata_incomplete: "This draft is missing something the launch needs."
    }
  }

  @generic "That did not go through. Try again in a moment."
  @lifecycles %{
    "active" => "Active",
    "graduated" => "Graduated",
    "failed" => "Minimum raise not reached",
    "none" => "Not started"
  }

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> LaunchSteps.init()
     |> assign(
       kind: :revstake,
       authenticated: true,
       launches_paused?: false,
       launches: [],
       listed_for: nil,
       local_lab?: false,
       treasury_report: nil
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket),
    do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(%{refresh_review: review_id}, socket),
    do: {:ok, LaunchSteps.refreshed(socket, review_id, current(socket), &prepare(socket, &1))}

  def update(assigns, socket) do
    kind = Map.get(assigns, :kind, socket.assigns.kind)

    local_lab? =
      if kind == :robinhood_stocks, do: RobinhoodLab.test_chain?(), else: Lab.test_chain?()

    report = if kind == :revstake, do: current_report(assigns.draft), else: nil

    socket =
      socket
      |> assign(assigns)
      |> assign(kind: kind, local_lab?: local_lab?, treasury_report: report)
      |> OnchainSteps.adopt()
      |> LaunchSteps.followed()
      |> LaunchSteps.relisted(socket.assigns.listings)
      |> maybe_listed()

    {:ok, socket}
  end

  defp take_account(socket, account),
    do:
      OnchainSteps.take_account(
        socket,
        account,
        &(&1 |> LaunchSteps.followed() |> maybe_listed())
      )

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :chain, explorer_chain(assigns.kind, assigns.local_lab?))

    ~H"""
    <section
      id={@id}
      class="launch-wallet create-page__review rg-panel rg-panel--surface"
      phx-hook="OnchainSteps"
      hidden={!@review}
    >
      <.portal id={"#{@id}-side"} target={@side} class="launch-wallet">
        <LaunchSteps.launched_panel
          id={"#{@id}-launched"}
          launched={@launched}
          chain={@chain}
          target={@myself}
        />
        <p class="launch-wallet-notice" role="status" hidden={!@notice}>{@notice}</p>

        <section
          :if={@kind == :revstake && !@local_lab?}
          id={"#{@id}-treasury"}
          class="treasury-verification"
          aria-label="Treasury verification"
        >
          <h4>Verify immutable treasury</h4>
          <p :if={LaunchDraft.treasury_address?(@draft.treasury)}>
            <Regent.Primitives.address
              id={"#{@id}-treasury-address"}
              address={@draft.treasury}
              chain={LaunchSteps.address_chain(@chain)}
            />
          </p>
          <p :if={verified?(@treasury_report)} data-treasury-verification-state="verified">
            Verified 2-of-3 Safe at canonical Base block {@treasury_report.source_block_number}.
          </p>
          <p :if={!verified?(@treasury_report)} data-treasury-verification-state="unverified">
            Unverified. No launch can be prepared on the official Safe path.
          </p>
          <form class="rg-field" phx-submit="verify_treasury" phx-target={@myself}>
            <label>USDC receipt transaction <input name="usdc" autocomplete="off" /></label>
            <label>REGENT receipt transaction <input name="regent" autocomplete="off" /></label>
            <label>Outbound Safe execution transaction <input name="outbound" autocomplete="off" /></label>
            <Regent.Primitives.button type="submit">Verify deployed address on Base</Regent.Primitives.button>
          </form>
        </section>

        <p :if={@kind == :revstake && !@authenticated} class="launch-wallet-empty">
          <Regent.Primitives.button type="button" data-account-target="sign-in">Sign in to launch</Regent.Primitives.button>
        </p>

        <LaunchSteps.review_button
          id={@id}
          hidden={(@kind == :revstake && !@authenticated) || !!@launched}
          review={@review}
          presses={@presses}
          signer={@signer}
          mismatch={@mismatch}
          disabled={@kind != :robinhood_stocks && @launches_paused?}
          target={@myself}
        />

        <section
          :if={@kind == :robinhood_stocks && @launches != []}
          class="launch-wallet-settled"
          aria-label="Your launches"
        >
          <h4>Your Robinhood launches</h4>
          <ul role="list">
            <li :for={launch <- @launches}>
              Launch #{launch["launch_id"]} · {lifecycle(launch["lifecycle"])} ·
              <.link :if={launch["page"]} navigate={launch["page"]}>Auction</.link>
              <span :if={!launch["page"]}>Auction</span>
              <Regent.Primitives.address
                id={"#{@id}-launch-#{launch["launch_id"]}"}
                address={launch["auction"]}
                chain={LaunchSteps.address_chain(@chain)}
              />
            </li>
          </ul>
        </section>
      </.portal>

      <LaunchSteps.review_panel
        id={@id}
        review={@review}
        prepared={@prepared}
        presses={@presses}
        chain={@chain}
        network={
          if(@kind == :robinhood_stocks && @review,
            do: "#{@review.chain.name} · chain #{@review.chain.chain_id}"
          )
        }
        mismatch={@mismatch}
        press_note={@press_note}
        target={@myself}
      >
        <:rows>
          <.kind_rows kind={@kind} id={@id} prepared={@prepared} chain={@chain} />
        </:rows>
        <dl :if={@kind == :revstake} class="launch-wallet-terms">
          <div>
            <dt>Supply</dt><dd>{allocation_display(@prepared.facts["terms"])}</dd>
          </div>
          <div>
            <dt>Pool fee</dt><dd>{pool_fee(@prepared.facts["terms"])}</dd>
          </div>
          <div>
            <dt>Network fee</dt><dd>Shown in your wallet before confirmation.</dd>
          </div>
        </dl>

        <Regent.Primitives.disclosure
          :if={@kind == :robinhood_stocks}
          id={"#{@id}-terms"}
          summary="Fixed terms"
          class="launch-wallet-details"
        >
          <dl>
            <div :for={[label, value] <- @prepared.facts["terms"]}>
              <dt>{label}</dt><dd>{value}</dd>
            </div>
          </dl>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id={"#{@id}-exact-values"}
          summary="Exact values"
          class="launch-wallet-details"
        >
          <p :if={@kind == :revstake}>
            Every launch uses these same terms. Bidding, claiming, and pool opening follow fixed block delays.
          </p>
          <dl>
            <div :for={{label, value} <- exact_values(@kind, @prepared.facts, @review)}>
              <dt>{label}</dt><dd class="launch-wallet-mono">{value}</dd>
            </div>
          </dl>
        </Regent.Primitives.disclosure>
      </LaunchSteps.review_panel>
    </section>
    """
  end

  defp kind_rows(%{kind: :revstake} = assigns) do
    ~H"""
    <div>
      <dt>Minimum REGENT raised</dt><dd>{@prepared.facts["required_regent_raised"]} REGENT</dd>
    </div>
    <div>
      <dt>Launch fee</dt><dd>None</dd>
    </div>
    <div>
      <dt>Treasury</dt>
      <dd>
        <Regent.Primitives.address
          id={"#{@id}-review-treasury"}
          address={@prepared.facts["treasury"]}
          variant="full"
          chain={LaunchSteps.address_chain(@chain)}
        />
      </dd>
    </div>
    <div>
      <dt>Treasury custody</dt><dd>{custody_label(@prepared.facts["treasury_path"])}</dd>
    </div>
    """
  end

  defp kind_rows(%{kind: :base_stocks} = assigns) do
    ~H"""
    <div>
      <dt>Auction currency</dt>
      <dd>
        {@prepared.facts["stock_symbol"]} · {StockIdentity.words(:base)}
        <Regent.Primitives.address
          id={"#{@id}-stock"}
          address={@prepared.facts["stock"]}
          variant="full"
          chain={LaunchSteps.address_chain(@chain)}
        />
      </dd>
    </div>
    <div>
      <dt>Minimum raise</dt>
      <dd>
        {TokenDisplay.short(@prepared.facts["minimum_raise_units"])} {@prepared.facts["stock_symbol"]}. If bids fall short, each bidder takes back their whole bid.
      </dd>
    </div>
    <div>
      <dt>Bidding opens</dt>
      <dd>
        {StocksLaunchActions.schedule_copy(:base, StocksLaunchActions.schedule(:base).opens)} after the launch is created
      </dd>
    </div>
    <div>
      <dt>Auction length</dt>
      <dd>{StocksLaunchActions.schedule_copy(:base, StocksLaunchActions.schedule(:base).length)}</dd>
    </div>
    <div>
      <dt>Starting price</dt>
      <dd>
        {TokenDisplay.short(@prepared.facts["floor_price_executable"])} {@prepared.facts[
          "stock_symbol"
        ]} per token, the lowest the auction accepts
      </dd>
    </div>
    <div>
      <dt>Launch fee</dt><dd>None</dd>
    </div>
    """
  end

  defp kind_rows(%{kind: :robinhood_stocks} = assigns) do
    ~H"""
    <div>
      <dt>Auction currency</dt>
      <dd>
        {@prepared.facts["stock_symbol"]} · {StockIdentity.words(:robinhood)}
        <Regent.Primitives.address
          id={"#{@id}-stock"}
          address={@prepared.facts["stock"]}
          variant="full"
          chain={LaunchSteps.address_chain(@chain)}
        />
      </dd>
    </div>
    <div :for={[label, value] <- @prepared.review}>
      <dt>{label}</dt><dd>{value}</dd>
    </div>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> LaunchSteps.activated(params) |> maybe_listed()}

  def handle_event("review_launch", _params, socket),
    do: {:noreply, LaunchSteps.review(socket, &prepare(socket, &1))}

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket) do
    {flow, network} =
      case socket.assigns.kind do
        :revstake ->
          {:launch, Lab.network_name(Lab.chain_id())}

        :base_stocks ->
          {:stocks_launch, Lab.network_name(Lab.chain_id())}

        :robinhood_stocks ->
          {:robinhood_launch, RobinhoodLab.network_name(RobinhoodLab.chain_id())}
      end

    {:noreply, OnchainSteps.failed(socket, params, flow, network)}
  end

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("cancel_review", _params, socket),
    do: {:noreply, LaunchSteps.withdrawn(socket)}

  def handle_event("clear_launch", _params, socket),
    do: {:noreply, socket |> assign(launched: nil) |> LaunchSteps.withdrawn()}

  def handle_event(
        "verify_treasury",
        hashes,
        %{assigns: %{kind: :revstake, local_lab?: false}} = socket
      ),
      do: {:noreply, verify_treasury(hashes, socket)}

  def handle_event("verify_treasury", _hashes, socket), do: {:noreply, socket}

  @impl true
  def handle_async({:onchain_step, hash}, result, socket) do
    on_confirmed =
      case socket.assigns.kind do
        :revstake ->
          &LaunchSteps.launched(&1, &2, :revstake, LaunchSteps.base_page(:launch))

        :base_stocks ->
          &LaunchSteps.launched(&1, &2, :memestock, LaunchSteps.base_page(:stocks_launch))

        :robinhood_stocks ->
          &LaunchSteps.launched(&1, &2, :memestock, fn p, h -> rh_launch_page(p, h) end)
      end

    {:noreply,
     OnchainSteps.checked(
       socket,
       hash,
       result,
       on_confirmed,
       &LaunchSteps.reverted(&1, &2, current(socket), fn signer -> prepare(socket, signer) end)
     )}
  end

  def handle_async({:launch_page, hash}, answer, socket) do
    socket = LaunchSteps.found(socket, hash, answer)

    socket =
      if socket.assigns.kind == :robinhood_stocks,
        do: socket |> assign(listed_for: nil) |> maybe_listed(),
        else: socket

    {:noreply, socket}
  end

  def handle_async(:launches, {:ok, {wallet, {:ok, %{launches: launches}}}}, socket) do
    if wallet == shown_wallet(socket.assigns) do
      pages =
        Enum.map(launches, &Map.put(&1, "page", Paths.robinhood_auction_page(&1["auction"])))

      {:noreply, assign(socket, launches: pages)}
    else
      {:noreply, socket}
    end
  end

  def handle_async(:launches, _unread, socket), do: {:noreply, socket}

  defp prepare(socket, signer) do
    id = socket.assigns.draft.id
    opts = OnchainSteps.opts(socket)

    result =
      case socket.assigns.kind do
        :revstake -> LaunchActions.prepare(id, signer, opts)
        :base_stocks -> StocksLaunchActions.prepare(id, signer, opts)
        :robinhood_stocks -> RobinhoodLaunchActions.prepare(id, signer, opts)
      end

    case result do
      {:ok, prepared} -> {:ok, prepared}
      {:error, error} -> {:error, copy(socket.assigns.kind, OnchainSteps.refusal(error))}
    end
  end

  defp current(%{assigns: %{kind: :revstake}} = socket),
    do: &LaunchActions.current(&1, OnchainSteps.opts(socket))

  defp current(%{assigns: %{kind: :base_stocks}}), do: &StocksLaunchActions.current/1
  defp current(%{assigns: %{kind: :robinhood_stocks}}), do: &RobinhoodLaunchActions.current/1

  defp rh_launch_page(prepared, hash) do
    with {:ok, %{outcome: :confirmed, result: result}} <-
           RobinhoodLaunchActions.confirmed(prepared, hash),
         page when is_binary(page) <- Paths.robinhood_auction_page(result["auction"]) do
      {:ok, page}
    else
      _not_yet -> :not_yet
    end
  end

  defp maybe_listed(%{assigns: %{kind: :robinhood_stocks}} = socket) do
    wallet = shown_wallet(socket.assigns)

    if is_nil(wallet) or wallet == socket.assigns.listed_for do
      socket
    else
      opts = OnchainSteps.opts(socket)

      socket
      |> assign(listed_for: wallet)
      |> start_async(:launches, fn -> {wallet, RobinhoodLaunchActions.launches(wallet, opts)} end)
    end
  end

  defp maybe_listed(socket), do: socket

  defp shown_wallet(%{linked: linked, signed_in: own, active: active}),
    do: OnchainSteps.shown_wallet(linked, own, active)

  defp current_report(draft) do
    if Lab.test_chain?(), do: nil, else: production_report(draft)
  end

  defp production_report(%{treasury: treasury}) when is_binary(treasury) do
    case Regents.Autolaunch.current_treasury_security(treasury, actor: nil) do
      {:ok, report} -> report
      _error -> nil
    end
  end

  defp production_report(_draft), do: nil
  defp verified?(report), do: match?(%{verification_state: :verified}, report)

  defp verify_treasury(hashes, socket) do
    result =
      Session.fresh(socket.assigns.session_lease, fn _account ->
        Regents.Autolaunch.observe_treasury_security(
          socket.assigns.draft.treasury,
          Map.take(hashes, ["usdc", "regent", "outbound"]),
          actor: OnchainSteps.actor(socket)
        )
      end)

    case result do
      {:ok, report} ->
        assign(socket,
          treasury_report: report,
          notice: copy(:revstake, :treasury_observation_recorded)
        )

      {:error, error} ->
        assign(socket, notice: copy(:revstake, OnchainSteps.refusal(error)))
    end
  end

  defp explorer_chain(_kind, true), do: nil
  defp explorer_chain(:robinhood_stocks, false), do: :robinhood
  defp explorer_chain(_base, false), do: :base

  defp allocation_display(terms) do
    "#{share(terms, "auction_allocation")} auction · " <>
      "up to #{share(terms, "reserve_allocation")} for the pool · " <>
      "#{share(terms, "pending_allocation")} or more vests to the treasury over a year"
  end

  defp share(terms, key) do
    total =
      Enum.sum(
        Enum.map(~w(auction_allocation reserve_allocation pending_allocation), &number(terms, &1))
      )

    "#{div(number(terms, key) * 100, total)}%"
  end

  defp pool_fee(terms),
    do: "#{:erlang.float_to_binary(number(terms, "pool_fee") / 10_000, decimals: 2)}%"

  defp number(terms, key), do: terms |> Map.fetch!(key) |> String.to_integer()

  defp exact_values(:revstake, facts, review) do
    terms = facts["terms"]

    [
      {"Factory", facts["factory"]},
      {"Strategy", facts["strategy"]},
      {"Treasury", facts["treasury"]},
      {"Reviewed block", "#{facts["block_number"]} · #{facts["block_hash"]}"},
      {"Calldata digest", LaunchSteps.digest(review)}
    ] ++
      Enum.map(
        LaunchActions.terms(),
        &{&1 |> String.replace("_", " ") |> String.capitalize(), Map.fetch!(terms, &1)}
      )
  end

  defp exact_values(:base_stocks, facts, review) do
    [
      {"Launchpad", facts["launchpad"]},
      {"Stock token", facts["stock"]},
      {"Stock decimals", facts["stock_decimals"]},
      {"Minimum raise (stock base units)", facts["required_stock_raised"]},
      {"Starting price (every digit)",
       "#{facts["floor_price_executable"]} #{facts["stock_symbol"]} per token"},
      {"Starting price (Q96)", facts["floor_price_q96"]},
      {"Bid tick spacing (Q96)", facts["tick_spacing_q96"]},
      {"Bidding opens (blocks after creation)", facts["start_lead_blocks"]},
      {"Auction length (blocks)", facts["auction_duration_blocks"]},
      {"Reviewed block", "#{facts["block_number"]} · #{facts["block_hash"]}"},
      {"Calldata digest", LaunchSteps.digest(review)}
    ]
  end

  defp exact_values(:robinhood_stocks, facts, review) do
    [
      {"Launchpad", facts["launchpad"]},
      {"Stock route", facts["route"]},
      {"Stock decimals", facts["stock_decimals"]},
      {"Minimum raise (stock base units)", facts["required_stock_raised"]},
      {"Starting price (Q96)", facts["floor_price_q96"]},
      {"Bid tick spacing (Q96)", facts["tick_spacing_q96"]},
      {"Bidding opens (blocks after creation)", facts["start_lead_blocks"]},
      {"Auction length (blocks)", facts["auction_duration_blocks"]},
      {"Reviewed block", "#{facts["block_number"]} · #{facts["block_hash"]}"},
      {"Calldata digest", LaunchSteps.digest(review)}
    ]
  end

  defp copy(kind, :chain_unavailable) when kind in [:revstake, :base_stocks] do
    if Lab.test_chain?(),
      do: "The Base fork could not be read just now. Check that it is still running.",
      else: @copy[kind][:chain_unavailable]
  end

  defp copy(:revstake, :launch_snapshot_incomplete) do
    if Lab.test_chain?(),
      do: "The Base fork returned an incomplete answer. Check that it is still running.",
      else: @copy[:revstake][:launch_snapshot_incomplete]
  end

  defp copy(kind, reason),
    do: Map.get(@copy[kind], reason) || Map.get(@shared_copy, reason, @generic)

  defp lifecycle(state), do: Map.get(@lifecycles, state, state)

  defp custody_label("safe"), do: "2-of-3 Safe"
  defp custody_label("contract"), do: "Existing contract"
  defp custody_label("eoa"), do: "Single-key EOA"
end
