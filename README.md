# Big Walk Server

A headless **dedicated server for [Big Walk](https://store.steampowered.com/app/1478500/)**, running on a Linux machine with Wine, or natively on [Windows](#windows).
It is a small [BepInEx](https://github.com/BepInEx/BepInEx) plugin plus a few scripts: the game boots without Steam
and without graphics, loads your world and hosts it over plain IP (the game's own Mirror/KCP transport, UDP 7777).
Friends join by IP address and password.

> **Status: early (v0.4.0).** Tested so far: the server boots, loads or creates a world, saves on its own and
> on stop, and a player joined it over LAN with N2NDirectConnect. Not tested yet: the chat commands, the `./saves` folder, and that
> a wrong password is actually refused. Please report what works for you.

## How players join

Big Walk has no "join by IP" screen of its own, so each player who joins installs one of these client mods
(with [r2modman](https://thunderstore.io/c/big-walk/p/ebkr/r2modman/) or the Thunderstore app):

- **[N2NDirectConnect](https://thunderstore.io/c/big-walk/p/lajilaji/N2NDirectConnect/)** by lajilaji: IPv4 address and password on the Join Game page.
- **[Direct Connect](https://thunderstore.io/c/big-walk/p/KamRah/Direct_Connect/)** by KamRah: IPv4, IPv6 or domain name, with password.
  It raises the network send rate to 60 and asks the host to use the same: this server always sends at 60.

In the game: **Join Game**, type the server's address and the password, confirm.
The world, saves and progress all live on the server.

## What you need

- A **Linux x86_64** machine (a VPS is fine) or a **Windows 10/11** PC. No GPU needed.
- About **3 GB of free RAM** (the server uses about 2.6 GB) and **5 GB of disk**.
- On Linux: **Wine** (tested with Wine 11) and, if the machine has no display, **Xvfb**. On Windows nothing else.
- **Your own copy of Big Walk** (the Windows build from Steam). This project does not include the game.

ARM servers (for example Oracle's free tier) are not supported: they would need Box64 on top of Wine.

## Installation

```sh
# 1. Wine (and Xvfb, for servers without a display)
sudo apt install wine64 xvfb                      # Debian / Ubuntu
# sudo dnf install wine xorg-x11-server-Xvfb      # Fedora

# 2. This repository
git clone https://github.com/sonodavide/BigWalkServer.git
cd BigWalkServer

# 3. The game: put the Big Walk folder here as ./game  (so ./game/Big Walk.exe exists)
#    from a PC:  scp -r ".../steamapps/common/Big Walk" user@server:BigWalkServer/game
#    (or skip it: with SteamCMD installed, the installer offers to download it)

# 4. Install: BepInEx, the plugin, your settings (asks world name, password, players)
./install.sh

# 5. Start it as a service that also starts at boot
sudo ./install.sh --service
```

The server listens on **UDP 7777** by default (change it with `PORT`), and players must be able to reach it there:
either forward the port on the server's router, or use a VPN such as Tailscale or
ZeroTier and join with the server's VPN address.

The **first start takes several minutes** while BepInEx prepares itself; later starts take about a minute.
The server is up when its log says `SERVER READY`:

```sh
tail -f game/BepInEx/LogOutput.log
```

Without the service: `./start-server.sh` to start, `./stop-server.sh` to save and stop.
With it: `sudo systemctl stop|start|restart bigwalk-server`, logs with `journalctl -u bigwalk-server -f`.

The server and the players must run **the same game version**: when Big Walk updates, update `./game` too
(see [When the game updates](#when-the-game-updates)).

### What install.sh does

1. Checks that Wine is installed.
2. Checks the game folder (or downloads it with SteamCMD, `+@sSteamCmdForcePlatformType windows`, app 1478500).
3. Downloads [BepInExPack IL2CPP 6.0.755](https://thunderstore.io/c/big-walk/p/BepInEx/BepInExPack_IL2CPP/) from Thunderstore
   and unzips it into `./game`. The version is pinned on purpose: the plugin is built against it, and it is what every
   Big Walk mod uses. A newer BepInEx on Thunderstore changes nothing until you change the version in `install.sh`.
4. Copies `plugin/BigWalkServer.dll` to `game/BepInEx/plugins/BigWalkServer/`.
5. Writes `server.env` from your answers.
6. Creates the Wine prefix in `./run/prefix`.

`sudo ./install.sh --service` writes `/etc/systemd/system/bigwalk-server.service` (run as the user who called sudo,
from this folder) and starts it. You can do all of this by hand too; the scripts are short.

### Settings

All in `server.env` (created by `install.sh`; see `server.env.example`). Restart the server after changing it.

| Setting | Default | Meaning |
|---|---|---|
| `WORLD` | `Server World` | Save slot to host. Created on first start if it doesn't exist. |
| `PASSWORD` | *(random)* | What friends type to join. |
| `PLAYERS` | `4` | 2, 3 or 4: which puzzle versions the world uses (4 is the game's "4+"). |
| `MAXPLAYERS` | same as `PLAYERS` | How many people can be connected at once. The `[Server]` player does not take a slot. |
| `PORT` | `7777` | UDP port. |
| `SAVE_DIR` | `./saves` | Folder for the worlds. |
| `TICKRATE` | `60` | Server frames per second while players are online. The server sends 60 network updates per second (to match KamRah's Direct Connect), which needs 60 fps; lower saves CPU but movement gets less smooth. |
| `IDLEFPS` | `5` | Frames per second while nobody is online. |

Advanced settings (autosave interval, physics rate, status log interval) are in
`game/BepInEx/config/bigwalk.server.cfg`, created on first start. Values from `server.env` win over that file.

## Windows

The server also runs natively on Windows, without Wine. The scripts are in `windows\` and use the same
`server.env` and settings as on Linux.

1. Get this repository (`git clone`, or *Code > Download ZIP* and unzip it).
2. Copy the Big Walk game folder into it as `game\`, so `game\Big Walk.exe` exists (in Steam: right-click Big Walk >
   Manage > Browse local files). Use a copy, not the Steam folder itself: BepInEx would load in the Big Walk you play
   with too. If `game\` is missing, the installer offers to copy it from Steam.
3. Double-click **`windows\install.bat`**: it installs BepInEx and the plugin and asks the world name, password and players.
4. Double-click **`windows\start-server.bat`**. The window shows the log; the server is up when it says `SERVER READY`
   (the first start takes several minutes). To stop: **Ctrl+C** in that window, or `windows\stop-server.bat`
   (both save the world first).

Options, from a Command Prompt in the repository folder:

- `windows\install.bat -Task` starts the server hidden every time you log on to Windows (a Scheduled Task
  "Big Walk Server"), and starts it now. Stop it with `windows\stop-server.bat`, remove it with `-RemoveTask`.
  It runs only while you are logged on: a logoff or shutdown ends it without the final save (it autosaves every 2 minutes).
- `windows\install.bat -Firewall` allows the UDP port in Windows Firewall. It needs an administrator window;
  otherwise it prints the command to run in one. For friends over the internet, also forward the UDP port on your router.
  If Windows asks whether to allow `Big Walk.exe` on the network, choose *Allow*: cancelling adds a rule that blocks it.

The worlds are kept in `saves\` (`SAVE_DIR`). This matters on Windows: the game's own folder,
`%USERPROFILE%\AppData\LocalLow\House House\Big Walk\user_data\save_games`, is the one your own Big Walk uses;
the plugin's `-savedir` keeps the server's worlds apart, so no separate Windows user is needed.
Logs: `game\BepInEx\LogOutput.log` and `run\unity.log`. `start-server` turns off BepInEx's own console window
(`[Logging.Console]` in `game\BepInEx\config\BepInEx.cfg`), because closing it would kill the server without saving.

## Your worlds

The server keeps its worlds in **`./saves`** (change it with `SAVE_DIR` in `server.env`), apart from any normal
Big Walk install on the same machine. One file per world: `save_<name>_<id>.sav`, plus a `.bak` the game keeps.

- **Play a world you already have:** copy its `save_<name>_<id>.sav` into `./saves` and set `WORLD` to its name.
  On a Windows PC the game keeps them in `%USERPROFILE%\AppData\LocalLow\House House\Big Walk\user_data\save_games\`.
- **Back up:** copy `./saves`. The server saves every 2 minutes and when it stops.
- At start the log shows where it saves: `Saves folder: ...`.

## The `[Server]` player

Big Walk has no host without a player: whoever hosts is also in the world. So the server keeps one player,
named **`[Server]`**, frozen where it spawned. It does not count for `MAXPLAYERS` and does not change the puzzles
(those follow `PLAYERS`).

If a spot ever needs every player present, any player can move it with text chat:

| Command | What it does |
|---|---|
| `!tp` | `[Server]` appears right behind you |
| `!follow` | `[Server]` keeps coming back to you when you walk more than 25 m away |
| `!stay` | stops following and stays where it is |
| `!help` | lists the commands |

Commands are not shown to other players.

## When the game updates

1. Update the game files in `./game` on the server (copy them again, or re-run SteamCMD).
2. Start the server: BepInEx notices the new game version and regenerates its files (slow first start again).
3. If the log shows `Patch target not found` or the server never gets to `SERVER READY`, the update changed something
   the plugin relies on: open an issue with the log.

## Building from source

You need the [.NET SDK](https://dotnet.microsoft.com/download) 8 or newer, and a game folder where BepInEx has
already run once (the build references the interop assemblies it generates in `BepInEx/interop/`).

```sh
cd mod
dotnet build -c Release -p:GameDir=/path/to/game
```

The build also copies the DLL to `plugin/BigWalkServer.dll` (the committed copy that `install.sh` and
`start-server.sh` use) and into `<GameDir>/BepInEx/plugins/BigWalkServer/`. Commit `plugin/BigWalkServer.dll` together
with the source change; on the server a `git pull` and a restart are then enough to update.

`tools/dump` is a small helper that lists the game's classes and methods from the interop assemblies, for
finding new patch targets after a game update:

```sh
dotnet run --project tools/dump -- /path/to/game/BepInEx/interop Assembly-CSharp 'NetworkMinder' 
```

`test-join.sh` starts a second, headless copy of the game that joins a server and reports in its log whether it got in.
It is a development aid and still unreliable.

## How it works

The plugin patches the game with Harmony, only when started with `-dedicated`:

- **Boot without Steam:** skips the Steam initialisation, the Steam ticket and the Epic login the game waits for,
  then loads the next scene itself.
- **Host over IP:** turns on the game's own auto-host mode, forces the IP transport, picks or creates the world,
  and sets the port, an IPv4 socket (what works under Wine), the password and the connection limit right before Mirror starts listening.
- **Quiet background work:** Steam presence, the friends list and the Epic lobby are switched off.
- **Own save folder:** redirects the game's save folder (`SavePlatform.GetSaveGameFolder`/`GetPathForName`) to `SAVE_DIR`.
- **Server housekeeping:** freezes and names the host player, mutes voice decoding on the server, lowers the frame
  rate when nobody is online, saves periodically, and quits cleanly when `stop-server.sh` (or `stop-server.bat`) asks.

## Credits

- The approach (boot Big Walk headless under Wine, then host with BepInEx patches) is inspired by
  **[BigWalkPhoneHost](https://github.com/sx3-sam/BigWalkPhoneHost)** by sx3-sam, which does it on Android phones
  with Winlator. This plugin is a separate implementation written from scratch, for Linux servers.
- Players join with **[N2NDirectConnect](https://thunderstore.io/c/big-walk/p/lajilaji/N2NDirectConnect/)** by lajilaji
  or **[Direct Connect](https://thunderstore.io/c/big-walk/p/KamRah/Direct_Connect/)** by KamRah.
- Built on [BepInEx](https://github.com/BepInEx/BepInEx), [Il2CppInterop](https://github.com/BepInEx/Il2CppInterop) and [Harmony](https://github.com/pardeike/Harmony).

## Disclaimer

Big Walk is © House House. This project does not include the game or any of its files: bring your own,
legally owned copy. It is an unofficial community tool for hosting your own game, and it is not affiliated
with or endorsed by House House.

## License

The code and scripts in this repository are under the [MIT license](LICENSE). It covers only this project's own work:
not Big Walk, and not BepInEx (LGPL-2.1) or its components, which `install.sh` downloads from their official source
instead of shipping them here.
