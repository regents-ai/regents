defmodule Regents.Autolaunch.Options.Refused do
  @moduledoc false
  use Splode.Error,
    fields: [:status, :code, :message, :hint, :error_field, :retryable, :source_time],
    class: :unknown

  def message(%{message: msg}) when is_binary(msg) and msg != "", do: msg
  def message(%{code: code}) when is_binary(code), do: code
  def message(%{code: code}) when is_atom(code) and not is_nil(code), do: Atom.to_string(code)
  def message(_error), do: "options_refused"
end

defmodule Regents.Autolaunch.Options do
  @moduledoc false
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  alias Regents.Autolaunch.Options.{Config, Refused}

  @tool_opts [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]

  def extract_error({:error, error}), do: extract_error(error)

  def extract_error(%Refused{} = error) do
    %{
      status: error.status || 422,
      code: normalize_code(error.code),
      message: Refused.message(error),
      hint: error.hint,
      field: error.error_field,
      retryable: error.retryable == true,
      source_time: error.source_time
    }
  end

  def extract_error(%Ash.Error.Forbidden{}) do
    if Config.enabled?() do
      error_map(403, "restricted", "You are not allowed to access this options resource.")
    else
      error_map(403, "options_disabled", "Autolaunch options are currently disabled.")
    end
  end

  def extract_error(%{errors: [first | _rest]}), do: extract_error(first)

  def extract_error(%{field: field}) when is_atom(field) or is_binary(field) do
    error_map(422, "invalid_request", "One or more request parameters are invalid.",
      field: to_string(field)
    )
  end

  def extract_error(_error) do
    error_map(422, "invalid_request", "The options request could not be processed.")
  end

  tools do
    tool :autolaunch_options_markets,
         resource_ref(Regents.Autolaunch.Options.Market),
         :markets_answer do
      title("List Autolaunch options markets on Base")

      description(
        "Read-only R1 view of options series and offers on Base (chain 8453) across " <>
          "CoveredCallsV2 and Greek. Filters by token_address, side, expiry_s, venue, " <>
          "and include_retired with cursor pagination. Returns indicative and on-chain " <>
          "labels without firm quotes, calldata, or signing."
      )

      annotations(@tool_opts)
    end

    tool :autolaunch_options_preview,
         resource_ref(Regents.Autolaunch.Options.Market),
         :preview_answer do
      title("Preview an Autolaunch option on Base")

      description(
        "Read-only R1 preview for selling a covered call or cash-secured put on Base " <>
          "(chain 8453). Computes exact integer collateral, strike encoding, outcomes, " <>
          "fee basis comparison, and matched versus different-terms offers. Side-effect " <>
          "free; never returns calldata, signatures, or executable steps."
      )

      annotations(@tool_opts)
    end

    tool :autolaunch_options_positions,
         resource_ref(Regents.Autolaunch.Options.Market),
         :positions_answer do
      title("Read my Autolaunch options positions on Base")

      description(
        "Read-only R1 view of the signed-in account's options positions on Base " <>
          "(chain 8453) across CoveredCallsV2 and Greek, including retired-factory " <>
          "holdings, exercise stages, and deadline warnings. Never returns calldata " <>
          "or signs transactions."
      )

      annotations(@tool_opts)
    end
  end

  resources do
    register_resource(Regents.Autolaunch.Options.Market)
  end

  delegate_interface(Regents.Autolaunch.Options.Market, [
    {0..2,
     [
       :options_markets,
       :options_markets!,
       :options_positions,
       :options_positions!,
       :options_preview,
       :options_preview!
     ]},
    {1..3,
     [
       :can_options_markets,
       :can_options_markets?,
       :can_options_positions,
       :can_options_positions?,
       :can_options_preview,
       :can_options_preview?
     ]}
  ])

  defp normalize_code(code) when is_binary(code) and code != "", do: code
  defp normalize_code(code) when is_atom(code) and not is_nil(code), do: Atom.to_string(code)
  defp normalize_code(_code), do: "invalid_request"

  defp error_map(status, code, message, extra \\ []) do
    %{
      status: status,
      code: code,
      message: message,
      hint: Keyword.get(extra, :hint),
      field: Keyword.get(extra, :field),
      retryable: Keyword.get(extra, :retryable, false),
      source_time: Keyword.get(extra, :source_time)
    }
  end
end
