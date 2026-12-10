#!/usr/bin/env bash
# Headless test client: joins a Big Walk server and reports in the log whether it got in.
# usage: ./test-join.sh ADDRESS PASSWORD [PORT]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ADDR="${1:?address}"; PASS="${2:-}"; PORT="${3:-7777}"
# Own copy of the game folder (reflink on btrfs/xfs: no extra space), so its BepInEx log and config
# don't collide with a server running from the same machine.
SRC="${GAME_DIR:-$HERE/game}"; GAME_DIR="$HERE/run/game-client"
if [ ! -d "$GAME_DIR" ]; then cp -a --reflink=auto "$SRC" "$GAME_DIR"; fi
mkdir -p "$GAME_DIR/BepInEx/plugins/BigWalkServer"
cp "$SRC/BepInEx/plugins/BigWalkServer/BigWalkServer.dll" "$GAME_DIR/BepInEx/plugins/BigWalkServer/"
rm -f "$GAME_DIR"/BepInEx/LogOutput*.log
export WINEPREFIX="$HERE/run/prefix-client" WINEARCH=win64 WINEDEBUG=-all
export WINEDLLOVERRIDES="winhttp=n,b;mscoree=;mshtml="
cd "$GAME_DIR"
wine "Big Walk.exe" -batchmode -nographics -nosteam -testjoin "$ADDR" -port "$PORT" -password "$PASS" -testseconds 15 \
  -logFile "$(winepath -w "$HERE/run/unity-client.log")" >/dev/null 2>&1 || true
grep -h -E 'Big Walk Server|TEST' "$GAME_DIR"/BepInEx/LogOutput*.log 2>/dev/null | tail -12
