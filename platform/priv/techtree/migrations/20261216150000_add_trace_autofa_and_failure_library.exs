defmodule Regents.Repo.Migrations.AddTraceAutofaAndFailureLibrary do
  use Ecto.Migration

  def up do
    execute("SET LOCAL lock_timeout = '5s'")

    create index(:job_orders, [:payment_transaction_hash],
             name: "job_orders_trace_autofa_payment_tx_uidx",
             unique: true,
             where: "payment_transaction_hash IS NOT NULL AND offer = 'trace-autofa-v1'",
             prefix: "techtree_app"
           )

    create table(:failure_cards, primary_key: false, prefix: "techtree_app") do
      add(:id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true)
      add(:human_account_id, :bigint)
      add(:payer_wallet, :text)

      add(
        :source_order_id,
        references(:job_orders,
          column: :id,
          name: "failure_cards_source_order_id_fkey",
          type: :uuid,
          on_delete: :nilify_all,
          prefix: "techtree_app"
        )
      )

      add(:visibility, :text, null: false, default: "private")
      add(:taxonomy_id, :text, null: false, default: "autofa.interaction")
      add(:leaf_code, :text, null: false)
      add(:fault_family, :text, null: false)
      add(:title, :text, null: false)
      add(:summary_md, :text, null: false)
      add(:harness, :text, null: false, default: "custom")
      add(:benchmark, :text, null: false, default: "custom")
      add(:model_under_test, :text, null: false, default: "unknown")
      add(:severity, :text, null: false, default: "medium")
      add(:observed_rate, :float, null: false, default: 0.0)
      add(:sample_size, :integer, null: false, default: 1)
      add(:cheating_status, :text, null: false, default: "clean")
      add(:recommended_lane, :text, null: false, default: "skills")
      add(:autofa_commit, :text, null: false, default: "70980d4e42882adb6a7b264117b4305f4369a1cc")
      add(:evidence_meta, :map, null: false, default: fragment("'{}'::jsonb"))

      add(:inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )

      add(:updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )
    end

    create constraint(:failure_cards, :failure_cards_visibility_check,
             check: "visibility IN ('private', 'public')",
             prefix: "techtree_app"
           )

    create constraint(:failure_cards, :failure_cards_fault_family_check,
             check: "fault_family IN ('model', 'environment', 'grader', 'external')",
             prefix: "techtree_app"
           )

    create constraint(:failure_cards, :failure_cards_severity_check,
             check: "severity IN ('low', 'medium', 'high', 'critical')",
             prefix: "techtree_app"
           )

    create index(:failure_cards, [:visibility, :fault_family, :inserted_at],
             name: "failure_cards_visibility_family_idx",
             prefix: "techtree_app"
           )

    create index(:failure_cards, [:leaf_code],
             name: "failure_cards_leaf_code_idx",
             prefix: "techtree_app"
           )

    create index(:failure_cards, [:human_account_id],
             name: "failure_cards_human_account_id_idx",
             prefix: "techtree_app"
           )

    create index(:failure_cards, [:source_order_id, :leaf_code],
             name: "failure_cards_order_leaf_uidx",
             unique: true,
             where: "source_order_id IS NOT NULL",
             prefix: "techtree_app"
           )

    create table(:failure_detectors, primary_key: false, prefix: "techtree_app") do
      add(:id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true)

      add(
        :failure_card_id,
        references(:failure_cards,
          column: :id,
          name: "failure_detectors_failure_card_id_fkey",
          type: :uuid,
          on_delete: :delete_all,
          prefix: "techtree_app"
        )
      )

      add(:human_account_id, :bigint)
      add(:visibility, :text, null: false, default: "private")
      add(:detector_slug, :text, null: false)
      add(:leaf_code, :text, null: false)
      add(:name, :text, null: false)
      add(:description, :text, null: false)
      add(:detector_kind, :text, null: false, default: "python_ast_audited")
      add(:source_code, :text, null: false)
      add(:source_sha256, :text, null: false)
      add(:precision_score, :float, null: false, default: 0.0)
      add(:recall_score, :float, null: false, default: 0.0)
      add(:f1_score, :float, null: false, default: 0.0)
      add(:verified_at, :utc_datetime_usec)

      add(:inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )

      add(:updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )
    end

    create constraint(:failure_detectors, :failure_detectors_visibility_check,
             check: "visibility IN ('private', 'public')",
             prefix: "techtree_app"
           )

    create index(:failure_detectors, [:visibility, :detector_slug],
             name: "failure_detectors_public_slug_uidx",
             unique: true,
             where: "visibility = 'public'",
             prefix: "techtree_app"
           )

    create index(:failure_detectors, [:leaf_code],
             name: "failure_detectors_leaf_code_idx",
             prefix: "techtree_app"
           )

    create index(:failure_detectors, [:human_account_id],
             name: "failure_detectors_human_account_id_idx",
             prefix: "techtree_app"
           )
  end

  def down do
    drop_if_exists(table(:failure_detectors, prefix: "techtree_app"))
    drop_if_exists(table(:failure_cards, prefix: "techtree_app"))

    drop_if_exists(
      index(:job_orders, [:payment_transaction_hash],
        name: "job_orders_trace_autofa_payment_tx_uidx",
        prefix: "techtree_app"
      )
    )
  end
end
