defmodule PlanfinBackend.Repo.Migrations.AddAppliedAtToPeriods do
  use Ecto.Migration

  # `applied_at`: when a goal that starts today was applied. Purchases of the
  # start day created before it are already out of the plan's "Livre" and do
  # not consume the goal (NULL = every purchase of the start day counts, like
  # scheduled or retroactive periods).
  #
  # Backfill: periods created on their own start day (in Brasília time) get
  # applied_at = inserted_at. Additive; down just drops the column.
  def up do
    alter table(:periods) do
      add :applied_at, :naive_datetime
    end

    flush()

    execute("""
    UPDATE periods
       SET applied_at = inserted_at
     WHERE start_date = ((inserted_at AT TIME ZONE 'UTC') AT TIME ZONE 'America/Sao_Paulo')::date
    """)
  end

  def down do
    alter table(:periods) do
      remove :applied_at
    end
  end
end
