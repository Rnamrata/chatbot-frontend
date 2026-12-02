#!/usr/bin/env bash
# Starts the Lens image and checks nginx serves the app, then stops it.
#
#   scripts/docker-smoke-test.sh [image]        (default: lens:local)
set -euo pipefail

IMAGE="${1:-lens:local}"
NAME="lens-smoke-$$"
PORT="${SMOKE_PORT:-4291}"
BASE="http://127.0.0.1:${PORT}"

fail() {
  echo "FAIL: $*" >&2
  docker logs "$NAME" 2>&1 | tail -30 >&2 || true
  exit 1
}
cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --name "$NAME" -p "${PORT}:80" "$IMAGE" >/dev/null

for i in $(seq 1 30); do
  curl -fsS "$BASE/" >/dev/null 2>&1 && break
  [ "$i" = "30" ] && fail "nginx did not answer within 30 s"
  sleep 1
done

curl -fsS "$BASE/" | grep -q '<app-root' || fail "/ did not serve the Lens page"
echo "  / serves the app"

curl -fsS "$BASE/chat/some-chat-id" | grep -q '<app-root' || fail "an app address did not get the Lens page"
echo "  app addresses such as /chat/... get the app"

js="$(curl -fsS "$BASE/" | grep -o 'main-[A-Za-z0-9]*\.js' | head -1)"
[ -n "$js" ] || fail "the page names no main script"
curl -fsSI "$BASE/$js" | grep -qi 'cache-control: public' || fail "$js is not served with long-term caching"
echo "  scripts are served with caching"

# /api/ goes to llm-chatbot, which isn't running here: nginx answers 502, not the app's page
api="$(curl -s -o /dev/null -w '%{http_code}' "$BASE/api/health")"
[ "$api" = "502" ] || [ "$api" = "504" ] || fail "/api/ is not passed on to llm-chatbot (got HTTP $api)"
echo "  /api/ is passed on to llm-chatbot"

echo "OK: the image works."
