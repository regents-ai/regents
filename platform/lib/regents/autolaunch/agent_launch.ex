defmodule Regents.Autolaunch.AgentLaunch.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentLaunch do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query
  alias Ash.Error.Changes.InvalidChanges
  alias Regents.Autolaunch.AgentAction
  alias Regents.Autolaunch.AgentLaunch.Refused
  alias Regents.Autolaunch.{LaunchActions, LaunchDraft, LaunchOperation, PublicIdentity}
  alias Regents.Autolaunch.Robinhood.LaunchReview
  alias Regents.Autolaunch.Robinhood.StocksLaunchActions, as: RobinhoodLaunchActions
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions
  alias Regents.Autolaunch.Stocks.LaunchDraft, as: StocksDraft
  alias Regents.Autolaunch.Stocks.LaunchOperation, as: StocksLaunchOperation

  @codes %{
    authentication_required: :authentication_required,
    agent_not_paired: :agent_not_paired,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    launch_draft_not_found: :launch_draft_not_found,
    launch_metadata_incomplete: :launch_metadata_incomplete,
    agent_treasury_unconfirmed: :agent_treasury_unconfirmed,
    launch_treasury_invalid: :launch_treasury_invalid,
    launch_treasury_refused: :launch_treasury_refused,
    launches_paused: :launches_paused,
    strategy_not_bound: :strategy_not_bound,
    treasury_report_missing: :treasury_report_missing,
    treasury_not_verified: :treasury_report_missing,
    treasury_security_changed: :treasury_security_changed,
    treasury_source_reorged: :treasury_security_changed,
    treasury_safe_evidence_mismatch: :treasury_security_changed,
    treasury_evidence_invalid: :treasury_security_changed,
    treasury_evidence_hash_invalid: :treasury_security_changed,
    treasury_transfer_evidence_invalid: :treasury_security_changed,
    treasury_execution_evidence_invalid: :treasury_security_changed,
    treasury_execution_input_invalid: :treasury_security_changed,
    treasury_module_pagination_cycle: :treasury_security_changed,
    treasury_configuration_drift: :treasury_configuration_drift,
    stock_invalid: :stock_invalid,
    unsupported_stock: :stock_invalid,
    invalid_address: :stock_invalid,
    stock_not_admitted: :stock_not_admitted,
    stocks_unavailable: :stocks_unavailable,
    robinhood_unavailable: :robinhood_unavailable,
    chain_unavailable: :chain_unavailable,
    invalid_chain_response: :chain_unavailable,
    invalid_block_header: :chain_unavailable,
    transaction_missing: :chain_unavailable,
    wrong_chain: :chain_unavailable,
    launch_snapshot_incomplete: :chain_unavailable,
    treasury_observation_incomplete: :chain_unavailable,
    treasury_module_pagination_incomplete: :chain_unavailable,
    too_many_preparations: :too_many_preparations
  }

  @no_connections %{
    code: "no_connections",
    message:
      "Your person hasn't connected X, GitHub or ENS, so this Revstake auction may not appear in the gallery or list. They can connect one under Socials on the create page, or launch without them."
  }

  def enabled?, do: AgentAction.enabled?(:agent_launches)
  def code(reason) when is_map_key(@codes, reason), do: Map.fetch!(@codes, reason)

  def code(%Ash.Error.Forbidden{errors: [_ | _] = errors}),
    do:
      if(Enum.all?(errors, &AgentAction.unpaired?/1),
        do: :agent_not_paired,
        else: :launch_unavailable
      )

  def code(%Ash.Error.Invalid{errors: [%InvalidChanges{message: "active pairing required"}]}),
    do: :agent_not_paired

  def code(_), do: :launch_unavailable

  actions do
    action :prepare, :map do
      description "The launch step of the paired agent's person's saved draft, for a wallet of theirs."

      argument :draft, :uuid,
        allow_nil?: false,
        description:
          "The draft's id exactly as autolaunch_revstake_draft or autolaunch_memestock_draft gives it (id)."

      argument :signer, :string,
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      run fn input, %{actor: actor} -> __MODULE__.launch_steps(input.arguments, actor) end
    end
  end

  def launch_steps(%{draft: id} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn account, signer ->
      with {:ok, draft} <- own_draft(id, actor),
           {:ok, prepared} <- prepare(draft, signer, actor) do
        {:ok,
         %{
           kind: "launch",
           signer: signer,
           draft: %{
             id: draft.id,
             kind: if(match?(%LaunchDraft{}, draft), do: "revstake", else: "memestock")
           },
           chain: prepared.chain,
           block: prepared.facts["block_number"],
           steps: prepared.steps,
           facts: prepared.facts,
           warnings:
             if(match?(%LaunchDraft{}, draft) and not PublicIdentity.connected?(account.id),
               do: [@no_connections],
               else: []
             )
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :launch_unavailable, "agent launch")
  end

  defp own_draft(id, actor) do
    with {:ok, nil} <- agent_draft(LaunchDraft, :launch_draft_image, id, actor),
         {:ok, nil} <- agent_draft(StocksDraft, :stock_launch_draft_image, id, actor),
         do: {:error, :launch_draft_not_found}
  end

  defp agent_draft(resource, image, id, actor) do
    resource
    |> Ash.Query.for_read(:agent_read, %{}, actor: actor)
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.load(image)
    |> Ash.read_one()
  end

  defp prepare(%LaunchDraft{} = draft, signer, actor),
    do: prepare_op(LaunchActions, LaunchOperation, draft, signer, actor)

  defp prepare(%StocksDraft{chain: :base} = draft, signer, actor),
    do: prepare_op(StocksLaunchActions, StocksLaunchOperation, draft, signer, actor)

  defp prepare(%StocksDraft{chain: :robinhood} = draft, signer, actor) do
    with {:ok, review} <- RobinhoodLaunchActions.review(draft, signer),
         {:ok, _} <- keep(LaunchReview, :agent_record, RobinhoodLaunchActions.kept(review), actor),
         do: {:ok, review}
  end

  defp prepare_op(actions, op_mod, draft, signer, actor) do
    with {:ok, review} <- actions.review(draft, signer),
         {:ok, op} <-
           keep(
             op_mod,
             :agent_prepare,
             %{
               action_id: 32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower),
               launch_draft_id: draft.id,
               review: review,
               signer: signer,
               step: :launch
             },
             actor
           ),
         do: {:ok, actions.reviewed(op)}
  end

  defp keep(resource, action, input, actor),
    do: resource |> Ash.Changeset.for_create(action, input, actor: actor) |> Ash.create()

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always() do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
