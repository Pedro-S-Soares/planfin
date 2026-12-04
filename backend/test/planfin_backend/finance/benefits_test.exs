defmodule PlanfinBackend.Finance.BenefitsTest do
  use PlanfinBackend.DataCase

  import PlanfinBackend.AccountsFixtures

  alias PlanfinBackend.{Expenses, Finance, Periods}
  alias PlanfinBackend.Finance.Benefits

  defp setup_group do
    {user, group} = user_with_group_fixture()

    {:ok, va} =
      Finance.create_account(
        group.id,
        %{
          name: "VA",
          kind: "benefit",
          balance: Decimal.new("320.00"),
          monthly_credit: Decimal.new("1150.00"),
          credit_day: 1
        },
        ~D[2026-10-03]
      )

    %{user: user, group: group, va: va}
  end

  test "credits on the day, once, skipping credits already in the balance" do
    ctx = setup_group()

    # Oct 1 is before the reconciliation (Oct 3): already inside the 320
    :ok = Benefits.credit_due(ctx.group.id, ~D[2026-10-20])
    assert Decimal.equal?(Finance.account_balance(ctx.va, ~D[2026-10-20]), Decimal.new("320.00"))

    :ok = Benefits.credit_due(ctx.group.id, ~D[2026-11-01])
    :ok = Benefits.credit_due(ctx.group.id, ~D[2026-11-02])
    assert Decimal.equal?(Finance.account_balance(ctx.va, ~D[2026-11-02]), Decimal.new("1470.00"))

    assert Benefits.next_credit_date(ctx.va, ~D[2026-11-02]) == ~D[2026-12-01]
    assert Benefits.next_credit_date(ctx.va, ~D[2026-11-01]) == ~D[2026-12-01]
    assert Benefits.next_credit_date(ctx.va, ~D[2026-10-31]) == ~D[2026-11-01]
  end

  defp october_period(ctx) do
    {:ok, period} =
      Periods.create_period(
        ctx.group.id,
        %{
          start_date: ~D[2026-10-01],
          end_date: ~D[2026-10-31],
          daily_limit: Decimal.new("50"),
          total_budget: Decimal.new("1550")
        },
        ~D[2026-10-03]
      )

    period
  end

  defp voucher_purchase(ctx, amount, date) do
    {:ok, entry} =
      Expenses.create_expense(ctx.group.id, ctx.user.id, %{
        amount: Decimal.new(amount),
        date: date,
        account_id: ctx.va.id
      })

    entry
  end

  test "spending on the voucher stays out of the daily budget, like a quota" do
    ctx = setup_group()
    period = october_period(ctx)

    entry = voucher_purchase(ctx, "230.00", ~D[2026-10-03])

    refute entry.counts_in_budget
    assert Decimal.equal?(Finance.account_balance(ctx.va, ~D[2026-10-03]), Decimal.new("90.00"))

    assert Decimal.equal?(
             PlanfinBackend.BudgetDays.get_total_spent_for_day(ctx.group.id, ~D[2026-10-03]),
             Decimal.new("0")
           )

    # 3 days × 50, nothing spent from the daily budget
    assert Decimal.equal?(
             PlanfinBackend.BudgetDays.compute_today_balance(period, ~D[2026-10-03]),
             Decimal.new("150")
           )
  end

  test "what goes beyond the voucher balance reaches the daily budget" do
    ctx = setup_group()
    period = october_period(ctx)

    voucher_purchase(ctx, "300.00", ~D[2026-10-03])
    # Balance 20: 50 more leaves the voucher 30 short
    voucher_purchase(ctx, "50.00", ~D[2026-10-04])

    assert Decimal.equal?(
             Benefits.excess_between(ctx.group.id, ~D[2026-10-03], ~D[2026-10-03]),
             0
           )

    assert Decimal.equal?(
             PlanfinBackend.BudgetDays.get_total_spent_for_day(ctx.group.id, ~D[2026-10-04]),
             Decimal.new("30.00")
           )

    # 4 × 50 − 30
    assert Decimal.equal?(
             PlanfinBackend.BudgetDays.compute_today_balance(period, ~D[2026-10-04]),
             Decimal.new("170.00")
           )
  end

  test "moving a voucher purchase to the card brings it back to the daily budget" do
    ctx = setup_group()
    october_period(ctx)

    {:ok, card} =
      Finance.create_account(ctx.group.id, %{
        name: "Cartão",
        kind: "credit_card",
        closing_day: 5,
        due_day: 15
      })

    entry = voucher_purchase(ctx, "40.00", ~D[2026-10-03])
    {:ok, moved} = Expenses.update_expense(ctx.group.id, entry.id, %{account_id: card.id})
    assert moved.counts_in_budget

    # And back to the voucher: out again
    {:ok, back} = Expenses.update_expense(ctx.group.id, entry.id, %{account_id: ctx.va.id})
    refute back.counts_in_budget
  end

  test "an old voucher purchase recorded in the budget stays there when edited" do
    ctx = setup_group()
    october_period(ctx)

    {:ok, card} =
      Finance.create_account(ctx.group.id, %{
        name: "Cartão",
        kind: "credit_card",
        closing_day: 5,
        due_day: 15
      })

    # Recorded before the rule, through the card and then moved by hand in the database
    entry = voucher_purchase(ctx, "40.00", ~D[2026-10-03])
    {:ok, entry} = Expenses.update_expense(ctx.group.id, entry.id, %{account_id: card.id})

    entry
    |> Ecto.Changeset.change(account_id: ctx.va.id)
    |> PlanfinBackend.Repo.update!()

    {:ok, edited} =
      Expenses.update_expense(ctx.group.id, entry.id, %{
        account_id: ctx.va.id,
        amount: Decimal.new("45.00")
      })

    assert edited.counts_in_budget
  end

  test "credit day clamps to the end of the month and requires both fields" do
    {_user, group} = user_with_group_fixture()

    {:ok, va} =
      Finance.create_account(group.id, %{
        name: "VR",
        kind: "benefit",
        monthly_credit: Decimal.new("500"),
        credit_day: 31
      })

    assert Benefits.credit_date(va, {2026, 11}) == ~D[2026-11-30]

    assert {:error, cs} =
             Finance.create_account(group.id, %{
               name: "X",
               kind: "benefit",
               monthly_credit: Decimal.new("500")
             })

    assert %{credit_day: _} = errors_on(cs)
  end
end
