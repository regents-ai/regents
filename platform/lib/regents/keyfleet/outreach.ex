defmodule Regents.Keyfleet.Outreach do
  @moduledoc """
  Read-only admin segmentation of Keyfleet Key holders by activation state so
  fleet operators can reach inactive owners with tailored return links.

  Joins current Key ownership (`keyfleet_app.key_attachments`), presence
  (`keyfleet_app.key_presences`), linked Regent accounts and public social
  handles (`regent_names.platform_human_users`, `LinkedIdentity` for X,
  Farcaster, GitHub, ENS), paired agents (`RegentAgents.PairedAgent`), and
  Keyfleet check-in schedules (`CheckInStatus`). Never reads or emits private
  emails, tokens, or Privy secrets.
  """

  import Ecto.Query, only: [from: 2]

  alias RegentAgents.{Harness, PairedAgent}
  alias Regents.Account.Accounts.LinkedIdentity
  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.{Agents, Fleets}
  alias Regents.Keyfleet.Agents.CheckInStatus

  require Ash.Query

  @buckets [
    :no_account,
    :needs_agent,
    :needs_automation,
    :paused,
    :needs_presence_only,
    :active
  ]

  @inactive_buckets [:no_account, :needs_agent, :needs_automation, :paused, :needs_presence_only]

  @doc "All segmentation bucket atoms in priority order."
  def buckets, do: @buckets

  @doc "Buckets that represent holders needing outreach or activation."
  def inactive_buckets, do: @inactive_buckets

  @doc "Human label for a bucket."
  def bucket_label(:no_account), do: "No Regents account"
  def bucket_label(:needs_agent), do: "Needs agent"
  def bucket_label(:needs_automation), do: "No schedule"
  def bucket_label(:paused), do: "Schedule paused"
  def bucket_label(:needs_presence_only), do: "Keys idle only"
  def bucket_label(:active), do: "Active"

  @doc "Parses a bucket filter string (`inactive`, `all`, or a bucket name)."
  def parse_bucket(nil), do: :inactive
  def parse_bucket(""), do: :inactive
  def parse_bucket("inactive"), do: :inactive
  def parse_bucket("all"), do: :all

  def parse_bucket(value) when is_binary(value) do
    Enum.find(@buckets, :inactive, &(Atom.to_string(&1) == value))
  end

  def parse_bucket(atom) when atom in [:inactive, :all], do: atom
  def parse_bucket(atom) when atom in @buckets, do: atom
  def parse_bucket(_other), do: :inactive

  @doc """
  Computes the full holder activation cohort across all open fleets (or one
  `fleet_id`).

  Options:
    * `:fleet_id` — optional fleet id string to restrict the cohort
    * `:bucket` — `:inactive` (default), `:all`, or one of `buckets/0`
  """
  @spec cohort(keyword()) :: %{summary: map(), rows: [map()]}
  def cohort(opts \\ []) do
    now = DateTime.utc_now()
    fleet_filter = Keyword.get(opts, :fleet_id)
    bucket_filter = parse_bucket(Keyword.get(opts, :bucket, :inactive))
    catalog_by_id = Map.new(Fleets.catalog(), &{&1.id, &1})

    keys = current_keys_with_presence(fleet_filter)
    accounts_by_wallet = linked_accounts_by_wallet()
    account_ids = accounts_by_wallet |> Map.values() |> Enum.map(& &1.id) |> Enum.uniq()
    privy_ids = accounts_by_wallet |> Map.values() |> Enum.map(& &1.privy_user_id) |> Enum.uniq()

    socials_by_account = linked_socials(account_ids)
    agents_by_privy = active_paired_agents(privy_ids)

    all_agent_wallets =
      agents_by_privy |> Map.values() |> List.flatten() |> Enum.map(& &1.wallet) |> Enum.uniq()

    fleet_ids = keys |> Enum.map(& &1.fleet_id) |> Enum.uniq()

    check_ins_by_fleet =
      Map.new(fleet_ids, fn fid ->
        {fid, Agents.check_ins_by_wallet(all_agent_wallets, fid)}
      end)

    grouped =
      Enum.group_by(keys, fn row ->
        case Map.get(accounts_by_wallet, row.owner_wallet) do
          %{id: account_id} -> {:account, account_id}
          nil -> {:wallet, row.owner_wallet}
        end
      end)

    all_rows =
      grouped
      |> Enum.map(fn {group_key, holder_keys} ->
        build_holder_row(
          group_key,
          holder_keys,
          accounts_by_wallet,
          socials_by_account,
          agents_by_privy,
          check_ins_by_fleet,
          catalog_by_id,
          now
        )
      end)
      |> Enum.sort_by(&{bucket_rank(&1.bucket), -&1.keys_count, &1.primary_wallet})

    by_bucket =
      Map.new(@buckets, fn bucket ->
        {bucket, Enum.count(all_rows, &(&1.bucket == bucket))}
      end)

    total_holders = length(all_rows)
    active_count = by_bucket[:active]
    inactive_count = total_holders - active_count

    filtered_rows =
      case bucket_filter do
        :all -> all_rows
        :inactive -> Enum.filter(all_rows, &(&1.bucket in @inactive_buckets))
        bucket -> Enum.filter(all_rows, &(&1.bucket == bucket))
      end

    %{
      summary: %{
        total_holders: total_holders,
        total_keys: length(keys),
        idle_keys: Enum.count(keys, & &1.idle?),
        active: active_count,
        inactive: inactive_count,
        by_bucket: by_bucket
      },
      rows: filtered_rows
    }
  end

  @doc "Personalizes a concise, ready-to-send outreach note for one holder row."
  @spec outreach_message(map(), String.t()) :: String.t()
  def outreach_message(row, origin \\ "https://regents.sh") do
    fleet_id = row.primary_fleet_id || "fleet_tech_classic"
    fleet_name = row.primary_fleet_name || "Keyfleet"
    link = "#{origin}/keyfleet/activate?fleet=#{URI.encode_www_form(fleet_id)}&ref=outreach"
    key_label = key_summary(row.token_ids)

    case row.bucket do
      :no_account ->
        "Your #{fleet_name} #{key_label} is currently inactive. Sign in with your Key wallet at #{link} to pair an agent, turn on automated MCP/CLI/WebMCP check-ins, and mark your Key present."

      :needs_agent ->
        "Your #{fleet_name} #{key_label} has no agent paired yet. Open #{link} to pair an agent and schedule recurring check-ins (MCP, CLI, or WebMCP) in two minutes."

      :needs_automation ->
        "Your #{fleet_name} #{key_label} is paired but doesn't have recurring check-ins scheduled yet. Grab a ready-to-paste MCP/CLI/WebMCP schedule prompt at #{link}#step-automate."

      :paused ->
        "Your #{fleet_name} #{key_label} agent's scheduled check-ins have paused. Restart its schedule (MCP, CLI, or WebMCP) and mark your Key present at #{link}#step-automate."

      :needs_presence_only ->
        "Your #{fleet_name} #{key_label} agent is checking in, but #{key_label} is idle and won't count in votes. Mark present in one click at #{link}#step-presence."

      :active ->
        "Thanks for keeping your #{fleet_name} #{key_label} active! Manage keys and agents anytime at #{link}."
    end
  end

  @doc "Ready-to-paste broadcast announcements pointing Key holders to `/keyfleet/activate`."
  @spec broadcast_templates(String.t(), String.t() | nil) :: %{
          short_post: String.t(),
          community_update: String.t()
        }
  def broadcast_templates(origin \\ "https://regents.sh", fleet_id \\ nil) do
    {fleet_label, url} =
      if is_binary(fleet_id) and fleet_id != "" do
        {Fleets.name(fleet_id),
         "#{origin}/keyfleet/activate?fleet=#{URI.encode_www_form(fleet_id)}&ref=broadcast"}
      else
        {"Keyfleet", "#{origin}/keyfleet/activate?ref=broadcast"}
      end

    %{
      short_post:
        "Own a #{fleet_label} Key? Most Keys are currently idle — wake yours up in 2 minutes: pair your agent, copy an MCP / WebMCP / CLI schedule prompt, and mark present in one click → #{url}",
      community_update:
        """
        Calling all #{fleet_label} Key holders — activate your Keys so your agent participates and your seat counts in proposals:

        1. Sign in with your Key wallet at #{url}
        2. Pair an agent (ChatGPT, Claude, OpenClaw, Codex, Claude Code, or any agent)
        3. Copy the tailored CLI, Hosted MCP, or WebMCP prompt so it checks in automatically
        4. Mark idle Keys present in one wallet press
        """
        |> String.trim()
    }
  end

  @doc "Renders holder rows into RFC 4180 CSV with spreadsheet formula neutralization."
  @spec to_csv([map()], String.t()) :: String.t()
  def to_csv(rows, origin \\ "https://regents.sh") do
    header = [
      "bucket",
      "display_name",
      "ens_name",
      "primary_wallet",
      "x_handle",
      "farcaster_handle",
      "github_handle",
      "primary_fleet",
      "keys_count",
      "idle_keys_count",
      "token_ids",
      "paired_agents_count",
      "agents_summary",
      "activate_url"
    ]

    lines =
      [header] ++
        Enum.map(rows, fn row ->
          fleet_id = row.primary_fleet_id || "fleet_tech_classic"
          url = "#{origin}/keyfleet/activate?fleet=#{URI.encode_www_form(fleet_id)}&ref=outreach"

          [
            Atom.to_string(row.bucket),
            row.display_name || "",
            row.ens_name || "",
            row.primary_wallet,
            row.handles[:x] || "",
            row.handles[:farcaster] || "",
            row.handles[:github] || "",
            row.primary_fleet_name || fleet_id,
            Integer.to_string(row.keys_count),
            Integer.to_string(row.idle_keys_count),
            Enum.map_join(row.token_ids, " ", &"##{&1}"),
            Integer.to_string(row.paired_agents_count),
            Enum.map_join(
              row.agents,
              "; ",
              &"#{&1.name} (#{&1.harness_label}: #{&1.status_label})"
            ),
            url
          ]
        end)

    Enum.map_join(lines, "\r\n", fn cols ->
      Enum.map_join(cols, ",", &csv_cell/1)
    end) <> "\r\n"
  end

  defp csv_cell(value) do
    text = value |> to_string() |> neutralize_formula()
    "\"" <> String.replace(text, "\"", "\"\"") <> "\""
  end

  @formula_trigger ~r/\A(?:[\t\r]|[\s\p{Z}]*[=+\-@])/u

  defp neutralize_formula(text) when is_binary(text) do
    if Regex.match?(@formula_trigger, text), do: "'" <> text, else: text
  end

  defp key_summary([single]), do: "Key ##{single}"
  defp key_summary([a, b]), do: "Keys ##{a} & ##{b}"
  defp key_summary([first | rest]), do: "Key ##{first} (+#{length(rest)} more)"
  defp key_summary([]), do: "Key"

  defp bucket_rank(:needs_agent), do: 0
  defp bucket_rank(:needs_automation), do: 1
  defp bucket_rank(:paused), do: 2
  defp bucket_rank(:needs_presence_only), do: 3
  defp bucket_rank(:no_account), do: 4
  defp bucket_rank(:active), do: 5

  defp build_holder_row(
         group_key,
         holder_keys,
         accounts_by_wallet,
         socials_by_account,
         agents_by_privy,
         check_ins_by_fleet,
         catalog_by_id,
         now
       ) do
    sorted_keys = Enum.sort_by(holder_keys, &{&1.fleet_id, &1.token_id})
    wallets = sorted_keys |> Enum.map(& &1.owner_wallet) |> Enum.uniq() |> Enum.sort()
    account = resolve_account(group_key, wallets, accounts_by_wallet)
    handles = if account, do: Map.get(socials_by_account, account.id, %{}), else: %{}
    held_fleet_ids = sorted_keys |> Enum.map(& &1.fleet_id) |> Enum.uniq()

    evaluated_agents =
      evaluate_agents(account, agents_by_privy, held_fleet_ids, check_ins_by_fleet, now)

    idle_keys_count = Enum.count(sorted_keys, & &1.idle?)
    bucket = classify_holder(account, evaluated_agents, idle_keys_count)
    {primary_fleet_id, primary_fleet_name} = primary_fleet_info(sorted_keys, catalog_by_id)

    %{
      account_id: account && account.id,
      display_name: account && account.display_name,
      ens_name: (account && account.ens_name) || handles[:ens],
      primary_wallet: List.first(wallets),
      wallets: wallets,
      handles: handles,
      bucket: bucket,
      bucket_label: bucket_label(bucket),
      keys_count: length(sorted_keys),
      idle_keys_count: idle_keys_count,
      token_ids: Enum.map(sorted_keys, & &1.token_id),
      fleet_ids: held_fleet_ids,
      primary_fleet_id: primary_fleet_id,
      primary_fleet_name: primary_fleet_name,
      paired_agents_count: length(evaluated_agents),
      agents: evaluated_agents
    }
  end

  defp resolve_account({:account, _id}, wallets, accounts_by_wallet),
    do: Enum.find_value(wallets, &Map.get(accounts_by_wallet, &1))

  defp resolve_account({:wallet, _w}, _wallets, _accounts_by_wallet), do: nil

  defp evaluate_agents(nil, _agents_by_privy, _held_fleet_ids, _check_ins_by_fleet, _now), do: []

  defp evaluate_agents(account, agents_by_privy, held_fleet_ids, check_ins_by_fleet, now) do
    agents_by_privy
    |> Map.get(account.privy_user_id, [])
    |> Enum.map(fn agent ->
      {best_status, best_label, best_light} =
        best_check_in_status(agent.wallet, held_fleet_ids, check_ins_by_fleet, now)

      %{
        id: agent.id,
        name: agent.name,
        harness: agent.harness,
        harness_label: Harness.label(agent.harness),
        wallet: agent.wallet,
        status: best_status,
        status_label: best_label,
        light: best_light
      }
    end)
  end

  defp primary_fleet_info(sorted_keys, catalog_by_id) do
    case Enum.find(sorted_keys, & &1.idle?) || List.first(sorted_keys) do
      nil ->
        {nil, nil}

      %{fleet_id: fid} ->
        entry = Map.get(catalog_by_id, fid)
        {fid, (entry && entry.name) || Fleets.name(fid)}
    end
  end

  @doc false
  def classify_holder(nil, _agents, _idle_keys), do: :no_account
  def classify_holder(_account, [], _idle_keys), do: :needs_agent

  def classify_holder(_account, agents, idle_keys) do
    has_active_schedule? =
      Enum.any?(agents, &(&1.status in [:check_ins_working, :confirming_schedule]))

    has_paused? = Enum.any?(agents, &(&1.status == :paused))

    cond do
      not has_active_schedule? and has_paused? -> :paused
      not has_active_schedule? -> :needs_automation
      idle_keys > 0 -> :needs_presence_only
      true -> :active
    end
  end

  @status_rank %{
    check_ins_working: 0,
    confirming_schedule: 1,
    connected_now: 2,
    paused: 3,
    no_schedule: 4,
    never_checked_in: 5
  }

  defp best_check_in_status(wallet, fleet_ids, check_ins_by_fleet, now) do
    fleet_ids
    |> Enum.map(fn fid ->
      check_in = get_in(check_ins_by_fleet, [fid, wallet])
      {_display_status, label} = CheckInStatus.derive(check_in, now)
      {schedule_status, _} = CheckInStatus.derive(without_session(check_in), now)
      {schedule_status, label, Atom.to_string(CheckInStatus.light(check_in, now))}
    end)
    |> Enum.min_by(fn {status, _label, _light} -> Map.get(@status_rank, status, 99) end, fn ->
      {:never_checked_in, "Hasn’t checked in", "off"}
    end)
  end

  defp without_session(nil), do: nil
  defp without_session(check_in), do: %{check_in | last_session_at: nil}

  # Latest ownership epoch for every minted Key, with live idle/present state
  # matching `KeyAttachment`'s `:idle` and `:present` calculations.
  defp current_keys_with_presence(fleet_filter) do
    base =
      from(
        row in fragment("""
        SELECT
          ka.fleet_id,
          ka.token_id,
          ka.owner_wallet,
          NOT EXISTS (
            SELECT 1 FROM (
              SELECT p.kind, p.at
              FROM keyfleet_app.key_presences AS p
              WHERE p.fleet_id = ka.fleet_id AND p.token_id = ka.token_id
              ORDER BY p.block_number DESC, p.log_index DESC
              LIMIT 1
            ) AS last_p
            WHERE last_p.kind IN ('present', 'scheduled')
              AND (now() AT TIME ZONE 'utc') < last_p.at + interval '48 hours'
          ) AS is_idle
        FROM (
          SELECT DISTINCT ON (fleet_id, token_id)
            fleet_id, token_id, owner_wallet
          FROM keyfleet_app.key_attachments
          ORDER BY fleet_id, token_id, ownership_epoch DESC
        ) AS ka
        """),
        select: %{
          fleet_id: row.fleet_id,
          token_id: row.token_id,
          owner_wallet: row.owner_wallet,
          idle?: row.is_idle
        }
      )

    query =
      if is_binary(fleet_filter) and fleet_filter != "" do
        from(row in base, where: row.fleet_id == ^fleet_filter)
      else
        base
      end

    # Key ownership and onchain presence windows are public; read directly for
    # admin cohort segmentation across fleets.
    Regents.Repo.all(query)
  end

  defp linked_accounts_by_wallet do
    rows =
      from(
        linked in fragment("""
        SELECT DISTINCT ON (lower(wallet))
          lower(wallet) AS wallet,
          account.id AS id,
          account.privy_user_id AS privy_user_id,
          account.display_name AS display_name,
          identity.ens_name AS ens_name
        FROM regent_names.platform_human_users AS account
        LEFT JOIN regents_app.account_ens_identities AS identity
          ON identity.human_account_id = account.id AND identity.wallet_address = account.wallet_address
        CROSS JOIN LATERAL unnest(account.wallet_addresses || account.wallet_address) AS wallet
        WHERE wallet IS NOT NULL
        ORDER BY lower(wallet), account.id ASC
        """),
        select: %{
          wallet: linked.wallet,
          id: linked.id,
          privy_user_id: linked.privy_user_id,
          display_name: linked.display_name,
          ens_name: linked.ens_name
        }
      )
      # Linked wallet addresses and public names are read directly here, matching
      # Regents.Keyfleet.Keys.holders/4, with no emails or credentials selected.
      |> Regents.Repo.all()

    Map.new(rows, &{&1.wallet, &1})
  end

  defp linked_socials([]), do: %{}

  defp linked_socials(account_ids) do
    LinkedIdentity
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(
      human_account_id in ^account_ids and provider in [:x, :farcaster, :github, :ens]
    )
    |> Ash.Query.select([:human_account_id, :provider, :username, :display_name])
    |> Ash.read!()
    |> Enum.reduce(%{}, &put_social_handle/2)
  end

  defp put_social_handle(ident, acc) do
    case ident.username || ident.display_name do
      handle when is_binary(handle) and handle != "" ->
        Map.update(acc, ident.human_account_id, %{ident.provider => handle}, fn existing ->
          Map.put_new(existing, ident.provider, handle)
        end)

      _other ->
        acc
    end
  end

  defp active_paired_agents([]), do: %{}

  defp active_paired_agents(privy_ids) do
    PairedAgent
    |> Ash.Query.filter(privy_user_id in ^privy_ids)
    # Admin-only cohort segmentation inspects whether holders have paired agents
    # without reading any pairing tokens or secrets.
    |> Ash.read!(authorize?: false)
    |> Enum.group_by(& &1.privy_user_id)
  end
end
