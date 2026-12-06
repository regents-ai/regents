defmodule Regents.Autolaunch.Exposure do
  @moduledoc false
  use Ash.Domain, otp_app: :regents

  def reason(%{errors: [%{error: reason} | _]}) when is_atom(reason), do: reason
  def reason(reason) when is_atom(reason), do: reason
  def reason(_error), do: :chain_unavailable

  resources do
    resource Regents.Autolaunch.Exposure.Series do
      define :exposure_series_list, action: :list
      define :exposure_series, action: :series, args: [:series]
      define :exposure_holdings, action: :holdings, args: [:series]
      define :prepare_exposure, action: :prepare, args: [:series, :kind]
    end
  end
end
