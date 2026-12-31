extends "res://ui/kit.gd"
# Everything in front of the battlefield: top line, map, selection, the grid of orders, notices, help, tuning.
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const Figures = preload("res://ui/figures.gd")
const GRID := [KEY_Q, KEY_W, KEY_E, KEY_R, KEY_A, KEY_S, KEY_D, KEY_F, KEY_Z, KEY_X, KEY_C, KEY_V]
const STANCES := ["Guard", "Chase", "Stand", "Hold fire"]
const STANCE_TEXT := ["Attack what comes near, then return.", "Follow enemies much further.", "Never move, only strike what is in reach.", "Do not attack at all."]

signal command(id: String, arg: int)
signal look_at(p: Vector2)
signal map_order(p: Vector2)

var sim: Sim
var me := 0
var world: Node2D
var looks := [0, 0]
var teams := []
var sel: Array = []                         # chosen units and buildings, set by the main scene
var mode := ""                              # what the next click does
var notices: Array = []                     # [text, time, colour]
var speed := 1.0
var paused := false
var times_on := false                      # F3
var fps_on := false                        # Settings > Video
var touch := false                         # fingers: compact layout, nothing that needs a mouse or a key
var pix := 1.0                             # screen pixels of one CSS pixel
var quiet := false                         # a menu lies over the battlefield
var box_to := Vector2.ZERO
var speed_rect := Rect2()
var help := true
var help_until := 90.0
var help_h := 440.0
var web := false
var groups: Dictionary = {}
var step_ms := 0.0
var step_worst := 0.0
var map_tex: ImageTexture
var map_im: Image
var base_im: Image
var map_rect := Rect2()
var pings: Array = []
var now := 0.0
var rate := 0.0
var rate_from := [0, 0.0]
var goals := [false, false, false, false, false]
var watch := false
var match_: Node                            # a match with others (ui/match.gd), else null
var box_from := Vector2(-1, -1)             # the choosing box starts here

func setup(s: Sim, player: int, w: Node2D, looks_: Array, teams_: Array) -> void:
	sim = s
	me = player
	world = w
	looks = looks_
	teams = teams_
	notices.clear()
	pings.clear()
	groups.clear()
	mode = ""
	help_until = now + 90.0
	help = true
	rate = 0.0
	rate_from = [0, 0.0]
	goals = [false, false, false, false, false]
	step_worst = 0.0
	paint_map()

func paint_map() -> void:                    # the ground of the small map, in the colours of the theme
	var z := sim.S
	base_im = Image.create(z, z, false, Image.FORMAT_RGB8)
	var col := [Color("55703a"), Color("2a4026"), Color("5e6066"), Color("2a6a94"), Color("9a865c"), Color("7e9440"), Color("b98a55")] if looks[me] == 0 else [Color("2a444a"), Color("162a33"), Color("3b4754"), Color("1c86b4"), Color("4d5a66"), Color("2a7a70"), Color("7c8a96")]
	for c in z * z:
		base_im.set_pixel(c % z, c / z, col[sim.map.ter[c]])
	map_tex = null

func say(s: String, col: Color = L.C.text) -> void:
	if notices.size() and notices[-1][0] == s and now - notices[-1][1] < 2.0:
		return
	notices.append([s, now, col])
	if notices.size() > 5:
		notices.pop_front()

func covers(p: Vector2) -> bool:
	var h := size.y
	if p.y < (50 if touch else 44) * read_u() or map_rect.grow(12 * u).has_point(p):
		return true
	if p.y > h - 178 * u and p.x > size.x - 330 * u:
		return true
	if p.y > h - 150 * u and p.x > map_rect.end.x and p.x < map_rect.end.x + 32 * u + panel_w() and sel.size() > 0:
		return true
	if watch and match_ == null and speed_rect.has_point(p):
		return true
	var t := read_u()
	return help and now < help_until and Rect2((help_x() - 12) * t, 54 * t, 430 * t, help_h + 10 * t).has_point(p)

# words at the top and in the first steps never get smaller than 11 pixels of the page
func read_u() -> float:
	return maxf(u, 0.85 * pix)

func panel_w() -> float:                      # the selection panel is only as wide as what it shows
	var room := size.x - 330 * u - map_rect.end.x - 32 * u
	if sel.is_empty():
		return room
	var kinds := {}
	for k in sel:
		kinds[sim.type[k]] = true
	var want := 560.0 if sel.size() == 1 or sel[0] >= Sim.UMAX else maxf(300.0, kinds.size() * 92.0 + 18.0)
	return minf(room, want * u)

func key_name(k: int) -> String:
	var c := DisplayServer.keyboard_get_label_from_physical(k as Key) if not web else k
	return OS.get_keycode_string(c as Key) if c != 0 else OS.get_keycode_string(k as Key)

func help_x() -> float:                       # with fingers it lies right of the buttons at the left
	return 176.0 if touch else 12.0

func name_of(ty: int, sd := -1) -> String:
	if sd < 0:
		sd = me
	return L.text(sim.army[sd], Sim.keys[ty], looks[sd])

# ---- the grid: what the selection can do -----------------------------------------------------
# Each entry: [slot, id, argument, label, icon type or sign, price, reason why not, hint]
func actions() -> Array:
	var a: Array = []
	if sel.is_empty() or sim.side[sel[0]] != me or watch:
		return a
	var first: int = sel[0]
	var ty := sim.type[first]
	var squads := false
	var builders := false
	for i in sel:
		if i < Sim.UMAX:
			if Sim.t_pop[sim.type[i]] > 0:
				squads = true
			elif Sim.t_role[sim.type[i]] == 2:
				builders = true
	if first >= Sim.UMAX:
		if sim.done[first] < 1.0:
			a.append([11, "cancel", -1, "Stop building", "x", 0, "", "Gives back what was paid."])
			return a
		var slot := 0
		var key := Sim.keys[ty]
		for un in ["builder", "porter"] + D.ARMIES[sim.army[me]].units:
			var t: int = Sim.tid[un]
			var d: Dictionary = D.UNITS[un]
			if d["from"] != key:
				continue
			var why := sim.can_train(me, t, first)
			a.append([slot, "train", t, name_of(t), t, d.cost, why, _unit_text(t)])
			slot += 1
		if key != "keep":
			a.append([10, "sell", -1, "Tear down", "sell", 0, "", "Gives back up to 40% of the price."])
		if slot:
			a.append([11, "cancel", -1, "Cancel last", "x", 0, "" if sim.queue[first].size() else "empty", "Gives back the full price."])
		return a
	if builders and not squads:
		for k in D.BUILD_ORDER.size():
			var t: int = Sim.tid[D.BUILD_ORDER[k]]
			var d := Sim.ty_def[t]
			var why := ""
			if d.has("needs") and not sim.have[me].has(d.needs):
				why = "needs " + L.text(sim.army[me], d.needs, looks[me])
			a.append([k, "build", t, name_of(t), t, d.cost, why, "%s\n%s%s" % [L.about(sim.army[me], Sim.keys[t]), "Fire %+d.  " % d.fire if d.fire else "", "%d s to build. A quarter is paid now, the rest while it goes up." % d.time]])
		a.append([9, "stop", 0, "Stop", "stop", 0, "", ""])
		return a
	if squads:
		var p: Dictionary = L.ARMY[sim.army[me]]
		var w := sim.power_wait(me)
		a.append([0, "power", 0, p.power[looks[me]], "power", 0, "" if w == 0 else ("needs %d honour" % int(D.HONOUR_POINT) if w < 0 else L.clock(w)), p.power_text])
		a.append([4, "amove", 0, "Attack-move", "amove", 0, "", "Walk there and fight everything on the way. Then click a place."])
		a.append([5, "stop", 0, "Stop", "stop", 0, "", "Drop all orders."])
		var st := sim.stance[first]
		a.append([6, "stance", 2 if st != 2 else 0, "Stand" if st != 2 else "Guard", "hold", 0, "", STANCE_TEXT[2]])
		a.append([7, "stance", (st + 1) % 4, STANCES[st], "stance", 0, "", "Now: %s. %s Press to change." % [STANCES[st], STANCE_TEXT[st]]])
	else:
		a.append([5, "stop", 0, "Stop", "stop", 0, "", "Drop all orders."])
	return a

func _unit_text(t: int) -> String:
	var k := Sim.keys[t]
	var d := Sim.ty_def[t]
	var s := L.about(sim.army[me], k)
	if d.has("dmg"):
		var good: Array = []
		var bad: Array = []
		for x in D.ARMOUR.size():
			var m: float = D.DMG[d.type][x]
			var n: String = ["light foot", "armour", "riders", "wagons", "buildings", "flyers"][x]
			if m >= 1.4:
				good.append(n)
			elif m <= 0.5:
				bad.append(n)
		if good.size():
			s += "\nGood against: " + ", ".join(good)
		if bad.size():
			s += "\nWeak against: " + ", ".join(bad)
		s += "\nHealth %d, damage %d every %.1f s, range %d, speed %.1f, places %d" % [d.hp, d.dmg, d.cd, int(d.range), d.speed, d.pop]
	return s + "\n%d s to train" % d.time

func press_slot(k: int, many := false) -> bool:
	for a in actions():
		if a[0] == k:
			if a[6] != "":
				say(_why(a[6]), L.C.danger)
				command.emit("error", 0)
			else:
				command.emit(a[1] + ("5" if many and a[1] == "train" else ""), a[2])
			return true
	return false

func _why(s: String) -> String:
	if s.begins_with("needs ") and D.BUILDINGS.has(s.substr(6)):
		return "Needs: " + L.text(sim.army[me], s.substr(6), looks[me])
	return s.capitalize() if s.length() < 12 else s.substr(0, 1).to_upper() + s.substr(1)

# ---- drawing ---------------------------------------------------------------------------------
func _draw() -> void:
	if sim == null:
		return
	begin()
	if match_:
		_keep_names()
	if box_from.x >= 0.0 and box_from.distance_to(box_to) > 7.0 * u:
		var r := Rect2(box_from, Vector2.ZERO).expand(box_to)
		draw_rect(r, Color(L.C.ok, 0.12))
		draw_rect(r, L.C.ok, false, 1.5 * u)
	_top()
	if match_:
		_players()
	_minimap()
	if sel.size():
		_selection()
	_grid()
	_notices()
	if help and now < help_until and not watch:
		_help()
	if watch and match_ == null:
		_replay_bar()
	if times_on or fps_on:
		text(Vector2(size.x - 14 * u, 64 * u), "%d frames a second   step %.2f ms, worst %.1f ms   figures %d" % [Engine.get_frames_per_second(), step_ms, step_worst, world.count], 15, L.C.ok, 2)
	if mode != "":
		var say_what: Dictionary = {"amove": "Attack-move: tap the goal", "build": "Tap a place, tap it again to build", "power": "Tap where it should strike"} if touch else {"amove": "Attack-move: click the goal", "build": "Click a place for the building", "power": "Click where it should strike", "group": "Now press a number to set the group"}
		text(Vector2(size.x * 0.5, size.y - 196 * u), say_what.get(mode, mode) + ("   (X: cancel)" if touch else "   (right click or Esc: cancel)"), 17, L.C.accent, 1, true)
	finish()

func _top() -> void:
	var was := u
	u = read_u()
	var compact := touch or u > was
	var bar := (48 if touch else 42) * u
	draw_rect(Rect2(0, 0, size.x, bar), Color(L.C.bg2, 0.9))
	draw_line(Vector2(0, bar), Vector2(size.x, bar), Color(L.C.line, 0.5), 1.5 * u)
	if sim.t - int(rate_from[0]) >= 100:
		var r: float = (sim.earned[me] - rate_from[1]) / (sim.t - int(rate_from[0])) * 1200.0
		rate = r if rate == 0.0 else lerpf(rate, r, 0.35)
		rate_from = [sim.t, sim.earned[me]]
	var y := 28 * u
	var x := 18 * u
	var show := func(x: float, label: String, value: String, col: Color, hint_: String) -> void:
		var w := wide(label, 13) + 7 * u + wide(value, 19, true)
		text(Vector2(x, y), label, 13, L.C.muted)
		text(Vector2(x + wide(label, 13) + 7 * u, y), value, 19, col, 0, true)
		hint(Rect2(x, 0, w, 42 * u), hint_)
	show.call(x, "KOKU", "%d" % int(sim.koku[me]), L.C.koku, "Rice money. Porters bring it from the storehouses, villages pay it by themselves.")
	x += (100 if compact else 130) * u
	if not compact:
		show.call(x, "A MINUTE", "+%d" % int(rate), L.C.koku.lightened(0.3), "What came in during the last seconds, for one minute.")
		x += 155 * u
	show.call(x, "PLACES", "%d / %d" % [sim.pop[me], sim.places], L.C.danger if sim.pop[me] >= sim.places else L.C.text, "Every squad takes one to four places.")
	x += (126 if compact else 150) * u
	show.call(x, "FIRE", "%+d" % sim.fire[me], L.C.danger if sim.fire[me] < 0 else L.C.fire, "Fire made minus fire needed. Below zero everything trains at half speed and turrets are slower. Build a %s." % L.text(sim.army[me], "kiln", looks[me]))
	x += (74 if compact else 105) * u
	show.call(x, "HONOUR", "%d" % int(sim.honour[me]), L.C.honour, "For everything you destroy, and half for what you lose. From %d on you can use: %s." % [int(D.HONOUR_POINT), L.ARMY[sim.army[me]].power[looks[me]]])
	x += (110 if compact else 140) * u
	if match_:
		_mandate(x, compact, show)
	# villages and the mandate
	for v in sim.vil_owner.size() if match_ == null else 0:
		var o := sim.vil_owner[v]
		draw_circle(Vector2(x + 8 * u + v * 22 * u, 21 * u), 8 * u, teams[o] if o >= 0 else Color(1, 1, 1, 0.25))
	if match_ == null: hint(Rect2(x, 0, 112 * u, 42 * u), "The five villages. Each pays %d koku a minute. Stand in one with a squad for %d seconds to take it." % [int(D.VILLAGE_PER_MIN), int(D.VILLAGE_TAKE)])
	x += 122 * u
	for k in 2 if match_ == null else 0:
		var f: float = sim.mandate[k] / (D.MANDATE_SEC * 20.0)
		draw_rect(Rect2(x, (11 + k * 12) * u, (80 if compact else 120) * u, 8 * u), Color(1, 1, 1, 0.12))
		draw_rect(Rect2(x, (11 + k * 12) * u, (80 if compact else 120) * u * f, 8 * u), teams[k])
		var held_now := 0
		for o in sim.vil_owner:
			if o == (me if k == 0 else 1 - me):
				held_now += 1
		if held_now >= 3 or sim.mandate[k] > 0:
			text(Vector2(x + (86 if compact else 126) * u, (19 + k * 17) * u), L.clock(int(D.MANDATE_SEC * 20) - sim.mandate[k]), 13, teams[k].lightened(0.35) if held_now >= 3 else L.C.muted, 0, held_now >= 3)
	if match_ == null: hint(Rect2(x, 0, 120 * u, 42 * u), "The mandate: whoever holds three villages for ten minutes in total wins. Left: %s for you, %s for the enemy." % [L.clock(int(D.MANDATE_SEC * 20) - sim.mandate[me]), L.clock(int(D.MANDATE_SEC * 20) - sim.mandate[1 - me])])
	text(Vector2(size.x - (124 if touch else 128) * u, y), L.clock(sim.t) + ("" if speed == 1.0 else "  x" + String.num(speed, 2)), 18, L.C.text, 2, true)
	var mr := Rect2(size.x - 112 * u, 2 * u, 104 * u, 45 * u) if touch else Rect2(size.x - 112 * u, 6 * u, 98 * u, 30 * u)
	if button(mr, "MENU" if touch else "Menu  Esc", L.C.line, 16 if touch else 14):
		command.emit("menu", 0)
	u = was

# a match with others: the villages of the own team, and how long each team still has to hold them
func _mandate(x: float, compact: bool, show: Callable) -> void:
	var tm := sim.team[me]
	var held := sim.held(tm)
	show.call(x, "VILLAGES", "%d / %d" % [held, sim.need], L.C.ok if held >= sim.need else L.C.text, "%d villages on this map. The team that holds %d of them for ten minutes in total wins. Each pays %d koku a minute. Stand in one with a squad for %d seconds to take it." % [sim.vil_owner.size(), sim.need, int(D.VILLAGE_PER_MIN), int(D.VILLAGE_TAKE)])
	x += (134 if compact else 160) * u
	var best := -1                              # the hostile team that is closest to it
	for k in sim.teams:
		if k != tm and sim.mandate[k] > 0 and (best < 0 or sim.mandate[k] > sim.mandate[best]):
			best = k
	var y := 20.0
	for k: int in [tm, best]:
		if k >= 0 and sim.mandate[k] > 0:
			var left := L.clock(int(D.MANDATE_SEC * 20) - sim.mandate[k])
			text(Vector2(x, y * u), left, 13, teams[sim.firsts[k]].lightened(0.3), 0, sim.held(k) >= sim.need)
			y += 16.0

# who plays, by teams: colour, name, and who is out or away
func _players() -> void:
	var was := u
	u = read_u()
	var row := (15.0 if touch else 18.0) * u
	var w := (132.0 if touch else 190.0) * u
	var y := (54.0 if touch else 50.0) * u
	var x := size.x - w - 8 * u
	var h := row * sim.sides + 5 * u * (sim.teams - 1) + 8 * u
	box(Rect2(x, y, w, h), Color(L.C.bg2, 0.72), Color(L.C.line, 0.3), 6.0, 1.0)
	y += 4 * u
	for tm in sim.teams:
		for k in sim.sides:
			if sim.team[k] != tm:
				continue
			var state: String = match_.state_of(k)
			var gone := sim.out[k] > 0
			draw_rect(Rect2(x + 6 * u, y + row * 0.22, 10 * u, row * 0.56), Color(teams[k], 0.3 if gone else 1.0))
			text(Vector2(x + 21 * u, y + row * 0.76), match_.name_of(k), 12.5 if touch else 14.0, L.C.muted if gone else L.C.accent if k == me else L.C.text, 0, k == me)
			if state != "":
				text(Vector2(x + w - 5 * u, y + row * 0.74), state, 11, L.C.danger if gone or state == "AWAY" else L.C.muted, 2)
			y += row
		y += 5 * u
	u = was

# whose keep it is, above every keep in sight
func _keep_names() -> void:
	for k in sim.sides:
		var b := sim.keep[k]
		if b < 0 or sim.alive[b] != 1 or not (sim.known[me][b] or world.show_all):
			continue
		var p: Vector2 = world.to_screen(Vector2(sim.px[b], sim.py[b] - 5.6))
		if p.x < -100 or p.y < 0 or p.x > size.x + 100 or p.y > size.y:
			continue
		text(p + Vector2.ONE * 1.5 * u, match_.name_of(k), 17, Color(0, 0, 0, 0.8), 1, true)
		text(p, match_.name_of(k), 17, teams[k].lightened(0.25), 1, true)

func _minimap() -> void:
	var z := (150 if touch else 216) * u
	map_rect = Rect2(12 * u, size.y - z - 12 * u, z, z)
	box(map_rect.grow(6 * u), L.C.bg2, Color(L.C.line, 0.7), 8.0)
	if map_tex == null or Engine.get_frames_drawn() % (12 if match_ == null or sim.t < 100 else 30) == 0:
		_paint_map()
	draw_texture_rect(map_tex, map_rect, false)
	var f := z / sim.S
	var v: Vector2 = world.view / world.zoom
	var r := Rect2(map_rect.position + (world.cam - v * 0.5) * f, v * f).intersection(map_rect)
	draw_rect(r, Color(1, 1, 1, 0.9), false, 1.5 * u)
	for p in pings:
		var a: float = (now - p[1]) / 2.5
		if a < 1.0:
			draw_arc(map_rect.position + p[0] * f, (4 + 16 * fposmod(a * 3.0, 1.0)) * u, 0, TAU, 20, Color(p[2], 1.0 - a), 2.0 * u)
	pings = pings.filter(func(p: Array) -> bool: return now - p[1] < 2.5)
	if map_rect.has_point(mouse) and held and drag in ["", "map"] and mode == "":
		drag = "map"
		look_at.emit((mouse - map_rect.position) / f)
	elif drag == "map" and held:
		look_at.emit(((mouse - map_rect.position) / f).clamp(Vector2.ZERO, Vector2(sim.S, sim.S)))

func _paint_map() -> void:
	map_im = base_im.duplicate()
	var sn: PackedInt32Array = sim.seen[me]
	var lit := sim.t / 10
	if not world.show_all:
		var z := sim.S
		for y in range(0, z, 2):                   # fog in blocks of 2 x 2
			for x in range(0, z, 2):
				var s := sn[y * z + x]
				if s == 0:
					map_im.fill_rect(Rect2i(x, y, 2, 2), Color(0.01, 0.04, 0.05))
				elif s < lit:
					map_im.fill_rect(Rect2i(x, y, 2, 2), base_im.get_pixel(x, y).darkened(0.5))
	for k in sim.stock.size():
		if sim.stock[k] > 0.0:
			map_im.fill_rect(Rect2i(int(sim.map.stores[k][0]) - 1, int(sim.map.stores[k][1]) - 1, 4, 4), L.C.koku)
	for v in sim.vil_owner.size():
		var o := sim.vil_owner[v]
		var p := Vector2i(int(sim.map.villages[v][0]), int(sim.map.villages[v][1]))
		map_im.fill_rect(Rect2i(p.x - 3, p.y - 3, 7, 7), Color.WHITE if o < 0 else teams[o])
		map_im.fill_rect(Rect2i(p.x - 1, p.y - 1, 3, 3), Color.BLACK)
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if (sim.known[me][b] or world.show_all) and sim.alive[b] != 2 and sim.hp[b] > 0.0:
			var z: int = Sim.ty_def[sim.type[b]].size
			map_im.fill_rect(Rect2i(sim.bx[b], sim.by[b], z, z), teams[sim.side[b]])
	for i in sim.n_units:
		if sim.alive[i] == 1 and world.visible_(i):
			map_im.fill_rect(Rect2i(int(sim.px[i]), int(sim.py[i]), 2, 2), teams[sim.side[i]].lightened(0.35))
	if map_tex == null:
		map_tex = ImageTexture.create_from_image(map_im)
	else:
		map_tex.update(map_im)

func icon(ty: int, sd: int, r: Rect2, f := 0) -> void:             # a figure from the atlas, fitted into a square
	var a: PackedFloat32Array = world.cell
	var i: int = ((world.icon_set(sd) * Sim.keys.size() + ty) * 5 + f) * 8
	var w := a[i + 4]
	var h := a[i + 5]
	var k := minf(r.size.x / w, r.size.y / h)
	var tex: Texture2D = world.atlas
	draw_texture_rect_region(tex, Rect2(r.position + (r.size - Vector2(w, h) * k) * 0.5, Vector2(w, h) * k), Rect2(Vector2(a[i], a[i + 1]) * tex.get_size(), Vector2(a[i + 2] - a[i], a[i + 3] - a[i + 1]) * tex.get_size()))

func _selection() -> void:
	var x := map_rect.end.x + 20 * u
	var w := panel_w()
	var r := Rect2(x, size.y - 146 * u, w, 134 * u)
	box(r, Color(L.C.bg2, 0.88), Color(L.C.line, 0.5), 9.0)
	var i: int = sel[0]
	var ty := sim.type[i]
	if sel.size() == 1 or i >= Sim.UMAX:
		icon(ty, sim.side[i], Rect2(r.position + Vector2(10, 14) * u, Vector2(100, 106) * u))
		var p := r.position + Vector2(124, 30) * u
		text(p, name_of(ty, sim.side[i]) + ("  (%d chosen)" % sel.size() if sel.size() > 1 else "") + ("  %s, %s" % [match_.name_of(sim.side[i]), "enemy" if sim.foes(sim.side[i], me) else "ally"] if match_ and sim.side[i] != me else ""), 21, teams[sim.side[i]].lightened(0.35), 0, true)
		text(p + Vector2(0, 24 * u), "Health %d / %d" % [ceili(sim.hp[i]), int(Sim.t_hp[ty])], 15, L.C.text)
		if i >= Sim.UMAX:
			if sim.done[i] < 1.0:
				text(p + Vector2(0, 46 * u), "Going up: %d%%" % int(sim.done[i] * 100) + ("   Waiting for koku" if sim.side[i] == me and sim.koku[me] < 2.0 else ""), 16, L.C.koku)
			elif sim.side[i] == me:
				var q: Array = sim.queue[i]
				for k in q.size():
					var c := Rect2(p + Vector2(k * 50, 38) * u, Vector2(46, 46) * u)
					box(c, L.C.panel, Color(L.C.line, 0.6), 5.0)
					icon(q[k], me, c.grow(-3 * u))
					if k == 0:
						draw_rect(Rect2(c.position + Vector2(0, 48 * u), Vector2(46 * u * sim.made[i], 5 * u)), L.C.accent)
					hint(c, "Click to cancel. Gives back the full price.")
					if click(c):
						command.emit("cancel", k)
				if q.is_empty():
					para(p + Vector2(0, 34 * u), L.about(sim.army[me], Sim.keys[ty]), 15, L.C.muted, w - 140 * u)
				elif sim.fire[me] < 0:
					text(p + Vector2(0, 104 * u), "Half speed: not enough fire", 14, L.C.danger)
				elif sim.pop[me] + Sim.t_pop[q[0]] > sim.places or sim.count[me] >= sim.most:
					text(p + Vector2(0, 104 * u), "Waiting: all places are taken", 14, L.C.danger)
		else:
			para(p + Vector2(0, 34 * u), L.about(sim.army[sim.side[i]], Sim.keys[ty]), 15, L.C.muted, w - 140 * u)
			if sim.side[i] == me and Sim.t_pop[ty] > 0:
				text(p + Vector2(0, 88 * u), "Order: %s   Stance: %s%s" % [["none", "move", "attack-move", "attack", "", ""][sim.job[i]], STANCES[sim.stance[i]], "   Close ranks" if sim.army[me] == 1 and sim.close[i] >= 2 else ""], 14, L.C.accent)
		return
	# many squads: one card for each kind
	var kinds := {}
	for k in sel:
		if not kinds.has(sim.type[k]):
			kinds[sim.type[k]] = []
		kinds[sim.type[k]].append(k)
	var n := 0
	for t in kinds:
		var c := Rect2(r.position + Vector2(10 + n * 92, 10) * u, Vector2(86, 114) * u)
		if c.end.x > r.end.x:
			break
		box(c, L.C.panel if not hot(c) else L.C.panel.lightened(0.15), Color(L.C.line, 0.6), 6.0)
		icon(t, me, Rect2(c.position + Vector2(6, 4) * u, Vector2(74, 70) * u))
		var part := 0.0
		for k in kinds[t]:
			part += sim.hp[k] / Sim.t_hp[t]
		part /= kinds[t].size()
		text(c.position + Vector2(43, 94) * u, "%d" % kinds[t].size(), 20, L.C.text, 1, true)
		draw_rect(Rect2(c.position + Vector2(8, 102) * u, Vector2(70 * part, 5) * u), Color("5be36a") if part > 0.6 else Color("ffd23e") if part > 0.3 else Color("ff5a4a"))
		hint(c, name_of(t) + "\nClick: choose only these")
		if click(c):
			command.emit("only", t)
		n += 1

func _grid() -> void:
	var z := 74 * u
	var h := 52 * u
	var o := Vector2(size.x - 4 * z - 14 * u, size.y - 3 * h - 14 * u)
	box(Rect2(o - Vector2(8, 8) * u, Vector2(4 * z + 12 * u, 3 * h + 12 * u)), Color(L.C.bg2, 0.88), Color(L.C.line, 0.5), 9.0)
	var by := {}
	for a in actions():
		by[a[0]] = a
	for k in 12:
		var r := Rect2(o + Vector2((k % 4) * z, (k / 4) * h), Vector2(z - 4 * u, h - 4 * u))
		if not by.has(k):
			box(r, Color(L.C.bg1, 0.5), Color(L.C.line, 0.12), 5.0, 1.0)
			continue
		var a: Array = by[k]
		var poor: bool = a[5] > 0 and sim.koku[me] < a[5] * (D.DOWN if a[1] == "build" else 1.0)
		var ok: bool = a[6] == "" and not poor
		var on: bool = (mode == "amove" and a[1] == "amove") or (mode == "power" and a[1] == "power")
		box(r, (L.C.panel if ok else L.C.bg1).lerp(L.C.accent, 0.35 if on else 0.18 if hot(r) and ok else 0.0), Color(L.C.accent if ok else L.C.muted, 0.9 if ok else 0.3), 5.0, 1.3)
		var ir := Rect2(r.position + Vector2(17, 2) * u, Vector2(z - 24 * u, h - 20 * u))
		if a[1] == "build":
			ir = Rect2(r.position + Vector2(16, 2) * u, Vector2(z - 40 * u, h - 20 * u))
		if a[4] is int:
			icon(a[4], me, ir)
		else:
			_glyph(a[4], ir.get_center(), 11 * u)
		if not ok:
			draw_rect(r.grow(-1.5 * u), Color(L.C.bg2, 0.55))
		if not touch:
			text(r.position + Vector2(5, 14) * u, key_name(GRID[k]), 13, L.C.accent if ok else L.C.muted, 0, true)
		if a[1] == "build":                    # every building by name, the price above it
			text(Vector2(r.end.x - 4 * u, r.position.y + 14 * u), str(a[5]), 12, L.C.danger if poor else L.C.koku, 2, true)
			var fs := 11.0
			while fs > 7.0 and wide(a[3], fs) > r.size.x - 4 * u:
				fs -= 0.5
			text(Vector2(r.get_center().x, r.end.y - 4 * u), a[3], fs, L.C.text if ok else L.C.muted, 1)
		elif a[5] > 0:
			text(Vector2(r.end.x - 4 * u, r.end.y - 5 * u), str(a[5]), 13, L.C.danger if poor else L.C.koku, 2, true)
		else:
			text(Vector2(r.get_center().x, r.end.y - 5 * u), a[3], 10.5, L.C.text if ok else L.C.muted, 1)
		var q := 0
		if a[1] == "train":
			for b in sel:
				q += sim.queue[b].count(a[2])
		if q:
			text(Vector2(r.end.x - 5 * u, r.position.y + 15 * u), "x%d" % q, 14, L.C.ok, 2, true)
		hint(r, a[3] + (("  %d koku" % a[5]) if a[5] else "") + ("\n" + _why(a[6]) if a[6] != "" else "") + ("\n" + a[7] if a[7] != "" else ""))
		if click(r):
			press_slot(k, Input.is_key_pressed(KEY_SHIFT))

func _glyph(kind: String, p: Vector2, r: float, on: CanvasItem = null) -> void:
	if on == null:
		on = self
	var c: Color = L.C.text
	var w := 2.4 * u
	match kind:
		"amove":
			Figures.sign_("elite", p, r * 0.8, on, L.C.danger)
		"stop":
			on.draw_rect(Rect2(p - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), c)
		"hold":
			on.draw_colored_polygon(PackedVector2Array([p + Vector2(-r, -r) * 0.8, p + Vector2(r, -r) * 0.8, p + Vector2(r * 0.7, r * 0.3), p + Vector2(0, r), p + Vector2(-r * 0.7, r * 0.3)]), c)
		"stance":
			on.draw_arc(p, r * 0.8, 0.5, TAU - 0.5, 20, c, w)
			on.draw_circle(p, r * 0.25, c)
		"x":
			on.draw_line(p - Vector2(r, r) * 0.6, p + Vector2(r, r) * 0.6, L.C.danger, w)
			on.draw_line(p + Vector2(-r, r) * 0.6, p + Vector2(r, -r) * 0.6, L.C.danger, w)
		"sell":
			on.draw_arc(p, r * 0.8, 0, TAU, 20, L.C.koku, w)
			on.draw_line(p + Vector2(0, -r * 0.5), p + Vector2(0, r * 0.5), L.C.koku, w)
		"power":
			for k in 5:
				var a := -PI / 2 + k * TAU / 5
				on.draw_line(p, p + Vector2(cos(a), sin(a)) * r, L.C.honour, w)

func _notices() -> void:
	var y := 74 * u if touch else size.y - 250 * u
	var x := size.x * 0.5 if touch else 20 * u
	for k in range(notices.size() - 1, -1, -1):
		var a: float = now - notices[k][1]
		if a > 6.0:
			continue
		var c: Color = notices[k][2]
		text(Vector2(x, y) + Vector2.ONE * 1.5 * u, notices[k][0], 17, Color(0, 0, 0, minf(1.0, 6.0 - a) * 0.8), 1 if touch else 0, true)
		text(Vector2(x, y), notices[k][0], 17, Color(c, minf(1.0, 6.0 - a)), 1 if touch else 0, true)
		y += (24 if touch else -24) * u

func _replay_bar() -> void:                          # a recording: the tag and how fast it plays
	speed_rect = Rect2(size.x * 0.5 - 180 * u, size.y - (206 if touch else 60) * u, 360 * u, 46 * u)
	if not touch:
		speed_rect.position.x = map_rect.end.x + 24 * u
	box(speed_rect.grow(4 * u), Color(L.C.bg2, 0.85), Color(L.C.line, 0.6), 7.0)
	text(speed_rect.position + Vector2(10, 29) * u, "REPLAY", 18, L.C.koku, 0, true)
	var k := 0
	for v in [1, 2, 4]:
		var r := Rect2(speed_rect.position + Vector2(100 + k * 88, 0) * u, Vector2(80, 46) * u)
		if button(r, "x%d" % v, L.C.line, 17, false, is_equal_approx(speed, v)):
			command.emit("rspeed", v)
		k += 1

func _help() -> void:
	var was := u
	u = read_u()
	var r := Rect2(help_x() * u, 56 * u, 412 * u, help_h)
	box(r, Color(L.C.bg2, 0.9), Color(L.C.line, 0.6), 10.0)
	text(r.position + Vector2(16, 28) * u, "FIRST STEPS", 17, L.C.accent, 0, true)
	text(Vector2(r.end.x - 14 * u, r.position.y + 28 * u), "HELP hides this" if touch else "H hides this", 13, L.C.muted, 2)
	var a: int = sim.army[me]
	var steps := [
		("Tap" if touch else "Choose") + " a builder and place a %s next to the yellow storehouse." % L.text(a, "granary", looks[me]),
		"Build a %s." % L.text(a, "dojo", looks[me]),
		"Train squads and more porters (6 for each storehouse).",
		"Send a squad into a village (white dot on the map).",
		"Destroy the enemy's %s, or hold three villages for ten minutes." % L.text(sim.army[1 - me], "keep", looks[1 - me]) if match_ == null else "Destroy the keeps of the others, or hold %d villages as a team for ten minutes." % sim.need,
	]
	var y := r.position.y + 42 * u
	for k in steps.size():
		draw_arc(Vector2(r.position.x + 24 * u, y + 11 * u), 7 * u, 0, TAU, 16, L.C.ok if goals[k] else L.C.muted, 2 * u)
		if goals[k]:
			draw_circle(Vector2(r.position.x + 24 * u, y + 11 * u), 5 * u, L.C.ok)
		y += maxf(23 * u, para(Vector2(r.position.x + 42 * u, y), steps[k], 15, L.C.muted if goals[k] else L.C.text, r.size.x - 54 * u) + 4 * u)
	y += 6 * u
	for row in [] if touch or u > was else [["Left button", "choose, drag a box, twice: all of a kind"], ["Right button", "move, attack, gather, set rally point"], ["Q W E R ...", "the buttons at the bottom right"], ["A + click", "attack-move"], ["Arrows, edge, wheel", "move the view, zoom"],
			["%s + 1 to 9" % ("G" if web else "Ctrl"), "set a group, 1 to 9 calls it"], ["Shift", "add to choice, queue orders"], ["Space", "jump to the last alarm"]]:
		text(Vector2(r.position.x + 16 * u, y + 14 * u), row[0], 13.5, L.C.accent, 0, true)
		text(Vector2(r.position.x + 164 * u, y + 14 * u), row[1], 13.5, L.C.text)
		y += 19 * u
	help_h = y - r.position.y + 10 * u
	u = was

const TUNE := [["Game speed", "speed", 0.5, 3.0], ["Unit speed", "unit", 0.5, 2.0], ["Damage of all weapons", "damage", 0.5, 2.0], ["Income", "income", 0.5, 2.0]]
var tuned := [1.0, 1.0, 1.0, 1.0]

func tune_text() -> String:
	var s := ""
	for k in 4:
		s += "%s %.2f  " % [TUNE[k][1], tuned[k]]
	return s.strip_edges()
