# Security policy

## Supported versions

Only the latest release receives fixes. Update with `ssh-pq --update`.

## Reporting a vulnerability

Please do not open a public issue for a vulnerability. Report it privately
through GitHub's [private vulnerability reporting](https://github.com/zutibor/ssh-pq/security/advisories/new).

Include the ssh-pq version (`ssh-pq --version`), the OpenSSH version
(`ssh -V`), the operating system and shell, and the steps to reproduce.
You will get an answer within 7 days.

## Scope

ssh-pq reports which key exchange OpenSSH negotiated; it does not change what
ssh negotiates and never blocks a connection. Relevant reports include:

- a connection reported as post-quantum when it was not,
- the installer or updater accepting a file that does not match the release
  checksums, or following a non-HTTPS download,
- ssh's output, exit code or terminal input being altered beyond what the
  README documents.

## Release integrity

Every release ships `SHA256SUMS`, which the installer and `ssh-pq --update`
check before installing anything. `ssh-pq` and `install.sh` carry a signed
build provenance attestation, made by the release workflow from the tagged
commit:

```bash
gh attestation verify ssh-pq --repo zutibor/ssh-pq
```
