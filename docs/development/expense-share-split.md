# 多人分摊（V23 / 第 3B 期）

对应需求基线 `ledger-entry-enhancements-plan.md` 第 6 节。一笔支出可登记多人分摊：本人垫付、成员名单与各自承担额，支持逐人结算（归还/退回超收）与商家退款按成员冲减待收。

## 数据模型（schema v23）

- 表 `expense_share_members`：`id`、`transaction_id`、`book_id`、`name`、`is_self`、`share_minor`、`book_share_minor`、`sort_order`、`created_at`。主键 `(book_id, id)`；每笔支出最多 `MAX_SHARE_MEMBERS`（20）名成员。
- 表 `expense_share_allocations`：成员×明细行矩阵，`line_id` 空串表示未拆分类的单行分配；主键 `(book_id, member_id, line_id)`。
- 表 `expense_share_settlements`：成员结算资金记录（方向 `received`/`returned`、账户、原币/本位币、实际时间、`version` 乐观锁）。同币种本位币必须等于原币。
- 表 `expense_refund_allocations`：商家退款到成员的映射（`recovery_id`、`member_id`、原币/本位币）。
- 视图 `v_share_member_status`：逐成员派生 `refunded_minor`（存活退款映射冲减）、`net_received_minor`（存活结算净收）、`pending_minor = max(0, share − refunded − net_received)`、`overpaid_minor = max(0, net_received − (share − refunded))`。
- 触发器（`docs/database/schema-v23-expense-shares.sql`，39 条语句，SHA256 `ef60d9b1…409c`）：
  - 成员守卫：父交易须为支出、`is_self` 恰一名且 `sort_order=0`、名称非空 ≤40、`Σshare == paid_minor`（`SHARE_MEMBER_SUM_MISMATCH`）。
  - 结构锁定：存在回款分配或结算时禁增删成员（`SHARE_MEMBER_LOCKED` / `EXPENSE_HAS_SHARE_SETTLEMENTS`）。
  - 矩阵守卫：行合计==成员份额、成员合计==行金额、双向守恒（`SHARE_ALLOCATION_MISMATCH`）。
  - 结算守卫：金额>0、账户未删未归档且币种==交易币种、`received` 不超 pending、`returned` 不超 overpaid（`SHARE_SETTLEMENT_EXCEEDS_PENDING` / `…_EXCEEDS_OVERPAID`）。
  - 退款映射守卫：合计==回款原币与本位币、逐成员不超可退（`SHARE_REFUND_MISMATCH` / `SHARE_REFUND_EXCEEDS`）。
  - 删除级联：软删交易清理成员/矩阵/结算/退款映射。
- 迁移链 …→22→23（`TransferMigration` 根缺陷 `rowCount` 19→23 一并修复）；备份版本 2..23 兼容（schema 23）。

## 应用层契约

- `ExpenseCommand.shareMembers`：`undefined` = 不改；`[]` = 清除；数组 = 整套替换（本人置顶、名称唯一、他人金额>0、`bookShareMinor` 按实付本位币比例累计取整、末行精确补齐）。
- `RecoveryCommand.shareMemberRefunds`：显式成员映射（逐人不超剩余可退、合计==退款额）；未下发时 `defaultRefundAllocations` 按剩余可退比例兜底。`bookMinor` 由面板按 `recoveryBookAmount` 同式公式锚定。
- `ShareSettlementCommand`：结算命令；`bookMinor` 缺省时同币种取原币、跨币种按份额比例预填；`version` 乐观锁（`undoShareSettlement`）。
- 矩阵重建：仅重拆分类（`categoryLines` 下发）时 `clearAllocations`；编辑回款先删后插映射（分配不可变）。
- 模型：`domain/model/ExpenseShare.ets`（输入/视图/命令 + `expenseShareError` 错误映射）；`EntryDetail.shareMembers` / `shareSettlements`；`ExpenseRecovery.shareRefunds`。
- 工作区：`LedgerWorkspace.saveShareSettlement` / `undoShareSettlement`。

## UI

- **编辑器**（`ExpenseEditor.ets`）：「多人分摊」卡片 + 全高 Sheet（`bindSheet $$this.showShare`）。均摊（largest-remainder，余数给前序成员）/自定义两模式；本人固定首行、金额不可编辑；上限 20 名成员、名称 ≤40 字；实时显示已分配/未分配/超出；「完成」仅校验通过可用。有回款或结算时结构锁定（`shareLocked()`），入口 toast 提示，保存不下发 `shareMembers`。清除按钮整套移除（无结算时）。
- **分摊入口**：整张卡片是一行最小高度 56 vp 的按钮。空白时显示品牌色「添加成员分摊」，已经设置时显示「多人分摊」和人数，图标、文案及箭头共用点击区域。已有分摊时，可在编辑 Sheet 的标题栏清除；清除后关闭 Sheet 并返回空白入口。
- **详情面板**（`ExpenseSharePanel.ets`，`EntryDetailPage.ets` 接线）：标题「多人分摊」+ 总览（实付/本人承担/待收合计）；逐成员行显示份额、已退、待收/超收/已结清状态与「记收款」；结算记录卡含撤销（确认对话框 + version 乐观锁）；隐藏条件：无成员。操作门槛 `entry.canEdit`；`shareWorking` 联动详情页编辑/删除/回款按钮禁用。
- **结算金额**：详情和分摊管理页的历史记录共用 `ManagementListAmount`。正负号、币种符号及金额数字使用相同的方向色。
- **结算 Sheet**：方向 chip（收到归还/退回超收，按 pending 缺省）、`MoneyAmountField` 金额（上限钳制 + 「填入剩余」）、到账账户（限同币种）、日期时间、备注；保存按钮文案随方向。
- **回款面板**（`ExpenseRecoveryPanel.ets`）：分摊父交易显示「回款成员映射」卡。成员与分类都按剩余可退比例预填，取整尾差补到仍可退款的条目，手改后停止联动。跨币种回款以整笔比例换算为参考，并按实际参与退款的分类和成员余额确定可保存的本位币金额。退完某项的原币时一并冲完其本位币余额。编辑时回填旧映射，并将这笔回款的旧分配排除在已退余额之外。
- **同时拆分类和分摊**：分类退款和各成员退款必须能够匹配同一份原始分摊。默认写入先确定退款分类，再从对应分类仍有可退余额的成员分配。个人统计按同一套匹配结果冲减分类。已有回款继续按保存的行、列金额读取，按创建顺序推导归属。历史回款无法匹配时仍冲减个人总额和消费性质，具体分类留空。无需迁移数据。
- 入口门槛：仅支出、非收入/转账/预付关联（`shareAvailable()`）。
- **管理页**（`ShareManagePage.ets`，「我的 → 多人分摊」入口）：当前账本的待收/已结清/历史三段筛选。待收段列出全员待收 > 0 的账目（右列待收合计与「已结清 x/y」进度）；已结清段列出全员结清的账目；历史段聚合结算记录（方向 · 成员、账目 · 日期 · 账户、±金额），最新在前（上限 500 条）。页头显示账本名；点行经 `openDetail` 打开小票详情，详情变更后随 `ledgerVersion` 刷新。数据来自 `LedgerWorkspace.shareOverview()`（`v_share_member_status` 聚合，无需新视图）。

## 已知限制

- 成员名单首版本地手动录入，无联系人/外部分享。
- 有结算或回款分配后成员结构锁定（改名亦被拦），须先撤销相应记录。
- 分摊待收不计入净资产。统计和预算按本人承担金额计算分摊支出，并按本人退款份额冲减。拆分类时，缺少本人分配的分类按零计算。
- ArkTS 矩阵推导（`deriveMemberAllocations`）与 `shareOverview()` 查询无主机单测，由 SQL 视图/触发器封口兜底。
- 导入不创建分摊成员；恢复/备份仅保证 schema 兼容。
- 退款面板的预填和保存参数由主机专项脚本验证。真机交互验收仍待执行。

## 验证

- `node tools/verify-recovery-reflow.mjs` 覆盖末行已退完、多人同币退款、跨币种单分类退款、默认分配尾差、编辑旧回款，以及组合分摊的保存和统计。
- `python3 -B docs/database/verify_statistics_personal.py` 使用应用实际 SQL 校验本人承担、退款冲减、全额代垫、预算账本隔离，以及跨统计期间读取原始分摊和相关回款。

- 主机迁移/约束回归：`python3 -m unittest discover -s . -p 'verify_*.py'`（`docs/database` 下运行），183 项全绿（含 `verify_expense_shares.py` 25 项）。
- `devecocli check arkts` 改动 `.ets` 文件（编辑器/分摊面板/回款面板/详情页/管理页/应用层）：0 新增错误（存量 32 处 `$xxx` pre-API9 遗留不计）。
- 六语言 `string.json` 1793 键/语言同步（3B 期共新增 31 键），`json.loads` + 键唯一断言通过。
