#!/usr/bin/env bash
# Remove containers, volumes, networks (and controller secrets) of a scenario or of all scenarios.
# Usage: tests/down.sh <scenario|all>
set -uo pipefail
source "$(dirname "$0")/lib.sh"
target=${1:?usage: down.sh <scenario|all>}
if [ "$target" = all ]; then flt="rustfs-test"; else flt="rustfs-test=$target"; fi

mapfile -t cs < <(podman ps -a --filter "label=$flt" --format '{{.Names}}')
[ "${#cs[@]}" -gt 0 ] && podman rm -f -t 3 "${cs[@]}" >/dev/null 2>&1
mapfile -t vs < <(podman volume ls --filter "label=$flt" --format '{{.Name}}')
[ "${#vs[@]}" -gt 0 ] && podman volume rm -f "${vs[@]}" >/dev/null 2>&1
mapfile -t ns < <(podman network ls --filter "label=$flt" --format '{{.Name}}')
[ "${#ns[@]}" -gt 0 ] && podman network rm -f "${ns[@]}" >/dev/null 2>&1

if [ "$target" = all ]; then
  find "$TESTS_DIR/secrets" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
  rm -f "$TESTS_DIR"/.cache/*.img "$TESTS_DIR"/.cache/*.extra-vars.yml
else
  rm -rf "${TESTS_DIR:?}/secrets/$target"
  rm -f "$TESTS_DIR/.cache/rustfs-test-$target"-*.img "$TESTS_DIR/.cache/$target.extra-vars.yml"
fi
echo "down $target: removed ${#cs[@]} container(s), ${#vs[@]} volume(s), ${#ns[@]} network(s)"
exit 0
