#!/usr/bin/env bash
# Big Walk dedicated server (Wine + BepInEx + BigWalkServer plugin).
# Settings come from the environment, or from server.env next to this script.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$HERE/server.env" ] && . "$HERE/server.env"

GAME_DIR="${GAME_DIR:-$HERE/game}"
RUN_DIR="${RUN_DIR:-$HERE/run}"  # Unity log and the default Wine prefix
export WINEPREFIX="${WINEPREFIX:-$RUN_DIR/prefix}"
PORT="${PORT:-7777}"
PASSWORD="${PASSWORD:-}"
PLAYERS="${PLAYERS:-4}"          # 2-4: what the world is tuned for
MAXPLAYERS="${MAXPLAYERS:-$PLAYERS}"   # people who can connect at once (the server itself not counted)
WORLD="${WORLD:-Server World}"   # created if it doesn't exist
TICKRATE="${TICKRATE:-60}"       # server fps while players are online (network sends at 60/s need 60)
SAVE_DIR="${SAVE_DIR:-$HERE/saves}"   # where the worlds are kept
IDLEFPS="${IDLEFPS:-5}"          # server fps while nobody is online (0 = off)

export WINEARCH=win64 WINEDEBUG=-all
export WINEDLLOVERRIDES="winhttp=n,b;mscoree=;mshtml="
mkdir -p "$RUN_DIR" "$SAVE_DIR"
echo 1478500 > "$GAME_DIR/steam_appid.txt"
# Keep the installed plugin in step with the one in this folder (after a git pull, for example).
if [ -f "$HERE/plugin/BigWalkServer.dll" ]; then
  mkdir -p "$GAME_DIR/BepInEx/plugins/BigWalkServer"
  cp "$HERE/plugin/BigWalkServer.dll" "$GAME_DIR/BepInEx/plugins/BigWalkServer/"
fi

SAVE_DIR_WIN="$(winepath -w "$SAVE_DIR" 2>/dev/null)" || { echo "winepath failed for $SAVE_DIR" >&2; exit 1; }
args=(-batchmode -nographics -dedicated -nosteam -port "$PORT" -players "$PLAYERS" -maxplayers "$MAXPLAYERS" -world "$WORLD" -savedir "$SAVE_DIR_WIN" -tickrate "$TICKRATE" -idlefps "$IDLEFPS"
      -logFile "$(winepath -w "$RUN_DIR/unity.log" 2>/dev/null || echo 'Z:\tmp\bigwalk-unity.log')")
[ -n "$PASSWORD" ] && args+=(-password "$PASSWORD")

cd "$GAME_DIR"
# Wine needs a display even in batch mode on some setups; use Xvfb when there is none.
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
  # winepath above started a wineserver with no display. The game would join it, and Unity then fails with
  # "Failed to create batch mode window": let that wineserver exit first, so the game starts one under Xvfb.
  wineserver -w
  exec xvfb-run -a wine "Big Walk.exe" "${args[@]}"
fi
exec wine "Big Walk.exe" "${args[@]}"
