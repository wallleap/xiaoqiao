-- V23: sharing one expense across multiple members.
-- expense_share_members keeps a name snapshot, a self flag and original/book
-- currency shares per participant; expense_share_allocations persists the
-- category-line x member matrix so combined split+share entries keep both
-- conservation laws; expense_share_settlements records received/returned money
-- flows into real accounts; expense_share_refund_allocations maps merchant
-- refunds to members so pending/overpaid per member stays stable. Personal
-- spending/budget reads switch to the self share through
-- v_expense_personal_lines; balances include settlement legs through
-- v_effective_movements. Book deletion clears share data with the existing
-- shared-account carry-over and also removes category lines and recovery
-- allocations (V22 omissions).
CREATE TABLE expense_share_members (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 40),
  is_self INTEGER NOT NULL CHECK(typeof(is_self)='integer' AND is_self IN (0,1)),
  share_minor INTEGER NOT NULL CHECK(typeof(share_minor)='integer' AND share_minor BETWEEN 0 AND 9007199254740991),
  book_share_minor INTEGER NOT NULL CHECK(typeof(book_share_minor)='integer' AND book_share_minor BETWEEN 0 AND 9007199254740991),
  sort_order INTEGER NOT NULL DEFAULT 0 CHECK(typeof(sort_order)='integer' AND sort_order BETWEEN 0 AND 999999),
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  UNIQUE(id,transaction_id),
  UNIQUE(id,book_id),
  CHECK(is_self=1 OR share_minor>0),
  FOREIGN KEY(transaction_id,book_id) REFERENCES transactions(id,book_id)
);
CREATE INDEX expense_share_member_transaction ON expense_share_members(transaction_id);
CREATE UNIQUE INDEX expense_share_self ON expense_share_members(transaction_id) WHERE is_self=1;

-- Category-line x member matrix. line_id NULL references the implicit single
-- line of expenses that never split categories. Immutable rows: re-splits
-- delete and reinsert.
CREATE TABLE expense_share_allocations (
  id TEXT PRIMARY KEY NOT NULL,
  member_id TEXT NOT NULL,
  line_id TEXT,
  book_id TEXT NOT NULL REFERENCES books(id),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 0 AND 9007199254740991),
  book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  UNIQUE(member_id,line_id),
  UNIQUE(id,book_id),
  FOREIGN KEY(member_id,book_id) REFERENCES expense_share_members(id,book_id),
  FOREIGN KEY(line_id,book_id) REFERENCES expense_category_lines(id,book_id)
);
CREATE INDEX expense_share_allocation_line ON expense_share_allocations(line_id);
CREATE UNIQUE INDEX expense_share_allocation_single ON expense_share_allocations(member_id) WHERE line_id IS NULL;

-- Real money flows per member: received raises the account, returned pays the
-- overpaid part back. Soft delete = undo; hard delete only via book deletion.
CREATE TABLE expense_share_settlements (
  id TEXT PRIMARY KEY NOT NULL,
  member_id TEXT NOT NULL,
  transaction_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  direction TEXT NOT NULL CHECK(direction IN ('received','returned')),
  account_id TEXT NOT NULL,
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
  book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
  occurred_at_ms INTEGER NOT NULL CHECK(typeof(occurred_at_ms)='integer'),
  local_date TEXT NOT NULL CHECK(length(local_date)=10 AND date(local_date,'+0 days') IS NOT NULL AND date(local_date,'+0 days')=local_date),
  note TEXT NOT NULL DEFAULT '',
  version INTEGER NOT NULL DEFAULT 1 CHECK(typeof(version)='integer' AND version>0),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(id,book_id),
  FOREIGN KEY(member_id,book_id) REFERENCES expense_share_members(id,book_id),
  FOREIGN KEY(transaction_id,book_id) REFERENCES transactions(id,book_id),
  FOREIGN KEY(account_id,currency_id) REFERENCES accounts(id,currency_id)
);
CREATE INDEX expense_share_settlement_member ON expense_share_settlements(member_id,deleted_at_ms);
CREATE INDEX expense_share_settlement_period ON expense_share_settlements(book_id,local_date,deleted_at_ms);

-- Merchant refunds mapped to members; combined with expense_recovery_allocations
-- (line level) both conservation layers stay explicit and stable.
CREATE TABLE expense_share_refund_allocations (
  id TEXT PRIMARY KEY NOT NULL,
  recovery_id TEXT NOT NULL,
  member_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
  book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  UNIQUE(recovery_id,member_id),
  UNIQUE(id,book_id),
  FOREIGN KEY(recovery_id,book_id) REFERENCES expense_recoveries(id,book_id),
  FOREIGN KEY(member_id,book_id) REFERENCES expense_share_members(id,book_id)
);
CREATE INDEX expense_share_refund_member ON expense_share_refund_allocations(member_id);

CREATE TRIGGER expense_share_member_insert_guard BEFORE INSERT ON expense_share_members
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM transactions t WHERE t.id=NEW.transaction_id
  AND t.book_id=NEW.book_id AND t.kind='expense' AND t.deleted_at_ms IS NULL
  AND NOT EXISTS(SELECT 1 FROM prepaid_events e WHERE e.transaction_id=t.id AND e.kind='consume'))
 THEN RAISE(ABORT,'SHARE_MEMBER_PARENT_MISMATCH') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recoveries r WHERE r.transaction_id=NEW.transaction_id
  AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'SHARE_MEMBER_RECOVERY_CONFLICT') END;
 SELECT CASE WHEN (SELECT COALESCE(SUM(share_minor),0) FROM expense_share_members
   WHERE transaction_id=NEW.transaction_id)+NEW.share_minor
  > (SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id)
  OR (SELECT COALESCE(SUM(book_share_minor),0) FROM expense_share_members
   WHERE transaction_id=NEW.transaction_id)+NEW.book_share_minor
  > (SELECT COALESCE(book_minor,paid_minor) FROM transactions WHERE id=NEW.transaction_id)
 THEN RAISE(ABORT,'SHARE_MEMBER_EXCEEDS_PAID') END;
END;

-- Renames only touch the display snapshot. Amounts freeze once real money or
-- refund mappings exist. Identity fields never move.
CREATE TRIGGER expense_share_member_update_guard BEFORE UPDATE ON expense_share_members
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.transaction_id<>OLD.transaction_id
  OR NEW.book_id<>OLD.book_id OR NEW.is_self<>OLD.is_self
  OR NEW.created_at_ms<>OLD.created_at_ms
 THEN RAISE(ABORT,'SHARE_MEMBER_IDENTITY_LOCKED') END;
 SELECT CASE WHEN (NEW.share_minor<>OLD.share_minor OR NEW.book_share_minor<>OLD.book_share_minor)
  AND (EXISTS(SELECT 1 FROM expense_share_settlements WHERE member_id=OLD.id)
   OR EXISTS(SELECT 1 FROM expense_share_refund_allocations WHERE member_id=OLD.id))
 THEN RAISE(ABORT,'SHARE_MEMBER_AMOUNT_LOCKED') END;
 SELECT CASE WHEN (SELECT COALESCE(SUM(share_minor),0) FROM expense_share_members
   WHERE transaction_id=NEW.transaction_id AND id<>OLD.id)+NEW.share_minor
  > (SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id)
  OR (SELECT COALESCE(SUM(book_share_minor),0) FROM expense_share_members
   WHERE transaction_id=NEW.transaction_id AND id<>OLD.id)+NEW.book_share_minor
  > (SELECT COALESCE(book_minor,paid_minor) FROM transactions WHERE id=NEW.transaction_id)
 THEN RAISE(ABORT,'SHARE_MEMBER_EXCEEDS_PAID') END;
END;

CREATE TRIGGER expense_share_member_delete_guard BEFORE DELETE ON expense_share_members
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_share_settlements WHERE member_id=OLD.id)
  OR EXISTS(SELECT 1 FROM expense_share_refund_allocations WHERE member_id=OLD.id)
  OR EXISTS(SELECT 1 FROM expense_share_allocations WHERE member_id=OLD.id)
 THEN RAISE(ABORT,'SHARE_MEMBER_LOCKED') END;
END;

CREATE TRIGGER expense_share_allocation_insert_guard BEFORE INSERT ON expense_share_allocations
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM expense_share_members m
   WHERE m.id=NEW.member_id AND m.book_id=NEW.book_id)
 THEN RAISE(ABORT,'SHARE_ALLOCATION_PARENT_MISMATCH') END;
 SELECT CASE WHEN NEW.line_id IS NOT NULL AND NOT EXISTS(
   SELECT 1 FROM expense_category_lines l JOIN expense_share_members m
    ON m.transaction_id=l.transaction_id AND m.book_id=l.book_id
   WHERE l.id=NEW.line_id AND l.book_id=NEW.book_id AND m.id=NEW.member_id)
 THEN RAISE(ABORT,'SHARE_ALLOCATION_PARENT_MISMATCH') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_share_settlements WHERE member_id=NEW.member_id)
  OR EXISTS(SELECT 1 FROM expense_share_refund_allocations WHERE member_id=NEW.member_id)
 THEN RAISE(ABORT,'SHARE_ALLOCATION_LOCKED') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_share_allocations
   WHERE member_id=NEW.member_id),0)
  > (SELECT share_minor FROM expense_share_members WHERE id=NEW.member_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(book_minor) FROM expense_share_allocations
   WHERE member_id=NEW.member_id),0)
  > (SELECT book_share_minor FROM expense_share_members WHERE id=NEW.member_id)
 THEN RAISE(ABORT,'SHARE_ALLOCATION_EXCEEDS_MEMBER') END;
 SELECT CASE WHEN NEW.line_id IS NOT NULL AND (
  NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_share_allocations
   WHERE line_id=NEW.line_id),0)
  > (SELECT amount_minor FROM expense_category_lines WHERE id=NEW.line_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(book_minor) FROM expense_share_allocations
   WHERE line_id=NEW.line_id),0)
  > (SELECT book_minor FROM expense_category_lines WHERE id=NEW.line_id))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_EXCEEDS_LINE') END;
END;

CREATE TRIGGER expense_share_allocation_immutable BEFORE UPDATE ON expense_share_allocations
BEGIN SELECT RAISE(ABORT,'SHARE_ALLOCATION_IMMUTABLE'); END;

CREATE TRIGGER expense_share_allocation_delete_guard BEFORE DELETE ON expense_share_allocations
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_share_settlements WHERE member_id=OLD.member_id)
  OR EXISTS(SELECT 1 FROM expense_share_refund_allocations WHERE member_id=OLD.member_id)
 THEN RAISE(ABORT,'SHARE_ALLOCATION_LOCKED') END;
END;

-- Received money may not exceed the member's pending claim after refunds;
-- returned money may not exceed the net already received. Same-currency book
-- amounts must match; cross-currency landing is rejected in the first version.
CREATE TRIGGER expense_share_settlement_insert_guard BEFORE INSERT ON expense_share_settlements
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM expense_share_members m JOIN transactions t
   ON t.id=m.transaction_id AND t.book_id=m.book_id
   WHERE m.id=NEW.member_id AND m.book_id=NEW.book_id AND m.transaction_id=NEW.transaction_id
   AND t.deleted_at_ms IS NULL AND t.posting_state='posted')
 THEN RAISE(ABORT,'SHARE_SETTLEMENT_PARENT_MISMATCH') END;
 SELECT CASE WHEN NEW.currency_id<>(SELECT currency_id FROM transactions WHERE id=NEW.transaction_id)
 THEN RAISE(ABORT,'SHARE_SETTLEMENT_CURRENCY_MISMATCH') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM accounts WHERE id=NEW.account_id
   AND currency_id=NEW.currency_id AND deleted_at_ms IS NULL AND archived_at_ms IS NULL)
 THEN RAISE(ABORT,'SHARE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.currency_id=(SELECT book_currency_id FROM transactions WHERE id=NEW.transaction_id)
  AND NEW.book_minor<>NEW.amount_minor
 THEN RAISE(ABORT,'SHARE_SETTLEMENT_BOOK_MISMATCH') END;
 SELECT CASE WHEN NEW.direction='received' AND NEW.amount_minor+COALESCE((
   SELECT SUM(CASE WHEN direction='received' THEN amount_minor ELSE -amount_minor END)
   FROM expense_share_settlements WHERE member_id=NEW.member_id AND deleted_at_ms IS NULL),0)
  > (SELECT m.share_minor FROM expense_share_members m WHERE m.id=NEW.member_id)
   - COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f
     JOIN expense_recoveries r ON r.id=f.recovery_id AND r.deleted_at_ms IS NULL
     WHERE f.member_id=NEW.member_id),0)
 THEN RAISE(ABORT,'SHARE_SETTLEMENT_EXCEEDS_PENDING') END;
 SELECT CASE WHEN NEW.direction='returned' AND NEW.amount_minor>COALESCE((
   SELECT SUM(CASE WHEN direction='received' THEN amount_minor ELSE -amount_minor END)
   FROM expense_share_settlements WHERE member_id=NEW.member_id AND deleted_at_ms IS NULL),0)
 THEN RAISE(ABORT,'SHARE_RETURN_EXCEEDS_RECEIVED') END;
END;

-- Money fields are immutable: edits soft-delete and re-create. Only the note,
-- the soft-delete mark and bookkeeping columns move.
CREATE TRIGGER expense_share_settlement_update_guard BEFORE UPDATE ON expense_share_settlements
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.member_id<>OLD.member_id
  OR NEW.transaction_id<>OLD.transaction_id OR NEW.book_id<>OLD.book_id
  OR NEW.direction<>OLD.direction OR NEW.account_id<>OLD.account_id
  OR NEW.currency_id<>OLD.currency_id OR NEW.created_at_ms<>OLD.created_at_ms
  OR NEW.amount_minor<>OLD.amount_minor OR NEW.book_minor<>OLD.book_minor
  OR NEW.occurred_at_ms<>OLD.occurred_at_ms OR NEW.local_date<>OLD.local_date
 THEN RAISE(ABORT,'SHARE_SETTLEMENT_IMMUTABLE') END;
END;

CREATE TRIGGER expense_share_settlement_no_hard_delete BEFORE DELETE ON expense_share_settlements
 WHEN (1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
  WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'share settlement history must be soft-deleted'); END;

CREATE TRIGGER expense_share_refund_insert_guard BEFORE INSERT ON expense_share_refund_allocations
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM expense_recoveries r JOIN expense_share_members m
   ON m.transaction_id=r.transaction_id AND m.book_id=r.book_id
   WHERE r.id=NEW.recovery_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL
   AND m.id=NEW.member_id)
 THEN RAISE(ABORT,'SHARE_REFUND_PARENT_MISMATCH') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_share_refund_allocations
   WHERE recovery_id=NEW.recovery_id),0)
  > (SELECT amount_minor FROM expense_recoveries WHERE id=NEW.recovery_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(book_minor) FROM expense_share_refund_allocations
   WHERE recovery_id=NEW.recovery_id),0)
  > COALESCE((SELECT book_minor FROM expense_recoveries WHERE id=NEW.recovery_id),
   (SELECT amount_minor FROM expense_recoveries WHERE id=NEW.recovery_id))
 THEN RAISE(ABORT,'SHARE_REFUND_EXCEEDS_RECOVERY') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f
   JOIN expense_recoveries r ON r.id=f.recovery_id AND r.deleted_at_ms IS NULL
   WHERE f.member_id=NEW.member_id),0)
  > (SELECT share_minor FROM expense_share_members WHERE id=NEW.member_id)
  OR NEW.book_minor+COALESCE((SELECT SUM(f.book_minor) FROM expense_share_refund_allocations f
   JOIN expense_recoveries r ON r.id=f.recovery_id AND r.deleted_at_ms IS NULL
   WHERE f.member_id=NEW.member_id),0)
  > (SELECT book_share_minor FROM expense_share_members WHERE id=NEW.member_id)
 THEN RAISE(ABORT,'SHARE_REFUND_EXCEEDS_SHARE') END;
END;

CREATE TRIGGER expense_share_refund_immutable BEFORE UPDATE ON expense_share_refund_allocations
BEGIN SELECT RAISE(ABORT,'SHARE_REFUND_IMMUTABLE'); END;

CREATE TRIGGER expense_share_account_delete_guard BEFORE UPDATE OF deleted_at_ms ON accounts
WHEN NEW.deleted_at_ms IS NOT NULL AND EXISTS(SELECT 1 FROM expense_share_settlements WHERE account_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'account has share settlement history'); END;

CREATE TRIGGER expense_share_account_currency_guard BEFORE UPDATE OF currency_id,kind ON accounts
WHEN (NEW.currency_id<>OLD.currency_id OR NEW.kind<>OLD.kind)
 AND EXISTS(SELECT 1 FROM expense_share_settlements WHERE account_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'account has share settlement history'); END;

-- Expenses with live settlements cannot be soft-deleted or shrunk below the
-- promised shares; kind/currency changes are blocked the same way.
CREATE TRIGGER expense_share_transaction_guard BEFORE UPDATE OF deleted_at_ms,paid_minor,kind,currency_id,book_currency_id ON transactions
WHEN (NEW.deleted_at_ms IS NOT NULL AND OLD.deleted_at_ms IS NULL)
 OR NEW.kind<>OLD.kind OR NEW.currency_id<>OLD.currency_id OR NEW.book_currency_id<>OLD.book_currency_id
 OR NEW.paid_minor<OLD.paid_minor
BEGIN
 SELECT CASE WHEN NEW.deleted_at_ms IS NOT NULL
  AND EXISTS(SELECT 1 FROM expense_share_settlements WHERE transaction_id=OLD.id)
 THEN RAISE(ABORT,'EXPENSE_HAS_SHARE_SETTLEMENTS') END;
 SELECT CASE WHEN (SELECT COALESCE(SUM(share_minor),0) FROM expense_share_members WHERE transaction_id=OLD.id)>NEW.paid_minor
  OR (SELECT COALESCE(SUM(book_share_minor),0) FROM expense_share_members WHERE transaction_id=OLD.id)>COALESCE(NEW.book_minor,NEW.paid_minor)
 THEN RAISE(ABORT,'SHARE_MEMBER_EXCEEDS_PAID') END;
END;

-- Soft-deleting or re-amounting a recovery happens only after its line and
-- member allocations are removed in the same transaction.
DROP TRIGGER recovery_allocation_pending;
CREATE TRIGGER recovery_allocation_pending BEFORE UPDATE OF deleted_at_ms,amount_minor,book_minor
 ON expense_recoveries
 WHEN (NEW.deleted_at_ms IS NOT NULL AND OLD.deleted_at_ms IS NULL)
  OR NEW.amount_minor<>OLD.amount_minor OR NEW.book_minor IS NOT OLD.book_minor
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_recovery_allocations WHERE recovery_id=OLD.id)
 THEN RAISE(ABORT,'RECOVERY_ALLOCATION_PENDING') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM expense_share_refund_allocations WHERE recovery_id=OLD.id)
 THEN RAISE(ABORT,'RECOVERY_ALLOCATION_PENDING') END;
END;

-- Publish-time seals for the share: members sum exactly to the parent in both
-- currencies, exactly one self member exists, and the line x member matrix is
-- complete in both directions.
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
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=NEW.id) AND (
 (SELECT COALESCE(SUM(share_minor),0) FROM expense_share_members WHERE transaction_id=NEW.id)<>NEW.paid_minor
 OR (SELECT COALESCE(SUM(book_share_minor),0) FROM expense_share_members WHERE transaction_id=NEW.id)<>COALESCE(NEW.book_minor,NEW.paid_minor))
 THEN RAISE(ABORT,'SHARE_MEMBER_SUM_MISMATCH') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=NEW.id)
 AND NOT EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=NEW.id AND is_self=1)
 THEN RAISE(ABORT,'SHARE_SELF_MISSING') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=NEW.id) AND EXISTS(
 SELECT 1 FROM expense_share_members m WHERE m.transaction_id=NEW.id AND (
 (SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_share_allocations a WHERE a.member_id=m.id)<>m.share_minor
 OR (SELECT COALESCE(SUM(a.book_minor),0) FROM expense_share_allocations a WHERE a.member_id=m.id)<>m.book_share_minor))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_INCOMPLETE') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=NEW.id) AND EXISTS(
 SELECT 1 FROM expense_category_lines l WHERE l.transaction_id=NEW.id AND (
 (SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_share_allocations a WHERE a.line_id=l.id)<>l.amount_minor
 OR (SELECT COALESCE(SUM(a.book_minor),0) FROM expense_share_allocations a WHERE a.line_id=l.id)<>l.book_minor))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_INCOMPLETE') END;
 SELECT CASE WHEN NEW.kind='expense' AND EXISTS(SELECT 1 FROM expense_share_allocations a
 JOIN expense_share_members m ON m.id=a.member_id
 WHERE m.transaction_id=NEW.id AND a.line_id IS NULL
 AND EXISTS(SELECT 1 FROM expense_category_lines WHERE transaction_id=NEW.id))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_INCOMPLETE') END;
 END;

-- Personal (self) contribution per category line: self share when members
-- exist, full line otherwise. Legacy expenses without lines read as one
-- implicit full-amount line.
CREATE VIEW v_expense_personal_lines AS
 SELECT t.id AS transaction_id,t.book_id,l.id AS line_id,COALESCE(l.category_id,t.category_id) AS category_id,
  CASE
   WHEN l.id IS NOT NULL AND s.id IS NOT NULL THEN s.amount_minor
   WHEN l.id IS NOT NULL THEN l.amount_minor
   WHEN m.id IS NOT NULL THEN m.share_minor
   ELSE t.paid_minor
  END AS amount_minor,
  CASE
   WHEN l.id IS NOT NULL AND s.id IS NOT NULL THEN s.book_minor
   WHEN l.id IS NOT NULL THEN l.book_minor
   WHEN m.id IS NOT NULL THEN m.book_share_minor
   ELSE t.book_minor
  END AS book_minor,
  COALESCE(l.sort_order,0) AS sort_order,COALESCE(l.note,'') AS note
 FROM v_posted_transactions t
 LEFT JOIN expense_category_lines l ON l.transaction_id=t.id AND l.book_id=t.book_id
 LEFT JOIN expense_share_members m ON m.transaction_id=t.id AND m.book_id=t.book_id AND m.is_self=1
 LEFT JOIN expense_share_allocations s ON s.line_id=l.id AND s.member_id=m.id
 WHERE t.kind='expense';

-- Budget flows switch shared expenses to the self share; refunds on shared
-- expenses deduct only the self member's refund allocation.
DROP VIEW v_budget_expense_flows;
CREATE VIEW v_budget_expense_flows AS
 SELECT p.transaction_id AS id,t.book_id,p.category_id,t.spending_nature_id,t.occurred_local_date AS local_date,p.book_minor AS amount_minor
  FROM v_expense_personal_lines p JOIN v_posted_transactions t ON t.id=p.transaction_id AND t.book_id=p.book_id
  WHERE t.kind='expense' AND t.include_in_budget=1
   AND EXISTS(SELECT 1 FROM expense_share_members m WHERE m.transaction_id=p.transaction_id AND m.book_id=p.book_id)
 UNION ALL
 SELECT id,book_id,category_id,spending_nature_id,occurred_local_date,book_minor FROM v_posted_transactions
  WHERE kind='expense' AND include_in_budget=1
   AND NOT EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=v_posted_transactions.id)
  UNION ALL SELECT r.id,r.book_id,r.category_id,r.spending_nature_id,r.local_date,
   -CASE WHEN f.id IS NOT NULL THEN f.book_minor
     WHEN EXISTS(SELECT 1 FROM expense_share_members m WHERE m.transaction_id=r.transaction_id AND m.book_id=r.book_id) THEN 0
     ELSE r.book_minor END
   FROM v_expense_recoveries r
   LEFT JOIN expense_share_refund_allocations f ON f.recovery_id=r.id
    AND EXISTS(SELECT 1 FROM expense_share_members m WHERE m.id=f.member_id AND m.is_self=1)
   WHERE r.include_in_budget=1
 UNION ALL SELECT t.id,t.book_id,NULL,NULL,t.occurred_local_date,d.book_fee_minor FROM v_posted_transactions t JOIN v_transfer_details d ON d.transaction_id=t.id WHERE d.fee_in_expense=1 AND d.fee_in_budget=1;

-- Settlement legs join the effective account flows; received raises the
-- account, returned lowers it.
DROP VIEW v_effective_movements;
CREATE VIEW v_effective_movements AS
 SELECT m.* FROM account_movements m JOIN v_posted_transactions t ON t.id=m.transaction_id WHERE t.include_in_assets=1 AND t.balance_mode='apply'
 UNION ALL SELECT m.* FROM account_movements m JOIN balance_adjustments a ON a.id=m.adjustment_id WHERE a.posting_state='posted'
 UNION ALL SELECT r.id,r.account_id,r.account_currency_id,r.transaction_id,NULL,'income',r.account_minor,r.occurred_at_ms FROM v_expense_recoveries r WHERE r.account_id IS NOT NULL AND r.balance_mode='apply'
 UNION ALL SELECT e.id,e.account_id,e.account_currency_id,NULL,NULL,CASE WHEN e.kind='fund' THEN 'expense' ELSE 'income' END,CASE WHEN e.kind='fund' THEN -e.cash_minor ELSE e.cash_minor END,e.occurred_at_ms FROM v_prepaid_events e WHERE e.kind IN ('fund','refund')
 UNION ALL SELECT s.id,s.account_id,s.currency_id,s.transaction_id,NULL,
  CASE WHEN s.direction='received' THEN 'share_received' ELSE 'share_returned' END,
  CASE WHEN s.direction='received' THEN s.amount_minor ELSE -s.amount_minor END,s.occurred_at_ms
 FROM expense_share_settlements s WHERE s.deleted_at_ms IS NULL;

-- Per-member tracking status: refunded reduces the claim, net received is
-- live settlements, pending and overpaid are derived and stable.
CREATE VIEW v_share_member_status AS
 SELECT m.id AS member_id,m.transaction_id,m.book_id,m.name,m.is_self,m.sort_order,m.note,
  m.share_minor,m.book_share_minor,
  COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f JOIN expense_recoveries r ON r.id=f.recovery_id
   WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0) AS refunded_minor,
  COALESCE((SELECT SUM(f.book_minor) FROM expense_share_refund_allocations f JOIN expense_recoveries r ON r.id=f.recovery_id
   WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0) AS refunded_book_minor,
  COALESCE((SELECT SUM(CASE WHEN direction='received' THEN amount_minor ELSE -amount_minor END)
   FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0) AS net_received_minor,
  COALESCE((SELECT SUM(CASE WHEN direction='received' THEN book_minor ELSE -book_minor END)
   FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0) AS net_received_book_minor,
  MAX(0,m.share_minor
   -COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f JOIN expense_recoveries r ON r.id=f.recovery_id
    WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0)
   -COALESCE((SELECT SUM(CASE WHEN direction='received' THEN amount_minor ELSE -amount_minor END)
    FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0)) AS pending_minor,
  MAX(0,COALESCE((SELECT SUM(CASE WHEN direction='received' THEN amount_minor ELSE -amount_minor END)
    FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0)
   -(m.share_minor-COALESCE((SELECT SUM(f.amount_minor) FROM expense_share_refund_allocations f
    JOIN expense_recoveries r ON r.id=f.recovery_id WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0))) AS overpaid_minor,
  MAX(0,m.book_share_minor
   -COALESCE((SELECT SUM(f.book_minor) FROM expense_share_refund_allocations f JOIN expense_recoveries r ON r.id=f.recovery_id
    WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0)
   -COALESCE((SELECT SUM(CASE WHEN direction='received' THEN book_minor ELSE -book_minor END)
    FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0)) AS pending_book_minor,
  MAX(0,COALESCE((SELECT SUM(CASE WHEN direction='received' THEN book_minor ELSE -book_minor END)
    FROM expense_share_settlements WHERE member_id=m.id AND deleted_at_ms IS NULL),0)
   -(m.book_share_minor-COALESCE((SELECT SUM(f.book_minor) FROM expense_share_refund_allocations f
    JOIN expense_recoveries r ON r.id=f.recovery_id WHERE f.member_id=m.id AND r.deleted_at_ms IS NULL),0))) AS overpaid_book_minor
 FROM expense_share_members m;

-- Cross-row seal invoked by the workspace as the last statement of any write
-- touching shares or refunds: recoveries on shared expenses must be exactly
-- member-allocated, posted share sets must still sum to their parent, and the
-- line x member matrix must stay complete for posted expenses.
CREATE TABLE expense_share_check (id INTEGER);
CREATE TRIGGER expense_share_verify BEFORE INSERT ON expense_share_check BEGIN
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_recoveries r
  WHERE r.deleted_at_ms IS NULL
   AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=r.transaction_id)
   AND (SELECT COALESCE(SUM(f.amount_minor),0) FROM expense_share_refund_allocations f
    WHERE f.recovery_id=r.id)<>r.amount_minor)
 THEN RAISE(ABORT,'SHARE_REFUND_INCOMPLETE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_recoveries r
  WHERE r.deleted_at_ms IS NULL
   AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=r.transaction_id)
   AND (SELECT COALESCE(SUM(f.book_minor),0) FROM expense_share_refund_allocations f
    WHERE f.recovery_id=r.id)<>COALESCE(r.book_minor,r.amount_minor))
 THEN RAISE(ABORT,'SHARE_REFUND_INCOMPLETE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM transactions t
  WHERE t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted'
   AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=t.id)
   AND ((SELECT COALESCE(SUM(share_minor),0) FROM expense_share_members WHERE transaction_id=t.id)<>t.paid_minor
    OR (SELECT COALESCE(SUM(book_share_minor),0) FROM expense_share_members WHERE transaction_id=t.id)<>t.book_minor))
 THEN RAISE(ABORT,'SHARE_MEMBER_SUM_MISMATCH') END;
  SELECT CASE WHEN EXISTS(
   SELECT 1 FROM transactions t
   WHERE t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted'
    AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=t.id)
    AND NOT EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=t.id AND is_self=1))
  THEN RAISE(ABORT,'SHARE_SELF_MISSING') END;
  SELECT CASE WHEN EXISTS(
   SELECT 1 FROM expense_share_members m JOIN transactions t ON t.id=m.transaction_id
  WHERE t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted'
   AND ((SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_share_allocations a WHERE a.member_id=m.id)<>m.share_minor
    OR (SELECT COALESCE(SUM(a.book_minor),0) FROM expense_share_allocations a WHERE a.member_id=m.id)<>m.book_share_minor))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_INCOMPLETE') END;
 SELECT CASE WHEN EXISTS(
  SELECT 1 FROM expense_category_lines l JOIN transactions t ON t.id=l.transaction_id
  WHERE t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted'
   AND EXISTS(SELECT 1 FROM expense_share_members WHERE transaction_id=l.transaction_id)
   AND ((SELECT COALESCE(SUM(a.amount_minor),0) FROM expense_share_allocations a WHERE a.line_id=l.id)<>l.amount_minor
    OR (SELECT COALESCE(SUM(a.book_minor),0) FROM expense_share_allocations a WHERE a.line_id=l.id)<>l.book_minor))
 THEN RAISE(ABORT,'SHARE_ALLOCATION_INCOMPLETE') END;
END;

-- Book deletion clears share data with the existing shared-account carry-over;
-- the same pass removes category lines and recovery allocations (V22 gaps that
-- would otherwise leave dangling references behind).
DROP TRIGGER book_physical_delete;
CREATE TRIGGER book_physical_delete BEFORE DELETE ON books BEGIN
 SELECT CASE WHEN OLD.archived_at_ms IS NULL OR NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE id=1 AND book_id=OLD.id AND revision=OLD.revision)
 OR EXISTS(SELECT 1 FROM db_meta WHERE key='active_book_id' AND value=OLD.id) THEN RAISE(ABORT,'BOOK_DELETE_UNAVAILABLE') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM v_prepaid_balances WHERE book_id=OLD.id AND (remaining_minor<>0 OR remaining_book_minor<>0)) THEN RAISE(ABORT,'BOOK_DELETE_PREPAID_OPEN') END;
 SELECT CASE WHEN (SELECT COUNT(*) FROM book_deletion_balances)<>(SELECT COUNT(*) FROM accounts)
 OR EXISTS(SELECT 1 FROM book_deletion_balances p JOIN accounts a ON a.id=p.account_id WHERE p.currency_id<>a.currency_id OR p.expected_minor<>(SELECT balance_minor FROM v_account_balances WHERE account_id=p.account_id)) THEN RAISE(ABORT,'BOOK_DELETE_BALANCE_CHANGED') END;
 INSERT OR IGNORE INTO book_deletion_resources SELECT a.relative_path FROM attachments a WHERE EXISTS(SELECT 1 FROM transaction_attachments l JOIN transactions t ON t.id=l.transaction_id WHERE l.attachment_id=a.id AND t.book_id=OLD.id) OR EXISTS(SELECT 1 FROM prepaid_event_attachments l JOIN prepaid_events e ON e.id=l.event_id JOIN prepaid_projects p ON p.id=e.project_id WHERE l.attachment_id=a.id AND p.book_id=OLD.id);
 INSERT OR IGNORE INTO book_deletion_resources SELECT substr(icon_key,10) FROM category_history WHERE book_id=OLD.id AND icon_key LIKE 'resource:%';
 INSERT OR IGNORE INTO book_deletion_resources SELECT substr(n.icon_key,10) FROM category_history_nodes n JOIN category_history h ON h.id=n.snapshot_id WHERE h.book_id=OLD.id AND n.icon_key LIKE 'resource:%';
 INSERT OR IGNORE INTO book_deletion_resources SELECT substr(icon_key,10) FROM categories WHERE book_id=OLD.id AND icon_key LIKE 'resource:%';
 INSERT OR IGNORE INTO book_deletion_merchants SELECT merchant_id FROM transactions WHERE book_id=OLD.id AND merchant_id IS NOT NULL;
 DELETE FROM transaction_attachments WHERE transaction_id IN (SELECT id FROM transactions WHERE book_id=OLD.id);
 DELETE FROM transaction_tags WHERE book_id=OLD.id;
 DELETE FROM fx_snapshots WHERE transaction_id IN (SELECT id FROM transactions WHERE book_id=OLD.id);
 DELETE FROM account_movements WHERE transaction_id IN (SELECT id FROM transactions WHERE book_id=OLD.id);
 DELETE FROM transfer_details WHERE transaction_id IN (SELECT id FROM transactions WHERE book_id=OLD.id);
 DELETE FROM fx_transfer_details WHERE transaction_id IN (SELECT id FROM transactions WHERE book_id=OLD.id);
 DELETE FROM expense_share_refund_allocations WHERE book_id=OLD.id;
 DELETE FROM expense_recovery_allocations WHERE book_id=OLD.id;
 DELETE FROM expense_recoveries WHERE book_id=OLD.id;
 DELETE FROM expense_share_settlements WHERE book_id=OLD.id;
 DELETE FROM expense_share_allocations WHERE book_id=OLD.id;
 DELETE FROM expense_category_lines WHERE book_id=OLD.id;
 DELETE FROM expense_share_members WHERE book_id=OLD.id;
 DELETE FROM prepaid_event_attachments WHERE event_id IN (SELECT e.id FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id WHERE p.book_id=OLD.id);
 DELETE FROM prepaid_allocations WHERE event_id IN (SELECT e.id FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id WHERE p.book_id=OLD.id);
 DELETE FROM prepaid_events WHERE project_id IN (SELECT id FROM prepaid_projects WHERE book_id=OLD.id);
 DELETE FROM prepaid_projects WHERE book_id=OLD.id;
 DELETE FROM transactions WHERE book_id=OLD.id;
 DELETE FROM budget_lines WHERE book_id=OLD.id;
 DELETE FROM budget_nature_lines WHERE book_id=OLD.id;
 DELETE FROM budgets WHERE book_id=OLD.id;
 DELETE FROM tags WHERE book_id=OLD.id;
 DELETE FROM category_history_nodes WHERE snapshot_id IN (SELECT id FROM category_history WHERE book_id=OLD.id);
 DELETE FROM category_history WHERE book_id=OLD.id;
 DELETE FROM categories WHERE book_id=OLD.id;
 DELETE FROM category_references WHERE book_id=OLD.id;
 DELETE FROM import_rows WHERE batch_id IN (SELECT id FROM import_batches WHERE book_id=OLD.id);
 DELETE FROM import_batches WHERE book_id=OLD.id;
 DELETE FROM merchants WHERE id IN (SELECT id FROM book_deletion_merchants) AND NOT EXISTS(SELECT 1 FROM transactions WHERE merchant_id=merchants.id);
 DELETE FROM attachments WHERE relative_path IN (SELECT relative_path FROM book_deletion_resources) AND NOT EXISTS(SELECT 1 FROM transaction_attachments WHERE attachment_id=attachments.id) AND NOT EXISTS(SELECT 1 FROM prepaid_event_attachments WHERE attachment_id=attachments.id) AND NOT EXISTS(SELECT 1 FROM categories WHERE icon_key='resource:'||attachments.relative_path) AND NOT EXISTS(SELECT 1 FROM accounts WHERE icon_key='resource:'||attachments.relative_path) AND NOT EXISTS(SELECT 1 FROM category_history_nodes WHERE icon_key='resource:'||attachments.relative_path);
 INSERT OR IGNORE INTO book_deletion_files SELECT relative_path FROM book_deletion_resources WHERE NOT EXISTS(SELECT 1 FROM attachments a WHERE a.relative_path=book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM categories c WHERE c.icon_key='resource:'||book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM accounts a WHERE a.icon_key='resource:'||book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM category_history_nodes n WHERE n.icon_key='resource:'||book_deletion_resources.relative_path);
 INSERT INTO balance_adjustments(id,account_id,kind,before_minor,after_minor,delta_minor,reason,occurred_at_ms,created_at_ms)
 SELECT p.adjustment_id,p.account_id,'calibration',p.expected_minor-p.carry_minor,p.expected_minor,p.carry_minor,'账本删除余额结转',c.occurred_at_ms,c.occurred_at_ms FROM book_deletion_balances p CROSS JOIN book_deletion_context c WHERE p.carry_minor<>0;
 INSERT INTO account_movements(id,account_id,currency_id,adjustment_id,leg,delta_minor,occurred_at_ms)
 SELECT p.adjustment_id||'-movement',p.account_id,p.currency_id,p.adjustment_id,'adjustment',p.carry_minor,c.occurred_at_ms FROM book_deletion_balances p CROSS JOIN book_deletion_context c WHERE p.carry_minor<>0;
 UPDATE balance_adjustments SET posting_state='posted' WHERE id IN (SELECT adjustment_id FROM book_deletion_balances WHERE carry_minor<>0);
 UPDATE accounts SET revision=revision+1,updated_at_ms=(SELECT occurred_at_ms FROM book_deletion_context) WHERE id IN (SELECT account_id FROM book_deletion_balances WHERE carry_minor<>0);
END;
