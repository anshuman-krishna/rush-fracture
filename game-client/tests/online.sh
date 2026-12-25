#!/usr/bin/env bash
# bots play with each other, in real time: through the relay, over a direct
# connection and from the menu, with lines that break and players who leave.
#
#   GODOT=path/to/godot game-client/tests/online.sh [part/parts]
#
# needs go, and builds the relay from the backend next to it. 2/8 plays every
# eighth session, from the second on. JOBS is how many run next to each other:
# two, if nothing is said.
set -u
. "$(dirname "$0")/common.sh"

# the way they are connected, how many they are, a name, and what run_net.gd is
# told on all sides, by the host and by the guests
sessions() {
  cat <<'END'
relay 2  | co-op sprint                        | --mode=sprint --seed=1001
direct 2 | co-op sprint of two mortals         | --mode=sprint --seed=1002 --god=0
relay 2  | co-op boss rush                     | --mode=boss_rush --seed=1003
direct 2 | co-op endless for 8 rooms           | --mode=endless --seed=1004 --rooms=8
relay 2  | co-op standard                      | --mode=standard --seed=1005
direct 2 | co-op sprint at ascension 5         | --mode=sprint --seed=1006 --ascension=5
relay 2  | race with seed 1007                 | --versus=race --seed=1007
direct 2 | race with seed 1008                 | --versus=race --seed=1008
relay 2  | duel with seed 1009                 | --versus=pvp --seed=1009
direct 2 | duel with seed 1010                 | --versus=pvp --seed=1010
relay 2  | co-op onslaught                     | --mode=onslaught --seed=1011
direct 2 | co-op tempest on brutal             | --mode=tempest --seed=1012 --difficulty=brutal
relay 2  | co-op deadline                      | --mode=deadline --seed=1013
direct 2 | co-op draft with every upgrade      | --mode=draft --seed=1014 --upgrades=all
relay 2  | co-op hunt                          | --mode=hunt --seed=1015
direct 2 | two bosses three times round        | --mode=boss_rush --seed=1016 --rush=matriarch,titan --rush-level=3
relay 2  | mortals and every boss twice round  | --mode=boss_rush --seed=1017 --rush-level=2 --god=0
relay 2  | two with names of their own         | --mode=sprint --seed=1018 | --name=magpie | --name=rook
relay 2  | the guest's line breaks twice       | --mode=sprint --seed=1019 | | --cut-after=12 --cut-for=6 --cuts=2
relay 2  | the host's line breaks twice        | --mode=sprint --seed=1020 | --cut-after=12 --cut-for=6 --cuts=2
relay 2  | the host's line breaks among bosses | --mode=boss_rush --seed=1021 --rush=warden,titan | --cut-after=20 --cut-for=5 --cuts=3
relay 2  | a line breaks in a race             | --versus=race --seed=1022 | | --cut-after=12 --cut-for=4 --cuts=2
relay 2  | a line breaks in a duel             | --versus=pvp --seed=1023 | | --cut-in-duel --cut-for=5
relay 2  | the guest is away for too long      | --mode=sprint --seed=1024 | | --cut-after=10 --cut-for=70 --expect-over
relay 2  | the host leaves                     | --mode=sprint --seed=1025 | --leave-after=14 | --expect-over
relay 2  | the host crashes                    | --mode=sprint --seed=1026 | --crash-after=14 | --expect-over
relay 2  | the guest leaves                    | --mode=sprint --seed=1027 | | --leave-after=14
relay 2  | the guest crashes                   | --mode=sprint --seed=1028 | | --crash-after=14
relay 2  | a host who reads every card         | --mode=sprint --seed=1029 | --think=4
relay 2  | a guest who reads every card        | --mode=sprint --seed=1030 | | --think=4
relay 3  | three and two lines that break      | --mode=sprint --seed=1031 | | --cut-after=18 --cut-for=6
relay 5  | five and four lines that break      | --mode=sprint --seed=1032 | | --cut-after=25 --cut-for=3
relay 2  | the daily for 5 rooms               | --mode=daily --rooms=5
menu 2   | from the menu through the relay     | --mode=sprint
lan 2    | from the menu on one network        | --mode=sprint
END
}

# room_code <log>: what the host prints as soon as there is a room
room_code() {
  for _ in $(seq 120); do
    grep -m1 -oE "room code [A-Z0-9]{6}" "$1" | cut -d' ' -f3 | grep . && return
    sleep 0.25
  done
}

if [ "${1:-}" = --one ]; then
  IFS='|' read -r number how name all host guest <<< "$2"
  read -r way players <<< "$how"
  name="$(trim "$name")"
  port=$((18100 + number))
  script=run_net.gd
  via="--port=$port"
  case $way in
    relay | menu)
      RATE_LIMIT_PER_MIN=600 start_server "$port" "$work/play.db"
      via="--relay=127.0.0.1:$port --relay-key=local-test-key" ;;
  esac
  case $way in menu | lan) script=run_lobby.gd ;; esac

  side() {
    local who="$1"; shift
    engine "$who" --max-fps 60 -s "res://tests/$script" -- $via "$@" > "$work/$who.log" 2>&1
  }
  side host --role=host --players="$players" $all $host &
  pids=($!)
  sides=(host)
  if [ "$way" = direct ]; then
    sleep 2
    code=
  else
    code="--code=$(room_code "$work/host.log")"
  fi
  for i in $(seq $((players - 1))); do
    side "guest$i" --role=join $code $all $guest &
    pids+=($!)
    sides+=("guest$i")
  done

  bad=0
  for i in "${!pids[@]}"; do
    wait "${pids[$i]}"; ended=$?
    log="$work/${sides[$i]}.log"
    # whoever was told to crash cannot end well
    grep -q "crashing on purpose" "$log" && ended=0
    judge "$name, ${sides[$i]}" $ended "$log" "^(SCRIPT )?ERROR|Parse Error" >> "$work/said" || bad=1
  done
  [ $bad = 1 ] && [ -f "$work/server.log" ] && tail -10 "$work/server.log" | sed 's/^/      server: /' >> "$work/said"
  cat "$work/said"
  exit $bad
fi
build_server
play_part "${1:-}"
