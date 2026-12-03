#!/bin/sh
# Creates the shared client key pair on first start (once, even when both
# clients start together), then runs the command as the demo user.
set -eu

if mkdir /keys/.lock 2>/dev/null; then
  if [ ! -s /keys/id_ed25519 ]; then
    ssh-keygen -q -t ed25519 -N '' -C ssh-pq-check -f /keys/id_ed25519
    cp /keys/id_ed25519.pub /keys/authorized_keys
    chown demo:demo /keys/id_ed25519 /keys/id_ed25519.pub /keys/authorized_keys
    chmod 600 /keys/id_ed25519
    chmod 644 /keys/id_ed25519.pub /keys/authorized_keys
  fi
  : >/keys/.ready
else
  i=0
  until [ -e /keys/.ready ]; do
    i=$((i + 1))
    [ "$i" -le 50 ] || {
      echo "entrypoint: timed out waiting for the client key" >&2
      exit 1
    }
    sleep 0.2
  done
fi

exec su-exec demo "$@"
