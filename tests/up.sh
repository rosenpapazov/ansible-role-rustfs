#!/usr/bin/env bash
# Create the network and the systemd containers of a scenario and wait for systemd.
# Usage: tests/up.sh <scenario>        Exit codes: 0 ok, 1 failure, 77 scenario skipped (needs rootful podman)
set -euo pipefail
source "$(dirname "$0")/lib.sh"
scenario=${1:?usage: up.sh <scenario>}
require_scenario "$scenario"
start=$SECONDS

mapfile -t hosts < <(scenario_hosts "$scenario")
[ "${#hosts[@]}" -gt 0 ] || { echo "no harness hosts in inventory/$scenario.yml" >&2; exit 1; }
if [ -n "$(scenario_containers "$scenario")" ]; then
  echo "containers of '$scenario' already exist; run tests/down.sh $scenario first" >&2; exit 1
fi

IFS='|' read -r _ _ _ _ _ loop net <<<"${hosts[0]}"
for h in "${hosts[@]}"; do IFS='|' read -r _ _ img _ _ l _ <<<"$h"; [ "$l" = true ] && loop=true; done

# Optional scenario with a real block device: needs a loop device, which rootless podman cannot create.
if [ "$loop" = true ]; then
  if ! podman run --rm --privileged "$(echo "${hosts[0]}" | cut -d'|' -f3)" sh -c \
      'truncate -s 16M /tmp/t.img && dev=$(losetup -f --show /tmp/t.img) && losetup -d "$dev"' >/dev/null 2>&1; then
    echo "SKIPPED: needs rootful podman (loop devices cannot be attached from a rootless container)"
    exit 77
  fi
fi

network="rustfs-test-$scenario"
podman network create --label "rustfs-test=$scenario" --subnet "10.89.$net.0/24" --gateway "10.89.$net.1" "$network" >/dev/null

mkdir -p "$TESTS_DIR/.cache"
for h in "${hosts[@]}"; do
  IFS='|' read -r name ip image node paths loop _ <<<"$h"
  args=(--detach --name "$name" --hostname "$node" --network "$network" --ip "$ip" --systemd=always
        --no-hosts --cap-add NET_RAW
        # systemd keeps CAP_SYS_ADMIN while it builds the mount namespace of a hardened unit that also sets User=
        --cap-add SYS_ADMIN
        --label "rustfs-test=$scenario" --stop-timeout 5)
  # Data disks as labelled named volumes (cleaned up by down.sh); the role sees them as pre-mounted paths.
  k=0
  if [ -n "$paths" ] && [ "$loop" != true ]; then
    IFS=',' read -ra plist <<<"$paths"
    for p in "${plist[@]}"; do
      podman volume create --label "rustfs-test=$scenario" "$name-d$k" >/dev/null
      args+=(--volume "$name-d$k:$p")
      k=$((k + 1))
    done
  fi
  [ "$loop" = true ] && args+=(--privileged --volume "$TESTS_DIR/.cache/$name.img:/loop.img:z")
  [ "$loop" = true ] && truncate -s 2G "$TESTS_DIR/.cache/$name.img"
  podman run "${args[@]}" "$image" >/dev/null
done

for h in "${hosts[@]}"; do
  IFS='|' read -r name _ _ node _ loop _ <<<"$h"
  # --no-hosts keeps /etc/hosts a normal file (Ansible blockinfile cannot rename over a bind mount)
  cexec "$name" sh -c "printf '127.0.0.1 localhost\n::1 localhost ip6-localhost\n' > /etc/hosts"
  state=$(timeout 90 podman exec "$name" systemctl is-system-running --wait 2>&1 || true)
  case "$state" in
    running|degraded) ;;
    *) echo "FAIL: systemd in $name is '$state'" >&2; exit 1 ;;
  esac
  if [ "$loop" = true ]; then
    dev=$(cexec "$name" losetup -f --show /loop.img)
    printf -- '---\nharness_loop_device: "%s"\n' "$dev" > "$TESTS_DIR/.cache/$scenario.extra-vars.yml"
  fi
done
echo "up $scenario: ${#hosts[@]} container(s) in $((SECONDS - start))s"
