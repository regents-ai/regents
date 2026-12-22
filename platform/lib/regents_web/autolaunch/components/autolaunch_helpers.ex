defmodule RegentsWeb.Autolaunch.Components.AutolaunchHelpers do
  @moduledoc false
  use RegentsWeb, :html
  alias RegentChain.Address
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{Lab, TreasurySecurity}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Assets
  alias RegentsWeb.Stake.TokenLinks, as: SharedTokenLinks

  @step_tones %{
    "Ready" => "info",
    "Sent" => "info",
    "Confirmed" => "success",
    "Reverted" => "error",
    "Unresolved" => "warning"
  }

  def creator_connections_for(records) when is_list(records) do
    case Regents.Autolaunch.HomeMarket.creators(records) do
      {:ok, creators} -> creators
      {:error, _} -> %{}
    end
  end

  attr :report, :any, default: nil
  attr :surface, :string, required: true

  def treasury_security(assigns) do
    v = TreasurySecurity.public_view(assigns.report)

    rows =
      v &&
        [
          {"Immutable recipient", v.address},
          {"Type", display_action(v.classification)},
          {"Verification",
           if(v.verification_state == "verified",
             do: "Verified at Base block #{grouped_int(v.source_block_number)}",
             else: "Not verified"
           )}
        ]

    assigns = assign(assigns, view: v, rows: rows)

    ~H"""
    <aside id={"treasury-security-#{@surface}"} class="treasury-security" role="status">
      <h3>Treasury security</h3>
      <p :if={is_nil(@view)} class="treasury-security--warning">
        No current treasury report is available. Custody is unverified.
      </p>
      <dl :if={@rows}>
        <div :for={{dt, dd} <- @rows}>
          <dt>{dt}</dt><dd>{dd}</dd>
        </div>
      </dl>
    </aside>
    """
  end

  attr :id, :string, required: true
  attr :summary, :string, required: true
  attr :amount, :string, default: nil
  attr :unit, :string, default: nil

  def exact_price(assigns) do
    ~H"""
    <Regent.Primitives.disclosure
      :if={present?(@amount)}
      id={@id}
      summary={@summary}
      phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
    >
      <p class="autolaunch-exact-value">{@amount}{if present?(@unit), do: " #{@unit}"}</p>
    </Regent.Primitives.disclosure>
    """
  end

  def present?(v), do: is_binary(v) and String.trim(v) != ""
  def same_name?(name, ticker), do: String.downcase(name) == String.downcase(ticker || "")

  def monogram(value) when is_binary(value) do
    case value |> String.trim() |> String.first() do
      nil -> "?"
      ch -> String.upcase(ch)
    end
  end

  def monogram(_), do: "?"

  def pluralize(1, singular, _plural), do: singular
  def pluralize("1", singular, _plural), do: singular
  def pluralize(_count, _singular, plural), do: plural

  def middle_truncate_name(name, max_len \\ 36)

  def middle_truncate_name(name, max_len) when is_binary(name) and is_integer(max_len) do
    trimmed = String.trim(name)

    if String.length(trimmed) <= max_len do
      trimmed
    else
      suffix =
        cond do
          String.ends_with?(trimmed, ".base.eth") -> ".base.eth"
          String.ends_with?(trimmed, ".eth") -> ".eth"
          true -> ""
        end

      if suffix != "" and String.length(suffix) + 12 < max_len do
        stem = String.slice(trimmed, 0, String.length(trimmed) - String.length(suffix))
        avail = max_len - String.length(suffix) - 1
        head_len = max(div(avail * 2, 3), 6)
        tail_len = max(avail - head_len, 4)

        String.slice(stem, 0, head_len) <>
          "…" <> String.slice(stem, -tail_len, tail_len) <> suffix
      else
        head_len = max(div(max_len - 1, 2), 6)
        tail_len = max(max_len - 1 - head_len, 6)
        String.slice(trimmed, 0, head_len) <> "…" <> String.slice(trimmed, -tail_len, tail_len)
      end
    end
  end

  def middle_truncate_name(other, _), do: other

  def grouped_int(n) when is_integer(n) and n < 0,
    do: "-" <> grouped_int(-n)

  def grouped_int(n) when is_integer(n),
    do: Regents.Autolaunch.Stocks.Amounts.grouped(Integer.to_string(n))

  def grouped_int(s) when is_binary(s) do
    case Integer.parse(String.trim(s)) do
      {n, ""} -> grouped_int(n)
      _ -> s
    end
  end

  def grouped_int(other), do: to_string(other)

  def grouped_decimal_str(s) when is_binary(s) do
    trimmed = String.trim(s)

    {sign, rest} =
      if String.starts_with?(trimmed, "-"),
        do: {"-", String.trim_leading(trimmed, "-")},
        else: {"", trimmed}

    case String.split(rest, ".", parts: 2) do
      [whole] ->
        if Regex.match?(~r/^\d+$/, whole),
          do: sign <> Regents.Autolaunch.Stocks.Amounts.grouped(whole),
          else: trimmed

      [whole, frac] ->
        if Regex.match?(~r/^\d+$/, whole),
          do: sign <> Regents.Autolaunch.Stocks.Amounts.grouped(whole) <> "." <> frac,
          else: trimmed
    end
  end

  def grouped_decimal_str(other), do: to_string(other)

  def compact_amount(value, max_frac \\ 4)

  def compact_amount(value, max_frac) when is_binary(value) do
    trimmed = String.trim(value)

    case Decimal.parse(trimmed) do
      {d, ""} -> format_compact_decimal(d, max_frac)
      _ -> grouped_decimal_str(trimmed)
    end
  end

  def compact_amount(%Decimal{} = d, max_frac),
    do: compact_amount(Decimal.to_string(d, :normal), max_frac)

  def compact_amount(other, _max_frac), do: to_string(other)

  defp format_compact_decimal(d, max_frac) do
    abs_d = Decimal.abs(d)
    dust = Decimal.new("0.0001")

    cond do
      Decimal.gt?(abs_d, 0) and Decimal.lt?(abs_d, dust) ->
        if Decimal.lt?(d, 0), do: "> -0.0001", else: "< 0.0001"

      Decimal.gte?(abs_d, Decimal.new("1000")) ->
        d
        |> Decimal.round(min(max_frac, 2))
        |> Decimal.to_string(:normal)
        |> grouped_decimal_str()

      true ->
        rounded =
          d |> Decimal.round(max_frac) |> Decimal.normalize() |> Decimal.to_string(:normal)

        grouped_decimal_str(rounded)
    end
  end

  def connections_for(%{creator_human_account_id: id}, grouped) when is_integer(id),
    do: Map.get(grouped, id, %{})

  def connections_for(%{auction: %{creator_human_account_id: id}}, grouped) when is_integer(id),
    do: Map.get(grouped, id, %{})

  def connections_for(_, _), do: %{}
  def report(%{treasury_security_report: %Ash.NotLoaded{}}), do: nil
  def report(%{treasury_security_report: r}), do: r
  def report(_), do: nil
  def display_status(v), do: v |> display_action() |> String.capitalize()
  def display_action(v), do: v |> display_text() |> String.replace("_", " ")
  defp display_text(nil), do: "Not available"
  defp display_text(v) when is_atom(v), do: Atom.to_string(v)
  defp display_text(v) when is_integer(v), do: Integer.to_string(v)

  defp display_text(v) when is_binary(v) do
    case String.trim(v) do
      "" -> "Not available"
      t -> t
    end
  end

  @min_valid_date ~D[2020-01-01]
  @min_valid_dt ~U[2020-01-01 00:00:00Z]
  @min_valid_unix 1_577_836_800

  def valid_timestamp?(%DateTime{} = dt), do: DateTime.compare(dt, @min_valid_dt) != :lt
  def valid_timestamp?(%Date{} = d), do: Date.compare(d, @min_valid_date) != :lt
  def valid_timestamp?(unix) when is_integer(unix), do: unix >= @min_valid_unix

  def valid_timestamp?(iso) when is_binary(iso) do
    normalized =
      iso |> String.trim() |> String.replace_suffix(" UTC", "Z") |> String.replace(" ", "T")

    case DateTime.from_iso8601(normalized) do
      {:ok, dt, _} ->
        valid_timestamp?(dt)

      _ ->
        case Date.from_iso8601(String.slice(normalized, 0, 10)) do
          {:ok, d} -> valid_timestamp?(d)
          _ -> false
        end
    end
  end

  def valid_timestamp?(_), do: false

  def valid_datetime(unix) when is_integer(unix) and unix >= @min_valid_unix,
    do: DateTime.from_unix!(unix)

  def valid_datetime(%DateTime{} = dt) do
    if valid_timestamp?(dt), do: dt, else: nil
  end

  def valid_datetime(_), do: nil

  def round_decimal(value, places \\ 2)

  def round_decimal(value, places) when is_float(value) and is_integer(places) do
    value
    |> Decimal.from_float()
    |> Decimal.round(places)
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
    |> grouped_decimal_str()
  end

  def round_decimal(value, _places) when is_integer(value), do: grouped_int(value)

  def round_decimal(%Decimal{} = d, places) when is_integer(places) do
    d
    |> Decimal.round(places)
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
    |> grouped_decimal_str()
  end

  def round_decimal(value, places) when is_binary(value) and is_integer(places) do
    trimmed = String.trim(value)

    case Decimal.parse(trimmed) do
      {d, ""} ->
        if d.exp >= 0 do
          d |> Decimal.to_integer() |> grouped_int()
        else
          d
          |> Decimal.round(places)
          |> Decimal.to_string(:normal)
          |> grouped_decimal_str()
        end

      _ ->
        trimmed
    end
  end

  def round_decimal(other, _places), do: to_string(other)

  def safe_short_address(id) when is_binary(id) do
    trimmed = String.trim(id)

    cond do
      String.starts_with?(trimmed, "0x") and byte_size(trimmed) == 42 ->
        Regent.Primitives.short_address(trimmed)

      String.length(trimmed) > 16 ->
        String.slice(trimmed, 0, 8) <> "…" <> String.slice(trimmed, -6, 6)

      true ->
        trimmed
    end
  end

  def safe_short_address(_), do: nil

  def display_time(%DateTime{} = v) do
    if valid_timestamp?(v), do: Calendar.strftime(v, "%b %-d, %Y at %H:%M UTC"), else: "—"
  end

  def display_time(_), do: "Not available"
  def page_record(%{ok?: true, result: %{record: r}}), do: r
  def page_record(_), do: nil
  def page_status(%{ok?: true, result: %{status: s}}, _), do: s
  def page_status(%{failed: f}, on_failed) when not is_nil(f), do: on_failed
  def page_status(_, _), do: :loading
  def page_connections(%{ok?: true, result: %{creator_connections: c}}), do: c
  def page_connections(_), do: %{}
  def load_auction_page(%Regents.Autolaunch.Auction{} = a), do: {:ok, %{page: ready_detail(a)}}
  def load_auction_page(id), do: load_detail(id, &Regents.Autolaunch.get_public_auction/1)

  def load_token_page(id),
    do: load_detail(id, &Regents.Autolaunch.get_public_token(&1, load: [:market_cap]))

  defp load_detail(id, read) do
    case read.(id) do
      {:ok, r} ->
        {:ok,
         %{
           page:
             if(r,
               do: ready_detail(r),
               else: %{status: :empty, record: nil, creator_connections: %{}}
             )
         }}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  def human_actor(%{principal: {:human, a}}), do: %Human{human_account_id: a.id}
  def human_actor(_), do: nil

  def signed_in_wallet(%{principal: {:human, %{wallet_address: w}}}) when is_binary(w) do
    case Address.normalize(w) do
      {:ok, addr} -> addr
      :error -> nil
    end
  end

  def signed_in_wallet(_), do: nil

  def linked_wallets(%{principal: {:human, %{wallet_addresses: ws}}}),
    do: for(w <- ws, {:ok, addr} <- [Address.normalize(w)], uniq: true, do: addr)

  def linked_wallets(_), do: []
  def current_human_id(%{principal: {:human, %{id: id}}}), do: id
  def current_human_id(_), do: nil

  def wallet_auth(a),
    do: %{
      authenticated: a.account_control.kind == :signed_in,
      current_human_id: current_human_id(a.access_context),
      session_lease: a.session_lease
    }

  def faucet_comp(id, lease) when not is_nil(id) do
    if Regents.Autolaunch.Stocks.Faucet.available?() do
      %{
        module: RegentsWeb.Autolaunch.TestFundsComponent,
        id: "autolaunch-test-funds",
        current_human_id: id,
        session_lease: lease
      }
    end
  end

  def faucet_comp(_, _), do: nil

  def detail_states(assigns) do
    rh? = assigns.chain == :robinhood

    {title, lower, plural, path, rh_missing} =
      if assigns.kind == :auction,
        do: {"Auction", "auction", "Auctions", "/autolaunch/auctions", "No Robinhood auction"},
        else: {"Token", "token", "Tokens", "/autolaunch/tokens", "No graduated Robinhood token"}

    assigns =
      assign(assigns,
        rh?: rh?,
        title: title,
        lower: lower,
        plural: plural,
        path: path,
        rh_missing: rh_missing,
        nf?:
          if(rh?,
            do: !assigns.open? || (!assigns.record && !assigns.failed?),
            else: assigns.page_status == :empty
          ),
        err?:
          if(rh?,
            do: assigns.open? && !assigns.record && assigns.failed?,
            else: assigns.page_status == :error
          )
      )

    ~H"""
    <div :if={!@rh? && @page_status == :loading && @kind == :token} class="token-page__reading">
      <.placeholder label="Reading the token" />
    </div>
    <.placeholder
      :if={!@rh? && @page_status == :loading && @kind == :auction}
      label="Reading the auction"
    />
    <section :if={@nf?} id={@dom_id} class="autolaunch-page autolaunch-empty">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">{@title} not found</h1>
      </Regent.Structure.section_bar>
      <p :if={@rh? && !@open?}>Robinhood {String.downcase(@plural)} are not open on this site yet.</p>
      <p :if={@rh? && @open?}>{@rh_missing} exists at {@address}.</p>
      <p :if={!@rh?}>This {@lower} is no longer listed.</p>
      <.link navigate={@path} class={if !@rh?, do: "rg-button rg-button--primary"}>
        <span class={if !@rh?, do: "rg-button__label"}>Return to {@plural}</span>
      </.link>
    </section>
    <section :if={@err?} id={@dom_id} class="autolaunch-page autolaunch-empty" role="alert">
      <Regent.Structure.section_bar>
        <h1 class="rg-section-bar__label">{@title} unavailable</h1>
      </Regent.Structure.section_bar>
      <p>This {@lower} could not be loaded right now.</p>
      <Regent.Primitives.button phx-click="retry" variant="secondary">Retry</Regent.Primitives.button>
      <.link navigate={@path}>Return to {@plural}</.link>
    </section>
    """
  end

  def spend_page_read(%{assigns: %{access_context: ctx, client_key: key}}) do
    case current_human_id(ctx) do
      nil -> Regents.Limits.spend(:page_read, {:client, key})
      id -> Regents.Limits.spend(:page_read, {:human, id})
    end
  end

  defp ready_detail(r),
    do: %{
      status: :ready,
      record: r,
      creator_connections: connections_for(r, creator_connections_for([r]))
    }

  def portfolio_link(assigns) do
    ~H"""
    <.link navigate={~p"/autolaunch/portfolio"} class="rg-button rg-button--secondary toast-portfolio">
      <span class="rg-button__label">View portfolio</span>
    </.link>
    """
  end

  attr :state, :string, required: true

  def step_state(assigns) do
    assigns = assign(assigns, :tone, Map.get(@step_tones, assigns.state, "neutral"))

    ~H"""
    <Regent.Primitives.status tone={@tone}>{@state}</Regent.Primitives.status>
    """
  end

  attr :label, :string, required: true
  attr :shape, :atom, default: :lines, values: [:lines, :figures]
  attr :id, :string, default: nil

  def placeholder(%{shape: :figures} = assigns) do
    ~H"""
    <div id={@id} class="loading-figures" role="status">
      <span class="visually-hidden">{@label}</span>
      <span :for={_ <- 1..3} class="loading-figures__figure" aria-hidden="true">
        <span class="loading-block loading-figures__label"></span>
        <span class="loading-block loading-figures__value"></span>
      </span>
    </div>
    """
  end

  def placeholder(assigns) do
    ~H"""
    <div id={@id} class="loading-card" role="status">
      <span class="visually-hidden">{@label}</span>
      <span class="loading-block loading-card__title" aria-hidden="true"></span>
      <span :for={_ <- 1..3} class="loading-block loading-card__line" aria-hidden="true"></span>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :from, :any, required: true
  attr :tag, :string, default: "span"
  slot :inner_block, required: true

  def minimum_warning(assigns) do
    ~H"""
    <.dynamic_tag
      :if={@from}
      tag_name={@tag}
      id={@id}
      phx-hook=".MinimumWarning"
      data-from={DateTime.to_iso8601(@from)}
      hidden={DateTime.before?(DateTime.utc_now(), @from)}
    >
      {render_slot(@inner_block)}
    </.dynamic_tag>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".MinimumWarning">
      export default {
        mounted() { this.arm() },
        updated() { this.arm() },
        destroyed() { clearTimeout(this.timer) },
        arm() {
          clearTimeout(this.timer)
          const wait = Date.parse(this.el.dataset.from) - Date.now()
          this.el.hidden = wait > 0
          if (wait > 0) this.timer = setTimeout(() => this.arm(), Math.min(wait, 2 ** 31 - 1))
        }
      }
    </script>
    """
  end

  attr :kind, :atom, required: true, values: [:x, :ens, :github, :web, :wallet]

  def link_icon(%{kind: :x} = assigns) do
    ~H"""
    <svg class="link-icon" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" />
    </svg>
    """
  end

  def link_icon(%{kind: :ens} = assigns) do
    ~H"""
    <span class="link-icon link-icon--ens" aria-hidden="true">
      <img class="link-icon__ens--light" src="/images/ens-mark-dark-blue.svg" alt="" />
      <img class="link-icon__ens--dark" src="/images/ens-mark-white.svg" alt="" />
    </span>
    """
  end

  def link_icon(%{kind: :github} = assigns) do
    ~H"""
    <svg class="link-icon" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12" />
    </svg>
    """
  end

  def link_icon(%{kind: :web} = assigns),
    do: ~H"""
    <Regent.Icons.icon name="globe" class="link-icon" />
    """

  def link_icon(%{kind: :wallet} = assigns),
    do: ~H"""
    <Regent.Icons.icon name="wallet" class="link-icon" />
    """

  attr :id, :string, required: true
  attr :class, :any, default: nil
  attr :swirl, :boolean, default: false
  slot :inner_block, required: true

  def site_stage(assigns) do
    ~H"""
    <div
      id={@id}
      class={["site-light-stage", @class]}
      phx-hook="SiteButtons"
      phx-mounted={JS.ignore_attributes("data-input")}
    >
      <div
        id={@id <> "-light"}
        class="site-light"
        phx-hook="SiteLight"
        phx-update="ignore"
        phx-mounted={JS.ignore_attributes("data-light-ready")}
        aria-hidden="true"
      >
        <canvas data-light-canvas></canvas>
      </div>
      <div
        :if={@swirl}
        id={@id <> "-swirl"}
        class="stake-light-layer"
        phx-update="ignore"
        aria-hidden="true"
      >
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :chain, :atom, required: true, values: [:base, :robinhood]
  attr :class, :any, default: nil

  def chain_icon(%{chain: :base} = assigns) do
    ~H"""
    <svg
      class={["chain-icon", @class]}
      viewBox="0 0 1280 1280"
      role="img"
      aria-label="Base"
      focusable="false"
    >
      <path
        fill="#0000ff"
        d="M0,101.12c0-34.64,0-51.95,6.53-65.28,6.25-12.76,16.56-23.07,29.32-29.32C49.17,0,66.48,0,101.12,0h1077.76c34.63,0,51.96,0,65.28,6.53,12.75,6.25,23.06,16.56,29.32,29.32,6.52,13.32,6.52,30.64,6.52,65.28v1077.76c0,34.63,0,51.96-6.52,65.28-6.26,12.75-16.57,23.06-29.32,29.32-13.32,6.52-30.65,6.52-65.28,6.52H101.12c-34.64,0-51.95,0-65.28-6.52-12.76-6.26-23.07-16.57-29.32-29.32-6.53-13.32-6.53-30.65-6.53-65.28V101.12Z"
      />
    </svg>
    """
  end

  def chain_icon(%{chain: :robinhood} = assigns) do
    ~H"""
    <svg
      class={["chain-icon", @class]}
      viewBox="0 0 160 207"
      role="img"
      aria-label="Robinhood Chain"
      focusable="false"
    >
      <path
        fill="#00c805"
        d="M102.68,48.62c-23.4,26.03-60.7,69.5-94.97,157.27-.41.69-1.1,1.11-1.93,1.11H1.24c-.96,0-1.51-.55-1.1-1.66,4.54-16.89,10.74-35.58,20.51-63.13v-38.21c0-7.34,1.1-12.46,5.51-18l30-37.38c.96-1.38,2.34-1.94,3.85-1.94h41.84c1.38,0,1.79.83.83,1.94ZM152.23,5.57c7.3,7.75,8.26,26.44,6.61,38.62-1.24,8.31-2.61,10.11-7.16,16.06l-27.94,36.69c-.83,1.25-1.93.83-1.93-.55v-52.61c0-4.29-2.48-6.78-6.74-6.78h-46.38c-1.38,0-1.79-.97-.83-1.94,7.85-8.31,16.1-16.75,28.49-27.41,2.75-2.49,4.13-2.77,6.74-4.01,13.49-5.26,42.67-4.98,49.14,1.94h0ZM112.04,58.03v52.88c0,.69-.14,1.66-.55,2.49l-19.13,31.7c-2.34,3.88-5.09,6.09-9.91,7.34l-42.94,13.29c-1.24.41-1.93-.42-1.38-1.52,20.78-40.84,43.22-74.76,71.98-107.01.96-1.11,1.93-.55,1.93.83h0Z"
      />
    </svg>
    """
  end

  attr :chain, :string, required: true, values: ["Base", "Robinhood"]
  attr :label, :string, required: true

  def chain_chip(assigns) do
    ~H"""
    <Regent.Primitives.status
      class={["chain-chip", "chain-chip--#{String.downcase(@chain)}"]}
      title={@chain}
    >
      <span aria-hidden="true">{@label}</span><span class="visually-hidden">{@chain}</span>
    </Regent.Primitives.status>
    """
  end

  defdelegate regent_address, to: SharedTokenLinks, as: :address
  defdelegate regent_buy, to: SharedTokenLinks, as: :buy
  defdelegate regent_chart, to: SharedTokenLinks, as: :chart

  def regent_market_links(assigns) do
    local? = Lab.test_chain?()
    sfx = if local?, do: " · Base mainnet", else: ""

    assigns =
      assign(assigns,
        local_lab?: local?,
        links: [
          {"regent-market-buy", regent_buy(), "Buy REGENT#{sfx}"},
          {"regent-market-chart", regent_chart(), "View REGENT Chart#{sfx}"}
        ]
      )

    ~H"""
    <nav class="regent-token-links" aria-label="REGENT market">
      <a
        :for={{id, href, text} <- @links}
        class="rg-button rg-button--secondary"
        href={href}
        id={id}
        target="_blank"
        rel="noopener noreferrer"
      >{text}</a>
      <p :if={@local_lab?} class="regent-token-links__note">
        Both open public Base mainnet. This fork's test REGENT cannot be bought there.
      </p>
    </nav>
    """
  end

  attr :chain, :atom, required: true, values: [:base, :robinhood]
  attr :address, :string, default: nil
  attr :id, :string, default: nil
  attr :explorer, :string, default: nil
  attr :class, :any, default: nil

  def stock_identity(assigns) do
    ~H"""
    <span class={["stock-identity", @class]}>
      <span class="stock-identity__words">{stock_words(@chain)}</span>
      <Regent.Primitives.address
        :if={@address}
        id={@id}
        address={@address}
        label={safe_short_address(@address)}
        title={@address}
        chain={@explorer || stock_explorer(@chain)}
      />
    </span>
    """
  end

  def stock_words(chain), do: "#{Assets.issuer(chain)} token · #{stock_chain_name(chain)}"

  def stock_sentence(chain, symbol),
    do: "#{symbol}, a #{Assets.issuer(chain)} stock token on #{stock_chain_name(chain)}"

  defp stock_chain_name(:base), do: "Base"
  defp stock_chain_name(:robinhood), do: "Robinhood Chain"
  defp stock_explorer(:base), do: if(Lab.test_chain?(), do: "test", else: "base")

  defp stock_explorer(:robinhood),
    do: if(RobinhoodLab.test_chain?(), do: "test", else: "robinhood")

  attr :id, :string, required: true
  attr :class, :string, required: true

  def tab_ink(assigns),
    do: ~H'<span
  id={@id}
  class={@class}
  data-ink
  aria-hidden="true"
  phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["style"])}
></span>'

  attr :label, :string, required: true

  def connections_link(assigns),
    do: ~H'<a
  href={~p"/account/connections"}
  target="_blank"
  rel="noopener noreferrer"
  class="rg-button rg-button--secondary"
><span class="rg-button__label">{@label}</span></a>'
end
