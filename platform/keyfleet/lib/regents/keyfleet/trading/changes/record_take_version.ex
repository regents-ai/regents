defmodule Regents.Keyfleet.Trading.Changes.RecordTakeVersion do
  @moduledoc """
  Appends an immutable SHA-256-hashed `Regents.Keyfleet.Trading.TakeVersion`
  snapshot whenever a Take is opened, revised, or falsified, inside the same
  Ash transaction.
  """
  use Ash.Resource.Change

  alias Regents.Account.Actors.{Agent, System}
  alias Regents.Keyfleet.Keys
  alias Regents.Keyfleet.Trading.{PaperMath, TakeVersion}

  @impl true
  def change(changeset, opts, context) do
    default_summary = Keyword.get(opts, :default_summary, "Initial Take")
    actor = Map.get(context, :actor)

    Ash.Changeset.after_action(changeset, fn cs, take ->
      summary =
        Ash.Changeset.get_argument(cs, :diff_summary) ||
          Ash.Changeset.get_attribute(cs, :falsified_reason) ||
          default_summary

      evidence_ref = take.notebook_commit_ref || take.evidence_url

      sha =
        PaperMath.content_sha256(%{
          fleet_id: take.fleet_id,
          title: take.title,
          thesis: take.thesis,
          symbol: take.symbol,
          direction: take.direction,
          horizon: take.horizon,
          evidence_ref: evidence_ref,
          version_number: take.version
        })

      {author_key, acting_agent_wallet} = resolve_actor_stamp(actor, take)

      TakeVersion
      |> Ash.Changeset.for_create(
        :record,
        %{
          take_id: take.id,
          fleet_id: take.fleet_id,
          version_number: take.version,
          title_snapshot: take.title,
          thesis_snapshot: take.thesis,
          direction: take.direction,
          evidence_ref: evidence_ref,
          diff_summary: summary,
          content_sha256: sha,
          author_key: author_key,
          acting_agent_wallet: acting_agent_wallet
        },
        actor: %System{}
      )
      |> Ash.create()
      |> case do
        {:ok, _version} -> {:ok, take}
        {:error, error} -> {:error, error}
      end
    end)
  end

  defp resolve_actor_stamp(actor, take) do
    case Keys.identity(actor, take.fleet_id) do
      %{token_id: token_id} ->
        agent_wallet =
          case actor do
            %Agent{wallet_address: wallet} -> wallet
            _ -> nil
          end

        {token_id, agent_wallet}

      nil ->
        {take.token_id, take.acting_agent_wallet}
    end
  end
end
