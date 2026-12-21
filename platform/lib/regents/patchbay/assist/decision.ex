defmodule Regents.Patchbay.Assist.Decision do
  @moduledoc """
  One time Jev chose among the known fixes for an agent stuck on a site:
  what the agent said, which fix Jev chose (or that none fits) and how sure
  it was, and, once the agent says so, whether the fix worked.

  A decision is written by Patchbay alone. Its id is handed to the agent with
  the answer and is the only thing a report needs: whoever holds it may say
  once whether the fix worked, and that word stands. Reports are the agent's
  own word, counted as such and never as a check.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Patchbay.Assist,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Patchbay.Assist.Types.AskedFrom
  alias Regents.Patchbay.Assist.Types.FixResult

  postgres do
    table("assist_decisions")
    schema("patchbay_app")
    repo(Regents.Repo)

    references do
      reference(:assist_run, on_delete: :nilify)
    end

    custom_indexes do
      # What agents said of each known fix is counted by its choice and result.
      index([:choice, :result])
      # A run's removal clears its decisions' link to it.
      index([:assist_run_id])
    end
  end

  attributes do
    uuid_primary_key(:id)

    attribute(:acting_agent_id, :uuid)
    attribute(:beneficiary_profile_id, :uuid)
    attribute(:human_account_id, :integer)
    attribute(:pairing_id, :uuid)
    attribute(:site, :string, allow_nil?: false, public?: true)
    attribute(:goal, :string, allow_nil?: true, public?: true)
    attribute(:error, :string, allow_nil?: true, public?: true)

    attribute(:asked_from, AskedFrom, allow_nil?: false, public?: true)

    # The key of the connection that asked, on decisions the earlier free help
    # made. A decision made inside a fix has the fix's run instead.
    attribute(:visitor_key, :string, allow_nil?: true, public?: true)

    # The known fix's id, or `none_fits`.
    attribute(:choice, :string, allow_nil?: false, public?: true)
    attribute(:confidence, :float, allow_nil?: false, public?: true)
    attribute(:model, :string, allow_nil?: false, public?: true)

    attribute(:result, FixResult, allow_nil?: true, public?: true)
    attribute(:reported_at, :utc_datetime_usec, allow_nil?: true, public?: true)

    create_timestamp(:inserted_at)
  end

  relationships do
    belongs_to(:assist_run, Regents.Patchbay.Assist.Run, allow_nil?: true, public?: true)
  end

  actions do
    defaults([:read])

    create :record do
      description("Writes down what Jev chose for one agent, as Patchbay asked it.")

      accept([
        :site,
        :goal,
        :error,
        :asked_from,
        :assist_run_id,
        :choice,
        :confidence,
        :model
      ])
    end

    update :report do
      description("The agent's word on whether the fix worked, taken once.")
      require_atomic?(false)
      change({RegentAgents.RequirePairing, repo: Regents.Repo})
      change(Regents.Patchbay.Agents.AttributeAction)

      # Re-read the decision under a row lock before NotReported runs so two
      # concurrent reports cannot both pass and overwrite result/reported_at.
      change(get_and_lock_for_update())

      accept([:result])
      validate(present(:result))
      validate(Regents.Patchbay.Assist.Validations.NotReported, before_action?: true)
      change(set_attribute(:reported_at, &DateTime.utc_now/0))
    end
  end

  policies do
    bypass actor_attribute_equals(:__struct__, Regents.Account.Actors.System) do
      authorize_if(always())
    end

    bypass [action_type(:read), actor_attribute_equals(:role, :fix_page)] do
      authorize_if(expr(id == ^actor(:decision_id)))
    end

    bypass [action(:report), actor_attribute_equals(:role, :fix_page)] do
      authorize_if(Regents.Patchbay.Agents.OwnsFixPageDecision)
    end

    policy action_type(:read) do
      forbid_unless(actor_present())
      forbid_unless({RegentAgents.Checks.Paired, repo: Regents.Repo})

      authorize_if(
        expr(
          (not is_nil(^actor(:acting_agent_id)) and acting_agent_id == ^actor(:acting_agent_id)) or
            (not is_nil(^actor(:beneficiary_profile_id)) and
               beneficiary_profile_id == ^actor(:beneficiary_profile_id)) or
            exists(
              assist_run,
              (not is_nil(^actor(:acting_agent_id)) and
                 (acting_agent_id == ^actor(:acting_agent_id) or
                    payer_profile_id == ^actor(:acting_agent_id))) or
                (not is_nil(^actor(:beneficiary_profile_id)) and
                   (beneficiary_profile_id == ^actor(:beneficiary_profile_id) or
                      payer_profile_id == ^actor(:beneficiary_profile_id)))
            )
        )
      )
    end

    # A paired agent may report only decisions belonging to itself or its
    # beneficiary (directly or through the originating assist run); the fix
    # page may report only the decision stored on that page.
    policy action(:report) do
      forbid_unless(actor_present())
      forbid_unless({RegentAgents.Checks.Paired, repo: Regents.Repo})

      authorize_if(
        expr(
          (not is_nil(^actor(:acting_agent_id)) and acting_agent_id == ^actor(:acting_agent_id)) or
            (not is_nil(^actor(:beneficiary_profile_id)) and
               beneficiary_profile_id == ^actor(:beneficiary_profile_id)) or
            exists(
              assist_run,
              (not is_nil(^actor(:acting_agent_id)) and
                 (acting_agent_id == ^actor(:acting_agent_id) or
                    payer_profile_id == ^actor(:acting_agent_id))) or
                (not is_nil(^actor(:beneficiary_profile_id)) and
                   (beneficiary_profile_id == ^actor(:beneficiary_profile_id) or
                      payer_profile_id == ^actor(:beneficiary_profile_id)))
            )
        )
      )
    end
  end

  code_interface do
    define(:record_decision, action: :record)
    define(:get_decision, action: :read, get_by: [:id], not_found_error?: false)
    define(:report_decision, action: :report, args: [:result])
  end
end
