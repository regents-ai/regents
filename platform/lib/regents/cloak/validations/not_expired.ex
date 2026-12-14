defmodule Regents.Cloak.Validations.NotExpired do
  @moduledoc """
  Atomic Ash validation enforcing `expires_at > now()` inside the SQL `UPDATE`,
  eliminating any need for background expiry sweeps.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  alias Ash.Error.Changes.InvalidAttribute

  @impl true
  def init(opts) do
    message = Keyword.fetch!(opts, :message)
    allow_nil? = Keyword.get(opts, :allow_nil?, false)

    if is_binary(message) and is_boolean(allow_nil?) do
      {:ok, message: message, allow_nil?: allow_nil?}
    else
      {:error, "message must be a string and allow_nil? a boolean"}
    end
  end

  @impl true
  def validate(changeset, opts, _context) do
    expires_at = changeset.data.expires_at
    allow_nil? = opts[:allow_nil?]

    cond do
      is_nil(expires_at) and allow_nil? ->
        :ok

      not is_nil(expires_at) and DateTime.compare(expires_at, DateTime.utc_now()) == :gt ->
        :ok

      true ->
        {:error,
         InvalidAttribute.exception(
           field: :expires_at,
           value: expires_at,
           message: opts[:message]
         )}
    end
  end

  @impl true
  def atomic(_changeset, opts, _context) do
    message = opts[:message]

    condition =
      if opts[:allow_nil?] do
        expr(not is_nil(expires_at) and expires_at <= now())
      else
        expr(is_nil(expires_at) or expires_at <= now())
      end

    {:atomic, [:expires_at], condition,
     expr(
       error(^InvalidAttribute, %{
         field: :expires_at,
         value: expires_at,
         message: ^message
       })
     )}
  end
end
