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

## 附件云存储（明文直传）

2026-12-06，附件可选上传到用户自定义 S3，本地原件在校验通过后回收。2026-12-06 后续修订：用户明确选择**不加密**——云端对象为内容寻址的明文，无恢复密钥体系；完整性完全依赖 SHA-256 内容哈希钉扎（对象键即内容哈希，下载后逐字节复核，篡改/损坏硬失败）。加密模块（`AttachmentCrypto`：HKDF/AES-256-GCM/密钥派生）保留为休眠代码，预留给未来托管云服务——托管场景运营方可见用户数据，届时加密是对运营者的必要防护。

- 设置入口：我的 → 设置 → 图片附件云存储。「自动上传附件」开关、存储位置 Sheet（小巧云服务 / 自定义 S3）、队列计数与失败重试均在同一子页面。点击队列计数进入附件状态子页（`AttachmentRecordsPage`）：按更新时间倒序列出每条记录的状态、大小、时间和失败原因，打开期间每 2 秒轮询刷新，记录以内容哈希前缀标识（内容寻址明文无文件名）。
- 下载加速域名（可选）：自定义 S3 高级选项中可配置 CDN 域名（https host[:port]，无路径）。预览和导出优先通过 CDN 下载；CDN 请求失败、返回空数据或 SHA-256 不符时改用签名请求直连源站。上传、上传后的回读校验、HEAD 和测试连接始终直连源站；从源站下载也须通过完整性校验。对象路径假定为 CDN 域名根直下 `前缀+对象键`。`cdnDomain` 不参与配置 ID 派生。
- 对象键即内容哈希 hex（内容寻址明文）：天然去重，多设备/多账本共享同一内容只存一份；库外状态库丢失只损失重试进度，云端对象仍可按内容哈希重建定位。
- 自定义 S3 凭据入 Asset Store 并按配置 ID 保管，公开字段（endpoint/region/bucket/前缀/寻址）存 preferences。
- 上传管线（`AttachmentCloudPipeline`）：上传 → 回下载校验 SHA-256 逐字节一致 → 才回收本地原件；任一步失败保留原件并标记 failed。队列记录在账本数据库之外的 `filesDir/attachment_cloud.json`（哈希为键，账本恢复不受影响），崩溃后 uploading 复位为 pending 续传。
- 记账、编辑、详情追加三条入口在事务提交后触发后台扫描排队（`LedgerWorkspace.notifyAttachmentsCommitted`），防重入合并，失败静默不阻塞记账。
- 读取统一走 `AttachmentReadLayer`：本地原件优先；已回收的附件经云端下载、哈希钉扎校验后供详情预览（内容哈希键缓存共享）或备份导出。篡改对象硬失败。
- 账目详情缩略图读不到本地原件时自动尝试按需下载并显示进度。点开大图时，MultiLoaderImageViewer 1.0.2 可翻页、缩放和平移。它读取有效配置的公开链接或现有的本地文件，打开查看器时不预下载整组图片。没有可立即显示的图源或无法启动查看器时自动打开基础预览。基础预览的公开链接加载失败时可回退到本地原件或已校验缓存。公开链接由 ArkUI 直显，无应用层正文哈希校验。PDF 继续走系统文件预览。
- 长按缩略图或查看器中的大图会弹出沉浸光感菜单，有公开链接时显示复制链接。图片始终提供下载到图库，使用原件或校验后的云端文件，通过系统保存确认写入图库，无需申请持续图库写权限。PDF 有公开链接时才提供复制链接。
- 准备保存到图库的图片时，转圈蒙层只覆盖当前选中的附件。文件准备好后在系统保存确认前收起蒙层，失败也会清除。
- 首页账目列表也使用同一附件缓存。图片原件不可显示时，仅为可见的缩略图下载并校验云端原件；点击账目仍打开详情。
- 编辑账目的图片卡片复用首页缩略图组件。本地原件已回收时，可见卡片会显示加载状态并尝试读取云端缓存或下载校验后的图片，读取失败显示占位图。附件草稿和移除操作仍使用原始附件记录。
- 编辑已有账目时，保留的附件按当前账目已有的关联和元数据识别。已回收本地原件的图片或 PDF 可随账目一起保存，无需先下载，新增附件仍校验本地文件内容。
- 完整 `.xqbackup` 导出时自动补齐云端已回收附件，包格式不变；导出失败（断网/凭据失效/哈希不符）在写包前中止。
- 配置 ID 由 endpoint+region+bucket+前缀派生：改凭据不换 ID，换桶生成新 ID，旧对象的读取仍按原目标解析。
- 自定义 S3 客户端为 SigV4 直传（`S3Client`/`S3Signing`），支持虚拟主机与路径两种寻址、Session Token、非默认端口；主机验证与 AWS 官方文档向量逐字节一致。
- 新上传附件按本地资源文件类型传入并签署 `Content-Type`。对象键继续使用内容哈希，已有对象的元数据需单独修正，CDN 已缓存的旧响应需按 URL 刷新。
- 已开启阿里云 CDN URL 鉴权方式 A 的域名，可在高级选项中填写 CDN 鉴权 Key（16～128 位字母或数字）。Key 仅保存到本机系统凭据，App 按当前时间生成短时签名，URL 有效期由 CDN 控制台设置。未填写 Key 时兼容已有的无签名 CDN。对共用公开静态资源的域名，须将 CDN 回源读取权限限制为附件对象，并在打开私有回源前确认附件路径已要求 URL 签名。
- 使用阿里云官方 `s3.oss-*.aliyuncs.com` 地址时，附件 PUT 请求显式设置并签入 `x-amz-acl: private`，避免继承桶的公共读权限。启用前用测试附件确认签名下载成功且匿名读取被拒绝。
- 如需公开分享，在存储服务仅对选定的附件前缀授予匿名对象读取权限，并验证匿名 URL 能成功读取测试附件。阿里云 OSS 可通过前缀限定的 Bucket Policy 授予 `oss:GetObject`，覆盖对应对象的 ACL 判定。随后在小巧高级选项开启「提供公开附件链接」。该开关声明当前存储已允许匿名读取，仅影响链接生成和 CDN 签名选择。
- 已上传附件可在账目详情长按复制公开链接，图片预览标题栏也有复制入口。URL 优先使用原上传配置的 CDN 域名，否则使用对象存储地址。CSV／Excel 的「附件链接」列默认不勾选，勾选后同一账目的多个链接以换行分隔，无可用公开链接的附件省略。复制和表格导出不下载图片，链接存续取决于域名、对象和读取权限。
- 无请求体的 S3 操作也需要空数据的 SHA-256 摘要；设备端直接结束摘要计算，避免向鸿蒙 `Md.update` 传入零长度数据。
- 「测试连接」和「保存并启用」向源站发起只读列表检查，最多请求一个对象。填写前缀时，检查只列举该前缀，并将前缀随查询参数一起签名；连接检查只验证读取列表的权限。失败提示保留 HTTP 状态、可识别的 S3 错误码或端上加密错误标记，不显示服务端返回的详细说明。
- 主机验证：`node tools/run-host-checks.mjs verify-attachcloud`（7 组套件）。

## 小巧云服务（托管 OBS）

2026-12-08，「小巧云服务」存储目标上线：应用内置的华为云 OBS 桶（`xiaoqiao-attachments`，华北-北京四，多 AZ，私有桶，仅 `attachments/*` 前缀匿名读），读取通过自定义域名 `https://xqfile.oicode.cn`（Cloudflare DNS 灰云 CNAME，Let's Encrypt 证书经 acme.sh 手动 DNS 验证签发，90 天续期并重新上传华为云证书管理）。

- 凭据链：Account Kit 登录态换取 ID Token（`HuaweiAccountConnection.issueIdToken`，静默复用登录请求，nonce 防重放）→ POST `https://xqapi.oicode.cn/v1/upload-credentials`（Cloudflare Worker，`cloud/attachment-broker/worker.mjs`）→ Worker 用华为 JWKS 本地验签（iss `https://accounts.huawei.com`、aud 为应用 client_id、nonce 匹配）→ 调用华为 IAM `POST /v3.0/OS-CREDENTIAL/securitytokens`（assume_role 委托 `xiaoqiao-attachment-writer`，内联策略收窄到 `attachments/u-<sha256(sub)>/*` 的 PutObject/GetObject）→ 返回约 1 小时的临时 AK/SK+Token。
- App 端 `DeviceHostedBroker` 缓存临时凭据至到期前 5 分钟；`DeviceObjectPort` 解析 `hosted` 目标，S3 HTTP 403/400 中属于凭据过期类的错误（`isHostedTokenError`）失效缓存并重取一次。上传仍走现有 S3Client（虚拟主机寻址 + sessionToken + CDN 读路径）。
- Worker 侧速率限制为每 IP 每分钟若干次（内存桶，防刷不防多出口攻击）；ID Token 验签在 Worker 本地完成，不回调华为。
- 记录的非敏感配置（`hostedConfig`）持久化在设置快照，保证分享链接在凭据过期后仍可生成；Secret 不落盘。
- IAM 最小权限链：用户 `xiaoqiao-sts-broker`（仅编程访问，组 `xiaoqiao-sts-brokers`，策略 `xiaoqiao-sts-assume` 只有 `iam:tokens:assume`）→ 委托 `xiaoqiao-attachment-writer`（策略 `xiaoqiao-obs-attachment-write`，写权限仅 `attachments/*`）。AK/SK 存于 Worker secret，不在仓库和应用包内。
- 华为云侧已验证（shell 直连）：STS 201、前缀内 PUT 200、前缀外 PUT 403、匿名 GET `xqfile` 域名 200、桶列举 403。Worker 主机测试 12/12（`verify-cloud-broker.mjs`），App 端托管解析/映射/快照测试在 `verify-attachcloud-hosted.mjs`。
- 未覆盖：真机端到端（登录→换凭据→上传→回收→读链）未验收；Worker 域名未配置国内加速，凭据换取偶尔慢属预期；证书 90 天手动续期。

- 暂缓项：恢复前副本的云端补齐（云端记录在库外持久化，回滚账本后附件仍可按需取回，属离线完备性优化而非正确性要求）、远端删除、跨桶迁移、正式会员权益校验。
