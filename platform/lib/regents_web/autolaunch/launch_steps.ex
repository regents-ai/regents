defmodule RegentsWeb.Autolaunch.LaunchSteps do
  @moduledoc false

  use Phoenix.Component

  import Phoenix.LiveView, only: [start_async: 3]
  import RegentsWeb.Autolaunch.Components.StepState

  alias Phoenix.LiveView.JS
  alias RegentChain.Review
  alias Regents.Autolaunch.{LaunchedDrafts, LaunchReviews}
  alias RegentsWeb.Autolaunch.Components.{AgentSetFields, MarketCard, SwapForm}
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths}

  @reverted "That launch did not go through, so nothing was created. Only the network fee was spent. Press again."
  @rebuilt "That launch did not go through, so nothing was created. Only the network fee was spent. The review now matches the network as it is: press again."
  @refreshed "Something in this launch changed since you opened the review, so it now shows the launch as it is. Check it again before you press."

  def init(socket) do
    socket
    |> OnchainSteps.init()
    |> assign(
      signer: nil,
      mismatch: nil,
      prepared: nil,
      reviews: %{},
      launched: nil,
      notice: nil,
      listings: nil
    )
  end

  def followed(socket) do
    %{linked: linked, active: active, presses: presses, review: review} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    socket = assign(socket, signer: signer, mismatch: OnchainSteps.mismatch_note(linked, active))

    cond do
      is_nil(review) or is_nil(signer) -> socket
      review.signer == signer or started?(presses, review) -> socket
      true -> withdrawn(socket)
    end
  end

  def activated(socket, params) do
    active = OnchainSteps.active_wallet(params)

    if active == socket.assigns.active,
      do: socket,
      else: socket |> assign(active: active, press_note: nil) |> followed()
  end

  def review(socket, prepare) do
    %{linked: linked, active: active, signer: signer} = socket.assigns

    cond do
      is_nil(linked) ->
        assign(socket, notice: "Sign in to launch from your wallet.")

      is_nil(signer) ->
        assign(socket,
          notice: OnchainSteps.failure_note("wallet_unavailable", linked, active, nil)
        )

      true ->
        apply_prepare(socket, prepare.(signer))
    end
  end

  defp apply_prepare(socket, {:ok, prepared}), do: reviewed(socket, prepared)
  defp apply_prepare(socket, {:error, message}), do: assign(socket, notice: message)

  defp reviewed(socket, prepared) do
    review = Review.new(socket.assigns.id, prepared.signer, prepared.chain, prepared.steps)
    send(self(), {:launch_review, :open})

    socket
    |> assign(
      prepared: prepared,
      notice: nil,
      press_note: nil,
      launched: nil,
      reviews: Map.put(socket.assigns.reviews, review.id, prepared)
    )
    |> OnchainSteps.put_review(review)
    |> OnchainSteps.refresh_later()
  end

  defp rechecked(socket, current, prepare, note) do
    %{review: review, presses: presses, prepared: prepared} = socket.assigns

    cond do
      OnchainSteps.pending?(presses, review) -> OnchainSteps.refresh_later(socket)
      current.(prepared) == :changed -> rebuild_review(socket, prepare.(review.signer), note)
      true -> OnchainSteps.refresh_later(socket)
    end
  end

  defp rebuild_review(socket, {:ok, prepared}, note),
    do: socket |> reviewed(prepared) |> assign(press_note: note)

  defp rebuild_review(socket, {:error, msg}, _note),
    do: socket |> assign(press_note: msg) |> OnchainSteps.refresh_later()

  def refreshed(%{assigns: %{review: %{id: id}}} = socket, id, current, prepare),
    do: rechecked(socket, current, prepare, @refreshed)

  def refreshed(socket, _earlier_review, _current, _prepare), do: socket

  def reverted(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}}, current, prepare),
    do: rechecked(socket, current, prepare, @rebuilt)

  def reverted(socket, _earlier_review, _current, _prepare), do: socket

  def withdrawn(socket), do: off_page(socket, :closed)

  defp off_page(socket, news) do
    send(self(), {:launch_review, news})
    socket |> assign(prepared: nil) |> OnchainSteps.put_review(nil)
  end

  def launched(socket, %{review: %{id: id}} = entry, draft_kind, find) do
    case Map.get(socket.assigns.reviews, id) do
      nil ->
        socket

      prepared ->
        LaunchedDrafts.clear(
          draft_kind,
          socket.assigns.current_human_id,
          prepared.facts["name"],
          prepared.facts["symbol"]
        )

        socket
        |> assign(
          launched: %{
            hash: entry.hash,
            symbol: prepared.facts["symbol"],
            prepared: prepared,
            find: find,
            path: nil,
            finding?: true
          }
        )
        |> off_page(:launched)
        |> find_page()
    end
  end

  def found(%{assigns: %{launched: %{hash: hash} = launched}} = socket, hash, answer) do
    path = match?({:ok, {:ok, _}}, answer) && elem(elem(answer, 1), 1)
    assign(socket, launched: %{launched | path: path || nil, finding?: false})
  end

  def found(socket, _earlier_hash, _answer), do: socket

  def relisted(%{assigns: %{listings: seen}} = socket, seen), do: socket
  def relisted(%{assigns: %{launched: %{path: nil}}} = socket, _seen), do: find_page(socket)
  def relisted(socket, _seen), do: socket

  defp find_page(%{assigns: %{launched: %{hash: hash, prepared: prepared, find: find}}} = socket),
    do: start_async(socket, {:launch_page, hash}, fn -> find.(prepared, hash) end)

  def base_page(kind) do
    fn %{action_id: action_id, chain: %{chain_id: chain_id}}, hash ->
      with {:listed, _account_id, result} <- LaunchReviews.confirm(kind, action_id, hash),
           {:ok, %{} = auction} <-
             Regents.Autolaunch.get_auction_by_chain_address(chain_id, result["auction"],
               actor: %Regents.Account.Actors.System{},
               load: [:path_tail]
             ) do
        {:ok, Paths.auction(auction)}
      else
        _not_yet -> :not_yet
      end
    end
  end

  def digest(%{steps: [%{data: data}]}),
    do: :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)

  def address_chain(nil), do: "test"
  def address_chain(chain) when chain in [:base, :robinhood], do: Atom.to_string(chain)

  defp steps(%{review: %{} = review, presses: presses}),
    do: Enum.map(review.steps, &OnchainSteps.step(presses, review, &1.step, "Create the launch"))

  defp steps(_assigns), do: []

  defp started?(presses, review),
    do: Enum.any?(review.steps, &OnchainSteps.entry(presses, review, &1.step))

  attr :id, :string, required: true
  attr :hidden, :boolean, required: true
  attr :review, :map, default: nil
  attr :presses, :any, required: true
  attr :signer, :string, default: nil
  attr :mismatch, :string, default: nil
  attr :disabled, :boolean, default: false
  attr :target, :any, required: true

  def review_button(assigns) do
    assigns = assign(assigns, editable: editable?(steps(assigns)))

    ~H"""
    <div
      id={"#{@id}-open"}
      class="launch-wallet-open"
      hidden={@hidden}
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
        phx-target={@target}
        variant={if @review, do: "secondary", else: "primary"}
        disabled={!@review && @disabled}
        hidden={!!@review && !@editable}
      >
        {if @review, do: "Continue Editing", else: "Review launch"}
      </Regent.Primitives.button>
    </div>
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
    """
  end

  attr :id, :string, required: true
  attr :review, :map, default: nil
  attr :prepared, :map, default: nil
  attr :presses, :any, required: true
  attr :chain, :atom, default: nil
  attr :network, :string, default: nil
  attr :mismatch, :string, default: nil
  attr :press_note, :string, default: nil
  attr :target, :any, required: true
  slot :rows
  slot :inner_block

  def review_panel(assigns) do
    assigns = assign(assigns, steps: steps(assigns))

    ~H"""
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
          {render_slot(@rows)}
          <div>
            <dt>Wallet</dt>
            <dd>
              <Regent.Primitives.address
                id={"#{@id}-signer"}
                address={@review.signer}
                chain={address_chain(@chain)}
              />
            </dd>
          </div>
          <div>
            <dt>Network</dt><dd>{@network || @review.chain.name}</dd>
          </div>
          <div>
            <dt>Transactions</dt><dd>One transaction</dd>
          </div>
        </dl>
        <p class="launch-wallet-risk">{@prepared.facts["risk"]}</p>
        {render_slot(@inner_block)}
      <% end %>
      <.progress
        id={"#{@id}-progress"}
        steps={@steps}
        review={@review}
        chain={@chain}
        mismatch={@mismatch}
        press_note={@press_note}
        target={@target}
      />
    </section>
    """
  end

  attr :facts, :map, required: true

  defp token_rows(assigns) do
    assigns =
      assign(assigns,
        website: MarketCard.web_link(assigns.facts["website"]),
        agent_set: AgentSetFields.labels(assigns.facts["agent_set_fields"]),
        links:
          Enum.reject(
            [assigns.facts["telegram"], assigns.facts["discord"] | assigns.facts["links"] || []],
            &(&1 in [nil, ""])
          )
      )

    ~H"""
    <div :if={@agent_set != []} class="launch-wallet-agent-set">
      <dt>Set by your agent</dt>
      <dd>{Enum.join(@agent_set, ", ")}. Check each one below before you sign.</dd>
    </div>
    <div>
      <dt>Description</dt><dd class="launch-wallet-text">{@facts["description"]}</dd>
    </div>
    <div>
      <dt>Website</dt>
      <dd :if={@website}>{@website.label}</dd>
      <dd :if={!@website}>None given</dd>
    </div>
    <div :if={@links != []}>
      <dt>Community links</dt>
      <dd :for={link <- @links} class="launch-wallet-text">{link}</dd>
    </div>
    <div>
      <dt>Picture</dt><dd><img class="launch-wallet-picture" src={@facts["image"]} alt="" /></dd>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :steps, :list, required: true
  attr :review, :map, default: nil
  attr :chain, :atom, default: nil
  attr :mismatch, :string, default: nil
  attr :press_note, :string, default: nil
  attr :target, :any, required: true

  defp progress(assigns) do
    assigns =
      assign(assigns,
        next_step: Enum.find(assigns.steps, &(&1.state in [:ready, :reverted, :other])),
        chain_name: assigns.review && assigns.review.chain.name
      )

    ~H"""
    <ol class="launch-wallet-steps" role="list" aria-label="Launch progress">
      <li :for={step <- @steps} data-step={step.name}>
        <span>{step.label}</span>
        <.step_state state={chip(step)} />
        <span class="launch-wallet-hash" hidden={!step.entry}>
          <Regent.Primitives.address
            :if={step.entry}
            id={"#{@id}-#{step.name}-hash"}
            address={step.entry.hash}
            kind="tx"
            chain={address_chain(@chain)}
          />
        </span>
      </li>
    </ol>
    <p
      class="launch-wallet-settled"
      role="status"
      aria-live="polite"
      hidden={!progress_copy(@steps, @chain_name)}
    >
      {progress_copy(@steps, @chain_name)}
    </p>
    <p class="launch-wallet-notice" role="status" hidden={!@press_note}>{@press_note}</p>
    <SwapForm.wallet_step
      id={@id <> "-sender"}
      next_step={@next_step}
      steps={@steps}
      reverted={reverted_copy(@steps)}
      signer={@review && @review.signer}
      chain_name={@chain_name}
      mismatch={@mismatch}
      check_event="check_again"
      target={@target}
    />
    """
  end

  attr :id, :string, required: true
  attr :launched, :map, default: nil
  attr :chain, :atom, default: nil
  attr :target, :any, required: true

  def launched_panel(assigns) do
    ~H"""
    <div
      :if={@launched}
      id={@id}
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
          id={"#{@id}-hash"}
          address={@launched.hash}
          kind="tx"
          chain={address_chain(@chain)}
        />
      </p>
      <p>{explore_copy(@launched)}</p>
      <div class="bid-placed__actions">
        <.link :if={@launched.path} navigate={@launched.path} class="rg-button rg-button--primary">
          <span class="rg-button__label">Open the auction</span>
        </.link>
        <Regent.Primitives.button
          type="button"
          phx-click="clear_launch"
          phx-target={@target}
          variant="secondary"
        >
          Launch another
        </Regent.Primitives.button>
      </div>
    </div>
    """
  end

  defp explore_copy(%{path: path}) when is_binary(path), do: "It's on Explore now."
  defp explore_copy(%{finding?: true}), do: "Adding it to Explore…"
  defp explore_copy(_launched), do: "It appears on Explore within a minute."

  defp chip(%{state: :ready}), do: "Ready"
  defp chip(%{state: state}) when state in [:sent, :stalled], do: "Sent"
  defp chip(%{state: :done}), do: "Confirmed"
  defp chip(%{state: :reverted}), do: "Reverted"
  defp chip(%{state: :other}), do: "Unresolved"

  defp editable?([]), do: false
  defp editable?(steps), do: not Enum.any?(steps, &(&1.state in [:sent, :stalled, :done]))

  defp progress_copy(steps, chain_name) do
    case Enum.find(steps, &(&1.state in [:sent, :stalled, :other])) do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{chain_name} has not confirmed this yet. Check again, or look in your wallet activity."

      %{state: :sent} ->
        "Creating the launch…"

      nil ->
        nil
    end
  end

  defp reverted_copy(steps), do: if(Enum.any?(steps, &(&1.state == :reverted)), do: @reverted)
end
