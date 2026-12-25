#!/usr/bin/env bash
# a bot plays every mode alone: skilled and clumsy, on every difficulty, with
# every weapon, upgrade, room and boss.
#
#   GODOT=path/to/godot game-client/tests/solo.sh [part/parts]
#
# 2/6 plays every sixth session, from the second on. JOBS is how many run next
# to each other: two, if nothing is said.
set -u
. "$(dirname "$0")/common.sh"

# a name, and what run_smoke.gd is told
sessions() {
  cat <<'END'
standard with seed 101          | --mode=standard --seed=101 --god=1
sprint with seed 101            | --mode=sprint --seed=101 --god=1
standard with seed 202          | --mode=standard --seed=202 --god=1
sprint with seed 202            | --mode=sprint --seed=202 --god=1
standard with seed 303          | --mode=standard --seed=303 --god=1
sprint with seed 303            | --mode=sprint --seed=303 --god=1
endless for 12 rooms            | --mode=endless --seed=404 --god=1 --rooms=12
endless for 20 rooms            | --mode=endless --seed=505 --god=1 --rooms=20
boss rush with seed 606         | --mode=boss_rush --seed=606 --god=1
boss rush with seed 707         | --mode=boss_rush --seed=707 --god=1
the daily                       | --mode=daily --god=1
standard at ascension 5         | --mode=standard --seed=808 --god=1 --ascension=5
sprint at ascension 10          | --mode=sprint --seed=909 --god=1 --ascension=10
boss rush at ascension 8        | --mode=boss_rush --seed=111 --god=1 --ascension=8
needle hive and mortar and lance | --mode=sprint --seed=121 --god=1 --loadout=needler,spore_launcher,rail_lance
coil and ripper and stinger     | --mode=sprint --seed=131 --god=1 --loadout=arc_caster,ripper,beam_emitter
sporecaster and carbine and lance | --mode=standard --seed=141 --god=1 --loadout=scatter_cannon,pulse_rifle,rail_lance
three sprints in a row          | --mode=sprint --god=1 --runs=3
two standard runs in a row      | --mode=standard --god=1 --runs=2
a mortal sprints with seed 11   | --mode=sprint --seed=11 --god=0 --skill=0.5
a mortal sprints with seed 22   | --mode=sprint --seed=22 --god=0 --skill=0.5
a mortal sprints with seed 33   | --mode=sprint --seed=33 --god=0 --skill=0.5
a fair player in standard       | --mode=standard --seed=44 --god=0 --skill=0.6
a poor player in standard       | --mode=standard --seed=55 --god=0 --skill=0.3
a mortal in boss rush           | --mode=boss_rush --seed=66 --god=0 --skill=0.5
a mortal in endless             | --mode=endless --seed=77 --god=0 --skill=0.7 --rooms=30
a mortal at ascension 6 three times | --mode=sprint --god=0 --skill=0.6 --ascension=6 --runs=3
onslaught                       | --mode=onslaught --seed=151 --god=1
tempest                         | --mode=tempest --seed=161 --god=1
hunt                            | --mode=hunt --seed=171 --god=1
draft                           | --mode=draft --seed=181 --god=1
deadline                        | --mode=deadline --seed=191 --god=1
deadline and far too slow       | --mode=deadline --seed=192 --god=1 --skill=0.02
gentle                          | --mode=sprint --seed=201 --god=0 --skill=0.5 --difficulty=gentle
brutal                          | --mode=sprint --seed=202 --god=1 --difficulty=brutal
nightmare in standard           | --mode=standard --seed=203 --god=1 --difficulty=nightmare
a mortal in a nightmare         | --mode=sprint --seed=204 --god=0 --skill=0.6 --difficulty=nightmare
every condition in turn         | --mode=standard --seed=211 --god=1 --condition=all
every upgrade in a sprint       | --mode=sprint --seed=221 --god=1 --upgrades=all
every upgrade in onslaught      | --mode=onslaught --seed=231 --god=1 --upgrades=all --skill=0.3
only groves                     | --mode=sprint --seed=241 --god=1 --layout=grove
only bridges                    | --mode=sprint --seed=241 --god=1 --layout=bridges
only colosseums                 | --mode=sprint --seed=241 --god=1 --layout=colosseum
only warrens                    | --mode=sprint --seed=241 --god=1 --layout=warren
only spires                     | --mode=sprint --seed=241 --god=1 --layout=spires
only halls                      | --mode=sprint --seed=241 --god=1 --layout=hall
only orbits                     | --mode=sprint --seed=241 --god=1 --layout=orbit
only lanes                      | --mode=sprint --seed=241 --god=1 --layout=lanes
only open rooms                 | --mode=sprint --seed=241 --god=1 --layout=open
two bosses twice round          | --mode=boss_rush --seed=251 --god=1 --rush=warden,choir --rush-level=2
every boss three times round    | --mode=boss_rush --seed=252 --god=1 --rush-level=3
the core three times at ascension 6 | --mode=boss_rush --seed=253 --god=1 --rush=core --rush-level=3 --ascension=6
a mortal and three bosses twice | --mode=boss_rush --seed=254 --god=0 --skill=0.6 --rush=harrower,stalker,titan --rush-level=2
END
}

if [ "${1:-}" = --one ]; then
  IFS='|' read -r _ name options <<< "$2"
  engine save --fixed-fps 60 -s res://tests/run_smoke.gd -- $options > "$work/log" 2>&1
  judge "$(trim "$name")" $? "$work/log" "^(SCRIPT )?ERROR|Parse Error" > "$work/said"; bad=$?
  cat "$work/said"
  exit $bad
fi
play_part "${1:-}"
