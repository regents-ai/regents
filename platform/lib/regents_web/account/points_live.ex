defmodule RegentsWeb.Account.PointsLive do
  @moduledoc """
  Private Account Points presentation: the total, every action by the site it
  belongs to, the leaderboard, the NFT bonus added at the end of each 30-day
  period, and the activity. The pieces are `Regent.Points`; this page supplies
  their words. Ported from ash-template's `AshTemplateWeb.PointsLive`.
  """
  use RegentsWeb, :html
  import RegentsWeb.Components.PageHead, only: [page_head: 1]
  alias RegentPoints.{Amount, Rules}
  alias RegentsWeb.Account.PointsEntries
  alias RegentsWeb.Chain.TokenDisplay

  attr :account, :map, default: nil
  attr :signed_out_reason, :atom, default: :signed_out
  attr :points, RegentsWeb.Read, required: true

  attr :board, RegentsWeb.Read,
    required: true,
    doc: "the board every signed-in reader shares (Regents.Account.Points.Board)"

  attr :bonus, RegentsWeb.Read,
    required: true,
    doc: "the NFT tier the account's wallets hold now"

  attr :phase, :atom,
    required: true,
    values: [:before, :running, :ended],
    doc: "where Points stands now (`RegentPoints.Seasons.phase/1`)"

  def page(assigns) do
    summary = assigns.points.value
    groups = if summary, do: PointsEntries.todo(summary, assigns.phase), else: []

    board =
      assigns.board.value &&
        PointsEntries.board(assigns.board.value, assigns.account.id, summary)

    assigns =
      assign(assigns,
        summary: summary,
        groups: Enum.map(groups, &linked/1),
        left: if(summary && assigns.phase == :running, do: PointsEntries.left(groups)),
        limit: summary && PointsEntries.daily_limit(summary),
        places: board,
        rows: if(summary, do: Enum.map(summary.entries, &row(&1, summary.agent_names)), else: [])
      )

    ~H"""
    <article id="points-page" class="account-page">
      <.page_head title="Points">
        <:tip>
          Points track everything you and your paired agents do across Regents products — one total across Keyfleet, Autolaunch, Patchbay, and Techtree.
        </:tip>
      </.page_head>
      <Regent.Account.signed_out
        :if={is_nil(@account)}
        id="points-signed-out"
        reason={@signed_out_reason}
      >
        <:sign_in>
          <Regent.Primitives.button type="button" data-account-target="sign-in">
            Sign in
          </Regent.Primitives.button>
        </:sign_in>
      </Regent.Account.signed_out>
      <p :if={is_nil(@account)}>
        Sign in to see your points balance, recent activity and place on the leaderboard.
      </p>
      <Regent.Points.layout :if={@account}>
        <:total>
          <Regent.Points.total
            id="points-total"
            total={@summary && Amount.format(@summary.balance_micro)}
            today={@summary && Amount.format(@summary.earned_today_micro)}
            yesterday={@summary && Amount.format(@summary.earned_yesterday_micro)}
            rank={@places && @places.rank && TokenDisplay.count(@places.rank)}
            pending={if @summary, do: @summary.pending, else: 0}
            state={state(@points)}
          >
            A record of everything you and your agents do across Regents. One total, on every site.
          </Regent.Points.total>
        </:total>
        <:main>
          <Regent.Points.todo :if={@summary} id="points-todo" left={@left} groups={@groups}>
            <p :if={@phase == :before} role="status">Earning hasn’t opened yet.</p>
            <p :if={@limit} id="points-limit" class="rg-points-todo__limit rg-figure">
              <span>{@limit.label}</span>
              <progress max={@limit.of} value={@limit.used}>{@limit.value}</progress>
              <span>{@limit.value}</span>
            </p>
          </Regent.Points.todo>
          <Regent.Points.activity
            :if={@summary}
            id="points-activity"
            rows={@rows}
            more={@summary.more?}
          >
            <:tip :let={row}>
              <Regent.Primitives.tip id={"points-limit-#{row.id}"} label="About this award’s limit">
                {row.note}
              </Regent.Primitives.tip>
            </:tip>
          </Regent.Points.activity>
        </:main>
        <:side>
          <Regent.Points.board
            id="points-board"
            rows={if @places, do: @places.rows, else: []}
            you={@places && @places.you}
            state={state(@board)}
          >
            <:face :let={row}>
              <%!-- ENS picture hosts must not learn which page the visitor is on. --%>
              <RegentsWeb.Components.Avatar.avatar
                img_id={"points-board-face-#{row.line}"}
                src={row.picture || row.squares}
                name={Map.get(row, :name) || Map.get(row, :label) || "##{row.rank}"}
                class="rg-avatar--square"
                width={28}
                height={28}
              />
            </:face>
          </Regent.Points.board>
          <Regent.Points.bonus
            id="points-bonus"
            state={bonus_state(@phase, @bonus)}
            nfts={@bonus.value && @bonus.value.nft_count}
            percent={@bonus.value && @bonus.value.percent}
            message={"Your NFTs could not be checked. #{retry(@bonus.error)}"}
            tiers={tiers(@bonus.value)}
            periods={if @summary, do: periods(@summary), else: []}
          >
            <:tip>
              <Regent.Primitives.tip id="points-bonus-about" label="About your points bonus">
                Animata I, Animata II and Regents Club count across your verified linked wallets.
                At the end of each 30-day period, the tier your wallets hold that day adds its
                bonus to the points you earned in that period, one-time awards included.
              </Regent.Primitives.tip>
            </:tip>
          </Regent.Points.bonus>
        </:side>
      </Regent.Points.layout>
      <RegentsWeb.Components.AgentReturnLoop.return_loop routine={:points} />
    </article>
    """
  end

  # The page where each action is done, for the ones this site has a page for.
  @links %{
    "social.x" => "/account/connections",
    "social.github" => "/account/connections",
    "social.farcaster" => "/account/connections",
    "agent.activated" => "/account/agents"
  }

  defp linked(group) do
    items =
      Enum.map(group.items, fn item ->
        item
        |> Map.put(:points, item.points && "+" <> item.points)
        |> then(&if href = @links[item.id], do: Map.put(&1, :href, href), else: &1)
      end)

    %{group | items: items}
  end

  defp row(entry, agent_names) do
    status = PointsEntries.status(entry)

    %{
      id: entry.id,
      label: Rules.label(entry.rule_id),
      by: PointsEntries.agent_name(entry, agent_names) || "You",
      at: format_moment(entry.earned_at),
      points: signed(entry.points_micro_delta),
      status: if(status != :counted, do: PointsEntries.status_label(status)),
      note: if(entry.cap_reduction_micro > 0, do: cut(entry))
    }
  end

  defp cut(entry) do
    "#{Amount.format(entry.points_micro_delta + entry.cap_reduction_micro)} before limits, " <>
      "#{Amount.format(entry.points_micro_delta)} awarded. The rest was over the daily limit."
  end

  defp signed(micro) when micro < 0, do: "−" <> Amount.format(-micro)
  defp signed(micro), do: "+" <> Amount.format(micro)

  # The period running now, then the bonuses already added, newest first.
  defp periods(summary, now \\ DateTime.utc_now()) do
    current =
      case summary.current_period do
        %{number: number, ends_at: ends_at, earned_micro: earned} ->
          verb = period_verb(ends_at, now)

          [
            %{
              label: "Period #{number}",
              value: "#{Amount.format(earned)} earned, #{verb} #{format_short_date(ends_at)}"
            }
          ]

        nil ->
          []
      end

    current ++
      Enum.map(summary.period_bonuses, fn period ->
        nft_label =
          if period.nft_count == 1,
            do: "1 NFT",
            else: "#{TokenDisplay.count(period.nft_count)} NFTs"

        %{
          label: "Period #{period.period}",
          value: "+#{Amount.format(period.bonus_micro)} (#{nft_label}, +#{period.bonus_percent}%)"
        }
      end)
  end

  defp period_verb(%DateTime{} = ends_at, now) do
    if DateTime.after?(ends_at, now), do: "ends", else: "ended"
  end

  defp period_verb(_ends_at, _now), do: "ends"

  defp format_moment(%DateTime{year: year}) when year <= 1970, do: "—"

  defp format_moment(%DateTime{} = dt) do
    if dt.year == Date.utc_today().year do
      Calendar.strftime(dt, "%-d %b, %H:%M UTC")
    else
      Calendar.strftime(dt, "%-d %b %Y, %H:%M UTC")
    end
  end

  defp format_moment(_), do: "—"

  defp format_short_date(%DateTime{year: year}) when year <= 1970, do: "—"

  defp format_short_date(%DateTime{} = dt) do
    if dt.year == Date.utc_today().year do
      Calendar.strftime(dt, "%-d %b")
    else
      Calendar.strftime(dt, "%-d %b %Y")
    end
  end

  defp format_short_date(_), do: "—"

  # Ascending tiers, each running up to the next one's minimum.
  defp tiers(held) do
    ascending = Enum.sort(RegentPoints.Bonus.tiers())
    next = Enum.map(Enum.drop(ascending, 1), &elem(&1, 0)) ++ [nil]
    count = held && held.nft_count

    Enum.zip_with(ascending, next, fn
      {minimum, percent}, nil ->
        %{range: "#{minimum}+", percent: percent, held: is_integer(count) and count >= minimum}

      {minimum, percent}, upper ->
        %{
          range: "#{minimum}–#{upper - 1}",
          percent: percent,
          held: is_integer(count) and count in minimum..(upper - 1)
        }
    end)
  end

  defp state(%{state: state}) when state in [:idle, :loading], do: :loading
  defp state(%{state: state}) when state in [:ready, :empty], do: :ready
  defp state(%{state: state}), do: state

  # Before the first season the card waits, after the last it has ended, and while a
  # season runs it shows the NFTs read now.
  defp bonus_state(:before, _bonus), do: :closed
  defp bonus_state(:ended, _bonus), do: :ended
  defp bonus_state(:running, bonus), do: state(bonus)

  # Reading again at once while limited would only be refused again.
  defp retry(:limited), do: "Try again in a minute."
  defp retry(_reason), do: "Try refreshing this page."
end
