# 拆分类支出（V22 / 第 3A 期）

对应需求基线 `ledger-entry-enhancements-plan.md` 第 5 节。一笔支出可拆分到多个分类，每行含分类、金额、行备注；退款可精确退到行。

## 数据模型（schema v22）

- 表 `expense_lines`：`line_id`、`transaction_id`、`book_id`、`category_id`、`amount_minor`、`book_minor`、`note`、`sort_order`、`created_at`。主键 `(book_id, line_id)`；`line_id = transaction_id || '#' || sort_order`。
- 视图 `v_expense_flow_lines`：每笔支出必有行——显式行来自 `expense_lines`；无显式行的支出合成一行隐式行（`line_id IS NULL`，分类=父交易分类），保证按行归集完备。
- 触发器（`docs/database/schema-v22-expense-lines.sql`，18 条语句）：
  - 行守卫：父交易必须存在且为支出、分类未删、`amount_minor <= paid_minor`、同交易分类唯一（`EXPENSE_LINE_EXCEEDS_PAID` / `EXPENSE_LINE_CATEGORY_MISMATCH`）。
  - `transaction_publish`：`kind='expense'` 发布时校验行合计 == `paid_minor`，不等则拒绝（`EXPENSE_LINE_SUM_MISMATCH`）。
  - 行结构冻结：父交易存在回款分配（`expense_recovery_allocations`）时禁增删改行（`EXPENSE_LINE_RECOVERY_CONFLICT`）。
  - 删除级联：软删交易/分类清理对应行；分配行不可变（编辑 = 删 + 重插）。
- 回款表 `expense_recoveries` 增 `allocation_pending` 列：退款须完整分配到行才可落库（`RECOVERY_ALLOCATION_INCOMPLETE` / `RECOVERY_ALLOCATION_PENDING`）。
- 迁移链 …→21→22；备份版本 2..22 兼容。余额断言用增量非绝对值。

## 应用层契约

- `ExpenseCommand.categoryLines`：`undefined` = 不改行；`[]` = 清除；数组 = 整套替换（每行分类唯一、金额 > 0、合计 == `paid`；本位币按比例累计取整）。
- `RecoveryCommand.lineAllocations`：显式分配（每行不超剩余可退、合计 == 退款额）；未下发时由仓库 `defaultAllocations` 兜底。`bookMinor` 由面板按仓库同式公式锚定。
- SQLite `RAISE` 错误经 `error.message.includes` 映射为业务错误码（`EXPENSE_LINE_*`、`ALLOCATION_*`、`RECOVERY_ALLOCATION_*`）。
- 模型：`domain/model/ExpenseLine.ets`（`ExpenseLine` / `ExpenseLineInput`）；`EntryDetail.expenseLines`；`ExpenseRecovery.lineAllocations?`。

## UI

- **编辑器**（`ExpenseEditor.ets`）：全高拆分 Sheet（`bindSheet $$this.showSplit` + HdsNavigation MODAL）；每行「分类 + 金额 + 移除」+ 行备注，上限 20 行；实时显示已分配/未分配；「完成」仅合计 == 实付时可用。入口：分类卡片标题行「管理分类」左侧的「拆分」文字按钮（任何分类均可进入，子分类 Sheet 不再放入口）+ 已拆分时的分类卡片摘要（「食品 等」）；仅支出、非预付、非转账可用。编辑已有回款的账目时行结构锁定（`splitLocked()`），保存不下发 `categoryLines`，改金额由 `SUM_MISMATCH` 拦截并提示重排。
- **退款面板**（`ExpenseRecoveryPanel.ets`）：拆分父交易显示「退款来自哪些分类」；金额草稿变化按剩余可退比例自动预填，用户手改后停止联动，「全部剩余」恢复联动；单行不超剩余、合计必须等于退款额；`bookMinor` 锚定保证 seal 合计精确。
- **账目列表**（`LedgerOverview.presentEntry` / `Index` / `BillDetailsPage` / `LedgerSearchPage`）：明细行 ≥ 2 时标题显示「主分类等 N 类」（`ledger_split_title`）并加「拆分」徽标；首页快照经 `LEDGER_FEATURE_COLUMNS` 读取 `split_line_count` 与行分类名（本地筛选可命中），搜索／流水投影追加 `split_line_count`（第 30 列，待报销金额顺延到第 31 列），`search_text` 拼入行分类名，按非主分类也能搜到。
- **小票详情**（`EntryDetailPage.ets`）：分类路径后显示「分类明细」（每行分类名 + 说明 + 原金额；有退款附已退款 / 净额）。
- **统计**（`RdbStatisticsRepository.ets` / `StatisticsPage.ets`）：`rawEntries` 按 `v_expense_flow_lines` 显式行展开——每行 `id = transactionId#sortOrder`（ForEach key 唯一）、分类归到行分类、本位币按行拆分；`StatisticsEntry.transactionId` 指回原交易用于打开详情。隐式行不展开（等价父交易行）。总额、预算（按 natureId）、标签金额合计均不变；标签条数按行计（同一拆分交易多行计多条）。

## 已知限制

- 导入（CSV/XLSX）不创建拆分行；导入的支出走隐式行。
- 回款行在统计中仍按父交易分类归因（负数冲减父分类），不按行分摊。
- 导出未新增拆分明细列（可选项未实施）。
- 统计页 `StatisticsPage.ets:389` 存量 `$rangeSelection` pre-API9 遗留（HEAD 即有，非本期引入，属全 App 32 处 `$xxx` 遗留，待单独授权修复）。
- 原生构建与真机验收未执行（未授权）。

## 验证

- 主机迁移/约束回归：`python3 -m unittest discover -s . -p 'verify_*.py'`（`docs/database` 下运行），158 项全绿（含 `verify_expense_lines.py` 12 项）。
- `devecocli check arkts` 全部 14 个改动 `.ets` 文件：0 新增错误（仅上述存量 1 处）。
