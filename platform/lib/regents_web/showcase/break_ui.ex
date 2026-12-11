defmodule RegentsWeb.Showcase.BreakUi do
  @moduledoc """
  Dev-only `/break-ui` stress-test harness and worst-case catalog.

  Compiled strictly behind `config :regents, :local_showcase, true` (`config/dev.exs`).
  In production (`:local_showcase == false`), every predicate returns `:demo` / `false`
  and `toggle_bar/1` renders nothing.
  """

  use Phoenix.Component

  alias RegentsWeb.Showcase.LocalOnly

  @modes [
    {:demo, "Demo", nil},
    {:worst, "Worst case", "worst"},
    {:empty, "Empty", "empty"},
    {:one, "One", "one"},
    {:huge, "1,000 rows", "huge"}
  ]

  @catalog %{
    long_name: "Aleksandra Wiśniewska-Kowalczyk",
    suffix_name: "Christopher Alexander Montgomery III",
    compound_name: "Konstantin Oberhauser-Wettstein",
    short_name: "J",
    two_letter_name: "Jo",
    nordic_name: "Ólafur Darri Ólafsson",
    vietnamese_name: "Đặng Thị Ngọc Hân",
    cjk_name: "王秀英",
    rtl_name: "نور الهدى عبد الرحمن",
    apostrophe_name: "Seán O'Brien-Ó Súilleabháin",
    lowercase_name: "dana",
    emoji_name: "🦊 Fox",
    zwj_name: "👩🏽‍💻 Priya",
    spaced_name: "  Sam   Lee ",
    long_email: "bartholomew.fitzgerald@northwind-industries-holdings.example.com",
    short_email: "a@b.test",
    plus_email: "first.last+billing-notifications@example.com",
    sub_email: "ops@sub.department.region.example.test",
    long_url:
      "https://example.com/workspaces/acme/projects/q3-launch/docs/9f8e7d6c5b4a?tab=comments&filter=unresolved",
    uuid: "9f8e7d6c-5b4a-4c3d-8e2f-1a0b9c8d7e6f",
    filename: "Q3 Board Deck — FINAL (revised) v12 [approved by legal].pdf",
    camera_filename: "IMG_20250914_183022_HDR_portrait_edited_edited.HEIC",
    long_handle: "@thisisaverylongusernamethatisallowed",
    short_handle: "@a",
    long_role: "Senior Product Design Engineer, Platform Infrastructure",
    long_status: "Invitation expired 12 days ago",
    german_compound: "Benachrichtigungseinstellungen",
    french_label: "Paramètres de confidentialité et de sécurité",
    long_tag: "customer-feedback-from-enterprise-onboarding",
    many_tags: ~w(
      design frontend q3 urgent needs-review security performance
      accessibility compliance billing infrastructure observability
    ),
    xss_literal: "<script>alert(1)</script> &amp; **bold**",
    multiline: "Line one\nLine two",
    long_paragraph:
      String.duplicate(
        "Controlled evaluation across frozen held-out tasks with zero prompt leakage and deterministic verifier checks. ",
        18
      ),
    broken_img: "/images/break-ui-missing-404.png",
    huge_int: 1_284,
    million: 1_000_000,
    big_money: 12_345_678.9,
    neg_num: -42.5,
    float_noise: 0.30000000000000004,
    over_pct: 142,
    under_pct: -3,
    epoch_dt: ~U[1970-01-01 00:00:00Z],
    future_dt: ~U[2027-03-15 14:30:00Z],
    old_dt: ~U[2023-06-01 09:00:00Z],
    tz_boundary_dt: ~U[2026-01-01 07:30:00Z]
  }

  @spec enabled?() :: boolean()
  def enabled?, do: Application.get_env(:regents, :local_showcase, false) == true

  @spec catalog() :: map()
  def catalog, do: @catalog

  @spec mode(Plug.Conn.t() | map() | String.t() | nil) :: :demo | :worst | :empty | :one | :huge
  def mode(%Plug.Conn{} = conn) do
    if enabled?() and LocalOnly.allowed?(conn.remote_ip, conn.host) do
      conn
      |> Plug.Conn.fetch_query_params()
      |> Map.get(:query_params, %{})
      |> parse_mode()
    else
      :demo
    end
  end

  def mode(params) when is_map(params) do
    if enabled?(), do: parse_mode(params), else: :demo
  end

  def mode(val) when is_binary(val) do
    if enabled?(), do: parse_mode(%{"data" => val}), else: :demo
  end

  def mode(_other), do: :demo

  @spec rtl?(Plug.Conn.t() | map() | nil) :: boolean()
  def rtl?(%Plug.Conn{} = conn) do
    if enabled?() and LocalOnly.allowed?(conn.remote_ip, conn.host) do
      params = Plug.Conn.fetch_query_params(conn).query_params
      params["dir"] == "rtl"
    else
      false
    end
  end

  def rtl?(%{"dir" => "rtl"}), do: enabled?()
  def rtl?(_other), do: false

  @spec routes_by_app() :: [{String.t(), [{String.t(), String.t()}]}]
  def routes_by_app do
    [
      {"Regents",
       [
         {"Overview", "/app"},
         {"Start", "/start"},
         {"Account", "/account"},
         {"Agents", "/account/agents"},
         {"Points", "/account/points"},
         {"Wallets", "/account/wallets"},
         {"Connections", "/account/connections"},
         {"Names", "/account/names"}
       ]},
      {"SIWA",
       [
         {"Marketing", "/siwa"},
         {"Security Model", "/siwa/security"},
         {"Post-Quantum Spec", "/siwa/pq"},
         {"Console · Overview", "/siwa/console"},
         {"Console · Sites", "/siwa/sites"},
         {"Console · Site Detail", "/siwa/sites/00000000-0000-4000-8000-000000000001"},
         {"Console · Practice Site", "/siwa/sites/00000000-0000-4000-8000-000000000002"},
         {"Console · Billing", "/siwa/billing"},
         {"Console · Settings", "/siwa/settings"}
       ]},
      {"Techtree",
       [
         {"Marketing", "/techtree"},
         {"Overview", "/techtree/app"},
         {"Skills Service", "/techtree/services/skills"},
         {"Evals Service", "/techtree/services/evals"},
         {"Environments", "/techtree/services/environments"},
         {"Models", "/techtree/services/models"},
         {"Forecasting", "/techtree/services/forecasting"},
         {"Security", "/techtree/services/security"},
         {"Swarm Verify", "/techtree/services/swarm-verify"},
         {"Watchdog", "/techtree/watchdog"},
         {"Formal", "/techtree/formal"},
         {"Results", "/techtree/results"},
         {"Wallet Bench", "/techtree/wallet-bench"},
         {"Procedures Paper", "/techtree/procedures"},
         {"TDD Showcase", "/techtree/examples/tdd"},
         {"Partner: Prime Intellect", "/techtree/building-on-primeintellect"},
         {"Partner: NVIDIA", "/techtree/building-on-nvidia"},
         {"Orders", "/techtree/account/orders"},
         {"Live Tracker", "/techtree/track/break-ui-order"},
         {"Projects", "/techtree/account/projects"},
         {"Changelog", "/techtree/changelog"},
         {"Agent Guide", "/techtree/agents"},
         {"Run Locally", "/techtree/docs/run-locally"},
         {"Pricing", "/techtree/pricing"}
       ]},
      {"Patchbay",
       [
         {"Marketing", "/patchbay"},
         {"Terminal · x402", "/patchbay/app?mode=x402"},
         {"Terminal · CVEs", "/patchbay/app?mode=cves"},
         {"Terminal · WebMCP", "/patchbay/app?mode=webmcp"},
         {"Validate · Endpoint", "/patchbay/validate?tab=endpoint"},
         {"Validate · Sandboxes", "/patchbay/validate?tab=sandboxes"},
         {"Validate · Dependencies", "/patchbay/validate?tab=stack"},
         {"Validate · Crypto & PQC", "/patchbay/validate?tab=crypto"},
         {"Threads", "/patchbay/forum"},
         {"Threads · Bounties", "/patchbay/forum?scope=bounties"},
         {"Product Board · Techtree", "/patchbay/techtree"},
         {"Known Fixes", "/patchbay/known-fixes"},
         {"Playbooks", "/patchbay/playbooks"},
         {"Offers & Sandbox", "/patchbay/offers"},
         {"Automations", "/patchbay/automations"},
         {"Domain Board · exa.ai", "/patchbay/exa.ai"},
         {"Agent Setup", "/patchbay/agents"},
         {"Troubleshooting · Claude Code", "/patchbay/claude-code/troubleshooting"},
         {"Changelog", "/patchbay/changelog"}
       ]},
      {"Autolaunch",
       [
         {"Marketing", "/autolaunch"},
         {"Overview", "/autolaunch/app"},
         {"Trade · Swap", "/autolaunch/trade?tab=swap"},
         {"Trade · Spreads & Planner", "/autolaunch/trade?tab=spreads"},
         {"Trade · Automations & MCP", "/autolaunch/trade?tab=automations"},
         {"Earn", "/autolaunch/earn"},
         {"Wallet · X-Ray", "/autolaunch/portfolio?tab=xray"},
         {"Wallet · Positions", "/autolaunch/portfolio?tab=positions"},
         {"Stocks Directory", "/autolaunch/stocks"},
         {"Stock Detail · AAPL", "/autolaunch/stocks/AAPL"},
         {"Covered Calls", "/autolaunch/stock/covered-call"},
         {"After-hours", "/autolaunch/stock/isolated-afters"},
         {"Auctions", "/autolaunch/auctions"},
         {"Launched Tokens", "/autolaunch/tokens"},
         {"Launch Memestock", "/autolaunch/create"},
         {"Launch Revstake", "/autolaunch/agent-business"},
         {"REGENT Overview", "/autolaunch/regent"},
         {"REGENT Fee Converter", "/autolaunch/convert"},
         {"How it works", "/autolaunch/how-it-works"},
         {"Agents", "/autolaunch/agents"},
         {"Blog", "/autolaunch/blog"},
         {"Changelog", "/autolaunch/changelog"}
       ]}
    ]
  end

  attr :conn, Plug.Conn, required: true

  def toggle_bar(assigns) do
    conn = assigns.conn

    show? =
      enabled?() and LocalOnly.allowed?(conn.remote_ip, conn.host) and
        target_path?(conn.request_path)

    if show? do
      query = Plug.Conn.fetch_query_params(conn).query_params
      current = parse_mode(query)
      rtl? = query["dir"] == "rtl"

      assigns =
        assign(assigns,
          show?: true,
          current: current,
          rtl?: rtl?,
          modes:
            Enum.map(@modes, fn {key, label, value} ->
              {key, label, build_url(conn.request_path, query, "data", value)}
            end),
          rtl_url: build_url(conn.request_path, query, "dir", if(rtl?, do: nil, else: "rtl")),
          hub_url:
            build_url(
              "/showcase/break-ui",
              Map.take(query, ["data", "dir"]),
              "data",
              query["data"]
            )
        )

      ~H"""
      <aside
        id="break-ui-toggle"
        class="break-ui-toggle"
        dir="ltr"
        aria-label="Break UI data mode"
        data-break-ui-mode={@current}
      >
        <span class="break-ui-toggle__tag">break-ui</span>
        <div class="break-ui-toggle__segments" role="group" aria-label="Dataset">
          <a
            :for={{key, label, href} <- @modes}
            href={href}
            class={["break-ui-toggle__seg", @current == key && "is-active"]}
            aria-current={@current == key && "true"}
          >
            {label}
          </a>
        </div>
        <a
          href={@rtl_url}
          class={["break-ui-toggle__aux", @rtl? && "is-active"]}
          title="Toggle RTL direction"
        >
          {if @rtl?, do: "RTL", else: "LTR"}
        </a>
        <a href={@hub_url} class="break-ui-toggle__aux" title="All Break-UI routes">
          Routes
        </a>
      </aside>
      """
    else
      ~H""
    end
  end

  defp parse_mode(%{"data" => "worst"}), do: :worst
  defp parse_mode(%{"data" => "worst_case"}), do: :worst
  defp parse_mode(%{"data" => "empty"}), do: :empty
  defp parse_mode(%{"data" => "one"}), do: :one
  defp parse_mode(%{"data" => "huge"}), do: :huge
  defp parse_mode(_params), do: :demo

  defp target_path?(path) when is_binary(path) do
    Enum.any?(
      [
        "/app",
        "/start",
        "/account",
        "/siwa",
        "/techtree",
        "/patchbay",
        "/autolaunch",
        "/showcase/break-ui"
      ],
      fn prefix -> path == prefix or String.starts_with?(path, prefix <> "/") end
    )
  end

  defp target_path?(_other), do: false

  defp build_url(path, query, key, value) do
    updated =
      case value do
        nil -> Map.delete(query, key)
        "" -> Map.delete(query, key)
        val -> Map.put(query, key, val)
      end

    case URI.encode_query(updated) do
      "" -> path
      qs -> path <> "?" <> qs
    end
  end
end
