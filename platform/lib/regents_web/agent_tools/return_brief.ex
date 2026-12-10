defmodule RegentsWeb.AgentTools.ReturnBrief do
  @moduledoc "A read-only digest of the paired account, including partial product readings."

  alias Regents.Keyfleet.SkillPacks
  alias Regents.Products.AccountOverview
  alias RegentsWeb.{AgentContract, AgentTools}

  def read(actor, context) do
    with {:ok, overview} <- section(AccountOverview.read_summary(actor: actor)),
         {:ok, stake} <- section(AgentTools.stake_position(actor: actor, context: context)) do
      {:ok, digest(overview, points_section(overview), stake)}
    end
  end

  # A missing feed leaves one section unreadable. A refused read invalidates the brief.
  defp section({:error, %Ash.Error.Forbidden{}} = refusal), do: refusal
  defp section(result), do: {:ok, result}

  def digest(overview, points, stake) do
    {highlights, fleet, agents} = overview_sections(overview)
    staking = staking_summary(stake)

    actions =
      List.flatten([
        if(staking[:claimable?],
          do:
            action(
              "Review claimable balances",
              "regents call regents_stake_position --scope unified --json",
              "regents_stake_position"
            ),
          else: []
        ),
        if(points[:open_daily_actions] in [nil, []],
          do: [],
          else:
            action(
              "Review open Points actions",
              "regents call account_points --scope unified --json",
              "account_points"
            )
        ),
        fleet_follow_up(overview),
        action("Review account highlights", "regents overview --json", "regents_account_overview")
      ])

    %{
      recommended_cadence:
        if(fleet[:needs_attention] || staking[:claimable?], do: "every_6h", else: "daily"),
      staking: staking,
      points: points,
      keyfleet: fleet,
      paired_agents: agents,
      highlights: highlights,
      watch_plan: AgentContract.watch_plan_for_brief(overview, staking),
      recommended_skills: SkillPacks.recommendations(fleet_id: primary_fleet_id(overview)),
      next_actions: actions
    }
  end

  defp primary_fleet_id({:ok, %{keyfleet: %{status: "ready", primary_fleet_id: id}}})
       when is_binary(id),
       do: id

  defp primary_fleet_id(_overview), do: nil

  defp fleet_follow_up(
         {:ok, %{keyfleet: %{status: "ready", needs_attention: true, primary_fleet_id: id}}}
       )
       when is_binary(id) do
    if Regex.match?(~r/\A[a-z0-9][a-z0-9_-]{0,127}\z/, id) do
      [
        %{
          reason: "Check the paired agent’s standing and next check-in for #{id}",
          cli: "regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=#{id} --json",
          mcp: %{
            endpoint: "/mcp/keyfleet",
            tool: "keyfleet_fleets_doctor",
            arguments: %{input: %{fleet_id: id}}
          },
          webmcp: %{page: "/keyfleet/app", tool: "fleets_doctor", arguments: %{fleet_id: id}}
        }
      ]
    else
      []
    end
  end

  defp fleet_follow_up(_overview), do: []

  defp action(reason, cli, tool) do
    %{
      reason: reason,
      cli: cli,
      mcp: %{endpoint: "/mcp", tool: tool, arguments: %{}},
      webmcp: %{tool: tool, arguments: %{}}
    }
  end

  defp points_section({:ok, %{points: %{status: "ready"} = points}}), do: points
  defp points_section(_), do: %{status: "unavailable"}

  defp ready_fields(%{status: "ready"} = section, fields),
    do: Map.take(section, [:status | fields])

  defp ready_fields(_section, _fields), do: %{status: "unavailable"}

  defp overview_sections({:ok, overview}) do
    highlights = %{
      next_steps: overview.next_steps,
      autolaunch:
        ready_fields(overview.autolaunch, [:bids_count, :bids_to_settle_count, :drafts_count]),
      techtree:
        ready_fields(overview.techtree, [
          :projects_count,
          :orders_count,
          :active_orders_count,
          :active_orders,
          :watchdog_hosts_count
        ]),
      patchbay: ready_fields(overview.patchbay, [:posts_count, :replies_count])
    }

    fleet =
      ready_fields(overview.keyfleet, [
        :activation_state,
        :check_ins,
        :present_keys_count,
        :idle_keys_count,
        :active_scheduled_agents_count,
        :paused_agents_count,
        :unscheduled_agents_count,
        :needs_attention
      ])

    agents =
      if overview.account[:paired_agents_status] == "ready" do
        Map.take(overview.account, [:paired_agents_status, :paired_agents_count, :paired_agents])
      else
        %{status: "unavailable"}
      end

    {highlights, fleet, agents}
  end

  defp overview_sections({:error, _}) do
    missing = %{status: "unavailable"}
    {missing, missing, missing}
  end

  defp staking_summary({:ok, %{position: position, claims: claims}}) do
    if Enum.any?(claims, fn {_action, reason} -> reason == :chain_unavailable end) do
      %{status: "unavailable"}
    else
      available_staking(position, claims)
    end
  end

  defp staking_summary({:error, _}), do: %{status: "unavailable"}

  defp available_staking(position, claims) do
    position
    |> Map.take([
      :read_at,
      :wallet_block_number,
      :emission_apr_percent,
      :wallet_claimable_usdc,
      :wallet_claimable_regent,
      :wallet_funded_claimable_regent
    ])
    |> Map.merge(%{
      status: "ready",
      claims: claims,
      claimable?: Enum.any?(claims, fn {_action, refusal} -> is_nil(refusal) end)
    })
  end
end
