defmodule PlanfinBackend.Repo.Migrations.FillCycleCard do
  use Ecto.Migration

  alias PlanfinBackend.Finance.CycleCard

  # Bug (CX-84): with cycle_card_id NULL the plan used the first card by NAME, so
  # a new card called "Amazon" silently became the plan's card. Every NULL
  # cycle_card_id gets the group's OLDEST active card (inserted_at). Only NULL
  # rows are written, so a stored choice is never changed and a second run
  # changes nothing.
  #
  # down: nothing to undo safely (we cannot tell filled rows from chosen ones).
  @disable_ddl_transaction true

  def up do
    flush()
    %{filled: filled, without_card: without} = CycleCard.backfill_all()

    IO.puts(
      "\n[CX-84] Cartão do planejamento: #{filled} grupo(s) preenchido(s) com o cartão mais antigo; " <>
        "#{without} sem cartão ativo continuam vazios\n"
    )
  end

  def down, do: :ok
end
