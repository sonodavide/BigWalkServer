# Big Walk Server

A headless **dedicated server for [Big Walk](https://store.steampowered.com/app/1478500/)**, running on a Linux machine with Wine.
It is a small [BepInEx](https://github.com/BepInEx/BepInEx) plugin plus a few scripts: the game boots without Steam
and without graphics, loads your world and hosts it over plain IP (the game's own Mirror/KCP transport, UDP 7777).
Friends join by IP address and password.

> **Status: early (v0.3.0).** Tested so far: the server boots, loads or creates a world, saves on its own and
> on stop, and a player joined it over LAN with N2NDirectConnect. Not tested yet: the chat commands, and that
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

- A **Linux x86_64** machine (a VPS is fine). No GPU needed.
- About **3 GB of free RAM** (the server uses about 2.6 GB) and **5 GB of disk**.
- **Wine** (tested with Wine 11) and, if the machine has no display, **Xvfb**.
- **Your own copy of Big Walk** (the Windows build from Steam). This project does not include the game.

ARM servers (for example Oracle's free tier) are not supported: they would need Box64 on top of Wine.

## Installation

The steps below put everything in `/opt/bigwalk`, run by a user called `bigwalk`. Any folder works.

### 1. Install Wine and Xvfb

```sh
# Debian / Ubuntu
sudo apt install wine64 xvfb
# Fedora
sudo dnf install wine xorg-x11-server-Xvfb
```

### 2. Get this repository

```sh
sudo useradd -m bigwalk
sudo mkdir /opt/bigwalk && sudo chown bigwalk: /opt/bigwalk
sudo -u bigwalk git clone https://github.com/sonodavide/BigWalkServer.git /opt/bigwalk
```

### 3. Copy the game

Put the whole game folder at `/opt/bigwalk/game`, so that `/opt/bigwalk/game/Big Walk.exe` exists. Either:

- copy it from a PC where Big Walk is installed (`...\Steam\steamapps\common\Big Walk`), or
- download it on the server with [SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD), using an account that owns the game:
  ```sh
  steamcmd +@sSteamCmdForcePlatformType windows +force_install_dir /opt/bigwalk/game \
           +login YOUR_STEAM_USER +app_update 1478500 validate +quit
  ```

The server and the players must run **the same game version**. Turn off automatic updates on the server
and update it when your friends' games update.

### 4. Install BepInEx 6 (bleeding edge, build 755)

Download **[BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755](https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip)**
and unzip it into the game folder:

```sh
cd /opt/bigwalk/game
curl -L -o /tmp/bepinex.zip "https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip"
unzip -o /tmp/bepinex.zip
```

`winhttp.dll`, `doorstop_config.ini`, `dotnet/` and `BepInEx/` should now sit next to `Big Walk.exe`.

### 5. Install the plugin

Put `BigWalkServer.dll` (from [Releases](https://github.com/sonodavide/BigWalkServer/releases), or
[built from source](#building-from-source)) here:

```
/opt/bigwalk/game/BepInEx/plugins/BigWalkServer/BigWalkServer.dll
```

The plugin does nothing unless the game is started with `-dedicated`, so it is harmless in a normal game install.

### 6. Configure

```sh
cd /opt/bigwalk
cp server.env.example server.env
nano server.env
```

| Setting | Default | Meaning |
|---|---|---|
| `WORLD` | `Server World` | Save slot to host. Created on first start if it doesn't exist. |
| `PASSWORD` | *(none)* | What friends type to join. Set one: without it anyone who finds the port can join. |
| `PLAYERS` | `4` | 2, 3 or 4: which puzzle versions the world uses (4 is the game's "4+"). |
| `MAXPLAYERS` | same as `PLAYERS` | How many people can be connected at once. The `[Server]` player does not take a slot. |
| `PORT` | `7777` | UDP port. |
| `TICKRATE` | `60` | Server frames per second while players are online. The server sends 60 network updates per second (to match KamRah's Direct Connect), which needs 60 fps; lower saves CPU but movement gets less smooth. |
| `IDLEFPS` | `5` | Frames per second while nobody is online. |

Advanced settings (autosave interval, physics rate, status log interval) are in
`game/BepInEx/config/bigwalk.server.cfg`, created on first start. Values from `server.env` win over that file.

### 7. Open the port

Allow **UDP 7777** (or your `PORT`) in the server's firewall, and in your provider's firewall or security group if it has one.

```sh
sudo ufw allow 7777/udp                                          # ufw
sudo firewall-cmd --permanent --add-port=7777/udp && sudo firewall-cmd --reload   # firewalld
```

### 8. First start

```sh
sudo -u bigwalk /opt/bigwalk/start-server.sh
```

The **first start takes several minutes**: BepInEx generates its interop assemblies from the game. Later starts take
about a minute. The server is up when the log shows `SERVER READY`:

```sh
tail -f /opt/bigwalk/game/BepInEx/LogOutput.log
```

Stop it with `Ctrl+C`, or cleanly (it saves first) with `./stop-server.sh` from another terminal.

### 9. Run it as a service

```sh
sudo cp /opt/bigwalk/contrib/bigwalk-server.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now bigwalk-server
journalctl -u bigwalk-server -f
```

`systemctl stop bigwalk-server` saves the world before quitting.

## Your worlds

Saves live in the server's Wine prefix:

```
/opt/bigwalk/run/prefix/drive_c/users/bigwalk/AppData/LocalLow/House House/Big Walk/user_data/save_games/
```

To host a world you already played, copy its `save_<name>_<id>.sav` there from your PC
(`%USERPROFILE%\AppData\LocalLow\House House\Big Walk\user_data\save_games\`), then set `WORLD` to its name.
The server saves every 2 minutes and when it stops. Back that folder up now and then.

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

1. Update the game files on the server (step 3).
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

The DLL is built to `mod/bin/Release/net6.0/BigWalkServer.dll` and copied into `<GameDir>/BepInEx/plugins/BigWalkServer/`.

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
- **Server housekeeping:** freezes and names the host player, mutes voice decoding on the server, lowers the frame
  rate when nobody is online, saves periodically, and quits cleanly when `stop-server.sh` asks.

## Credits

- The approach (boot Big Walk headless under Wine, then host with BepInEx patches) is inspired by
  **[BigWalkPhoneHost](https://github.com/sx3-sam/BigWalkPhoneHost)** by sx3-sam, which does it on Android phones
  with Winlator. This plugin is a separate implementation written from scratch, for Linux servers.
- Players join with **[N2NDirectConnect](https://thunderstore.io/c/big-walk/p/lajilaji/N2NDirectConnect/)** by lajilaji
  or **[Direct Connect](https://thunderstore.io/c/big-walk/p/KamRah/Direct_Connect/)** by KamRah.
- Built on [BepInEx](https://github.com/BepInEx/BepInEx), [Il2CppInterop](https://github.com/BepInEx/Il2CppInterop) and [Harmony](https://github.com/pardeike/Harmony).

Big Walk is © House House. This is an unofficial community project, not affiliated with or endorsed by House House.
It contains no game files: you need your own copy of the game.

## License

[MIT](LICENSE)
