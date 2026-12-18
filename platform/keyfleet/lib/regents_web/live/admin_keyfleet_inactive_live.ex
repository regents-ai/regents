defmodule RegentsWeb.AdminKeyfleetInactiveLive do
  @moduledoc """
  Admin-only Keyfleet holder activation and outreach cohort view
  (`/admin/keyfleet/inactive`).

  Gated behind `RegentsWeb.ErrorsAdmin` (same admin boundary as `/admin/errors`,
  `/admin/messages`, and `/admin/pictures`). Segments every current Key holder
  by activation state (`no_account`, `needs_agent`, `needs_automation`,
  `paused`, `needs_presence_only`, `active`), surfaces public linked social
  handles (X, Farcaster, GitHub, ENS), provides 1-click personalized outreach
  DM copy, and exports the filtered cohort as CSV.
  """

  use RegentsWeb, :live_view

  alias Regent.Primitives
  alias Regents.Keyfleet.{Fleets, Outreach}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Inactive Key holders",
       page_description: "Admin cohort view for reaching inactive Keyfleet Key holders.",
       fleets: Fleets.catalog(),
       fleet_filter: nil,
       bucket_filter: :inactive,
       cohort: %{summary: empty_summary(), rows: []}
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    fleet_filter = valid_fleet(params["fleet"])
    bucket_filter = Outreach.parse_bucket(params["bucket"])
    cohort = Outreach.cohort(fleet_id: fleet_filter, bucket: bucket_filter)

    {:noreply,
     assign(socket,
       fleet_filter: fleet_filter,
       bucket_filter: bucket_filter,
       cohort: cohort
     )}
  end

  @impl true
  def handle_event("refresh", _params, socket) do
    cohort =
      Outreach.cohort(
        fleet_id: socket.assigns.fleet_filter,
        bucket: socket.assigns.bucket_filter
      )

    {:noreply, assign(socket, :cohort, cohort)}
  end

  @impl true
  def render(assigns) do
    origin = RegentsWeb.Endpoint.url()

    assigns =
      assign(assigns,
        origin: origin,
        csv_path: csv_path(assigns.fleet_filter, assigns.bucket_filter),
        broadcast: Outreach.broadcast_templates(origin, assigns.fleet_filter)
      )

    ~H"""
    <div class="rl-root legal-root rg-sheet rg-frame">
      <main class="admin-outreach">
        <header class="admin-outreach__head">
          <div>
            <p class="kf-activate__kicker">Admin · Keyfleet outreach</p>
            <h1>Key holders</h1>
          </div>
          <div class="kf-activate__actions">
            <a id="admin-outreach-csv" href={@csv_path} class="rg-button rg-button--primary">
              <span class="rg-button__label">Export CSV</span>
            </a>
            <Primitives.button type="button" variant="secondary" phx-click="refresh">
              Refresh
            </Primitives.button>
          </div>
        </header>

        <dl id="admin-outreach-summary" class="kf-activate__stats" aria-label="Holder summary">
          <div>
            <dt>Holders</dt>
            <dd>{@cohort.summary.total_holders}</dd>
          </div>
          <div>
            <dt>Active</dt>
            <dd>{@cohort.summary.active}</dd>
          </div>
          <div>
            <dt>Inactive</dt>
            <dd>{@cohort.summary.inactive}</dd>
          </div>
          <div>
            <dt>Idle Keys</dt>
            <dd>{@cohort.summary.idle_keys} / {@cohort.summary.total_keys}</dd>
          </div>
        </dl>

        <Primitives.disclosure
          id="admin-outreach-broadcast"
          summary="Broadcast post templates (X / Farcaster / Discord)"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div class="kf-activate__card">
            <p class="kf-activate__note">{@broadcast.short_post}</p>
            <div class="kf-activate__actions">
              <Primitives.copy_button id="copy-broadcast-short" text={@broadcast.short_post}>
                Copy X / Farcaster post
              </Primitives.copy_button>
              <Primitives.copy_button
                id="copy-broadcast-community"
                variant="secondary"
                text={@broadcast.community_update}
              >
                Copy Discord / Telegram update
              </Primitives.copy_button>
            </div>
          </div>
        </Primitives.disclosure>

        <nav class="admin-outreach__filters" aria-label="Fleet filter">
          <.link
            patch={filter_path(nil, @bucket_filter)}
            class="kf-activate__fleet-tab"
            aria-current={if is_nil(@fleet_filter), do: "true", else: "false"}
          >
            All fleets
          </.link>
          <.link
            :for={fleet <- @fleets}
            patch={filter_path(fleet.id, @bucket_filter)}
            class="kf-activate__fleet-tab"
            aria-current={if @fleet_filter == fleet.id, do: "true", else: "false"}
          >
            {fleet.name}
          </.link>
        </nav>

        <nav class="admin-outreach__filters" aria-label="Bucket filter">
          <.link
            patch={filter_path(@fleet_filter, :inactive)}
            class="kf-activate__fleet-tab"
            aria-current={if @bucket_filter == :inactive, do: "true", else: "false"}
          >
            All inactive ({@cohort.summary.inactive})
          </.link>
          <.link
            :for={bucket <- Outreach.buckets()}
            patch={filter_path(@fleet_filter, bucket)}
            class="kf-activate__fleet-tab"
            aria-current={if @bucket_filter == bucket, do: "true", else: "false"}
          >
            {Outreach.bucket_label(bucket)} ({Map.get(@cohort.summary.by_bucket, bucket, 0)})
          </.link>
          <.link
            patch={filter_path(@fleet_filter, :all)}
            class="kf-activate__fleet-tab"
            aria-current={if @bucket_filter == :all, do: "true", else: "false"}
          >
            All ({@cohort.summary.total_holders})
          </.link>
        </nav>

        <Primitives.empty_state :if={@cohort.rows == []} title="No holders in this filter">
          Adjust the fleet or bucket filter above to inspect other holders.
        </Primitives.empty_state>

        <div :if={@cohort.rows != []} class="admin-outreach__table-wrap">
          <table id="admin-outreach-table" class="admin-outreach__table">
            <thead>
              <tr>
                <th>Holder</th>
                <th>Handles</th>
                <th>Bucket</th>
                <th>Keys</th>
                <th>Paired agents</th>
                <th>Outreach</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={{row, idx} <- Enum.with_index(@cohort.rows)} id={"holder-row-#{idx}"}>
                <td>
                  <div :if={row.display_name}><bdi>{row.display_name}</bdi></div>
                  <div :if={row.ens_name}><code>{row.ens_name}</code></div>
                  <div>
                    <Primitives.address
                      id={"holder-wallet-#{idx}"}
                      address={row.primary_wallet}
                    />
                  </div>
                </td>
                <td>
                  <div class="admin-outreach__handles">
                    <a
                      :if={row.handles[:x]}
                      href={"https://x.com/#{URI.encode_www_form(row.handles[:x])}"}
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      X: @{row.handles[:x]}
                    </a>
                    <a
                      :if={row.handles[:farcaster]}
                      href={"https://farcaster.xyz/#{URI.encode_www_form(row.handles[:farcaster])}"}
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      FC: @{row.handles[:farcaster]}
                    </a>
                    <a
                      :if={row.handles[:github]}
                      href={"https://github.com/#{URI.encode_www_form(row.handles[:github])}"}
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      GH: {row.handles[:github]}
                    </a>
                    <span :if={map_size(Map.drop(row.handles, [:ens])) == 0}>—</span>
                  </div>
                </td>
                <td>
                  <span class={[
                    "kf-activate__badge",
                    if(row.bucket == :active,
                      do: "kf-activate__badge--done",
                      else: "kf-activate__badge--warn"
                    )
                  ]}>
                    {row.bucket_label}
                  </span>
                </td>
                <td>
                  <div>{row.primary_fleet_name || "Keyfleet"}</div>
                  <div>
                    {row.keys_count} Key(s) · {row.idle_keys_count} idle
                  </div>
                  <div class="kf-activate__note">
                    {row.token_ids |> Enum.take(6) |> Enum.map_join(", ", &"##{&1}")}{if length(
                                                                                           row.token_ids
                                                                                         ) > 6,
                                                                                         do: "…"}
                  </div>
                </td>
                <td>
                  <span :if={row.agents == []}>None</span>
                  <ul :if={row.agents != []} class="schedule-card__agents">
                    <li :for={agent <- row.agents}>
                      <span><bdi>{agent.name}</bdi> ({agent.harness_label})</span>
                      <span class="check-in-status" data-light={agent.light}>{agent.status_label}</span>
                    </li>
                  </ul>
                </td>
                <td>
                  <Primitives.copy_button
                    id={"copy-dm-#{idx}"}
                    text={Outreach.outreach_message(row, @origin)}
                  >
                    Copy DM
                  </Primitives.copy_button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </main>
    </div>
    """
  end

  defp valid_fleet(id) when is_binary(id) do
    if id in Fleets.catalog_ids(), do: id, else: nil
  end

  defp valid_fleet(_other), do: nil

  defp filter_path(fleet_id, bucket) do
    params =
      []
      |> then(&if(fleet_id, do: [{"fleet", fleet_id} | &1], else: &1))
      |> then(&if(bucket != :inactive, do: [{"bucket", Atom.to_string(bucket)} | &1], else: &1))

    case params do
      [] -> "/admin/keyfleet/inactive"
      list -> "/admin/keyfleet/inactive?" <> URI.encode_query(list)
    end
  end

  defp csv_path(fleet_id, bucket) do
    params =
      []
      |> then(&if(fleet_id, do: [{"fleet", fleet_id} | &1], else: &1))
      |> then(&[{"bucket", Atom.to_string(bucket)} | &1])

    "/admin/keyfleet/inactive.csv?" <> URI.encode_query(params)
  end

  defp empty_summary do
    %{total_holders: 0, total_keys: 0, idle_keys: 0, active: 0, inactive: 0, by_bucket: %{}}
  end
end
