defmodule Regents.Techtree.Watchdog do
  @moduledoc """
  Watchdog on the site: a person keeps a list of their own sites and the
  addresses on them, proves they own each site, and sees each site's proof
  state. The paid testing part of Watchdog is not here; this is the safe first
  part, so the only request it ever makes about a customer's site is the
  ownership check (`Regents.Techtree.Watchdog.Ownership`).

  A person reads and changes only their own list, enforced by each resource's
  policies on `human_account_id`.
  """

  use Ash.Domain, otp_app: :regents

  resources do
    resource Regents.Techtree.Watchdog.Host do
      define :get_host, action: :read, get_by: [:id]
      define :lock_host_for_share, action: :for_share, get_by: [:id]
      define :list_my_hosts, action: :mine
      define :add_host, action: :add, args: [:origin]
      define :request_host_verification, action: :request_verification
      define :remove_host, action: :remove
    end

    resource Regents.Techtree.Watchdog.Route do
      define :get_route, action: :read, get_by: [:id]
      define :list_my_routes, action: :mine
      define :add_route, action: :add, args: [:host_id]
      define :pause_route, action: :pause
      define :resume_route, action: :resume
      define :remove_route, action: :remove
    end
  end

  @doc "Counts an account's Watchdog rows of `resource` under the given options."
  def count_for_account!(resource, account_id, opts \\ [])
      when resource in [Regents.Techtree.Watchdog.Host, Regents.Techtree.Watchdog.Route] and
             is_integer(account_id) do
    resource
    |> Ash.Query.for_read(:for_account, %{human_account_id: account_id}, opts)
    |> Ash.count!()
  end
end
