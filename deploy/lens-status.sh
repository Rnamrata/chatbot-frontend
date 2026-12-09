#!/usr/bin/env bash
# What a Lens server runs and how its updates went:  bash deploy/lens-status.sh
set -uo pipefail

LENS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="${LENS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/lens}"
cd "$LENS_DIR"

echo "Images: ${LENS_IMAGE_TAG:-$(grep -s '^LENS_IMAGE_TAG=' .env | cut -d= -f2)}"
echo
printf '%-22s %-10s %-9s %s\n' SERVICE STATE COMMIT BUILT
for s in lens llm-chatbot code-review-backend; do
  id="$(docker compose ps -aq "$s" 2>/dev/null | head -n1)"
  if [ -z "$id" ]; then printf '%-22s %s\n' "$s" "no container"; continue; fi
  state="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id")"
  image="$(docker inspect -f '{{.Image}}' "$id")"
  rev="$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$image" | cut -c1-7)"
  built="$(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.created"}}' "$image" | cut -c1-16)"
  printf '%-22s %-10s %-9s %s\n' "$s" "$state" "${rev:--}" "${built:--}"
done

echo
if command -v systemctl > /dev/null && systemctl list-timers lens-update.timer --no-legend 2>/dev/null | grep -q .; then
  # The timer counts from boot and from the last run, so list-timers works out the time. Its
  # first four columns are the time ("Wed 2026-12-09 00:53:01 EST"); the wait is worked out here.
  next="$(systemctl list-timers lens-update.timer --no-legend | awk '{print $1, $2, $3, $4}')"
  wait=$(( ($(date -d "$next" +%s) - $(date +%s) + 59) / 60 ))
  if [ "$wait" -gt 0 ]; then echo "Next check: $next (in ${wait} min)"; else echo "Next check: $next (now)"; fi
else
  echo "The update timer isn't installed (sudo bash deploy/install.sh)."
fi

echo
echo "Last updates:"
if [ -s "$STATE_DIR/updates.log" ]; then tail -n 8 "$STATE_DIR/updates.log"; else echo "  none yet"; fi
if [ -s "$STATE_DIR/bad-images" ]; then
  echo
  echo "Images that failed their health check (never tried again): $(wc -l < "$STATE_DIR/bad-images")"
fi
