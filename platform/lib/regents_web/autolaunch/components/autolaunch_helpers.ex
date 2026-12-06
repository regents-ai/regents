defmodule RegentsWeb.Autolaunch.Components.AutolaunchHelpers do
  @moduledoc false
  use RegentsWeb, :html

  alias RegentChain.Address
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.{Token, TreasurySecurity}

  def creator_connections_for(records) when is_list(records) do
    case Regents.Autolaunch.HomeMarket.creators(records) do
      {:ok, creators} -> creators
      {:error, _} -> %{}
    end
  end

  attr :report, :any, default: nil
  attr :surface, :string, required: true

  def treasury_security(assigns) do
    assigns = assign(assigns, :view, TreasurySecurity.public_view(assigns.report))

    ~H"""
    <aside id={"treasury-security-#{@surface}"} class="treasury-security" role="status">
      <h3>Treasury security</h3>
      <p :if={is_nil(@view)} class="treasury-security--warning">
        No current treasury report is available. Custody is unverified.
      </p>
      <dl :if={@view}>
        <div>
          <dt>Immutable recipient</dt><dd>{@view.address}</dd>
        </div>
        <div>
          <dt>Type</dt><dd>{display_action(@view.classification)}</dd>
        </div>
        <div>
          <dt>Verification</dt>
          <dd>
            {if @view.verification_state == "verified",
              do: "Verified at Base block #{@view.source_block_number}",
              else: "Not verified"}
          </dd>
        </div>
      </dl>
    </aside>
    """
  end

  attr :id, :string, required: true
  attr :summary, :string, required: true
  attr :amount, :string, default: nil
  attr :unit, :string, default: nil

  def exact_price(assigns) do
    ~H"""
    <Regent.Primitives.disclosure :if={present?(@amount)} id={@id} summary={@summary}>
      <p class="autolaunch-exact-value">{@amount}{if present?(@unit), do: " #{@unit}"}</p>
    </Regent.Primitives.disclosure>
    """
  end

  defp present?(v), do: is_binary(v) and String.trim(v) != ""
  def same_name?(name, ticker), do: String.downcase(name) == String.downcase(ticker || "")

  def connections_for(%{creator_human_account_id: id}, grouped) when is_integer(id),
    do: Map.get(grouped, id, %{})

  def connections_for(%{auction: %{creator_human_account_id: id}}, grouped) when is_integer(id),
    do: Map.get(grouped, id, %{})

  def connections_for(_, _), do: %{}

  def robinhood?(%Token{auction: a}), do: robinhood?(a)
  def robinhood?(%{chain_id: c}), do: RobinhoodLab.chain?(c)

  def report(%{treasury_security_report: %Ash.NotLoaded{}}), do: nil
  def report(%{treasury_security_report: r}), do: r
  def report(_), do: nil

  def display_status(v), do: v |> display_action() |> String.capitalize()
  def display_action(v), do: v |> display_text() |> String.replace("_", " ")

  defp display_text(nil), do: "Not available"
  defp display_text(v) when is_atom(v), do: Atom.to_string(v)
  defp display_text(v) when is_integer(v), do: Integer.to_string(v)

  defp display_text(v) when is_binary(v) do
    case String.trim(v) do
      "" -> "Not available"
      t -> t
    end
  end

  def display_time(%DateTime{} = v), do: Calendar.strftime(v, "%b %-d, %Y at %H:%M UTC")
  def display_time(_), do: "Not available"

  def page_record(%{ok?: true, result: %{record: r}}), do: r
  def page_record(_), do: nil
  def page_status(%{ok?: true, result: %{status: s}}, _), do: s
  def page_status(%{failed: f}, on_failed) when not is_nil(f), do: on_failed
  def page_status(_, _), do: :loading
  def page_connections(%{ok?: true, result: %{creator_connections: c}}), do: c
  def page_connections(_), do: %{}

  def load_auction_page(%Regents.Autolaunch.Auction{} = a), do: {:ok, %{page: ready_detail(a)}}
  def load_auction_page(id), do: load_detail(id, &Regents.Autolaunch.get_public_auction/1)

  def load_token_page(id),
    do: load_detail(id, &Regents.Autolaunch.get_public_token(&1, load: [:market_cap]))

  defp load_detail(id, read) do
    case read.(id) do
      {:ok, r} ->
        {:ok,
         %{
           page:
             if(r,
               do: ready_detail(r),
               else: %{status: :empty, record: nil, creator_connections: %{}}
             )
         }}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  def human_actor(%{principal: {:human, a}}), do: %Human{human_account_id: a.id}
  def human_actor(_), do: nil

  def signed_in_wallet(%{principal: {:human, %{wallet_address: w}}}) do
    {:ok, addr} = Address.normalize(w)
    addr
  end

  def signed_in_wallet(_), do: nil

  def linked_wallets(%{principal: {:human, %{wallet_addresses: ws}}}),
    do: for(w <- ws, {:ok, addr} <- [Address.normalize(w)], uniq: true, do: addr)

  def linked_wallets(_), do: []

  def current_human_id(%{principal: {:human, %{id: id}}}), do: id
  def current_human_id(_), do: nil

  def spend_page_read(%{assigns: %{access_context: ctx, client_key: key}}) do
    case current_human_id(ctx) do
      nil -> Regents.Limits.spend(:page_read, {:client, key})
      id -> Regents.Limits.spend(:page_read, {:human, id})
    end
  end

  defp ready_detail(r),
    do: %{
      status: :ready,
      record: r,
      creator_connections: connections_for(r, creator_connections_for([r]))
    }
end
