# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html): the version is the
`version=` line in `ssh-pq`, and releases are tagged `vMAJOR.MINOR.PATCH`.

## [Unreleased]

## [1.0.0] - 2026-12-04

### Added

- One-command installer, `install.sh`, published with every release: verifies
  the SHA-256 checksum, installs to `~/.local/bin`, adds the `ssh` alias for
  zsh, bash and fish, and asks whether to enable automatic updates.
  `--uninstall` removes everything it added.
- `ssh-pq --update`: checksum-verified self-update to the latest release,
  never a downgrade.
- Optional automatic updates, checked at most once a day in the background.
- `ssh-pq --version` and `ssh-pq --help`.
- `SSH_PQ_DOWNLOAD_URL` and `SSH_PQ_VERSION` for internal mirrors and pinned
  versions.
- Understands `ssh://[user@]host[:port]` destinations and IPv6 addresses.
- Test suite (unit, installer, integration against a local sshd), CI on Linux
  and macOS under dash, bash and busybox, release workflow with checksums and
  build provenance attestations.
- Docker check environment (`docker/`): one server with a PQ-only and a
  classic-only sshd, a client with ssh-pq installed and a clean client for
  the installer, with prepared `pq-server` / `classic-server` connections.
  `make docker-check` runs the end-to-end checks; `make docker-up`,
  `make client` and `make client-clean` open shells on the clients.
- Makefile with grouped, colored help.
- The installer adds the `ssh` alias to every supported shell installed on
  the machine: sh (dash, ash, busybox), bash, zsh, fish, ksh, mksh, tcsh and
  csh. `--shell` / `SSH_PQ_SHELLS` limit it to a list.
- `make github-setup`: makes the CI checks required on `main` through a
  ruleset, and enables private vulnerability reporting and Dependabot alerts.

### Fixed

- A rekey during the session printed the report again.
- OpenSSH 10.1+'s own non-PQ warning was printed next to the report.
- `ssh -f` kept the wrapper waiting until the backgrounded ssh exited; `-f`
  now runs ssh untouched.
- Clustered flags ending in an option that takes an argument (`-tp 2222 host`)
  reported the wrong destination.
- A user name containing `@` (`user@corp@host`) reported the wrong destination.
- Installed as `ssh` earlier in `PATH`, ssh-pq called itself forever; it now
  skips itself, and refuses an `SSH_PQ_REAL` that points at itself.
- A non-numeric `SSH_PQ_CRITICAL_YEAR` broke the date comparison.

[Unreleased]: https://github.com/zutibor/ssh-pq/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/zutibor/ssh-pq/releases/tag/v1.0.0
