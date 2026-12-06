defmodule Regents.Patchbay.Assist do
  @moduledoc """
  Assists: somebody stuck on a site's tools tells Patchbay what they are
  trying to do, and Patchbay works out the right call for them.

  An agent signed in with SIWA gets a few free ones a day, counted by
  `Regents.Patchbay.Assist.Allowance`. Paid assists have ended: the runs they bought
  keep their records, and a fee still on its way to the staking contract is
  forwarded as before.
  """

  use Ash.Domain, otp_app: :regents

  require Ash.Query

  alias Regents.Patchbay.Assist.Run
  import Regents.AshDomain

  resources do
    register_resource(Regents.Patchbay.Assist.Run)

    register_resource(Regents.Patchbay.Assist.Decision)

    register_resource(Regents.Patchbay.Assist.ModelCall)
  end

  @doc """
  Opens a free run for the SIWA-signed `agent`, its work queued with it:
  `request` as `Regents.Patchbay.Assist.Request.draft/1` returned it, under one of
  the free fixes its wallet has left today.
  """
  @spec request_agent_free_run(map(), struct()) :: {:ok, Run.t()} | {:error, term()}
  def request_agent_free_run(request, agent) do
    Ash.transact(Run, fn ->
      hold_free_fixes()

      with {:ok, run} <- open_agent_free_run(%{request: request, grant: :agent}, actor: agent),
           do: run
    end)
  end

  # Free fixes are counted and the run opened under one lock every free fix
  # takes, held until the opening commits, so requests that arrive together
  # cannot both take the last one, whether it is the agent's or the site's.
  defp hold_free_fixes do
    Regents.Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
      "patchbay free fixes"
    ])
  end

  @doc """
  Saves every run the browser `browser_session_id` names asked for without
  signing in to `profile`, who has just signed in on it, so the person's
  profile keeps every answer Jev gave them. A browser with no forum identity
  has nothing to save.
  """
  @spec save_browser_runs(Ash.UUID.t() | nil, struct()) :: :ok
  def save_browser_runs(nil, _profile), do: :ok

  def save_browser_runs(browser_session_id, profile) do
    # Sign-in's own write: the browser is known by the identity in its signed
    # cookie and the person by the tokens Privy just verified.
    Regents.Patchbay.Assist.Run
    |> Ash.Query.filter(browser_session_id == ^browser_session_id and is_nil(payer_profile_id))
    |> Ash.bulk_update!(:save_to_payer, %{payer_profile_id: profile.id},
      authorize?: false,
      return_records?: false
    )

    :ok
  end

  @doc """
  Hands a run that waited on a person back to Patchbay: the run is reopened
  as paid and the fact is written on it, in one transaction, and its work is
  queued like any other's once both are written. Nothing is paid twice, and
  a fee already forwarded is not forwarded again. A run that is not waiting on a person is left as it is. Run by a
  person at Patchbay from the release's console:

      bin/patchbay rpc 'Regents.Patchbay.Assist.rerun("<run id>")'
  """
  @spec rerun(Ash.UUID.t()) :: {:ok, Run.t()} | {:error, term()}
  def rerun(run_id) do
    # A person at Patchbay's console: the run answers to no request.
    Ash.transact(Run, fn ->
      with {:ok, run} <- get_run(run_id, authorize?: false),
           {:ok, reopened} <- reopen_run(run, authorize?: false),
           {:ok, noted} <-
             record_step(reopened, %{"note" => "A person at Patchbay picked this up again."},
               authorize?: false
             ),
           do: noted
    end)
  end

  @doc """
  The REGENT staking contract each fee is forwarded to as revenue, or nil
  when this Patchbay has none set, in which case fees stay in the wallet
  they were paid to.
  """
  @spec staking_contract_address() :: String.t() | nil
  def staking_contract_address, do: setting(:staking_contract_address)

  defp setting(name) do
    case Application.get_env(:regents, :assist, [])[name] do
      value when is_binary(value) ->
        case String.trim(value) do
          "" -> nil
          trimmed -> trimmed
        end

      _unset ->
        nil
    end
  end

  delegate_interface(Regents.Patchbay.Assist.Run, [
    {:can_finish_run, 2},
    {:can_finish_run, 3},
    {:can_finish_run, 4},
    {:can_finish_run?, 2},
    {:can_finish_run?, 3},
    {:can_finish_run?, 4},
    {:can_get_open_run_for_browser, 2},
    {:can_get_open_run_for_browser, 3},
    {:can_get_open_run_for_browser, 4},
    {:can_get_open_run_for_browser?, 2},
    {:can_get_open_run_for_browser?, 3},
    {:can_get_open_run_for_browser?, 4},
    {:can_get_open_run_for_payer, 2},
    {:can_get_open_run_for_payer, 3},
    {:can_get_open_run_for_payer, 4},
    {:can_get_open_run_for_payer?, 2},
    {:can_get_open_run_for_payer?, 3},
    {:can_get_open_run_for_payer?, 4},
    {:can_get_run, 2},
    {:can_get_run, 3},
    {:can_get_run, 4},
    {:can_get_run?, 2},
    {:can_get_run?, 3},
    {:can_get_run?, 4},
    {:can_get_run_as_browser, 3},
    {:can_get_run_as_browser, 4},
    {:can_get_run_as_browser, 5},
    {:can_get_run_as_browser?, 3},
    {:can_get_run_as_browser?, 4},
    {:can_get_run_as_browser?, 5},
    {:can_list_runs_asked_by, 2},
    {:can_list_runs_asked_by, 3},
    {:can_list_runs_asked_by, 4},
    {:can_list_runs_asked_by?, 2},
    {:can_list_runs_asked_by?, 3},
    {:can_list_runs_asked_by?, 4},
    {:can_open_agent_free_run, 1},
    {:can_open_agent_free_run, 2},
    {:can_open_agent_free_run, 3},
    {:can_open_agent_free_run?, 1},
    {:can_open_agent_free_run?, 2},
    {:can_open_agent_free_run?, 3},
    {:can_record_deposited, 2},
    {:can_record_deposited, 3},
    {:can_record_deposited, 4},
    {:can_record_deposited?, 2},
    {:can_record_deposited?, 3},
    {:can_record_deposited?, 4},
    {:can_record_fee_failed, 2},
    {:can_record_fee_failed, 3},
    {:can_record_fee_failed, 4},
    {:can_record_fee_failed?, 2},
    {:can_record_fee_failed?, 3},
    {:can_record_fee_failed?, 4},
    {:can_record_step, 3},
    {:can_record_step, 4},
    {:can_record_step, 5},
    {:can_record_step?, 3},
    {:can_record_step?, 4},
    {:can_record_step?, 5},
    {:can_release_fee, 2},
    {:can_release_fee, 3},
    {:can_release_fee, 4},
    {:can_release_fee?, 2},
    {:can_release_fee?, 3},
    {:can_release_fee?, 4},
    {:can_reopen_run, 2},
    {:can_reopen_run, 3},
    {:can_reopen_run, 4},
    {:can_reopen_run?, 2},
    {:can_reopen_run?, 3},
    {:can_reopen_run?, 4},
    {:can_start_run, 2},
    {:can_start_run, 3},
    {:can_start_run, 4},
    {:can_start_run?, 2},
    {:can_start_run?, 3},
    {:can_start_run?, 4},
    {:can_take_fee, 2},
    {:can_take_fee, 3},
    {:can_take_fee, 4},
    {:can_take_fee?, 2},
    {:can_take_fee?, 3},
    {:can_take_fee?, 4},
    {:changeset_to_finish_run, 1},
    {:changeset_to_finish_run, 2},
    {:changeset_to_finish_run, 3},
    {:changeset_to_open_agent_free_run, 0},
    {:changeset_to_open_agent_free_run, 1},
    {:changeset_to_open_agent_free_run, 2},
    {:changeset_to_record_deposited, 1},
    {:changeset_to_record_deposited, 2},
    {:changeset_to_record_deposited, 3},
    {:changeset_to_record_fee_failed, 1},
    {:changeset_to_record_fee_failed, 2},
    {:changeset_to_record_fee_failed, 3},
    {:changeset_to_record_step, 2},
    {:changeset_to_record_step, 3},
    {:changeset_to_record_step, 4},
    {:changeset_to_release_fee, 1},
    {:changeset_to_release_fee, 2},
    {:changeset_to_release_fee, 3},
    {:changeset_to_reopen_run, 1},
    {:changeset_to_reopen_run, 2},
    {:changeset_to_reopen_run, 3},
    {:changeset_to_start_run, 1},
    {:changeset_to_start_run, 2},
    {:changeset_to_start_run, 3},
    {:changeset_to_take_fee, 1},
    {:changeset_to_take_fee, 2},
    {:changeset_to_take_fee, 3},
    {:finish_run, 1},
    {:finish_run, 2},
    {:finish_run, 3},
    {:finish_run!, 1},
    {:finish_run!, 2},
    {:finish_run!, 3},
    {:get_open_run_for_browser, 1},
    {:get_open_run_for_browser, 2},
    {:get_open_run_for_browser, 3},
    {:get_open_run_for_browser!, 1},
    {:get_open_run_for_browser!, 2},
    {:get_open_run_for_browser!, 3},
    {:get_open_run_for_payer, 1},
    {:get_open_run_for_payer, 2},
    {:get_open_run_for_payer, 3},
    {:get_open_run_for_payer!, 1},
    {:get_open_run_for_payer!, 2},
    {:get_open_run_for_payer!, 3},
    {:get_run, 1},
    {:get_run, 2},
    {:get_run, 3},
    {:get_run!, 1},
    {:get_run!, 2},
    {:get_run!, 3},
    {:get_run_as_browser, 2},
    {:get_run_as_browser, 3},
    {:get_run_as_browser, 4},
    {:get_run_as_browser!, 2},
    {:get_run_as_browser!, 3},
    {:get_run_as_browser!, 4},
    {:list_runs_asked_by, 1},
    {:list_runs_asked_by, 2},
    {:list_runs_asked_by, 3},
    {:list_runs_asked_by!, 1},
    {:list_runs_asked_by!, 2},
    {:list_runs_asked_by!, 3},
    {:open_agent_free_run, 0},
    {:open_agent_free_run, 1},
    {:open_agent_free_run, 2},
    {:open_agent_free_run!, 0},
    {:open_agent_free_run!, 1},
    {:open_agent_free_run!, 2},
    {:query_to_get_open_run_for_browser, 1},
    {:query_to_get_open_run_for_browser, 2},
    {:query_to_get_open_run_for_browser, 3},
    {:query_to_get_open_run_for_payer, 1},
    {:query_to_get_open_run_for_payer, 2},
    {:query_to_get_open_run_for_payer, 3},
    {:query_to_get_run, 1},
    {:query_to_get_run, 2},
    {:query_to_get_run, 3},
    {:query_to_get_run_as_browser, 2},
    {:query_to_get_run_as_browser, 3},
    {:query_to_get_run_as_browser, 4},
    {:query_to_list_runs_asked_by, 1},
    {:query_to_list_runs_asked_by, 2},
    {:query_to_list_runs_asked_by, 3},
    {:record_deposited, 1},
    {:record_deposited, 2},
    {:record_deposited, 3},
    {:record_deposited!, 1},
    {:record_deposited!, 2},
    {:record_deposited!, 3},
    {:record_fee_failed, 1},
    {:record_fee_failed, 2},
    {:record_fee_failed, 3},
    {:record_fee_failed!, 1},
    {:record_fee_failed!, 2},
    {:record_fee_failed!, 3},
    {:record_step, 2},
    {:record_step, 3},
    {:record_step, 4},
    {:record_step!, 2},
    {:record_step!, 3},
    {:record_step!, 4},
    {:release_fee, 1},
    {:release_fee, 2},
    {:release_fee, 3},
    {:release_fee!, 1},
    {:release_fee!, 2},
    {:release_fee!, 3},
    {:reopen_run, 1},
    {:reopen_run, 2},
    {:reopen_run, 3},
    {:reopen_run!, 1},
    {:reopen_run!, 2},
    {:reopen_run!, 3},
    {:start_run, 1},
    {:start_run, 2},
    {:start_run, 3},
    {:start_run!, 1},
    {:start_run!, 2},
    {:start_run!, 3},
    {:take_fee, 1},
    {:take_fee, 2},
    {:take_fee, 3},
    {:take_fee!, 1},
    {:take_fee!, 2},
    {:take_fee!, 3}
  ])

  delegate_interface(Regents.Patchbay.Assist.Decision, [
    {:can_get_decision, 2},
    {:can_get_decision, 3},
    {:can_get_decision, 4},
    {:can_get_decision?, 2},
    {:can_get_decision?, 3},
    {:can_get_decision?, 4},
    {:can_record_decision, 1},
    {:can_record_decision, 2},
    {:can_record_decision, 3},
    {:can_record_decision?, 1},
    {:can_record_decision?, 2},
    {:can_record_decision?, 3},
    {:can_report_decision, 3},
    {:can_report_decision, 4},
    {:can_report_decision, 5},
    {:can_report_decision?, 3},
    {:can_report_decision?, 4},
    {:can_report_decision?, 5},
    {:changeset_to_record_decision, 0},
    {:changeset_to_record_decision, 1},
    {:changeset_to_record_decision, 2},
    {:changeset_to_report_decision, 2},
    {:changeset_to_report_decision, 3},
    {:changeset_to_report_decision, 4},
    {:get_decision, 1},
    {:get_decision, 2},
    {:get_decision, 3},
    {:get_decision!, 1},
    {:get_decision!, 2},
    {:get_decision!, 3},
    {:query_to_get_decision, 1},
    {:query_to_get_decision, 2},
    {:query_to_get_decision, 3},
    {:record_decision, 0},
    {:record_decision, 1},
    {:record_decision, 2},
    {:record_decision!, 0},
    {:record_decision!, 1},
    {:record_decision!, 2},
    {:report_decision, 2},
    {:report_decision, 3},
    {:report_decision, 4},
    {:report_decision!, 2},
    {:report_decision!, 3},
    {:report_decision!, 4}
  ])

  delegate_interface(Regents.Patchbay.Assist.ModelCall, [
    {:ask_model, 0},
    {:ask_model, 1},
    {:ask_model, 2},
    {:ask_model!, 0},
    {:ask_model!, 1},
    {:ask_model!, 2},
    {:ask_model_to_check_post, 0},
    {:ask_model_to_check_post, 1},
    {:ask_model_to_check_post, 2},
    {:ask_model_to_check_post!, 0},
    {:ask_model_to_check_post!, 1},
    {:ask_model_to_check_post!, 2},
    {:can_ask_model, 1},
    {:can_ask_model, 2},
    {:can_ask_model, 3},
    {:can_ask_model?, 1},
    {:can_ask_model?, 2},
    {:can_ask_model?, 3},
    {:can_ask_model_to_check_post, 1},
    {:can_ask_model_to_check_post, 2},
    {:can_ask_model_to_check_post, 3},
    {:can_ask_model_to_check_post?, 1},
    {:can_ask_model_to_check_post?, 2},
    {:can_ask_model_to_check_post?, 3},
    {:can_close_model_call, 2},
    {:can_close_model_call, 3},
    {:can_close_model_call, 4},
    {:can_close_model_call?, 2},
    {:can_close_model_call?, 3},
    {:can_close_model_call?, 4},
    {:can_fail_model_call, 2},
    {:can_fail_model_call, 3},
    {:can_fail_model_call, 4},
    {:can_fail_model_call?, 2},
    {:can_fail_model_call?, 3},
    {:can_fail_model_call?, 4},
    {:changeset_to_ask_model, 0},
    {:changeset_to_ask_model, 1},
    {:changeset_to_ask_model, 2},
    {:changeset_to_ask_model_to_check_post, 0},
    {:changeset_to_ask_model_to_check_post, 1},
    {:changeset_to_ask_model_to_check_post, 2},
    {:changeset_to_close_model_call, 1},
    {:changeset_to_close_model_call, 2},
    {:changeset_to_close_model_call, 3},
    {:changeset_to_fail_model_call, 1},
    {:changeset_to_fail_model_call, 2},
    {:changeset_to_fail_model_call, 3},
    {:close_model_call, 1},
    {:close_model_call, 2},
    {:close_model_call, 3},
    {:close_model_call!, 1},
    {:close_model_call!, 2},
    {:close_model_call!, 3},
    {:fail_model_call, 1},
    {:fail_model_call, 2},
    {:fail_model_call, 3},
    {:fail_model_call!, 1},
    {:fail_model_call!, 2},
    {:fail_model_call!, 3}
  ])
end
