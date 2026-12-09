defmodule RegentsWeb.Redeem.Gallery do
  @moduledoc """
  The gallery's "My passes" filter. It reads the signed-in account's own
  wallets once; after that the toggle only shows or hides what is already on
  the page. A lookup that failed is tried again the next time the filter is
  switched on. What it found stays with the page while the same account is
  signed in, so leaving the gallery and coming back shows it again.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [push_patch: 2, start_async: 3]

  alias Regents.Account.Actors.Human
  alias Regents.OpenSea
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Redeem.OpenSeaBudget

  @total_passes 1998
  @page_size 48
  @total_pages div(@total_passes + @page_size - 1, @page_size)

  def total_passes, do: @total_passes
  def page_size, do: @page_size
  def total_pages, do: @total_pages

  def page_range(page) when is_integer(page) do
    clamped = page |> max(1) |> min(@total_pages)
    first = (clamped - 1) * @page_size + 1
    last = min(clamped * @page_size, @total_passes)
    first..last
  end

  def page_for_pass(pass) when is_integer(pass) and pass in 1..@total_passes,
    do: div(pass - 1, @page_size) + 1

  def init(socket),
    do:
      assign(socket,
        gallery_mine: false,
        gallery_owned: idle(),
        gallery_page: 1,
        gallery_my_page: 1,
        gallery_found: nil
      )

  def route(socket, %{route_id: :redeem_gallery}, params) do
    case parse_int(params["pass"], 1..@total_passes) do
      {:ok, pass} ->
        assign(socket, gallery_page: page_for_pass(pass), gallery_found: pass)

      :error ->
        page =
          case parse_int(params["page"], 1..@total_pages) do
            {:ok, parsed} -> parsed
            :error -> 1
          end

        assign(socket, gallery_page: page, gallery_found: nil)
    end
  end

  def route(socket, _route_spec, _params), do: socket

  def jump(%{assigns: %{route_spec: %{route_id: :redeem_gallery}}} = socket, %{"pass" => raw}) do
    case parse_int(raw, 1..@total_passes) do
      {:ok, pass} ->
        page = page_for_pass(pass)
        push_patch(socket, to: "/redeem/gallery?page=#{page}&pass=#{pass}")

      :error ->
        socket
    end
  end

  def jump(socket, _params), do: socket

  defp parse_int(value, range) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {number, ""} -> if number in range, do: {:ok, number}, else: :error
      _ -> :error
    end
  end

  defp parse_int(_, _), do: :error

  def toggle(
        %{assigns: %{route_spec: %{route_id: :redeem_gallery}, gallery_mine: false}} = socket
      ) do
    case Identity.current_account(socket.assigns.access_context) do
      nil -> socket
      account -> socket |> assign(gallery_mine: true, gallery_my_page: 1) |> start_lookup(account)
    end
  end

  def toggle(socket), do: assign(socket, gallery_mine: false)

  def my_page(%{assigns: %{gallery_owned: %{status: :ready, ids: ids}}} = socket, %{"page" => raw}) do
    total_pages = max(div(length(ids) + @page_size - 1, @page_size), 1)

    case parse_int(raw, 1..total_pages) do
      {:ok, page} -> assign(socket, gallery_my_page: page)
      :error -> socket
    end
  end

  def my_page(socket, _params), do: socket

  @doc """
  A lookup answers only for the account it was made for. Signing out or
  switching account ends this process, but a
  session can also end quietly under it, and then the passes it found are
  dropped.
  """
  def settle(socket, {:gallery_owned, account_id}, result) do
    case {Identity.current_account(socket.assigns.access_context), result} do
      {%{id: ^account_id}, {:ok, {:ok, ids}}} ->
        assign(socket, gallery_owned: %{status: :ready, ids: ids})

      {%{id: ^account_id}, _failed} ->
        assign(socket, gallery_owned: %{status: :unavailable, ids: []})

      _session_ended ->
        assign(socket, gallery_mine: false, gallery_owned: idle())
    end
  end

  defp start_lookup(%{assigns: %{gallery_owned: %{status: status}}} = socket, account)
       when status in [:idle, :unavailable] do
    case OpenSeaBudget.claim(socket.assigns.client_tag) do
      :limited ->
        assign(socket, gallery_owned: %{status: :unavailable, ids: []})

      :ok ->
        wallets = Human.for_account(account).wallet_addresses

        socket
        |> assign(gallery_owned: %{status: :loading, ids: []})
        |> start_async({:gallery_owned, account.id}, fn -> owned_pass_ids(wallets) end)
    end
  end

  defp start_lookup(socket, _account), do: socket

  defp owned_pass_ids(wallets) do
    wallets
    |> Enum.reduce_while({:ok, []}, fn wallet, {:ok, ids} ->
      case OpenSea.fetch_owned_collectibles(wallet) do
        {:ok, %{regents_club: club}} -> {:cont, {:ok, Enum.map(club, & &1.token_id) ++ ids}}
        _unavailable -> {:halt, :unavailable}
      end
    end)
    |> case do
      {:ok, ids} -> {:ok, ids |> Enum.uniq() |> Enum.sort()}
      :unavailable -> :unavailable
    end
  end

  defp idle, do: %{status: :idle, ids: []}
end
