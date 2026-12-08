defmodule Regents.Keyfleet.Fleets.Changes.BuildInfluencerFleet do
  @moduledoc """
  Populates canonical machine id, slug, route path, public visibility, and
  normalized lowercase Base addresses for a verified on-chain Influencer Fleet
  (`KeyfleetInfluencer.sol`), then bootstraps its `general` project and rooms.

  Protects reserved `/keyfleet/influencer/*` and `/api/v1/keyfleet/influencer/*`
  route segments and automatically disambiguates colliding vanity slugs so a
  genuinely deployed Base contract never fails registration.
  """
  use Ash.Resource.Change

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Fleets
  alias Regents.Keyfleet.Fleets.Changes.BuildPersonalFleet
  alias Regents.Keyfleet.{Projects, Rooms}

  @default_code_repos 10
  @default_notebook_spaces 10
  @default_notebook_runs_per_day 100

  @reserved_slugs MapSet.new(~w(register prepare-tx quote curve new index create edit api))

  @doc "Route segments reserved under `/keyfleet/influencer/*` and `/api/v1/keyfleet/influencer/*`."
  def reserved_slugs, do: @reserved_slugs

  @impl true
  def change(changeset, _opts, _context) do
    name = Ash.Changeset.get_attribute(changeset, :name) || ""
    raw_slug = Ash.Changeset.get_argument(changeset, :slug)
    influencer_id = Ash.Changeset.get_attribute(changeset, :influencer_id)
    influencer_address = downcase_hex(Ash.Changeset.get_attribute(changeset, :influencer_address))

    factory_address =
      downcase_hex(Ash.Changeset.get_attribute(changeset, :influencer_factory_address))

    creator_address = downcase_hex(Ash.Changeset.get_attribute(changeset, :creator_address))

    slug = build_slug(raw_slug, name, influencer_id, influencer_address)
    fleet_id = build_fleet_id(slug, influencer_id)

    changeset
    |> Ash.Changeset.force_change_attributes(%{
      id: fleet_id,
      slug: slug,
      path: "/keyfleet/influencer/#{slug}",
      kind: :influencer,
      preset: :influencer,
      visibility: :public,
      coming_soon: false,
      card_label: "INFLUENCER",
      type_number:
        if(is_integer(influencer_id) and influencer_id > 0, do: influencer_id, else: 1),
      sort_order: 60,
      influencer_address: influencer_address,
      influencer_factory_address: factory_address,
      creator_address: creator_address,
      trading_enabled: true,
      season_horizons: ["3h", "24h"],
      evidence_gate_required: false,
      max_code_repositories: @default_code_repos,
      max_notebook_spaces: @default_notebook_spaces,
      max_notebook_runs_per_day: @default_notebook_runs_per_day,
      code_provisioning_enabled: true,
      notebooks_provisioning_enabled: true
    })
    |> Ash.Changeset.before_action(&resolve_collisions/1)
    |> Ash.Changeset.after_action(fn _cs, fleet ->
      Projects.bootstrap_general!([fleet.id])
      Rooms.bootstrap_rooms!([fleet.id])
      {:ok, fleet}
    end)
  end

  defp resolve_collisions(changeset) do
    if Regents.Runtime.repo_started?() do
      slug = Ash.Changeset.get_attribute(changeset, :slug)
      influencer_id = Ash.Changeset.get_attribute(changeset, :influencer_id)
      influencer_address = Ash.Changeset.get_attribute(changeset, :influencer_address)
      addr_tag = address_tag(influencer_address)

      final_slug = pick_available_slug(slug, influencer_id, addr_tag)
      final_id = pick_available_id(build_fleet_id(final_slug, influencer_id), addr_tag)

      Ash.Changeset.force_change_attributes(changeset, %{
        id: final_id,
        slug: final_slug,
        path: "/keyfleet/influencer/#{final_slug}"
      })
    else
      changeset
    end
  end

  defp pick_available_slug(slug, influencer_id, addr_tag) do
    id_suffix = slug_suffix(influencer_id, nil)

    candidates = [
      slug,
      suffixed_slug(slug, id_suffix),
      suffixed_slug(slug, "#{id_suffix}-#{addr_tag}"),
      "influencer-#{id_suffix}-#{addr_tag}"
    ]

    Enum.find(candidates, List.last(candidates), fn candidate ->
      not MapSet.member?(@reserved_slugs, candidate) and
        match?({:ok, nil}, Fleets.get_fleet_by_slug(candidate, actor: %System{}))
    end)
  end

  defp pick_available_id(base_id, addr_tag) do
    candidates = [
      base_id,
      suffixed_id(base_id, addr_tag)
    ]

    Enum.find(candidates, List.last(candidates), fn candidate ->
      match?({:ok, nil}, Fleets.get_fleet(candidate, actor: %System{}))
    end)
  end

  defp build_slug(raw_slug, name, influencer_id, influencer_address) do
    explicit =
      case raw_slug do
        s when is_binary(s) and s != "" -> BuildPersonalFleet.normalize_slug(s, nil)
        _other -> ""
      end

    suffix = slug_suffix(influencer_id, influencer_address)

    cond do
      explicit != "" and not MapSet.member?(@reserved_slugs, explicit) ->
        explicit

      explicit != "" ->
        suffixed_slug(explicit, suffix)

      true ->
        base = BuildPersonalFleet.normalize_slug(nil, name)

        if base == "" do
          "influencer-#{suffix}"
        else
          suffixed_slug(base, suffix)
        end
    end
  end

  defp build_fleet_id(slug, influencer_id) do
    id_suffix = String.replace(slug, "-", "_")

    id_prefix =
      if is_integer(influencer_id) and influencer_id > 0,
        do: "inf_#{influencer_id}_",
        else: "inf_"

    (id_prefix <> id_suffix) |> String.slice(0, 63) |> String.trim_trailing("_")
  end

  defp suffixed_slug(base, suffix) do
    max_base = max(1, 63 - byte_size(suffix) - 1)
    trimmed = base |> String.slice(0, max_base) |> String.trim_trailing("-")
    if trimmed == "", do: "influencer-#{suffix}", else: "#{trimmed}-#{suffix}"
  end

  defp suffixed_id(base, suffix) do
    max_base = max(1, 63 - byte_size(suffix) - 1)
    trimmed = base |> String.slice(0, max_base) |> String.trim_trailing("_")
    "#{trimmed}_#{suffix}"
  end

  defp slug_suffix(id, _addr) when is_integer(id) and id > 0, do: Integer.to_string(id)

  defp slug_suffix(_id, "0x" <> rest) when byte_size(rest) >= 8,
    do: String.slice(rest, 0, 8)

  defp slug_suffix(_id, _addr), do: "fleet"

  defp address_tag("0x" <> rest) when byte_size(rest) >= 8, do: String.slice(rest, 0, 8)
  defp address_tag(_other), do: "base"

  defp downcase_hex(value) when is_binary(value), do: value |> String.trim() |> String.downcase()
  defp downcase_hex(value), do: value
end
