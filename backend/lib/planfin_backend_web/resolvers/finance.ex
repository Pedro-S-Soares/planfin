defmodule PlanfinBackendWeb.Resolvers.Finance do
  require Ecto.Query

  alias PlanfinBackend.{Expenses, Finance}

  alias PlanfinBackend.Finance.{
    Allowance,
    Bills,
    CycleCard,
    CyclePlan,
    MonthPlan,
    Invoices,
    Panel,
    Quotas,
    Salary
  }

  alias PlanfinBackendWeb.Resolvers.Budget

  # ---- Queries ----

  def list_accounts(_parent, args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)
    today = today(args)
    {:ok, group.id |> Finance.list_accounts() |> Enum.map(&format_account(&1, today))}
  end

  def list_accounts(_parent, _args, context), do: access_error(context)

  def list_invoices(_parent, %{card_id: card_id} = args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)

    with {:ok, card} <- fetch_card(group.id, card_id) do
      past = args |> Map.get(:past, 3) |> max(0) |> min(24)

      {:ok,
       card
       |> Invoices.list(today(args), past)
       |> Enum.map(&(&1 |> Invoices.with_payments(card) |> format_invoice()))}
    end
  end

  def list_invoices(_parent, _args, context), do: access_error(context)

  def get_invoice(_parent, %{card_id: card_id, month: month} = args, %{
        context: %{current_group: group}
      }) do
    charge_card_bills(group.id, args)

    with {:ok, card} <- fetch_card(group.id, card_id),
         {:ok, month} <- parse_month(month) do
      quotas =
        group.id
        |> Quotas.list()
        |> Enum.filter(&(&1.account_id == card.id and Bills.exists_in?(&1, month)))
        |> Enum.map(&(&1 |> Quotas.status(month) |> format_quota_status()))

      {:ok,
       card
       |> Invoices.build(month, today(args), with_entries: true)
       |> Invoices.with_payments(card)
       |> format_invoice()
       |> Map.put(:quotas, quotas)}
    end
  end

  def get_invoice(_parent, _args, context), do: access_error(context)

  def installments_due(_parent, %{month: month} = args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)

    with {:ok, month} <- parse_month(month) do
      {:ok,
       group.id
       |> PlanfinBackend.Finance.list_accounts()
       |> Enum.filter(&(&1.kind == "credit_card"))
       |> Enum.flat_map(&Invoices.with_installments_due_in(&1, month, today(args)))
       |> Enum.map(&format_invoice/1)}
    end
  end

  def installments_due(_parent, _args, context), do: access_error(context)

  def list_movements(_parent, %{account_id: id} = args, %{context: %{current_group: group}}) do
    with {:ok, account} <- fetch_account(group.id, id) do
      limit = args |> Map.get(:limit, 50) |> max(1) |> min(200)

      {:ok,
       account
       |> Finance.list_movements(limit)
       |> Enum.map(fn m ->
         %{m | date: Date.to_iso8601(m.date), amount: Decimal.to_string(m.amount)}
       end)}
    end
  end

  def list_movements(_parent, _args, context), do: access_error(context)

  def panel(_parent, args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)
    today = today(args)
    horizon = horizon(group.id, today)

    panel =
      group.id
      |> Panel.build(today, horizon)
      |> format_panel()
      |> Map.put(:salary, format_salary_info(Salary.panel_info(group.id, today)))

    {:ok, panel}
  end

  def panel(_parent, _args, context), do: access_error(context)

  def get_settings(_parent, args, %{context: %{current_group: group}}) do
    {:ok, format_settings(group.id, Salary.get_settings(group.id), today(args))}
  end

  def get_settings(_parent, _args, context), do: access_error(context)

  def cycle_proposal(_parent, args, %{context: %{current_group: group}}) do
    case Salary.proposal(group.id, today(args)) do
      nil -> {:ok, nil}
      p -> {:ok, format_proposal(p)}
    end
  end

  def cycle_proposal(_parent, _args, context), do: access_error(context)

  def allowance_plan(_parent, args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)
    {:ok, group.id |> Allowance.build(today(args), as_closed(args)) |> format_allowance()}
  end

  def allowance_plan(_parent, _args, context), do: access_error(context)

  def reserve_status(_parent, args, %{context: %{current_group: group}}) do
    status = Allowance.reserve_status(group.id, today(args))
    {:ok, %{goal: decimal_string(status.goal), total: Decimal.to_string(status.total)}}
  end

  def reserve_status(_parent, _args, context), do: access_error(context)

  def distribute_allowance(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    amount_result =
      case args[:amount] do
        nil -> {:ok, nil}
        value -> parse_decimal(value)
      end

    with {:ok, amount} <- amount_result do
      case Allowance.distribute(group.id, user.id, today(args), amount, as_closed(args)) do
        {:ok, plan} -> {:ok, format_allowance(plan)}
        {:error, :not_available} -> {:error, "Allowance is not available now"}
        {:error, :invalid_amount} -> {:error, "Amount exceeds what is left over"}
        {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
        {:error, reason} -> {:error, inspect(reason)}
      end
    end
  end

  def distribute_allowance(_parent, _args, context), do: access_error(context)

  def month_plan(_parent, args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)

    case MonthPlan.build(group.id, today(args)) do
      {:ok, plan} -> {:ok, format_month_plan(plan)}
      {:error, :salary_not_configured} -> {:ok, nil}
    end
  end

  def month_plan(_parent, _args, context), do: access_error(context)

  def cycle_plan(_parent, args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)
    PlanfinBackend.Finance.Benefits.credit_due(group.id, today(args))

    case CyclePlan.build(group.id, today(args), as_closed(args)) do
      {:ok, plan} -> {:ok, format_cycle_plan(plan)}
      {:error, _} -> {:ok, nil}
    end
  end

  def cycle_plan(_parent, _args, context), do: access_error(context)

  defp as_closed(args), do: [as_closed: args[:as_closed] == true]

  def set_partner_income(_parent, %{month: month} = args, %{context: %{current_group: group}}) do
    with {:ok, m} <- parse_month(month),
         {:ok, amount} <- parse_optional_amount(args[:amount]),
         {:ok, _bill} <- CyclePlan.set_partner_income(group.id, m, amount) do
      {:ok, group.id |> CyclePlan.partner_income(m, today(args)) |> format_partner()}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, :already_received} -> {:error, "Already received: undo it in the bills first"}
      {:error, :account_not_found} -> {:error, "Account not found"}
      {:error, msg} when is_binary(msg) -> {:error, msg}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  def set_partner_income(_parent, _args, context), do: access_error(context)

  defp parse_optional_amount(value) when value in [nil, ""], do: {:ok, nil}
  defp parse_optional_amount(value), do: parse_decimal(value)

  def set_invoice_total(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, card} <- fetch_card(group.id, args.card_id),
         {:ok, month} <- parse_month(args.month),
         {:ok, total} <- parse_decimal(args.total),
         {:ok, invoice} <- Invoices.set_total(group.id, user.id, card, month, total, today(args)) do
      {:ok, format_invoice(invoice)}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} when is_binary(msg) -> {:error, msg}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  def set_invoice_total(_parent, _args, context), do: access_error(context)

  def apply_daily_goal(_parent, %{daily: daily} = args, %{context: %{current_group: group}}) do
    with {:ok, daily} <- parse_decimal(daily),
         {:ok, end_date} <- parse_optional_date(args[:end_date]),
         {:ok, start_date} <- parse_optional_date(args[:start_date]) do
      case MonthPlan.apply_goal(group.id, daily, today(args), end_date, start_date) do
        {:ok, period} -> {:ok, Budget.format_period(period, nil)}
        {:error, :salary_not_configured} -> {:error, "Salary amount not configured"}
        {:error, :invalid_goal} -> {:error, "Invalid amount"}
        {:error, :invalid_end_date} -> {:error, "End date must be after the start date"}
        {:error, :invalid_start_date} -> {:error, "Start date cannot be in the past"}
        {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
        {:error, reason} -> {:error, inspect(reason)}
      end
    end
  end

  def apply_daily_goal(_parent, _args, context), do: access_error(context)

  def list_bills(_parent, _args, %{context: %{current_group: group}}) do
    {:ok, group.id |> Bills.list_bills() |> Enum.map(&format_bill/1)}
  end

  def list_bills(_parent, _args, context), do: access_error(context)

  def bill_occurrences(_parent, %{month: month} = args, %{context: %{current_group: group}}) do
    charge_card_bills(group.id, args)

    with {:ok, month} <- parse_month(month) do
      {:ok,
       group.id
       |> Bills.occurrences_by_invoice(month, today(args))
       |> Enum.map(&format_occurrence/1)}
    end
  end

  def bill_occurrences(_parent, _args, context), do: access_error(context)

  # ---- Mutations ----

  def update_settings(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, attrs} <- settings_attrs(args),
         {:ok, settings} <- Salary.update_settings(group.id, attrs) do
      {:ok, format_settings(group.id, settings, today(args))}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, :account_not_found} -> {:error, "Account not found"}
      {:error, msg} -> {:error, msg}
    end
  end

  def update_settings(_parent, _args, context), do: access_error(context)

  def set_salary_date(_parent, %{month: month} = args, %{context: %{current_group: group}}) do
    with {:ok, month} <- parse_month(month),
         :ok <- put_month_amount(group.id, month, args),
         :ok <- put_month_date(group.id, month, args) do
      {:ok, true}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} -> {:error, msg}
    end
  end

  def set_salary_date(_parent, _args, context), do: access_error(context)

  def register_salary(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, date} <- parse_date(args.date),
         {:ok, month} <- parse_salary_month(args[:month], date),
         {:ok, amount} <- salary_amount_arg(group.id, month, args[:amount]),
         {:ok, expense} <- Salary.register(group.id, user.id, amount, date, month) do
      {:ok, Budget.format_expense(expense)}
    else
      {:error, :already_registered} -> {:error, "This month's salary is already registered"}
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} when is_binary(msg) -> {:error, msg}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  def register_salary(_parent, _args, context), do: access_error(context)

  def unregister_salary(_parent, %{month: month}, %{context: %{current_group: group}}) do
    with {:ok, month} <- parse_month(month) do
      case Salary.unregister(group.id, month) do
        :ok -> {:ok, true}
        {:error, :not_found} -> {:error, "This month's salary is not registered"}
      end
    end
  end

  def unregister_salary(_parent, _args, context), do: access_error(context)

  defp put_month_amount(group_id, month, args) do
    case Map.fetch(args, :amount) do
      :error ->
        :ok

      {:ok, value} when value in [nil, ""] ->
        with {:ok, _} <- Salary.set_month(group_id, month, %{amount: nil}), do: :ok

      {:ok, value} ->
        with {:ok, amount} <- parse_decimal(value),
             {:ok, _} <- Salary.set_month(group_id, month, %{amount: amount}),
             do: :ok
    end
  end

  defp put_month_date(group_id, month, args) do
    case Map.fetch(args, :date) do
      :error ->
        :ok

      {:ok, nil} ->
        Salary.clear_salary_date(group_id, month)

      {:ok, value} ->
        with {:ok, date} <- parse_date(value),
             {:ok, _} <- Salary.set_salary_date(group_id, month, date),
             do: :ok
    end
  end

  defp parse_salary_month(nil, date), do: {:ok, {date.year, date.month}}
  defp parse_salary_month(month, _date), do: parse_month(month)

  defp salary_amount_arg(group_id, month, nil) do
    case Salary.salary_amount(group_id, month) do
      nil -> {:error, "Salary amount not configured"}
      amount -> {:ok, amount}
    end
  end

  defp salary_amount_arg(_group_id, _month, value), do: parse_decimal(value)

  def create_bill(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, amount} <- parse_decimal(args.amount),
         {:ok, once_month} <- parse_once_month(args[:once_month]),
         {:ok, last_month} <- parse_once_month(args[:last_month]),
         {:ok, bill} <-
           Bills.create_bill(group.id, %{
             name: args.name,
             amount: amount,
             due_day: args.due_day,
             account_id: args.account_id,
             subcategory_id: args[:subcategory_id],
             direction: args[:direction] || "expense",
             once_month: once_month,
             last_month: last_month,
             kind: args[:kind] || "fixed",
             no_due_day: args[:no_due_day] || false
           }) do
      {:ok, format_bill(bill)}
    else
      error -> bill_error(error)
    end
  end

  def create_bill(_parent, _args, context), do: access_error(context)

  def update_bill(_parent, %{id: id} = args, %{context: %{current_group: group}}) do
    with {:ok, bill} <- fetch_bill(group.id, id),
         {:ok, attrs} <- bill_attrs(args),
         {:ok, bill} <- Bills.update_bill(bill, attrs) do
      {:ok, format_bill(bill)}
    else
      error -> bill_error(error)
    end
  end

  def update_bill(_parent, _args, context), do: access_error(context)

  def delete_bill(_parent, %{id: id}, %{context: %{current_group: group}}) do
    with {:ok, bill} <- fetch_bill(group.id, id),
         {:ok, _} <- Bills.deactivate_bill(bill) do
      {:ok, true}
    end
  end

  def delete_bill(_parent, _args, context), do: access_error(context)

  def pay_bill(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, bill} <- fetch_bill(group.id, args.bill_id),
         {:ok, month} <- parse_month(args.month),
         {:ok, amount} <- parse_decimal(args.amount),
         {:ok, date} <- parse_date(args.date),
         {:ok, account_id} <- optional_account_id(group.id, args[:account_id]),
         {:ok, occurrence} <-
           Bills.pay(group.id, user.id, bill, month, amount, date, account_id: account_id) do
      {:ok, format_occurrence(occurrence)}
    else
      {:error, %Ecto.Changeset{} = cs} ->
        if Keyword.has_key?(cs.errors, :bill_id),
          do: {:error, "This month is already paid"},
          else: {:error, Budget.format_errors(cs)}

      {:error, msg} when is_binary(msg) ->
        {:error, msg}

      {:error, :already_paid} ->
        {:error, "This month is already paid"}

      {:error, :quota_not_payable} ->
        {:error, "A spending quota is not paid; record its purchases instead"}

      {:error, reason} ->
        {:error, inspect(reason)}
    end
  end

  def pay_bill(_parent, _args, context), do: access_error(context)

  def unpay_bill(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, bill} <- fetch_bill(group.id, args.bill_id),
         {:ok, month} <- parse_month(args.month) do
      case Bills.unpay(group.id, bill, month, reopen: args[:reopen] == true) do
        :ok -> {:ok, true}
        {:error, :not_found} -> {:error, "This month is not paid"}
      end
    end
  end

  def unpay_bill(_parent, _args, context), do: access_error(context)

  def skip_bill(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, bill} <- fetch_bill(group.id, args.bill_id),
         {:ok, month} <- parse_month(args.month) do
      case Bills.skip(group.id, bill, month, args[:note], today(args)) do
        {:ok, occurrence} -> {:ok, format_occurrence(occurrence)}
        {:error, :already_paid} -> {:error, "This month is already paid"}
        {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      end
    end
  end

  def skip_bill(_parent, _args, context), do: access_error(context)

  def unskip_bill(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, bill} <- fetch_bill(group.id, args.bill_id),
         {:ok, month} <- parse_month(args.month) do
      case Bills.unskip(group.id, bill, month) do
        :ok -> {:ok, true}
        {:error, :not_found} -> {:error, "This month is not skipped"}
      end
    end
  end

  def unskip_bill(_parent, _args, context), do: access_error(context)

  def create_account(_parent, args, %{context: %{current_group: group}}) do
    attrs = %{
      name: args.name,
      kind: args.kind,
      closing_day: args[:closing_day],
      due_day: args[:due_day],
      credit_day: args[:credit_day],
      owner_user_id: parse_int(args[:owner_user_id])
    }

    with {:ok, attrs} <- put_decimal(attrs, :balance, args[:balance]),
         {:ok, attrs} <- put_decimal(attrs, :monthly_credit, args[:monthly_credit]),
         :ok <- validate_owner(group.id, attrs.owner_user_id),
         {:ok, account} <- Finance.create_account(group.id, attrs, today(args)) do
      {:ok, format_account(account, today(args))}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} -> {:error, msg}
    end
  end

  def create_account(_parent, _args, context), do: access_error(context)

  def update_account(_parent, %{id: id} = args, %{context: %{current_group: group}}) do
    attrs =
      args
      |> Map.take([:name, :closing_day, :due_day, :credit_day])
      |> then(fn a ->
        if Map.has_key?(args, :owner_user_id),
          do: Map.put(a, :owner_user_id, parse_int(args.owner_user_id)),
          else: a
      end)

    with {:ok, attrs} <- put_optional_decimal(attrs, :invoice_goal, args),
         {:ok, attrs} <- put_optional_decimal(attrs, :monthly_credit, args),
         {:ok, account} <- fetch_account(group.id, id),
         :ok <- validate_owner(group.id, Map.get(attrs, :owner_user_id)),
         {:ok, account} <- Finance.update_account(account, attrs) do
      {:ok, format_account(account, Date.utc_today())}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} -> {:error, msg}
    end
  end

  def update_account(_parent, _args, context), do: access_error(context)

  def make_primary(_parent, %{id: id}, %{context: %{current_group: group}}) do
    with {:ok, account} <- fetch_account(group.id, id),
         {:ok, account} <- Finance.make_primary(account) do
      {:ok, format_account(account, Date.utc_today())}
    else
      {:error, :not_checking} -> {:error, "Only a checking account can be primary"}
      {:error, msg} -> {:error, msg}
    end
  end

  def make_primary(_parent, _args, context), do: access_error(context)

  def archive_account(_parent, %{id: id}, %{context: %{current_group: group}}) do
    with {:ok, account} <- fetch_account(group.id, id),
         {:ok, _} <- Finance.archive_account(account) do
      {:ok, true}
    end
  end

  def archive_account(_parent, _args, context), do: access_error(context)

  def set_balance(_parent, %{id: id, balance: balance} = args, %{
        context: %{current_group: group}
      }) do
    with {:ok, account} <- fetch_account(group.id, id),
         {:ok, amount} <- parse_decimal(balance),
         {:ok, account} <- Finance.set_balance(account, amount, today(args)) do
      {:ok, format_account(account, today(args))}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, msg} -> {:error, msg}
    end
  end

  def set_balance(_parent, _args, context), do: access_error(context)

  def create_transfer(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, amount} <- parse_decimal(args.amount),
         {:ok, date} <- parse_date(args.date),
         {:ok, transfer} <-
           Finance.create_transfer(group.id, user.id, %{
             from_account_id: args.from_account_id,
             to_account_id: args.to_account_id,
             amount: amount,
             date: date,
             kind: args[:kind] || "other",
             note: args[:note]
           }) do
      {:ok, format_transfer(transfer)}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, :not_found} -> {:error, "Account not found"}
      {:error, msg} -> {:error, msg}
    end
  end

  def create_transfer(_parent, _args, context), do: access_error(context)

  def update_invoice_payment(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, month} <- parse_month(args.month),
         {:ok, amount} <- parse_decimal(args.amount),
         {:ok, date} <- parse_date(args.date),
         {:ok, transfer} <-
           Finance.update_card_payment(group.id, args.id, %{
             from_account_id: args.from_account_id,
             amount: amount,
             date: date,
             invoice_month: Invoices.month_date(month)
           }) do
      {:ok, transfer |> PlanfinBackend.Repo.preload(:from_account) |> format_payment()}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, :not_found} -> {:error, "Payment not found"}
      {:error, msg} -> {:error, msg}
    end
  end

  def update_invoice_payment(_parent, _args, context), do: access_error(context)

  def delete_transfer(_parent, %{id: id}, %{context: %{current_group: group}}) do
    case Finance.delete_transfer(group.id, id) do
      {:ok, _} -> {:ok, true}
      {:error, :not_found} -> {:error, "Transfer not found"}
    end
  end

  def delete_transfer(_parent, _args, context), do: access_error(context)

  def pay_invoice(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, card} <- fetch_card(group.id, args.card_id),
         {:ok, month} <- parse_month(args.month),
         {:ok, amount} <- parse_decimal(args.amount),
         {:ok, date} <- parse_date(args.date),
         {:ok, transfer} <-
           Finance.create_transfer(group.id, user.id, %{
             from_account_id: args.from_account_id,
             to_account_id: card.id,
             amount: amount,
             date: date,
             kind: "card_payment",
             invoice_month: Invoices.month_date(month)
           }) do
      {:ok,
       card
       |> Invoices.build(month, date, with_entries: true)
       |> format_invoice()
       |> Map.put(:payment_id, transfer.id)}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, Budget.format_errors(cs)}
      {:error, :not_found} -> {:error, "Account not found"}
      {:error, msg} -> {:error, msg}
    end
  end

  def pay_invoice(_parent, _args, context), do: access_error(context)

  def assign_entries(_parent, %{account_id: id, from_date: from}, %{
        context: %{current_group: group}
      }) do
    with {:ok, from} <- parse_date(from) do
      case Expenses.assign_unassigned_to_account(group.id, id, from) do
        {:ok, count} -> {:ok, count}
        {:error, :account_not_found} -> {:error, "Account not found"}
      end
    end
  end

  def assign_entries(_parent, _args, context), do: access_error(context)

  # ---- Formatting ----

  @doc false
  def horizon(group_id, today), do: PlanfinBackend.Finance.Salary.horizon(group_id, today)

  defp format_panel(panel) do
    %{
      has_accounts: panel.has_accounts,
      primary_account_id: panel.primary_account_id,
      available: decimal_string(panel.available),
      committed: Decimal.to_string(panel.committed),
      free: decimal_string(panel.free),
      horizon_date: Date.to_iso8601(panel.horizon_date),
      commitments:
        Enum.map(panel.commitments, fn c ->
          %{
            c
            | due_date: Date.to_iso8601(c.due_date),
              amount: Decimal.to_string(c.amount),
              month: Invoices.format_month(c.month)
          }
        end)
    }
  end

  defp format_salary_info(info) do
    %{
      configured: info.configured,
      amount: decimal_string(info.amount),
      cycle_start_date: info.cycle_start_date && Date.to_iso8601(info.cycle_start_date),
      next_salary_date: info.next_salary_date && Date.to_iso8601(info.next_salary_date),
      pending: info.pending
    }
  end

  defp format_settings(group_id, settings, today) do
    cycle = group_id |> Finance.list_accounts() |> CycleCard.resolve(settings)

    upcoming =
      if Salary.configured?(settings) do
        group_id
        |> Salary.upcoming(today)
        |> Enum.map(fn u ->
          %{
            month: Invoices.format_month(u.month),
            date: Date.to_iso8601(u.date),
            is_manual: u.is_manual,
            amount: decimal_string(u.amount),
            paid: u.paid,
            paid_amount: decimal_string(u.paid_amount),
            paid_on: u.paid_on && Date.to_iso8601(u.paid_on)
          }
        end)
      else
        []
      end

    %{
      salary_amount: decimal_string(settings.salary_amount),
      salary_business_day: settings.salary_business_day,
      salary_account_id: settings.salary_account_id,
      cycle_card_id: settings.cycle_card_id,
      effective_cycle_card_id: cycle.card && cycle.card.id,
      replaced_cycle_card_name: cycle.replaced && cycle.replaced.name,
      reserve_goal: decimal_string(settings.reserve_goal),
      upcoming_salary_dates: upcoming
    }
  end

  defp format_allowance(plan) do
    %{
      cycle_end_date: Date.to_iso8601(plan.cycle_end_date),
      opens_on: Date.to_iso8601(plan.opens_on),
      free: Decimal.to_string(plan.free),
      shortfall: Decimal.to_string(plan.shortfall),
      invoice_status: plan.invoice_status,
      plan_result: decimal_string(plan.plan_result),
      plan_until: plan.plan_until && Date.to_iso8601(plan.plan_until),
      plan_spent_today: decimal_string(plan.plan_spent_today),
      goal_days: plan.goal_days,
      goal_daily: decimal_string(plan.goal_daily),
      goal_amount: decimal_string(plan.goal_amount),
      cash: Decimal.to_string(plan.cash),
      cash_until: Date.to_iso8601(plan.cash_until),
      capped: plan.capped,
      amount: Decimal.to_string(plan.amount),
      can_distribute: plan.can_distribute,
      distributed: Decimal.to_string(plan.distributed),
      shares:
        Enum.map(plan.shares, fn %{account: a, amount: amount} ->
          owner = a.owner_user

          %{
            account_id: a.id,
            account_name: a.name,
            owner_name: owner && (owner.name || owner.email |> String.split("@") |> hd()),
            amount: Decimal.to_string(amount)
          }
        end)
    }
  end

  defp format_cycle_plan(plan) do
    %{
      card_id: plan.card.id,
      card_name: plan.card.name,
      replaced_card_name: plan.replaced_card && plan.replaced_card.name,
      current: format_cycle_block(plan.current),
      next: format_cycle_block(plan.next)
    }
  end

  defp format_cycle_block(b) do
    item = fn i ->
      %{
        label: i.label,
        date: Date.to_iso8601(i.date),
        amount: Decimal.to_string(i.amount),
        bill_id: Map.get(i, :bill_id),
        month: i |> Map.get(:month) |> then(&(&1 && Invoices.format_month(&1))),
        is_card: Map.get(i, :card?),
        status: Map.get(i, :status),
        account_id: Map.get(i, :account_id),
        card_id: Map.get(i, :card_id),
        card_name: Map.get(i, :card_name),
        invoice_month: i |> Map.get(:invoice_month) |> then(&(&1 && Invoices.format_month(&1))),
        purchase_start: i |> Map.get(:purchase_start) |> then(&(&1 && Date.to_iso8601(&1))),
        last_purchase_date:
          i |> Map.get(:last_purchase_date) |> then(&(&1 && Date.to_iso8601(&1))),
        invoice_total: i |> Map.get(:invoice_total) |> then(&(&1 && Decimal.to_string(&1))),
        invoice_paid: i |> Map.get(:invoice_paid) |> then(&(&1 && Decimal.to_string(&1))),
        card_bills_amount:
          i |> Map.get(:card_bills_amount) |> then(&(&1 && Decimal.to_string(&1)))
      }
    end

    items = fn list -> Enum.map(list, item) end
    date = fn d -> d && Date.to_iso8601(d) end

    %{
      status: b.status,
      invoice_month: Invoices.format_month(b.invoice_month),
      purchase_start: date.(b.purchase_start),
      last_purchase_date: date.(b.last_purchase_date),
      due_date: date.(b.due_date),
      salary_date: date.(b.salary_date),
      window_end: date.(b.window_end),
      balance: decimal_string(b.balance),
      has_primary: b.has_primary,
      salaries: items.(b.salaries),
      partner: format_partner(b.partner),
      incomes: items.(b.incomes),
      benefits: items.(b.benefits),
      vouchers:
        Enum.map(b.vouchers, fn v ->
          %{
            account_id: v.account_id,
            label: v.label,
            balance: Decimal.to_string(v.balance),
            credits: items.(v.credits),
            total: Decimal.to_string(v.total),
            spent: Decimal.to_string(v.spent),
            until: Date.to_iso8601(v.until)
          }
        end),
      invoice: b.invoice && item.(b.invoice),
      card_bills: items.(b.card_bills),
      installments: items.(b.installments),
      other_cards: items.(b.other_cards),
      other_cards_paid: items.(Map.get(b, :other_cards_paid, [])),
      fixed_bills: items.(b.fixed_bills),
      one_off_bills: items.(b.one_off_bills),
      quotas:
        Enum.map(b.quotas, fn q ->
          %{
            quota_id: q.quota_id,
            label: q.label,
            date: Date.to_iso8601(q.date),
            amount: Decimal.to_string(q.amount),
            planned: Decimal.to_string(q.planned),
            spent: Decimal.to_string(q.spent),
            remaining: Decimal.to_string(q.remaining),
            closed: q.closed,
            left_over: Decimal.to_string(q.left_over)
          }
        end),
      quota_leftovers: items.(Map.get(b, :quota_leftovers, [])),
      carry: b |> Map.get(:carry) |> then(&(&1 && item.(&1))),
      previous_pending: items.(Map.get(b, :previous_pending, [])),
      result: Decimal.to_string(b.result),
      goal_start: date.(b.goal_start),
      days: b.days,
      spent_today: Decimal.to_string(b.spent_today)
    }
  end

  defp format_partner(nil), do: nil

  defp format_partner(p) do
    %{
      month: Invoices.format_month(p.month),
      label: p.label,
      date: Date.to_iso8601(p.date),
      amount: Decimal.to_string(p.amount),
      received: p.received
    }
  end

  defp format_month_plan(plan) do
    item = fn i ->
      %{label: i.label, date: Date.to_iso8601(i.date), amount: Decimal.to_string(i.amount)}
    end

    items = fn list -> Enum.map(list, item) end
    c = plan.current
    n = plan.next

    %{
      current: %{
        end_date: Date.to_iso8601(c.end_date),
        has_primary: c.has_primary,
        balance: Decimal.to_string(c.balance),
        salaries: items.(c.salaries),
        incomes: items.(c.incomes),
        invoices: items.(c.invoices),
        invoice_due_date: c.invoice_due_date && Date.to_iso8601(c.invoice_due_date),
        after_invoices: Decimal.to_string(c.after_invoices),
        fixed_bills: items.(c.fixed_bills),
        one_off_bills: items.(c.one_off_bills),
        leftover: Decimal.to_string(c.leftover)
      },
      next: %{
        start_date: Date.to_iso8601(n.start_date),
        end_date: Date.to_iso8601(n.end_date),
        days: n.days,
        salary: item.(n.salary),
        benefits: items.(n.benefits),
        fixed_bills: items.(n.fixed_bills),
        installments: items.(n.installments),
        remaining: Decimal.to_string(n.remaining)
      }
    }
  end

  defp format_proposal(p) do
    %{
      start_date: Date.to_iso8601(p.start_date),
      end_date: Date.to_iso8601(p.end_date),
      days: p.days,
      salary: Decimal.to_string(p.salary),
      account_bills: Decimal.to_string(p.account_bills),
      card_bills: Decimal.to_string(p.card_bills),
      installments: Decimal.to_string(p.installments),
      available: Decimal.to_string(p.available)
    }
  end

  defp settings_attrs(args) do
    Enum.reduce_while(
      [:salary_amount, :reserve_goal],
      {:ok, Map.take(args, [:salary_business_day, :salary_account_id, :cycle_card_id])},
      fn key, {:ok, acc} ->
        case Map.fetch(args, key) do
          :error ->
            {:cont, {:ok, acc}}

          {:ok, nil} ->
            {:cont, {:ok, Map.put(acc, key, nil)}}

          {:ok, value} ->
            case parse_decimal(value) do
              {:ok, d} -> {:cont, {:ok, Map.put(acc, key, d)}}
              error -> {:halt, error}
            end
        end
      end
    )
  end

  defp format_bill(bill) do
    %{
      id: bill.id,
      kind: bill.kind,
      per_invoice: bill.per_invoice,
      no_due_day: bill.no_due_day,
      direction: bill.direction,
      once_month:
        bill.once_month && Invoices.format_month({bill.once_month.year, bill.once_month.month}),
      last_month:
        bill.last_month && Invoices.format_month({bill.last_month.year, bill.last_month.month}),
      name: bill.name,
      amount: Decimal.to_string(bill.amount),
      due_day: bill.due_day,
      account: %{id: bill.account.id, name: bill.account.name, kind: bill.account.kind},
      subcategory:
        if(match?(%PlanfinBackend.Categories.Subcategory{}, bill.subcategory),
          do: %{
            id: bill.subcategory.id,
            name: bill.subcategory.name,
            category_id: bill.subcategory.category_id,
            category: nil
          },
          else: nil
        )
    }
  end

  defp format_occurrence(occ) do
    %{
      bill: format_bill(occ.bill),
      month: Invoices.format_month(occ.month),
      due_date: Date.to_iso8601(occ.due_date),
      next_due_date: Date.to_iso8601(occ.next_due_date),
      paid_on: occ.paid_on && Date.to_iso8601(occ.paid_on),
      status: occ.status,
      amount: Decimal.to_string(occ.amount),
      expense_id: occ.expense_id,
      note: occ.note,
      quota_spent: occ.quota_spent && Decimal.to_string(occ.quota_spent),
      quota_closed: occ.quota_closed,
      quota_left_over: occ.quota_left_over && Decimal.to_string(occ.quota_left_over)
    }
  end

  @doc false
  def format_account(account, today) do
    %{
      id: account.id,
      name: account.name,
      kind: account.kind,
      is_primary: account.is_primary,
      balance: account |> Finance.account_balance(today) |> decimal_string(),
      balance_date: Date.to_iso8601(account.balance_date),
      closing_day: account.closing_day,
      due_day: account.due_day,
      invoice_goal: decimal_string(account.invoice_goal),
      monthly_credit: decimal_string(account.monthly_credit),
      credit_day: account.credit_day,
      next_credit_date:
        case PlanfinBackend.Finance.Benefits.next_credit_date(account, today) do
          nil -> nil
          date -> Date.to_iso8601(date)
        end,
      owner: format_owner(account.owner_user)
    }
  end

  defp format_owner(%PlanfinBackend.Accounts.User{} = u),
    do: %{id: to_string(u.id), email: u.email, name: u.name}

  defp format_owner(_), do: nil

  @doc false
  def quotas_for(_parent, %{date: date}, %{context: %{current_group: group}}) do
    case Date.from_iso8601(date) do
      {:ok, date} ->
        {:ok,
         group.id
         |> Quotas.open_for(date)
         |> Enum.map(&(&1 |> Quotas.status(Quotas.month_for(&1, date)) |> format_quota_status()))}

      _ ->
        {:error, "Invalid date"}
    end
  end

  def quotas_for(_parent, _args, context), do: access_error(context)

  def quota_status(_parent, %{quota_id: id, date: date}, %{context: %{current_group: group}}) do
    with {:ok, date} <- parse_date(date),
         %{} = quota <- Enum.find(Quotas.list(group.id), &(&1.id == id)) do
      # A one-off quota is shown in its own invoice/month; a recurring one in
      # the invoice/month of `date`. Nothing when it has no occurrence there.
      month =
        if quota.once_month,
          do: {quota.once_month.year, quota.once_month.month},
          else: Quotas.month_for(quota, date)

      if Bills.exists_in?(quota, month),
        do: {:ok, quota |> Quotas.status(month) |> format_quota_status()},
        else: {:ok, nil}
    else
      nil -> {:error, "Quota not found"}
      error -> error
    end
  end

  def quota_status(_parent, _args, context), do: access_error(context)

  def close_quota(_parent, args, %{context: %{current_group: group, current_user: user}}) do
    with {:ok, month} <- parse_month(args.month) do
      case Quotas.close(group.id, user.id, args.quota_id, month) do
        {:ok, quota} -> {:ok, quota |> Quotas.status(month) |> format_quota_status()}
        {:error, :quota_not_found} -> {:error, "Quota not found"}
        {:error, :not_in_month} -> {:error, "This quota has no occurrence in this month"}
        {:error, :already_closed} -> {:error, "This quota is already closed for this month"}
      end
    end
  end

  def close_quota(_parent, _args, context), do: access_error(context)

  def reopen_quota(_parent, args, %{context: %{current_group: group}}) do
    with {:ok, month} <- parse_month(args.month) do
      case Quotas.reopen(group.id, args.quota_id, month) do
        {:ok, quota} -> {:ok, quota |> Quotas.status(month) |> format_quota_status()}
        {:error, :quota_not_found} -> {:error, "Quota not found"}
      end
    end
  end

  def reopen_quota(_parent, _args, context), do: access_error(context)

  defp format_quota_status(s) do
    %{
      quota_id: s.quota.id,
      name: s.quota.name,
      account_id: s.quota.account_id,
      account_name: s.quota.account && s.quota.account.name,
      month: Invoices.format_month(s.month),
      planned: Decimal.to_string(s.planned),
      spent: Decimal.to_string(s.spent),
      remaining: Decimal.to_string(s.remaining),
      excess: Decimal.to_string(s.excess),
      closed: s.closed,
      left_over: Decimal.to_string(s.left_over),
      closed_at: s.closed_at && DateTime.to_iso8601(s.closed_at),
      starts_on: Date.to_iso8601(s.starts_on),
      ends_on: Date.to_iso8601(s.ends_on)
    }
  end

  def format_invoice(invoice) do
    %{
      card_id: invoice.card_id,
      month: Invoices.format_month(invoice.month),
      start_date: Date.to_iso8601(invoice.start_date),
      closing_date: Date.to_iso8601(invoice.closing_date),
      due_date: Date.to_iso8601(invoice.due_date),
      total: Decimal.to_string(invoice.total),
      paid: Decimal.to_string(invoice.paid),
      remaining: Decimal.to_string(invoice.remaining),
      status: invoice.status,
      entries:
        case Map.get(invoice, :entries) do
          nil -> nil
          entries -> Enum.map(entries, &Budget.format_expense/1)
        end,
      payments:
        case Map.get(invoice, :payments) do
          nil -> nil
          payments -> Enum.map(payments, &format_payment/1)
        end
    }
  end

  defp format_payment(t) do
    %{
      id: t.id,
      amount: Decimal.to_string(t.amount),
      date: Date.to_iso8601(t.date),
      from_account_id: t.from_account_id,
      from_account_name: t.from_account && t.from_account.name,
      invoice_month:
        t.invoice_month && Invoices.format_month({t.invoice_month.year, t.invoice_month.month})
    }
  end

  defp format_transfer(t) do
    %{
      id: t.id,
      from_account_id: t.from_account_id,
      to_account_id: t.to_account_id,
      amount: Decimal.to_string(t.amount),
      date: Date.to_iso8601(t.date),
      kind: t.kind,
      invoice_month: t.invoice_month && Date.to_iso8601(t.invoice_month),
      note: t.note
    }
  end

  # ---- Helpers ----

  # Card bills whose day has come are charged lazily, right before any read
  # that shows balances, invoices or bills.
  @doc false
  def charge_card_bills(group_id, args) do
    today = today(args)
    :ok = PlanfinBackend.Finance.Benefits.credit_due(group_id, today)
    Bills.charge_due_card_bills(group_id, today)
  end

  defp fetch_account(group_id, id) do
    case Finance.get_account(group_id, id) do
      {:ok, account} -> {:ok, account}
      {:error, :not_found} -> {:error, "Account not found"}
    end
  end

  defp optional_account_id(_group_id, nil), do: {:ok, nil}

  defp optional_account_id(group_id, id) do
    with {:ok, account} <- fetch_account(group_id, id), do: {:ok, account.id}
  end

  defp fetch_bill(group_id, id) do
    case Bills.get_bill(group_id, id) do
      {:ok, bill} -> {:ok, bill}
      {:error, :not_found} -> {:error, "Bill not found"}
    end
  end

  defp bill_attrs(args) do
    base =
      Map.take(args, [
        :name,
        :due_day,
        :account_id,
        :subcategory_id,
        :direction,
        :kind,
        :no_due_day
      ])

    with {:ok, base} <- put_month(base, args, :once_month),
         {:ok, base} <- put_month(base, args, :last_month) do
      case args[:amount] do
        nil -> {:ok, base}
        amount -> with {:ok, d} <- parse_decimal(amount), do: {:ok, Map.put(base, :amount, d)}
      end
    end
  end

  defp put_month(attrs, args, key) do
    case Map.fetch(args, key) do
      :error ->
        {:ok, attrs}

      {:ok, value} ->
        with {:ok, m} <- parse_once_month(value), do: {:ok, Map.put(attrs, key, m)}
    end
  end

  defp parse_once_month(nil), do: {:ok, nil}
  defp parse_once_month(""), do: {:ok, nil}

  defp parse_once_month(value) do
    case Invoices.parse_month(value) do
      {:ok, month} -> {:ok, Invoices.month_date(month)}
      _ -> {:error, :invalid_month}
    end
  end

  defp bill_error({:error, %Ecto.Changeset{} = cs}), do: {:error, Budget.format_errors(cs)}
  defp bill_error({:error, :account_not_found}), do: {:error, "Account not found"}

  defp bill_error({:error, :income_on_card}),
    do: {:error, "Expected income must go to an account"}

  defp bill_error({:error, :invalid_month}), do: {:error, "Invalid month, expected YYYY-MM"}
  defp bill_error({:error, msg}) when is_binary(msg), do: {:error, msg}

  defp fetch_card(group_id, id) do
    case fetch_account(group_id, id) do
      {:ok, %{kind: "credit_card"} = card} -> {:ok, card}
      {:ok, _} -> {:error, "Account is not a credit card"}
      error -> error
    end
  end

  defp validate_owner(_group_id, nil), do: :ok

  defp validate_owner(group_id, user_id) do
    member? =
      PlanfinBackend.Groups.GroupMembership
      |> Ecto.Query.where([m], m.group_id == ^group_id and m.user_id == ^user_id)
      |> PlanfinBackend.Repo.exists?()

    if member?,
      do: :ok,
      else: {:error, "Owner must be a member of the group"}
  end

  defp parse_month(month) do
    case Invoices.parse_month(month) do
      {:ok, m} -> {:ok, m}
      {:error, _} -> {:error, "Invalid month, expected YYYY-MM"}
    end
  end

  defp parse_decimal(value) when is_binary(value) do
    case Decimal.parse(value) do
      {d, ""} -> {:ok, d}
      _ -> {:error, "Invalid amount"}
    end
  end

  defp parse_decimal(_), do: {:error, "Invalid amount"}

  # Absent → untouched; null or "" → cleared; value → parsed.
  defp put_optional_decimal(attrs, key, args) do
    case Map.fetch(args, key) do
      :error -> {:ok, attrs}
      {:ok, v} when v in [nil, ""] -> {:ok, Map.put(attrs, key, nil)}
      {:ok, v} -> with {:ok, d} <- parse_decimal(v), do: {:ok, Map.put(attrs, key, d)}
    end
  end

  defp put_decimal(attrs, _key, nil), do: {:ok, attrs}

  defp put_decimal(attrs, key, value) do
    with {:ok, d} <- parse_decimal(value), do: {:ok, Map.put(attrs, key, d)}
  end

  defp parse_date(value) do
    case Date.from_iso8601(value || "") do
      {:ok, d} -> {:ok, d}
      _ -> {:error, "Invalid date"}
    end
  end

  defp parse_optional_date(nil), do: {:ok, nil}
  defp parse_optional_date(value), do: parse_date(value)

  defp parse_int(nil), do: nil
  defp parse_int(v) when is_integer(v), do: v

  defp parse_int(v) when is_binary(v) do
    case Integer.parse(v) do
      {i, ""} -> i
      _ -> nil
    end
  end

  defp today(%{today: t}) when is_binary(t) do
    case Date.from_iso8601(t) do
      {:ok, d} -> d
      _ -> Date.utc_today()
    end
  end

  defp today(_), do: Date.utc_today()

  defp decimal_string(nil), do: nil
  defp decimal_string(d), do: Decimal.to_string(d)

  defp access_error(%{context: %{current_user: _}}), do: {:error, "No active group"}
  defp access_error(_), do: {:error, "Not authenticated"}
end
