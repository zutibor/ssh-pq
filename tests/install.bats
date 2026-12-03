#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each @test runs in its own subshell by design
# Tests for install.sh and `ssh-pq --update`, against a local release
# directory served over file:// instead of GitHub.

bats_require_minimum_version 1.5.0

setup() {
  ROOT=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
  export HOME=$BATS_TEST_TMPDIR/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_STATE_HOME=$HOME/.local/state
  mkdir -p "$HOME"
  export SHELL=/bin/zsh
  unset ZDOTDIR SSH_PQ_VERSION SSH_PQ_BIN_DIR SSH_PQ_AUTO_UPDATE SSH_PQ_REAL
  export SSH_PQ_TTY=/nonexistent/tty # no terminal unless a test provides one
  REL=$BATS_TEST_TMPDIR/release
  make_release "$REL"
  export SSH_PQ_DOWNLOAD_URL=file://$REL
  BIN=$HOME/.local/bin/ssh-pq
  CURRENT=$(sed -n 's/^version=//p' "$ROOT/ssh-pq")
}

make_release() { # dir [version]
  mkdir -p "$1"
  if [ -n "${2:-}" ]; then
    sed "s/^version=.*/version=$2/" "$ROOT/ssh-pq" >"$1/ssh-pq"
  else
    cp "$ROOT/ssh-pq" "$1/ssh-pq"
  fi
  cp "$ROOT/install.sh" "$1/install.sh"
  if command -v sha256sum >/dev/null; then
    (cd "$1" && sha256sum ssh-pq install.sh >SHA256SUMS)
  else
    (cd "$1" && shasum -a 256 ssh-pq install.sh >SHA256SUMS)
  fi
}

install_sh() { run --separate-stderr sh "$ROOT/install.sh" "$@"; }

# --- install -----------------------------------------------------------------

@test "installs the script, executable, from the release" {
  install_sh --no-auto-update
  [ "$status" -eq 0 ]
  [ -x "$BIN" ]
  cmp "$BIN" "$REL/ssh-pq"
  [[ "$output" == *"checksum verified"* ]]
}

@test "the install can be piped into sh, as from curl" {
  run --separate-stderr sh -s -- --no-auto-update <"$ROOT/install.sh"
  [ "$status" -eq 0 ]
  [ -x "$BIN" ]
}

@test "the install can be piped into bash, as from raw.githubusercontent.com" {
  run --separate-stderr bash -s -- --no-auto-update <"$ROOT/install.sh"
  [ "$status" -eq 0 ]
  [ -x "$BIN" ]
}

@test "adds the alias to .zshrc once, also when run twice" {
  echo 'export FOO=1' >"$HOME/.zshrc"
  install_sh --no-auto-update
  install_sh --no-auto-update
  [ "$(grep -c "^alias ssh='$BIN'$" "$HOME/.zshrc")" -eq 1 ]
  grep -q '^export FOO=1$' "$HOME/.zshrc"
}

@test "bash gets the alias in .bashrc" {
  export SHELL=/bin/bash
  install_sh --no-auto-update
  grep -q "^alias ssh='$BIN'$" "$HOME/.bashrc"
}

@test "fish gets its own conf.d file" {
  export SHELL=/usr/bin/fish
  install_sh --no-auto-update
  grep -q "^alias ssh '$BIN'$" "$XDG_CONFIG_HOME/fish/conf.d/ssh-pq.fish"
}

# --- shells --------------------------------------------------------------------

@test "--shell all writes the alias in each shell's syntax" {
  install_sh --no-auto-update --shell all
  [ "$status" -eq 0 ]
  for f in .profile .bashrc .zshrc .kshrc .mkshrc; do
    grep -qx "alias ssh='$BIN'" "$HOME/$f" || {
      echo "missing in $f"
      false
    }
  done
  grep -qx "alias ssh '$BIN'" "$HOME/.cshrc"
  grep -qx "alias ssh '$BIN'" "$XDG_CONFIG_HOME/fish/conf.d/ssh-pq.fish"
}

@test "--shell all writes each rc file only once" {
  install_sh --no-auto-update --shell all
  [ "$(grep -c '^alias ssh' "$HOME/.cshrc")" -eq 1 ] # tcsh and csh share it
}

@test "--shell limits the alias to the listed shells" {
  install_sh --no-auto-update --shell zsh,fish
  [ "$status" -eq 0 ]
  [ -f "$HOME/.zshrc" ]
  [ -f "$XDG_CONFIG_HOME/fish/conf.d/ssh-pq.fish" ]
  [ ! -e "$HOME/.bashrc" ]
  [ ! -e "$HOME/.profile" ]
}

@test "SSH_PQ_SHELLS works like --shell" {
  SSH_PQ_SHELLS=bash install_sh --no-auto-update
  [ -f "$HOME/.bashrc" ]
  [ ! -e "$HOME/.zshrc" ]
}

@test "an unsupported shell is rejected before anything is installed" {
  install_sh --no-auto-update --shell zsh,powershell
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unsupported shell: powershell"* ]]
  [ ! -e "$BIN" ]
}

@test "auto configures every supported shell installed here, sh always" {
  install_sh --no-auto-update
  grep -q 'ssh-pq' "$HOME/.profile"
  for s in bash zsh ksh mksh; do
    if command -v "$s" >/dev/null; then
      case $s in bash) f=.bashrc ;; zsh) f=.zshrc ;; ksh) f=.kshrc ;; mksh) f=.mkshrc ;; esac
      grep -q 'ssh-pq' "$HOME/$f" || {
        echo "$s installed but $f not written"
        false
      }
    fi
  done
  if command -v fish >/dev/null; then
    [ -f "$XDG_CONFIG_HOME/fish/conf.d/ssh-pq.fish" ]
  fi
}

@test "tcsh uses an existing .tcshrc and never creates one" {
  install_sh --no-auto-update --shell tcsh
  [ -f "$HOME/.cshrc" ]
  [ ! -e "$HOME/.tcshrc" ]
  rm "$HOME/.cshrc"
  touch "$HOME/.tcshrc"
  install_sh --no-auto-update --shell tcsh
  grep -qx "alias ssh '$BIN'" "$HOME/.tcshrc"
  [ ! -e "$HOME/.cshrc" ]
}

@test "bash login files: only an existing one is touched, only on macOS" {
  install_sh --no-auto-update --shell bash
  [ ! -e "$HOME/.bash_profile" ]
  echo '# mine' >"$HOME/.bash_profile"
  install_sh --no-auto-update --shell bash
  if [ "$(uname -s)" = Darwin ]; then
    grep -q 'ssh-pq' "$HOME/.bash_profile"
  else
    run ! grep -q 'ssh-pq' "$HOME/.bash_profile"
  fi
}

@test "each installed shell really gets ssh as an alias of ssh-pq" {
  install_sh --no-auto-update --shell all
  unset ENV ZDOTDIR
  checked=''
  for s in sh dash bash zsh ksh mksh tcsh csh fish; do
    command -v "$s" >/dev/null || continue
    case $s in
    sh | dash) out=$("$s" -lc 'alias ssh' 2>/dev/null) ;;
    tcsh | csh) out=$("$s" -c 'alias ssh' 2>/dev/null) ;;
    fish) out=$(fish -c 'functions ssh' 2>/dev/null) ;;
    *) out=$("$s" -ic 'alias ssh' 2>/dev/null) ;;
    esac
    [[ "$out" == *"$BIN"* ]] || {
      echo "$s: ssh is not aliased (got: $out)"
      false
    }
    checked="$checked $s"
  done
  echo "checked:$checked" >&3
}

@test "--uninstall removes the alias from every shell" {
  install_sh --no-auto-update --shell all
  touch "$HOME/.tcshrc"
  install_sh --uninstall
  for f in .profile .bashrc .zshrc .kshrc .mkshrc .cshrc .tcshrc; do
    run ! grep -q 'ssh-pq' "$HOME/$f"
  done
  [ ! -e "$XDG_CONFIG_HOME/fish/conf.d/ssh-pq.fish" ]
}

@test "--no-modify-rc leaves rc files alone" {
  install_sh --no-auto-update --no-modify-rc
  [ ! -e "$HOME/.zshrc" ]
}

@test "--bin-dir installs elsewhere and the alias points there" {
  install_sh --no-auto-update --bin-dir "$HOME/bin"
  [ -x "$HOME/bin/ssh-pq" ]
  grep -q "^alias ssh='$HOME/bin/ssh-pq'$" "$HOME/.zshrc"
}

@test "a checksum mismatch installs nothing" {
  echo tampered >>"$REL/ssh-pq"
  install_sh --no-auto-update
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"checksum mismatch"* ]]
  [ ! -e "$BIN" ]
  [ ! -e "$HOME/.zshrc" ]
}

@test "a missing release fails cleanly" {
  export SSH_PQ_DOWNLOAD_URL=file://$BATS_TEST_TMPDIR/nothing-here
  install_sh --no-auto-update
  [ "$status" -ne 0 ]
  [ ! -e "$BIN" ]
}

@test "an unknown option is rejected" {
  install_sh --bogus
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unknown option"* ]]
}

# --- the auto-update question ------------------------------------------------

@test "asks about auto-update and stores yes" {
  echo y >"$BATS_TEST_TMPDIR/tty"
  export SSH_PQ_TTY=$BATS_TEST_TMPDIR/tty
  install_sh
  [[ "$stderr" == *"Enable automatic updates?"* ]]
  grep -qx 'auto_update=yes' "$XDG_CONFIG_HOME/ssh-pq/config"
}

@test "any answer other than yes means no" {
  echo "" >"$BATS_TEST_TMPDIR/tty"
  export SSH_PQ_TTY=$BATS_TEST_TMPDIR/tty
  install_sh
  grep -qx 'auto_update=no' "$XDG_CONFIG_HOME/ssh-pq/config"
}

@test "without a terminal it does not ask and defaults to no" {
  install_sh
  [[ "$stderr" != *"Enable automatic updates?"* ]]
  grep -qx 'auto_update=no' "$XDG_CONFIG_HOME/ssh-pq/config"
}

@test "a reinstall keeps the earlier answer without asking again" {
  install_sh --auto-update
  echo n >"$BATS_TEST_TMPDIR/tty"
  export SSH_PQ_TTY=$BATS_TEST_TMPDIR/tty
  install_sh
  [[ "$stderr" != *"Enable automatic updates?"* ]]
  grep -qx 'auto_update=yes' "$XDG_CONFIG_HOME/ssh-pq/config"
}

@test "SSH_PQ_AUTO_UPDATE answers the question" {
  SSH_PQ_AUTO_UPDATE=yes install_sh
  grep -qx 'auto_update=yes' "$XDG_CONFIG_HOME/ssh-pq/config"
}

# --- uninstall ---------------------------------------------------------------

@test "--uninstall removes script, alias, config and state" {
  echo 'export FOO=1' >"$HOME/.zshrc"
  install_sh --auto-update
  mkdir -p "$XDG_STATE_HOME/ssh-pq"
  install_sh --uninstall
  [ "$status" -eq 0 ]
  [ ! -e "$BIN" ]
  run ! grep -q 'ssh-pq' "$HOME/.zshrc"
  grep -q '^export FOO=1$' "$HOME/.zshrc"
  [ ! -e "$XDG_CONFIG_HOME/ssh-pq" ]
  [ ! -e "$XDG_STATE_HOME/ssh-pq" ]
}

# --- ssh-pq --update -----------------------------------------------------------

@test "--update installs a newer release" {
  install_sh --no-auto-update
  make_release "$REL" 99.0.0
  run --separate-stderr "$BIN" --update
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"updated $CURRENT -> 99.0.0"* ]]
  [ "$("$BIN" --version)" = "ssh-pq 99.0.0" ]
}

@test "--update keeps the current version when it is up to date" {
  install_sh --no-auto-update
  run --separate-stderr "$BIN" --update
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"is up to date"* ]]
}

@test "--update never downgrades" {
  install_sh --no-auto-update
  make_release "$REL" 0.0.1
  run --separate-stderr "$BIN" --update
  [[ "$stderr" == *"is up to date"* ]]
  [ "$("$BIN" --version)" = "ssh-pq $CURRENT" ]
}

@test "--update refuses a release with a wrong checksum" {
  install_sh --no-auto-update
  make_release "$REL" 99.0.0
  echo tampered >>"$REL/ssh-pq"
  run --separate-stderr "$BIN" --update
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"checksum mismatch"* ]]
  [ "$("$BIN" --version)" = "ssh-pq $CURRENT" ]
}

@test "--update refuses to replace a symlink" {
  install_sh --no-auto-update
  mv "$BIN" "$BIN.real"
  ln -s "$BIN.real" "$BIN"
  make_release "$REL" 99.0.0
  run --separate-stderr "$BIN" --update
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"symlink"* ]]
}

# --- automatic update ------------------------------------------------------------

auto_update_run() { # runs one ssh through the wrapper, waits for the background update
  export SSH_PQ_REAL=$BATS_TEST_DIRNAME/fake-ssh FAKE_SSH_ARGS=$BATS_TEST_TMPDIR/args
  export FAKE_SSH_STDERR=$BATS_TEST_DIRNAME/fixtures/pq-mlkem.txt
  run --separate-stderr "$BIN" host
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ "$("$BIN" --version)" = "ssh-pq 99.0.0" ] && return 0
    sleep 0.3
  done
}

@test "with auto_update=yes a connection triggers a background update" {
  install_sh --auto-update
  make_release "$REL" 99.0.0
  auto_update_run
  [ "$stderr" = "⚛︎ Post Quantum OK" ]
  [ "$("$BIN" --version)" = "ssh-pq 99.0.0" ]
  [ -f "$XDG_STATE_HOME/ssh-pq/last-update-check" ]
}

@test "with auto_update=no nothing is checked" {
  install_sh --no-auto-update
  make_release "$REL" 99.0.0
  auto_update_run
  [ "$("$BIN" --version)" = "ssh-pq $CURRENT" ]
  [ ! -e "$XDG_STATE_HOME/ssh-pq/last-update-check" ]
}

@test "auto-update checks at most once a day" {
  install_sh --auto-update
  mkdir -p "$XDG_STATE_HOME/ssh-pq"
  touch "$XDG_STATE_HOME/ssh-pq/last-update-check"
  make_release "$REL" 99.0.0
  auto_update_run
  [ "$("$BIN" --version)" = "ssh-pq $CURRENT" ]
}
