# Contributing

Thanks for helping. Bug reports and pull requests are welcome.

## Ground rules

- `ssh-pq` and `install.sh` are POSIX `sh`: no bashisms, no GNU-only or
  BSD-only flags. They must keep working under dash, bash, busybox ash and the
  macOS `sh`.
- ssh-pq only reports. It must never block a connection or change what ssh
  negotiates, and it must keep ssh's stdout, exit code and prompts intact.
- Every behavior change comes with a test. For a bug, write the failing test
  first and confirm it fails before fixing it.
- Comments and docs are in English.
- In Markdown, give every shell command its own fenced block.

## Setup

You need `shellcheck` (CI uses 0.11.0), `shfmt` (CI uses 3.13.1), `bats` (1.5 or newer), and for the
integration tests an OpenSSH server binary (`sshd`). On macOS:

```bash
brew install shellcheck shfmt bats-core
```

On Debian or Ubuntu:

```bash
sudo apt-get install shellcheck shfmt bats dash busybox openssh-server zsh fish mksh ksh tcsh csh
```

## Checks

List the targets:

```bash
make
```

Run everything CI runs:

```bash
make check
```

Format the sources before committing:

```bash
make fmt
```

Run the end-to-end checks in Docker (one server, two clients):

```bash
make docker-check
```

The integration tests start two unprivileged `sshd` instances on
`127.0.0.1`, so they need no root and touch neither `~/.ssh` nor the system
sshd. They are skipped when no `sshd` is found.

## Repository setup

After the first push, a repository admin runs this once, so the CI checks
are required on `main`:

```bash
make github-setup
```

## Releasing

1. Move the `[Unreleased]` entries in `CHANGELOG.md` under a new version
   heading with the date, and update the compare links.
2. Set `version=` in `ssh-pq` to the same version.
3. Check that both agree:

   ```bash
   make release-check TAG=v1.2.3
   ```

4. Merge to `main`, then tag and push the tag:

   ```bash
   git tag -s v1.2.3 -m v1.2.3
   ```

   ```bash
   git push origin v1.2.3
   ```

The release workflow runs all of CI again (the same `ci.yml`), builds `dist/` (`ssh-pq`,
`install.sh`, `SHA256SUMS`), attests the build provenance, and publishes the
GitHub release with the changelog section as its notes. Installed copies with
automatic updates on pick it up within a day.
