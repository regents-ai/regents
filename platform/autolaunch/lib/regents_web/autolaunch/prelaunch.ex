defmodule RegentsWeb.Autolaunch.Prelaunch do
  @moduledoc false
  @behaviour Plug
  import Plug.Conn
  alias Regents.Autolaunch.Prelaunch

  @opens_soon "Autolaunch opens soon."

  @read_events %{
    RegentsWeb.Autolaunch.HomeLive => ~w(),
    RegentsWeb.Autolaunch.LaunchesLive => ~w(filter load-more retry),
    RegentsWeb.Autolaunch.MarketPageLive =>
      ~w(retry retry_history scrub scrub_now price_handle check_bid trade reload_pool refresh_balances retry_snapshot),
    RegentsWeb.Autolaunch.RegentLive => ~w(reload switch_tab),
    RegentsWeb.Autolaunch.PortfolioLive =>
      ~w(refresh switch_tab scan_wallet open_revoke close_revoke open_rebalance close_rebalance open_repay close_repay dismiss_done),
    RegentsWeb.Autolaunch.CoveredCallsLive =>
      ~w(refresh sell sell_expiry sell_strike sell_suggested bid bid_expiry bid_strike bid_suggested buy sale mode dismiss_done),
    RegentsWeb.Autolaunch.OptionsLive => :all,
    RegentsWeb.Autolaunch.ExposureLive => ~w(refresh tab leg dismiss_done),
    RegentsWeb.Autolaunch.EarnLive => :all,
    RegentsWeb.Autolaunch.TradeLive => :all,
    RegentsWeb.Autolaunch.StockLive => ~w(show_more_pools),
    RegentsWeb.Autolaunch.UpcomingLive => ~w(filter)
  }

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    path = Enum.map(conn.path_info, &URI.decode/1)

    cond do
      not Prelaunch.read_only?() -> conn
      path in [["autolaunch", "create"], ["autolaunch", "agent-business"]] -> refuse(conn, 404)
      open?(conn.method, path) -> conn
      true -> refuse(conn, 503)
    end
  end

  def open?(method, path), do: method in ["GET", "HEAD"] or public_quote?(method, path)

  def refusal,
    do:
      RegentsWeb.Autolaunch.Refusal.new(:service_unavailable, "prelaunch_read_only", @opens_soon)

  defp public_quote?("POST", ["api", "v1", "autolaunch", "auctions", _id, "bid-quote"]), do: true

  defp public_quote?("POST", ["api", "v1", "autolaunch", "covered-calls", _symbol, "quote"]),
    do: Regents.Autolaunch.CoveredCalls.Deployment.enabled?()

  defp public_quote?("POST", ["api", "v1", "autolaunch", "options", "preview"]),
    do: Regents.Autolaunch.Options.Config.enabled?()

  defp public_quote?("POST", ["api", "agent", "v1", "autolaunch", "earn", step])
       when step in ["quote", "steps"],
       do: Regents.Autolaunch.Earn.Catalog.enabled?()

  defp public_quote?("POST", ["api", "v1", "autolaunch", "earn", step])
       when step in ["quote", "steps"],
       do: Regents.Autolaunch.Earn.Catalog.enabled?()

  defp public_quote?("POST", ["api", "v1", "autolaunch", "earn", step, "steps"])
       when step in ["rebalance", "aave-repay"],
       do: Regents.Autolaunch.Earn.Catalog.enabled?()

  defp public_quote?("POST", ["api", "agent", "v1", "autolaunch", "trade", "steps"]),
    do: Regents.Autolaunch.Trade.Catalog.enabled?()

  defp public_quote?("POST", ["api", "v1", "autolaunch", "trade", "steps"]),
    do: Regents.Autolaunch.Trade.Catalog.enabled?()

  defp public_quote?("POST", ["api", "v1", "autolaunch", "wallet", "revoke", "steps"]),
    do: Regents.Autolaunch.Lab.configured?()

  defp public_quote?(_, _), do: false

  # The response type and body are fixed here (a JSON error or the rendered
  # error page); neither comes from the request.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp refuse(conn, status) do
    json? =
      match?(["api" | _], conn.path_info) or
        Enum.any?(get_req_header(conn, "accept"), &String.contains?(&1, "application/json"))

    {type, body} =
      if json? do
        %RegentsWeb.Autolaunch.Refusal{code: code, message: message} = refusal()
        {"application/json", Jason.encode!(RegentsWeb.Autolaunch.ApiError.body(code, message))}
      else
        {"text/html",
         RegentsWeb.ErrorHTML.render("#{status}.html", %{conn: conn})
         |> Phoenix.HTML.Safe.to_iodata()}
      end

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type(type)
    |> send_resp(status, if(conn.method == "HEAD", do: "", else: body))
    |> halt()
  end

  def on_mount(:default, _params, _session, socket) do
    if Prelaunch.read_only?() and socket.view == RegentsWeb.Autolaunch.LaunchBuilderLive do
      {:halt, Phoenix.LiveView.redirect(socket, to: "/autolaunch/app")}
    else
      {:cont,
       Phoenix.LiveView.attach_hook(socket, :prelaunch_read_only, :handle_event, &gate_event/3)}
    end
  end

  defp gate_event(event, _params, socket) do
    allowed = Map.get(@read_events, socket.view, [])

    if not Prelaunch.read_only?() or allowed == :all or event in allowed,
      do: {:cont, socket},
      else: {:halt, socket}
  end
end
