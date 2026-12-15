defmodule PlanfinBackend.Finance.Quotas do
  @moduledoc """
  Spending quotas: an amount planned for a kind of purchase (e.g. R$ 150 of car
  washes) and spent little by little.

  * **A quota belongs to an invoice**, not to a date. On a card, its month is the
    invoice month: purchases from that invoice's start to the eve of its closing.
    Off a card (a checking account), its month is the calendar month. A recurring
    quota (`once_month` nil) has one occurrence per invoice/month; a one-off quota
    only in `once_month`.
  * **Purchases choose their quota** (`expenses.quota_id`), in the entry sheet. A
    linked purchase stays outside the daily budget: the quota was already planned.
  * **Overspend hits the daily budget.** The part of a purchase beyond what is left
    in its quota counts in the daily allowance of the day it was made
    (`excess_between/3`, added by `BudgetDays` and `Periods` to the spent totals).
  * **Underspend goes to the next cycle.** The plan reserves a quota at its full
    value; what was not spent comes back once its invoice closes (see `CyclePlan`).
  * **A quota can be closed for one invoice/month** (`close/4`, "Fechar cota"):
    the user is done with it there. It then counts for what was spent when it
    was closed (`QuotaClosure.amount`), so the rest stops being reserved and is
    free money right away, not at the closing. A purchase linked to it after
    that is all excess: normal spending, out of the daily budget. Other months
    of a recurring quota are untouched; `reopen/3` undoes it.

  **Legacy quotas** (`per_invoice: false`, every quota created before this model)
  keep the old rule untouched: their month is the calendar month, their spending
  is every expense of their subcategory in it, and a new purchase of that
  subcategory goes outside the daily budget by itself. No excess reaches the
  daily budget. Editing one (saving its form) moves it to the invoice model; old
  purchases are never rewritten.
  """

  import Ecto.Query, warn: false

  alias PlanfinBackend.Repo
  alias PlanfinBackend.Expenses.Expense
  alias PlanfinBackend.Finance.{Account, Bills, Invoices, QuotaClosure, RecurringBill}

  @doc "Active quotas of the group in the invoice model, with account and subcategory."
  def list(group_id) do
    RecurringBill
    |> where(
      [b],
      b.group_id == ^group_id and b.active == true and b.kind == "quota" and b.per_invoice == true
    )
    |> order_by([b], asc: b.name)
    |> preload([:account, subcategory: :category])
    |> Repo.all()
  end

  def legacy?(%RecurringBill{per_invoice: per_invoice}), do: not per_invoice

  def card?(%RecurringBill{per_invoice: true, account: %Account{kind: "credit_card"}}), do: true
  def card?(_quota), do: false

  @doc "The invoice (card) or calendar month whose quota a purchase dated `date` uses."
  def month_for(%RecurringBill{} = quota, %Date{} = date) do
    if card?(quota),
      do: Invoices.month_for(quota.account, date),
      else: {date.year, date.month}
  end

  @doc "First and last purchase day of the quota's `month`."
  def window(%RecurringBill{} = quota, {year, mon} = month) do
    if card?(quota) do
      {Invoices.start_date(quota.account, month),
       Date.add(Invoices.closing_date(quota.account, month), -1)}
    else
      first = Date.new!(year, mon, 1)
      {first, Date.end_of_month(first)}
    end
  end

  @doc """
  Quotas with an occurrence in the month of a purchase dated `date`, closed
  ones included (`status/2` says which; the entry sheet hides them unless the
  purchase already uses one).
  """
  def open_for(group_id, %Date{} = date) do
    group_id |> list() |> Enum.filter(&Bills.exists_in?(&1, month_for(&1, date)))
  end

  @doc "What the purchases linked to the quota add up to in `month`."
  def spent(%RecurringBill{per_invoice: false} = quota, {year, mon}) do
    # Legacy rule: every expense of the subcategory in the calendar month.
    from = Date.new!(year, mon, 1)
    to = Date.end_of_month(from)

    Expense
    |> where(
      [e],
      e.group_id == ^quota.group_id and e.subcategory_id == ^quota.subcategory_id and
        e.type == "expense" and e.date >= ^from and e.date <= ^to
    )
    |> select([e], sum(e.amount))
    |> Repo.one()
    |> Kernel.||(Decimal.new("0"))
  end

  def spent(%RecurringBill{} = quota, month) do
    {from, to} = window(quota, month)

    Expense
    |> where(
      [e],
      e.quota_id == ^quota.id and e.type == "expense" and e.date >= ^from and e.date <= ^to
    )
    |> select([e], sum(e.amount))
    |> Repo.one()
    |> Kernel.||(Decimal.new("0"))
  end

  @doc """
  The quota in `month`: planned (its amount), what it counts for (`counted`:
  its amount, or what was spent when it was closed), spent, what is left and
  what went beyond it. A closed quota has nothing left and `left_over` is what
  closing it freed.
  """
  def status(%RecurringBill{} = quota, month) do
    spent = spent(quota, month)
    {from, to} = window(quota, month)
    closure = closure(quota, month)
    counted = if closure, do: closure.amount, else: quota.amount

    %{
      quota: quota,
      month: month,
      planned: quota.amount,
      counted: counted,
      spent: spent,
      remaining: Decimal.max(Decimal.sub(counted, spent), zero()),
      excess: Decimal.max(Decimal.sub(spent, counted), zero()),
      closed: closure != nil,
      closed_at: closure && closure.closed_at,
      left_over: Decimal.max(Decimal.sub(quota.amount, counted), zero()),
      starts_on: from,
      ends_on: to
    }
  end

  @doc "The closure of the quota in `month`, if it was closed there."
  def closure(%RecurringBill{id: id}, month),
    do: Repo.get_by(QuotaClosure, quota_id: id, month: first_day(month))

  @doc """
  Closes the quota for the invoice/month `month`: from now on it counts for
  what was spent in it (at most its amount) and the rest is no longer
  reserved. Only invoice-model quotas with an occurrence in `month`.
  """
  def close(group_id, user_id, quota_id, month) do
    with {:ok, quota} <- fetch_quota(group_id, quota_id),
         true <- Bills.exists_in?(quota, month) || {:error, :not_in_month} do
      %QuotaClosure{}
      |> QuotaClosure.changeset(%{
        quota_id: quota.id,
        month: first_day(month),
        amount: Decimal.min(quota.amount, spent(quota, month)),
        closed_at: DateTime.utc_now() |> DateTime.truncate(:second),
        closed_by_id: user_id
      })
      |> Repo.insert()
      |> case do
        {:ok, _closure} -> {:ok, quota}
        {:error, %Ecto.Changeset{}} -> {:error, :already_closed}
      end
    end
  end

  @doc "Reopens the quota in `month`: it is reserved at its full value again."
  def reopen(group_id, quota_id, month) do
    with {:ok, quota} <- fetch_quota(group_id, quota_id) do
      QuotaClosure
      |> where([c], c.quota_id == ^quota.id and c.month == ^first_day(month))
      |> Repo.delete_all()

      {:ok, quota}
    end
  end

  defp fetch_quota(group_id, quota_id) do
    RecurringBill
    |> where(
      [b],
      b.id == ^quota_id and b.group_id == ^group_id and b.kind == "quota" and b.active == true and
        b.per_invoice == true
    )
    |> preload([:account, subcategory: :category])
    |> Repo.one()
    |> case do
      nil -> {:error, :quota_not_found}
      quota -> {:ok, quota}
    end
  end

  defp first_day({year, mon}), do: Date.new!(year, mon, 1)

  defp zero, do: Decimal.new("0")

  @doc """
  Part of the group's quota purchases dated from `from` to `to` that went beyond
  their quota. Purchases fill a quota in date order (then by when they were
  typed): the one that crosses the limit counts only its excess, the next ones
  count whole. A closed quota's limit is what it counts for once closed, so
  what is linked to it afterwards is all excess. This money comes out of the
  daily budget. A linked purchase that
  already counts in the budget (one from before the quota was converted) fills
  the quota but adds no excess: it is in the daily budget once already.
  """
  def excess_between(group_id, %Date{} = from, %Date{} = to, since \\ nil) do
    # A quota month spans at most a month, so the purchases before `from` that
    # share a month with one in the range are within the 40 days before it.
    lookback = Date.add(from, -40)

    purchases = linked_purchases(group_id, lookback, to)
    limits = closed_limits(Enum.map(purchases, fn {_e, quota} -> quota.id end))

    purchases
    |> Enum.group_by(fn {expense, quota} -> {quota.id, month_for(quota, expense.date)} end)
    |> Enum.flat_map(fn {{quota_id, month} = _key, [{_e, quota} | _] = purchases} ->
      excess_per_purchase(purchases, Map.get(limits, {quota_id, month}, quota.amount))
    end)
    |> Enum.filter(fn {expense, _excess} ->
      not expense.counts_in_budget and in_range?(expense.date, from, to) and
        created_since?(expense, from, since)
    end)
    |> Enum.reduce(Decimal.new("0"), fn {_expense, excess}, acc -> Decimal.add(acc, excess) end)
  end

  # The purchases dated `from` made before `since` are not counted.
  defp created_since?(_expense, _from, nil), do: true

  defp created_since?(expense, from, since),
    do: expense.date != from or NaiveDateTime.compare(expense.inserted_at, since) != :lt

  defp linked_purchases(group_id, from, to) do
    Expense
    |> join(:inner, [e], q in RecurringBill, on: q.id == e.quota_id)
    |> where(
      [e, q],
      e.group_id == ^group_id and e.type == "expense" and e.date >= ^from and e.date <= ^to and
        q.active == true and q.kind == "quota" and q.per_invoice == true
    )
    |> select([e, q], {e, q})
    |> Repo.all()
    |> Enum.map(fn {e, q} -> {e, Repo.preload(q, :account)} end)
  end

  # What each closed quota counts for, by {quota_id, month}.
  defp closed_limits([]), do: %{}

  defp closed_limits(quota_ids) do
    QuotaClosure
    |> where([c], c.quota_id in ^Enum.uniq(quota_ids))
    |> Repo.all()
    |> Map.new(fn c -> {{c.quota_id, {c.month.year, c.month.month}}, c.amount} end)
  end

  defp excess_per_purchase(purchases, limit) do
    purchases
    |> Enum.sort_by(fn {e, _q} -> {Date.to_gregorian_days(e.date), e.inserted_at, e.id} end)
    |> Enum.map_reduce(Decimal.new("0"), fn {e, _q}, used ->
      before = Decimal.max(Decimal.sub(limit, used), Decimal.new("0"))
      excess = Decimal.max(Decimal.sub(e.amount, before), Decimal.new("0"))
      {{e, excess}, Decimal.add(used, e.amount)}
    end)
    |> elem(0)
  end

  @doc "Whether `quota_id` is an active invoice-model quota of the group."
  def valid?(_group_id, nil), do: true

  def valid?(group_id, quota_id) do
    RecurringBill
    |> where(
      [b],
      b.id == ^quota_id and b.group_id == ^group_id and b.kind == "quota" and b.active == true and
        b.per_invoice == true
    )
    |> Repo.exists?()
  end

  @doc """
  Whether an expense in `subcategory_id` falls in a legacy quota of the group:
  such purchases keep going outside the daily budget by themselves, as before.
  """
  def legacy_subcategory?(_group_id, nil), do: false

  def legacy_subcategory?(group_id, subcategory_id) do
    RecurringBill
    |> where(
      [b],
      b.group_id == ^group_id and b.active == true and b.kind == "quota" and
        b.per_invoice == false and b.subcategory_id == ^subcategory_id
    )
    |> Repo.exists?()
  end

  defp in_range?(date, from, to),
    do: Date.compare(date, from) != :lt and Date.compare(date, to) != :gt
end
