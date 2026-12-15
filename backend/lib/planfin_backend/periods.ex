defmodule PlanfinBackend.Periods do
  @moduledoc """
  The Periods context. Periods are scoped by group.
  """

  import Ecto.Query, warn: false
  alias PlanfinBackend.Repo

  alias PlanfinBackend.Periods.{Period, BudgetDay}
  alias PlanfinBackend.Expenses.Expense

  @doc """
  Creates a period for the given group.

  When `start_date` is today or in the future, creates a single BudgetDay for
  `start_date` with carryover=0.

  When `start_date` is in the past, retroactively generates BudgetDays for every
  day from `start_date` up to `min(end_date, today)`. Carryover is calculated
  sequentially:

    carryover(day_N) = max(0, daily_limit + carryover(day_N-1) - total_spent(day_N-1))

  The first day (start_date) always has carryover=0.

  All inserts happen inside a transaction. If a BudgetDay for a given
  (period_id, date) already exists it is skipped (on_conflict: :nothing).

  Multiple active periods per group are allowed.
  """
  def create_period(group_id, attrs, today \\ Date.utc_today()) do
    Repo.transaction(fn ->
      with {:ok, period} <- insert_period(group_id, attrs, today),
           :ok <- generate_budget_days(period, today) do
        period
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp insert_period(group_id, attrs, today) do
    %Period{}
    |> Period.changeset(attrs |> Map.put(:group_id, group_id) |> put_applied_at(today))
    |> Repo.insert()
  end

  # A goal applied on its own start day only counts the purchases made after
  # it: the ones before are already out of the plan's "Livre". Scheduled and
  # retroactive periods count every purchase of their days.
  defp put_applied_at(attrs, today) do
    start_date = Map.get(attrs, :start_date)

    if start_date == today and Map.get(attrs, :status, "active") == "active",
      do: Map.put_new(attrs, :applied_at, NaiveDateTime.utc_now(:second)),
      else: attrs
  end

  # Generates BudgetDays from start_date up to min(end_date, today).
  #
  # - start_date today or in the future  → create a single BudgetDay for start_date
  # - start_date in the past             → create BudgetDays for every day from
  #                                        start_date to min(end_date, today),
  #                                        computing carryover sequentially
  defp generate_budget_days(period, today) do
    cmp = Date.compare(period.start_date, today)

    if cmp == :gt do
      # start_date is in the future — create exactly one BudgetDay for start_date
      insert_budget_day_if_missing(period, period.start_date, Decimal.new("0"))
      |> case do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      # start_date is today or in the past — generate all days up to min(end_date, today)
      last_day = earlier_date(period.end_date, today)
      dates = Date.range(period.start_date, last_day)

      Enum.reduce_while(dates, {Decimal.new("0"), :ok}, fn date, {carryover, _} ->
        case insert_budget_day_if_missing(period, date, carryover) do
          {:ok, _} ->
            next_carryover = compute_next_carryover(period, date, carryover)
            {:cont, {next_carryover, :ok}}

          {:error, reason} ->
            {:halt, {Decimal.new("0"), {:error, reason}}}
        end
      end)
      |> elem(1)
    end
  end

  # Inserts a BudgetDay for (period_id, date) if none exists yet.
  defp insert_budget_day_if_missing(period, date, carryover) do
    %BudgetDay{}
    |> BudgetDay.changeset(%{
      period_id: period.id,
      date: date,
      daily_limit: period.daily_limit,
      carryover: carryover
    })
    |> Repo.insert(on_conflict: :nothing, conflict_target: [:period_id, :date])
  end

  # carryover for the NEXT day = max(0, daily_limit + current_carryover - spent_today)
  defp compute_next_carryover(period, date, current_carryover) do
    total_spent = get_total_spent_for_day(period.group_id, date)

    raw =
      period.daily_limit
      |> Decimal.add(current_carryover)
      |> Decimal.sub(total_spent)

    if Decimal.compare(raw, Decimal.new("0")) == :lt do
      Decimal.new("0")
    else
      raw
    end
  end

  defp get_total_spent_for_day(group_id, date) do
    base_query =
      Expense.in_budget()
      |> where([e], e.group_id == ^group_id and e.date == ^date and e.is_extra == false)

    total_expenses =
      base_query
      |> where([e], e.type == "expense")
      |> select([e], sum(e.amount))
      |> Repo.one()

    total_income =
      base_query
      |> where([e], e.type == "income")
      |> select([e], sum(e.amount))
      |> Repo.one()

    (total_expenses || Decimal.new("0"))
    |> Decimal.sub(total_income || Decimal.new("0"))
    |> Decimal.add(PlanfinBackend.Finance.Overspend.between(group_id, date, date))
  end

  # Returns the earlier of two dates.
  defp earlier_date(date_a, date_b) do
    if Date.compare(date_a, date_b) == :lt, do: date_a, else: date_b
  end

  @doc """
  Returns `{:ok, period}` with budget_days preloaded if the group has an active
  period, or `{:ok, nil}` otherwise.
  """
  def get_active_period(group_id, today \\ Date.utc_today()) do
    activate_scheduled(group_id, today)

    period =
      Period
      |> where([p], p.group_id == ^group_id and p.status == "active")
      |> order_by([p], desc: p.inserted_at)
      |> limit(1)
      |> preload(:budget_days)
      |> Repo.one()

    {:ok, period}
  end

  def preload_budget_days(period), do: {:ok, Repo.preload(period, :budget_days)}

  @doc """
  Returns `{:ok, period}` if the period belongs to the group, or
  `{:error, :not_found}` otherwise.
  """
  def get_period(group_id, period_id) do
    case Repo.get_by(Period, id: period_id, group_id: group_id) do
      nil -> {:error, :not_found}
      period -> {:ok, period}
    end
  end

  @doc """
  Updates the dates, daily_limit and/or total_budget of a period.

  When the dates or the daily limit change and no `total_budget` is given, the
  total is recomputed keeping the period's extra (gordura): the part of the
  old total beyond `daily_limit × days`. Budget days outside the new range
  are removed and the missing ones up to `today` are generated.

  Returns `{:ok, period}` or `{:error, changeset}`.
  """
  def update_period(%Period{} = period, attrs, today \\ Date.utc_today()) do
    attrs = period |> keep_extra_when_reshaped(attrs) |> drop_applied_at_when_moved(period)

    Repo.transaction(fn ->
      case period |> Period.update_changeset(attrs) |> Repo.update() do
        {:ok, updated} ->
          BudgetDay
          |> where(
            [bd],
            bd.period_id == ^updated.id and
              (bd.date < ^updated.start_date or bd.date > ^updated.end_date)
          )
          |> Repo.delete_all()

          case generate_budget_days(updated, today) do
            :ok -> updated
            {:error, reason} -> Repo.rollback(reason)
          end

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  # The cutoff belongs to the start day it was applied on.
  defp drop_applied_at_when_moved(attrs, period) do
    case Map.fetch(attrs, :start_date) do
      {:ok, start} when start != period.start_date -> Map.put(attrs, :applied_at, nil)
      _ -> attrs
    end
  end

  defp keep_extra_when_reshaped(period, attrs) do
    reshaped? = Enum.any?([:start_date, :end_date, :daily_limit], &Map.has_key?(attrs, &1))

    if reshaped? and not Map.has_key?(attrs, :total_budget) do
      old_days = Date.diff(period.end_date, period.start_date) + 1
      old_base = Decimal.mult(period.daily_limit, Decimal.new(old_days))
      extra = Decimal.max(Decimal.sub(period.total_budget, old_base), Decimal.new("0"))

      start_date = Map.get(attrs, :start_date, period.start_date)
      end_date = Map.get(attrs, :end_date, period.end_date)
      daily = Map.get(attrs, :daily_limit, period.daily_limit)
      days = Date.diff(end_date, start_date) + 1

      if days >= 1,
        do:
          Map.put(
            attrs,
            :total_budget,
            Decimal.add(Decimal.mult(daily, Decimal.new(days)), extra)
          ),
        else: attrs
    else
      attrs
    end
  end

  @doc """
  Closes a period by setting its status to "closed".
  """
  def close_period(%Period{} = period) do
    period
    |> Period.changeset(%{status: "closed"})
    |> Repo.update()
  end

  @doc """
  Abandons a period by setting its status to "abandoned".
  """
  def abandon_period(%Period{} = period) do
    period
    |> Period.changeset(%{status: "abandoned"})
    |> Repo.update()
  end

  @doc """
  Returns a summary map for a period with:
  - `total_budgeted`: daily_limit * number of days in the period
  - `total_spent`: sum of all expenses for the period
  - `difference`: total_budgeted - total_spent
  - `days_count`: number of days in the period
  """
  def get_period_summary(%Period{} = period) do
    days_count = Date.diff(period.end_date, period.start_date) + 1

    total_budgeted =
      Decimal.mult(period.daily_limit, Decimal.new(days_count))

    total_spent = get_total_spent(period)

    difference = Decimal.sub(total_budgeted, total_spent)

    %{
      total_budgeted: total_budgeted,
      total_spent: total_spent,
      difference: difference,
      days_count: days_count
    }
  end

  defp get_total_spent(%Period{} = period) do
    base_query =
      Expense.in_budget()
      |> where(
        [e],
        e.group_id == ^period.group_id and
          e.date >= ^period.start_date and
          e.date <= ^period.end_date
      )
      |> PlanfinBackend.BudgetDays.counted_after_applied(period)

    total_expenses =
      base_query
      |> where([e], e.type == "expense")
      |> select([e], sum(e.amount))
      |> Repo.one()

    total_income =
      base_query
      |> where([e], e.type == "income")
      |> select([e], sum(e.amount))
      |> Repo.one()

    (total_expenses || Decimal.new("0"))
    |> Decimal.sub(total_income || Decimal.new("0"))
    |> Decimal.add(
      PlanfinBackend.Finance.Overspend.between(
        period.group_id,
        period.start_date,
        period.end_date,
        PlanfinBackend.BudgetDays.counted_since(period, period.start_date)
      )
    )
  end

  @doc """
  Activates the scheduled periods whose start date has arrived: the periods
  active before each one end the day before it starts.
  """
  def activate_scheduled(group_id, today \\ Date.utc_today()) do
    Period
    |> where(
      [p],
      p.group_id == ^group_id and p.status == "scheduled" and p.start_date <= ^today
    )
    |> order_by([p], asc: p.start_date)
    |> Repo.all()
    |> Enum.each(fn period ->
      Repo.transaction(fn ->
        close_active_before(group_id, period.start_date)
        period = period |> Ecto.Changeset.change(status: "active") |> Repo.update!()
        :ok = generate_budget_days(period, today)
      end)
    end)
  end

  @doc """
  Makes room for a period starting on `start_date`: active periods that began
  before it end the day before (dropping their later budget days); the ones
  starting on or after it are abandoned.
  """
  def close_active_before(group_id, %Date{} = start_date) do
    last_day = Date.add(start_date, -1)

    Period
    |> where([p], p.group_id == ^group_id and p.status == "active")
    |> Repo.all()
    |> Enum.each(fn period ->
      if Date.compare(period.start_date, start_date) == :lt do
        new_end = earlier_date(period.end_date, last_day)

        BudgetDay
        |> where([bd], bd.period_id == ^period.id and bd.date > ^new_end)
        |> Repo.delete_all()

        period |> Ecto.Changeset.change(end_date: new_end, status: "closed") |> Repo.update!()
      else
        period |> Ecto.Changeset.change(status: "abandoned") |> Repo.update!()
      end
    end)
  end

  @doc """
  Lists all periods for a group ordered by start_date descending.
  """
  def list_periods(group_id, today \\ Date.utc_today()) do
    activate_scheduled(group_id, today)

    Period
    |> where([p], p.group_id == ^group_id)
    |> order_by([p], desc: p.start_date)
    |> Repo.all()
  end
end
