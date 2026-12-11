# Big Walk dedicated server: Wine + Xvfb + the BigWalkServer plugin and scripts.
# The game is NOT in the image: bind-mount your own copy at /game (see docker-compose.yml).
FROM debian:trixie-slim

# Debian's own 64-bit Wine (10.0 in trixie): wine (wrappers) + wine64 (loader) + libwine.
# Big Walk is 64-bit only, so no i386 multiarch / wine32: Debian's wine wrapper runs wine64 directly
# (it only prints a "wine32 is missing" hint, which WINEDEBUG=-all silences).
# --no-install-recommends keeps out Mesa, GStreamer plugins and the like; the few recommends that matter are listed:
# libgnutls30t64 (HTTPS from inside Wine: BepInEx downloads Unity libraries on first start), fonts-wine, X client libs.
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      wine wine64 wine64-preloader libwine fonts-wine \
      libgnutls30t64 libdbus-1-3 \
      libxcomposite1 libxcursor1 libxfixes3 libxi6 libxinerama1 libxrandr2 libxrender1 libxxf86vm1 \
      xvfb xauth \
      ca-certificates curl unzip procps \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix \
 && mkdir -p /game /data && chmod 1777 /data

COPY start-server.sh stop-server.sh /opt/bigwalk/
COPY plugin/ /opt/bigwalk/plugin/
COPY docker/entrypoint.sh /opt/bigwalk/docker/entrypoint.sh
RUN chmod 0755 /opt/bigwalk/*.sh /opt/bigwalk/docker/entrypoint.sh

# Everything the server writes goes to /game (BepInEx) and /data (prefix, saves, logs).
# HOME and USER are set because the container may run as a UID with no /etc/passwd entry.
ENV GAME_DIR=/game \
    WINEPREFIX=/data/prefix \
    SAVE_DIR=/data/saves \
    RUN_DIR=/data/logs \
    HOME=/data/home \
    USER=bigwalk \
    WINEARCH=win64 \
    WINEDEBUG=-all \
    LANG=C.UTF-8

# Non-root by default; docker-compose.yml overrides it with the host user's UID/GID.
USER 1000:1000
WORKDIR /data
EXPOSE 7777/udp
STOPSIGNAL SIGTERM
# Healthy once the plugin logged SERVER READY (the log is started fresh on every container start).
HEALTHCHECK --start-period=20m --interval=30s --timeout=5s \
  CMD grep -q 'SERVER READY' "$GAME_DIR/BepInEx/LogOutput.log" || exit 1
ENTRYPOINT ["/opt/bigwalk/docker/entrypoint.sh"]
