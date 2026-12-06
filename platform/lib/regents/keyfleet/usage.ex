defmodule Regents.Keyfleet.Usage do
  @moduledoc """
  What each fleet uses of the site, one calendar month (UTC) at a time
  (`Regents.Keyfleet.Usage.Month`), counted every hour from the records that hold it
  (`Regents.Keyfleet.Usage.Count`) and shown to anyone on the fleet's Treasury page.
  Its notebook hours are counted from the machines its hub lists, read every
  hour (`Regents.Keyfleet.Usage.ReadHub`, `Regents.Keyfleet.Usage.Machine`). It only
  measures: nothing here limits, warns or stops a fleet.
  """
  use Ash.Domain
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Usage.Month)

    register_resource(Regents.Keyfleet.Usage.Machine)
  end

  @doc "The fleet's usage this month so far, as last counted, or nil before its first count."
  def this_month(fleet_id),
    do: month_usage!(fleet_id, Date.beginning_of_month(Date.utc_today()))

  delegate_interface(Regents.Keyfleet.Usage.Month, [
    {:can_count_month, 3},
    {:can_count_month, 4},
    {:can_count_month, 5},
    {:can_count_month?, 3},
    {:can_count_month?, 4},
    {:can_count_month?, 5},
    {:can_count_notebooks, 2},
    {:can_count_notebooks, 3},
    {:can_count_notebooks, 4},
    {:can_count_notebooks?, 2},
    {:can_count_notebooks?, 3},
    {:can_count_notebooks?, 4},
    {:can_month_usage, 3},
    {:can_month_usage, 4},
    {:can_month_usage, 5},
    {:can_month_usage?, 3},
    {:can_month_usage?, 4},
    {:can_month_usage?, 5},
    {:changeset_to_count_month, 2},
    {:changeset_to_count_month, 3},
    {:changeset_to_count_month, 4},
    {:changeset_to_count_notebooks, 1},
    {:changeset_to_count_notebooks, 2},
    {:changeset_to_count_notebooks, 3},
    {:count_month, 2},
    {:count_month, 3},
    {:count_month, 4},
    {:count_month!, 2},
    {:count_month!, 3},
    {:count_month!, 4},
    {:count_notebooks, 1},
    {:count_notebooks, 2},
    {:count_notebooks, 3},
    {:count_notebooks!, 1},
    {:count_notebooks!, 2},
    {:count_notebooks!, 3},
    {:month_usage, 2},
    {:month_usage, 3},
    {:month_usage, 4},
    {:month_usage!, 2},
    {:month_usage!, 3},
    {:month_usage!, 4},
    {:query_to_month_usage, 2},
    {:query_to_month_usage, 3},
    {:query_to_month_usage, 4}
  ])

  delegate_interface(Regents.Keyfleet.Usage.Machine, [
    {:can_record_machines, 1},
    {:can_record_machines, 2},
    {:can_record_machines, 3},
    {:can_record_machines?, 1},
    {:can_record_machines?, 2},
    {:can_record_machines?, 3},
    {:changeset_to_record_machines, 0},
    {:changeset_to_record_machines, 1},
    {:changeset_to_record_machines, 2},
    {:record_machines, 0},
    {:record_machines, 1},
    {:record_machines, 2},
    {:record_machines!, 0},
    {:record_machines!, 1},
    {:record_machines!, 2}
  ])
end
