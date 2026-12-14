defmodule PlanfinBackend.Finance.InvoicePaymentsTest do
  use PlanfinBackend.DataCase

  import PlanfinBackend.AccountsFixtures

  alias PlanfinBackend.{Expenses, Finance, Repo}
  alias PlanfinBackend.Finance.{Bills, CyclePlan, Invoices, Salary}

  @today ~D[2026-12-14]

  defp setup_group do
    {user, group} = user_with_group_fixture()

    {:ok, checking} =
      Finance.create_account(
        group.id,
        %{name: "Conta", kind: "checking", balance: Decimal.new("5000")},
        ~D[2026-12-01]
      )

    {:ok, amazon} =
      Finance.create_account(
        group.id,
        %{name: "Amazon", kind: "credit_card", closing_day: 3, due_day: 15},
        ~D[2026-10-01]
      )

    {:ok, nubank} =
      Finance.create_account(
        group.id,
        %{name: "Nubank", kind: "credit_card", closing_day: 25, due_day: 5},
        ~D[2026-10-01]
      )

    {:ok, bb} =
      Finance.create_account(
        group.id,
        %{name: "BB", kind: "credit_card", closing_day: 5, due_day: 15},
        ~D[2026-10-01]
      )

    {:ok, _} =
      Salary.update_settings(group.id, %{
        salary_amount: Decimal.new("10000"),
        cycle_card_id: bb.id
      })

    %{user: user, group: group, checking: checking, amazon: amazon, nubank: nubank, bb: bb}
  end

  defp purchase(ctx, card, date, amount) do
    {:ok, _} =
      Expenses.create_expense(ctx.group.id, ctx.user.id, %{
        amount: Decimal.new(amount),
        type: "expense",
        date: date,
        note: "Compra",
        account_id: card.id,
        counts_in_budget: false
      })
  end

  defp pay(ctx, card, month, amount, date) do
    {:ok, t} =
      Finance.create_transfer(ctx.group.id, ctx.user.id, %{
        from_account_id: ctx.checking.id,
        to_account_id: card.id,
        amount: Decimal.new(amount),
        date: date,
        kind: "card_payment",
        invoice_month: Invoices.month_date(month)
      })

    t
  end

  describe "payments of an invoice" do
    test "each payment counts only in the invoice it is tagged with, and can be moved" do
      ctx = setup_group()
      # Black Friday on 27/11 falls in the invoice closing 03/12; 04/12 in the one closing 03/01
      purchase(ctx, ctx.amazon, ~D[2026-11-27], "358.15")
      purchase(ctx, ctx.amazon, ~D[2026-12-04], "199.99")

      payment = pay(ctx, ctx.amazon, {2026, 12}, "358.15", ~D[2026-12-04])

      assert Decimal.equal?(
               Invoices.build(ctx.amazon, {2026, 12}, @today).paid,
               Decimal.new("358.15")
             )

      assert Decimal.equal?(Invoices.build(ctx.amazon, {2027, 1}, @today).paid, Decimal.new("0"))
      assert [%{id: id}] = Invoices.payments(ctx.amazon, {2026, 12})
      assert id == payment.id
      assert Invoices.payments(ctx.amazon, {2027, 1}) == []

      # It was for the open invoice after all: move it, the other invoice is no longer paid
      {:ok, _} =
        Finance.update_card_payment(ctx.group.id, payment.id, %{
          invoice_month: Invoices.month_date({2027, 1}),
          amount: Decimal.new("199.99")
        })

      assert Decimal.equal?(Invoices.build(ctx.amazon, {2026, 12}, @today).paid, Decimal.new("0"))
      invoice = Invoices.build(ctx.amazon, {2027, 1}, @today)
      assert Decimal.equal?(invoice.paid, Decimal.new("199.99"))
      assert Decimal.equal?(invoice.remaining, Decimal.new("0"))
      assert [%{amount: amount}] = Invoices.payments(ctx.amazon, {2027, 1})
      assert Decimal.equal?(amount, Decimal.new("199.99"))
    end

    test "editing changes date and paying account, and refuses other kinds of transfer" do
      ctx = setup_group()
      purchase(ctx, ctx.amazon, ~D[2026-11-27], "100")
      payment = pay(ctx, ctx.amazon, {2026, 12}, "100", ~D[2026-12-04])

      {:ok, other} =
        Finance.create_account(ctx.group.id, %{name: "Reserva", kind: "reserve"}, ~D[2026-12-01])

      {:ok, updated} =
        Finance.update_card_payment(ctx.group.id, payment.id, %{
          date: ~D[2026-12-10],
          from_account_id: other.id
        })

      assert updated.date == ~D[2026-12-10]
      assert updated.from_account_id == other.id

      {:ok, allowance} =
        Finance.create_transfer(ctx.group.id, ctx.user.id, %{
          from_account_id: ctx.checking.id,
          to_account_id: other.id,
          amount: Decimal.new("10"),
          date: @today,
          kind: "reserve"
        })

      assert {:error, :not_found} =
               Finance.update_card_payment(ctx.group.id, allowance.id, %{amount: Decimal.new("1")})
    end

    test "deleting the payment frees the invoice again" do
      ctx = setup_group()
      purchase(ctx, ctx.amazon, ~D[2026-11-27], "100")
      payment = pay(ctx, ctx.amazon, {2026, 12}, "100", ~D[2026-12-04])

      assert Decimal.equal?(
               Invoices.build(ctx.amazon, {2026, 12}, @today).remaining,
               Decimal.new("0")
             )

      {:ok, _} = Finance.delete_transfer(ctx.group.id, payment.id)

      assert Decimal.equal?(
               Invoices.build(ctx.amazon, {2026, 12}, @today).remaining,
               Decimal.new("100")
             )
    end
  end

  describe "which invoice a date belongs to" do
    test "the closing day itself already belongs to the next invoice, everywhere" do
      ctx = setup_group()
      nubank = ctx.nubank

      assert Invoices.month_for(nubank, ~D[2026-12-24]) == {2026, 12}
      assert Invoices.month_for(nubank, ~D[2026-12-25]) == {2027, 1}

      purchase(ctx, nubank, ~D[2026-12-24], "10")
      purchase(ctx, nubank, ~D[2026-12-25], "20")

      december = Invoices.build(nubank, {2026, 12}, @today, with_entries: true)
      january = Invoices.build(nubank, {2027, 1}, @today, with_entries: true)

      assert Decimal.equal?(december.total, Decimal.new("10"))
      assert Decimal.equal?(january.total, Decimal.new("20"))
      assert january.start_date == ~D[2026-12-25]
    end

    test "an early-paid invoice leaves the plan; the next one with the same amount stays" do
      ctx = setup_group()
      nubank = ctx.nubank

      # December invoice (closes 25/12, due 05/01): 392.67, paid early on 04/12
      purchase(ctx, nubank, ~D[2026-11-25], "294.37")
      purchase(ctx, nubank, ~D[2026-12-02], "98.30")
      # January invoice (closes 25/01, due 05/02): five monthly installments, also 392.67
      purchase(ctx, nubank, ~D[2026-12-25], "392.67")
      pay(ctx, nubank, {2026, 12}, "392.67", ~D[2026-12-04])

      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)

      paid = Enum.filter(plan.current.other_cards_paid, &(&1.card_id == nubank.id))
      assert [%{date: ~D[2027-01-05], invoice_month: {2026, 12}}] = paid

      owed = Enum.filter(plan.current.other_cards, &(&1.card_id == nubank.id))
      assert [%{date: ~D[2027-02-05], invoice_month: {2027, 1}, amount: amount}] = owed
      assert Decimal.equal?(amount, Decimal.new("392.67"))
      assert owed |> hd() |> Map.get(:purchase_start) == ~D[2026-12-25]
    end
  end

  describe "skipping a card bill" do
    defp card_bill(ctx, due_day) do
      {:ok, bill} =
        Bills.create_bill(ctx.group.id, %{
          name: "TotalPass",
          amount: Decimal.new("299.90"),
          due_day: due_day,
          account_id: ctx.bb.id
        })

      bill
      |> Ecto.Changeset.change(inserted_at: ~N[2026-09-01 00:00:00])
      |> Repo.update!()
      |> Repo.preload([:account, subcategory: :category], force: true)
    end

    defp card_bill_dates(ctx) do
      {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
      Enum.map(plan.current.card_bills, & &1.date)
    end

    test "skipping the occurrence shown in the invoice (calendar month of its date) drops it" do
      ctx = setup_group()
      bill = card_bill(ctx, 26)

      assert ~D[2026-12-26] in card_bill_dates(ctx)

      {:ok, _} = Bills.skip(ctx.group.id, bill, {2026, 12}, "Suspendi", @today)
      refute ~D[2026-12-26] in card_bill_dates(ctx)
    end

    test "skipping the following month's occurrence leaves this invoice's charge alone" do
      ctx = setup_group()
      bill = card_bill(ctx, 26)

      {:ok, _} = Bills.skip(ctx.group.id, bill, {2027, 1}, nil, @today)
      assert ~D[2026-12-26] in card_bill_dates(ctx)
    end
  end
end
