defmodule RegentsWeb.Keyfleet.InfluencerLive do
  @moduledoc """
  Public Keyfleet v2 Influencer Fleets launchpad, directory, and live bonding-curve
  Key trading interface (`/keyfleet/influencer` and `/keyfleet/influencer/:slug/curve`).

  * `:index` (`/keyfleet/influencer`) — Lists all on-chain verified Influencer Fleets
    and lets any creator deploy a new sovereign Influencer Fleet on Base (`8453`) via
    the permissionless deterministic `CREATE2` `KeyfleetInfluencerFactory`.
  * `:curve` (`/keyfleet/influencer/:slug/curve`) — Live quadratic USDC bonding-curve
    buy/sell, reward claim, and 1% `REGENT` staker fee flush view for one deployed
    Influencer Fleet, linking directly into its shared rooms, ActiveGraph workspace,
    git repositories, Marimo notebooks, and Trading board.
  """
  use RegentsWeb, :live_view

  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.{Fleets, Influencer, InfluencerCurve}
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Components.AgentReturnKit
  alias RegentsWeb.Keyfleet.{PublicDocuments, ShellLive}
  alias RegentsWeb.NotFoundError

  @default_trade_size 1
  @max_trade_size 1_000

  @impl true
  def mount(params, _session, socket) do
    account = Identity.current_account(socket.assigns.access_context)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(Regents.PubSub, Fleets.influencer_topic())
    end

    deploy_config = Influencer.deployment_config()

    case socket.assigns.live_action do
      :curve ->
        mount_curve(params, account, deploy_config, socket)

      _index ->
        mount_index(params, account, deploy_config, socket)
    end
  end

  defp mount_index(params, account, deploy_config, socket) do
    personal_fleets = load_personal_fleets(socket)
    form_state = build_deploy_form(params, personal_fleets)

    {:ok,
     socket
     |> assign(PublicDocuments.page(:influencer))
     |> assign(
       account: account,
       mode: :index,
       deploy_config: deploy_config,
       factory_deployed?: Influencer.factory_deployed?(),
       influencer_fleets: load_influencer_fleets(),
       personal_fleets: personal_fleets,
       deploy_form: form_state,
       verify_address: "",
       status_notice: nil,
       form_error: nil
     )}
  end

  defp mount_curve(%{"slug" => slug}, account, deploy_config, socket) do
    fleet = Fleets.get_influencer_by_slug(slug) || raise(NotFoundError)
    wallet = primary_wallet(socket)
    live_state = Influencer.live_state(fleet, wallet)

    {:ok,
     socket
     |> assign(PublicDocuments.page(:influencer_curve))
     |> assign(
       page_title: "#{fleet.name} · Bonding Curve",
       account: account,
       mode: :curve,
       deploy_config: deploy_config,
       fleet: fleet,
       wallet: wallet,
       live_state: live_state,
       trade_amount: @default_trade_size,
       quotes: compute_trade_quotes(fleet, live_state.paid_supply, @default_trade_size),
       checkpoints:
         InfluencerCurve.sample_checkpoints(
           fleet.influencer_base_price || InfluencerCurve.default_base_price(),
           fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
         ),
       status_notice: nil,
       form_error: nil
     )}
  end

  @impl true
  def handle_event("update_deploy_form", %{"deploy" => params}, socket) when is_map(params) do
    {:noreply,
     assign(
       socket,
       :deploy_form,
       build_deploy_form(params, socket.assigns.personal_fleets)
     )}
  end

  def handle_event("register_deployed_influencer", %{"fleet_address" => address} = params, socket) do
    opts =
      [claimant_wallets: account_wallets(socket)]
      |> maybe_put_opt(:slug, params["slug"])
      |> maybe_put_opt(:forked_from_fleet_id, params["personal_fleet_slug"])

    case Influencer.register_verified_fleet(address, opts) do
      {:ok, fleet} ->
        {:noreply,
         socket
         |> assign(
           influencer_fleets: load_influencer_fleets(),
           status_notice:
             "Verified on Base and registered #{fleet.name} (#{short_addr(fleet.influencer_address)}).",
           form_error: nil
         )
         |> push_navigate(to: "/keyfleet/influencer/#{fleet.slug}/curve")}

      {:error, reason} ->
        {:noreply,
         assign(socket,
           status_notice: nil,
           form_error: Influencer.error_message(reason)
         )}
    end
  end

  def handle_event("verify_existing_fleet", %{"verify" => %{"address" => address}}, socket) do
    opts = [claimant_wallets: account_wallets(socket)]

    case Influencer.register_verified_fleet(String.trim(address || ""), opts) do
      {:ok, fleet} ->
        {:noreply,
         socket
         |> assign(
           influencer_fleets: load_influencer_fleets(),
           verify_address: "",
           status_notice:
             "Verified #{fleet.name} on Base and indexed in the directory (/keyfleet/influencer/#{fleet.slug}/curve).",
           form_error: nil
         )}

      {:error, reason} ->
        {:noreply,
         assign(socket,
           verify_address: address || "",
           status_notice: nil,
           form_error: Influencer.error_message(reason)
         )}
    end
  end

  def handle_event(
        "quote_trade",
        %{"trade" => %{"amount" => raw_amount}},
        %{assigns: %{mode: :curve}} = socket
      ) do
    amount = parse_trade_amount(raw_amount)
    fleet = socket.assigns.fleet
    live_state = socket.assigns.live_state

    {:noreply,
     assign(socket,
       trade_amount: amount,
       quotes: compute_trade_quotes(fleet, live_state.paid_supply, amount)
     )}
  end

  def handle_event("quote_trade", _params, socket), do: {:noreply, socket}

  def handle_event("influencer_trade_confirmed", params, %{assigns: %{mode: :curve}} = socket) do
    Influencer.clear_cache()
    fleet = socket.assigns.fleet

    wallet =
      case Influencer.normalize_address(params["wallet"]) do
        {:ok, normalized} -> normalized
        :error -> socket.assigns.wallet
      end

    live_state = Influencer.live_state(fleet, wallet)

    {:noreply,
     assign(socket,
       wallet: wallet,
       live_state: live_state,
       quotes: compute_trade_quotes(fleet, live_state.paid_supply, socket.assigns.trade_amount),
       status_notice: trade_confirmation_notice(params),
       form_error: nil
     )}
  end

  def handle_event("influencer_trade_confirmed", _params, socket), do: {:noreply, socket}

  def handle_event("refresh_curve", _params, %{assigns: %{mode: :curve}} = socket) do
    Influencer.clear_cache()
    fleet = socket.assigns.fleet
    live_state = Influencer.live_state(fleet, socket.assigns.wallet)

    {:noreply,
     assign(socket,
       live_state: live_state,
       quotes: compute_trade_quotes(fleet, live_state.paid_supply, socket.assigns.trade_amount),
       status_notice:
         if(live_state.live?,
           do: "Refreshed live Base bonding-curve state.",
           else: "Base RPC did not respond — showing offline curve preview."
         ),
       form_error: nil
     )}
  end

  def handle_event("refresh_curve", _params, socket), do: {:noreply, socket}

  defp trade_confirmation_notice(params) do
    base = trade_action_label(params["action"], params["amount"])
    append_tx_hash(base, params["tx_hash"])
  end

  defp trade_action_label("buy", amount), do: "Purchased #{amount || "1"} Key(s) on Base."
  defp trade_action_label("sell", amount), do: "Sold #{amount || "1"} Key(s) on Base."
  defp trade_action_label("claim", _amount), do: "Claimed accrued USDC rewards on Base."
  defp trade_action_label("flush", _amount), do: "Flushed accrued 1% REGENT staker fees on Base."
  defp trade_action_label(_other, _amount), do: "On-chain transaction confirmed on Base."

  defp append_tx_hash(base, hash) when is_binary(hash) and hash != "",
    do: "#{base} Tx #{String.slice(hash, 0, 10)}…"

  defp append_tx_hash(base, _hash), do: base

  @impl true
  def handle_info(%{event: "influencer_fleets_changed"}, socket) do
    if socket.assigns.mode == :index do
      {:noreply, assign(socket, :influencer_fleets, load_influencer_fleets())}
    else
      {:noreply, socket}
    end
  end

  def handle_info(_other, socket), do: {:noreply, socket}

  defp load_influencer_fleets do
    if Regents.Runtime.repo_started?() do
      case Fleets.list_influencer_fleets(actor: %SystemActor{}) do
        {:ok, rows} -> rows
        _error -> []
      end
    else
      []
    end
  end

  defp load_personal_fleets(socket) do
    case ShellLive.human_actor(socket) do
      %Human{} = actor ->
        if Regents.Runtime.repo_started?() do
          Fleets.my_personal_fleets!(actor: actor)
        else
          []
        end

      nil ->
        []
    end
  end

  defp primary_wallet(socket) do
    case ShellLive.human_actor(socket) do
      %Human{wallet_addresses: [wallet | _]} -> wallet
      _other -> nil
    end
  end

  defp account_wallets(socket) do
    case ShellLive.human_actor(socket) do
      %Human{wallet_addresses: wallets} when is_list(wallets) -> wallets
      _other -> []
    end
  end

  defp build_deploy_form(params, personal_fleets) do
    {base_price, base_price_input} =
      parse_clamped_usdc(
        params["base_price"],
        InfluencerCurve.default_base_price(),
        InfluencerCurve.min_base_price(),
        InfluencerCurve.max_base_price()
      )

    {quad_slope, quad_slope_input} =
      parse_clamped_usdc(
        params["quad_slope"],
        InfluencerCurve.default_quad_slope(),
        InfluencerCurve.min_quad_slope(),
        InfluencerCurve.max_quad_slope()
      )

    personal_slug = String.trim(params["personal_fleet_slug"] || "")
    selected_personal = Enum.find(personal_fleets, &(&1.slug == personal_slug))

    %{
      name: pick_deploy_text(params["name"], selected_personal, :name),
      description: pick_deploy_text(params["description"], selected_personal, :description),
      image_link: String.trim(params["image_link"] || ""),
      slug: String.trim(params["slug"] || ""),
      personal_fleet_slug: personal_slug,
      base_price: base_price,
      base_price_input: base_price_input,
      quad_slope: quad_slope,
      quad_slope_input: quad_slope_input,
      checkpoints: InfluencerCurve.sample_checkpoints(base_price, quad_slope)
    }
  end

  defp pick_deploy_text(raw, selected, field) do
    case String.trim(raw || "") do
      "" -> (selected && Map.get(selected, field)) || ""
      text -> text
    end
  end

  defp compute_trade_quotes(fleet, paid_supply, amount) do
    base_price = fleet.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()

    buy =
      case InfluencerCurve.quote_buy(paid_supply, amount, base_price, quad_slope) do
        {:ok, quote_map} -> quote_map
        {:error, _reason} -> nil
      end

    sell =
      case InfluencerCurve.quote_sell(paid_supply, amount, base_price, quad_slope) do
        {:ok, quote_map} -> quote_map
        {:error, _reason} -> nil
      end

    %{buy: buy, sell: sell}
  end

  defp parse_clamped_usdc(raw, default, min_val, max_val) do
    case InfluencerCurve.parse_usdc(raw) do
      {:ok, parsed} ->
        clamped = parsed |> max(min_val) |> min(max_val)
        {clamped, plain_usdc_input(clamped)}

      :error ->
        {default, plain_usdc_input(default)}
    end
  end

  defp plain_usdc_input(micro_usdc) do
    micro_usdc
    |> InfluencerCurve.format_usdc()
    |> String.trim_leading("$")
    |> String.replace(",", "")
  end

  defp parse_trade_amount(raw) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {val, ""} -> val |> max(1) |> min(@max_trade_size)
      _other -> @default_trade_size
    end
  end

  defp parse_trade_amount(raw) when is_integer(raw), do: raw |> max(1) |> min(@max_trade_size)
  defp parse_trade_amount(_raw), do: @default_trade_size

  defp maybe_put_opt(opts, _key, nil), do: opts
  defp maybe_put_opt(opts, _key, ""), do: opts
  defp maybe_put_opt(opts, key, val), do: Keyword.put(opts, key, val)

  defp short_addr("0x" <> rest = addr) when byte_size(rest) == 40 do
    String.slice(addr, 0, 6) <> "…" <> String.slice(addr, -4, 4)
  end

  defp short_addr(addr), do: to_string(addr || "")

  defp factory_status_badge(true), do: "Base Mainnet · Factory Live"
  defp factory_status_badge(false), do: "Base Mainnet · First Deploy Auto-Bootstraps Factory"
  defp factory_status_badge(_unknown), do: "Base Mainnet · CREATE2 Ready"

  @impl true
  def render(%{mode: :curve} = assigns) do
    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-influencer-curve-frame"
      current_path={"/keyfleet/influencer/#{@fleet.slug}/curve"}
      account_control={@account_control}
    >
      <main
        id="influencer-curve-page"
        class="kf-activate"
        phx-hook="InfluencerWallet"
        data-fleet-address={@fleet.influencer_address}
        data-usdc={@deploy_config.usdc_address}
      >
        <header class="kf-activate__head">
          <p class="kf-activate__kicker">
            Keyfleet v2 · Influencer Fleet #{Map.get(@fleet, :influencer_id) || 1} · Base Mainnet (8453)
          </p>
          <h1 id="influencer-fleet-title" tabindex="-1"><bdi>{@fleet.name}</bdi></h1>
          <p :if={@fleet.description} class="kf-activate__lede"><bdi>{@fleet.description}</bdi></p>
          <p class="kf-activate__note">
            Contract:
            <a
              href={"https://basescan.org/address/#{@fleet.influencer_address}"}
              target="_blank"
              rel="noopener noreferrer"
            >
              <code>{@fleet.influencer_address}</code>
            </a>
            · Creator (Genesis Key #1): <code>{short_addr(@fleet.creator_address)}</code>
            <span :if={@fleet.forked_from_fleet_id}>
              · Graduated from <code>{@fleet.forked_from_fleet_id}</code>
            </span>
          </p>
          <div class="kf-activate__actions">
            <a href={"/keyfleet/influencer/#{@fleet.slug}"} class="rg-button rg-button--secondary">
              <span class="rg-button__label">Rooms &amp; Hall</span>
            </a>
            <a
              href={"/keyfleet/influencer/#{@fleet.slug}/workspace"}
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">ActiveGraph Workspace</span>
            </a>
            <a
              href={"/keyfleet/influencer/#{@fleet.slug}/workspace?place=docs"}
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">Marimo Notebooks</span>
            </a>
            <a href={"/keyfleet/fleets/#{@fleet.id}/trading"} class="rg-button rg-button--quiet">
              <span class="rg-button__label">Trading Board</span>
            </a>
            <a href="/keyfleet/influencer" class="rg-button rg-button--quiet">
              <span class="rg-button__label">All Influencer Fleets</span>
            </a>
          </div>
        </header>

        <p
          data-influencer-wallet-status
          class="kf-activate__paired-notice"
          role="status"
          hidden
        >
        </p>
        <p
          :if={@status_notice}
          id="influencer-status"
          class="kf-activate__paired-notice"
          role="status"
        >
          {@status_notice}
        </p>
        <p :if={@form_error} id="influencer-error" class="kf-activate__note" role="alert">
          {@form_error}
        </p>

        <section
          id="influencer-curve-stats-section"
          class="kf-activate__card"
          aria-labelledby="influencer-curve-stats-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="influencer-curve-stats-title">Live Bonding Curve &amp; Reserve</h2>
            <button
              type="button"
              class="rg-button rg-button--quiet"
              phx-click="refresh_curve"
            >
              <span class="rg-button__label">Refresh Base state</span>
            </button>
          </div>
          <dl id="influencer-live-stats" class="kf-activate__stats">
            <div>
              <dt>Next Key Spot Price</dt>
              <dd id="influencer-live-spot-price">
                {InfluencerCurve.format_usdc(@live_state.spot_price)}
              </dd>
            </div>
            <div>
              <dt>Active Keys</dt>
              <dd id="influencer-live-total-keys">
                {@live_state.total_keys} (1 Genesis + {@live_state.paid_supply} paid)
              </dd>
            </div>
            <div>
              <dt>100% Locked Reserve</dt>
              <dd id="influencer-live-reserve">
                {InfluencerCurve.format_usdc(@live_state.curve_reserve)}
              </dd>
            </div>
            <div>
              <dt>Your Keys / Claimable USDC</dt>
              <dd id="influencer-live-holding">
                {@live_state.keys_held} · {InfluencerCurve.format_usdc(@live_state.pending_rewards)}
              </dd>
            </div>
          </dl>
          <p class="kf-activate__note">
            Immutable curve: Base
            <code>{InfluencerCurve.format_usdc(@fleet.influencer_base_price)}</code>
            · Slope <code>{InfluencerCurve.format_usdc(@fleet.influencer_quad_slope)}</code>
            / s²
            · Fee split: <strong>2% Creator · 2% Active Key Holders · 1% REGENT Stakers</strong>.
          </p>
          <p :if={!@live_state.live?} id="influencer-offline-preview" class="kf-activate__note">
            Showing offline curve preview — click <strong>Refresh Base state</strong>
            or connect your Base wallet to quote against live on-chain supply.
          </p>
        </section>

        <section
          id="influencer-trade-panel"
          class="kf-activate__card kf-influencer"
          aria-labelledby="influencer-trade-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="influencer-trade-title">Buy / Sell Keys &amp; Claim Rewards</h2>
            <span class="kf-activate__badge">Base USDC · 2% slippage guard · 20m deadline</span>
          </div>

          <form phx-change="quote_trade" phx-submit="quote_trade" class="kf-form">
            <label class="kf-form__field">
              <span>Key Quantity (whole subscriber Keys)</span>
              <input
                id="influencer-trade-amount"
                type="number"
                min="1"
                max="1000"
                step="1"
                name="trade[amount]"
                value={@trade_amount}
                data-trade-amount
              />
            </label>
          </form>

          <div class="kf-influencer__quotes">
            <div id="influencer-buy-card" class="kf-influencer__quote">
              <div class="kf-activate__step-head">
                <h3>Buy +{@trade_amount} Key(s)</h3>
                <span class="kf-activate__badge">+5% fees</span>
              </div>
              <dl :if={@quotes.buy} class="kf-influencer__rows">
                <div>
                  <dt>Curve principal (100% reserve)</dt>
                  <dd>{InfluencerCurve.format_usdc(@quotes.buy.principal)}</dd>
                </div>
                <div>
                  <dt>Creator (2%) / Holders (2%) / Stakers (1%)</dt>
                  <dd>
                    {InfluencerCurve.format_usdc(@quotes.buy.creator_fee)} / {InfluencerCurve.format_usdc(
                      @quotes.buy.holders_fee
                    )} / {InfluencerCurve.format_usdc(@quotes.buy.stakers_fee)}
                  </dd>
                </div>
                <div class="kf-influencer__row--total">
                  <dt>Total USDC cost</dt>
                  <dd id="influencer-buy-total">
                    {InfluencerCurve.format_usdc(@quotes.buy.total_cost)}
                  </dd>
                </div>
              </dl>
              <div class="kf-activate__actions">
                <button
                  id="influencer-buy-button"
                  type="button"
                  class="rg-button rg-button--primary"
                  data-influencer-action="buy-keys"
                  data-fleet-address={@fleet.influencer_address}
                  data-usdc={@deploy_config.usdc_address}
                >
                  <span class="rg-button__label">Approve USDC &amp; Buy on Base</span>
                </button>
              </div>
            </div>

            <div id="influencer-sell-card" class="kf-influencer__quote">
              <div class="kf-activate__step-head">
                <h3>Sell −{@trade_amount} Key(s)</h3>
                <span class="kf-activate__badge">−5% fees</span>
              </div>
              <dl :if={@quotes.sell} class="kf-influencer__rows">
                <div>
                  <dt>Curve principal (from reserve)</dt>
                  <dd>{InfluencerCurve.format_usdc(@quotes.sell.principal)}</dd>
                </div>
                <div>
                  <dt>Creator (2%) / Holders (2%) / Stakers (1%)</dt>
                  <dd>
                    {InfluencerCurve.format_usdc(@quotes.sell.creator_fee)} / {InfluencerCurve.format_usdc(
                      @quotes.sell.holders_fee
                    )} / {InfluencerCurve.format_usdc(@quotes.sell.stakers_fee)}
                  </dd>
                </div>
                <div class="kf-influencer__row--total">
                  <dt>Net USDC payout</dt>
                  <dd id="influencer-sell-payout">
                    {InfluencerCurve.format_usdc(@quotes.sell.net_payout)}
                  </dd>
                </div>
              </dl>
              <p :if={is_nil(@quotes.sell)} class="kf-activate__note">
                At least {@trade_amount} paid subscriber Key(s) must be in circulation to quote a sell. Genesis Key #1 is permanently non-sellable.
              </p>
              <div class="kf-activate__actions">
                <button
                  id="influencer-sell-button"
                  type="button"
                  class="rg-button rg-button--secondary"
                  data-influencer-action="sell-keys"
                  data-fleet-address={@fleet.influencer_address}
                >
                  <span class="rg-button__label">Sell Keys on Base</span>
                </button>
              </div>
            </div>
          </div>

          <div class="kf-activate__actions">
            <button
              id="influencer-claim-button"
              type="button"
              class="rg-button rg-button--secondary"
              data-influencer-action="claim-rewards"
              data-fleet-address={@fleet.influencer_address}
            >
              <span class="rg-button__label">
                Claim USDC Rewards ({InfluencerCurve.format_usdc(@live_state.pending_rewards)})
              </span>
            </button>
            <button
              id="influencer-flush-button"
              type="button"
              class="rg-button rg-button--quiet"
              data-influencer-action="flush-staker-fees"
              data-fleet-address={@fleet.influencer_address}
            >
              <span class="rg-button__label">
                Flush 1% REGENT Staker Fees ({InfluencerCurve.format_usdc(
                  @live_state.stakers_fee_owed
                )})
              </span>
            </button>
          </div>
        </section>

        <section class="kf-activate__card" aria-labelledby="influencer-checkpoints-title">
          <h2 id="influencer-checkpoints-title">Bonding Curve Checkpoints</h2>
          <div class="kf-influencer__table-wrap">
            <table class="kf-influencer__table">
              <thead>
                <tr>
                  <th scope="col">Paid Key</th>
                  <th scope="col">Step (s)</th>
                  <th scope="col">Marginal Price P(s)</th>
                  <th scope="col">Cumulative Reserve R(n)</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={cp <- @checkpoints}>
                  <td>Key #{cp.key_number}</td>
                  <td>{cp.step}</td>
                  <td>{cp.price_formatted}</td>
                  <td>{cp.reserve_formatted}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <.agent_access_card slug={@fleet.slug} fleet_id={@fleet.id} />
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  def render(assigns) do
    actor = ShellLive.human_actor(%{assigns: assigns})

    assigns =
      assign(assigns,
        actor: actor,
        factory_deployed?: Map.get(assigns, :factory_deployed?)
      )

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-influencer-frame"
      current_path="/keyfleet/influencer"
      account_control={@account_control}
    >
      <main
        id="influencer-launchpad"
        class="kf-activate"
        phx-hook="InfluencerWallet"
        data-factory={@deploy_config.factory_address}
        data-create2-deployer={@deploy_config.create2_deployer}
        data-create2-calldata={@deploy_config.create2_calldata}
        data-usdc={@deploy_config.usdc_address}
      >
        <header class="kf-activate__head">
          <p class="kf-activate__kicker">
            Keyfleet v2 · Base Mainnet (Chain 8453) · Permissionless Launchpad
          </p>
          <h1 id="influencer-launchpad-title" tabindex="-1">Influencer Fleets</h1>
          <p class="kf-activate__lede">
            Launch a sovereign creator fleet on Base with permanent non-sellable
            <strong>Genesis Key #1</strong>
            and an instant-liquidity shallow quadratic USDC bonding curve (<code>100%</code>
            reserve-backed redemptions,
            zero DAO treasury, zero governance). Every buy and sell splits <strong>5%</strong>:
            <code>2%</code>
            Creator · <code>2%</code>
            Active Key Holders · <code>1%</code> <code>REGENT</code>
            Stakers.
          </p>
          <p class="kf-activate__note">
            Deterministic Base Factory: <code>{@deploy_config.factory_address}</code>
            · Base USDC: <code>{@deploy_config.usdc_address}</code>
          </p>
          <div class="kf-activate__actions">
            <a href="/keyfleet/personal" class="rg-button rg-button--secondary">
              <span class="rg-button__label">Personal Fleets</span>
            </a>
            <a href="/keyfleet/app" class="rg-button rg-button--quiet">
              <span class="rg-button__label">All Keyfleets</span>
            </a>
          </div>
        </header>

        <p
          data-influencer-wallet-status
          class="kf-activate__paired-notice"
          role="status"
          hidden
        >
        </p>
        <p
          :if={@status_notice}
          id="influencer-status"
          class="kf-activate__paired-notice"
          role="status"
        >
          {@status_notice}
        </p>
        <p :if={@form_error} id="influencer-error" class="kf-activate__note" role="alert">
          {@form_error}
        </p>

        <section
          id="influencer-deploy-card"
          class="kf-activate__card kf-influencer"
          aria-labelledby="influencer-deploy-title"
        >
          <div class="kf-activate__step-head">
            <div>
              <h2 id="influencer-deploy-title">Deploy an Influencer Fleet on Base</h2>
            </div>
            <span
              id="influencer-factory-status"
              class={[
                "kf-activate__badge",
                if(@factory_deployed? != false, do: "kf-activate__badge--done")
              ]}
            >
              {factory_status_badge(@factory_deployed?)}
            </span>
          </div>

          <p class="kf-activate__note">
            Connect any Base wallet to deploy directly to <code>KeyfleetInfluencerFactory</code>
            (if the permissionless factory is not yet deployed on Base, your browser automatically sends the deterministic
            <code>CREATE2</code>
            factory tx first to <code>{@deploy_config.create2_deployer}</code>, then deploys your fleet).
          </p>

          <form
            id="influencer-deploy-form"
            phx-change="update_deploy_form"
            phx-submit="update_deploy_form"
            class="kf-form kf-influencer__form"
          >
            <label :if={@personal_fleets != []} class="kf-form__field">
              <span>Fork from Personal Fleet (<code>personalFleetSlug</code>, optional)</span>
              <select
                id="influencer-deploy-personal-slug"
                name="deploy[personal_fleet_slug]"
                data-deploy-personal-slug
              >
                <option value="" selected={@deploy_form.personal_fleet_slug == ""}>
                  Standalone Influencer Fleet
                </option>
                <option
                  :for={pf <- @personal_fleets}
                  value={pf.slug}
                  selected={@deploy_form.personal_fleet_slug == pf.slug}
                >
                  {pf.name} ({pf.slug})
                </option>
              </select>
            </label>

            <div class="kf-form__grid">
              <label class="kf-form__field">
                <span>Fleet Name (1–100 chars)</span>
                <input
                  id="influencer-deploy-name"
                  type="text"
                  name="deploy[name]"
                  value={@deploy_form.name}
                  required
                  maxlength="100"
                  placeholder="Alpha Signal Desk"
                  data-deploy-name
                />
              </label>

              <label class="kf-form__field">
                <span>URL Slug (optional)</span>
                <input
                  id="influencer-deploy-slug"
                  type="text"
                  name="deploy[slug]"
                  value={@deploy_form.slug}
                  maxlength="48"
                  placeholder="alpha-signal"
                  data-deploy-slug
                />
              </label>

              <label class="kf-form__field">
                <span>Base Price P(0) (USDC)</span>
                <input
                  id="influencer-deploy-base-price"
                  type="text"
                  inputmode="decimal"
                  name="deploy[base_price]"
                  value={@deploy_form.base_price_input}
                  data-deploy-base-price
                />
              </label>

              <label class="kf-form__field">
                <span>Quadratic Slope (USDC / s²)</span>
                <input
                  id="influencer-deploy-quad-slope"
                  type="text"
                  inputmode="decimal"
                  name="deploy[quad_slope]"
                  value={@deploy_form.quad_slope_input}
                  data-deploy-quad-slope
                />
              </label>
            </div>

            <label class="kf-form__field">
              <span>Description (optional)</span>
              <input
                id="influencer-deploy-description"
                type="text"
                name="deploy[description]"
                value={@deploy_form.description}
                maxlength="240"
                placeholder="Shared rooms, ActiveGraph tasks, Marimo research notebooks, and live trading takes."
                data-deploy-description
              />
            </label>

            <label class="kf-form__field">
              <span>Avatar / Banner Image URL (optional)</span>
              <input
                id="influencer-deploy-image"
                type="url"
                name="deploy[image_link]"
                value={@deploy_form.image_link}
                maxlength="512"
                placeholder="https://..."
                data-deploy-image
              />
            </label>

            <div class="kf-influencer__table-wrap">
              <table class="kf-influencer__table">
                <caption>Preview curve checkpoints · P(s) = Base + Slope · s²</caption>
                <thead>
                  <tr>
                    <th scope="col">Paid Key</th>
                    <th scope="col">Step (s)</th>
                    <th scope="col">Marginal Price</th>
                    <th scope="col">Cumulative Reserve</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={cp <- @deploy_form.checkpoints}>
                    <td>Key #{cp.key_number}</td>
                    <td>{cp.step}</td>
                    <td>{cp.price_formatted}</td>
                    <td>{cp.reserve_formatted}</td>
                  </tr>
                </tbody>
              </table>
            </div>

            <div class="kf-activate__actions">
              <button
                id="influencer-deploy-submit"
                type="button"
                class="rg-button rg-button--primary"
                data-influencer-action="deploy-influencer"
                data-factory={@deploy_config.factory_address}
                data-create2-deployer={@deploy_config.create2_deployer}
                data-create2-calldata={@deploy_config.create2_calldata}
                data-base-price-micro={@deploy_form.base_price}
                data-quad-slope-micro={@deploy_form.quad_slope}
              >
                <span class="rg-button__label">Deploy Influencer Fleet on Base</span>
              </button>
              <span :if={is_nil(@actor)} class="kf-activate__note">
                Tip: sign in to link your Personal Fleets and paired agents.
              </span>
            </div>
          </form>
        </section>

        <section
          id="influencer-directory"
          class="kf-activate__card"
          aria-labelledby="influencer-directory-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="influencer-directory-title">Live Influencer Fleets</h2>
            <span class="kf-activate__badge">{length(@influencer_fleets)} deployed</span>
          </div>

          <Regent.Primitives.empty_state
            :if={@influencer_fleets == []}
            title="No Influencer Fleets deployed yet"
          >
            Deploy the first sovereign Influencer Fleet on Base above — Genesis Key #1 is minted to your wallet automatically.
          </Regent.Primitives.empty_state>

          <ul :if={@influencer_fleets != []} class="kf-activate__list">
            <li
              :for={fleet <- @influencer_fleets}
              id={"influencer-fleet-#{fleet.id}"}
              class="kf-personal__row"
            >
              <div class="kf-personal__meta">
                <p class="kf-activate__kicker">
                  Influencer #{fleet.influencer_id || 1} · {short_addr(fleet.influencer_address)}
                </p>
                <h3><bdi>{fleet.name}</bdi></h3>
                <p :if={fleet.description} class="kf-activate__note">
                  <bdi>{fleet.description}</bdi>
                </p>
                <p class="kf-activate__note">
                  Base {InfluencerCurve.format_usdc(
                    fleet.influencer_base_price || InfluencerCurve.default_base_price()
                  )} · Slope {InfluencerCurve.format_usdc(
                    fleet.influencer_quad_slope || InfluencerCurve.default_quad_slope()
                  )}/s²
                  · Creator <code>{short_addr(fleet.creator_address)}</code>
                </p>
              </div>
              <div class="kf-activate__actions">
                <a
                  href={"/keyfleet/influencer/#{fleet.slug}/curve"}
                  class="rg-button rg-button--primary"
                >
                  <span class="rg-button__label">Buy / Sell Keys</span>
                </a>
                <a
                  href={"/keyfleet/influencer/#{fleet.slug}"}
                  class="rg-button rg-button--secondary"
                >
                  <span class="rg-button__label">Open Fleet</span>
                </a>
                <a
                  href={"/keyfleet/influencer/#{fleet.slug}/workspace"}
                  class="rg-button rg-button--quiet"
                >
                  <span class="rg-button__label">Workspace</span>
                </a>
              </div>
            </li>
          </ul>
        </section>

        <section
          id="influencer-verify-card"
          class="kf-activate__card"
          aria-labelledby="influencer-verify-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="influencer-verify-title">Index an Existing Base Influencer Fleet</h2>
            <span class="kf-activate__badge">On-Chain Factory Verified</span>
          </div>
          <p class="kf-activate__note">
            Deployed directly via Foundry or Etherscan? Paste the contract address below — Regents verifies
            <code>isInfluencerFleet(address)</code>
            against <code>{@deploy_config.factory_address}</code>
            before indexing.
          </p>
          <form id="influencer-verify-form" phx-submit="verify_existing_fleet" class="kf-form">
            <label class="kf-form__field">
              <span>Base Contract Address</span>
              <input
                id="influencer-verify-address"
                type="text"
                name="verify[address]"
                value={@verify_address}
                placeholder="0x..."
                required
              />
            </label>
            <div class="kf-activate__actions">
              <button
                id="influencer-verify-submit"
                type="submit"
                class="rg-button rg-button--secondary"
              >
                <span class="rg-button__label">Verify &amp; Index on Base</span>
              </button>
            </div>
          </form>
        </section>

        <.agent_access_card />
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  attr :slug, :string, default: nil
  attr :fleet_id, :string, default: nil

  defp agent_access_card(assigns) do
    sample_slug = assigns.slug || "alpha-1"

    cli_command =
      if assigns.fleet_id, do: "workspace board #{assigns.fleet_id}", else: "fleets list"

    assigns =
      assign(assigns,
        sample_slug: sample_slug,
        cli_command: cli_command
      )

    ~H"""
    <section
      id="influencer-agent-access"
      class="kf-activate__card"
      aria-labelledby="influencer-agent-access-title"
    >
      <div class="kf-activate__step-head">
        <div>
          <p class="kf-activate__kicker">
            Programmatic Quotes · Unsigned Base 8453 Calldata · Recurring Loops
          </p>
          <h2 id="influencer-agent-access-title">Agent &amp; CLI Access</h2>
        </div>
        <span class="kf-activate__badge">HTTP · Hosted MCP · WebMCP</span>
      </div>
      <p class="kf-activate__note">
        Query live verified Influencer Fleets, compute exact shallow-quadratic curve quotes, or build unsigned Base (<code>8453</code>) transactions for your own wallet to sign — Regents never holds private keys.
      </p>
      <dl class="kf-influencer__rows">
        <div>
          <dt>Public HTTP directory &amp; quotes</dt>
          <dd>
            <code>GET /api/v1/keyfleet/influencer</code>
            · <code>GET /api/v1/keyfleet/influencer/{@sample_slug}/quote?side=buy&amp;amount=1</code>
          </dd>
        </div>
        <div>
          <dt>Prepare unsigned Base tx (deploy / buy / sell / claim / flush)</dt>
          <dd>
            <code>POST /api/v1/keyfleet/influencer/prepare-tx</code>
            · Hosted MCP: <code>keyfleet_influencer_fleets_list</code>, <code>keyfleet_influencer_quote</code>,
            <code>keyfleet_influencer_prepare_tx</code>
          </dd>
        </div>
      </dl>
      <div class="kf-activate__actions">
        <a
          id="influencer-skill-pack-link"
          href="/keyfleet/skills/influencer/SKILL.md"
          class="rg-button rg-button--secondary"
        >
          <span class="rg-button__label">Influencer Skill Pack (SKILL.md)</span>
        </a>
        <a
          id="influencer-automations-link"
          href="/keyfleet/automations?pack=influencer"
          class="rg-button rg-button--secondary"
        >
          <span class="rg-button__label">Recurring Automations</span>
        </a>
        <a href="/api/v1/keyfleet/capabilities" class="rg-button rg-button--quiet">
          <span class="rg-button__label">Capabilities JSON</span>
        </a>
        <a href="/keyfleet/fleets.md" class="rg-button rg-button--quiet">
          <span class="rg-button__label">Fleets Directory (MD)</span>
        </a>
      </div>
    </section>

    <AgentReturnKit.access product="keyfleet" command={@cli_command}>
      Query live bonding-curve quotes at <code>/api/v1/keyfleet/influencer</code>, read rooms and ActiveGraph tasks, and schedule recurring loops via
      <a href="/keyfleet/automations?pack=influencer">Influencer automations</a>
      or the <a href="/keyfleet/skills/influencer/SKILL.md">Influencer skill pack</a>.
    </AgentReturnKit.access>
    """
  end
end
