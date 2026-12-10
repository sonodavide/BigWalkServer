#!/usr/bin/env bash
# Container entrypoint (PID 1) for the Big Walk dedicated server.
#  1. checks the bind-mounted game folder, installs BepInEx into it if missing
#  2. creates the Wine prefix if missing
#  3. runs /opt/bigwalk/start-server.sh in the background and shows BepInEx/LogOutput.log on stdout (docker logs)
#  4. on SIGTERM/SIGINT (docker stop) asks the plugin to save and quit, waits up to STOP_TIMEOUT s, then kills
set -euo pipefail

APP="$(cd "$(dirname "$0")/.." && pwd)"   # /opt/bigwalk in the image
GAME_DIR="${GAME_DIR:-/game}"
export GAME_DIR
export WINEPREFIX="${WINEPREFIX:-/data/prefix}" SAVE_DIR="${SAVE_DIR:-/data/saves}" RUN_DIR="${RUN_DIR:-/data/logs}"
# The container may run as any UID (compose "user:"), usually one with no /etc/passwd entry: give Wine a name and a home.
export HOME="${HOME:-/data/home}" USER="${USER:-bigwalk}"
[ "$HOME" = / ] && export HOME=/data/home
export WINEARCH=win64 WINEDEBUG="${WINEDEBUG:--all}"
STOP_TIMEOUT="${STOP_TIMEOUT:-80}"   # keep it below the compose stop_grace_period (90 s)
BEPINEX_URL="${BEPINEX_URL:-https://thunderstore.io/package/download/BepInEx/BepInExPack_IL2CPP/6.0.755/}"
BEPINEX_SUBDIR="${BEPINEX_SUBDIR:-BepInExPack}"

LOG="$GAME_DIR/BepInEx/LogOutput.log"
STOP="$GAME_DIR/BepInEx/BigWalkServer/stop"
WINE_LOG="$RUN_DIR/wine.log"

say() { printf '[bigwalk] %s\n' "$*"; }
die() { printf '[bigwalk] ERROR: %s\n' "$*" >&2; exit 1; }

# Until the server runs, a stop just ends the setup (after the command in progress finishes).
trap 'say "Stopped during setup."; exit 143' TERM INT

# ---------------------------------------------------------------- checks
say "Running as uid $(id -u), gid $(id -g)."
[ "$(id -u)" != 0 ] || say "Warning: running as root; files in the game and data folders will belong to root."
[ -f "$GAME_DIR/Big Walk.exe" ] || die "'$GAME_DIR/Big Walk.exe' not found.
    The game is not part of the image: bind-mount your Big Walk folder (the Windows build from Steam) at $GAME_DIR,
    e.g. put it in ./game next to docker-compose.yml (so ./game/Big Walk.exe exists)."
[ -w "$GAME_DIR" ] || die "$GAME_DIR is not writable by uid $(id -u). BepInEx writes into the game folder:
    chown -R $(id -u):$(id -g) ./game on the host, or set UID/GID (see docker-compose.yml)."
[ ! -e "$GAME_DIR/BepInEx" ] || [ -w "$GAME_DIR/BepInEx" ] || die "$GAME_DIR/BepInEx is not writable by uid $(id -u): chown -R $(id -u):$(id -g) ./game on the host."
for d in "$SAVE_DIR" "$RUN_DIR" "$HOME" "$(dirname "$WINEPREFIX")"; do
  mkdir -p "$d" 2>/dev/null && [ -w "$d" ] || die "Cannot write to $d as uid $(id -u).
    Create the data folder on the host as your user before starting (mkdir -p data), or chown it to $(id -u):$(id -g)."
done
if [ -e "$WINEPREFIX" ] && [ ! -O "$WINEPREFIX" ]; then
  die "The Wine prefix $WINEPREFIX belongs to another user (Wine refuses it). Delete it (it is recreated) or chown it to $(id -u):$(id -g)."
fi

# ---------------------------------------------------------------- BepInEx
if [ -f "$GAME_DIR/BepInEx/core/BepInEx.Unity.IL2CPP.dll" ] && [ -f "$GAME_DIR/dotnet/coreclr.dll" ]; then
  say "BepInEx is installed."
else
  say "Installing BepInEx from $BEPINEX_URL"
  tmp="$(mktemp -d)"
  curl -fsSL -o "$tmp/bepinex.zip" "$BEPINEX_URL" || die "Could not download BepInEx."
  mkdir -p "$tmp/x"
  unzip -q -o "$tmp/bepinex.zip" -d "$tmp/x"
  [ -f "$tmp/x/$BEPINEX_SUBDIR/winhttp.dll" ] || die "Unexpected BepInEx archive layout (no $BEPINEX_SUBDIR/winhttp.dll in the zip)."
  cp -a "$tmp/x/$BEPINEX_SUBDIR/." "$GAME_DIR/"
  rm -rf "$tmp"
  say "BepInEx installed."
fi

# No BepInEx console: in a container Wine has no terminal to give it, and its first write fails with
# "IOException: Invalid handle", which ends the game. The log still reaches docker logs through LogOutput.log.
CFG="$GAME_DIR/BepInEx/config/BepInEx.cfg"
if [ -f "$CFG" ]; then
  sed -i '/^\[Logging\.Console\]/,/^\[/ s/^Enabled = true/Enabled = false/' "$CFG"
else
  mkdir -p "$(dirname "$CFG")"; printf '[Logging.Console]\nEnabled = false\n' > "$CFG"
fi

# ---------------------------------------------------------------- leftovers from a previous run
# The container's /tmp survives a restart: drop stale X and wineserver locks. Only as PID 1 (in the container),
# where nothing else runs yet; never on a host.
if [ "$$" = 1 ]; then
  rm -f /tmp/.X*-lock /tmp/.X11-unix/X* 2>/dev/null || true
  rm -rf "/tmp/.wine-$(id -u)" 2>/dev/null || true
fi
rm -f "$STOP"
# Keep the previous BepInEx log, and start the new one empty so docker logs shows only this run.
[ ! -f "$LOG" ] || mv -f "$LOG" "$RUN_DIR/LogOutput.prev.log"

# ---------------------------------------------------------------- Wine prefix
if [ ! -f "$WINEPREFIX/system.reg" ]; then
  say "Creating the Wine prefix in $WINEPREFIX (about a minute)"
  xvfb-run -a sh -c 'wineboot -i && wineserver -w' >"$RUN_DIR/wineboot.log" 2>&1 || true
  [ -f "$WINEPREFIX/system.reg" ] || { tail -n 30 "$RUN_DIR/wineboot.log" >&2; die "wineboot failed (log: $RUN_DIR/wineboot.log)."; }
fi

# ---------------------------------------------------------------- server
say "Starting the server (world '${WORLD:-Server World}', UDP ${PORT:-7777}). The first start takes several minutes."
say "Worlds are kept in $SAVE_DIR (./data/saves on the host)."
say "Wine output goes to $WINE_LOG; the BepInEx log follows."
# The BepInEx log is the server's log; Wine's own output is mostly noise and goes to a file (shown here on failure).
tail -n +1 -F "$LOG" 2>/dev/null &
TAIL_PID=$!
# Own session/process group, so a forced stop can kill the whole tree (xvfb-run, Xvfb, wine).
setsid "$APP/start-server.sh" >>"$WINE_LOG" 2>&1 &
SERVER_PID=$!

stopping=0 deadline=0
on_signal() {
  if [ "$stopping" = 1 ]; then
    say "Second stop signal: killing the server now."
    deadline=0; return
  fi
  stopping=1; deadline=$((SECONDS + STOP_TIMEOUT))
  say "Stop requested: asking the server to save and quit (up to ${STOP_TIMEOUT} s)."
  mkdir -p "$(dirname "$STOP")"; touch "$STOP"
}
trap on_signal TERM INT

set +e
while kill -0 "$SERVER_PID" 2>/dev/null; do
  if [ "$stopping" = 1 ]; then
    # The plugin deletes the stop file when it loads and only acts on it once the server is up:
    # until SERVER READY, put it back so the server quits as soon as it can.
    if [ ! -e "$STOP" ] && ! grep -q 'SERVER READY' "$LOG" 2>/dev/null; then touch "$STOP" 2>/dev/null; fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      say "The server did not quit in time: killing it."
      kill -TERM -- "-$SERVER_PID" 2>/dev/null; sleep 3
      kill -KILL -- "-$SERVER_PID" 2>/dev/null; wineserver -k 2>/dev/null
      break
    fi
  fi
  sleep 1
done
wait "$SERVER_PID"; rc=$?
rm -f "$STOP"

sleep 2; kill "$TAIL_PID" 2>/dev/null   # let tail print the last lines
if [ "$stopping" = 1 ]; then
  say "Server stopped (exit code $rc)."
elif [ "$rc" != 0 ]; then
  say "The server exited with code $rc. Last lines of $WINE_LOG:" >&2
  tail -n 30 "$WINE_LOG" >&2
else
  say "Server exited."
fi
exit "$rc"
