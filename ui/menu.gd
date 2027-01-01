extends RefCounted
# What this game puts into the shared menu (menu/): entries, settings rows, the end screen and the leaderboard line.
const L = preload("res://ui/look.gd")
const D = preload("res://rules/data.gd")
const General = preload("res://bot/general.gd")
const Replay = preload("res://rules/replay.gd")
const Menu = preload("res://menu/menu.gd")
const Row = preload("res://menu/row.gd")
const S = preload("res://menu/style.gd")

const Assets := preload("res://ui/assets.gd")
const ABOUT := ["Builds and defends, never attacks. Good for a first look.", "Slow, one thing at a time, no attack before 6:30.", "Scouts, takes villages, attacks when it feels stronger.", "Quick, answers your army, raids. No extra money on any level."]

var main: Node
var menu: Menu


func setup(m: Node, shared: Menu) -> void:
	main = m
	menu = shared
	menu.game = {
		"title": Array(L.TITLE.to_upper().split(" ")),
		"version": L.VERSION,
		"art": _art,
		"in_match": func() -> bool: return main.playing,
		"multiplayer": true,
		"can_continue": func() -> bool: return main.held or main.stored.size() > 0,
		"continue": main.resume_held,
		"play_hint": "Two armies, five villages, one keep to break",
		"play": _play_rows,
		"pause": _pause_rows,
		"resume": main.resume,
		"restart": main.restart,
		"main_menu": main.to_main,
		"game_rows": _game_rows,
		"general_rows": _general_rows,
		"controls": _controls,
		"check_code": _check_code,
		"watch": _watch,
		"entry_text": _entry_text,
		"themes": L.THEMES,
		"theme": main.theme,
		"set_theme": main.set_theme,
		"empty_board": "NO ENTRY YET. PLAY A MATCH TO ITS END.",
		"audio": true,
		"music": false,
		"wipe": main.wipe,
		"cloud": {"id": "clashing-shadows", "slots": main.cloud_slots, "busy": func() -> bool: return main.playing or main.held,
			"reload": main.cloud_reload, "score": func(e: Dictionary) -> Dictionary: return {} if e.get("tuned", false) else {"filters": {"army": str(e.get("army", "")), "difficulty": str(e.get("diff", ""))}},
			"filters": [["army", "ARMY"], ["difficulty", "STRENGTH"]]},
	}


# ---------------------------------------------------------------- the play page

func _play_rows(_m: Menu) -> Callable:
	var o: Dictionary = main.opt
	var armies := []
	var about := []
	for k in L.ARMY.size():
		armies.append(str(L.ARMY[k].name[0]).to_upper())
		about.append(L.ARMY[k].line)
	var colours := L.TEAM_NAMES.map(func(x: String) -> String: return x.to_upper())
	var at := {}
	for side in [["YOUR", "army", "color"], ["ENEMY", "foe", "foe_color"]]:
		at[side[1]] = _opt_choice(side[0] + " ARMY", side[1], armies, about)
		at[side[2]] = _opt_choice(side[0] + " COLOUR", side[2], colours, "")
	var n := menu.items.size()
	var s := menu.choice("STRENGTH", General.LEVELS.map(func(x: Dictionary) -> String: return str(x.name).to_upper()), o.level, func() -> void:
		o.level = menu.items[n].index, ABOUT)
	s.index = o.level
	return func() -> void: main.ask_drop(main.new_match)


func _opt_choice(text: String, key: String, values: Array, hint: Variant) -> Row:
	var n := menu.items.size()
	return menu.choice(text, values, main.opt[key], func() -> void:
		var was: int = main.opt[key]
		main.opt[key] = menu.items[n].index
		if key == "color" or key == "foe_color":      # never the same colour twice
			var other := "foe_color" if key == "color" else "color"
			if main.opt[other] == main.opt[key]:
				main.opt[other] = was
				var row: Row = menu.items[n + (2 if key == "color" else -2)]
				row.index = was
				row.queue_redraw(), hint)


# ---------------------------------------------------------------- pause, settings

func _pause_rows(_m: Menu) -> void:
	if main.film.is_empty():
		menu.add(Row.BUTTON, "SURRENDER", func() -> void:
			menu.confirm("SURRENDER?", "The match ends as a defeat.", main.surrender, menu.show_pause), "", S.DANGER)


func _game_rows(_m: Menu) -> void:
	var n := menu.items.size()
	menu.choice("SCROLL AT EDGE", ["OFF", "ON"], int(main.set_.edge), func() -> void:
		main.set_.edge = menu.items[n].index == 1
		main.save_settings(), "With a mouse: the view moves when the pointer touches the edge.")


func _general_rows(_m: Menu) -> void:
	if main.match_:                                  # nothing that stops or changes a match with others
		menu.items[-1].dead = true                   # RESTART
	menu.add(Row.BUTTON, "TUNING SLIDERS", func() -> void: main.show_tuning(func() -> void: menu.show_settings(main.settings_back(), 3))).dead = main.match_ != null
	menu.add(Row.BUTTON, "TIMES", func() -> void:
		main.toggle_times()
		menu.say("TIMES " + ("ON" if main.hud.times_on else "OFF")), "Frames per second and the time of one step, shown in a match.")
	menu.add(Row.BUTTON, "ASSET SHEET", func() -> void: main.show_sheet(func() -> void: menu.show_settings(main.settings_back(), 3)), "Every picture of the game on one page").dead = main.match_ != null


func _controls() -> Array:
	if main.touch.enabled:
		return ["TAP your troops to choose them, tap the ground or an enemy to send them.", "DRAG moves the map, two fingers zoom. Hold, then drag, chooses a group (or BOX).",
			"A building: tap the place, tap it again to build.", "Buttons at the bottom right: build, train, stances, the power of your army. Hold one to read what it does.",
			"ARMY, IDLE, NEXT, GROUPS and X are at the left; MENU at the top right."]
	return ["LEFT BUTTON  choose, drag a box, twice: all of a kind.   RIGHT BUTTON  move, attack, gather, rally point.",
		"Q W E R / A S D F / Z X C V  the buttons at the bottom right.   A + click  attack-move.   S stop, D stand, F stance.",
		"CTRL + 1 to 9, or G then 1 to 9: set a group. 1 to 9 calls it, twice jumps there.   SHIFT  add, queue, train five.",
		"Arrows, edge, middle button, wheel: the view.   SPACE alarm.   . idle builder.   TAB next building.   F2 whole army.",
		"ESC pause.   H help.   F1 tuning.   F3 times.   F11 full screen."]


# ---------------------------------------------------------------- recordings and leaderboard

func _check_code(text: String) -> Dictionary:
	if main.match_:
		return {"err": "NOT IN A MATCH WITH OTHERS"}
	var d := Replay.read(text)
	if d.is_empty():
		if text == "":
			return {"err": "NOTHING TO PASTE"}
		return {"err": "THIS CODE CANNOT BE READ (OTHER RULES VERSION?)" if text.begins_with("CSH") else "NOT A %s CODE" % L.TITLE.to_upper()}
	return {"label": "%s AGAINST %s, %s" % [str(L.ARMY[int(d.armies[0])].name[0]).to_upper(), str(L.ARMY[int(d.armies[1])].name[0]).to_upper(), L.clock(int(d.steps))]}


func _watch(text: String) -> void:
	var d := Replay.read(text)
	if not d.is_empty():
		main.ask_drop(main.watch.bind(d))


func _entry_text(e: Dictionary) -> String:
	return "%s, %s, %s%s" % [str(e.get("army", "")).to_upper(), str(e.get("diff", "")).to_upper(), "WON" if e.get("won", false) else "LOST",
		", TUNED" if e.get("tuned", false) else ""]


# ---------------------------------------------------------------- pictures behind the pages

func _art(ci: CanvasItem, on: String) -> void:
	if on == "main":
		_keeps(ci)
	elif on == "end":
		_end(ci)


## two keeps facing each other
func _keeps(ci: CanvasItem) -> void:
	for k in 2:
		var s := 1.0 if k == 0 else -1.0
		var o := Vector2(1130.0 if k == 0 else 1680.0, 1080.0)
		var team: Color = L.TEAMS[k]
		for q in 4:
			var w := 270.0 - q * 54.0
			var top := o.y - 130.0 - q * 135.0
			ci.draw_rect(Rect2(o.x - w * 0.62, top, w * 1.24, 135), Color(S.BG2, 0.85))
			var e := 32.0 if k == 0 else 48.0
			var tip := 6.0 if k == 0 else -18.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(o.x - w * 0.8 - e, top + tip), Vector2(o.x - w * 0.5, top - 48), Vector2(o.x + w * 0.5, top - 48),
				Vector2(o.x + w * 0.8 + e, top + tip), Vector2(o.x + w * 0.7, top + 17), Vector2(o.x - w * 0.7, top + 17)]), Color(S.BG2.lerp(team, 0.12), 0.95))
			ci.draw_line(Vector2(o.x - w * 0.7, top + 19), Vector2(o.x + w * 0.7, top + 19), Color(team, 0.45), 4.0)
		ci.draw_line(Vector2(o.x, o.y - 620), Vector2(o.x, o.y - 720), Color(S.MUTED, 0.5), 4.0)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(o.x, o.y - 720), Vector2(o.x + s * 88, o.y - 700), Vector2(o.x, o.y - 668)]), Color(team, 0.75))


# The result and the match as two curves: what the squads were worth, and what came in every minute.
func _end(ci: CanvasItem) -> void:
	var result: Dictionary = main.result
	if result.is_empty():
		return
	var win: bool = result.win
	S.panel(ci, Rect2(260, 24, 1400, 756), Color(S.BG2, 0.92), Color(S.OK if win else S.DANGER, 0.8), 3.0, 30.0)
	S.text(ci, Vector2(960, 110), result.title, 76, S.OK if win else S.DANGER, 1)
	S.text(ci, Vector2(960, 156), result.how + "  " + result.time, 28, S.TEXT, 1)
	var me: int = result.me
	var h: Array = result.history
	var col: Array = result.teams
	var who := ["YOU", "ENEMY"] if me == 0 else ["ENEMY", "YOU"]
	var k := 0
	for q in [["KOKU EARNED", result.earned], ["VALUE LOST", result.lost], ["VILLAGES AT THE END", result.villages]]:
		var x := 330.0 + k * 430.0
		k += 1
		S.text(ci, Vector2(x, 208), q[0], 24, S.MUTED)
		S.text(ci, Vector2(x, 250), str(q[1][me]), 36, col[me])
		S.text(ci, Vector2(x + 180, 250), str(q[1][1 - me]), 36, col[1 - me])
	if h.size() < 2:
		S.text(ci, Vector2(960, 500), "TOO SHORT FOR A TIMELINE", 28, S.MUTED, 1)
		return
	var end: float = h[-1][0]
	for part in 2:
		var b := Rect2(380, 310 + part * 250, 1140, 180)
		S.text(ci, b.position + Vector2(-70, -12), ["WORTH OF THE SQUADS", "KOKU A MINUTE"][part], 24, S.TEXT)
		var top := 100.0
		var lines := [[], []]
		for side in 2:
			for i in h.size():
				var v: float = h[i][2 + side * 2]
				if part == 1:
					var from: int = maxi(0, i - 3)
					v = (h[i][1 + side * 2] - h[from][1 + side * 2]) * 1200.0 / (h[i][0] - h[from][0]) if i > from else 0.0
				lines[side].append(v)
				top = maxf(top, v)
		var steps := [50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000]
		var tick: float = steps[clampi(steps.bsearch(int(top / 3.0)), 0, 8)]
		var g := 0.0
		while g <= top:
			var gy := b.end.y - g / top * b.size.y
			ci.draw_line(Vector2(b.position.x, gy), Vector2(b.end.x, gy), Color(1, 1, 1, 0.10), 1.0)
			S.text(ci, Vector2(b.position.x - 10, gy + 7), str(int(g)), 20, S.MUTED, 2)
			g += tick
		var minute := 1200.0 * (1 if end < 9600 else 2 if end < 21600 else 5)
		var m := minute
		while m <= end:
			var gx := b.position.x + m / end * b.size.x
			ci.draw_line(Vector2(gx, b.position.y), Vector2(gx, b.end.y), Color(1, 1, 1, 0.06), 1.0)
			S.text(ci, Vector2(gx, b.end.y + 24), L.clock(int(m)), 20, S.MUTED, 1)
			m += minute
		var ends := [0.0, 0.0]
		for side in [1 - me, me]:
			var p := PackedVector2Array()
			for i in h.size():
				p.append(Vector2(b.position.x + h[i][0] / end * b.size.x, b.end.y - lines[side][i] / top * b.size.y))
			ci.draw_polyline(p, col[side], 4.0, true)
			ends[side] = p[-1].y
		if absf(ends[0] - ends[1]) < 26.0:              # the names at the ends must not touch
			var up := 0 if ends[0] < ends[1] else 1
			var middle: float = (ends[0] + ends[1]) * 0.5
			ends[up] = middle - 13.0
			ends[1 - up] = middle + 13.0
		for side in 2:
			S.text(ci, Vector2(b.end.x + 14, ends[side] + 8), who[side], 22, col[side])
