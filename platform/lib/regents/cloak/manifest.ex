defmodule Regents.Cloak.Manifest do
  @moduledoc """
  Compile-time loader for the synced Regents Cloak Capability Manifest
  (`priv/cloak/capability-manifest.v1.json`) and Provider Catalog
  (`priv/cloak/provider-catalog.v1.json`).

  Separates release-specific observed status from timeless marketing prose so
  `/cloak/capabilities.json`, `/cloak`, and `/docs/cloak/*` never drift from
  the verified `regents-ai/cloak` repository.
  """

  @manifest_path Application.app_dir(:regents, "priv/cloak/capability-manifest.v1.json")
  @catalog_path Application.app_dir(:regents, "priv/cloak/provider-catalog.v1.json")

  @external_resource @manifest_path
  @external_resource @catalog_path

  @manifest_raw File.read!(@manifest_path)
  @manifest_decoded Jason.decode!(@manifest_raw)
  @catalog_raw File.read!(@catalog_path)
  @catalog_decoded Jason.decode!(@catalog_raw)

  @doc "Returns the raw JSON string of `capability-manifest.v1.json`."
  def raw_json, do: @manifest_raw

  @doc "Returns the decoded map of `capability-manifest.v1.json`."
  def capability_manifest, do: @manifest_decoded

  @doc "Returns the decoded map of `provider-catalog.v1.json`."
  def provider_catalog, do: @catalog_decoded

  @doc "Returns exact route vs. cloud-provider-group counts from the synced catalog."
  def provider_summary, do: Map.fetch!(@manifest_decoded, "providerSummary")

  @doc "Returns formal model/config counts and explicit non-proven scope boundary."
  def formal_summary, do: Map.fetch!(@manifest_decoded, "formalSummary")
end
