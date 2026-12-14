defmodule PlanfinBackendWeb.Schema.FinanceTypesTest do
  use PlanfinBackendWeb.ConnCase, async: true

  import PlanfinBackend.AccountsFixtures

  alias PlanfinBackend.{Accounts, Periods}

  @today "2026-10-03"

  defp setup_conn(conn) do
    {user, group} = user_with_group_fixture()
    user = PlanfinBackend.Repo.get!(PlanfinBackend.Accounts.User, user.id)
    token = Accounts.generate_user_api_token(user)

    {:ok, _} =
      Periods.create_period(
        group.id,
        %{
          start_date: ~D[2026-09-12],
          end_date: ~D[2026-10-12],
          daily_limit: Decimal.new("50.00"),
          total_budget: Decimal.new("2000.00")
        },
        ~D[2026-10-03]
      )

    {put_req_header(conn, "authorization", "Bearer #{token}"), user, group}
  end

  defp gql(conn, query, variables \\ %{}) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/graphql", Jason.encode!(%{query: query, variables: variables}))
    |> json_response(200)
  end

  @create """
  mutation($name: String!, $kind: String!, $balance: String, $closingDay: Int, $dueDay: Int, $today: String) {
    createFinancialAccount(name: $name, kind: $kind, balance: $balance, closingDay: $closingDay, dueDay: $dueDay, today: $today) {
      id name kind isPrimary balance closingDay dueDay
    }
  }
  """

  defp create_accounts(conn) do
    %{"data" => %{"createFinancialAccount" => checking}} =
      gql(conn, @create, %{name: "Conta", kind: "checking", balance: "1500.00", today: @today})

    %{"data" => %{"createFinancialAccount" => card}} =
      gql(conn, @create, %{
        name: "Cartão",
        kind: "credit_card",
        closingDay: 5,
        dueDay: 15,
        today: @today
      })

    {checking, card}
  end

  test "creates accounts and lists them with live balance", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {checking, card} = create_accounts(conn)

    assert checking["isPrimary"]
    assert checking["balance"] == "1500.00"
    assert card["balance"] == nil
    assert card["closingDay"] == 5

    resp = gql(conn, "query { financialAccounts(today: \"#{@today}\") { name kind balance } }")
    assert length(resp["data"]["financialAccounts"]) == 2
  end

  test "card purchase in installments shows up in invoices and pay_invoice settles it", %{
    conn: conn
  } do
    {conn, _user, _group} = setup_conn(conn)
    {checking, card} = create_accounts(conn)

    resp =
      gql(
        conn,
        """
        mutation($accountId: ID) {
          createExpense(amount: "300.00", date: "2026-10-02", accountId: $accountId, installments: 3, today: "2026-10-03") {
            id amount installmentNumber installmentCount countsInBudget account { id kind }
          }
        }
        """,
        %{accountId: card["id"]}
      )

    expense = resp["data"]["createExpense"]
    assert expense["amount"] == "100.00"
    assert expense["installmentCount"] == 3
    assert expense["account"]["kind"] == "credit_card"

    resp =
      gql(conn, """
      query { invoices(cardId: "#{card["id"]}", today: "#{@today}", past: 0) { month total status dueDate } }
      """)

    assert [
             %{
               "month" => "2026-10",
               "total" => "100.00",
               "status" => "open",
               "dueDate" => "2026-10-15"
             },
             %{"month" => "2026-11", "total" => "100.00"},
             %{"month" => "2026-12", "total" => "100.00"}
           ] = resp["data"]["invoices"]

    resp =
      gql(
        conn,
        """
        mutation($card: ID!, $from: ID!) {
          payInvoice(cardId: $card, month: "2026-10", fromAccountId: $from, amount: "100.00", date: "2026-10-14") {
            status paid remaining entries { id } paymentId
          }
        }
        """,
        %{card: card["id"], from: checking["id"]}
      )

    assert %{"status" => "paid", "remaining" => "0", "entries" => [_]} =
             resp["data"]["payInvoice"]

    resp = gql(conn, "query { financialAccounts(today: \"2026-10-14\") { kind balance } }")
    checking_now = Enum.find(resp["data"]["financialAccounts"], &(&1["kind"] == "checking"))
    assert checking_now["balance"] == "1400.00"

    # The payment just made can be undone ("desfazer")
    assert %{"paymentId" => payment_id} = resp_pay_invoice(conn, card, checking)
    assert is_binary(payment_id)

    assert gql(conn, "mutation { deleteTransfer(id: \"#{payment_id}\") }")["data"][
             "deleteTransfer"
           ]
  end

  test "an invoice lists its payments and a payment can be edited to pay another invoice", %{
    conn: conn
  } do
    {conn, _user, _group} = setup_conn(conn)
    {checking, card} = create_accounts(conn)

    pay = fn month ->
      gql(
        conn,
        """
        mutation($card: ID!, $from: ID!) {
          payInvoice(cardId: $card, month: "#{month}", fromAccountId: $from, amount: "50.00", date: "2026-10-14") { paymentId }
        }
        """,
        %{card: card["id"], from: checking["id"]}
      )["data"]["payInvoice"]["paymentId"]
    end

    payment_id = pay.("2026-10")

    payments = fn month ->
      gql(
        conn,
        """
        query($card: ID!) {
          invoice(cardId: $card, month: "#{month}", today: "2026-10-14") {
            paid payments { id amount date fromAccountName invoiceMonth }
          }
        }
        """,
        %{card: card["id"]}
      )["data"]["invoice"]
    end

    assert %{
             "paid" => "50.00",
             "payments" => [%{"id" => ^payment_id, "fromAccountName" => "Conta"}]
           } =
             payments.("2026-10")

    assert %{"paid" => "0", "payments" => []} = payments.("2026-11")

    resp =
      gql(
        conn,
        """
        mutation($id: ID!, $from: ID!) {
          updateInvoicePayment(id: $id, month: "2026-11", fromAccountId: $from, amount: "70.00", date: "2026-10-15") {
            amount date invoiceMonth
          }
        }
        """,
        %{id: payment_id, from: checking["id"]}
      )

    assert %{"amount" => "70.00", "date" => "2026-10-15", "invoiceMonth" => "2026-11"} =
             resp["data"]["updateInvoicePayment"]

    assert %{"paid" => "0", "payments" => []} = payments.("2026-10")
    assert %{"paid" => "70.00", "payments" => [%{"id" => ^payment_id}]} = payments.("2026-11")
  end

  defp resp_pay_invoice(conn, card, checking) do
    gql(
      conn,
      """
      mutation($card: ID!, $from: ID!) {
        payInvoice(cardId: $card, month: "2026-11", fromAccountId: $from, amount: "10.00", date: "2026-10-14") { paymentId }
      }
      """,
      %{card: card["id"], from: checking["id"]}
    )["data"]["payInvoice"]
  end

  test "installmentsDue lists the installments of each card's invoice due in the month", %{
    conn: conn
  } do
    {conn, user, group} = setup_conn(conn)
    {_checking, bb} = create_accounts(conn)

    %{"data" => %{"createFinancialAccount" => nubank}} =
      gql(conn, @create, %{name: "Nubank", kind: "credit_card", closingDay: 28, dueDay: 5})

    purchase = fn card, amount, date, installments ->
      {:ok, _} =
        PlanfinBackend.Expenses.create_expense(group.id, user.id, %{
          amount: Decimal.new(amount),
          date: date,
          account_id: card["id"],
          counts_in_budget: false,
          installments: installments,
          today: ~D[2027-03-01]
        })
    end

    # BB (closes 5, due 15): parcels on the invoices due 15/04, 15/05 and 15/06.
    purchase.(bb, "300.00", ~D[2027-03-10], 3)
    # Nubank (closes 28, due 5): parcel 1 on the invoice closing 28/04, due 05/05.
    purchase.(nubank, "200.00", ~D[2027-03-29], 2)
    # A one-off purchase on the BB invoice due in May is not an installment.
    purchase.(bb, "80.00", ~D[2027-04-20], 1)

    resp =
      gql(conn, """
      query {
        installmentsDue(month: "2027-05", today: "2027-03-01") {
          cardId month dueDate total entries { amount installmentNumber installmentCount }
        }
      }
      """)

    assert resp["errors"] == nil
    invoices = Enum.sort_by(resp["data"]["installmentsDue"], & &1["dueDate"])

    assert [
             %{
               "cardId" => nubank_id,
               "month" => "2027-04",
               "dueDate" => "2027-05-05",
               "entries" => [%{"amount" => "100.00", "installmentNumber" => 1}]
             },
             %{
               "cardId" => bb_id,
               "month" => "2027-05",
               "dueDate" => "2027-05-17",
               "total" => "180.00",
               "entries" => [
                 %{"amount" => "100.00", "installmentNumber" => 2, "installmentCount" => 3}
               ]
             }
           ] = invoices

    assert nubank_id == nubank["id"]
    assert bb_id == bb["id"]
  end

  test "setAccountBalance reconciles and accountMovements lists history", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {checking, _card} = create_accounts(conn)

    resp =
      gql(conn, """
      mutation { setAccountBalance(id: "#{checking["id"]}", balance: "999.90", today: "#{@today}") { balance } }
      """)

    assert resp["data"]["setAccountBalance"]["balance"] == "999.90"

    resp =
      gql(conn, """
      query { accountMovements(accountId: "#{checking["id"]}") { kind amount } }
      """)

    assert resp["data"]["accountMovements"] == []
  end

  test "rejects accounts of another group", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {_other_user, other_group} = user_with_group_fixture()

    {:ok, foreign} =
      PlanfinBackend.Finance.create_account(other_group.id, %{name: "X", kind: "checking"})

    resp = gql(conn, "query { accountMovements(accountId: \"#{foreign.id}\") { id } }")
    assert [%{"message" => "Account not found"}] = resp["errors"]
  end

  test "recurring bill lifecycle and finance panel", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {checking, _card} = create_accounts(conn)

    resp =
      gql(
        conn,
        """
        mutation($account: ID!) {
          createRecurringBill(name: "Aluguel", amount: "1000.00", dueDay: 10, accountId: $account) {
            id name dueDay account { kind }
          }
        }
        """,
        %{account: checking["id"]}
      )

    bill = resp["data"]["createRecurringBill"]
    assert bill["account"]["kind"] == "checking"

    month = Date.utc_today() |> Date.to_iso8601() |> String.slice(0, 7)

    resp =
      gql(conn, """
      query { billOccurrences(month: "#{month}") { status amount bill { name } } }
      """)

    assert [%{"bill" => %{"name" => "Aluguel"}, "amount" => "1000.00"}] =
             resp["data"]["billOccurrences"]

    resp =
      gql(conn, """
      query { financePanel(today: "#{@today}") { hasAccounts available committed free horizonDate commitments { kind label } } }
      """)

    panel = resp["data"]["financePanel"]
    assert panel["hasAccounts"]
    assert panel["available"] == "1500.00"

    resp =
      gql(
        conn,
        """
        mutation($bill: ID!) {
          payBill(billId: $bill, month: "#{month}", amount: "987.65", date: "#{Date.utc_today()}") { status amount expenseId }
        }
        """,
        %{bill: bill["id"]}
      )

    assert %{"status" => "paid", "amount" => "987.65"} = resp["data"]["payBill"]

    resp =
      gql(conn, """
      mutation { unpayBill(billId: "#{bill["id"]}", month: "#{month}") }
      """)

    assert resp["data"]["unpayBill"] == true

    # Paid from another account than the bill's (quick pay on the plan)
    %{"data" => %{"createFinancialAccount" => other}} =
      gql(conn, @create, %{
        name: "Nubank conta",
        kind: "checking",
        balance: "500.00",
        today: @today
      })

    resp =
      gql(
        conn,
        """
        mutation($bill: ID!, $account: ID!) {
          payBill(billId: $bill, month: "#{month}", amount: "1000.00", date: "#{Date.utc_today()}", accountId: $account) { status expenseId }
        }
        """,
        %{bill: bill["id"], account: other["id"]}
      )

    assert %{"status" => "paid", "expenseId" => expense_id} = resp["data"]["payBill"]

    assert PlanfinBackend.Repo.get!(PlanfinBackend.Expenses.Expense, expense_id).account_id ==
             other["id"]

    assert gql(conn, """
           mutation { unpayBill(billId: "#{bill["id"]}", month: "#{month}", reopen: true) }
           """)["data"]["unpayBill"]

    resp = gql(conn, "mutation { deleteRecurringBill(id: \"#{bill["id"]}\") }")
    assert resp["data"]["deleteRecurringBill"] == true
    assert gql(conn, "query { recurringBills { id } }")["data"]["recurringBills"] == []
  end

  test "allowancePlan exposes the parts of its math", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {_checking, _card} = create_accounts(conn)

    gql(
      conn,
      ~s|mutation { updateFinancialSettings(salaryAmount: "6000.00", today: "#{@today}") { salaryAmount } }|
    )

    resp =
      gql(conn, """
      query { allowancePlan(today: "#{@today}") {
        free invoiceStatus planResult planUntil goalDays goalDaily goalAmount cash cashUntil capped amount } }
      """)

    plan = resp["data"]["allowancePlan"]
    assert plan["invoiceStatus"] == "open"
    assert plan["goalDaily"] == "50.00"
    assert is_integer(plan["goalDays"]) and plan["goalDays"] > 0
    assert plan["cashUntil"] == "2026-10-12"
    assert is_boolean(plan["capped"])
    assert is_binary(plan["planUntil"])

    assert Decimal.equal?(
             Decimal.sub(Decimal.new(plan["planResult"]), Decimal.new(plan["goalAmount"])),
             Decimal.new(plan["free"])
           )
  end

  test "salary settings, proposal, panel info and register salary", %{conn: conn} do
    {conn, _user, _group} = setup_conn(conn)
    {_checking, _card} = create_accounts(conn)

    resp =
      gql(conn, """
      mutation { updateFinancialSettings(salaryAmount: "6000.00", today: "#{@today}") {
        salaryAmount salaryBusinessDay upcomingSalaryDates { month date isManual } } }
      """)

    settings = resp["data"]["updateFinancialSettings"]
    assert settings["salaryAmount"] == "6000.00"
    assert settings["salaryBusinessDay"] == 10

    assert [%{"month" => "2026-10", "date" => "2026-10-13", "isManual" => false} | _] =
             settings["upcomingSalaryDates"]

    resp =
      gql(conn, """
      mutation { setSalaryDate(month: "2026-10", date: "2026-10-09") }
      """)

    assert resp["data"]["setSalaryDate"] == true

    resp =
      gql(
        conn,
        "query { financialSettings(today: \"#{@today}\") { upcomingSalaryDates { date isManual } } }"
      )

    assert [%{"date" => "2026-10-09", "isManual" => true} | _] =
             resp["data"]["financialSettings"]["upcomingSalaryDates"]

    resp =
      gql(
        conn,
        "query { cycleProposal(today: \"#{@today}\") { startDate endDate days salary available } }"
      )

    assert %{"startDate" => "2026-10-09", "salary" => "6000.00"} = resp["data"]["cycleProposal"]

    resp =
      gql(conn, """
      query { financePanel(today: "2026-10-10") { horizonDate salary { configured pending nextSalaryDate } } }
      """)

    assert %{"configured" => true, "pending" => true} = resp["data"]["financePanel"]["salary"]

    resp =
      gql(
        conn,
        "mutation { registerSalary(date: \"2026-10-09\") { amount type countsInBudget } }"
      )

    assert %{"amount" => "6000.00", "type" => "income", "countsInBudget" => false} =
             resp["data"]["registerSalary"]

    resp =
      gql(conn, "query { financePanel(today: \"2026-10-10\") { available salary { pending } } }")

    assert %{"available" => "7500.00", "salary" => %{"pending" => false}} =
             resp["data"]["financePanel"]
  end
end
