#!/bin/sh
# Starts two sshd instances on one host: port 22 offers only the key exchange
# algorithms in PQ_KEX, port 2222 only those in CLASSIC_KEX.
set -eu

: "${PQ_KEX:?set PQ_KEX to the post-quantum KexAlgorithms list}"
: "${CLASSIC_KEX:?set CLASSIC_KEX to the classic KexAlgorithms list}"

ssh-keygen -A >/dev/null

config() { # name port kex
  cat >"/etc/ssh/sshd_config.$1" <<CONF
Port $2
HostKey /etc/ssh/ssh_host_ed25519_key
PidFile /run/sshd-$1.pid
AuthorizedKeysFile /keys/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PrintMotd no
Banner /etc/ssh/banner.$1
Subsystem sftp internal-sftp
KexAlgorithms $3
CONF
  printf 'server:%s (%s) - KexAlgorithms %s\n' "$2" "$1" "$3" >"/etc/ssh/banner.$1"
}

config classic 2222 "$CLASSIC_KEX"
config pq 22 "$PQ_KEX"

# The classic instance daemonizes and logs to a file; the PQ instance stays in
# the foreground as the container's main process.
/usr/sbin/sshd -f /etc/ssh/sshd_config.classic -E /var/log/sshd-classic.log
exec /usr/sbin/sshd -D -e -f /etc/ssh/sshd_config.pq
