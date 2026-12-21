defmodule Regents.Techtree.Factory.Order.SelfServeAutoRelease do
  @moduledoc """
  Default-closed Ash policy check authorizing `:release_pilot` for the system
  actor ONLY when ALL four safety locks hold:

  1. Actor is `%Regents.Account.Actors.System{role: :system}`.
  2. `order.offer` is explicitly allowlisted in `SelfServe.auto_release_offers()`
     (`TECHTREE_AUTO_RELEASE_OFFERS`, which defaults to `""` / closed).
  3. The order is NOT under an open Stripe dispute (`is_nil(order.disputed_at)`).
  4. The order is currently in `:review` with a non-empty `staged_sha256`.
  """

  use Ash.Policy.SimpleCheck

  @skills_offer "skills-pilot-x402-v1"
  @self_serve_offers [
    "skills-pilot-x402-v1",
    "environments-uplift-v1",
    "personal-agent-bench-v1",
    "trace-autofa-v1",
    "codebase-rl-v1"
  ]

  @impl true
  def describe(_opts),
    do: "the system actor auto-releasing an allowlisted, undisputed self-serve order"

  @impl true
  def match?(
        %{__struct__: Regents.Account.Actors.System, role: :system},
        %{
          changeset: %{
            data: %{
              __struct__: Regents.Techtree.Factory.Order,
              offer: offer,
              state: :review,
              disputed_at: nil,
              staged_sha256: sha
            }
          }
        },
        _opts
      )
      when offer in @self_serve_offers and is_binary(sha) and byte_size(sha) == 64 do
    offer in allowlisted_offers()
  end

  def match?(_actor, _context, _opts), do: false

  # Pure stdlib env check (no cross-module calls) so Order -> SelfServeAutoRelease
  # stays a zero-dep leaf policy check with zero compile-connected xref edges.
  defp allowlisted_offers do
    case Application.fetch_env(:regents, :techtree_auto_release_offers) do
      {:ok, list} when is_list(list) ->
        Enum.filter(list, &(&1 in @self_serve_offers))

      {:ok, raw} when is_binary(raw) ->
        raw
        |> String.split(",", trim: true)
        |> Enum.map(&String.trim/1)
        |> Enum.filter(&(&1 in @self_serve_offers))

      _unset ->
        if Application.get_env(:regents, :techtree_skills_x402_auto_release, false) == true,
          do: [@skills_offer],
          else: []
    end
  end
end
