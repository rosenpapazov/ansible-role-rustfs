#!/usr/bin/env bash
# Orchestrate one scenario: up -> converge -> verify -> idempotency -> check mode [-> limit safety] -> down.
# Usage: tests/run.sh [--keep] [--remote] [--jammy] <scenario>
#   --keep    leave containers running afterwards (they are always kept when a stage fails)
#   --remote  use rustfs_install_method=remote instead of controller
set -uo pipefail
source "$(dirname "$0")/lib.sh"
keep=false; extra=()
while [ $# -gt 1 ]; do
  case "$1" in
    --keep) keep=true ;;
    --remote) extra+=(-e rustfs_install_method=remote) ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
scenario=${1:?usage: run.sh [--keep] [--remote] <scenario>}
require_scenario "$scenario"
cd "$TESTS_DIR"
inv="inventory/$scenario.yml"
converge="converge.yml"; [ -f "converge-$scenario.yml" ] && converge="converge-$scenario.yml"
logs="$TESTS_DIR/.cache/logs"; mkdir -p "$logs"
failed=0

# stage <name> <command...>: run, log and print a one-line verdict
stage() {
  local name=$1; shift
  local log="$logs/$scenario-$name.log" t=$SECONDS
  if "$@" >"$log" 2>&1; then printf 'PASS  %-12s %s (%ss)\n' "$scenario" "$name" $((SECONDS - t))
  else printf 'FAIL  %-12s %s (%ss) log: %s\n' "$scenario" "$name" $((SECONDS - t)) "$log"; failed=1; return 1; fi
}

play() { ansible-playbook -i "$inv" "$@" "${extra[@]}"; }

# Every host of the PLAY RECAP must report changed=0 and no failures.
recap_clean() {
  local out; out=$(play "$converge") || { echo "$out"; return 1; }
  echo "$out" | sed -n '/PLAY RECAP/,$p'
  ! echo "$out" | sed -n '/PLAY RECAP/,$p' | grep -E '^\S+\s+: ok=' | grep -Ev 'changed=0 .*unreachable=0 +failed=0'
}

# Hashes of the cluster-wide config files on every node.
sums() { local c; for c in $(scenario_containers "$scenario"); do echo "$c $(cexec "$c" sha256sum /etc/default/rustfs /etc/hosts 2>&1)"; done; }

limit_check() {
  local before after
  before=$(sums) && echo "$before" || return 1
  play "$converge" --limit node2 || return 1
  after=$(sums)
  [ "$before" = "$after" ] || { echo "config files changed under --limit:"; diff <(echo "$before") <(echo "$after"); return 1; }
}

"$TESTS_DIR/down.sh" "$scenario" >/dev/null
stage up "$TESTS_DIR/up.sh" "$scenario"
rc=$?
if grep -q '^SKIPPED' "$logs/$scenario-up.log" 2>/dev/null; then
  printf 'SKIP  %-12s %s\n' "$scenario" "$(grep '^SKIPPED' "$logs/$scenario-up.log")"; exit 0
fi
[ -f ".cache/$scenario.extra-vars.yml" ] && extra+=(-e "@.cache/$scenario.extra-vars.yml")

if [ $failed -eq 0 ]; then
  stage converge play "$converge" && stage verify play verify.yml \
  && stage idempotency recap_clean && stage check-mode play "$converge" --check \
  && { [ "$scenario" != mnmd-limit ] || stage limit-safety limit_check; }
fi

if [ $failed -ne 0 ]; then echo "containers kept for debugging; remove with tests/down.sh $scenario"
elif $keep; then echo "containers kept (--keep); remove with tests/down.sh $scenario"
else "$TESTS_DIR/down.sh" "$scenario" >/dev/null; fi
[ $failed -eq 0 ] && echo "RESULT PASS $scenario" || echo "RESULT FAIL $scenario"
exit $failed
