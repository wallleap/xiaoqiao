# V28 字段字典（生成文件）

依据 [schema.sql](schema.sql) 生成；不要手动维护重复字段定义。

生成命令：`python3 docs/database/render_reference.py`。这仅执行纯内存SQLite，不操作应用数据库。

金额`*_minor`为精确整数最小单位；时间戳`*_ms`为毫秒；JSON字段由域层按版本解析，DDL不依赖JSON1。

外键列下方逐列列出引用；多列联合外键必须结合SQL整体阅读。CHECK、触发器和唯一索引以SQL为准。

## account_movements

账户本币实际收付；来源只能是账目或余额调整之一。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| account_id | TEXT | 是 | — | accounts.id |
| currency_id | TEXT | 是 | — | accounts.currency_id |
| transaction_id | TEXT | 否 | — | transactions.id |
| adjustment_id | TEXT | 否 | — | balance_adjustments.id |
| leg | TEXT | 是 | — | — |
| delta_minor | INTEGER | 是 | — | — |
| occurred_at_ms | INTEGER | 是 | — | — |

## account_reconciliations

账户对账勾选记录，来源为账目、回款或预付款资金事件之一。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| account_id | TEXT | 是 | — | accounts.id |
| book_id | TEXT | 是 | — | books.id |
| source_kind | TEXT | 是 | — | — |
| transaction_id | TEXT | 否 | — | transactions.id |
| recovery_id | TEXT | 否 | — | expense_recoveries.id |
| prepaid_event_id | TEXT | 否 | — | prepaid_events.id |
| side | TEXT | 是 | — | — |
| bank_posted_date | TEXT | 否 | — | — |
| status | TEXT | 是 | — | — |
| reconciled_amount_minor | INTEGER | 是 | — | — |
| currency_id | TEXT | 是 | — | currencies.id |
| reconciled_at_ms | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## accounts

全局资金账户；不保存裸balance字段。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| name | TEXT | 是 | — | — |
| kind | TEXT | 是 | — | — |
| currency_id | TEXT | 是 | — | currencies.id |
| brand | TEXT | 否 | — | — |
| icon_key | TEXT | 否 | — | — |
| icon_variant | TEXT | 否 | — | — |
| brand_color | TEXT | 否 | — | — |
| include_in_net_assets | INTEGER | 是 | 1 | — |
| sort_order | INTEGER | 是 | 0 | — |
| archived_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| account_type | TEXT | 是 | 'other_asset' | — |
| issuer_key | TEXT | 是 | '' | — |
| card_tail | TEXT | 是 | '' | — |
| note | TEXT | 是 | '' | — |
| credit_limit_minor | INTEGER | 是 | 0 | — |
| bill_day | INTEGER | 是 | 0 | — |
| due_day | INTEGER | 是 | 0 | — |
| next_due_date_ms | INTEGER | 是 | 0 | — |
| next_due_minor | INTEGER | 是 | 0 | — |

## attachments

不可变图片文件元信息；数据库不保存图片原件。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| content_sha256 | TEXT | 是 | — | — |
| relative_path | TEXT | 是 | — | — |
| mime_type | TEXT | 是 | — | — |
| byte_size | INTEGER | 是 | — | — |
| original_name | TEXT | 否 | — | — |
| width | INTEGER | 否 | — | — |
| height | INTEGER | 否 | — | — |
| state | TEXT | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## balance_adjustments

初始余额、校准及补偿调整；发布后不可改写。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| account_id | TEXT | 是 | — | accounts.id |
| kind | TEXT | 是 | — | — |
| before_minor | INTEGER | 是 | — | — |
| after_minor | INTEGER | 是 | — | — |
| delta_minor | INTEGER | 是 | — | — |
| reversal_of_id | TEXT | 否 | — | balance_adjustments.id |
| reason | TEXT | 是 | — | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| posting_state | TEXT | 是 | 'draft' | — |

## book_deletion_balances

账本物理删除时的账户余额证明与结转额（事务内临时表）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| account_id（主键） | TEXT | 是 | — | accounts.id |
| currency_id | TEXT | 是 | — | currencies.id |
| expected_minor | INTEGER | 是 | — | — |
| carry_minor | INTEGER | 是 | — | — |
| adjustment_id | TEXT | 是 | — | — |

## book_deletion_context

账本物理删除上下文，仅在删除事务内存在一行。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | INTEGER | 是 | — | — |
| book_id | TEXT | 是 | — | — |
| revision | INTEGER | 是 | — | — |
| backup_uri | TEXT | 是 | — | — |
| occurred_at_ms | INTEGER | 是 | — | — |

## book_deletion_files

账本删除后待清理的资源文件路径。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| relative_path（主键） | TEXT | 是 | — | — |

## book_deletion_merchants

账本删除时候选清理的商户。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |

## book_deletion_resources

账本删除时收集的资源路径。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| relative_path（主键） | TEXT | 是 | — | — |

## books

账本及固定的统计本位币。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| name | TEXT | 是 | — | — |
| base_currency_id | TEXT | 是 | — | currencies.id |
| timezone | TEXT | 是 | — | — |
| icon_key | TEXT | 否 | — | — |
| sort_order | INTEGER | 是 | 0 | — |
| archived_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| cover_palette | TEXT | 是 | 'butter' | — |
| cover_icon | TEXT | 是 | 'lucide_notebook_text1' | — |
| month_start_day | INTEGER | 是 | 1 | — |
| transaction_colors_json | TEXT | 否 | — | — |

## budget_lines

分类预算额度（含创建/更新时间与修订号），祖先汇总不用于相加得到总预算使用额。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| budget_id | TEXT | 是 | — | budgets.id |
| book_id | TEXT | 是 | — | categories.book_id, budgets.book_id |
| category_id | TEXT | 是 | — | categories.id |
| category_kind | TEXT | 是 | 'expense' | categories.kind |
| amount_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |

## budget_nature_lines

按消费性质分配的月预算额度。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| budget_id | TEXT | 是 | — | budgets.id |
| book_id | TEXT | 是 | — | budgets.book_id |
| spending_nature_id | TEXT | 是 | — | spending_natures.id |
| amount_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |

## budgets

账本、币种与左闭右开日期区间的预算。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | books.id |
| currency_id | TEXT | 是 | — | currencies.id |
| period_start_date | TEXT | 是 | — | — |
| period_end_date_exclusive | TEXT | 是 | — | — |
| total_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## categories

账本内收入/支出分类树；父节点也能记账。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | categories.book_id, books.id |
| kind | TEXT | 是 | — | categories.kind |
| parent_id | TEXT | 否 | — | categories.id |
| name | TEXT | 是 | — | — |
| name_key | TEXT | 是 | — | — |
| icon_key | TEXT | 否 | — | — |
| sort_order | INTEGER | 是 | 0 | — |
| archived_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## category_delete_balance_proof

分类删除时的账户余额证明（事务内临时表）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| account_id（主键） | TEXT | 是 | — | — |
| balance_minor | INTEGER | 否 | — | — |

## category_delete_tx_proof

分类删除时的交易金额证明（事务内临时表）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| paid_minor | INTEGER | 否 | — | — |
| book_minor | INTEGER | 否 | — | — |
| revision | INTEGER | 否 | — | — |

## category_history

已删除分类的完整路径快照，供历史账目显示。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | category_references.id |
| book_id | TEXT | 是 | — | category_references.book_id, books.id |
| kind | TEXT | 是 | — | category_references.kind |
| name | TEXT | 是 | — | — |
| icon_key | TEXT | 是 | — | — |
| path | TEXT | 是 | — | — |
| root_id | TEXT | 是 | — | — |
| root_name | TEXT | 是 | — | — |
| root_icon | TEXT | 是 | — | — |
| deleted_at_ms | INTEGER | 是 | — | — |

## category_history_nodes

已删除分类快照中的祖先节点。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| snapshot_id（主键） | TEXT | 是 | — | category_history.id |
| node_id（主键） | TEXT | 是 | — | — |
| parent_id | TEXT | 否 | — | — |
| name | TEXT | 是 | — | — |
| icon_key | TEXT | 是 | — | — |
| depth | INTEGER | 是 | — | — |

## category_references

账目可引用的分类键（含已删除分类的历史快照）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | books.id |
| kind | TEXT | 是 | — | — |

## currencies

版本化币种定义，历史精度不可原地修改。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| code | TEXT | 是 | — | — |
| numeric_code | TEXT | 否 | — | — |
| name | TEXT | 是 | — | — |
| symbol | TEXT | 是 | — | — |
| minor_unit | INTEGER | 是 | — | — |
| valid_from | TEXT | 是 | — | — |
| valid_to | TEXT | 否 | — | — |
| source_version | TEXT | 是 | — | — |
| is_enabled | INTEGER | 是 | 1 | — |

## db_meta

数据集标识与元信息；初始化由后续迁移器写入。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| key（主键） | TEXT | 是 | — | — |
| value | TEXT | 是 | — | — |

## expense_category_lines

支出拆分到多个分类的明细行。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| transaction_id | TEXT | 是 | — | transactions.id |
| book_id | TEXT | 是 | — | categories.book_id, transactions.book_id, books.id |
| category_id | TEXT | 是 | — | categories.id |
| category_kind | TEXT | 是 | 'expense' | categories.kind |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| sort_order | INTEGER | 是 | 0 | — |
| note | TEXT | 是 | '' | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |

## expense_line_check

支出拆分写事务末尾的跨行封口检查。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id | INTEGER | 否 | — | — |

## expense_recoveries

支出关联的报销/退款回款。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| transaction_id | TEXT | 是 | — | transactions.id |
| book_id | TEXT | 是 | — | books.id |
| kind | TEXT | 是 | — | — |
| amount_minor | INTEGER | 是 | — | — |
| account_id | TEXT | 否 | — | accounts.id |
| balance_mode | TEXT | 是 | 'apply' | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| local_date | TEXT | 是 | — | — |
| offset_minutes | INTEGER | 是 | — | — |
| note | TEXT | 是 | '' | — |
| import_batch_id | TEXT | 否 | — | import_rows.batch_id, import_batches.id |
| source_record_id | TEXT | 否 | — | — |
| import_row_id | TEXT | 否 | — | import_rows.id |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| book_minor | INTEGER | 否 | — | — |
| account_minor | INTEGER | 否 | — | — |
| account_currency_id | TEXT | 否 | — | currencies.id |
| fx_snapshot | TEXT | 是 | '' | — |

## expense_recovery_allocations

回款在拆分明细行上的分配。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| recovery_id | TEXT | 是 | — | expense_recoveries.id |
| line_id | TEXT | 是 | — | expense_category_lines.id |
| book_id | TEXT | 是 | — | expense_category_lines.book_id, expense_recoveries.book_id, books.id |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |

## expense_share_allocations

分摊成员在拆分明细行上的分配。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| member_id | TEXT | 是 | — | expense_share_members.id |
| line_id | TEXT | 否 | — | expense_category_lines.id |
| book_id | TEXT | 是 | — | expense_category_lines.book_id, expense_share_members.book_id, books.id |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |

## expense_share_check

分摊写事务末尾的跨行封口检查。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id | INTEGER | 否 | — | — |

## expense_share_members

一笔支出的分摊成员及应摊金额。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| transaction_id | TEXT | 是 | — | transactions.id |
| book_id | TEXT | 是 | — | transactions.book_id, books.id |
| name | TEXT | 是 | — | — |
| is_self | INTEGER | 是 | — | — |
| share_minor | INTEGER | 是 | — | — |
| book_share_minor | INTEGER | 是 | — | — |
| sort_order | INTEGER | 是 | 0 | — |
| note | TEXT | 是 | '' | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |

## expense_share_refund_allocations

退款在分摊成员上的分配。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| recovery_id | TEXT | 是 | — | expense_recoveries.id |
| member_id | TEXT | 是 | — | expense_share_members.id |
| book_id | TEXT | 是 | — | expense_share_members.book_id, expense_recoveries.book_id, books.id |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |

## expense_share_settlements

分摊成员的收款/还款结算。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| member_id | TEXT | 是 | — | expense_share_members.id |
| transaction_id | TEXT | 是 | — | transactions.id |
| book_id | TEXT | 是 | — | transactions.book_id, expense_share_members.book_id, books.id |
| direction | TEXT | 是 | — | — |
| account_id | TEXT | 是 | — | accounts.id |
| currency_id | TEXT | 是 | — | accounts.currency_id, currencies.id |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| local_date | TEXT | 是 | — | — |
| note | TEXT | 是 | '' | — |
| version | INTEGER | 是 | 1 | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## fx_quotes

追加保存的参考报价，不能覆盖历史账目快照。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| from_currency_id | TEXT | 是 | — | currencies.id |
| to_currency_id | TEXT | 是 | — | currencies.id |
| rate_decimal | TEXT | 是 | — | — |
| provider | TEXT | 是 | — | — |
| quoted_at_ms | INTEGER | 是 | — | — |
| fetched_at_ms | INTEGER | 是 | — | — |

## fx_snapshots

本笔账本折算或具体账户结算的金额对及汇率依据。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| transaction_id | TEXT | 是 | — | account_movements.transaction_id, transactions.id |
| account_movement_id | TEXT | 否 | — | account_movements.id |
| role | TEXT | 是 | — | — |
| from_currency_id | TEXT | 是 | — | currencies.id |
| to_currency_id | TEXT | 是 | — | currencies.id |
| from_minor | INTEGER | 是 | — | — |
| to_minor | INTEGER | 是 | — | — |
| rate_decimal | TEXT | 是 | — | — |
| rate_source | TEXT | 是 | — | — |
| rate_time_ms | INTEGER | 是 | — | — |
| rounding_mode | TEXT | 是 | — | — |
| calculation_version | INTEGER | 是 | — | — |

## fx_transfer_details

跨币种或部分转账的本金、手续费与到账明细。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| transaction_id（主键） | TEXT | 是 | — | transactions.id |
| purpose | TEXT | 是 | 'transfer' | — |
| currency_id | TEXT | 是 | — | accounts.currency_id, currencies.id |
| from_account_id | TEXT | 否 | — | accounts.id |
| to_account_id | TEXT | 否 | — | accounts.id |
| to_currency_id | TEXT | 是 | — | accounts.currency_id, currencies.id |
| principal_minor | INTEGER | 是 | — | — |
| book_fee_minor | INTEGER | 是 | — | — |
| out_minor | INTEGER | 是 | — | — |
| in_minor | INTEGER | 是 | — | — |
| fee_minor | INTEGER | 是 | 0 | — |
| coupon_minor | INTEGER | 是 | 0 | — |
| fee_in_expense | INTEGER | 是 | 1 | — |
| fee_in_budget | INTEGER | 是 | 1 | — |

## import_batches

导入确认、计数和提交状态；默认preserve。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | books.id |
| file_sha256 | TEXT | 是 | — | — |
| file_name | TEXT | 是 | — | — |
| sheet_name | TEXT | 否 | — | — |
| header_row | INTEGER | 是 | — | — |
| encoding | TEXT | 否 | — | — |
| delimiter | TEXT | 否 | — | — |
| profile_snapshot_json | TEXT | 是 | — | — |
| balance_mode | TEXT | 是 | 'preserve' | — |
| status | TEXT | 是 | 'staged' | — |
| total_count | INTEGER | 是 | — | — |
| selected_count | INTEGER | 是 | 0 | — |
| skipped_count | INTEGER | 是 | 0 | — |
| confirmed_at_ms | INTEGER | 否 | — | — |
| committed_at_ms | INTEGER | 否 | — | — |
| error_code | TEXT | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |

## import_profiles

解析与映射配置，不存更新余额的隐含默认。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| name | TEXT | 是 | — | — |
| source_kind | TEXT | 是 | — | — |
| profile_version | INTEGER | 是 | — | — |
| parse_options_json | TEXT | 是 | — | — |
| column_mapping_json | TEXT | 是 | — | — |
| value_mapping_json | TEXT | 是 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| book_id | TEXT | 否 | — | books.id |

## import_rows

导入暂存行；交易反查使用transactions.import_row_id。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| batch_id | TEXT | 是 | — | import_batches.id |
| sheet_name | TEXT | 是 | '' | — |
| row_number | INTEGER | 是 | — | — |
| raw_json | TEXT | 是 | — | — |
| normalized_json | TEXT | 否 | — | — |
| validation_status | TEXT | 是 | 'pending' | — |
| issue_codes_json | TEXT | 是 | '[]' | — |
| duplicate_candidate_ids_json | TEXT | 是 | '[]' | — |
| selected | INTEGER | 是 | 0 | — |

## imported_balance_snapshots

导入的历史余额快照，不改变当前余额。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| account_id | TEXT | 是 | — | accounts.id |
| currency_id | TEXT | 是 | — | accounts.currency_id |
| after_minor | INTEGER | 是 | — | — |
| raw_amount | TEXT | 是 | — | — |
| note | TEXT | 是 | '' | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| occurred_local_date | TEXT | 是 | — | — |
| occurred_offset_minutes | INTEGER | 是 | — | — |
| import_row_id | TEXT | 否 | — | import_rows.id |

## installment_check

分期写事务末尾的跨行封口检查。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id | INTEGER | 否 | — | — |

## installment_payment_allocations

还款在分期期次上的本金分配。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| plan_id | TEXT | 是 | — | installment_plans.id |
| period_id | TEXT | 是 | — | installment_periods.id |
| book_id | TEXT | 是 | — | transactions.book_id, installment_periods.book_id, installment_plans.book_id, books.id |
| repayment_transaction_id | TEXT | 是 | — | transactions.id |
| allocated_principal_minor | INTEGER | 是 | — | — |
| operation_id | TEXT | 是 | — | — |
| note | TEXT | 是 | '' | — |
| created_at_ms | INTEGER | 是 | — | — |

## installment_periods

分期计划的各期应还本金与手续费。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| plan_id | TEXT | 是 | — | installment_plans.id |
| book_id | TEXT | 是 | — | installment_plans.book_id, books.id |
| period_index | INTEGER | 是 | — | — |
| due_local_date | TEXT | 是 | — | — |
| principal_minor | INTEGER | 是 | — | — |
| planned_fee_minor | INTEGER | 是 | 0 | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## installment_plans

信用卡等账户的分期计划。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | transactions.book_id, books.id |
| source_transaction_id | TEXT | 是 | — | transactions.id |
| account_id | TEXT | 是 | — | accounts.id |
| currency_id | TEXT | 是 | — | accounts.currency_id, currencies.id |
| principal_minor | INTEGER | 是 | — | — |
| total_periods | INTEGER | 是 | — | — |
| first_due_local_date | TEXT | 是 | — | — |
| fee_mode | TEXT | 是 | — | — |
| fee_minor | INTEGER | 否 | — | — |
| status | TEXT | 是 | 'active' | — |
| closed_at_ms | INTEGER | 否 | — | — |
| adjustment_note | TEXT | 是 | '' | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## merchants

账本内商户字典，交易独立保存名称和地址快照。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| name | TEXT | 是 | — | — |
| normalized_name | TEXT | 是 | — | — |
| default_address | TEXT | 否 | — | — |
| archived_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| book_id | TEXT | 否 | — | books.id |

## prepaid_allocations

预付款消费/退款在资金事件上的分配。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| event_id（主键） | TEXT | 是 | — | prepaid_events.id |
| fund_id（主键） | TEXT | 是 | — | prepaid_events.id |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |

## prepaid_cleanup_balances

空预付款项目清理时的余额证明（事务内临时表）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| account_id（主键） | TEXT | 是 | — | — |
| balance_minor | INTEGER | 是 | — | — |

## prepaid_cleanup_context

空预付款项目清理上下文。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | INTEGER | 是 | — | — |
| project_id | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | — |
| revision | INTEGER | 是 | — | — |

## prepaid_cleanup_resources

预付款清理时收集的资源路径。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| relative_path（主键） | TEXT | 是 | — | — |

## prepaid_cleanup_transactions

预付款清理时待删除的关联账目。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |

## prepaid_event_attachments

预付款事件的图片附件。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| event_id（主键） | TEXT | 是 | — | prepaid_events.id |
| attachment_id（主键） | TEXT | 是 | — | attachments.id |
| sort_order | INTEGER | 是 | 0 | — |

## prepaid_events

预付款充值、消费、退款等事件。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| project_id | TEXT | 是 | — | prepaid_projects.id |
| sequence_no | INTEGER | 是 | — | — |
| kind | TEXT | 是 | — | — |
| amount_minor | INTEGER | 是 | — | — |
| book_minor | INTEGER | 是 | — | — |
| account_id | TEXT | 否 | — | accounts.id |
| account_currency_id | TEXT | 是 | — | accounts.currency_id, currencies.id |
| cash_minor | INTEGER | 是 | 0 | — |
| cash_book_minor | INTEGER | 是 | 0 | — |
| quote_json | TEXT | 是 | '{}' | — |
| transaction_id | TEXT | 否 | — | transactions.id |
| local_date | TEXT | 是 | — | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| offset_minutes | INTEGER | 是 | — | — |
| note | TEXT | 是 | '' | — |
| posting_state | TEXT | 是 | 'draft' | — |
| created_at_ms | INTEGER | 是 | — | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## prepaid_projects

预付卡/会员等预付款项目。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | books.id |
| name | TEXT | 是 | — | — |
| merchant | TEXT | 是 | '' | — |
| currency_id | TEXT | 是 | — | currencies.id |
| expiry_date | TEXT | 是 | '' | — |
| note | TEXT | 是 | '' | — |
| include_in_net_assets | INTEGER | 是 | 1 | — |
| revision | INTEGER | 是 | 1 | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |

## recurring_amount_segments

周期规则按生效日调整的金额段。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| rule_id（主键） | TEXT | 是 | — | recurring_rules.id |
| book_id | TEXT | 是 | — | recurring_rules.book_id |
| effective_local_date（主键） | TEXT | 是 | — | — |
| amount_minor | INTEGER | 是 | — | — |

## recurring_check

周期规则写事务末尾的跨行封口检查。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id | INTEGER | 否 | — | — |

## recurring_occurrences

周期规则展开的各期次及处理状态。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| rule_id | TEXT | 是 | — | recurring_rules.id |
| book_id | TEXT | 是 | — | transactions.book_id, recurring_rules.book_id, books.id |
| scheduled_local_date | TEXT | 是 | — | — |
| amount_minor | INTEGER | 否 | — | — |
| actual_local_date | TEXT | 否 | — | — |
| account_id | TEXT | 否 | — | — |
| status | TEXT | 是 | 'pending' | — |
| transaction_id | TEXT | 否 | — | transactions.id |
| error_code | TEXT | 否 | — | — |
| processed_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |

## recurring_rule_deletion_context

周期规则删除上下文。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| book_id（主键） | TEXT | 是 | — | — |
| rule_id（主键） | TEXT | 是 | — | — |

## recurring_rule_tags

周期规则模板标签。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| rule_id（主键） | TEXT | 是 | — | recurring_rules.id |
| tag_id（主键） | TEXT | 是 | — | tags.id |
| book_id | TEXT | 是 | — | tags.book_id, recurring_rules.book_id, books.id |

## recurring_rules

周期记账规则模板；可选保存商户、商户名称快照与地址，供生成账目使用。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | transactions.book_id, books.id |
| name | TEXT | 是 | — | — |
| kind | TEXT | 是 | — | — |
| category_id | TEXT | 否 | — | — |
| currency_id | TEXT | 是 | — | currencies.id |
| paid_minor | INTEGER | 是 | — | — |
| book_currency_id | TEXT | 是 | — | currencies.id |
| book_minor | INTEGER | 否 | — | — |
| account_id | TEXT | 否 | — | — |
| counter_account_id | TEXT | 否 | — | — |
| spending_nature_id | TEXT | 否 | — | — |
| include_in_budget | INTEGER | 是 | 0 | — |
| include_in_assets | INTEGER | 是 | 1 | — |
| balance_mode | TEXT | 是 | 'apply' | — |
| note | TEXT | 是 | '' | — |
| merchant_id | TEXT | 否 | — | merchants.id |
| merchant_name_snapshot | TEXT | 否 | — | — |
| address_text | TEXT | 否 | — | — |
| freq | TEXT | 是 | — | — |
| anchor_local_date | TEXT | 是 | — | — |
| timezone_id | TEXT | 是 | — | — |
| auto_post | INTEGER | 是 | 0 | — |
| end_kind | TEXT | 是 | 'never' | — |
| end_local_date | TEXT | 否 | — | — |
| end_count | INTEGER | 否 | — | — |
| status | TEXT | 是 | 'active' | — |
| source_transaction_id | TEXT | 否 | — | transactions.id |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |

## schema_migrations

已完成迁移版本、校验和及时间。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| version（主键） | INTEGER | 是 | — | — |
| checksum | TEXT | 是 | — | — |
| applied_at_ms | INTEGER | 是 | — | — |

## spending_natures

账本内消费性质（生存保障、体验享受等）。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| name | TEXT | 是 | — | — |
| name_key | TEXT | 是 | — | — |
| color_token | TEXT | 是 | — | — |
| built_in | INTEGER | 是 | 0 | — |
| sort_order | INTEGER | 是 | 0 | — |
| archived_at_ms | INTEGER | 否 | — | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| custom_color | TEXT | 否 | — | — |
| book_id | TEXT | 否 | — | books.id |

## tags

账本内标签；group_name为可选分组名，空串表示未分组。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | books.id |
| name | TEXT | 是 | — | — |
| name_key | TEXT | 是 | — | — |
| color_token | TEXT | 否 | — | — |
| sort_order | INTEGER | 是 | 0 | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| group_name | TEXT | 是 | '' | — |

## transaction_attachments

图片与账目的多对多关联、顺序和说明。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| transaction_id（主键） | TEXT | 是 | — | transactions.id |
| attachment_id（主键） | TEXT | 是 | — | attachments.id |
| sort_order | INTEGER | 是 | — | — |
| caption | TEXT | 否 | — | — |

## transaction_tags

同账本标签关联。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| transaction_id（主键） | TEXT | 是 | — | transactions.id |
| tag_id（主键） | TEXT | 是 | — | tags.id |
| book_id | TEXT | 是 | — | tags.book_id, transactions.book_id |

## transactions

用户账目；draft仅供原子写入过程使用，posted才可能进入业务视图。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| id（主键） | TEXT | 是 | — | — |
| book_id | TEXT | 是 | — | import_batches.book_id, category_references.book_id, books.id |
| kind | TEXT | 是 | — | category_references.kind |
| group_id | TEXT | 否 | — | — |
| category_id | TEXT | 否 | — | category_references.id |
| currency_id | TEXT | 是 | — | currencies.id |
| gross_minor | INTEGER | 是 | — | — |
| discount_minor | INTEGER | 是 | 0 | — |
| paid_minor | INTEGER | 是 | — | — |
| book_currency_id | TEXT | 是 | — | currencies.id |
| book_minor | INTEGER | 否 | — | — |
| include_in_budget | INTEGER | 是 | 0 | — |
| include_in_assets | INTEGER | 是 | 1 | — |
| balance_mode | TEXT | 是 | 'apply' | import_batches.balance_mode |
| reimbursement_status | TEXT | 是 | 'none' | — |
| merchant_id | TEXT | 否 | — | merchants.id |
| merchant_name_snapshot | TEXT | 否 | — | — |
| address_text | TEXT | 否 | — | — |
| latitude_e6 | INTEGER | 否 | — | — |
| longitude_e6 | INTEGER | 否 | — | — |
| note | TEXT | 是 | '' | — |
| import_batch_id | TEXT | 否 | — | import_batches.id, import_rows.batch_id |
| import_row_id | TEXT | 否 | — | import_rows.id |
| source_provider | TEXT | 否 | — | — |
| source_namespace | TEXT | 否 | — | — |
| source_record_id | TEXT | 否 | — | — |
| source_fingerprint | TEXT | 否 | — | — |
| duplicate_override | INTEGER | 是 | 0 | — |
| occurred_at_ms | INTEGER | 是 | — | — |
| occurred_local_date | TEXT | 是 | — | — |
| occurred_timezone | TEXT | 是 | — | — |
| occurred_offset_minutes | INTEGER | 是 | — | — |
| posting_state | TEXT | 是 | 'draft' | — |
| created_at_ms | INTEGER | 是 | — | — |
| updated_at_ms | INTEGER | 是 | — | — |
| revision | INTEGER | 是 | 1 | — |
| deleted_at_ms | INTEGER | 否 | — | — |
| spending_nature_id | TEXT | 否 | — | spending_natures.id |
| expected_reimbursement_minor | INTEGER | 否 | — | — |
| voucher_type | TEXT | 是 | 'unspecified' | — |
| voucher_number | TEXT | 是 | '' | — |

## transfer_details

同币种转账的转出/转入账户与手续费明细。

| 字段 | 类型 | 必填 | 默认 | 外键 |
| --- | --- | --- | --- | --- |
| transaction_id（主键） | TEXT | 是 | — | transactions.id |
| purpose | TEXT | 是 | 'transfer' | — |
| currency_id | TEXT | 是 | 'CNY' | accounts.currency_id, accounts.currency_id |
| from_account_id | TEXT | 是 | — | accounts.id |
| to_account_id | TEXT | 是 | — | accounts.id |
| out_minor | INTEGER | 是 | — | — |
| in_minor | INTEGER | 是 | — | — |
| fee_minor | INTEGER | 是 | 0 | — |
| coupon_minor | INTEGER | 是 | 0 | — |
| fee_in_expense | INTEGER | 是 | 1 | — |
| fee_in_budget | INTEGER | 是 | 1 | — |

## 派生视图

| 视图 | 含义 |
| --- | --- |
| category_closure | 递归计算分类祖先/后代及depth，含自身；只有parent_id一套真相。 |
| v_posted_transactions | 已发布、未删除且所属导入批次已提交的可见账目。 |
| v_effective_movements | 计入资产且apply的可见交易资金变动，加已发布余额调整。 |
| v_account_balances | 全局账户各自币种下的余额，包含已归档但未删除账户。 |
| v_book_totals | 按账本/本位币汇总收支，转账本金不计收支。 |
| v_budget_usage | 按直接账目累计预算支出，不累加父子分类行。 |
| v_budget_line_usage | 单个分类额度包含后代支出的使用额。 |
| v_net_assets_by_currency | 仅累计账户级计入总资产的账户，按币种分组，不做隐含跨币换算。 |
