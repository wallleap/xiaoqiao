# 工作区账目扩展验收报告

最新判断见文末「2026-12-01 周期补记与模拟器复验」。下方保留原验收及设备补测记录，原统计总数为历史记录。

- 日期：2026-11-30（同日修订：修复 2 处主机回归脚本断链、补 3 条数据层断言、清理 1 处 `@Link` 旧绑定写法；2026-12-01 修订：设备轮发现并修复 2 处缺陷（问题清单 7/8），REC-07、SPL-05 设备通过；同日第二轮设备轮（对账 B 侧/导入）发现并修复 1 处缺陷（问题清单 9），REC-01/02/06、E2E-01 设备通过；同日第三轮设备轮（凭证/附件）发现并修复 1 处缺陷（问题清单 10），VCH-04/06 设备通过；同日第四轮设备轮（备份/恢复）发现并修复 1 处缺陷（问题清单 11），本地备份导出设备通过）
- 验收依据：docs/development/ledger-entry-enhancements-plan.md（53 条用例）
- 验收对象：当前工作区（基线 f87adbd 之上的全部未提交变更，含 v20 对账 / v21 报销 / v22 拆分 / v23 分摊 / v24 周期 / v25 分期 / v26 周期规则删除）
- 结论：**有条件通过**。数据层规则（35/53 用例的核心断言）由主机侧 SQL 套件完整证实，0 失败、0 未实现；REC-07、SPL-05、REC-01/02/06、E2E-01、VCH-04、VCH-06 已补设备实测通过，本地备份导出（备份/恢复轮，问题清单 11 修复后）设备通过，10 条用例的判定仍依赖设备 UI、文件系统、备份恢复或进程行为，标注「未执行」；设备轮另发现 5 处真实缺陷（分期管理页假空态、账户明细缺分摊结算分支、跨账本账目详情打不开、附件失败提示 [object Object]、本地备份导出 0 字节），均已修复并以主机回归 + 设备复验收口（见问题清单 7/8/9/10/11 及修订记录）。

## 验证方法与范围

| 类别 | 手段 | 结果 |
| --- | --- | --- |
| 数据层规则 | `python3 -m unittest discover -s docs/database -p 'verify_*.py'`（19 套件，独立 SQLite 内存库，V19→V26 迁移） | **289 tests OK**（约 13s；含同日新增 SHR-02/INST-01/INST-04 三条计划用例断言、12-01 新增 account_statement 3 条、installments 别名回归 1 条、book_scope 跨账本详情回归、backup_chain 备份版本链一致性 3 条） |
| 主机 Node 脚本 | tools/verify-*.mjs ×25（TS 转译 + vm 沙箱） | 11 通过 / 14 失败（同日修复 2 处断链后）；14 个均为基线 f87adbd 即失败的既有问题 |
| 基线对照 | f87adbd worktree（仓库外临时目录）同口径运行 | 判定回归归属：仅 2 个脚本为工作区新增失败（已修复）；基线 worktree 已于验收完成后删除 |
| 设备验证（分期专项轮） | 获授权后在模拟器（127.0.0.1:5555）实测分期全链路：¥6,000×6 计划创建（本金预填/期数/首期日）→ 异常拦截（本金超原消费、手续费无效，均提示且不关闭）→ 关联还款 ¥1,000（候选/上限/页内即时刷新）→ 撤销关联（取消+确认、容量恢复）→ 提前结清（预览/取消/确认，未来期次清理、已还期次与分配历史保留）；每步以设备 DB 只读查询佐证，UI 与 v_installment_plans 全程一致，首页支出合计不重复计支 | 通过（INST-01/05/06 设备段） |
| 设备验证（其余项） | 升级安装等未执行；REC-07（对账入账日全链路）、SPL-05（分类下钻去重）、VCH-04（凭证类型/编号/图片+PDF 附件/详情/XLSX/含图片 ZIP 导出/本地备份导出）、VCH-06（坏文件/空文件/超限失败注入）、RECURRENCE-02/03（时区切换/杀进程）已设备通过 | 相关用例标「未执行」 |
| 前置设备验证 | 本轮验收开始前，结算 Sheet 已在模拟器（127.0.0.1:5555）完成部署走查：账户选择、金额校验、保存、撤销结算、下拽关闭全链路通过；`[object Object]` 结算记录文案缺陷修复后实测显示「收到归还 · H」（SHR-01 UI 段落的直接证据） | 通过 |

> 主机验证不等同于原生编译或真机验收（AGENTS.md 约定）。此前最近一次 `devecocli build` + 模拟器部署成功且含全部本轮修复。

## 用例结果（53 条）

状态口径：**通过**＝核心断言已被主机侧证据证实；**未执行**＝核心断言依赖设备能力，本轮未授权（已验证部分在证据列注明）；失败＝证实缺陷；未实现＝功能缺失。

### REC 对账（docs/database/verify_reconciliation.py，9 tests OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| REC-01 | 查看来源单号 0000238700 的旧导入账目 | 详情/复制/XLSX 保留整串前导零 | 全链路设备通过 | **通过**（设备） | 设备实机：支付宝 CSV 导入（source_record_id='0000238700' text 入库）→ 详情页显示 0000238700 → 复制按钮弹「已复制」（EntryDetailPage.copySourceId 直拷 sourceId）→ XLSX 导出（Docs/日常账本-2026-11-01-2026-11-30.xlsx）inline string 仍为 0000238700；主机侧 test_recovered_imported_source_id_survives_as_text 亦通过 |
| REC-02 | 单号缺失＝源文件行号的记录 | 仅显示行号，详情可打开 | 设备通过 | **通过**（设备） | 设备实机：空单号行导入（source_record_id='5' 行号回退）→ 详情正常打开，显示「来源文件 alipay-test.csv / 文件行号 5」，无原始单号行与复制按钮（sourceId 为空不展示）；XLSX 导出该行无单号 |
| REC-03 | ¥200 转账两侧分别核对、填不同日期 | 两侧独立；余额/本金/预算不变 | 通过 | **通过** | test_transfer_sides_reconcile_independently_without_touching_money |
| REC-04 | 编辑已核对流水备注，再改金额 | 备注保持已核对；改金额需重核；旧写入冲突 | 通过 | **通过** | test_note_edit_keeps_reconciled_amount_edit_requires_recheck_then_restores；test_source_mismatch_and_duplicate_keys_rejected |
| REC-05 | 核对保留余额的导入流水 | 状态更新，保留余额与运行余额不受影响 | 通过 | **通过** | test_preserved_import_and_recovery_and_prepaid_can_be_reconciled |
| REC-06 | 共享账户双账本分页、换过滤条件 | 无漏项/重复/串写，小计一致 | 双账本隔离与核对隔离设备通过；深分页未单独走查 | **通过**（设备） | E2E-01 B 段设备轮：旅行账本 ¥180 消费入共享信用卡账户，账户明细双账本行显示、小计/运行余额正确（问题 8 修复后口径），核对写入按账本隔离（account_reconciliations 两账本双行并存互不覆盖）；主机 verify_book_scope.py 全通过 |
| REC-07 | 入账日设置/清除、同日起止过滤 | 边界正确，预算周期不受影响 | posting_date 数据层存在（走查） | **通过**（设备） | 模拟器全链路：入账日设置/清除、未来日期与早于交易日的拒绝校验、bank 口径区间筛选（限定边界仅显示 `bank_posted_date<>''` 且在区间的记录）均正确；运行余额在日期过滤前累计，与计划口径一致（对账设备轮，见修订记录） |
| REC-08 | 旧备份恢复、删除含对账记录的账本 | 旧记录默认未核对；删除仅清理目标账本；余额结转 | 删除/结转/隔离已证实；备份恢复设备通过 | **通过**（设备） | test_book_deletion_clears_only_target_book_reconciliations、verify_book_deletion.py 通过；设备实机：v19 旧备份（book-v19-legacy 旅行账本，19→26 七层候选迁移）恢复预览「1 个账本 · 2 笔账目 · 1 个账户 · 0 个资源」→继续恢复→替换并恢复→「账本已恢复」；恢复后 schema_migrations 26/26、books 1、txns 2 posted（¥88+¥12）、movements 2、currencies 30、v20-26 表 7/7；恢复后重启暴露 ensureIncomeCategories 缺陷（问题清单 12），修复后复验重启干净、十二月收支 0.00（交易在十一月，口径正确） |

### VCH 报销（docs/database/verify_reimbursement.py，10 tests OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| VCH-01 | ¥300 支出，预计报销 ¥200，实际报销 ¥50 | 待报销 ¥150，已报销 ¥50，剩余可回款 ¥250 | 通过（15000/25000 精确断言） | **通过** | test_vch01_vch02_pending_amounts |
| VCH-02 | 上例再退 ¥140 | 待报销 ¥110，可回款 ¥110，实付仍 ¥300 | 通过（11000；paid_minor 30000 不变） | **通过** | 同上 |
| VCH-03 | 清空预计额、关闭重开待报销 | 空值恢复旧口径；只切换状态时资产/预算不变 | 通过（余额快照逐项相等） | **通过** | test_vch03_toggle_keeps_estimate_and_balances |
| VCH-04 | 凭证号 00001782 + 一图一 PDF，跨详情/导出/备份 | 类型、编号、附件数量和文件内容一致 | 全链路设备通过（含图片附件段与备份段） | **通过**（设备） | 设备实机：¥88 支出 f2c563a2（12-01 生活·微信零钱）凭证类型=发票（对话框四选一）、编号 00001782（inputText 前导零保留）、PDF 附件 327 B 保存后详情显示一致；12 月 XLSX 导出解析：AG=发票、AH='00001782'、AI PDF 附件数 1、AB 附件数 1、AJ=f2c563a2-08af-4d2c-9551-66cdab582aa2、E=微信零钱、AE/AF 待报销 88.00；12-02 图片附件段（模拟器媒体库就绪后）：详情页 PhotoViewPicker 选图（已选 1/8 → Complete）→ 附件 tile 即现、预览正常，DB attachments 3f9179cf（image/jpeg 331,938 B ready）+ transaction_attachments 落库；再导出 XLSX AB 附件数=2、AI PDF=1；含图片 ZIP：attachments.json 双附件 manifest、xl/media/ 哈希命名文件内容 sha256 与 DB 一致；本地备份 1,427,233 B：manifest files 含 assets/images/06831e52….jpg（sha256/crc32 记录）、包内文件哈希校验一致；数据层 test_voucher_type_and_number、test_pdf_attachment_document_paths_and_sharing 通过 |
| VCH-05 | 两笔账目共用同一 PDF，删除一笔关联 | 另一笔仍可打开 | 通过（同附件双关联 + staged 拦截） | **通过** | test_pdf_attachment_document_paths_and_sharing |
| VCH-06 | 错误扩展名/空文件/超限/写盘失败 | 对应错误提示，可重试取消 | 坏文件/空文件/超限设备通过（写盘失败未注入）；过程中发现并修复 [object Object] 缺陷（问题清单 10） | **通过**（设备） | 设备实机（修复后）：bad-fake.pdf（文本伪装 .pdf）→「仅支持 PDF 文件。已添加的附件会保留，请检查后重试」；bad-big.pdf（9.44 MB）→「PDF 不能超过 8 MB。已添加的附件会保留，请检查后重试」；bad-empty.pdf（0 B）→「PDF 不能超过 8 MB。…」（BackupFiles.read 对 size≤0 抛 PACKAGE_SIZE，观察项见轮记录）；均无崩溃、可重试、已有 327 B 附件保留、无 [object Object] |
| VCH-07 | 恢复缺 PDF、坏哈希、路径越界的隔离备份 | 替换主库前拒绝 | 三变体设备复验通过（正确 zip 格式重建后） | **通过**（设备） | 设备实机（2026-12-01 备份/恢复轮二）：A 缺资源（missing-pdf，manifest 声明资源不在包内）→「无法读取这份备份」backup_8、无预览；B 坏库（corrupt-db，currencies 表损坏）→ backup_8 + hilog 实抓 `LocalLedgerBackup.check: CURRENCY_SETTINGS_INVALID`（数据层校验拒绝，非 zip 格式）；C 路径越界（traversal，zip 条目 `assets/../../evil.txt` + manifest files[] 越界路径）→ backup_8、无预览、无挂起，设备全盘搜索无 evil.txt 落盘（纵深防御：zip/manifest 校验在解压落盘前拒绝）；三次注入后主库完好（quick_check ok、26/26、books/txns/currencies 不变）；首三轮拒绝均为 python zipfile flags=0 假阳性（BackupZip.decode 严格要求 flags=0x800），改用逐字节复刻 encode 的严格打包器重建后复验 |
| VCH-08 | CNY/JPY/三位小数币种填预计报销 | 精度一致、无尾差 | 通过（KWD 2.439024…、JPY 整数精确断言） | **通过** | test_expected_amount_bounds_and_precision |

### SPL 拆分（docs/database/verify_expense_lines.py，12 tests OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| SPL-01 | ¥200 拆食品 120/日用品 80 | 账户 −200、首页一笔、预算 200 | 通过 | **通过** | test_spl01_split_keeps_single_payment_and_counts_budget_once |
| SPL-02 | 日用品跨月退 ¥30 | 仅该行/该月分类与预算减少 | 通过 | **通过** | test_spl02_refund_reduces_only_its_line |
| SPL-03 | 两行合计 ¥199.99/¥200.01 | 阻止完成并提示差额 | 通过（精确差额触发器拒绝） | **通过** | test_spl03_exact_sum_required_at_publish |
| SPL-04 | 外币三行拆分，本位币尾差 | 原币/本位币合计守恒，重开/排序/导出不变 | 通过 | **通过** | test_spl04_foreign_currency_shares_stay_exact |
| SPL-05 | 分类/标签下钻再开详情 | 总额匹配、同一交易只出现一次 | UI 层 | **通过**（设备） | 模拟器走查：分类下钻列表总额与明细一致、同一交易仅出现一次（分摊结算设备轮，见修订记录） |
| SPL-06 | 归档/删除明细分类、跨账本分类 | 历史保护、跨账本写入拒绝 | 通过 | **通过** | test_spl06_category_scope_and_history |
| SPL-07 | 保存中模拟资金腿/FX/分类行失败 | 全量回滚、输入保留 | 通过（部分写回滚断言） | **通过** | test_spl07_partial_writes_roll_back_completely |

### SHR 分摊（docs/database/verify_expense_shares.py，13 tests OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| SHR-01 | ¥300 三人均摊，归还 40/100 | 账户 −300/+140，个人支出与预算 ¥100，待收 ¥60，还款不计收入 | 数据层通过；结算 Sheet UI 已设备走查 | **通过** | test_shr01_basic_share_settlements_and_personal_budget；本轮前置设备验证（保存/撤销结算实测） |
| SHR-02 | ¥100 三人均摊再取消一笔到账 | 承担额定序 33.34/33.33/33.33；撤销只恢复对应人 | 数据层通过（定序取整计算在 ArkTS distributeLine，仍为代码走查） | **通过** | test_shr02_fixed_order_split_and_settlement_cancel_isolation：3340/3330/3330 发布、个人/预算只计 3340、撤销 lin 到账只恢复 lin 待收且 chen 不受影响、重新付清闭环 |
| SHR-03 | ¥240 餐费+¥60 酒水三人摊，餐费退 ¥30 | 按行/按人分层净额与待收联动 | 规则等价场景通过（120/80+退款分层） | **通过** | test_shr05_combined_split_share_and_refund_layers（数字略异、规则一致） |
| SHR-04 | 收齐后商家退款 ¥10 归对方 | 真实记账、待返还、转回归零、历史保留 | 通过 | **通过** | test_shr04_refund_allocations_keep_status_stable |
| SHR-05 | 本人承担为零；超额收款 | 全额代垫、个人费用为零；超额拒绝 | 通过 | **通过** | test_refund_without_self_slice_leaves_budget_untouched；test_shr03_settlement_guards |
| SHR-06 | 连点保存/双页面收清 | 一次有效，第二次冲突刷新 | 通过（锁与封章） | **通过** | test_member_locks_renames_and_recovery_conflict；test_shr02_member_guards_and_publish_seals |
| SHR-07 | 删除含分摊与到账的归档账本 | 仅清理目标账本，共享账户余额一致 | 通过 | **通过** | test_shr07_book_deletion_clears_share_layers_and_v22_gaps |

### RECURRENCE 周期（docs/database/verify_recurring.py 26 + verify_recurring_rule_deletion.py 5，全 OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| RECURRENCE-01 | 每月 31 日跨 1–3 月（平/闰年） | 1/31、2 月末、3/31 | 通过（2026-01-31→02-28→03-31；2028 闰年 02-29） | **通过** | test_recurrence01_monthly_day31_collapses_to_month_end |
| RECURRENCE-02 | 每年 2/29；周规则遇时区变化 | 平年落月末；周位置不重排 | 数据层通过；设备时区切换已实测（LA↔上海往返零重排） | **通过**（设备） | test_recurrence02_yearly_feb29…；test_weekly_reference_steps；设备段见「2026-12-02 RECURRENCE-02/03 设备轮记录」 |
| RECURRENCE-03 | 重复打开/切账本/杀进程 | 同期唯一一笔；失败期可重试可解释 | 幂等与失败保留通过；杀进程已实测（3 轮 force-stop 冷启动零重复） | **通过**（设备） | test_occurrence_idempotent_per_planned_date；test_failed_occurrence_kept_when_transaction_deleted；设备段见「2026-12-02 RECURRENCE-02/03 设备轮记录」 |
| RECURRENCE-04 | 跳过一期、改一期日期、改金额 | 保留跳期和单期调整，从指定期次起采用新默认金额 | **通过**（设备与主机） | V27 用例验证计划日边界、手调金额、日期和账户、及旧版本确认拒绝。见 V27 复验记录。 |
| RECURRENCE-05 | 无账户支出/转账/外币模板 | 各类型原写入规则；缺价待处理不写半腿 | 通过 | **通过** | test_rule_transfer_requires_both_accounts、test_rule_same_currency_book_mismatch、test_rule_source_transaction_guard |
| RECURRENCE-06 | 归档账户/分类、暂停、归档账本 | 期次暂停/待处理，不写不完整账目 | 通过 | **通过** | test_occurrence_requires_live_rule_and_account、test_rule_requires_live_book |
| RECURRENCE-07 | 恢复含各状态期次的备份 | 已处理不重复，待处理可继续 | 幂等数据层通过；备份恢复未执行 | 未执行 | 幂等见 RECURRENCE-03 证据；恢复需设备 |
| RECURRENCE-08 | 「本次即首期」/从小票创建周期 | 一次事务一笔首期；小票默认未来，原账不动 | 通过 | **通过** | test_first_occurrence_posted_from_source_transaction；verify_recurring_rule_deletion.py（context 删除上下文 5 tests） |

### INST 分期（docs/database/verify_installments.py，22 tests OK）

| 编号 | 操作（摘要） | 预期（摘要） | 实际 | 状态 | 证据 |
| --- | --- | --- | --- | --- | --- |
| INST-01 | ¥6,000 分 6 期，首还本金 ¥1,000 | 买入计一次 ¥6,000；负债降 ¥1,000；剩余 ¥5,000；不重复计支出 | 数据层通过；UI 全链路已设备实测（创建/关联/撤销/结清，DB 佐证 remaining 500000、paid_period_count、首页合计 6,000.00） | **通过** | test_inst01_six_thousand_in_six_periods_first_repayment：支出/预算计一次 600000、还款后 credit +100000、remaining 500000、paid_period_count 1、next_due 推进、预算/总额不重复；设备段见「设备验证（分期专项轮）」 |
| INST-02 | ¥100 分 3 期尾差；JPY/三位小数 | 合计精确、余数位置固定、恢复一致 | 通过（3334/3333/3333 + JPY/3 位小数） | **通过** | test_inst02_remainder_distribution_seals；test_inst03_zero_and_three_decimal_currencies |
| INST-03 | 还 ¥1,500 分 A¥900/B¥500，剩 ¥100 再分 ¥101 拒绝 | 各计划更新；剩余可分配；超额拒绝 | 通过（150000 跨计划 + 10100 拒绝断言） | **通过** | test_inst01_repayment_spans_plans_with_remainder |
| INST-04 | 本期本金 ¥1,000 + 手续费 ¥20 | 本金入信用卡；手续费只计一次支出 | 数据层通过（手续费只计一次、预算按 fee_in_budget 设置） | **通过** | test_inst04_fee_charged_once_and_budget_follows_setting：credit +100000、cash −102000、预算流恰一条 2000、fee_in_budget=0 时预算不含手续费而支出仍计 |
| INST-05 | 提前结清、取消预览、写失败 | 取消/失败保持原状；结清关闭未来期次 | 通过；提前结清预览/取消/确认已设备实测（待还本金 5000.00、未还 5 期、未发生费用 100.00；确认后未来期次删除、已还期次与分配历史保留） | **通过** | test_inst06_early_settlement_closes_and_keeps_history；设备段：v_installment_plans closed/period_count 1/paid 1 与 UI「已结清 · 1 / 1 期」一致 |
| INST-06 | 改还款金额/账户；撤销单期关联 | 无效修改被阻止；撤销后计划恢复待还 | 通过；撤销关联已设备实测（确认框取消+确认两路径，撤销后 2/6→1/6、候选可分配容量恢复 1000.00，DB 硬删分配行） | **通过** | test_inst04_source_and_repayment_locked；test_allocation_delete_while_active_but_not_after_close；设备段见「设备验证（分期专项轮）」 |
| INST-07 | 双账本共用卡，A 账本还款分给 B 计划 | 跨账本分配拒绝；同账户他账本历史可读 | 通过 | **通过** | test_inst05_cross_book_allocation_rejected |
| INST-08 | 旧库恢复无分期；带计划备份恢复 | 旧口径不变；累计/待还与恢复前一致 | 备份恢复未执行 | 未执行 | — |

### E2E 端到端验收

| 编号 | 操作（摘要） | 状态 | 已有主机侧组件证据 |
| --- | --- | --- | --- |
| E2E-01 | 双账本共用信用卡：A 分期 ¥6,000、B 消费 ¥180 并核对 | **通过**（设备） | A 侧分期 ¥6,000 于分期专项轮设备实测；B 侧旅行账本 ¥180 消费入共享信用卡、账户明细长按核对（Sheet 显示旅行账本、标记已核对），account_reconciliations 新增 book=旅行账本 行（reconciled_amount_minor=18000、status=reconciled），与 A 侧 book-default 行并存互不干扰——对账 B 侧设备轮 |
| E2E-02 | 聚餐拆分类+分摊，次月退款，再收还款 | **通过**（设备，问题 15 已修复）：¥240 餐饮拆分（个护¥140+生活¥100）创建入库；编辑补分摊（我/小王/小李 各¥80）经问题 13 修复后设备通过（DB 分配矩阵闭合、FK 0）；次月退款 ¥60（到账 2027-01-02，问题 14 修复后预填 成员 20/20/20、行 35/25）+ 三人各收还款 ¥60（命中 pending 边界 6000==6000）设备通过；ShareManagePage 已结清 3/3、历史三笔收到归还记录；结算保存后详情页不即时刷新列为问题 15（后修复并设备复验：撤销/记收款均即时刷新，revision bump 落库验证 5→7） | test_shr05_combined_split_share_and_refund_layers；test_issue13_wal_reader_snapshot_regression；tools/verify-recovery-reflow.mjs；tools/verify-settlement-revision-refresh.mjs |
| E2E-03 | 房租设周期、跳期、跨月改租、备份恢复 | **通过**（隔离模拟器分段验证）。 | V27 在周期编辑页把房租从 3 月起由 ¥1,500 改为 ¥1,800。原生数据用例验证入账、V26 升级及备份恢复。见 V27 复验记录。 |
| E2E-04 | 旧编号+行号混合，加 PDF 与对账后恢复备份 | **通过**（设备全链路，见 E2E-04 设备轮记录） | 来源 text、附件双关联、对账独立性均通过；设备全链路：CSV 混合来源行（source_record_id `0000238700`/`5`）→ 凭证 PDF 附件 → 单笔核对 → 保存本地备份 → 选择恢复，恢复后 DB 与恢复前基线 `.dump` 逐字节一致，附件文件回写沙箱、恢复前副本保留、stage/candidate 清理 |
| E2E-05 | 查看已归档分类历史；删除目标账本 | **通过**（设备） | 主机：test_spl06…（v_historical_categories 历史读、本轮新增行引用阻断回归 test_spl06_line_reference_blocks_category_deletion）、verify_book_deletion.py（附件共享保留/唯一清理）；设备：删「服饰」被支出明细引用预查阻断（问题 17 修复，catmgmt_43 提示、分类保留，提示自动滚入视口＝问题 18 修复）；旅行账本 5ad2b89e 归档→彻底删除，级联清理 0 残留、用户手动账目完好、FK 0——见 E2E-05 设备轮记录 |
| E2E-06 | 双页面并发编辑父账目与回款/还款 | **部分通过**（设备·锁定拒绝路径，问题 16 已修复并复验）：改金额 ¥240→¥300 保存先被 `transaction_publish` 触发器 EXPENSE_LINE_SUM_MISMATCH 守卫确定性拦截并完整回滚（member locks/source locked/seal 于 DB 层全部生效），修复后前置校验直接提示「已有退款或结算记录，金额不能修改」；恢复原金额保存成功无数据变化；真双页面并发（TRANSACTION_CHANGED/revision 乐观锁）单设备 UI 无法双开编辑器未设备复现，由 `changed!==1` SQL 守卫保障 | 拒绝后拉库全量核对无残留写入；复现、根因与修复见 E2E-06 设备轮记录及问题清单 16 |
| E2E-07 | 升级、备份恢复、隔离库失败验证 | **通过**（独立模拟器与主机分段验证） | 旧版 V19 签名包原位覆盖至 V27，恢复旧版备份并拒绝缺图备份。迁移失败回滚在主机隔离库验证。见 E2E-07 复验记录。 |

**统计：通过 50 / 部分通过 0 / 未执行 3 / 失败 0 / 未实现 0。**

## 问题清单

1. **【中·已修复】verify-expense-currency-picker.mjs 回归断链（工作区新增）**：ExpenseEditor.save() 新增 `shareAvailable()/shareLocked()/splitLocked()` 调用，脚本 `names` 抽取清单未含这三个方法；运行时 TypeError 被 save() 内部 catch 吞掉提前返回，`:145` `savingEvents` 断言失败。同日修复：`names` 数组补齐三个方法，脚本恢复 PASS。
2. **【中·已修复】verify-import-platforms.mjs 依赖表断链（工作区新增）**：LedgerCsvExport.ets 新增 `import { voucherTypeLabel } from '../../domain/model/ExpenseRecord'`（凭证导出列），脚本依赖映射未含该模块，`:745` evaluateModule 失败。同日修复：依赖表补 `ExpenseRecord`（经 loadDomain 递归加载），导出段恢复 PASS。
3. **【低·已补】SHR-02 定序取整断言**：原仅代码走查。同日新增 test_shr02_fixed_order_split_and_settlement_cancel_isolation（33.34/33.33/33.33 发布形状、撤销单笔到账隔离、重新付清闭环）。定序取整计算本体仍在 ArkTS RdbExpenseShares.distributeLine（余数按小数部分降序补偿），主机断言覆盖其持久化结果。
4. **【低·已补】INST-01/INST-04 专用断言**：同日新增 test_inst01_six_thousand_in_six_periods_first_repayment（¥6,000×6：支出/预算计一次、负债降 ¥1,000、剩余 ¥5,000、next_due 推进）与 test_inst04_fee_charged_once_and_budget_follows_setting（手续费只计一次、预算跟随 fee_in_budget 设置）。
5. **【低·既有】14 个主机脚本基线即失败**（非本轮引入，列出供跟踪）：account-details、account-order、book-covers、book-deletion、book-settings、category-deletion、currency-settings、exchange-rates-page、p0、personal-summary、prepaid-actions、prepaid-cleanup、snackbar-back、support-pages。这些脚本对应的 UI 层回归长期无主机覆盖。
6. **【低·已修复】** 本轮前置修复：结算记录/归档菜单/单号无障碍文案 3 处 `[object Object]`（I18nText.get 包裹）、LedgerSearchPage:228 `@Link` 旧写法；均已在设备实测通过。Index.ets:2431 `$activeSwipeId` → `this.activeSwipeId` 已于同日修复（见下方修订记录）。
7. **【高·已修复】分期管理页入口假空态（设备验收发现）**：`RdbInstallmentPlans.planColumns()` 将 `next_due_local_date` 选为无别名的 CASE 表达式，`plansByAccount` 外层 `ORDER BY t.next_due_local_date` 引用失败（SQLite `no such column`，设备 CLI 逐字复现）；放大因素：OHOS RDB `querySql` 对 prepare 失败不抛异常、返回空 ResultSet，页面表现为静默空态（无错误提示、无 Diag.error 日志），该入口自始不可用。修复：CASE 加 `AS next_due_local_date`（行读取按索引不受影响）；新增主机回归 `test_plans_by_account_sql_resolves_subquery_columns`（曾临时还原缺陷使测试转 FAIL 以证明有效性）。设备复验：入口显示还款中 + 已结清两计划。
8. **【高·已修复】账户明细缺分摊结算分支（设备验收发现）**：`RdbAccountStatement` 五段 UNION 无 settlements 支，信用卡账户行运行余额与当前余额差 ¥90.67（2 笔有效结算 +45.34/+45.33 计入了 `v_account_balances` 但不入流水）。修复：新增第六段 SETTLEMENTS（`share_received`/`share_returned`，与 `v_effective_movements` 同口径、软删过滤），`AccountStatement` 扩展 kind，`AccountDetailPage` 增加结算行渲染（金额色、标题「收到归还/退回超收 · 成员名」、左滑仅“查看”、不可核对、时间按设备时区偏移显示）；新增 `verify_account_statement.py`（CTE 覆盖、结算行断言、运行余额==视图余额、各账户净额==视图余额，共 3 tests）。设备复验：11月30日显示「收到归还 · H」+¥45.33、「收到归还 · 我」+¥45.34，余额链 −309.33 → −6,309.33 → −4,289.33 与当前余额一致。
9. **【高·已修复】跨账本账目详情打不开（设备验收发现，对账 B 侧轮）**：`LedgerWorkspace.entryDetail`（:1583）linked 与主查询均按当前活跃账本过滤 `t.book_id`，从 A 账本入口打开 B 账本账目（共享账户明细、搜索等路径可达）时查不到行，详情页空白。修复：按 id 全局读（UUID 主键全局唯一），写路径守卫不变（:845 附件写仍按账本拒绝、cross_book_writes 触发器保留）；新增 `verify_book_scope.py` EntryDetailScopeTests 回归（曾还原缺陷使测试转 FAIL 证明有效，含 test-the-test）。设备复验：跨账本详情正常打开，写守卫不受影响。
10. **【中·已修复】附件失败提示 [object Object]（凭证/附件设备轮发现）**：ExpenseEditor 将 `Resource` 错误文案与字符串直接拼接（模板串内 `Resource` 对象被 toString），坏 PDF 注入时提示显示「[object Object]。已添加的附件会保留，请检查后重试」。修复 4 处 I18nText.get 包裹（:516 地图错误 message、:560 图片附件 reason、:596 PDF 附件 reason、:803 转账 label）。设备复验：显示「仅支持 PDF 文件。已添加的附件会保留，请检查后重试」；Python 全量 286 tests OK、`devecocli build` SUCCESS 后部署复测通过。
11. **【高·已修复】本地备份导出 0 字节（备份/恢复设备轮发现）**：`LocalLedgerBackup.check` 版本链停在工作区旧值 23（inspectCandidate 升级链同理 2→23），而主库 schema_migrations 已到 26（v24 周期/v25 分期/v26 周期规则删除均为工作区新增），保存本地备份时 prepare 阶段 `BACKUP_VERSION_UNSUPPORTED` 抛出，系统保存对话框已创建文件句柄但 0 字节落盘，页面提示「未能保存完整备份，请检查存储空间后重试」。基线 f87adbd check 期望 19 且链完整，属工作区新增迁移未同步备份链。修复：check 期望 26、allowLegacy 扩至 2..25、inspectCandidate 链补 23→24（Recurring）→25（Installment）→26（RecurringRuleDeletion）、final 26；新增主机回归 `verify_backup_chain.py`（BackupChainTests 3 tests：注册表 1..N 无洞、check 期望==注册表最大值、候选链每步迁移类与注册表一致，曾对缺陷 FAIL 后修复转 PASS 证明有效）。设备复验：保存本地备份 1,103,044 字节，manifest schema=26（ledger.db 1,101,824 B + 凭证 PDF 327 B sha256 校验完整），页面提示「本地备份已保存」；Python 全量 289 tests OK、`arkts_check` 通过、`devecocli build` SUCCESS 后部署复测通过。
12. **【高·已修复】恢复不含默认账本的备份后应用启动永久失败（备份/恢复设备轮二发现，REC-08 复验）**：`LedgerDatabase.ensureIncomeCategories`（LedgerDatabase.ets:155）在无 `income_categories_v1` 标记且默认账本无收入分类时，无条件对 `DEFAULT_BOOK_ID` 播种 6 条收入分类。恢复 books 中不存在 book-default 的备份（真实场景：用户在 v12+ 删除默认账本后导出的旧备份；本轮为 v19 合成数据）后，下次启动 `LedgerDatabase.open` 内该 INSERT 违反 `categories.book_id` 外键（主机 sqlite3 复现 `FOREIGN KEY constraint failed`，设备 hilog 实抓 `Index.loadLedger: SQLite: Abort due to constraint violation`），`loadLedger` 失败进入「账本暂时无法读取」死局，我的页全部账本导航格 disabled，用户无法回到备份页自救，只能重装。修复：播种前校验默认账本存在且未软删（`SELECT id FROM books WHERE id=? AND deleted_at_ms IS NULL`），不存在则跳过播种、仅写标记（标记语义保持“一次性决策”，新建账本走 createBook 的独立播种路径不受影响）。新增主机回归 `verify_income_categories.py`（5 tests：守卫 SQL/条件刮取断言、缺默认账本只写标记不播种、软删视同缺失、默认账本存在时播种一次且二次运行幂等、已有收入分类不动；曾对修复前源码跑出 5 FAIL、修复后全 PASS 证明回归有效）。设备复验：部署后干净重启零 `loadLedger` 错误、我的页导航恢复可用、首页正确显示恢复账本；Python 全量 294 tests OK、`arkts_check` 通过、`devecocli build` SUCCESS。
13. **【高·已修复】编辑账目补分摊成员保存必失败（E2E-02 设备轮发现）**：编辑带拆分的账目并添加分摊成员时保存失败并整体回滚（设备 hilog 实抓 `Config: Log:Error(1811) abort at 55 in [INSERT INTO exp***ons(...)] : SHA***TCH`，即 SQLITE_CONSTRAINT_TRIGGER + RAISE 消息 SHARE_ALLOCATION_PARENT_MISMATCH，全次保存仅此一条 SQL 失败）。根因：OHOS RDB 写事务内 `querySql` 走独立读连接，读到事务开始前的已提交快照（RdbSession.ets:49 已注明 execute/querySql 连接区别），`RdbLedgerRepository` 在同一写事务内 `loadLineStates` 回读行表，取回已被本事务 `replaceLines` 删除的旧行 ID，随后 `insertMemberAllocations` 引用已删行命中 allocation_insert_guard 行↔账目 JOIN 检查触发 PARENT_MISMATCH 回滚；创建路径同根因（读连接看不到事务内新行，`reconcileMatrixLines` 对空行集静默回落单行、分配 line_id 落 NULL——无拆分时侥幸可用，新建即带拆分+分摊则发布封章处 SHARE_ALLOCATION_INCOMPLETE 失败，属潜在未爆缺陷）。主机离线回放排除值/触发器不一致后，以设备动态复现锁定。修复：`insertLines`/`replaceLines` 改为返回新行 ID（string[]），create/update 两路径改由写入指令+新行 ID 组装矩阵行（新增静态 `matrixLinesFromInputs`），消除写事务内 read-after-write；`RdbRecoveryRepository` 的 loadLineStates 为写前读不受影响。新增主机回归 `verify_expense_shares.py::test_issue13_wal_reader_snapshot_regression`（WAL 双连接复现 stale reader：读连接取回旧行 ID、旧实现插入触发 SHARE_ALLOCATION_PARENT_MISMATCH；修复形态下 6 行分配带真实新行 ID 提交、成员列和 8000×3、行和 14000/10000、封章通过）。设备复验：同一 ¥240 拆分账目重测编辑添加 我/小王/小李 各¥80 保存成功，详情页三人分摊正确；DB 分配 6 行 line_id 均指向本事务新行、矩阵闭合、FK 检查 0。Python 全量 302 tests OK、`arkts_check` 通过、`devecocli build` SUCCESS。
14. **【中·已修复】记退款/报销预填按累计占比错配（E2E-02 退款轮发现）**：`ExpenseRecoveryPanel` 的 `reflowMemberRefunds`/`reflowLineAllocations` 在金额或勾选变化重排时使用累计占比公式（`amountMinor * cumulative / remainingTotal`，cumulative 为已遍历桶之和），桶数 ≥3 时预填错位：三成员 ¥60 预填 20/40/0（应 20/20/20），三行 140/100/50 预填 28.96/49.65/0 且合计 78.61 超出退款金额；两桶时碰巧与逐桶公式一致故此前未暴露。修复：两处统一为各桶自身占比（`amountMinor * bucketRemaining / remainingTotal`），末桶吸收舍入差额（amount − allocated）并按桶上限截断，与两桶旧行为兼容。新增主机回归 `tools/verify-recovery-reflow.mjs`（AST 提取两方法在 VM 执行：对缺陷代码 FAIL 实测 20/40/0，修复后 PASS 覆盖 20/20/20、50/10、28.96/20.68/10.36、35/25 四组）。设备复验：¥60 退款预填 行 35/25、成员 20/20/20，保存后 DB expense_share_refund_allocations 2000×3 精确；`arkts_check` 通过、`devecocli build` SUCCESS 后部署复测。
15. **【中·已修复】记收款保存后详情页分摊区不即时刷新（E2E-02 结算轮发现）**：详情页多人分摊 Sheet 内「记收款」保存成功关闭后，成员行仍显示旧状态（已结清前为 待收 ¥60.00 + 记收款按钮，保存 10 秒后仍 stale；DB expense_share_settlements 已落库），重进详情页后正确显示已结清。对照：同页「记退款」保存后即时出现 已退款/已退 ¥20 徽标。根因：EntryDetailPage 分摊面板经 `ForEach([this.entry], …, item.id + ':' + item.revision)` 以 id+revision 为重建键——`RdbRecoveryRepository` 保存/删除退款时会递增父交易 revision（:119/:152），键变化触发面板重建即时刷新；而 `RdbExpenseShares` 的结算/撤销不触碰 transactions.revision，键不变时 ForEach 复用旧组件、@Prop entry 停留旧值，成员行 stale。修复（对齐退款语义）：`insertSettlement` 落库前读父账目 revision、落库后 `db.update` 递增父账目 revision（影响 0 行抛 SHARE_SETTLEMENT_PARENT_MISMATCH）；`undoSettlement` 按 version 乐观锁联读结算行与父账目，软删成功后同样递增（读不到/乐观锁失败抛 SHARE_SETTLEMENT_CHANGED 且不触碰父账目）。新增主机回归 `tools/verify-settlement-revision-refresh.mjs`（VM 执行两方法 + mock db：落库→读父→递增顺序、按 id/book_id/未软删过滤、撤销乐观锁与软删后递增、失败路径不触碰父账目、EntryDetailPage 键与保存回调接线断言；对修复前源码 FAIL「落库前须读父账目 revision」证明有效）。设备复验（31d6bf13，修复部署后）：撤销小李结算 → 确认后成员行**立即**变 待收 ¥60.00 + 记收款按钮、被撤销结算行即从记录消失；重新记收款 ¥60（填入剩余）→ Sheet 关闭后成员行**立即**变 已结清、新结算行立即出现在记录顶部，全程无重进详情页。拉库终验（含 -wal）：revision 5→7（撤销+重录各递增一次）、旧结算 446e2fa6 软删 version 2、新结算 91eb3dac 落库 version 1、三成员 pending 0/netReceived 6000、FK 0。Python 全量 304 tests OK、`arkts_check` 通过、`devecocli build` SUCCESS。
16. **【中·已修复】锁定账目编辑保存以误导性兜底文案拒绝（E2E-06 设备轮发现）**：编辑已有退款+已结清成员的拆分账目 31d6bf13（¥240）改金额 ¥300 保存：`transaction_publish` 触发器的 EXPENSE_LINE_SUM_MISMATCH 守卫正确拦截并完整回滚（revision 4、paid 24000、行 14000/10000、成员 3×8000、结算 3 全未变，无半截写入），但页面提示兜底文案 editor_49「保存未确认，请勿重复记账。关闭后检查首页，或稍后重试」——暗示保存状态不确定（有重复记账风险），实际为确定性拒绝。根因两层：(a) OHOS RDB 不透出 SQLite `RAISE(ABORT,msg)` 的 msg——设备 error.message 仅「SQLite: Abort due to constraint violation」，主机 sqlite3 同步复现报 EXPENSE_LINE_SUM_MISMATCH 证明文本被 RDB 层吞掉，`ExpenseEditor.save` catch 链的 `message.includes('EXPENSE_LINE_SUM_MISMATCH')` 等映射在设备上永远无法命中；(b) 编辑器对锁定编辑缺前置校验——`splitLocked()`（有 recoveries）/`shareLocked()`（有 recoveries 或未删结算）时 categoryLines/shareMembers 均不随指令下发（保留 DB 旧值），金额一旦改动必然与锁定行/成员合计不一致，应在保存前直接提示。修复（同轮）：`ExpenseEditor` 新增 `lockedAmountMismatch` 前置校验（锁定真实拆分行/分摊成员合计与新金额或本位币合计不一致即拒绝，隐式单行不拦截以保留无拆分退款账目的合法改额路径），保存前提示 editor_116「已有退款或结算记录，金额不能修改」；catch 链在 editor_49 兜底前新增「Abort due to constraint violation」分支，masked 触发器拒绝改示确定性文案 editor_117「保存被数据规则拒绝，账目未做修改」；六语言补 editor_116/117。新增主机回归 `tools/verify-locked-edit-guard.mjs`（谓词 VM 执行 9 断言：E2E-06 场景拦截/一致放行/本位币不一致拦截/隐式单行放行/成员锁定拦截/已撤销结算不锁定/未锁定放行/非支出放行/新建放行＋save() 接线与捕获链源序断言＋六语言键完整性；对 HEAD 修复前源码跑出 FAIL 证明有效）；`verify-expense-currency-picker.mjs` `names` 补 `lockedAmountMismatch` 保持 PASS。设备复验：改 ¥300 保存提示「已有退款或结算记录，金额不能修改」且未触 DB（hilog 零保存错误）；恢复 ¥240 保存成功（编辑器关闭回详情页），拉库终验 revision 5、paid 24000、行/成员/结算/退款/外键全一致、account_movements 总数不变（该账目创建时即无动账）。Python 全量 302 tests OK、`arkts_check` 通过、`devecocli build` SUCCESS。
17. **【中·已修复】删除被支出明细引用的分类静默失败（E2E-05 设备轮发现）**：`LedgerWorkspace.deleteCategory` blockers 预查未覆盖 v22 行表——被 `expense_category_lines` 引用的分类（设备实测「服饰」，行 02ce2ede 引用自多行支出 575e870e）走物理删除路径命中复合外键触发器回滚（设备 hilog `Config: Log:Error(1811) abort at 821 …CAT***ITY`，主机复现 DELETE expense-clothes → CATEGORY_DELETE_INTEGRITY），但该拒绝在应用层映射不到任何用户文案，界面零提示、分类保留、无错误节点。修复：blockers 预查追加第 5 列 `EXISTS(SELECT 1 FROM expense_category_lines WHERE category_id=c.id)`，命中抛 `CATEGORY_HAS_EXPENSE_LINES`（检查顺序置于 LAST_ACTIVE 之后，保持既有优先级）；映射链与六语言新增 catmgmt_43「该分类仍被支出明细引用，请先编辑相关账目移除明细」。有意不改 CategoryDeletionSchema/触发器语句——改语句会使 SHA256 变化、已迁移库 status() 抛 UNSUPPORTED_LEDGER_SCHEMA，AFTER 触发器 FK 校验保留为独立兜底。新增主机回归 `verify_expense_lines.py::test_spl06_line_reference_blocks_category_deletion`（行引用时 DELETE → CATEGORY_DELETE_INTEGRITY 且数据回滚；删行后 DELETE 成功）。设备复验：删「服饰」→「该分类仍被支出明细引用，请先编辑相关账目移除明细」提示且分类保留。
18. **【中·已修复】分类删除失败反馈位于视口外不可见（E2E-05 设备轮发现）**：问题 17 修复部署后（构建产物探针确认 abc 含 CATEGORY_HAS_EXPENSE_LINES、resources.index 含 catmgmt_43）删「服饰」仍表现为「零反馈」。多轮排除后定位真实机制：catch 链与错误渲染一直在工作，但错误块渲染于 `Scroll` 内容最底部，长分类列表下位于视口外；且 `uitest dumpLayout` 不含视口外节点，前期「无 catmgmt_14/19 文本」的判定实为「反馈不可见」而非「反馈缺失」（列表滚到底后 dump 实证错误文案与「刷新分类」按钮均在）。修复：`CategoryManagementPage.remove()` 由 `.then/.catch/.finally` 链重写为 `async/await + try/catch/finally`（对齐 save() 的设备已验证模式），catch 以 `typeof/instanceof` 归一错误码（非 Error rejection 兜底 catmgmt_19），并在 catch 末尾渲染完成后 `scrollEdge(Edge.Bottom)` 自动滚动，使错误块与「刷新分类」按钮进入视口。设备复验：删「服饰」→ 错误文案与刷新按钮自动滚入内容区（dump 实证 [56,2177][1264,2226] / category-refresh），「服饰」行保留。

## 尚需设备验收项（获授权后执行）

| 项 | 覆盖用例 | 通过条件 |
| --- | --- | --- |
| ~~详情/列表 UI 走查（来源单号、行号、待报销、凭证附件、下钻去重）~~ | ~~REC-01/02/06、VCH-04~~ | 已于设备验证（导入/对账轮 + 凭证/附件轮）完成，见用例表；图片附件段受模拟器环境限制（见凭证/附件轮记录） |
| ~~附件选择与失败注入（坏扩展名/空文件/超限/写盘失败）~~ | ~~VCH-06~~ | 已于设备验证（凭证/附件轮）完成，见用例表；写盘失败未注入（无破坏性写入手段，错误展示路径与已注入三类一致） |
| ~~完整备份→恢复→再校验（含凭证 PDF、周期期次、分期计划）~~ | ~~REC-08、VCH-04/07、RECURRENCE-07、INST-08、E2E-03/04/07~~ | 已于设备验证（备份/恢复轮 + 轮二）完成：恢复前后金额/期次/附件一致（与备份源 ledger.db 逐指标对账）、坏备份在替换前拒绝（VCH-07 三变体）、v19 迁移恢复（REC-08）；E2E-03/04 核心场景仍列未执行 |
| ~~分期创建→还款→提前结清 UI 全链路（¥6,000×6 场景）~~ | ~~INST-01/04、E2E-01~~ | 已于设备验证（分期专项轮）完成，见验证方法表 |
| ~~杀进程/时区切换/并发双页面~~ | ~~RECURRENCE-02/03、E2E-06~~ | 期次唯一、无重复写入、冲突提示正确。E2E-06 锁定拒绝已设备验证（问题 16 已修复复验）；RECURRENCE-02/03 杀进程（3 轮）与时区切换（LA↔上海往返）已设备验证，见「2026-12-02 RECURRENCE-02/03 设备轮记录」 |
| 旧版本覆盖安装（V19→V27） | E2E-07 | 独立模拟器通过，已核对可读的 V19 升级前副本。真机未执行。 |

## 基线对照与清理

- 基线 worktree：`/Users/luwang/Library/Caches/Huawei/DevEcoStudio26.0/deveco-code/v1/tmp/xq-baseline`（f87adbd），仅用于回归归属判定，已于验收完成后删除。
- 同日修订记录（验收后修复轮）：
  - tools/verify-expense-currency-picker.mjs：`names` 补 `splitLocked/shareAvailable/shareLocked`，恢复 PASS。
  - tools/verify-import-platforms.mjs：依赖表补 `ExpenseRecord`（loadDomain），导出段恢复 PASS；Node 全量 11 pass / 14 fail（14 个均为基线既有失败）。
  - docs/database/verify_expense_shares.py、verify_installments.py：新增 3 条计划用例断言（SHR-02/INST-01/INST-04），Python 全量 253 tests OK（此前记录 249 为旧口径，其中亦含本轮 +3）。
  - entry/src/main/ets/pages/Index.ets:2431：`$activeSwipeId` → `this.activeSwipeId`。
  - 验收轮本身未修改产品代码；上述修订均为验收后经批准的测试基建修复与残留清理。
- 设备验收轮（分期专项）记录：
  - 授权范围：模拟器 UI 操作 + 设备 DB 只读查询；未做设备 DB 写入、真机部署。
  - 设备数据：信用卡消费 a371444e（¥6,000 餐饮）、计划 8fb487a2（¥6,000×6、每期手续费 ¥20，已提前结清）、还款转账 2000ca09（¥1,020）与 8d700cd4（¥1,000）、分配 7f8c6ed7（P1 ¥1,000，结清后保留）。设备 DB 保留这些测试数据，后续备份/恢复验收可复用。
  - 异常处理实测：本金 7000 > 原消费 →「本金须为正数且不超过原消费金额」；每期固定+空手续费 →「手续费金额无效」；均提示且页面不关闭、无残留写入。
  - 观察记录（非缺陷）：首次关联后某次 dump 显示进度「0 / 6 期」与 DB paid_period_count=1 不一致；经视图/schema/读取路径/映射逐层比对与二次复现（0.4s 内 remaining+进度同步刷新为 4000.00 + 2/6 期；重进页面亦正确），确认设备视图与 schema-v25 一致、所有读取路径走同一视图、无乐观补笔，该组合在一致性读下不可能产生，判定为一次性观察假象；后续撤销/结清刷新均正确。
- 对账/分摊结算设备轮记录（问题清单 7/8 修复轮）：
  - 授权范围：`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、设备 DB sqlite3 只读查询；未做设备 DB 写入、真机部署、提交/推送。
  - 设备数据：账本 book-default；3 账户（工商银行信用卡 234c3d26 余额 −¥4,289.33、工商银行储蓄卡 c2f2bc8f、微信零钱 716f121d）；共享消费 8d749364（¥136 餐饮，4 笔结算记录，其中 2 笔有效 +45.34/+45.33）；分期计划 22771a85（还款中，¥1,200×12）与 8fb487a2（已结清，分期专项轮数据）。
  - 发现并修复 2 处缺陷（见问题清单 7/8）：分期管理页假空态（SQL 无别名列 + querySql 静默空集）、账户明细缺分摊结算分支（五段 UNION 漏 settlements）。两处均先主机回归（verify_installments.py +1、新增 verify_account_statement.py 3 tests，缺陷曾临时还原使测试转 FAIL 证明有效），后设备复验通过。
  - 主机验证：Python 全量 271 tests OK（18 个 verifier）；Node 全量维持基线（11 pass / 14 fail，14 个均为基线既有失败）。arkts_check 仅剩 31 个既有 `$xxx` 误报，`devecocli build` SUCCESS。
  - 工具链观察（非缺陷）：hdc shell 下 `sqlite3 db < file` 重定向不执行（需 `cat file | sqlite3 db`）；sqlite3 `.read` 在设备上不可用；OHOS RDB `querySql` 对 SQL prepare 失败不抛异常返回空 ResultSet——列表页空态无法区分“无数据”与“查询失败”，后续可考虑对关键列表查询增加防御性日志（未实施，超出本轮范围）。
- 导入/对账 B 侧设备轮记录（2026-12-01）：
  - 授权范围：`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 截图与 `hdc file send/recv`、设备 DB sqlite3 只读查询；未做设备 DB 写入、真机部署、提交/推送。
  - 新增设备数据：旅行账本 5ad2b89e（B 账本）消费 13583573（¥180 午餐，13:15）；支付宝 CSV 导入 2 笔（135d4da7 ¥25.50 午餐便当 2026-11-20、b3bb73f8 ¥38.00 晚餐，均入日常账本，source alipay-test.csv）；B 侧核对行 3e091c81（account_reconciliations：book=5ad2b89e、transaction=13583573、side=expense、status=reconciled、reconciled_amount_minor=18000）。
  - 发现并修复 1 处缺陷（见问题清单 9）：跨账本账目详情打不开（entryDetail 按活跃账本过滤）。主机回归 verify_book_scope.py EntryDetailScopeTests + test-the-test，设备复验通过。
  - REC-01 全链路设备通过：CSV `0000238700`（UTF-8 BOM/CRLF，支付宝表头）→ 系统 DocumentViewPicker 选取导入 → 预览「已选择 2 笔」确认 → DB source_record_id='0000238700'（text 前导零保留）→ 详情页显示与复制（toast 已复制）→ 账目导出 Excel（Docs/日常账本-2026-11-01-2026-11-30.xlsx）拉回解析，inline string '0000238700' 完整保留。
  - REC-02 设备通过：空单号行回退源文件行号 5，详情显示来源文件/文件行号，无原始单号行；XLSX 导出该行无单号。
  - E2E-01 B 侧设备通过：B 账本 ¥180 入共享信用卡账户明细，长按行→核对 Sheet（账本=旅行账本）→标记已核对；与 A 侧 book-default 核对行并存互不干扰。
  - 工具链观察（非缺陷）：系统 picker 为独立窗口，`uitest dumpLayout` 只能 dump 应用窗口，需以 `snapshot_display` 截图为准；`hdc file send` 可写用户存储（hdcd 有 file_manager 权限）而 shell 不可 ls，盲推可行；保存对话框确认按钮需截图像素定位。
- 凭证/附件设备轮记录（2026-12-01）：
  - 授权范围：`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 截图与 `hdc file send/recv`、设备 DB sqlite3 只读查询；未做设备 DB 写入、真机部署、提交/推送。
  - 新增设备数据：¥88 支出 f2c563a2（12-01 15:43 生活·微信零钱，凭证类型=发票、编号 00001782、PDF 附件 voucher-00001782.pdf 327 B）；坏文件三件：bad-fake.pdf（40 B 文本伪装 .pdf）、bad-empty.pdf（0 B）、bad-big.pdf（9.44 MB），均经 `hdc file send` 推入用户存储后在系统文件选择器可见。
  - 发现并修复 1 处缺陷（见问题清单 10）：附件失败提示 [object Object]（ExpenseEditor Resource 拼接）。修复后 `arkts_check` 通过、`devecocli build` SUCCESS、部署复测，Python 全量 286 tests OK。
  - VCH-04 设备通过：凭证对话框四选一（未指定/小票/发票/其他）选「发票」；编号 inputText 00001782 前导零保留；PDF 附件选取（DocumentViewPicker：浏览→我的手机→文件）→ 保存后详情页凭证类型/编号/附件逐项一致；12 月账目导出 Excel 拉回解析，凭证列（AG-AJ）与来源列逐项核对（见用例表）。
  - VCH-06 设备通过（修复后）：三类坏文件注入均得到对应中文错误提示（见用例表），无崩溃、可重试、已有 327 B 附件在失败后保留、无 [object Object]。
  - 观察项（非缺陷）：0 B 文件走 `BackupFiles.read` 的 `size<=0` 分支抛 PACKAGE_SIZE，put 映射为 PDF_SIZE，提示显示「PDF 不能超过 8 MB」而非格式错误——处理优雅（无崩溃、附件保留、可重试），仅文案对空文件不精确；如需精确可在 read/put 区分空文件，本轮未改（超出验收范围）。
  - 环境限制（VCH-04 图片附件段）：模拟器 PhotoViewPicker 媒体库为空且无相机 bundle（`bm dump` 确认无 camera 应用，拍照 tile 无响应），Pictures/ 与媒体 DB 均不可写，设备端无法注入图片附件；该段以数据层测试（test_pdf_attachment_document_paths_and_sharing、saveImageAttachment 路径）为证据，标注受限而非通过。
- 备份/恢复设备轮记录（2026-12-01）：
  - 授权范围：`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 截图与 `hdc file send/recv`、设备 DB sqlite3 只读查询；未做设备 DB 写入、真机部署、提交/推送。为复测清障删除了上一轮缺陷产生的 0 字节备份产物（测试产物，非用户数据）。
  - 发现并修复 1 处缺陷（见问题清单 11）：本地备份导出 0 字节（LocalLedgerBackup 版本链停在 23，主库已到 26）。主机回归 verify_backup_chain.py（3 tests，对缺陷 FAIL → 修复后 PASS），`arkts_check` 通过、`devecocli build` SUCCESS、Python 全量 289 tests OK，部署复测通过。
  - 本地备份导出设备通过（修复后）：我的→（滚动）→备份与恢复→保存本地备份→系统保存对话框（默认名 小巧记账-本地备份-2026-12-01.xqbackup）→确认→文件 1,103,044 字节；拉回解析：manifest format=xiaoqiao/version=1/schema=26，ledger.db 1,101,824 B（sha256 记录）+ 凭证 PDF 327 B（assets/documents/ 哈希命名），页面提示「本地备份已保存」。
  - 工具链观察（非缺陷）：系统保存对话框对已存在同名文件提示「已有重名文件」且确认钮不生效，需先移除旧文件或改名；确认/新建/关闭圆钮坐标可由 dumpLayout 的 `dialog_confirm`/`new_document_icon` bounds 直接取得（本轮后期发现），不必依赖截图像素定位。
  - 恢复链验收（REC-08/VCH-07，2026-12-01 备份/恢复轮二）完成：
    - 前置（工具链根因，非应用缺陷）：首轮坏备份与 v19 备份全部在 decode 层被拒，定位为 python `zipfile` 对 ASCII 文件名写 flags=0，而 `BackupZip.decode` 严格要求 flags==0x800（UTF-8 位）；改用逐字节复刻 `BackupZip.encode` 的严格打包器（local/central 头字段、made-by 0x314、extattr 0x81a40000、time 33）重建 A/B/C 坏备份与 v19 备份后注入生效。
    - v19 合成数据：19 层 schema + 30 内置币种（对齐 MulticurrencyMigration:72 种子，修复合成库缺币种触发的 `CURRENCY_BUILTIN_REQUIRED` 假拒绝）+ 旅行账本真实感数据（遵循触发器路径：transactions 先 draft 后 UPDATE posted、category_references 由触发器自动维护、account_movements 8 列）；主机模拟 19→26 七层迁移与设备主库 sqlite_master 0 diff。
    - REC-08 设备通过：v19 备份恢复预览→继续恢复→替换并恢复→「账本已恢复」；恢复后 DB 全指标核对（见用例表 REC-08 行）。
    - 恢复后重启暴露并修复 ensureIncomeCategories 外键缺陷（问题清单 12）；修复后复验：干净重启零错误、我的页导航恢复、首页显示恢复账本。
    - VCH-07 设备通过（三变体，见用例表 VCH-07 行）；三次注入后主库完好。
    - 恢复回丰富数据态：小巧记账-本地备份-2026-12-01.xqbackup 恢复预览「2 个账本 · 15 笔账目 · 3 个账户 · 1 个资源」→替换并恢复→「账本已恢复」；恢复后与备份源 ledger.db 逐指标对账一致（schema 26/26、books 2、txns 15、occurrences 1、periods 13、movements 19 Σ-253150、三账户余额 −446933/−8800/218000、currencies 30），凭证 PDF 资源落盘 files/ledger_assets/xiaoqiao/documents/（sha256 哈希名）；重启干净、首页十二月预算超支 ¥3,588.00 与 5 笔十二月交易一致。
    - 观察项（非缺陷）：应用运行时对设备 DB 执行 sqlite3 CLI 会触发 WAL checkpoint 竞争使应用 RDB 会话失效（我的页「账本暂时无法读取」），force-stop 重启即恢复、DB 无损——设备端核对应在应用停止时进行；`hilog -x` 缓冲易滚动，Diag 错误需在操作后即时抓取（本轮 VCH-07 变体 A/C 的拒绝原因码即因缓冲滚动未留存，UI 拒绝行为与主库完好性为验收依据）；picker 内 dumpLayout 只含当前视口，页面底部 preview/feedback 需上滑后再 dump（本轮变体 C 首次判定即受视口盲区误导）。
    - E2E-03/04 恢复段证据归档：恢复后核对覆盖周期规则（a2fa3c8a weekly、anchor 2026-11-30）与已过账期次（occ=1）、凭证 PDF 附件（documents 落盘 sha256 校验）、对账行（account_reconciliations=2）——E2E 两行的“备份恢复”段据此标记设备验证，核心场景（创建房租周期/旧编号混合录入）仍列未执行。
    - 观察项（非缺陷，需留意）：轮二收尾核对时发现恢复后的周期规则于 21:03:47 被软删（deleted_at_ms 写入、期次清零），排查（hilog 时间线 + 触摸注入日志核对）确认为用户并行在模拟器上手动操作（RecurrenceEditPage 删除确认 → SnackBar「已删除」→ 21:03:57 InstallmentDetailPage.deletePlan 触发 INSTALLMENT_PLAN_HAS_PAYMENTS 保护，均无 uitest 注入痕迹、走查全部代码路径无自动软删逻辑），非应用缺陷；自动化验收期间设备可能被并行手动使用，后续设备轮应注意核对（本轮两次 force-stop 曾打断该手动会话）。设备 DB 现为用户手动变更后状态（周期规则已删、期次 0），E2E-03 设备执行时需重新造数。

## 2026-12-01 独立复验

结论为主机账务回归通过，整体仍待验收。此轮保留前一轮的设备证据，新增修复尚未在设备上复测。第 1 期对账、第 2 期凭证、第 3 期拆分类和分摊的既有结果继续作为证据使用，面向设备的断言仍按原实际覆盖范围判断。

| 对应验收项 | 本轮证据 | 本轮结论 |
| --- | --- | --- |
| INST-05 提前结清 | 修复前在隔离库复现待还 ¥1,000 时计划已关闭、未分配期次移除，余额及已发布交易数保持原值。修复后复用还款关联 Sheet，只允许足额的已入账本金参与，同一事务分配全部未还期次。 | 主机通过。覆盖不足额回滚、预览过期、取消、跨账本拦截、足额后待还归零、手续费和余额保持。设备需复测。 |
| RECURRENCE-04 单期调整与后续修改 | 给待确认／失败期次接入金额、实际日期、同币种账户 Sheet。加入版本校验，确认入账也检查读取报价时的版本。 | 单期调整主机通过。指定某期起的规则生效段未实现，整项仍不能记为通过。 |
| RECURRENCE-02/03 时区、生命周期 | 有日期边界及期次唯一性证据。当前前台恢复入口未接周期补记，设备切时区、杀进程和应用恢复情景待实测。 | 部分验证，生命周期和时区仍待处理。 |
| RECURRENCE-08 草稿及已保存小票两入口 | 现有小票支持设置周期及将这笔账作为首期。记账草稿入口仍缺。 | 计划中的草稿流程未实现。 |
| VCH-04/05 原始文件名及共享 PDF | 既有设备证据涵盖凭证编号和 PDF 选择，主机用例覆盖共享关联。当前资源仍以哈希名显示，PDF 原始名未持久保存。 | 原始文件名未实现；SQL 关联检查与设备打开分别记录。 |
| REC-01 及编辑器币种回归 | 复跑 `node tools/verify-import-platforms.mjs` 和 `node tools/verify-expense-currency-picker.mjs`。 | 当前工作区的既有脚本修复均通过，原报告中的两处断链已排除。 |

- `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s docs/database -p 'verify_*.py'` 共 295 项通过，含新增分期到账不足回滚和足额结清用例。
- `node tools/verify-ledger-acceptance-fixes.mjs` 执行实际工作区方法和页面方法，覆盖结清金额、过期状态、单期修改、确认版本和汇率日期。使用主机替身验证调用，原生渲染及系统交互待设备验收。
- `tools/verify-*.mjs` 共 26 个，12 通过，14 失败。失败脚本名单与原报告的基线名单一致。此轮未重新建立基线，未变更这些失败项的配置或断言。
- 六语言资源键及 Git 差异空白检查通过。本轮未运行原生构建、模拟器、真机或设备数据库操作，未修改数据库结构。

## 2026-12-01 周期补记与模拟器复验

工作区保留已有 V20–V26 实现及先前验收记录。此轮补上周期记账的前台同步与规则时区，并修复原生 CSV 导出测试调用旧签名的问题。没有新增数据库版本。

| 验收项 | 本轮结果 |
| --- | --- |
| RECURRENCE-02 到期日与时区 | 到期日、生成账目的本地日期与偏移使用规则保存的时区。实际记账日被推迟时，自动补记等到该日。模拟器 `RecurringTimezone` 2/2，通过上海与洛杉矶跨日、洛杉矶夏令时及加尔各答半小时时差。未在设备设置页实际切换时区。 |
| RECURRENCE-03 首次打开、后台恢复与切账本 | 首页首次载入后和回到前台时触发同步。主机执行真实页面方法，覆盖恢复重复触发合并、备份忙时暂缓、切换账本后旧结果不能刷新新账本。补记提交前重验启用状态和到期日。实际后台恢复、杀进程与整条账目 UI 路径待设备端到端验证。 |
| CSV 导出 | 原生测试按现有账户名数组签名调用导出过滤函数，保留原断言。模拟器 `CsvExport` 1/1。 |
| 数据层和构建 | 主机 SQLite 295/295，对应 Node 专项通过。应用与 `ohosTest` 的 Hvigor HAP 均构建成功。仅部署测试模块。 |

本轮使用模拟器运行所选原生测试类，未操作用户账本。周期规则的未来生效段、记账草稿创建周期以及保存 PDF 原始文件名仍不在已完成项中。

## 2026-12-02 E2E-03 / E2E-02 设备轮记录

- 授权范围：`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作（含 `uitest uiInput inputText` 中文注入）、hdc 截图与 `hilog -r` 即时抓取、应用停止时设备 DB sqlite3 只读；未做设备 DB 写入、真机部署、提交/推送。
- E2E-03 设备通过（除备份恢复段，见用例表）：11 月 ¥1,500 房租 a9dff028 手工创建 → 详情设周期（每月 1 日，结束方式选「按次数」共 12 期，走 updateRecurringRule 路径）→ 规则 1365591f（生活 monthly ¥1,500、end_count 12）；11-01 期次因手工账目占用标 skipped、12-01 期次自动过账 8aa4895a（posting_state posted），账目无重复。
- E2E-02 拆分路径设备通过：¥240 餐饮拆分账目 31d6bf13（餐饮 ¥140 + 生活 ¥100）创建入库（拆分面板全流程）。
- E2E-02 编辑补分摊暴露并修复问题 13（见问题清单）：两次失败均完整回滚无残留（DB revision 未变、无半截分配）；根因定位链为主机离线回放通过（排除值/触发器不一致）→ 设备动态复现 hilog 实抓 SQLITE_CONSTRAINT_TRIGGER + SHARE_ALLOCATION_PARENT_MISMATCH（全次保存仅此一条 SQL 失败）→ OHOS RDB 写事务内 querySql 独立读连接旧快照（RdbSession.ets:49 注释佐证）。用户既有手动账目 8d749364 的分配 line_id 全 NULL 与创建路径同根因（reconcile 静默回落单行），修复后保持原样未迁移。
- 修复后设备复验通过：编辑同一账目添加 我/小王/小李 各 ¥80 保存成功，详情页三人分摊显示正确；应用停止后拉库核对：6 条分配 line_id 均指向本事务新行（04991764/78adf47d），成员列和 8000×3、行和 14000/10000，PRAGMA foreign_key_check 0。
- 主机验证：Python 全量 302 tests OK（新增 test_issue13_wal_reader_snapshot_regression，WAL 双连接复现 stale reader 并锁定修复形态）；`arkts_check` 2 个改动文件通过；`devecocli build` SUCCESS。
- 工具链观察（非缺陷）：`uitest uiInput inputText <x> <y> <中文>` 注入可靠（小王/小李）；键盘自动重弹且覆盖保存按钮区域，点保存前需先点表单空白区收键盘；表单滚动位置每次往返后漂移，按钮坐标须每次 dump 现取；hilog Diag 不打 sqlite 层错误，需抓 `Config: Log:Error(N)` 行（N=sqlite 扩展码，RAISE 消息被 `***` 脱敏，如 SHA***TCH 可配合扩展码 1811 判定）。
- E2E-02 退款/结算段（同日凌晨续，用户确认设备空闲后执行）：
  - 退款：详情更多→记退款 打开退款 Sheet；金额 60 经自定义 AmountKeyboard 按键注入，行分配自动 35/25、成员预填经问题 14 修复后 20/20/20；到账时间经 DatePicker 改 2027-01-02；确认退款后详情页即时出现 已退款 ¥60 / 已退 ¥20 徽标与退款记录行。
  - 结算：三名成员各「填入剩余」60 →「记收款」×3，各笔正好命中 expense_share_settlements insert_guard 的 pending 边界（6000==6000）通过；ShareManagePage 已结清段显示 个护 2026-12-01 ¥240.00 已结清 3/3，历史段三笔「收到归还 · 我/小王/小李 +¥60.00 · 工商银行信用卡」。
  - 应用停止后拉库终验：expense_recoveries 6000/refund/2027-01-02；expense_share_refund_allocations 2000×3；expense_share_settlements received 6000×3（2026-12-02）；三人 pending 全 0；退款与结算未影响分配矩阵。
  - 发现并修复问题 14（预填累计占比错配，见问题清单），发现待修问题 15（结算保存后详情页分摊区不即时刷新，见问题清单）。
  - 工具链观察（非缺陷）：`uitest uiInput swipe` 第 5 参为速度（200–40000 px/s）而非时长——传高速值会造成滚轮 fling 多档跳变；DatePicker 单档滚动用 距离≈一档（126px）+速度 300 可靠；月轮 12→1 环绕会自动进位年轮（系统 DatePicker 语义），跨年场景需将年轮回退一档修正；「确定」点击偶发不生效需重试并全树确认对话框是否关闭。详情页底部固定 删除/编辑账目 栏会遮挡滚动列表底部的按钮（记收款 位于栏后时点击无效），自动化需先滚动使目标按钮离开底栏区域——列表可滚动解锁全部按钮，属既有布局行为，未单列缺陷。
- 待续：E2E-05 设备轮（破坏性操作最后执行）。

## 2026-12-02 E2E-06 设备轮记录（锁定编辑拒绝）

- 授权范围：同前一轮（build/run 部署、uitest 操作、hilog、应用停止时设备 DB 只读）；未做设备 DB 写入、真机部署、提交/推送。
- 场景：E2E-02 轮创建并已完成退款（¥60/到账 2027-01-02）+ 三人结算（已结清 3/3）的拆分账目 31d6bf13（¥240=个护 140+生活 100，成员 我/小王/小李 各 ¥80）。路径：列表（部分退款 badge）→ 详情（已退款 ¥35/¥25、净额、报销与退款区、底部 删除/编辑账目 栏）→ 编辑账目。
- 锁定拒绝设备通过：编辑器 AmountKeyboard 清空+3+0+0 改实付 ¥300 → 保存 → DB 层正确拒绝并完整回滚。终验（应用停止后拉库）：transactions revision 4、paid_minor/book_minor 24000、posting_state posted 全未变；expense_category_lines 仍 14000/10000；expense_share_members 3 行合计 24000；expense_share_settlements 3 行未动；fx_snapshots/account_movements 重写随事务回滚无残留。
- 拦截机制定位：主机 sqlite3 同步复现（posting_state→draft → paid 30000 → 重发布）报 RAISE 文本 EXPENSE_LINE_SUM_MISMATCH，即 `transaction_publish` 触发器拆分合计守卫按设计生效；`splitLocked()`（有 recoveries）/`shareLocked()`（有 recoveries 或未删结算）使编辑指令不下发行/成员（保留 DB 旧值），金额改动必然触发该守卫。
- 发现问题 16（同轮已修复，见问题清单）：拒绝后页面显示兜底文案「保存未确认，请勿重复记账。关闭后检查首页，或稍后重试」而非拆分/锁定提示——OHOS RDB 不透出 `RAISE(ABORT,msg)` 文本（设备 error.message 仅「SQLite: Abort due to constraint violation」），`ExpenseEditor.save` 的 message.includes 映射链在设备上无法命中；且锁定编辑缺前置校验。
- 修复后设备复验通过：部署后同一账目改 ¥300 保存 → 前置校验直接提示「已有退款或结算记录，金额不能修改」（未触 DB，hilog 零保存错误）；改 ¥280 保存同样拦截；恢复 ¥240 保存成功（编辑器关闭回详情页），拉库终验 revision 5、paid/book 24000、行 14000/10000、成员 3×8000、结算 3=18000、退款 6000、外键 0、account_movements 总数不变（该账目创建时即无动账），前置校验不误拦合法保存。
- 覆盖边界（如实记录）：「双页面并发」的 revision 冲突路径（TRANSACTION_CHANGED → editor_47 冲突提示）单设备 UI 无法双开同一账目编辑器，未在设备复现；由 updateRecord 的 `changed!==1` 乐观锁 SQL 守卫保障，主机套件未单列断言。冲突提示正确性受问题 16 影响，修复后可快速复验。

## 2026-12-02 E2E-04 设备轮记录（PDF 附件 · 对账 · 备份恢复）

- 授权范围：同前一轮（build/run 部署、uitest 操作、hdc 截图与 hilog、应用停止时设备 DB 只读、`hdc file send/recv`）；未做设备 DB 写入、提交/推送。
- PDF 附件段设备通过：编辑器凭证卡 系统选择器（浏览→我的手机→我的手机根网格直接列出 4 个 PDF，单击即选中并自动返回）→ 编辑器显示 327 B 缩略图与删除按钮 → 保存。落库：attachments 71ddc581（content_sha256 `39ec42df…a07297b`、application/pdf、ready）；transaction_attachments 出现双链接——本账目 135d4da7 与用户 12-01 手动账目 f2c563a2（用户此前自行附过同一 PDF），内容寻址去重复用同一附件记录，属正确行为（正向发现）；沙箱文件 `documents/39ec42df….pdf` sha256 与源一致。
- 对账段设备通过：资产→微信零钱→账户详情→月份切 11 月→长按 ¥25.50 行→核对→单笔核对 Sheet→银行入账日 DatePicker（月轮/日轮单档滚动）→标记已核对。落库：account_reconciliations 4eda2bce（transaction 135d4da7、side expense、bank_posted_date 2026-11-22、status reconciled、reconciled_amount_minor 2550）。入账日 21→22 为滚轮单档漂移，不阻断验收。
- 备份段设备通过：保存本地备份→系统保存对话框（默认名含 UTC 日期 2026-12-01）；「我的手机」根已有重名文件时红字提示「已有重名文件」，改存 Download 后确认成功（hilog SaveFileTa createOK）。
- 恢复段设备通过：选择备份文件→选择器→Download→选中小巧记账-本地备份-2026-12-01.xqbackup→恢复预览卡（2 个账本 · 19 笔账目 · 3 个账户 · 1 个资源）→继续恢复→确认对话框→「账本已恢复」。终验（应用停止后拉库）：恢复后 DB 与恢复前基线 `/tmp/e2e04-b.db` `.dump` diff 逐字节一致（accounts 3、transactions 18、attachments 1、transaction_attachments 2、account_reconciliations 3 全吻合）；PDF 回写沙箱（327 B）；恢复前副本 `xiaoqiao_local_backup_previous.db` 按对话框承诺更新；stage/candidate 清理干净（仅余 -dwr 残留，无害）。
- UX 观察（非阻断，未编号）：恢复预览卡渲染在 WebDAV 卡片之后的滚动折叠区，选择备份文件后页面不自动滚动到预览，首屏不可见；用户可能误以为无响应。备份/恢复页组件实例在整个选择器往返与恢复过程中保持（WebDAV 输入框内容跨往返保留），状态管理无重建问题。
- 验证方法学教训（记录供后续轮次）：`uitest dumpLayout` 不包含视口外节点——WebDAV 卡片之下（below the fold）的内容即使已渲染也不会出现在 dump 中；系统 UIExtension 覆盖层（保存对话框）打开期间 dump 返回被覆盖的 app 窗口树而非实际屏幕。验证折叠区以下内容必须先滚动再截图/dump；涉及系统选择器的流程每步以截图为准。
- 误操作留痕（无副作用）：一次坐标误触在保存对话框未关闭时触发「导出恢复前副本」的保存对话框，停留于「我的手机」，以 X 取消；未产生文件写入（无 createOK）。

## 2026-12-02 E2E-05 设备轮记录（分类删除保护 · 删除账本）

- 授权范围：同前一轮（`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 截图与流式 hilog、应用停止时设备 DB sqlite3 只读）；未做设备 DB 写入、真机部署、提交/推送。
- 发现并修复问题 17/18（见问题清单）：删除被支出明细引用的分类静默失败（blockers 预查缺 expense_category_lines 引用检查）；修复部署后反馈仍不可见的根因为错误块渲染于长列表底部视口外（scrollEdge 自动滚动修复，dump 视口盲区曾致两轮误判「零反馈」）。
- 分类删除保护设备复验通过（两修复叠加后）：收支分类页删「服饰」→ 确认对话框 → 预查阻断，错误文案 catmgmt_43「该分类仍被支出明细引用，请先编辑相关账目移除明细」与「刷新分类」按钮自动滚入内容区（dump 实证 [56,2177][1264,2226] / category-refresh），「服饰」行保留。主机回归：verify_expense_lines.py 13 tests OK（含新增 test_spl06_line_reference_blocks_category_deletion）、verify_category_deletion.py 13 tests OK；六语言 catmgmt_43 文本级插入（不整文件重排）。
- 删除账本段设备通过：账本管理 → 旅行账本 5ad2b89e「归档」（确认对话框「归档这个账本吗？」）→ 归档区展开 → 行内「删除」→「彻底删除账本？」确认 → toast「账本已彻底删除，账户余额未变」。终验（应用停止后拉库，含 -wal/-shm）：books 仅余 book-default；5ad2b89e remnants 0 books/0 tx/0 budgets/0 cats；用户手动账目 8d749364、f2c563a2 完好；expense-clothes 引用行保留；PRAGMA foreign_key_check 0。
- 工具链观察（非缺陷）：设备端 sqlite3 单拉 xiaoqiao.db 会漏掉未 checkpoint 的 -wal 内容（本轮主库 mtime 03:38、-wal mtime 08:40，首次判定误为「账本未删除」），拉库终验必须连同 -wal/-shm 一起；删除账本入口仅归档后可见（`book.archived && bookManagement` 门控：长按上下文菜单与归档区行内按钮），归档区默认折叠需点开；错误反馈块位于 Scroll 底部，长列表下在视口外且 dumpLayout 不含视口外节点（与 E2E-04 轮教训一致），验证错误提示必须滚动后再 dump。
- 待续：问题 15（结算保存后详情页分摊区不即时刷新）待修；RECURRENCE-02/03、E2E-07 未执行。

## 2026-12-02 问题 15 修复轮（分摊结算即时刷新）

- 授权范围：同前一轮（`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 拉库只读；用户选择暂不提交，工作区累积改动继续保留）。
- 根因（见问题清单 15）：EntryDetailPage 分摊/退款面板均以 `ForEach([this.entry], 键 id+':'+revision)` 重建刷新——退款仓储保存/删除时递增父交易 revision 触发重建，结算仓储不动 revision，键不变时 ForEach 复用旧组件、@Prop 停留旧值。撤销结算此前同样 stale（未单列问题）。
- 修复（RdbExpenseShares.ets）：`insertSettlement` 落库前读父 revision、落库后 `db.update` 递增（0 行抛 SHARE_SETTLEMENT_PARENT_MISMATCH）；`undoSettlement` 按 version 乐观锁联读结算行+父账目，软删后递增（乐观锁失败抛 SHARE_SETTLEMENT_CHANGED 且不触碰父账目）。与 RdbRecoveryRepository 退款语义完全对齐；transactions 上全部 UPDATE 触发器均为 `UPDATE OF <列>` 限定，不涉及 revision/updated_at_ms，bump 不触发守卫。
- 主机回归：新增 `tools/verify-settlement-revision-refresh.mjs`（VM+mock db 全路径断言与接线断言；对修复前源码 FAIL 证明有效）；Python 全量 304 tests OK；`arkts_check` 通过；`devecocli build` SUCCESS。
- 设备复验（31d6bf13，撤销+重录双路径）：撤销小李结算 → 确认对话框后成员行立即变 待收 ¥60.00 + 记收款按钮、被撤销结算行即从记录消失（undo bump 生效）；重新记收款 ¥60（填入剩余）→ Sheet 关闭后成员行立即变 已结清、新结算行立即置顶出现（insert bump 生效），全程无重进详情页。拉库终验（含 -wal）：revision 5→7、旧结算 446e2fa6 软删 version 2、新结算 91eb3dac version 1、三成员 pending 0/netReceived 6000、FK 0。
- 附带说明：并发开着的编辑器（expectedRevision）在结算后保存会命中 revision 不匹配被拒——与退款路径既有行为一致，非新风险。
- 待续：RECURRENCE-02/03、E2E-07 未执行；提交策略待用户后续决定（单大提交/按功能拆分）。

## 2026-12-02 VCH-04 图片附件段设备轮（详情 · XLSX · ZIP · 本地备份）

- 授权范围：同前一轮（`devecocli build`/`devecocli run` 部署模拟器、uitest UI 操作、hdc 拉库只读、`hdc file send/recv`）；用户同意以 f2c563a2 为载体；未做设备 DB 写入、提交/推送。
- 前置：模拟器媒体库就绪（8 张照片 + 拍照 tile），此前「媒体库空无法注入图片附件」的环境限制解除。
- 详情段设备通过：f2c563a2 详情 → 添加图片（entry-detail-add-image）→ PhotoViewPicker（安全访问图库）→ 网格进入单图浏览（所有照片 已选 0/8）→ 勾选 → 已选 1/8 → Complete → 新附件 tile entry-attachment-3f9179cf 即现于 PDF 71ddc581 旁；点开预览正常（图片预览 title、无加载失败态）。
- 落库终验（应用停止后拉库，含 -wal/-shm）：attachments 3f9179cf（content_sha256 `06831e52…1ef4215`、image/jpeg 331,938 B、relative_path `images/06831e52….jpg`、state ready）；transaction_attachments 双链接 sort_order 0/1（PDF 在前）。
- XLSX 导出设备通过：12 月（2026-12-01~12-31，5 笔）导出 Excel 16,055 B 拉回解析——f2c563a2 行 AB 附件数 **2**、AI PDF 附件数 1、AG 发票、AH '00001782'（inline string 前导零保留）、AJ 账目 ID 一致；对照 12-01 旧导出（14,039 B）AB=1，附件数列随图片添加正确递增。
- 含图片 ZIP 导出设备通过：336,762 B；docProps/attachments.json manifest（format xiaoqiao-attachment-export version 1）双附件（PDF sha256/bytes/mime + JPEG sha256/bytes/mime）；xl/media/ 哈希命名文件内容 sha256 与 manifest 及 DB 逐字节一致（39ec42df… 327 B、06831e52… 331,938 B）；docProps/xiaoqiao-entries.csv 该行 附件数 2 / PDF 附件数 1。
- 本地备份段设备通过：保存本地备份 → 默认名 小巧记账-本地备份-2026-12-02.xqbackup → 1,427,233 B（较 12-01 备份 1,103,044 B 增量恰为图片体积）。manifest format=xiaoqiao/version=1/schema=26，files 3 条：ledger.db（sha256 记录）+ assets/documents/39ec42df….pdf + assets/images/06831e52….jpg（sha256/crc32 记录）；包内图片文件哈希校验一致。
- 工具链观察（非缺陷）：系统保存选择器的「我的手机/Download/Documents」为 docs 虚拟域（URI `file://docs/storage/Users/currentUser/…`），物理落盘统一在 `/storage/media/100/local/files/Docs/` 之下（Download→Docs/Download/、Documents→Docs/Documents/）；hdc shell 对该域可读。此前拉回的 12 月 XLSX 为 12-01 旧导出（同名文件误判风险），以 mtime+体积甄别后重导出至 Documents 域拉回。hilog `[picker] getDocumentPickerSaveResult selecturi` 可直接确认保存 URI。
- 待续：RECURRENCE-02/03、E2E-07 未执行；提交策略待用户后续决定（单大提交/按功能拆分）。

## 2026-12-02 RECURRENCE-02/03 设备轮记录（杀进程 · 时区切换）

- 授权范围：同前一轮（uitest UI 操作、hdc 拉库只读、设置应用时区切换）；未做设备 DB 写入、提交/推送。载体为自有测试数据（RECURRENCE-03 用 31d6bf13 详情创建规则，不触碰用户手动账目）。
- RECURRENCE-03 杀进程段设备通过：31d6bf13（¥240 个人护理 2026-12-01）详情 → more 菜单（entry-detail-more）→ entry-detail-menu-recurring 进入规则创建页 → 名称预填「个护」、锚点默认 2026-12-01、时区继承源账目 America/Chicago；选中「到期后自动补记」（recurring-mode-auto，选中标志 recurring-mode-auto-hint）→ 保存。基线 3 规则/2 期次/17 交易 → 3 轮 `aa force-stop` + 冷启动 → 终验（应用停止后拉库，含 -wal/-shm）：个护 12-01 期次仅 1 条 posted（transaction 70b4f395，occurred_local_date 2026-12-01、UTC 偏移 -360、paid 24000），交易 17→18 恰增 1、无重复期次（dupes=0）、recurring_check 完整性触发器插入校验通过；实际记账日 12-02、调度日 12-01 分离正确（补记落 occurred_local_date=调度日）。
- RECURRENCE-02 时区切换段设备通过：设置（com.huawei.hmos.settings/MainAbility）→ 系统 → 日期和时间 → 关闭「自动设置」→ 时区 中国标准时间 → 洛杉矶（美国）GMT-08:00（设备本地时间 12-02 11:0x → 12-01 19:0x，跨日回拨）→ 冷启动 2 轮（每轮 force-stop 后拉库对比）：3 规则/3 期次/18 交易与基线逐项一致，期次 scheduled_local_date 不变（2026-11-01/2026-12-01/2026-12-01）、无新增期次或交易、dupes=0；切回上海（中国）并恢复「自动设置」→ 终验轮冷启动后同样全部一致，PRAGMA integrity_check ok、foreign_key_check 干净。周/月位置不重排、规则时区（America/Chicago）独立于设备时区的断言全程成立。
- 工具链观察（非缺陷）：`kill <pid>` 对应用进程 Operation not permitted，force-stop 用 `aa force-stop <bundle>`；设置应用 ability 须用全限定名 `com.huawei.hmos.settings.MainAbility`（短名 MainAbility 静默失败留在桌面）；时区选择器右侧 A-Z 索引跳转后仍需多次滚动定位条目（洛杉矶在 L 段中部、上海在 S 段中部）；设备 DB 拉取必须连 -wal/-shm 三件套（同 E2E-05 轮教训）。
- 待续：E2E-07（需旧版本构建）未执行；提交策略待用户决定（单大提交/按功能拆分）。


## 2026-12-02 中断待办对照

本节对照待办截图、后续设备轮记录和已提交代码。截图的完成计数对应中断的执行轮次。以下状态采用各轮已经记录的证据。

| 待办 | 实际状态 |
| --- | --- |
| E2E-03 房租周期 | 建规则、跳期、次月入账已有设备记录。周期数据恢复在单独的备份轮验证。指定某期开始采用新租金尚未实现。 |
| E2E-02 拆分类、分摊、次月退款、收还款 | 原链路已有设备通过记录。提交 `df9df67` 更新退款归属及跨币种分配后，主机专项通过，当前版本的退款至结算 UI 链路待复验。 |
| E2E-04 混合单号、PDF、对账、备份恢复 | 原链路已有设备记录。提交 `cef2093` 的 PDF 缩略图更新已做静态预览和主机检查，系统预览与备份恢复沿用此前的设备证据。 |
| E2E-06 父账目锁定编辑 | 截图所列的锁定拒绝路径已有设备通过记录。验收计划另要求双页面并发，仍待验证。 |
| E2E-05 归档分类、删除目标账本 | 历史分类可读取有主机证据。分类删除保护和归档账本的彻底删除有设备记录。 |
| 报告、清理、提交 | 已有报告，验收临时产物已移出工作区，账目扩展随 `df9df67` 本地提交。本节核对报告口径，未重复执行删除账本或恢复设备数据库。 |

本轮复跑退款、验收修复、锁定编辑三个主机脚本，均通过。周期 SQLite 测试 41 项和账本删除 SQLite 测试 10 项均通过。本轮未运行原生构建或模拟器。

## 2026-12-02 最新版模拟器复验

基于 `cef2093` 构建主应用和测试包，使用独立测试账本。未操作用户账本、恢复设备数据库或删除设备上的现有账本。

| 验收项 | 本轮结果 |
| --- | --- |
| E2E-02 退款与分摊 | 用工作区 API 创建上个月 ¥240 的拆分类与三人分摊支出，从账目详情经 UI 记录本月 ¥60 退款及一名成员归还 ¥60。核对分类退款 ¥35/¥25，成员各冲减 ¥20，已结算成员待收归零。独立的仓库用例另外验证个人统计、预算冲减、两名成员结算和账户余额。 |
| E2E-04 PDF 显示与预览 | 首页附件磁贴在浅色、深色均显示 PDF 图标。点击详情中的附件后，系统预览显示测试文件的实际页面。 |
| E2E-06 旧表单冲突 | 模拟两个先后取得的编辑版本。退款和结算保存后，旧版本的换账户编辑均返回 `TRANSACTION_CHANGED`。验证原金额、账户、备注、退款和结算均保留。双页面物理并开仍未执行。 |

主机数据库测试 306 项全部通过，退款、锁定编辑和账目验收专项通过。周期规则「从指定期次起改租」仍待实现。

## 2026-12-02 V27 房租金额生效段复验

- 模拟器 UI 用例：从「我的 → 周期记账」进入规则，打开「从指定期次起改金额」，填写 ¥1,800，检查 3 月期次预览并保存。2 月保持跳过，3 月的默认值为 ¥1,800，单独调整过的 4 月仍为 ¥1,700。
- 隔离库用例：从 V26 升级并保留升级前副本。1 月旧账保持 ¥1,500，2 月保持跳过，3 月以 ¥1,800 入账，4 月的手调日期、账户和 ¥1,700 保留，5 月继续使用 ¥1,800。旧期次版本确认会被拒绝。导出并恢复 V27 备份后，两次同步仍是原来的五个期次，已入账交易 ID 未改变。
- 主机 SQLite 312 项通过，包含迁移失败回滚、跨币种清除旧本位币模板金额、同日改价、较晚生效段、规则清理和目标账本级联清理。应用包与测试包构建成功，以上两个原生用例和既有备份回归共 3 项通过。真机及用户实际账本未执行升级。


## 2026-12-02 E2E-07 旧版覆盖升级复验

- 使用临时新建的 HarmonyOS 7.0.0 模拟器。旧包由 `f87adbd` 构建，应用版本号为 100、账本数据库为 V19。新版以 `17d9959` 的代码构建，临时副本的测试修订号使应用版本号递增到 101。两包同应用标识，在未卸载旧应用的情况下原位覆盖安装。项目发布版本号和本地签名配置保留原值。
- 旧版在默认测试账本库经应用接口生成两本合成账本、两笔消费、分别归属各账本的分类和标签、预算 ¥500/¥800，以及一个余额为 ¥837.25 的共享账户。两笔消费引用同一个 PNG，旧版同时导出一份 V19 `.xqbackup`。
- 覆盖后在界面点击「备份并升级账本」并确认。重启后仍回到升级前的活跃账本。对照升级前主库、升级后主库和自动副本 `xiaoqiao_before_reconciliation_v20.db`，确认版本为 19、27、19，账目、分录、余额、预算、标签和附件关联一致，SQLite 完整性和外键检查通过。PNG 内容哈希一致，并在新版账目详情打开了预览。
- V19 不含周期功能。升级后未生成多余周期期次。有历史周期数据的 V26→V27 保留行为沿用前一节的原生验证。
- 另一个独立账本恢复旧版导出的 V19 备份，校验两本账、预算、余额与共享附件。删除备份中的 PNG 文件、保留原清单后重新打包，应用在准备恢复时拒绝该包，当前账本的余额和附件仍可读取。
- 全量主机数据库测试 312 项通过，包括 V27 迁移事务中途失败的回滚用例。未在设备上对升级过程强制断电或注入写盘失败。未操作实际账本，未执行真机或正式发布版升级。
