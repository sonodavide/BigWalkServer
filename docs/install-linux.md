# Install on Linux (Wine)

For a Linux x86_64 machine or VPS. You need about 3 GB of free RAM and 5 GB of disk, and your own copy of Big Walk
(the Windows build from Steam). ARM machines are not supported.

## Steps

```sh
# 1. Wine, and Xvfb for a machine without a display
sudo apt install wine64 xvfb                      # Debian / Ubuntu
# sudo dnf install wine xorg-x11-server-Xvfb      # Fedora

# 2. This repository
git clone https://github.com/sonodavide/BigWalkServer.git
cd BigWalkServer

# 3. The game, as ./game (so ./game/Big Walk.exe exists). From a PC, for example:
#    scp -r ".../steamapps/common/Big Walk" user@server:BigWalkServer/game
#    With SteamCMD installed, the installer can download it instead.

# 4. Install: asks the world name, password and players
./install.sh

# 5. Optional: run it as a service that also starts at boot
sudo ./install.sh --service
```

The **first start takes several minutes** while BepInEx prepares itself; later starts take about a minute.
The server is up when the log says `SERVER READY`.

| | Without the service | With the service |
|---|---|---|
| Start | `./start-server.sh` | `sudo systemctl start bigwalk-server` |
| Stop (saves first) | `./stop-server.sh` | `sudo systemctl stop bigwalk-server` |
| Log | `tail -f game/BepInEx/LogOutput.log` | `journalctl -u bigwalk-server -f` |

Players reach the server on **UDP 7777** (`PORT` in `server.env`): open it in the firewall (`sudo ufw allow 7777/udp`),
and forward it on the router, or use a VPN such as Tailscale or ZeroTier.
The worlds are in `./saves`. Settings are in `server.env` (see the [README](../README.md#settings)).

## What install.sh does (for a manual install)

1. Checks that `wine` is installed.
2. Checks that `game/Big Walk.exe` exists. With SteamCMD it can download the game:
   `steamcmd +@sSteamCmdForcePlatformType windows +force_install_dir "$PWD/game" +login <user> +app_update 1478500 validate +quit`.
3. Downloads [BepInExPack IL2CPP 6.0.755](https://thunderstore.io/package/download/BepInEx/BepInExPack_IL2CPP/6.0.755/)
   and copies the contents of the zip's `BepInExPack/` folder into `game/` (so `game/winhttp.dll` exists). The version is
   pinned: the plugin is built against it.
4. Copies `plugin/BigWalkServer.dll` to `game/BepInEx/plugins/BigWalkServer/`.
5. Writes `server.env` from `server.env.example` and your answers.
6. Creates the Wine prefix: `WINEPREFIX=$PWD/run/prefix WINEARCH=win64 xvfb-run -a wineboot -i`.

`--service` writes `/etc/systemd/system/bigwalk-server.service`. It runs `start-server.sh` as the user who called sudo,
from this folder, with `stop-server.sh` as `ExecStop`. Then it runs `systemctl enable --now bigwalk-server`.

`start-server.sh` does the rest on every start, so use it even after a manual install. It links the game's save folder
in the prefix to `SAVE_DIR`, writes `steam_appid.txt`, copies the plugin again, and runs
`xvfb-run -a wine "Big Walk.exe" -batchmode -nographics -dedicated -nosteam -port … -world … -password …`.
