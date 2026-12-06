defmodule Regents.Autolaunch.Exposure do
  @moduledoc false
  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  def reason(%{errors: [%{error: reason} | _]}) when is_atom(reason), do: reason
  def reason(reason) when is_atom(reason), do: reason
  def reason(_error), do: :chain_unavailable

  resources do
    register_resource(Regents.Autolaunch.Exposure.Series)
  end

  delegate_interface(Regents.Autolaunch.Exposure.Series, [
    {0..2, [:exposure_series_list, :exposure_series_list!]},
    {1..3,
     [
       :can_exposure_series_list,
       :can_exposure_series_list?,
       :exposure_holdings,
       :exposure_holdings!,
       :exposure_series,
       :exposure_series!
     ]},
    {2..4,
     [
       :can_exposure_holdings,
       :can_exposure_holdings?,
       :can_exposure_series,
       :can_exposure_series?,
       :prepare_exposure,
       :prepare_exposure!
     ]},
    {3..5, [:can_prepare_exposure, :can_prepare_exposure?]}
  ])
end
