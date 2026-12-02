-- V25: credit card installment plans.
-- installment_plans links one posted, balance-applied expense on a liability
-- account (the card purchase) to a repayment schedule: the principal being
-- financed (never above the source paid amount), the term length, the first
-- due date and the fee preview mode ('none', 'per_period' fixed fee,
-- 'one_time' total fee, 'manual' per-period amounts written by the app).
-- The plan only models repayment metadata; funds keep flowing through normal
-- account movements (the source expense and the repayment transfers).
-- installment_periods materialize each due slice exactly once:
-- (plan_id,period_index) is the idempotency key, principalMinor sums back to
-- the plan principal (the app spreads the remainder deterministically), and
-- planned_fee_minor is the preview only. installment_payment_allocations bind
-- the transfer_in leg of a posted repayment transfer to a period; operation_id
-- makes repayment writes idempotent, the (transaction,book) foreign key keeps
-- a repayment inside one book, and capacity triggers cap a repayment at its
-- actual transfer_in delta shared across every plan it touches.
-- Active plans are sealed by installment_check; closing a plan freezes it and
-- keeps allocated periods plus allocation history. Book deletion clears
-- allocations, periods and plans before transactions disappear.
CREATE TABLE installment_plans (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  source_transaction_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  principal_minor INTEGER NOT NULL CHECK(typeof(principal_minor)='integer' AND principal_minor BETWEEN 1 AND 9007199254740991),
  total_periods INTEGER NOT NULL CHECK(typeof(total_periods)='integer' AND total_periods BETWEEN 1 AND 120),
  first_due_local_date TEXT NOT NULL CHECK(length(first_due_local_date)=10
    AND date(first_due_local_date,'+0 days') IS NOT NULL
    AND date(first_due_local_date,'+0 days')=first_due_local_date),
  fee_mode TEXT NOT NULL CHECK(fee_mode IN ('none','per_period','one_time','manual')),
  fee_minor INTEGER,
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','closed')),
  closed_at_ms INTEGER CHECK(closed_at_ms IS NULL OR (typeof(closed_at_ms)='integer' AND closed_at_ms>0)),
  adjustment_note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(id,book_id),
  CHECK(principal_minor>=total_periods),
  CHECK(fee_mode NOT IN ('none','manual') OR fee_minor IS NULL),
  CHECK(fee_mode NOT IN ('per_period','one_time') OR (typeof(fee_minor)='integer' AND fee_minor BETWEEN 1 AND 9007199254740991)),
  CHECK((status='closed')=(closed_at_ms IS NOT NULL)),
  FOREIGN KEY(source_transaction_id,book_id) REFERENCES transactions(id,book_id),
  FOREIGN KEY(account_id,currency_id) REFERENCES accounts(id,currency_id)
);
CREATE INDEX installment_plan_book ON installment_plans(book_id,status,deleted_at_ms);
CREATE INDEX installment_plan_source ON installment_plans(source_transaction_id);
-- One live schedule per purchase: closed or deleted history may coexist.
CREATE UNIQUE INDEX one_active_installment_plan ON installment_plans(source_transaction_id)
  WHERE deleted_at_ms IS NULL AND status='active';

CREATE TABLE installment_periods (
  id TEXT PRIMARY KEY NOT NULL,
  plan_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  period_index INTEGER NOT NULL CHECK(typeof(period_index)='integer' AND period_index BETWEEN 1 AND 120),
  due_local_date TEXT NOT NULL CHECK(length(due_local_date)=10
    AND date(due_local_date,'+0 days') IS NOT NULL
    AND date(due_local_date,'+0 days')=due_local_date),
  principal_minor INTEGER NOT NULL CHECK(typeof(principal_minor)='integer' AND principal_minor BETWEEN 1 AND 9007199254740991),
  planned_fee_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(planned_fee_minor)='integer' AND planned_fee_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(plan_id,period_index),
  UNIQUE(id,book_id),
  FOREIGN KEY(plan_id,book_id) REFERENCES installment_plans(id,book_id)
);
CREATE INDEX installment_period_plan ON installment_periods(plan_id,period_index);

CREATE TABLE installment_payment_allocations (
  id TEXT PRIMARY KEY NOT NULL,
  plan_id TEXT NOT NULL,
  period_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  repayment_transaction_id TEXT NOT NULL,
  allocated_principal_minor INTEGER NOT NULL CHECK(typeof(allocated_principal_minor)='integer' AND allocated_principal_minor BETWEEN 1 AND 9007199254740991),
  operation_id TEXT NOT NULL CHECK(length(operation_id) BETWEEN 1 AND 64),
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  UNIQUE(operation_id),
  UNIQUE(id,book_id),
  FOREIGN KEY(plan_id,book_id) REFERENCES installment_plans(id,book_id),
  FOREIGN KEY(period_id,book_id) REFERENCES installment_periods(id,book_id),
  FOREIGN KEY(repayment_transaction_id,book_id) REFERENCES transactions(id,book_id)
);
CREATE INDEX installment_allocation_plan ON installment_payment_allocations(plan_id,period_id);
CREATE INDEX installment_allocation_repayment ON installment_payment_allocations(repayment_transaction_id);

CREATE TRIGGER installment_plan_insert_guard BEFORE INSERT ON installment_plans
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM books WHERE id=NEW.book_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_BOOK_MISSING') END;
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM transactions t WHERE t.id=NEW.source_transaction_id AND t.book_id=NEW.book_id
   AND t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted'
   AND t.balance_mode='apply' AND t.currency_id=NEW.currency_id)
 THEN RAISE(ABORT,'INSTALLMENT_SOURCE_INVALID') END;
 SELECT CASE WHEN (SELECT paid_minor FROM transactions WHERE id=NEW.source_transaction_id) < NEW.principal_minor
 THEN RAISE(ABORT,'INSTALLMENT_PRINCIPAL_EXCEEDS_SOURCE') END;
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM accounts a WHERE a.id=NEW.account_id AND a.currency_id=NEW.currency_id
   AND a.kind='liability' AND a.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_ACCOUNT_INVALID') END;
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM account_movements m WHERE m.transaction_id=NEW.source_transaction_id
   AND m.account_id=NEW.account_id AND m.currency_id=NEW.currency_id)
 THEN RAISE(ABORT,'INSTALLMENT_SOURCE_ACCOUNT_MISMATCH') END;
END;

-- Identity fields never move; the schedule stays editable while active so
-- plan adjustments rewrite due dates or the term in one transaction. Closed
-- plans are fully frozen and deleted plans cannot be touched at all.
CREATE TRIGGER installment_plan_update_guard BEFORE UPDATE ON installment_plans
BEGIN
 SELECT CASE WHEN OLD.deleted_at_ms IS NOT NULL
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_DELETED') END;
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.book_id<>OLD.book_id
  OR NEW.source_transaction_id<>OLD.source_transaction_id OR NEW.account_id<>OLD.account_id
  OR NEW.currency_id<>OLD.currency_id OR NEW.created_at_ms<>OLD.created_at_ms
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_IDENTITY_LOCKED') END;
 SELECT CASE WHEN OLD.status='closed' AND (
  NEW.status<>'closed' OR NEW.closed_at_ms<>OLD.closed_at_ms OR NEW.principal_minor<>OLD.principal_minor
  OR NEW.total_periods<>OLD.total_periods OR NEW.first_due_local_date<>OLD.first_due_local_date
  OR NEW.fee_mode<>OLD.fee_mode OR NEW.fee_minor IS NOT OLD.fee_minor
  OR NEW.adjustment_note<>OLD.adjustment_note)
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_CLOSED') END;
 SELECT CASE WHEN NEW.deleted_at_ms IS NOT NULL AND OLD.deleted_at_ms IS NULL AND EXISTS(
  SELECT 1 FROM installment_payment_allocations a WHERE a.plan_id=NEW.id)
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_HAS_PAYMENTS') END;
END;

CREATE TRIGGER installment_plan_no_hard_delete BEFORE DELETE ON installment_plans
 WHEN (1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
  WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'installment plan must be soft-deleted'); END;

CREATE TRIGGER installment_period_insert_guard BEFORE INSERT ON installment_periods
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.id=NEW.plan_id AND p.book_id=NEW.book_id AND p.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_PLAN_MISSING') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.id=NEW.plan_id AND p.book_id=NEW.book_id AND p.status='active')
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_CLOSED') END;
 SELECT CASE WHEN NEW.period_index>(SELECT total_periods FROM installment_plans
  WHERE id=NEW.plan_id AND book_id=NEW.book_id)
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_INDEX_EXCEEDED') END;
END;

-- Period slices are identified by their index; amounts may only be adjusted
-- while the plan is active and never below what repayments already claimed.
CREATE TRIGGER installment_period_update_guard BEFORE UPDATE ON installment_periods
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.plan_id<>OLD.plan_id OR NEW.book_id<>OLD.book_id
  OR NEW.period_index<>OLD.period_index OR NEW.created_at_ms<>OLD.created_at_ms
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_IDENTITY_LOCKED') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.id=NEW.plan_id AND p.book_id=NEW.book_id AND p.status='active' AND p.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'INSTALLMENT_PLAN_CLOSED') END;
 SELECT CASE WHEN NEW.principal_minor < (SELECT COALESCE(SUM(a.allocated_principal_minor),0)
  FROM installment_payment_allocations a WHERE a.period_id=NEW.id)
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_BELOW_ALLOCATED') END;
END;

-- Only periods without repayments may be discarded (early-settlement cleanup
-- or schedule rebuilds); allocated slices keep their history.
CREATE TRIGGER installment_period_delete_guard BEFORE DELETE ON installment_periods
 WHEN EXISTS(SELECT 1 FROM installment_payment_allocations a WHERE a.period_id=OLD.id)
  AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
   WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'allocated installment period must be kept'); END;

CREATE TRIGGER installment_allocation_insert_guard BEFORE INSERT ON installment_payment_allocations
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.id=NEW.plan_id AND p.book_id=NEW.book_id AND p.deleted_at_ms IS NULL AND p.status='active')
 THEN RAISE(ABORT,'INSTALLMENT_ALLOCATION_PLAN_UNAVAILABLE') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM installment_periods q
  WHERE q.id=NEW.period_id AND q.book_id=NEW.book_id AND q.plan_id=NEW.plan_id)
 THEN RAISE(ABORT,'INSTALLMENT_ALLOCATION_PERIOD_MISMATCH') END;
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM transactions t WHERE t.id=NEW.repayment_transaction_id AND t.book_id=NEW.book_id
   AND t.kind='transfer' AND t.deleted_at_ms IS NULL AND t.posting_state='posted')
 THEN RAISE(ABORT,'INSTALLMENT_REPAYMENT_INVALID') END;
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM installment_plans p JOIN account_movements m ON m.transaction_id=NEW.repayment_transaction_id
  WHERE p.id=NEW.plan_id AND p.book_id=NEW.book_id AND m.leg='transfer_in'
   AND m.account_id=p.account_id AND m.currency_id=p.currency_id)
 THEN RAISE(ABORT,'INSTALLMENT_REPAYMENT_ACCOUNT_MISMATCH') END;
 SELECT CASE WHEN NEW.allocated_principal_minor > (SELECT q.principal_minor FROM installment_periods q
   WHERE q.id=NEW.period_id AND q.book_id=NEW.book_id)
  - (SELECT COALESCE(SUM(a.allocated_principal_minor),0) FROM installment_payment_allocations a
   WHERE a.period_id=NEW.period_id)
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_EXCEEDED') END;
 SELECT CASE WHEN NEW.allocated_principal_minor > (SELECT m.delta_minor FROM account_movements m
   JOIN installment_plans p ON p.id=NEW.plan_id WHERE m.transaction_id=NEW.repayment_transaction_id
   AND m.leg='transfer_in' AND m.account_id=p.account_id)
  - (SELECT COALESCE(SUM(a.allocated_principal_minor),0) FROM installment_payment_allocations a
   WHERE a.repayment_transaction_id=NEW.repayment_transaction_id)
 THEN RAISE(ABORT,'INSTALLMENT_REPAYMENT_EXCEEDED') END;
END;

-- Allocations are immutable: undoing a repayment binding deletes the row and
-- re-inserting uses a fresh operation_id, so retry double-taps stay idempotent.
CREATE TRIGGER installment_allocation_immutable BEFORE UPDATE ON installment_payment_allocations
BEGIN SELECT RAISE(ABORT,'INSTALLMENT_ALLOCATION_IMMUTABLE'); END;

CREATE TRIGGER installment_allocation_delete_guard BEFORE DELETE ON installment_payment_allocations
 WHEN EXISTS(SELECT 1 FROM installment_plans p
   WHERE p.id=OLD.plan_id AND p.book_id=OLD.book_id AND (p.status='closed' OR p.deleted_at_ms IS NOT NULL))
  AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
   WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'closed installment plan keeps its allocation history'); END;

-- A purchase financing an active plan cannot be deleted or unposted, and a
-- repayment transfer that claimed periods cannot disappear either.
CREATE TRIGGER installment_transaction_guard BEFORE UPDATE OF deleted_at_ms,posting_state ON transactions
 WHEN (NEW.deleted_at_ms IS NOT NULL AND OLD.deleted_at_ms IS NULL)
  OR (NEW.posting_state='draft' AND OLD.posting_state='posted')
BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.source_transaction_id=NEW.id AND p.status='active' AND p.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'INSTALLMENT_SOURCE_LOCKED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM installment_payment_allocations a
  WHERE a.repayment_transaction_id=NEW.id)
 THEN RAISE(ABORT,'INSTALLMENT_REPAYMENT_LOCKED') END;
END;

-- Plan detail, list and repayment reads join everything in one pass.
CREATE VIEW v_installment_plans AS
 SELECT p.id,p.book_id,p.source_transaction_id,p.account_id,p.currency_id,
  p.principal_minor,p.total_periods,p.first_due_local_date,p.fee_mode,p.fee_minor,
  p.status,p.closed_at_ms,p.adjustment_note,p.created_at_ms,p.updated_at_ms,p.revision,p.deleted_at_ms,
  (SELECT COALESCE(SUM(a.allocated_principal_minor),0) FROM installment_payment_allocations a
   WHERE a.plan_id=p.id) AS allocated_minor,
  p.principal_minor-(SELECT COALESCE(SUM(a.allocated_principal_minor),0)
   FROM installment_payment_allocations a WHERE a.plan_id=p.id) AS remaining_minor,
  (SELECT COUNT(*) FROM installment_periods q WHERE q.plan_id=p.id) AS period_count,
  (SELECT COUNT(*) FROM installment_periods q WHERE q.plan_id=p.id
   AND q.principal_minor<=(SELECT COALESCE(SUM(a.allocated_principal_minor),0)
    FROM installment_payment_allocations a WHERE a.period_id=q.id)) AS paid_period_count,
  (SELECT MIN(q.due_local_date) FROM installment_periods q WHERE q.plan_id=p.id
   AND q.principal_minor>(SELECT COALESCE(SUM(a.allocated_principal_minor),0)
    FROM installment_payment_allocations a WHERE a.period_id=q.id)) AS next_due_local_date,
  (SELECT COALESCE(SUM(q.planned_fee_minor),0) FROM installment_periods q
   WHERE q.plan_id=p.id) AS planned_fee_total_minor,
  CASE WHEN p.status='closed' THEN 'closed'
   WHEN p.principal_minor<=(SELECT COALESCE(SUM(a.allocated_principal_minor),0)
    FROM installment_payment_allocations a WHERE a.plan_id=p.id) THEN 'settled'
   ELSE 'active' END AS plan_state
 FROM installment_plans p;

CREATE VIEW v_installment_periods AS
 SELECT q.id AS period_id,q.plan_id,q.book_id,q.period_index,q.due_local_date,
  q.principal_minor AS period_principal_minor,q.planned_fee_minor,
  q.created_at_ms AS period_created_at_ms,q.updated_at_ms AS period_updated_at_ms,
  q.revision AS period_revision,q.deleted_at_ms AS period_deleted_at_ms,
  (SELECT COALESCE(SUM(a.allocated_principal_minor),0) FROM installment_payment_allocations a
   WHERE a.period_id=q.id) AS allocated_minor,
  q.principal_minor-(SELECT COALESCE(SUM(a.allocated_principal_minor),0)
   FROM installment_payment_allocations a WHERE a.period_id=q.id) AS remaining_minor,
  p.source_transaction_id,p.account_id,p.currency_id,p.principal_minor AS plan_principal_minor,
  p.total_periods,p.first_due_local_date,p.fee_mode,p.fee_minor AS plan_fee_minor,
  p.status AS plan_status,p.closed_at_ms AS plan_closed_at_ms,p.adjustment_note,
  p.created_at_ms AS plan_created_at_ms,p.updated_at_ms AS plan_updated_at_ms,
  p.revision AS plan_revision,p.deleted_at_ms AS plan_deleted_at_ms
 FROM installment_periods q JOIN installment_plans p ON p.id=q.plan_id AND p.book_id=q.book_id;

CREATE VIEW v_installment_allocations AS
 SELECT a.id AS allocation_id,a.plan_id,a.period_id,a.book_id,a.repayment_transaction_id,
  a.allocated_principal_minor,a.operation_id,a.note,a.created_at_ms AS allocation_created_at_ms,
  p.source_transaction_id,p.account_id,p.currency_id,p.principal_minor AS plan_principal_minor,
  p.status AS plan_status,p.deleted_at_ms AS plan_deleted_at_ms,
  q.period_index,q.due_local_date,q.principal_minor AS period_principal_minor,
  t.occurred_at_ms AS repayment_occurred_at_ms,t.note AS repayment_note
 FROM installment_payment_allocations a
  JOIN installment_plans p ON p.id=a.plan_id AND p.book_id=a.book_id
  JOIN installment_periods q ON q.id=a.period_id AND q.book_id=a.book_id
  JOIN transactions t ON t.id=a.repayment_transaction_id AND t.book_id=a.book_id;

-- Cross-row seal invoked by the workspace after installment writes: the
-- materialized slices must rebuild the plan exactly and no repayment may
-- claim more than its slice.
CREATE TABLE installment_check (id INTEGER);
CREATE TRIGGER installment_verify BEFORE INSERT ON installment_check BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.deleted_at_ms IS NULL AND p.status='active'
  AND (SELECT COUNT(*) FROM installment_periods q WHERE q.plan_id=p.id)<>p.total_periods)
 THEN RAISE(ABORT,'INSTALLMENT_PERIOD_COUNT_MISMATCH') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM installment_plans p
  WHERE p.deleted_at_ms IS NULL AND p.status='active'
  AND (SELECT COALESCE(SUM(q.principal_minor),0) FROM installment_periods q WHERE q.plan_id=p.id)<>p.principal_minor)
 THEN RAISE(ABORT,'INSTALLMENT_PRINCIPAL_MISMATCH') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM installment_payment_allocations a
  JOIN installment_periods q ON q.id=a.period_id
  WHERE a.allocated_principal_minor>q.principal_minor)
 THEN RAISE(ABORT,'INSTALLMENT_ALLOCATION_EXCEEDED') END;
END;

-- Book deletion clears installment data; allocations and periods go before
-- plans and plans before the transactions they reference.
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
  DELETE FROM installment_payment_allocations WHERE book_id=OLD.id;
  DELETE FROM installment_periods WHERE book_id=OLD.id;
  DELETE FROM installment_plans WHERE book_id=OLD.id;
  DELETE FROM recurring_rule_tags WHERE book_id=OLD.id;
  DELETE FROM recurring_occurrences WHERE book_id=OLD.id;
  DELETE FROM recurring_rules WHERE book_id=OLD.id;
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
