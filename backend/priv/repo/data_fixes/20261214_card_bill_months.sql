-- Corrige o mês de ocorrências de fixas de cartão salvas no mês errado.
--
-- Uma fixa no cartão tem uma ocorrência por mês do calendário da DATA da cobrança.
-- Até o PR "fixa de cartão pela fatura", a tela de Fixas agia sobre o mês da tela
-- (nome da fatura = mês de vencimento), então um "Lançar agora" ou "Pular mês" feito
-- em jan/2027 foi salvo em jan quando o usuário queria a ocorrência de dez, que é a
-- que entra na fatura aberta. Resultado: o plano lista a de dez de novo (conta duas vezes).
--
-- Uso (nada roda sozinho, não é migration):
--   psql "$DATABASE_URL" -v skip_ids="'<uuid do bill_payments>','<uuid>'" -f 20261214_card_bill_months.sql
--   (skip_ids pode ficar vazio: -v skip_ids="''" ; pulos não se deduzem dos dados, são escolhidos)
-- Reverter:
--   psql "$DATABASE_URL" -f 20261214_card_bill_months_rollback.sql
--
-- Idempotente: cada bill_payment entra na auditoria uma vez e, depois de movido, não casa
-- mais com a regra. Só move para um mês livre (sem outro bill_payments da mesma fixa).

BEGIN;

CREATE TABLE IF NOT EXISTS bill_payment_month_fixes (
  id bigserial PRIMARY KEY,
  bill_payment_id uuid NOT NULL,
  bill_id uuid NOT NULL,
  kind text NOT NULL,
  old_month date NOT NULL,
  new_month date NOT NULL,
  reason text NOT NULL,
  reverted_at timestamp,
  fixed_at timestamp NOT NULL DEFAULT now()
);

-- Fixas recorrentes no cartão, com a data da ocorrência de cada pagamento/pulo
CREATE TEMP TABLE _cand ON COMMIT DROP AS
WITH occ AS (
  SELECT bp.id bp_id, bp.bill_id, bp.month, bp.expense_id,
         rb.due_day, a.closing_day cd,
         e.date edate,
         make_date(extract(year FROM bp.month)::int, extract(month FROM bp.month)::int,
           least(rb.due_day, extract(day FROM (date_trunc('month', bp.month) + interval '1 month - 1 day'))::int)) due
  FROM bill_payments bp
  JOIN recurring_bills rb ON rb.id = bp.bill_id AND rb.kind = 'fixed' AND rb.direction = 'expense'
       AND rb.once_month IS NULL AND NOT rb.no_due_day
  JOIN financial_accounts a ON a.id = rb.account_id AND a.kind = 'credit_card'
  LEFT JOIN expenses e ON e.id = bp.expense_id
)
SELECT o.*, (o.month - interval '1 month')::date AS target_month,
  -- fatura (1º dia do mês de fechamento) de uma data: o dia do fechamento já cai na seguinte
  (CASE WHEN extract(day FROM o.due) < o.cd THEN date_trunc('month', o.due)
        ELSE date_trunc('month', o.due) + interval '1 month' END)::date AS due_inv,
  (CASE WHEN o.edate IS NULL THEN NULL
        WHEN extract(day FROM o.edate) < o.cd THEN date_trunc('month', o.edate)
        ELSE date_trunc('month', o.edate) + interval '1 month' END)::date AS charge_inv
FROM occ o;

-- 1) Cobranças lançadas cedo demais: a ocorrência de mês M foi lançada numa fatura anterior à
--    sua, e a ocorrência de M-1 (a que entra naquela fatura) está livre.
INSERT INTO bill_payment_month_fixes (bill_payment_id, bill_id, kind, old_month, new_month, reason)
SELECT c.bp_id, c.bill_id, 'charge', c.month, c.target_month,
       'lançada em ' || c.edate || ' (fatura ' || c.charge_inv || '), vencimento ' || c.due || ' (fatura ' || c.due_inv || ')'
FROM _cand c
WHERE c.expense_id IS NOT NULL
  AND c.due_inv > c.charge_inv
  AND NOT EXISTS (SELECT 1 FROM bill_payments x WHERE x.bill_id = c.bill_id AND x.month = c.target_month)
  AND NOT EXISTS (SELECT 1 FROM bill_payment_month_fixes f WHERE f.bill_payment_id = c.bp_id AND f.reverted_at IS NULL);

-- 2) Pulos escolhidos pelo usuário (ids em :skip_ids), movidos para o mês anterior se livre
INSERT INTO bill_payment_month_fixes (bill_payment_id, bill_id, kind, old_month, new_month, reason)
SELECT c.bp_id, c.bill_id, 'skip', c.month, c.target_month, 'pulo salvo no mês da tela, não no da data da fatura'
FROM _cand c
WHERE c.expense_id IS NULL
  AND c.bp_id::text IN (:skip_ids)
  AND NOT EXISTS (SELECT 1 FROM bill_payments x WHERE x.bill_id = c.bill_id AND x.month = c.target_month)
  AND NOT EXISTS (SELECT 1 FROM bill_payment_month_fixes f WHERE f.bill_payment_id = c.bp_id AND f.reverted_at IS NULL);

UPDATE bill_payments bp
SET month = f.new_month, updated_at = now()
FROM bill_payment_month_fixes f
WHERE f.bill_payment_id = bp.id AND f.reverted_at IS NULL AND bp.month = f.old_month;

SELECT f.kind, rb.name, f.old_month, f.new_month, f.reason
FROM bill_payment_month_fixes f JOIN recurring_bills rb ON rb.id = f.bill_id
WHERE f.reverted_at IS NULL ORDER BY f.id;

COMMIT;
