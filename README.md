## rush-fracture
**break speed. survive chaos.**

a fast first-person roguelike built in godot 4.6. you fight through a living hive one arena at a time, building a different set of weapons, upgrades and mutations every run, alone or with friends. a companion go backend carries online play by room code (no ip addresses shared, no ports opened) and an optional leaderboard; the game only talks to it when a server address is set.

![the hive matriarch has just arrived: a spider twice as tall as the player, close enough to touch, with green rings spreading over the floor under it. the carbine is firing into its side](docs/fight.jpg)

---

## current state

playable end to end, solo and multiplayer:

- 10 run modes, 4 difficulty levels and 10 ascension tiers, co-op and two versus modes
- 8 weapons, each with a special move of its own; 14 enemy types with 5 elite variants, 7 bosses
- 105 upgrades, 12 mutations, 9 fracture events
- 6 biomes with their own look, enemy strain and music key; 19 arena layouts with decks, ramps, jump pads, speed strips, cover and hazards
- 9 room conditions and 7 kinds of field that change the fight for you and the enemy alike
- persistent progression: shards, 12 meta upgrades, weapon and perk unlocks, 7 skins, 12 achievements
- keyboard and mouse or a controller (xbox, playstation and nintendo button names, two layouts, optional aim assist)
- in english and french
- every sound and the soundtrack are generated at runtime; the game ships no audio files
- an optional online leaderboard, per mode, against the backend in this repository

it has been played heavily by an automated bot (see "testing"), not yet by a group of real players. treat the balance as a first pass. see "known limitations" before calling it launch-ready.

---

## the run

```mermaid
flowchart LR
    A[Pick mode, loadout, tier] --> B[Enter room]
    B --> C[Clear the waves]
    C --> D[Reward: upgrade, mutation, heal, essence or shop]
    D --> E{Last room of the act?}
    E -- no --> F[Choose the next room]
    F --> B
    E -- yes --> G[Boss]
    G --> H{More acts?}
    H -- yes --> B
    H -- no --> I[Summary: shards, unlocks, achievements]
    I --> A
```

between rooms you usually choose where to go next: a harder room with a better reward, a shop, or a place to heal.

| ![three cards: a gauntlet of three waves, an altar to spend essence at, and a room with an elite. each says how dangerous it is and what it pays](docs/path.jpg) | ![three upgrades to choose from: a cursed one with more critical damage and less health, a common and a rare one](docs/upgrade.jpg) |
|---|---|
| which way | and what for |

### modes

![the title screen: ten modes, four difficulties, a seed, and online play underneath](docs/title.jpg)

| mode | what it is |
|------|------------|
| standard | three acts, three bosses, branching paths |
| sprint | one act, one boss, about ten minutes |
| endless | acts keep coming and keep getting harder |
| boss rush | bosses back to back, with an armory stop between. you pick the lineup and how many times round |
| daily | one seed per day, the same run for everyone |
| onslaught | eight fights in a row with no choices and no rest, then a boss |
| tempest | two acts where every room has a condition, the ground is thick with fields, and every reward is paid twice |
| the hunt | every fight is an elite: five of them, then a boss |
| draft | pick your whole build before the first fight, then survive one hard act that pays only essence |
| deadline | one act against a clock. kills and cleared rooms buy time; run out and the run is over |

**ghosts.** the sprint and the daily are raced against your own best run on the same difficulty. in the same rooms it runs beside you, translucent and out of everybody's way, and after every room the time between you and it stands next to the clock. a sprint gets new rooms every time, so **race your best run** on the title screen and **race your ghost** on the summary go back to those of your best one. a run in rooms you chose does not go on the online board.

**difficulty** is a dial on the title screen: gentle, standard, brutal or nightmare. it changes how much damage you take, how much health and speed enemies have, and how many shards the run pays.

**ascension** (tiers 1 to 10) is a ladder climbed by winning. it makes enemies tougher and pays more shards. from tier 2 the fracture core waits after the last act's boss; from tier 4 more enemies are elites.

---

### the training room

**training**, next to start run, is a room where nothing counts. husks stand and stroll on a range, every enemy of the game can be called in, as an elite too, and a bench hands out any weapon, upgrade and mutation, all of them at once if you like. a meter shows your damage a second while you shoot. dying costs a moment, and nothing in there is saved or reported.

![the range: four husks at the far end, and the damage meter on the left](docs/training.jpg)

somebody's first solo run opens there with a lesson: look, run, jump, dash, slide, jump out of a slide, slam, shoot, use the weapon's special. a step is over when you have done it. holding E (X on an xbox pad) leaves it early, and the run you asked for begins.

---

## movement and combat

- dash with charges, slide, air control, and a ground slam when you press slide in the air
- jump pads and raised decks give every arena a vertical route; speed strips on the floor throw you forward, and the speed carries into a jump or a slide
- weak points: hits to an enemy's exposed spot do extra damage
- kills in quick succession build a combo that makes you faster and stronger until it drops
- attacks are telegraphed on the floor before they land, so danger is readable at speed

### weapons

you carry three. three are free, five are unlocked with shards. each has a **special** on right click (or Q, or the left trigger): one move of its own on a short cooldown, shown under the weapon's name on the hud. a special with nothing to act on, such as recall with no discs in the air, does not use up the cooldown.

| weapon | role | special |
|--------|------|---------|
| grafted carbine | accurate hitscan rifle | focus burst: four dead-straight rounds at once |
| sporecaster | close range spread | slug: every pellet in one round, no falloff, through three bodies |
| stinger | continuous beam with heat | vent: dumps the heat as a blast in front; the hotter, the harder. also the way out of an overheat |
| needle hive | embeds needles that burst | burst quills: sets off every needle now |
| bile mortar | arcing explosive | detonate: bursts the spores still in the air |
| marrow lance | charged piercing shot | snap shot: a nearly full lance with no charge-up |
| synapse coil | lightning that chains between enemies | overload: empties the battery into everything in sight |
| ripper | bouncing saw disc | recall: every disc flies back, cutting harder on the way |

### build

- **upgrades** (105): common, rare, epic and cursed. some are plain stats, some change how a weapon works (every weapon has at least three of its own), some trigger on hits, kills, dashes, slams or when you take damage, and a few play off the fields on the floor. cursed ones are strong and cost you something. each run comes with three rerolls of the cards on offer, and the codex tab under progression lists everything that can turn up.
- **mutations** (12): run-long rule changes with a real downside, such as glass cannon, blood pact, hollow bones or predator.
- **the tithe altar**: a shop room where essence dropped by enemies buys healing, max health and upgrades.
- **the bargain**: a room with no fighting where something offers pacts, and each one costs: max health for a rare upgrade, a third of your current health for a mutation, or essence for a rare upgrade. take one or walk away.

---

## the hive

### enemies

| enemy | behaviour |
|-------|-----------|
| broodling | tiny, arrives in swarms |
| ripper hound | fast melee rusher |
| swelling spore | runs at you and detonates |
| spore marksman | ranged, keeps its distance |
| bile spitter | lobs pools of acid |
| tendon leaper | jumps onto your position |
| blink fang | dashes in a line |
| watcher stalk | long range, locks on before it fires |
| sting drone | flies and strafes |
| choir spore | heals and hastens its allies |
| carapace bulwark | blocks shots from the front |
| phase wraith | teleports around you |
| brood hulk | slow, heavy, ground slam |
| brood mother | spawns broodlings until killed |

elites carry one of five traits: volatile, regenerating, swift, shielded or vampiric.

### bosses

| boss | where | how it fights |
|------|-------|---------------|
| brood warden | act one | pulses you have to jump, summons, drops onto you |
| the harrower | act one | charges, rakes three lanes at once, shakes the floor |
| rift stalker | act two | blinks and strikes down lanes |
| hive matriarch | act two | scythes and a nest of broodlings |
| fracture titan | final act | slams, boulders, ruin across the floor |
| the choir | final act | rings of shots, blasts that walk toward you, spokes |
| fracture core | after the last act, ascension 2 and up | does not move; fills the room |

each act draws its boss from a pool of two. each has phases, a set of telegraphed attack patterns, and its own arena. boss rush and endless meet all seven.

**boss rush** is set up from the lineup button on the title screen. switch any of the seven on or off (at least one stays), then choose how many times round:

| level | what it adds |
|-------|--------------|
| 1, the cull | every boss you picked, once |
| 2, the return | all of them again as risen bosses: their harder phases start sooner and they attack more often |
| 3, extinction | a third time as apex bosses: they open in their second phase |

the full roster three times round is 21 fights. the completion bonus is paid by the fight, and only a run against the whole roster counts as a boss rush win.

### rooms and events

room types: combat, swarm, elite, elite chamber, gauntlet, hazard, sanctuary, tithe altar, the bargain and boss. the stop before each boss offers a choice of three: the sanctuary (rest), the altar (spend) or the bargain (pay in blood).

**biomes.** each act draws one of two: the hatchery or the bloom, marrow works or the drowned vault, the fracture or ashfall. each has its own palette, fog, enemy strain and music key.

**layouts.** nineteen arenas: eleven for ordinary fights (open, tiers, hall, junction, orbit, lanes, grove, bridges, colosseum, warren, spires), one for each of the seven bosses, and the sanctuary.

**room conditions.** about four fights in ten have something true of the whole room, shown on the path card before you choose it: thin air, tailwind, frenzy spores, brittle shells, spore haze, overgrowth, volatile brood, static storm, barren ground. most cut both ways.

**fields.** marked patches of floor that change whoever stands in them, enemies as much as you: surge field, dampening field, slipstream, mire, ward, frail ground, mending pool. somewhere to fight from, somewhere to keep them out of, or somewhere to drag them into.

**fracture events** can break out mid-fight for a few seconds: velocity surge, unstable gravity, fracture echo, void drift, adrenaline leak, unstable field, perception fracture, blood frenzy, essence storm.

---

## multiplayer

```mermaid
graph LR
    Host["Host (also a player)"] -->|simulates| Enemies["Enemies, bosses, waves, drops"]
    Host -->|decides| Events["Fracture events, paths, kill credit"]
    ClientA["Each player"] -->|owns| Own["Their own movement and health"]
    ClientA -->|reports hits| Host
    Host -->|health, deaths, effects| ClientA
```

a host and up to four others, two ways:

- **online** (needs the game's server, see "backend"): one player opens a room and gets a six-character code from the server; friends type or paste it and join from anywhere. a room can also be opened to anyone, and then it is in everybody's list of open rooms with the host's name, the mode and the difficulty. everyone makes an ordinary outgoing connection to the server's relay, so **nobody shares an ip address and nobody opens a port**. the relay stamps every packet with its real sender and caps what a room may send.
- **local network**: a direct ENet connection, for when there is no server. the joiner types the room code and the host's address on the network.

**when a connection breaks** in an online game, the relay keeps that player's seat for 45 seconds, the game reconnects by itself, and what was missed is sent again. while the host is away everybody waits, with a countdown. while somebody else is away the others play on, and the missing player stands there out of reach of everything until they are back; only a duel waits for them. when a session does end, the game says why, and a run in progress goes to its summary with everything it earned. on a local network a broken connection ends the session there and then.

a game that is still loading is waited for, twenty seconds at most. whoever comes in later lands in the room the others are in, and is really in the fight from the next one on.

online sessions of two to five players and direct ones of two to four have been played through by bots on one machine, with connections cut on purpose on either side.

- **co-op**: one shared run. enemies scale with the number of players, each player picks their own upgrades, and the run only ends when everyone is down in the same room.
- **race**: a short four-room gauntlet scored on kills, damage and rooms, ending in a duel in the last arena.
- **pvp encounter**: the same gauntlet, played for the duel.

hold tab (back on a pad) to see everybody in the run: health, kills, damage, how long the way to the host is, and who is reconnecting.

the host owns every enemy. clients report their hits and take health, deaths and kill credit from the host, and are sent every warning, blow and sound of its enemies, so everyone sees and hears the same fight. other players carry a tag with their name and health: online the name they claimed on the server, on a local network the one under settings. online, every packet goes through the relay on one tcp stream: nothing is lost, but a bad connection shows as lag rather than as skipped frames.

---

## progression

saved locally, written atomically so a crash cannot corrupt it:

- fracture shards earned every run, more on higher ascension
- 12 meta upgrades bought with shards
- unlocks: five weapons, weapon variants, starting perks and skins, each with a requirement and a price
- 12 achievements that pay shards
- lifetime stats, daily best, settings and key bindings

---

## art and audio

one art direction, "grafted brood": a bio-mechanical organism grown over tech and architecture. every weapon, enemy, boss, prop and obstacle is a 3D model in `game-client/assets/models/`, generated from code in `concept-models/` (three.js builders exported to GLB).

sound is synthesised, not recorded. `sound_synth.gd` renders about sixty layered effects from small recipes at startup, and `music_synth.gd` renders an eight-bar loop per biome as three layers (pad, drums and bass, lead) that fade in and out with the fight.

the interface is drawn in code as well. choices (upgrades, mutations, the path, the altar) are cards with a cut plate, a frame that grows with rarity and an icon; the icons are drawn from lines and polygons by `ui_glyphs.gd`, one per stat, effect, weapon, room type and mode. there are no image files in the ui.

the typeface is [Barlow](https://github.com/jpt/barlow), under the SIL open font license, which lies next to it in `game-client/assets/fonts/`.

---

## controls

| action | keyboard and mouse | controller (xbox / playstation) |
|--------|--------------------|---------------------------------|
| move | WASD | left stick |
| look | mouse | right stick |
| fire | left click | RT / R2 |
| jump | space | A / cross |
| dash | shift | B / circle |
| slide, or slam in the air | ctrl or C | click the right stick, or LB / L1 |
| weapon special | right click or Q | LT / L2 |
| weapons | 1 / 2 / 3 | d-pad left / up / right |
| next, previous weapon | mouse wheel | RB, d-pad down / R1, d-pad down |
| pick a card | 1 / 2 / 3 or click | d-pad or left stick, then A / cross |
| deal the upgrade cards again (three per run) | R | Y / triangle |
| continue to the next room | space | A / cross |
| back, leave the altar | escape | B / circle |
| online: who is here | hold tab | hold back / share |
| hide hud | F2 | |
| screenshot | F12 | |
| restart the run (solo, hold one second) | hold R | hold Y / triangle |
| pause | escape | menu / options |

the same table is in the game: **controls** on the title screen and in the pause menu shows every action with the key and the button bound to it right now, so a rebound key shows as it is.

**controllers.** any pad the system recognises works, and the game names buttons the way the pad in your hands does (xbox, playstation or nintendo; it follows the connected pad, or can be set by hand). prompts on screen switch between key names and button names depending on which you touched last. under settings:

- two layouts: standard, and bumper jumper (jump on LB / L1, dash on RB / R1)
- stick look speed, dead zone, swap sticks, vibration
- aim assist, for controllers only: off, light (the view slows over an enemy and drifts toward it while you are steering or firing) or strong (it holds the nearest enemy on its own). it never acts for a mouse.

settings open from the main menu or the pause menu: keys can be rebound, along with sensitivity, field of view, screen shake, hit-stop, damage numbers and hud scale.

---

### settings worth knowing

- **language**: english or french. it starts in the computer's own when that is one of them
- **display**: window (windowed, borderless, fullscreen), frame rate cap, render scale for slower machines, a frame rate counter
- **crosshair**: five styles, size and colour
- **accessibility**: one colour for everything that hurts, instead of the many the attacks come in: yellow if you do not tell red from green, magenta if you do not tell blue from yellow, or white. the lines on the floor turn grey with it, and what helps you (jump pads, drops, the good fields) turns blue, so that nothing else looks like danger. every enemy can have an outline in white, yellow or cyan. there is also less flashing, and name tags over other players
- **online**: the server's address and your name there, which you can claim, change, carry to another computer with a recovery code, or remove together with every score
- **convenience**: slide as a toggle instead of a hold, go on to the next room by itself, no ghost, pause a solo run and mute when the window loses focus
- the title screen remembers the mode you played last; progression, **history** lists your last 25 runs (click one to copy its seed); the codex can be searched
- saves are written to a temporary file and swapped in, and the last good save is kept as a backup that is used if the save is ever unreadable

---

### another language

the english text is the key, and stands in the code. a language is one file: copy `game-client/locale/fr.po`, translate it, and add a line for it in `project.godot` and in `systems/core/words.gd`. the unit tests then list every text that is missing, still in english, or has lost something that gets filled in, and `run_screens.gd -- --check` goes through every screen looking for text that no file has.

---

## running the project

1. open `game-client/` in godot 4.6 or newer
2. run the project (the main scene is `scenes/main_menu.tscn`)
3. multiplayer: one player hosts and shares the room code, the others join with it (online through the server, or directly on one network)

export presets are included for windows, linux and macos. the `tests/` folder is excluded from exports. with godot's export templates installed, a build is one command, for example `godot --headless --path game-client --export-release "Windows" ../build/rush-fracture.exe`.

### rebuilding the models

```bash
cd concept-models
npm install
node build-models.mjs
```

this writes the GLB files into `game-client/assets/models/`.

---

## testing

five scripts in `game-client/tests/` play the game without a window or sound, with saves of their own. they need bash, and godot in `GODOT` unless it is on the path. github runs all of them on every push that touches the game or the backend.

| script | what it does |
|--------|--------------|
| `check.sh` | the import, the unit tests, the words and buttons on every screen, the training room, and a bot that plays a sprint |
| `solo.sh` | the bot in every mode, on every difficulty, with every weapon, upgrade, condition, layout and boss: 53 sessions, or every sixth of them with `2/6` |
| `online.sh` | 35 sessions of two to five bots through the relay, over a direct connection and from the menu, with lines that break, hosts that crash and guests that leave |
| `server.sh` | the game's side of the backend against a real one, new and on an old file |
| `same.sh <commit>` | the same twelve seeds with that commit and with this one, and a checksum of the fight after every room to compare |

`online.sh` and `server.sh` build the backend, so they need go. what they all start can also be run by hand. `--path game-client` is assumed below.

| what | command |
|------|---------|
| unit tests | `godot --headless -s res://tests/run_unit.gd` |
| bot playtest | `godot --headless --fixed-fps 60 -s res://tests/run_smoke.gd -- --mode=sprint --runs=3` |
| two-player session | one copy with `-s res://tests/run_net.gd -- --role=host`, one with `--role=join` |
| three or four players | the same, with `--players=3` (or 4) on the host and that many joining copies |
| two-player session through the menu | `-s res://tests/run_lobby.gd -- --role=host`, then `--role=join --code=<the code it prints>` |
| controller session | `godot --headless --fixed-fps 60 -s res://tests/run_pad.gd -- --style=playstation` |
| the training room | `godot --headless --fixed-fps 60 -s res://tests/run_training.gd` (takes the lesson, then tries every weapon, upgrade, mutation and enemy) |
| audio render check | `godot --headless -s res://tests/run_audio.gd -- --out=some/dir` |
| screenshots of the fights | `godot -s res://tests/run_shots.gd -- --out=some/dir` |
| screenshots of every screen | `godot -s res://tests/run_screens.gd -- --out=some/dir` (`--language=fr` for the french ones) |
| text nobody translated, and buttons the arrow keys do not get to | `godot --headless -s res://tests/run_screens.gd -- --check` |

the bot plays real runs through the same input and menus a player uses: it aims, moves, dashes, slides, picks rewards, rerolls, shops, chooses paths and restarts. options cover mode, difficulty, seed, ascension, loadout, skill level and whether it can die. it can also be told to start with chosen upgrades (`--upgrades=all`), to put a room condition on every fight (`--condition=all`) or to build every room in one layout (`--layout=spires`), so one run can exercise a whole system. each script documents its own options at the top.

with `--trace` every dice roll comes from `--seed`, and the bot prints a checksum of the fight after each room. two runs of the same code print the same lines, which is how `same.sh` shows that moving code about changed nothing (by hand, start both from an empty save: unlocks change the fight).

the network session has options to lose a connection, crash or leave in the middle of a run, on either side, and says at the end what the player was told.

the controller session needs no controller: it feeds the game the events a pad would send and checks that the player moved, turned, jumped, dashed, paused, picked a card and went on to the next room, and that aim assist turns the view toward an enemy.

point `APPDATA` (or the platform equivalent) at a scratch directory when running these so they never touch a real save.

---

## backend (optional)

a go service with one SQLite file. it relays online games by room code, looks after players' names, and keeps the leaderboards.

```bash
cd backend
go run ./cmd     # listens on :8080 and keeps its data in rush-fracture.db
```

it needs go and nothing else: no c compiler, no other server. settings come from the environment, and `.env.example` explains each one. a value that makes no sense stops the server instead of being guessed at.

or in a container, which holds that one program and nothing else (no shell, not root, a read-only disk apart from its data):

```bash
cp .env.example .env     # look through it first
docker compose up --build -d
```

either way it speaks plain http. before letting anyone in from outside, put something that speaks https in front, since names are proven with a secret that travels in the request. compose only publishes the port on the machine itself for that reason. with [caddy](https://caddyserver.com) it takes two lines, and `TRUSTED_PROXIES=172.16.0.0/12` in `.env` so that the server sees who is really calling:

```
play.example.org {
	reverse_proxy 127.0.0.1:8080
}
```

**shipping with a server.** whoever builds the game can bake in their server under project settings, `rush_fracture/online/default_server` (and `default_key`); players can still type their own under settings, online. with neither, the game is fully offline and online play falls back to the local network.

**names.** the first player to ask for a name gets it, with a secret the server only keeps a hash of. from then on nobody else can play under that name, or under one that reads the same (`Rook`, `r_ook` and `R00K` are one name). a name whose owner never finishes a run is free again after 90 days. `go run ./cmd -remove-player "name"` takes a player off the server with all their scores.

**scores.** the game never sends one. it says when a run starts and gets a token that is good for that run only; then it reports each room as it is cleared, and the end. the server knows the map of every mode and works the score out itself. it turns a run away, for good, when a room comes out of order or does not belong on that floor, was cleared faster than its enemies can appear, held more kills than fit into the time, or when more time has gone by in the game than on the server's own clock.

what that **cannot** prove: that somebody played it. the game's code is in this repository, so a changed copy can report a run that never happened, as long as it looks like a real one and takes as long as one. the difficulty, the ascension tier and the number of players are the game's word too. it is a board for people who mostly play fair, not one to give prizes on. runs from before any of this was checked stay on the board and are marked.

**a database from the first version** is copied to `<file>.v1` and moved over the first time the new server opens it. players and finished runs come along.

| method | path | purpose |
|--------|------|---------|
| GET | /health | is it up, and can it reach its data |
| POST | /api/players | claim a name, and get the secret that proves it |
| GET, PATCH, DELETE | /api/me | the player's own name: read it, change it, or remove it with every score |
| POST | /api/runs | start a run, and get its token |
| POST | /api/runs/rooms | report a cleared room |
| POST | /api/runs/finish | report the end; answers with the score and where it stands |
| GET | /api/leaderboard?mode=sprint&limit=20 | each player's best run, best first: per mode, per day for the daily, and apart for runs played together (`team=1`) |
| GET | /api/rooms | online games anyone may join |
| GET | /relay | websocket relay for online play (the protocol is described in `internal/relay/protocol.go`) |

a player's secret or a run's token goes in an `Authorization: Bearer` header. on a server with an `API_KEY`, every route except `/health` also wants that key in `X-API-Key`; it keeps strangers off a private server and says nothing about who a player is. requests are limited per address before anything else is looked at, bodies are 4 KB at most, and the log holds no addresses, names or tokens.

the relay gives an address 24 connections and 8 rooms, a room 5 seats, its host about 1 MB a second and each of the others 128 KB, which is many times what a game sends. a room code can be guessed at 10 times a minute, and there are a billion of them. a player whose connection breaks keeps their seat for 45 seconds, and what they missed is sent again when they are back.

---

## how the code is laid out

```
rush-fracture/
  game-client/
    scenes/            main menu, the run scene, the player
    scripts/           game_manager.gd: wires the run together
    systems/
      core/            stats, damage, layers, shared registry, effects
      player/          movement, camera, input, aim assist
      combat/          weapons, projectiles, damage, combo, game feel
      enemy/           base classes, 14 enemy types, 7 bosses
      rooms/           arena builder, layouts, biomes, conditions, fields, speed strips, waves, hazards, pickups
      run/             run structure, modes, difficulty
      upgrades/ mutations/ fracture/
      progression/     profile, shards, unlocks, achievements
      network/ modes/  sessions, the relay, spawning, versus rules
      online/          the server: names, reporting runs, boards
      training/        the training room, its bench and the first lesson
      audio/           effect and music synthesis
      ui/              hud, menus, cards, icons
    tests/             bot, unit tests, network and audio checks
    assets/models/     generated GLB models
  concept-models/      the code that builds the models
  backend/             optional go service
```

a few rules the code follows:

- no autoloads. the run scene's systems register themselves in a small static registry (`Game`), and every lookup copes with a system being absent.
- every number that an upgrade can change is a `StatBlock` value with named modifiers, so effects stack and are removed exactly.
- all player damage goes through one function (`Combat.deal`), which is where crits, weak points, on-hit effects and kill credit are decided.
- enemies are built from a table of definitions, bosses from timed attack sequences.
- in multiplayer the host believes very little: a client's hits are budgeted, the statuses it may apply are listed with a ceiling each, and messages about an enemy go through the room so one that has just died is ignored.
- strict typing throughout, and signals between systems instead of polling.

---

## known limitations

- balance has only been tuned against a bot; no structured playtest with people yet
- sound is synthesised at runtime and has not been through real sound design
- no store assets (trailer, capsule art)
- online play needs someone to run the backend (it carries the relay). strangers find each other through a list of open rooms, there is no matchmaking. there is no host migration either: when the host leaves for good, the room ends
- controller support is checked with simulated input, not yet with a physical xbox or playstation pad in someone's hands; aim assist strength is a first guess
- the french has not been read by a native speaker yet, and the colours for colour-blind players are checked against a simulation of their eyes, not by somebody who has them
- windows and macos builds are unsigned; the windows and linux exports have been built and the windows one started, the macos one has not been tried
- the server refuses runs that could not have happened, but it cannot prove that somebody played one (see "backend")
- in a duel the host's own hits land a round trip sooner than a client's

---

## notes

this started as a learning exercise and grew into a complete game. the goal was to build something real, learn godot and multiplayer networking along the way, and keep it enjoyable to work on.
