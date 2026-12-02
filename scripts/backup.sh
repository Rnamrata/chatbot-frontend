#!/usr/bin/env bash
# Saves llm-chatbot's data (the vector store, the chats and the overviews) into one archive.
#
#   scripts/backup.sh [--with-uploads] [destination folder]     (default folder: ./backups)
#
# llm-chatbot is paused while the files are copied, so the vector store's database is not
# half-written; Lens shows "reconnecting" for those seconds. --with-uploads also saves the
# original files added as sources (PDFs can be large; the vector store doesn't need them).
# Set DOCKER_CONTEXT=kiri (or pass the context to docker another way) to reach Kiri.
#
# To restore: stop everything (docker compose down), move the old folders aside, then
#   tar -xzf backups/lens-<date>.tar.gz -C ../llm-chatbot
set -euo pipefail

cd "$(dirname "$0")/.."              # the folder with compose.yaml
DATA_DIR="${LLM_CHATBOT_DIR:-../llm-chatbot}"   # where llm-chatbot keeps its data
WITH_UPLOADS=false
if [ "${1:-}" = "--with-uploads" ]; then WITH_UPLOADS=true; shift; fi
DEST="${1:-backups}"

folders=(chroma_db data)
$WITH_UPLOADS && folders+=(uploads)
for f in "${folders[@]}"; do
  [ -d "$DATA_DIR/$f" ] || { echo "Nothing to back up: $DATA_DIR/$f doesn't exist" >&2; exit 1; }
done

mkdir -p "$DEST"
archive="$DEST/lens-$(date +%Y%m%d-%H%M%S).tar.gz"

paused=false
if docker compose ps --status running --services 2>/dev/null | grep -qx llm-chatbot; then
  docker compose pause llm-chatbot >/dev/null
  paused=true
fi
# Unpause even if the copy fails
trap '$paused && docker compose unpause llm-chatbot >/dev/null' EXIT

tar -czf "$archive" -C "$DATA_DIR" "${folders[@]}"

echo "Saved ${folders[*]} to $archive ($(du -h "$archive" | cut -f1))"
