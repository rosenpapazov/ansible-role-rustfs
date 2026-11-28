# Changelog

All notable changes to this role are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the role uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.2] - 2026-11-28

No changes to the role itself.

### Changed

- README: correct the proxy header behaviour of RustFS 1.0.7 (`X-Forwarded-For` handling, when HTTP 400 is returned, trusted proxy options).

## [1.0.1] - 2026-11-28

No changes to the role itself.

### Added

- GitHub release with the changelog notes for every tag, also on demand for an existing tag.

### Changed

- CI skips commits that only change documentation (`README.md`, `CHANGELOG.md`) or repository tooling under `.github/`.

## [1.0.0] - 2026-11-28

First public release as `rosenpapazov.rustfs` on Ansible Galaxy.

### Added

- Installation of the RustFS server and the `rc` CLI from GitHub releases (`controller` or `remote` download).
- Single node, multi disk and multi node (erasure coded) topologies with stable node names in `/etc/hosts`.
- Data disk preparation (XFS on block devices or pre-mounted paths), service user, environment file and a hardened systemd unit.
- TLS: self-signed CA managed on the controller or provided certificates.
- Generated secrets stored with Ansible Vault on the controller.
- Provisioning of buckets, policies, groups, users and service accounts with `rc`.
- Parallel or rolling restarts.
- Argument specification for all variables.
- Molecule scenario (podman) for Ubuntu 22.04, 24.04, 26.04 and Rocky Linux 9 and 10, run in GitHub Actions.
- Release workflow that imports tagged versions into Ansible Galaxy.
- Authenticated GitHub API calls in CI (`GITHUB_TOKEN` passed to `rustfs_github_token`).

### Removed

- The load balancer integration (HAProxy, nginx, keepalived) of the internal predecessor of this role. Put any load balancer in
  front of the nodes instead, see the README.

[Unreleased]: https://github.com/rosenpapazov/ansible-role-rustfs/compare/v1.0.2...HEAD
[1.0.2]: https://github.com/rosenpapazov/ansible-role-rustfs/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/rosenpapazov/ansible-role-rustfs/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/rosenpapazov/ansible-role-rustfs/releases/tag/v1.0.0
