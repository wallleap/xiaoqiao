-- 小巧记账首测冻结基线：对外发布前定稿，发布后不得修改本文件中的任何对象。
-- 新结构一律追加到 docs/database/schema-changes.json，由应用在打开或恢复时自动补齐；金额上限为 ArkTS 安全整数，不得转 REAL。
PRAGMA foreign_keys = ON;

CREATE TABLE db_meta (
  key TEXT PRIMARY KEY NOT NULL,
  value TEXT NOT NULL
);

CREATE TABLE schema_changes (
  id TEXT PRIMARY KEY NOT NULL CHECK(length(id) BETWEEN 8 AND 120 AND id GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]*'),
  applied_at_ms INTEGER NOT NULL
);

CREATE TABLE currencies (
  id TEXT PRIMARY KEY NOT NULL,
  code TEXT NOT NULL CHECK(length(code)=3 AND code NOT GLOB '*[^A-Z]*'),
  numeric_code TEXT,
  name TEXT NOT NULL,
  symbol TEXT NOT NULL,
  minor_unit INTEGER NOT NULL CHECK(typeof(minor_unit)='integer' AND minor_unit BETWEEN 0 AND 4),
  valid_from TEXT NOT NULL,
  valid_to TEXT,
  source_version TEXT NOT NULL,
  is_enabled INTEGER NOT NULL DEFAULT 1 CHECK(is_enabled IN (0,1)),
  UNIQUE(code, valid_from)
);

CREATE TABLE fx_quotes (
  id TEXT PRIMARY KEY NOT NULL,
  from_currency_id TEXT NOT NULL REFERENCES currencies(id),
  to_currency_id TEXT NOT NULL REFERENCES currencies(id),
  rate_decimal TEXT NOT NULL CHECK(typeof(rate_decimal)='text' AND length(rate_decimal) BETWEEN 1 AND 64
    AND rate_decimal NOT GLOB '*[^0-9.]*' AND rate_decimal NOT LIKE '%.%.%'
    AND substr(rate_decimal,1,1)<>'.' AND substr(rate_decimal,-1)<>'.' AND rate_decimal GLOB '*[1-9]*'),
  provider TEXT NOT NULL,
  quoted_at_ms INTEGER NOT NULL,
  fetched_at_ms INTEGER NOT NULL,
  CHECK(from_currency_id<>to_currency_id)
);

CREATE TABLE books (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  base_currency_id TEXT NOT NULL REFERENCES currencies(id),
  timezone TEXT NOT NULL,
  icon_key TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  cover_palette TEXT NOT NULL DEFAULT 'butter'
 CHECK(cover_palette IN ('butter','apricot','coral','rose','lilac','iris','mist','lagoon','mint','sage','oat','graphite')),
  cover_icon TEXT NOT NULL DEFAULT 'lucide_notebook_text1'
 CHECK(length(cover_icon) BETWEEN 9 AND 100 AND cover_icon GLOB 'lucide_*' AND cover_icon NOT GLOB '*[^a-z0-9_]*'),
  month_start_day INTEGER NOT NULL DEFAULT 1 CHECK(typeof(month_start_day)='integer' AND month_start_day BETWEEN 1 AND 31),
  transaction_colors_json TEXT
);

CREATE TABLE accounts (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  kind TEXT NOT NULL CHECK(kind IN ('asset','liability')),
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  brand TEXT,
  icon_key TEXT,
  icon_variant TEXT CHECK(icon_variant IN ('monochrome','color')),
  brand_color TEXT,
  include_in_net_assets INTEGER NOT NULL DEFAULT 1 CHECK(include_in_net_assets IN (0,1)),
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  account_type TEXT NOT NULL DEFAULT 'other_asset',
  issuer_key TEXT NOT NULL DEFAULT '',
  card_tail TEXT NOT NULL DEFAULT '' CHECK(card_tail='' OR (length(card_tail)=4 AND card_tail NOT GLOB '*[^0-9]*')),
  note TEXT NOT NULL DEFAULT '' CHECK(length(note)<=500),
  credit_limit_minor INTEGER NOT NULL DEFAULT 0
    CHECK(typeof(credit_limit_minor)='integer' AND credit_limit_minor>=0 AND credit_limit_minor<=9007199254740991),
  bill_day INTEGER NOT NULL DEFAULT 0
    CHECK(typeof(bill_day)='integer' AND bill_day>=0 AND bill_day<=31),
  due_day INTEGER NOT NULL DEFAULT 0
    CHECK(typeof(due_day)='integer' AND due_day>=0 AND due_day<=31),
  next_due_date_ms INTEGER NOT NULL DEFAULT 0
    CHECK(typeof(next_due_date_ms)='integer' AND next_due_date_ms>=0 AND next_due_date_ms<=9007199254740991),
  next_due_minor INTEGER NOT NULL DEFAULT 0
    CHECK(typeof(next_due_minor)='integer' AND next_due_minor>=0 AND next_due_minor<=9007199254740991),
  UNIQUE(id,currency_id)
);

CREATE TABLE categories (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  kind TEXT NOT NULL CHECK(kind IN ('expense','income')),
  parent_id TEXT,
  name TEXT NOT NULL,
  name_key TEXT NOT NULL,
  icon_key TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(id,book_id,kind),
  FOREIGN KEY(parent_id,book_id,kind) REFERENCES categories(id,book_id,kind),
  CHECK(parent_id IS NULL OR parent_id<>id)
);

CREATE TABLE tags (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  name TEXT NOT NULL,
  name_key TEXT NOT NULL,
  color_token TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  deleted_at_ms INTEGER,
  group_name TEXT NOT NULL DEFAULT '' CHECK(length(group_name)<=20 AND group_name=trim(group_name)),
  UNIQUE(id,book_id)
);

CREATE TABLE merchants (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  normalized_name TEXT NOT NULL,
  default_address TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  deleted_at_ms INTEGER,
  book_id TEXT REFERENCES books(id) ON DELETE CASCADE
);

CREATE TABLE import_profiles (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  source_kind TEXT NOT NULL,
  profile_version INTEGER NOT NULL CHECK(profile_version>0),
  parse_options_json TEXT NOT NULL,
  column_mapping_json TEXT NOT NULL,
  value_mapping_json TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  book_id TEXT REFERENCES books(id) ON DELETE CASCADE
);

CREATE TABLE import_batches (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  file_sha256 TEXT NOT NULL,
  file_name TEXT NOT NULL,
  sheet_name TEXT,
  header_row INTEGER NOT NULL CHECK(header_row>0),
  encoding TEXT,
  delimiter TEXT,
  profile_snapshot_json TEXT NOT NULL,
  balance_mode TEXT NOT NULL DEFAULT 'preserve' CHECK(balance_mode IN ('apply','preserve')),
  status TEXT NOT NULL DEFAULT 'staged' CHECK(status IN ('staged','validated','committing','committed','failed')),
  total_count INTEGER NOT NULL CHECK(total_count>=0),
  selected_count INTEGER NOT NULL DEFAULT 0 CHECK(selected_count>=0),
  skipped_count INTEGER NOT NULL DEFAULT 0 CHECK(skipped_count>=0),
  confirmed_at_ms INTEGER,
  committed_at_ms INTEGER,
  error_code TEXT,
  created_at_ms INTEGER NOT NULL,
  CHECK(selected_count+skipped_count<=total_count),
  CHECK(status NOT IN ('committing','committed') OR confirmed_at_ms IS NOT NULL),
  CHECK(status<>'committed' OR (committed_at_ms IS NOT NULL AND selected_count+skipped_count=total_count)),
  UNIQUE(id,book_id,balance_mode)
);

CREATE TABLE import_rows (
  id TEXT PRIMARY KEY NOT NULL,
  batch_id TEXT NOT NULL REFERENCES import_batches(id),
  sheet_name TEXT NOT NULL DEFAULT '',
  row_number INTEGER NOT NULL CHECK(row_number>0),
  raw_json TEXT NOT NULL,
  normalized_json TEXT,
  validation_status TEXT NOT NULL DEFAULT 'pending' CHECK(validation_status IN ('pending','valid','duplicate','invalid')),
  issue_codes_json TEXT NOT NULL DEFAULT '[]',
  duplicate_candidate_ids_json TEXT NOT NULL DEFAULT '[]',
  selected INTEGER NOT NULL DEFAULT 0 CHECK(selected IN (0,1)),
  UNIQUE(batch_id,sheet_name,row_number),
  UNIQUE(id,batch_id),
  CHECK(selected=0 OR validation_status IN ('valid','duplicate'))
);

CREATE TABLE transaction_tags (
  transaction_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  PRIMARY KEY(transaction_id,tag_id),
  FOREIGN KEY(transaction_id,book_id) REFERENCES transactions(id,book_id),
  FOREIGN KEY(tag_id,book_id) REFERENCES tags(id,book_id)
);

CREATE TABLE balance_adjustments (
  id TEXT PRIMARY KEY NOT NULL,
  account_id TEXT NOT NULL REFERENCES accounts(id),
  kind TEXT NOT NULL CHECK(kind IN ('opening','calibration')),
  before_minor INTEGER NOT NULL CHECK(typeof(before_minor)='integer' AND before_minor BETWEEN -9007199254740991 AND 9007199254740991),
  after_minor INTEGER NOT NULL CHECK(typeof(after_minor)='integer' AND after_minor BETWEEN -9007199254740991 AND 9007199254740991),
  delta_minor INTEGER NOT NULL CHECK(typeof(delta_minor)='integer' AND delta_minor BETWEEN -9007199254740991 AND 9007199254740991),
  reversal_of_id TEXT UNIQUE REFERENCES balance_adjustments(id),
  reason TEXT NOT NULL,
  occurred_at_ms INTEGER NOT NULL,
  created_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  posting_state TEXT NOT NULL DEFAULT 'draft' CHECK(posting_state IN ('draft','posted')),
  CHECK(after_minor-before_minor=delta_minor),
  CHECK(kind<>'opening' OR (before_minor=0 AND reversal_of_id IS NULL)),
  CHECK(kind='opening' OR delta_minor<>0),
  CHECK(reversal_of_id IS NULL OR reversal_of_id<>id)
);

CREATE TABLE account_movements (
  id TEXT PRIMARY KEY NOT NULL,
  account_id TEXT NOT NULL,
  currency_id TEXT NOT NULL,
  transaction_id TEXT REFERENCES transactions(id),
  adjustment_id TEXT REFERENCES balance_adjustments(id),
  leg TEXT NOT NULL CHECK(leg IN ('expense','income','transfer_out','transfer_in','adjustment')),
  delta_minor INTEGER NOT NULL CHECK(typeof(delta_minor)='integer' AND delta_minor BETWEEN -9007199254740991 AND 9007199254740991),
  occurred_at_ms INTEGER NOT NULL,
  FOREIGN KEY(account_id,currency_id) REFERENCES accounts(id,currency_id),
  UNIQUE(transaction_id,leg),
  UNIQUE(adjustment_id),
  UNIQUE(id,transaction_id),
  CHECK((transaction_id IS NOT NULL AND adjustment_id IS NULL AND leg<>'adjustment' AND delta_minor<>0)
     OR (transaction_id IS NULL AND adjustment_id IS NOT NULL AND leg='adjustment')),
  CHECK(leg NOT IN ('expense','transfer_out') OR delta_minor<0),
  CHECK(leg NOT IN ('income','transfer_in') OR delta_minor>0)
);

CREATE TABLE fx_snapshots (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  account_movement_id TEXT,
  role TEXT NOT NULL CHECK(role IN ('book','settlement')),
  from_currency_id TEXT NOT NULL REFERENCES currencies(id),
  to_currency_id TEXT NOT NULL REFERENCES currencies(id),
  from_minor INTEGER NOT NULL CHECK(typeof(from_minor)='integer' AND from_minor BETWEEN 1 AND 9007199254740991),
  to_minor INTEGER NOT NULL CHECK(typeof(to_minor)='integer' AND to_minor BETWEEN 0 AND 9007199254740991),
  rate_decimal TEXT NOT NULL CHECK(typeof(rate_decimal)='text' AND length(rate_decimal) BETWEEN 1 AND 64
    AND rate_decimal NOT GLOB '*[^0-9.]*' AND rate_decimal NOT LIKE '%.%.%'
    AND substr(rate_decimal,1,1)<>'.' AND substr(rate_decimal,-1)<>'.' AND rate_decimal GLOB '*[1-9]*'),
  rate_source TEXT NOT NULL,
  rate_time_ms INTEGER NOT NULL,
  rounding_mode TEXT NOT NULL CHECK(rounding_mode IN ('HALF_UP','ACTUAL')),
  calculation_version INTEGER NOT NULL CHECK(calculation_version>0),
  FOREIGN KEY(account_movement_id,transaction_id) REFERENCES account_movements(id,transaction_id),
  CHECK(from_currency_id<>to_currency_id),
  CHECK((role='book' AND account_movement_id IS NULL) OR (role='settlement' AND account_movement_id IS NOT NULL))
);

CREATE TABLE budgets (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  period_start_date TEXT NOT NULL CHECK(date(period_start_date,'+0 days') IS NOT NULL AND date(period_start_date,'+0 days')=period_start_date),
  period_end_date_exclusive TEXT NOT NULL CHECK(date(period_end_date_exclusive,'+0 days') IS NOT NULL AND date(period_end_date_exclusive,'+0 days')=period_end_date_exclusive),
  total_minor INTEGER NOT NULL CHECK(typeof(total_minor)='integer' AND total_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  deleted_at_ms INTEGER,
  UNIQUE(id,book_id),
  CHECK(period_start_date<period_end_date_exclusive)
);

CREATE TABLE budget_lines (
  id TEXT PRIMARY KEY NOT NULL,
  budget_id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  category_id TEXT NOT NULL,
  category_kind TEXT NOT NULL DEFAULT 'expense' CHECK(category_kind='expense'),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL CHECK(typeof(created_at_ms)='integer'),
  updated_at_ms INTEGER NOT NULL CHECK(typeof(updated_at_ms)='integer'),
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  FOREIGN KEY(budget_id,book_id) REFERENCES budgets(id,book_id),
  FOREIGN KEY(category_id,book_id,category_kind) REFERENCES categories(id,book_id,kind),
  UNIQUE(budget_id,category_id)
);

CREATE TABLE attachments (
  id TEXT PRIMARY KEY NOT NULL,
  content_sha256 TEXT NOT NULL UNIQUE CHECK(length(content_sha256)=64 AND content_sha256 NOT GLOB '*[^0-9a-f]*'),
  relative_path TEXT NOT NULL UNIQUE CHECK(relative_path NOT LIKE '/%' AND instr(relative_path,'..')=0 AND instr(relative_path,char(92))=0),
  mime_type TEXT NOT NULL,
  byte_size INTEGER NOT NULL CHECK(typeof(byte_size)='integer' AND byte_size>0),
  original_name TEXT CHECK(original_name IS NULL OR (length(original_name) BETWEEN 1 AND 255 AND instr(original_name,'/')=0 AND instr(original_name,char(92))=0)),
  width INTEGER CHECK(width>0),
  height INTEGER CHECK(height>0),
  state TEXT NOT NULL CHECK(state IN ('staged','ready','missing')),
  created_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER
);

CREATE TABLE transaction_attachments (
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  attachment_id TEXT NOT NULL REFERENCES attachments(id),
  sort_order INTEGER NOT NULL CHECK(sort_order>=0),
  caption TEXT,
  PRIMARY KEY(transaction_id,attachment_id),
  UNIQUE(transaction_id,sort_order)
);

CREATE TABLE transfer_details (
 transaction_id TEXT PRIMARY KEY NOT NULL REFERENCES transactions(id),
 purpose TEXT NOT NULL DEFAULT 'transfer' CHECK(purpose IN ('transfer','credit_repayment','loan_repayment','topup','withdrawal')),
 currency_id TEXT NOT NULL DEFAULT 'CNY' CHECK(currency_id='CNY'),
 from_account_id TEXT NOT NULL,
 to_account_id TEXT NOT NULL,
 out_minor INTEGER NOT NULL CHECK(typeof(out_minor)='integer' AND out_minor BETWEEN 0 AND 9007199254740991),
 in_minor INTEGER NOT NULL CHECK(typeof(in_minor)='integer' AND in_minor BETWEEN 1 AND 9007199254740991),
 fee_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(fee_minor)='integer' AND fee_minor BETWEEN 0 AND 9007199254740991),
 coupon_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(coupon_minor)='integer' AND coupon_minor BETWEEN 0 AND 9007199254740991),
 fee_in_expense INTEGER NOT NULL DEFAULT 1 CHECK(fee_in_expense=1),
 fee_in_budget INTEGER NOT NULL DEFAULT 1 CHECK(fee_in_budget IN (0,1)),
 FOREIGN KEY(from_account_id,currency_id) REFERENCES accounts(id,currency_id),
 FOREIGN KEY(to_account_id,currency_id) REFERENCES accounts(id,currency_id),
 CHECK(from_account_id<>to_account_id),
 CHECK(coupon_minor<=in_minor AND out_minor=in_minor+fee_minor-coupon_minor),
 CHECK(coupon_minor=0 OR purpose IN ('credit_repayment','loan_repayment')),
 CHECK(fee_in_budget<=fee_in_expense)
);

CREATE TABLE spending_natures (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  name_key TEXT NOT NULL,
  color_token TEXT NOT NULL CHECK(color_token IN ('survival','experience','growth','emergency','calm','creative','social','neutral')),
  built_in INTEGER NOT NULL DEFAULT 0 CHECK(built_in IN (0,1)),
  sort_order INTEGER NOT NULL DEFAULT 0,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  custom_color TEXT CHECK(custom_color IS NULL OR (length(custom_color)=7 AND substr(custom_color,1,1)='#' AND substr(custom_color,2) NOT GLOB '*[^0-9A-F]*')),
  book_id TEXT REFERENCES books(id) ON DELETE CASCADE
);

CREATE TABLE budget_nature_lines (
  id TEXT PRIMARY KEY NOT NULL,
  budget_id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  spending_nature_id TEXT NOT NULL REFERENCES spending_natures(id),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 0 AND 9007199254740991),
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  FOREIGN KEY(budget_id,book_id) REFERENCES budgets(id,book_id),
  UNIQUE(budget_id,spending_nature_id)
);

CREATE TABLE expense_recoveries (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  book_id TEXT NOT NULL REFERENCES books(id),
  kind TEXT NOT NULL CHECK(kind IN ('refund','reimbursement')),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
  account_id TEXT REFERENCES accounts(id),
  balance_mode TEXT NOT NULL DEFAULT 'apply' CHECK(balance_mode IN ('apply','preserve')),
  occurred_at_ms INTEGER NOT NULL CHECK(typeof(occurred_at_ms)='integer'),
  local_date TEXT NOT NULL CHECK(length(local_date)=10 AND date(local_date,'+0 days') IS NOT NULL AND date(local_date,'+0 days')=local_date),
  offset_minutes INTEGER NOT NULL CHECK(offset_minutes BETWEEN -840 AND 840),
  note TEXT NOT NULL DEFAULT '',
  import_batch_id TEXT REFERENCES import_batches(id),
  source_record_id TEXT,
  import_row_id TEXT UNIQUE,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
  deleted_at_ms INTEGER,
  book_minor INTEGER CHECK(book_minor>=0),
  account_minor INTEGER CHECK(account_minor>0),
  account_currency_id TEXT REFERENCES currencies(id),
  fx_snapshot TEXT NOT NULL DEFAULT '',
  FOREIGN KEY(import_row_id,import_batch_id) REFERENCES import_rows(id,batch_id),
  CHECK((import_row_id IS NULL)=(import_batch_id IS NULL)),
  CHECK(balance_mode='apply' OR import_row_id IS NOT NULL)
);

CREATE TABLE prepaid_projects (
 id TEXT PRIMARY KEY NOT NULL,
 book_id TEXT NOT NULL REFERENCES books(id),
 name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 40),
 merchant TEXT NOT NULL DEFAULT '',
 currency_id TEXT NOT NULL REFERENCES currencies(id),
 expiry_date TEXT NOT NULL DEFAULT '' CHECK(expiry_date='' OR (length(expiry_date)=10 AND date(expiry_date)=expiry_date)),
 note TEXT NOT NULL DEFAULT '',
 include_in_net_assets INTEGER NOT NULL DEFAULT 1 CHECK(include_in_net_assets IN (0,1)),
 revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
 created_at_ms INTEGER NOT NULL,
 updated_at_ms INTEGER NOT NULL
);

CREATE TABLE prepaid_events (
 id TEXT PRIMARY KEY NOT NULL,
 project_id TEXT NOT NULL REFERENCES prepaid_projects(id),
 sequence_no INTEGER NOT NULL CHECK(sequence_no>0),
 kind TEXT NOT NULL CHECK(kind IN ('fund','consume','refund')),
 amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
 book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
 account_id TEXT,
 account_currency_id TEXT NOT NULL REFERENCES currencies(id),
 cash_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(cash_minor)='integer' AND cash_minor BETWEEN 0 AND 9007199254740991),
 cash_book_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(cash_book_minor)='integer' AND cash_book_minor BETWEEN 0 AND 9007199254740991),
 quote_json TEXT NOT NULL DEFAULT '{}',
 transaction_id TEXT UNIQUE REFERENCES transactions(id),
 local_date TEXT NOT NULL CHECK(length(local_date)=10 AND date(local_date)=local_date),
 occurred_at_ms INTEGER NOT NULL,
 offset_minutes INTEGER NOT NULL CHECK(offset_minutes BETWEEN -840 AND 840),
 note TEXT NOT NULL DEFAULT '',
 posting_state TEXT NOT NULL DEFAULT 'draft' CHECK(posting_state IN ('draft','posted')),
 created_at_ms INTEGER NOT NULL,
 deleted_at_ms INTEGER,
 FOREIGN KEY(account_id,account_currency_id) REFERENCES accounts(id,currency_id),
 UNIQUE(project_id,sequence_no),
 CHECK((kind='consume' AND account_id IS NULL AND cash_minor=0 AND cash_book_minor=0) OR (kind<>'consume' AND account_id IS NOT NULL AND cash_minor>0)),
 CHECK(kind<>'fund' OR (transaction_id IS NULL AND book_minor=cash_book_minor))
);

CREATE TABLE prepaid_allocations (
 event_id TEXT NOT NULL REFERENCES prepaid_events(id),
 fund_id TEXT NOT NULL REFERENCES prepaid_events(id),
 amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 9007199254740991),
 book_minor INTEGER NOT NULL CHECK(typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991),
 PRIMARY KEY(event_id,fund_id)
);

CREATE TABLE prepaid_event_attachments (
 event_id TEXT NOT NULL REFERENCES prepaid_events(id),
 attachment_id TEXT NOT NULL REFERENCES attachments(id),
 sort_order INTEGER NOT NULL DEFAULT 0,
 PRIMARY KEY(event_id,attachment_id)
);

CREATE TABLE book_deletion_context (
 id INTEGER PRIMARY KEY CHECK(id=1),
  book_id TEXT NOT NULL,
  revision INTEGER NOT NULL,
 backup_uri TEXT NOT NULL CHECK(length(backup_uri)>0),
  occurred_at_ms INTEGER NOT NULL
);

CREATE TABLE book_deletion_balances (
 account_id TEXT PRIMARY KEY REFERENCES accounts(id),
  currency_id TEXT NOT NULL REFERENCES currencies(id),
 expected_minor INTEGER NOT NULL CHECK(typeof(expected_minor)='integer' AND abs(expected_minor)<=9007199254740991),
 carry_minor INTEGER NOT NULL CHECK(typeof(carry_minor)='integer' AND abs(carry_minor)<=9007199254740991),
 adjustment_id TEXT NOT NULL UNIQUE,
 CHECK(abs(expected_minor-carry_minor)<=9007199254740991)
);

CREATE TABLE book_deletion_resources (relative_path TEXT PRIMARY KEY
);

CREATE TABLE book_deletion_merchants (id TEXT PRIMARY KEY
);

CREATE TABLE book_deletion_files (relative_path TEXT PRIMARY KEY CHECK(length(relative_path) BETWEEN 8 AND 200 AND (relative_path GLOB 'images/*' OR relative_path GLOB 'icons/*') AND relative_path NOT LIKE '%..%')
);

CREATE TABLE category_references(id TEXT PRIMARY KEY NOT NULL,book_id TEXT NOT NULL REFERENCES books(id),kind TEXT NOT NULL CHECK(kind IN ('expense','income')),UNIQUE(id,book_id,kind)
);

CREATE TABLE category_history(id TEXT PRIMARY KEY NOT NULL,book_id TEXT NOT NULL REFERENCES books(id),kind TEXT NOT NULL,name TEXT NOT NULL,icon_key TEXT NOT NULL,path TEXT NOT NULL,root_id TEXT NOT NULL,root_name TEXT NOT NULL,root_icon TEXT NOT NULL,deleted_at_ms INTEGER NOT NULL,FOREIGN KEY(id,book_id,kind) REFERENCES category_references(id,book_id,kind)
);

CREATE TABLE category_history_nodes(snapshot_id TEXT NOT NULL REFERENCES category_history(id),node_id TEXT NOT NULL,parent_id TEXT,name TEXT NOT NULL,icon_key TEXT NOT NULL,depth INTEGER NOT NULL,PRIMARY KEY(snapshot_id,node_id)
);

CREATE TABLE category_delete_tx_proof(id TEXT PRIMARY KEY,paid_minor INTEGER,book_minor INTEGER,revision INTEGER
);

CREATE TABLE category_delete_balance_proof(account_id TEXT PRIMARY KEY,balance_minor INTEGER
);

CREATE TABLE transactions (
  id TEXT PRIMARY KEY NOT NULL,
  book_id TEXT NOT NULL REFERENCES books(id),
  kind TEXT NOT NULL CHECK(kind IN ('expense','income','transfer')),
  group_id TEXT,
  category_id TEXT,
  currency_id TEXT NOT NULL REFERENCES currencies(id),
  gross_minor INTEGER NOT NULL CHECK(typeof(gross_minor)='integer' AND gross_minor BETWEEN 1 AND 9007199254740991),
  discount_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(discount_minor)='integer' AND discount_minor BETWEEN 0 AND 9007199254740991),
  paid_minor INTEGER NOT NULL CHECK(typeof(paid_minor)='integer' AND paid_minor BETWEEN 1 AND 9007199254740991),
  book_currency_id TEXT NOT NULL REFERENCES currencies(id),
  book_minor INTEGER CHECK(book_minor IS NULL OR (typeof(book_minor)='integer' AND book_minor BETWEEN 0 AND 9007199254740991)),
  include_in_budget INTEGER NOT NULL DEFAULT 0 CHECK(include_in_budget IN (0,1)),
  include_in_assets INTEGER NOT NULL DEFAULT 1 CHECK(include_in_assets IN (0,1)),
  balance_mode TEXT NOT NULL DEFAULT 'apply' CHECK(balance_mode IN ('apply','preserve')),
  reimbursement_status TEXT NOT NULL DEFAULT 'none' CHECK(reimbursement_status IN ('none','pending')),
  merchant_id TEXT REFERENCES merchants(id),
  merchant_name_snapshot TEXT,
  address_text TEXT,
  latitude_e6 INTEGER CHECK(latitude_e6 IS NULL OR (typeof(latitude_e6)='integer' AND latitude_e6 BETWEEN -90000000 AND 90000000)),
  longitude_e6 INTEGER CHECK(longitude_e6 IS NULL OR (typeof(longitude_e6)='integer' AND longitude_e6 BETWEEN -180000000 AND 180000000)),
  note TEXT NOT NULL DEFAULT '',
  import_batch_id TEXT,
  import_row_id TEXT UNIQUE,
  source_provider TEXT,
  source_namespace TEXT,
  source_record_id TEXT,
  source_fingerprint TEXT,
  duplicate_override INTEGER NOT NULL DEFAULT 0 CHECK(duplicate_override IN (0,1)),
  occurred_at_ms INTEGER NOT NULL CHECK(typeof(occurred_at_ms)='integer'),
  occurred_local_date TEXT NOT NULL CHECK(length(occurred_local_date)=10
    AND date(occurred_local_date,'+0 days') IS NOT NULL
    AND date(occurred_local_date,'+0 days')=occurred_local_date),
  occurred_timezone TEXT NOT NULL,
  occurred_offset_minutes INTEGER NOT NULL CHECK(occurred_offset_minutes BETWEEN -840 AND 840),
  posting_state TEXT NOT NULL DEFAULT 'draft' CHECK(posting_state IN ('draft','posted')),
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK(typeof(revision)='integer' AND revision>0),
  deleted_at_ms INTEGER,
  spending_nature_id TEXT REFERENCES spending_natures(id),
  expected_reimbursement_minor INTEGER
    CHECK(expected_reimbursement_minor IS NULL OR (typeof(expected_reimbursement_minor)='integer'
    AND expected_reimbursement_minor BETWEEN 1 AND gross_minor
    AND kind='expense')),
  voucher_type TEXT NOT NULL DEFAULT 'unspecified'
    CHECK(voucher_type IN ('unspecified','receipt','invoice','other')),
  voucher_number TEXT NOT NULL DEFAULT '',
  UNIQUE(id,book_id),
  FOREIGN KEY(category_id,book_id,kind) REFERENCES category_references(id,book_id,kind),
  FOREIGN KEY(import_row_id,import_batch_id) REFERENCES import_rows(id,batch_id),
  FOREIGN KEY(import_batch_id,book_id,balance_mode) REFERENCES import_batches(id,book_id,balance_mode),
  CHECK((latitude_e6 IS NULL)=(longitude_e6 IS NULL)),
  CHECK(kind='transfer' OR book_minor IS NOT NULL),
  CHECK(gross_minor-discount_minor=paid_minor),
  CHECK(kind='expense' OR (discount_minor=0 AND include_in_budget=0 AND reimbursement_status='none')),
  CHECK((kind='transfer' AND category_id IS NULL) OR (kind<>'transfer' AND category_id IS NOT NULL)),
  CHECK((import_batch_id IS NULL)=(import_row_id IS NULL)),
  CHECK(balance_mode='apply' OR import_row_id IS NOT NULL),
  CHECK(source_record_id IS NULL OR typeof(source_record_id)='text')
);

CREATE TABLE prepaid_cleanup_context(id INTEGER PRIMARY KEY CHECK(id=1),project_id TEXT NOT NULL,book_id TEXT NOT NULL,revision INTEGER NOT NULL
);

CREATE TABLE prepaid_cleanup_transactions(id TEXT PRIMARY KEY
);

CREATE TABLE prepaid_cleanup_balances(account_id TEXT PRIMARY KEY,balance_minor INTEGER NOT NULL
);

CREATE TABLE prepaid_cleanup_resources(relative_path TEXT PRIMARY KEY
);

CREATE TABLE fx_transfer_details (
 transaction_id TEXT PRIMARY KEY NOT NULL REFERENCES transactions(id),
 purpose TEXT NOT NULL DEFAULT 'transfer' CHECK(purpose IN ('transfer','credit_repayment','loan_repayment','topup','withdrawal','borrow','lend','external_receipt')),
 currency_id TEXT NOT NULL REFERENCES currencies(id),
 from_account_id TEXT,
 to_account_id TEXT,
 to_currency_id TEXT NOT NULL REFERENCES currencies(id),
 principal_minor INTEGER NOT NULL CHECK(principal_minor>0),
 book_fee_minor INTEGER NOT NULL CHECK(book_fee_minor>=0),
 out_minor INTEGER NOT NULL CHECK(typeof(out_minor)='integer' AND out_minor BETWEEN 0 AND 9007199254740991),
 in_minor INTEGER NOT NULL CHECK(typeof(in_minor)='integer' AND in_minor BETWEEN 1 AND 9007199254740991),
 fee_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(fee_minor)='integer' AND fee_minor BETWEEN 0 AND 9007199254740991),
 coupon_minor INTEGER NOT NULL DEFAULT 0 CHECK(typeof(coupon_minor)='integer' AND coupon_minor BETWEEN 0 AND 9007199254740991),
 fee_in_expense INTEGER NOT NULL DEFAULT 1 CHECK(fee_in_expense=1),
 fee_in_budget INTEGER NOT NULL DEFAULT 1 CHECK(fee_in_budget IN (0,1)),
 FOREIGN KEY(from_account_id,currency_id) REFERENCES accounts(id,currency_id),
 FOREIGN KEY(to_account_id,to_currency_id) REFERENCES accounts(id,currency_id),
 CHECK(
  (from_account_id IS NOT NULL AND to_account_id IS NOT NULL AND from_account_id<>to_account_id)
  OR (from_account_id IS NULL AND to_account_id IS NOT NULL
    AND purpose IN ('credit_repayment','loan_repayment','topup','withdrawal','borrow','external_receipt'))
  OR (from_account_id IS NOT NULL AND to_account_id IS NULL AND out_minor>0
    AND purpose IN ('credit_repayment','loan_repayment','topup','withdrawal','lend'))
 ),
 CHECK(to_account_id IS NOT NULL OR
   (currency_id=to_currency_id AND principal_minor=in_minor)),
 CHECK(coupon_minor<=principal_minor AND out_minor=principal_minor+fee_minor-coupon_minor),
 CHECK(coupon_minor=0 OR purpose IN ('credit_repayment','loan_repayment')),
 CHECK(fee_in_budget<=fee_in_expense)
);

CREATE TABLE imported_balance_snapshots (
 id TEXT PRIMARY KEY NOT NULL,
 account_id TEXT NOT NULL,
 currency_id TEXT NOT NULL,
 after_minor INTEGER NOT NULL CHECK(typeof(after_minor)='integer' AND after_minor BETWEEN -9007199254740991 AND 9007199254740991),
 raw_amount TEXT NOT NULL,
 note TEXT NOT NULL DEFAULT '',
 occurred_at_ms INTEGER NOT NULL,
 occurred_local_date TEXT NOT NULL,
 occurred_offset_minutes INTEGER NOT NULL,
  import_row_id TEXT REFERENCES import_rows(id) ON DELETE SET NULL,
 FOREIGN KEY(account_id,currency_id) REFERENCES accounts(id,currency_id)
);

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

CREATE TABLE expense_line_check (id INTEGER
);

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

CREATE TABLE expense_share_check (id INTEGER
);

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
  merchant_id TEXT REFERENCES merchants(id),
  merchant_name_snapshot TEXT CHECK(merchant_name_snapshot IS NULL OR length(merchant_name_snapshot) BETWEEN 1 AND 100),
  address_text TEXT CHECK(address_text IS NULL OR length(address_text) BETWEEN 1 AND 200),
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

CREATE TABLE recurring_check (id INTEGER
);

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

CREATE TABLE installment_check (id INTEGER
);

CREATE TABLE recurring_rule_deletion_context (
  book_id TEXT NOT NULL,
  rule_id TEXT NOT NULL,
  PRIMARY KEY (book_id, rule_id)
);

CREATE TABLE recurring_amount_segments (
  rule_id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  effective_local_date TEXT NOT NULL CHECK(length(effective_local_date)=10
    AND date(effective_local_date,'+0 days') IS NOT NULL
    AND date(effective_local_date,'+0 days')=effective_local_date),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer'
    AND amount_minor BETWEEN 1 AND 9007199254740991),
  PRIMARY KEY(rule_id,effective_local_date),
  FOREIGN KEY(rule_id,book_id) REFERENCES recurring_rules(id,book_id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX category_sibling_name ON categories(book_id,kind,COALESCE(parent_id,''),name_key)
  WHERE deleted_at_ms IS NULL;

CREATE UNIQUE INDEX tag_name ON tags(book_id,name_key) WHERE deleted_at_ms IS NULL;

CREATE UNIQUE INDEX one_opening_per_account ON balance_adjustments(account_id) WHERE kind='opening';

CREATE UNIQUE INDEX one_book_conversion ON fx_snapshots(transaction_id) WHERE role='book';

CREATE UNIQUE INDEX one_settlement_conversion ON fx_snapshots(account_movement_id) WHERE role='settlement';

CREATE UNIQUE INDEX budget_period ON budgets(book_id,period_start_date,period_end_date_exclusive) WHERE deleted_at_ms IS NULL;

CREATE INDEX category_parent ON categories(book_id,kind,parent_id,sort_order);

CREATE INDEX movement_account_date ON account_movements(account_id,occurred_at_ms,id);

CREATE INDEX import_row_status ON import_rows(batch_id,validation_status,selected);

CREATE INDEX fx_quote_pair_date ON fx_quotes(from_currency_id,to_currency_id,quoted_at_ms DESC);

CREATE INDEX budget_nature_line_nature
ON budget_nature_lines(spending_nature_id,budget_id);

CREATE INDEX recovery_parent ON expense_recoveries(transaction_id,deleted_at_ms);

CREATE INDEX recovery_period ON expense_recoveries(book_id,local_date,deleted_at_ms);

CREATE INDEX prepaid_book ON prepaid_projects(book_id,created_at_ms,id);

CREATE INDEX prepaid_event_project ON prepaid_events(project_id,sequence_no);

CREATE INDEX transaction_book_date ON transactions(book_id,occurred_local_date,id) WHERE posting_state='posted' AND deleted_at_ms IS NULL;

CREATE INDEX transaction_category_date ON transactions(category_id,occurred_local_date);

CREATE INDEX transaction_external_source ON transactions(source_provider,source_namespace,source_record_id);

CREATE INDEX transaction_spending_nature
ON transactions(spending_nature_id,occurred_local_date);

CREATE INDEX imported_balance_snapshots_account_time ON imported_balance_snapshots(account_id,occurred_at_ms DESC,id DESC);

CREATE UNIQUE INDEX imported_balance_snapshots_import_row ON imported_balance_snapshots(import_row_id);

CREATE UNIQUE INDEX spending_nature_name ON spending_natures(book_id,name_key) WHERE deleted_at_ms IS NULL;

CREATE INDEX merchant_book_name ON merchants(book_id,normalized_name) WHERE deleted_at_ms IS NULL;

CREATE INDEX import_profile_book_order ON import_profiles(book_id,updated_at_ms DESC,id);

CREATE INDEX spending_nature_book ON spending_natures(book_id);

CREATE INDEX merchant_book ON merchants(book_id);

CREATE UNIQUE INDEX account_reconciliation_source ON account_reconciliations(
  source_kind,COALESCE(transaction_id,''),COALESCE(recovery_id,''),COALESCE(prepaid_event_id,''),side);

CREATE INDEX account_reconciliation_account ON account_reconciliations(account_id,status);

CREATE INDEX account_reconciliation_transaction ON account_reconciliations(transaction_id);

CREATE INDEX expense_line_transaction ON expense_category_lines(transaction_id);

CREATE UNIQUE INDEX expense_recovery_book ON expense_recoveries(id,book_id);

CREATE INDEX expense_allocation_line ON expense_recovery_allocations(line_id);

CREATE INDEX expense_share_member_transaction ON expense_share_members(transaction_id);

CREATE UNIQUE INDEX expense_share_self ON expense_share_members(transaction_id) WHERE is_self=1;

CREATE INDEX expense_share_allocation_line ON expense_share_allocations(line_id);

CREATE UNIQUE INDEX expense_share_allocation_single ON expense_share_allocations(member_id) WHERE line_id IS NULL;

CREATE INDEX expense_share_settlement_member ON expense_share_settlements(member_id,deleted_at_ms);

CREATE INDEX expense_share_settlement_period ON expense_share_settlements(book_id,local_date,deleted_at_ms);

CREATE INDEX expense_share_refund_member ON expense_share_refund_allocations(member_id);

CREATE INDEX recurring_rule_book ON recurring_rules(book_id,status,deleted_at_ms);

CREATE INDEX recurring_occurrence_rule ON recurring_occurrences(rule_id,status,scheduled_local_date);

CREATE INDEX recurring_occurrence_book ON recurring_occurrences(book_id,status,scheduled_local_date);

CREATE INDEX installment_plan_book ON installment_plans(book_id,status,deleted_at_ms);

CREATE INDEX installment_plan_source ON installment_plans(source_transaction_id);

CREATE UNIQUE INDEX one_active_installment_plan ON installment_plans(source_transaction_id)
  WHERE deleted_at_ms IS NULL AND status='active';

CREATE INDEX installment_period_plan ON installment_periods(plan_id,period_index);

CREATE INDEX installment_allocation_plan ON installment_payment_allocations(plan_id,period_id);

CREATE INDEX installment_allocation_repayment ON installment_payment_allocations(repayment_transaction_id);

CREATE INDEX recurring_amount_segments_book ON recurring_amount_segments(book_id,rule_id,effective_local_date);

CREATE VIEW category_closure AS
WITH RECURSIVE c(ancestor_id,descendant_id,depth) AS (
 SELECT id,id,0 FROM categories
 UNION ALL
 SELECT c.ancestor_id,n.id,c.depth+1 FROM c JOIN categories n ON n.parent_id=c.descendant_id
) SELECT * FROM c UNION SELECT node_id,snapshot_id,depth FROM category_history_nodes;

CREATE VIEW v_posted_transactions AS
 SELECT t.id,t.book_id,t.kind,t.group_id,t.category_id,t.currency_id,t.gross_minor,t.discount_minor,t.paid_minor,t.book_currency_id,t.book_minor,t.include_in_budget,t.include_in_assets,t.balance_mode,t.reimbursement_status,t.merchant_id,t.merchant_name_snapshot,t.address_text,t.latitude_e6,t.longitude_e6,t.note,t.import_batch_id,t.import_row_id,t.source_provider,t.source_namespace,t.source_record_id,t.source_fingerprint,t.duplicate_override,t.occurred_at_ms,t.occurred_local_date,t.occurred_timezone,t.occurred_offset_minutes,t.posting_state,t.created_at_ms,t.updated_at_ms,t.revision,t.deleted_at_ms,t.spending_nature_id,t.expected_reimbursement_minor,t.voucher_type,t.voucher_number FROM transactions t
 WHERE t.posting_state='posted' AND t.deleted_at_ms IS NULL
 AND (t.import_batch_id IS NULL OR EXISTS(SELECT 1 FROM import_batches b WHERE b.id=t.import_batch_id AND b.status='committed'));

CREATE VIEW v_expense_recoveries AS SELECT r.id,r.transaction_id,r.book_id,r.kind,r.amount_minor,r.account_id,r.balance_mode,r.occurred_at_ms,r.local_date,r.offset_minutes,r.note,r.import_batch_id,r.source_record_id,r.import_row_id,r.created_at_ms,r.updated_at_ms,r.revision,r.deleted_at_ms,COALESCE(r.book_minor,r.amount_minor) AS book_minor,COALESCE(r.account_minor,r.amount_minor) AS account_minor,COALESCE(r.account_currency_id,t.currency_id) AS account_currency_id,r.fx_snapshot,t.currency_id,t.book_currency_id,t.category_id,t.spending_nature_id,t.include_in_budget,t.merchant_name_snapshot,t.address_text,t.latitude_e6,t.longitude_e6 FROM expense_recoveries r JOIN v_posted_transactions t ON t.id=r.transaction_id WHERE r.deleted_at_ms IS NULL AND (r.import_batch_id IS NULL OR EXISTS(SELECT 1 FROM import_batches b WHERE b.id=r.import_batch_id AND b.status='committed'));

CREATE VIEW v_prepaid_events AS SELECT e.id,e.project_id,e.sequence_no,e.kind,e.amount_minor,e.book_minor,e.account_id,e.account_currency_id,e.cash_minor,e.cash_book_minor,e.quote_json,e.transaction_id,e.local_date,e.occurred_at_ms,e.offset_minutes,e.note,e.posting_state,e.created_at_ms,e.deleted_at_ms FROM prepaid_events e WHERE posting_state='posted' AND deleted_at_ms IS NULL;

CREATE VIEW v_effective_movements AS
 SELECT m.id,m.account_id,m.currency_id,m.transaction_id,m.adjustment_id,m.leg,m.delta_minor,m.occurred_at_ms FROM account_movements m JOIN v_posted_transactions t ON t.id=m.transaction_id WHERE t.include_in_assets=1 AND t.balance_mode='apply'
 UNION ALL SELECT m.id,m.account_id,m.currency_id,m.transaction_id,m.adjustment_id,m.leg,m.delta_minor,m.occurred_at_ms FROM account_movements m JOIN balance_adjustments a ON a.id=m.adjustment_id WHERE a.posting_state='posted'
 UNION ALL SELECT r.id,r.account_id,r.account_currency_id,r.transaction_id,NULL,'income',r.account_minor,r.occurred_at_ms FROM v_expense_recoveries r WHERE r.account_id IS NOT NULL AND r.balance_mode='apply'
 UNION ALL SELECT e.id,e.account_id,e.account_currency_id,NULL,NULL,CASE WHEN e.kind='fund' THEN 'expense' ELSE 'income' END,CASE WHEN e.kind='fund' THEN -e.cash_minor ELSE e.cash_minor END,e.occurred_at_ms FROM v_prepaid_events e WHERE e.kind IN ('fund','refund')
 UNION ALL SELECT s.id,s.account_id,s.currency_id,s.transaction_id,NULL,
  CASE WHEN s.direction='received' THEN 'share_received' ELSE 'share_returned' END,
  CASE WHEN s.direction='received' THEN s.amount_minor ELSE -s.amount_minor END,s.occurred_at_ms
 FROM expense_share_settlements s WHERE s.deleted_at_ms IS NULL;

CREATE VIEW v_account_balances AS
 SELECT a.id AS account_id,a.currency_id,COALESCE(SUM(m.delta_minor),0) AS balance_minor
 FROM accounts a LEFT JOIN v_effective_movements m ON m.account_id=a.id
 WHERE a.deleted_at_ms IS NULL GROUP BY a.id,a.currency_id;

CREATE VIEW v_net_assets_by_currency AS
 SELECT b.currency_id,SUM(b.balance_minor) AS net_minor
 FROM v_account_balances b JOIN accounts a ON a.id=b.account_id
 WHERE a.include_in_net_assets=1 GROUP BY b.currency_id;

CREATE VIEW v_transfer_details AS SELECT d.transaction_id,d.purpose,d.currency_id,d.from_account_id,d.to_account_id,d.out_minor,d.in_minor,d.fee_minor,d.coupon_minor,d.fee_in_expense,d.fee_in_budget,d.currency_id AS to_currency_id,d.in_minor AS principal_minor,d.fee_minor AS book_fee_minor FROM transfer_details d UNION ALL SELECT transaction_id,purpose,currency_id,from_account_id,to_account_id,out_minor,in_minor,fee_minor,coupon_minor,fee_in_expense,fee_in_budget,to_currency_id,principal_minor,book_fee_minor FROM fx_transfer_details;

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

CREATE VIEW v_budget_usage AS
 SELECT b.id AS budget_id,b.total_minor,COALESCE(SUM(f.amount_minor),0) AS used_minor FROM budgets b LEFT JOIN v_budget_expense_flows f ON f.book_id=b.book_id AND f.local_date>=b.period_start_date AND f.local_date<b.period_end_date_exclusive WHERE b.deleted_at_ms IS NULL GROUP BY b.id,b.total_minor;

CREATE VIEW v_budget_line_usage AS
 SELECT l.id AS budget_line_id,l.budget_id,l.amount_minor,COALESCE(SUM(f.amount_minor),0) AS used_minor FROM budget_lines l JOIN budgets b ON b.id=l.budget_id LEFT JOIN category_closure c ON c.ancestor_id=l.category_id LEFT JOIN v_budget_expense_flows f ON f.category_id=c.descendant_id AND f.book_id=b.book_id AND f.local_date>=b.period_start_date AND f.local_date<b.period_end_date_exclusive WHERE b.deleted_at_ms IS NULL GROUP BY l.id,l.budget_id,l.amount_minor;

CREATE VIEW v_book_totals AS
 SELECT book_id,book_currency_id,SUM(expense_minor) AS expense_minor,SUM(income_minor) AS income_minor FROM (
 SELECT t.book_id,t.book_currency_id,CASE WHEN t.kind='expense' THEN t.book_minor WHEN t.kind='transfer' AND d.fee_in_expense=1 THEN d.book_fee_minor ELSE 0 END AS expense_minor,CASE WHEN t.kind='income' THEN t.book_minor ELSE 0 END AS income_minor FROM v_posted_transactions t LEFT JOIN v_transfer_details d ON d.transaction_id=t.id
 UNION ALL SELECT book_id,book_currency_id,-book_minor,0 FROM v_expense_recoveries) GROUP BY book_id,book_currency_id;

CREATE VIEW v_prepaid_balances AS
 SELECT p.id,p.book_id,p.name,p.merchant,p.currency_id,p.expiry_date,p.note,p.include_in_net_assets,p.revision,p.created_at_ms,p.updated_at_ms,
 COALESCE((SELECT SUM(amount_minor) FROM v_prepaid_events WHERE project_id=p.id AND kind='fund'),0) AS funded_minor,
 COALESCE((SELECT SUM(amount_minor) FROM v_prepaid_events WHERE project_id=p.id AND kind='consume'),0) AS consumed_minor,
 COALESCE((SELECT SUM(amount_minor) FROM v_prepaid_events WHERE project_id=p.id AND kind='refund'),0) AS refunded_minor,
 COALESCE((SELECT SUM(CASE WHEN kind='fund' THEN amount_minor ELSE -amount_minor END) FROM v_prepaid_events WHERE project_id=p.id),0) AS remaining_minor,
 COALESCE((SELECT SUM(CASE WHEN kind='fund' THEN book_minor ELSE -book_minor END) FROM v_prepaid_events WHERE project_id=p.id),0) AS remaining_book_minor
 FROM prepaid_projects p;

CREATE VIEW v_historical_categories AS SELECT id,book_id,kind,parent_id,name,icon_key,deleted_at_ms,NULL AS frozen_path,NULL AS frozen_root_id,NULL AS frozen_root_name,NULL AS frozen_root_icon FROM categories UNION ALL SELECT id,book_id,kind,NULL,name,icon_key,NULL,path,root_id,root_name,root_icon FROM category_history;

CREATE VIEW v_expense_lines AS
 SELECT l.id,l.transaction_id,l.book_id,l.category_id,l.amount_minor,l.book_minor,
  l.sort_order,l.note,l.created_at_ms,l.updated_at_ms,l.revision,
  t.currency_id,t.book_currency_id,t.occurred_at_ms,t.occurred_local_date,
  t.spending_nature_id,t.include_in_budget,t.merchant_name_snapshot
 FROM expense_category_lines l
 JOIN v_posted_transactions t ON t.id=l.transaction_id AND t.book_id=l.book_id
 WHERE t.kind='expense';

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

CREATE VIEW v_recovery_line_flows AS
 SELECT a.id,a.recovery_id,a.line_id,a.book_id,a.amount_minor,a.book_minor,
  r.kind,r.local_date,r.occurred_at_ms,r.balance_mode
 FROM expense_recovery_allocations a
 JOIN v_expense_recoveries r ON r.id=a.recovery_id AND r.book_id=a.book_id;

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

CREATE VIEW v_recurring_rule_overview AS
 SELECT r.id,r.book_id,r.name,r.kind,r.freq,r.anchor_local_date,r.timezone_id,r.auto_post,
  r.end_kind,r.end_local_date,r.end_count,r.status,r.currency_id,r.paid_minor,r.book_currency_id,
  r.book_minor,r.category_id,r.account_id,r.counter_account_id,r.spending_nature_id,
  r.include_in_budget,r.include_in_assets,r.balance_mode,r.note,r.source_transaction_id,
  r.merchant_id,r.merchant_name_snapshot,r.address_text,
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
  r.merchant_id,r.merchant_name_snapshot,r.address_text,
  r.revision AS rule_revision,r.deleted_at_ms AS rule_deleted_at_ms
 FROM recurring_occurrences o JOIN recurring_rules r ON r.id=o.rule_id AND r.book_id=o.book_id;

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

CREATE VIEW v_recurring_amount_occurrences AS
 SELECT o.occurrence_id,o.rule_id,o.book_id,o.scheduled_local_date,o.amount_minor,o.actual_local_date,o.account_id,o.status,o.transaction_id,o.error_code,o.processed_at_ms,o.occurrence_created_at_ms,o.occurrence_updated_at_ms,o.occurrence_revision,o.name,o.kind,o.freq,o.anchor_local_date,o.timezone_id,o.auto_post,o.end_kind,o.end_local_date,o.end_count,o.rule_status,o.category_id,o.currency_id,o.paid_minor,o.book_currency_id,o.book_minor,o.rule_account_id,o.counter_account_id,o.spending_nature_id,o.include_in_budget,o.include_in_assets,o.balance_mode,o.note,o.source_transaction_id,o.merchant_id,o.merchant_name_snapshot,o.address_text,o.rule_revision,o.rule_deleted_at_ms,
   CASE WHEN o.status='posted' THEN COALESCE(t.paid_minor,o.paid_minor)
        ELSE COALESCE(s.amount_minor,o.paid_minor) END AS effective_paid_minor,
   CASE WHEN o.status='posted' THEN COALESCE(t.book_minor,o.book_minor)
        WHEN s.amount_minor IS NULL THEN o.book_minor
        WHEN o.currency_id=o.book_currency_id THEN s.amount_minor
        ELSE NULL END AS effective_book_minor
 FROM v_recurring_occurrences o
 LEFT JOIN recurring_amount_segments s ON s.rule_id=o.rule_id AND s.book_id=o.book_id
   AND o.status IN ('pending','failed')
   AND s.effective_local_date=(SELECT MAX(p.effective_local_date) FROM recurring_amount_segments p
     WHERE p.rule_id=o.rule_id AND p.book_id=o.book_id AND p.effective_local_date<=o.scheduled_local_date)
 LEFT JOIN transactions t ON t.id=o.transaction_id AND t.book_id=o.book_id AND o.status='posted';

CREATE TRIGGER currency_definition_immutable BEFORE UPDATE OF code,numeric_code,minor_unit,valid_from,source_version ON currencies
 BEGIN SELECT RAISE(ABORT,'currency definition is immutable; create a new version'); END;

CREATE TRIGGER quote_immutable BEFORE UPDATE ON fx_quotes
 BEGIN SELECT RAISE(ABORT,'quotes are append-only'); END;

CREATE TRIGGER account_currency_locked BEFORE UPDATE OF currency_id,kind ON accounts
 WHEN (NEW.currency_id<>OLD.currency_id OR NEW.kind<>OLD.kind) AND EXISTS(SELECT 1 FROM account_movements WHERE account_id=OLD.id)
 BEGIN SELECT RAISE(ABORT,'account denomination/type is in use'); END;

CREATE TRIGGER category_scope_locked BEFORE UPDATE OF book_id,kind ON categories
 WHEN NEW.book_id<>OLD.book_id OR NEW.kind<>OLD.kind
 BEGIN SELECT RAISE(ABORT,'category scope is immutable'); END;

CREATE TRIGGER category_cycle BEFORE UPDATE OF parent_id ON categories
 WHEN NEW.parent_id IS NOT NULL AND EXISTS(SELECT 1 FROM category_closure WHERE ancestor_id=OLD.id AND descendant_id=NEW.parent_id)
 BEGIN SELECT RAISE(ABORT,'category cycle'); END;

CREATE TRIGGER transaction_draft_insert BEFORE INSERT ON transactions WHEN NEW.posting_state<>'draft'
 BEGIN SELECT RAISE(ABORT,'create draft then publish in one transaction'); END;

CREATE TRIGGER transaction_currency_insert BEFORE INSERT ON transactions
 WHEN NEW.book_currency_id<>(SELECT base_currency_id FROM books WHERE id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'wrong book currency'); END;

CREATE TRIGGER transaction_currency_update BEFORE UPDATE OF book_id,book_currency_id ON transactions
 WHEN NEW.book_currency_id<>(SELECT base_currency_id FROM books WHERE id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'wrong book currency'); END;

CREATE TRIGGER transaction_finance_locked BEFORE UPDATE OF book_id,kind,category_id,currency_id,gross_minor,discount_minor,paid_minor,book_currency_id,book_minor,include_in_assets,include_in_budget,balance_mode,import_row_id,import_batch_id,occurred_at_ms,occurred_local_date ON transactions
 WHEN OLD.posting_state='posted' AND NEW.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'edit financial fields through draft and republish'); END;

CREATE TRIGGER import_identity_locked BEFORE UPDATE OF import_row_id,import_batch_id,balance_mode ON transactions
 WHEN NEW.import_row_id IS NOT OLD.import_row_id OR NEW.import_batch_id IS NOT OLD.import_batch_id OR NEW.balance_mode<>OLD.balance_mode
 BEGIN SELECT RAISE(ABORT,'import identity and balance policy are immutable'); END;

CREATE TRIGGER adjustment_draft_insert BEFORE INSERT ON balance_adjustments WHEN NEW.posting_state<>'draft'
 BEGIN SELECT RAISE(ABORT,'create adjustment draft then publish'); END;

CREATE TRIGGER adjustment_immutable BEFORE UPDATE ON balance_adjustments WHEN OLD.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'posted adjustment is immutable; use compensating adjustment'); END;

CREATE TRIGGER adjustment_no_delete BEFORE DELETE ON balance_adjustments WHEN OLD.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'posted adjustment is immutable'); END;

CREATE TRIGGER budget_currency_insert BEFORE INSERT ON budgets
 WHEN NEW.currency_id<>(SELECT base_currency_id FROM books WHERE id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'budget must use book currency'); END;

CREATE TRIGGER budget_currency_update BEFORE UPDATE OF book_id,currency_id ON budgets
 WHEN NEW.currency_id<>(SELECT base_currency_id FROM books WHERE id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'budget must use book currency'); END;

CREATE TRIGGER adjustment_publish BEFORE UPDATE OF posting_state ON balance_adjustments
 WHEN NEW.posting_state='posted' AND OLD.posting_state='draft'
 BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM account_movements m WHERE m.adjustment_id=NEW.id AND m.account_id=NEW.account_id
 AND m.delta_minor=NEW.delta_minor AND m.leg='adjustment' AND m.occurred_at_ms=NEW.occurred_at_ms) THEN RAISE(ABORT,'missing adjustment movement') END;
 SELECT CASE WHEN NEW.before_minor<>(SELECT balance_minor FROM v_account_balances WHERE account_id=NEW.account_id)
 OR NOT EXISTS(SELECT 1 FROM v_account_balances WHERE account_id=NEW.account_id)
 THEN RAISE(ABORT,'stale adjustment balance') END;
 SELECT CASE WHEN NEW.reversal_of_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM balance_adjustments a WHERE a.id=NEW.reversal_of_id
 AND a.account_id=NEW.account_id AND a.posting_state='posted' AND NEW.delta_minor=-a.delta_minor)
 THEN RAISE(ABORT,'invalid compensation') END;
 END;

CREATE TRIGGER batch_committed_locked BEFORE UPDATE ON import_batches WHEN OLD.status='committed'
 BEGIN SELECT RAISE(ABORT,'committed batch is immutable'); END;

CREATE TRIGGER movement_insert_guard BEFORE INSERT ON account_movements
 WHEN COALESCE((SELECT posting_state FROM transactions WHERE id=NEW.transaction_id),'draft')='posted'
 OR COALESCE((SELECT posting_state FROM balance_adjustments WHERE id=NEW.adjustment_id),'draft')='posted'
 BEGIN SELECT RAISE(ABORT,'source must be draft'); END;

CREATE TRIGGER movement_update_guard BEFORE UPDATE ON account_movements
 WHEN COALESCE((SELECT posting_state FROM transactions WHERE id=OLD.transaction_id),'draft')='posted'
 OR COALESCE((SELECT posting_state FROM balance_adjustments WHERE id=OLD.adjustment_id),'draft')='posted'
 OR COALESCE((SELECT posting_state FROM transactions WHERE id=NEW.transaction_id),'draft')='posted'
 OR COALESCE((SELECT posting_state FROM balance_adjustments WHERE id=NEW.adjustment_id),'draft')='posted'
 BEGIN SELECT RAISE(ABORT,'source must be draft'); END;

CREATE TRIGGER fx_insert_guard BEFORE INSERT ON fx_snapshots
 WHEN (SELECT posting_state FROM transactions WHERE id=NEW.transaction_id)='posted'
 BEGIN SELECT RAISE(ABORT,'FX source must be draft'); END;

CREATE TRIGGER fx_update_guard BEFORE UPDATE ON fx_snapshots
 WHEN (SELECT posting_state FROM transactions WHERE id=OLD.transaction_id)='posted'
 OR (SELECT posting_state FROM transactions WHERE id=NEW.transaction_id)='posted'
 BEGIN SELECT RAISE(ABORT,'FX source must be draft'); END;

CREATE TRIGGER import_row_insert_guard BEFORE INSERT ON import_rows
 WHEN (SELECT status FROM import_batches WHERE id=NEW.batch_id)='committed'
 BEGIN SELECT RAISE(ABORT,'committed import rows are immutable'); END;

CREATE TRIGGER import_row_update_guard BEFORE UPDATE ON import_rows
 WHEN (SELECT status FROM import_batches WHERE id=OLD.batch_id)='committed'
 OR (SELECT status FROM import_batches WHERE id=NEW.batch_id)='committed'
 BEGIN SELECT RAISE(ABORT,'committed import rows are immutable'); END;

CREATE TRIGGER attachment_link_insert BEFORE INSERT ON transaction_attachments
 WHEN NOT EXISTS(SELECT 1 FROM attachments WHERE id=NEW.attachment_id AND state='ready' AND deleted_at_ms IS NULL)
 BEGIN SELECT RAISE(ABORT,'attachment not ready'); END;

CREATE TRIGGER attachment_link_update BEFORE UPDATE ON transaction_attachments
 WHEN NOT EXISTS(SELECT 1 FROM attachments WHERE id=NEW.attachment_id AND state='ready' AND deleted_at_ms IS NULL)
 BEGIN SELECT RAISE(ABORT,'attachment not ready'); END;

CREATE TRIGGER attachment_content_immutable BEFORE UPDATE OF content_sha256,relative_path,mime_type,byte_size,width,height ON attachments
 WHEN OLD.state IN ('ready','missing')
 BEGIN SELECT RAISE(ABORT,'attachment content is immutable'); END;

CREATE TRIGGER account_delete_guard BEFORE UPDATE OF deleted_at_ms ON accounts
 WHEN NEW.deleted_at_ms IS NOT NULL AND EXISTS(SELECT 1 FROM account_movements WHERE account_id=OLD.id)
 BEGIN SELECT RAISE(ABORT,'account has history; archive or explicitly resolve it'); END;

CREATE TRIGGER book_delete_guard BEFORE UPDATE OF deleted_at_ms ON books
 WHEN NEW.deleted_at_ms IS NOT NULL AND (EXISTS(SELECT 1 FROM transactions WHERE book_id=OLD.id AND deleted_at_ms IS NULL)
 OR EXISTS(SELECT 1 FROM budgets WHERE book_id=OLD.id AND deleted_at_ms IS NULL))
 BEGIN SELECT RAISE(ABORT,'book has active transactions/budgets'); END;

CREATE TRIGGER category_delete_guard BEFORE UPDATE OF deleted_at_ms ON categories
 WHEN NEW.deleted_at_ms IS NOT NULL AND (EXISTS(SELECT 1 FROM categories WHERE parent_id=OLD.id AND deleted_at_ms IS NULL)
 OR EXISTS(SELECT 1 FROM transactions WHERE category_id=OLD.id AND deleted_at_ms IS NULL)
 OR EXISTS(SELECT 1 FROM budget_lines WHERE category_id=OLD.id))
 BEGIN SELECT RAISE(ABORT,'category has active references'); END;

CREATE TRIGGER category_parent_deleted_insert BEFORE INSERT ON categories
 WHEN NEW.parent_id IS NOT NULL AND EXISTS(SELECT 1 FROM categories WHERE id=NEW.parent_id AND deleted_at_ms IS NOT NULL)
 BEGIN SELECT RAISE(ABORT,'parent category is deleted'); END;

CREATE TRIGGER category_parent_deleted_update BEFORE UPDATE OF parent_id,deleted_at_ms ON categories
 WHEN NEW.deleted_at_ms IS NULL AND NEW.parent_id IS NOT NULL AND EXISTS(SELECT 1 FROM categories WHERE id=NEW.parent_id AND deleted_at_ms IS NOT NULL)
 BEGIN SELECT RAISE(ABORT,'parent category is deleted'); END;

CREATE TRIGGER transfer_details_insert BEFORE INSERT ON transfer_details
 WHEN NOT EXISTS(SELECT 1 FROM transactions WHERE id=NEW.transaction_id AND kind='transfer' AND posting_state='draft')
 BEGIN SELECT RAISE(ABORT,'transfer details require draft transfer'); END;

CREATE TRIGGER transfer_details_update BEFORE UPDATE ON transfer_details
 WHEN NEW.transaction_id<>OLD.transaction_id OR NOT EXISTS(SELECT 1 FROM transactions WHERE id=OLD.transaction_id AND posting_state='draft')
 BEGIN SELECT RAISE(ABORT,'posted transfer details are immutable'); END;

CREATE TRIGGER budget_nature_line_limit_insert
BEFORE INSERT ON budget_nature_lines
WHEN NEW.amount_minor + COALESCE((
  SELECT SUM(amount_minor) FROM budget_nature_lines WHERE budget_id=NEW.budget_id
),0) > COALESCE((SELECT total_minor FROM budgets WHERE id=NEW.budget_id),0)
BEGIN SELECT RAISE(ABORT,'budget nature allocation exceeds total'); END;

CREATE TRIGGER budget_nature_line_limit_update
BEFORE UPDATE OF amount_minor,budget_id,spending_nature_id ON budget_nature_lines
WHEN NEW.amount_minor + COALESCE((
  SELECT SUM(amount_minor) FROM budget_nature_lines
  WHERE budget_id=NEW.budget_id AND id<>OLD.id
),0) > COALESCE((SELECT total_minor FROM budgets WHERE id=NEW.budget_id),0)
BEGIN SELECT RAISE(ABORT,'budget nature allocation exceeds total'); END;

CREATE TRIGGER budget_total_guard
BEFORE UPDATE OF total_minor ON budgets
WHEN NEW.total_minor < COALESCE((
  SELECT SUM(amount_minor) FROM budget_nature_lines WHERE budget_id=OLD.id
),0)
BEGIN SELECT RAISE(ABORT,'budget total is below nature allocations'); END;

CREATE TRIGGER recovery_account_delete_guard BEFORE UPDATE OF deleted_at_ms ON accounts
WHEN NEW.deleted_at_ms IS NOT NULL AND EXISTS(SELECT 1 FROM expense_recoveries WHERE account_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'account has recovery history'); END;

CREATE TRIGGER recovery_account_currency_guard BEFORE UPDATE OF currency_id,kind ON accounts
WHEN (NEW.currency_id<>OLD.currency_id OR NEW.kind<>OLD.kind) AND EXISTS(SELECT 1 FROM expense_recoveries WHERE account_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'account has recovery history'); END;

CREATE TRIGGER batch_policy_locked BEFORE UPDATE OF balance_mode,book_id ON import_batches
WHEN EXISTS(SELECT 1 FROM transactions WHERE import_batch_id=OLD.id) OR EXISTS(SELECT 1 FROM expense_recoveries WHERE import_batch_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'batch policy is in use'); END;

CREATE TRIGGER recovery_insert_guard BEFORE INSERT ON expense_recoveries
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM transactions t WHERE t.id=NEW.transaction_id AND t.book_id=NEW.book_id AND t.kind='expense' AND t.deleted_at_ms IS NULL AND t.posting_state='posted') THEN RAISE(ABORT,'RECOVERY_SOURCE_INVALID') END;
 SELECT CASE WHEN NEW.import_row_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM import_rows WHERE id=NEW.import_row_id AND batch_id=NEW.import_batch_id AND selected=1 AND validation_status IN ('valid','duplicate') AND EXISTS(SELECT 1 FROM import_batches b WHERE b.id=NEW.import_batch_id AND b.book_id=NEW.book_id AND b.balance_mode=NEW.balance_mode AND b.status='committing')) THEN RAISE(ABORT,'RECOVERY_SOURCE_INVALID') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=NEW.account_id AND currency_id=COALESCE(NEW.account_currency_id,(SELECT currency_id FROM transactions WHERE id=NEW.transaction_id)) AND deleted_at_ms IS NULL AND archived_at_ms IS NULL) THEN RAISE(ABORT,'ACCOUNT_UNAVAILABLE') END;
 SELECT CASE WHEN NEW.deleted_at_ms IS NULL AND NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_recoveries WHERE transaction_id=NEW.transaction_id AND deleted_at_ms IS NULL),0)>(SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id) THEN RAISE(ABORT,'RECOVERY_EXCEEDS_PAID') END;
END;

CREATE TRIGGER recovery_update_guard BEFORE UPDATE ON expense_recoveries
BEGIN
 SELECT CASE WHEN NEW.id<>OLD.id OR NEW.transaction_id<>OLD.transaction_id OR NEW.book_id<>OLD.book_id OR NEW.balance_mode<>OLD.balance_mode OR NEW.import_batch_id IS NOT OLD.import_batch_id OR NEW.source_record_id IS NOT OLD.source_record_id OR NEW.import_row_id IS NOT OLD.import_row_id THEN RAISE(ABORT,'RECOVERY_IDENTITY_LOCKED') END;
 SELECT CASE WHEN NEW.deleted_at_ms IS NULL AND NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM expense_recoveries WHERE transaction_id=NEW.transaction_id AND deleted_at_ms IS NULL AND id<>OLD.id),0)>(SELECT paid_minor FROM transactions WHERE id=NEW.transaction_id) THEN RAISE(ABORT,'RECOVERY_EXCEEDS_PAID') END;
 SELECT CASE WHEN NEW.deleted_at_ms IS NULL AND NEW.account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=NEW.account_id AND currency_id=COALESCE(NEW.account_currency_id,(SELECT currency_id FROM transactions WHERE id=NEW.transaction_id)) AND deleted_at_ms IS NULL AND (archived_at_ms IS NULL OR id=OLD.account_id)) THEN RAISE(ABORT,'ACCOUNT_UNAVAILABLE') END;
END;

CREATE TRIGGER recovered_expense_guard BEFORE UPDATE OF paid_minor,book_minor,deleted_at_ms,kind,currency_id,book_currency_id ON transactions
WHEN EXISTS(SELECT 1 FROM expense_recoveries WHERE transaction_id=OLD.id AND deleted_at_ms IS NULL)
BEGIN
 SELECT CASE WHEN NEW.deleted_at_ms IS NOT NULL THEN RAISE(ABORT,'EXPENSE_HAS_RECOVERIES') END;
 SELECT CASE WHEN NEW.kind<>'expense' OR NEW.currency_id<>OLD.currency_id OR NEW.book_currency_id<>OLD.book_currency_id OR NEW.paid_minor<(SELECT SUM(amount_minor) FROM expense_recoveries WHERE transaction_id=OLD.id AND deleted_at_ms IS NULL) OR NEW.book_minor<(SELECT SUM(COALESCE(book_minor,amount_minor)) FROM expense_recoveries WHERE transaction_id=OLD.id AND deleted_at_ms IS NULL) THEN RAISE(ABORT,'RECOVERY_EXCEEDS_PAID') END;
END;

CREATE TRIGGER prepaid_project_currency_lock BEFORE UPDATE OF book_id,currency_id ON prepaid_projects
 BEGIN SELECT RAISE(ABORT,'PREPAID_CHANGED'); END;

CREATE TRIGGER prepaid_event_insert BEFORE INSERT ON prepaid_events
 BEGIN
 SELECT CASE WHEN NEW.posting_state<>'draft' THEN RAISE(ABORT,'PREPAID_HISTORY_LOCKED') END;
 SELECT CASE WHEN NEW.account_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM accounts WHERE id=NEW.account_id AND archived_at_ms IS NULL AND deleted_at_ms IS NULL) THEN RAISE(ABORT,'ACCOUNT_UNAVAILABLE') END;
 END;

CREATE TRIGGER prepaid_event_no_draft BEFORE UPDATE OF posting_state ON prepaid_events
 WHEN OLD.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_event_undo BEFORE UPDATE OF deleted_at_ms ON prepaid_events
 WHEN OLD.deleted_at_ms IS NULL AND NEW.deleted_at_ms IS NOT NULL
 BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM v_prepaid_events WHERE project_id=OLD.project_id AND sequence_no>OLD.sequence_no) THEN RAISE(ABORT,'PREPAID_UNDO_ORDER') END;
 END;

CREATE TRIGGER prepaid_allocation_insert BEFORE INSERT ON prepaid_allocations
 BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM prepaid_events e JOIN v_prepaid_events f ON f.id=NEW.fund_id WHERE e.id=NEW.event_id AND e.posting_state='draft' AND e.kind IN ('consume','refund') AND f.kind='fund' AND f.project_id=e.project_id AND f.sequence_no<e.sequence_no) THEN RAISE(ABORT,'PREPAID_ALLOCATION') END;
 SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(a.amount_minor) FROM prepaid_allocations a JOIN prepaid_events e ON e.id=a.event_id WHERE a.fund_id=NEW.fund_id AND e.deleted_at_ms IS NULL),0)>(SELECT amount_minor FROM prepaid_events WHERE id=NEW.fund_id) OR NEW.book_minor+COALESCE((SELECT SUM(a.book_minor) FROM prepaid_allocations a JOIN prepaid_events e ON e.id=a.event_id WHERE a.fund_id=NEW.fund_id AND e.deleted_at_ms IS NULL),0)>(SELECT book_minor FROM prepaid_events WHERE id=NEW.fund_id) THEN RAISE(ABORT,'PREPAID_ALLOCATION') END;
 END;

CREATE TRIGGER prepaid_allocation_no_update BEFORE UPDATE ON prepaid_allocations BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_transaction_finance_lock BEFORE UPDATE OF posting_state,paid_minor,book_minor,currency_id,category_id,book_id,include_in_assets,include_in_budget,deleted_at_ms ON transactions
 WHEN EXISTS(SELECT 1 FROM v_prepaid_events WHERE transaction_id=OLD.id)
 BEGIN SELECT RAISE(ABORT,'PREPAID_LINKED_TRANSACTION'); END;

CREATE TRIGGER prepaid_account_delete_guard BEFORE UPDATE OF deleted_at_ms ON accounts
 WHEN NEW.deleted_at_ms IS NOT NULL AND EXISTS(SELECT 1 FROM prepaid_events WHERE account_id=OLD.id)
 BEGIN SELECT RAISE(ABORT,'account has prepaid history'); END;

CREATE TRIGGER prepaid_attachment_insert BEFORE INSERT ON prepaid_event_attachments
 WHEN NOT EXISTS(SELECT 1 FROM prepaid_events WHERE id=NEW.event_id AND posting_state='draft')
 BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_attachment_no_update BEFORE UPDATE ON prepaid_event_attachments BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_event_no_restore BEFORE UPDATE OF deleted_at_ms ON prepaid_events
 WHEN OLD.deleted_at_ms IS NOT NULL
 BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER book_currency_locked BEFORE UPDATE OF base_currency_id ON books
 WHEN NEW.base_currency_id<>OLD.base_currency_id AND
 (EXISTS(SELECT 1 FROM transactions WHERE book_id=OLD.id) OR EXISTS(SELECT 1 FROM budgets WHERE book_id=OLD.id) OR EXISTS(SELECT 1 FROM prepaid_projects WHERE book_id=OLD.id))
 BEGIN SELECT RAISE(ABORT,'book currency is in use'); END;

CREATE TRIGGER prepaid_event_publish BEFORE UPDATE OF posting_state ON prepaid_events
 WHEN OLD.posting_state='draft' AND NEW.posting_state='posted'
 BEGIN
 SELECT CASE WHEN NEW.kind<>'fund' AND ((SELECT COALESCE(SUM(amount_minor),0) FROM prepaid_allocations WHERE event_id=NEW.id)<>NEW.amount_minor OR (SELECT COALESCE(SUM(book_minor),0) FROM prepaid_allocations WHERE event_id=NEW.id)<>NEW.book_minor) THEN RAISE(ABORT,'PREPAID_ALLOCATION') END;
 SELECT CASE WHEN NEW.kind='consume' AND ((NEW.book_minor=0 AND NEW.transaction_id IS NOT NULL) OR (NEW.book_minor>0 AND NOT EXISTS(SELECT 1 FROM transactions t JOIN prepaid_projects p ON p.id=NEW.project_id WHERE t.id=NEW.transaction_id AND t.book_id=p.book_id AND t.kind='expense' AND t.currency_id=(SELECT base_currency_id FROM books WHERE id=p.book_id) AND t.paid_minor=NEW.book_minor AND t.book_minor=NEW.book_minor AND t.include_in_assets=0 AND t.posting_state='posted' AND t.deleted_at_ms IS NULL AND NOT EXISTS(SELECT 1 FROM account_movements WHERE transaction_id=t.id)))) THEN RAISE(ABORT,'PREPAID_ALLOCATION') END;
 END;

CREATE TRIGGER book_deletion_context_insert BEFORE INSERT ON book_deletion_context BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM books WHERE id=NEW.book_id AND revision=NEW.revision AND archived_at_ms IS NOT NULL AND deleted_at_ms IS NULL)
 OR EXISTS(SELECT 1 FROM db_meta WHERE key='active_book_id' AND value=NEW.book_id) THEN RAISE(ABORT,'BOOK_DELETE_UNAVAILABLE') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM v_prepaid_balances WHERE book_id=NEW.book_id AND (remaining_minor<>0 OR remaining_book_minor<>0)) THEN RAISE(ABORT,'BOOK_DELETE_PREPAID_OPEN') END;
END;

CREATE TRIGGER book_deletion_context_update BEFORE UPDATE ON book_deletion_context BEGIN SELECT RAISE(ABORT,'BOOK_DELETE_CONTEXT_LOCKED'); END;

CREATE TRIGGER transfer_details_delete BEFORE DELETE ON transfer_details
 WHEN (EXISTS(SELECT 1 FROM transactions WHERE id=OLD.transaction_id AND posting_state='posted')) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM transactions WHERE id=OLD.transaction_id))
BEGIN SELECT RAISE(ABORT,'posted transfer details cannot be deleted'); END;

CREATE TRIGGER recovery_no_hard_delete BEFORE DELETE ON expense_recoveries
 WHEN (1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'recovery history must be soft-deleted'); END;

CREATE TRIGGER import_row_delete_guard BEFORE DELETE ON import_rows
 WHEN ((SELECT status FROM import_batches WHERE id=OLD.batch_id)='committed') AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM import_batches WHERE id=OLD.batch_id))
BEGIN SELECT RAISE(ABORT,'committed import rows are immutable'); END;

CREATE TRIGGER book_delete_verify AFTER DELETE ON books BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM book_deletion_balances p WHERE p.expected_minor<>(SELECT balance_minor FROM v_account_balances WHERE account_id=p.account_id)) THEN RAISE(ABORT,'BOOK_DELETE_BALANCE_CHANGED') END;
 DELETE FROM book_deletion_balances;
 DELETE FROM book_deletion_resources;
 DELETE FROM book_deletion_merchants;
 DELETE FROM book_deletion_context;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM pragma_foreign_key_check) THEN RAISE(ABORT,'BOOK_DELETE_FOREIGN_KEY') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM pragma_quick_check WHERE quick_check<>'ok') THEN RAISE(ABORT,'BOOK_DELETE_INTEGRITY') END;
END;

CREATE TRIGGER category_reference_insert AFTER INSERT ON categories BEGIN INSERT INTO category_references(id,book_id,kind) VALUES(NEW.id,NEW.book_id,NEW.kind); END;

CREATE TRIGGER category_reference_reuse BEFORE INSERT ON categories WHEN EXISTS(SELECT 1 FROM category_references WHERE id=NEW.id) BEGIN SELECT RAISE(ABORT,'CATEGORY_ID_REUSED'); END;

CREATE TRIGGER category_transaction_insert BEFORE INSERT ON transactions WHEN NEW.category_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind=NEW.kind AND deleted_at_ms IS NULL AND archived_at_ms IS NULL) BEGIN SELECT RAISE(ABORT,'CATEGORY_UNAVAILABLE'); END;

CREATE TRIGGER category_transaction_update BEFORE UPDATE OF category_id ON transactions WHEN NEW.category_id IS NOT OLD.category_id AND NEW.category_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.category_id AND book_id=NEW.book_id AND kind=NEW.kind AND deleted_at_ms IS NULL AND archived_at_ms IS NULL) BEGIN SELECT RAISE(ABORT,'CATEGORY_UNAVAILABLE'); END;

CREATE TRIGGER category_physical_delete BEFORE DELETE ON categories WHEN NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE book_id=OLD.book_id) BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM categories WHERE parent_id=OLD.id) THEN RAISE(ABORT,'CATEGORY_HAS_CHILDREN') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM budget_lines WHERE category_id=OLD.id) THEN RAISE(ABORT,'CATEGORY_HAS_BUDGET') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id WHERE p.book_id=OLD.book_id AND (json_extract(e.quote_json,'$.entry.categoryId')=OLD.id OR e.transaction_id IN (SELECT id FROM transactions WHERE category_id=OLD.id))) THEN RAISE(ABORT,'CATEGORY_HAS_PREPAID') END;
 SELECT CASE WHEN OLD.deleted_at_ms IS NULL AND OLD.archived_at_ms IS NULL AND NOT EXISTS(SELECT 1 FROM categories WHERE id<>OLD.id AND book_id=OLD.book_id AND kind=OLD.kind AND deleted_at_ms IS NULL AND archived_at_ms IS NULL) THEN RAISE(ABORT,'LAST_ACTIVE_CATEGORY') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM category_delete_tx_proof) OR EXISTS(SELECT 1 FROM category_delete_balance_proof) THEN RAISE(ABORT,'CATEGORY_DELETE_INCOMPLETE') END;
 INSERT INTO category_delete_tx_proof(id,paid_minor,book_minor,revision) SELECT id,paid_minor,book_minor,revision FROM transactions;
 INSERT INTO category_delete_balance_proof(account_id,balance_minor) SELECT account_id,balance_minor FROM v_account_balances;
 INSERT INTO category_history(id,book_id,kind,name,icon_key,path,root_id,root_name,root_icon,deleted_at_ms) SELECT OLD.id,OLD.book_id,OLD.kind,OLD.name,COALESCE(OLD.icon_key,'other'),'',OLD.id,OLD.name,COALESCE(OLD.icon_key,'other'),CAST(strftime('%s','now') AS INTEGER)*1000 WHERE EXISTS(SELECT 1 FROM transactions WHERE category_id=OLD.id);
 INSERT INTO category_history_nodes(snapshot_id,node_id,parent_id,name,icon_key,depth) WITH RECURSIVE path(id,parent_id,name,icon_key,depth) AS (SELECT OLD.id,OLD.parent_id,OLD.name,COALESCE(OLD.icon_key,'other'),0 UNION ALL SELECT c.id,c.parent_id,c.name,COALESCE(c.icon_key,'other'),path.depth+1 FROM categories c JOIN path ON c.id=path.parent_id) SELECT OLD.id,id,parent_id,name,icon_key,depth FROM path WHERE EXISTS(SELECT 1 FROM category_history WHERE id=OLD.id);
 UPDATE category_history SET path=(SELECT group_concat(name,' / ') FROM (SELECT name FROM category_history_nodes WHERE snapshot_id=OLD.id ORDER BY depth DESC)),root_id=(SELECT node_id FROM category_history_nodes WHERE snapshot_id=OLD.id ORDER BY depth DESC LIMIT 1),root_name=(SELECT name FROM category_history_nodes WHERE snapshot_id=OLD.id ORDER BY depth DESC LIMIT 1),root_icon=(SELECT icon_key FROM category_history_nodes WHERE snapshot_id=OLD.id ORDER BY depth DESC LIMIT 1) WHERE id=OLD.id;
END;

CREATE TRIGGER category_delete_verify AFTER DELETE ON categories WHEN NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE book_id=OLD.book_id) BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE book_id=OLD.book_id) AND (EXISTS(SELECT * FROM category_delete_tx_proof EXCEPT SELECT id,paid_minor,book_minor,revision FROM transactions) OR EXISTS(SELECT id,paid_minor,book_minor,revision FROM transactions EXCEPT SELECT * FROM category_delete_tx_proof) OR EXISTS(SELECT * FROM category_delete_balance_proof EXCEPT SELECT account_id,balance_minor FROM v_account_balances) OR EXISTS(SELECT account_id,balance_minor FROM v_account_balances EXCEPT SELECT * FROM category_delete_balance_proof)) THEN RAISE(ABORT,'CATEGORY_DELETE_FINANCE_CHANGED') END;
 DELETE FROM category_references WHERE id=OLD.id AND NOT EXISTS(SELECT 1 FROM category_history WHERE id=OLD.id) AND NOT EXISTS(SELECT 1 FROM transactions WHERE category_id=OLD.id);
 DELETE FROM category_delete_tx_proof;
 DELETE FROM category_delete_balance_proof;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM pragma_foreign_key_check) OR EXISTS(SELECT 1 FROM pragma_quick_check WHERE quick_check<>'ok') THEN RAISE(ABORT,'CATEGORY_DELETE_INTEGRITY') END;
END;

CREATE TRIGGER category_history_update BEFORE UPDATE ON category_history WHEN NOT EXISTS(SELECT 1 FROM categories WHERE id=OLD.id) BEGIN SELECT RAISE(ABORT,'CATEGORY_HISTORY_IMMUTABLE'); END;

CREATE TRIGGER category_history_delete BEFORE DELETE ON category_history WHEN NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE book_id=OLD.book_id) BEGIN SELECT RAISE(ABORT,'CATEGORY_HISTORY_IMMUTABLE'); END;

CREATE TRIGGER category_history_node_update BEFORE UPDATE ON category_history_nodes BEGIN SELECT RAISE(ABORT,'CATEGORY_HISTORY_IMMUTABLE'); END;

CREATE TRIGGER category_history_node_delete BEFORE DELETE ON category_history_nodes WHEN NOT EXISTS(SELECT 1 FROM category_history h JOIN book_deletion_context c ON c.book_id=h.book_id WHERE h.id=OLD.snapshot_id) BEGIN SELECT RAISE(ABORT,'CATEGORY_HISTORY_IMMUTABLE'); END;

CREATE TRIGGER prepaid_project_no_delete BEFORE DELETE ON prepaid_projects
 WHEN ((1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.id=(SELECT project_id FROM prepaid_cleanup_context WHERE id=1)))
BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_event_no_delete BEFORE DELETE ON prepaid_events
 WHEN ((1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM prepaid_projects WHERE id=OLD.project_id))) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.project_id=(SELECT project_id FROM prepaid_cleanup_context WHERE id=1)))
BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_allocation_no_delete BEFORE DELETE ON prepaid_allocations
 WHEN ((1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT p.book_id FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id WHERE e.id=OLD.event_id))) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.event_id IN (SELECT id FROM prepaid_events WHERE project_id=(SELECT project_id FROM prepaid_cleanup_context WHERE id=1))))
BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_attachment_no_delete BEFORE DELETE ON prepaid_event_attachments
 WHEN ((1) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT p.book_id FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id WHERE e.id=OLD.event_id))) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.event_id IN (SELECT id FROM prepaid_events WHERE project_id=(SELECT project_id FROM prepaid_cleanup_context WHERE id=1))))
BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER transaction_hard_delete BEFORE DELETE ON transactions
 WHEN ((OLD.posting_state='posted') AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.id IN (SELECT id FROM prepaid_cleanup_transactions)))
BEGIN SELECT RAISE(ABORT,'soft delete posted transactions'); END;

CREATE TRIGGER movement_delete_guard BEFORE DELETE ON account_movements
 WHEN ((COALESCE((SELECT posting_state FROM transactions WHERE id=OLD.transaction_id),'draft')='posted'
 OR COALESCE((SELECT posting_state FROM balance_adjustments WHERE id=OLD.adjustment_id),'draft')='posted') AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM transactions WHERE id=OLD.transaction_id))) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.transaction_id IN (SELECT id FROM prepaid_cleanup_transactions)))
BEGIN SELECT RAISE(ABORT,'source must be draft'); END;

CREATE TRIGGER fx_delete_guard BEFORE DELETE ON fx_snapshots
 WHEN (((SELECT posting_state FROM transactions WHERE id=OLD.transaction_id)='posted') AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM transactions WHERE id=OLD.transaction_id))) AND NOT (EXISTS(SELECT 1 FROM prepaid_cleanup_context WHERE id=1) AND (OLD.transaction_id IN (SELECT id FROM prepaid_cleanup_transactions)))
BEGIN SELECT RAISE(ABORT,'FX source must be draft'); END;

CREATE TRIGGER prepaid_cleanup_execute AFTER INSERT ON prepaid_cleanup_context
BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM prepaid_projects p JOIN books b ON b.id=p.book_id WHERE p.id=NEW.project_id AND p.book_id=NEW.book_id AND p.revision=NEW.revision AND b.deleted_at_ms IS NULL AND b.archived_at_ms IS NULL) THEN RAISE(ABORT,'PREPAID_CHANGED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM prepaid_events WHERE project_id=NEW.project_id AND deleted_at_ms IS NULL) THEN RAISE(ABORT,'PREPAID_NOT_EMPTY') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM prepaid_cleanup_transactions) OR EXISTS(SELECT 1 FROM prepaid_cleanup_balances) OR EXISTS(SELECT 1 FROM prepaid_cleanup_resources) THEN RAISE(ABORT,'PREPAID_CLEANUP_INCOMPLETE') END;
 INSERT INTO prepaid_cleanup_transactions(id) SELECT transaction_id FROM prepaid_events WHERE project_id=NEW.project_id AND transaction_id IS NOT NULL;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM transactions t JOIN prepaid_cleanup_transactions c ON c.id=t.id WHERE t.deleted_at_ms IS NULL OR t.book_id<>NEW.book_id OR t.kind='transfer')
 OR EXISTS(SELECT 1 FROM expense_recoveries WHERE transaction_id IN (SELECT id FROM prepaid_cleanup_transactions))
 OR EXISTS(SELECT 1 FROM prepaid_events WHERE project_id<>NEW.project_id AND transaction_id IN (SELECT id FROM prepaid_cleanup_transactions))
 OR EXISTS(SELECT 1 FROM prepaid_allocations a JOIN prepaid_events e ON e.id=a.event_id JOIN prepaid_events fund ON fund.id=a.fund_id WHERE (e.project_id=NEW.project_id OR fund.project_id=NEW.project_id) AND e.project_id<>fund.project_id)
 THEN RAISE(ABORT,'PREPAID_LINKED_HISTORY') END;
 INSERT INTO prepaid_cleanup_balances(account_id,balance_minor) SELECT account_id,balance_minor FROM v_account_balances;
 INSERT OR IGNORE INTO prepaid_cleanup_resources(relative_path) SELECT a.relative_path FROM attachments a JOIN prepaid_event_attachments l ON l.attachment_id=a.id JOIN prepaid_events e ON e.id=l.event_id WHERE e.project_id=NEW.project_id;
 INSERT OR IGNORE INTO prepaid_cleanup_resources(relative_path) SELECT a.relative_path FROM attachments a JOIN transaction_attachments l ON l.attachment_id=a.id WHERE l.transaction_id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM prepaid_event_attachments WHERE event_id IN (SELECT id FROM prepaid_events WHERE project_id=NEW.project_id);
 DELETE FROM prepaid_allocations WHERE event_id IN (SELECT id FROM prepaid_events WHERE project_id=NEW.project_id);
 DELETE FROM transaction_attachments WHERE transaction_id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM transaction_tags WHERE transaction_id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM fx_snapshots WHERE transaction_id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM account_movements WHERE transaction_id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM prepaid_events WHERE project_id=NEW.project_id;
 DELETE FROM transactions WHERE id IN (SELECT id FROM prepaid_cleanup_transactions);
 DELETE FROM prepaid_projects WHERE id=NEW.project_id;
 DELETE FROM attachments WHERE relative_path IN (SELECT relative_path FROM prepaid_cleanup_resources)
 AND NOT EXISTS(SELECT 1 FROM transaction_attachments WHERE attachment_id=attachments.id)
 AND NOT EXISTS(SELECT 1 FROM prepaid_event_attachments WHERE attachment_id=attachments.id)
 AND NOT EXISTS(SELECT 1 FROM categories WHERE icon_key='resource:'||attachments.relative_path)
 AND NOT EXISTS(SELECT 1 FROM accounts WHERE icon_key='resource:'||attachments.relative_path)
 AND NOT EXISTS(SELECT 1 FROM category_history_nodes WHERE icon_key='resource:'||attachments.relative_path);
 INSERT OR IGNORE INTO book_deletion_files(relative_path) SELECT relative_path FROM prepaid_cleanup_resources WHERE NOT EXISTS(SELECT 1 FROM attachments WHERE relative_path=prepaid_cleanup_resources.relative_path);
 SELECT CASE WHEN (SELECT COUNT(*) FROM prepaid_cleanup_balances)<>(SELECT COUNT(*) FROM v_account_balances) OR EXISTS(SELECT 1 FROM prepaid_cleanup_balances p LEFT JOIN v_account_balances b ON b.account_id=p.account_id WHERE b.account_id IS NULL OR b.balance_minor<>p.balance_minor) THEN RAISE(ABORT,'PREPAID_CLEANUP_BALANCE_CHANGED') END;
 DELETE FROM prepaid_cleanup_resources;
 DELETE FROM prepaid_cleanup_balances;
 DELETE FROM prepaid_cleanup_transactions;
 DELETE FROM prepaid_cleanup_context WHERE id=NEW.id;
END;

CREATE TRIGGER fx_transfer_details_insert BEFORE INSERT ON fx_transfer_details
 WHEN NOT EXISTS(SELECT 1 FROM transactions WHERE id=NEW.transaction_id AND kind='transfer' AND posting_state='draft')
 BEGIN SELECT RAISE(ABORT,'transfer details require draft transfer'); END;

CREATE TRIGGER fx_transfer_details_update BEFORE UPDATE ON fx_transfer_details
 WHEN NEW.transaction_id<>OLD.transaction_id OR NOT EXISTS(SELECT 1 FROM transactions WHERE id=OLD.transaction_id AND posting_state='draft')
 BEGIN SELECT RAISE(ABORT,'posted transfer details are immutable'); END;

CREATE TRIGGER fx_transfer_details_delete BEFORE DELETE ON fx_transfer_details
 WHEN (EXISTS(SELECT 1 FROM transactions WHERE id=OLD.transaction_id AND posting_state='posted')) AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=(SELECT book_id FROM transactions WHERE id=OLD.transaction_id))
BEGIN SELECT RAISE(ABORT,'posted transfer details cannot be deleted'); END;

CREATE TRIGGER imported_balance_snapshot_source BEFORE INSERT ON imported_balance_snapshots
WHEN NEW.import_row_id IS NOT NULL
BEGIN
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM import_rows r JOIN import_batches b ON b.id=r.batch_id
  WHERE r.id=NEW.import_row_id AND r.selected=1 AND r.validation_status<>'invalid' AND b.status='committing'
 ) THEN RAISE(ABORT,'import row not selected/confirmed') END;
END;

CREATE TRIGGER batch_commit BEFORE UPDATE OF status ON import_batches
WHEN NEW.status='committed' AND OLD.status<>'committed'
BEGIN
 SELECT CASE WHEN NEW.selected_count<>(SELECT COUNT(*) FROM import_rows WHERE batch_id=NEW.id AND selected=1)
 OR NEW.total_count<>(SELECT COUNT(*) FROM import_rows WHERE batch_id=NEW.id)
 OR NEW.selected_count<>(
  (SELECT COUNT(*) FROM transactions WHERE import_batch_id=NEW.id AND posting_state='posted' AND deleted_at_ms IS NULL)
  +(SELECT COUNT(*) FROM expense_recoveries WHERE import_batch_id=NEW.id AND deleted_at_ms IS NULL)
  +(SELECT COUNT(*) FROM import_rows r JOIN imported_balance_snapshots s ON s.import_row_id=r.id WHERE r.batch_id=NEW.id AND r.selected=1)
 ) THEN RAISE(ABORT,'batch counts/unpublished records mismatch') END;
END;

CREATE TRIGGER spending_nature_book_insert BEFORE INSERT ON spending_natures WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'SPENDING_NATURE_BOOK_REQUIRED'); END;

CREATE TRIGGER spending_nature_book_locked BEFORE UPDATE OF book_id ON spending_natures WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'SPENDING_NATURE_BOOK_LOCKED'); END;

CREATE TRIGGER merchant_book_insert BEFORE INSERT ON merchants WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_REQUIRED'); END;

CREATE TRIGGER merchant_book_locked BEFORE UPDATE OF book_id ON merchants WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_LOCKED'); END;

CREATE TRIGGER import_profile_book_insert BEFORE INSERT ON import_profiles WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'IMPORT_PROFILE_BOOK_REQUIRED'); END;

CREATE TRIGGER import_profile_book_locked BEFORE UPDATE OF book_id ON import_profiles WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'IMPORT_PROFILE_BOOK_LOCKED'); END;

CREATE TRIGGER transaction_spending_nature_insert BEFORE INSERT ON transactions
 WHEN NEW.spending_nature_id IS NOT NULL AND (NEW.kind<>'expense' OR NOT EXISTS(
 SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id
 AND archived_at_ms IS NULL AND deleted_at_ms IS NULL))
 BEGIN SELECT RAISE(ABORT,'invalid spending nature'); END;

CREATE TRIGGER transaction_spending_nature_update BEFORE UPDATE OF spending_nature_id,book_id,kind ON transactions
 WHEN NEW.spending_nature_id IS NOT NULL AND (NEW.kind<>'expense' OR NOT EXISTS(
 SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id AND deleted_at_ms IS NULL
 AND (archived_at_ms IS NULL OR NEW.spending_nature_id IS OLD.spending_nature_id)))
 BEGIN SELECT RAISE(ABORT,'invalid spending nature update'); END;

CREATE TRIGGER transaction_merchant_insert BEFORE INSERT ON transactions
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;

CREATE TRIGGER transaction_merchant_update BEFORE UPDATE OF merchant_id,book_id ON transactions
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;

CREATE TRIGGER recurring_rule_merchant_insert BEFORE INSERT ON recurring_rules
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;

CREATE TRIGGER recurring_rule_merchant_update BEFORE UPDATE OF merchant_id,book_id ON recurring_rules
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;

CREATE TRIGGER budget_nature_book_insert BEFORE INSERT ON budget_nature_lines
 WHEN NOT EXISTS(SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'BUDGET_NATURE_BOOK_MISMATCH'); END;

CREATE TRIGGER budget_nature_book_update BEFORE UPDATE OF spending_nature_id,book_id ON budget_nature_lines
 WHEN NOT EXISTS(SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'BUDGET_NATURE_BOOK_MISMATCH'); END;

CREATE TRIGGER prepaid_event_locked BEFORE UPDATE OF id,project_id,sequence_no,kind,amount_minor,book_minor,account_id,account_currency_id,cash_minor,cash_book_minor,quote_json,transaction_id,local_date,occurred_at_ms,offset_minutes,note ON prepaid_events
 WHEN OLD.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_event_nature_book_insert BEFORE INSERT ON prepaid_events
 WHEN COALESCE(json_extract(CASE WHEN json_valid(NEW.quote_json) THEN NEW.quote_json ELSE '{}' END,'$.entry.spendingNatureId'),'')<>''
 AND NOT EXISTS(SELECT 1 FROM spending_natures n JOIN prepaid_projects p ON p.book_id=n.book_id
 WHERE p.id=NEW.project_id AND n.id=json_extract(NEW.quote_json,'$.entry.spendingNatureId')
 AND n.deleted_at_ms IS NULL AND n.archived_at_ms IS NULL)
 BEGIN SELECT RAISE(ABORT,'PREPAID_NATURE_BOOK_MISMATCH'); END;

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

CREATE TRIGGER recurring_verify BEFORE INSERT ON recurring_check BEGIN
 SELECT CASE WHEN EXISTS(SELECT 1 FROM recurring_rules r WHERE r.end_kind='count'
  AND (SELECT COUNT(*) FROM recurring_occurrences o WHERE o.rule_id=r.id)>r.end_count)
 THEN RAISE(ABORT,'RECURRING_COUNT_EXCEEDED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM recurring_rules r WHERE r.end_kind='until_date'
  AND EXISTS(SELECT 1 FROM recurring_occurrences o WHERE o.rule_id=r.id AND o.scheduled_local_date>r.end_local_date))
 THEN RAISE(ABORT,'RECURRING_END_DATE_EXCEEDED') END;
END;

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

CREATE TRIGGER installment_allocation_immutable BEFORE UPDATE ON installment_payment_allocations
BEGIN SELECT RAISE(ABORT,'INSTALLMENT_ALLOCATION_IMMUTABLE'); END;

CREATE TRIGGER installment_allocation_delete_guard BEFORE DELETE ON installment_payment_allocations
 WHEN EXISTS(SELECT 1 FROM installment_plans p
   WHERE p.id=OLD.plan_id AND p.book_id=OLD.book_id AND (p.status='closed' OR p.deleted_at_ms IS NOT NULL))
  AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
   WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
BEGIN SELECT RAISE(ABORT,'closed installment plan keeps its allocation history'); END;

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

CREATE TRIGGER book_physical_delete BEFORE DELETE ON books BEGIN
  SELECT CASE WHEN OLD.archived_at_ms IS NULL OR NOT EXISTS(SELECT 1 FROM book_deletion_context WHERE id=1 AND book_id=OLD.id AND revision=OLD.revision)
  OR EXISTS(SELECT 1 FROM db_meta WHERE key='active_book_id' AND value=OLD.id) THEN RAISE(ABORT,'BOOK_DELETE_UNAVAILABLE') END;
  SELECT CASE WHEN EXISTS(SELECT 1 FROM v_prepaid_balances WHERE book_id=OLD.id AND (remaining_minor<>0 OR remaining_book_minor<>0)) THEN RAISE(ABORT,'BOOK_DELETE_PREPAID_OPEN') END;
  SELECT CASE WHEN (SELECT COUNT(*) FROM book_deletion_balances)<>(SELECT COUNT(*) FROM accounts)
  OR EXISTS(SELECT 1 FROM book_deletion_balances p JOIN accounts a ON a.id=p.account_id WHERE p.currency_id<>a.currency_id OR p.expected_minor<>(SELECT balance_minor FROM v_account_balances WHERE account_id=p.account_id)) THEN RAISE(ABORT,'BOOK_DELETE_BALANCE_CHANGED') END;
  INSERT OR IGNORE INTO book_deletion_resources(relative_path) SELECT a.relative_path FROM attachments a WHERE EXISTS(SELECT 1 FROM transaction_attachments l JOIN transactions t ON t.id=l.transaction_id WHERE l.attachment_id=a.id AND t.book_id=OLD.id) OR EXISTS(SELECT 1 FROM prepaid_event_attachments l JOIN prepaid_events e ON e.id=l.event_id JOIN prepaid_projects p ON p.id=e.project_id WHERE l.attachment_id=a.id AND p.book_id=OLD.id);
  INSERT OR IGNORE INTO book_deletion_resources(relative_path) SELECT substr(icon_key,10) FROM category_history WHERE book_id=OLD.id AND icon_key LIKE 'resource:%';
  INSERT OR IGNORE INTO book_deletion_resources(relative_path) SELECT substr(n.icon_key,10) FROM category_history_nodes n JOIN category_history h ON h.id=n.snapshot_id WHERE h.book_id=OLD.id AND n.icon_key LIKE 'resource:%';
  INSERT OR IGNORE INTO book_deletion_resources(relative_path) SELECT substr(icon_key,10) FROM categories WHERE book_id=OLD.id AND icon_key LIKE 'resource:%';
  INSERT OR IGNORE INTO book_deletion_merchants(id) SELECT merchant_id FROM transactions WHERE book_id=OLD.id AND merchant_id IS NOT NULL;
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
  INSERT OR IGNORE INTO book_deletion_files(relative_path) SELECT relative_path FROM book_deletion_resources WHERE NOT EXISTS(SELECT 1 FROM attachments a WHERE a.relative_path=book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM categories c WHERE c.icon_key='resource:'||book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM accounts a WHERE a.icon_key='resource:'||book_deletion_resources.relative_path) AND NOT EXISTS(SELECT 1 FROM category_history_nodes n WHERE n.icon_key='resource:'||book_deletion_resources.relative_path);
  INSERT INTO balance_adjustments(id,account_id,kind,before_minor,after_minor,delta_minor,reason,occurred_at_ms,created_at_ms)
  SELECT p.adjustment_id,p.account_id,'calibration',p.expected_minor-p.carry_minor,p.expected_minor,p.carry_minor,'账本删除余额结转',c.occurred_at_ms,c.occurred_at_ms FROM book_deletion_balances p CROSS JOIN book_deletion_context c WHERE p.carry_minor<>0;
  INSERT INTO account_movements(id,account_id,currency_id,adjustment_id,leg,delta_minor,occurred_at_ms)
  SELECT p.adjustment_id||'-movement',p.account_id,p.currency_id,p.adjustment_id,'adjustment',p.carry_minor,c.occurred_at_ms FROM book_deletion_balances p CROSS JOIN book_deletion_context c WHERE p.carry_minor<>0;
  UPDATE balance_adjustments SET posting_state='posted' WHERE id IN (SELECT adjustment_id FROM book_deletion_balances WHERE carry_minor<>0);
  UPDATE accounts SET revision=revision+1,updated_at_ms=(SELECT occurred_at_ms FROM book_deletion_context) WHERE id IN (SELECT account_id FROM book_deletion_balances WHERE carry_minor<>0);
END;

CREATE TRIGGER recurring_occurrence_delete_guard BEFORE DELETE ON recurring_occurrences
 WHEN OLD.status<>'pending'
  AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
   WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
  AND NOT EXISTS(SELECT 1 FROM recurring_rule_deletion_context ctx
   WHERE ctx.book_id=OLD.book_id AND ctx.rule_id=OLD.rule_id)
BEGIN SELECT RAISE(ABORT,'processed recurring occurrence must be kept'); END;

CREATE TRIGGER recurring_amount_segments_insert_guard BEFORE INSERT ON recurring_amount_segments
BEGIN
  SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM recurring_rules r
    WHERE r.id=NEW.rule_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL AND r.status<>'ended')
  THEN RAISE(ABORT,'RECURRING_RULE_NOT_FOUND') END;
END;

CREATE TRIGGER recurring_amount_segments_cleanup AFTER UPDATE OF deleted_at_ms ON recurring_rules
WHEN OLD.deleted_at_ms IS NULL AND NEW.deleted_at_ms IS NOT NULL
BEGIN
  DELETE FROM recurring_amount_segments WHERE rule_id=NEW.id AND book_id=NEW.book_id;
END;
