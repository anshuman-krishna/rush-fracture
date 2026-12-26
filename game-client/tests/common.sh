# for the scripts next to this one: the engine without a window or sound, with
# its saves in a folder that is thrown away in the end.

me="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
GODOT="${GODOT:-godot}"
GO="${GO:-go}"
work="$(mktemp -d)"
server=
trap 'kill $(jobs -p) 2> /dev/null; wait; rm -rf "$work"' EXIT

# engine <whose save> <options>
engine() {
  local save="$work/$1"; shift
  mkdir -p "$save"
  # user:// is under the first on windows, and under the second on linux
  APPDATA="$save" XDG_DATA_HOME="$save" timeout "${LIMIT:-600}" \
    "$GODOT" --headless --audio-driver Dummy --path "${PROJECT:-game-client}" "$@" < /dev/null
}

# not_imported <project>: the files there that the engine has made nothing of
not_imported() {
  local file made
  find "$1" -name .godot -prune -o -type f \( -name '*.glb' -o -name '*.ttf' -o -name '*.png' \) -print |
    while read -r file; do
      # an import that failed says valid=false where this line would be
      made="$(sed -nE '/^path/{s#.*"res://(.*)".*#\1#p;q}' "$file.import" 2> /dev/null)"
      [ -n "$made" ] && [ -f "$1/$made" ] || echo "${file#"$1"/}"
    done
}

# import_project <project>: now and then the engine leaves a font out, and in the
# next import too. such a file is forgotten here, so that it is new to the engine
# when this is called once more.
import_project() {
  local code file left
  # in a fresh copy the first import does not know the classes yet, and complains
  PROJECT="$1" engine import --import > /dev/null 2>&1
  PROJECT="$1" engine import --import > "$work/log" 2>&1; code=$?
  left="$(not_imported "$1")"
  [ -z "$left" ] && return $code
  while read -r file; do rm -f "$1/$file.import"; done <<< "$left"
  rm -f "$1"/.godot/editor/filesystem_cache*
  echo "[import] FAIL the engine left out $(tr '\n' ' ' <<< "$left")" >> "$work/log"
  return 1
}

build_server() {
  export SERVER="$work/server.exe"
  (cd backend && "$GO" build -o "$SERVER" ./cmd) || exit 1
}

# start_server <port> <database>
start_server() {
  SERVER_ADDRESS="127.0.0.1:$1" DATABASE_PATH="$2" API_KEY=local-test-key "$SERVER" > "$work/server.log" 2>&1 &
  server=$!
  for _ in $(seq 100); do
    curl -fsS "http://127.0.0.1:$1/health" > /dev/null 2>&1 && return
    sleep 0.1
  done
  echo "the server did not start"; tail -5 "$work/server.log"; exit 1
}

stop_server() { kill "$server" 2> /dev/null; wait "$server" 2> /dev/null; }

trim() { sed -E 's/^ +| +$//g' <<< "$1"; }

# judge <name> <exit code> <log> <what must not be in it>
# one line if all is well. if not, enough to find the reason without the log.
judge() {
  local name="$1" code="$2" log="$3" why
  # an error of the engine says where it comes from in the indented lines under it
  why="$(awk -v what="$4" '
    $0 ~ what { if (++found > 3) exit; print; left = 12; next }
    left-- > 0 && /^[ \t]/ { print; next }
    { left = 0 }' "$log")"
  if [ "$code" = 0 ] && [ -z "$why" ]; then
    echo "ok    $name$(grep -E '^\[[a-z]+\] (run [0-9]+ |.* checks|[a-z]+: PASS)' "$log" | tail -3 | sed -E 's/^\[[a-z]+\]/;/; s/ specials .*//' | tr -d '\r\n')"
    return 0
  fi
  # which test it was, and the line after it, which says what it found. where that
  # is cut off, the last line still has the number of them all
  if [ -z "$why" ]; then
    why="$(grep -A1 -E "FAIL.*[a-z]" "$log")"
    [ "$(wc -l <<< "$why")" -gt 20 ] && why="$(head -20 <<< "$why")"$'\n'"... $(grep -E '^\[[a-z]+\] .*[0-9]' "$log" | tail -1)"
  fi
  [ -n "$why" ] || why="ended with $code, and the last it said was: $(tail -1 "$log")"
  [ "$code" = 124 ] && why="did not end in time. $why"
  why="$(tr -d '\r' <<< "$why")"
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    local said="${why//%/%25}"
    echo "::error title=$(sed 's/%/%25/g; s/:/%3A/g; s/,/%2C/g' <<< "$name")::${said//$'\n'/%0A}"
  fi
  echo "FAIL  $name: $why"
  { grep -E -A2 "FAIL|$4" "$log" | head -40; echo "..."; tail -25 "$log"; } | sed 's/^/      /'
  return 1
}

# the lines of sessions() that belong to this part, JOBS of them at a time. each
# is played by the script that calls this, which gets the number and the line.
play_part() {
  local part="${1:-1/1}"
  sessions | awk -v n="${part%/*}" -v of="${part#*/}" 'NR % of == n % of { print NR "|" $0 }' \
    | xargs -d '\n' -n 1 -P "${JOBS:-2}" "$me" --one
}
