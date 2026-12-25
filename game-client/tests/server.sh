#!/usr/bin/env bash
# plays the game's side of the server against a real one: one with nothing in it
# yet, and one that starts on a file of its first version.
#
#   GODOT=path/to/godot game-client/tests/server.sh
#
# needs go. PORT can be set too.
set -u
. "$(dirname "$0")/common.sh"
PORT="${PORT:-18080}"

round() {
  local name="$1" database="$2"; shift 2
  start_server "$PORT" "$work/$database"
  engine save -s res://tests/run_server.gd -- --server="127.0.0.1:$PORT" --key=local-test-key "$@" > "$work/log" 2>&1
  judge "$name" $? "$work/log" "ERROR" || { tail -20 "$work/server.log"; exit 1; }
  stop_server
}

build_server
round "a new server" new.db
cp backend/internal/store/testdata/v1.db "$work/old.db"
round "a file of the first version" old.db \
  --old=0fd1599bee7bbcddc876e9166ce45529 --old-name=rook --old-score=1500
