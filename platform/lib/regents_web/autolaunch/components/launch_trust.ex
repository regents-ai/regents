defmodule RegentsWeb.Autolaunch.Components.LaunchTrust do
  @moduledoc false
  use Phoenix.Component

  alias Regents.Autolaunch.Lab
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.LaunchActions
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, MarketCard}

  attr :auction, :map, required: true
  attr :connections, :map, default: nil
  attr :token_path, :string, default: nil
  attr :locked, :boolean, default: nil

  def launch_trust(assigns) do
    a = assigns.auction

    assigns =
      assign(assigns,
        address_chain: address_chain(a),
        contracts: contracts(a, nil),
        split: split(a),
        supply: if(match?(%Decimal{}, a.token_supply), do: RegentFormat.amount(a.token_supply)),
        liquidity: liquidity_state(a.state)
      )

    ~H"""
    <div class="launch-trust">
      <.creator auction={@auction} connections={@connections} />
      <section class="launch-trust__block" aria-labelledby="launch-trust-launch">
        <h2 id="launch-trust-launch">Additional Details</h2>
        <dl class="launch-trust__rows">
          <div>
            <dt>Launch type</dt><dd><strong>{@split.name}</strong> · {@split.about}</dd>
          </div>
        </dl>
        <h3 class="autolaunch-micro">Contracts</h3>
        <dl class="launch-trust__rows">
          <div :for={{{label, addr}, i} <- Enum.with_index(@contracts)}>
            <dt>{label}</dt>
            <dd>
              <Regent.Primitives.address
                id={"launch-trust-contract-#{i}"}
                address={addr}
                chain={@address_chain}
              />
            </dd>
          </div>
          <div :if={paired_stock?(@auction)}>
            <dt>Paired stock</dt>
            <dd>
              {@auction.quote_token_symbol}
              <AutolaunchHelpers.stock_identity
                id="launch-trust-stock"
                chain={chain(@auction)}
                address={@auction.quote_token_address}
                explorer={@address_chain}
              />
            </dd>
          </div>
        </dl>
        <h3 class="autolaunch-micro">Token supply</h3>
        <dl class="launch-trust__rows">
          <div :if={@supply}>
            <dt>Total supply</dt><dd><span class="figure__value">{@supply}</span></dd>
          </div>
          <div :for={{label, amt, after_a} <- @split.rows}>
            <dt>{label}</dt><dd><strong>{amt}</strong> · {after_a}</dd>
          </div>
        </dl>
        <p class="launch-trust__note">
          <.link navigate="/autolaunch/how-it-works" class="standalone-link">How every {@split.name} token is split</.link>
        </p>
        <h3 class="autolaunch-micro">Uniswap Liquidity Pool</h3>
        <.liquidity liquidity={@liquidity} split={@split} token_path={@token_path} locked={@locked} />
      </section>
    </div>
    """
  end

  attr :auction, :map, required: true
  attr :connections, :map, default: nil
  attr :pool, :map, required: true

  def token_facts(assigns) do
    a = assigns.auction
    read = assigns.pool
    pool = if read.ok?, do: read.result

    assigns =
      assign(assigns,
        address_chain: address_chain(a),
        contracts: contracts(a, nil),
        lockers: lockers(pool),
        pool_id: pool && pool.pool_id,
        show_pool?: a.state == :graduated && !!(read.loading || read.failed || read.ok?),
        missing_value: if(read.loading, do: "Reading…", else: "Unavailable")
      )

    ~H"""
    <div class="launch-trust token-facts">
      <.creator auction={@auction} connections={@connections} />
      <section aria-labelledby="token-contracts">
        <h2 id="token-contracts" class="token-page__title">Contracts</h2>
        <ul class="token-facts__list">
          <li :for={{{label, addr}, i} <- Enum.with_index(@contracts)}>
            <span class="token-facts__label">{label}</span>
            <Regent.Primitives.address
              id={"token-facts-contract-#{i}"}
              address={addr}
              chain={@address_chain}
            />
          </li>
          <li :if={@show_pool?}>
            <span class="token-facts__label">Locker</span>
            <div :if={@lockers != []} class="token-facts__addresses">
              <Regent.Primitives.address
                :for={{{_, addr}, i} <- Enum.with_index(@lockers, length(@contracts))}
                id={"token-facts-contract-#{i}"}
                address={addr}
                chain={@address_chain}
              />
            </div>
            <span :if={@lockers == []} class="token-facts__value">
              {if @pool.ok?, do: "No locked position", else: @missing_value}
            </span>
          </li>
          <li :if={paired_stock?(@auction)}>
            <span class="token-facts__label">Paired stock</span>
            <span>
              {@auction.quote_token_symbol}
              <AutolaunchHelpers.stock_identity
                id="token-facts-stock"
                chain={chain(@auction)}
                address={@auction.quote_token_address}
                explorer={@address_chain}
              />
            </span>
          </li>
          <li :if={@show_pool?}>
            <span class="token-facts__label">Pool</span>
            <span :if={!@pool_id} class="token-facts__value">{@missing_value}</span>
            <Regent.Primitives.address
              :if={@pool_id}
              id="token-facts-pool"
              address={@pool_id}
              kind="id"
              chain={@address_chain}
            />
          </li>
        </ul>
      </section>
    </div>
    """
  end

  def launch_type(a), do: split(a).name

  def supply_rows(a) do
    s = split(a)
    %{name: s.name, rows: s.rows, explained_at: "/how-it-works"}
  end

  defp creator(assigns) do
    a = assigns.auction

    unchecked =
      [
        {"Website", MarketCard.web_link(a.website)},
        {"Telegram", named_link(a.telegram)},
        {"Discord", named_link(a.discord)}
      ] ++ Enum.map(a.links, &{"Link", MarketCard.web_link(&1)})

    assigns =
      assign(assigns,
        address_chain: address_chain(a),
        wallet: a.creator_address,
        accounts: accounts(assigns.connections),
        unchecked: Enum.filter(unchecked, &elem(&1, 1))
      )

    ~H"""
    <section class="launch-trust__block" aria-labelledby="launch-trust-who">
      <h2 id="launch-trust-who">Launch Creator</h2>
      <dl class="launch-trust__rows">
        <div :if={@wallet}>
          <dt>Launch wallet</dt>
          <dd>
            <Regent.Primitives.address
              id="launch-trust-wallet"
              address={@wallet}
              chain={@address_chain}
            />
          </dd>
        </div>
        <div :for={{label, acct} <- @accounts || []}>
          <dt>{label}</dt>
          <dd :if={acct}>
            <a href={acct.url} target="_blank" rel="noopener noreferrer">{acct.handle}</a>
            <span class="launch-trust__checked"><span aria-hidden="true">✓</span> Ownership checked</span>
          </dd>
          <dd :if={!acct} class="launch-trust__muted">Not connected</dd>
        </div>
        <div :for={{label, link} <- @unchecked}>
          <dt>{label}</dt>
          <dd>
            <a href={link.url} target="_blank" rel="noopener noreferrer nofollow">{link.label}</a>
            <span class="launch-trust__muted">Named by the creator, not checked</span>
          </dd>
        </div>
      </dl>
      <p :if={!@accounts} class="launch-trust__muted" role="status">
        Reading the creator's connected accounts…
      </p>
    </section>
    """
  end

  defp chain(a), do: if(RobinhoodLab.chain?(a.chain_id), do: :robinhood, else: :base)
  defp paired_stock?(%{kind: :stocks, quote_token_address: a}), do: is_binary(a)
  defp paired_stock?(_), do: false

  defp address_chain(a),
    do:
      if(Lab.test_chain?(a.chain_id) or RobinhoodLab.test_chain?(a.chain_id),
        do: "test",
        else: Atom.to_string(chain(a))
      )

  defp liquidity(%{liquidity: :reserved} = assigns) do
    ~H"""
    <p class="launch-trust__status">Reserved for liquidity, not yet deposited</p>
    <p class="launch-trust__text">
      {@split.reserve} is set aside for the pool. It goes into the pool, and is locked there, only after a successful auction.
    </p>
    <p class="launch-trust__note">
      Uniswap shows only what is already in a pool, so it shows nothing for this token until then.
    </p>
    """
  end

  defp liquidity(%{liquidity: :none} = assigns) do
    ~H"""
    <p class="launch-trust__status">Not deposited</p>
    <p class="launch-trust__text">
      The auction did not reach its minimum, so no pool was opened and every token was retired
      to the dead address. Reported total supply stays unchanged.
    </p>
    """
  end

  defp liquidity(%{liquidity: :deposited} = assigns) do
    ~H"""
    <p class="launch-trust__status">{deposited_status(@locked)}</p>
    <p :if={is_nil(@locked)} class="launch-trust__text">
      Whether it is locked shows here once the pool has been read.
      <.link :if={@token_path} navigate={@token_path}>See it on the token's page</.link>
    </p>
    <p :if={is_boolean(@locked) and is_binary(@token_path)} class="launch-trust__text">
      <.link navigate={@token_path} class="standalone-link">See the amounts on the token's page</.link>
    </p>
    <p class="launch-trust__note">
      Uniswap shows the pool as it is now. Trades move the amounts on each side, other people
      can add their own liquidity, and any reserve the pool did not need {@split.unused}, so
      Uniswap's numbers can differ from the reserve above.
    </p>
    """
  end

  defp deposited_status(true), do: "Deposited and locked"
  defp deposited_status(false), do: "Deposited, not all of it locked"
  defp deposited_status(nil), do: "Deposited when the auction launched"

  defp named_link("https://" <> label = url), do: %{url: url, label: label}
  defp named_link(_), do: nil

  defp accounts(nil), do: nil

  defp accounts(conns) do
    connected = MarketCard.connection_list(conns)

    Enum.flat_map(["X", "Company X", "ENS", "GitHub"], fn label ->
      case {label, Enum.filter(connected, &(&1.label == label))} do
        {"Company X", []} -> []
        {l, []} -> [{l, nil}]
        {l, matching} -> Enum.map(matching, &{l, &1})
      end
    end)
  end

  defp contracts(a, pool) do
    rows = [
      {"Token", a.token_address},
      {"Auction", a.auction_address},
      {"Treasury", if(a.kind == :agent, do: a.treasury_address)}
    ]

    Enum.filter(rows, &is_binary(elem(&1, 1))) ++ lockers(pool)
  end

  defp lockers(pool),
    do:
      for(
        %{locked?: true, owner: o} <- (pool && pool.positions) || [],
        uniq: true,
        do: {"Locker", o}
      )

  defp split(%{kind: :agent}),
    do: %{
      name: "Revstake",
      about: "stakers share the revenue the project sends through its contract",
      reserve: "Up to 10 billion tokens (10%)",
      unused: "went to the treasury",
      rows: [
        {"Sold in the auction", "20 billion (20%)", "winning bidders claim what they bought"},
        {"Reserved for liquidity", "Up to 10 billion (10%)",
         "paired with up to half the REGENT raised in a permanently locked position"},
        {"Treasury", "70 billion (70%)",
         "released over 365 days from graduation with the unpaired reserve and auction rounding leftovers; the treasury also receives at least half the raise"}
      ]
    }

  defp split(%{kind: :stocks, contracts_version: :v1}),
    do: %{
      name: "Memestock",
      about: "stakers earn the onchain stock from trading fees",
      reserve: "Up to 200 million tokens (20%)",
      unused: "was retired to the dead address",
      rows: [
        {"Sold in the auction", "Up to 800 million (80%)",
         "winning bidders claim what they bought; unsold tokens are retired to the dead address"},
        {"Reserved for liquidity", "Up to 200 million (20%)",
         "paired with the stock raised in a permanently locked position; any unused reserve is retired to the dead address"},
        {"Creator, team or treasury", "0", "no token allocation"}
      ]
    }

  defp split(%{kind: :stocks, contracts_version: v} = a) when v in [:v2, :v3] do
    release = LaunchActions.release(chain(a), v)

    %{
      name: "Memestock",
      about: "stakers earn the onchain stock from trading fees",
      reserve: "497.5 million tokens (49.75%)",
      unused:
        "is locked as liquidity in the token alone, for prices above the opening token price, apart from a tiny amount left over from rounding",
      rows: [
        {"Sold in the auction", "497.5 million (49.75%)",
         "winning bidders claim what they bought"},
        {"Reserved for liquidity", "497.5 million (49.75%)",
         "the stock raised and the tokens it needs become liquidity at every price, apart from a tiny amount left over from rounding; remaining reserve is locked as liquidity in the token alone, for prices above the opening token price"},
        {"Creator", "5 million (0.5%)",
         "released to the creator #{release} from graduation; the creator also earns a share of trading fees"}
      ]
    }
  end

  defp liquidity_state(:graduated), do: :deposited
  defp liquidity_state(:failed), do: :none
  defp liquidity_state(_), do: :reserved
end
