defmodule RegentsWeb.Account.TechtreeOrdersController do
  @moduledoc """
  Unified Privy-authenticated Techtree Uplift orders and verified `.tar.gz`
  package download controller serving every Regents client surface:

  - `GET /api/v1/account/techtree/orders`:
    Lists the Privy user's Techtree uplift orders (account-bound AND
    wallet-matched Base x402 / Tempo MPP / Arc / Stripe orders). Authenticates
    via Cloak Desktop device token (`Authorization: Bearer <deviceSessionToken>`),
    Regents Mobile Privy tokens (`Authorization: Bearer <access>` + optional
    `Privy-Id-Token`), or browser session.
  - `GET /api/v1/account/techtree/orders/:id/package`:
    Streams the verified `.tar.gz` deliverable with `X-Package-SHA256` and
    `Content-Disposition: attachment` for Cloak (macOS, Windows, Linux) and
    Regents Mobile (iOS, Android).
  - `GET /techtree/account/orders/:id/package`:
    Same-origin browser download for signed-in Privy users on `regents.sh/account`
    and `/techtree/account/orders`.
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{LiveTelemetry, Order}
  alias RegentsWeb.Cloak.Auth
  alias RegentsWeb.Techtree.{Outage, ProjectPackageController}

  @api_auth_modes [:privy_pair, :device_token, :privy_bearer]

  def index(conn, _params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, @api_auth_modes) do
      {:ok, %{account: account}} -> serve_orders_index(conn, account)
      {:error, reason} -> Auth.send_auth_error(conn, reason)
    end
  end

  defp serve_orders_index(conn, account) do
    case Outage.read(fn -> Factory.list_account_orders(account) end) do
      {:ok, {:ok, orders}} ->
        json(conn, %{orders: Enum.map(orders, &serialize_order/1)})

      _ ->
        Auth.send_error(
          conn,
          503,
          "orders_unavailable",
          "Techtree orders are temporarily unavailable."
        )
    end
  end

  def package(conn, %{"id" => id}) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, @api_auth_modes) do
      {:ok, %{account: account}} ->
        serve_api_package(conn, account, id)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def browser_package(%{assigns: %{current_human_account: nil}} = conn, %{"id" => id}),
    do: redirect(conn, to: ~p"/techtree/account/orders/#{id}")

  def browser_package(conn, %{"id" => id}) do
    account = conn.assigns.current_human_account

    case Outage.read(fn -> Factory.load_account_order_package(account, id) end) do
      {:ok, {:ok, deliverable}} ->
        send_verified_package(conn, deliverable)

      {:ok, {:not_delivered, _state}} ->
        redirect(conn, to: ~p"/techtree/account/orders/#{id}")

      :database_down ->
        conn
        |> put_resp_content_type("text/plain", "utf-8")
        |> put_resp_header("cache-control", "no-store")
        |> send_resp(503, "This order package couldn’t be read. Refresh the page to try again.\n")

      _missing ->
        raise RegentsWeb.NotFoundError, "no order package of yours has that id"
    end
  end

  defp serve_api_package(conn, account, id) do
    case Outage.read(fn -> Factory.load_account_order_package(account, id) end) do
      {:ok, {:ok, deliverable}} ->
        send_verified_package(conn, deliverable)

      {:ok, {:not_delivered, state}} ->
        Auth.send_error(
          conn,
          409,
          "package_not_delivered",
          "This order is currently #{state}; its package is not ready to download yet."
        )

      {:ok, :not_found} ->
        Auth.send_error(
          conn,
          404,
          "order_not_found",
          "No Techtree order of yours matches that id."
        )

      _ ->
        Auth.send_error(
          conn,
          503,
          "package_unavailable",
          "This order package is temporarily unavailable."
        )
    end
  end

  defp send_verified_package(conn, deliverable) do
    conn
    |> put_resp_header("x-package-sha256", deliverable.package_sha256)
    |> ProjectPackageController.send_package(deliverable)
  end

  @doc false
  @spec serialize_order(Order.t()) :: map()
  def serialize_order(%Order{} = order) do
    summary = LiveTelemetry.summary(order.state, order.live_progress)
    package_ready? = order.state == :delivered and is_binary(order.staged_sha256)

    filename =
      ProjectPackageController.file_name(%{title: order.title || "skill-uplift", id: order.id})

    %{
      id: order.id,
      title: order.title,
      lane: Atom.to_string(order.lane || :skills),
      offer: order.offer,
      state: Atom.to_string(order.state),
      active: Order.active?(order),
      payment_rail: order.payment_rail,
      payer_wallet: order.payer_wallet,
      payment_transaction_hash: order.payment_transaction_hash,
      preferred_model: order.preferred_model,
      stage: summary.stage,
      progress_percent: summary.progress_percent,
      verdict: order.staged_verdict,
      requested_at: iso_or_nil(order.requested_at),
      delivered_at: iso_or_nil(order.delivered_at),
      package_ready: package_ready?,
      package_filename: if(package_ready?, do: filename),
      package_sha256: if(package_ready?, do: order.staged_sha256),
      download_url:
        if(package_ready?,
          do: url(~p"/api/v1/account/techtree/orders/#{order.id}/package")
        ),
      web_download_path: if(package_ready?, do: "/techtree/account/orders/#{order.id}/package"),
      order_url: url(~p"/techtree/account/orders/#{order.id}"),
      fileverse_input_url: order.input_fileverse_url,
      fileverse_output_url: order.output_fileverse_url
    }
  end

  defp iso_or_nil(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp iso_or_nil(_), do: nil
end
