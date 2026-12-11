#!/usr/bin/env bash
# Asks the Big Walk server to save and quit, then waits for it to exit.
# Under systemd (ExecStop) it waits on $MAINPID; by hand it waits for the plugin to pick up the request.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$HERE/server.env" ] && . "$HERE/server.env"
GAME_DIR="${GAME_DIR:-$HERE/game}"
STOP="$GAME_DIR/BepInEx/BigWalkServer/stop"

mkdir -p "$(dirname "$STOP")"
touch "$STOP"
echo "Stop requested; waiting for the server to save and quit..."

for _ in $(seq 1 60); do
  if [ -n "${MAINPID:-}" ]; then
    if ! kill -0 "$MAINPID" 2>/dev/null; then
      # The game has quit. Wine helpers (winedevice.exe) sometimes linger, and systemd would wait
      # TimeoutStopSec for them: end this prefix's Wine processes now.
      WINEPREFIX="${WINEPREFIX:-${RUN_DIR:-$HERE/run}/prefix}" wineserver -k 2>/dev/null || true
      echo "Server stopped."; exit 0
    fi
  elif [ ! -e "$STOP" ]; then
    sleep 10; echo "Server saved and is quitting."; exit 0
  fi
  sleep 1
done
echo "Server did not stop within 60 s." >&2
exit 1
