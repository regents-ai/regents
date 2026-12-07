defmodule Regents.Cloak.GuideOptions do
  @moduledoc """
  Embedded Ash resource modeling interactive user choices inside Cloak guides.

  Every toggle in `/cloak/guides/:slug` validates through `:configure`, keeping
  the rendered steps, terminal commands, URL query params, and "Copy for Agent"
  Markdown output synchronized from one typed Ash struct.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    authorizers: [Ash.Policy.Authorizer]

  resource do
    require_primary_key? false
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  @install_methods [:homebrew, :dmg]
  @tor_modes [:anon_only, :wallet_only]
  @wallet_sources [:create_new, :import_seed, :viewing_key, :hardware_usb]
  @networks [:base, :ethereum, :sepolia]
  @assets [:usdc, :eth, :usdt]

  attributes do
    attribute :install_method, :atom do
      allow_nil? false
      default :homebrew
      public? true
      constraints one_of: @install_methods
    end

    attribute :tor_mode, :atom do
      allow_nil? false
      default :anon_only
      public? true
      constraints one_of: @tor_modes
    end

    attribute :multi_rpc_quorum, :boolean do
      allow_nil? false
      default false
      public? true
    end

    attribute :wallet_source, :atom do
      allow_nil? false
      default :create_new
      public? true
      constraints one_of: @wallet_sources
    end

    attribute :network, :atom do
      allow_nil? false
      default :base
      public? true
      constraints one_of: @networks
    end

    attribute :asset, :atom do
      allow_nil? false
      default :usdc
      public? true
      constraints one_of: @assets
    end

    attribute :prewarm_circuits, :boolean do
      allow_nil? false
      default true
      public? true
    end

    attribute :show_math, :boolean do
      allow_nil? false
      default true
      public? true
    end
  end

  actions do
    create :configure do
      primary? true

      accept [
        :install_method,
        :tor_mode,
        :multi_rpc_quorum,
        :wallet_source,
        :network,
        :asset,
        :prewarm_circuits,
        :show_math
      ]

      change Regents.Cloak.Changes.NormalizeGuideAsset
    end
  end

  calculations do
    calculate :can_transact?, :boolean, expr(wallet_source != :viewing_key)

    calculate :privacy_posture,
              :atom,
              expr(
                cond do
                  wallet_source == :viewing_key ->
                    :read_only

                  network == :sepolia ->
                    :testnet

                  tor_mode == :anon_only and wallet_source in [:create_new, :hardware_usb] ->
                    :strongest

                  true ->
                    :balanced
                end
              )
  end

  code_interface do
    define :configure_guide_options, action: :configure
  end

  @doc "Assets supported by Privacy Pools v2 on the given network."
  def supported_assets(:base), do: [:usdc, :eth]
  def supported_assets(:ethereum), do: [:usdc, :eth, :usdt]
  def supported_assets(:sepolia), do: [:usdc, :eth, :usdt]

  @doc "Normalizes incoming query string parameters into safe atom/boolean keys for `:configure`."
  def params_from_query(params) when is_map(params) do
    %{}
    |> maybe_put_enum(:install_method, params["install"], @install_methods)
    |> maybe_put_enum(:tor_mode, params["tor"], @tor_modes)
    |> maybe_put_bool(:multi_rpc_quorum, params["quorum"])
    |> maybe_put_enum(:wallet_source, params["wallet"], @wallet_sources)
    |> maybe_put_enum(:network, params["network"], @networks)
    |> maybe_put_enum(:asset, params["asset"], @assets)
    |> maybe_put_bool(:prewarm_circuits, params["prewarm"])
    |> maybe_put_bool(:show_math, params["math"])
  end

  def params_from_query(_), do: %{}

  @defaults %{
    install_method: :homebrew,
    tor_mode: :anon_only,
    multi_rpc_quorum: false,
    wallet_source: :create_new,
    network: :base,
    asset: :usdc,
    prewarm_circuits: true,
    show_math: true
  }

  @doc "Serializes non-default selections to clean, shareable URL query parameters."
  def to_query_params(opts) when is_map(opts) do
    [
      {"install", opts.install_method, @defaults.install_method},
      {"tor", opts.tor_mode, @defaults.tor_mode},
      {"quorum", opts.multi_rpc_quorum, @defaults.multi_rpc_quorum},
      {"wallet", opts.wallet_source, @defaults.wallet_source},
      {"network", opts.network, @defaults.network},
      {"asset", opts.asset, @defaults.asset},
      {"prewarm", opts.prewarm_circuits, @defaults.prewarm_circuits},
      {"math", opts.show_math, @defaults.show_math}
    ]
    |> Enum.reject(fn {_k, val, def_val} -> val == def_val end)
    |> Map.new(fn {k, val, _def} -> {k, to_string(val)} end)
  end

  @doc "Derives the privacy posture badge atom directly from an options struct."
  def posture(%{wallet_source: :viewing_key}), do: :read_only
  def posture(%{network: :sepolia}), do: :testnet

  def posture(%{tor_mode: :anon_only, wallet_source: source})
      when source in [:create_new, :hardware_usb],
      do: :strongest

  def posture(_opts), do: :balanced

  defp maybe_put_enum(acc, key, raw, allowed) when is_binary(raw) do
    case Enum.find(allowed, &(Atom.to_string(&1) == raw)) do
      nil -> acc
      atom -> Map.put(acc, key, atom)
    end
  end

  defp maybe_put_enum(acc, _key, _raw, _allowed), do: acc

  defp maybe_put_bool(acc, key, "true"), do: Map.put(acc, key, true)
  defp maybe_put_bool(acc, key, "1"), do: Map.put(acc, key, true)
  defp maybe_put_bool(acc, key, "false"), do: Map.put(acc, key, false)
  defp maybe_put_bool(acc, key, "0"), do: Map.put(acc, key, false)
  defp maybe_put_bool(acc, _key, _raw), do: acc
end
