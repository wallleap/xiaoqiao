-- V24: recurring entry rules and their occurrences.
-- recurring_rules snapshots a reusable posting template (kind, category,
-- currency, amount, accounts, nature, budget/asset switches, note) plus the
-- schedule contract: frequency, the canonical anchor date (period 1 identity,
-- day-of-month/day-in-year derive from it and shorter months collapse to the
-- month end without moving the anchor), the timezone the schedule is computed
-- in, the execution mode (confirm by default, opt-in auto posting), the end
-- condition and the lifecycle status. recurring_occurrences materialize due
-- periods exactly once: (rule_id, scheduled_local_date) is the idempotency
-- key, one-time amount/date/account adjustments live on the row, posted rows
-- own a stable transaction id, and processed rows (posted/skipped/failed)
-- survive schedule edits and transaction deletion so nothing is rebuilt.
-- recurring_check seals the end-condition envelope the app-side expansion
-- must respect. Book deletion clears rules, tags and occurrences.
CREATE TABLE recurring_rules (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 40),
  kind TEXT NOT NULL CHECK(kind IN ('expense','income','transfer')),
  category_id TEXT,
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  paid_minor INTEGER NOT NULL CHECK(typeof(paid_minor)='integer' AND paid_minor BETWEEN 1 AND 9007199254740991),
  book_currency_id TEXT NOT NULL REFERENCES currencies(id),
  book_minor INTEGER CHECK(book_minor IS NULL OR (typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991)),
  account_id TEXT,
  counter_account_id TEXT,
  spending_nature_id TEXT,
  include_in_budget INTEGER NOT NULL DEFAULT 0 CHECK(include_in_budget IN (0,1)),
  include_in_assets INTEGER NOT NULL DEFAULT 1 CHECK(include_in_assets IN (0,1)),
  balance_mode TEXT NOT NULL DEFAULT 'apply' CHECK(balance_mode IN ('apply','preserve')),
  note TEXT NOT NULL DEFAULT '',
  freq TEXT NOT NULL CHECK(freq IN ('weekly','monthly','yearly')),
  anchor_local_date TEXT NOT NULL CHECK(length(anchor_local_date)=10
    AND date(anchor_local_date,'+0 days') IS NOT NULL
    AND date(anchor_local_date,'+0 days')=anchor_local_date),
  timezone_id TEXT NOT NULL CHECK(length(timezone_id) BETWEEN 1 AND 64),
  auto_post INTEGER NOT NULL DEFAULT 0 CHECK(auto_post IN (0,1)),
  end_kind TEXT NOT NULL DEFAULT 'never' CHECK(end_kind IN ('never','until_date','count')),
  end_local_date TEXT CHECK(end_local_date IS NULL OR (length(end_local_date)=10
    AND date(end_local_date,'+0 days') IS NOT NULL
    AND date(end_local_date,'+0 days')=end_local_date)),
  end_count INTEGER CHECK(end_count IS NULL OR (typeof(end_count)='integer' AND end_count>=1)),
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','paused','ended')),
  source_transaction_id TEXT,
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(id,book_id),
  CHECK(kind<>'transfer' OR (account_id IS NOT NULL AND counter_account_id IS NOT NULL AND account_id<>counter_account_id)),
  CHECK(kind='transfer' OR counter_account_id IS NULL),
  CHECK(currency_id<>book_currency_id OR book_minor=paid_minor),
  CHECK(end_kind='never' OR (end_kind='until_date' AND end_local_date IS NOT NULL AND end_count IS NULL)
    OR (end_kind='count' AND end_count IS NOT NULL AND end_local_date IS NULL)),
  FOREIGN KEY(source_transaction_id,book_id) REFERENCES transactions(id,book_id)
);
CREATE INDEX recurring_rule_book ON recurring_rules(book_id,status,deleted_at_ms);

CREATE TABLE recurring_rule_tags (
  rule_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  PRIMARY KEY(rule_id,tag_id),
  FOREIGN KEY(rule_id,book_id) REFERENCES recurring_rules(id,book_id),
  FOREIGN KEY(tag_id,book_id) REFERENCES tags(id,book_id)
);

CREATE TABLE recurring_occurrences (
  id TEXT PRIMARY KEY NOT NULL,
  rule_id TEXT NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  scheduled_local_date TEXT NOT NULL CHECK(length(scheduled_local_date)=10
    AND date(scheduled_local_date,'+0 days') IS NOT NULL
    AND date(scheduled_local_date,'+0 days')=scheduled_local_date),
  amount_minor INTEGER CHECK(amount_minor IS NULL OR (typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991)),
  actual_local_date TEXT CHECK(actual_local_date IS NULL OR (length(actual_local_date)=10
    AND date(actual_local_date,'+0 days') IS NOT NULL
    AND date(actual_local_date,'+0 days')=actual_local_date)),
  account_id TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','posted','skipped','failed')),
  transaction_id TEXT,
  error_code TEXT CHECK(error_code IS NULL OR length(error_code) BETWEEN 1 AND 40),
  processed_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  UNIQUE(rule_id,scheduled_local_date),
  UNIQUE(id,book_id),
  UNIQUE(transaction_id),
  CHECK(transaction_id IS NULL OR status='posted'),
  CHECK(status<>'posted' OR transaction_id IS NOT NULL),
  CHECK(status<>'posted' OR processed_at_ms IS NOT NULL),
  CHECK(status<>'failed' OR error_code IS NOT NULL),
  CHECK(error_code IS NULL OR status='failed'),
  FOREIGN KEY(rule_id,book_id) REFERENCES recurring_rules(id,book_id),
  FOREIGN KEY(transaction_id,book_id) REFERENCES transactions(id,book_id)
);
CREATE INDEX recurring_occurrence_rule ON recurring_occurrences(rule_id,status,scheduled_local_date);
CREATE INDEX recurring_occurrence_book ON recurring_occurrences(book_id,status,scheduled_local_date);

CREATE TRIGGER recurring_rule_insert_guard BEFORE INSERT ON recurring_rules
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM books WHERE id=NEW.book_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_BOOK_MISSING') END;
 SELECT CASE WHEN NEW.category_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM categories WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind=NEW.kind AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_CATEGORY_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.kind='transfer' AND (NEW.account_id IS NULL OR NEW.counter_account_id IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.counter_account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.counter_account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.currency_id=NEW.book_currency_id AND NEW.book_minor<>NEW.paid_minor
 THEN RAISE(ABORT,'RECURRING_RULE_BOOK_MISMATCH') END;
 SELECT CASE WHEN NEW.spending_nature_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_NATURE_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.source_transaction_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM transactions WHERE id=NEW.source_transaction_id AND book_id=NEW.book_id
   AND kind=NEW.kind AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_SOURCE_MISMATCH') END;
 SELECT CASE WHEN NEW.end_kind='until_date' AND NEW.end_local_date<NEW.anchor_local_date
 THEN RAISE(ABORT,'RECURRING_RULE_END_BEFORE_ANCHOR') END;
END;

-- Identity fields never move; template and schedule fields stay editable so
-- "change from here on" rewrites the rule while posted occurrences keep their
-- snapshot transactions. Deleted rules are fully frozen.
CREATE TRIGGER recurring_rule_update_guard BEFORE UPDATE ON recurring_rules
BEGIN
 SELECT CASE WHEN OLD.deleted_at_ms IS NOT NULL
 THEN RAISE(ABORT,'RECURRING_RULE_DELETED') END;
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.book_id<>OLD.book_id OR NEW.kind<>OLD.kind
  OR NEW.created_at_ms<>OLD.created_at_ms
  OR NEW.source_transaction_id IS NOT OLD.source_transaction_id
 THEN RAISE(ABORT,'RECURRING_RULE_IDENTITY_LOCKED') END;
 SELECT CASE WHEN NEW.category_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM categories WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind=NEW.kind AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_CATEGORY_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.kind='transfer' AND (NEW.account_id IS NULL OR NEW.counter_account_id IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.counter_account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.counter_account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.currency_id=NEW.book_currency_id AND NEW.book_minor<>NEW.paid_minor
 THEN RAISE(ABORT,'RECURRING_RULE_BOOK_MISMATCH') END;
 SELECT CASE WHEN NEW.spending_nature_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_RULE_NATURE_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.end_kind='until_date' AND NEW.end_local_date<NEW.anchor_local_date
 THEN RAISE(ABORT,'RECURRING_RULE_END_BEFORE_ANCHOR') END;
END;

CREATE TRIGGER recurring_rule_no_hard_delete BEFORE DELETE ON recurring_rules
 WHEN (1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
  WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'recurring rule must be soft-deleted'); END;

CREATE TRIGGER recurring_rule_tag_insert_guard BEFORE INSERT ON recurring_rule_tags
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM recurring_rules r
  WHERE r.id=NEW.rule_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_TAG_RULE_MISSING') END;
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM tags
  WHERE id=NEW.tag_id AND book_id=NEW.book_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_TAG_UNAVAILABLE') END;
END;

CREATE TRIGGER recurring_rule_tag_immutable BEFORE UPDATE ON recurring_rule_tags
BEGIN SELECT RAISE(ABORT,'RECURRING_TAG_IMMUTABLE'); END;

CREATE TRIGGER recurring_occurrence_insert_guard BEFORE INSERT ON recurring_occurrences
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM recurring_rules r
  WHERE r.id=NEW.rule_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_RULE_MISSING') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.transaction_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM transactions t JOIN recurring_rules r ON r.id=NEW.rule_id
  WHERE t.id=NEW.transaction_id AND t.book_id=NEW.book_id AND t.kind=r.kind
   AND t.deleted_at_ms IS NULL AND t.posting_state='posted')
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_TRANSACTION_MISMATCH') END;
END;

-- The planned date is the occurrence identity; the transaction id is set once
-- when posting and can never move or clear, so retries and double taps stay
-- idempotent. Posted rows freeze their one-time adjustments.
CREATE TRIGGER recurring_occurrence_update_guard BEFORE UPDATE ON recurring_occurrences
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.rule_id<>OLD.rule_id OR NEW.book_id<>OLD.book_id
  OR NEW.scheduled_local_date<>OLD.scheduled_local_date OR NEW.created_at_ms<>OLD.created_at_ms
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_IDENTITY_LOCKED') END;
 SELECT CASE WHEN OLD.transaction_id IS NOT NULL AND NEW.transaction_id IS NOT OLD.transaction_id
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_IDENTITY_LOCKED') END;
 SELECT CASE WHEN OLD.status='posted' AND (NEW.status<>'posted'
  OR NEW.amount_minor IS NOT OLD.amount_minor OR NEW.actual_local_date IS NOT OLD.actual_local_date
  OR NEW.account_id IS NOT OLD.account_id)
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_POSTED_IMMUTABLE') END;
 SELECT CASE WHEN NEW.transaction_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM transactions t JOIN recurring_rules r ON r.id=NEW.rule_id
  WHERE t.id=NEW.transaction_id AND t.book_id=NEW.book_id AND t.kind=r.kind
   AND t.deleted_at_ms IS NULL AND t.posting_state='posted')
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_TRANSACTION_MISMATCH') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(
  SELECT 1 FROM accounts WHERE id=NEW.account_id AND deleted_at_ms IS NULL)
 THEN RAISE(ABORT,'RECURRING_OCCURRENCE_ACCOUNT_UNAVAILABLE') END;
END;

-- Only unprocessed pending rows may be discarded (schedule edits regenerate
-- them); posted, skipped and failed history survives so restore and retry
-- never rebuild the same period.
CREATE TRIGGER recurring_occurrence_delete_guard BEFORE DELETE ON recurring_occurrences
 WHEN OLD.status<>'pending' AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
  WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'processed recurring occurrence must be kept'); END;

-- Manage-page and confirm-sheet reads join everything in one pass.
CREATE VIEW v_recurring_rule_overview AS
 SELECT r.id,r.book_id,r.name,r.kind,r.freq,r.anchor_local_date,r.timezone_id,r.auto_post,
  r.end_kind,r.end_local_date,r.end_count,r.status,r.currency_id,r.paid_minor,r.book_currency_id,
  r.book_minor,r.category_id,r.account_id,r.counter_account_id,r.spending_nature_id,
  r.include_in_budget,r.include_in_assets,r.balance_mode,r.note,r.source_transaction_id,
  r.created_at_ms,r.updated_at_ms,r.revision,r.deleted_at_ms,
  (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status='pending') AS pending_count,
  (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status='posted') AS posted_count,
  (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status='skipped') AS skipped_count,
  (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status='failed') AS failed_count,
  (SELECT MIN(o.scheduled_local_date) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status IN ('pending','failed')) AS earliest_open_date,
  (SELECT MAX(o.scheduled_local_date) FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.status='posted') AS last_posted_date
 FROM recurring_rules r;

CREATE VIEW v_recurring_occurrences AS
 SELECT o.id AS occurrence_id,o.rule_id,o.book_id,o.scheduled_local_date,o.amount_minor,
  o.actual_local_date,o.account_id,o.status,o.transaction_id,o.error_code,o.processed_at_ms,
  o.created_at_ms AS occurrence_created_at_ms,o.updated_at_ms AS occurrence_updated_at_ms,
  o.revision AS occurrence_revision,
  r.name,r.kind,r.freq,r.anchor_local_date,r.timezone_id,r.auto_post,r.end_kind,r.end_local_date,
  r.end_count,r.status AS rule_status,r.category_id,r.currency_id,r.paid_minor,r.book_currency_id,
  r.book_minor,r.account_id AS rule_account_id,r.counter_account_id,r.spending_nature_id,
  r.include_in_budget,r.include_in_assets,r.balance_mode,r.note,r.source_transaction_id,
  r.revision AS rule_revision,r.deleted_at_ms AS rule_deleted_at_ms
 FROM recurring_occurrences o JOIN recurring_rules r ON r.id=o.rule_id AND r.book_id=o.book_id;

-- Cross-row seal invoked by the workspace after recurring writes: the
-- materialized periods must stay inside the rule's end envelope.
CREATE TABLE recurring_check (id INTEGER);
CREATE TRIGGER recurring_verify BEFORE INSERT ON recurring_check BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM recurring_rules r WHERE r.end_kind='count'
  AND (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id)>r.end_count)
 THEN RAISE(ABORT,'RECURRING_COUNT_EXCEEDED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM recurring_rules r WHERE r.end_kind='until_date'
  AND EXISTS(SELECT 1 FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.scheduled_local_date>r.end_local_date))
 THEN RAISE(ABORT,'RECURRING_END_DATE_EXCEEDED') END;
END;

-- Book deletion clears recurring data; rules go first so the occurrence and
-- tag foreign keys resolve before transactions and tags disappear.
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
