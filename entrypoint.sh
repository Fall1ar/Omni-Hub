#!/bin/sh
set -e

# Fly volumes are root-owned, so the runtime user cannot write the database
# directory until ownership is fixed. Start as root, fix it, then drop privileges.
if [ "$(id -u)" = "0" ]; then
  if [ -d /data ]; then
    chown appuser:appuser /data 2>/dev/null || true
  fi
  exec setpriv --reuid=appuser --regid=appuser --init-groups "$@"
fi

exec "$@"
