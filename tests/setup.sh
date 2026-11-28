#!/usr/bin/env bash
# Prepare the local podman test harness: dev symlink, throwaway vault password and the container images.
# Installs nothing globally.
# Usage: tests/setup.sh [--jammy]
set -euo pipefail
cd "$(dirname "$0")"
TESTS_DIR="$PWD"
ROLE_DIR="$(dirname "$TESTS_DIR")"

# Dev symlink so the role can be consumed as rosenpapazov.rustfs (guideline: .ansible/ is git-ignored)
mkdir -p "$ROLE_DIR/.ansible/roles"
ln -sfn ../.. "$ROLE_DIR/.ansible/roles/rosenpapazov.rustfs"

# Throwaway vault password (never reuse for anything real)
if [ ! -f .vault-pass ]; then
  (umask 077; head -c 24 /dev/urandom | base64 > .vault-pass)
fi
chmod 600 .vault-pass

mkdir -p files secrets .cache

# Images
build() { # name containerfile [build args...]
  local name=$1 file=$2; shift 2
  podman build -q -t "rustfs-test/$name" -f "$file" "$@" . >/dev/null
  echo "built rustfs-test/$name"
}
build ubuntu-noble Containerfile.ubuntu-noble
build ubuntu-resolute Containerfile.ubuntu-noble --build-arg BASE=docker.io/library/ubuntu:26.04
build rocky9 Containerfile.rocky9
build rocky10 Containerfile.rocky9 --build-arg BASE=quay.io/rockylinux/rockylinux:10-ubi-init
if [ "${1:-}" = "--jammy" ]; then
  build ubuntu-jammy Containerfile.ubuntu-noble --build-arg BASE=docker.io/library/ubuntu:22.04
fi

for c in containers.podman community.crypto community.general ansible.posix; do
  ansible-galaxy collection list "$c" >/dev/null 2>&1 || echo "WARN: collection $c missing; run: ansible-galaxy collection install -r tests/requirements.yml"
done
echo "setup done"
