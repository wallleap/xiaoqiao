# 账目图片附件

2026-11-08，账目图片附件接入记账、编辑、详情和批量导出流程，复用现有 `attachments`、`transaction_attachments` 表及完整备份资源目录，不需要数据库迁移。

## 当前范围

- 支出、收入和转账都可添加最多 9 张 PNG、JPG 或 WebP 图片。
- 图片通过系统照片选择器 `photoAccessHelper.PhotoViewPicker` 读取，只展示照片和图片，不混入普通文档。
- 新增图片时可选择“原图、清晰、标准、省空间”；默认标准为长边不超过 2048px。
- 标准压缩优先输出 JPEG，带透明通道的图片保留 PNG；原图模式跳过重编码。
- 压缩在写入资源目录前完成，存入当前数据库隔离的 `images/<sha256>.<ext>` 资源目录。
- 图片内容按 SHA-256 去重；账目与附件通过 `transaction_attachments` 关联，并按选择顺序保存。
- 新增和编辑账目在同一数据库事务中写入账目、账户变动及附件关联；失败时按原有事务整体回滚。
- 尚未写入任何账目的新图片在取消或移除时会做一次无引用检查并尽力清理；已写入过账目的不可变资源继续保留。
- 编辑时移除图片只删附件关联，不删除仍在资源目录中的不可变文件。
- 详情页在小票内的备注下方左对齐显示图片缩略图，点击后打开大图预览。未满 9 张时，相机入口跟在最后一张图后面，系统照片选择器按剩余名额选图，原图直接追加到当前账目。只读账目的入口不可点击。
- 详情页添加图片时，在同一个事务中校验账目状态和版本并写入附件关联及新版本。取消选图不写入数据，保存失败回滚附件关联和账目版本。
- CSV/Excel 增加“附件数”字段；另可导出 `含图片.zip`，其中包含当前筛选范围的 CSV、附件清单和去重后的图片文件。
- 完整 `.xqbackup` 继续携带数据库及全部图片资源，跨设备恢复时同时恢复账目和附件关联。

## 导出 ZIP

附件 ZIP 使用标准 STORE ZIP，包含：

```text
docProps/xiaoqiao-entries.csv
docProps/attachments.json
xl/media/<sha256>.png|jpg|webp
```

`attachments.json` 记录格式版本、账本、账目 ID 和原始附件哈希；导出前会核对资源文件的大小和 SHA-256。CSV/Excel 自身仍不嵌入二进制图片。

## 代码

- `LedgerAttachment.ets`：附件草稿、详情模型及数量/路径/哈希校验。
- `RdbAttachmentLinks.ets`：附件元数据去重和账目关联事务。
- `ExpenseRecord.ets`、`IncomeRecord.ets`、`TransferRecord.ets`：收支和转账命令携带附件草稿。
- `ExpenseEditor.ets`：图片选择、缩略图、移除和保存。
- `EntryDetailPage.ets`：附件缩略图与大图 Sheet。
- `LedgerAttachmentZipExport.ets`：带图片资源的 ZIP 导出。
- `Attachments.test.ets`：隔离库验证保存、读取、更新、ZIP 内容及关联移除。

## 验证

资源存储、照片选择器所有权和媒体显示依赖设备文件系统；自动化测试使用应用内置 PNG 构造附件，不读取用户相册。真实相册选择、低版本设备和大图性能由设备交互专项验收。

## 本地图片与容量限制

图片保存在应用持久目录，随完整备份导出。完整备份包最多 32 MiB，图片与图标合计最多 2046 个，超限会提示失败。已保存过的图片解除账目关联后仍保留，并计入完整备份容量。

图片读取期间暂时禁用保存，避免保存后继续追加附件。多图选择按张更新附件列表，后续图片失败时保留已添加图片，并提示格式、空文件或大小限制以及通用读取/存储错误。编辑器关闭后才完成保存的新图片会做无引用检查并尽力清理。详情缩略图和大图均提供加载失败提示。

主机回归通过受控照片选择器和存储依赖执行编辑器实际选图方法，覆盖部分失败、关闭时异步完成、去重和大小错误提示。真实相册、设备空间不足及大图性能仍需设备验收。

2026-11-09 验证结果：`node tools/verify-p0.mjs` 47/47 通过，包含三项选图异常回归；Hvigor `entry@default` 和 `entry@ohosTest` 的 `assembleHap --no-daemon` 均通过；`git diff --check` 通过。本轮未执行设备测试。构建仍提示既有重复组件 ID 等警告。

## 附件云存储（加密直传）

2026-12-06，附件可选加密上传到用户自定义 S3，本地原件在校验通过后回收。

- 设置入口：我的 → 设置 → 图片附件云存储。「自动上传附件」开关、存储位置 Sheet（小巧云服务暂未开放 / 自定义 S3）、队列计数与失败重试、恢复密钥入口均在同一子页面。
- 加密格式：`data/attachcloud/AttachmentCrypto.ets`，版本化容器 `[version][nonce][ciphertext||tag]`，AES-256-GCM，AAD 绑定版本与内容哈希；每个附件的密钥由恢复密钥经 HKDF-SHA256 派生，对象键为 `HMAC(恢复密钥, 内容哈希)` 的确定性 hex——换机后凭恢复密钥可重建全部远端定位，库外状态库丢失只损失重试进度。
- 恢复密钥首次启用时生成，用户确认离线抄写后工作副本存入系统 Asset Store（DEVICE_UNLOCKED，不同步）；自定义 S3 凭据同样入 Asset Store 并按配置 ID 保管，公开字段（endpoint/region/bucket/前缀/寻址）存 preferences。
- 上传管线（`AttachmentCloudPipeline`）：加密 → 上传 → 回下载解密校验逐字节一致 → 才回收本地原件；任一步失败保留原件并标记 failed。队列记录在账本数据库之外的 `filesDir/attachment_cloud.json`（哈希为键，账本恢复不受影响），崩溃后 uploading 复位为 pending 续传。
- 记账、编辑、详情追加三条入口在事务提交后触发后台扫描排队（`LedgerWorkspace.notifyAttachmentsCommitted`），防重入合并，失败静默不阻塞记账。
- 读取统一走 `AttachmentReadLayer`：本地原件优先；已回收的附件经云端下载、解密、哈希钉扎校验后供详情预览（内容哈希键缓存共享）或备份导出。篡改密文硬失败。
- 完整 `.xqbackup` 导出时自动补齐云端已回收附件，包格式不变；导出失败（断网/凭据失效/解密失败）在写包前中止。
- 配置 ID 由 endpoint+region+bucket+前缀派生：改凭据不换 ID，换桶生成新 ID，旧对象的读取仍按原目标解析。
- 自定义 S3 客户端为 SigV4 直传（`S3Client`/`S3Signing`），支持虚拟主机与路径两种寻址、Session Token、非默认端口；主机验证与 AWS 官方文档向量逐字节一致。
- 主机验证：`node tools/run-host-checks.mjs verify-attachcloud`（6 组套件）。
- 暂缓项：托管 OSS（华为账号 OIDC 联邦可行性未验证）、恢复前副本的云端补齐（云端记录在库外持久化，回滚账本后附件仍可按需取回，属离线完备性优化而非正确性要求）、远端删除、跨桶迁移、正式会员权益校验。
