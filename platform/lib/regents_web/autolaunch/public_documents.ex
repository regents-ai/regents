defmodule RegentsWeb.Autolaunch.PublicDocuments do
  @moduledoc false
  alias Regents.Autolaunch.LaunchActions, as: RevstakeLaunchActions
  alias Regents.Autolaunch.LaunchChain
  alias Regents.Autolaunch.Stocks.LaunchActions
  alias Regents.Autolaunch.Trade.Catalog

  @directory Application.app_dir(:regents, "priv/autolaunch/public")
  @root_names ~w(about changelog docs agents privacy terms)
  @page_names ~w(app how_it_works covered_calls isolated_afters blog_index regent convert trade earn auctions tokens stocks)
  @snippet_names ~w(hosted_mcp claude_connector covered_calls exposure earn trade agent_swaps agent_payments doors tools)

  for {dir, names} <- [{"", @root_names}, {"pages", @page_names}, {"snippets", @snippet_names}],
      name <- names do
    @external_resource Path.join([@directory, dir, name <> ".md"])
  end

  @sources Map.new(@root_names, &{&1, File.read!(Path.join(@directory, &1 <> ".md"))})
  @page_tpls Map.new(
               @page_names,
               &{&1, File.read!(Path.join([@directory, "pages", &1 <> ".md"])) <> "\n"}
             )
  @snippets Map.new(
              @snippet_names,
              &{&1, File.read!(Path.join([@directory, "snippets", &1 <> ".md"])) |> String.trim()}
            )

  @documents Map.new(~w(about changelog agents privacy terms), &{"/autolaunch/#{&1}", &1})
  @static_pages %{
    "/autolaunch/stock/covered-call" => "covered_calls",
    "/autolaunch/stock/isolated-afters" => "isolated_afters",
    "/autolaunch/regent" => "regent",
    "/autolaunch/convert" => "convert",
    "/autolaunch/auctions" => "auctions",
    "/autolaunch/tokens" => "tokens",
    "/autolaunch/stocks" => "stocks"
  }

  @pages %{
    "/autolaunch" =>
      {"Autolaunch",
       "Onchain stock offerings and AI finance on Base and Robinhood Chain: Memestock and Revstake auctions, Covered Calls, Isolated After-Hours Exposure, Multi-Protocol Earn, and Base to Robinhood stock trading."},
    "/autolaunch/app" =>
      {"App",
       "The AiFi home for all onchain stocks on Base and Robinhood. Browse stocks, compare prices and explore stock strategies."},
    "/autolaunch/how-it-works" =>
      {"How it works",
       "How the auction works, and the supply, trading fees and staking rewards for every Autolaunch token."},
    "/autolaunch/auctions" =>
      {"Auctions", "Every Revstake and Memestock auction on Autolaunch, live and graduated."},
    "/autolaunch/tokens" =>
      {"Tokens", "Every token launched through Autolaunch, on Base and Robinhood Chain."},
    "/autolaunch/about" =>
      {"About",
       "What Autolaunch does, how it differs, who uses it, the team behind it, key facts, common questions and how to reach us."},
    "/autolaunch/changelog" =>
      {"Changelog", "What changed on Regents Autolaunch for people and agents, newest first."},
    "/autolaunch/agents" => {"Agents", "Connect your AI agent to Autolaunch."},
    "/autolaunch/privacy" => {"Privacy", "How Regents Labs handles information on Autolaunch."},
    "/autolaunch/terms" => {"Terms", "Terms governing use of Autolaunch."},
    "/autolaunch/create" =>
      {"Create", "Launch a Memestock token auction on Base or Robinhood Chain."},
    "/autolaunch/agent-business" =>
      {"Revstake", "Launch a Revstake AI agent token auction on Base."},
    "/autolaunch/stocks" =>
      {"Stocks",
       "Base and Robinhood Chain tokenized stocks: issuers, contracts, price feeds, pool evidence, and what each one supports on Autolaunch."},
    "/autolaunch/portfolio" =>
      {"Portfolio",
       "Zero-login Base Wallet X-Ray (spot balances, 23 Earn vaults, Aave V3 Health Factor, token approvals, 1-click revoke, yield rebalance, and debt repay) plus your Autolaunch bids and holdings."},
    "/autolaunch/regent" =>
      {"REGENT", "How REGENT connects to Autolaunch launches and staking rewards."},
    "/autolaunch/convert" => {"Convert fees", "Convert accumulated launch fees into REGENT."},
    "/autolaunch/stock/covered-call" =>
      {"Covered Calls",
       "Weekly onchain covered calls on Base stock tokens, settled in USDC with a 24-hour exercise window."},
    "/autolaunch/stock/isolated-afters" =>
      {"Isolated After-Hours Exposure",
       "Split a Base stock token into After-hours and Market-hours tokens priced from Chainlink at each open and close."},
    "/autolaunch/earn" =>
      {"Earn",
       "Compare live DeFi yield (base + reward APR) across 23 Base vaults (Aave V3, Morpho, Spark, Compound III, Fluid) and Robinhood Chain Morpho vaults."},
    "/autolaunch/trade" =>
      {"Trade",
       "Explore stock strategies, swaps, cross-chain spreads, automations and launches on Base and Robinhood Chain."},
    "/autolaunch/options" =>
      {"Options",
       "Compare Base covered calls and cash-secured puts across venues and inspect existing " <>
         "positions and deadlines in a read-only preview."},
    "/autolaunch/blog" => {"Blog", "Articles and announcements from Autolaunch."},
    "/autolaunch/unavailable" =>
      {"Unavailable", "Autolaunch is not available in this jurisdiction."},
    :bid => {"Bid", "Your Autolaunch auction bid status and settlement."},
    :missing_post => {"Post not found", "There is no Autolaunch article at this address."}
  }

  @token_desc "A token launched through Autolaunch on Base, to trade and stake."
  @auction_desc "A token auction on Autolaunch."
  @market_kinds %{
    token: {"token", @token_desc},
    robinhood_token:
      {"token", "A token launched through Autolaunch on Robinhood Chain, to trade and stake."},
    auction: {"auction", @auction_desc},
    robinhood_auction:
      {"auction",
       "An Autolaunch auction on Robinhood Chain: its price, its bids and its time left."},
    stock: {"stock", "Onchain stock launches on Autolaunch."}
  }
  @market_states %{
    auction_not_found: {"Auction not found", @auction_desc},
    auction_unavailable: {"Auction unavailable", @auction_desc},
    token_not_found: {"Token not found", @token_desc},
    token_unavailable: {"Token unavailable", @token_desc}
  }

  @sanitize [
    tags: ~w(h1 h2 h3 p ul ol li strong em a code pre br table thead tbody tr th td span),
    tag_attributes: %{"a" => ["href"]},
    generic_attributes: [],
    url_schemes: ~w(http https mailto),
    url_relative: :deny,
    link_rel: "noopener noreferrer",
    set_tag_attribute_values: %{
      "table" => %{"role" => "table"},
      "thead" => %{"role" => "rowgroup"},
      "tbody" => %{"role" => "rowgroup"},
      "tr" => %{"role" => "row"},
      "th" => %{"role" => "columnheader"},
      "td" => %{"role" => "cell"},
      "span" => %{"aria-hidden" => "true"}
    }
  ]
  @markdown [extension: [table: true, inline_code_attributes: false]]

  def url(path), do: RegentsWeb.Endpoint.url() <> path
  def markdown?(path), do: path in paths()
  def structured_data, do: RegentsWeb.PublicDocuments.structured_data("/autolaunch")
  def skill_guide, do: RegentsWeb.PublicDocuments.skill()
  def auction_data(_, _), do: structured_data()
  def token_data(_, _), do: structured_data()

  def document("/autolaunch/agents/" <> slug),
    do: RegentsWeb.Autolaunch.AgentGuides.document("/agents/" <> slug)

  def document("/autolaunch/app"), do: %{markdown: render_app()}

  def document("/autolaunch/how-it-works"),
    do: %{markdown: render_page("how_it_works", schedule_vars())}

  def document("/autolaunch/blog"), do: %{markdown: render_blog_index()}
  def document("/autolaunch/blog/" <> slug), do: blog_post_markdown(slug)

  def document("/autolaunch/trade"),
    do: if(Catalog.enabled?(), do: %{markdown: render_page("trade")})

  def document("/autolaunch/earn"),
    do: if(Regents.Autolaunch.Earn.Catalog.enabled?(), do: %{markdown: render_page("earn")})

  def document(path) do
    cond do
      name = @static_pages[path] -> %{markdown: render_page(name)}
      name = @documents[path] -> %{markdown: markdown(name)}
      true -> nil
    end
  end

  def paths do
    blog_paths = Enum.map(RegentsWeb.Autolaunch.Blog.all(), &("/autolaunch/blog/" <> &1.slug))

    Map.keys(@documents) ++
      Map.keys(@static_pages) ++
      ~w(/autolaunch/app /autolaunch/how-it-works /autolaunch/blog) ++
      blog_paths ++ market_paths()
  end

  def market_paths do
    for {path, true} <- [
          {"/autolaunch/trade", Catalog.enabled?()},
          {"/autolaunch/earn", Regents.Autolaunch.Earn.Catalog.enabled?()}
        ],
        do: path
  end

  def page("/autolaunch/agents/" <> slug) do
    if RegentsWeb.Autolaunch.AgentGuides.document("/agents/" <> slug) do
      {title, description} = RegentsWeb.Autolaunch.AgentGuides.page("/agents/" <> slug)
      [page_title: title, page_description: description]
    else
      raise RegentsWeb.NotFoundError
    end
  end

  def page(path) do
    case @pages do
      %{^path => {t, d}} -> [page_title: t, page_description: d]
      _ -> raise RegentsWeb.NotFoundError
    end
  end

  def stock_page(stock) do
    {:ok, chain} = Catalog.normalize_chain(stock.chain)
    chain_name = Catalog.chain_name(chain)

    comparison =
      with %{chain: other} <- stock.sibling,
           {:ok, sc} <- Catalog.normalize_chain(other) do
        "and compare live cross-chain spreads against #{Catalog.chain_name(sc)}"
      else
        _ -> "with live multi-venue quotes"
      end

    [
      page_title: "Trade #{stock.symbol} (#{stock.name}) on #{chain_name}",
      page_description: "Trade #{stock.symbol} on #{chain_name} #{comparison} on Autolaunch."
    ]
  end

  def trade_page(%{"chain" => req, "sell" => from, "buy" => to}) do
    with {:ok, ch} <- Catalog.normalize_chain(req),
         {:ok, sell} <- Catalog.find_asset(ch, from),
         {:ok, buy} <- Catalog.find_asset(ch, to),
         true <- sell != buy do
      cn = Catalog.chain_name(ch)

      [
        page_title: "Trade #{sell.symbol} for #{buy.symbol} on #{cn}",
        page_description:
          "Compare live quotes for #{sell.symbol} to #{buy.symbol} on #{cn} with Autolaunch."
      ]
    else
      _ -> page("/autolaunch/trade")
    end
  end

  def trade_page(_), do: page("/autolaunch/trade")

  def market_page(kind, name, ticker) do
    {noun, desc} = Map.fetch!(@market_kinds, kind)
    [page_title: "#{market_label(name, ticker)} #{noun}", page_description: desc]
  end

  def market_page(state) do
    {title, desc} = Map.fetch!(@market_states, state)
    [page_title: title, page_description: desc]
  end

  def docs_source, do: interpolate_agent_doc(@sources["docs"])
  def docs_markdown, do: markdown("docs")

  # The HTML is MDEx-sanitized from the committed public Markdown.
  # sobelow_skip ["XSS.Raw"]
  def html(markdown) do
    markdown
    |> MDEx.parse_document!(@markdown)
    |> MDEx.traverse_and_update(&label_cells/1)
    |> MDEx.to_html!(@markdown ++ [sanitize: @sanitize])
    |> String.replace(
      ~s(<table role="table">),
      ~s(<div class="document-table" role="region" aria-label="Table" tabindex="0"><table role="table">)
    )
    |> String.replace("</table>", "</table></div>")
    |> Phoenix.HTML.raw()
  end

  defp render_page(name, extra \\ []),
    do: replace(@page_tpls[name], [{"{{origin}}", RegentsWeb.Endpoint.url()} | extra])

  defp render_app do
    o = RegentsWeb.Endpoint.url()

    trade =
      if Catalog.enabled?(),
        do:
          "| Trade and Base ↔ Robinhood spreads | #{o}/autolaunch/trade | `GET /api/v1/autolaunch/trade/quote`, `GET /api/v1/autolaunch/trade/spreads` |\n",
        else: ""

    earn =
      if Regents.Autolaunch.Earn.Catalog.enabled?(),
        do:
          "| Earn vaults (23 Base vaults: Aave V3, Morpho, Spark, Compound III, Fluid + Robinhood) | #{o}/autolaunch/earn | `GET /api/v1/autolaunch/earn/products` |\n",
        else: ""

    options =
      if Regents.Autolaunch.Options.Config.enabled?(),
        do:
          "| Compare options and track positions | #{o}/autolaunch/options | `GET /api/v1/autolaunch/options/markets` |\n",
        else: ""

    render_page("app", [{"{{trade}}", trade}, {"{{earn}}", earn}, {"{{options}}", options}])
  end

  defp render_blog_index do
    origin = RegentsWeb.Endpoint.url()

    posts =
      case RegentsWeb.Autolaunch.Blog.all() do
        [] -> "- No posts published yet."
        list -> Enum.map_join(list, "\n", &blog_line(&1, origin))
      end

    render_page("blog_index", [{"{{posts}}", posts}])
  end

  defp blog_line(p, origin) do
    date = blog_date(Map.get(p, :published_at) || Map.get(p, :date))
    d = Map.get(p, :description)
    sum = if is_binary(d) and d != "", do: " #{d}", else: ""
    "- #{date}[#{p.title}](#{origin}/autolaunch/blog/#{p.slug}).#{sum}"
  end

  defp blog_date(%Date{} = d), do: Date.to_iso8601(d) <> ": "
  defp blog_date(%DateTime{} = dt), do: Date.to_iso8601(DateTime.to_date(dt)) <> ": "
  defp blog_date(_), do: ""

  defp blog_post_markdown(slug) do
    if p = RegentsWeb.Autolaunch.Blog.get(slug) do
      o = RegentsWeb.Endpoint.url()
      body = Map.get(p, :markdown) || Map.get(p, :body) || Map.get(p, :description) || ""

      %{
        markdown:
          "# #{p.title}\n\n- **Canonical URL:** #{o}/autolaunch/blog/#{p.slug}\n- **Blog index:** #{o}/autolaunch/blog\n\n---\n\n#{body}\n"
      }
    end
  end

  defp market_label(name, ticker) do
    {n, t} = {String.trim(to_string(name || "")), String.trim(to_string(ticker || ""))}

    cond do
      n == "" -> t
      t == "" or String.downcase(n) == String.downcase(t) -> n
      true -> "#{n} (#{t})"
    end
  end

  defp markdown("about"),
    do:
      replace(@sources["about"], [
        {"{{origin}}", RegentsWeb.PublicDocuments.url("")} | schedule_vars()
      ])

  defp markdown("docs"), do: RegentsWeb.PublicDocuments.strip_excerpt_markers(docs_source())
  defp markdown("agents"), do: interpolate_agent_doc(@sources["agents"])

  defp markdown(name),
    do: String.replace(@sources[name], "{{origin}}", RegentsWeb.PublicDocuments.url(""))

  defp schedule_vars do
    [
      {"{{revstake_auction}}",
       try_or(
         fn -> LaunchChain.time_estimate(:base, RevstakeLaunchActions.schedule().length) end,
         "the fixed Base Revstake auction window"
       )},
      {"{{memestock_auction_base}}", memestock_auction(:base)},
      {"{{memestock_auction_robinhood}}", memestock_auction(:robinhood)},
      {"{{memestock_release_base}}", try_or(fn -> LaunchActions.release(:base) end, "30 days")},
      {"{{memestock_release_robinhood}}",
       try_or(fn -> LaunchActions.release(:robinhood) end, "30 days")}
    ]
  end

  defp memestock_auction(ch),
    do:
      try_or(
        fn -> LaunchChain.time_estimate(ch, LaunchActions.schedule(ch).length) end,
        "the fixed #{ch} Memestock auction window"
      )

  defp try_or(fun, fallback) do
    fun.()
  rescue
    _ -> fallback
  end

  defp interpolate_agent_doc(source) do
    origin = RegentsWeb.PublicDocuments.url("")
    autolaunch = origin <> "/autolaunch"
    ro? = Regents.Autolaunch.Prelaunch.read_only?()

    subpages =
      Enum.map(
        ~w(how-it-works about privacy terms changelog stocks),
        &{"{{origin}}/#{&1}", "#{autolaunch}/#{&1}"}
      )

    empties = Enum.map(~w(bids robinhood_bids launches finish staking), &{"{{agent_#{&1}}}", ""})
    snips = agent_snippets(ro?)

    replace(
      source,
      subpages ++
        empties ++
        snips ++
        [
          {"{{origin}}", origin},
          {"{{doors}}", @snippets["doors"]},
          {"{{tools}}", @snippets["tools"]},
          {"{{hosted_mcp}}", String.replace(@snippets["hosted_mcp"], "{{origin}}", origin)},
          {"{{claude_connector}}",
           String.replace(@snippets["claude_connector"], "{{origin}}", origin)},
          {"{{launching_draft}}",
           "Drafts hold your launch configuration until your person reviews and submits the onchain transaction."}
        ] ++ prelaunch_vars(ro?)
    )
  end

  defp agent_snippets(ro?) do
    [
      {"covered_calls", Regents.Autolaunch.CoveredCalls.Deployment.enabled?(), "\n"},
      {"exposure", Regents.Autolaunch.Exposure.Deployment.enabled?(), "\n"},
      {"earn", Regents.Autolaunch.Earn.Catalog.enabled?(), "\n"},
      {"trade", Catalog.enabled?(), "\n"},
      {"agent_swaps", not ro? and Regents.Autolaunch.AgentSwap.enabled?(), "\n\n"},
      {"agent_payments", not ro? and Regents.Autolaunch.AgentPayment.enabled?(), "\n\n"}
    ]
    |> Enum.map(fn {k, on?, nl} -> {"{{#{k}}}", if(on?, do: @snippets[k] <> nl, else: "")} end)
  end

  defp prelaunch_vars(true),
    do: [
      {"{{bidding_tools}}",
       "While prelaunch read-only mode is active, bidding tools are read-only; "},
      {"{{bidding_docs}}",
       "Prelaunch read-only mode is currently active on this instance; live bidding and launches open at launch."},
      {"{{read_only}}", "Prelaunch read-only mode is currently active on this instance."}
    ]

  defp prelaunch_vars(false),
    do: [
      {"{{bidding_tools}}", "Agents can quote bids and prepare unsigned bid transactions; "},
      {"{{bidding_docs}}",
       "Bidding, claiming, launching, and staking transactions are signed by a wallet on Base or Robinhood Chain."},
      {"{{read_only}}", "Private draft saves and signed writes are open."}
    ]

  defp replace(text, pairs),
    do: Enum.reduce(pairs, text, fn {m, w}, acc -> String.replace(acc, m, w) end)

  defp label_cells(%MDEx.Table{nodes: [%MDEx.TableRow{nodes: heads} = head | rows]} = table) do
    labels = Enum.map(heads, &cell_label/1)
    %{table | nodes: [head | Enum.map(rows, &label_row(&1, labels))]}
  end

  defp label_cells(node), do: node

  defp label_row(%MDEx.TableRow{nodes: cells} = row, labels),
    do: %{row | nodes: Enum.zip_with(cells, labels, &%{&1 | nodes: [&2 | &1.nodes]})}

  defp cell_label(%MDEx.TableCell{nodes: nodes}) do
    text = extract_text(nodes) |> String.trim()

    %MDEx.Raw{
      literal:
        "<span>#{text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()}</span>"
    }
  end

  defp extract_text(nodes) when is_list(nodes), do: Enum.map_join(nodes, &extract_text/1)
  defp extract_text(%{literal: lit}) when is_binary(lit), do: lit
  defp extract_text(%{nodes: children}) when is_list(children), do: extract_text(children)
  defp extract_text(_), do: ""
end
