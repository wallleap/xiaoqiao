#!/bin/bash
# Deploy the attachment credential broker to Cloudflare Workers.
#
# Requires:
#   CF_API_TOKEN   - token with Workers Scripts:Edit on the account
#                    (kept locally at ~/.config/xiaoqiao-cloud/cf-api-token)
#   Broker IAM AK/SK for secrets: reads ~/.config/xiaoqiao-cloud/broker-credentials.csv
#
# Usage: cloud/attachment-broker/deploy.sh [script-name]   (default: xiaoqiao-attachment-broker)
set -euo pipefail
cd "$(dirname "$0")"

ACCOUNT_ID="7a5fd825b42a2bdae43031e871070b90"
SCRIPT="${1:-xiaoqiao-attachment-broker}"
TOKEN="${CF_API_TOKEN:-$(cat ~/.config/xiaoqiao-cloud/cf-api-token 2>/dev/null || true)}"
[ -n "$TOKEN" ] || { echo "missing CF_API_TOKEN"; exit 1; }

META=$(python3 - <<'PY'
import json
print(json.dumps({
  "main_module": "worker.mjs",
  "compatibility_date": "2025-12-01",
  "bindings": [
    {"type": "plain_text", "name": "IAM_DOMAIN_ID", "text": "a66fe790bf4c4e918c2462670da28cf7"},
    {"type": "plain_text", "name": "IAM_AGENCY_NAME", "text": "xiaoqiao-attachment-writer"},
    {"type": "plain_text", "name": "HUAWEI_CLIENT_ID", "text": "6917621527543835741"},
    {"type": "plain_text", "name": "OBS_BUCKET", "text": "xiaoqiao-attachments"},
    {"type": "plain_text", "name": "OBS_REGION", "text": "cn-north-4"},
    {"type": "plain_text", "name": "PUBLIC_BASE_URL", "text": "https://xqfile.oicode.cn"},
    {"type": "plain_text", "name": "TOKEN_TTL_SECONDS", "text": "3600"}
  ]
}))
PY
)

curl -sf -X PUT "https://api.cloudflare.com/client/v4/accounts/$ACCOUNT_ID/workers/scripts/$SCRIPT" \
  -H "Authorization: Bearer $TOKEN" \
  -F "metadata=$META;type=application/json" \
  -F 'worker.mjs=@worker.mjs;type=application/javascript+module' | python3 -c "import json,sys; r=json.load(sys.stdin); assert r.get('success'), r; print('script deployed')"

CSV=~/.config/xiaoqiao-cloud/broker-credentials.csv
if [ -f "$CSV" ]; then
  AK=$(awk -F',' 'NR==2{print $2}' "$CSV" | tr -d '\r\n ')
  SK=$(awk -F',' 'NR==2{print $3}' "$CSV" | tr -d '\r\n ')
  for pair in "IAM_ACCESS_KEY:$AK" "IAM_SECRET_KEY:$SK"; do
    NAME=${pair%%:*}; VAL=${pair#*:}
    python3 -c "import json,sys; print(json.dumps({'name': sys.argv[1], 'text': sys.argv[2], 'type': 'secret_text'}))" "$NAME" "$VAL" \
      | curl -sf -X PUT "https://api.cloudflare.com/client/v4/accounts/$ACCOUNT_ID/workers/scripts/$SCRIPT/secrets" \
          -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d @- \
      | python3 -c "import json,sys; r=json.load(sys.stdin); assert r.get('success'), r; print('secret set')"
  done
else
  echo "WARN: $CSV not found; secrets unchanged"
fi

curl -sf "https://xqapi.oicode.cn/health" >/dev/null && echo "health ok: https://xqapi.oicode.cn"
