defmodule Mix.Tasks.Regents.Techtree.ReplayStripeWebhooks do
  @moduledoc """
  Replays quarantined Techtree Stripe webhooks (after rotating
  `TECHTREE_STRIPE_WEBHOOK_SECRET`) and/or dead-lettered `StripeNoticeWorker`
  Oban jobs.

      mix regents.techtree.replay_stripe_webhooks --dry-run
      mix regents.techtree.replay_stripe_webhooks --mode quarantine
      mix regents.techtree.replay_stripe_webhooks --mode dlq --limit 200 --include-cancelled

  On a Fly deployment, run via `Regents.Release.replay_techtree_webhooks/1`:

      /app/bin/regents eval 'Regents.Release.replay_techtree_webhooks(mode: :all, dry_run: true)'
  """

  use Boundary, classify_to: Regents.Release
  use Mix.Task

  alias Regents.Techtree.Billing.WebhookQuarantine

  @shortdoc "Replays quarantined Techtree Stripe webhooks and dead-lettered NoticeWorker jobs"
  @requirements ["app.config"]

  @switches [
    mode: :string,
    limit: :integer,
    dry_run: :boolean,
    include_cancelled: :boolean,
    source: :string
  ]

  @impl Mix.Task
  def run(args) do
    {parsed, rest, invalid} = OptionParser.parse(args, strict: @switches)

    if invalid != [] or rest != [] do
      Mix.raise(
        "Usage: mix regents.techtree.replay_stripe_webhooks [--mode all|quarantine|dlq] [--limit N] [--dry-run] [--include-cancelled] [--source techtree_stripe]"
      )
    end

    mode = parse_mode!(Keyword.get(parsed, :mode, "all"))
    opts = Keyword.put(parsed, :mode, mode)

    {:ok, result, _apps} =
      Ecto.Migrator.with_repo(Regents.Repo, fn _repo ->
        with_idle_oban(fn ->
          %{
            quarantine:
              if(mode in [:all, :quarantine],
                do: WebhookQuarantine.replay_quarantine(opts),
                else: :skipped
              ),
            dead_letters:
              if(mode in [:all, :dlq],
                do: WebhookQuarantine.replay_dead_letters(opts),
                else: :skipped
              )
          }
        end)
      end)

    Mix.shell().info("""
    quarantine:   #{inspect(result.quarantine)}
    dead_letters: #{inspect(result.dead_letters)}
    """)
  end

  defp parse_mode!("all"), do: :all
  defp parse_mode!("quarantine"), do: :quarantine
  defp parse_mode!("dlq"), do: :dlq

  defp parse_mode!(other),
    do: Mix.raise("Unknown --mode #{inspect(other)}; use all, quarantine, or dlq")

  defp with_idle_oban(fun) do
    {:ok, _started} = Application.ensure_all_started(:oban)

    case Oban.Registry.whereis(Oban) do
      pid when is_pid(pid) ->
        fun.()

      nil ->
        oban_opts =
          :regents
          |> Application.fetch_env!(Oban)
          |> Keyword.drop([:cron, :pruner, :lifeline])
          |> Keyword.merge(queues: false, plugins: false)

        {:ok, pid} = Oban.start_link(oban_opts)

        try do
          fun.()
        after
          Supervisor.stop(pid)
        end
    end
  end
end
