#!/bin/sh
# End-to-end check of ssh-pq against the compose servers. Runs in the client
# container as the demo user; exits non-zero if any check fails.
set -u

failed=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pass() { printf 'PASS  %s\n' "$1"; }
fail() {
  printf 'FAIL  %s\n' "$1"
  failed=1
}
check() { # description command...
  d=$1
  shift
  if "$@"; then pass "$d"; else fail "$d"; fi
}

# run_pq args... -> $rc, $tmp/out, $tmp/err
run_pq() {
  ssh-pq "$@" >"$tmp/out" 2>"$tmp/err"
  rc=$?
}
err_line() { sed -n "${1}p" "$tmp/err"; }
# shellcheck disable=SC2317,SC2329 # called through check()
err_has() { grep -qF -- "$1" "$tmp/err"; }
# shellcheck disable=SC2317,SC2329 # called through check()
err_lacks() { ! err_has "$1"; }
reports() { grep -c 'Post Quantum' "$tmp/err"; }

# Runs "ssh pq-server true" through an interactive shell of each kind, the way
# a user would type it there, and checks that ssh-pq reported.
SHELLS_UNDER_CHECK='sh bash zsh mksh tcsh fish'
ssh_via() { # shell
  case $1 in
  sh) sh -lc 'ssh pq-server true' ;;
  tcsh) tcsh -c 'ssh pq-server true' ;;
  fish) fish -c 'ssh pq-server true' ;;
  *) "$1" -ic 'ssh pq-server true' ;;
  esac >/dev/null 2>"$tmp/err"
}
check_all_shells() {
  for s in $SHELLS_UNDER_CHECK; do
    ssh_via "$s"
    check "$s: ssh goes through ssh-pq" grep -qF "⚛︎ Post Quantum OK" "$tmp/err"
  done
}

year=$(date +%Y)
printf 'ssh-pq %s, %s\n\n' "$(ssh-pq --version | cut -d' ' -f2)" "$(ssh -V 2>&1)"

# --- PQ server ----------------------------------------------------------------

run_pq pq-server 'echo hello'
check "pq-server: exit code 0" [ "$rc" -eq 0 ]
check "pq-server: remote stdout passes through" [ "$(cat "$tmp/out")" = hello ]
check "pq-server: reported as OK" [ "$(err_line 1)" = "⚛︎ Post Quantum OK" ]
check "pq-server: exactly one report" [ "$(reports)" -eq 1 ]

run_pq -o KexAlgorithms=sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com pq-server true
check "pq-server via sntrup761: reported as OK" [ "$(err_line 1)" = "⚛︎ Post Quantum OK" ]

# --- classic server -------------------------------------------------------------

export SSH_PQ_CRITICAL_YEAR=$((year + 1))
run_pq classic-server 'echo hello'
check "classic-server: exit code 0" [ "$rc" -eq 0 ]
check "classic-server: WARNING before the critical year" [ "$(err_line 1)" = "⚛︎ Post Quantum WARNING" ]
check "classic-server: names the destination" \
  [ "$(err_line 2)" = "Connection classic-server is not post quantum secure" ]
check "classic-server: OpenSSH's own non-PQ warning is replaced" err_lacks "store now, decrypt later"

export SSH_PQ_CRITICAL_YEAR="$year"
run_pq demo@classic-server true
unset SSH_PQ_CRITICAL_YEAR
check "classic-server: ALERT from the critical year on" [ "$(err_line 1)" = "⚛︎ Post Quantum ALERT" ]
check "classic-server: user@ is removed from the name" \
  [ "$(err_line 2)" = "Connection classic-server is not post quantum secure" ]

run_pq -o RekeyLimit=1K classic-server 'head -c 200000 /dev/zero'
check "classic-server: a rekey is not reported again" [ "$(reports)" -eq 1 ]

# --- pass-through ------------------------------------------------------------------

run_pq pq-server 'echo oops >&2; exit 7'
check "remote exit code is preserved" [ "$rc" -eq 7 ]
check "remote stderr passes through" err_has oops

run_pq -v pq-server true
check "-v runs ssh untouched" err_has "debug1: kex: algorithm"

# --- installed alias -----------------------------------------------------------------

check_all_shells

echo
if [ "$failed" = 0 ]; then
  echo "All checks passed."
else
  echo "Some checks FAILED."
fi
exit "$failed"
