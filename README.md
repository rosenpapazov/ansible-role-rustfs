# Ansible role: RustFS

[![CI](https://github.com/rosenpapazov/ansible-role-rustfs/actions/workflows/ci.yml/badge.svg)](https://github.com/rosenpapazov/ansible-role-rustfs/actions/workflows/ci.yml)
[![Ansible Galaxy](https://img.shields.io/badge/galaxy-rosenpapazov.rustfs-blue.svg)](https://galaxy.ansible.com/ui/standalone/roles/rosenpapazov/rustfs/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

Installs, configures and provisions [RustFS](https://github.com/rustfs/rustfs), an S3 compatible object store.

The role installs the RustFS and `rc` (RustFS CLI) binaries, prepares the data disks, creates the service user, renders the
environment file and a hardened systemd unit, optionally sets up TLS, provisions buckets, policies, groups, users and service
accounts with `rc`.

## Installation

```shell
ansible-galaxy role install rosenpapazov.rustfs
ansible-galaxy collection install ansible.posix community.crypto community.general
```

Or in a `requirements.yml`:

```yaml
roles:
  - name: "rosenpapazov.rustfs"
    version: "v1.0.0"
```

## Requirements

- Ansible 2.18.12 or later
- Managed hosts: Ubuntu 22.04/24.04/26.04 or a RHEL 9 or 10 family distribution with `systemd`, x86_64 or aarch64
- `ansible_facts` must be available (the role gathers the missing subsets)
- Internet access from the control node (`rustfs_install_method: controller`, default) or from the managed hosts (`remote`)
  to GitHub. Mirrors can be configured with `rustfs_github_*` and `rustfs_rc_github_*`.
- `unzip` and `tar` on the control node when `rustfs_install_method: controller`
- Collections from [requirements.yml](requirements.yml):

  ```shell
  ansible-galaxy collection install -r requirements.yml
  ```

- A default vault id in `ansible.cfg` (`vault_password_file`): every secret the role generates on the controller is stored
  encrypted with it

## Topologies

| Hosts in `rustfs_cluster_group` | Disks per host | Mode |
|---|---|---|
| 1 | 1 | SNSD, no redundancy |
| 1 | 2 or more | SNMD, protected against disk loss only |
| 4 or more per pool | 1 or more | MNMD, protected against disk and node loss |

Cluster membership comes from `rustfs_cluster_group` (default `rustfs`), never from the play hosts, so `--limit` runs
do not change `RUSTFS_VOLUMES` or `/etc/hosts`. Nodes are named `<rustfs_hostname_prefix><N>` (`rustfs1`, `rustfs2`, ...) in
inventory order, and the role maintains these names in `/etc/hosts` of every node (`rustfs_manage_hosts_file`).
Every node needs `rustfs_node_address` (or an IP address as `ansible_host`).

To grow a cluster add a new pool to `rustfs_pools` and never reorder existing ones. Disks must be identical on all nodes and
follow the pattern `<prefix><N>` with N counting from 0 (`/data/rustfs0`, `/data/rustfs1`, ...).

## Role variables

Every variable is documented in [defaults/main.yml](defaults/main.yml) and validated by `meta/argument_specs.yml`. The most common ones:

| Variable | Purpose |
|---|---|
| `rustfs_version`, `rustfs_rc_version` | Release to install (`1.0.7`, `v0.1.38` or `latest`) |
| `rustfs_install_method` | `controller` (download once, copy to hosts) or `remote` |
| `rustfs_disks` | Data disks; with `device` the role formats XFS and mounts it, never reformatting unless `force: true` |
| `rustfs_tls_mode` | `none`, `self-signed` (CA on the controller) or `provided` |
| `rustfs_unit_protect_kernel` | `ProtectKernelTunables`/`ProtectControlGroups` in the unit; set `false` for rootless containers and some LXC setups |
| `rustfs_restart_strategy` | `parallel` (default, no mixed versions) or `rolling` (one node at a time) |
| `rustfs_access_key`, `rustfs_secret_key`, `rustfs_rpc_secret` | Root credentials, `auto` generates and stores them |
| `rustfs_env_extra` | Any other `RUSTFS_*` environment variable |
| `rustfs_buckets`, `rustfs_policies`, `rustfs_groups`, `rustfs_users`, `rustfs_service_accounts` | Provisioning with `rc` |

### Secrets

Generated secrets are written to the managed host (`rustfs_host_secrets_dir`, plain, mode `0600`) and to the controller
(`rustfs_controller_secrets_dir`, vaulted with the default vault id). The role never rewrites an existing controller file.
The root access key consists of uppercase letters and digits only, since a `/` in a key breaks request signing.

### TLS

- `self-signed`: a CA is created once on the controller in `rustfs_controller_tls_dir`, private keys are vaulted and never written
  as plaintext. Every node gets a certificate with its node name, address, `localhost` and `rustfs_tls_extra_sans` as SANs.
  Certificates are reissued when missing, when the SANs change, when they expire within 30 days or when the CA changes.
- `provided`: certificate, key and (for private CAs) CA are copied from the controller.
- The CA is installed as `ca.crt` next to the certificate in `rustfs_tls_dir`. RustFS only trusts private CAs for the traffic
  between the nodes from there, a system trust store is not enough.

### Provisioning

Buckets, policies, groups, users and service accounts are created with `rc` on the first cluster node.

```yaml
rustfs_buckets:
  - name: "app-data"
    quota: "100G"
    versioning: true
rustfs_policies:
  - name: "app-data-rw"
    document:
      Version: "2012-10-17"
      Statement:
        - Effect: "Allow"
          Action: ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
          Resource: ["arn:aws:s3:::app-data", "arn:aws:s3:::app-data/*"]
rustfs_users:
  - access_key: "APPUSER"
    secret_key: "auto"
    policies: ["app-data-rw"]
rustfs_service_accounts:
  - access_key: "APPSVC01"
    secret_key: "auto"
    parent: "APPUSER"
```

Behaviour worth knowing:

- Users and service accounts are **create-only**. `rc` cannot read secrets back, and `user add` would silently reset the password
  of an existing user, so existing users and service accounts are never modified. A service account policy is embedded as a
  snapshot when the account is created.
- Policies are compared with the server and rewritten when the document differs. A user's policy list is replaced as a whole
  when it differs, so policies not listed in `rustfs_users` are detached. Group memberships are only added.
- Policy `Statement` must be a list. Policy and group names must not contain a comma.
- Quota, versioning, anonymous access and tags are reconciled on every run. Tags are replaced as a whole.
  `object_lock` can only be set when the bucket is created and implies versioning.
- `rc` has no option to read a secret from the environment, so a secret is briefly visible in the process list of the first node
  while a user or service account is created (`no_log` keeps it out of the Ansible output).
- Check mode runs the read-only probes and skips all writes.

### Load balancer

The role does not manage a load balancer. Put any HAProxy, nginx or cloud load balancer in front of the nodes
(S3 API on `rustfs_port`, console on `rustfs_console_port`, health check `GET /health/ready`) and add every address clients use
to `rustfs_tls_extra_sans` when the load balancer passes TLS through.

Proxy headers in RustFS 1.0.7 (default `simple` trusted proxy implementation):

- Any peer with a private, loopback or link-local address is a trusted proxy. From other peers all proxy headers are ignored.
- From a trusted proxy only the rightmost `X-Forwarded-For` value (one hop), `X-Forwarded-Proto` (`http`/`https`) and
  `X-Forwarded-Host` are used. `Forwarded` (RFC 7239) and `X-Real-IP` are never used.
- A request from a trusted proxy that carries `X-Forwarded-For`, `Forwarded` or `X-Real-IP` without a usable `X-Forwarded-For`
  value is rejected with HTTP 400. Always send `X-Forwarded-For` (HAProxy `option forwardfor`, nginx
  `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for`) and keep the `Host` header unchanged.
- The resolved address is used for logs, rate limiting and `aws:SourceIp` policy conditions. Any host on a private network that
  reaches a node directly can set it, so restrict access to the nodes or use an explicit list of proxies:

  ```yaml
  rustfs_env_extra:
    RUSTFS_TRUSTED_PROXY_IMPLEMENTATION: "legacy"
    RUSTFS_TRUSTED_PROXY_NETWORKS: "192.0.2.5,192.0.2.6"
  ```

  RFC 7239 `Forwarded` is only parsed by `legacy` with `RUSTFS_TRUSTED_PROXY_ENABLE_RFC7239: "true"`.
- `RUSTFS_TRUSTED_PROXY_ENABLED: "false"` disables all proxy handling: no 400s, but every request appears to come from the load
  balancer.

## Example playbook

```yaml
- name: "Install RustFS"
  hosts: rustfs
  become: true
  roles:
    - role: rosenpapazov.rustfs
```

More examples: [sample.yml](sample.yml).

## Tags

- `install`: prerequisites, disks, binaries and the systemd unit
- `config`: prerequisites, secrets, TLS, environment file, service, and provisioning (provisioning needs a running cluster, so it is not a separate tag)

## Idempotency and restarts

All tasks are idempotent. Check mode is supported, also on a host that was never converged (file ownership is left out and the service start is skipped until the user and the unit exist), see the provisioning notes above. A changed binary, unit, environment file
or certificate restarts RustFS according to `rustfs_restart_strategy`. The service is only restarted by a handler when it was
already running. On a first install it is started, and the role waits until `/health/ready` answers on the node.

RustFS needs every peer name to resolve before it starts and answers HTTP 503 until a quorum of nodes is up. The unit therefore
has `Restart=always`, and the first start of a cluster does not block on the other nodes.

## Testing

[tests/README.md](tests/README.md) describes the local podman harness (systemd containers) with scenarios for single node,
multi disk, a four node cluster with self-signed TLS on Ubuntu and the RHEL family.

```shell
tests/setup.sh
tests/run.sh snsd
```

[Molecule](https://ansible.readthedocs.io/projects/molecule/) runs the single node scenario with podman, one platform per run.
CI runs it for Ubuntu 22.04, 24.04, 26.04 and Rocky Linux 9 and 10. The vault password is generated per run
(`molecule/default/vault-pass.sh`).

```shell
pip install -r .github/requirements-ci.txt
tests/setup.sh --jammy                  # builds the systemd images
MOLECULE_DISTRO=rocky9 molecule test    # ubuntu-jammy | ubuntu-noble (default) | ubuntu-resolute | rocky9 | rocky10
```

## Dependencies

None. The collections in [requirements.yml](requirements.yml) are needed.

## License

MIT, see [LICENSE](LICENSE).

## Author

Rosen Papazov
