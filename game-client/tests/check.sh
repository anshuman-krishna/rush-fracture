#!/usr/bin/env bash
# what there is to know after a few minutes: that the project imports, the unit
# tests, the words and the buttons on every screen, the training room, and a bot
# that plays a sprint.
#
#   GODOT=path/to/godot game-client/tests/check.sh [import]
#
# with "import" it stops after the first of these.
set -u
. "$(dirname "$0")/common.sh"

failed=0
check() {
  local name="$1"; shift
  engine save "$@" > "$work/log" 2>&1
  judge "$name" $? "$work/log" "SCRIPT ERROR|Parse Error" || failed=1
}

for _ in 1 2 3; do import_project game-client; code=$?; [ $code = 0 ] && break; done
judge "import" $code "$work/log" "SCRIPT ERROR|Parse Error" || failed=1
[ "${1:-}" = import ] && exit $failed
check "unit tests" -s res://tests/run_unit.gd
check "every screen" -s res://tests/run_screens.gd -- --check
check "the training room" --fixed-fps 60 -s res://tests/run_training.gd
check "a sprint" --fixed-fps 60 -s res://tests/run_smoke.gd -- --mode=sprint --seed=221 --god=1
exit $failed
