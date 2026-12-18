defmodule Regents.Repo.Migrations.KeyfleetActivatePersonalInfluencerGeneralProjects do
  use Ecto.Migration

  # Personal (`pf_*`) and Influencer (`inf_*`) fleets only mint Key #1 at launch,
  # so their default `general` project must start active under Key #1 rather than
  # archived under legacy Classic Key #3. Repair untouched legacy rows safely
  # without disturbing any fleet where Key #1 already holds another active project.
  def up do
    execute("""
    UPDATE keyfleet_app.projects p
    SET key = 1, state = 'active'
    WHERE (p.fleet_id LIKE 'pf_%' OR p.fleet_id LIKE 'inf_%')
      AND p.name = 'general'
      AND p.key = 3
      AND p.state = 'archived'
      AND NOT EXISTS (
        SELECT 1
        FROM keyfleet_app.projects other
        WHERE other.fleet_id = p.fleet_id
          AND other.key = 1
          AND other.state = 'active'
      )
    """)
  end

  # Active `general` projects may already hold workspace work at rollback time.
  def down, do: :ok
end
