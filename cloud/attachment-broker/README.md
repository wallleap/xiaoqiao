# attachment-broker

托管附件存储的凭据发放服务（Cloudflare Worker，免费额度内运行）。

## 链路

```
App ──POST /v1/upload-credentials {idToken}──▶ xqapi.oicode.cn (Worker)
      │                                       1. 校验 Account Kit ID Token
      │                                       2. IAM securitytokens(assume_role + inline policy)
      ◀── 临时 AK/SK/token（1h，仅限前缀）─────┘
App ──S3 SigV4 直传──▶ xiaoqiao-attachments.obs.cn-north-4.myhuaweicloud.com
读取/分享          ──▶ https://xqfile.oicode.cn/attachments/<key> （匿名只读）
```

- 对象键：`attachments/u-<sha256(sub)[:24]>/<sha256内容>.<ext>`，按用户隔离，
  逐用户收窄（inline policy 与委托权限取交集）。
- Worker 不接触附件内容，只发凭据；上传失败自动重试，对 Worker 抖动不敏感。

## 云资源

| 资源 | 位置 |
|---|---|
| OBS 桶 `xiaoqiao-attachments` | 华为云 cn-north-4，多 AZ，私有 + 桶策略 `PublicReadAttachments`（仅 `attachments/*` 匿名读） |
| 委托 `xiaoqiao-attachment-writer` | IAM，信任本账号，策略 `xiaoqiao-obs-attachment-write`（PutObject+GetObject 于附件前缀） |
| broker 用户 `xiaoqiao-sts-broker` | IAM 组 `xiaoqiao-sts-brokers`，仅 `iam:tokens:assume` |
| Worker `xiaoqiao-attachment-broker` | Cloudflare 账号 `7a5f…0b90`，自定义域 `xqapi.oicode.cn` |

凭据（本机 `~/.config/xiaoqiao-cloud/`，**不入库**）：
`broker-credentials.csv`（broker AK/SK）、`cf-api-token`（部署令牌）。

## 部署 / 轮转

```bash
cloud/attachment-broker/deploy.sh        # 部署 worker.mjs 并同步 secrets
node tools/verify-cloud-broker.mjs       # 主机测试（JWT/IAM 签名/收窄策略/限流）
```

- broker AK/SK 轮换：华为 IAM 控制台重建密钥 → 更新 csv → 跑 deploy.sh。
- HTTPS 证书（xqfile.oicode.cn，Let's Encrypt，~90 天）：本机 acme.sh 续签 +
  DNS TXT → 上传华为云证书管理 → OBS 自定义域名重新绑定。
