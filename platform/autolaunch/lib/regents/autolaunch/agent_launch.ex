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

  alias Regents.Autolaunch.{AgentAction, LaunchActions, LaunchDraft, LaunchOperation}
  alias Regents.Autolaunch.PublicIdentity

  alias Regents.Autolaunch.AgentLaunch.Refused
  alias Regents.Autolaunch.Robinhood.LaunchReview
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions
  alias Regents.Autolaunch.Stocks.LaunchDraft, as: StocksDraft
  alias Regents.Autolaunch.Stocks.LaunchOperation, as: StocksLaunchOperation

  @passthrough ~w(
    agent_not_paired launch_draft_not_found launch_metadata_incomplete agent_treasury_unconfirmed
    launch_treasury_invalid launch_treasury_refused launches_paused strategy_not_bound
    treasury_report_missing treasury_configuration_drift stock_invalid stock_not_admitted
    stocks_unavailable robinhood_unavailable too_many_preparations
  )a
  @no_connections %{
    code: "no_connections",
    message:
      "Your person hasn't connected X, GitHub or ENS, so this Revstake auction may not appear in the gallery or list. They can connect one under Socials on the create page, or launch without them."
  }

  def enabled?, do: AgentAction.enabled?(:agent_launches)

  def code(%Ash.Error.Forbidden{errors: [_ | _] = errs}),
    do:
      if(Enum.all?(errs, &AgentAction.unpaired?/1),
        do: :agent_not_paired,
        else: :launch_unavailable
      )

  def code(%Ash.Error.Invalid{errors: [%InvalidChanges{message: "active pairing required"}]}),
    do: :agent_not_paired

  def code(reason),
    do:
      AgentAction.map_code(
        reason,
        @passthrough,
        %{unsupported_stock: :stock_invalid, invalid_address: :stock_invalid},
        :launch_unavailable,
        treasury?: true,
        chain:
          ~w(invalid_chain_response invalid_block_header transaction_missing wrong_chain launch_snapshot_incomplete)a
      )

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
           {:ok, p} <- prepare(draft, signer, actor) do
        rev? = match?(%LaunchDraft{}, draft)

        {:ok,
         %{
           kind: "launch",
           signer: signer,
           draft: %{id: draft.id, kind: if(rev?, do: "revstake", else: "memestock")},
           chain: p.chain,
           block: p.facts["block_number"],
           steps: p.steps,
           facts: p.facts,
           warnings:
             if(rev? and not PublicIdentity.connected?(account.id),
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

  defp agent_draft(res, img, id, actor),
    do:
      res
      |> Ash.Query.for_read(:agent_read, %{}, actor: actor)
      |> Ash.Query.filter(id == ^id)
      |> Ash.Query.load(img)
      |> Ash.read_one()

  defp prepare(%LaunchDraft{} = d, s, a), do: prepare_op(LaunchActions, LaunchOperation, d, s, a)

  defp prepare(%StocksDraft{chain: :base} = d, s, a),
    do: prepare_op(StocksLaunchActions, StocksLaunchOperation, d, s, a)

  defp prepare(%StocksDraft{chain: :robinhood} = d, s, a) do
    with {:ok, rev} <- StocksLaunchActions.review(d, s),
         {:ok, _} <- keep(LaunchReview, :agent_record, StocksLaunchActions.kept(rev), a),
         do: {:ok, rev}
  end

  defp prepare_op(actions, op_mod, draft, signer, actor) do
    with {:ok, rev} <- actions.review(draft, signer),
         {:ok, op} <-
           keep(
             op_mod,
             :agent_prepare,
             %{
               action_id: Regents.Autolaunch.Stocks.LaunchOperations.action_id(),
               launch_draft_id: draft.id,
               review: rev,
               signer: signer,
               step: :launch
             },
             actor
           ),
         do: {:ok, actions.reviewed(op)}
  end

  defp keep(res, act, input, actor),
    do: res |> Ash.Changeset.for_create(act, input, actor: actor) |> Ash.create()

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end

  code_interface do
    define :prepare_launch,
      action: :prepare,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
