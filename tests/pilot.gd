extends Node
# Drives the finished game without a person: real mouse and key events, pictures of the window, checks, exit code.
# rts.exe -- --pilot=tour --out=C:/some/folder        web: index.html?pilot=tour
const Teams = preload("res://tests/teams.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const General = preload("res://bot/general.gd")
const Lib = preload("res://tests/lib.gd")
const Replay = preload("res://rules/replay.gd")

var main: Node
var what := "tour"
var args: PackedStringArray = []
var out := ""
var failed: Array = []
var at := Vector2.ZERO

func opt(k: String, other := "") -> String:
	for a in args:
		if a.begins_with("--" + k + "="):
			return a.substr(k.length() + 3)
	return other

func note(s: String) -> void:
	print("PILOT ", s)

func check(ok: bool, s: String) -> void:
	note(("ok    " if ok else "FAIL  ") + s)
	if not ok:
		failed.append(s)

func _ready() -> void:
	out = opt("out")
	await wait(0.4)
	match what:
		"bench":
			for line in Lib.bench(int(opt("steps", "2400"))).split("\n"):
				note(line)
		"tour": await tour()
		"replay": replay()
		"watch": await watch()
		"strengths": await strengths()
		"bridge": await bridge()
		"pages": await pages()
		"touch": await touch()
		"shots": await shots()
		"teams": await teams()
	note("END %s" % ("no errors" if failed.is_empty() else "%d failed" % failed.size()))
	if not main.web:
		get_tree().quit(0 if failed.is_empty() else 1)

# teams&sides=8&level=2&minutes=30: computer sides only, nothing drawn. Says what a step costs on this device
func teams() -> void:
	var n := int(opt("sides", "8"))
	var level := int(opt("level", "2"))
	var s := Teams.new_sim(int(opt("seed", "3")), range(n).map(func(k: int) -> int: return k * int(opt("teams", str(n))) / n))
	var g := range(n).map(func(k: int) -> General: return General.new(s, k, level, 3))
	var us := PackedInt32Array()
	var th := PackedInt32Array()
	while s.t < int(opt("minutes", "30")) * 1200 and s.winner < 0:
		var until := Time.get_ticks_msec() + 100
		while Time.get_ticks_msec() < until:
			var a := Time.get_ticks_usec()
			for x: General in g:
				x.think()
			var b := Time.get_ticks_usec()
			s.step()
			us.append(Time.get_ticks_usec() - b)
			th.append(b - a)
			if s.t % 6000 == 0:
				note("%d min: step %s, thinking %s, units %d, out %d, %s" % [s.t / 1200, Teams.times(us), Teams.times(th), Array(s.count).reduce(func(p: int, q: int) -> int: return p + q, 0), n - Array(s.out).count(0), s.fingerprint()])
				us.clear()
				th.clear()
				break
		await get_tree().process_frame

func replay() -> void:                                # the recorded match must end the same on every machine
	var d := Replay.read(FileAccess.get_file_as_string("res://tests/match.txt"))
	var h := Replay.run(d) if d.size() else "no recording"
	note("fingerprint after %d steps: %s" % [int(d.get("steps", 0)), h])
	check(h == d.get("hash", ""), "the recorded match ends with the recorded fingerprint")

func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func shot(name_: String) -> void:
	await RenderingServer.frame_post_draw
	if out != "":
		get_viewport().get_texture().get_image().save_png(out.path_join(name_ + ".png"))
		note("picture " + name_)

# ---- input as the window would send it ---------------------------------------------------------
func move(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	e.global_position = p
	e.relative = p - at
	at = p
	Input.parse_input_event(e)
	await get_tree().process_frame

func button(p: Vector2, down: bool, which := MOUSE_BUTTON_LEFT, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = p
	e.global_position = p
	e.button_index = which
	e.pressed = down
	e.shift_pressed = shift
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame

func click(p: Vector2, which := MOUSE_BUTTON_LEFT, shift := false) -> void:
	await move(p)
	await button(p, true, which, shift)
	await button(p, false, which, shift)

func drag(a: Vector2, b: Vector2) -> void:
	await move(a)
	await button(a, true)
	for k in 6:
		await move(a.lerp(b, (k + 1) / 6.0))
	await button(b, false)

func key(k: Key, ctrl := false, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = down
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame

func tile(x: float, y: float) -> Vector2:
	return main.world.to_screen(Vector2(x, y))

func on_map(x: float, y: float) -> Vector2:
	var r: Rect2 = main.hud.map_rect
	return r.position + Vector2(x, y) * r.size.x / 160.0

func until(f: Callable, sec: float) -> bool:           # seconds of the match
	var from: int = main.sim.t
	while not f.call():
		if main.sim.t - from > sec * 20.0 or main.sim.winner >= 0:
			return false
		await get_tree().process_frame
	return true

func units(role: int, side := 0) -> Array:
	var l: Array = []
	var s: Sim = main.sim
	for i in s.n_units:
		if s.alive[i] == 1 and s.side[i] == side and Sim.t_role[s.type[i]] == role:
			l.append(i)
	return l

func building(k: String, side := 0) -> int:
	var s: Sim = main.sim
	for i in range(Sim.UMAX, Sim.UMAX + s.n_builds):
		if s.alive[i] == 1 and s.side[i] == side and Sim.keys[s.type[i]] == k:
			return i
	return -1

func place_for(k: String, x: float, y: float) -> Vector2:     # a free place near a point, as an eye would find it
	var s: Sim = main.sim
	var ty: int = Sim.tid[k]
	var z: int = Sim.ty_def[ty].size
	for r in range(0, 16):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r and s.can_place(0, ty, int(x) + dx, int(y) + dy) == "" and not main.hud.covers(tile(int(x) + dx + z * 0.5, int(y) + dy + z * 0.5)):
					return Vector2(int(x) + dx + z * 0.5, int(y) + dy + z * 0.5)
	return Vector2(-1, -1)

func build(slot: Key, k: String, x: float, y: float) -> bool:
	var b := units(2)
	if b.is_empty():
		return false
	main.world.cam = Vector2(x, y)
	await wait(0.1)
	await key(KEY_PERIOD)                           # the next builder without work
	if main.sel.size() != 1:
		await key(KEY_ESCAPE)
		main._select([b[0]])
	main.world.cam = Vector2(x, y)
	await wait(0.1)
	await key(slot)
	var p := place_for(k, x, y)
	if p.x < 0.0:
		return false
	await move(tile(p.x, p.y))
	await wait(0.1)
	var before: int = main.sim.n_builds
	await click(tile(p.x, p.y))
	await until(func() -> bool: return main.sim.n_builds > before, 2.0)
	return main.sim.n_builds > before

# ---- the shared menu --------------------------------------------------------------------------
# the line of the open menu page that starts with this text, or null
func line(text: String) -> Control:
	for i in main.menu.items:
		if i.text.begins_with(text) and i.kind != 3:
			return i
	return null

func centre(i: Control) -> Vector2:
	return i.get_global_transform_with_canvas() * (i.size * 0.5)

func choose(text: String) -> void:                     # with the keyboard
	var i := line(text)
	check(i != null and not i.dead, "there is a line %s" % text)
	if i:
		i.grab_focus()
		await key(KEY_ENTER)
		await wait(0.1)

func press(text: String) -> void:                      # with the mouse
	var i := line(text)
	check(i != null and not i.dead, "there is a line %s" % text)
	if i:
		await click(centre(i))
		await wait(0.1)

func texts() -> Array:
	return main.menu.items.map(func(i: Variant) -> String: return i.text)

# ---- every menu page as a picture, and what the menu has to do ---------------------------------
func pages() -> void:
	var m: Control = main.menu
	var size_ := "phone" if m.big() else "desk"
	check(texts() == ["PLAY", "CONTINUE", "JOIN", "HOST", "LEADERBOARD", "SETTINGS"] + ([] if main.web else ["QUIT"]) and line("CONTINUE").dead, "main menu: play, continue (greyed), join, host, leaderboard, settings, quit")
	await shot(size_ + "-01-main")
	await press("PLAY")
	check(m.page == "play" and line("STRENGTH") != null, "Play shows the choices of the match")
	await shot(size_ + "-02-play")
	await press("BACK")
	m.board.add({"name": "PLAYER", "score": 2260, "t": 540, "diff": "normal", "won": true, "army": "Samurai", "code": "x", "v": m.game.version})
	await press("LEADERBOARD")
	await shot(size_ + "-03-board")
	await press("BACK")
	await press("SETTINGS")
	check(texts().slice(0, 6) == ["GAME", "CONTROLS", "REPLAY", "GENERAL", "AUDIO", "VIDEO"], "six tabs in order")
	var k := 0
	for tab in ["GAME", "CONTROLS", "REPLAY", "GENERAL", "AUDIO", "VIDEO"]:
		await press(tab)
		await shot("%s-04-settings%d" % [size_, k])
		k += 1
	await press("GENERAL")
	await press("TUNING SLIDERS")
	check(m.page == "tuning", "the tuning sliders open from Settings > General")
	await shot(size_ + "-05-tuning")
	await press("DONE")
	await press("DEVICE INFO")
	await shot(size_ + "-06-info")
	await press("BACK")
	await key(KEY_ESCAPE)
	check(m.page == "main", "Escape leads back to the main menu")
	await press("PLAY")
	await press("START")
	var tries := 0
	while not main.playing and tries < 200:
		tries += 1
		await wait(0.05)
	check(main.playing, "Start begins a match")
	if not main.playing:
		return
	await wait(1.0)
	await shot(size_ + "-07-match")
	await key(KEY_ESCAPE)
	await wait(0.1)
	check(texts().slice(0, 5) == ["CONTINUE", "SURRENDER", "RESTART", "SETTINGS", "MAIN MENU"], "pause: continue, surrender, restart, settings, main menu")
	await shot(size_ + "-08-pause")
	await press("MAIN MENU")
	check(main.held and m.page == "main" and not line("CONTINUE").dead, "the match waits behind the main menu")
	await shot(size_ + "-09-held")
	await press("PLAY")
	await press("START")
	check(m.page == "confirm", "a new match asks before the old one is thrown away")
	await shot(size_ + "-10-confirm")
	await press("BACK")
	await press("CONTINUE")
	check(m.page == "pause", "continue leads back to the pause page")
	await press("SURRENDER")
	await press("YES")
	tries = 0
	while m.page != "end" and tries < 200:
		tries += 1
		await wait(0.05)
	check(m.page == "end", "surrender leads to the end screen")
	await wait(1.0)
	await shot(size_ + "-11-end")
	check(m.board.list.size() == 2 and str(m.board.list[1].code).begins_with("CSH1.") and not m.board.list[1].won, "the match is in the leaderboard with its recording")
	var code: String = m.board.list[1].code
	await press("MAIN MENU")
	await press("LEADERBOARD")
	await shot(size_ + "-12-board")
	await press("BACK")
	check(m.game.check_code.call(code).has("label") and m.game.check_code.call("CSM1.1.abc").has("err"), "a code is checked")
	m.game.watch.call(FileAccess.get_file_as_string("res://tests/match.txt"))      # a long one: it is still running when left
	tries = 0
	while not main.playing and tries < 200:
		tries += 1
		await wait(0.05)
	check(main.playing and main.hud.watch, "a recording from the leaderboard plays")
	await wait(0.3)
	var x4: Vector2 = main.hud.speed_rect.position + Vector2(316, 23) * main.hud.u
	if main.touch.enabled:
		await tap(x4)
	else:
		await click(x4)
	await wait(0.1)
	check(main.speed == 4.0, "a recording can run at x4")
	await shot(size_ + "-13-replay")
	await key(KEY_ESCAPE)
	await press("MAIN MENU")
	check(m.page == "main" and not main.playing and not main.held, "a recording can be left")
	m.board.wipe()

# ---- pictures of whatever is open: the asset sheet page by page, or the demo scene ----------------
func shots() -> void:
	var name_: String = opt("name", "shot")
	var tries := 0
	while main.demo != "scene" and main.sheet == null and tries < 200:
		tries += 1
		await wait(0.05)
	await wait(2.0)
	await shot(name_ + "_00")
	if main.sheet:
		for k in range(1, int(opt("pages", "1"))):
			main.sheet._move(960.0)
			await wait(0.2)
			await shot("%s_%02d" % [name_, k])
		var had: String = main.sheet.entries[0].group
		main.sheet._move(-100000.0)
		await click(main.menu_layer.transform * (main.sheet._button_rect(0).get_center()))     # no BACK button: the theme is first
		await wait(0.3)
		check(main.sheet.theme == 1 and main.sheet.entries[0].group != had, "the sheet switches the theme")
		await shot(name_ + "_" + str(main.L.THEMES[1]).to_lower())

# ---- the whole game with fingers only --------------------------------------------------------
func finger(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = p
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame

func slide(i: int, a: Vector2, b: Vector2) -> void:
	for k in 8:
		var e := InputEventScreenDrag.new()
		e.index = i
		e.position = a.lerp(b, (k + 1) / 8.0)
		e.relative = (b - a) / 8.0
		Input.parse_input_event(e)
		await get_tree().process_frame

func tap(p: Vector2, hold := 0.0) -> void:
	await finger(0, p, true)
	if hold > 0.0:
		await wait(hold)
	await finger(0, p, false)
	await wait(0.15)

func swipe(a: Vector2, b: Vector2, hold := 0.0) -> void:
	await finger(0, a, true)
	if hold > 0.0:
		await wait(hold)
	await slide(0, a, b)
	await finger(0, b, false)
	await wait(0.15)

func taps(text: String) -> void:                       # a menu line by finger
	var i := line(text)
	check(i != null and not i.dead, "there is a line %s" % text)
	if i:
		await tap(centre(i))

func button_of(id: String) -> Vector2:
	return main.touch.buttons()[id].get_center()

# the place of a button of the grid at the bottom right
func slot(k: int) -> Vector2:
	var u: float = main.hud.u
	var full: Vector2 = main.hud.size
	return Vector2(full.x - 4 * 74 * u - 14 * u + (k % 4) * 74 * u + 35 * u, full.y - 3 * 52 * u - 14 * u + (k / 4) * 52 * u + 24 * u)

func touch() -> void:
	var m: Control = main.menu
	await tap(Vector2(5, 5))                            # the first touch turns the finger controls on
	check(main.touch.enabled, "a touch turns the finger controls on")
	await wait(0.2)
	await taps("SETTINGS")
	check(m.page == "settings", "a tap opens the settings")
	await taps("GENERAL")
	await taps("TUNING SLIDERS")
	check(m.page == "tuning", "the tuning sliders by touch")
	await shot("touch-01-tuning")
	await taps("DONE")
	await taps("BACK")
	await taps("PLAY")
	await shot("touch-02-play")
	await taps("START")
	var tries := 0
	while not main.playing and tries < 200:
		tries += 1
		await wait(0.05)
	check(main.playing, "a match starts by touch")
	if not main.playing:
		return
	var s: Sim = main.sim
	await wait(0.8)
	await shot("touch-03-start")
	var c: Vector2 = main.hud.size * 0.5
	var was: Vector2 = main.world.cam
	await swipe(c, c + Vector2(-140, 90))
	check(main.world.cam.distance_to(was) > 2.0, "a drag moves the map")
	var zoom: float = main.world.zoom
	await finger(0, c + Vector2(-60, 0), true)
	await finger(1, c + Vector2(60, 0), true)
	await slide(1, c + Vector2(60, 0), c + Vector2(200, 0))
	await finger(1, c + Vector2(200, 0), false)
	await finger(0, c + Vector2(-60, 0), false)
	check(main.world.zoom > zoom * 1.3, "two fingers zoom")
	main.world.zoom = zoom
	var home: Array = s.map.starts[0]
	var store: Array = s.map.stores[0]
	for q in s.map.stores:
		if (q[0] - home[0]) ** 2 + (q[1] - home[1]) ** 2 < (store[0] - home[0]) ** 2 + (store[1] - home[1]) ** 2:
			store = q
	await tap(button_of("idle"))
	check(main.sel.size() == 1 and Sim.t_role[s.type[main.sel[0]]] == 2, "IDLE chooses a builder")
	main.world.cam = Vector2(store[0], store[1])
	await wait(0.2)
	await finger(0, slot(0), true)                      # holding a button explains it and does not press it
	await wait(0.8)
	await shot("touch-04-hint")
	await finger(0, slot(0), false)
	await wait(0.1)
	check(main.hud.mode == "", "holding a button does not press it")
	await tap(slot(0))
	check(main.hud.mode == "build", "a tap on the button chooses the granary")
	var p := place_for("granary", store[0], store[1])
	var mine := building("granary")
	await tap(tile(p.x, p.y))
	check(main.world.ghost.size() > 0 and mine < 0 and building("granary") < 0, "the first tap shows where the building would stand")
	await shot("touch-05-place")
	await tap(tile(p.x, p.y))
	check(await until(func() -> bool: return building("granary") >= 0, 3.0), "the second tap builds it")
	await tap(button_of("idle"))
	main.world.cam = Vector2(home[0] + 9, home[1] - 9)
	await wait(0.2)
	await tap(slot(1))
	p = place_for("dojo", home[0] + 9, home[1] - 9)
	await tap(tile(p.x, p.y))
	await tap(tile(p.x, p.y))
	main.speed = 8.0
	check(await until(func() -> bool: return s.have[0].has("dojo") and s.have[0].has("granary"), 150.0), "granary and dojo are finished")
	main.speed = 1.0
	var d := building("dojo")
	main.world.cam = Vector2(s.px[d], s.py[d])
	await wait(0.2)
	await tap(tile(s.px[d], s.py[d]))
	check(main.sel == [d], "a tap chooses the dojo")
	await tap(tile(s.px[d] + 6, s.py[d] - 4))
	for k in 3:
		await tap(slot(0))
	check(s.queue[d].size() >= 2, "taps train spears (%d in the queue)" % s.queue[d].size())
	await shot("touch-06-train")
	main.speed = 8.0
	check(await until(func() -> bool: return units(0).size() >= 3, 120.0), "three squads are there")
	await wait(1.0)
	main.speed = 1.0
	await tap(button_of("clear"))
	check(main.sel.is_empty(), "X drops the choice")
	var mid := Vector2.ZERO
	for i in units(0):
		mid += Vector2(s.px[i], s.py[i]) / units(0).size()
	main.world.cam = mid
	await wait(0.2)
	await swipe(tile(mid.x - 7, mid.y - 6), tile(mid.x + 7, mid.y + 5), 0.7)
	check(main.sel.size() >= 3, "hold and drag chooses a group (%d)" % main.sel.size())
	await tap(button_of("groups"))
	await tap(button_of("set"))
	await tap(button_of("g1"))
	await tap(button_of("clear"))
	await tap(button_of("g1"))
	check(main.sel.size() >= 3, "a group is set and called by touch")
	await shot("touch-07-groups")
	await tap(button_of("groups"))
	await tap(button_of("box"))
	await tap(button_of("clear"))
	await tap(button_of("army"))
	check(main.sel.size() >= 3, "ARMY chooses the whole army")
	await tap(tile(mid.x + 5, mid.y - 3))
	check(s.job[main.sel[0]] == Sim.MOVE, "a tap on the ground sends them")
	await tap(button_of("army"))
	await tap(slot(4))
	check(main.hud.mode == "amove", "attack-move by its button")
	await tap(tile(mid.x + 9, mid.y - 5))
	await wait(0.3)
	check(s.job[main.sel[0]] == Sim.AMOVE, "and a tap sets the goal")
	var v: Array = s.map.villages[1]
	await tap(on_map(v[0], v[1]))
	check(main.world.cam.distance_to(Vector2(v[0], v[1])) < 3.0, "a tap on the small map jumps there")
	await tap(on_map(v[0], v[1]), 0.8)
	await wait(0.2)
	check(s.job[main.sel[0]] == Sim.MOVE, "holding the small map sends the troops there")
	await tap(button_of("help"))
	await shot("touch-08-help")
	await tap(button_of("help"))
	await tap(Vector2(main.hud.size.x - 60 * main.hud.u, 22 * main.hud.u))
	check(m.page == "pause", "MENU pauses by touch")
	await shot("touch-09-pause")
	await taps("CONTINUE")
	check(m.page == "" and not main.paused, "CONTINUE by touch")
	await tap(Vector2(main.hud.size.x - 60 * main.hud.u, 22 * main.hud.u))
	await taps("MAIN MENU")
	check(m.page == "main" and main.held, "leaving to the main menu by touch")
	await taps("CONTINUE")
	await taps("SURRENDER")
	await taps("YES")
	tries = 0
	while m.page != "end" and tries < 200:
		tries += 1
		await wait(0.05)
	await wait(1.0)
	await shot("touch-10-end")
	await taps("MAIN MENU")
	check(m.page == "main", "and back to the main menu")
	m.board.wipe()

# ---- a whole match, played with mouse and keys ---------------------------------------------------
func tour() -> void:
	var c: Vector2 = Vector2(get_window().size) * 0.5
	await shot("1_menu")
	await press("SETTINGS")
	check(main.menu.page == "settings", "a click opens the settings")
	await shot("2_settings")
	await key(KEY_ESCAPE)
	await choose("PLAY")
	check(main.menu.page == "play", "Enter opens the match setup")
	main.opt = {"army": int(opt("army", "0")), "foe": int(opt("foe", "0")), "level": int(opt("level", "0")), "look": int(opt("look", "1")),
		"foe_look": int(opt("foelook", opt("look", "1"))), "color": 0, "foe_color": 1, "art": opt("art", "painted")}
	main.menu.show_play()
	await wait(0.2)
	await shot("3_setup")
	await choose("START")
	var tries := 0
	while not main.playing and tries < 200:
		tries += 1
		await wait(0.05)
	check(main.playing, "Start begins a match")
	if not main.playing:
		return
	var s: Sim = main.sim
	main.speed = float(opt("speed", "1"))
	main.hud.tuned[0] = main.speed
	await wait(0.8)
	await shot("4_start")
	var home: Array = s.map.starts[0]
	var store: Array = s.map.stores[0]
	for q in s.map.stores:
		if (q[0] - home[0]) ** 2 + (q[1] - home[1]) ** 2 < (store[0] - home[0]) ** 2 + (store[1] - home[1]) ** 2:
			store = q
	check(await build(KEY_Q, "granary", store[0], store[1]), "a builder places a granary with Q and a click")
	check(await build(KEY_W, "dojo", home[0] + 9, home[1] - 9), "the other one places a dojo with W")
	await wait(0.2)
	await shot("5_building")
	check(await until(func() -> bool: return s.have[0].has("dojo") and s.have[0].has("granary"), 120.0), "both are finished")
	await click(tile(s.px[building("dojo")], s.py[building("dojo")]))
	main.world.cam = Vector2(s.px[building("dojo")], s.py[building("dojo")])
	await wait(0.1)
	await click(tile(s.px[building("dojo")], s.py[building("dojo")]))
	check(main.sel == [building("dojo")], "a click chooses the dojo")
	await click(tile(s.px[building("dojo")] + 7, s.py[building("dojo")] - 4), MOUSE_BUTTON_RIGHT)
	for k in 4:
		await key(KEY_Q)
	await wait(0.3)
	check(s.queue[building("dojo")].size() >= 3, "Q trains spears (%d in the queue)" % s.queue[building("dojo")].size())
	await shot("6_training")
	check(await until(func() -> bool: return units(0).size() >= 3, 90.0), "three squads are there")
	var p := Vector2.ZERO
	for i in units(0):
		p += Vector2(s.px[i], s.py[i]) / units(0).size()
	main.world.cam = p
	await wait(0.2)
	await drag(tile(p.x - 9, p.y - 8), tile(p.x + 9, p.y + 6))
	check(main.sel.size() >= 3, "a box chooses the squads (%d)" % main.sel.size())
	await key(KEY_1, true)
	await key(KEY_ESCAPE)
	check(main.sel.is_empty(), "Esc drops the choice")
	await key(KEY_1)
	check(main.sel.size() >= 3, "Ctrl+1 and 1 call the group")
	await key(KEY_G)
	await key(KEY_2)
	await key(KEY_ESCAPE)
	await key(KEY_2)
	check(main.sel.size() >= 3, "G then 2 and 2 call the group")
	var v: Array = s.map.villages[0]
	for q in s.map.villages:
		if (q[0] - home[0]) ** 2 + (q[1] - home[1]) ** 2 < (v[0] - home[0]) ** 2 + (v[1] - home[1]) ** 2:
			v = q
	await click(on_map(v[0], v[1]), MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	check(s.job[main.sel[0]] == Sim.MOVE, "a right click on the small map sends them")
	check(await until(func() -> bool: return s.villages[0] >= 1, 120.0), "the village is taken")
	main.world.cam = Vector2(v[0], v[1])
	await wait(0.3)
	await shot("7_village")
	await key(KEY_F1)
	await key(KEY_F3)
	await wait(0.3)
	await shot("8_tuning")
	await key(KEY_F1)
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	check(main.paused and main.menu.page == "pause", "Esc pauses")
	var was := s.t
	await wait(0.4)
	check(s.t == was, "nothing moves while paused")
	await shot("9_pause")
	await key(KEY_ESCAPE)
	check(not main.paused, "Esc goes on")
	# the rest with help from the test: a large army for both sides, sent by mouse
	for k in 2:
		var us: Array = D.ARMIES[s.army[k]].units
		var q: Array = s.map.villages[2]
		Lib.army(s, k, {us[0]: 8, us[1]: 6, us[2]: 5, us[3]: 4, us[4]: 3, us[5]: 3, us[6]: 1, us[7]: 2}, q[0] + (-17 if k == 0 else 17), q[1] - 4, 2.0)
	await key(KEY_F2)
	check(main.sel.size() > 25, "F2 chooses the whole army (%d)" % main.sel.size())
	var mid: Array = s.map.villages[2]
	main.world.cam = Vector2(mid[0], mid[1])
	await wait(0.2)
	await key(KEY_A)
	await click(tile(mid[0] + 12, mid[1]))
	check(s.pending.size() > 0 or s.job[main.sel[0]] == Sim.AMOVE, "A and a click: attack-move")
	await wait(3.0)
	await shot("10_battle")
	await wait(3.0)
	await shot("11_battle")
	s.honour[0] = 5000.0
	await key(KEY_F2)
	await key(KEY_Q)
	await move(tile(mid[0] + 5, mid[1]))
	await click(tile(mid[0] + 5, mid[1]))
	await wait(0.25)
	check(s.zones.size() > 0, "Q and a click: the power of the army")
	await shot("12_power")
	for i in 4:
		main._zoom(0.8, c)
	await wait(0.3)
	await shot("13_far")
	s.hp[s.keep[1]] = 60.0
	Lib.army(s, 0, {D.ARMIES[s.army[0]].units[3]: 6}, s.px[s.keep[1]] - 3, s.py[s.keep[1]] - 7, 1.6)
	main.world.cam = Vector2(s.px[s.keep[1]], s.py[s.keep[1]])
	await key(KEY_F2)
	await click(tile(s.px[s.keep[1]], s.py[s.keep[1]]), MOUSE_BUTTON_RIGHT)
	check(await until(func() -> bool: return s.winner == 0, 60.0) or s.winner == 0, "the keep falls")
	await wait(1.2)
	check(main.menu.page == "end", "the end screen comes up")
	await shot("14_end")
	note("worst step %.1f ms, %d frames a second" % [main.hud.step_worst, Engine.get_frames_per_second()])
	await choose("PLAY AGAIN")
	await wait(2.0)
	check(main.playing and main.sim != s and main.sim.t > 0, "Play again starts a new match")
	await key(KEY_ESCAPE)
	await wait(0.2)
	await choose("MAIN MENU")
	check(main.menu.page == "main" and main.held, "back to the menu")
	await main.start(7, {}, Replay.read(FileAccess.get_file_as_string("res://tests/match.txt")))
	main.speed = 8.0
	await until(func() -> bool: return main.sim.t > 1200, 90.0)
	check(main.sim.have[0].size() > 1 and main.sim.have[1].size() > 1, "a recording can be watched")
	await shot("15_recording")
	await key(KEY_ESCAPE)

# ---- forty squads through a passage of three tiles, in both directions ---------------------------
func strengths() -> void:                             # a whole match on every strength, up to the end screen and back
	var o: Dictionary = main.opt
	for k in General.LEVELS.size():
		o.army = k % 2
		o.foe = 1 - k % 2
		o.look = k / 2 % 2
		o.foe_look = 1 - k / 2 % 2
		o.level = k
		await main.start(20 + k)
		await main.set_theme(k % 4)                        # the theme changes in a running match
		var look: int = main.L.THEME_LOOK[k % 4]
		check(main.world.looks == [look, look] and main.hud.looks == main.world.looks, "the theme switches both armies")
		main.most = 40.0
		main.speed = 400.0
		main.second = General.new(main.sim, 0, 3 if k == 3 else 2, 20 + k)      # plays for the person
		var s: Sim = main.sim
		while s.winner < 0 and s.t < 60 * 60 * 20:
			await get_tree().process_frame
		await wait(1.0)
		check(s.winner >= 0 and main.menu.page == "end", "%s: ended after %d:%02d, %s, %s" % [General.LEVELS[k].name, s.t / 1200, s.t / 20 % 60, s.how, "won" if s.winner == 0 else "lost"])
		await shot("strength_%d" % k)
		await wait(0.5)
		await press("MAIN MENU")
		await wait(0.3)
		check(main.menu.page == "main", "back to the menu")

func bridge() -> void:
	main.opt.army = 0
	main.opt.foe = 1
	main.opt.level = 0
	await main.start(3, Map.field(3))
	var s: Sim = main.sim
	s.no_win = true
	main.world.show_all = true
	main.hud.help = false
	var ids := [[], []]
	var kinds := ["ja_spear", "ja_rider", "ja_archer", "ja_wagon", "ja_elite"]
	for q in 40:
		var k := q % 2
		ids[k].append(s.spawn(0, Sim.tid[kinds[(q / 2) % 5]], (58.0 if k == 0 else 102.0) + (q / 2 % 5) * 1.8 - 3.6, 77.0 + (q / 10) * 1.8))
	s.order(0, [Sim.O_MOVE, ids[0], 10400, 8150, -1, 0])
	s.order(0, [Sim.O_MOVE, ids[1], 5600, 8150, -1, 0])
	main.world.cam = Vector2(80, 81)
	main.world.zoom = 26.0 * main._scale()
	for sec in [7, 10, 14, 30]:
		while s.t < sec * 20:
			await get_tree().process_frame
		await shot("bridge_%02d" % sec)
	var there := 0
	for k in 2:
		for i in ids[k]:
			if s.job[i] == Sim.IDLE and (s.px[i] > 90.0) == (k == 0):
				there += 1
	check(there == 40, "all 40 squads are on the other side (%d)" % there)

# ---- two computer generals, for looking at -------------------------------------------------------
func watch() -> void:
	var o: Dictionary = main.opt
	o.army = int(opt("army", "0"))
	o.foe = int(opt("foe", "0"))
	o.level = int(opt("level", "2"))
	o.look = int(opt("look", "1"))
	o.foe_look = int(opt("foelook", opt("look", "1")))
	await main.start(int(opt("seed", "5")))
	main.speed = float(opt("speed", "3"))
	main.hud.watch = true
	main.world.show_all = true
	var mine := General.new(main.sim, 0, o.level, int(opt("seed", "5")))
	main.second = mine
	var s: Sim = main.sim
	var next := 0
	var marks := []
	for m in opt("at", "60,150,240,330,420,510,600").split(","):
		marks.append(int(m) * 20)
	while s.winner < 0 and next < marks.size():
		if s.t >= marks[next]:
			var p := Vector2.ZERO
			var n := 0
			for i in s.n_units:
				if s.alive[i] == 1 and s.t - s.lasthurt[i] < 60:
					p += Vector2(s.px[i], s.py[i])
					n += 1
			main.world.cam = p / n if n else Vector2(s.map.starts[next % 2][0], s.map.starts[next % 2][1])
			main.world.zoom = 22.0 * main._scale()
			await wait(0.5)
			await shot("watch_%04d" % (marks[next] / 20))
			next += 1
		await get_tree().process_frame
	note("t %d winner %d %s" % [s.t, s.winner, s.how])
	await wait(1.0)
	await shot("watch_end")
