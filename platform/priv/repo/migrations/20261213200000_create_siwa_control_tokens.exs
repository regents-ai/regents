defmodule Regents.Repo.Migrations.CreateSiwaControlTokens do
  @moduledoc """
  Adds `siwa_control_tokens` in `regents_app` to share encrypted short-lived
  SIWA control tokens across Fly web machines while keeping raw tokens out of
  browsers, logs, and plaintext database columns.
  """

  use Ecto.Migration

  def up do
    create table(:siwa_control_tokens, primary_key: false) do
      add(:topic_digest, :binary, null: false, primary_key: true)
      add(:account_key, :text, null: false)
      add(:encrypted_token, :text, null: false)
      add(:expires_at, :utc_datetime_usec, null: false)

      add(:inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )

      add(:updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )
    end

    create index(:siwa_control_tokens, [:expires_at],
             name: "siwa_control_tokens_expires_at_index"
           )
  end

  def down do
    drop_if_exists(
      index(:siwa_control_tokens, [:expires_at], name: "siwa_control_tokens_expires_at_index")
    )

    drop(table(:siwa_control_tokens))
  end
end
