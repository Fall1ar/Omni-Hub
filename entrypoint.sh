#!/bin/sh
set -e

export HOME=/app

# On hosts with a mounted volume (Fly.io), the mount is root-owned; fix
# ownership before dropping privileges. On Render there is no volume, so
# /data is created at build time and already owned by appuser.
if [ "$(id -u)" = "0" ] && [ -d /data ]; then
  chown appuser:appuser /data 2>/dev/null || true
fi

# Drop privileges only when setpriv is available (util-linux). Otherwise
# keep running as the current user (root on Render, which is allowed).
if command -v setpriv >/dev/null 2>&1 && [ "$(id -u)" = "0" ]; then
  exec setpriv --reuid=appuser --regid=appuser --init-groups env HOME=/app "$@"
fi

exec "$@"
