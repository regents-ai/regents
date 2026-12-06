defmodule RegentsWeb.Account.ProfileOwner do
  @moduledoc """
  Puts the profile's owner on a profile API request (`RegentIdentity.HTTP`): the
  person signed in on this site, or the person a paired agent acts for, decided
  by `RegentsWeb.Account.PersonOrAgent`. A signed-out request gets no owner, and
  the profile API refuses it with `authentication_required`.
  """

  @behaviour Plug

  import Plug.Conn, only: [get_session: 1]

  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Agent, Human}
  alias RegentsWeb.Account.PersonOrAgent

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    case PersonOrAgent.call(conn, []) do
      %{halted: true} = conn ->
        conn

      %{assigns: %{actor: %Human{} = human}} = conn ->
        claim = conn.assigns[:session_claim] || conn |> get_session() |> SessionAuthority.claim()

        conn
        |> owner(conn.assigns.current_human_account)
        |> RegentIdentity.HTTP.put_editor(&edit_as_human(claim, human, &1, &2, &3))

      %{assigns: %{actor: %Agent{} = agent}} = conn ->
        conn
        |> owner(agent)
        |> RegentIdentity.HTTP.put_editor(&edit_as_agent(agent, &1, &2, &3))

      %{assigns: %{actor: nil}} = conn ->
        conn
    end
  end

  defp edit_as_human(claim, %Human{human_account_id: account_id}, profile, params, opts) do
    case SessionAuthority.transact_exact(claim, fn
           %{id: ^account_id} -> RegentIdentity.edit_profile(profile, params, opts)
           _other_account -> {:error, Ash.Error.Forbidden.exception([])}
         end) do
      {:error, :stale_authority} -> {:error, Ash.Error.Forbidden.exception([])}
      result -> result
    end
  end

  defp edit_as_agent(agent, profile, params, opts) do
    Regents.Repo.transact(fn ->
      with :ok <- Agent.lock_pairing(agent),
           do: RegentIdentity.edit_profile(profile, params, opts)
    end)
  end

  defp owner(conn, account) do
    case identity(account) do
      %RegentIdentity.Owner{} = owner -> RegentIdentity.HTTP.put_owner(conn, owner)
      nil -> conn
    end
  end

  @doc "Resolves the shared profile owner only when both the person and Privy app are known."
  def identity(%{privy_user_id: privy_user_id})
      when is_binary(privy_user_id) and privy_user_id != "" do
    case Application.get_env(:regents, :privy, [])[:app_id] do
      app_id when is_binary(app_id) and app_id != "" ->
        %RegentIdentity.Owner{app_id: app_id, privy_user_id: privy_user_id}

      _ ->
        nil
    end
  end

  def identity(_account), do: nil
end
