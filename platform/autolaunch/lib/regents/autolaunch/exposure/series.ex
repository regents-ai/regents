defmodule Regents.Autolaunch.Exposure.Series do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.Exposure,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Exposure.{Chain, Deployment, Steps}

  @uint256_max 2 ** 256 - 1
  @kinds [:buy, :sell, :mint, :redeem, :update, :end]

  actions do
    action :list, {:array, :map} do
      run fn _input, _context -> __MODULE__.refused(__MODULE__.list()) end
    end

    action :series, :map do
      argument :series, :string, allow_nil?: false

      run fn input, _context ->
        input.arguments.series |> __MODULE__.read() |> __MODULE__.refused()
      end
    end

    action :holdings, :map do
      argument :series, :string, allow_nil?: false
      argument :wallet, :string

      run fn input, %{actor: actor} ->
        with {:ok, wallet} <- Signer.wallet(actor, input.arguments[:wallet]) do
          __MODULE__.holdings(input.arguments.series, wallet)
        end
        |> __MODULE__.refused()
      end
    end

    action :prepare, :map do
      argument :series, :string, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds]
      argument :signer, :string
      argument :leg, :atom, constraints: [one_of: [:overnight, :session]]
      argument :amount, :integer, constraints: [min: 1, max: @uint256_max]
      argument :overnight, :integer, constraints: [min: 0, max: @uint256_max]
      argument :session, :integer, constraints: [min: 0, max: @uint256_max]

      run fn input, %{actor: actor} ->
        with {:ok, signer} <- Signer.step_wallet(actor, input.arguments[:signer]),
             {:ok, prepared} <- input.arguments |> Map.drop([:signer]) |> Steps.prepare(signer) do
          {:ok, Map.put(prepared, :signer, signer)}
        end
        |> __MODULE__.refused()
      end
    end
  end

  def list do
    with {:ok, config} <- Deployment.current(),
         {:ok, block, opts} <- Chain.latest(config.lab),
         do: read_each(Enum.reverse(config.series), config, block, opts, [])
  end

  defp read_each([], _config, _block, _opts, kept), do: {:ok, Enum.reverse(kept)}

  defp read_each([address | rest], config, block, opts, kept) do
    with {:ok, series} <- Chain.series(address, config, block, opts),
         do: read_each(rest, config, block, opts, [read_at(series) | kept])
  end

  def read(address) do
    with {:ok, config} <- Deployment.current(),
         {:ok, address} <- Deployment.series(address),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, series} <- Chain.series(address, config, block, opts),
         do: {:ok, read_at(series)}
  end

  def holdings(address, wallet) do
    with {:ok, config} <- Deployment.current(),
         {:ok, address} <- Deployment.series(address),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, series} <- Chain.series(address, config, block, opts),
         {:ok, holdings} <- Chain.holdings(series, wallet, block, opts),
         {:ok, usdc} <- Chain.token_balance(config.usdc, wallet, block, opts) do
      {:ok, holdings |> Map.merge(%{usdc: usdc, series: read_at(series)}) |> read_at()}
    end
  end

  defp read_at(series), do: Map.put(series, :read_at, DateTime.utc_now())

  def refused({:error, reason}) when is_atom(reason),
    do: {:error, Ash.Error.Unknown.UnknownError.exception(error: reason)}

  def refused(result), do: result

  policies do
    policy action([:list, :series]) do
      authorize_if always()
    end

    policy action([:holdings, :prepare]) do
      authorize_if actor_present()
    end
  end

  code_interface do
    define :exposure_series_list,
      action: :list,
      functions: [:subject, :can, :can?, :action, :action!]

    define :exposure_series,
      action: :series,
      args: [:series],
      functions: [:subject, :can, :can?, :action, :action!]

    define :exposure_holdings,
      action: :holdings,
      args: [:series],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_exposure,
      action: :prepare,
      args: [:series, :kind],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
