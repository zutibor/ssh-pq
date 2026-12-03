#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each @test runs in its own subshell by design
# Integration tests: real ssh against two unprivileged sshd instances on
# 127.0.0.1, one offering only a post-quantum key exchange and one offering
# only a classic one. Skipped when no sshd is available or it cannot start.

bats_require_minimum_version 1.5.0

setup_file() {
  export ROOT SCRIPT D
  ROOT=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
  SCRIPT=$ROOT/ssh-pq
  D=$BATS_FILE_TMPDIR

  SSHD=$(command -v sshd 2>/dev/null || true)
  for c in /usr/sbin/sshd /usr/local/sbin/sshd /opt/homebrew/sbin/sshd; do
    [ -n "$SSHD" ] || { [ -x "$c" ] && SSHD=$c; }
  done
  [ -n "$SSHD" ] || return 0

  REAL_SSH=$(command -v ssh)
  export REAL_SSH
  PQ_KEX=''
  for k in mlkem768x25519-sha256 sntrup761x25519-sha512 sntrup761x25519-sha512@openssh.com; do
    if "$REAL_SSH" -Q kex | grep -qx "$k"; then
      PQ_KEX=$k
      break
    fi
  done
  [ -n "$PQ_KEX" ] || return 0

  ssh-keygen -q -t ed25519 -N '' -f "$D/host_key"
  ssh-keygen -q -t ed25519 -N '' -f "$D/client_key"
  cp "$D/client_key.pub" "$D/authorized_keys"
  chmod 600 "$D/authorized_keys"

  base=$((20000 + $$ % 20000))
  export PQ_PORT=$base CLASSIC_PORT=$((base + 1))
  start_sshd pq "$PQ_PORT" "$PQ_KEX"
  start_sshd classic "$CLASSIC_PORT" curve25519-sha256
}

start_sshd() { # name port kex
  cat >"$D/$1.conf" <<EOF
Port $2
ListenAddress 127.0.0.1
HostKey $D/host_key
AuthorizedKeysFile $D/authorized_keys
PidFile $D/$1.pid
StrictModes no
UsePAM no
PasswordAuthentication no
KbdInteractiveAuthentication no
KexAlgorithms $3
EOF
  "$SSHD" -f "$D/$1.conf" -D -e >"$D/$1.log" 2>&1 &
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -s "$D/$1.pid" ] && return 0
    sleep 0.5
  done
}

teardown_file() {
  for n in pq classic; do
    [ -s "$D/$n.pid" ] && kill "$(cat "$D/$n.pid")" 2>/dev/null
  done
  return 0
}

setup() {
  if ! [ -s "$D/pq.pid" ] || ! [ -s "$D/classic.pid" ]; then
    # CI sets SSH_PQ_REQUIRE_INTEGRATION so a broken setup fails instead of skipping.
    [ -z "${SSH_PQ_REQUIRE_INTEGRATION:-}" ] || {
      cat "$D"/*.log 2>/dev/null
      false
    }
    skip "no usable sshd"
  fi
  export SSH_PQ_REAL=$REAL_SSH
  export HOME=$BATS_TEST_TMPDIR/home XDG_CONFIG_HOME=$BATS_TEST_TMPDIR/home/.config
  mkdir -p "$HOME"
  unset NO_COLOR SSH_PQ_CRITICAL_YEAR
}

ssh_pq() { # port args...
  port=$1
  shift
  run --separate-stderr sh "$SCRIPT" -F /dev/null -i "$D/client_key" \
    -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile="$D/known_hosts" -p "$port" "$@"
}

@test "real PQ server is reported as OK" {
  ssh_pq "$PQ_PORT" 127.0.0.1 echo hello
  [ "$status" -eq 0 ]
  [ "$output" = hello ]
  [ "${stderr_lines[0]}" = "⚛︎ Post Quantum OK" ]
}

@test "real classic server is reported as not post quantum" {
  SSH_PQ_CRITICAL_YEAR=$(($(date +%Y) + 1)) ssh_pq "$CLASSIC_PORT" 127.0.0.1 true
  [ "$status" -eq 0 ]
  [ "${stderr_lines[0]}" = "⚛︎ Post Quantum WARNING" ]
  [ "${stderr_lines[1]}" = "Connection 127.0.0.1 is not post quantum secure" ]
  [[ "$stderr" != *"store now, decrypt later"* ]]
}

@test "remote exit code is preserved" {
  ssh_pq "$PQ_PORT" 127.0.0.1 'exit 7'
  [ "$status" -eq 7 ]
}

@test "remote stderr passes through" {
  ssh_pq "$PQ_PORT" 127.0.0.1 'echo oops >&2'
  [ "${stderr_lines[1]}" = oops ]
}

@test "a rekey during the session is reported once" {
  ssh_pq "$CLASSIC_PORT" -o RekeyLimit=1K 127.0.0.1 "head -c 200000 /dev/zero | tr '\\0' x"
  [ "$status" -eq 0 ]
  [ "${#output}" -eq 200000 ]
  [ "$(grep -c 'Post Quantum' <<<"$stderr")" -eq 1 ]
}

@test "-f returns as soon as ssh goes to the background" {
  # Not through `run`: its capture pipe would be held open by the background ssh.
  start=$(date +%s)
  sh "$SCRIPT" -F /dev/null -i "$D/client_key" -o IdentitiesOnly=yes -o BatchMode=yes \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile="$D/known_hosts" \
    -p "$PQ_PORT" -f 127.0.0.1 'sleep 5' >"$BATS_TEST_TMPDIR/out" 2>&1
  [ $(($(date +%s) - start)) -lt 4 ]
}
