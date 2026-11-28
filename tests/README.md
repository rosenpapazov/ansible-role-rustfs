# Local podman test harness

Systemd-enabled containers (Ubuntu 24.04 "noble" and 26.04 "resolute", Rocky Linux 9 and 10) driven through the `containers.podman.podman`
Ansible connection. Everything runs rootless, no sudo.

## Quick start

```bash
tests/setup.sh                 # symlink, throwaway vault password, images noble, resolute, rocky9 and rocky10 (add --jammy for 22.04)
tests/run.sh snsd              # up -> converge -> verify -> idempotency -> check mode -> down
tests/run.sh --keep mnmd       # keep the containers afterwards
tests/run.sh --remote snsd     # rustfs_install_method=remote instead of controller
tests/down.sh all              # remove all containers, volumes, networks and controller secrets
```

Every stage prints one `PASS`/`FAIL` line, logs are in `tests/.cache/logs/<scenario>-<stage>.log`. On a failure the
containers are kept for debugging (`podman exec -it rustfs-test-<scenario>-1 bash`). The exit code is non-zero on failure.

Single steps: `tests/up.sh <scenario>`, then
`ANSIBLE_CONFIG=tests/ansible.cfg ansible-playbook -i tests/inventory/<scenario>.yml tests/converge.yml` (run from the repo
root or anywhere; the config resolves its paths relative to itself), then `tests/verify.yml`.

## Scenarios

| Scenario | Containers | What it covers |
|---|---|---|
| `snsd` | 1 Ubuntu noble | single node, 1 dir, plain HTTP, provisioning (bucket+quota, policy, user, service account) |
| `snsd-rhel` | 1 Rocky 9 | same on RHEL family |
| `snmd` | 1 Ubuntu | 4 data dirs (`/data/rustfs0..3`) |
| `mnmd` | 4 Ubuntu | `rustfs_tls_mode: self-signed`, cluster formation |
| `mnmd-limit` | 4 Ubuntu | as `mnmd`, plus `--limit node2` must leave `/etc/default/rustfs` and `/etc/hosts` byte-identical on all nodes |
| `snsd-resolute`, `mnmd-resolute` | 1 / 4 Ubuntu 26.04 | as `snsd` and `mnmd` on Ubuntu 26.04 "resolute" |
| `snsd-rhel10`, `mnmd-rhel10` | 1 / 4 Rocky 10 | as `snsd` and `mnmd` on the RHEL 10 family |
| `xfs-device` | 1 Ubuntu, privileged | optional: real XFS format of a loop device; prints `SKIPPED: needs rootful podman` when impossible |

Scenario network: `10.89.<n>.0/24` (unique per scenario, see `harness_net` in the inventory), node `k` is `10.89.<n>.<10+k>`.
Containers are named `rustfs-test-<scenario>-<k>`, inventory hosts are `node<k>`.
Data disks are labelled named volumes mounted on the configured `rustfs_disks[*].path` (the role's "no `device`" mode).

## What is checked (verify.yml)

On every node: `/health/ready` is 200, `rustfs.service` is running and enabled, `/etc/default/rustfs` is `0640 root:rustfs`,
`rc admin info cluster` reports the expected `servers` and `onlineDisks` (with the generated CA when TLS is on).
Once: the provisioned bucket, user and service account exist, and a put/get/delete round trip works as the user, as the
service account. On the controller every file in the secrets directory (`*.txt`, `*.key`) starts with `$ANSIBLE_VAULT;`.
`run.sh` additionally asserts `changed=0` (and no failures) in the PLAY RECAP of a second converge, and that a `--check` run
succeeds. `rc` is used with a private `RC_CONFIG_DIR=/root/.verify-rc` so verification is independent of the role's alias.

## Layout

- `Containerfile.ubuntu-noble` (also builds jammy with `BASE=`), `Containerfile.rocky9` (`BASE=` selects Rocky 10): images `rustfs-test/ubuntu-noble`, `ubuntu-resolute` (26.04), `rocky9`, `rocky10`
- `ansible.cfg`: roles path (`../.ansible/roles` dev symlink), vault password file, YAML output
- `inventory/<scenario>.yml` + `inventory/group_vars/{harness,rustfs}.yml` (shared connection data, pinned versions, provisioning set)
- `converge.yml`, `verify.yml`, `verify-roundtrip.yml`, `templates/rc-config.toml.j2`
- git-ignored: `.vault-pass`, `secrets/` (per scenario controller secrets), `files/` (cached RustFS/rc downloads), `.cache/`

## Known limitations

- **Rootless networking**: the host cannot reach container IPs, so all checks run inside the containers.
- **No loop devices**: attaching loop devices needs rootful podman. `xfs-device` detects this and reports `SKIPPED`
  (run.sh prints `SKIP`). Real XFS formatting of `rustfs_disks[*].device` therefore needs a VM or rootful run.
- `/etc/hosts` is a regular file in the containers (`--no-hosts`), otherwise `blockinfile` cannot replace it.
- Images are minimal on purpose (no `unzip`, `xfsprogs`, ...): the role has to install what it needs. Apt lists are removed, so
  the role must update the cache.
- `rustfs_install_method: controller` downloads about 400 MB once into `tests/files`; `remote` needs internet in the containers.

## Rootless container notes

- The containers get `CAP_SYS_ADMIN` (inside their user namespace): systemd needs it to build the mount namespace of the hardened unit while dropping to `User=rustfs`.
- `ProtectKernelTunables` and `ProtectControlGroups` cannot work in a rootless container (status 226/NAMESPACE), so the harness sets `rustfs_unit_protect_kernel: false`. Every other hardening directive of the unit is exercised. The two skipped ones need a VM to be tested.
