#!/usr/bin/env bash
# plays the game's side of the server against a real one: builds it, starts it
# with nothing in it, and then once more on a file of its first version.
#
#   GODOT=path/to/godot game-client/tests/server.sh
#
# leaves nothing behind. GO and PORT can be set too.
set -u
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-godot}"
GO="${GO:-go}"
PORT="${PORT:-18080}"
work="$(mktemp -d)"
server=
stop() { [ -n "$server" ] && kill "$server" 2>/dev/null && wait "$server" 2>/dev/null; server=; }
trap 'stop; rm -rf "$work"' EXIT

(cd backend && "$GO" build -o "$work/server.exe" ./cmd) || exit 1

# with file: a database to start from. the rest goes to run_server.gd
round() {
  local name="$1" file="$2"; shift 2
  mkdir -p "$work/$name"
  [ -n "$file" ] && cp "$file" "$work/$name/play.db"
  SERVER_ADDRESS="127.0.0.1:$PORT" DATABASE_PATH="$work/$name/play.db" API_KEY=local-test-key \
    "$work/server.exe" > "$work/$name/server.log" 2>&1 &
  server=$!
  for _ in $(seq 50); do
    curl -fsS "http://127.0.0.1:$PORT/health" > /dev/null 2>&1 && break
    sleep 0.2
  done
  # user:// goes into the same folder, on windows and on linux
  APPDATA="$work" XDG_DATA_HOME="$work" timeout 180 "$GODOT" --headless --audio-driver Dummy --path game-client \
    -s res://tests/run_server.gd -- --server="127.0.0.1:$PORT" --key=local-test-key "$@" 2>&1 | tee "$work/$name/game.log" | grep -E "^\[server\]|ERROR"
  if ! grep -q "^\[server\] PASS" "$work/$name/game.log" || grep -q "ERROR" "$work/$name/game.log"; then
    echo "$name: FAIL"
    tail -20 "$work/$name/server.log"
    exit 1
  fi
  stop
}

round "a new server" ""
round "a file of the first version" backend/internal/store/testdata/v1.db \
  --old=0fd1599bee7bbcddc876e9166ce45529 --old-name=rook --old-score=1500
echo "the game and the server understand each other"
