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

  require Logger
  alias RegentChain.Review
  alias Regents.Autolaunch.AgentAction
  alias Regents.Autolaunch.AgentFinish.Refused
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.Rpc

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

      argument :signer, :string,
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      run fn input, %{actor: actor} -> __MODULE__.finish_steps(input.arguments, actor) end
    end
  end

  def finish_steps(%{auction_id: id} = args, actor) do
    AgentAction.with_signer(actor, args[:signer], fn _, signer ->
      with {:ok, a} <- AgentAction.listed_auction(id),
           {:ok, l} <- read(a),
           :ok <- open(l),
           do:
             {:ok,
              AgentAction.auction_answer(
                "finish",
                signer,
                a.id,
                a.auction_address,
                Map.put(l, :facts, %{migration_block: l.migration_block, clock: l.clock})
              )}
    end)
    |> AgentAction.refuse(&code/1, Refused, :finish_unavailable, "agent finish")
  end

  defp open(%{blocked: nil}), do: :ok
  defp open(%{blocked: :auction_finished}), do: {:error, :auction_finished}

  defp open(%{blocked: :finish_not_open, migration_block: at}),
    do: {:error, Refused.exception(reason: :finish_not_open, opens_at: at)}

  def read(auction) do
    with {:ok, pad} <- launchpad(auction),
         {:ok, blk} <- Rpc.latest_block(pad.opts),
         {:ok, clk} <- Launchpads.clock(pad, blk),
         {:ok, l} <- Launchpads.launch_of_auction(pad, auction.auction_address, blk) do
      call = Launchpads.migrate_call(pad, l)
      steps = [Review.step("finish", call.to, call.data)]

      {:ok,
       %{
         state: l.state,
         block: blk.number,
         migration_block: l.migration_block,
         clock: clk,
         chain: pad.chain,
         steps: steps,
         blocked: blocked(l, clk)
       }}
    else
      {:error, :launch_not_found} -> {:error, :launch_not_found}
      {:error, _} -> {:error, :chain_unavailable}
    end
  end

  defp launchpad(a) do
    with {:error, r} <- Launchpads.for_auction(a) do
      key = {__MODULE__, :undescribed, a.chain_id, a.kind, a.contracts_version, r}

      if not :persistent_term.get(key, false) do
        Logger.error(
          "auction finish: no launchpad is described for #{a.kind} #{a.contracts_version} auctions on chain #{a.chain_id}: #{inspect(r)}"
        )

        :persistent_term.put(key, true)
      end

      {:error, r}
    end
  end

  defp blocked(%{state: :running, migration_block: mb}, clk) when clk + 1 < mb,
    do: :finish_not_open

  defp blocked(%{state: :running}, _), do: nil
  defp blocked(%{state: fin}, _) when fin in [:graduated, :failed], do: :auction_finished

  policies do
    policy always() do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: __MODULE__}
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy always(), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end

  code_interface do
    define :prepare_finish,
      action: :prepare,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
