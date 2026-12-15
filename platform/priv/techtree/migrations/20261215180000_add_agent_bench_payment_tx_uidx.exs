defmodule Regents.Repo.Migrations.AddAgentBenchPaymentTxUidx do
  use Ecto.Migration

  def up do
    execute("SET LOCAL lock_timeout = '5s'")

    create index(:job_orders, [:payment_transaction_hash],
             name: "job_orders_agent_bench_payment_tx_uidx",
             unique: true,
             where: "payment_transaction_hash IS NOT NULL AND offer = 'personal-agent-bench-v1'",
             prefix: "techtree_app"
           )
  end

  def down do
    drop_if_exists(
      index(:job_orders, [:payment_transaction_hash],
        name: "job_orders_agent_bench_payment_tx_uidx",
        prefix: "techtree_app"
      )
    )
  end
end
