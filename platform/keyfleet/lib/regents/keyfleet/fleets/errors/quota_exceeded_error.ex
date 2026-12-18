defmodule Regents.Keyfleet.Fleets.Errors.QuotaExceededError do
  @moduledoc "Raised or returned when a fleet reaches its code repository or notebook space provisioning quota."
  use Splode.Error, fields: [:fleet_id, :resource, :used, :limit, :detail], class: :invalid

  def message(%{detail: detail}) when is_binary(detail) and detail != "", do: detail

  def message(%{resource: resource, used: used, limit: limit}) do
    "This fleet has reached its #{resource} provisioning limit (#{used}/#{limit})."
  end
end
