extends RefCounted
# All numbers of the game. Distances in tiles, times in seconds, money in koku.
# A unit is a squad: its figures share the health, and damage falls with the figures left.
# A new army is a new entry in UNITS and ARMIES, no new code.

# The rules version and the mark of its recordings: both go up when the rules change.
const VERSION := "0.1"
const CODE := "CSH1"

const HZ := 20
const START_KOKU := 2700.0
const START_BUILDERS := 2
const POP := 100
const KEEP_PER_MIN := 100.0  # the keep collects a little by itself, so nobody is ever stuck without koku
const DOWN := 0.25            # share of a building's price paid when it is placed, the rest flows while it is built
const PER_STORE := 6          # porters that can load at one storehouse at the same time
const GRANARY_REACH := 13.0   # a granary serves storehouses up to this far away
const VILLAGE_PER_MIN := 120.0
const VILLAGE_RADIUS := 4.5
const VILLAGE_TAKE := 25.0
const MANDATE_NEED := 3
const MANDATE_SEC := 600.0
const HONOUR_POINT := 2500.0
const HEAL_WAIT := 10.0
const HEAL_RATE := 0.015      # share of the full health a second near a granary
const HEAL_REACH := 9.0
const MAX_QUEUE := 8

# armour: light foot, armoured foot, riders, vehicles, buildings, flyers
const ARMOUR := ["L", "H", "M", "V", "B", "A"]
const DMG := {
	"pike":   [1.0, 0.8, 2.2, 0.8, 0.4, 0.0],
	"blade":  [1.4, 1.0, 0.9, 0.6, 0.5, 0.0],
	"arrow":  [1.1, 0.6, 0.9, 0.35, 0.15, 2.0],
	"bolt":   [1.0, 0.9, 1.0, 0.45, 0.15, 1.8],
	"bullet": [0.8, 1.9, 1.0, 2.2, 0.4, 0.6],
	"flame":  [1.1, 1.5, 1.2, 1.9, 0.9, 0.0],
	"lance":  [1.6, 0.9, 1.0, 0.9, 0.35, 0.0],
	"shot":   [1.3, 1.1, 1.0, 0.8, 0.7, 0.6],
	"rocket": [1.5, 0.9, 1.1, 0.5, 0.5, 0.0],
	"shell":  [1.0, 0.9, 0.7, 2.0, 2.5, 0.0],
	"bomb":   [0.5, 0.5, 0.6, 2.0, 1.5, 0.0],
	"fire":   [1.4, 0.8, 0.9, 1.0, 1.3, 0.0],
	"keep":   [1.0, 1.0, 1.0, 1.0, 0.5, 1.0],
}

# line: 0 stands in front, 4 at the back. delay: the shot flies and can be dodged. splash: radius of the hit.
const UNITS := {
	"porter":  {"role": "porter", "from": "granary", "cost": 300, "time": 12, "figs": 1, "hp": 160, "speed": 2.6, "arm": "L", "rad": 0.5, "sight": 6, "line": 9},
	"builder": {"role": "builder", "from": "keep", "cost": 300, "time": 15, "figs": 1, "hp": 260, "speed": 2.8, "arm": "L", "rad": 0.5, "sight": 7, "line": 9},

	"ja_spear":   {"role": "spear", "from": "dojo", "cost": 200, "time": 12, "figs": 5, "hp": 500, "dmg": 40, "cd": 1.0, "range": 1.4, "speed": 2.4, "type": "pike", "arm": "L", "rad": 0.75, "pop": 1, "line": 0},
	"ja_archer":  {"role": "archer", "from": "dojo", "cost": 250, "time": 14, "figs": 5, "hp": 300, "dmg": 50, "cd": 1.5, "range": 8.0, "speed": 2.5, "type": "arrow", "arm": "L", "rad": 0.75, "pop": 1, "line": 3},
	"ja_gunner":  {"role": "gunner", "from": "dojo", "cost": 350, "time": 18, "figs": 5, "hp": 425, "dmg": 160, "cd": 3.2, "range": 7.0, "speed": 2.3, "type": "bullet", "arm": "L", "rad": 0.75, "pop": 2, "line": 2},
	"ja_elite":   {"role": "elite", "own": true, "from": "dojo", "needs": "yard", "cost": 450, "time": 22, "figs": 5, "hp": 880, "dmg": 79, "cd": 0.9, "range": 1.0, "speed": 2.8, "type": "blade", "arm": "H", "rad": 0.75, "pop": 2, "line": 0},
	"ja_rider":   {"role": "rider", "from": "yard", "cost": 600, "time": 22, "figs": 3, "hp": 860, "dmg": 100, "cd": 1.0, "range": 1.2, "speed": 4.6, "type": "lance", "arm": "M", "rad": 0.95, "pop": 3, "charge": 2.0, "line": 1},
	"ja_wagon":   {"role": "wagon", "own": true, "from": "yard", "cost": 900, "time": 30, "figs": 1, "hp": 1950, "dmg": 90, "cd": 1.0, "range": 6.0, "speed": 1.9, "type": "shot", "arm": "V", "rad": 1.1, "pop": 4, "line": 1},
	"ja_cannon":  {"role": "cannon", "from": "yard", "needs": "council", "cost": 1000, "time": 32, "figs": 1, "hp": 500, "dmg": 345, "cd": 5.0, "range": 14.0, "min": 4.0, "speed": 1.5, "type": "shell", "arm": "V", "rad": 1.0, "pop": 4, "splash": 1.6, "delay": 0.7, "line": 4},
	"ja_flyer":   {"role": "flyer", "from": "sky", "cost": 900, "time": 28, "figs": 1, "hp": 500, "dmg": 250, "cd": 1.2, "range": 2.0, "speed": 5.5, "type": "bomb", "arm": "A", "rad": 0.9, "pop": 4, "loads": 4, "rearm": 12, "line": 3},

	"dy_spear":   {"role": "spear", "from": "dojo", "cost": 180, "time": 11, "figs": 6, "hp": 584, "dmg": 34, "cd": 1.0, "range": 1.5, "speed": 2.2, "type": "pike", "arm": "L", "rad": 0.8, "pop": 1, "line": 0},
	"dy_archer":  {"role": "archer", "from": "dojo", "cost": 260, "time": 15, "figs": 5, "hp": 340, "dmg": 103, "cd": 2.6, "range": 7.0, "speed": 2.2, "type": "bolt", "arm": "L", "rad": 0.75, "pop": 1, "line": 3},
	"dy_gunner":  {"role": "gunner", "own": true, "from": "dojo", "cost": 300, "time": 16, "figs": 5, "hp": 520, "dmg": 76, "cd": 1.2, "range": 3.2, "speed": 2.4, "type": "flame", "arm": "L", "rad": 0.75, "pop": 2, "line": 1},
	"dy_elite":   {"role": "elite", "own": true, "from": "dojo", "needs": "yard", "cost": 480, "time": 24, "figs": 5, "hp": 1240, "dmg": 72, "cd": 1.1, "range": 1.1, "speed": 2.2, "type": "blade", "arm": "H", "rad": 0.8, "pop": 2, "line": 0},
	"dy_rider":   {"role": "rider", "from": "yard", "cost": 680, "time": 26, "figs": 3, "hp": 1250, "dmg": 120, "cd": 1.2, "range": 1.3, "speed": 3.8, "type": "lance", "arm": "M", "rad": 1.0, "pop": 3, "charge": 1.5, "line": 1},
	"dy_wagon":   {"role": "wagon", "own": true, "from": "yard", "cost": 850, "time": 30, "figs": 1, "hp": 900, "dmg": 174, "cd": 4.6, "range": 10.0, "min": 3.0, "speed": 1.8, "type": "rocket", "arm": "V", "rad": 1.1, "pop": 4, "splash": 2.4, "delay": 0.9, "line": 3},
	"dy_cannon":  {"role": "cannon", "from": "yard", "needs": "council", "cost": 1100, "time": 34, "figs": 1, "hp": 620, "dmg": 385, "cd": 6.5, "range": 15.0, "min": 5.0, "speed": 1.3, "type": "shell", "arm": "V", "rad": 1.05, "pop": 4, "splash": 1.9, "delay": 1.0, "line": 4},
	"dy_flyer":   {"role": "flyer", "from": "sky", "cost": 850, "time": 27, "figs": 1, "hp": 430, "dmg": 205, "cd": 1.4, "range": 2.0, "speed": 5.8, "type": "fire", "arm": "A", "rad": 0.9, "pop": 4, "loads": 3, "rearm": 11, "splash": 1.9, "line": 3},
}

# fire: charcoal or fusion power made (+) or needed (-). size: footprint in tiles.
const BUILDINGS := {
	"keep":    {"cost": 0, "time": 60, "hp": 10000, "fire": 0, "size": 5, "sight": 12, "dmg": 70, "cd": 1.0, "range": 9.0, "type": "keep"},
	"kiln":    {"cost": 300, "time": 25, "hp": 2000, "fire": 10, "size": 3, "sight": 7},
	"granary": {"cost": 600, "time": 40, "hp": 3000, "fire": 0, "size": 4, "sight": 9, "porters": 2},
	"dojo":    {"cost": 400, "time": 25, "hp": 3200, "fire": 0, "size": 4, "sight": 9},
	"yard":    {"cost": 900, "time": 50, "hp": 4200, "fire": -3, "size": 5, "sight": 9, "needs": "granary"},
	"sky":     {"cost": 1000, "time": 30, "hp": 2800, "fire": -2, "size": 5, "sight": 9, "needs": "granary"},
	"council": {"cost": 2000, "time": 45, "hp": 3600, "fire": -3, "size": 4, "sight": 9, "needs": "yard"},
	"gun":     {"cost": 600, "time": 20, "hp": 1500, "fire": -2, "size": 2, "sight": 10, "dmg": 120, "cd": 2.0, "range": 9.0, "type": "bullet"},
	"bow":     {"cost": 500, "time": 18, "hp": 1200, "fire": -1, "size": 2, "sight": 10, "dmg": 60, "cd": 1.0, "range": 9.0, "type": "arrow"},
}
const BUILD_ORDER := ["granary", "dojo", "kiln", "yard", "sky", "council", "gun", "bow"]

# gift "first": the first blow after a pause of `after` seconds counts `first` times.
# gift "close": a squad with at least `near` friends within `reach` takes only `close` of the damage.
# power: a circle. hurt: damage each half second. heal: share of the health at once. guard: damage factor for `secs`.
const ARMIES := [
	{"key": "samurai", "units": ["ja_spear", "ja_archer", "ja_gunner", "ja_elite", "ja_rider", "ja_wagon", "ja_cannon", "ja_flyer"],
		"gift": {"first": 1.5, "after": 8.0},
		"power": {"radius": 4.5, "secs": 4.0, "hurt": 60.0, "wait": 240.0}},
	{"key": "dynasty", "units": ["dy_spear", "dy_archer", "dy_gunner", "dy_elite", "dy_rider", "dy_wagon", "dy_cannon", "dy_flyer"],
		"gift": {"close": 0.9, "near": 2, "reach": 3.5},
		"power": {"radius": 6.0, "secs": 12.0, "heal": 0.35, "guard": 0.7, "wait": 240.0}},
]
