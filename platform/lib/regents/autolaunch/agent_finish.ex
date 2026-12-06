defmodule Regents.Autolaunch.AgentFinish.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason, :opens_at], class: :unknown

  def message(%{reason: :finish_not_open, opens_at: at}),
    do: "finish_not_open: finishing opens at block #{at}"

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.AgentFinish do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{AgentAction, FinishActions}
  alias Regents.Autolaunch.AgentFinish.Refused

  def enabled?, do: AgentAction.enabled?(:agent_finish)

  def code(r),
    do:
      AgentAction.map_code(
        r,
        [:auction_finished],
        %{auction_not_listed: :auction_not_found},
        :finish_unavailable
      )

  actions do
    action :prepare, :map do
      description "The finish step of an ended auction the site lists, for a wallet of the paired agent's person."

      argument :auction_id, :uuid,
        allow_nil?: false,
        description: "The auction's id exactly as autolaunch_auctions lists it."

      argument :signer, :string, description: AgentAction.signer_desc()
      run fn input, %{actor: actor} -> __MODULE__.finish_steps(input.arguments, actor) end
    end
  end

  def finish_steps(%{auction_id: id} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      with {:ok, a} <- AgentAction.listed_auction(id),
           {:ok, l} <- FinishActions.read(a),
           :ok <- open(l) do
        {:ok,
         %{
           kind: "finish",
           signer: signer,
           auction: %{id: a.id, address: a.auction_address},
           chain: l.chain,
           block: l.block,
           steps: l.steps,
           facts: %{migration_block: l.migration_block, clock: l.clock}
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :finish_unavailable, "agent finish")
  end

  defp open(%{blocked: nil}), do: :ok
  defp open(%{blocked: :auction_finished}), do: {:error, :auction_finished}

  defp open(%{blocked: :finish_not_open, migration_block: at}),
    do: {:error, Refused.exception(reason: :finish_not_open, opens_at: at)}

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end
end
