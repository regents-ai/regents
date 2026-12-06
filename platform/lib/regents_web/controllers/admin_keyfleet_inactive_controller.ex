defmodule RegentsWeb.AdminKeyfleetInactiveController do
  @moduledoc """
  Admin-only CSV export of the Keyfleet inactive Key holder cohort
  (`GET /admin/keyfleet/inactive.csv`), behind `RegentsWeb.ErrorsAdmin`.
  """

  use RegentsWeb, :controller

  alias Regents.Keyfleet.{Fleets, Outreach}

  def csv(conn, params) do
    fleet_filter = valid_fleet(params["fleet"])
    bucket_filter = Outreach.parse_bucket(params["bucket"])
    cohort = Outreach.cohort(fleet_id: fleet_filter, bucket: bucket_filter)
    body = Outreach.to_csv(cohort.rows, RegentsWeb.Endpoint.url())

    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_content_type("text/csv", "utf-8")
    |> put_resp_header(
      "content-disposition",
      ~s(attachment; filename="keyfleet-inactive-holders.csv")
    )
    |> send_resp(200, body)
  end

  defp valid_fleet(id) when is_binary(id) do
    if id in Fleets.catalog_ids(), do: id, else: nil
  end

  defp valid_fleet(_other), do: nil
end
