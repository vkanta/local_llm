#!/usr/bin/env bash
set -euo pipefail

# --- Configuration ---
SUB="aptv"
D="ghe"
T="com"
HOST="${SUB}.${D}.${T}"
export COPILOT_API_ENTERPRISE_URL="${HOST}"

PROXY_DIR="${HOME}/.local/copilot-api"
PROXY_BIN="${PROXY_DIR}/node_modules/.bin/copilot-api"
TOKEN_FILE="${HOME}/.copilot_ghe_token"
CLIENT_ID="Iv1.b507a08c87ecfe98"
PROXY_PORT=4141
PROXY_URL="http://localhost:${PROXY_PORT}"
LOG_FILE="/tmp/copilot-api-ghe.log"

cleanup() {
  if [[ -n "${PROXY_PID:-}" ]] && kill -0 "$PROXY_PID" 2>/dev/null; then
    echo ""
    echo "Stopping Copilot proxy (PID $PROXY_PID)..."
    kill "$PROXY_PID"
  fi
}
trap cleanup EXIT INT TERM

# --- Helper: Interactive Device-Code Login (writes to ~/.copilot_ghe_token) ---
refresh_token() {
  echo "Authenticating with ${HOST}..."
  local resp dev_code user_code token_resp
  resp=$(curl -s -X POST "https://${HOST}/login/device/code" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -d "{\"client_id\":\"${CLIENT_ID}\",\"scope\":\"read:user\"}")

  dev_code=$(echo "$resp" | node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).device_code)')
  user_code=$(echo "$resp" | node -e 'console.log(JSON.parse(require("fs").readFileSync(0,"utf8")).user_code)')

  echo "=================================================="
  echo "1. Open in browser: https://${HOST}/login/device"
  echo "2. Enter code:      ${user_code}"
  echo "=================================================="
  read -p "Press Enter AFTER completing SSO in your browser..."

  token_resp=$(curl -s -X POST "https://${HOST}/login/oauth/access_token" \
    -H "Accept: application/json" \
    -H "Content-Type: application/json" \
    -d "{\"client_id\":\"${CLIENT_ID}\",\"device_code\":\"${dev_code}\",\"grant_type\":\"urn:ietf:params:oauth:grant-type:device_code\"}")

  echo "$token_resp" | node -e '
    const d = JSON.parse(require("fs").readFileSync(0, "utf8"));
    if (d.access_token) {
      require("fs").writeFileSync(process.env.HOME + "/.copilot_ghe_token", d.access_token, { mode: 0o600 });
      console.log("Token saved to ~/.copilot_ghe_token");
    } else {
      console.error("Failed to obtain token:", d);
      process.exit(1);
    }
  '
}

# --- Helper: Start Proxy & Verify Startup ---
start_proxy() {
  local token
  token="$(cat "${TOKEN_FILE}")"
  "${PROXY_BIN}" start --port "${PROXY_PORT}" --github-token "${token}" > "${LOG_FILE}" 2>&1 &
  PROXY_PID=$!

  for i in {1..30}; do
    if curl -s "${PROXY_URL}/" >/dev/null 2>&1 || lsof -i ":${PROXY_PORT}" >/dev/null 2>&1; then
      return 0
    fi
    if ! kill -0 "$PROXY_PID" 2>/dev/null; then
      return 1
    fi
    sleep 1
  done
  return 1
}

# 1. If token file is missing/empty, or if '--login' is passed, refresh token first
if [[ "${1:-}" == "--login" ]]; then
  shift
  refresh_token
elif [[ ! -s "${TOKEN_FILE}" ]]; then
  refresh_token
fi

# 2. Start proxy; if it fails (e.g., expired token), auto-refresh and retry once
echo "Starting Copilot proxy for ${HOST} on port ${PROXY_PORT}..."
if ! start_proxy; then
  echo "Proxy failed to start (token may have expired). Re-authenticating..."
  refresh_token
  if ! start_proxy; then
    echo "Error: Proxy failed to start after re-authentication. Log output:"
    cat "${LOG_FILE}"
    exit 1
  fi
fi
echo "Proxy is ready at ${PROXY_URL}."

# 3. Export Anthropic environment variables for this session only
export ANTHROPIC_BASE_URL="${PROXY_URL}"
export ANTHROPIC_AUTH_TOKEN="dummy"

# 4. Launch Claude Code in your current working directory
echo "Launching Claude Code in $(pwd)..."
claude "$@"
