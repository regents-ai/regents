defmodule Regents.Cloak.Validations.DeviceNotRevoked do
  @moduledoc """
  Atomic Ash validation ensuring a `LinkedDevice` has not been revoked before
  activating a session or recording presence.
  """

  use Ash.Resource.Validation

  import Ash.Expr

  alias Ash.Error.Changes.InvalidAttribute

  @impl true
  def init(opts), do: {:ok, opts}

  @impl true
  def validate(changeset, _opts, _context) do
    if is_nil(changeset.data.revoked_at) do
      :ok
    else
      {:error,
       InvalidAttribute.exception(
         field: :revoked_at,
         value: changeset.data.revoked_at,
         message: "device_revoked"
       )}
    end
  end

  @impl true
  def atomic(_changeset, _opts, _context) do
    {:atomic, [:revoked_at], expr(not is_nil(revoked_at)),
     expr(
       error(^InvalidAttribute, %{
         field: :revoked_at,
         value: revoked_at,
         message: "device_revoked"
       })
     )}
  end
end
