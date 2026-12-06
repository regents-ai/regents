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

  @documents %{
    "/autolaunch/about" => "about",
    "/autolaunch/changelog" => "changelog",
    "/autolaunch/agents" => "agents",
    "/autolaunch/privacy" => "privacy",
    "/autolaunch/terms" => "terms"
  }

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
      {"Regents Autolaunch — Onchain Stock Offerings, Covered Calls, Earn & Base/Robinhood Trade",
       "Onchain stock offerings and AI finance on Base and Robinhood Chain: Memestock and Revstake auctions, Covered Calls, Isolated After-Hours Exposure, Multi-Protocol Earn, and Base to Robinhood stock trading."},
    "/autolaunch/app" =>
      {"Markets, Stocks, Covered Calls & Auctions · Regents Autolaunch",
       "Explore live Base and Robinhood Chain tokenized stocks, covered calls, multi-protocol Earn vaults, cross-chain spreads, and Uniswap v4 token auctions on Regents Autolaunch."},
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
    "/autolaunch/privacy" =>
      {"Privacy Policy", "How Regents Labs handles information on Autolaunch."},
    "/autolaunch/terms" => {"Terms of Use", "Terms governing use of Autolaunch."},
    "/autolaunch/create" =>
      {"Create Memestock", "Launch a Memestock token auction on Base or Robinhood Chain."},
    "/autolaunch/agent-business" =>
      {"Launch Revstake", "Launch a Revstake AI agent token auction on Base."},
    "/autolaunch/stocks" =>
      {"Stocks",
       "Base and Robinhood Chain tokenized stocks: issuers, contracts, price feeds, pool evidence, and what each one supports on Autolaunch."},
    "/autolaunch/portfolio" =>
      {"Portfolio", "Your Autolaunch bids, claims, refunds, and token positions."},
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
       "Compare live DeFi yield across Aave V3, Morpho, Spark, and Compound III on Base and Robinhood Chain."},
    "/autolaunch/trade" =>
      {"Trade",
       "Aggregate live swap routes across Base DEXs (Uniswap V3, Aerodrome) and 24/7 tokenized stocks on Robinhood Chain."},
    "/autolaunch/blog" => {"Blog", "Articles and announcements from Autolaunch."},
    "/autolaunch/unavailable" =>
      {"Unavailable", "Autolaunch is not available in this jurisdiction."},
    :bid => {"Bid", "Your Autolaunch auction bid status and settlement."},
    :missing_post => {"Post not found", "There is no Autolaunch article at this address."}
  }

  @token_description "A token launched through Autolaunch on Base, to trade and stake."
  @robinhood_token_description "A token launched through Autolaunch on Robinhood Chain, to trade and stake."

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
  def auction_data(_auction, _meta), do: structured_data()
  def token_data(_token, _meta), do: structured_data()

  def document("/autolaunch/agents/" <> slug),
    do: RegentsWeb.Autolaunch.AgentGuides.document("/agents/" <> slug)

  def document("/autolaunch/app"), do: %{markdown: render_app()}
  def document("/autolaunch/how-it-works"), do: %{markdown: render_how_it_works()}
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
    case RegentsWeb.Autolaunch.AgentGuides.document("/agents/" <> slug) do
      nil ->
        raise RegentsWeb.NotFoundError

      _doc ->
        {title, description} = RegentsWeb.Autolaunch.AgentGuides.page("/agents/" <> slug)
        [page_title: title, page_description: description]
    end
  end

  def page(path) do
    case @pages do
      %{^path => {title, description}} -> [page_title: title, page_description: description]
      _other -> raise RegentsWeb.NotFoundError
    end
  end

  def stock_page(stock) do
    {:ok, chain} = Catalog.normalize_chain(stock.chain)
    chain_name = Catalog.chain_name(chain)

    comparison =
      case stock.sibling do
        %{chain: other} ->
          {:ok, sibling_chain} = Catalog.normalize_chain(other)
          "and compare live cross-chain spreads against #{Catalog.chain_name(sibling_chain)}"

        nil ->
          "with live multi-venue quotes"
      end

    [
      page_title: "Trade #{stock.symbol} (#{stock.name}) on #{chain_name}",
      page_description: "Trade #{stock.symbol} on #{chain_name} #{comparison} on Autolaunch."
    ]
  end

  def trade_page(%{"chain" => requested, "sell" => from, "buy" => to}) do
    with {:ok, chain} <- Catalog.normalize_chain(requested),
         {:ok, sell} <- Catalog.find_asset(chain, from),
         {:ok, buy} <- Catalog.find_asset(chain, to),
         true <- sell != buy do
      [
        page_title: "Trade #{sell.symbol} for #{buy.symbol} on #{Catalog.chain_name(chain)}",
        page_description:
          "Compare live quotes for #{sell.symbol} to #{buy.symbol} on #{Catalog.chain_name(chain)} with Autolaunch."
      ]
    else
      _ -> page("/autolaunch/trade")
    end
  end

  def trade_page(_params), do: page("/autolaunch/trade")

  def market_page(:token, name, ticker),
    do: [page_title: "#{market_label(name, ticker)} token", page_description: @token_description]

  def market_page(:robinhood_token, name, ticker),
    do: [
      page_title: "#{market_label(name, ticker)} token",
      page_description: @robinhood_token_description
    ]

  def market_page(:auction, name, ticker),
    do: [
      page_title: "#{market_label(name, ticker)} auction",
      page_description: "A token auction on Autolaunch."
    ]

  def market_page(:robinhood_auction, name, ticker),
    do: [
      page_title: "#{market_label(name, ticker)} auction",
      page_description:
        "An Autolaunch auction on Robinhood Chain: its price, its bids and its time left."
    ]

  def market_page(:stock, name, ticker),
    do: [
      page_title: "#{market_label(name, ticker)} stock",
      page_description: "Onchain stock launches on Autolaunch."
    ]

  def market_page(:auction_not_found),
    do: [page_title: "Auction not found", page_description: "A token auction on Autolaunch."]

  def market_page(:auction_unavailable),
    do: [page_title: "Auction unavailable", page_description: "A token auction on Autolaunch."]

  def market_page(:token_not_found),
    do: [page_title: "Token not found", page_description: @token_description]

  def market_page(:token_unavailable),
    do: [page_title: "Token unavailable", page_description: @token_description]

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

  defp render_page(name, extra \\ []) do
    origin = RegentsWeb.Endpoint.url()
    replace(@page_tpls[name], [{"{{origin}}", origin} | extra])
  end

  defp render_app do
    origin = RegentsWeb.Endpoint.url()

    trade =
      if Catalog.enabled?(),
        do:
          "| Trade and Base ↔ Robinhood spreads | #{origin}/autolaunch/trade | `GET /api/v1/autolaunch/trade/quote`, `GET /api/v1/autolaunch/trade/spreads` |\n",
        else: ""

    earn =
      if Regents.Autolaunch.Earn.Catalog.enabled?(),
        do:
          "| Earn vaults (Aave V3, Morpho, Spark, Compound III) | #{origin}/autolaunch/earn | `GET /api/v1/autolaunch/earn/products` |\n",
        else: ""

    render_page("app", [{"{{trade}}", trade}, {"{{earn}}", earn}])
  end

  defp render_how_it_works, do: render_page("how_it_works", schedule_vars())

  defp render_blog_index do
    origin = RegentsWeb.Endpoint.url()
    posts = format_blog_posts(RegentsWeb.Autolaunch.Blog.all(), origin)
    render_page("blog_index", [{"{{posts}}", posts}])
  end

  defp format_blog_posts([], _origin), do: "- No posts published yet."

  defp format_blog_posts(list, origin),
    do: Enum.map_join(list, "\n", &format_blog_post_line(&1, origin))

  defp format_blog_post_line(post, origin) do
    date = format_blog_date(Map.get(post, :published_at) || Map.get(post, :date))
    summary = format_blog_summary(Map.get(post, :description))
    "- #{date}[#{post.title}](#{origin}/autolaunch/blog/#{post.slug}).#{summary}"
  end

  defp format_blog_date(%Date{} = date), do: Date.to_iso8601(date) <> ": "
  defp format_blog_date(%DateTime{} = dt), do: Date.to_iso8601(DateTime.to_date(dt)) <> ": "
  defp format_blog_date(_other), do: ""
  defp format_blog_summary(text) when is_binary(text) and text != "", do: " #{text}"
  defp format_blog_summary(_other), do: ""

  defp blog_post_markdown(slug) do
    origin = RegentsWeb.Endpoint.url()

    case RegentsWeb.Autolaunch.Blog.get(slug) do
      nil ->
        nil

      post ->
        body =
          Map.get(post, :markdown) || Map.get(post, :body) || Map.get(post, :description) || ""

        %{
          markdown:
            "# #{post.title}\n\n- **Canonical URL:** #{origin}/autolaunch/blog/#{post.slug}\n- **Blog index:** #{origin}/autolaunch/blog\n\n---\n\n#{body}\n"
        }
    end
  end

  defp market_label(name, ticker) do
    name = (name || "") |> to_string() |> String.trim()
    ticker = (ticker || "") |> to_string() |> String.trim()

    cond do
      name == "" -> ticker
      ticker == "" or String.downcase(name) == String.downcase(ticker) -> name
      true -> "#{name} (#{ticker})"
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
      {"{{revstake_auction}}", safe_revstake_auction()},
      {"{{memestock_auction_base}}", safe_memestock_auction(:base)},
      {"{{memestock_auction_robinhood}}", safe_memestock_auction(:robinhood)},
      {"{{memestock_release_base}}", safe_memestock_release(:base)},
      {"{{memestock_release_robinhood}}", safe_memestock_release(:robinhood)}
    ]
  end

  defp safe_revstake_auction do
    LaunchChain.time_estimate(:base, RevstakeLaunchActions.schedule().length)
  rescue
    _ -> "the fixed Base Revstake auction window"
  end

  defp safe_memestock_auction(chain) do
    LaunchChain.time_estimate(chain, LaunchActions.schedule(chain).length)
  rescue
    _ -> "the fixed #{chain} Memestock auction window"
  end

  defp safe_memestock_release(chain) do
    LaunchActions.release(chain)
  rescue
    _ -> "30 days"
  end

  defp interpolate_agent_doc(source) do
    origin = RegentsWeb.PublicDocuments.url("")
    autolaunch = origin <> "/autolaunch"
    read_only? = Regents.Autolaunch.Prelaunch.read_only?()

    subpages =
      for sub <- ~w(how-it-works about privacy terms changelog stocks),
          do: {"{{origin}}/" <> sub, autolaunch <> "/" <> sub}

    replacements =
      subpages ++
        [
          {"{{origin}}", origin},
          {"{{doors}}", @snippets["doors"]},
          {"{{tools}}", @snippets["tools"]},
          {"{{bidding_tools}}",
           if(read_only?,
             do: "While prelaunch read-only mode is active, bidding tools are read-only; ",
             else: "Agents can quote bids and prepare unsigned bid transactions; "
           )},
          {"{{bidding_docs}}",
           if(read_only?,
             do:
               "Prelaunch read-only mode is currently active on this instance; live bidding and launches open at launch.",
             else:
               "Bidding, claiming, launching, and staking transactions are signed by a wallet on Base or Robinhood Chain."
           )},
          {"{{hosted_mcp}}", String.replace(@snippets["hosted_mcp"], "{{origin}}", origin)},
          {"{{claude_connector}}",
           String.replace(@snippets["claude_connector"], "{{origin}}", origin)},
          {"{{read_only}}",
           if(read_only?,
             do: "Prelaunch read-only mode is currently active on this instance.",
             else: "Private draft saves and signed writes are open."
           )},
          {"{{launching_draft}}",
           "Drafts hold your launch configuration until your person reviews and submits the onchain transaction."},
          {"{{covered_calls}}",
           optional(
             Regents.Autolaunch.CoveredCalls.Deployment.enabled?(),
             @snippets["covered_calls"]
           )},
          {"{{exposure}}",
           optional(Regents.Autolaunch.Exposure.Deployment.enabled?(), @snippets["exposure"])},
          {"{{earn}}", optional(Regents.Autolaunch.Earn.Catalog.enabled?(), @snippets["earn"])},
          {"{{trade}}", optional(Catalog.enabled?(), @snippets["trade"])},
          {"{{agent_bids}}", ""},
          {"{{agent_robinhood_bids}}", ""},
          {"{{agent_launches}}", ""},
          {"{{agent_finish}}", ""},
          {"{{agent_staking}}", ""},
          {"{{agent_swaps}}",
           optional(
             not read_only? and Regents.Autolaunch.AgentSwap.enabled?(),
             @snippets["agent_swaps"] <> "\n"
           )},
          {"{{agent_payments}}",
           optional(
             not read_only? and Regents.Autolaunch.AgentPayment.enabled?(),
             @snippets["agent_payments"] <> "\n"
           )}
        ]

    replace(source, replacements)
  end

  defp optional(true, text), do: text <> "\n"
  defp optional(false, _text), do: ""

  defp replace(text, pairs),
    do: Enum.reduce(pairs, text, fn {mark, words}, acc -> String.replace(acc, mark, words) end)

  defp label_cells(%MDEx.Table{nodes: [%MDEx.TableRow{nodes: heads} = head | rows]} = table) do
    labels = Enum.map(heads, &cell_label/1)
    %{table | nodes: [head | Enum.map(rows, &label_row(&1, labels))]}
  end

  defp label_cells(node), do: node

  defp label_row(%MDEx.TableRow{nodes: cells} = row, labels),
    do: %{row | nodes: Enum.zip_with(cells, labels, &%{&1 | nodes: [&2 | &1.nodes]})}

  defp cell_label(%MDEx.TableCell{nodes: nodes}) do
    text = Enum.map_join(nodes, &Map.get(&1, :literal, ""))

    %MDEx.Raw{
      literal:
        "<span>#{text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()}</span>"
    }
  end
end
