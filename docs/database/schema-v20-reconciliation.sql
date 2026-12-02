-- V20: account statement reconciliation with bank posted dates.
-- Source identity uses business source + fund side (not movement row id) so editing
-- that replaces account legs keeps the reconciliation linked to the original account.
CREATE TABLE account_reconciliations (
  id TEXT PRIMARY KEY NOT NULL,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
  source_kind TEXT NOT NULL CHECK(source_kind IN ('transaction','recovery','prepaid')),
  transaction_id TEXT REFERENCES transactions(id),
  recovery_id TEXT REFERENCES expense_recoveries(id),
  prepaid_event_id TEXT REFERENCES prepaid_events(id),
  side TEXT NOT NULL CHECK(side IN ('expense','income','transfer_out','transfer_in')),
  bank_posted_date TEXT CHECK(bank_posted_date IS NULL OR (length(bank_posted_date)=10
    AND date(bank_posted_date,'+0 days') IS NOT NULL
    AND date(bank_posted_date,'+0 days')=bank_posted_date)),
  status TEXT NOT NULL CHECK(status IN ('reconciled','needs_recheck')),
  reconciled_amount_minor INTEGER NOT NULL CHECK(typeof(reconciled_amount_minor)='integer'
    AND reconciled_amount_minor BETWEEN 1 AND 9007199254740991),
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  reconciled_at_ms INTEGER NOT NULL CHECK(typeof(reconciled_at_ms)='integer'),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  CHECK((source_kind='transaction' AND transaction_id IS NOT NULL AND recovery_id IS NULL AND prepaid_event_id IS NULL)
     OR (source_kind='recovery' AND transaction_id IS NULL AND recovery_id IS NOT NULL AND prepaid_event_id IS NULL)
     OR (source_kind='prepaid' AND transaction_id IS NULL AND recovery_id IS NULL AND prepaid_event_id IS NOT NULL)),
  CHECK(source_kind<>'transaction' OR side IN ('expense','transfer_out','transfer_in','income'))
);
CREATE UNIQUE INDEX account_reconciliation_source ON account_reconciliations(
  source_kind,COALESCE(transaction_id,''),COALESCE(recovery_id,''),COALESCE(prepaid_event_id,''),side);
CREATE INDEX account_reconciliation_account ON account_reconciliations(account_id,status);
CREATE INDEX account_reconciliation_transaction ON account_reconciliations(transaction_id);

CREATE TRIGGER account_reconciliation_insert BEFORE INSERT ON account_reconciliations
BEGIN
 SELECT CASE WHEN NEW.source_kind='transaction' AND NOT EXISTS(
  SELECT 1 FROM account_movements m JOIN transactions t ON t.id=m.transaction_id
  WHERE m.transaction_id=NEW.transaction_id AND m.leg=NEW.side AND m.account_id=NEW.account_id
  AND m.currency_id=NEW.currency_id AND abs(m.delta_minor)=NEW.reconciled_amount_minor
  AND t.book_id=NEW.book_id AND t.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECONCILIATION_SOURCE_MISMATCH') END;
 SELECT CASE WHEN NEW.source_kind='recovery' AND NOT EXISTS(
  SELECT 1 FROM expense_recoveries r JOIN transactions t ON t.id=r.transaction_id
  WHERE r.id=NEW.recovery_id AND r.book_id=NEW.book_id AND r.account_id=NEW.account_id
  AND COALESCE(r.account_currency_id,t.currency_id)=NEW.currency_id
  AND COALESCE(r.account_minor,r.amount_minor)=NEW.reconciled_amount_minor
  AND r.deleted_at_ms IS NULL AND t.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECONCILIATION_SOURCE_MISMATCH') END;
 SELECT CASE WHEN NEW.source_kind='prepaid' AND NOT EXISTS(
  SELECT 1 FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id
  WHERE e.id=NEW.prepaid_event_id AND p.book_id=NEW.book_id AND e.account_id=NEW.account_id
  AND e.account_currency_id=NEW.currency_id AND abs(e.cash_minor)=NEW.reconciled_amount_minor
  AND e.kind IN ('fund','refund') AND e.deleted_at_ms IS NULL AND e.posting_state='posted'
  AND ((e.kind='fund' AND NEW.side='expense') OR (e.kind='refund' AND NEW.side='income')))
 THEN RAISE(ABORT,'RECONCILIATION_SOURCE_MISMATCH') END;
END;

CREATE TRIGGER account_reconciliation_identity_locked BEFORE UPDATE ON account_reconciliations
 WHEN NEW.id<>OLD.id OR NEW.account_id<>OLD.account_id OR NEW.book_id<>OLD.book_id
  OR NEW.source_kind<>OLD.source_kind OR NEW.transaction_id IS NOT OLD.transaction_id
  OR NEW.recovery_id IS NOT OLD.recovery_id OR NEW.prepaid_event_id IS NOT OLD.prepaid_event_id
  OR NEW.side<>OLD.side OR NEW.currency_id<>OLD.currency_id
  OR NEW.reconciled_amount_minor<>OLD.reconciled_amount_minor
  OR NEW.reconciled_at_ms<>OLD.reconciled_at_ms
BEGIN
 SELECT RAISE(ABORT,'RECONCILIATION_IDENTITY_LOCKED');
END;

-- Republished legs keep 'reconciled' only when account, currency and amount still match
-- the snapshot taken at reconciliation time; otherwise the row flips to 'needs_recheck'.
-- Legs are only ever deleted/recreated together inside one draft edit transaction, so the
-- AFTER INSERT trigger alone decides the final state of the republished leg.
CREATE TRIGGER account_reconciliation_movement_insert AFTER INSERT ON account_movements
 WHEN EXISTS(SELECT 1 FROM account_reconciliations WHERE source_kind='transaction'
  AND transaction_id=NEW.transaction_id AND side=NEW.leg)
BEGIN
 UPDATE account_reconciliations
  SET status=CASE WHEN account_id=NEW.account_id AND currency_id=NEW.currency_id
   AND reconciled_amount_minor=abs(NEW.delta_minor) THEN 'reconciled' ELSE 'needs_recheck' END,
   revision=revision+1
  WHERE source_kind='transaction' AND transaction_id=NEW.transaction_id AND side=NEW.leg;
END;
