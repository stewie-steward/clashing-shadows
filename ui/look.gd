extends RefCounted
# Names, colours and short texts. A look (0 medieval, 1 future) changes only what is in this file and the drawings, never a rule.
const TITLE := "Clashing Shadows"
const VERSION := preload("res://rules/data.gd").VERSION
const LOOKS := ["Medieval", "Future"]
# what the player picks as THEME: a look, drawn in code or from painted pictures (ui/painted.gd)
const THEMES := ["FUTURE SAMURAI", "COMIC", "RETRO", "MEDIEVAL"]
const THEME_LOOK := [1, 1, 1, 0]
const THEME_ART := ["painted", "comic", "", ""]      # the folder under art/, "" for drawn in code

const C := {
	"bg0": Color("0c3a44"), "bg1": Color("06222a"), "bg2": Color("020c10"), "text": Color("e6fffd"), "muted": Color("7fb8bd"),
	"accent": Color("5ff3ff"), "panel": Color("0d3c47"), "line": Color("2fd0e0"), "danger": Color("ff6a6a"), "ok": Color("7dffcf"),
	"koku": Color("ffd76a"), "fire": Color("ff9d4a"), "honour": Color("d9a8ff"),
}
const TEAMS := [Color("37a6ff"), Color("ff4b3e"), Color("35d07f"), Color("ffc23a"), Color("b978ff"), Color("ff8ac2"), Color("f2f2f2"), Color("ff8a2a")]
const TEAM_NAMES := ["Azure", "Crimson", "Jade", "Gold", "Violet", "Cherry", "White", "Amber"]

const ARMY := [
	{"name": ["Samurai", "Samurai"], "line": "Few and fast: strike first, strike hard, and be gone before the answer comes.",
		"gift": "First strike: after 8 seconds without fighting, the first blow of a squad counts 1.5 times.",
		"power": ["Arrow storm", "Plasma rain"], "power_text": "Hurts every enemy squad in a circle for four seconds. Every 4:00."},
	{"name": ["Dragon Dynasty", "Dragon Dynasty"], "line": "Many and steady: a wall that burns whatever comes near and grows stronger the closer it stands.",
		"gift": "Closed ranks: a squad with two friends close by takes 10% less damage.",
		"power": ["War drums", "Mandate signal"], "power_text": "Heals your squads in a circle by a third and protects them for 12 seconds. Every 4:00."},
]

# [medieval, future, what it is for]
const NAMES := {
	"ja_porter": ["Rice porter", "Carrier drone", "Brings koku from a storehouse to the granary."],
	"dy_porter": ["Rice porter", "Carrier drone", "Brings koku from a storehouse to the granary."],
	"ja_builder": ["Carpenter", "Builder frame", "Builds and repairs."],
	"dy_builder": ["Master builder", "Builder frame", "Builds and repairs."],
	"ja_spear": ["Ashigaru spearmen", "Pike troopers", "Cheap line of long spears. Stops riders."],
	"ja_archer": ["Ashigaru archers", "Plasma bows", "Long range, the answer to flyers. Keep them behind spears."],
	"ja_gunner": ["Matchlock gunners", "Rail rifles", "Slow, heavy volleys. Break armour and wagons."],
	"ja_elite": ["Samurai", "Plasma katana samurai", "Fast swordsmen in armour. Their first blow decides."],
	"ja_rider": ["Mounted samurai", "Steel lancers", "Very fast, double damage in the charge. Hunts gunners and archers."],
	"ja_wagon": ["War wagon", "Tetsu-O tank", "Rolling fort. Holds the line against foot."],
	"ja_cannon": ["Ozutsu cannon", "Tetsuryu railgun", "Breaks buildings and turrets from far away."],
	"ja_flyer": ["War kite", "Hayate gunship", "Drops heavy bombs on wagons and cannon, then returns."],
	"dy_spear": ["Halberdiers", "Jade pikes", "Large, cheap line of halberds. Stops riders."],
	"dy_archer": ["Crossbowmen", "Coil crossbows", "Slow, hard bolts that also hurt armour."],
	"dy_gunner": ["Fire lancers", "Flame lancers", "Burn armour and wagons, but must come close."],
	"dy_elite": ["Imperial guard", "Jade Legion", "Slow, and very hard to kill. Holds a place."],
	"dy_rider": ["Iron cavalry", "Phoenix riders", "Armoured riders. Slower, but they stay in the fight."],
	"dy_wagon": ["Rocket wagon", "Heavenly arsenal", "Salvos that tear up light foot in a wide circle."],
	"dy_cannon": ["Great general cannon", "Dragon siege gun", "The longest reach of all. Very slow."],
	"dy_flyer": ["Fire crows", "Phoenix drones", "Fire on groups of foot soldiers, then they return."],
	"ja_keep": ["Keep", "Citadel", "Your heart. If it falls, the match is lost."],
	"dy_keep": ["Imperial palace", "Celestial palace", "Your heart. If it falls, the match is lost."],
	"ja_kiln": ["Charcoal kiln", "Fusion shrine", "Gives 10 fire. Without fire everything trains at half speed."],
	"dy_kiln": ["Coal furnace", "Fusion pagoda", "Gives 10 fire. Without fire everything trains at half speed."],
	"ja_granary": ["Granary", "Supply hall", "Next to a storehouse. Trains porters, heals squads nearby."],
	"dy_granary": ["Imperial granary", "Supply hall", "Next to a storehouse. Trains porters, heals squads nearby."],
	"ja_dojo": ["Dojo", "Dojo", "Trains foot squads."],
	"dy_dojo": ["Drill hall", "Legion hall", "Trains foot squads."],
	"ja_yard": ["War yard", "Foundry", "Trains riders, wagons and cannon."],
	"dy_yard": ["Arsenal", "Dragon foundry", "Trains riders, wagons and cannon."],
	"ja_sky": ["Kite field", "Sky court", "Launches and rearms flyers."],
	"dy_sky": ["Rocket terrace", "Phoenix roost", "Launches and rearms flyers."],
	"ja_council": ["War council", "War council", "Unlocks cannon."],
	"dy_council": ["Ministry of war", "Ministry of war", "Unlocks cannon."],
	"ja_gun": ["Matchlock turret", "Plasma turret", "Against wagons, samurai and other armour."],
	"dy_gun": ["Fire tower", "Flame spire", "Against wagons, samurai and other armour."],
	"ja_bow": ["Bow turret", "Sky lance turret", "Against flyers and light foot."],
	"dy_bow": ["Crossbow tower", "Bolt spire", "Against flyers and light foot."],
}
const SHORT := {"spear": "Spears", "archer": "Archers", "gunner": "Guns", "elite": "Elite", "rider": "Riders", "wagon": "Wagon", "cannon": "Cannon", "flyer": "Flyer", "porter": "Porter", "builder": "Builder"}
const PREFIX := ["ja", "dy"]

static func text(army: int, key: String, look: int) -> String:
	return NAMES[full(army, key)][look]

static func about(army: int, key: String) -> String:
	return NAMES[full(army, key)][2]

static func full(army: int, key: String) -> String:
	return key if NAMES.has(key) else PREFIX[army] + "_" + key

static func clock(steps: int) -> String:
	var s := steps / 20
	return "%d:%02d" % [s / 60, s % 60]
