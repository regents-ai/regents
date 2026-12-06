defmodule Regents.Techtree.ModelClimb do
  @moduledoc """
  Model Climb on the site (contract `docs/spec/model-climb-v1.md`): the proofs
  a person's paired agents send, kept privately for that person. Training and
  evaluation run on the person's own machine and accounts; nothing here spends.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.ModelClimb.Report)
  end

  delegate_interface(Regents.Techtree.ModelClimb.Report, [
    {:can_get_my_report, 2},
    {:can_get_my_report, 3},
    {:can_get_my_report, 4},
    {:can_get_my_report?, 2},
    {:can_get_my_report?, 3},
    {:can_get_my_report?, 4},
    {:can_list_my_reports, 1},
    {:can_list_my_reports, 2},
    {:can_list_my_reports, 3},
    {:can_list_my_reports?, 1},
    {:can_list_my_reports?, 2},
    {:can_list_my_reports?, 3},
    {:can_submit_report, 3},
    {:can_submit_report, 4},
    {:can_submit_report, 5},
    {:can_submit_report?, 3},
    {:can_submit_report?, 4},
    {:can_submit_report?, 5},
    {:changeset_to_submit_report, 2},
    {:changeset_to_submit_report, 3},
    {:changeset_to_submit_report, 4},
    {:get_my_report, 1},
    {:get_my_report, 2},
    {:get_my_report, 3},
    {:get_my_report!, 1},
    {:get_my_report!, 2},
    {:get_my_report!, 3},
    {:list_my_reports, 0},
    {:list_my_reports, 1},
    {:list_my_reports, 2},
    {:list_my_reports!, 0},
    {:list_my_reports!, 1},
    {:list_my_reports!, 2},
    {:query_to_get_my_report, 1},
    {:query_to_get_my_report, 2},
    {:query_to_get_my_report, 3},
    {:query_to_list_my_reports, 0},
    {:query_to_list_my_reports, 1},
    {:query_to_list_my_reports, 2},
    {:submit_report, 2},
    {:submit_report, 3},
    {:submit_report, 4},
    {:submit_report!, 2},
    {:submit_report!, 3},
    {:submit_report!, 4}
  ])
end
