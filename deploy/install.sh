#!/usr/bin/env bash
# Makes this Linux machine a Lens server that follows production: runs the `stable` images and
# updates itself after each approved promotion, shortly after boot and then every 5 minutes.
#
#   sudo bash deploy/install.sh              install, or update the settings
#   sudo bash deploy/install.sh --remove     stop the automatic updates (Lens keeps running)
#
# Needs Docker with the compose plugin, and the user who runs it with sudo in the docker group.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run it with sudo: sudo bash $0" >&2; exit 1; }
USER_NAME="${SUDO_USER:?Run it with sudo from your own account, not as root}"
LENS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNIT_DIR=/etc/systemd/system

if [ "${1:-}" = --remove ]; then
  systemctl disable --now lens-update.timer 2>/dev/null || true
  rm -f "$UNIT_DIR/lens-update.service" "$UNIT_DIR/lens-update.timer"
  systemctl daemon-reload
  echo "Automatic updates removed. Lens keeps running; .env still sets LENS_IMAGE_TAG."
  exit 0
fi

id -nG "$USER_NAME" | grep -qw docker || { echo "$USER_NAME isn't in the docker group." >&2; exit 1; }

# Follow production: LENS_IMAGE_TAG=stable in the .env next to compose.yaml (other lines kept)
ENV_FILE="$LENS_DIR/.env"
touch "$ENV_FILE"
if grep -q '^LENS_IMAGE_TAG=' "$ENV_FILE"; then
  sed -i 's/^LENS_IMAGE_TAG=.*/LENS_IMAGE_TAG=stable/' "$ENV_FILE"
else
  echo 'LENS_IMAGE_TAG=stable' >> "$ENV_FILE"
fi
chown "$USER_NAME": "$ENV_FILE"

cat > "$UNIT_DIR/lens-update.service" <<EOF
[Unit]
Description=Update Lens to the images approved for production
Wants=network-online.target
After=network-online.target docker.service ollama.service

[Service]
Type=oneshot
User=$USER_NAME
WorkingDirectory=$LENS_DIR
ExecStart=/usr/bin/env bash $LENS_DIR/deploy/lens-update.sh
TimeoutStartSec=20min
EOF

cat > "$UNIT_DIR/lens-update.timer" <<EOF
[Unit]
Description=Check for new Lens images shortly after boot, then every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
RandomizedDelaySec=30s

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now lens-update.timer
echo "Installed. The first check runs now; follow it with:  journalctl -t lens-update -f"
systemctl start --no-block lens-update.service
