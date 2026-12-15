defmodule PlanfinBackend.Finance.Overspend do
  @moduledoc """
  Spending kept outside the daily budget that still reaches it: what the
  quotas spent beyond their amount (`Quotas.excess_between/3`) and what the
  meal voucher purchases spent beyond the voucher balance
  (`Benefits.excess_between/3`).
  """

  alias PlanfinBackend.Finance.{Benefits, Quotas}

  # `since`: only the purchases dated `from` that were created at or after it
  # count (a goal applied that day; see `BudgetDays.counted_since/2`).
  def between(group_id, %Date{} = from, %Date{} = to, since \\ nil) do
    Decimal.add(
      Quotas.excess_between(group_id, from, to, since),
      Benefits.excess_between(group_id, from, to, since)
    )
  end
end
