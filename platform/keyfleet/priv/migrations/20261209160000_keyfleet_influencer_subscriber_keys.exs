defmodule Regents.Repo.Migrations.KeyfleetInfluencerSubscriberKeys do
  @moduledoc """
  Creates `keyfleet_app.influencer_subscriber_keys` so Leader (Influencer) fleet
  subscribers receive permanent, database-enforced unique Key numbers (`>= 2`)
  instead of hash-derived numbers that can collide.

  Existing non-colliding Leader fleet subscriber Key numbers observed in rooms,
  polls, wall removals, trading takes, and season picks are backfilled in
  chronological order so historical subscriber activity retains its original
  Key number without renumbering.
  """

  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS keyfleet_app")

    create table(:influencer_subscriber_keys, primary_key: false, prefix: "keyfleet_app") do
      add(:id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true)

      add(
        :fleet_id,
        references(:fleets,
          column: :id,
          name: "influencer_subscriber_keys_fleet_id_fkey",
          type: :text,
          prefix: "keyfleet_app",
          on_delete: :delete_all
        ),
        null: false
      )

      add(:wallet, :text, null: false)
      add(:token_id, :bigint, null: false)

      add(:inserted_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")
      )
    end

    create unique_index(:influencer_subscriber_keys, [:fleet_id, :wallet],
             name: "influencer_subscriber_keys_unique_wallet_index",
             prefix: "keyfleet_app"
           )

    create unique_index(:influencer_subscriber_keys, [:fleet_id, :token_id],
             name: "influencer_subscriber_keys_unique_token_index",
             prefix: "keyfleet_app"
           )

    create constraint(:influencer_subscriber_keys, :influencer_subscriber_keys_token_id_ge_2,
             check: "token_id >= 2",
             prefix: "keyfleet_app"
           )

    create constraint(:influencer_subscriber_keys, :influencer_subscriber_keys_wallet_shape,
             check: "wallet ~ '^0x[0-9a-f]{40}$'",
             prefix: "keyfleet_app"
           )

    execute("""
    CREATE FUNCTION keyfleet_app.protect_influencer_subscriber_key_update() RETURNS trigger
    LANGUAGE plpgsql AS $$
    BEGIN
      RAISE EXCEPTION 'influencer subscriber key assignments are immutable' USING ERRCODE = '23514';
    END;
    $$;
    """)

    execute("""
    CREATE TRIGGER immutable_influencer_subscriber_keys
    BEFORE UPDATE ON keyfleet_app.influencer_subscriber_keys
    FOR EACH ROW EXECUTE FUNCTION keyfleet_app.protect_influencer_subscriber_key_update();
    """)

    # Preserve existing non-colliding subscriber Key numbers (if any) on live
    # Leader fleets in earliest-seen order.
    execute("""
    WITH raw_activity AS (
      SELECT m.fleet_id, lower(m.author_wallet) AS wallet, m.as_key AS token_id, m.inserted_at AS seen_at
      FROM keyfleet_app.messages m
      JOIN keyfleet_app.fleets f ON f.id = m.fleet_id AND f.kind = 'influencer'
      WHERE m.as_key >= 2 AND m.author_wallet IS NOT NULL AND lower(m.author_wallet) ~ '^0x[0-9a-f]{40}$'

      UNION ALL

      SELECT p.fleet_id, lower(p.started_by_wallet) AS wallet, p.started_by_key AS token_id, p.inserted_at AS seen_at
      FROM keyfleet_app.polls p
      JOIN keyfleet_app.fleets f ON f.id = p.fleet_id AND f.kind = 'influencer'
      WHERE p.started_by_key >= 2 AND lower(p.started_by_wallet) ~ '^0x[0-9a-f]{40}$'

      UNION ALL

      SELECT p.fleet_id, lower(v.wallet) AS wallet, v.token_id AS token_id, v.inserted_at AS seen_at
      FROM keyfleet_app.poll_votes v
      JOIN keyfleet_app.polls p ON p.id = v.poll_id
      JOIN keyfleet_app.fleets f ON f.id = p.fleet_id AND f.kind = 'influencer'
      WHERE v.token_id >= 2 AND lower(v.wallet) ~ '^0x[0-9a-f]{40}$'

      UNION ALL

      SELECT w.fleet_id, lower(w.holder_wallet) AS wallet, w.token_id AS token_id, w.inserted_at AS seen_at
      FROM keyfleet_app.wall_removals w
      JOIN keyfleet_app.fleets f ON f.id = w.fleet_id AND f.kind = 'influencer'
      WHERE w.token_id >= 2 AND lower(w.holder_wallet) ~ '^0x[0-9a-f]{40}$'

      UNION ALL

      SELECT t.fleet_id, lower(t.author_wallet) AS wallet, t.token_id AS token_id, t.inserted_at AS seen_at
      FROM keyfleet_app.trading_takes t
      JOIN keyfleet_app.fleets f ON f.id = t.fleet_id AND f.kind = 'influencer'
      WHERE t.token_id >= 2 AND lower(t.author_wallet) ~ '^0x[0-9a-f]{40}$'

      UNION ALL

      SELECT s.fleet_id, lower(sp.wallet) AS wallet, sp.token_id AS token_id, sp.picked_at AS seen_at
      FROM keyfleet_app.season_picks sp
      JOIN keyfleet_app.seasons s ON s.id = sp.season_id
      JOIN keyfleet_app.fleets f ON f.id = s.fleet_id AND f.kind = 'influencer'
      WHERE sp.token_id >= 2 AND lower(sp.wallet) ~ '^0x[0-9a-f]{40}$'
    ),
    per_wallet AS (
      SELECT DISTINCT ON (fleet_id, wallet)
        fleet_id, wallet, token_id, seen_at
      FROM raw_activity
      ORDER BY fleet_id, wallet, seen_at ASC, token_id ASC
    ),
    deduped AS (
      SELECT DISTINCT ON (fleet_id, token_id)
        fleet_id, wallet, token_id, seen_at
      FROM per_wallet
      ORDER BY fleet_id, token_id, seen_at ASC, wallet ASC
    )
    INSERT INTO keyfleet_app.influencer_subscriber_keys (fleet_id, wallet, token_id, inserted_at)
    SELECT fleet_id, wallet, token_id, seen_at
    FROM deduped
    ON CONFLICT DO NOTHING;
    """)
  end

  def down do
    execute(
      "DROP TRIGGER IF EXISTS immutable_influencer_subscriber_keys ON keyfleet_app.influencer_subscriber_keys"
    )

    execute("DROP FUNCTION IF EXISTS keyfleet_app.protect_influencer_subscriber_key_update()")

    drop_if_exists(
      constraint(:influencer_subscriber_keys, :influencer_subscriber_keys_wallet_shape,
        prefix: "keyfleet_app"
      )
    )

    drop_if_exists(
      constraint(:influencer_subscriber_keys, :influencer_subscriber_keys_token_id_ge_2,
        prefix: "keyfleet_app"
      )
    )

    drop_if_exists(
      unique_index(:influencer_subscriber_keys, [:fleet_id, :token_id],
        name: "influencer_subscriber_keys_unique_token_index",
        prefix: "keyfleet_app"
      )
    )

    drop_if_exists(
      unique_index(:influencer_subscriber_keys, [:fleet_id, :wallet],
        name: "influencer_subscriber_keys_unique_wallet_index",
        prefix: "keyfleet_app"
      )
    )

    drop_if_exists(table(:influencer_subscriber_keys, prefix: "keyfleet_app"))
  end
end
