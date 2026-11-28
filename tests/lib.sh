# Shared helpers of the RustFS test harness (sourced by up.sh, down.sh, run.sh).
# shellcheck shell=bash

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ANSIBLE_CONFIG="$TESTS_DIR/ansible.cfg"
export ANSIBLE_FORCE_COLOR=0 ANSIBLE_NOCOLOR=1

SCENARIOS="snsd snsd-rhel snmd mnmd mnmd-limit xfs-device snsd-resolute mnmd-resolute snsd-rhel10 mnmd-rhel10"

# Fail unless the scenario has an inventory file.
require_scenario() {
  [ -f "$TESTS_DIR/inventory/$1.yml" ] || { echo "unknown scenario '$1' (known: $SCENARIOS)" >&2; exit 2; }
}

# Print one TSV line per harness host of the scenario:
# container-name | ip | image | inventory-hostname | data-paths(csv) | loop(true|false) | net-id
scenario_hosts() {
  ansible-inventory -i "$TESTS_DIR/inventory/$1.yml" --list 2>/dev/null | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
for h, v in d["_meta"]["hostvars"].items():
    if "harness_index" not in v:
        continue
    idx, net = int(v["harness_index"]), int(v["harness_net"])
    ip = v.get("harness_ip", "")
    if "{{" in ip or not ip:
        ip = "10.89.%d.%d" % (net, 10 + idx)
    disks = v.get("rustfs_disks") or [{"path": "/var/lib/rustfs/disk0"}]
    paths = ",".join(x["path"] for x in disks) if h in d.get("rustfs", {}).get("hosts", []) else ""
    print("|".join(["rustfs-test-%s-%d" % (v["harness_scenario"], idx), ip, v["harness_image"], h, paths,
                     str(bool(v.get("harness_loop", False))).lower(), str(net)]))
'
}

# Container names of a scenario (running or not).
scenario_containers() {
  podman ps -a --filter "label=rustfs-test=$1" --format '{{.Names}}' | sort
}

# Run a command in a container.
cexec() { local c=$1; shift; podman exec "$c" "$@"; }
