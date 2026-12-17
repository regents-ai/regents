defmodule Regents.Repo.Migrations.KeyfleetBootstrapPersonalRooms do
  use Ecto.Migration

  # Fleet creation now opens the standard rooms. Give existing personal fleets
  # the same rooms, preserving anything their owners have already created.
  def up do
    execute("""
    INSERT INTO keyfleet_app.rooms (fleet_id, slug, name, kind)
    SELECT f.id, r.slug, r.name, r.kind
    FROM keyfleet_app.fleets f
    CROSS JOIN (VALUES
      ('welcome', 'Welcome and intros', 'fixed'), ('general', 'Public', 'fixed'),
      ('people', 'People and agents', 'fixed'), ('business', 'Business', 'fixed'),
      ('voting', 'Voting', 'fixed'), ('coding', 'Coding', 'fixed'),
      ('open-1', 'Open room 1', 'open'), ('open-2', 'Open room 2', 'open'),
      ('open-3', 'Open room 3', 'open'), ('open-4', 'Open room 4', 'open'),
      ('open-5', 'Open room 5', 'open')
    ) AS r(slug, name, kind)
    WHERE f.kind = 'personal' AND f.archived_at IS NULL
    ON CONFLICT DO NOTHING
    """)
  end

  # Rooms may already contain conversations at rollback time.
  def down, do: :ok
end
