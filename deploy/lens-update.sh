#!/usr/bin/env bash
# Keeps a Lens server on the images approved for production, and puts the previous ones back if
# a new one isn't healthy. A systemd timer runs it (deploy/install.sh sets that up); it is safe to
# run by hand too:  bash deploy/lens-update.sh
#
# 1. Pulls the images compose.yaml names (with LENS_IMAGE_TAG=stable in .env: the `stable` tags
#    that the "Promote to production" workflows move after an approval).
# 2. Nothing changed: done. Something changed: restarts those services and waits for them to be
#    healthy.
# 3. Not healthy in time: tags the previous images as current again, restarts on them, and
#    remembers the bad image so later runs don't try it again. A newer approved image is tried
#    as usual.
#
# Each run logs one line or a few to the system log:  journalctl -t lens-update
set -euo pipefail

LENS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="${LENS_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/lens}"
WAIT_SECONDS="${LENS_HEALTH_WAIT:-300}"
SERVICES=(lens llm-chatbot code-review-backend)

mkdir -p "$STATE_DIR"
BAD="$STATE_DIR/bad-images"
touch "$BAD"

log() {
  echo "$*"
  { echo "$(date '+%F %T') $*"; } >> "$STATE_DIR/updates.log"
  command -v logger > /dev/null && logger -t lens-update -- "$*" || true
}

# One run at a time (a run by hand and the timer could otherwise overlap)
exec 9> "$STATE_DIR/lock"
flock -n 9 || { echo "Another update is running."; exit 0; }

cd "$LENS_DIR"
compose() { docker compose "$@"; }

# The review service reports "not ready" without Ollama, which would look like a bad image.
# Right after a boot Ollama may still be starting: wait for it, then try again next time.
OLLAMA="${LENS_OLLAMA_CHECK-http://127.0.0.1:11434/api/version}"
if [ -n "$OLLAMA" ] && ! curl -fsS -m 5 "$OLLAMA" > /dev/null 2>&1; then
  echo "Ollama isn't answering at $OLLAMA yet; trying again next time."
  exit 0
fi

# The image compose.yaml names for one service. (`config --images <service>` also lists the
# images of the services it depends on, so it can't be used for this.)
image_of() {
  compose config --format json | python3 -c 'import json, sys; print(json.load(sys.stdin)["services"][sys.argv[1]]["image"])' "$1"
}
running_id() {
  local id
  id="$(compose ps -q "$1" 2>/dev/null | head -n1)"
  [ -n "$id" ] && docker inspect -f '{{.Image}}' "$id" 2>/dev/null || true
}
local_id() { docker image inspect -f '{{.Id}}' "$1" 2>/dev/null || true; }
revision() { docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$1" 2>/dev/null | cut -c1-7; }

# A service is ready when it is healthy; one without a health check, when it is running.
ready() {
  local id state
  id="$(compose ps -q "$1" | head -n1)"
  [ -n "$id" ] || return 1
  state="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id")"
  [ "$state" = healthy ] || [ "$state" = running ]
}

declare -A OLD IMAGE
for s in "${SERVICES[@]}"; do
  IMAGE[$s]="$(image_of "$s")"
  [ -n "${IMAGE[$s]}" ] || { log "Could not read the image of $s from compose.yaml."; exit 1; }
  OLD[$s]="$(running_id "$s")"
done

if ! compose pull --quiet "${SERVICES[@]}"; then
  log "Could not pull the images (offline, or not published yet). Lens keeps running as it is."
  exit 0
fi

changed=()
for s in "${SERVICES[@]}"; do
  new="$(local_id "${IMAGE[$s]}")"
  [ -n "$new" ] || continue
  if grep -qxF "$new" "$BAD"; then
    # Already failed once: keep the tag on what runs now, so compose doesn't start the bad one
    [ -n "${OLD[$s]}" ] && docker tag "${OLD[$s]}" "${IMAGE[$s]}"
    continue
  fi
  [ "$new" != "${OLD[$s]}" ] && changed+=("$s")
done

if [ ${#changed[@]} -eq 0 ]; then
  # Started after a reboot, or stopped by hand: make sure Lens runs, without logging every 5 minutes
  compose up -d --no-recreate > /dev/null 2>&1 || true
  echo "Up to date."
  exit 0
fi

summary=""
for s in "${changed[@]}"; do summary+=" $s@$(revision "${IMAGE[$s]}")"; done
log "Updating:$summary"

# A failed `up` (a dependency that never became healthy, say) counts as not healthy: roll back
compose up -d "${SERVICES[@]}" || log "Starting the new images failed."

deadline=$((SECONDS + WAIT_SECONDS))
healthy=false
while [ $SECONDS -lt $deadline ]; do
  all=true
  for s in "${SERVICES[@]}"; do ready "$s" || { all=false; break; }; done
  if $all; then healthy=true; break; fi
  sleep 10
done

if $healthy; then
  log "Updated:$summary. All services healthy."
  exit 0
fi

# Not healthy: put the previous images back for the services that changed
for s in "${changed[@]}"; do
  bad="$(local_id "${IMAGE[$s]}")"
  echo "$bad" >> "$BAD"
  log "$s@$(revision "${IMAGE[$s]}") was not healthy within ${WAIT_SECONDS}s. Its last log lines:"
  compose logs --tail 15 --no-log-prefix "$s" 2>&1 | while IFS= read -r line; do log "  $line"; done
  if [ -n "${OLD[$s]}" ]; then
    docker tag "${OLD[$s]}" "${IMAGE[$s]}"
  fi
done
compose up -d "${SERVICES[@]}" || log "Starting the previous images failed too: see docker compose ps."
log "ROLLED BACK:$summary. Lens runs the previous images again."
exit 1
