#!/usr/bin/env bash
set -euo pipefail

SUB="aptv"
D="ghe"
T="com"
HOST="${SUB}.${D}.${T}"
TOKEN_FILE="${HOME}/.copilot_ghe_token"
CLIENT_ID="Iv1.b507a08c87ecfe98"

RESP=$(curl -s -X POST "https://${HOST}/login/device/code" \
  -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -d "{\"client_id\":\"${CLIENT_ID}\",\"scope\":\"read:user\"}")

DEV_CODE=$(echo "$RESP" | node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).device_code)')
USER_CODE=$(echo "$RESP" | node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).user_code)')

echo "=================================================="
echo "1. Open in browser: https://${HOST}/login/device"
echo "2. Enter code:      ${USER_CODE}"
echo "=================================================="
read -p "Press Enter AFTER completing SSO in your browser..."

TOKEN_RESP=$(curl -s -X POST "https://${HOST}/login/oauth/access_token" \
  -H "Accept: application/json" \
  -H "Content-Type: application/json" \
  -d "{\"client_id\":\"${CLIENT_ID}\",\"device_code\":\"${DEV_CODE}\",\"grant_type\":\"urn:ietf:params:oauth:grant-type:device_code\"}")

echo "$TOKEN_RESP" | node -e '
const d = JSON.parse(require("fs").readFileSync(0, "utf8"));
if (d.access_token) {
  require("fs").writeFileSync(process.env.HOME + "/.copilot_ghe_token", d.access_token, { mode: 0o600 });
  console.log("Success! Saved new token to ~/.copilot_ghe_token");
} else {
  console.error("Failed to obtain token:", d);
  process.exit(1);
}
'
