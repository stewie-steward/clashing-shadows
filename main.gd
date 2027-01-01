extends Node
# Ties everything together: steps the rules, feeds the computer general, draws, and turns input into orders.
const L = preload("res://ui/look.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const General = preload("res://bot/general.gd")
const World = preload("res://ui/world.gd")
const Hud = preload("res://ui/hud.gd")
const Pages = preload("res://ui/menu.gd")
const Menu = preload("res://menu/menu.gd")
const Row = preload("res://menu/row.gd")
const Style = preload("res://menu/style.gd")
const Sheet = preload("res://assetsheet/sheet.gd")
const Assets = preload("res://ui/assets.gd")
const Touch = preload("res://ui/touch.gd")
const Lib = preload("res://tests/lib.gd")
const Sound = preload("res://ui/sound.gd")
const Replay = preload("res://rules/replay.gd")
const Match = preload("res://ui/match.gd")
const Painted = preload("res://ui/painted.gd")
const STEP := 0.05

var sim: Sim
var bot: General
var second: General                          # a general for the own side too, when a match is only watched
var world: World
var hud: Hud
var menu: Menu                               # the shared menu of the family (menu/)
var pages := Pages.new()                    # what this game puts into it
var touch: Touch
var opt := {"army": 0, "foe": 1, "level": 1, "look": 1, "foe_look": 1, "color": 0, "foe_color": 1, "art": "painted"}
var set_ := {"edge": true}
var result := {}                            # the last finished match, for the end screen
var held := false                           # a match waits behind the main menu
var busy := false                           # a match is being loaded
var demo := ""                              # "1": the asset sheet, "scene": one frozen moment
var keep := true                            # tests and demo pages save nothing
var lock := 0.0                             # nobody skips the end screen with the last click
var pixel := 1.0                            # screen pixels of one CSS pixel
var settings_file := "user://settings.cfg"
var run_file := "user://running.txt"         # the running match, so that a reload or a closed window does not lose it
var stored := {}                             # a saved match found at the start, not yet continued
var menu_layer: CanvasLayer                 # the menu is drawn on 1920 x 1080 and scaled into the window
var bars: Control                           # what the menu leaves free left and right of it
var sheet: Node2D
var sound: Sound
var me := 0
var playing := false                        # a match is loaded
var paused := false
var acc := 0.0
var speed := 1.0
var most := 6.0                              # steps of the rules for one picture at most
var clock := 0.0
var web := false
var sel: Array = []
var gens: Dictionary = {}
var groups: Dictionary = {}
var mouse := Vector2(-1, -1)
var inside := true
var drag_from := Vector2(-1, -1)
var panning := false
var build_type := -1
var last_click := [0.0, -1]
var last_group := [0.0, -1]
var alarm_at := Vector2(-1, -1)
var shake := 0.0
var match_seed := 1
var step_us := PackedInt32Array()
var layer: CanvasLayer
var pilot: Node                              # tests drive the game through this
var idle_turn := 0
var match_: Match                             # a match with others from the play hub, else null
var film := {}                                # a recording that is being watched
var film_at := 0

func _ready() -> void:
	web = OS.has_feature("web")
	if web:
		var dpr: Variant = JavaScriptBridge.eval("window.devicePixelRatio||1")
		pixel = maxf(1.0, float(dpr)) if dpr != null else 1.0
	var args := OS.get_cmdline_user_args()
	if web:
		var q: Variant = JavaScriptBridge.eval("location.search")
		if q is String:
			for a in q.trim_prefix("?").split("&", false):
				args.append("--" + a)
	var want_pilot := ""
	var theme := ""
	var forced := false
	for a in args:
		if a.begins_with("--pilot"):
			want_pilot = a.get_slice("=", 1) if "=" in a else "tour"
		elif a == "--demo" or a.begins_with("--demo="):
			demo = a.get_slice("=", 1) if "=" in a else "1"
		elif a.begins_with("--theme="):
			theme = a.get_slice("=", 1)
		elif a == "--touch":
			forced = true
		elif a == "--touchlog":                  # the browser test reads what is on the screen
			var teller: Node = load("res://tests/teller.gd").new()
			teller.main = self
			add_child(teller)
	keep = want_pilot == "" and demo == ""
	RenderingServer.set_default_clear_color(L.C.bg2)
	world = World.new()
	add_child(world)
	layer = CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.web = web
	layer.add_child(hud)
	touch = Touch.new()
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.main = self
	touch.forced = forced
	touch.enabled = forced
	layer.add_child(touch)
	hud.command.connect(_command)
	hud.look_at.connect(_look_at)
	sound = Sound.new()
	add_child(sound)
	hud.on_click = func() -> void: sound.play("click", 0, 0.5)
	var under := CanvasLayer.new()
	under.layer = 2
	add_child(under)
	bars = Control.new()
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.draw.connect(_draw_bars)
	under.add_child(bars)
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 3
	add_child(menu_layer)
	menu = Menu.new()
	pages.setup(self, menu)
	menu.sound = func(n: String) -> void: sound.play("click", 0, 0.35 if n == "move" else 0.6)
	menu.touch_mode = func() -> bool: return touch.enabled or (web and DisplayServer.is_touchscreen_available())
	menu.prefs.keep = keep
	menu.board.keep = keep
	if keep:
		menu.prefs.load_all()
	else:
		menu.board.file = "user://test-board.json"
	menu.prefs_changed.connect(_apply_settings)
	menu_layer.add_child(menu)
	if not keep:
		menu.board.list.clear()
	world.visible = false
	hud.visible = false
	_load_settings()
	if keep and FileAccess.file_exists(run_file):
		stored = Replay.read(FileAccess.get_file_as_string(run_file))
	_layout()
	menu.apply_prefs()
	DisplayServer.window_set_title(L.TITLE)
	if demo == "scene":
		_demo_scene(theme)
	elif demo != "":
		show_sheet(Callable())
	elif Match.Net.match_id() != "":
		join_match(Match.Net.match_id(), args)
	else:
		menu.show_main()
	if want_pilot != "":
		pilot = load("res://tests/pilot.gd").new()
		pilot.main = self
		pilot.what = want_pilot
		pilot.args = args
		add_child(pilot)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		inside = false
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		inside = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		inside = false
		drag_from = Vector2(-1, -1)
		panning = false
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST]:
		autosave()

func autosave() -> void:
	if keep and playing and not busy and sim.winner < 0 and film.is_empty() and match_ == null:
		var f := FileAccess.open(run_file, FileAccess.WRITE)
		if f:
			f.store_string(Replay.write(sim, match_seed, {"colors": [opt.color, opt.foe_color], "level": opt.level}))

# the running match as the play server keeps it
func cloud_slots() -> Dictionary:
	return {"run": {
		"read": func() -> PackedByteArray: return FileAccess.get_file_as_bytes(run_file) if FileAccess.file_exists(run_file) else PackedByteArray(),
		"write": func(b: PackedByteArray) -> void:
			if b.is_empty():
				DirAccess.remove_absolute(ProjectSettings.globalize_path(run_file))
			else:
				var f := FileAccess.open(run_file, FileAccess.WRITE)
				if f:
					f.store_buffer(b)}}

func cloud_reload() -> void:
	stored = Replay.read(FileAccess.get_file_as_string(run_file)) if FileAccess.file_exists(run_file) else {}

func drop_save() -> void:
	stored = {}
	if keep and FileAccess.file_exists(run_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(run_file))

# ---- settings --------------------------------------------------------------------------------
func _load_settings() -> void:
	var f := ConfigFile.new()
	if keep and f.load(settings_file) == OK:
		for k in set_:
			set_[k] = f.get_value("settings", k, set_[k])
		for k in opt:
			opt[k] = f.get_value("match", k, opt[k])
	opt.foe_look = opt.look                    # one theme for both armies
	if web:
		set_.edge = false

func _apply_settings() -> void:
	sound.volume = 0.0 if demo == "scene" else menu.prefs.volume("sfx")
	world.calm = menu.prefs.video.calm or demo == "scene"
	hud.fps_on = menu.prefs.video.fps
	menu.get("_fps").visible = false            # the battlefield shows its own line, at a place that fits every window

func save_settings() -> void:
	if not keep:
		return
	var f := ConfigFile.new()
	for k in set_:
		f.set_value("settings", k, set_[k])
	for k in opt:
		f.set_value("match", k, opt[k])
	f.save(settings_file)

# the theme (a look for both armies): only the pictures, so a match or recording can change it in the middle
func theme() -> int:
	return L.THEME_LOOK.find(0) if opt.look == 0 else maxi(0, L.THEME_ART.find(opt.art))

func set_theme(k: int) -> void:
	var look: int = L.THEME_LOOK[k]
	opt.look = look
	opt.foe_look = look
	if look == 1:
		opt.art = L.THEME_ART[k]
	save_settings()
	if sim == null or busy:
		return
	busy = true
	var shown := world.visible
	var chosen := world.selected.duplicate()
	world.visible = true
	world.art = opt.art
	await world.prepare(sim, me, [look, look], world.teams)
	world.selected.merge(chosen)
	world.visible = shown
	hud.looks = world.looks
	hud.paint_map()
	busy = false

func wipe() -> void:
	drop_save()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_file))
	set_.edge = not web
	opt = {"army": 0, "foe": 1, "level": 1, "look": 1, "foe_look": 1, "color": 0, "foe_color": 1, "art": "painted"}

# ---- menu and match --------------------------------------------------------------------------
# ---- menu and match --------------------------------------------------------------------------
func new_match() -> void:
	save_settings()
	start(int(Time.get_unix_time_from_system()) & 0xFFFFFF)

func restart() -> void:
	if match_:
		return
	if film.size():
		watch(film)
	else:
		new_match()

func watch(d: Dictionary) -> void:
	start(int(d.seed), {}, d)

# asks before a match on hold is thrown away
func ask_drop(then: Callable) -> void:
	if held or stored.size() or (playing and sim.winner < 0 and film.is_empty()):
		menu.confirm("LEAVE THE OLD MATCH?", "The running match is lost.", func() -> void:
			held = false
			drop_save()
			then.call(), menu.show_main if held or not playing else menu.show_pause)
	else:
		then.call()

func resume() -> void:
	menu.close()
	paused = false

# the main menu keeps a running match: CONTINUE leads back to it
func to_main() -> void:
	if playing and sim.winner < 0 and film.is_empty():
		autosave()
		held = true
		paused = true
		menu.show_main(1)
	else:
		_leave()
		menu.show_main()

func resume_held() -> void:
	if not held and stored.size():
		var d := stored
		stored = {}
		await start(int(d.seed), {}, {}, d)
		_pause()
		return
	held = false
	menu.show_pause()

func _leave() -> void:
	held = false
	playing = false
	paused = false
	world.visible = false
	hud.visible = false
	film = {}

func surrender() -> void:
	resume()
	act([Sim.O_SURRENDER, [], 0, 0, -1, 0])

func settings_back() -> Callable:
	return menu.show_pause if playing and not held else menu.show_main.bind(3)

func start(seed_: int, map := {}, film_ := {}, saved := {}) -> void:
	if busy:
		return
	busy = true
	held = false
	playing = false
	film = film_
	film_at = 0
	menu.open("loading", "LOADING ...", Callable())
	await get_tree().process_frame
	await get_tree().process_frame
	stored = {}
	if saved.size():
		var x: Dictionary = saved.get("extra", {})
		opt.army = int(saved.armies[0])
		opt.foe = int(saved.armies[1])
		opt.level = clampi(int(x.get("level", opt.level)), 0, 3)
		if x.has("colors"):
			opt.color = clampi(int(x.colors[0]), 0, 7)
			opt.foe_color = clampi(int(x.colors[1]), 0, 7)
	var o: Dictionary = opt.duplicate()
	if film.size():
		o.army = int(film.armies[0])
		o.foe = int(film.armies[1])
		var e: Dictionary = film.get("extra", {})
		if e.has("colors"):
			o.color = clampi(int(e.colors[0]), 0, 7)
			o.foe_color = clampi(int(e.colors[1]), 0, 7)
	match_seed = seed_
	sim = Sim.new(seed_, [o.army, o.foe], Map.valley() if map.is_empty() else map)
	sim.want_events = true
	bot = General.new(sim, 1, o.level, seed_)
	second = null
	if saved.size():
		await _rebuild(seed_, o, saved)
	hud.watch = film.size() > 0
	await _show([o.look, o.foe_look], [L.TEAMS[o.color], L.TEAMS[o.foe_color]])
	speed = hud.tuned[0]
	if film.is_empty() and saved.is_empty():
		for k in range(1, 4):
			if hud.tuned[k] != 1.0:
				_tune(k)
	_begin()
	hud.help = not touch.enabled and saved.is_empty()
	if saved.size():
		_goals()
	elif film.is_empty():
		hud.say("Build a %s next to the yellow storehouse." % L.text(o.army, "granary", o.look), L.C.accent)

# the pictures and the view for a new match
func _show(looks: Array, teams: Array) -> void:
	world.visible = true
	world.art = opt.art
	await world.prepare(sim, me, looks, teams)
	sel = []
	gens.clear()
	groups.clear()
	acc = 0.0
	step_us.clear()
	alarm_at = Vector2(-1, -1)
	world.show_all = film.size() > 0
	world.cam = Vector2(sim.map.starts[me][0], sim.map.starts[me][1]) + Vector2(0, 1)
	world.zoom = (26.0 if touch.enabled else 34.0) * unit()
	hud.setup(sim, me, world, looks, teams)
	hud.groups = groups

func _begin() -> void:
	hud.visible = true
	busy = false
	menu.close()
	paused = false
	playing = true
	touch.reset()
	_cancel()
	sound.play("start", 0, 0.7)

# plays a saved match again up to where it was. The enemy general thinks along, so it goes on as before.
func _rebuild(seed_: int, o: Dictionary, d: Dictionary) -> void:
	for think in [true, false]:
		if not think:                          # it did not come out the same: take every order from the record
			sim = Sim.new(seed_, [o.army, o.foe], Map.valley())
			sim.want_events = true
			bot = General.new(sim, 1, o.level, seed_)
		var list: Array = d.orders.filter(func(e: Array) -> bool: return int(e[1]) == me) if think else d.orders
		var at := 0
		while sim.t < int(d.steps) and sim.winner < 0:
			at = Replay.feed(sim, {"orders": list}, at)
			if think:
				bot.think()
			sim.step()
			sim.events.clear()
			if sim.t % 600 == 0:
				await get_tree().process_frame
		if sim.fingerprint() == d.hash:
			return

func _scale() -> float:
	return maxf(0.5, minf(get_window().size.x / 1500.0, get_window().size.y / 900.0))

# the size of one design pixel of the battlefield's buttons; for fingers a button stays 44 pixels of the page
func unit() -> float:
	if touch.enabled:
		return pixel * clampf(get_window().size.y / pixel / 425.0, 0.92, 1.7)
	return _scale()

func _layout() -> void:
	var full := Vector2(get_window().size)
	var k := minf(full.x / 1920.0, full.y / 1080.0)
	menu_layer.transform = Transform2D(0.0, Vector2(k, k), 0.0, ((full - Vector2(1920, 1080) * k) * 0.5).floor())
	bars.size = full

func _draw_bars() -> void:
	if menu.page == "" and sheet == null:
		return
	var at := menu_layer.transform.origin
	var full := bars.size
	var c := Color(Style.BG2, 0.78) if playing and sheet == null else Style.BG2
	if at.x > 0.0:
		bars.draw_rect(Rect2(0, 0, at.x, full.y), c)
		bars.draw_rect(Rect2(full.x - at.x, 0, at.x, full.y), c)
	if at.y > 0.0:
		bars.draw_rect(Rect2(0, 0, full.x, at.y), c)
		bars.draw_rect(Rect2(0, full.y - at.y, full.x, at.y), c)

func _process(dt: float) -> void:
	clock += dt
	lock = maxf(0.0, lock - dt)
	var full := Vector2(get_window().size)
	world.view = full
	_layout()
	bars.queue_redraw()
	for c in [hud, touch]:
		c.size = full
		c.u = unit() * (1.0 if touch.enabled else menu.prefs.text_scale())
	hud.touch = touch.enabled
	hud.pix = pixel
	hud.mouse = touch.pointer if touch.enabled and (touch.pointer.x >= 0.0 or not touch.forced) else mouse
	hud.now = clock
	hud.quiet = menu.page != ""
	touch.visible = playing and menu.page == "" and touch.enabled
	if touch.visible:
		touch.tick(dt)
		touch.queue_redraw()
	if match_:
		_match_page()
	if not playing:
		return
	if match_:
		match_.pump(dt)
		if not playing:
			return
		if sim.winner >= 0 and not ended:
			_match_end()
		if menu.page == "":
			_camera(dt)
		acc = match_.net.alpha() * STEP
		if bare:
			return
	elif not paused and sim.winner < 0:
		acc = minf(acc + dt * speed, STEP * most)
		while acc >= STEP:
			acc -= STEP
			_step()
			if sim.winner >= 0:
				_finish()
				break
		_camera(dt)
	_clean()
	_hover()
	world.frame(clampf(acc / STEP, 0.0, 1.0), dt if not paused else 0.0)
	if shake > 0.0:
		shake = maxf(0.0, shake - dt * 2.0)
		if not world.calm:
			world.position += Vector2(sin(clock * 71.0), cos(clock * 83.0)) * shake * 7.0
	hud.sel = sel
	hud.speed = speed
	hud.box_from = drag_from
	hud.box_to = touch.pointer if touch.enabled else mouse
	hud.queue_redraw()

func _step() -> void:
	if match_ and (bare or match_.far()):        # only catching up: nothing to be seen or heard
		match_.think()
		sim.step()
		sim.events.clear()
		return
	world.before_step()
	if match_:
		match_.think()
	elif film.size():
		film_at = Replay.feed(sim, film, film_at)
	else:
		bot.think()
		if second:
			second.think()
	var a := Time.get_ticks_usec()
	sim.step()
	step_us.append(Time.get_ticks_usec() - a)
	if step_us.size() >= 40:
		var s := 0
		for v in step_us:
			s += v
			hud.step_worst = maxf(hud.step_worst, v / 1000.0)
		hud.step_ms = s / 1000.0 / step_us.size()
		step_us.clear()
	world.after_step()
	for e in sim.events:
		_event(e)
	sim.events.clear()
	if sim.t % 20 == 0:
		_goals()
	if sim.t % 100 == 0 and match_ == null:
		autosave()
	if film.size() and sim.t >= int(film.steps) and sim.winner < 0:      # a recording can end before the match does
		sim.winner = me
		sim.how = "end"

func _event(e: Array) -> void:
	var seen := true
	if e[0] == Sim.EV_SHOT:
		seen = world.visible_(e[1]) or world.visible_(e[2])
		e.append(sim.side[e[1]])
	elif e[0] == Sim.EV_BLAST:
		seen = sim.seen[me][int(e[4]) * sim.S + int(e[3])] >= sim.t / 10
	sound.event(e, me, world.looks, world.cam, world.zoom, seen)
	match e[0]:
		Sim.EV_ALARM:
			if e[2] == me:
				alarm_at = Vector2(e[3], e[4])
				hud.pings.append([alarm_at, clock, L.C.danger])
				hud.say("%s under attack.  Space: go there" % hud.name_of(sim.type[e[1]]), L.C.danger)
		Sim.EV_DONE:
			if e[2] == me:
				hud.say("%s is ready." % hud.name_of(sim.type[e[1]]), L.C.ok)
		Sim.EV_DIE:
			if e[1] >= Sim.UMAX:
				if e[3] > world.cam.x - 25 and e[3] < world.cam.x + 25 and absf(e[4] - world.cam.y) < 16:
					shake = 1.0
				if e[2] == me:
					hud.say("%s lost." % hud.name_of(e[5]), L.C.danger)
		Sim.EV_VILLAGE:
			hud.pings.append([Vector2(e[3], e[4]), clock, world.teams[e[2]]])
			if match_:
				hud.say("You hold a village." if e[2] == me else "%s holds a village." % match_.name_of(e[2]), L.C.danger if sim.foes(e[2], me) else L.C.ok)
			else:
				hud.say("You hold a village." if e[2] == me else "The enemy took a village.", L.C.ok if e[2] == me else L.C.danger)
		Sim.EV_POWER:
			hud.pings.append([Vector2(e[3], e[4]), clock, L.C.honour])
			hud.say("%s: %s" % ["You" if e[2] == me else match_.name_of(e[2]) if match_ else "Enemy", L.ARMY[e[1]].power[world.looks[e[2]]]], L.C.honour)

		Sim.EV_OUT:
			hud.say("%s out of the match." % ("You are" if e[1] == me else match_.name_of(e[1]) + " is"), L.C.ok if sim.foes(e[1], me) else L.C.danger)
			if e[1] == me and sim.winner < 0:
				_cancel()
				_select([])
				if sim.held(sim.team[me]) == 0 and not range(sim.sides).any(func(k: int) -> bool: return sim.team[k] == sim.team[me] and sim.out[k] == 0):
					world.show_all = true                # nobody left to tell it to
					world.fog_tex = null

func _goals() -> void:
	hud.goals[0] = hud.goals[0] or sim.have[me].has("granary")
	hud.goals[1] = hud.goals[1] or sim.have[me].has("dojo")
	hud.goals[2] = hud.goals[2] or sim.pop[me] >= 4
	hud.goals[3] = hud.goals[3] or sim.villages[me] > 0

func _finish() -> void:
	var win := sim.winner == me
	var watched := film.size() > 0
	if not watched:
		drop_save()
	sound.play("win" if win else "lose", 0, 1.0)
	_cancel()
	touch.reset()
	world.show_all = true
	world.fog_tex = null
	var foe: String = L.ARMY[sim.army[1 - me]].name[0]
	var how: String = {"keep": "The enemy's keep has fallen." if win else "Your keep has fallen.", "villages": "Three villages held for ten minutes." if win else "The enemy held three villages for ten minutes.",
		"surrender": "The %s general gave up." % foe if win else "You surrendered.", "end": "The recording ends here."}[sim.how]
	var title := "VICTORY" if win else "DEFEAT"
	if sim.how == "end":
		title = "RECORDING"
	result = {"win": win, "title": title, "how": how, "time": L.clock(sim.t), "history": sim.history, "me": me, "teams": world.teams.duplicate(),
		"earned": [int(sim.earned[0]), int(sim.earned[1])], "lost": [int(sim.lost_value[0]), int(sim.lost_value[1])], "villages": [sim.villages[0], sim.villages[1]]}
	var code := "" if watched else Replay.write(sim, match_seed, {"looks": world.looks, "colors": [opt.color, opt.foe_color]})
	if not watched:
		_write_score(win, code)
	show_end(code)

# ---- a match with others ---------------------------------------------------------------------
var ended := false                            # the end page is open
var bare := false                             # a test without a screen: nothing is drawn
var _loaded := 0                              # pictures that are ready, in percent
var _wait_for := ""                           # what the page says that is open because of the connection
var _lost_at := 0.0

func join_match(id: String, args: PackedStringArray) -> void:
	bare = DisplayServer.get_name() == "headless"
	match_ = Match.new()
	match_.main = self
	for a in args:
		if a.begins_with("--mp-robot="):         # a test: plays by itself and quits
			match_.robot_time = maxf(1.0, a.get_slice("=", 1).to_float())
			Engine.max_fps = 30
			get_tree().create_timer(match_.robot_time).timeout.connect(get_tree().quit)
	add_child(match_)
	match_.began.connect(_open_match)
	if not bare:
		await _warm()
	match_.begin(id)

# The pictures of a theme take a while on a slow device: before joining, so that nobody starts behind the others.
func _warm() -> void:
	var l := Painted.list(opt.art).keys() + Painted.GROUND.map(func(x: String) -> String: return "ground_" + x) if opt.look == 1 and opt.art != "" else []
	for k in l.size():
		_loaded = k * 100 / l.size()
		Painted.texture(opt.art, l[k])
		Painted.texture(opt.art, l[k] + "_team")
		if k % 3 == 0:
			await get_tree().process_frame
	_loaded = 100

func _open_match() -> void:
	while busy:                                  # a second start while the first one is still loading
		await get_tree().process_frame
	busy = true
	playing = false
	ended = false
	sim = match_.sim
	me = maxi(0, match_.net.you)
	var watching: bool = match_.net.you < 0
	hud.watch = watching
	hud.match_ = match_
	if bare:
		busy = false
		playing = true
		return
	var looks := range(sim.sides).map(func(_k: int) -> int: return opt.look)
	await _show(looks, range(sim.sides).map(func(k: int) -> Color: return L.TEAMS[k]))
	world.show_all = watching
	speed = 1.0
	_begin()
	hud.help = not touch.enabled and not watching
	if not watching:
		hud.say("You are %s, at the marked keep." % L.TEAM_NAMES[me], world.teams[me].lightened(0.3))

func _match_page() -> void:                    # waiting, catching up, connection lost: a page over the battlefield
	var net: Node = match_.net
	if net.state != "lost":
		_lost_at = clock
	var title := ""
	var text := ""
	match net.state if _loaded == 100 or bare else "loading":
		"loading":
			title = "LOADING ..."
			text = "%d%%" % _loaded
		"connecting":
			title = "CONNECTING"
		"waiting":
			var l: Array[String] = []
			for k in net.online.size():
				if not net.online[k]:
					l.append(match_.name_of(k))
			title = "WAITING FOR THE OTHERS"
			text = "%s still loading." % (", ".join(l) + (" is" if l.size() == 1 else " are")) if l.size() else "All are here."
		"lost":
			if net.updating:
				title = "SERVER IS UPDATING"
				text = "The match continues in a moment."
			elif clock - _lost_at > 1.5:
				title = "CONNECTION LOST"
				text = "Trying again. The others play on."
		"failed":
			title = "NO MATCH"
			text = net.message
		"running":
			if busy or not playing:
				title = "LOADING ..."
			elif match_.far():
				title = "CATCHING UP"
				text = "%s of %s" % [L.clock(match_.played), L.clock(match_.played + int(net.behind() * 20.0))]
		"ended":
			if sim and sim.winner < 0 and not match_.far() and playing:
				title = "THE MATCH IS CLOSED"
				text = "Everybody has left, or it ran for too long."
	if ended or title + text == _wait_for:
		return
	if title != "" and menu.page == "wait" and _wait_for.begins_with(title) and menu.items.size() > 1 and text != "":
		menu.items[0].text = text
		menu.items[0].queue_redraw()
	elif title != "":
		menu.show_wait(title, text, match_.leave)
	elif menu.page == "wait":
		menu.close()
	_wait_for = title + text

func _match_end() -> void:                     # the same page for everybody
	ended = true
	var mine: bool = match_.net.you >= 0 and sim.winner == sim.team[me]
	var winners := range(sim.sides).filter(func(k: int) -> bool: return sim.team[k] == sim.winner)
	match_.net.end({"winners": winners, "how": sim.how, "t": sim.t / 20})
	if bare:
		return
	sound.play("win" if mine else "lose", 0, 1.0)
	_cancel()
	touch.reset()
	world.show_all = true
	world.fog_tex = null
	var rows: Array = [[{"keep": "The last keep has fallen", "villages": "%d villages held for ten minutes" % sim.need, "surrender": "The others gave up"}.get(sim.how, ""), L.clock(sim.t)]]
	var order := range(sim.sides)
	order.sort_custom(func(a: int, b: int) -> bool: return [int(sim.team[a] != sim.winner), sim.team[a], a] < [int(sim.team[b] != sim.winner), sim.team[b], b])
	for k: int in order:
		var state := "won" if sim.team[k] == sim.winner and sim.out[k] == 0 else "out at " + L.clock(sim.out[k]) if sim.out[k] else "lost"
		rows.append([match_.name_of(k), "%s, %d koku, %d lost" % [state, int(sim.earned[k]), int(sim.lost_value[k])]])
	menu.show_result("WATCHED" if match_.net.you < 0 else "VICTORY" if mine else "DEFEAT", rows, match_.net.back_to_hub)

# one line in the leaderboard for a match played to its end
func _write_score(win: bool, code: String) -> void:
	var tuned := false
	for v in hud.tuned:
		tuned = tuned or v != 1.0
	var seconds := sim.t / 20
	var base := 1000 + maxi(0, 1800 - seconds) if win else mini(500, int(sim.lost_value[1 - me] / 20.0))
	menu.board.add({"name": Menu.Board.player_name(), "score": base * [1, 2, 3, 5][clampi(int(opt.level), 0, 3)], "t": seconds,
		"diff": str(General.LEVELS[opt.level].name).to_lower(), "won": win, "army": L.ARMY[sim.army[me]].name[0], "tuned": tuned, "code": code, "v": L.VERSION})

func show_end(code: String) -> void:
	menu.open("end", "", func() -> void:
		_leave()
		menu.show_main(), {"dim": true, "area": Rect2(145, 804, 1630, 270), "cols": 2, "width": 800.0, "tip_at": Vector2(960, 1070), "tip_align": 1})
	menu.add(Row.BUTTON, "PLAY AGAIN" if film.is_empty() else "WATCH AGAIN", func() -> void:
		if lock <= 0.0:
			restart(), "", Style.OK)
	menu.add(Row.BUTTON, "CHANGE MATCH", func() -> void:
		if lock <= 0.0:
			_leave()
			menu.show_play())
	var copy := menu.add(Row.BUTTON, "COPY RECORDING", func() -> void:
		DisplayServer.clipboard_set(code)
		menu.say("COPIED"))
	copy.dead = code == ""
	menu.add(Row.BUTTON, "MAIN MENU", func() -> void:
		if lock <= 0.0:
			_leave()
			menu.show_main())
	lock = 0.8
	menu.ready_page(0)

# ---- tuning, times, asset sheet, demo scene --------------------------------------------------
func show_tuning(back: Callable) -> void:
	var cols := 2 if menu.big() else 1
	menu.open("tuning", "TUNING", back, {"dim": playing, "area": Rect2(145 if cols == 2 else 560, 236, 1630 if cols == 2 else 800, 820), "cols": cols, "width": 800.0, "title_at": Vector2(960, 150), "tip_at": Vector2(960, 205), "tip_align": 1})
	for k in 4:
		var t: Array = Hud.TUNE[k]
		var n := menu.items.size()
		var i := menu.slider(str(t[0]).to_upper(), t[2], t[3], 0.05, hud.tuned[k], func() -> void:
			hud.tuned[k] = menu.items[n].value
			if playing and film.is_empty():
				_tune(k))
		i.percent = false
		i.digits = 2
	menu.add(Row.BUTTON, "COPY THE VALUES AS TEXT", func() -> void:
		DisplayServer.clipboard_set(hud.tune_text())
		menu.say("COPIED"))
	menu.add(Row.BUTTON, "ALL TO 1.00", func() -> void:
		for k in 4:
			hud.tuned[k] = 1.0
			if playing and film.is_empty():
				_tune(k)
		show_tuning(back))
	menu.add(Row.BUTTON, "DONE", back, "", Style.OK)
	menu.ready_page(0)

func toggle_times() -> void:
	hud.times_on = not hud.times_on
	hud.step_worst = 0.0

func show_sheet(back: Callable) -> void:
	menu.open("loading", "LOADING ...", Callable())
	var list := Assets.new()
	add_child(list)
	await list.prepare()
	menu.close()
	sheet = Sheet.new()
	sheet.themes = L.THEMES
	sheet.theme = theme()
	sheet.entries = list.entries(sheet.theme)
	var shown: Node2D = sheet
	sheet.set_theme = func(k: int) -> void: shown.entries = list.entries(k)
	sheet.ground = list.ground
	sheet.tree_exited.connect(list.queue_free)
	if back.is_valid():
		sheet.closed = func() -> void:
			sheet.queue_free()
			sheet = null
			back.call()
	menu_layer.add_child(sheet)

# one composed moment from the real game, the same on every load and in every theme: fixed seed, then frozen
func _demo_scene(theme: String) -> void:
	var look := 0 if theme == "medieval" else 1
	opt = {"army": 0, "foe": 1, "level": 2, "look": look, "foe_look": look, "color": 0, "foe_color": 1, "art": {"retro": "", "comic": "comic"}.get(theme, "painted")}
	await start(7)
	playing = false
	sim.no_win = true
	var mid := Vector2(sim.map.villages[0][0], sim.map.villages[0][1])
	for k in 2:
		var u: Array = D.ARMIES[sim.army[k]].units
		var ids := Lib.army(sim, k, {u[0]: 6, u[1]: 4, u[2]: 3, u[3]: 3, u[4]: 3, u[5]: 2, u[6]: 1, u[7]: 1}, mid.x + (-12.0 if k == 0 else 12.0), mid.y - 3.0, 1.9)
		sim.order(k, [Sim.O_AMOVE, ids, int((mid.x + (4.0 if k == 0 else -4.0)) * 100.0), int(mid.y * 100.0), -1, 0])
	world.show_all = true
	world.cam = mid
	world.zoom = 42.0 * _scale()
	for n in 110:
		_step()
		world.frame(1.0, STEP)
	hud.visible = false
	touch.visible = false

# ---- camera ----------------------------------------------------------------------------------
func _camera(dt: float) -> void:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_LEFT):
		v.x -= 1
	if Input.is_physical_key_pressed(KEY_RIGHT):
		v.x += 1
	if Input.is_physical_key_pressed(KEY_UP):
		v.y -= 1
	if Input.is_physical_key_pressed(KEY_DOWN):
		v.y += 1
	if set_.edge and not touch.enabled and inside and not pilot and get_window().has_focus() and drag_from.x < 0 and mouse.x >= 0:
		if mouse.x < 5:
			v.x -= 1
		elif mouse.x > world.view.x - 6:
			v.x += 1
		if mouse.y < 5:
			v.y -= 1
		elif mouse.y > world.view.y - 6:
			v.y += 1
	if v != Vector2.ZERO:
		_look_at(world.cam + v.normalized() * dt * 950.0 * unit() / world.zoom)

func _look_at(p: Vector2) -> void:
	world.cam = p.clamp(Vector2(4, 4), Vector2(sim.S - 4, sim.S - 2) if sim else Vector2(156, 158))

func _zoom(f: float, at: Vector2) -> void:
	var before := world.to_tile(at)
	world.zoom = clampf(world.zoom * f, 13.0 * unit(), 64.0 * unit())
	_look_at(world.cam + before - world.to_tile(at))

# ---- choosing --------------------------------------------------------------------------------
func _clean() -> void:
	var l: Array = []
	for i in sel:
		if sim.alive[i] == 1 and sim.gen[i] == gens.get(i, -1) and (sim.side[i] == me or world.visible_(i)):
			l.append(i)
	if l.size() != sel.size():
		_select(l)

func _select(l: Array) -> void:
	sel = l
	gens.clear()
	world.selected.clear()
	for i in l:
		gens[i] = sim.gen[i]
		world.selected[i] = 1

func pick(p: Vector2, wide := 0.0) -> int:    # what is under the pointer, wide: more room for a finger
	var best := -1
	var bd := 1e9
	for i in sim.n_units:
		if sim.alive[i] != 1 or not world.visible_(i):
			continue
		var q := world.at(i)
		q.y -= 2.0 if Sim.t_role[sim.type[i]] == 3 else 0.45
		var d := q.distance_to(p)
		if d < Sim.t_rad[sim.type[i]] + 0.35 + wide and d < bd:
			bd = d
			best = i
	if best >= 0:
		return best
	for i in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[i] == 1 and (sim.known[me][i] or world.show_all):
			var z := Sim.t_rad[sim.type[i]]
			if absf(sim.px[i] - p.x) < z and p.y < sim.py[i] + z and p.y > sim.py[i] - z - 0.8:
				return i
	return -1

func _hover() -> void:
	world.hover = -1
	world.ghost = {}
	world.aim = {}
	if menu.page != "":
		return
	if touch.enabled:                             # a finger does not hover: only the building that waits for its place
		if hud.mode == "build" and touch.ghost.x >= 0.0:
			var at := _ghost_cell(touch.ghost)
			world.ghost = {"type": build_type, "x": at.x, "y": at.y, "ok": sim.can_place(me, build_type, at.x, at.y) == ""}
		return
	if mouse.x < 0:
		return
	var p := world.to_tile(mouse)
	if hud.mode == "build" and not hud.covers(mouse):
		var c := _ghost_cell(p)
		world.ghost = {"type": build_type, "x": c.x, "y": c.y, "ok": sim.can_place(me, build_type, c.x, c.y) == ""}
	elif hud.mode == "power":
		world.aim = {"x": p.x, "y": p.y, "r": D.ARMIES[sim.army[me]].power.radius}
	elif not hud.covers(mouse):
		world.hover = pick(p)

func _ghost_cell(p: Vector2) -> Vector2i:
	var z: int = Sim.ty_def[build_type].size
	return Vector2i(roundi(p.x - z * 0.5), roundi(p.y - z * 0.5))

func _box(a: Vector2, b: Vector2, add: bool) -> void:
	var r := Rect2(a, Vector2.ZERO).expand(b)
	var squads: Array = []
	var builders: Array = []
	var porters: Array = []
	for i in sim.n_units:
		if sim.alive[i] == 1 and sim.side[i] == me:
			var p := world.to_screen(world.at(i) - Vector2(0, 0.4))
			if r.grow(4).has_point(p):
				match Sim.t_role[sim.type[i]]:
					1: porters.append(i)
					2: builders.append(i)
					_: squads.append(i)
	var l := squads if squads.size() else builders if builders.size() else porters
	if add:
		for i in sel:
			if i < Sim.UMAX and not l.has(i):
				l.append(i)
	if l.size() or not add:
		_select(l)

func _click(p: Vector2, add: bool, all: bool, wide := 0.0) -> void:
	var i := pick(world.to_tile(p), wide)
	var twice: bool = clock - last_click[0] < 0.35 and last_click[1] == i
	last_click = [clock, i]
	if i < 0:
		if not add:
			_select([])
		return
	if (twice or all) and sim.side[i] == me:
		var l: Array = []
		var from := 0 if i < Sim.UMAX else Sim.UMAX
		var to := sim.n_units if i < Sim.UMAX else Sim.UMAX + sim.n_builds
		for j in range(from, to):
			if sim.alive[j] == 1 and sim.side[j] == me and sim.type[j] == sim.type[i] and Rect2(Vector2.ZERO, world.view).has_point(world.to_screen(world.at(j))):
				l.append(j)
		_select(l)
		return
	if add and sim.side[i] == me and sel.size() and sim.side[sel[0]] == me:
		var l := sel.duplicate()
		if l.has(i):
			l.erase(i)
		elif (l[0] < Sim.UMAX) == (i < Sim.UMAX):
			l.append(i)
		_select(l)
		return
	_select([i])

func _group_key(k: int, set_it: bool, add: bool) -> void:
	if set_it:
		groups[k] = _named(sel)
		hud.say("Group %d: %d" % [k, sel.size()], L.C.accent)
	elif add:
		var l: Array = groups.get(k, [])
		for e in _named(sel):
			if not l.has(e):
				l.append(e)
		groups[k] = l
		hud.say("Group %d: %d" % [k, l.size()], L.C.accent)
	else:
		var l: Array = []
		for e in groups.get(k, []):
			if sim.alive[e[0]] == 1 and sim.gen[e[0]] == e[1]:
				l.append(e[0])
		if l.is_empty():
			return
		if hud.mode == "build":
			_cancel()
		_select(l)
		if clock - last_group[0] < 0.4 and last_group[1] == k:
			var m := Vector2.ZERO
			for i in l:
				m += Vector2(sim.px[i], sim.py[i])
			_look_at(m / l.size())
		last_group = [clock, k]

func _named(l: Array) -> Array:
	var r: Array = []
	for i in l:
		if sim.side[i] == me:
			r.append([i, sim.gen[i]])
	return r

# ---- a finger --------------------------------------------------------------------------------
func tap(at: Vector2) -> void:                  # chooses, or does the sensible thing with what is chosen
	var p := world.to_tile(at)
	match hud.mode:
		"build":
			var c := _ghost_cell(p)
			var waiting: bool = touch.ghost.x >= 0.0 and Vector2(_ghost_cell(touch.ghost) - c).length() <= Sim.ty_def[build_type].size * 0.6
			if waiting:
				place(touch.ghost)
			else:
				touch.ghost = p
		"amove", "power":
			strike(p)
		_:
			var i := pick(p, 0.5)
			if i >= 0 and sim.side[i] == me and not (_mine() and _works_on(i)):
				_click(at, false, false, 0.5)
			elif _mine():
				_smart(p, false)
			elif i >= 0:
				_click(at, false, false, 0.5)
			else:
				_select([])

# whether a tap on an own building is an order for what is chosen: help to build or repair, or gather
func _works_on(i: int) -> bool:
	if i < Sim.UMAX:
		return false
	for k in sel:
		if k < Sim.UMAX:
			if Sim.t_role[sim.type[k]] == 2 and (sim.done[i] < 1.0 or sim.hp[i] < Sim.t_hp[sim.type[i]]):
				return true
			if Sim.t_role[sim.type[k]] == 1 and Sim.keys[sim.type[i]] == "granary":
				return true
	return false

func strike(p: Vector2) -> void:                # attack-move or the power of the army, at a place
	if hud.mode == "amove":
		_order(Sim.O_AMOVE, p)
		world.markers.append([p, L.C.danger, world.clock])
		sound.play("yes", world.looks[me], 0.5)
	else:
		_order(Sim.O_POWER, p)
	_cancel()

func whole_army() -> void:
	var l: Array = []
	for i in sim.n_units:
		if sim.alive[i] == 1 and sim.side[i] == me and Sim.t_pop[sim.type[i]] > 0:
			l.append(i)
	_select(l)

func jump_alarm() -> void:
	_look_at(alarm_at if alarm_at.x >= 0 else Vector2(sim.map.starts[me][0], sim.map.starts[me][1]))

func toggle_help() -> void:
	hud.help = not (hud.help and clock < hud.help_until)
	hud.help_until = clock + 9999.0

# ---- orders ----------------------------------------------------------------------------------
func _mine() -> bool:
	return film.is_empty() and sel.size() > 0 and sim.side[sel[0]] == me

func act(o: Array) -> void:                    # with others an order goes over the network first
	if match_:
		if not match_.send(o):
			hud.say("No connection", L.C.danger)
	else:
		sim.order(me, o)

func _order(kind: int, p := Vector2.ZERO, k := -1, queued := false) -> void:
	act([kind, sel.duplicate(), int(p.x * 100.0), int(p.y * 100.0), k, int(queued)])

func _smart(p: Vector2, queued: bool, on_map := false) -> void:       # the right button: the sensible thing for this place
	if not _mine():
		return
	var look: int = world.looks[me]
	var e := -1 if on_map else pick(p)
	var store := -1
	for k in sim.stock.size():
		if absf(sim.map.stores[k][0] - p.x) < 2.6 and absf(sim.map.stores[k][1] - p.y) < 2.6:
			store = k
	if sel[0] >= Sim.UMAX:
		_order(Sim.O_RALLY, p, store)
		world.markers.append([p, L.C.accent, world.clock])
		sound.play("yes", look, 0.4)
		return
	if e >= 0 and sim.foes(sim.side[e], me):
		_order(Sim.O_ATTACK, p, e, queued)
		world.markers.append([Vector2(sim.px[e], sim.py[e]), L.C.danger, world.clock])
		sound.play("yes", look, 0.5)
		return
	var porters: Array = []
	var builders: Array = []
	var rest: Array = []
	for i in sel:
		match Sim.t_role[sim.type[i]]:
			1: porters.append(i)
			2: builders.append(i)
			_: rest.append(i)
	var at := [int(p.x * 100.0), int(p.y * 100.0)]
	if porters.size() and (store >= 0 or (e >= Sim.UMAX and Sim.keys[sim.type[e]] == "granary")):
		act([Sim.O_GATHER, porters, at[0], at[1], store, 0])
		porters = []
	if builders.size() and e >= Sim.UMAX and (sim.done[e] < 1.0 or sim.hp[e] < Sim.t_hp[sim.type[e]]):
		act([Sim.O_HELP, builders, at[0], at[1], e, int(queued)])
		builders = []
	rest.append_array(porters)
	rest.append_array(builders)
	if rest.size():
		act([Sim.O_MOVE, rest, at[0], at[1], -1, int(queued)])
	world.markers.append([p, L.C.ok, world.clock])
	sound.play("yes", look, 0.4)

func _cancel() -> void:
	hud.mode = ""
	build_type = -1
	if touch:
		touch.ghost = Vector2(-1, -1)

func place(p: Vector2, again := false) -> void:       # the waiting building goes here
	var c := _ghost_cell(p)
	var why := sim.can_place(me, build_type, c.x, c.y)
	if why != "":
		hud.say({"koku": "Not enough koku", "blocked": "No room here", "unknown ground": "Nobody has seen this place yet"}.get(why, hud._why(why)), L.C.danger)
		sound.play("no", 0, 0.6)
		return
	_order(Sim.O_BUILD, Vector2(c.x + 0.5, c.y + 0.5), build_type, again)
	sound.play("yes", world.looks[me], 0.6)
	if not again:
		_cancel()

func _command(id: String, arg: int) -> void:
	match id:
		"menu":
			_pause()
		"error":
			sound.play("no", 0, 0.6)
		"build":
			if sim.koku[me] < Sim.t_cost[arg] * D.DOWN:
				hud.say("Not enough koku: %d needed to start" % int(Sim.t_cost[arg] * D.DOWN), L.C.danger)
				sound.play("no", 0, 0.6)
				return
			hud.mode = "build"
			build_type = arg
		"amove", "power":
			hud.mode = id
		"stop":
			_order(Sim.O_STOP)
		"stance":
			_order(Sim.O_STANCE, Vector2.ZERO, arg)
		"train", "train5":
			for k in 5 if id == "train5" else 1:
				if sim.koku[me] < Sim.t_cost[arg] * (k + 1):
					if k == 0:
						hud.say("Not enough koku", L.C.danger)
						sound.play("no", 0, 0.6)
					break
				_order(Sim.O_TRAIN, Vector2.ZERO, arg)
		"cancel":
			_order(Sim.O_CANCEL, Vector2.ZERO, arg)
		"sell":
			_order(Sim.O_SELL)
		"only":
			_select(sel.filter(func(i: int) -> bool: return sim.type[i] == arg))
		"rspeed":
			speed = arg

func _tune(k: int) -> void:
	if k == 0:
		speed = hud.tuned[0]
	else:
		sim.order(me, [Sim.O_TUNE, [], int(hud.tuned[k] * 100.0), 0, k - 1, 0])

func _pause() -> void:
	if not playing or sim.winner >= 0 or menu.page != "":
		return
	_cancel()
	touch.reset()
	if match_:                                   # nothing stops: only settings, or leaving
		menu.show_leave("Your troops and buildings will be gone." if match_.net.you >= 0 and sim.out[me] == 0 else "", match_.leave)
		return
	autosave()
	paused = true
	menu.show_pause()

# ---- input -----------------------------------------------------------------------------------
func _input(ev: InputEvent) -> void:
	if demo == "scene" or sheet != null:
		return
	if ev is InputEventScreenTouch and ev.pressed:
		touch.enabled = true
	elif (ev is InputEventKey or ev is InputEventJoypadButton) and ev.pressed and not touch.forced:
		touch.enabled = false
	var fake: bool = ev is InputEventMouse and ev.device == InputEvent.DEVICE_ID_EMULATION     # a finger that the engine also reports as a mouse
	if ev is InputEventMouse and not fake:
		mouse = ev.position
		inside = true
		if ev is InputEventMouseButton and ev.pressed and not touch.forced:
			touch.enabled = false
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not fake:
		hud.held = ev.pressed
	if menu.page != "":
		if ev is InputEventKey and ev.pressed and not ev.echo:
			match ev.physical_keycode:
				KEY_F11: _full_screen()
				KEY_F3: toggle_times()
				KEY_F1 when match_ == null:
					if menu.page == "tuning":
						menu.back()
					elif menu.page == "pause" or (menu.page == "main" and not held):
						show_tuning(menu.show_pause if menu.page == "pause" else menu.show_main)
				KEY_ESCAPE:
					menu.back()
				_:
					return
			get_viewport().set_input_as_handled()
		return
	if not playing:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			touch.down(ev.index, ev.position)
		else:
			touch.up(ev.index)
		get_viewport().set_input_as_handled()
	elif ev is InputEventScreenDrag:
		touch.move(ev.index, ev.position)
	elif fake:
		return
	elif ev is InputEventMouseMotion:
		if panning:
			_look_at(world.cam - ev.relative / world.zoom)
	elif ev is InputEventMouseButton:
		_mouse_button(ev)
	elif ev is InputEventKey and ev.pressed:
		_key(ev)
		get_viewport().set_input_as_handled()

func _mouse_button(ev: InputEventMouseButton) -> void:
	var p := world.to_tile(ev.position)
	var over: bool = hud.covers(ev.position)
	match ev.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if ev.pressed:
				_zoom(1.12, ev.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			if ev.pressed:
				_zoom(1.0 / 1.12, ev.position)
		MOUSE_BUTTON_MIDDLE:
			panning = ev.pressed
		MOUSE_BUTTON_LEFT:
			if ev.pressed:
				var on_map := hud.map_rect.has_point(ev.position)
				if over and not (on_map and hud.mode != ""):
					hud.pressed = true
					return
				if on_map:
					p = (ev.position - hud.map_rect.position) / hud.map_rect.size.x * sim.S
				match hud.mode:
					"build":
						place(p, ev.shift_pressed)
					"amove":
						_order(Sim.O_AMOVE, p, -1, ev.shift_pressed)
						world.markers.append([p, L.C.danger, world.clock])
						sound.play("yes", world.looks[me], 0.5)
						if not ev.shift_pressed:
							_cancel()
					"power":
						_order(Sim.O_POWER, p)
						_cancel()
					_:
						drag_from = ev.position
			elif drag_from.x >= 0:
				var a := drag_from
				drag_from = Vector2(-1, -1)
				if a.distance_to(ev.position) > 7.0 * _scale():
					_box(a, ev.position, ev.shift_pressed)
				else:
					_click(ev.position, ev.shift_pressed, ev.ctrl_pressed)
		MOUSE_BUTTON_RIGHT:
			if not ev.pressed:
				return
			if hud.mode != "":
				_cancel()
			elif hud.map_rect.has_point(ev.position):
				_smart((ev.position - hud.map_rect.position) / hud.map_rect.size.x * sim.S, ev.shift_pressed, true)
			elif not over:
				_smart(p, ev.shift_pressed)

func _key(ev: InputEventKey) -> void:
	var k := ev.physical_keycode
	if ev.echo:
		return
	if k >= KEY_1 and k <= KEY_9:
		var n := k - KEY_1 + 1
		_group_key(n, ev.ctrl_pressed or hud.mode == "group", ev.shift_pressed)
		if hud.mode == "group":
			hud.mode = ""
		return
	var slot: int = Hud.GRID.find(k)
	if slot >= 0 and not ev.ctrl_pressed and hud.press_slot(slot, ev.shift_pressed):
		sound.play("click", 0, 0.4)
		return
	match k:
		KEY_ESCAPE:
			if hud.mode != "":
				_cancel()
			elif sel.size():
				_select([])
			else:
				_pause()
		KEY_P:
			_pause()
		KEY_G:
			if sel.size():
				hud.mode = "group"
		KEY_H:
			toggle_help()
		KEY_SPACE:
			jump_alarm()
		KEY_PERIOD:
			_idle_builder()
		KEY_F2:
			whole_army()
		KEY_TAB:
			_next_building()
		KEY_F1:
			if match_ == null:
				paused = true
				show_tuning(resume)
		KEY_F3:
			toggle_times()
		KEY_F11:
			_full_screen()

func _full_screen() -> void:
	menu.prefs.video.full = not menu.prefs.video.full
	menu.prefs.save()
	menu.apply_prefs()

func _idle_builder() -> void:
	var l: Array = []
	for i in sim.n_units:
		if sim.alive[i] == 1 and sim.side[i] == me and Sim.t_role[sim.type[i]] == 2 and sim.job[i] == Sim.IDLE:
			l.append(i)
	if l.is_empty():
		hud.say("All builders are busy", L.C.muted)
		return
	idle_turn += 1
	var i: int = l[idle_turn % l.size()]
	_select([i])
	_look_at(Vector2(sim.px[i], sim.py[i]))

func _next_building() -> void:                # steps through everything that can train
	var l: Array = []
	for i in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[i] == 1 and sim.side[i] == me and sim.done[i] >= 1.0 and Sim.keys[sim.type[i]] in ["keep", "granary", "dojo", "yard", "sky"]:
			l.append(i)
	if l.is_empty():
		return
	var at := l.find(sel[0]) if sel.size() else -1
	_select([l[(at + 1) % l.size()]])
