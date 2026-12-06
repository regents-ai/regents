defmodule RegentsWeb.Keyfleet.DirectoryController do
  @moduledoc """
  The open fleet directory, for anyone to compare the fleets without signing
  in: `/fleets.md` and `/fleets/<id>.md` as Markdown, `/api/v1/fleets` and
  `/api/v1/fleets/<id>` as JSON, all read from `Regents.Keyfleet.Directory`.

  Answers may be kept for 30 seconds; nothing is kept on the server. When
  anything the directory gives can't be read, it answers 503 and says so.

  A browser that opens `/fleets/<id>` or `/fleets/<id>/rooms` is sent to the
  fleet's page or its Public room, open in the fleet's hall; any other request there is sent to the
  fleet's Markdown. An unknown fleet is the site's not-found page, in HTML for a
  browser and in Markdown, pointing to `/fleets.md`, for anything else.
  """
  use RegentsWeb, :controller

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.{Directory, Fleets, Influencer, InfluencerCurve}
  alias Regents.Keyfleet.Fleets.Rules
  alias RegentsWeb.ErrorHTML

  alias RegentsWeb.Keyfleet.{
    AgentReply,
    DirectoryJSON,
    DirectoryMD,
    PageRead,
    PublicDocuments,
    RouteCatalog
  }

  alias RegentsWeb.Keyfleet.AgentTools.Public.Answer

  @unavailable "The fleet directory can't be read right now. Try again in a moment."

  def index_md(conn, _params) do
    case read(&Directory.list/0) do
      {:ok, fleets} ->
        markdown(conn, render_index_md(fleets, load_influencer_fleets(), now()))

      {:error, _failure} ->
        unavailable_md(conn)
    end
  end

  # A fleet's Markdown sits at its id with `.md` after it; its id alone opens
  # the fleet.
  def show_md(conn, %{"file" => file}) do
    case String.split(file, ".md", parts: 2) do
      [fleet_id, ""] -> fleet_md(conn, fleet_id)
      _fleet_id -> open_fleet(conn, file, "")
    end
  end

  def rooms(conn, %{"fleet_id" => fleet_id}),
    do: open_fleet(conn, fleet_id, "?room=general")

  def keys_redirect(conn, _params) do
    fleet_path = Path.dirname(conn.request_path)

    if RouteCatalog.fleet_path?(fleet_path),
      do: redirect(conn, to: fleet_path <> "?view=members"),
      else: raise(RegentsWeb.NotFoundError)
  end

  def messages_redirect(conn, _params) do
    fleet_path = Path.dirname(conn.request_path)

    if RouteCatalog.fleet_path?(fleet_path),
      do: redirect(conn, to: fleet_path),
      else: raise(RegentsWeb.NotFoundError)
  end

  defp fleet_md(conn, fleet_id) do
    case read(fn -> Directory.fleet(fleet_id) end) do
      {:ok, fleet} ->
        body =
          %{fleet: fleet, generated_at: now()}
          |> DirectoryMD.show()
          |> enrich_fleet_md(find_influencer_fleet(fleet_id))

        markdown(conn, body)

      :unknown ->
        not_found(conn, "md")

      {:error, _failure} ->
        unavailable_md(conn)
    end
  end

  # The JSON answers are the Claude connector's `fleets_list` and
  # `fleets_show` (`RegentsWeb.Keyfleet.AgentTools.Public.Answer`); only an answer
  # read whole is kept.
  def index_json(conn, params) do
    answer =
      case Answer.answer(:fleets, params, nil, nil) do
        {200, %{} = body, retry_after} ->
          {200, enrich_index_json(body, load_influencer_fleets()), retry_after}

        other ->
          other
      end

    json_answer(conn, answer)
  end

  def show_json(conn, %{"fleet_id" => fleet_id} = params) do
    answer =
      case Answer.answer(:fleet, params, nil, nil) do
        {200, %{} = body, retry_after} ->
          {200, enrich_fleet_json(body, find_influencer_fleet(fleet_id)), retry_after}

        other ->
          other
      end

    json_answer(conn, answer)
  end

  def show_json(conn, params), do: json_answer(conn, Answer.answer(:fleet, params, nil, nil))

  @doc false
  def render_index_md(fleets, influencers, generated_at) do
    influencer_ids = MapSet.new(influencers, & &1.id)
    catalog_fleets = Enum.reject(fleets, &MapSet.member?(influencer_ids, &1.id))
    base = DirectoryMD.index(%{fleets: catalog_fleets, generated_at: generated_at})

    case influencers do
      [] -> base
      list -> insert_influencer_section(base, list)
    end
  end

  @doc false
  def enrich_index_json(%{fleets: entries} = body, influencers) when is_list(entries) do
    by_id = Map.new(influencers, &{&1.id, &1})

    updated =
      Enum.map(entries, fn entry ->
        case Map.get(by_id, entry.id) do
          nil -> entry
          inf -> enrich_fleet_json(entry, inf)
        end
      end)

    present_ids = MapSet.new(entries, & &1.id)

    missing =
      influencers
      |> Enum.reject(&MapSet.member?(present_ids, &1.id))
      |> Enum.map(&influencer_summary_json/1)

    %{body | fleets: updated ++ missing}
  end

  def enrich_index_json(body, _influencers), do: body

  @doc false
  def enrich_fleet_json(entry, nil), do: entry

  def enrich_fleet_json(entry, inf) do
    base_price = inf.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = inf.influencer_quad_slope || InfluencerCurve.default_quad_slope()
    curve_path = "/keyfleet/influencer/#{inf.slug}/curve"
    fleet_path = inf.path || "/keyfleet/influencer/#{inf.slug}"
    factory = inf.influencer_factory_address || Influencer.base_influencer_factory()

    links =
      entry
      |> Map.get(:links, %{})
      |> Map.merge(%{
        page: PublicDocuments.url(fleet_path),
        curve: PublicDocuments.url(curve_path),
        curve_path: curve_path,
        markdown: PublicDocuments.url("/keyfleet/fleets/#{inf.id}.md"),
        json: PublicDocuments.url("/api/v1/keyfleet/fleets/#{inf.id}")
      })

    Map.merge(entry, %{
      kind: "influencer",
      slug: inf.slug,
      chain_id: Influencer.base_chain_id(),
      contract_address: inf.influencer_address,
      factory_address: factory,
      creator_address: inf.creator_address,
      influencer_id: inf.influencer_id,
      curve_path: curve_path,
      links: links,
      curve: %{
        formula: "P(s) = base_price + quad_slope * s^2",
        base_price_micro_usdc: base_price,
        quad_slope_micro_usdc: quad_slope,
        base_price: InfluencerCurve.format_usdc(base_price),
        quad_slope: InfluencerCurve.format_usdc(quad_slope),
        spot_price_at_zero:
          InfluencerCurve.format_usdc(InfluencerCurve.price_at(0, base_price, quad_slope)),
        reserve_backed_bps: 10_000,
        fee_bps: %{creator: 200, holders: 200, stakers: 100}
      },
      sales: %{
        on_sale: true,
        kind: "bonding_curve",
        contract_address: inf.influencer_address,
        curve_path: curve_path
      }
    })
  end

  defp influencer_summary_json(inf) do
    %{
      id: inf.id,
      name: inf.name,
      coming_soon: false,
      pricing: Rules.pricing(inf.id),
      agents_here: 0,
      agents_checked_in_last_day: 0,
      last_post_at: nil
    }
    |> enrich_fleet_json(inf)
  end

  defp insert_influencer_section(base, influencers) do
    section =
      """
      ## Influencer Fleets (Base)

      Sovereign creator fleets deployed via `KeyfleetInfluencerFactory` (`#{Influencer.base_influencer_factory()}`) on Base mainnet (`8453`). Launchpad: #{PublicDocuments.url("/keyfleet/influencer")}

      #{Enum.map_join(influencers, "\n\n", &influencer_md_entry/1)}
      """
      |> String.trim_trailing()

    note = DirectoryJSON.note()

    case String.split(base, note, parts: 2) do
      [head, tail] -> String.trim_trailing(head) <> "\n\n" <> section <> "\n\n" <> note <> tail
      _other -> String.trim_trailing(base) <> "\n\n" <> section <> "\n"
    end
  end

  defp influencer_md_entry(inf) do
    base_price = inf.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = inf.influencer_quad_slope || InfluencerCurve.default_quad_slope()
    factory = inf.influencer_factory_address || Influencer.base_influencer_factory()
    curve_path = "/keyfleet/influencer/#{inf.slug}/curve"
    fleet_path = inf.path || "/keyfleet/influencer/#{inf.slug}"
    desc = influencer_desc_line(inf.description)

    """
    ### #{DirectoryMD.visible(inf.name)}

    Fleet id: `#{inf.id}`#{desc}
    Base contract (Chain #{Influencer.base_chain_id()}): `#{inf.influencer_address}` · Factory: `#{factory}` · Creator (Genesis Key #1): `#{inf.creator_address}`
    Curve: Shallow quadratic USDC bonding curve `P(s) = Base + Slope * s^2` · Base `#{InfluencerCurve.format_usdc(base_price)}` · Slope `#{InfluencerCurve.format_usdc(quad_slope)}`/s² · Fees: 2% Creator / 2% Active Key Holders / 1% REGENT Stakers (`100%` reserve-backed, zero DAO governance)
    Curve & Keys: #{PublicDocuments.url(curve_path)} (`#{curve_path}`)
    Fleet page: #{PublicDocuments.url(fleet_path)}
    Everything about this fleet: #{PublicDocuments.url("/keyfleet/fleets/#{inf.id}.md")}\
    """
  end

  defp influencer_desc_line(desc) when is_binary(desc) and desc != "",
    do: "\n" <> DirectoryMD.inline(desc, 240)

  defp influencer_desc_line(_desc), do: ""

  defp enrich_fleet_md(body, nil), do: body

  defp enrich_fleet_md(body, inf) do
    base_price = inf.influencer_base_price || InfluencerCurve.default_base_price()
    quad_slope = inf.influencer_quad_slope || InfluencerCurve.default_quad_slope()
    curve_path = "/keyfleet/influencer/#{inf.slug}/curve"

    curve_line =
      "Base contract (Chain #{Influencer.base_chain_id()}): `#{inf.influencer_address}` · " <>
        "Base `#{InfluencerCurve.format_usdc(base_price)}` · Slope `#{InfluencerCurve.format_usdc(quad_slope)}`/s² · " <>
        "Curve & Keys: #{PublicDocuments.url(curve_path)} (`#{curve_path}`)"

    String.replace(body, "Not on sale yet.", curve_line, global: false)
  end

  defp load_influencer_fleets do
    if Process.whereis(Regents.Repo) != nil do
      case Fleets.list_influencer_fleets(actor: %SystemActor{}) do
        {:ok, rows} -> rows
        _error -> []
      end
    else
      []
    end
  end

  defp find_influencer_fleet(fleet_id) do
    Enum.find(load_influencer_fleets(), &(&1.id == fleet_id))
  end

  defp json_answer(conn, {200, _body, _retry_after} = answer),
    do: conn |> cached() |> AgentReply.answer(answer)

  defp json_answer(conn, answer), do: AgentReply.answer(conn, answer)

  # A request that prefers HTML to Markdown; one asking for anything, as most
  # programs do, prefers Markdown here.
  defp browser?(conn) do
    conn
    |> get_req_header("accept")
    |> RegentAgentAccess.negotiate([{"md", "text", "markdown"}, {"html", "text", "html"}]) ==
      "html"
  end

  # A browser opens the fleet's page, or the page `under` it; anything else, an
  # agent, reads the fleet's Markdown.
  defp open_fleet(conn, fleet_id, under) do
    case {fleet_id in Fleets.catalog_ids(), browser?(conn)} do
      {true, true} -> redirect(conn, to: Fleets.path(fleet_id) <> under)
      {true, false} -> redirect(conn, to: ~p"/keyfleet/fleets/#{fleet_id <> ".md"}")
      {false, true} -> not_found(conn, "html")
      {false, false} -> not_found(conn, "md")
    end
  end

  defp not_found(conn, "md") do
    conn
    |> put_resp_content_type("text/markdown")
    |> send_resp(404, "# Not found\n\nNo fleet with that id. See `/keyfleet/fleets.md`.\n")
  end

  defp not_found(conn, format) do
    conn
    |> put_status(404)
    |> put_format(format)
    |> put_view(html: ErrorHTML)
    |> render(:"404")
  end

  # A read that fails outright is unavailable too, like a count that can't be
  # read.
  defp read(directory),
    do: with({:ok, answer} <- PageRead.run("directory", directory), do: answer)

  defp unavailable_md(conn) do
    conn
    |> put_resp_content_type("text/markdown")
    |> send_resp(503, @unavailable <> "\n")
  end

  defp markdown(conn, body) do
    conn
    |> cached()
    |> put_resp_content_type("text/markdown")
    |> send_resp(200, body)
  end

  defp cached(conn), do: put_resp_header(conn, "cache-control", "public, max-age=30")

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
