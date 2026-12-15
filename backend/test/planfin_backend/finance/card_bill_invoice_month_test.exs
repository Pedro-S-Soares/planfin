defmodule PlanfinBackend.Finance.CardBillInvoiceMonthTest do
  use PlanfinBackend.DataCase

  import PlanfinBackend.AccountsFixtures

  alias PlanfinBackend.{Finance, Repo}
  alias PlanfinBackend.Expenses.Expense
  alias PlanfinBackend.Finance.{Bills, CyclePlan, Salary}

  @today ~D[2026-12-14]

  defp setup_group do
    {user, group} = user_with_group_fixture()

    {:ok, _checking} =
      Finance.create_account(
        group.id,
        %{name: "Conta", kind: "checking", balance: Decimal.new("5000")},
        ~D[2026-12-01]
      )

    {:ok, bb} =
      Finance.create_account(
        group.id,
        %{name: "BB", kind: "credit_card", closing_day: 5, due_day: 15},
        ~D[2026-10-01]
      )

    {:ok, nubank} =
      Finance.create_account(
        group.id,
        %{name: "Nubank", kind: "credit_card", closing_day: 25, due_day: 5},
        ~D[2026-10-01]
      )

    {:ok, _} =
      Salary.update_settings(group.id, %{
        salary_amount: Decimal.new("10000"),
        cycle_card_id: bb.id
      })

    %{user: user, group: group, bb: bb, nubank: nubank}
  end

  defp card_bill(ctx, card, name, day) do
    {:ok, bill} =
      Bills.create_bill(ctx.group.id, %{
        name: name,
        amount: Decimal.new("80"),
        due_day: day,
        account_id: card.id
      })

    bill
    |> Ecto.Changeset.change(inserted_at: ~N[2026-09-01 00:00:00])
    |> Repo.update!()
    |> Repo.preload([:account, subcategory: :category], force: true)
  end

  defp screen(ctx, month, name) do
    ctx.group.id
    |> Bills.occurrences_by_invoice(month, @today)
    |> Enum.find(&(&1.bill.name == name))
  end

  defp plan_dates(ctx) do
    {:ok, plan} = CyclePlan.build(ctx.group.id, @today)
    plan.current.card_bills |> Enum.map(&{&1.label, &1.date})
  end

  test "the screen reads a card bill by the invoice due in the month" do
    ctx = setup_group()
    card_bill(ctx, ctx.bb, "Simparic", 20)
    card_bill(ctx, ctx.nubank, "Netflix", 10)

    # BB closes 5, due 15: the invoice due in Jan takes 05/12 to 04/01
    assert %{month: {2026, 12}, due_date: ~D[2026-12-20]} = screen(ctx, {2027, 1}, "Simparic")
    assert %{month: {2026, 11}, due_date: ~D[2026-11-20]} = screen(ctx, {2026, 12}, "Simparic")
    # Nubank closes 25, due 5: the invoice due in Jan takes 25/11 to 24/12
    assert %{month: {2026, 12}, due_date: ~D[2026-12-10]} = screen(ctx, {2027, 1}, "Netflix")
  end

  test "a boleto bill stays in its calendar month" do
    ctx = setup_group()

    {:ok, checking} =
      Finance.get_account(ctx.group.id, hd(Finance.list_accounts(ctx.group.id)).id)

    boleto =
      Finance.list_accounts(ctx.group.id) |> Enum.find(&(&1.kind == "checking")) || checking

    {:ok, _} =
      Bills.create_bill(ctx.group.id, %{
        name: "Aluguel",
        amount: Decimal.new("1000"),
        due_day: 8,
        account_id: boleto.id
      })

    assert %{month: {2027, 1}, due_date: ~D[2027-01-08]} = screen(ctx, {2027, 1}, "Aluguel")
  end

  test "what the screen shows for the open invoice is what the plan lists, and charging it removes it from both" do
    ctx = setup_group()
    bill = card_bill(ctx, ctx.bb, "Simparic", 20)

    assert {"Simparic", ~D[2026-12-20]} in plan_dates(ctx)

    shown = screen(ctx, {2027, 1}, "Simparic")
    {:ok, _} = Bills.pay(ctx.group.id, ctx.user.id, bill, shown.month, shown.amount, @today)

    refute Enum.any?(plan_dates(ctx), &(elem(&1, 0) == "Simparic"))

    charged = Repo.get_by!(Expense, note: "Simparic")
    assert charged.date == @today
    assert %{status: "paid"} = screen(ctx, {2027, 1}, "Simparic")
    # the charge is not repeated by the automatic charge on the due day
    Bills.charge_due_card_bills(ctx.group.id, ~D[2026-12-21])

    assert Repo.aggregate(
             from(e in Expense, where: e.note == "Simparic" and e.date >= ^~D[2026-12-01]),
             :count
           ) == 1
  end

  test "skipping the occurrence the screen shows drops it from the plan" do
    ctx = setup_group()
    bill = card_bill(ctx, ctx.bb, "TotalPass", 26)
    shown = screen(ctx, {2027, 1}, "TotalPass")
    assert shown.month == {2026, 12}

    {:ok, _} = Bills.skip(ctx.group.id, bill, shown.month, nil, @today)
    refute Enum.any?(plan_dates(ctx), &(elem(&1, 0) == "TotalPass"))
    assert %{status: "skipped"} = screen(ctx, {2027, 1}, "TotalPass")
  end

  test "launching a later occurrence early waits for its own invoice instead of entering this one" do
    ctx = setup_group()
    bill = card_bill(ctx, ctx.bb, "Simparic", 20)

    # the 20/01 charge belongs to the invoice that starts on 05/01
    {:ok, _} = Bills.pay(ctx.group.id, ctx.user.id, bill, {2027, 1}, Decimal.new("80"), @today)

    assert Repo.get_by!(Expense, note: "Simparic").date == ~D[2027-01-05]
    # and the 20/12 charge still enters the open invoice, once
    assert {"Simparic", ~D[2026-12-20]} in plan_dates(ctx)
  end
end
