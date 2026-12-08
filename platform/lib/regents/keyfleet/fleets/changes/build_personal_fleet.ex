defmodule Regents.Keyfleet.Fleets.Changes.BuildPersonalFleet do
  @moduledoc """
  Populates canonical machine id, slug, route path, private visibility, owner
  account id, and default code/notebook provisioning limits for a new private
  single-owner personal fleet, then bootstraps its `general` project and rooms
  in the same workflow.

  Re-creating a fleet with a previously archived fleet's name reuses the clean
  URL slug and disambiguates the machine `id` cleanly inside the transaction.
  """
  use Ash.Resource.Change

  alias Regents.Account.Actors.{Human, System}
  alias Regents.Keyfleet.{Fleets, Projects, Rooms}

  @default_code_repos 3
  @default_notebook_spaces 3
  @default_notebook_runs_per_day 25
  @max_id_disambiguation_attempts 99

  @doc "Default per-fleet quotas for a newly created personal fleet."
  def default_quotas do
    %{
      max_code_repositories: @default_code_repos,
      max_notebook_spaces: @default_notebook_spaces,
      max_notebook_runs_per_day: @default_notebook_runs_per_day
    }
  end

  @doc "Normalizes a user-supplied slug or derives one from a display name."
  @spec normalize_slug(String.t() | nil, String.t() | nil) :: String.t()
  def normalize_slug(slug, name) do
    raw =
      case slug do
        s when is_binary(s) and s != "" -> s
        _ -> name || ""
      end

    raw
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
    |> String.slice(0, 42)
  end

  @impl true
  def change(changeset, _opts, %{actor: %Human{human_account_id: account_id}}) do
    name = Ash.Changeset.get_attribute(changeset, :name)
    raw_slug = Ash.Changeset.get_argument(changeset, :slug)
    slug = normalize_slug(raw_slug, name)

    prefix = "#{account_id}-"
    max_base = max(1, 63 - byte_size(prefix))
    base_slug = slug |> String.slice(0, max_base) |> String.trim_trailing("-")

    if base_slug == "" do
      Ash.Changeset.add_error(changeset,
        field: :name,
        message: "must contain at least one letter or digit"
      )
    else
      full_slug = prefix <> base_slug

      base_id =
        ("pf_#{account_id}_" <> String.replace(base_slug, "-", "_"))
        |> String.slice(0, 63)
        |> String.trim_trailing("_")

      path = "/keyfleet/personal/#{full_slug}"

      changeset
      |> Ash.Changeset.force_change_attributes(%{
        id: base_id,
        slug: full_slug,
        path: path,
        kind: :personal,
        preset: :personal,
        visibility: :private,
        coming_soon: false,
        card_label: "PERSONAL",
        type_number: 1,
        owner_human_account_id: account_id,
        trading_enabled: true,
        season_horizons: ["3h", "24h"],
        evidence_gate_required: false,
        max_code_repositories: @default_code_repos,
        max_notebook_spaces: @default_notebook_spaces,
        max_notebook_runs_per_day: @default_notebook_runs_per_day,
        code_provisioning_enabled: true,
        notebooks_provisioning_enabled: true
      })
      |> Ash.Changeset.before_action(&resolve_slug_and_id_uniqueness/1)
      |> Ash.Changeset.after_action(fn _cs, fleet ->
        Projects.bootstrap_general!([fleet.id])
        Rooms.bootstrap_rooms!([fleet.id])
        {:ok, fleet}
      end)
    end
  end

  def change(changeset, _opts, _context) do
    Ash.Changeset.add_error(changeset,
      field: :owner_human_account_id,
      message: "human account required"
    )
  end

  defp resolve_slug_and_id_uniqueness(changeset) do
    if Regents.Runtime.repo_started?() do
      check_slug_and_assign_id(changeset)
    else
      changeset
    end
  end

  defp check_slug_and_assign_id(changeset) do
    slug = Ash.Changeset.get_attribute(changeset, :slug)
    base_id = Ash.Changeset.get_attribute(changeset, :id)

    case Fleets.get_fleet_by_slug(slug, actor: %System{}) do
      {:ok, %{} = _existing} ->
        Ash.Changeset.add_error(changeset,
          field: :slug,
          message: "is already in use by another personal fleet"
        )

      _available ->
        assign_available_id(changeset, base_id)
    end
  end

  defp assign_available_id(changeset, base_id) do
    case pick_available_id(base_id) do
      {:ok, available_id} ->
        Ash.Changeset.force_change_attribute(changeset, :id, available_id)

      :exhausted ->
        Ash.Changeset.add_error(changeset,
          field: :slug,
          message: "too many archived fleets already used that name — pick a different URL name"
        )
    end
  end

  defp pick_available_id(base_id) do
    if id_available?(base_id) do
      {:ok, base_id}
    else
      find_disambiguated_id(base_id)
    end
  end

  defp find_disambiguated_id(base_id) do
    Enum.find_value(2..@max_id_disambiguation_attempts, :exhausted, fn idx ->
      candidate = disambiguated_id(base_id, idx)
      if id_available?(candidate), do: {:ok, candidate}
    end)
  end

  defp disambiguated_id(base_id, idx) do
    suffix = "_#{idx}"
    prefix = base_id |> String.slice(0, 63 - byte_size(suffix)) |> String.trim_trailing("_")
    prefix <> suffix
  end

  defp id_available?(fleet_id) do
    match?({:ok, nil}, Fleets.get_fleet(fleet_id, actor: %System{}))
  end
end
