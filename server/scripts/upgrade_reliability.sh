#!/usr/bin/env bash
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${1:-$HOME/pedal/pedal-telemetry}"
BASE=29115328a06aea201b0754707437817f0909324c
[[ -f "$DEST/.env" && -f "$DEST/compose.yaml" ]] || { echo "Existing deployment not found"; exit 1; }
[[ "$SRC" != "$(cd "$DEST" && pwd)" ]] || { echo "Source and deployment must differ"; exit 1; }
# Refuse to clobber any local customizations, except a previous identical upgrade.
for f in backend/app/main.py mosquitto/config/acl; do
  if ! cmp -s "$SRC/$f" "$DEST/$f" && ! git -C "$SRC" show "$BASE:server/$f" | cmp -s - "$DEST/$f"; then
    echo "Local changes or different release in $DEST/$f. Review before deploying." >&2
    exit 1
  fi
done
if [[ -f "$DEST/backend/app/device_health.py" ]] && ! cmp -s "$SRC/backend/app/device_health.py" "$DEST/backend/app/device_health.py"; then
  echo "Existing custom device_health.py; stopping." >&2; exit 1
fi
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$DEST/upgrade-backups/pre-reliability-$STAMP"
mkdir -p "$BACKUP"
cp -a "$DEST/backend" "$BACKUP/backend"
cp -a "$DEST/mosquitto/config/acl" "$BACKUP/acl"
cd "$DEST"
docker compose exec -T backend python - "$STAMP" <<'PY'
import sqlite3,sys
src=sqlite3.connect('/data/pedals.sqlite3')
dst=sqlite3.connect('/data/pedals-pre-reliability-'+sys.argv[1]+'.sqlite3')
try: src.backup(dst)
finally: dst.close(); src.close()
PY
docker compose cp "backend:/data/pedals-pre-reliability-$STAMP.sqlite3" "$BACKUP/pedals.sqlite3"
# ACL bind mount is a directory; restart broker to reload it. No data reset.
cp "$SRC/backend/app/"{main.py,device_health.py} "$DEST/backend/app/"
cp "$SRC/mosquitto/config/acl" "$DEST/mosquitto/config/acl"
docker compose restart mqtt
docker compose up -d --build --no-deps backend
WEB_PORT="$(awk -F= '$1=="WEB_PORT" {print $2}' .env | tail -1 | tr -d '\r')"
[[ "$WEB_PORT" =~ ^[0-9]+$ ]] || { echo 'Cannot parse WEB_PORT'; exit 1; }
curl --retry 15 --retry-connrefused --retry-delay 2 --connect-timeout 3 -fsS "http://127.0.0.1:$WEB_PORT/health"
printf '\nBackend live; /device-health expects 503 until firmware is upgraded. Backup: %s\n' "$BACKUP"
docker compose ps
