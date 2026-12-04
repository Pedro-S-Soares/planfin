defmodule PlanfinBackend.Finance.CycleCard do
  @moduledoc """
  Which card's invoice cycle drives the plan ("Cartão do planejamento").

  The choice lives in `Settings.cycle_card_id`. It is never inferred from the
  order of names: when nothing is stored, the plan uses the group's **oldest**
  active card (`inserted_at`) and stores it, so a card created later (even one
  whose name sorts first, like "Amazon") never takes its place.

  When the stored card was archived (or deleted), the plan falls back to the
  oldest remaining card but does **not** store it: `resolve/2` reports the card
  it replaced, so the app can ask the owner to confirm the new one.
  """

  import Ecto.Query, warn: false

  alias PlanfinBackend.{Finance, Repo}
  alias PlanfinBackend.Finance.{Account, Salary, Settings}

  @doc """
  The card the plan is built on, from active `accounts` and `settings`:
  `%{card: card | nil, replaced: archived_card | nil}`. `replaced` is set when
  the stored card is no longer active and another one stands in for it.
  """
  def resolve(accounts, %Settings{} = settings) do
    cards = Enum.filter(accounts, &(&1.kind == "credit_card"))
    chosen = settings.cycle_card_id && Enum.find(cards, &(&1.id == settings.cycle_card_id))

    cond do
      chosen ->
        %{card: chosen, replaced: nil}

      is_nil(settings.cycle_card_id) ->
        %{card: oldest(cards), replaced: nil}

      true ->
        card = oldest(cards)
        %{card: card, replaced: card && Repo.get(Account, settings.cycle_card_id)}
    end
  end

  @doc "The oldest card of the list (`inserted_at`, then id), or `nil`."
  def oldest(cards) do
    cards
    |> Enum.filter(&(&1.kind == "credit_card"))
    |> Enum.sort_by(&{NaiveDateTime.to_erl(&1.inserted_at), &1.id})
    |> List.first()
  end

  @doc """
  Stores the oldest active card as the plan's card when the group has none
  stored yet. Creates the settings row if needed. Never changes a stored
  choice (not even one pointing at an archived card: that needs the owner).
  Returns the (possibly updated) settings.
  """
  def ensure(group_id) do
    settings = Salary.get_settings(group_id)

    with nil <- settings.cycle_card_id,
         %Account{} = card <- group_id |> Finance.list_accounts() |> oldest() do
      settings
      |> Settings.changeset(%{group_id: group_id, cycle_card_id: card.id})
      |> Repo.insert_or_update!()
    else
      _ -> settings
    end
  end

  @doc """
  Fills every `financial_settings.cycle_card_id` that is NULL with the group's
  oldest active card. Only NULL rows are touched, so running it again changes
  nothing. Returns `%{filled: n, without_card: m}` (rows left NULL because the
  group has no active card).
  """
  def backfill_all do
    %{num_rows: filled} =
      Repo.query!("""
      UPDATE financial_settings s
         SET cycle_card_id = c.id, updated_at = now() AT TIME ZONE 'utc'
        FROM (SELECT DISTINCT ON (group_id) group_id, id
                FROM financial_accounts
               WHERE kind = 'credit_card' AND archived_at IS NULL
               ORDER BY group_id, inserted_at ASC, id ASC) c
       WHERE s.group_id = c.group_id AND s.cycle_card_id IS NULL
      """)

    without_card = Repo.aggregate(from(s in Settings, where: is_nil(s.cycle_card_id)), :count)

    %{filled: filled, without_card: without_card}
  end
end
