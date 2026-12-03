#!/bin/sh
# install.sh: install, update or remove ssh-pq for the current user.
#
#   curl -fsSL https://raw.githubusercontent.com/zutibor/ssh-pq/main/install.sh | bash
#   curl -fsSL https://github.com/zutibor/ssh-pq/releases/latest/download/install.sh | sh
#
# Options go after `bash -s --`, e.g. `... | bash -s -- --no-auto-update`.
# The ssh-pq script is always taken from the latest release (checksum verified).
# Run with --help for the full list.
#
# https://github.com/zutibor/ssh-pq - MIT License

set -eu

repo_url=https://github.com/zutibor/ssh-pq
bin_dir=${SSH_PQ_BIN_DIR:-$HOME/.local/bin}
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}/ssh-pq
state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/ssh-pq
auto_update=${SSH_PQ_AUTO_UPDATE:-ask}
modify_rc=1
shells=${SSH_PQ_SHELLS:-auto}
action=install

# Shells whose rc files the installer knows. Each gets the ssh alias.
known_shells='sh bash zsh fish ksh mksh tcsh csh'

marker_begin='# >>> ssh-pq >>>'
marker_end='# <<< ssh-pq <<<'

usage() {
  cat <<EOF
Install, update or remove ssh-pq for the current user.

Usage: install.sh [options]

Options:
  --auto-update       enable automatic updates without asking
  --no-auto-update    disable automatic updates without asking
  --shell LIST        shells to add the ssh alias to, comma separated:
                      $(printf '%s' "$known_shells" | tr ' ' ','),
                      "all", or "auto" (default: every one installed here)
  --no-modify-rc      do not add the ssh alias to any shell rc file
  --bin-dir DIR       install into DIR (default: ~/.local/bin)
  --uninstall         remove ssh-pq, its alias, config and state
  --help              print this help

Environment:
  SSH_PQ_VERSION        release to install, e.g. v1.0.0 (default: latest)
  SSH_PQ_DOWNLOAD_URL   download base URL, e.g. an internal mirror
  SSH_PQ_BIN_DIR        same as --bin-dir
  SSH_PQ_AUTO_UPDATE    yes or no: answer the auto-update question
  SSH_PQ_SHELLS         same as --shell

$repo_url
EOF
}

say() { printf '%s\n' "$*"; }
die() {
  printf 'install.sh: %s\n' "$*" >&2
  exit 1
}

while [ $# -gt 0 ]; do
  case $1 in
    --auto-update) auto_update=yes ;;
    --no-auto-update) auto_update=no ;;
    --no-modify-rc) modify_rc=0 ;;
    --shell)
      [ $# -ge 2 ] || die "--shell needs a list of shells"
      shells=$2
      shift
      ;;
    --shell=*) shells=${1#--shell=} ;;
    --bin-dir)
      [ $# -ge 2 ] || die "--bin-dir needs a directory"
      bin_dir=$2
      shift
      ;;
    --bin-dir=*) bin_dir=${1#--bin-dir=} ;;
    --uninstall) action=uninstall ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

# Validate the shell list early, so a typo fails before anything is installed.
case $shells in
  auto | all) ;;
  *)
    for s in $(printf '%s' "$shells" | tr ',' ' '); do
      case " $known_shells " in
        *" $s "*) ;;
        *) die "unsupported shell: $s (supported: $known_shells)" ;;
      esac
    done
    ;;
esac

case $auto_update in
  yes | no | ask) ;;
  *) die "SSH_PQ_AUTO_UPDATE must be yes or no" ;;
esac

if [ -n "${SSH_PQ_DOWNLOAD_URL:-}" ]; then
  base=$SSH_PQ_DOWNLOAD_URL
elif [ -n "${SSH_PQ_VERSION:-}" ]; then
  base=$repo_url/releases/download/$SSH_PQ_VERSION
else
  base=$repo_url/releases/latest/download
fi

target=$bin_dir/ssh-pq

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

fetch() { # url file
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto '=https,file' --proto-redir '=https' --retry 2 -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$2" "$1"
  else
    die "curl or wget is required"
  fi
}

sha256() { # file
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1"
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 -r "$1"
  else
    die "sha256sum, shasum or openssl is required to verify the download"
  fi | awk '{ print $1 }'
}

# The rc file(s) an interactive shell of the given kind reads, one per line.
rc_files_of() { # shell
  case $1 in
    # Login sh (dash, ash, busybox) reads ~/.profile; bash and ksh read it too
    # when they have no own login file.
    sh) say "$HOME/.profile" ;;
    bash)
      say "$HOME/.bashrc"
      # macOS terminals start login shells, which skip .bashrc. Only touch a
      # login file that exists: creating .bash_profile would hide ~/.profile.
      if [ "$(uname -s)" = Darwin ]; then
        if [ -f "$HOME/.bash_profile" ]; then
          say "$HOME/.bash_profile"
        elif [ -f "$HOME/.bash_login" ]; then
          say "$HOME/.bash_login"
        fi
      fi
      ;;
    zsh) say "${ZDOTDIR:-$HOME}/.zshrc" ;;
    fish) say "${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/ssh-pq.fish" ;;
    ksh) say "$HOME/.kshrc" ;;
    mksh) say "$HOME/.mkshrc" ;;
    # tcsh reads .tcshrc instead of .cshrc when it exists: never create one.
    tcsh) if [ -f "$HOME/.tcshrc" ]; then say "$HOME/.tcshrc"; else say "$HOME/.cshrc"; fi ;;
    csh) say "$HOME/.cshrc" ;;
  esac
}

# The shells to configure: the requested list, every known shell ("all"), or
# every known shell installed on this machine plus the login shell ("auto").
selected_shells() {
  case $shells in
    all) printf '%s\n' "$known_shells" | tr ' ' '\n' ;;
    auto)
      for s in $known_shells; do
        if command -v "$s" >/dev/null 2>&1 || [ "${SHELL##*/}" = "$s" ]; then
          say "$s"
        fi
      done
      ;;
    *) printf '%s\n' "$shells" | tr ',' '\n' ;;
  esac
}

# Rc files for the selected shells, each once.
rc_files() {
  selected_shells | while IFS= read -r s; do
    [ -z "$s" ] || rc_files_of "$s"
  done | awk '!seen[$0]++'
}

# Every file a previous install may have touched, whatever is installed now.
all_rc_files() {
  for s in $known_shells; do rc_files_of "$s"; done
  say "$HOME/.bash_profile"
  say "$HOME/.bash_login"
  say "$HOME/.tcshrc"
}

add_alias() { # rc-file
  if [ -f "$1" ] && grep -qF "$marker_begin" "$1"; then
    say "  alias already in $1"
    return 0
  fi
  mkdir -p "$(dirname "$1")"
  case $1 in
    *.fish | */.cshrc | */.tcshrc) line="alias ssh '$target'" ;;
    *) line="alias ssh='$target'" ;;
  esac
  # shellcheck disable=SC2094 # -s only checks the size, nothing is read
  {
    [ ! -s "$1" ] || printf '\n'
    printf '%s\n%s\n%s\n' "$marker_begin" "$line" "$marker_end"
  } >>"$1"
  say "  alias added to $1"
}

remove_alias() { # rc-file
  [ -f "$1" ] && grep -qF "$marker_begin" "$1" || return 0
  tmp_rc=$(mktemp)
  awk -v b="$marker_begin" -v e="$marker_end" '
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip
  ' "$1" >"$tmp_rc"
  # Write back in place, so the file keeps its permissions and symlinks stay.
  cat "$tmp_rc" >"$1"
  rm -f "$tmp_rc"
  say "  alias removed from $1"
}

# Reads a yes/no answer from the terminal, also when the script comes from a
# pipe (curl | sh). Without a terminal the answer is no.
ask() { # question
  tty=${SSH_PQ_TTY:-/dev/tty}
  (: <"$tty") 2>/dev/null || return 1
  printf '%s [y/N] ' "$1" >&2
  read -r answer <"$tty" || return 1
  case $answer in [Yy] | [Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac
}

set_config() { # key value
  mkdir -p "$config_dir"
  file=$config_dir/config
  tmp_cfg=$(mktemp)
  [ ! -f "$file" ] || grep -v "^$1=" "$file" >"$tmp_cfg" || true
  printf '%s=%s\n' "$1" "$2" >>"$tmp_cfg"
  mv -f "$tmp_cfg" "$file"
}

get_config() { # key
  [ -f "$config_dir/config" ] || return 0
  sed -n "s/^$1=//p" "$config_dir/config" | tail -n 1
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------

if [ "$action" = uninstall ]; then
  say "Removing ssh-pq"
  if [ -f "$target" ]; then
    rm -f "$target"
    say "  removed $target"
  fi
  fish_rc=${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/ssh-pq.fish
  [ ! -f "$fish_rc" ] || { rm -f "$fish_rc" && say "  removed $fish_rc"; }
  all_rc_files | awk '!seen[$0]++' | while IFS= read -r f; do remove_alias "$f"; done
  rm -rf "$config_dir" "$state_dir"
  say "Done. Open a new shell, or run 'unalias ssh' in this one."
  exit 0
fi

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------

command -v ssh >/dev/null 2>&1 || say "Note: no ssh client found in PATH; ssh-pq needs OpenSSH."

tmp=$(mktemp -d 2>/dev/null || mktemp -d -t ssh-pq)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 130' INT TERM

say "Downloading ssh-pq from $base"
fetch "$base/ssh-pq" "$tmp/ssh-pq" || die "download of $base/ssh-pq failed"
fetch "$base/SHA256SUMS" "$tmp/SHA256SUMS" || die "download of $base/SHA256SUMS failed"

want=$(awk '$2 == "ssh-pq" || $2 == "*ssh-pq" { print $1 }' "$tmp/SHA256SUMS")
got=$(sha256 "$tmp/ssh-pq")
if [ -z "$want" ] || [ "$want" != "$got" ]; then
  die "checksum mismatch for ssh-pq; nothing was installed"
fi
sh -n "$tmp/ssh-pq" || die "downloaded ssh-pq does not parse; nothing was installed"
version=$(sed -n 's/^version=//p' "$tmp/ssh-pq" | head -n 1)
say "  checksum verified (sha256 $got)"

mkdir -p "$bin_dir"
cp "$tmp/ssh-pq" "$target.new.$$"
chmod 755 "$target.new.$$"
mv -f "$target.new.$$" "$target"
say "  installed ssh-pq $version to $target"

if [ "$modify_rc" = 1 ]; then
  files=$(rc_files)
  if [ -n "$files" ]; then
    printf '%s\n' "$files" | while IFS= read -r f; do add_alias "$f"; done
  else
    say "  no supported shell found; add this alias yourself: alias ssh='$target'"
  fi
fi

if [ "$auto_update" = ask ]; then
  current=$(get_config auto_update)
  if [ -n "$current" ]; then
    auto_update=$current
  elif ask "Enable automatic updates? ssh-pq then checks for a new release at most once a day."; then
    auto_update=yes
  else
    auto_update=no
  fi
fi
set_config auto_update "$auto_update"
if [ "$auto_update" = yes ]; then
  say "  automatic updates: on (turn off: set auto_update=no in $config_dir/config)"
else
  say "  automatic updates: off (update by hand: ssh-pq --update)"
fi

say "Done. Open a new shell, or source your rc file, and connect with ssh as usual."
