# Install with Docker

The server runs in a container (Debian with Wine and Xvfb), so nothing else needs installing on the machine.
It works on Linux x86_64 with Docker and Compose, or with Podman. The image does not contain the game either:
you still provide your own copy in `./game`.

## Steps

```sh
git clone https://github.com/sonodavide/BigWalkServer.git
cd BigWalkServer
# put the Big Walk folder here as ./game  (so ./game/Big Walk.exe exists), then:
mkdir -p data
# set WORLD, PASSWORD, PLAYERS, ... in docker-compose.yml (or in a .env file next to it)
docker compose up -d --build
docker compose logs -f          # the server is up at SERVER READY
```

- The **first start takes several minutes**. The container installs BepInEx into `./game`, creates the Wine prefix,
  and BepInEx prepares itself, which needs internet. Later starts take about a minute.
  That first start uses about 6.5 GB of RAM + swap and keeps it: run `docker compose restart` once after
  `SERVER READY`, then the server uses about 2.6 GB.
- **Files:** worlds in `./data/saves`, Wine and Unity logs in `./data/logs`, the Wine prefix in `./data/prefix`.
- **Stopping:** `docker compose stop` (or `down`) **saves the world** and quits cleanly; it waits up to 90 s.
  After a crash or a reboot the container starts again by itself (`restart: unless-stopped`).
- **File ownership:** the container runs as user 1000:1000, so the files in `./game` and `./data` stay yours.
  If `id -u` says otherwise, put `UID=...` and `GID=...` in `.env`.
- **Port:** players reach the server on **UDP 7777**. Open it in the firewall, and forward it on the router or use a VPN.
  To change it, set `PORT=...` in `.env`: the port mapping follows it.
- **Updating:** after a `git pull`, run `docker compose up -d --build`. For a game update, replace `./game` first.

## What the container does (for a setup of your own)

The image (`Dockerfile`) is `debian:trixie-slim` with `wine`, `wine64`, `xvfb` and `curl`. It also holds `start-server.sh`,
`stop-server.sh` and the plugin, in `/opt/bigwalk`.

On every start, `docker/entrypoint.sh`:

1. Checks that `/game/Big Walk.exe` exists and that `/game` and `/data` are writable.
2. Installs BepInEx into `/game` the first time, in the same way as on Linux
   ([install-linux.md](install-linux.md#what-installsh-does-for-a-manual-install), step 3).
3. Sets `Enabled = false` under `[Logging.Console]` in `BepInEx/config/BepInEx.cfg`. Without a terminal, the
   BepInEx console makes the game exit.
4. Creates the Wine prefix in `/data/prefix` with `wineboot -i` the first time.
5. Runs `start-server.sh`, with `GAME_DIR=/game`, `SAVE_DIR=/data/saves`, `RUN_DIR=/data/logs` and `WINEPREFIX=/data/prefix`,
   and shows `BepInEx/LogOutput.log` as the container's output.
6. On `docker stop` (SIGTERM), creates the file `/game/BepInEx/BigWalkServer/stop` so the plugin saves and quits.
   It kills the server after 80 s.

Without Compose:

```sh
docker build -t bigwalk-server .
docker run -d --name bigwalk --user "$(id -u):$(id -g)" -p 7777:7777/udp \
  -e WORLD="Server World" -e PASSWORD=changeme -e PLAYERS=4 \
  -v "$PWD/game:/game" -v "$PWD/data:/data" --stop-timeout 90 --restart unless-stopped bigwalk-server
```

With rootless Podman, add `--userns=keep-id`. On SELinux systems such as Fedora, also add `--security-opt label=disable`.
