# ssh-pq

[![CI](https://github.com/zutibor/ssh-pq/actions/workflows/ci.yml/badge.svg)](https://github.com/zutibor/ssh-pq/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/zutibor/ssh-pq)](https://github.com/zutibor/ssh-pq/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A drop-in `ssh` wrapper that tells you, on every connection, whether the key
exchange was post-quantum.

```text
$ ssh build-server
⚛︎ Post Quantum OK
build-server:~$
```

```text
$ ssh old-router
⚛︎ Post Quantum WARNING
Connection old-router is not post quantum secure
admin@old-router>
```

A connection counts as post-quantum when OpenSSH negotiates a hybrid PQ key
exchange: `mlkem768x25519-sha256` (OpenSSH 9.9+) or
`sntrup761x25519-sha512` (OpenSSH 9.0+). Anything else (`curve25519-sha256`,
`ecdh-sha2-*`, `diffie-hellman-*`) is reported as not post-quantum, because
traffic recorded today could be decrypted later ("harvest now, decrypt later").

Until the end of 2027 a non-PQ connection is a yellow **WARNING**. From
2028-01-01 it becomes a red **ALERT**. The connection is never blocked: ssh-pq
only reports.

## Requirements

- POSIX `sh` (dash, bash, busybox ash and the macOS `sh` are tested)
- OpenSSH client
- macOS, Linux or WSL
- For install and updates: `curl` or `wget`, and `sha256sum`, `shasum` or `openssl`

## Install

One command, straight from GitHub:

```bash
curl -fsSL https://raw.githubusercontent.com/zutibor/ssh-pq/main/install.sh | bash
```

`| sh` works the same; the installer is plain POSIX sh. Without curl:

```bash
wget -qO- https://raw.githubusercontent.com/zutibor/ssh-pq/main/install.sh | bash
```

The command above runs the installer from the `main` branch. To use the
installer published with the latest release instead (recommended for
automation, as it only changes with a release):

```bash
curl -fsSL https://github.com/zutibor/ssh-pq/releases/latest/download/install.sh | sh
```

Either way, the `ssh-pq` script itself always comes from the latest
**release**, never from an unreleased branch.

The installer:

1. downloads `ssh-pq` from the latest release and checks it against the
   release's `SHA256SUMS`; on a mismatch nothing is installed,
2. installs it to `~/.local/bin/ssh-pq`,
3. adds `alias ssh=~/.local/bin/ssh-pq` for **every supported shell
   installed on the machine** (see the table below), between
   `# >>> ssh-pq >>>` markers,
4. **asks whether to enable automatic updates** (see below). Without a
   terminal, for example in provisioning scripts, it does not ask and leaves
   them off.

Open a new shell, or `source` the rc file, and connect as usual.

Options go after `bash -s --` (or `sh -s --`). To install without the
question and without automatic updates:

```bash
curl -fsSL https://raw.githubusercontent.com/zutibor/ssh-pq/main/install.sh | bash -s -- --no-auto-update
```

| Option             | Meaning                                              |
|--------------------|------------------------------------------------------|
| `--auto-update`    | enable automatic updates without asking              |
| `--no-auto-update` | disable automatic updates without asking             |
| `--shell LIST`     | only these shells, comma separated, e.g. `zsh,fish`; `all` for every supported shell |
| `--no-modify-rc`   | do not touch shell rc files; add the alias yourself  |
| `--bin-dir DIR`    | install into `DIR` instead of `~/.local/bin`         |
| `--uninstall`      | remove ssh-pq, its alias, config and state           |

| Variable              | Meaning                                                    |
|-----------------------|------------------------------------------------------------|
| `SSH_PQ_VERSION`      | install a given release, e.g. `v1.0.0` (default: latest)   |
| `SSH_PQ_DOWNLOAD_URL` | download from a mirror instead of GitHub releases          |
| `SSH_PQ_AUTO_UPDATE`  | `yes` or `no`: answers the auto-update question            |
| `SSH_PQ_SHELLS`       | same as `--shell`                                          |

### Shells

| Shell                         | File the alias goes into                                      |
|-------------------------------|---------------------------------------------------------------|
| sh (dash, ash, busybox)       | `~/.profile` (login shells)                                   |
| bash                          | `~/.bashrc`; on macOS also an existing `~/.bash_profile` or `~/.bash_login` |
| zsh                           | `${ZDOTDIR:-~}/.zshrc`                                        |
| fish                          | `~/.config/fish/conf.d/ssh-pq.fish`                           |
| ksh                           | `~/.kshrc`                                                    |
| mksh                          | `~/.mkshrc`                                                   |
| tcsh, csh                     | `~/.tcshrc` if it exists, otherwise `~/.cshrc`                |

The installer never creates a file that would change which file a shell
reads (no new `~/.bash_profile`, no new `~/.tcshrc`). `--uninstall` removes
the alias from all of them. For another shell, add the alias by hand, e.g. in
nushell: `alias ssh = ^~/.local/bin/ssh-pq`.

### Verify before running

To read the installer and check it before running it:

```bash
curl -fsSLO https://github.com/zutibor/ssh-pq/releases/latest/download/install.sh
```

```bash
curl -fsSLO https://github.com/zutibor/ssh-pq/releases/latest/download/SHA256SUMS
```

```bash
sha256sum --check --ignore-missing SHA256SUMS
```

```bash
sh install.sh
```

On macOS use `shasum -a 256 --check --ignore-missing SHA256SUMS` for the check.

`ssh-pq` and `install.sh` also carry a signed build provenance attestation, which
the GitHub CLI verifies:

```bash
gh attestation verify install.sh --repo zutibor/ssh-pq
```

### Manual install

Download `ssh-pq` from the [latest release](https://github.com/zutibor/ssh-pq/releases/latest),
put it anywhere, make it executable and alias `ssh` to it. For a system-wide
install from a checkout (packagers, golden images):

```bash
sudo make install PREFIX=/usr/local
```

## Updates

Update by hand at any time:

```bash
ssh-pq --update
```

It downloads the latest release, verifies the checksum, and replaces the
script only if the release is newer. It never downgrades.

### Automatic updates

With automatic updates on, ssh-pq checks for a new release **at most once a
day**, when you run `ssh`. The check runs detached in the background, so it
never delays or interrupts the connection; the result of the last check is in
`~/.local/state/ssh-pq/update.log`.

The setting lives in `~/.config/ssh-pq/config`:

```text
auto_update=yes
```

Change it to `auto_update=no` to turn automatic updates off, or run the
installer again with `--auto-update` / `--no-auto-update`. A reinstall keeps
the earlier answer and does not ask again.

An installation that the user cannot write to (for example in
`/usr/local/bin`), or a symlink managed by a package manager, is never
replaced; update it the way it was installed.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/zutibor/ssh-pq/main/install.sh | bash -s -- --uninstall
```

This removes the script, the alias block from the rc files, and
`~/.config/ssh-pq` and `~/.local/state/ssh-pq`. Run `unalias ssh` or open a
new shell afterwards.

## Configuration

| Variable               | Default                       | Meaning                                                       |
|------------------------|-------------------------------|---------------------------------------------------------------|
| `SSH_PQ_REAL`          | first `ssh` in `PATH` that is not ssh-pq | The real ssh binary to run, e.g. `/usr/bin/ssh`    |
| `SSH_PQ_CRITICAL_YEAR` | `2028`                        | From this year on a non-PQ connection is an ALERT (red)       |
| `SSH_PQ_DOWNLOAD_URL`  | GitHub latest release         | Where `--update` downloads from, e.g. an internal mirror      |
| `NO_COLOR`             | unset                         | Any value disables colors ([no-color.org](https://no-color.org)) |

Colors are also off when stderr is not a terminal.

ssh-pq's own commands are `ssh-pq --version`, `ssh-pq --help` and
`ssh-pq --update`. Every other argument goes to ssh unchanged.

### Internal mirror

Where machines cannot reach GitHub, publish the release files (`ssh-pq`,
`install.sh`, `SHA256SUMS`) on an internal HTTPS server and point both the
installer and the updater at it:

```bash
export SSH_PQ_DOWNLOAD_URL=https://mirror.example.com/ssh-pq/latest
```

```bash
curl -fsSL "$SSH_PQ_DOWNLOAD_URL/install.sh" | sh
```

The checksum check applies to mirrors too. Downloads only follow HTTPS.

## How it works

ssh-pq runs the real `ssh` with `-o LogLevel=DEBUG1` and passes its stderr
through a filter. The filter looks for the first `debug1: kex: algorithm: ...`
line, prints the PQ status, and drops the rest of the debug output. Your
normal stderr (prompts, errors, remote stderr) still comes through. stdout goes
straight to the terminal, and ssh's exit code is preserved.

- A rekey later in the session is not reported again.
- OpenSSH 10.1+ prints its own three-line non-PQ warning; ssh-pq replaces it
  with its report.
- The destination shown in the message is the first non-option argument, with
  any `user@` prefix removed (split at the last `@`, as ssh does). `ssh://` URIs
  and IPv6 addresses are understood.
- If ssh-pq is installed as `ssh` itself, earlier in `PATH`, it skips itself
  when looking for the real ssh.

## Limitations

- **Only the interactive `ssh` command is covered.** The alias does not apply
  to `scp`, `sftp`, `rsync`, `git` or scripts, which call the ssh binary
  directly.
- **Some flags skip the check.** With `-v`, `-G`, `-V`, `-Q`, `-O` or `-f`, the
  real ssh runs untouched: its own output is not filtered, and with `-f` the
  wrapper would otherwise wait for the backgrounded ssh. `ForkAfterAuthentication`
  set in `ssh_config` has the same effect as `-f` and is not detected.
- **`-q` hides the report**, because it silences ssh's logging.
- **Remote stderr lines that start with `debug` are hidden**, because they
  look the same as ssh's own debug output.
- **Only the key exchange is checked.** Host key and user authentication
  algorithms are not part of the message.
- **With `ProxyJump`, only the final hop is reported.** OpenSSH does not pass
  the debug level to the jump connection.

To list the key exchange algorithms your ssh client supports:

```bash
ssh -Q kex
```

To see what one connection negotiated, without the wrapper's filtering:

```bash
ssh -v host 2>&1 | grep 'kex: algorithm'
```

## Docker check environment

`docker/` holds a Compose setup to check ssh-pq end to end against real
OpenSSH servers, with no setup on your machine beyond Docker:

| Container      | What it is                                                                 |
|----------------|----------------------------------------------------------------------------|
| `server`       | two `sshd` instances: port 22 offers only post-quantum key exchanges, port 2222 only classic ones |
| `client`       | ssh-pq already installed, through `install.sh`, with the `ssh` alias in sh, bash, zsh, mksh, tcsh and fish |
| `client-clean` | ssh-pq not installed, to try the installer                                  |

Both clients have the connections prepared in `~/.ssh/config`:
`ssh pq-server` goes to port 22 and `ssh classic-server` to port 2222. The
key pair is generated on first start. The installer in both clients reads
from a local release directory built from your checkout
(`SSH_PQ_DOWNLOAD_URL=file:///opt/ssh-pq/release`), so the checks cover your
working copy, not the published release.

Run the automated checks on both clients:

```bash
make docker-check
```

Or start the environment and work in it by hand:

```bash
make docker-up
```

Open a shell on the client with ssh-pq:

```bash
make client
```

Open a shell on the client without ssh-pq:

```bash
make client-clean
```

Both take `SH=` to pick the shell, e.g. fish:

```bash
make client SH=fish
```

There, connect with `ssh pq-server` or `ssh classic-server`. On
`client-clean`, install ssh-pq the way the Install section describes, using
the local release:

```bash
curl -fsSL "$SSH_PQ_DOWNLOAD_URL/install.sh" | sh
```

Show both reports from the client without opening a shell:

```bash
make docker-demo
```

Stop everything and remove the key volume:

```bash
make docker-down
```

## GitHub checks

`.github/` holds everything GitHub runs on its own once the repository is
pushed:

| File                              | What it does                                                    |
|-----------------------------------|-----------------------------------------------------------------|
| `workflows/ci.yml`                | on every push to `main` and every pull request: lint, tests on Ubuntu 24.04, Ubuntu 22.04 and macOS (all shells, integration against sshd), and the Docker check |
| `workflows/release.yml`           | on a `v*` tag: checks, `dist/`, provenance attestation, GitHub release |
| `dependabot.yml`                  | weekly updates of the pinned GitHub Actions                     |
| `ISSUE_TEMPLATE/`, `pull_request_template.md` | bug report form and PR checklist                    |

GitHub runs those checks but does not require them. To make them required
on `main` (a ruleset: green CI, no force push, no deletion), and to turn on
private vulnerability reporting and Dependabot alerts, run once after the
first push, as a repository admin:

```bash
make github-setup
```

It is idempotent; run it again after renaming or adding CI jobs. With the
ruleset active, changes reach `main` through pull requests whose checks
passed.

## Development

```bash
make
```

prints every target, grouped by area. `make check` runs what CI runs without
Docker: shellcheck and shfmt, the unit tests (against a fake ssh), the
installer and update tests, the unit tests under dash, bash and busybox, and
integration tests against two local unprivileged `sshd` servers (one PQ, one
classic). CI also runs `make docker-check`. See
[CONTRIBUTING.md](CONTRIBUTING.md) and, for reporting vulnerabilities,
[SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
