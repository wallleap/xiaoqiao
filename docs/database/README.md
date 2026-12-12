# 小巧记账数据库设计

日期：2026-11-02。逻辑模型已进入 P0 接入验证，新增金额/业务/RDB 骨架和隔离测试；尚未创建正式账本或执行生产迁移。SDK、依赖与权限配置未修改。

2026-11-03 更新：用户授权首次建库及默认数据，新增 LedgerDatabase / LedgerWorkspace 接入同币种支出闭环；只创建空库，已有非空库不重建、不覆盖、不升级。范围与验证见[真实支出闭环](../development/expense-flow.md)。前述“尚未创建正式账本”为 P0 阶段记录。

2026-12-06 更新：V1～V27 增量迁移已合并为 [V28 合并基线](#v28合并基线)。下文及 `docs/development/` 中提到的 `schema-vN-*.sql`、`generate-*-schema.py`、`*Migration.ets` 均为历史记录，文件已删除，可在合并前的 Git 历史中查阅。

## 已知需求

- 鸿蒙本地记账，手机、平板和折叠屏共享业务模型；屏幕布局不进入数据库。
- 多账本；支出、收入、转账；多级分类且允许直接选父分类；多标签。
- 账户余额校准须显示独立调整记录，不伪装成收支。
- 优惠记录减免额，以实付记账；报销先支持待报销标记。
- 计入预算、计入资产；商户、地址和多张图片。
- 完整多币种：原币、账户实际结算、本位币统计、跨币种转账与历史汇率快照。
- Excel/CSV、支付宝/微信模板建议；字段映射、值匹配、预览与重复检查。
- 历史导入默认不改变余额，可按批次明确切换；后续编辑不能悄悄改变这一策略。
- 手动WebDAV完整备份恢复；华为个人云空间能力留待接入阶段核实，不按已接入设计。

## 已确认的业务规则

1. **账户与余额全局共用，账目归属不同账本。**
2. **“计入资产”控制单笔是否影响所选账户余额。** 与“计入预算”、账户级是否纳入净资产、导入余额策略相互独立。

历史导入仍默认preserve；即使计入资产为真，也不会改变余额。该策略固化到每笔交易，不能在普通编辑中静默改成apply。

## 设计文件

- [逻辑模型V1](model-v1.md)：关系、业务规则、金额和备份设计。
- [V28 合并基线 SQL](schema.sql)：应用唯一建库来源，64 张表、25 个视图及全部触发器。
- [字段字典](schema-reference.md)：由 schema.sql 生成，维护命令见文件头。
- [验证说明](verification.md)：57项纯内存测试结果、故障修正与验证限制。
- [写入流程与接入边界](write-contract.md)：事务服务必须保证的流程，不能只依靠SQL约束。

## 工作区核实

以下为 P0 设计阶段（2026-11-02）的核实记录。

- 当时 `entry/src/main/ets/pages/Index.ets` 仍为 Hello World，P0 新增的持久层骨架未接入页面或应用启动。现已替换为正式首页，并通过 LedgerDatabase／LedgerWorkspace 读写账本，见[账目首页](../development/ledger-home.md)。
- `build-profile.json5`：targetSdkVersion为26.0.0，compatibleSdkVersion为6.1.1(24)。未修改。
- 已读本机SDK的`@ohos.data.relationalStore.d.ts`，其中包含事务、backup/restore、INTEGER安全读取相关接口声明。类型声明核实不等于设备联调。
- 初次设计时尚未初始化 Git；随后已按用户要求完成初始化提交。P0 开始前工作区无未提交改动。

## 交付与限制

设计产出包括逻辑模型、SQL评审草案、字段字典与纯内存验证；当前 [P0 接入与验证](../development/p0-foundation.md) 另行记录代码边界。不含已部署正式账本、正式迁移、真实账单解析、真实WebDAV操作或云同步实现。既有UI工作已停止，不继续替换Figma控件。此前TabBar材质试改尚未完成验收，此次未回退或继续修改。

## V5：支出报销与退款

`schema-v5-expense-recoveries.sql` 定义关联回款、累计金额和来源保护，以及余额／预算视图。用 `python3 tools/generate-recovery-schema.py` 生成 RecoverySchema.ets；生成器不执行 SQL。迁移经现有“备份并升级账本”入口确认，升级前备份，失败事务回滚。旧完整备份在候选库中升级后再验证。详细规则、文件清单与手动验收见[报销与退款](../development/expense-recoveries.md)。本轮按用户要求未运行构建、测试或用户库迁移。

## V19账本数据隔离

[迁移 SQL](schema-v19-book-scope.sql) 为预算分类、商户和自定义导入模板增加账本外键，为账本增加配色字段。旧库升级继续从应用的升级确认入口进入，先生成 `_before_book_scope_v19.db`，再在单个写事务中迁移。完整备份清单更新到 schema 19，schema 2～18 的包先在隔离候选库中逐级升级，再执行原有结构、外键及资源校验。

已有账本各自获得旧预算分类、自定义导入模板和配色的副本。交易和预算额度保留所属账本及财务字段，预算分类引用重新指向本账本的记录。预付款事件中只重连对应的预算分类 ID。同一商户被多本账引用时按账本建立独立记录，原交易上的商户名称和地址快照保持原值。没有交易引用的旧商户不进入新账本目录。

迁移在写连接内逐笔核对交易、预算、分配记录与共享账户余额，并验证数据归属、外键和数据库完整性。失败时回滚 V19 的全部修改并保留升级前备份。新写入由账本归属约束保护。物理删除账本时，在现有账务清理和余额结转基础上由外键级联清理它的预算分类、商户及自定义导入模板。

运行 `python3 tools/generate-book-scope-schema.py` 可从 SQL 重新生成 ArkTS 迁移语句和校验和。`python3 docs/database/verify_book_scope.py` 使用内存 SQLite 验证迁移。

## V28合并基线

[schema.sql](schema.sql) 由 V1～V27 迁移在空库上依次执行后导出合成，结构经逐表字段、外键、索引及视图／触发器 SQL 比对与原迁移链一致，再在此基础上新增：

- `tags.group_name`：标签分组名，`NOT NULL DEFAULT ''`，空串表示未分组，最长 20 字符且不允许首尾空白。
- `recurring_rules.merchant_id`／`merchant_name_snapshot`／`address_text`：周期规则商户与地址模板，均可空；`merchant_id` 须属于同一账本（`recurring_rule_merchant_insert/update` 触发器）。`v_recurring_rule_overview`、`v_recurring_occurrences` 同步输出三列。
- `budget_lines.created_at_ms`／`updated_at_ms`／`revision`：与 `budget_nature_lines` 对齐的审计字段。当前应用代码不写入 `budget_lines`。

建库与校验：

- `python3 tools/generate-rdb-schema.py` 从 schema.sql 生成 `LedgerSchema.ets`（`LEDGER_SCHEMA_VERSION = 28` 与 SHA-256）；`--check` 只校验不写入。
- `LedgerDatabase` 只为空库执行基线并写入种子（人民币、内置币种、默认账本、收支分类、四个内置消费性质），`schema_migrations` 仅一行 `28`。
- 非空库、本地备份候选与完整备份包统一由 `LedgerSchemaGuard` 校验 `schema_checksum` 与唯一迁移行；备份清单 `schema` 只接受 28。
- **不兼容**：V27 及更早的本地账本、本地备份与 `.xqbackup`（schema 2～27）不再升级或恢复，打开时报 `UNSUPPORTED_LEDGER_SCHEMA`／恢复时报 `BACKUP_VERSION_UNSUPPORTED` 或 `PACKAGE_VERSION`。已有设备需清除应用数据后重新建库。首页“备份并升级账本”入口已移除；遇到 `UNSUPPORTED_LEDGER_SCHEMA` 时首页显示“账本版本过旧…请清除应用数据后重新打开”（`idx_schema_unsupported`），不显示重试按钮。
- 主机验证：`python3 docs/database/verify_schema_baseline.py` 校验生成物、无残留迁移及守卫一致；其余 `verify_*.py` 直接以基线建库验证业务约束。字段字典用 `python3 docs/database/render_reference.py` 重新生成。

## 首测冻结基线与追加式演进（当前有效规则）

V28 是合并前的最后一个开发期版本号，**不作为对外基线**。首次公开测试起执行以下规则，替代上文"建库与校验"中的版本号／校验和门槛：

### 冻结基线

- [schema.sql](schema.sql) 在首测发布时冻结：文件中的任何对象（表、视图、触发器、索引）**不得再修改、删除或重建**，业务表、字段、约束与种子数据照原样进入首测。
- 冻结前已完成定稿修正：移除仅记录开发期版本号的 `schema_migrations` 表，新增 `schema_changes` 登记已应用的结构变更；所有视图改为显式列清单、触发器写入全部带显式列清单，避免未来加列时通配投影膨胀或 UNION 列数错位。改写经旧新两版结构逐列比对，输出列、顺序与账务语义零差异。
- 新库在 `db_meta` 写入固定格式标识 `schema_format = xiaoqiao-ledger`；`schema_changes` 初始为空表。文件 SHA-256 只用于生成器 `--check` 的开发期一致性校验，不再作为打开账本的门槛。
- `python3 tools/generate-rdb-schema.py` 从 schema.sql 与 [schema-changes.json](schema-changes.json) 生成 `LedgerSchema.ets`。

### 追加式结构变更

- 首测之后的新结构**只能**追加到 `schema-changes.json`：按日期前缀排序的独立标识（如 `2027-01-05-note-color`），每个条目只允许新增表、为既有表新增可空或带常量默认值的列、新增非唯一索引。禁止 DROP、RENAME、重建对象、UPDATE/DELETE/INSERT 数据、加唯一约束或回填旧行；`NOT NULL` 新列必须带常量默认值。
- 已发布条目不得再编辑；生成器与 `verify_schema_baseline.py` 在内存库上重放校验，禁止条目改写既有对象。
- 建库与补齐分属两个写事务：HarmonyOS RDB 的 `querySql` 走只读连接，看不到同一事务内未提交的种子行（WAL 语义），2026-12-12 曾在模拟器上因此导致全新安装整体回滚。种子提交后才执行补齐事务；补齐事务内部只读取已提交状态，不依赖自身未写入的行。
- 打开账本时 `LedgerSchemaGuard` 核对格式标识与已应用清单：清单必须是本版本已知条目的严格前缀；缺项在同一串行写事务内依次执行结构语句并登记，失败整体回滚，下次打开可安全重试。出现未知条目（更新版本的库被旧应用打开）或无格式标识（首测前的开发期库）时拒绝为 `UNSUPPORTED_LEDGER_SCHEMA`，不写入任何内容。
- 首测前的开发期账本（含 V28）与备份不再打开或恢复，UI 提示"账本数据与当前版本不兼容，无法打开。数据未被修改"（`idx_schema_unsupported`），不引导清除应用数据。

### 备份兼容

- `.xqbackup` 清单保留 `version: 1`，`schema` 字段写入固定格式标识 `xiaoqiao-ledger`；首测前的数字版本清单（2～28）在 `inspect` 阶段即被拒绝，正式库不发生任何变化。
- 恢复时先验证备份原包摘要，再在隔离候选库中以单事务自动补齐缺失结构，随后沿用原有结构比对、完整性、外键与资源校验及回滚副本流程；补齐失败只影响候选副本。本地、WebDAV 与华为云备份共用此路径。

### 验证

- `python3 docs/database/verify_schema_baseline.py`：生成物一致、无开发期版本残留、视图无通配投影、触发器无按位置写入、变更清单可重放且不改写既有对象。
- `node tools/verify-schema-evolution.mjs`：生产 `LedgerSchemaGuard` 对合成变更的主机级验证，覆盖新装、自动补齐、重开幂等、V28 拒绝、降级拒绝与失败回滚六个场景。
- 全量入口：`node tools/run-host-checks.mjs`。真机建库、恢复中断与 RDB 驱动行为仍需 ohosTest 设备验收。

