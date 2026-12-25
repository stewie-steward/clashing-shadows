extends Node
# Ties everything together: steps the rules, feeds the computer general, draws, and turns input into orders.
const L = preload("res://ui/look.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const General = preload("res://bot/general.gd")
const World = preload("res://ui/world.gd")
const Hud = preload("res://ui/hud.gd")
const Menu = preload("res://ui/menu.gd")
const Sound = preload("res://ui/sound.gd")
const Replay = preload("res://rules/replay.gd")
const STEP := 0.05

var sim: Sim
var bot: General
var second: General                          # a general for the own side too, when a match is only watched
var world: World
var hud: Hud
var menu: Menu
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
var film := {}                                # a recording that is being watched
var film_at := 0

func _ready() -> void:
	web = OS.has_feature("web")
	RenderingServer.set_default_clear_color(L.C.bg2)
	world = World.new()
	add_child(world)
	layer = CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	menu = Menu.new()
	for c in [hud, menu]:
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.web = web
		layer.add_child(c)
	hud.command.connect(_command)
	hud.look_at.connect(_look_at)
	menu.chose.connect(_menu)
	sound = Sound.new()
	add_child(sound)
	for c in [hud, menu]:
		c.on_click = func() -> void: sound.play("click", 0, 0.5)
	world.visible = false
	hud.visible = false
	if web:
		menu.set_.edge = false
	_load_settings()
	menu.open("main")
	var args := OS.get_cmdline_user_args()
	if web:
		var q: Variant = JavaScriptBridge.eval("location.search")
		if q is String:
			for a in q.trim_prefix("?").split("&", false):
				args.append("--" + a)
	for a in args:
		if a.begins_with("--pilot"):
			pilot = load("res://tests/pilot.gd").new()
			pilot.main = self
			pilot.what = a.get_slice("=", 1) if "=" in a else "tour"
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

# ---- settings --------------------------------------------------------------------------------
func _load_settings() -> void:
	var f := ConfigFile.new()
	if f.load("user://settings.cfg") == OK:
		for k in menu.set_:
			menu.set_[k] = f.get_value("settings", k, menu.set_[k])
		for k in menu.opt:
			menu.opt[k] = f.get_value("match", k, menu.opt[k])
	if web:
		menu.set_.full = false
	_apply_settings()

func _apply_settings() -> void:
	sound.volume = menu.set_.volume
	world.calm = menu.set_.calm
	if DisplayServer.get_name() != "headless":
		var full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
		if full != menu.set_.full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if menu.set_.full else DisplayServer.WINDOW_MODE_WINDOWED)

func _save_settings() -> void:
	if pilot:
		return
	var f := ConfigFile.new()
	for k in menu.set_:
		f.set_value("settings", k, menu.set_[k])
	for k in menu.opt:
		f.set_value("match", k, menu.opt[k])
	f.save("user://settings.cfg")

# ---- menu and match --------------------------------------------------------------------------
func _menu(what: String) -> void:
	match what:
		"start":
			_save_settings()
			start(int(Time.get_unix_time_from_system()) & 0xFFFFFF)
		"restart":
			start(int(Time.get_unix_time_from_system()) & 0xFFFFFF)
		"continue":
			paused = false
			menu.close_()
		"settings":
			_apply_settings()
			_save_settings()
		"surrender":
			paused = false
			menu.close_()
			sim.order(me, [Sim.O_SURRENDER, [], 0, 0, -1, 0])
		"menu", "setup":
			playing = false
			paused = false
			world.visible = false
			hud.visible = false
			menu.open("main" if what == "menu" else "play")
		"copy":
			DisplayServer.clipboard_set(Replay.write(sim, match_seed, {"looks": world.looks, "colors": [menu.opt.color, menu.opt.foe_color]}))
			menu.say("Copied")
		"paste":
			var code: Variant = JavaScriptBridge.eval("prompt('Paste the code of a recording') || ''") if web else DisplayServer.clipboard_get()
			var d := Replay.read(code if code is String else "")
			if d.is_empty():
				menu.say("Copy the code of a recording first (it starts with %s)" % Replay.MARK.trim_suffix(".") if not web else "This is no recording for this version")
			else:
				start(int(d.seed), {}, d)
		"quit":
			get_tree().quit()

func start(seed_: int, map := {}, film_ := {}) -> void:
	film = film_
	film_at = 0
	menu.busy = true
	menu.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var o: Dictionary = menu.opt.duplicate()
	if film.size():
		o.army = int(film.armies[0])
		o.foe = int(film.armies[1])
		var e: Dictionary = film.get("extra", {})
		if e.has("looks") and e.has("colors"):
			o.look = clampi(int(e.looks[0]), 0, 1)
			o.foe_look = clampi(int(e.looks[1]), 0, 1)
			o.color = clampi(int(e.colors[0]), 0, 7)
			o.foe_color = clampi(int(e.colors[1]), 0, 7)
	match_seed = seed_
	sim = Sim.new(seed_, [o.army, o.foe], Map.valley() if map.is_empty() else map)
	sim.want_events = true
	bot = General.new(sim, 1, o.level, seed_)
	second = null
	hud.watch = film.size() > 0
	var looks := [o.look, o.foe_look]
	var teams := [L.TEAMS[o.color], L.TEAMS[o.foe_color]]
	world.visible = true
	await world.prepare(sim, me, looks, teams)
	sel = []
	gens.clear()
	groups.clear()
	acc = 0.0
	step_us.clear()
	alarm_at = Vector2(-1, -1)
	world.show_all = film.size() > 0
	world.cam = Vector2(sim.map.starts[me][0], sim.map.starts[me][1]) + Vector2(0, 1)
	world.zoom = 34.0 * _scale()
	hud.setup(sim, me, world, looks, teams)
	hud.groups = groups
	speed = hud.tuned[0]
	if film.is_empty():
		for k in range(1, 4):
			if hud.tuned[k] != 1.0:
				_tune(k)
	hud.visible = true
	menu.busy = false
	menu.close_()
	paused = false
	playing = true
	_cancel()
	sound.play("start", 0, 0.7)
	if film.is_empty():
		hud.say("Build a %s next to the yellow storehouse." % L.text(o.army, "granary", o.look), L.C.accent)

func _scale() -> float:
	return maxf(0.5, minf(get_window().size.x / 1500.0, get_window().size.y / 900.0))

func _process(dt: float) -> void:
	clock += dt
	var full := Vector2(get_window().size)
	world.view = full
	for c in [hud, menu]:
		c.size = full
		c.u = _scale() * menu.set_.ui
		c.mouse = mouse
	hud.now = clock
	if menu.page != "":
		menu.queue_redraw()
	if not playing:
		return
	if not paused and sim.winner < 0:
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
		if not menu.set_.calm:
			world.position += Vector2(sin(clock * 71.0), cos(clock * 83.0)) * shake * 7.0
	hud.sel = sel
	hud.speed = speed
	hud.box_from = drag_from
	hud.queue_redraw()

func _step() -> void:
	world.before_step()
	if film.size():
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
	if film.size() and sim.t >= int(film.steps) and sim.winner < 0:      # a recording can end before the match does
		sim.winner = me
		sim.how = "end"

func _event(e: Array) -> void:
	var seen := true
	if e[0] == Sim.EV_SHOT:
		seen = world.visible_(e[1]) or world.visible_(e[2])
		e.append(sim.side[e[1]])
	elif e[0] == Sim.EV_BLAST:
		seen = sim.seen[me][int(e[4]) * 160 + int(e[3])] >= sim.t / 10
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
			hud.say("You hold a village." if e[2] == me else "The enemy took a village.", L.C.ok if e[2] == me else L.C.danger)
		Sim.EV_POWER:
			hud.pings.append([Vector2(e[3], e[4]), clock, L.C.honour])
			hud.say("%s: %s" % ["You" if e[2] == me else "Enemy", L.ARMY[e[1]].power[world.looks[e[2]]]], L.C.honour)

func _goals() -> void:
	hud.goals[0] = hud.goals[0] or sim.have[me].has("granary")
	hud.goals[1] = hud.goals[1] or sim.have[me].has("dojo")
	hud.goals[2] = hud.goals[2] or sim.pop[me] >= 4
	hud.goals[3] = hud.goals[3] or sim.villages[me] > 0

func _finish() -> void:
	var win := sim.winner == me
	sound.play("win" if win else "lose", 0, 1.0)
	_cancel()
	world.show_all = true
	world.fog_tex = null
	var foe: String = L.ARMY[sim.army[1 - me]].name[0]
	var how: String = {"keep": "The enemy's keep has fallen." if win else "Your keep has fallen.", "villages": "Three villages held for ten minutes." if win else "The enemy held three villages for ten minutes.",
		"surrender": "The %s general gave up." % foe if win else "You surrendered.", "end": "The recording ends here."}[sim.how]
	menu.result = {"win": win, "how": how, "time": L.clock(sim.t), "history": sim.history, "me": me, "teams": world.teams,
		"earned": [int(sim.earned[0]), int(sim.earned[1])], "lost": [int(sim.lost_value[0]), int(sim.lost_value[1])], "villages": [sim.villages[0], sim.villages[1]], "steps": sim.t}
	menu.open("end")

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
	if menu.set_.edge and inside and not pilot and get_window().has_focus() and drag_from.x < 0 and mouse.x >= 0:
		if mouse.x < 5:
			v.x -= 1
		elif mouse.x > world.view.x - 6:
			v.x += 1
		if mouse.y < 5:
			v.y -= 1
		elif mouse.y > world.view.y - 6:
			v.y += 1
	if v != Vector2.ZERO:
		_look_at(world.cam + v.normalized() * dt * 950.0 * _scale() / world.zoom)

func _look_at(p: Vector2) -> void:
	world.cam = p.clamp(Vector2(4, 4), Vector2(156, 158))

func _zoom(f: float, at: Vector2) -> void:
	var before := world.to_tile(at)
	world.zoom = clampf(world.zoom * f, 13.0 * _scale(), 64.0 * _scale())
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

func pick(p: Vector2) -> int:                 # what is under the pointer
	var best := -1
	var bd := 1e9
	for i in sim.n_units:
		if sim.alive[i] != 1 or not world.visible_(i):
			continue
		var q := world.at(i)
		q.y -= 2.0 if Sim.t_role[sim.type[i]] == 3 else 0.45
		var d := q.distance_to(p)
		if d < Sim.t_rad[sim.type[i]] + 0.35 and d < bd:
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
	if mouse.x < 0 or menu.page != "":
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

func _click(p: Vector2, add: bool, all: bool) -> void:
	var i := pick(world.to_tile(p))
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

# ---- orders ----------------------------------------------------------------------------------
func _mine() -> bool:
	return film.is_empty() and sel.size() > 0 and sim.side[sel[0]] == me

func _order(kind: int, p := Vector2.ZERO, k := -1, queued := false) -> void:
	sim.order(me, [kind, sel.duplicate(), int(p.x * 100.0), int(p.y * 100.0), k, int(queued)])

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
	if e >= 0 and sim.side[e] != me:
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
		sim.order(me, [Sim.O_GATHER, porters, at[0], at[1], store, 0])
		porters = []
	if builders.size() and e >= Sim.UMAX and (sim.done[e] < 1.0 or sim.hp[e] < Sim.t_hp[sim.type[e]]):
		sim.order(me, [Sim.O_HELP, builders, at[0], at[1], e, int(queued)])
		builders = []
	rest.append_array(porters)
	rest.append_array(builders)
	if rest.size():
		sim.order(me, [Sim.O_MOVE, rest, at[0], at[1], -1, int(queued)])
	world.markers.append([p, L.C.ok, world.clock])
	sound.play("yes", look, 0.4)

func _cancel() -> void:
	hud.mode = ""
	build_type = -1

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
		"tune":
			_tune(arg)

func _tune(k: int) -> void:
	if k == 0:
		speed = hud.tuned[0]
	else:
		sim.order(me, [Sim.O_TUNE, [], int(hud.tuned[k] * 100.0), 0, k - 1, 0])

func _pause() -> void:
	if not playing or sim.winner >= 0:
		return
	_cancel()
	paused = true
	menu.open("pause")

# ---- input -----------------------------------------------------------------------------------
func _input(ev: InputEvent) -> void:
	if ev is InputEventMouse:
		mouse = ev.position
		inside = true
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		menu.held = ev.pressed
		hud.held = ev.pressed
	if menu.page != "":
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			menu.pressed = true
		elif ev is InputEventKey and ev.pressed:
			match ev.physical_keycode:
				KEY_UP: menu.focus -= 1
				KEY_DOWN, KEY_TAB: menu.focus += 1
				KEY_LEFT: menu.step_x = -1
				KEY_RIGHT: menu.step_x = 1
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					if not ev.echo:
						menu.enter = true
				KEY_ESCAPE:
					if not ev.echo:
						menu.escape()
				KEY_F11: _full_screen()
		return
	if not playing:
		return
	if ev is InputEventMouseMotion:
		if panning:
			_look_at(world.cam - ev.relative / world.zoom)
	elif ev is InputEventMouseButton:
		_mouse_button(ev)
	elif ev is InputEventKey and ev.pressed:
		_key(ev)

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
					p = (ev.position - hud.map_rect.position) / hud.map_rect.size.x * 160.0
				match hud.mode:
					"build":
						var c := _ghost_cell(p)
						var why := sim.can_place(me, build_type, c.x, c.y)
						if why != "":
							hud.say({"koku": "Not enough koku", "blocked": "No room here", "unknown ground": "Nobody has seen this place yet"}.get(why, hud._why(why)), L.C.danger)
							sound.play("no", 0, 0.6)
							return
						_order(Sim.O_BUILD, Vector2(c.x + 0.5, c.y + 0.5), build_type, ev.shift_pressed)
						sound.play("yes", world.looks[me], 0.6)
						if not ev.shift_pressed:
							_cancel()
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
				_smart((ev.position - hud.map_rect.position) / hud.map_rect.size.x * 160.0, ev.shift_pressed, true)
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
			hud.help = not (hud.help and clock < hud.help_until)
			hud.help_until = clock + 9999.0
		KEY_SPACE:
			if alarm_at.x >= 0:
				_look_at(alarm_at)
			else:
				_look_at(Vector2(sim.map.starts[me][0], sim.map.starts[me][1]))
		KEY_PERIOD:
			_idle_builder()
		KEY_F2:
			var l: Array = []
			for i in sim.n_units:
				if sim.alive[i] == 1 and sim.side[i] == me and Sim.t_pop[sim.type[i]] > 0:
					l.append(i)
			_select(l)
		KEY_TAB:
			_next_building()
		KEY_F1:
			hud.tuning = not hud.tuning
		KEY_F3:
			hud.fps_on = not hud.fps_on
			hud.step_worst = 0.0
		KEY_F11:
			_full_screen()

func _full_screen() -> void:
	menu.set_.full = not menu.set_.full
	_apply_settings()
	_save_settings()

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
