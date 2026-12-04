defmodule PlanfinBackend.Finance.Overspend do
  @moduledoc """
  Spending kept outside the daily budget that still reaches it: what the
  quotas spent beyond their amount (`Quotas.excess_between/3`) and what the
  meal voucher purchases spent beyond the voucher balance
  (`Benefits.excess_between/3`).
  """

  alias PlanfinBackend.Finance.{Benefits, Quotas}

  def between(group_id, %Date{} = from, %Date{} = to) do
    Decimal.add(
      Quotas.excess_between(group_id, from, to),
      Benefits.excess_between(group_id, from, to)
    )
  end
end
