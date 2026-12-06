defmodule Regents.Autolaunch.AgentFinish.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason, :opens_at], class: :unknown

  def message(%{reason: :finish_not_open, opens_at: opens_at}),
    do: "finish_not_open: finishing opens at block #{opens_at}"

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

  @codes %{
    authentication_required: :authentication_required,
    wallet_required: :wallet_required,
    wrong_signer: :wrong_signer,
    auction_not_listed: :auction_not_found,
    auction_finished: :auction_finished,
    chain_unavailable: :chain_unavailable,
    launch_not_found: :finish_unavailable
  }

  def enabled?, do: AgentAction.enabled?(:agent_finish)
  def code(reason), do: Map.get(@codes, reason, :finish_unavailable)

  actions do
    action :prepare, :map do
      description "The finish step of an ended auction the site lists, for a wallet of the paired agent's person."

      argument :auction_id, :uuid,
        allow_nil?: false,
        description: "The auction's id exactly as autolaunch_auctions lists it."

      argument :signer, :string,
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      run fn input, %{actor: actor} -> __MODULE__.finish_steps(input.arguments, actor) end
    end
  end

  def finish_steps(%{auction_id: id} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _account, signer ->
      with {:ok, auction} <- AgentAction.listed_auction(id),
           {:ok, launch} <- FinishActions.read(auction),
           :ok <- open(launch) do
        {:ok,
         %{
           kind: "finish",
           signer: signer,
           auction: %{id: auction.id, address: auction.auction_address},
           chain: launch.chain,
           block: launch.block,
           steps: launch.steps,
           facts: %{migration_block: launch.migration_block, clock: launch.clock}
         }}
      end
    end)
    |> AgentAction.refuse(&code/1, Refused, :finish_unavailable, "agent finish")
  end

  defp open(%{blocked: nil}), do: :ok
  defp open(%{blocked: :auction_finished}), do: {:error, :auction_finished}

  defp open(%{blocked: :finish_not_open, migration_block: opens_at}),
    do: {:error, Refused.exception(reason: :finish_not_open, opens_at: opens_at)}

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
