defmodule Regents.Cloak.Changes.NormalizeTailscaleOrigin do
  @moduledoc """
  Normalizes a validated `tailscale_origin` attribute on create or atomic update.
  """

  use Ash.Resource.Change

  alias Regents.Cloak.TailscaleOrigin

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :tailscale_origin) do
      {:ok, value} ->
        case TailscaleOrigin.normalize(value) do
          {:ok, normalized} ->
            Ash.Changeset.force_change_attribute(changeset, :tailscale_origin, normalized)

          {:error, _reason} ->
            changeset
        end

      :error ->
        changeset
    end
  end

  @impl true
  def atomic(changeset, _opts, _context) do
    case Ash.Changeset.fetch_change(changeset, :tailscale_origin) do
      {:ok, value} ->
        case TailscaleOrigin.normalize(value) do
          {:ok, normalized} -> {:atomic, %{tailscale_origin: expr(^normalized)}}
          {:error, _reason} -> {:ok, changeset}
        end

      :error ->
        {:ok, changeset}
    end
  end
end
