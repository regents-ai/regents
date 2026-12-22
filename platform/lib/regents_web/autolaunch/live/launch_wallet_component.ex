defmodule RegentsWeb.Autolaunch.LaunchWalletComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [step_state: 1]
  alias Phoenix.LiveView.JS
  alias RegentChain.Review
  alias Regents.Autolaunch.{Lab, LaunchActions, LaunchDraft, LaunchReviews}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, CreateForm, MarketCard, SwapForm}
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths, TokenDisplay}
  alias RegentsWeb.Live.Session

  @reverted "That launch did not go through, so nothing was created. Only the network fee was spent. Press again."
  @rebuilt "That launch did not go through, so nothing was created. Only the network fee was spent. The review now matches the network as it is: press again."
  @refreshed "Something in this launch changed since you opened the review, so it now shows the launch as it is. Check it again before you press."

  @shared_copy %{
    authentication_required: "Sign in to launch from your wallet.",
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

  @lifecycles %{
    "active" => "Active",
    "graduated" => "Graduated",
    "failed" => "Minimum raise not reached",
    "none" => "Not started"
  }
  @custodies %{
    "safe" => "2-of-3 Safe",
    "contract" => "Existing contract",
    "eoa" => "Single-key EOA"
  }

  @impl true
  def mount(socket) do
    OnchainSteps.mount(socket, &take_account/2,
      launched: nil,
      listings: nil,
      kind: :revstake,
      authenticated: true,
      launches_paused?: false,
      launches: [],
      listed_for: nil,
      local_lab?: false,
      treasury_report: nil
    )
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}

  def update(%{refresh_review: id}, %{assigns: %{review: %{id: id}}} = s),
    do: {:ok, rechecked(s, @refreshed)}

  def update(%{refresh_review: _}, s), do: {:ok, s}

  def update(assigns, socket) do
    kind = Map.get(assigns, :kind, socket.assigns.kind)

    local_lab? =
      if kind == :robinhood_stocks, do: RobinhoodLab.test_chain?(), else: Lab.test_chain?()

    report = if kind == :revstake, do: current_report(assigns.draft)

    {:ok,
     socket
     |> assign(assigns)
     |> assign(kind: kind, local_lab?: local_lab?, treasury_report: report)
     |> OnchainSteps.adopt()
     |> followed()
     |> relisted(socket.assigns.listings)
     |> maybe_listed()}
  end

  defp take_account(s, acct),
    do: OnchainSteps.take_account(s, acct, &(&1 |> followed() |> maybe_listed()))

  defp followed(s) do
    %{linked: l, active: a, presses: ps, review: r} = s.assigns
    sig = OnchainSteps.signer(l, a)
    s = assign(s, signer: sig, mismatch: OnchainSteps.mismatch_note(l, a))
    if r && sig && r.signer != sig && not OnchainSteps.started?(ps, r), do: withdrawn(s), else: s
  end

  @impl true
  def render(assigns) do
    chain = explorer_chain(assigns.kind, assigns.local_lab?)
    steps = steps(assigns)
    chain_name = assigns.review && assigns.review.chain.name
    prog = OnchainSteps.step_progress(steps, chain_name, fn _ -> "Creating the launch…" end)

    assigns =
      assign(assigns,
        chain: chain,
        addr_chain: address_chain(chain),
        steps: steps,
        next_step: OnchainSteps.next_step(steps),
        editable?: editable?(steps),
        chain_name: chain_name,
        progress: prog,
        reverted: if(Enum.any?(steps, &(&1.state == :reverted)), do: @reverted)
      )

    ~H"""
    <section
      id={@id}
      class="launch-wallet create-page__review rg-panel rg-panel--surface"
      phx-hook="OnchainSteps"
      hidden={!@review}
    >
      <.portal id={"#{@id}-side"} target={@side} class="launch-wallet">
        <div
          :if={@launched}
          id={"#{@id}-launched"}
          class="bid-placed launch-placed"
          role="status"
          tabindex="-1"
          phx-mounted={JS.focus()}
        >
          <p class="bid-placed__news">
            Your token <span class="ticker">{@launched.symbol}</span> is launched.
          </p>
          <p :if={!@chain} class="bid-form__note">
            This was on a test network. Test assets have no real value.
          </p>
          <p>
            <Regent.Primitives.address
              id={"#{@id}-launched-hash"}
              address={@launched.hash}
              kind="tx"
              chain={@addr_chain}
            />
          </p>
          <p>{explore_copy(@launched)}</p>
          <div class="bid-placed__actions">
            <.link :if={@launched.path} navigate={@launched.path} class="rg-button rg-button--primary"><span class="rg-button__label">Open the auction</span></.link>
            <Regent.Primitives.button
              type="button"
              phx-click="clear_launch"
              phx-target={@myself}
              variant="secondary"
            >Launch another</Regent.Primitives.button>
          </div>
        </div>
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
              chain={@addr_chain}
            />
          </p>
          <p :if={verified?(@treasury_report)} data-treasury-verification-state="verified">
            Verified 2-of-3 Safe at canonical Base block {AutolaunchHelpers.grouped_int(
              @treasury_report.source_block_number
            )}.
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
          <SwapForm.sign_in_button class="" label="Sign in to launch" />
        </p>

        <div
          id={"#{@id}-open"}
          class="launch-wallet-open"
          hidden={(@kind == :revstake && !@authenticated) || !!@launched}
          phx-hook=".FormPlace"
          data-review={!!@review}
        >
          <p class="launch-wallet-from" hidden={!@signer || !!@review}>
            Launching from
            <Regent.Primitives.address
              :if={@signer}
              id={"#{@id}-launcher"}
              address={@signer}
              variant="compact"
            />
          </p>
          <p class="onchain-note" role="status" hidden={!@mismatch || !!@review}>{@mismatch}</p>
          <Regent.Primitives.button
            class="launch-wallet-primary"
            type="button"
            phx-click={if @review, do: "cancel_review", else: "review_launch"}
            phx-target={@myself}
            variant={if @review, do: "secondary", else: "primary"}
            disabled={!@review && @kind != :robinhood_stocks && @launches_paused?}
            hidden={!!@review && !@editable?}
          >
            {if @review, do: "Continue Editing", else: "Review launch"}
          </Regent.Primitives.button>
        </div>

        <section
          :if={@kind == :robinhood_stocks && @launches != []}
          class="launch-wallet-settled"
          aria-label="Your launches"
        >
          <h4>Your Robinhood launches</h4>
          <ul role="list">
            <li :for={l <- @launches}>
              Launch #{l["launch_id"]} · {lifecycle(l["lifecycle"])} ·
              <.link :if={l["page"]} navigate={l["page"]}>Auction</.link>
              <span :if={!l["page"]}>Auction</span>
              <Regent.Primitives.address
                id={"#{@id}-launch-#{l["launch_id"]}"}
                address={l["auction"]}
                chain={@addr_chain}
              />
            </li>
          </ul>
        </section>
      </.portal>

      <section
        id={"#{@id}-review"}
        class="launch-wallet-review"
        aria-label="Launch review"
        hidden={!@review}
      >
        <%= if @review do %>
          <h4>Review this launch</h4>
          <dl>
            <div>
              <dt>Token</dt><dd>{@prepared.facts["name"]} · {@prepared.facts["symbol"]}</dd>
            </div>
            <.token_rows facts={@prepared.facts} />
            <.kind_rows kind={@kind} id={@id} prepared={@prepared} addr_chain={@addr_chain} />
            <div>
              <dt>Wallet</dt><dd>
                <Regent.Primitives.address
                  id={"#{@id}-signer"}
                  address={@review.signer}
                  chain={@addr_chain}
                />
              </dd>
            </div>
            <div>
              <dt>Network</dt><dd>
                {if(@kind == :robinhood_stocks,
                  do: "#{@review.chain.name} · chain #{@review.chain.chain_id}",
                  else: @review.chain.name
                )}
              </dd>
            </div>
            <div>
              <dt>Transactions</dt><dd>One transaction</dd>
            </div>
          </dl>
          <p class="launch-wallet-risk">{@prepared.facts["risk"]}</p>
          <dl :if={@kind == :revstake} class="launch-wallet-terms">
            <div :for={
              {dt, dd} <- [
                {"Supply", allocation_display(@prepared.facts["terms"])},
                {"Pool fee", pool_fee(@prepared.facts["terms"])},
                {"Network fee", "Shown in your wallet before confirmation."}
              ]
            }>
              <dt>{dt}</dt><dd>{dd}</dd>
            </div>
          </dl>
          <Regent.Primitives.disclosure
            :if={@kind == :robinhood_stocks}
            id={"#{@id}-terms"}
            summary="Fixed terms"
            class="launch-wallet-details"
            phx-mounted={JS.ignore_attributes(["open"])}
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
            phx-mounted={JS.ignore_attributes(["open"])}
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
        <% end %>
        <ol class="launch-wallet-steps" role="list" aria-label="Launch progress">
          <li :for={step <- @steps} data-step={step.name}>
            <span>{step.label}</span>
            <.step_state state={OnchainSteps.chip(step)} />
            <span class="launch-wallet-hash" hidden={!step.entry}>
              <Regent.Primitives.address
                :if={step.entry}
                id={"#{@id}-progress-#{step.name}-hash"}
                address={step.entry.hash}
                kind="tx"
                chain={@addr_chain}
              />
            </span>
          </li>
        </ol>
        <p class="launch-wallet-settled" role="status" aria-live="polite" hidden={!@progress}>
          {@progress}
        </p>
        <p class="launch-wallet-notice" role="status" hidden={!@press_note}>{@press_note}</p>
        <SwapForm.wallet_step {OnchainSteps.wallet_step_assigns(assigns, id: "#{@id}-progress-sender", next_step: @next_step, reverted: @reverted)} />
      </section>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".FormPlace">
        export default {
          mounted() { this.open = this.el.hasAttribute("data-review") },
          updated() {
            const open = this.el.hasAttribute("data-review")
            if (open === this.open) return
            this.open = open
            if (this.el.hidden) return
            const place = this.el.closest(".create-page__layout").querySelector(".create-page__main")
            const {top} = place.getBoundingClientRect()
            const margin = parseFloat(getComputedStyle(place).scrollMarginBlockStart)
            if (top < margin || top > window.innerHeight) place.scrollIntoView({block: "start"})
          }
        }
      </script>
    </section>
    """
  end

  defp token_rows(assigns) do
    f = assigns.facts
    links = Enum.reject([f["telegram"], f["discord"] | f["links"] || []], &(&1 in [nil, ""]))

    assigns =
      assign(assigns,
        website: MarketCard.web_link(f["website"]),
        agent_set: CreateForm.agent_set_labels(f["agent_set_fields"]),
        links: links
      )

    ~H"""
    <div :if={@agent_set != []} class="launch-wallet-agent-set">
      <dt>Set by your agent</dt><dd>
        {Enum.join(@agent_set, ", ")}. Check each one below before you sign.
      </dd>
    </div>
    <div>
      <dt>Description</dt><dd class="launch-wallet-text">{@facts["description"]}</dd>
    </div>
    <div>
      <dt>Website</dt><dd :if={@website}>{@website.label}</dd><dd :if={!@website}>None given</dd>
    </div>
    <div :if={@links != []}>
      <dt>Community links</dt><dd :for={link <- @links} class="launch-wallet-text">{link}</dd>
    </div>
    <div>
      <dt>Picture</dt>
      <dd>
        <% has_pic? = RegentsWeb.Autolaunch.Components.AutolaunchHelpers.present?(@facts["image"]) %>
        <img
          :if={has_pic?}
          class="launch-wallet-picture"
          src={@facts["image"]}
          alt=""
          data-img-fallback="monogram"
        />
        <span hidden={has_pic?} data-img-fallback-target>None</span>
      </dd>
    </div>
    """
  end

  defp kind_rows(%{kind: :revstake} = assigns) do
    ~H"""
    <div :for={
      {dt, dd} <- [
        {"Minimum REGENT raised", "#{@prepared.facts["required_regent_raised"]} REGENT"},
        {"Launch fee", "None"}
      ]
    }>
      <dt>{dt}</dt><dd>{dd}</dd>
    </div>
    <div>
      <dt>Treasury</dt><dd>
        <Regent.Primitives.address
          id={"#{@id}-review-treasury"}
          address={@prepared.facts["treasury"]}
          variant="full"
          chain={@addr_chain}
        />
      </dd>
    </div>
    <div>
      <dt>Treasury custody</dt><dd>{custody_label(@prepared.facts["treasury_path"])}</dd>
    </div>
    """
  end

  defp kind_rows(assigns) do
    rh? = assigns.kind == :robinhood_stocks
    rows = if rh?, do: assigns.prepared.review, else: base_stock_rows(assigns.prepared.facts)
    assigns = assign(assigns, stock_chain: if(rh?, do: :robinhood, else: :base), rows: rows)

    ~H"""
    <div>
      <dt>Auction currency</dt>
      <dd>
        {@prepared.facts["stock_symbol"]} · {AutolaunchHelpers.stock_words(@stock_chain)}
        <Regent.Primitives.address
          id={"#{@id}-stock"}
          address={@prepared.facts["stock"]}
          variant="full"
          chain={@addr_chain}
        />
      </dd>
    </div>
    <div :for={[label, value] <- @rows}>
      <dt>{label}</dt><dd>{value}</dd>
    </div>
    """
  end

  defp base_stock_rows(f) do
    sched = StocksLaunchActions.schedule(:base)

    [
      [
        "Minimum raise",
        "#{TokenDisplay.short(f["minimum_raise_units"])} #{f["stock_symbol"]}. If bids fall short, each bidder takes back their whole bid."
      ],
      [
        "Bidding opens",
        "#{StocksLaunchActions.schedule_copy(:base, sched.opens)} after the launch is created"
      ],
      ["Auction length", StocksLaunchActions.schedule_copy(:base, sched.length)],
      [
        "Starting price",
        "#{TokenDisplay.short(f["floor_price_executable"])} #{f["stock_symbol"]} per token, the lowest the auction accepts"
      ],
      ["Launch fee", "None"]
    ]
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again) do
    {flow, net} = flow_network(s.assigns.kind)

    OnchainSteps.step_event(ev, p, s,
      on_active: &(&1 |> followed() |> maybe_listed()),
      flow: flow,
      network: net
    )
  end

  def handle_event("review_launch", _, %{assigns: %{signer: nil}} = s),
    do:
      {:noreply,
       assign(s,
         notice: OnchainSteps.no_signer(s.assigns, "Sign in to launch from your wallet.", nil)
       )}

  def handle_event("review_launch", _, %{assigns: %{signer: sig}} = s) do
    case prepare(s, sig) do
      {:ok, p} -> {:noreply, reviewed(s, p)}
      {:error, msg} -> {:noreply, assign(s, notice: msg)}
    end
  end

  def handle_event("cancel_review", _, s), do: {:noreply, withdrawn(s)}

  def handle_event("clear_launch", _, s),
    do: {:noreply, s |> assign(launched: nil) |> withdrawn()}

  def handle_event("verify_treasury", h, %{assigns: %{kind: :revstake, local_lab?: false}} = s),
    do: {:noreply, verify_treasury(h, s)}

  def handle_event("verify_treasury", _, s), do: {:noreply, s}

  @impl true
  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &launched/2, &reverted/2)}

  def handle_async({:launch_page, h}, ans, s) do
    s = found(s, h, ans)

    {:noreply,
     if(s.assigns.kind == :robinhood_stocks,
       do: s |> assign(listed_for: nil) |> maybe_listed(),
       else: s
     )}
  end

  def handle_async(:launches, {:ok, {w, {:ok, %{launches: ls}}}}, s) do
    if w == OnchainSteps.shown_wallet(s.assigns),
      do:
        {:noreply,
         assign(s,
           launches:
             Enum.map(ls, &Map.put(&1, "page", Paths.robinhood_auction_page(&1["auction"])))
         )},
      else: {:noreply, s}
  end

  def handle_async(:launches, _, s), do: {:noreply, s}

  defp flow_network(:revstake), do: {:launch, Lab.network_name(Lab.chain_id())}
  defp flow_network(:base_stocks), do: {:stocks_launch, Lab.network_name(Lab.chain_id())}

  defp flow_network(:robinhood_stocks),
    do: {:robinhood_launch, RobinhoodLab.network_name(RobinhoodLab.chain_id())}

  defp reviewed(s, p) do
    review = Review.new(s.assigns.id, p.signer, p.chain, p.steps)
    send(self(), {:launch_review, :open})

    s
    |> assign(notice: nil, press_note: nil, launched: nil)
    |> OnchainSteps.track_review(review, p)
    |> OnchainSteps.refresh_later()
  end

  defp rechecked(%{assigns: %{review: r, presses: ps, prepared: p}} = s, note) do
    cond do
      OnchainSteps.pending?(ps, r) -> OnchainSteps.refresh_later(s)
      current(s).(p) == :changed -> rebuild_review(s, prepare(s, r.signer), note)
      true -> OnchainSteps.refresh_later(s)
    end
  end

  defp rebuild_review(s, {:ok, p}, note), do: s |> reviewed(p) |> assign(press_note: note)

  defp rebuild_review(s, {:error, msg}, _),
    do: s |> assign(press_note: msg) |> OnchainSteps.refresh_later()

  defp reverted(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}}),
    do: rechecked(s, @rebuilt)

  defp reverted(s, _), do: s
  defp withdrawn(s), do: off_page(s, :closed)

  defp off_page(s, news) do
    send(self(), {:launch_review, news})
    s |> assign(prepared: nil) |> OnchainSteps.put_review(nil)
  end

  defp launched(s, %{review: %{id: id}} = e) do
    case Map.get(s.assigns.reviews, id) do
      nil ->
        s

      p ->
        {draft_kind, find} = launch_finder(s.assigns.kind)

        LaunchReviews.clear_draft(
          draft_kind,
          s.assigns.current_human_id,
          p.facts["name"],
          p.facts["symbol"]
        )

        s
        |> assign(
          launched: %{
            hash: e.hash,
            symbol: p.facts["symbol"],
            prepared: p,
            find: find,
            path: nil,
            finding?: true
          }
        )
        |> off_page(:launched)
        |> find_page()
    end
  end

  defp launch_finder(:revstake), do: {:revstake, base_page(:launch)}
  defp launch_finder(:base_stocks), do: {:memestock, base_page(:stocks_launch)}
  defp launch_finder(:robinhood_stocks), do: {:memestock, &rh_launch_page/2}

  defp found(%{assigns: %{launched: %{hash: h} = l}} = s, h, ans) do
    path = match?({:ok, {:ok, _}}, ans) && elem(elem(ans, 1), 1)
    assign(s, launched: %{l | path: path || nil, finding?: false})
  end

  defp found(s, _, _), do: s
  defp relisted(%{assigns: %{listings: seen}} = s, seen), do: s
  defp relisted(%{assigns: %{launched: %{path: nil}}} = s, _), do: find_page(s)
  defp relisted(s, _), do: s

  defp find_page(%{assigns: %{launched: %{hash: h, prepared: p, find: f}}} = s),
    do: start_async(s, {:launch_page, h}, fn -> f.(p, h) end)

  defp base_page(kind) do
    fn %{action_id: aid, chain: %{chain_id: cid}}, h ->
      with {:listed, _, res} <- LaunchReviews.confirm(kind, aid, h),
           {:ok, %{} = a} <-
             Regents.Autolaunch.get_auction_by_chain_address(cid, res["auction"],
               actor: %Regents.Account.Actors.System{},
               load: [:path_tail]
             ) do
        {:ok, Paths.auction(a)}
      else
        _ -> :not_yet
      end
    end
  end

  defp prepare(s, sig) do
    {id, opts} = {s.assigns.draft.id, OnchainSteps.opts(s)}

    case s.assigns.kind do
      :revstake -> LaunchActions.prepare(id, sig, opts)
      :base_stocks -> StocksLaunchActions.prepare(id, sig, opts)
      :robinhood_stocks -> StocksLaunchActions.prepare(:robinhood, id, sig, opts)
    end
    |> OnchainSteps.unwrap_prepare(&copy(s.assigns.kind, OnchainSteps.refusal(&1)))
  end

  defp current(%{assigns: %{kind: :revstake}} = s),
    do: &LaunchActions.current(&1, OnchainSteps.opts(s))

  defp current(%{assigns: %{kind: :base_stocks}}), do: &StocksLaunchActions.current/1

  defp current(%{assigns: %{kind: :robinhood_stocks}}),
    do: &StocksLaunchActions.current(&1, :robinhood)

  defp rh_launch_page(p, h) do
    with {:ok, %{outcome: :confirmed, result: r}} <- StocksLaunchActions.confirmed(p, h),
         page when is_binary(page) <- Paths.robinhood_auction_page(r["auction"]),
         do: {:ok, page},
         else: (_ -> :not_yet)
  end

  defp maybe_listed(%{assigns: %{kind: :robinhood_stocks}} = s) do
    w = OnchainSteps.shown_wallet(s.assigns)

    if is_nil(w) or w == s.assigns.listed_for do
      s
    else
      opts = OnchainSteps.opts(s)

      s
      |> assign(listed_for: w)
      |> start_async(:launches, fn -> {w, StocksLaunchActions.launches(w, opts)} end)
    end
  end

  defp maybe_listed(s), do: s
  defp current_report(d), do: if(!Lab.test_chain?(), do: production_report(d))

  defp production_report(%{treasury: t}) when is_binary(t) do
    case Regents.Autolaunch.current_treasury_security(t, actor: nil) do
      {:ok, r} -> r
      _ -> nil
    end
  end

  defp production_report(_), do: nil
  defp verified?(r), do: match?(%{verification_state: :verified}, r)

  defp verify_treasury(hashes, s) do
    res =
      Session.fresh(s.assigns.session_lease, fn _ ->
        Regents.Autolaunch.observe_treasury_security(
          s.assigns.draft.treasury,
          Map.take(hashes, ~w(usdc regent outbound)),
          actor: OnchainSteps.actor(s)
        )
      end)

    case res do
      {:ok, r} ->
        assign(s, treasury_report: r, notice: copy(:revstake, :treasury_observation_recorded))

      {:error, err} ->
        assign(s, notice: copy(:revstake, OnchainSteps.refusal(err)))
    end
  end

  defp explorer_chain(_, true), do: nil
  defp explorer_chain(:robinhood_stocks, false), do: :robinhood
  defp explorer_chain(_, false), do: :base
  defp address_chain(nil), do: "test"
  defp address_chain(c), do: Atom.to_string(c)

  defp steps(%{review: %{} = r, presses: ps}),
    do: Enum.map(r.steps, &OnchainSteps.step(ps, r, &1.step, "Create the launch"))

  defp steps(_), do: []
  defp editable?([]), do: false
  defp editable?(steps), do: not Enum.any?(steps, &(&1.state in [:sent, :stalled, :done]))
  defp explore_copy(%{path: p}) when is_binary(p), do: "It's on Explore now."
  defp explore_copy(%{finding?: true}), do: "Adding it to Explore…"
  defp explore_copy(_), do: "It appears on Explore within a minute."

  defp digest(%{steps: [%{data: data}]}),
    do: :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

  defp allocation_display(t),
    do:
      "#{share(t, "auction_allocation")} auction · up to #{share(t, "reserve_allocation")} for the pool · #{share(t, "pending_allocation")} or more vests to the treasury over a year"

  defp share(t, key) do
    total =
      Enum.sum(
        Enum.map(~w(auction_allocation reserve_allocation pending_allocation), &number(t, &1))
      )

    "#{div(number(t, key) * 100, total)}%"
  end

  defp pool_fee(t), do: "#{:erlang.float_to_binary(number(t, "pool_fee") / 10_000, decimals: 2)}%"
  defp number(t, k), do: t |> Map.fetch!(k) |> String.to_integer()

  defp exact_values(:revstake, f, r) do
    [
      {"Factory", f["factory"]},
      {"Strategy", f["strategy"]},
      {"Treasury", f["treasury"]},
      {"Reviewed block", "#{f["block_number"]} · #{f["block_hash"]}"},
      {"Calldata digest", digest(r)}
    ] ++
      Enum.map(
        LaunchActions.terms(),
        &{&1 |> String.replace("_", " ") |> String.capitalize(), Map.fetch!(f["terms"], &1)}
      )
  end

  defp exact_values(kind, f, r) do
    second =
      if kind == :base_stocks, do: {"Stock token", f["stock"]}, else: {"Stock route", f["route"]}

    exec =
      if kind == :base_stocks,
        do: [
          {"Starting price (every digit)",
           "#{f["floor_price_executable"]} #{f["stock_symbol"]} per token"}
        ],
        else: []

    [
      {"Launchpad", f["launchpad"]},
      second,
      {"Stock decimals", f["stock_decimals"]},
      {"Minimum raise (stock base units)", f["required_stock_raised"]}
    ] ++
      exec ++
      [
        {"Starting price (Q96)", f["floor_price_q96"]},
        {"Bid tick spacing (Q96)", f["tick_spacing_q96"]},
        {"Bidding opens (blocks after creation)", f["start_lead_blocks"]},
        {"Auction length (blocks)", f["auction_duration_blocks"]},
        {"Reviewed block", "#{f["block_number"]} · #{f["block_hash"]}"},
        {"Calldata digest", digest(r)}
      ]
  end

  defp copy(k, :chain_unavailable) when k in [:revstake, :base_stocks],
    do: OnchainSteps.base_fork_copy(@copy[k][:chain_unavailable])

  defp copy(:revstake, :launch_snapshot_incomplete),
    do:
      OnchainSteps.base_fork_copy(
        @copy[:revstake][:launch_snapshot_incomplete],
        :launch_snapshot_incomplete
      )

  defp copy(k, r), do: Map.get(@copy[k], r) || OnchainSteps.press_refusal(r, @shared_copy)

  defp custody_label(p), do: Map.fetch!(@custodies, p)
  defp lifecycle(s), do: Map.get(@lifecycles, s, s)
end
