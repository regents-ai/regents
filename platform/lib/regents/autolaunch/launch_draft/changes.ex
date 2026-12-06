defmodule Regents.Autolaunch.LaunchDraft.Changes.AgentFields do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(cs, opts, _ctx) do
    changed =
      opts
      |> Keyword.get(:fields, [])
      |> Enum.filter(&Ash.Changeset.changing_attribute?(cs, &1))
      |> Enum.map(&field/1)
      |> Enum.concat(Keyword.get(opts, :set, []))

    marked = Ash.Changeset.get_attribute(cs, :agent_set_fields) || []

    fields =
      if Keyword.fetch!(opts, :mark), do: Enum.uniq(marked ++ changed), else: marked -- changed

    Ash.Changeset.force_change_attribute(cs, :agent_set_fields, fields)
  end

  defp field(:launch_draft_image_id), do: :image
  defp field(:stock_launch_draft_image_id), do: :image
  defp field(field), do: field
end

defmodule Regents.Autolaunch.LaunchDraft.Changes.AssignOwner do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Account.Actors.Human

  @impl true
  def change(cs, _opts, %{actor: %Human{human_account_id: id}}) when is_integer(id),
    do: Ash.Changeset.change_attribute(cs, :human_account_id, id)

  def change(cs, _opts, _ctx), do: cs
end

defmodule Regents.Autolaunch.LaunchDraft.Changes.AttachOwnedImage do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.LaunchDraftImageStorage

  @impl true
  def change(cs, opts, %{actor: %Human{human_account_id: owner_id} = actor}) do
    {img_field, draft_field, fetch} = lane(Keyword.get(opts, :lane, :revstake))
    img_id = Ash.Changeset.get_argument(cs, img_field)
    draft_id = cs.data.id

    with {:ok, %{id: ^img_id, human_account_id: ^owner_id} = img} <-
           fetch.(draft_id, img_id, actor: actor),
         url = LaunchDraftImageStorage.public_url(img),
         true <-
           Map.get(img, draft_field) == draft_id and String.valid?(url) and byte_size(url) <= 256 do
      cs
      |> Ash.Changeset.change_attribute(img_field, img.id)
      |> Ash.Changeset.change_attribute(:image, url)
    else
      _ -> Ash.Changeset.add_error(cs, field: img_field, message: "image is unavailable")
    end
  end

  def change(cs, opts, _ctx) do
    {img_field, _, _} = lane(Keyword.get(opts, :lane, :revstake))
    Ash.Changeset.add_error(cs, field: img_field, message: "image is unavailable")
  end

  defp lane(:revstake),
    do:
      {:launch_draft_image_id, :launch_draft_id,
       &Regents.Autolaunch.get_my_launch_draft_image_by_id/3}

  defp lane(:stocks),
    do:
      {:stock_launch_draft_image_id, :stock_launch_draft_id,
       &Regents.Autolaunch.get_my_stock_launch_draft_image_by_id/3}
end

defmodule Regents.Autolaunch.LaunchDraftImage.Changes.PrepareImmutableImage do
  @moduledoc false
  use Ash.Resource.Change
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.ImageColor
  alias Regents.Autolaunch.LaunchDraft.ImageValidator

  @impl true
  def change(cs, opts, %{actor: %Human{} = actor}) do
    {draft_field, fetch} = lane(Keyword.get(opts, :lane, :revstake))
    bytes = Ash.Changeset.get_attribute(cs, :bytes)
    ctype = Ash.Changeset.get_attribute(cs, :content_type)
    fname = Ash.Changeset.get_attribute(cs, :original_filename)
    draft_id = Ash.Changeset.get_attribute(cs, draft_field)

    with {:ok, %{id: ^draft_id}} <- fetch.(draft_id, actor: actor) |> tag(:draft_unavailable),
         :ok <- validate_filename(fname),
         {:ok, _} <- ImageValidator.validate(bytes, ctype),
         {:ok, color} <- ImageColor.dominant(bytes) do
      digest = :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

      cs
      |> Ash.Changeset.change_attribute(:byte_size, byte_size(bytes))
      |> Ash.Changeset.change_attribute(:digest, digest)
      |> Ash.Changeset.change_attribute(:color, color)
    else
      {:error, :draft_unavailable} ->
        Ash.Changeset.add_error(cs, field: draft_field, message: "draft is unavailable")

      {:error, :invalid_filename} ->
        Ash.Changeset.add_error(cs,
          field: :original_filename,
          message: "must be valid text between 1 and 255 bytes"
        )

      {:error, reason} ->
        Ash.Changeset.add_error(cs, field: :bytes, message: Atom.to_string(reason))
    end
  end

  def change(cs, opts, _ctx) do
    {draft_field, _} = lane(Keyword.get(opts, :lane, :revstake))
    Ash.Changeset.add_error(cs, field: draft_field, message: "draft is unavailable")
  end

  defp tag({:ok, v}, _), do: {:ok, v}
  defp tag(_, reason), do: {:error, reason}

  defp lane(:revstake), do: {:launch_draft_id, &Regents.Autolaunch.get_my_launch_draft/2}

  defp lane(:stocks),
    do: {:stock_launch_draft_id, &Regents.Autolaunch.get_my_stocks_launch_draft_by_id/2}

  defp validate_filename(v) when is_binary(v) and v != "" and byte_size(v) <= 255 do
    if String.valid?(v), do: :ok, else: {:error, :invalid_filename}
  end

  defp validate_filename(_), do: {:error, :invalid_filename}
end

defmodule Regents.Autolaunch.LaunchDraft.Changes.UpcaseTicker do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(cs, _opts, _ctx) do
    case Ash.Changeset.get_attribute(cs, :symbol) do
      sym when is_binary(sym) ->
        if Ash.Changeset.changing_attribute?(cs, :symbol),
          do: Ash.Changeset.force_change_attribute(cs, :symbol, String.upcase(sym)),
          else: cs

      _ ->
        cs
    end
  end
end

defmodule Regents.Autolaunch.LaunchDraft.Validations.PartialFields do
  @moduledoc false
  use Ash.Resource.Validation
  alias Ash.Error.Changes.InvalidAttribute
  alias Regents.Autolaunch.Ticker

  @text_limits %{
    name: 64,
    symbol: 16,
    description: 512,
    website: 256,
    telegram: 256,
    discord: 256,
    other_link_1: 256,
    other_link_2: 256,
    other_link_3: 256
  }
  @extra_limits %{
    revstake: %{image: 256, treasury: 42, eoa_acknowledgement: 512},
    stocks: %{stock_address: 42}
  }
  @text_fields Map.keys(@text_limits)

  @impl true
  def validate(cs, opts, _ctx) do
    limits =
      Map.merge(@text_limits, Map.fetch!(@extra_limits, Keyword.get(opts, :lane, :revstake)))

    errors =
      Enum.flat_map(limits, fn {f, limit} ->
        if Ash.Changeset.changing_attribute?(cs, f),
          do: validate_value(f, Ash.Changeset.get_attribute(cs, f), limit),
          else: []
      end)

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp validate_value(_, nil, _), do: []

  defp validate_value(f, v, limit) when is_binary(v) do
    cond do
      not String.valid?(v) -> [err(f, "This text could not be read. Type it again.")]
      f == :symbol and not Ticker.partial?(v) -> [err(f, Ticker.hint())]
      hidden?(f, v) -> [err(f, "Remove the hidden characters from this.")]
      byte_size(v) > limit -> [err(f, too_long(f, limit))]
      true -> []
    end
  end

  defp validate_value(f, _, _), do: [err(f, "This text could not be read. Type it again.")]

  defp hidden?(:description, v),
    do:
      v =~ ~r/[\x{0}-\x{8}\x{B}\x{C}\x{E}-\x{1F}\x{7F}-\x{9F}\x{202A}-\x{202E}\x{2066}-\x{2069}]/u

  defp hidden?(f, v) when f in @text_fields,
    do: v =~ ~r/[\x{0}-\x{1F}\x{7F}-\x{9F}\x{202A}-\x{202E}\x{2066}-\x{2069}]/u

  defp hidden?(_, _), do: false

  defp too_long(f, l) when f in @text_fields,
    do: "Use #{l} characters or fewer. An emoji counts as several."

  defp too_long(_, l), do: "Use #{l} characters or fewer."
  defp err(f, msg), do: InvalidAttribute.exception(field: f, message: msg)
end
