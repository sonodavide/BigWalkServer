# Install on Windows

The server runs natively on Windows 10 or 11, without Wine. You need about 3 GB of free RAM and 5 GB of disk.

## Steps

1. Get this repository: `git clone`, or *Code > Download ZIP* and unzip it.
2. Copy the Big Walk game folder into it as `game\`, so `game\Big Walk.exe` exists. In Steam: right-click Big Walk >
   Manage > Browse local files. Use a copy, not the Steam folder itself: BepInEx would also load in the Big Walk you play.
   If `game\` is missing, the installer offers to copy it from Steam.
3. Double-click **`windows\install.bat`**. It asks the world name, password and players.
4. Double-click **`windows\start-server.bat`**. The window shows the log. The server is up when it says `SERVER READY`
   (the first start takes several minutes). That first start uses a lot more memory (about 6.5 GB under Wine)
   and keeps it: stop the server and start it again once.
5. To stop: **Ctrl+C** in that window, or `windows\stop-server.bat`. Both save the world first.

Players reach the server on **UDP 7777** (`PORT` in `server.env`). Allow it with `windows\install.bat -Firewall`
(run it from a Command Prompt opened as administrator). For friends over the internet, also forward the port on your
router, or use a VPN such as Tailscale or ZeroTier. If Windows asks whether to let `Big Walk.exe` on the network,
choose *Allow*: cancelling adds a rule that blocks it.

The worlds are in `saves\`, apart from those of the Big Walk you play. Logs: `game\BepInEx\LogOutput.log` and `run\unity.log`.

**Start at logon:** `windows\install.bat -Task` adds a Scheduled Task, "Big Walk Server", that starts the server hidden
every time you log on, and starts it now. Stop it with `windows\stop-server.bat` and remove the task with `-RemoveTask`.
The task runs only while you are logged on. A logoff or shutdown ends the server without the final save, so up to
2 minutes of play since the last autosave can be lost.

## What install.bat does (for a manual install)

`install.bat` only runs `windows\install.ps1` with PowerShell, bypassing the execution policy. The script then:

1. Checks that `game\Big Walk.exe` exists, or offers to copy the game from the Steam library.
2. Installs the **Microsoft Visual C++ 2015-2022 runtime (x64)** from https://aka.ms/vs/17/release/vc_redist.x64.exe
   if it is missing (`vcruntime140.dll`, `vcruntime140_1.dll` or `msvcp140.dll` not in `System32`). Steam installs it
   with the game, but a fresh Windows does not have it. Without it the game's Epic and voice libraries do not load,
   and players stay on "connecting".
3. Downloads [BepInExPack IL2CPP 6.0.755](https://thunderstore.io/package/download/BepInEx/BepInExPack_IL2CPP/6.0.755/)
   and copies the contents of the zip's `BepInExPack\` folder into `game\` (so `game\winhttp.dll` exists).
4. Unblocks the downloaded scripts and copies `plugin\BigWalkServer.dll` to `game\BepInEx\plugins\BigWalkServer\`.
5. Writes `server.env` from `server.env.example` and your answers.

`-Firewall` runs `New-NetFirewallRule -DisplayName 'Big Walk Server (UDP 7777)' -Direction Inbound -Protocol UDP -LocalPort 7777 -Action Allow`.

`start-server.bat` does the rest on every start, so use it even after a manual install:

1. Writes `steam_appid.txt`.
2. Copies the plugin again.
3. Sets `Enabled = false` under `[Logging.Console]` in `game\BepInEx\config\BepInEx.cfg`. Closing that console window
   would kill the server without saving.
4. Runs `"Big Walk.exe" -batchmode -nographics -dedicated -nosteam -port … -world … -password … -savedir <SAVE_DIR>`.

`stop-server.bat` creates the file `game\BepInEx\BigWalkServer\stop`. The plugin then saves and quits.
