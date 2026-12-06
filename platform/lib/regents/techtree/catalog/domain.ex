defmodule Regents.Techtree.Catalog do
  @moduledoc """
  The public catalog projection and the release state behind it.

  Ash holds what the site needs to *search and describe* — Climb summaries,
  which release is live, which bootstrap release is published. It does not hold
  the protocol objects themselves: those stay in the generated bundle as the
  exact bytes `techtree-python` produced (spec section 8.8), and are served from
  there after being hashed again. Keeping the two apart is what stops the
  website from becoming a second, subtly different scientific representation.

  Every write action here is import machinery. Public interfaces read; only the
  importer and the publication switch write, as `Regents.Account.Actors.System`, the one
  actor the write policies admit.
  """

  use Ash.Domain, otp_app: :regents

  @default_catalog_root {:priv, "techtree/catalog"}
  @default_channel "development"
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Catalog.CatalogEntry)

    register_resource(Regents.Techtree.Catalog.CatalogRelease)

    register_resource(Regents.Techtree.Catalog.BootstrapRelease)
  end

  @doc """
  The directory holding the catalog bundle this build serves.

  Configured as `{:priv, subdirectory}` to name a directory shipped inside the
  release, or as a plain path to name a bundle deployed beside it.
  """
  @spec catalog_root() :: Path.t()
  def catalog_root do
    :regents
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:catalog_root, @default_catalog_root)
    |> case do
      {:priv, subdirectory} -> Application.app_dir(:regents, ["priv", subdirectory])
      path when is_binary(path) -> path
    end
  end

  @doc "The canonical immutable snapshot directory for a full source revision."
  @spec snapshot_path(String.t()) :: {:ok, Path.t()} | {:error, Error.t()}
  def snapshot_path(revision) do
    if is_binary(revision) and Regex.match?(~r/\A[0-9a-f]{40}\z/, revision) do
      Regents.Techtree.Catalog.Bundle.resolve(Path.expand(catalog_root()), "sources/" <> revision)
    else
      {:error,
       Regents.Techtree.Catalog.Error.bundle_invalid(
         "a catalog source revision must be 40 lowercase hex characters"
       )}
    end
  end

  @doc """
  The release channel this build imports and serves.
  """
  @spec channel() :: String.t()
  def channel do
    :regents
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:channel, @default_channel)
  end

  delegate_interface(Regents.Techtree.Catalog.CatalogEntry, [
    {:can_climb_for_campaign, 3},
    {:can_climb_for_campaign, 4},
    {:can_climb_for_campaign, 5},
    {:can_climb_for_campaign?, 3},
    {:can_climb_for_campaign?, 4},
    {:can_climb_for_campaign?, 5},
    {:can_climbs_for_slug, 2},
    {:can_climbs_for_slug, 3},
    {:can_climbs_for_slug, 4},
    {:can_climbs_for_slug?, 2},
    {:can_climbs_for_slug?, 3},
    {:can_climbs_for_slug?, 4},
    {:can_get_entry_by_digest, 2},
    {:can_get_entry_by_digest, 3},
    {:can_get_entry_by_digest, 4},
    {:can_get_entry_by_digest?, 2},
    {:can_get_entry_by_digest?, 3},
    {:can_get_entry_by_digest?, 4},
    {:can_get_entry_by_reference, 3},
    {:can_get_entry_by_reference, 4},
    {:can_get_entry_by_reference, 5},
    {:can_get_entry_by_reference?, 3},
    {:can_get_entry_by_reference?, 4},
    {:can_get_entry_by_reference?, 5},
    {:can_list_active_climbs, 1},
    {:can_list_active_climbs, 2},
    {:can_list_active_climbs, 3},
    {:can_list_active_climbs?, 1},
    {:can_list_active_climbs?, 2},
    {:can_list_active_climbs?, 3},
    {:can_list_catalog_entries, 1},
    {:can_list_catalog_entries, 2},
    {:can_list_catalog_entries, 3},
    {:can_list_catalog_entries?, 1},
    {:can_list_catalog_entries?, 2},
    {:can_list_catalog_entries?, 3},
    {:can_retire_entries_missing_from_import, 2},
    {:can_retire_entries_missing_from_import, 3},
    {:can_retire_entries_missing_from_import, 4},
    {:can_retire_entries_missing_from_import?, 2},
    {:can_retire_entries_missing_from_import?, 3},
    {:can_retire_entries_missing_from_import?, 4},
    {:can_upsert_entry_from_import, 1},
    {:can_upsert_entry_from_import, 2},
    {:can_upsert_entry_from_import, 3},
    {:can_upsert_entry_from_import?, 1},
    {:can_upsert_entry_from_import?, 2},
    {:can_upsert_entry_from_import?, 3},
    {:changeset_to_retire_entries_missing_from_import, 1},
    {:changeset_to_retire_entries_missing_from_import, 2},
    {:changeset_to_retire_entries_missing_from_import, 3},
    {:changeset_to_upsert_entry_from_import, 0},
    {:changeset_to_upsert_entry_from_import, 1},
    {:changeset_to_upsert_entry_from_import, 2},
    {:climb_for_campaign, 2},
    {:climb_for_campaign, 3},
    {:climb_for_campaign, 4},
    {:climb_for_campaign!, 2},
    {:climb_for_campaign!, 3},
    {:climb_for_campaign!, 4},
    {:climbs_for_slug, 1},
    {:climbs_for_slug, 2},
    {:climbs_for_slug, 3},
    {:climbs_for_slug!, 1},
    {:climbs_for_slug!, 2},
    {:climbs_for_slug!, 3},
    {:get_entry_by_digest, 1},
    {:get_entry_by_digest, 2},
    {:get_entry_by_digest, 3},
    {:get_entry_by_digest!, 1},
    {:get_entry_by_digest!, 2},
    {:get_entry_by_digest!, 3},
    {:get_entry_by_reference, 2},
    {:get_entry_by_reference, 3},
    {:get_entry_by_reference, 4},
    {:get_entry_by_reference!, 2},
    {:get_entry_by_reference!, 3},
    {:get_entry_by_reference!, 4},
    {:list_active_climbs, 0},
    {:list_active_climbs, 1},
    {:list_active_climbs, 2},
    {:list_active_climbs!, 0},
    {:list_active_climbs!, 1},
    {:list_active_climbs!, 2},
    {:list_catalog_entries, 0},
    {:list_catalog_entries, 1},
    {:list_catalog_entries, 2},
    {:list_catalog_entries!, 0},
    {:list_catalog_entries!, 1},
    {:list_catalog_entries!, 2},
    {:query_to_climb_for_campaign, 2},
    {:query_to_climb_for_campaign, 3},
    {:query_to_climb_for_campaign, 4},
    {:query_to_climbs_for_slug, 1},
    {:query_to_climbs_for_slug, 2},
    {:query_to_climbs_for_slug, 3},
    {:query_to_get_entry_by_digest, 1},
    {:query_to_get_entry_by_digest, 2},
    {:query_to_get_entry_by_digest, 3},
    {:query_to_get_entry_by_reference, 2},
    {:query_to_get_entry_by_reference, 3},
    {:query_to_get_entry_by_reference, 4},
    {:query_to_list_active_climbs, 0},
    {:query_to_list_active_climbs, 1},
    {:query_to_list_active_climbs, 2},
    {:query_to_list_catalog_entries, 0},
    {:query_to_list_catalog_entries, 1},
    {:query_to_list_catalog_entries, 2},
    {:retire_entries_missing_from_import, 1},
    {:retire_entries_missing_from_import, 2},
    {:retire_entries_missing_from_import, 3},
    {:retire_entries_missing_from_import!, 1},
    {:retire_entries_missing_from_import!, 2},
    {:retire_entries_missing_from_import!, 3},
    {:upsert_entry_from_import, 0},
    {:upsert_entry_from_import, 1},
    {:upsert_entry_from_import, 2},
    {:upsert_entry_from_import!, 0},
    {:upsert_entry_from_import!, 1},
    {:upsert_entry_from_import!, 2}
  ])

  delegate_interface(Regents.Techtree.Catalog.CatalogRelease, [
    {:activate_catalog_release, 1},
    {:activate_catalog_release, 2},
    {:activate_catalog_release, 3},
    {:activate_catalog_release!, 1},
    {:activate_catalog_release!, 2},
    {:activate_catalog_release!, 3},
    {:active_catalog_release, 1},
    {:active_catalog_release, 2},
    {:active_catalog_release, 3},
    {:active_catalog_release!, 1},
    {:active_catalog_release!, 2},
    {:active_catalog_release!, 3},
    {:begin_catalog_import, 0},
    {:begin_catalog_import, 1},
    {:begin_catalog_import, 2},
    {:begin_catalog_import!, 0},
    {:begin_catalog_import!, 1},
    {:begin_catalog_import!, 2},
    {:can_activate_catalog_release, 2},
    {:can_activate_catalog_release, 3},
    {:can_activate_catalog_release, 4},
    {:can_activate_catalog_release?, 2},
    {:can_activate_catalog_release?, 3},
    {:can_activate_catalog_release?, 4},
    {:can_active_catalog_release, 2},
    {:can_active_catalog_release, 3},
    {:can_active_catalog_release, 4},
    {:can_active_catalog_release?, 2},
    {:can_active_catalog_release?, 3},
    {:can_active_catalog_release?, 4},
    {:can_begin_catalog_import, 1},
    {:can_begin_catalog_import, 2},
    {:can_begin_catalog_import, 3},
    {:can_begin_catalog_import?, 1},
    {:can_begin_catalog_import?, 2},
    {:can_begin_catalog_import?, 3},
    {:can_complete_catalog_import, 2},
    {:can_complete_catalog_import, 3},
    {:can_complete_catalog_import, 4},
    {:can_complete_catalog_import?, 2},
    {:can_complete_catalog_import?, 3},
    {:can_complete_catalog_import?, 4},
    {:can_deactivate_catalog_release, 2},
    {:can_deactivate_catalog_release, 3},
    {:can_deactivate_catalog_release, 4},
    {:can_deactivate_catalog_release?, 2},
    {:can_deactivate_catalog_release?, 3},
    {:can_deactivate_catalog_release?, 4},
    {:can_fail_catalog_import, 3},
    {:can_fail_catalog_import, 4},
    {:can_fail_catalog_import, 5},
    {:can_fail_catalog_import?, 3},
    {:can_fail_catalog_import?, 4},
    {:can_fail_catalog_import?, 5},
    {:can_list_catalog_releases, 1},
    {:can_list_catalog_releases, 2},
    {:can_list_catalog_releases, 3},
    {:can_list_catalog_releases?, 1},
    {:can_list_catalog_releases?, 2},
    {:can_list_catalog_releases?, 3},
    {:changeset_to_activate_catalog_release, 1},
    {:changeset_to_activate_catalog_release, 2},
    {:changeset_to_activate_catalog_release, 3},
    {:changeset_to_begin_catalog_import, 0},
    {:changeset_to_begin_catalog_import, 1},
    {:changeset_to_begin_catalog_import, 2},
    {:changeset_to_complete_catalog_import, 1},
    {:changeset_to_complete_catalog_import, 2},
    {:changeset_to_complete_catalog_import, 3},
    {:changeset_to_deactivate_catalog_release, 1},
    {:changeset_to_deactivate_catalog_release, 2},
    {:changeset_to_deactivate_catalog_release, 3},
    {:changeset_to_fail_catalog_import, 2},
    {:changeset_to_fail_catalog_import, 3},
    {:changeset_to_fail_catalog_import, 4},
    {:complete_catalog_import, 1},
    {:complete_catalog_import, 2},
    {:complete_catalog_import, 3},
    {:complete_catalog_import!, 1},
    {:complete_catalog_import!, 2},
    {:complete_catalog_import!, 3},
    {:deactivate_catalog_release, 1},
    {:deactivate_catalog_release, 2},
    {:deactivate_catalog_release, 3},
    {:deactivate_catalog_release!, 1},
    {:deactivate_catalog_release!, 2},
    {:deactivate_catalog_release!, 3},
    {:fail_catalog_import, 2},
    {:fail_catalog_import, 3},
    {:fail_catalog_import, 4},
    {:fail_catalog_import!, 2},
    {:fail_catalog_import!, 3},
    {:fail_catalog_import!, 4},
    {:list_catalog_releases, 0},
    {:list_catalog_releases, 1},
    {:list_catalog_releases, 2},
    {:list_catalog_releases!, 0},
    {:list_catalog_releases!, 1},
    {:list_catalog_releases!, 2},
    {:query_to_active_catalog_release, 1},
    {:query_to_active_catalog_release, 2},
    {:query_to_active_catalog_release, 3},
    {:query_to_list_catalog_releases, 0},
    {:query_to_list_catalog_releases, 1},
    {:query_to_list_catalog_releases, 2}
  ])

  delegate_interface(Regents.Techtree.Catalog.BootstrapRelease, [
    {:activate_bootstrap_release, 1},
    {:activate_bootstrap_release, 2},
    {:activate_bootstrap_release, 3},
    {:activate_bootstrap_release!, 1},
    {:activate_bootstrap_release!, 2},
    {:activate_bootstrap_release!, 3},
    {:active_bootstrap_release, 1},
    {:active_bootstrap_release, 2},
    {:active_bootstrap_release, 3},
    {:active_bootstrap_release!, 1},
    {:active_bootstrap_release!, 2},
    {:active_bootstrap_release!, 3},
    {:can_activate_bootstrap_release, 2},
    {:can_activate_bootstrap_release, 3},
    {:can_activate_bootstrap_release, 4},
    {:can_activate_bootstrap_release?, 2},
    {:can_activate_bootstrap_release?, 3},
    {:can_activate_bootstrap_release?, 4},
    {:can_active_bootstrap_release, 2},
    {:can_active_bootstrap_release, 3},
    {:can_active_bootstrap_release, 4},
    {:can_active_bootstrap_release?, 2},
    {:can_active_bootstrap_release?, 3},
    {:can_active_bootstrap_release?, 4},
    {:can_deactivate_bootstrap_release, 2},
    {:can_deactivate_bootstrap_release, 3},
    {:can_deactivate_bootstrap_release, 4},
    {:can_deactivate_bootstrap_release?, 2},
    {:can_deactivate_bootstrap_release?, 3},
    {:can_deactivate_bootstrap_release?, 4},
    {:can_stage_bootstrap_release, 1},
    {:can_stage_bootstrap_release, 2},
    {:can_stage_bootstrap_release, 3},
    {:can_stage_bootstrap_release?, 1},
    {:can_stage_bootstrap_release?, 2},
    {:can_stage_bootstrap_release?, 3},
    {:changeset_to_activate_bootstrap_release, 1},
    {:changeset_to_activate_bootstrap_release, 2},
    {:changeset_to_activate_bootstrap_release, 3},
    {:changeset_to_deactivate_bootstrap_release, 1},
    {:changeset_to_deactivate_bootstrap_release, 2},
    {:changeset_to_deactivate_bootstrap_release, 3},
    {:changeset_to_stage_bootstrap_release, 0},
    {:changeset_to_stage_bootstrap_release, 1},
    {:changeset_to_stage_bootstrap_release, 2},
    {:deactivate_bootstrap_release, 1},
    {:deactivate_bootstrap_release, 2},
    {:deactivate_bootstrap_release, 3},
    {:deactivate_bootstrap_release!, 1},
    {:deactivate_bootstrap_release!, 2},
    {:deactivate_bootstrap_release!, 3},
    {:query_to_active_bootstrap_release, 1},
    {:query_to_active_bootstrap_release, 2},
    {:query_to_active_bootstrap_release, 3},
    {:stage_bootstrap_release, 0},
    {:stage_bootstrap_release, 1},
    {:stage_bootstrap_release, 2},
    {:stage_bootstrap_release!, 0},
    {:stage_bootstrap_release!, 1},
    {:stage_bootstrap_release!, 2}
  ])
end
