#!/usr/bin/env bash
# Deploy (or recreate) the Omni Hub web service on Render and smoke-test it.
#
# Required:
#   RENDER_API_KEY     Render API key (Account Settings -> API Keys)
#   NEON_DATABASE_URL  pooled Neon connection string with ?sslmode=require
#
# Optional:
#   RENDER_SERVICE_ID  existing service ID (redeploy); omit to create a new service
#   RENDER_OWNER_ID    Render workspace/owner ID, required when creating a service
#   RENDER_REGION      Render region (default: oregon)
#   RENDER_PLAN        Render plan (default: free)
#
# Usage (create):
#   RENDER_API_KEY=... NEON_DATABASE_URL='postgresql+psycopg://...?sslmode=require' \
#   RENDER_OWNER_ID=<workspace-id> ./scripts/deploy-render.sh
#
# Usage (redeploy existing):
#   RENDER_API_KEY=... NEON_DATABASE_URL=... RENDER_SERVICE_ID=srv-xxxx \
#   ./scripts/deploy-render.sh
set -euo pipefail

: "${RENDER_API_KEY:?set RENDER_API_KEY}"
: "${NEON_DATABASE_URL:?set NEON_DATABASE_URL (pooled Neon URL with ?sslmode=require)}"

API="https://api.render.com/v1"
HEADERS=(-H "Authorization: Bearer ${RENDER_API_KEY}" -H "Accept: application/json" -H "Content-Type: application/json")
REGION="${RENDER_REGION:-oregon}"
PLAN="${RENDER_PLAN:-free}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

api() { # api METHOD PATH [JSON_BODY] -> prints body
  local method="$1" path="$2" body="${3:-}"
  if [ -n "$body" ]; then
    curl -sS -X "$method" "$API$path" "${HEADERS[@]}" -d "$body"
  else
    curl -sS -X "$method" "$API$path" "${HEADERS[@]}"
  fi
}

SERVICE_ID="${RENDER_SERVICE_ID:-}"
DEPLOY_ID=""

if [ -n "$SERVICE_ID" ]; then
  echo "==> Redeploying service ${SERVICE_ID}"
  api POST "/services/${SERVICE_ID}/deploys" '{"clearCache":"do_not_clear"}' > "$TMP/deploy.json"
  DEPLOY_ID=$(python3 -c "import json,sys; d=json.load(open('$TMP/deploy.json')); print(d.get('id') or d.get('deploy',{}).get('id',''))")
  [ -n "$DEPLOY_ID" ] || { echo "Render did not return a deploy id"; cat "$TMP/deploy.json"; exit 1; }
else
  : "${RENDER_OWNER_ID:?set RENDER_OWNER_ID (workspace id) when creating a new service}"
  echo "==> Creating web service omni-hub"
  api POST /services "$(cat <<JSON
{
  "type": "web_service",
  "name": "omni-hub",
  "ownerId": "${RENDER_OWNER_ID}",
  "repo": "https://github.com/Fall1ar/Omni-Hub",
  "branch": "main",
  "autoDeployTrigger": "commit",
  "envVars": [{"key": "DATABASE_URL", "value": "${NEON_DATABASE_URL}"}],
  "serviceDetails": {
    "plan": "${PLAN}",
    "region": "${REGION}",
    "healthCheckPath": "/health",
    "runtime": "docker",
    "envSpecificDetails": {"dockerfilePath": "./Dockerfile", "dockerContext": "./"}
  }
}
JSON
)" > "$TMP/service.json"
  SERVICE_ID=$(python3 -c "import json,sys; print(json.load(open('$TMP/service.json')).get('id',''))")
  [ -n "$SERVICE_ID" ] || { echo "Failed to create service:"; cat "$TMP/service.json"; exit 1; }
  echo "    service id: ${SERVICE_ID}"
fi

echo "==> Waiting for deploy to go live"
STATUS="unknown"
for _ in $(seq 1 60); do
  api GET "/services/${SERVICE_ID}/deploys?limit=1" > "$TMP/deploys.json"
  STATUS=$(python3 -c "import json,sys; d=json.load(open('$TMP/deploys.json')); it=d[0] if isinstance(d,list) else d.get('deployList',[{}])[0]; dep=it.get('deploy',it); print(dep.get('status','?'))")
  echo "    status: ${STATUS}"
  case "$STATUS" in
    live) break ;;
    failed*|deactivated*) echo "deploy failed"; exit 1 ;;
  esac
  sleep 10
done
[ "$STATUS" = "live" ] || { echo "deploy did not become live in time"; exit 1; }

echo "==> Smoke test"
URL=$(api GET "/services/${SERVICE_ID}" > "$TMP/service_get.json"; python3 -c "import json,sys; d=json.load(open('$TMP/service_get.json')); s=d.get('service',d); print(s.get('serviceDetails',{}).get('url',''))")
echo "    url: ${URL}"
curl -fsS --max-time 30 "${URL}/health"; echo
curl -fsS --max-time 30 "${URL}/api/stats"; echo
curl -fsS -o /dev/null -w '    /mcp -> HTTP %{http_code}\n' --max-time 30 "${URL}/mcp"

echo "==> Done"
