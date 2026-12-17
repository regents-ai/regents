defmodule Regents.Autolaunch.AgentLaunch.Preparations do
  @kept 20
  @good_for_hours 24
  @moduledoc false
  use Ash.Resource.Change
  require Ash.Query
  alias Ash.Error.Invalid.Unavailable
  alias Regents.Account.Actors.System

  @read_at ["block_number", "block_hash"]
  @checked_at ["report_id", "source_block_number", "source_block_hash"]
  @impl true
  def change(changeset, opts, _context),
    do: Ash.Changeset.before_action(changeset, &same_or_new(&1, opts))

  defp same_or_new(changeset, opts) do
    case changeset |> preparations(opts) |> Ash.Query.lock(:for_update) |> Ash.read() do
      {:ok, [newest | _] = open} ->
        if same?(changeset, newest, opts),
          do: Ash.Changeset.set_result(changeset, {:ok, newest}),
          else: room(changeset, open, opts)

      {:ok, []} ->
        changeset

      {:error, error} ->
        Ash.Changeset.add_error(changeset, error)
    end
  end

  defp room(changeset, open, opts) do
    over = length(open) - (@kept - 1)
    since = DateTime.add(DateTime.utc_now(), -@good_for_hours, :hour)
    lapsed = open |> Enum.reverse() |> Enum.take_while(&DateTime.before?(&1.inserted_at, since))

    cond do
      over <= 0 ->
        changeset

      length(lapsed) < over ->
        Ash.Changeset.add_error(
          changeset,
          Unavailable.exception(resource: changeset.resource, reason: :too_many_preparations)
        )

      true ->
        trim(changeset, Enum.take(lapsed, over), opts)
    end
  end

  defp trim(changeset, lapsed, opts) do
    ids = Enum.map(lapsed, & &1.id)

    changeset
    |> preparations(opts)
    |> Ash.Query.filter(id in ^ids)
    |> Ash.bulk_destroy(:trim, %{}, actor: %System{}, strategy: :atomic, return_errors?: true)
    |> case do
      %Ash.BulkResult{status: :success} -> changeset
      %Ash.BulkResult{errors: errors} -> Ash.Changeset.add_error(changeset, errors)
    end
  end

  defp preparations(changeset, opts) do
    of = changeset |> attributes(opts[:of]) |> Map.to_list()

    changeset.resource
    |> Ash.Query.for_read(:agent_preparations, %{}, actor: %System{})
    |> Ash.Query.filter(^of)
  end

  defp same?(changeset, newest, opts),
    do:
      newest |> Map.take(opts[:same]) |> content() ==
        changeset |> attributes(opts[:same]) |> content()

  defp attributes(changeset, names),
    do: Map.new(names, &{&1, Ash.Changeset.get_attribute(changeset, &1)})

  defp content(attributes), do: Map.replace_lazy(attributes, :review, &unread/1)

  defp unread(%{"facts" => facts} = review) do
    facts = Map.drop(facts, @read_at)

    case facts do
      %{"treasury_security" => %{} = check} ->
        %{review | "facts" => %{facts | "treasury_security" => Map.drop(check, @checked_at)}}

      _no_check ->
        %{review | "facts" => facts}
    end
  end
end

defmodule Regents.Autolaunch.AgentLaunch.PersonsDraft do
  @moduledoc false
  use Ash.Resource.Validation
  require Ash.Query

  @impl true
  def validate(cs, opts, %{actor: actor}) do
    id = Ash.Changeset.get_attribute(cs, :launch_draft_id)

    opts[:draft]
    |> Ash.Query.for_read(:agent_read, %{}, actor: actor)
    |> Ash.Query.filter(id == ^id)
    |> Ash.exists()
    |> case do
      {:ok, true} -> :ok
      {:ok, false} -> {:error, field: :launch_draft_id, message: "is not the person's draft"}
      {:error, error} -> {:error, error}
    end
  end
end
