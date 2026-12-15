defmodule PlanfinBackendWeb.Schema.FinanceTypes do
  use Absinthe.Schema.Notation

  alias PlanfinBackendWeb.Resolvers.Finance

  @desc "Checking account, credit card, allowance account or reserve of the group"
  object :financial_account do
    field :id, :id
    field :name, :string
    @desc "checking | credit_card | allowance | reserve | benefit"
    field :kind, :string
    field :is_primary, :boolean
    @desc "Live balance (nil for cards)"
    field :balance, :string
    field :balance_date, :string
    field :closing_day, :integer
    field :due_day, :integer
    @desc "Target for the card invoice"
    field :invoice_goal, :string
    @desc "Benefit accounts: amount credited every month"
    field :monthly_credit, :string
    @desc "Benefit accounts: day of the month the credit arrives"
    field :credit_day, :integer
    field :next_credit_date, :string
    field :owner, :user
  end

  @desc "A payment of a card invoice: what, when, from which account and which invoice it pays"
  object :invoice_payment do
    field :id, :id
    field :amount, :string
    field :date, :string
    field :from_account_id, :id
    field :from_account_name, :string
    @desc "YYYY-MM of the invoice it pays"
    field :invoice_month, :string
  end

  @desc "Credit card invoice of a month, computed from the card's entries"
  object :invoice do
    field :card_id, :id
    @desc "YYYY-MM"
    field :month, :string
    field :start_date, :string
    field :closing_date, :string
    field :due_date, :string
    field :total, :string
    field :paid, :string
    field :remaining, :string
    @desc "open | closed | partial | paid | overdue"
    field :status, :string
    field :entries, list_of(:expense)
    @desc "Spending quotas of this card for this invoice"
    field :quotas, list_of(:quota_status)

    @desc "Payments registered against this invoice (invoice and invoices queries)"
    field :payments, list_of(:invoice_payment)

    @desc "payInvoice only: the payment just recorded (a transfer), to undo it with deleteTransfer"
    field :payment_id, :id
  end

  @desc "A spending quota in one invoice (card) or month: planned, spent, left"
  object :quota_status do
    field :quota_id, :id
    field :name, :string
    field :account_id, :id
    field :account_name, :string
    @desc "YYYY-MM: the invoice month (card) or calendar month"
    field :month, :string
    field :planned, :string
    field :spent, :string
    field :remaining, :string
    @desc "Spent beyond the quota (came out of the daily budget)"
    field :excess, :string
    @desc "Closed by the user for this invoice/month: it counts only for what was spent"
    field :closed, :boolean
    @desc "Closed quota: what closing it stopped reserving (planned − spent when closed)"
    field :left_over, :string
    field :closed_at, :string
    @desc "First and last purchase day of the quota's month"
    field :starts_on, :string
    field :ends_on, :string
  end

  object :account_movement do
    field :id, :id
    @desc "entry | transfer"
    field :kind, :string
    field :date, :string
    field :description, :string
    @desc "Signed from the account's point of view"
    field :amount, :string
  end

  object :transfer do
    field :id, :id
    field :from_account_id, :id
    field :to_account_id, :id
    field :amount, :string
    field :date, :string
    field :kind, :string
    field :invoice_month, :string
    field :note, :string
  end

  object :recurring_bill do
    field :id, :id
    @desc "fixed | quota (spending allowance consumed by the purchases linked to it)"
    field :kind, :string

    @desc "Quota in the invoice model; false = quota from before it (matched by subcategory, calendar month)"
    field :per_invoice, :boolean
    @desc "One-off with no day: due on the last purchase day of its invoice (card) or month"
    field :no_due_day, :boolean
    @desc "expense | income"
    field :direction, :string
    @desc "YYYY-MM when it happens only in that month"
    field :once_month, :string
    @desc "YYYY-MM: last month of a recurring item; null when it has no end"
    field :last_month, :string
    field :name, :string
    @desc "Estimated monthly amount"
    field :amount, :string
    field :due_day, :integer
    field :account, :expense_account
    field :subcategory, :subcategory
  end

  @desc "A recurring bill in a given month"
  object :bill_occurrence do
    field :bill, :recurring_bill
    @desc "YYYY-MM"
    field :month, :string
    field :due_date, :string
    @desc "Due date of the following month"
    field :next_due_date, :string
    @desc "pending | overdue | paid | skipped | before_start"
    field :status, :string
    @desc "Why the month was skipped"
    field :note, :string
    @desc "Date of the payment/charge when paid"
    field :paid_on, :string
    @desc "Real amount when paid, estimate otherwise; for a running quota, what is left"
    field :amount, :string
    @desc "Quota bills: what the month's expenses of its subcategory add up to"
    field :quota_spent, :string
    @desc "Quota bills: closed for this invoice/month (no longer reserved)"
    field :quota_closed, :boolean
    @desc "Quota bills closed this month: what closing it freed"
    field :quota_left_over, :string
    field :expense_id, :id
  end

  @desc "Something that must leave the primary account before the next money arrives"
  object :commitment do
    @desc "invoice | bill"
    field :kind, :string
    field :label, :string
    field :due_date, :string
    field :amount, :string
    field :status, :string
    field :card_id, :id
    field :bill_id, :id
    field :month, :string
  end

  object :finance_panel do
    field :has_accounts, :boolean
    field :primary_account_id, :id
    @desc "Tenho: live balance of the primary account"
    field :available, :string
    @desc "Comprometido: invoices and bills due until horizonDate"
    field :committed, :string
    @desc "Posso gastar: available − committed"
    field :free, :string
    field :horizon_date, :string
    field :commitments, list_of(:commitment)
    field :salary, :salary_info
  end

  object :salary_info do
    field :configured, :boolean
    field :amount, :string
    @desc "First day of the current cycle (this cycle's salary date)"
    field :cycle_start_date, :string
    field :next_salary_date, :string
    @desc "The salary of the current cycle has not been registered yet"
    field :pending, :boolean
  end

  object :financial_settings do
    field :salary_amount, :string
    field :salary_business_day, :integer
    field :salary_account_id, :id
    @desc "Card chosen to drive the plan (stored; may point at an archived card)"
    field :cycle_card_id, :id
    @desc "Card the plan is actually built on: the chosen one, else the oldest active card"
    field :effective_cycle_card_id, :id

    @desc "Name of the chosen card when it was archived and another one stands in (needs confirmation)"
    field :replaced_cycle_card_name, :string
    field :reserve_goal, :string
    @desc "Next salary dates (with manual overrides applied)"
    field :upcoming_salary_dates, list_of(:salary_date)
  end

  object :salary_date do
    @desc "YYYY-MM"
    field :month, :string
    field :date, :string
    field :is_manual, :boolean
    @desc "Expected amount (the month's own or the usual salary)"
    field :amount, :string
    field :paid, :boolean
    field :paid_amount, :string
    field :paid_on, :string
  end

  @desc "Budget proposal for a salary cycle"
  object :cycle_proposal do
    field :start_date, :string
    field :end_date, :string
    field :days, :integer
    field :salary, :string
    @desc "Fixed bills paid from accounts"
    field :account_bills, :string
    @desc "Fixed bills charged on cards"
    field :card_bills, :string
    @desc "Installments 2..N landing on the invoice this cycle pays into"
    field :installments, :string
    @desc "salary − bills − installments, before the gordura"
    field :available, :string
  end

  object :allowance_share do
    field :account_id, :id
    field :account_name, :string
    field :owner_name, :string
    field :amount, :string
  end

  @desc "End-of-cycle left over, split between the allowance accounts"
  object :allowance_plan do
    field :cycle_end_date, :string
    @desc "First day the distribution is offered (cycle closing)"
    field :opens_on, :string
    field :free, :string
    @desc "Part of the free money kept because the next salary can't cover what is on it"
    field :shortfall, :string
    @desc "open | closed | null (no invoice plan): which version of the math applies"
    field :invoice_status, :string
    @desc "Result of the invoice plan (current invoice), before the daily goal"
    field :plan_result, :string

    @desc "Open invoice: purchases of today's daily budget, already inside plan_result but covered by today's goal"
    field :plan_spent_today, :string

    @desc "Open invoice: last purchase day (eve of the closing); closed: eve of the salary after the one that pays it"
    field :plan_until, :string
    @desc "Open invoice: purchase days the daily goal still covers"
    field :goal_days, :integer
    @desc "Open invoice: daily goal of the active period"
    field :goal_daily, :string
    @desc "Open invoice: goal_days × goal_daily, kept out of the allowance"
    field :goal_amount, :string
    @desc "Cash free in the primary account until the eve of the next salary (the cap)"
    field :cash, :string
    field :cash_until, :string
    @desc "True when the allowance is limited by the cash instead of the plan"
    field :capped, :boolean
    field :amount, :string
    field :can_distribute, :boolean
    @desc "Allowance already transferred in this cycle"
    field :distributed, :string
    field :shares, list_of(:allowance_share)
  end

  object :reserve_status do
    field :goal, :string
    field :total, :string
  end

  @desc "The partner's expected salary of a month, typed month by month"
  object :partner_income do
    @desc "YYYY-MM"
    field :month, :string
    field :label, :string
    field :date, :string
    field :amount, :string
    @desc "Already received: it is in the balance and no longer counts as expected"
    field :received, :boolean
  end

  @desc "One invoice of the cycle card and the money that pays it"
  object :cycle_block do
    @desc "open (receiving purchases) | closed (waiting payment) | next"
    field :status, :string
    @desc "YYYY-MM"
    field :invoice_month, :string
    field :purchase_start, :string
    field :last_purchase_date, :string
    field :due_date, :string
    @desc "Salary that pays the invoice"
    field :salary_date, :string
    @desc "Eve of the following salary: end of the money window"
    field :window_end, :string
    @desc "Main account balance (current block only)"
    field :balance, :string
    field :has_primary, :boolean
    field :salaries, list_of(:plan_item)
    field :partner, :partner_income
    field :incomes, list_of(:plan_item)
    @desc "Deprecated: always empty; the meal voucher is apart from the plan (see vouchers)"
    field :benefits, list_of(:plan_item)

    @desc "Meal voucher accounts seen from this block: a spending bucket apart from the plan"
    field :vouchers, list_of(:plan_voucher)
    @desc "Cycle card invoice so far (current block only)"
    field :invoice, :plan_item
    field :card_bills, list_of(:plan_item)
    field :installments, list_of(:plan_item)
    @desc "Invoices of the other cards due in the window, by what is still to pay"
    field :other_cards, list_of(:plan_item)
    @desc "Invoices of the other cards due in the window already paid in full (out of the plan)"
    field :other_cards_paid, list_of(:plan_item)
    field :fixed_bills, list_of(:plan_item)
    @desc "One-off expenses, on accounts and on the cycle card"
    field :one_off_bills, list_of(:plan_item)

    @desc "Spending quotas of the cycle card's invoice: what is left (open) or the full value (next)"
    field :quotas, list_of(:plan_quota)

    @desc "Next block: what the quotas of the closed invoice did not use (already inside the carry)"
    field :quota_leftovers, list_of(:plan_item)

    @desc "Next block only: what is left (or missing) after the closed invoice, carried into this cycle"
    field :carry, :plan_item

    @desc "Next block only: bills of the closed invoice's window still to pay (already inside the carry)"
    field :previous_pending, list_of(:plan_item)

    @desc "open: still spendable until the closing; closed: left over; next: free for variable spending"
    field :result, :string
    @desc "First day of the daily goal (null for a closed invoice)"
    field :goal_start, :string
    @desc "Purchase days from goal_start to the eve of the closing"
    field :days, :integer

    @desc "Open: today's daily-budget purchases already taken out of result (result + spent_today ÷ days is what the days really have)"
    field :spent_today, :string
  end

  @desc "A meal voucher account in a block: balance today + credits until the last purchase day"
  object :plan_voucher do
    field :account_id, :id
    field :label, :string
    @desc "Voucher balance today"
    field :balance, :string
    @desc "Credits still to arrive until the block's last purchase day"
    field :credits, list_of(:plan_item)
    @desc "balance + credits: what the voucher can still pay in the block"
    field :total, :string
    @desc "Already spent with the voucher in the block (purchase start to today)"
    field :spent, :string
    @desc "Last purchase day of the block"
    field :until, :string
  end

  object :cycle_plan do
    field :card_id, :id
    field :card_name, :string
    @desc "The plan's card was archived: its name (the plan now uses card_name until confirmed)"
    field :replaced_card_name, :string
    field :current, :cycle_block
    field :next, :cycle_block
  end

  object :plan_item do
    field :label, :string
    field :date, :string
    field :amount, :string
    @desc "Bill behind the line (bills still to pay), to register its payment"
    field :bill_id, :id
    @desc "YYYY-MM of the bill occurrence"
    field :month, :string
    field :is_card, :boolean

    @desc "Bill line: pending | overdue | paid | before_start (only pending and overdue are still to pay)"
    field :status, :string
    @desc "Bill line: account the bill is paid from"
    field :account_id, :id
    @desc "Other card invoice line: the card"
    field :card_id, :id
    field :card_name, :string
    @desc "Other card invoice line: YYYY-MM of the invoice"
    field :invoice_month, :string
    @desc "Other card invoice line: first and last purchase day of the invoice"
    field :purchase_start, :string
    field :last_purchase_date, :string

    @desc "Other card invoice line: entries on the invoice so far (purchases, installments, refunds)"
    field :invoice_total, :string
    @desc "Other card invoice line: already paid"
    field :invoice_paid, :string
    @desc "Other card invoice line: fixed bills of the card still to be charged on it"
    field :card_bills_amount, :string
  end

  @desc "A quota line of the plan: amount counted in the plan, and the quota's numbers"
  object :plan_quota do
    field :quota_id, :id
    field :label, :string
    field :date, :string
    field :amount, :string
    field :planned, :string
    field :spent, :string
    field :remaining, :string
    @desc "Closed for this invoice: counted at what was spent; left_over is free money"
    field :closed, :boolean
    field :left_over, :string
  end

  @desc "This month: today until the eve of next month's salary"
  object :month_plan_current do
    field :end_date, :string
    field :has_primary, :boolean
    @desc "Primary account balance today"
    field :balance, :string
    @desc "Salaries still to come in the window"
    field :salaries, list_of(:plan_item)
    @desc "Expected incomes still to come"
    field :incomes, list_of(:plan_item)
    @desc "Card invoices due in the window"
    field :invoices, list_of(:plan_item)

    @desc "Latest due date of the invoices in the window; inflows up to it count before the 'resto'"
    field :invoice_due_date, :string
    @desc "Money in the account on the invoice due date, after paying it"
    field :after_invoices, :string
    @desc "Recurring bills paid from accounts"
    field :fixed_bills, list_of(:plan_item)
    @desc "One-off bills paid from accounts"
    field :one_off_bills, list_of(:plan_item)
    @desc "What is left at the month closing (allowance when positive)"
    field :leftover, :string
  end

  @desc "Next month: the cycle opened by next month's salary"
  object :month_plan_next do
    field :start_date, :string
    field :end_date, :string
    field :days, :integer
    field :salary, :plan_item
    @desc "Meal voucher balances"
    field :benefits, list_of(:plan_item)
    @desc "Every recurring bill (accounts and cards)"
    field :fixed_bills, list_of(:plan_item)
    field :installments, list_of(:plan_item)
    @desc "Left for variable spending"
    field :remaining, :string
  end

  object :month_plan do
    field :current, :month_plan_current
    field :next, :month_plan_next
  end

  object :finance_queries do
    @desc "The monthly plan; null when the salary is not configured"
    @desc "Plan around the cycle card invoice: current and next invoice. Null without salary or card."
    field :cycle_plan, :cycle_plan do
      arg(:today, :string)
      @desc "On the open invoice's last purchase day, plan it as already closed (Encerrar ciclo)"
      arg(:as_closed, :boolean)
      resolve(&Finance.cycle_plan/3)
    end

    @desc "A quota in the invoice (card) or month of `date`: planned, spent, left, closed"
    field :quota_status, :quota_status do
      arg(:quota_id, non_null(:id))
      arg(:date, non_null(:string))
      resolve(&Finance.quota_status/3)
    end

    @desc "Quotas of the invoice/month of a purchase dated `date` (with what is left; closed ones flagged)"
    field :quotas_for, list_of(:quota_status) do
      arg(:date, non_null(:string))
      resolve(&Finance.quotas_for/3)
    end

    field :month_plan, :month_plan do
      arg(:today, :string)
      resolve(&Finance.month_plan/3)
    end

    field :allowance_plan, :allowance_plan do
      arg(:today, :string)
      @desc "See cycle_plan(as_closed)"
      arg(:as_closed, :boolean)
      resolve(&Finance.allowance_plan/3)
    end

    field :reserve_status, :reserve_status do
      arg(:today, :string)
      resolve(&Finance.reserve_status/3)
    end

    field :finance_panel, :finance_panel do
      arg(:today, :string)
      resolve(&Finance.panel/3)
    end

    field :financial_settings, :financial_settings do
      arg(:today, :string)
      resolve(&Finance.get_settings/3)
    end

    field :cycle_proposal, :cycle_proposal do
      arg(:today, :string)
      resolve(&Finance.cycle_proposal/3)
    end

    field :recurring_bills, list_of(:recurring_bill) do
      resolve(&Finance.list_bills/3)
    end

    field :bill_occurrences, list_of(:bill_occurrence) do
      @desc "YYYY-MM"
      arg(:month, non_null(:string))
      arg(:today, :string)
      resolve(&Finance.bill_occurrences/3)
    end

    field :financial_accounts, list_of(:financial_account) do
      arg(:today, :string)
      resolve(&Finance.list_accounts/3)
    end

    @desc "Invoices of a card: closed ones before the current, the current and future ones with installments"
    field :invoices, list_of(:invoice) do
      arg(:card_id, non_null(:id))
      arg(:today, :string)
      arg(:past, :integer)
      resolve(&Finance.list_invoices/3)
    end

    @desc "Card invoices due in the calendar month (YYYY-MM), each with only its installment entries"
    field :installments_due, list_of(:invoice) do
      arg(:month, non_null(:string))
      arg(:today, :string)
      resolve(&Finance.installments_due/3)
    end

    field :invoice, :invoice do
      arg(:card_id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:today, :string)
      resolve(&Finance.get_invoice/3)
    end

    field :account_movements, list_of(:account_movement) do
      arg(:account_id, non_null(:id))
      arg(:limit, :integer)
      resolve(&Finance.list_movements/3)
    end
  end

  object :finance_mutations do
    @desc "Set the invoice total to the bank's number; the difference becomes one adjustment entry"
    field :set_invoice_total, :invoice do
      arg(:card_id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:total, non_null(:string))
      arg(:today, :string)
      resolve(&Finance.set_invoice_total/3)
    end

    @desc "Use a daily goal from today until the eve of next month's salary"
    field :apply_daily_goal, :period do
      arg(:daily, non_null(:string))
      @desc "Last day of the new period; defaults to the eve of next month's salary"
      arg(:end_date, :string)
      @desc "First day; later than today schedules the period to start on it"
      arg(:start_date, :string)
      arg(:today, :string)
      resolve(&Finance.apply_daily_goal/3)
    end

    @desc "Transfer the end-of-cycle left over to the allowance accounts in equal parts"
    field :distribute_allowance, :allowance_plan do
      arg(:amount, :string)
      arg(:today, :string)
      @desc "See cycle_plan(as_closed)"
      arg(:as_closed, :boolean)
      resolve(&Finance.distribute_allowance/3)
    end

    @desc "Sets (or with a null/zero amount removes) the partner's expected salary of a month"
    field :set_partner_income, :partner_income do
      arg(:month, non_null(:string))
      arg(:amount, :string)
      arg(:today, :string)
      resolve(&Finance.set_partner_income/3)
    end

    field :update_financial_settings, :financial_settings do
      arg(:salary_amount, :string)
      arg(:salary_business_day, :integer)
      arg(:salary_account_id, :id)
      @desc "Card whose invoice cycle drives the plan"
      arg(:cycle_card_id, :id)
      arg(:reserve_goal, :string)
      arg(:today, :string)
      resolve(&Finance.update_settings/3)
    end

    @desc "What is specific to a month's salary. A null date restores the automatic one; a null/empty amount restores the usual salary. Omitted args are left untouched."
    field :set_salary_date, :boolean do
      arg(:month, non_null(:string))
      arg(:date, :string)
      arg(:amount, :string)
      resolve(&Finance.set_salary_date/3)
    end

    @desc "Mark a month's salary as paid: real amount and date, credited to the salary account"
    field :register_salary, :expense do
      @desc "YYYY-MM; defaults to the month of the date"
      arg(:month, :string)
      @desc "Defaults to the month's expected amount"
      arg(:amount, :string)
      arg(:date, non_null(:string))
      resolve(&Finance.register_salary/3)
    end

    field :unregister_salary, :boolean do
      arg(:month, non_null(:string))
      resolve(&Finance.unregister_salary/3)
    end

    field :create_recurring_bill, :recurring_bill do
      arg(:direction, :string)
      @desc "fixed | quota"
      arg(:kind, :string)
      @desc "YYYY-MM to make it a one-month item; empty string clears"
      arg(:once_month, :string)
      @desc "YYYY-MM: last month of a recurring item; empty string clears"
      arg(:last_month, :string)
      arg(:name, non_null(:string))
      arg(:amount, non_null(:string))
      arg(:due_day, non_null(:integer))
      arg(:account_id, non_null(:id))
      arg(:subcategory_id, :id)
      @desc "One-off with no day: once_month is the invoice (card) or month it falls in"
      arg(:no_due_day, :boolean)
      resolve(&Finance.create_bill/3)
    end

    field :update_recurring_bill, :recurring_bill do
      arg(:direction, :string)
      @desc "fixed | quota"
      arg(:kind, :string)
      @desc "YYYY-MM to make it a one-month item; empty string clears"
      arg(:once_month, :string)
      @desc "YYYY-MM: last month of a recurring item; empty string clears"
      arg(:last_month, :string)
      arg(:id, non_null(:id))
      arg(:name, :string)
      arg(:amount, :string)
      arg(:due_day, :integer)
      arg(:account_id, :id)
      arg(:subcategory_id, :id)
      arg(:no_due_day, :boolean)
      resolve(&Finance.update_bill/3)
    end

    field :delete_recurring_bill, :boolean do
      arg(:id, non_null(:id))
      resolve(&Finance.delete_bill/3)
    end

    @desc "Mark the bill of a month as paid, recording the real amount"
    field :pay_bill, :bill_occurrence do
      arg(:bill_id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:amount, non_null(:string))
      arg(:date, non_null(:string))
      @desc "Account the payment leaves from (default: the bill's account)"
      arg(:account_id, :id)
      resolve(&Finance.pay_bill/3)
    end

    field :unpay_bill, :boolean do
      arg(:bill_id, non_null(:id))
      arg(:month, non_null(:string))

      @desc "Back to pending even for a card bill (otherwise it stays skipped, so it is not charged again)"
      arg(:reopen, :boolean)

      resolve(&Finance.unpay_bill/3)
    end

    @desc "Skip the bill in one month (it is not owed nor charged), with an optional note"
    field :skip_bill, :bill_occurrence do
      arg(:bill_id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:note, :string)
      resolve(&Finance.skip_bill/3)
    end

    @desc "Close a quota for one invoice (card) or month: it counts for what was spent and the rest stops being reserved"
    field :close_quota, :quota_status do
      arg(:quota_id, non_null(:id))
      @desc "YYYY-MM: the invoice month (card) or calendar month"
      arg(:month, non_null(:string))
      resolve(&Finance.close_quota/3)
    end

    @desc "Reopen a quota closed for one invoice/month: it is reserved at its full value again"
    field :reopen_quota, :quota_status do
      arg(:quota_id, non_null(:id))
      arg(:month, non_null(:string))
      resolve(&Finance.reopen_quota/3)
    end

    @desc "Bring back a skipped month"
    field :unskip_bill, :boolean do
      arg(:bill_id, non_null(:id))
      arg(:month, non_null(:string))
      resolve(&Finance.unskip_bill/3)
    end

    field :create_financial_account, :financial_account do
      arg(:name, non_null(:string))
      arg(:kind, non_null(:string))
      arg(:balance, :string)
      arg(:closing_day, :integer)
      arg(:due_day, :integer)
      arg(:monthly_credit, :string)
      arg(:credit_day, :integer)
      arg(:owner_user_id, :id)
      arg(:today, :string)
      resolve(&Finance.create_account/3)
    end

    field :update_financial_account, :financial_account do
      arg(:id, non_null(:id))
      arg(:name, :string)
      arg(:closing_day, :integer)
      arg(:due_day, :integer)
      arg(:owner_user_id, :id)
      arg(:invoice_goal, :string)
      arg(:monthly_credit, :string)
      arg(:credit_day, :integer)
      resolve(&Finance.update_account/3)
    end

    field :make_primary_account, :financial_account do
      arg(:id, non_null(:id))
      resolve(&Finance.make_primary/3)
    end

    field :archive_financial_account, :boolean do
      arg(:id, non_null(:id))
      resolve(&Finance.archive_account/3)
    end

    @desc "Reconcile the account with the bank: its balance today becomes `balance`"
    field :set_account_balance, :financial_account do
      arg(:id, non_null(:id))
      arg(:balance, non_null(:string))
      arg(:today, :string)
      resolve(&Finance.set_balance/3)
    end

    field :create_transfer, :transfer do
      arg(:from_account_id, non_null(:id))
      arg(:to_account_id, non_null(:id))
      arg(:amount, non_null(:string))
      arg(:date, non_null(:string))
      arg(:kind, :string)
      arg(:note, :string)
      resolve(&Finance.create_transfer/3)
    end

    field :delete_transfer, :boolean do
      arg(:id, non_null(:id))
      resolve(&Finance.delete_transfer/3)
    end

    @desc "Edit a card payment: amount, date, paying account and the invoice it pays"
    field :update_invoice_payment, :invoice_payment do
      arg(:id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:from_account_id, non_null(:id))
      arg(:amount, non_null(:string))
      arg(:date, non_null(:string))
      resolve(&Finance.update_invoice_payment/3)
    end

    @desc "Pay (part of) a card invoice from another account"
    field :pay_invoice, :invoice do
      arg(:card_id, non_null(:id))
      arg(:month, non_null(:string))
      arg(:from_account_id, non_null(:id))
      arg(:amount, non_null(:string))
      arg(:date, non_null(:string))
      resolve(&Finance.pay_invoice/3)
    end

    @desc "Move the entries without account dated on/after fromDate to the account. Returns how many moved."
    field :assign_entries_to_account, :integer do
      arg(:account_id, non_null(:id))
      arg(:from_date, non_null(:string))
      resolve(&Finance.assign_entries/3)
    end
  end
end
