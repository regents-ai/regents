defmodule Regents.Blog.Checks.Admin do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts), do: "actor's verified account is one of the site's admins"

  @impl true
  def match?(
        %{__struct__: Regents.Account.Actors.Human, human_account_id: id} = actor,
        _context,
        _opts
      ) do
    adapters = Application.fetch_env!(:regents, :policy_adapters)

    case adapters.accounts.get_human_account(id, actor: actor) do
      {:ok, account} -> adapters.blog.admin?(account)
      _ -> false
    end
  end

  def match?(_actor, _context, _opts), do: false
end
