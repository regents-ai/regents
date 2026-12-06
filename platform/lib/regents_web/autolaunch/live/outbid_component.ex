defmodule RegentsWeb.Autolaunch.OutbidComponent do
  @moduledoc false
  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.AuctionBook, only: [outbid_status: 1, standing_label: 1]
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [display_status: 1]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.AuctionBook
  alias RegentsWeb.Autolaunch.TokenDisplay

  @impl true
  def update(assigns, socket),
    do: {:ok, socket |> assign(assigns) |> assign_new(:open, fn -> nil end) |> assign_book()}

  @impl true
  def render(assigns) do
    auction = assigns.position.auction

    assigns =
      assign(assigns,
        auction: auction,
        standing: standing(assigns.position, auction, assigns.book)
      )

    ~H"""
    <article id={@id} class="bid-position">
      <p class="bid-position__terms">
        Bid #{@position.onchain_bid_id} ·
        <TokenDisplay.price amount={@position.amount} unit={@auction.quote_token_symbol} /> up to
        <TokenDisplay.price
          amount={@position.max_price}
          unit={"#{@auction.quote_token_symbol} per token"}
        />
      </p>

      <p :if={@standing == :settled} class="bid-position__status">
        <Regent.Primitives.status tone="neutral">
          {settled_label(@position.status)}
        </Regent.Primitives.status>
      </p>
      <p :if={@standing in [:in, :sharing]} class="bid-position__status">
        <Regent.Primitives.status tone={if @standing == :in, do: "success", else: "warning"}>
          {standing_label(@standing)}
        </Regent.Primitives.status>
      </p>
      <.outbid_status
        :if={@standing == :outbid}
        price={@book.result.clearing}
        unit={@auction.quote_token_symbol}
      />

      <.live_component
        :if={@standing in [:outbid, :sharing]}
        module={RegentsWeb.Autolaunch.BidSettlementComponent}
        id={"#{@id}-early"}
        position={@position}
        early
        recheck={@book.result.block}
        authenticated={@authenticated}
        current_human_id={@current_human_id}
        session_lease={@session_lease}
      />

      <Regent.Primitives.button
        :if={!@open && @standing in [:outbid, :in, :sharing]}
        type="button"
        phx-click="open_bid"
        phx-value-kind={if @standing == :outbid, do: "raise", else: "add"}
        phx-target={@myself}
        variant="secondary"
      >{if @standing == :outbid, do: "Raise my bid to keep buying", else: "Add to this bid"}</Regent.Primitives.button>

      <div :if={@open} class="bid-position__new">
        <p class="bid-form__note">
          This places a new bid with new money. Your first bid stays as it is.
        </p>
        <.live_component
          module={RegentsWeb.Autolaunch.BidComponent}
          id={"#{@id}-bid"}
          page={:auction}
          auction={@auction}
          book={@book}
          heading={if @open == :raise, do: "Higher bid", else: "Extra bid"}
          preset_amount={if @open == :raise, do: @position.amount}
          preset_limit={if @open == :add, do: @position.max_price}
          authenticated={@authenticated}
          current_human_id={@current_human_id}
          session_lease={@session_lease}
        />
      </div>
    </article>
    """
  end

  @impl true
  def handle_event("open_bid", %{"kind" => "raise"}, socket),
    do: {:noreply, assign(socket, :open, :raise)}

  def handle_event("open_bid", %{"kind" => "add"}, socket),
    do: {:noreply, assign(socket, :open, :add)}

  defp standing(%{status: s}, _, _) when s != :active, do: :settled
  defp standing(_, _, %AsyncResult{ok?: false}), do: :reading

  defp standing(pos, auction, %AsyncResult{result: book}),
    do: AuctionBook.bid_standing(pos, auction, book)

  defp settled_label(:awaiting_claim), do: "Claim opens soon"
  defp settled_label(status), do: display_status(status)

  defp assign_book(%{assigns: %{book: %AsyncResult{}}} = socket), do: socket

  defp assign_book(%{assigns: %{position: %{auction: auction}}} = socket),
    do:
      assign_async(socket, :book, fn ->
        with {:ok, book} <- AuctionBook.base(auction), do: {:ok, %{book: book}}
      end)
end
