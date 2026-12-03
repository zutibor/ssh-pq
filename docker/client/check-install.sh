#!/bin/sh
# End-to-end check of install.sh on the client without ssh-pq: install from
# the local release, use it, update, uninstall. Runs as the demo user.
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
# shellcheck disable=SC2317,SC2329 # called through check()
has() { grep -qF -- "$1" "$2"; }
# shellcheck disable=SC2317,SC2329 # called through check()
lacks() { ! has "$1" "$2"; }
# shellcheck disable=SC2317,SC2329 # called through check()
not_installed() { [ ! -e "$HOME/.local/bin/ssh-pq" ] && ! command -v ssh-pq >/dev/null 2>&1; }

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

release=${SSH_PQ_DOWNLOAD_URL:?}
want=$(sed -n 's/^version=//p' "${release#file://}/ssh-pq")
printf 'release %s from %s, %s\n\n' "$want" "$release" "$(ssh -V 2>&1)"

# --- before ---------------------------------------------------------------------

check "ssh-pq is not installed" not_installed
ssh classic-server true 2>"$tmp/err"
check "plain ssh to classic-server works" [ $? -eq 0 ]
check "plain ssh prints no ssh-pq report" lacks "Post Quantum" "$tmp/err"

# --- install, the way the README says ---------------------------------------------

curl -fsSL "$release/install.sh" | bash -s -- --no-auto-update >"$tmp/out" 2>&1
check "curl | bash install succeeds" [ $? -eq 0 ]
check "installer verified the checksum" has "checksum verified" "$tmp/out"
check "ssh-pq is executable in ~/.local/bin" [ -x "$HOME/.local/bin/ssh-pq" ]
check "installed version is the release version" [ "$(ssh-pq --version)" = "ssh-pq $want" ]
check "alias added to ~/.bashrc" has "alias ssh='$HOME/.local/bin/ssh-pq'" "$HOME/.bashrc"
check "alias added to ~/.zshrc" has "alias ssh='$HOME/.local/bin/ssh-pq'" "$HOME/.zshrc"
check "alias added to ~/.profile (sh)" has "alias ssh='$HOME/.local/bin/ssh-pq'" "$HOME/.profile"
check "alias added to ~/.mkshrc" has "alias ssh='$HOME/.local/bin/ssh-pq'" "$HOME/.mkshrc"
check "alias added to ~/.cshrc (tcsh)" has "alias ssh '$HOME/.local/bin/ssh-pq'" "$HOME/.cshrc"
check "alias added for fish" has "alias ssh '$HOME/.local/bin/ssh-pq'" "$HOME/.config/fish/conf.d/ssh-pq.fish"
check "auto-update is off" has "auto_update=no" "$HOME/.config/ssh-pq/config"

# --- use it through the alias, in a new shell of every kind -------------------------

check_all_shells
bash -ic 'ssh classic-server true' >/dev/null 2>"$tmp/err"
check "ssh classic-server reports not post quantum" \
  has "Connection classic-server is not post quantum secure" "$tmp/err"

# --- reinstall and update ------------------------------------------------------------

curl -fsSL "$release/install.sh" | sh -s -- --auto-update >/dev/null 2>&1
check "reinstall with --auto-update turns it on" has "auto_update=yes" "$HOME/.config/ssh-pq/config"
check "reinstall does not add a second alias" [ "$(grep -c '^alias ssh=' "$HOME/.bashrc")" -eq 1 ]
ssh-pq --update 2>"$tmp/err"
check "ssh-pq --update: already up to date" has "is up to date" "$tmp/err"

# --- uninstall -------------------------------------------------------------------------

curl -fsSL "$release/install.sh" | sh -s -- --uninstall >/dev/null 2>&1
check "uninstall succeeds" [ $? -eq 0 ]
hash -r # forget the cached path of ssh-pq
check "ssh-pq is removed" not_installed
for f in .bashrc .zshrc .profile .mkshrc .cshrc; do
  check "alias is removed from ~/$f" lacks "ssh-pq" "$HOME/$f"
done
check "fish alias file is removed" [ ! -e "$HOME/.config/fish/conf.d/ssh-pq.fish" ]
for s in $SHELLS_UNDER_CHECK; do
  ssh_via "$s"
  check "$s: plain ssh again after uninstall" lacks "Post Quantum" "$tmp/err"
done
check "config is removed" [ ! -e "$HOME/.config/ssh-pq" ]

echo
if [ "$failed" = 0 ]; then
  echo "All checks passed."
else
  echo "Some checks FAILED."
fi
exit "$failed"
