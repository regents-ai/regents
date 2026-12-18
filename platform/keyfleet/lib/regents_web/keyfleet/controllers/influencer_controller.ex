defmodule RegentsWeb.Keyfleet.InfluencerController do
  @moduledoc """
  HTTP JSON endpoints and legacy `/keyfleet/influencer*` 301 redirects for Base
  (`8453`) Keyfleet v2 Leader Fleets: directory/factory metadata, live
  bonding-curve state, exact micro-USDC buy/sell quotes, anti-spoofing on-chain
  registration, and deterministic unsigned Base (`8453`) transaction calldata
  preparation.
  """
  use RegentsWeb, :controller

  alias RegentsWeb.Account.PairedAgent
  alias RegentsWeb.Keyfleet.AgentTools.Influencer.Answer

  def redirect_legacy(conn, params) do
    rest =
      params
      |> Map.get("rest", [])
      |> List.wrap()
      |> Enum.reject(&(&1 in ["", ".", ".."]))
      |> Enum.map(fn seg -> URI.encode(seg, &URI.char_unreserved?/1) end)

    base =
      case rest do
        [] -> "/keyfleet/leader"
        segments -> "/keyfleet/leader/" <> Enum.join(segments, "/")
      end

    target =
      if is_binary(conn.query_string) and conn.query_string != "" do
        base <> "?" <> conn.query_string
      else
        base
      end

    conn
    |> put_status(:moved_permanently)
    |> redirect(to: target)
  end

  def index(conn, params) do
    respond(conn, Answer.answer(:fleets_list, params, conn.assigns[:actor]))
  end

  def show(conn, params) do
    conn = maybe_verify_signed_agent(conn)

    if conn.halted do
      conn
    else
      respond(conn, Answer.answer(:fleet_show, params, conn.assigns[:actor]))
    end
  end

  def quote(conn, params) do
    respond(conn, Answer.answer(:quote, params, conn.assigns[:actor]))
  end

  def register(conn, params) do
    conn = maybe_verify_signed_agent(conn)

    if conn.halted do
      conn
    else
      respond(conn, Answer.answer(:register, params, conn.assigns[:actor]))
    end
  end

  def prepare_tx(conn, params) do
    conn = maybe_verify_signed_agent(conn)

    if conn.halted do
      conn
    else
      respond(conn, Answer.answer(:prepare_tx, params, conn.assigns[:actor]))
    end
  end

  # When a caller signs the request with SIWA headers, verify the paired agent
  # so `claimant_wallets` and default wallet/recipient resolution are backed by
  # cryptographic proof rather than client-supplied headers. Unsigned callers
  # remain anonymous (`actor: nil`, `claimant_wallets: []`).
  defp maybe_verify_signed_agent(conn) do
    if Siwa.AgentAuthPlug.signed_request?(conn) do
      PairedAgent.call(conn, [])
    else
      conn
    end
  end

  defp respond(conn, {status, body}) do
    conn
    |> put_status(status)
    |> json(body)
  end
end
