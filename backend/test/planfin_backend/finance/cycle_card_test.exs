defmodule PlanfinBackend.Finance.CycleCardTest do
  use PlanfinBackend.DataCase

  import PlanfinBackend.AccountsFixtures

  alias PlanfinBackend.{Finance, Repo}
  alias PlanfinBackend.Finance.{Account, CycleCard, CyclePlan, Salary, Settings}

  @today ~D[2026-12-04]

  defp card(group, name, inserted_at) do
    {:ok, card} =
      Finance.create_account(
        group.id,
        %{name: name, kind: "credit_card", closing_day: 5, due_day: 15},
        @today
      )

    age(card, inserted_at)
  end

  # Sets inserted_at directly (timestamps have second precision in tests).
  defp age(account, inserted_at) do
    {1, _} =
      Repo.update_all(from(a in Account, where: a.id == ^account.id),
        set: [inserted_at: inserted_at]
      )

    Repo.get!(Account, account.id)
  end

  defp setup_group do
    {_user, group} = user_with_group_fixture()

    {:ok, _} =
      Finance.create_account(
        group.id,
        %{name: "BB", kind: "checking", balance: Decimal.new("1000")},
        @today
      )

    {:ok, _} = Salary.update_settings(group.id, %{salary_amount: Decimal.new("10000")})
    group
  end

  defp stored(group), do: Salary.get_settings(group.id).cycle_card_id

  describe "a new card" do
    test "whose name sorts first does not change the plan's card" do
      group = setup_group()
      bb = card(group, "Crédito Banco do Brasil", ~N[2026-10-01 10:00:00])

      assert stored(group) == bb.id
      assert {:ok, %{card: %{id: id}}} = CyclePlan.build(group.id, @today)
      assert id == bb.id

      _amazon = card(group, "Amazon", ~N[2026-12-01 10:00:00])

      assert stored(group) == bb.id
      assert {:ok, %{card: %{id: id}, replaced_card: nil}} = CyclePlan.build(group.id, @today)
      assert id == bb.id
    end

    test "becomes the plan's card when it is the group's first" do
      {_user, group} = user_with_group_fixture()
      first = card(group, "Nubank", ~N[2026-10-01 10:00:00])

      # created the settings row just to hold the choice
      assert stored(group) == first.id
    end
  end

  describe "no card stored" do
    test "the plan uses the oldest active card, never the first by name, and stores it" do
      group = setup_group()
      bb = card(group, "Crédito BB", ~N[2026-10-01 10:00:00])
      _amazon = card(group, "Amazon", ~N[2026-12-01 10:00:00])
      clear(group)

      assert stored(group) == nil
      assert {:ok, %{card: %{id: id}}} = CyclePlan.build(group.id, @today)
      assert id == bb.id
      assert stored(group) == bb.id
    end

    test "saving settings without a card stores the oldest one" do
      group = setup_group()
      bb = card(group, "Crédito BB", ~N[2026-10-01 10:00:00])
      _amazon = card(group, "Amazon", ~N[2026-12-01 10:00:00])
      clear(group)

      assert {:ok, %Settings{cycle_card_id: id}} =
               Salary.update_settings(group.id, %{salary_business_day: 10})

      assert id == bb.id
    end

    test "an explicit choice is kept" do
      group = setup_group()
      _bb = card(group, "Crédito BB", ~N[2026-10-01 10:00:00])
      amazon = card(group, "Amazon", ~N[2026-12-01 10:00:00])

      {:ok, _} = Salary.update_settings(group.id, %{cycle_card_id: amazon.id})

      assert {:ok, %{card: %{id: id}}} = CyclePlan.build(group.id, @today)
      assert id == amazon.id
    end
  end

  describe "the plan's card is archived" do
    test "falls back to the oldest remaining card and reports the archived one" do
      group = setup_group()
      bb = card(group, "Crédito BB", ~N[2026-09-01 10:00:00])
      nubank = card(group, "Nubank", ~N[2026-10-01 10:00:00])
      _amazon = card(group, "Amazon", ~N[2026-12-01 10:00:00])

      {:ok, _} = Finance.archive_account(bb)

      assert {:ok, plan} = CyclePlan.build(group.id, @today)
      assert plan.card.id == nubank.id
      assert plan.replaced_card.id == bb.id
      assert plan.replaced_card.name == "Crédito BB"

      # not stored until the owner confirms
      assert stored(group) == bb.id

      {:ok, _} = Salary.update_settings(group.id, %{cycle_card_id: nubank.id})
      assert {:ok, %{card: %{id: id}, replaced_card: nil}} = CyclePlan.build(group.id, @today)
      assert id == nubank.id
    end
  end

  describe "backfill_all/0 (migration)" do
    test "fills only NULL rows, with the oldest active card, and is idempotent" do
      # group A: NULL, cards Amazon (newer) and BB (older) → BB
      a = setup_group()
      a_bb = card(a, "Crédito BB", ~N[2026-10-01 10:00:00])
      _a_amazon = card(a, "Amazon", ~N[2026-12-01 10:00:00])
      clear(a)

      # group B: chose its newer card → untouched
      b = setup_group()
      _b_old = card(b, "Antigo", ~N[2026-09-01 10:00:00])
      b_new = card(b, "Novo", ~N[2026-11-01 10:00:00])
      {:ok, _} = Salary.update_settings(b.id, %{cycle_card_id: b_new.id})

      # group C: NULL, oldest card archived → the oldest active one
      c = setup_group()
      c_old = card(c, "Arquivado", ~N[2026-08-01 10:00:00])
      c_next = card(c, "Ativo", ~N[2026-10-01 10:00:00])
      {:ok, _} = Finance.archive_account(c_old)
      clear(c)

      # group D: no card → stays NULL
      d = setup_group()

      assert %{filled: 2, without_card: 1} = CycleCard.backfill_all()

      assert stored(a) == a_bb.id
      assert stored(b) == b_new.id
      assert stored(c) == c_next.id
      assert stored(d) == nil

      assert %{filled: 0, without_card: 1} = CycleCard.backfill_all()
    end
  end

  defp clear(group) do
    Repo.update_all(from(s in Settings, where: s.group_id == ^group.id),
      set: [cycle_card_id: nil]
    )
  end
end
