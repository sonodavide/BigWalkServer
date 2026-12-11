#!/usr/bin/env bash
# Big Walk Server installer.
#   ./install.sh            set up BepInEx, the plugin and server.env (asks a few questions)
#   sudo ./install.sh --service   install and start the systemd service (after the step above)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

# BepInEx 6 be.755 from Thunderstore: the build the plugin is made for, and the one every Big Walk mod uses.
# The version is in the URL, so a newer BepInEx on Thunderstore changes nothing here until you change it.
BEPINEX_URL_DEFAULT="https://thunderstore.io/package/download/BepInEx/BepInExPack_IL2CPP/6.0.755/"
APP_ID=1478500

say()  { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33m!!  %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31mxx  %s\033[0m\n' "$*" >&2; exit 1; }
ask()  { local q="$1" def="${2:-}" a; read -r -p "$q${def:+ [$def]}: " a; a="${a:-$def}"
         case "$a" in *'"'*|*'$'*|*'`'*|*'\\'*) die "Please don't use \" \$ \` or \\ in settings." ;; esac; echo "$a"; }
esc()  { printf '%s' "$1" | sed -e 's/[&|]/\\&/g'; }

[ -f server.env ] && . ./server.env
GAME_DIR="${GAME_DIR:-$HERE/game}"
BEPINEX_URL="${BEPINEX_URL:-$BEPINEX_URL_DEFAULT}"
BEPINEX_SUBDIR="${BEPINEX_SUBDIR:-BepInExPack}"   # folder inside the zip that holds winhttp.dll

# ---------------------------------------------------------------- systemd service
if [ "${1:-}" = "--service" ]; then
  [ "$(id -u)" = 0 ] || die "Run it with sudo: sudo ./install.sh --service"
  RUN_AS="${SUDO_USER:-}"
  [ -n "$RUN_AS" ] && [ "$RUN_AS" != root ] || die "Run it with sudo from the user that should run the server (not as root)."
  [ -f server.env ] || die "Run ./install.sh (without sudo) first."
  cat > /etc/systemd/system/bigwalk-server.service <<EOF
[Unit]
Description=Big Walk dedicated server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$RUN_AS
WorkingDirectory=$HERE
ExecStart=$HERE/start-server.sh
ExecStop=$HERE/stop-server.sh
TimeoutStopSec=90
Restart=on-failure
RestartSec=30

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now bigwalk-server
  say "Service installed and started (user $RUN_AS)."
  echo "    Logs:   journalctl -u bigwalk-server -f    or    tail -f \"$GAME_DIR/BepInEx/LogOutput.log\""
  echo "    Stop:   sudo systemctl stop bigwalk-server   (saves the world first)"
  exit 0
fi

[ "$(id -u)" != 0 ] || die "Run ./install.sh as the user that will run the server, not as root."

# ---------------------------------------------------------------- 1. Wine
say "Checking Wine"
command -v wine >/dev/null || die "Wine is not installed. Debian/Ubuntu: sudo apt install wine64 xvfb    Fedora: sudo dnf install wine xorg-x11-server-Xvfb"
echo "    $(wine --version 2>/dev/null)"
if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && ! command -v xvfb-run >/dev/null; then
  warn "No display and no xvfb-run: if the server fails to start, install Xvfb (package xvfb / xorg-x11-server-Xvfb)."
fi
# The first start (and the first after a game update) generates BepInEx's interop files inside the game process:
# it peaks at about 6.5 GB and keeps that until restarted. Later starts use about 2.6 GB.
mem_mb="$(awk '/^(MemTotal|SwapTotal):/ {kb += $2} END {print int(kb / 1024)}' /proc/meminfo 2>/dev/null || echo 0)"
if [ "${mem_mb:-0}" -gt 0 ] && [ "$mem_mb" -lt 7000 ]; then
  warn "RAM + swap is ${mem_mb} MB. The FIRST start needs about 6.5 GB (later ones about 2.6 GB), or it is killed for lack of memory."
  echo "    Add swap before the first start, for example 4 GB:"
  echo "        sudo fallocate -l 4G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile"
  echo "        echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab    # keep it after a reboot"
fi

# ---------------------------------------------------------------- 2. Game files
say "Checking the game files in $GAME_DIR"
if [ ! -f "$GAME_DIR/Big Walk.exe" ]; then
  if command -v steamcmd >/dev/null; then
    echo "    Big Walk is not there yet. It can be downloaded with SteamCMD (your Steam account must own the game)."
    user="$(ask "    Steam username (empty to skip)")"
    if [ -n "$user" ]; then
      steamcmd +@sSteamCmdForcePlatformType windows +force_install_dir "$GAME_DIR" \
               +login "$user" +app_update "$APP_ID" validate +quit
    fi
  fi
  [ -f "$GAME_DIR/Big Walk.exe" ] || die "Put the Big Walk game folder (with 'Big Walk.exe' in it) at $GAME_DIR, then run ./install.sh again.
    From a PC: copy ...\\Steam\\steamapps\\common\\Big Walk  (for example with scp -r)."
fi
echo "    Found Big Walk.exe"

# ---------------------------------------------------------------- 3. BepInEx
say "Installing BepInEx 6 (be.755)"
if [ -f "$GAME_DIR/BepInEx/core/BepInEx.Unity.IL2CPP.dll" ] && [ -f "$GAME_DIR/dotnet/coreclr.dll" ]; then
  echo "    Already installed"
else
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  echo "    from $BEPINEX_URL"
  curl -fL --progress-bar -o "$tmp/bepinex.zip" "$BEPINEX_URL" || die "Could not download BepInEx."
  mkdir -p "$tmp/x"
  if command -v unzip >/dev/null; then unzip -q -o "$tmp/bepinex.zip" -d "$tmp/x"
  else python3 -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$tmp/bepinex.zip" "$tmp/x"; fi
  [ -f "$tmp/x/$BEPINEX_SUBDIR/winhttp.dll" ] || die "Unexpected BepInEx archive layout (no $BEPINEX_SUBDIR/winhttp.dll in the zip)."
  cp -a "$tmp/x/$BEPINEX_SUBDIR/." "$GAME_DIR/"
  echo "    Done"
fi

# ---------------------------------------------------------------- 4. Plugin
say "Installing the BigWalkServer plugin"
[ -f plugin/BigWalkServer.dll ] || die "plugin/BigWalkServer.dll is missing from this folder."
mkdir -p "$GAME_DIR/BepInEx/plugins/BigWalkServer"
cp plugin/BigWalkServer.dll "$GAME_DIR/BepInEx/plugins/BigWalkServer/"
echo "    Done"

# ---------------------------------------------------------------- 5. Settings
if [ -f server.env ]; then
  say "Keeping your existing server.env"
else
  say "Server settings (you can change them later in server.env)"
  world="$(ask "    World name (an existing save, or a new one to create)" "Server World")"
  genpw="$(tr -dc 'a-z0-9' </dev/urandom | head -c 8 || true)"
  pass="$(ask "    Password friends will type" "$genpw")"
  players="$(ask "    World made for how many players: 2, 3 or 4 (4 = 4+)" "4")"
  case "$players" in 2|3|4) ;; *) die "Players must be 2, 3 or 4." ;; esac
  maxp="$(ask "    How many people can be connected at once" "$players")"
  port="$(ask "    UDP port" "7777")"
  sed -e "s|^WORLD=.*|WORLD=\"$(esc "$world")\"|" \
      -e "s|^PASSWORD=.*|PASSWORD=\"$(esc "$pass")\"|" \
      -e "s|^PLAYERS=.*|PLAYERS=$players|" \
      -e "s|^MAXPLAYERS=.*|MAXPLAYERS=$maxp|" \
      -e "s|^PORT=.*|PORT=$port|" \
      server.env.example > server.env
  chmod 600 server.env
  echo "    Saved to server.env"
fi
. ./server.env

# ---------------------------------------------------------------- 6. Wine prefix
say "Preparing the Wine prefix (about a minute the first time)"
export WINEPREFIX="${WINEPREFIX:-$HERE/run/prefix}" WINEARCH=win64 WINEDEBUG=-all
mkdir -p "$HERE/run"
if [ ! -f "$WINEPREFIX/system.reg" ]; then
  if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then xvfb-run -a wineboot -i >/dev/null 2>&1 || true
  else wineboot -i >/dev/null 2>&1 || true; fi
fi
echo "    Done"

# ---------------------------------------------------------------- done
cat <<EOF

$(say "Installed.")
    Start it now:            ./start-server.sh
    Or as a service:         sudo ./install.sh --service

    The FIRST start takes several minutes (BepInEx prepares itself); later ones about a minute.
    It's ready when the log says SERVER READY:  tail -f "$GAME_DIR/BepInEx/LogOutput.log"

    Open UDP port ${PORT:-7777} in your firewall (and your provider's, if any), e.g.:
        sudo ufw allow ${PORT:-7777}/udp

    Friends join with N2NDirectConnect or KamRah's Direct Connect: this server's IP, password "${PASSWORD:-}".
EOF
