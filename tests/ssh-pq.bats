#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each @test runs in its own subshell by design
# Unit tests: ssh-pq runs against tests/fake-ssh, which replays a recorded
# stderr fixture. TEST_SHELL selects the shell that runs ssh-pq (default sh).

bats_require_minimum_version 1.5.0

setup() {
  ROOT=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
  SCRIPT=$ROOT/ssh-pq
  FIX=$BATS_TEST_DIRNAME/fixtures
  read -ra SH <<<"${TEST_SHELL:-sh}" # e.g. "busybox sh"
  export HOME=$BATS_TEST_TMPDIR/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state
  mkdir -p "$HOME"
  export SSH_PQ_REAL=$BATS_TEST_DIRNAME/fake-ssh
  export FAKE_SSH_ARGS=$BATS_TEST_TMPDIR/args
  unset NO_COLOR SSH_PQ_CRITICAL_YEAR SSH_PQ_DOWNLOAD_URL FAKE_SSH_STDOUT FAKE_SSH_RC
  THIS_YEAR=$(date +%Y)
  # Keep the level independent of today's date: WARNING tests set the critical
  # year in the future, ALERT tests set it to this year.
  NEXT_YEAR=$((THIS_YEAR + 1))
}

pq() { run --separate-stderr "${SH[@]}" "$SCRIPT" "$@"; }

# --- report -----------------------------------------------------------------

@test "ML-KEM hybrid kex is reported as OK" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt
  pq host.example
  [ "$status" -eq 0 ]
  [ "$stderr" = "⚛︎ Post Quantum OK" ]
}

@test "sntrup761 hybrid kex is reported as OK" {
  export FAKE_SSH_STDERR=$FIX/pq-sntrup.txt
  pq host.example
  [ "$stderr" = "⚛︎ Post Quantum OK" ]
}

@test "classic kex is a WARNING before the critical year" {
  export FAKE_SSH_STDERR=$FIX/classic.txt SSH_PQ_CRITICAL_YEAR=$NEXT_YEAR
  pq admin@old-router
  [ "${stderr_lines[0]}" = "⚛︎ Post Quantum WARNING" ]
  [ "${stderr_lines[1]}" = "Connection old-router is not post quantum secure" ]
}

@test "classic kex is an ALERT from the critical year on" {
  export FAKE_SSH_STDERR=$FIX/classic.txt SSH_PQ_CRITICAL_YEAR=$THIS_YEAR
  pq old-router
  [ "${stderr_lines[0]}" = "⚛︎ Post Quantum ALERT" ]
}

@test "an invalid critical year falls back to the default" {
  export FAKE_SSH_STDERR=$FIX/classic.txt SSH_PQ_CRITICAL_YEAR='20x8'
  pq old-router
  [ "$status" -eq 0 ]
  [[ "${stderr_lines[0]}" == "⚛︎ Post Quantum "* ]]
}

@test "a rekey later in the session is not reported again" {
  export FAKE_SSH_STDERR=$FIX/classic.txt SSH_PQ_CRITICAL_YEAR=$NEXT_YEAR
  pq old-router
  [ "$(grep -c 'Post Quantum' <<<"$stderr")" -eq 1 ]
}

@test "OpenSSH's own non-PQ warning is replaced by the report" {
  export FAKE_SSH_STDERR=$FIX/classic.txt
  pq old-router
  [[ "$stderr" != *"store now, decrypt later"* ]]
  [[ "$stderr" != *"** WARNING"* ]]
}

@test "debug lines are hidden, other stderr passes through in order" {
  export FAKE_SSH_STDERR=$FIX/classic.txt SSH_PQ_CRITICAL_YEAR=$NEXT_YEAR
  pq old-router
  [ "${#stderr_lines[@]}" -eq 4 ]
  [[ "${stderr_lines[2]}" == "Warning: Permanently added"* ]]
  [ "${stderr_lines[3]}" = "remote says hello on stderr" ]
}

@test "a last line without a newline is kept" {
  export FAKE_SSH_STDERR=$FIX/no-trailing-newline.txt
  pq host
  [ "${stderr_lines[1]}" = "prompt without newline" ]
}

@test "no colors when stderr is not a terminal" {
  export FAKE_SSH_STDERR=$FIX/classic.txt
  pq old-router
  [[ "$stderr" != *$'\033'* ]]
}

# --- passthrough of stdout, exit code and arguments --------------------------

@test "stdout is untouched" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt FAKE_SSH_STDOUT="remote output"
  pq host uname
  [ "$output" = "remote output" ]
}

@test "the exit code of ssh is preserved" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt FAKE_SSH_RC=42
  pq host false
  [ "$status" -eq 42 ]
}

@test "LogLevel=DEBUG1 is added in front of the user's arguments" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt
  pq -p 2222 host 'echo a b'
  [ "$(cat "$FAKE_SSH_ARGS")" = "$(printf '%s\n' -o LogLevel=DEBUG1 -p 2222 host 'echo a b')" ]
}

# --- destination parsing -----------------------------------------------------

dest_of() { # args... -> prints the destination named in the WARNING
  FAKE_SSH_STDERR=$FIX/classic.txt run --separate-stderr "${SH[@]}" "$SCRIPT" "$@"
  printf '%s\n' "${stderr_lines[1]}" | sed 's/^Connection \(.*\) is not post quantum secure$/\1/'
}

@test "destination: plain host" {
  [ "$(dest_of host1)" = host1 ]
}

@test "destination: user@ prefix is removed" {
  [ "$(dest_of root@host1)" = host1 ]
}

@test "destination: user name containing @ is split at the last @" {
  [ "$(dest_of 'user@corp.example@host1')" = host1 ]
}

@test "destination: option arguments are skipped" {
  [ "$(dest_of -i key -p 22 -o Foo=bar -l me host1 cmd)" = host1 ]
}

@test "destination: attached option arguments are not skipped twice" {
  [ "$(dest_of -p22 -oFoo=bar host1 cmd)" = host1 ]
}

@test "destination: clustered flags ending in an option that takes an argument" {
  [ "$(dest_of -tp 2222 host1 cmd)" = host1 ]
}

@test "destination: clustered flags with an attached argument" {
  [ "$(dest_of -tp2222 host1 cmd)" = host1 ]
}

@test "destination: after --" {
  [ "$(dest_of -t -- host1 cmd)" = host1 ]
}

@test "destination: ssh:// URI with user and port" {
  [ "$(dest_of ssh://me@host1:2222)" = host1 ]
}

@test "destination: ssh:// URI with an IPv6 literal" {
  [ "$(dest_of 'ssh://[2001:db8::1]:22')" = 2001:db8::1 ]
}

@test "destination: bare IPv6 address keeps its colons" {
  [ "$(dest_of 2001:db8::1)" = 2001:db8::1 ]
}

# --- flags that run ssh untouched ----------------------------------------------

@test "flags -v -G -V -Q -O -f run ssh untouched" {
  export FAKE_SSH_STDERR=$FIX/classic.txt
  for flags in -v -vvv -G -V '-Q kex' '-O check' -f -fN -Nf -tv; do
    # shellcheck disable=SC2086
    pq $flags host
    [[ "$stderr" == *"debug1: kex: algorithm"* ]] || {
      echo "filtered with $flags"
      false
    }
    [[ "$(head -n 1 "$FAKE_SSH_ARGS")" != "-o" ]] || {
      echo "LogLevel added with $flags"
      false
    }
  done
}

@test "a v inside an option argument does not count as -v" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt
  pq -o ServerAliveInterval=30 -i ~/.ssh/vkey host
  [ "$stderr" = "⚛︎ Post Quantum OK" ]
}

# --- own options -----------------------------------------------------------------

@test "--version prints the version" {
  pq --version
  [[ "$output" =~ ^ssh-pq\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "--help prints usage" {
  pq --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "--help with more arguments is passed to ssh" {
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt
  pq --help host
  [ "$(sed -n 3p "$FAKE_SSH_ARGS")" = --help ]
}

# --- locating the real ssh -------------------------------------------------------

@test "SSH_PQ_REAL pointing at ssh-pq itself is refused" {
  export SSH_PQ_REAL=$SCRIPT
  pq host
  [ "$status" -eq 255 ]
  [[ "$stderr" == *"is ssh-pq itself"* ]]
}

@test "installed as ssh in PATH, it finds the next ssh instead of itself" {
  unset SSH_PQ_REAL
  mkdir -p "$BATS_TEST_TMPDIR/wrap" "$BATS_TEST_TMPDIR/real"
  cp "$SCRIPT" "$BATS_TEST_TMPDIR/wrap/ssh"
  cp "$BATS_TEST_DIRNAME/fake-ssh" "$BATS_TEST_TMPDIR/real/ssh"
  chmod 755 "$BATS_TEST_TMPDIR/wrap/ssh" "$BATS_TEST_TMPDIR/real/ssh"
  export FAKE_SSH_STDERR=$FIX/pq-mlkem.txt
  PATH=$BATS_TEST_TMPDIR/wrap:$BATS_TEST_TMPDIR/real:$PATH \
    run --separate-stderr perl -e 'alarm 10; exec @ARGV' "${SH[@]}" "$BATS_TEST_TMPDIR/wrap/ssh" host
  [ "$status" -eq 0 ]
  [ "$stderr" = "⚛︎ Post Quantum OK" ]
}
