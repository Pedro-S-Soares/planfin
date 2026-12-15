defmodule PlanfinBackend.Finance.CyclePlanTest do
  use PlanfinBackend.DataCase

  import PlanfinBackend.AccountsFixtures
  import Ecto.Query, only: [from: 2]

  alias PlanfinBackend.{Expenses, Finance, Periods, Repo}
  alias PlanfinBackend.Finance.{Allowance, Bills, CyclePlan, Invoices, MonthPlan, Quotas, Salary}
  alias PlanfinBackend.Periods.Period

  @today ~D[2026-10-27]

  defp sum(items), do: Enum.reduce(items, Decimal.new(0), &Decimal.add(&2, &1.amount))

  # Pedro on October 27th: R$ 1.400 in the account, the BB invoice closing on
  # Nov 5 at R$ 7.000, installments on BB and Nubank (closes 28, due 5).
  defp setup_pedro do
    {user, group} = user_with_group_fixture()

    {:ok, bb} =
      Finance.create_account(
        group.id,
        %{name: "BB", kind: "checking", balance: Decimal.new("1400")},
        @today
      )

    {:ok, card} =
      Finance.create_account(
        group.id,
        %{name: "Crédito BB", kind: "credit_card", closing_day: 5, due_day: 15},
        @today
      )

    {:ok, nubank} =
      Finance.create_account(
        group.id,
        %{name: "Nubank", kind: "credit_card", closing_day: 28, due_day: 5},
        @today
      )

    {:ok, _caju} =
      Finance.create_account(
        group.id,
        %{
          name: "Caju",
          kind: "benefit",
          balance: Decimal.new("800"),
          monthly_credit: Decimal.new("1150"),
          credit_day: 1
        },
        @today
      )

    {:ok, _} = Salary.update_settings(group.id, %{salary_amount: Decimal.new("10607")})

    purchase = fn account, amount, date, installments ->
      {:ok, _} =
        Expenses.create_expense(group.id, user.id, %{
          amount: Decimal.new(amount),
          date: date,
          account_id: account.id,
          counts_in_budget: false,
          installments: installments,
          today: @today
        })
    end

    # 3 × 200 on BB: invoices of Nov, Dec and Jan
    purchase.(card, "600", ~D[2026-10-20], 3)
    # 4 × 100 on Nubank: invoices due Nov 5, Dec 7, Jan 5 and Feb 5
    purchase.(nubank, "400", ~D[2026-10-10], 4)

    {:ok, _} =
      Invoices.set_total(group.id, user.id, card, {2026, 11}, Decimal.new("7000"), @today)

    bill = fn attrs ->
      {:ok, b} = Bills.create_bill(group.id, attrs)
      b
    end

    rent = bill.(%{name: "Aluguel", amount: Decimal.new("1500"), due_day: 5, account_id: bb.id})
    {:ok, _} = Bills.pay(group.id, user.id, rent, {2026, 10}, rent.amount, ~D[2026-10-05])
    bill.(%{name: "Netflix", amount: Decimal.new("55.90"), due_day: 10, account_id: card.id})
    bill.(%{name: "Spotify", amount: Decimal.new("20"), due_day: 1, account_id: card.id})

    {:ok, _} = CyclePlan.set_partner_income(group.id, {2026, 11}, Decimal.new("2700"))
    {:ok, _} = CyclePlan.set_partner_income(group.id, {2026, 12}, Decimal.new("3000"))
    backdate_bills(group.id, @today)

    %{user: user, group: group, bb: bb, card: card, nubank: nubank}
  end

  test "current invoice: what can still go on the card until the closing" do
    ctx = setup_pedro()
    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
    c = plan.current

    assert plan.card.id == ctx.card.id
    assert c.status == "open"
    assert c.invoice_month == {2026, 11}
    assert c.last_purchase_date == ~D[2026-11-04]
    assert c.due_date == ~D[2026-11-16]
    assert c.window_end == Date.add(Salary.salary_date(ctx.group.id, {2026, 12}), -1)

    assert Decimal.equal?(c.balance, Decimal.new("1400"))
    assert [%{amount: salary}] = c.salaries
    assert Decimal.equal?(salary, Decimal.new("10607"))
    assert %{amount: partner, received: false} = c.partner
    assert Decimal.equal?(partner, Decimal.new("2700"))
    assert c.incomes == []

    assert Decimal.equal?(c.invoice.amount, Decimal.new("7000"))
    # Spotify (Nov 1) still goes on this invoice; Netflix (Nov 10) on the next one
    assert [%{label: "Spotify"}] = c.card_bills
    # Nubank invoices due Nov 5 and Dec 7 are paid before December's salary
    assert [%{date: ~D[2026-11-05]}, %{date: ~D[2026-12-07]}] = c.other_cards
    assert Decimal.equal?(sum(c.other_cards), Decimal.new("200"))
    # Rent of Nov 5 and Dec 5
    assert Decimal.equal?(sum(c.fixed_bills), Decimal.new("3000"))

    # Caju is apart from the plan: today's R$ 800 plus the Nov 1 credit, which
    # arrives before the closing (Nov 5)
    assert c.benefits == []
    assert [%{label: "Caju", spent: spent} = voucher] = c.vouchers
    assert Decimal.equal?(voucher.balance, Decimal.new("800"))
    assert [%{date: ~D[2026-11-01]}] = voucher.credits
    assert Decimal.equal?(voucher.total, Decimal.new("1950"))
    assert Decimal.equal?(spent, Decimal.new("0"))

    # 1400 + 10607 + 2700 − 7000 − 20 − 200 − 3000
    assert Decimal.equal?(c.result, Decimal.new("4487"))
    assert c.goal_start == @today
    assert c.days == 9
  end

  test "next invoice: free money of the Nov 5 – Dec 4 cycle" do
    ctx = setup_pedro()
    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
    n = plan.next

    assert n.status == "next"
    assert n.invoice_month == {2026, 12}
    assert n.purchase_start == ~D[2026-11-05]
    assert n.last_purchase_date == ~D[2026-12-04]
    assert n.due_date == ~D[2026-12-15]
    assert Decimal.equal?(n.partner.amount, Decimal.new("3000"))
    # The voucher is apart: balance + the Nov 1 and Dec 1 credits (until Dec 4)
    assert n.benefits == []
    assert [voucher] = n.vouchers
    assert [%{date: ~D[2026-11-01]}, %{date: ~D[2026-12-01]}] = voucher.credits
    assert Decimal.equal?(voucher.total, Decimal.new("3100"))
    assert Decimal.equal?(sum(n.card_bills), Decimal.new("75.90"))
    assert Decimal.equal?(sum(n.installments), Decimal.new("200"))
    # Nubank invoice due Jan 5
    assert [%{date: ~D[2027-01-05]}] = n.other_cards
    assert Decimal.equal?(sum(n.other_cards), Decimal.new("100"))
    # Rent of Jan 5 (Dec 5 is paid by November's salary)
    assert [%{date: ~D[2027-01-05]}] = n.fixed_bills

    # 10607 + 3000 − 75.90 − 200 − 100 − 1500
    assert Decimal.equal?(n.result, Decimal.new("11731.10"))
    assert n.goal_start == ~D[2026-11-05]
    assert n.days == 30
  end

  test "between the closing and the payment the current invoice is the closed one" do
    ctx = setup_pedro()
    {:ok, plan} = CyclePlan.build(ctx.group.id, ~D[2026-11-08])

    assert plan.current.status == "closed"
    assert plan.current.invoice_month == {2026, 11}
    assert plan.current.days == nil
    assert plan.next.invoice_month == {2026, 12}
    # Purchases of the open invoice count in the daily goal from today
    assert plan.next.goal_start == ~D[2026-11-08]
    assert plan.next.days == 27
    # The voucher is shown with the invoice taking purchases now
    assert plan.current.vouchers == []
    assert [%{label: "Caju"}] = plan.next.vouchers

    # What is left after paying the closed invoice starts the open one
    assert %{date: window_end, amount: carried} = plan.next.carry
    assert window_end == plan.current.window_end
    assert Decimal.equal?(carried, plan.current.result)
    {:ok, open_plan} = CyclePlan.build(ctx.group.id, @today)
    assert open_plan.next.carry == nil
  end

  describe "Encerrar ciclo (as_closed on the last purchase day)" do
    test "plans the open invoice as closed, like on the closing day" do
      ctx = setup_pedro()
      eve = ~D[2026-11-04]

      {:ok, open} = CyclePlan.build(ctx.group.id, eve)
      assert open.current.status == "open"
      assert open.next.carry == nil
      assert open.next.previous_pending == []

      {:ok, plan} = CyclePlan.build(ctx.group.id, eve, as_closed: true)
      assert plan.current.status == "closed"
      assert plan.current.invoice_month == {2026, 11}
      assert plan.current.days == nil
      assert plan.current.card_bills == []

      # The left over starts the next cycle, whose goal starts on the closing day
      assert Decimal.equal?(plan.next.carry.amount, plan.current.result)
      assert plan.next.goal_start == ~D[2026-11-05]
      assert plan.next.days == 30

      # Same plan as the closing day itself
      {:ok, closing_day} = CyclePlan.build(ctx.group.id, ~D[2026-11-05])
      assert Decimal.equal?(plan.current.result, closing_day.current.result)
      assert Decimal.equal?(plan.next.result, closing_day.next.result)
    end

    test "lists the bills still to pay of the closed invoice's window, with their bill" do
      ctx = setup_pedro()
      {:ok, plan} = CyclePlan.build(ctx.group.id, ~D[2026-11-04], as_closed: true)

      pending = plan.next.previous_pending

      assert Enum.map(pending, & &1.date) ==
               Enum.sort(Enum.map(pending, & &1.date), Date)

      rents = Enum.filter(pending, &(&1.label == "Aluguel"))
      assert [%{month: {2026, 11}, card?: false, bill_id: id}, %{month: {2026, 12}}] = rents
      assert is_binary(id)
      # The other cards' invoices too (no bill behind them)
      assert Enum.any?(pending, &(&1.label == "Fatura Nubank"))

      # Everything listed is already inside the carry: the sum matches the
      # closed block's bills
      closed = plan.current

      assert Decimal.equal?(
               sum(pending),
               sum(closed.fixed_bills ++ closed.one_off_bills ++ closed.other_cards)
             )

      # Paying one takes it off the list and the carry stays the same
      rent = Repo.get!(Finance.RecurringBill, id)

      {:ok, _} =
        Bills.pay(ctx.group.id, ctx.user.id, rent, {2026, 11}, rent.amount, ~D[2026-11-04])

      {:ok, paid} = CyclePlan.build(ctx.group.id, ~D[2026-11-04], as_closed: true)
      assert length(paid.next.previous_pending) == length(pending) - 1
      assert Decimal.equal?(paid.next.carry.amount, plan.next.carry.amount)
    end

    test "is ignored on any other day" do
      ctx = setup_pedro()
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today, as_closed: true)
      assert plan.current.status == "open"
      assert plan.next.previous_pending == []
    end

    test "the allowance can be distributed from the closed (or closed early) invoice" do
      ctx = setup_pedro()

      {:ok, dri} =
        Finance.create_account(ctx.group.id, %{name: "Dri", kind: "allowance"}, @today)

      eve = ~D[2026-11-04]
      refute Allowance.build(ctx.group.id, eve).can_distribute

      # Cash until the salary is short (1400 − rent 1500 − Nubank 100): nothing to move yet
      plan = Allowance.build(ctx.group.id, eve, as_closed: true)
      {:ok, cycle} = CyclePlan.build(ctx.group.id, eve, as_closed: true)
      assert plan.invoice_status == "closed"
      assert Decimal.equal?(plan.free, cycle.current.result)
      assert Decimal.equal?(plan.cash, Decimal.new("-200"))
      refute plan.can_distribute

      {:ok, _} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new("1000"),
          date: eve,
          type: "income",
          account_id: ctx.bb.id,
          counts_in_budget: false
        })

      plan = Allowance.build(ctx.group.id, eve, as_closed: true)
      {:ok, cycle} = CyclePlan.build(ctx.group.id, eve, as_closed: true)
      assert Decimal.equal?(plan.amount, Decimal.new("800"))
      assert plan.can_distribute

      amount = Decimal.new("100")

      {:ok, after_plan} =
        Allowance.distribute(ctx.group.id, ctx.user.id, eve, amount, as_closed: true)

      assert Decimal.equal?(after_plan.distributed, amount)
      assert Decimal.equal?(Finance.account_balance(dri, eve), amount)

      # The money left the account, so the carry went down by the same amount
      {:ok, after_cycle} = CyclePlan.build(ctx.group.id, eve, as_closed: true)

      assert Decimal.equal?(
               after_cycle.next.carry.amount,
               Decimal.sub(cycle.next.carry.amount, amount)
             )
    end
  end

  test "one-off expenses have their own list, on the card too" do
    ctx = setup_pedro()

    {:ok, _} =
      Bills.create_bill(ctx.group.id, %{
        name: "Presente",
        amount: Decimal.new("250"),
        due_day: 20,
        account_id: ctx.card.id,
        once_month: ~D[2026-11-01]
      })

    {:ok, _} =
      Bills.create_bill(ctx.group.id, %{
        name: "Mesada Dri",
        amount: Decimal.new("400"),
        due_day: 15,
        account_id: ctx.bb.id,
        once_month: ~D[2026-12-01]
      })

    backdate_bills(ctx.group.id, @today)
    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

    assert [%{label: "Presente"}, %{label: "Mesada Dri"}] = plan.next.one_off_bills
    refute Enum.any?(plan.next.card_bills, &(&1.label == "Presente"))
    # 11731.10 − 250 − 400
    assert Decimal.equal?(plan.next.result, Decimal.new("11081.10"))
  end

  test "a received partner salary no longer counts as expected" do
    ctx = setup_pedro()
    bill = Repo.get_by!(Finance.RecurringBill, partner_income: true, once_month: ~D[2026-11-01])
    {:ok, _} = Bills.pay(ctx.group.id, ctx.user.id, bill, {2026, 11}, bill.amount, @today)

    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
    assert plan.current.partner.received
    # The income entry is in the balance now (+2700) and the expectation is gone (−2700)
    assert Decimal.equal?(plan.current.result, Decimal.new("4487"))
  end

  describe "set_partner_income" do
    test "repeats the name and day, takes over a typed 'Salário…' income and removes" do
      {_user, group} = user_with_group_fixture()

      {:ok, bb} =
        Finance.create_account(group.id, %{name: "BB", kind: "checking"}, @today)

      {:ok, dri} =
        Bills.create_bill(group.id, %{
          name: "Salário Dri",
          amount: Decimal.new("2500"),
          due_day: 20,
          direction: "income",
          account_id: bb.id,
          once_month: ~D[2026-11-01]
        })

      {:ok, adopted} = CyclePlan.set_partner_income(group.id, {2026, 11}, Decimal.new("2700"))
      assert adopted.id == dri.id
      assert adopted.partner_income

      {:ok, december} = CyclePlan.set_partner_income(group.id, {2026, 12}, Decimal.new("3100"))
      assert december.name == "Salário Dri"
      assert december.due_day == 20
      assert december.once_month == ~D[2026-12-01]

      assert {:ok, nil} = CyclePlan.set_partner_income(group.id, {2026, 12}, nil)
      assert CyclePlan.partner_income(group.id, {2026, 12}, @today) == nil
    end
  end

  describe "today's purchases already spent" do
    # The goal counts today as a day, but the result already had today's purchases
    # taken out (they are on the invoice "até agora"): they go back into the base.
    defp spend_today(ctx, amount) do
      {:ok, _} = MonthPlan.apply_goal(ctx.group.id, Decimal.new("120"), @today, ~D[2026-11-04])

      {:ok, _} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new(amount),
          date: @today,
          account_id: ctx.card.id,
          today: @today
        })
    end

    test "the open block tells what today's purchases already took out of the result" do
      ctx = setup_pedro()
      {:ok, before} = CyclePlan.build(ctx.group.id, @today)
      assert Decimal.equal?(before.current.spent_today, Decimal.new("0"))

      spend_today(ctx, "100.74")
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      # The 4487 free minus the R$ 100,74 now on the invoice
      assert Decimal.equal?(plan.current.result, Decimal.new("4386.26"))
      assert Decimal.equal?(plan.current.spent_today, Decimal.new("100.74"))
      # base = result + spent today = what the 9 days (today included) really have
      base = Decimal.add(plan.current.result, plan.current.spent_today)
      assert Decimal.equal?(base, before.current.result)
      assert plan.current.days == 9
      # The next block and a closed one never count today's purchases back
      assert Decimal.equal?(plan.next.spent_today, Decimal.new("0"))
    end

    test "purchases outside the daily budget don't come back" do
      ctx = setup_pedro()
      spend_today(ctx, "50")

      {:ok, _} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new("300"),
          date: @today,
          account_id: ctx.card.id,
          counts_in_budget: false,
          today: @today
        })

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert Decimal.equal?(plan.current.spent_today, Decimal.new("50"))
    end

    test "the allowance counts today's purchases once: goal covers them, the plan result doesn't" do
      ctx = setup_pedro()
      {:ok, before} = Allowance.build(ctx.group.id, @today) |> then(&{:ok, &1})
      spend_today(ctx, "100.74")
      plan = Allowance.build(ctx.group.id, @today)

      assert plan.goal_days == 9
      assert Decimal.equal?(plan.plan_spent_today, Decimal.new("100.74"))
      # (result + spent today) − 120 × 9, the same as with nothing spent and the same goal
      assert Decimal.equal?(
               plan.free,
               Decimal.sub(Decimal.add(plan.plan_result, plan.plan_spent_today), plan.goal_amount)
             )

      assert Decimal.equal?(plan.free, Decimal.sub(before.plan_result, Decimal.new("1080")))
    end
  end

  describe "goal applied after today's purchases" do
    alias PlanfinBackend.BudgetDays

    defp buy_today(ctx, amount, hours_ago) do
      {:ok, expense} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new(amount),
          date: @today,
          account_id: ctx.card.id,
          today: @today
        })

      at = NaiveDateTime.add(NaiveDateTime.utc_now(:second), -hours_ago * 3600)

      Repo.update_all(from(e in Expenses.Expense, where: e.id == ^expense.id),
        set: [inserted_at: at]
      )
    end

    # The goal he had before: purchases need an active period to be logged.
    defp old_goal(ctx) do
      {:ok, _} =
        Periods.create_period(
          ctx.group.id,
          %{
            start_date: Date.add(@today, -3),
            end_date: ~D[2026-11-04],
            daily_limit: Decimal.new("120"),
            total_budget: Decimal.new("1560")
          },
          @today
        )
    end

    test "purchases made before the goal was applied are already out of Livre: the goal starts fresh" do
      ctx = setup_pedro()
      old_goal(ctx)
      {:ok, free} = CyclePlan.build(ctx.group.id, @today)
      buy_today(ctx, "100.74", 2)

      {:ok, period} =
        MonthPlan.apply_goal(ctx.group.id, Decimal.new("100"), @today, ~D[2026-11-04])

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      assert period.applied_at
      # nothing of today's goal was consumed: the base is Livre alone
      assert Decimal.equal?(plan.current.spent_today, Decimal.new("0"))

      assert Decimal.equal?(
               plan.current.result,
               Decimal.sub(free.current.result, Decimal.new("100.74"))
             )

      assert Decimal.equal?(BudgetDays.compute_today_balance(period, @today), Decimal.new("100"))
      assert Decimal.equal?(BudgetDays.compute_remaining_total(period), Decimal.new("900"))

      assert Decimal.equal?(
               BudgetDays.get_total_spent_for_day(
                 ctx.group.id,
                 @today,
                 BudgetDays.counted_since(period, @today)
               ),
               Decimal.new("0")
             )

      allowance = Allowance.build(ctx.group.id, @today)
      assert Decimal.equal?(allowance.plan_spent_today, Decimal.new("0"))
    end

    test "purchases after the goal was applied count against it and come back into the base" do
      ctx = setup_pedro()
      old_goal(ctx)
      buy_today(ctx, "100.74", 2)

      {:ok, period} =
        MonthPlan.apply_goal(ctx.group.id, Decimal.new("100"), @today, ~D[2026-11-04])

      buy_today(ctx, "30", 0)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert Decimal.equal?(plan.current.spent_today, Decimal.new("30"))
      assert Decimal.equal?(BudgetDays.compute_today_balance(period, @today), Decimal.new("70"))
    end

    test "a goal from an earlier day counts all of today's purchases" do
      ctx = setup_pedro()
      yesterday = Date.add(@today, -1)

      {:ok, period} =
        Periods.create_period(
          ctx.group.id,
          %{
            start_date: yesterday,
            end_date: ~D[2026-11-04],
            daily_limit: Decimal.new("100"),
            total_budget: Decimal.new("1000")
          },
          @today
        )

      refute period.applied_at
      buy_today(ctx, "100.74", 2)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert Decimal.equal?(plan.current.spent_today, Decimal.new("100.74"))
      # yesterday's 100 + today's 100 − 100,74
      assert Decimal.equal?(
               BudgetDays.compute_today_balance(period, @today),
               Decimal.new("99.26")
             )
    end

    test "midnight boundary: only the start day has a cutoff, a goal applied at 23:59 counts the next day whole" do
      ctx = setup_pedro()
      yesterday = Date.add(@today, -1)
      late = ~N[2026-10-26 23:59:00]

      {:ok, period} =
        Periods.create_period(
          ctx.group.id,
          %{
            start_date: yesterday,
            end_date: ~D[2026-11-04],
            daily_limit: Decimal.new("100"),
            total_budget: Decimal.new("1000"),
            applied_at: late
          },
          yesterday
        )

      assert BudgetDays.counted_since(period, yesterday) == late
      assert BudgetDays.counted_since(period, @today) == nil

      # bought at 00:01, right after midnight: dated today, never before the cutoff
      buy_today(ctx, "40", 0)
      assert Decimal.equal?(BudgetDays.compute_today_balance(period, @today), Decimal.new("160"))
    end

    test "a goal applied today is stamped, a scheduled one is not (every purchase of its day counts)" do
      ctx = setup_pedro()
      old_goal(ctx)
      buy_today(ctx, "100.74", 2)

      {:ok, scheduled} =
        MonthPlan.apply_goal(ctx.group.id, Decimal.new("100"), @today, ~D[2026-11-04])

      assert scheduled.applied_at

      {:ok, future} =
        Periods.create_period(
          ctx.group.id,
          %{
            start_date: Date.add(@today, 1),
            end_date: ~D[2026-11-04],
            daily_limit: Decimal.new("100"),
            total_budget: Decimal.new("800"),
            status: "scheduled"
          },
          @today
        )

      refute future.applied_at
    end
  end

  describe "scheduled goal" do
    test "a goal starting at the next closing waits and replaces the active period then" do
      ctx = setup_pedro()

      {:ok, current} =
        MonthPlan.apply_goal(ctx.group.id, Decimal.new("300"), @today, ~D[2026-11-04])

      {:ok, scheduled} =
        MonthPlan.apply_goal(
          ctx.group.id,
          Decimal.new("400"),
          @today,
          ~D[2026-12-04],
          ~D[2026-11-05]
        )

      assert scheduled.status == "scheduled"
      assert {:ok, %{id: id}} = Periods.get_active_period(ctx.group.id, ~D[2026-11-04])
      assert id == current.id

      assert {:ok, %{id: id, status: "active"}} =
               Periods.get_active_period(ctx.group.id, ~D[2026-11-05])

      assert id == scheduled.id
      closed = Repo.get!(Period, current.id)
      assert closed.status == "closed"
      assert closed.end_date == ~D[2026-11-04]
    end

    test "scheduling again replaces the previous schedule" do
      ctx = setup_pedro()
      args = [ctx.group.id, Decimal.new("400"), @today, ~D[2026-12-04], ~D[2026-11-05]]
      {:ok, first} = apply(MonthPlan, :apply_goal, args)
      {:ok, _second} = apply(MonthPlan, :apply_goal, args)

      assert Repo.get!(Period, first.id).status == "abandoned"
    end
  end

  test "a planned expense without a day counts in the invoice it was planned for" do
    ctx = setup_pedro()

    planned = fn name, amount, account, month ->
      {:ok, _} =
        Bills.create_bill(ctx.group.id, %{
          name: name,
          amount: Decimal.new(amount),
          due_day: 1,
          account_id: account.id,
          once_month: month,
          no_due_day: true
        })
    end

    # Crédito BB closes on the 5th: the November invoice is the open one, December the next.
    planned.("Óculos", "600", ctx.card, ~D[2026-11-01])
    planned.("Presente de Natal", "250", ctx.card, ~D[2026-12-01])
    planned.("Conserto", "180", ctx.bb, ~D[2026-12-01])
    backdate_bills(ctx.group.id, @today)

    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

    assert [%{label: "Óculos", date: ~D[2026-11-04]}] = plan.current.one_off_bills
    assert Enum.map(plan.next.one_off_bills, & &1.label) == ["Presente de Natal", "Conserto"]
    # 4487 − 600 and 11731.10 − 250 − 180
    assert Decimal.equal?(plan.current.result, Decimal.new("3887"))
    assert Decimal.equal?(plan.next.result, Decimal.new("11301.10"))
  end

  describe "spending quotas of the cycle card" do
    # R$ 150 of car washes on Crédito BB, every invoice (or one).
    defp wash_quota(ctx, attrs \\ %{}) do
      {:ok, quota} =
        Bills.create_bill(
          ctx.group.id,
          Map.merge(
            %{
              name: "Lavagem do carro",
              amount: Decimal.new("150"),
              due_day: 1,
              account_id: ctx.card.id,
              kind: "quota"
            },
            attrs
          )
        )

      quota
      |> Ecto.Changeset.change(inserted_at: ~N[2026-09-01 00:00:00])
      |> Repo.update!()
    end

    defp wash(ctx, quota, amount, date) do
      {:ok, _} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new(amount),
          date: date,
          account_id: ctx.card.id,
          quota_id: quota.id,
          today: @today
        })
    end

    test "the open invoice keeps what is left of the quota; together with the purchases, its full value" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "30", ~D[2026-10-26])
      wash(ctx, quota, "30", @today)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      assert [%{label: "Lavagem do carro", amount: left, planned: planned, spent: spent}] =
               plan.current.quotas

      assert Decimal.equal?(left, Decimal.new("90"))
      assert Decimal.equal?(planned, Decimal.new("150"))
      assert Decimal.equal?(spent, Decimal.new("60"))
      assert Decimal.equal?(plan.current.invoice.amount, Decimal.new("7060"))
      # 4487 − 60 on the invoice − 90 still reserved = 4487 − 150
      assert Decimal.equal?(plan.current.result, Decimal.new("4337"))
    end

    test "a recurring quota is planned at its full value in the next invoice too" do
      ctx = setup_pedro()
      wash_quota(ctx)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert [%{amount: amount}] = plan.next.quotas
      assert Decimal.equal?(amount, Decimal.new("150"))
      refute Enum.any?(plan.next.card_bills, &(&1.label == "Lavagem do carro"))
      # 11731.10 − 150
      assert Decimal.equal?(plan.next.result, Decimal.new("11581.10"))
    end

    test "a one-off quota only enters its invoice" do
      ctx = setup_pedro()

      wash_quota(ctx, %{
        name: "Presentes de Natal",
        once_month: ~D[2026-12-01],
        amount: Decimal.new("500")
      })

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert plan.current.quotas == []
      assert [%{label: "Presentes de Natal", amount: amount}] = plan.next.quotas
      assert Decimal.equal?(amount, Decimal.new("500"))
    end

    test "overspending leaves nothing reserved: the excess is already on the invoice" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "120", ~D[2026-10-26])
      wash(ctx, quota, "60", @today)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert [%{amount: left, spent: spent}] = plan.current.quotas
      assert Decimal.equal?(left, Decimal.new("0"))
      assert Decimal.equal?(spent, Decimal.new("180"))
      # The 30 beyond the quota cost the plan 30 more than planned
      assert Decimal.equal?(plan.current.result, Decimal.new("4307"))
      # and come out of the daily budget on the day they were spent
      assert Decimal.equal?(
               PlanfinBackend.BudgetDays.get_total_spent_for_day(ctx.group.id, @today),
               Decimal.new("30")
             )
    end

    test "once the invoice closes, what the quota did not use goes to the next cycle" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])

      {:ok, without} = CyclePlan.build(ctx.group.id, ~D[2026-11-08])
      assert without.current.status == "closed"
      assert without.current.quotas == []

      assert [%{label: "Sobra da cota Lavagem do carro", amount: leftover}] =
               without.next.quota_leftovers

      assert Decimal.equal?(leftover, Decimal.new("90"))
      # The leftover is inside the carry, not added twice
      assert Decimal.equal?(without.next.carry.amount, without.current.result)
      # December's quota is planned whole again
      assert [%{amount: dec}] = without.next.quotas
      assert Decimal.equal?(dec, Decimal.new("150"))
    end

    test "closing a quota frees what is left of it in the open invoice, only in that invoice" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])

      {:ok, open} = CyclePlan.build(ctx.group.id, @today)
      # 4487 − 60 on the invoice − 90 still reserved
      assert Decimal.equal?(open.current.result, Decimal.new("4337"))

      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})
      {:ok, closed} = CyclePlan.build(ctx.group.id, @today)

      assert [%{amount: left, spent: spent, closed: true, left_over: freed}] =
               closed.current.quotas

      assert Decimal.equal?(left, Decimal.new("0"))
      assert Decimal.equal?(spent, Decimal.new("60"))
      assert Decimal.equal?(freed, Decimal.new("90"))
      # "Livre até o fechamento" goes up by the 90 that are no longer reserved
      assert Decimal.equal?(closed.current.result, Decimal.new("4427"))

      # The next invoice of the recurring quota is reserved whole, as before
      assert [%{amount: dec, closed: false}] = closed.next.quotas
      assert Decimal.equal?(dec, Decimal.new("150"))
      assert Decimal.equal?(closed.next.result, open.next.result)
    end

    test "a purchase linked after closing counts as normal spending" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])
      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})
      wash(ctx, quota, "40", @today)

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      assert [%{amount: left, spent: spent, left_over: freed}] = plan.current.quotas
      assert Decimal.equal?(left, Decimal.new("0"))
      assert Decimal.equal?(spent, Decimal.new("100"))
      # The closure still freed 90; the 40 are on the invoice like any purchase
      assert Decimal.equal?(freed, Decimal.new("90"))
      assert Decimal.equal?(plan.current.result, Decimal.new("4387"))
      # and come out of the daily budget of their day
      assert Decimal.equal?(
               PlanfinBackend.BudgetDays.get_total_spent_for_day(ctx.group.id, @today),
               Decimal.new("40")
             )
    end

    test "reopening reserves what is left again" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])
      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})

      assert {:error, :already_closed} =
               Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})

      {:ok, _} = Quotas.reopen(ctx.group.id, quota.id, {2026, 11})
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      assert [%{amount: left, closed: false}] = plan.current.quotas
      assert Decimal.equal?(left, Decimal.new("90"))
      assert Decimal.equal?(plan.current.result, Decimal.new("4337"))
    end

    test "closing a one-off quota of the next invoice plans it at what was spent" do
      ctx = setup_pedro()

      quota =
        wash_quota(ctx, %{
          name: "Presentes de Natal",
          once_month: ~D[2026-12-01],
          amount: Decimal.new("500")
        })

      {:ok, before} = CyclePlan.build(ctx.group.id, @today)
      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 12})
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      assert [%{amount: amount, closed: true}] = plan.next.quotas
      assert Decimal.equal?(amount, Decimal.new("0"))
      assert Decimal.equal?(plan.next.result, Decimal.add(before.next.result, 500))
      # A quota without an occurrence in the month can't be closed there
      assert {:error, :not_in_month} =
               Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})
    end

    test "after the closing the freed money is in the carry once, not again as a leftover" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])

      {:ok, open_before} = CyclePlan.build(ctx.group.id, ~D[2026-11-04])
      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})
      {:ok, open_after} = CyclePlan.build(ctx.group.id, ~D[2026-11-04])

      assert Decimal.equal?(
               open_after.current.result,
               Decimal.add(open_before.current.result, 90)
             )

      {:ok, closed_invoice} = CyclePlan.build(ctx.group.id, ~D[2026-11-08])
      assert closed_invoice.current.status == "closed"
      # Nothing is listed as the quota's leftover: it was free money already
      assert closed_invoice.next.quota_leftovers == []
      assert Decimal.equal?(closed_invoice.next.carry.amount, closed_invoice.current.result)

      # The same purchases without the closure carry the same money: the 90
      # come back either as free money or as the quota's leftover, never twice.
      {:ok, _} = Quotas.reopen(ctx.group.id, quota.id, {2026, 11})
      {:ok, reopened} = CyclePlan.build(ctx.group.id, ~D[2026-11-08])
      assert [%{amount: leftover}] = reopened.next.quota_leftovers
      assert Decimal.equal?(leftover, Decimal.new("90"))
      assert Decimal.equal?(reopened.next.carry.amount, closed_invoice.next.carry.amount)
      assert Decimal.equal?(reopened.next.result, closed_invoice.next.result)
    end

    test "closing raises the money free for the allowance by what it freed" do
      ctx = setup_pedro()
      quota = wash_quota(ctx)
      wash(ctx, quota, "60", ~D[2026-10-26])

      before = PlanfinBackend.Finance.Allowance.build(ctx.group.id, @today)
      {:ok, _} = Quotas.close(ctx.group.id, ctx.user.id, quota.id, {2026, 11})
      after_closing = PlanfinBackend.Finance.Allowance.build(ctx.group.id, @today)

      assert Decimal.equal?(
               Decimal.sub(after_closing.free, before.free),
               Decimal.new("90")
             )
    end
  end

  describe "other cards" do
    # An extra card (closes 3, due 15) opened today, like Pedro's Amazon card.
    defp amazon(ctx) do
      {:ok, amazon} =
        Finance.create_account(
          ctx.group.id,
          %{name: "Amazon", kind: "credit_card", closing_day: 3, due_day: 15},
          @today
        )

      amazon
    end

    defp buy(ctx, account, amount, date) do
      {:ok, _} =
        Expenses.create_expense(ctx.group.id, ctx.user.id, %{
          amount: Decimal.new(amount),
          date: date,
          account_id: account.id,
          counts_in_budget: false,
          today: @today
        })
    end

    defp pay_invoice(ctx, card, month, amount) do
      {:ok, _} =
        Finance.create_transfer(ctx.group.id, ctx.user.id, %{
          from_account_id: ctx.bb.id,
          to_account_id: card.id,
          amount: Decimal.new(amount),
          date: @today,
          kind: "card_payment",
          invoice_month: Invoices.month_date(month)
        })
    end

    defp line(items, label, date), do: Enum.find(items, &(&1.label == label and &1.date == date))

    test "a one-off purchase lands in the block whose window has the invoice's due date" do
      ctx = setup_pedro()
      {:ok, before} = CyclePlan.build(ctx.group.id, @today)
      amazon = amazon(ctx)

      # Nov 3 is Amazon's closing day: the purchase goes on the invoice due Dec 15,
      # paid with December's salary (the next block), not on the one due Nov 16.
      buy(ctx, amazon, "358.15", ~D[2026-11-03])
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      refute line(plan.current.other_cards, "Fatura Amazon", ~D[2026-11-16])
      assert Decimal.equal?(plan.current.result, before.current.result)

      assert %{amount: amount} =
               invoice = line(plan.next.other_cards, "Fatura Amazon", ~D[2026-12-15])

      assert Decimal.equal?(amount, Decimal.new("358.15"))
      assert invoice.card_id == amazon.id
      assert invoice.invoice_month == {2026, 12}
      assert invoice.purchase_start == ~D[2026-11-03]
      assert invoice.last_purchase_date == ~D[2026-12-02]
      assert Decimal.equal?(invoice.invoice_total, Decimal.new("358.15"))
      assert Decimal.equal?(invoice.invoice_paid, Decimal.new("0"))

      assert Decimal.equal?(
               Decimal.sub(before.next.result, plan.next.result),
               Decimal.new("358.15")
             )
    end

    test "the next block counts the whole invoice: purchases, fixed bills, minus what was paid" do
      ctx = setup_pedro()
      {:ok, before} = CyclePlan.build(ctx.group.id, @today)
      amazon = amazon(ctx)

      buy(ctx, amazon, "300", ~D[2026-11-10])
      # A fixed bill on the card, charged on Nov 20 (same invoice)
      {:ok, _} =
        Bills.create_bill(ctx.group.id, %{
          name: "Prime",
          amount: Decimal.new("19.90"),
          due_day: 20,
          account_id: amazon.id
        })

      backdate_bills(ctx.group.id, @today)

      # Paid in advance in part
      pay_invoice(ctx, amazon, {2026, 12}, "100")
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      invoice = line(plan.next.other_cards, "Fatura Amazon", ~D[2026-12-15])
      # 300 − 100 + 19.90
      assert Decimal.equal?(invoice.amount, Decimal.new("219.90"))
      assert Decimal.equal?(invoice.invoice_total, Decimal.new("300"))
      assert Decimal.equal?(invoice.invoice_paid, Decimal.new("100"))
      assert Decimal.equal?(invoice.card_bills_amount, Decimal.new("19.90"))

      assert Decimal.equal?(
               Decimal.sub(before.next.result, plan.next.result),
               Decimal.new("219.90")
             )

      # The Nubank installments are still counted once
      assert %{amount: nubank} = line(plan.next.other_cards, "Fatura Nubank", ~D[2027-01-05])
      assert Decimal.equal?(nubank, Decimal.new("100"))
    end

    test "an invoice paid in full leaves the plan and is listed as paid" do
      ctx = setup_pedro()
      amazon = amazon(ctx)
      buy(ctx, amazon, "358.15", ~D[2026-10-27])

      {:ok, owed} = CyclePlan.build(ctx.group.id, @today)
      assert %{amount: amount} = line(owed.current.other_cards, "Fatura Amazon", ~D[2026-11-16])
      assert Decimal.equal?(amount, Decimal.new("358.15"))
      assert owed.current.other_cards_paid == []

      pay_invoice(ctx, amazon, {2026, 11}, "358.15")
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      refute line(plan.current.other_cards, "Fatura Amazon", ~D[2026-11-16])

      assert [%{label: "Fatura Amazon", amount: zero, invoice_paid: paid}] =
               plan.current.other_cards_paid

      assert Decimal.equal?(zero, Decimal.new("0"))
      assert Decimal.equal?(paid, Decimal.new("358.15"))
      # The money left the account: the result is the same
      assert Decimal.equal?(plan.current.result, owed.current.result)
    end
  end
end
