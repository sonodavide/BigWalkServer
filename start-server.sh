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

args=(-batchmode -nographics -dedicated -nosteam -port "$PORT" -players "$PLAYERS" -maxplayers "$MAXPLAYERS" -world "$WORLD" -tickrate "$TICKRATE" -idlefps "$IDLEFPS"
      -logFile "$(winepath -w "$RUN_DIR/unity.log" 2>/dev/null || echo 'Z:\tmp\bigwalk-unity.log')")
[ -n "$PASSWORD" ] && args+=(-password "$PASSWORD")
# winepath started a wineserver (and on the first run created the prefix). Let it exit: the prefix is then complete,
# and with no display the game must not join it ("Failed to create batch mode window" under xvfb-run).
wineserver -w

# Worlds in SAVE_DIR: the game's own save folder in the prefix becomes a link to it, so every read, write and
# backup of the game lands there. (The plugin's -savedir is not used: IL2CPP inlined the game's folder lookup.)
SAVE_DIR="$(cd "$SAVE_DIR" && pwd)"
users="$WINEPREFIX/drive_c/users"
profile="$users/${USER:-$(id -un)}"
if [ ! -d "$profile" ]; then   # Wine named the profile otherwise: take the one that is not Public
  for d in "$users"/*/; do d="${d%/}"; if [ "${d##*/}" != Public ] && [ -d "$d" ]; then profile="$d"; fi; done
fi
[ -d "$profile" ] || { echo "No user folder in $users: cannot link the save folder." >&2; exit 1; }
games="$profile/AppData/LocalLow/House House/Big Walk/user_data/save_games"
if [ ! -L "$games" ] || [ "$(readlink "$games")" != "$SAVE_DIR" ]; then
  mkdir -p "$(dirname "$games")"
  if [ -d "$games" ] && [ ! -L "$games" ]; then
    # Worlds from before (or a prefix copied from elsewhere): move them into SAVE_DIR, never over a file there.
    for f in "$games"/* "$games"/.[!.]*; do
      if [ -e "$f" ] && [ ! -e "$SAVE_DIR/${f##*/}" ]; then mv "$f" "$SAVE_DIR"/; fi
    done
    if ! rmdir "$games" 2>/dev/null; then
      old="$games.old-$(date +%Y%m%d-%H%M%S)"; mv "$games" "$old"
      echo "Some files were already in $SAVE_DIR under the same name; the old copies are in $old" >&2
    fi
  fi
  ln -sfn "$SAVE_DIR" "$games"
fi
echo "Saves folder: $SAVE_DIR"

cd "$GAME_DIR"
# Wine needs a display even in batch mode on some setups; use Xvfb when there is none.
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
  exec xvfb-run -a wine "Big Walk.exe" "${args[@]}"
fi
exec wine "Big Walk.exe" "${args[@]}"
