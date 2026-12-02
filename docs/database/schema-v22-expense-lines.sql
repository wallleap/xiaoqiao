-- V22: splitting one expense across multiple categories.
-- expense_category_lines stores explicit paid-currency and book-currency shares per
-- category; the parent keeps its single category column as the first line for
-- compatible summary display. Aggregation reads expand lines through
-- v_expense_flow_lines; recoveries on split expenses allocate per line through
-- expense_recovery_allocations. Legacy expenses without lines read as one implicit
-- full-amount line and are never backfilled.
CREATE TABLE expense_category_lines (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  category_id TEXT NOT NULL,
  category_kind TEXT NOT NULL DEFAULT 'expense' CHECK(category_kind='expense'),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
  book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
  sort_order INTEGER NOT NULL DEFAULT 0 CHECK(typeof(sort_order)='integer' AND sort_order BETWEEN 0 AND 999999),
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  UNIQUE(id,transaction_id),
  UNIQUE(id,book_id),
  UNIQUE(transaction_id,category_id),
  FOREIGN KEY(transaction_id,book_id) REFERENCES transactions(id,book_id),
  FOREIGN KEY(category_id,book_id,category_kind) REFERENCES categories(id,book_id,kind)
);
CREATE INDEX expense_line_transaction ON expense_category_lines(transaction_id);

CREATE UNIQUE INDEX expense_recovery_book ON expense_recoveries(id,book_id);

-- Every recovery on a split expense is fully allocated to its lines; the exact
-- split is written by the workspace in the same transaction and sealed with
-- expense_line_check below. Allocations are immutable rows: edits delete and
-- reinsert them, and soft-deleting or re-amounting a recovery requires its
-- allocations to be removed first.
CREATE TABLE expense_recovery_allocations (
  id TEXT PRIMARY KEY NOT NULL,
  recovery_id TEXT NOT NULL,
  line_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
  book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  UNIQUE(recovery_id,line_id),
  UNIQUE(id,book_id),
  FOREIGN KEY(recovery_id,book_id) REFERENCES expense_recoveries(id,book_id),
  FOREIGN KEY(line_id,book_id) REFERENCES expense_category_lines(id,book_id)
);
CREATE INDEX expense_allocation_line ON expense_recovery_allocations(line_id);

CREATE TRIGGER expense_line_insert_guard BEFORE INSERT ON expense_category_lines
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM transactions t WHERE t.id=NEW.transaction_id
  AND t.book_id=NEW.book_id AND t.kind='expense' AND t.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_PARENT_MISMATCH') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.category_id
  AND book_id=NEW.book_id AND kind='expense' AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_CATEGORY_DELETED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=NEW.transaction_id
  AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_RECOVERY_CONFLICT') END;
 SELECT CASE WHEN (SELECT COALESCE(SUM(amount_minor),0) FROM expense_category_lines
   WHERE transaction_id=NEW.transaction_id)+NEW.amount_minor
   > (SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id)
  OR (SELECT COALESCE(SUM(book_minor),0) FROM expense_category_lines
   WHERE transaction_id=NEW.transaction_id)+NEW.book_minor
   > (SELECT book_minor FROM transactions WHERE id=NEW.transaction_id)
 THEN RAISE(ABORT,'EXPENSE_LINE_EXCEEDS_PAID') END;
END;

-- Structure (category or amounts) is frozen once a live recovery exists; notes
-- and ordering stay editable. Identity fields never move. Overfill is rejected
-- per row; exact equality is sealed at publish and by expense_line_verify.
CREATE TRIGGER expense_line_update_guard BEFORE UPDATE ON expense_category_lines
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.transaction_id<>OLD.transaction_id
  OR NEW.book_id<>OLD.book_id OR NEW.category_kind<>OLD.category_kind
  OR NEW.created_at_ms<>OLD.created_at_ms
 THEN RAISE(ABORT,'EXPENSE_LINE_IDENTITY_LOCKED') END;
 SELECT CASE WHEN NEW.category_id<>OLD.category_id AND NOT EXISTS(SELECT 1 FROM categories
   WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind='expense' AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_CATEGORY_DELETED') END;
 SELECT CASE WHEN (NEW.category_id<>OLD.category_id OR NEW.amount_minor<>OLD.amount_minor
   OR NEW.book_minor<>OLD.book_minor)
  AND EXISTS(SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=OLD.transaction_id
   AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_RECOVERY_CONFLICT') END;
 SELECT CASE WHEN (SELECT COALESCE(SUM(amount_minor),0) FROM expense_category_lines
   WHERE transaction_id=NEW.transaction_id AND id<>OLD.id)+NEW.amount_minor
   > (SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id)
  OR (SELECT COALESCE(SUM(book_minor),0) FROM expense_category_lines
   WHERE transaction_id=NEW.transaction_id AND id<>OLD.id)+NEW.book_minor
   > (SELECT book_minor FROM transactions WHERE id=NEW.transaction_id)
 THEN RAISE(ABORT,'EXPENSE_LINE_EXCEEDS_PAID') END;
END;

-- Split structure is replaced only by removing the whole line set; refunded
-- lines can never be deleted directly.
CREATE TRIGGER expense_line_delete_guard BEFORE DELETE ON expense_category_lines
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recovery_allocations a WHERE a.line_id=OLD.id)
 THEN RAISE(ABORT,'EXPENSE_LINE_HAS_ALLOCATIONS') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=OLD.transaction_id
  AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'EXPENSE_LINE_RECOVERY_CONFLICT') END;
END;

CREATE TRIGGER expense_line_allocation_insert_guard BEFORE INSERT ON expense_recovery_allocations
BEGIN
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM expense_recoveries r JOIN expense_category_lines l
   ON l.id=NEW.line_id AND l.book_id=NEW.book_id
  WHERE r.id=NEW.recovery_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL
   AND r.transaction_id=l.transaction_id)
 THEN RAISE(ABORT,'ALLOCATION_PARENT_MISMATCH') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_recovery_allocations
   WHERE recovery_id=NEW.recovery_id),0)
   > (SELECT amount_minor FROM expense_recoveries WHERE id=NEW.recovery_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(book_minor) FROM expense_recovery_allocations
   WHERE recovery_id=NEW.recovery_id),0)
   > COALESCE((SELECT book_minor FROM expense_recoveries WHERE id=NEW.recovery_id),
    (SELECT amount_minor FROM expense_recoveries WHERE id=NEW.recovery_id))
 THEN RAISE(ABORT,'ALLOCATION_EXCEEDS_RECOVERY') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_recovery_allocations
   WHERE line_id=NEW.line_id),0)
   > (SELECT amount_minor FROM expense_category_lines WHERE id=NEW.line_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(book_minor) FROM expense_recovery_allocations
   WHERE line_id=NEW.line_id),0)
   > (SELECT book_minor FROM expense_category_lines WHERE id=NEW.line_id)
 THEN RAISE(ABORT,'ALLOCATION_EXCEEDS_LINE') END;
END;

CREATE TRIGGER expense_line_allocation_immutable BEFORE UPDATE ON expense_recovery_allocations
BEGIN SELECT RAISE(ABORT,'ALLOCATION_IMMUTABLE'); END;

-- Soft-deleting or re-amounting a recovery happens only after its allocations
-- are removed in the same transaction.
CREATE TRIGGER recovery_allocation_pending BEFORE UPDATE OF deleted_at_ms,amount_minor,book_minor
 ON expense_recoveries
 WHEN (NEW.deleted_at_ms IS NOT NULL AND OLD.deleted_at_ms IS NULL)
  OR NEW.amount_minor<>OLD.amount_minor OR NEW.book_minor IS NOT OLD.book_minor
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recovery_allocations WHERE recovery_id=OLD.id)
 THEN RAISE(ABORT,'RECOVERY_ALLOCATION_PENDING') END;
END;

-- Explicit lines of posted expenses, with parent context for statistics.
CREATE VIEW v_expense_lines AS
 SELECT l.id,l.transaction_id,l.book_id,l.category_id,l.amount_minor,l.book_minor,
  l.sort_order,l.note,l.created_at_ms,l.updated_at_ms,l.revision,
  t.currency_id,t.book_currency_id,t.occurred_at_ms,t.occurred_local_date,
  t.spending_nature_id,t.include_in_budget,t.merchant_name_snapshot
 FROM expense_category_lines l
 JOIN v_posted_transactions t ON t.id=l.transaction_id AND t.book_id=l.book_id
 WHERE t.kind='expense';

-- Unified expense contribution: explicit lines, plus one implicit full-amount
-- line for legacy expenses that never split. Budgets and tags keep reading the
-- parent transaction so each entry still counts exactly once.
CREATE VIEW v_expense_flow_lines AS
 SELECT t.id AS transaction_id,t.book_id,l.id AS line_id,l.category_id,
  l.amount_minor,l.book_minor,l.sort_order,l.note
 FROM v_posted_transactions t
 JOIN expense_category_lines l ON l.transaction_id=t.id AND l.book_id=t.book_id
 WHERE t.kind='expense'
UNION ALL
 SELECT t.id,t.book_id,NULL,t.category_id,t.paid_minor,t.book_minor,0,''
 FROM v_posted_transactions t
 WHERE t.kind='expense'
  AND NOT EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=t.id);

-- Live recovery amounts attributed back to expense lines.
CREATE VIEW v_recovery_line_flows AS
 SELECT a.id,a.recovery_id,a.line_id,a.book_id,a.amount_minor,a.book_minor,
  r.kind,r.local_date,r.occurred_at_ms,r.balance_mode
 FROM expense_recovery_allocations a
 JOIN v_expense_recoveries r ON r.id=a.recovery_id AND r.book_id=a.book_id;

-- Publish-time seal for the split: lines must sum exactly to the parent in both
-- currencies and the parent category must be one of its lines (the first line
-- doubles as the compatible summary category).
DROP TRIGGER transaction_publish;
CREATE TRIGGER transaction_publish BEFORE UPDATE OF posting_state ON transactions
 WHEN NEW.posting_state='posted' AND OLD.posting_state='draft'
 BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM books WHERE id=NEW.book_id AND deleted_at_ms IS NULL)
 OR (NEW.category_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.category_id AND deleted_at_ms IS NULL) AND NOT (NEW.category_id=OLD.category_id AND EXISTS(SELECT 1 FROM category_history WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind=NEW.kind)))
 OR EXISTS(SELECT 1 FROM account_movements m JOIN accounts a ON a.id=m.account_id WHERE m.transaction_id=NEW.id AND a.deleted_at_ms IS NOT NULL)
 THEN RAISE(ABORT,'source entity is deleted') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND occurred_at_ms<>NEW.occurred_at_ms)
 THEN RAISE(ABORT,'settlement time mismatch') END;
 SELECT CASE WHEN NEW.currency_id=NEW.book_currency_id AND NEW.paid_minor<>NEW.book_minor
 THEN RAISE(ABORT,'same currency book amount mismatch') END;
 SELECT CASE WHEN NEW.currency_id<>NEW.book_currency_id AND NEW.book_minor IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM fx_snapshots f WHERE f.transaction_id=NEW.id AND f.role='book'
 AND f.from_currency_id=NEW.currency_id AND f.to_currency_id=NEW.book_currency_id
 AND f.from_minor=NEW.paid_minor AND f.to_minor=NEW.book_minor)
 THEN RAISE(ABORT,'missing book FX snapshot') END;
 SELECT CASE WHEN NEW.kind='transfer' AND NOT EXISTS(SELECT 1 FROM v_transfer_details WHERE transaction_id=NEW.id) AND (
 (SELECT COUNT(*) FROM account_movements WHERE transaction_id=NEW.id)<>2 OR
 (SELECT COUNT(DISTINCT account_id) FROM account_movements WHERE transaction_id=NEW.id)<>2 OR
 NOT EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg='transfer_out' AND currency_id=NEW.currency_id AND delta_minor=-NEW.paid_minor) OR
 NOT EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg='transfer_in'))
 THEN RAISE(ABORT,'incomplete transfer') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM v_transfer_details d WHERE d.transaction_id=NEW.id AND (
 NEW.kind<>'transfer' OR NEW.currency_id<>d.currency_id OR NEW.paid_minor<>d.principal_minor OR
 (d.from_account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=d.from_account_id AND currency_id=d.currency_id AND deleted_at_ms IS NULL)) OR
 (d.to_account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=d.to_account_id AND currency_id=d.to_currency_id AND deleted_at_ms IS NULL)) OR
 (d.to_account_id IS NOT NULL AND d.purpose IN ('credit_repayment','loan_repayment') AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=d.to_account_id AND kind='liability')) OR
 (SELECT COUNT(*) FROM account_movements WHERE transaction_id=NEW.id)
   <>(CASE WHEN d.from_account_id IS NOT NULL AND d.out_minor>0 THEN 1 ELSE 0 END
     + CASE WHEN d.to_account_id IS NOT NULL THEN 1 ELSE 0 END) OR
 (d.to_account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg='transfer_in' AND account_id=d.to_account_id AND currency_id=d.to_currency_id AND delta_minor=d.in_minor)) OR
 (d.from_account_id IS NOT NULL AND d.out_minor>0 AND NOT EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg='transfer_out' AND account_id=d.from_account_id AND currency_id=d.currency_id AND delta_minor=-d.out_minor)) OR
 EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg NOT IN ('transfer_out','transfer_in'))))
 THEN RAISE(ABORT,'transfer details do not match actual settlement') END;
 SELECT CASE WHEN NEW.kind<>'transfer' AND ((SELECT COUNT(*) FROM account_movements WHERE transaction_id=NEW.id)>1
 OR EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=NEW.id AND leg<>NEW.kind))
 THEN RAISE(ABORT,'wrong income/expense settlement') END;
 SELECT CASE WHEN (NEW.kind<>'transfer' OR NOT EXISTS(SELECT 1 FROM v_transfer_details WHERE transaction_id=NEW.id)) AND EXISTS(SELECT 1 FROM account_movements m WHERE m.transaction_id=NEW.id
 AND m.currency_id=NEW.currency_id AND abs(m.delta_minor)<>NEW.paid_minor)
 THEN RAISE(ABORT,'same currency settlement mismatch') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM account_movements m WHERE m.transaction_id=NEW.id AND m.currency_id<>NEW.currency_id
 AND NOT EXISTS(SELECT 1 FROM fx_snapshots f WHERE f.transaction_id=NEW.id AND f.role='settlement' AND f.account_movement_id=m.id
 AND f.from_currency_id=NEW.currency_id AND f.to_currency_id=m.currency_id AND f.from_minor=NEW.paid_minor AND f.to_minor=abs(m.delta_minor)))
 THEN RAISE(ABORT,'missing settlement FX snapshot') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM fx_snapshots f WHERE f.transaction_id=NEW.id AND (
 f.from_currency_id<>NEW.currency_id OR f.from_minor<>NEW.paid_minor OR
 (f.role='book' AND (NEW.book_minor IS NULL OR f.to_currency_id<>NEW.book_currency_id OR f.to_minor<>NEW.book_minor)) OR
 (f.role='settlement' AND NOT EXISTS(SELECT 1 FROM account_movements m WHERE m.id=f.account_movement_id AND m.transaction_id=NEW.id
 AND m.currency_id=f.to_currency_id AND abs(m.delta_minor)=f.to_minor))))
 THEN RAISE(ABORT,'FX snapshot does not match transaction') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM transaction_attachments a JOIN attachments f ON f.id=a.attachment_id
 WHERE a.transaction_id=NEW.id AND (f.state<>'ready' OR f.deleted_at_ms IS NOT NULL))
 THEN RAISE(ABORT,'attachment not ready') END;
 SELECT CASE WHEN NEW.import_row_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM import_rows r WHERE r.id=NEW.import_row_id AND r.selected=1
 AND r.validation_status IN ('valid','duplicate') AND (r.validation_status<>'duplicate' OR NEW.duplicate_override=1))
 THEN RAISE(ABORT,'import row not selected/confirmed') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=NEW.id) AND (
 (SELECT COALESCE(SUM(amount_minor),0) FROM expense_category_lines WHERE transaction_id=NEW.id)<>NEW.paid_minor
 OR (SELECT COALESCE(SUM(book_minor),0) FROM expense_category_lines WHERE transaction_id=NEW.id)<>COALESCE(NEW.book_minor,NEW.paid_minor))
 THEN RAISE(ABORT,'EXPENSE_LINE_SUM_MISMATCH') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=NEW.id)
 AND NOT EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=NEW.id AND category_id=NEW.category_id)
 THEN RAISE(ABORT,'EXPENSE_LINE_CATEGORY_MISMATCH') END;
 END;

-- Cross-row seal invoked by the workspace as the last statement of any write
-- touching lines or allocations: recoveries on split expenses must be exactly
-- allocated, per-line allocations must stay within the line, and posted splits
-- must still sum to their parent.
CREATE TABLE expense_line_check (id INTEGER);
CREATE TRIGGER expense_line_verify BEFORE INSERT ON expense_line_check BEGIN
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_recoveries r
  WHERE r.deleted_at_ms IS NULL
   AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=r.transaction_id)
   AND (SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_recovery_allocations a
    WHERE a.recovery_id=r.id)<>r.amount_minor)
 THEN RAISE(ABORT,'RECOVERY_ALLOCATION_INCOMPLETE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_recoveries r
  WHERE r.deleted_at_ms IS NULL
   AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=r.transaction_id)
   AND (SELECT COALESCE(SUM(a.book_minor),0) FROM expense_recovery_allocations a
    WHERE a.recovery_id=r.id)<>COALESCE(r.book_minor,r.amount_minor))
 THEN RAISE(ABORT,'RECOVERY_ALLOCATION_INCOMPLETE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_category_lines l
  WHERE l.amount_minor<(SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_recovery_allocations a
    JOIN expense_recoveries r ON r.id=a.recovery_id
    WHERE a.line_id=l.id AND r.deleted_at_ms IS NULL)
  OR l.book_minor<(SELECT COALESCE(SUM(a.book_minor),0) FROM expense_recovery_allocations a
    JOIN expense_recoveries r ON r.id=a.recovery_id
    WHERE a.line_id=l.id AND r.deleted_at_ms IS NULL))
 THEN RAISE(ABORT,'ALLOCATION_EXCEEDS_LINE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM transactions t
  WHERE t.kind='expense' AND t.deleted_at_ms IS NULL
   AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=t.id)
   AND ((SELECT COALESCE(SUM(amount_minor),0) FROM expense_category_lines WHERE transaction_id=t.id)<>t.paid_minor
    OR (SELECT COALESCE(SUM(book_minor),0) FROM expense_category_lines WHERE transaction_id=t.id)<>t.book_minor))
 THEN RAISE(ABORT,'EXPENSE_LINE_SUM_MISMATCH') END;
END;
