defmodule PlanfinBackend.Finance.QuotaClosure do
  @moduledoc """
  A spending quota closed for one invoice (card) or month (`month`, its first
  day): the user is done with it there. From then on the quota counts for
  `amount` in that month (what was spent when it was closed, at most the
  quota's value) instead of its full value, so the rest stops being reserved.
  Other months of a recurring quota are not affected. Deleting it reopens the
  quota.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "quota_closures" do
    field :month, :date
    field :amount, :decimal
    field :closed_at, :utc_datetime

    belongs_to :quota, PlanfinBackend.Finance.RecurringBill
    belongs_to :closed_by, PlanfinBackend.Accounts.User, type: :id

    timestamps()
  end

  def changeset(closure, attrs) do
    closure
    |> cast(attrs, [:quota_id, :month, :amount, :closed_at, :closed_by_id])
    |> validate_required([:quota_id, :month, :amount, :closed_at])
    |> validate_number(:amount, greater_than_or_equal_to: 0)
    |> unique_constraint([:quota_id, :month])
  end
end
