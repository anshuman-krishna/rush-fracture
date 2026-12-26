#!/usr/bin/env bash
# do the fights still go the way they did? another commit and what is checked out
# here play the same seeds on one machine, and the checksums the bot prints after
# every room are compared.
#
#   GODOT=path/to/godot game-client/tests/same.sh <commit>
#
# a change that is meant to change the game makes a difference, so that is no
# failure. a run that breaks is one. JOBS is how many run next to each other.
set -u
. "$(dirname "$0")/common.sh"

# a name, and what run_smoke.gd is told
sessions() {
  cat <<'END'
standard  | --mode=standard --seed=101 --god=1
mortal    | --mode=standard --seed=44 --god=0 --skill=0.6
upgrades  | --mode=sprint --seed=221 --god=1 --upgrades=all
endless   | --mode=endless --seed=404 --god=1 --rooms=12
bosses    | --mode=boss_rush --seed=606 --god=1
tempest   | --mode=tempest --seed=161 --god=1 --difficulty=brutal
onslaught | --mode=onslaught --seed=151 --god=1 --loadout=needler,spore_launcher,rail_lance
hunt      | --mode=hunt --seed=171 --god=1 --loadout=arc_caster,ripper,beam_emitter
draft     | --mode=draft --seed=181 --god=1
deadline  | --mode=deadline --seed=192 --god=1 --skill=0.02
twice     | --mode=sprint --seed=66 --god=0 --skill=0.5 --runs=2
ascension | --mode=standard --seed=211 --god=1 --condition=all --ascension=5
END
}

if [ "${1:-}" = --one ]; then
  IFS='|' read -r _ name options <<< "$2"
  name="$(trim "$name")"
  bad=0
  for side in before now; do
    # for a player who has seen the introduction, so that a new one is no difference
    settings="$work/$side/godot/app_userdata/Rush Fracture"
    mkdir -p "$settings"
    printf '[flags]\n\nhas_seen_onboarding=true\n' > "$settings/game_settings.cfg"
    [ $side = before ] && project="$BEFORE" || project=game-client
    PROJECT="$project" engine $side --fixed-fps 60 -s res://tests/run_smoke.gd -- $options --trace > "$work/log" 2>&1
    judge "$name, $side" $? "$work/log" "^(SCRIPT )?ERROR|Parse Error" || bad=1
    grep -E '^\[bot\] (trace|run|died|PASS|FAIL)' "$work/log" | tr -d '\r' > "$ROOMS/$name.$side"
  done
  exit $bad
fi

before="${1:-HEAD^}"
git cat-file -e "$before^{commit}" 2> /dev/null || before=HEAD^
label="$(git log -1 --format='%h %s' "$before")"
export BEFORE="$work/old/game-client" ROOMS="$work/rooms"
mkdir -p "$ROOMS"
for _ in 1 2 3; do
  rm -rf "$work/old"; mkdir "$work/old"
  git archive "$before" game-client | tar -x -C "$work/old"
  import_project "$BEFORE"; code=$?
  [ $code = 0 ] && break
done
# without the older copy there is nothing to compare with
judge "import of $label" $code "$work/log" "SCRIPT ERROR|Parse Error" || exit 1

play_part; bad=$?
rooms="$(cat "$ROOMS"/*.now | grep -c trace)"
if diff <(cat "$ROOMS"/*.before) <(cat "$ROOMS"/*.now) > "$work/diff"; then
  said="$rooms rooms went exactly as in $label"
else
  said="not the same as in $label. first difference: $(grep -m1 '^<' "$work/diff") / $(grep -m1 '^>' "$work/diff")"
fi
[ -n "${GITHUB_ACTIONS:-}" ] && echo "::notice title=the same seeds::$said"
echo "$said"
exit $bad
