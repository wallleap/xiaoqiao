# 信用卡分期（V25 / 第 5 期）

对应需求基线 `ledger-entry-enhancements-plan.md` 第 8 节。由已保存的信用卡支出创建分期还款计划：本金均分到各期（余数落最前期次），手续费四模式仅作预览；还款通过「关联还款」把已入账的信用卡还款（转入腿）分配到期次上，支持提前结清与分配解绑。

## 数据模型（schema v25）

- 表 `installment_plans`：`source_transaction_id`（已过账、按余额入账的支出）、`account_id`（信用账户，须与源交易入账账户一致）、`principal_minor`（1 ≤ 本金 ≤ 源交易 `paid_minor`）、`total_periods`（1..120）、`first_due_local_date`、`fee_mode`（none/per_period/one_time/manual）+ `fee_minor`、`status`（active/closed）+ `closed_at_ms`、`adjustment_note`、软删列。部分唯一索引 `one_active_installment_plan`：每笔消费至多一条存活 active 计划。
- 表 `installment_periods`：每计划按 `period_index` 切片，`principal_minor` + `planned_fee_minor`（手续费仅预览，不入账）。
- 表 `installment_payment_allocations`：还款分配（plan/period/repayment 交易/`allocated_principal_minor`/`operation_id` 幂等键/note）。分配不可 UPDATE（`INSTALLMENT_ALLOCATION_IMMUTABLE`），撤销=删除。
- 视图 `v_installment_plans` / `v_installment_periods` / `v_installment_allocations`：派生 `allocated_minor`/`remaining_minor`/`paid_period_count`/`next_due_local_date`/`planned_fee_total_minor`/`plan_state`（active/settled/closed）。
- 触发器（`docs/database/schema-v25-installments.sql`）：
  - 计划插入守卫：源交易有效（支出、posted、`balance_mode='apply'`、同币种）、本金不超结算金额、账户为信用账户且与源交易入账一致。
  - 计划更新守卫：身份字段锁定、closed 全冻结、有分配的计划禁软删（`INSTALLMENT_PLAN_HAS_PAYMENTS`）。
  - 期次守卫：身份与序号锁定、active 才可调整且不得低于已分配（`INSTALLMENT_PERIOD_BELOW_ALLOCATED`）、有分配的期次禁删。
  - 分配插入守卫：期次容量（`INSTALLMENT_PERIOD_EXCEEDED`）与还款腿容量（`INSTALLMENT_REPAYMENT_EXCEEDED`，transfer_in 腿 `delta_minor` 减去该还款已分配合计）双重校验。
  - `installment_transaction_guard`：分期中的消费禁删除/撤销过账（`INSTALLMENT_SOURCE_LOCKED`），已绑定分配的还款转账同理（`INSTALLMENT_REPAYMENT_LOCKED`）。
  - `installment_check` 跨行封印：期次数=总期数、期次本金合计=计划本金、分配不超期次容量。
- 迁移链 …→24→25（`InstallmentMigration`，根 `TransferMigration` 校验 1..25）；备份 manifest schema 25，接受 2..25。

## 展开契约

`domain/model/InstallmentPlan.ets`：

- `installmentDueDateAt(firstDueLocalDate, index)`：自首期锚点按月步进，短月塌缩到月末且**锚点不漂移**。
- `buildInstallmentPeriods(input)`：本金按最小单位均分，余数按固定顺序落到最前期次；`per_period` 每期等额手续费、`one_time` 仅首期、`manual`/`none` 计划费用为 0。
- `validateInstallmentPlan`：指令校验与规范化。
- 错误码全集与映射：`installmentErrorText(code)`——守卫/容量/锁定/账本切换等 30+ 码，未知码原样返回便于反馈。

## 应用层

- `LedgerWorkspace`（分期 16 方法）：
  - `createInstallmentPlan` / `adjustInstallmentPlan` / `settleInstallmentPlan` / `deleteInstallmentPlan`。提前结清前调用 `installmentSettlementPreview` 读取待还本金、期次与计划费用。结清时在同一事务中重查计划及还款候选，并将足额本金分配到全部未清期次。删除要求无分配。
  - `allocateInstallmentRepayment(repaymentTransactionId, entries, operationId)`：批量分配（单事务、幂等键防重试双击）；`unbindInstallmentAllocation(allocationId)` 解绑。
  - `setInstallmentPeriodFee`：manual 模式逐期录入计划手续费（仅预览）。
  - 回看：`installmentPlans`（当前账本）/`installmentPlanById`/`installmentPeriods`/`installmentPlanAllocations`/`installmentAllocationsForRepayment`/`installmentPlansForTransaction`（账目详情 footer）/`installmentPlansForAccount`（跨账本账户入口）/`installmentRepaymentCandidates`（关联还款候选，transfer_in 腿 JOIN posted 转账、扣已分配、剩余 > 0、时间倒序 LIMIT 50）。

## 分期预算口径（设置开关）

设置 → 周期中的「分期金额按周期计入预算」默认关闭，继续保持购买发生期一次性计入预算。开启后不改写数据库和流水：读取预算时临时移除分期来源消费，把分期本金对应的本人预算金额按期次本金比例分配到各期 `due_local_date` 所在预算周期；未分期本金比例仍留在原始消费发生期。多人分摊先按本人份额形成预算金额，再按同一比例递延。退款、报销和实际还款手续费仍按既有实际发生日期冲减或计入，避免重复计算；计划页中的预计手续费仅作预览，不作为独立预算金额。

该开关同时影响首页预算总 usage、预算分类已用额，以及统计页支出口径下的“预算分类”汇总；账目列表、收支总额、分类统计和标签统计仍按实际流水日期。删除分期计划后，原消费回到发生期一次性计入。此功能是运行时读取口径，不包含在备份设置内，也不改变 `v_budget_expense_flows` 数据库视图。

## UI

- **创建入口**：账目详情页（支出、信用账户入账、按余额入账、`canEdit`）→ 右上更多 → 「添加分期」→ `InstallmentEditPage`。本金预填原额、期数快捷 3/6/12/24 + 自定义（≤120）、首期还款日默认原日期 +1 月（弹窗可选）、手续费四模式（manual 逐期输入）、预览卡（摘要 + 尾差 + 查看全部期次）。
- **管理页**（`components/InstallmentManagePage.ets`，我的 → 分期计划，`LocalBackupPage` 入口行）：book 模式为当前账本全部计划；account 模式为信用账户跨账本计划（`AccountDetailPage` liability 账户入口行）。进行中/已还清/已结束三段卡片，空态 `mascot_ledger_empty`。
- **详情页**（`components/InstallmentDetailPage.ets`）：摘要卡（状态、剩余本金、进度、首期还款日）+ 期次卡（active 期次可「关联还款」）+ 分配历史 + 操作卡（查看原消费/提前结清/解绑/删除）。提前结清在还款关联 Sheet 展示待还本金、未还清期次和计划费用，只列出可分配本金足额的已入账还款。原有单期关联还款也走 bindSheet（候选列表 + 金额输入默认 `min(期剩余, 候选剩余)`）。跨账本进入非当前账本时显示 `installment_switch_book_hint`。
- **账目详情联动**：footer「分期计划」区（`installment_entry_section`，`installmentPlansForTransaction`）点击进入计划详情。
- **路由**（`pages/Index.ets`）：`showInstallmentManage`/`showInstallmentDetail`/`showInstallmentEdit` 三级 Stack 叠层；`installmentEntryDetailOpen` 标记分期详情之上的账目详情层；返回顺序：编辑 > 账目详情（叠层时）> 分期详情 > 管理页。保存后 toast + `loadLedger` 刷新。
- 多语言：`installment_*` 102 键 × 6 语言（base/zh_HK/zh_TW/en_US/ja_JP/ko_KR）。

## 限制（V1）

- 由已保存的信用卡支出生成；手续费仅预览，不生成额外账目。
- 银行调整（`adjustInstallmentPlan` 数据层已支持）暂无 UI；跨账本点开计划仅显示切换账本提示，不切换账本。
- 关联还款候选限当前账本、同币种、转入该卡的 posted 转账；单笔还款可跨多计划分配。
- 提前结清需选一笔实际入账且可分配本金足额的还款，没有候选时先用原来的信用卡还款入口记一笔。关联成功后，待还归零，计划显示已还清，已分配及剩余期次历史都保留。账务余额和手续费由原还款记录决定。历史上已经关闭且仍有待还的计划需要核对真实还款后另行处理。
- 删除计划要求无任何分配记录；有分配的计划只能提前结清。
