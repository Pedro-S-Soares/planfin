defmodule PlanfinBackend.Repo.Migrations.CreateQuotaClosures do
  use Ecto.Migration

  # "Fechar cota" (CX-84): the user says a quota is done for one invoice (card)
  # or month. Additive only: existing quotas and purchases are not touched.
  def change do
    create table(:quota_closures, primary_key: false) do
      add :id, :uuid, primary_key: true

      add :quota_id, references(:recurring_bills, type: :uuid, on_delete: :delete_all),
        null: false

      # First day of the invoice month (card) or calendar month that was closed.
      add :month, :date, null: false
      # What the quota counts for in that month from now on: what was spent
      # when it was closed (at most its amount).
      add :amount, :decimal, precision: 12, scale: 2, null: false
      add :closed_at, :utc_datetime, null: false
      add :closed_by_id, references(:users, on_delete: :nilify_all)

      timestamps()
    end

    create unique_index(:quota_closures, [:quota_id, :month])
  end
end
