# 周期记账（V24–V27）

对应需求基线 `ledger-entry-enhancements-plan.md` 第 7 节。一条周期规则按周/月/年生成期次，可「到期待确认」或「到期自动补记」；由已保存账目一键创建模板，管理页集中确认、跳过、暂停与结束。

## 数据模型（schema v24）

- 表 `recurring_rules`：`name`（≤40 字符）、`freq`（weekly/monthly/yearly）、`anchor_local_date`（锚点日）、`auto_post`、`end_kind`（never/until_date/count）+ `end_local_date`/`end_count`、模板字段（`kind`、`amount_minor`、账户/对方账户、分类、转账用途、币种、`include_in_budget`、`include_in_assets`、`balance_mode`、`note`）、`status`（active/paused/ended）、软删列。索引 `(book_id,status,deleted_at_ms)`。
- 表 `recurring_rule_tags`：模板标签（不可 UPDATE，只能整组重建）。
- 表 `recurring_occurrences`：每规则每 `scheduled_local_date` 至多一条；`status`（pending/posted/skipped/failed）、`error_code`、`transaction_id`（posted 关联生成账目）、`actual_local_date`。索引按规则与账本 × 状态 × 计划日。
- 视图 `v_recurring_rule_overview` / `v_recurring_occurrences`：管理页与详情页读取（含 `pending_count`/`failed_count`/`posted_count`/`earliest_open_date`/`last_posted_date` 等派生列）。
- 触发器（`docs/database/schema-v24-recurring.sql`）：
  - 规则插入/更新守卫：名称非空、日期/次数合法、`end_*` 与 `end_kind` 一致、模板账户/分类/币种有效、转账须双方账户同币种（`RECURRING_COUNTER_CURRENCY`）、月末日锚点允许塌缩到月末。
  - 规则禁物理删除（`recurring_rule_no_hard_delete`）；标签不可 UPDATE。
  - 期次守卫：只允许 pending→posted/skipped/failed 与失败重试；posted 期次不可改删；规则结束/删除后禁新 pending。V26 起，删除规则时通过短时上下文表 `recurring_rule_deletion_context` 授权清除该规则全部期次（含已处理），无上下文时守卫行为不变（`verify_recurring_rule_deletion.py`）。
  - `book_physical_delete`：账本物理删除前校验无存活周期规则（`RECURRING_RULES_EXIST`）。
- 迁移链 …→23→24（`RecurringMigration`）→25（`InstallmentMigration`）→26（`RecurringRuleDeletionMigration`）；备份 manifest schema 26，接受 2..26。
- 2026-12-06：迁移链已合并为 V28 基线（`docs/database/schema.sql`），备份只接受 schema 28。`recurring_rules` 新增可空的 `merchant_id`（须同账本）、`merchant_name_snapshot`（1～100 字符）、`address_text`（1～200 字符），两个周期视图同步输出。规则读写、入账与编辑页尚未接入这三列，生成账目暂不带商户和地址。

## 展开契约

`domain/model/RecurringEntry.ets`：

- `recurringDatesFrom(spec, fromLocalDate, limit)`：自 `fromLocalDate`（含）起展开未来计划日。月/年频率按锚点日生成，短月塌缩到当月最后一天且**锚点不漂移**（31 日锚在 2 月生成 28/29 日，3 月回到 31 日）。
- `nextRecurringDates(spec, today, count)`：编辑页预览用。
- 期次生成上限：单规则存活 pending ≤ 24 个；自动补记单批 ≤ 30 条、逐条独立事务。

## 应用层

- `RecurringPoster`（`data/rdb/RecurringPoster.ets`）：期次入账。pending→posted 在**单事务**内完成（`RdbSession.forStore` 串行队列不可重入，事务体用 `writeRecord`/`writeInStore` 而非嵌套 `session.write`）；生成账目字段取自模板快照；posted 期次回写 `transaction_id` 与 `actual_local_date`。
- `LedgerWorkspace`：
  - `createRecurringRule(input, sourceTransactionId, firstPosted)`：创建规则；`firstPosted=true` 时以源交易作为首期（插入 posted 期次并绑定 `source_transaction_id`）。
  - `updateRecurringRule`：全量替换（标签 DELETE+重插）；编辑需先 `recurringRuleTags(ruleId)` 回传原标签。
  - `deleteRecurringRule`：先清除该规则全部期次（释放账目占用，支持「删后重建」：原账目可重新作为新规则首期来源），再软删规则；`setRuleStatus`（active/paused/ended）。
  - `syncRecurringOccurrences()`：首次首页加载后、页面从后台恢复、切换或归档回退账本时检查到期期次。首次同步在首屏加载后启动。自动模式每批最多 30 条，成功后刷新当前账本。
  - `openRecurringOccurrences` / `recurringOverview`：管理页数据。
  - `recurringSourceForTransaction`：详情页来源展示。
  - `confirmOccurrenceForUser(occurrenceId)`：确认入账。跨币种先 `quoteForOccurrence` 取官方汇率（`OfficialExchangeRates`，connect 10s/read 15s 超时、6h 缓存），缺价抛 `RECURRING_RATE_REQUIRED`；再走 `confirmRecurringOccurrence` 原子入账。
  - `skipOccurrence`：跳过单期。
- 错误码全集与映射：`recurringErrorText(code)`（`RecurringEntry.ets`）：`RECURRING_RATE_REQUIRED`、`RECURRING_ACCOUNT_CURRENCY`、`RECURRING_COUNTER_CURRENCY`、`RECURRING_CATEGORY_REQUIRED`、`RECURRING_RULE_TRANSFER_ACCOUNTS_REQUIRED`、`ACCOUNT_UNAVAILABLE`、`TAG_UNAVAILABLE`、`OCCURRENCE_ALREADY_PROCESSED`、`OCCURRENCE_NOT_SKIPPED`、`OCCURRENCE_NOT_FOUND`、`RECURRING_RULE_NOT_FOUND`、`RECURRING_RULE_DELETED`、`RECURRING_RULE_BOOK_MISMATCH`、`INVALID_RECURRING_RULE`、`LEDGER_BOOK_CHANGED`；未知码显示原码便于反馈。

## UI

- **创建入口**：账目详情页（支出/收入/转账，`canEdit` 且非周期生成）→ 右上更多 → 「设为周期」→ `RecurrenceEditPage`（create）。预填名称（分类名/转账用途）、频率默认每月、首期默认按源账日期推导的下一个计划日；可勾选「本次作为第一期」（锚定源账日期）。编辑器草稿流不可创建（需已保存 `txId`）。
- **编辑页**（`components/RecurrenceEditPage.ets`）：表单卡（名称/频率/首次计划日/未来三期预览/执行方式/结束方式）+ 模板摘要卡（类型/金额/账户 + 「分类、标签、备注与图片等不复制」提示）+ 编辑态生命周期卡（状态、暂停/恢复/结束/删除）。删除走原生确认框（`getPromptAction().showDialog`，复用 `calib_9`/`catmgmt_13`）。保存中拦截系统返回（`onRegisterBack`）。
- **管理页**（`components/RecurrenceManagePage.ets`，我的 → 周期记账，`LocalBackupPage` 入口行）：待确认期次卡（逐期「确认记账」／「跳过」／「调整本期」，失败期显示 `recurringErrorText` 原因，`workingId` 防并发）+ 启用中/已暂停/已结束规则卡（频率 `recurringFreqText`、金额、下次/已入账至、计数徽标）。空态 `mascot_ledger_empty`。
- **来源展示**：详情页页脚「来自周期「规则名」· 计划日」行（`recurring_source_text`），点击进入规则编辑。
- **路由**（`pages/Index.ets`）：`showRecurrenceManage`/`showRecurrenceEdit` 两级，管理页内可再下钻详情/规则编辑（Stack 叠层，返回顺序：编辑 > 详情 > 管理页）；保存后 toast + `loadLedger` 刷新。
- 多语言：`recurring_*` 87 键 × 6 语言（base/zh_HK/zh_TW/en_US/ja_JP/ko_KR）。

## 限制（V1）

- 由已保存账目创建；编辑器草稿流不支持（记一笔时不能直接设为周期）。
- 跨币种自动补记依赖官方汇率（ECB），无网/无价时期次置 failed 并给原因，可重试；确认入账时缺价则阻断（`RECURRING_RATE_REQUIRED`）。
- 转账模板要求两账户同币种（异币对抛 `RECURRING_COUNTER_CURRENCY`）。
- `balance_mode` 模板已存储，但生成账目固定按 `apply` 入账。
- 到期日和自动入账时间使用规则保存的时区。设备切换时区不会把规则的到期日换成设备当天。单期期次的实际记账日推迟到未来时，自动补记等到该日。
- 月末塌缩锚点不漂移，但 `count` 结束方式的实际末次日期可能落在短月最后一天。

## 单期调整复验（2026-12-01）

待确认或失败期次可在短 Sheet 单独调整金额、实际记账日期和同币种付款账户。原计划日和规则模板继续作为期次身份和后续期次的来源。选择「沿用规则账户」会清除单期账户覆盖项。写入检查期次版本和账户可用性，确认入账核对准备报价时的版本。外币报价按实际日期或计划日期请求，单期调整金额或日期后按新报价计算。

首页已接后台返回同步。主机验证覆盖恢复回调、重复触发、换账本后的迟到结果、跨时区日界线、夏令时和半小时时区。

## 从指定期次起改金额（V27）

- 在周期规则编辑页打开「从指定期次起改金额」。选中一个日期后，显示该日或之后最早符合规则的计划期次。填写新金额后可预览生效前一期及生效后的计划金额。已有后续生效段从各自日期继续生效，保存同一生效期会更新该段。
- 以原计划日选取金额。单期手动金额仍优先，手调日期、账户保留。已入账的交易和跳过状态保持原样，待确认、失败和未来生成的期次读取对应的默认金额。跨币种用该期实际记账日的报价计算本位币。
- 金额保存与规则版本校验、受影响期次的版本更新放在同一事务。已开始的旧确认或报价需要重新读取。规则身份、期序和已关联交易不变。
- V26 升级新增生效段、索引、约束和读取视图，不回填历史数据。升级前保留 V26 副本，失败回滚事务。备份包含生效段，旧备份在候选库中升级后才允许恢复。删除规则或账本时清理其生效段。
