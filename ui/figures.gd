extends Node2D
# Draws every figure, banner and building once into a big picture (atlas). One tile is U pixels there.
# Figures look to the right; the world mirrors them. The origin of a drawing is the point on the ground.
const L = preload("res://ui/look.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Painted = preload("res://ui/painted.gd")
const U := 104.0                          # pixels per tile while drawing, half of that in the finished atlas
const SIZE := 4096
const INK := Color("0a0d12")

var sides: Array = []                      # [army, look, team colour] for each set of pictures, a fourth entry: only the standing figures
var cells: Dictionary = {}                 # name -> [Rect2 in pixels, origin in pixels]
var todo: Array = []
var o := Vector2.ZERO
var fut := false
var land := 0                              # the look of trees, rocks and houses
var art := ""                              # the picture set of the future look, "" for drawn in code
var team := Color.WHITE
var dark := Color.BLACK
var glow := Color.WHITE

static func unit_cell(key: String) -> Array:           # width, height, origin x, origin y in tiles
	match D.UNITS[key].role:
		"wagon": return [2.9, 2.2, 1.35, 1.75]
		"cannon": return [3.0, 1.9, 1.25, 1.5]
		"rider": return [2.3, 1.9, 0.95, 1.65]
		"flyer": return [2.8, 1.9, 1.4, 1.0]
		"spear": return [1.9, 1.9, 0.7, 1.65]
	return [1.6, 1.6, 0.65, 1.38]

func plan(s: Array) -> void:
	sides = s
	todo.clear()
	cells.clear()
	for k in s.size():
		var units: Array = ["porter", "builder"] + D.ARMIES[s[k][0]].units
		for key in units:
			for f in 4 if s[k].size() < 4 else 1:
				todo.append(["%d %s %d" % [k, key, f], k, key, f, unit_cell(key)])
			if s[k].size() > 3:
				continue
			todo.append(["%d %s flag" % [k, key], k, key, -1, [0.9, 1.7, 0.2, 1.6]])
		for key in D.BUILDINGS:
			var z: float = D.BUILDINGS[key].size
			var h: float = {"keep": 3.2, "council": 2.4, "gun": 2.2, "bow": 2.4, "sky": 1.4, "kiln": 1.6}.get(key, 1.5)
			todo.append(["%d %s" % [k, key], k, key, 0, [z + 0.6, z + h, z * 0.5 + 0.3, z * 0.5 + h - 0.1]])
	for key in ["tree0", "tree1", "tree2", "rock0", "rock1", "house0", "house1", "store", "store_empty"]:
		var big: bool = key.begins_with("house")
		todo.append([key, 0, key, 0, [2.6, 2.4, 1.3, 1.7] if big else [3.6, 2.6, 1.8, 1.0] if key.begins_with("store") else [1.7, 2.2, 0.85, 1.95]])
	todo.sort_custom(func(a: Array, b: Array) -> bool: return a[4][1] > b[4][1])
	var x := 4.0
	var y := 4.0
	var row := 0.0
	for q in todo:
		var w: float = ceil(q[4][0] * U) + 6
		var h: float = ceil(q[4][1] * U) + 6
		if x + w > SIZE:
			x = 4.0
			y += row
			row = 0.0
		cells[q[0]] = [Rect2(x, y, w - 6, h - 6), Vector2(q[4][2] * U, q[4][3] * U)]
		x += w
		row = maxf(row, h)
	if y + row > SIZE:
		push_error("atlas too small: %d" % int(y + row))

func _draw() -> void:
	for q in todo:
		var k: int = q[1]
		var key: String = q[2]
		var c: Array = cells[q[0]]
		o = c[0].position + c[1]
		draw_set_transform(o, 0.0, Vector2(U, U))
		team = sides[k][2]
		fut = sides[k][1] == 1
		dark = team.darkened(0.55)
		glow = team.lightened(0.45)
		var army: int = sides[k][0]
		if not D.UNITS.has(key) and not D.BUILDINGS.has(key):
			fut = land == 1
			if not (fut and _picture(key, q[4])):
				_scenery(key)
		elif D.BUILDINGS.has(key):
			if not (fut and _picture(L.PREFIX[army] + "_" + key, q[4])):
				_building(key, army)
		elif q[3] < 0:
			_flag(key, army)
		elif not (fut and _figure(L.full(army, key), D.UNITS[key].role, q[3], q[4])):
			_unit(key, army, q[3])
	draw_set_transform(Vector2.ZERO)

# ---- painted pictures ------------------------------------------------------------------------
# how large a picture may be drawn without leaving its cell (and running into a neighbour in the atlas)
func _fit(name_: String, cell: Array) -> float:
	var e: Dictionary = Painted.list(art)[name_]
	var size := Painted.texture(art, name_).get_size()
	var a := Vector2(e.anchor[0], e.anchor[1])
	var s: float = e.h / size.y
	for side in [[a.x, cell[2]], [size.x - a.x, cell[0] - cell[2]], [a.y, cell[3]], [size.y - a.y, cell[1] - cell[3]]]:
		if side[0] > 0.0:
			s = minf(s, maxf(0.0, side[1] - 0.05) / side[0])
	return s / (e.h / size.y)

func _picture(name_: String, cell: Array, move := Vector2.ZERO, fit := 0.0) -> bool:
	if not Painted.has(art, name_):
		return false
	var e: Dictionary = Painted.list(art)[name_]
	var t := Painted.texture(art, name_)
	var s: float = e.h / t.get_size().y * (fit if fit > 0.0 else _fit(name_, cell))
	var r := Rect2(move - Vector2(e.anchor[0], e.anchor[1]) * s, t.get_size() * s)
	draw_texture_rect(t, r, false)
	var mask := Painted.texture(art, name_ + "_team")
	if mask:
		draw_texture_rect(mask, r, false, Color(team, 0.7))       # the painting's light and shade stay visible
	return true

# f: as in _body. A missing walk or strike picture is the standing one, moved a little.
func _figure(unit: String, role: String, f: int, cell: Array) -> bool:
	if not Painted.has(art, unit + "_0"):
		return false
	var fit := 1.0                                      # one scale for all pictures of a unit
	for k in 4:
		if Painted.has(art, "%s_%d" % [unit, k]):
			fit = minf(fit, _fit("%s_%d" % [unit, k], cell))
	var name_ := "%s_%d" % [unit, f]
	var move := Vector2.ZERO
	if not Painted.has(art, name_):
		name_ = unit + "_0"
		move = [Vector2.ZERO, Vector2(0.02, -0.05), Vector2(-0.02, -0.02), Vector2(0.09, 0.0)][f]
	if role != "flyer":
		shade(0.55 if role in ["wagon", "cannon", "rider"] else 0.26, 0.12)
	return _picture(name_, cell, move, fit)

# ---- drawing helpers, all in tiles -----------------------------------------------------------
func poly(p: Array, fill: Color, ink := 0.035, edge := INK) -> void:
	var v := PackedVector2Array(p)
	if ink > 0.0:
		var w := v.duplicate()
		w.append(v[0])
		draw_polyline(w, edge, ink * 2.0)
		for q in v:
			draw_circle(q, ink, edge)
	draw_colored_polygon(v, fill)

func bar(a: Vector2, b: Vector2, w: float, fill: Color, ink := 0.03) -> void:
	if ink > 0.0:
		var d := (b - a).normalized() * ink
		draw_line(a - d, b + d, INK, w + ink * 2.0)
	draw_line(a, b, fill, w)

func ball(p: Vector2, r: float, fill: Color, ink := 0.03) -> void:
	if ink > 0.0:
		draw_circle(p, r + ink, INK)
	draw_circle(p, r, fill)

func shade(w: float, h := 0.12, x := 0.0) -> void:
	var p := PackedVector2Array()
	for i in 16:
		p.append(Vector2(x + cos(i * TAU / 16) * w, sin(i * TAU / 16) * h))
	draw_colored_polygon(p, Color(0, 0, 0, 0.35))

func shine(a: Vector2, b: Vector2, w: float, c: Color) -> void:       # a glowing line
	draw_line(a, b, Color(c, 0.22), w * 4.0)
	draw_line(a, b, Color(c, 0.45), w * 2.2)
	draw_line(a, b, c.lightened(0.6), w)

func rect(x: float, y: float, w: float, h: float, fill: Color, ink := 0.035) -> void:
	poly([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)], fill, ink)

# ---- people ----------------------------------------------------------------------------------
# f: 0 stands, 1 and 2 walk, 3 strikes
func _body(f: int, army: int, heavy: bool, x := 0.0, y := 0.0, legs := true) -> void:
	var p := Vector2(x, y)
	var skin := Color("d9a679") if not fut else Color("20262e")
	var cloth := team if not fut else Color("2b333d").lerp(team, 0.78)
	if legs:
		shade(0.26)
		var s: float = [0.0, 0.14, -0.14, 0.12][f]
		var leg := Color("3a3330") if not fut else Color("39434f")
		bar(p + Vector2(-0.07, -0.34), p + Vector2(-0.09 - s, -0.03), 0.10, leg)
		bar(p + Vector2(0.07, -0.34), p + Vector2(0.09 + s, -0.03), 0.10, leg)
	var w := 0.21 if heavy else 0.165
	poly([p + Vector2(-w, -0.72), p + Vector2(w, -0.72), p + Vector2(w + 0.05, -0.28), p + Vector2(-w - 0.05, -0.28)], cloth)
	if army == 1:                          # a long coat with a gold hem and a round breastplate
		poly([p + Vector2(-w - 0.04, -0.36), p + Vector2(w + 0.04, -0.36), p + Vector2(w + 0.08, -0.2), p + Vector2(-w - 0.08, -0.2)], cloth.darkened(0.2))
		draw_line(p + Vector2(-w - 0.07, -0.21), p + Vector2(w + 0.07, -0.21), Color("ffcf5a") if not fut else glow, 0.045)
		ball(p + Vector2(0.02, -0.55), 0.09 if not heavy else 0.13, Color("e0b04a") if not fut else Color("dfe7ea"), 0.02)
	else:                                  # plates laced in rows
		for k in 3 if heavy else 2:
			draw_line(p + Vector2(-w, -0.62 + k * 0.11), p + Vector2(w, -0.62 + k * 0.11), dark if not fut else glow, 0.03)
	if heavy:                              # shoulder plates
		for sx in [-1, 1]:
			rect(x + sx * w - 0.09, y - 0.76, 0.18, 0.2, (dark if army == 0 else Color("c99a3a")) if not fut else Color("55626f"), 0.025)
	ball(p + Vector2(0.02, -0.83), 0.115, skin)
	if fut:
		draw_line(p + Vector2(0.0, -0.84), p + Vector2(0.13, -0.84), glow.lightened(0.4), 0.05)

func _hat(kind: String, x := 0.0, y := 0.0) -> void:
	var p := Vector2(x + 0.02, y - 0.83)
	var steel := Color("4a5058") if not fut else Color("56636f")
	match kind:
		"cone":                               # the wide hat of the foot soldiers
			poly([p + Vector2(-0.27, 0.0), p + Vector2(0.0, -0.24), p + Vector2(0.27, 0.0)], Color("5a4a34") if not fut else steel)
			draw_line(p + Vector2(-0.2, -0.03), p + Vector2(0.2, -0.03), team if not fut else glow, 0.045)
		"horns":                              # helmet with a crest
			poly([p + Vector2(-0.18, 0.03), p + Vector2(-0.13, -0.15), p + Vector2(0.0, -0.2), p + Vector2(0.13, -0.15), p + Vector2(0.18, 0.03)], steel.darkened(0.2))
			var g := Color("ffd35a") if not fut else glow
			bar(p + Vector2(0.03, -0.12), p + Vector2(-0.12, -0.36), 0.04, g, 0.02)
			bar(p + Vector2(0.03, -0.12), p + Vector2(0.2, -0.36), 0.04, g, 0.02)
		"plume":                              # round helmet with a tassel
			poly([p + Vector2(-0.16, 0.05), p + Vector2(-0.14, -0.1), p + Vector2(0.0, -0.2), p + Vector2(0.14, -0.1), p + Vector2(0.16, 0.05)], Color("8d8f96") if not fut else Color("e4ebee"))
			bar(p + Vector2(0.0, -0.18), p + Vector2(0.0, -0.3), 0.035, Color("e0b04a"), 0.015)
			ball(p + Vector2(-0.03, -0.3), 0.055, Color("e8402f") if not fut else glow, 0.02)
		"wide":                               # helmet with neck guard and high spike: the guard
			poly([p + Vector2(-0.21, 0.09), p + Vector2(-0.15, -0.12), p + Vector2(0.0, -0.22), p + Vector2(0.15, -0.12), p + Vector2(0.21, 0.09)], Color("d8a83e") if not fut else Color("f0f4f5"))
			bar(p + Vector2(0.0, -0.2), p + Vector2(0.0, -0.4), 0.05, Color("e8402f") if not fut else glow, 0.02)
		"cloth":
			poly([p + Vector2(-0.12, -0.03), p + Vector2(-0.08, -0.15), p + Vector2(0.08, -0.15), p + Vector2(0.12, -0.03)], team if not fut else steel, 0.02)

func _unit(key: String, army: int, f: int) -> void:
	var role: String = D.UNITS[key].role
	var step: float = [0.0, 0.03, -0.03, 0.0][f]
	var wood := Color("8a5a30") if not fut else Color("6d7a86")
	var steel := Color("e8edf2")
	var strike := f == 3
	match role:
		"spear":
			_body(f, army, false)
			_hat("cone" if army == 0 else "plume")
			var a := Vector2(-0.35, -0.42 + step) if strike else Vector2(-0.12, -0.02)
			var b := Vector2(1.12, -0.52 + step) if strike else Vector2(0.42, -1.5)
			bar(a, b, 0.05, wood)
			var d := (b - a).normalized()
			var n := Vector2(-d.y, d.x)
			if fut:
				shine(b - d * 0.28, b, 0.045, glow)
			elif army == 0:
				poly([b + d * 0.12, b + n * 0.05 - d * 0.1, b - n * 0.05 - d * 0.1], steel, 0.02)
			else:
				poly([b + d * 0.14, b + n * 0.045 - d * 0.06, b - n * 0.045 - d * 0.06], steel, 0.02)
			if army == 1:                      # the crescent of the halberd
				poly([b - d * 0.12 + n * 0.03, b - d * 0.02 + n * 0.2, b - d * 0.3 + n * 0.2, b - d * 0.24 + n * 0.03], steel if not fut else glow, 0.02)
				draw_line(b - d * 0.32, b - d * 0.4 - n * 0.08, Color("e8402f"), 0.05)
			ball(Vector2(0.17, -0.52), 0.05, Color("d9a679") if not fut else Color("55626f"), 0.02)
		"archer":
			_body(f, army, false)
			_hat("cone" if army == 0 else "plume")
			if army == 0:                      # a tall bow
				var c := Vector2(0.3, -0.62)
				var pts := PackedVector2Array()
				for i in 13:
					var w := -1.25 + i * 2.5 / 12.0
					pts.append(c + Vector2(cos(w) * 0.2 - 0.08, sin(w) * 0.62))
				draw_polyline(pts, INK, 0.11)
				draw_polyline(pts, Color("7a4a22") if not fut else glow, 0.05)
				var back := Vector2(-0.08 if strike else 0.12, -0.62)
				draw_line(pts[0], back, Color(1, 1, 1, 0.8), 0.018)
				draw_line(pts[12], back, Color(1, 1, 1, 0.8), 0.018)
				bar(back, Vector2(0.55, -0.62), 0.03, steel if not fut else glow, 0.012)
			else:                               # a crossbow
				bar(Vector2(-0.02, -0.55), Vector2(0.52, -0.6), 0.07, wood)
				var bow := PackedVector2Array([Vector2(0.38, -0.86), Vector2(0.52, -0.72), Vector2(0.52, -0.48), Vector2(0.38, -0.34)])
				draw_polyline(bow, INK, 0.12)
				draw_polyline(bow, Color("caa05a") if not fut else glow, 0.055)
				draw_line(bow[0], Vector2(0.18 if strike else 0.3, -0.58), Color(1, 1, 1, 0.7), 0.018)
				draw_line(bow[3], Vector2(0.18 if strike else 0.3, -0.58), Color(1, 1, 1, 0.7), 0.018)
		"gunner":
			_body(f, army, false)
			_hat("cone" if army == 0 else "cloth")
			if army == 0:
				bar(Vector2(-0.12, -0.52), Vector2(0.16, -0.6), 0.1, wood)
				bar(Vector2(0.1, -0.6), Vector2(0.78, -0.64), 0.06, Color("30343a") if not fut else Color("8b98a5"))
				if fut:
					shine(Vector2(0.2, -0.61), Vector2(0.72, -0.64), 0.025, glow)
				if strike:
					poly([Vector2(0.82, -0.64), Vector2(0.94, -0.74), Vector2(0.92, -0.64), Vector2(0.94, -0.54)], Color("fff2b0"), 0.0)
			else:                               # a lance with a burning tube
				bar(Vector2(-0.28, -0.32), Vector2(0.6, -0.72), 0.055, wood)
				bar(Vector2(0.36, -0.61), Vector2(0.66, -0.75), 0.11, Color("a8763a") if not fut else Color("e4ebee"))
				var tip := Vector2(0.72, -0.78)
				var g := 0.32 if strike else 0.13
				poly([tip + Vector2(0, -0.07), tip + Vector2(g * 1.1, -g * 0.7), tip + Vector2(g * 0.8, 0.0), tip + Vector2(g * 1.2, g * 0.2), tip + Vector2(0.0, 0.07)], Color("ff8a2a"), 0.0)
				poly([tip + Vector2(0, -0.04), tip + Vector2(g * 0.7, -g * 0.3), tip + Vector2(0.0, 0.04)], Color("fff2a0"), 0.0)
		"elite":
			_body(f, army, true)
			if army == 0:
				_hat("horns")
				var a := Vector2(0.14, -0.5)
				var b := Vector2(0.86, -0.36) if strike else Vector2(0.42, -1.12)
				bar(a, a + (b - a) * 0.22, 0.07, Color("2a2420"))
				if fut:
					shine(a + (b - a) * 0.25, b, 0.05, glow)
				else:
					bar(a + (b - a) * 0.25, b, 0.055, steel, 0.02)
			else:
				_hat("wide")
				var a := Vector2(-0.2, -0.42)
				var b := Vector2(0.72, -0.62) if strike else Vector2(0.06, -1.3)
				bar(a, b, 0.05, wood)
				if fut:
					shine(a + (b - a) * 0.7, b, 0.07, glow)
				else:
					bar(a + (b - a) * 0.72, b, 0.1, steel, 0.02)
				# the big shield
				poly([Vector2(0.1, -0.7), Vector2(0.42, -0.7), Vector2(0.46, -0.2), Vector2(0.28, -0.04), Vector2(0.08, -0.2)], Color("a82a22").lerp(team, 0.5) if not fut else Color("cfd8dc"))
				ball(Vector2(0.27, -0.42), 0.09, Color("ffcf5a") if not fut else glow, 0.015)
		"rider":
			_horse(f, army)
			_body(0, army, army == 1, -0.02, -0.5, false)
			_hat("horns" if army == 0 else "plume", -0.02, -0.5)
			var a := Vector2(-0.3, -0.92)
			var b := Vector2(1.25, -0.72) if strike else Vector2(0.95, -1.35)
			bar(a, b, 0.05, wood)
			if fut:
				shine(a + (b - a) * 0.7, b, 0.05, glow)
			else:
				var d := (b - a).normalized()
				var n := Vector2(-d.y, d.x) * 0.05
				poly([b + d * 0.14, b + n - d * 0.08, b - n - d * 0.08], steel, 0.02)
		"wagon":
			_wagon(f, army)
		"cannon":
			_cannon(f, army)
		"flyer":
			_flyer(f, army)
		"porter":
			if fut:
				shade(0.3)
				var y := -0.42 + step
				rect(-0.3, y - 0.16, 0.6, 0.22, Color("4a5663"))
				shine(Vector2(-0.28, y + 0.08), Vector2(0.28, y + 0.08), 0.03, glow)
				rect(-0.2, y - 0.42, 0.4, 0.26, Color("ffd76a"), 0.03)
				draw_line(Vector2(-0.2, y - 0.29), Vector2(0.2, y - 0.29), Color("fff6cf"), 0.05)
			else:
				_body(f, army, false)
				_hat("cloth" if army else "cone")
				for k in 2:
					rect(-0.42 + k * 0.02, -0.86 + k * 0.24, 0.3, 0.22, Color("e6c878"), 0.025)
					draw_line(Vector2(-0.32 + k * 0.02, -0.86 + k * 0.24), Vector2(-0.32 + k * 0.02, -0.64 + k * 0.24), Color("9a7a3a"), 0.03)
		"builder":
			_body(f, army, false)
			_hat("cloth")
			var b := Vector2(0.52, -0.42) if strike else Vector2(0.36, -0.98)
			bar(Vector2(0.12, -0.52), b, 0.05, wood)
			if fut:
				shine(b + Vector2(-0.08, 0.0), b + Vector2(0.1, 0.02), 0.07, Color("ffd76a"))
			else:
				bar(b + Vector2(-0.1, -0.03), b + Vector2(0.1, 0.03), 0.11, Color("7d848c"))

func _horse(f: int, army: int) -> void:
	shade(0.6, 0.15)
	var hide := (Color("4a2f1f") if army == 0 else Color("6e6a66")) if not fut else Color("3d4854")
	var s: float = [0.0, 0.2, -0.16, 0.1][f]
	for q in [[-0.42, -s], [-0.3, s], [0.3, -s], [0.42, s]]:
		if fut:                                  # jointed steel legs
			bar(Vector2(q[0], -0.5), Vector2(q[0] + 0.1, -0.28), 0.08, hide)
			bar(Vector2(q[0] + 0.1, -0.28), Vector2(q[0] + q[1], -0.03), 0.07, Color("76838f"))
		else:
			bar(Vector2(q[0], -0.5), Vector2(q[0] + q[1], -0.03), 0.09, hide.darkened(0.15))
	poly([Vector2(-0.55, -0.72), Vector2(0.45, -0.74), Vector2(0.55, -0.55), Vector2(0.4, -0.4), Vector2(-0.45, -0.4), Vector2(-0.6, -0.52)], hide)
	poly([Vector2(0.36, -0.7), Vector2(0.66, -1.08), Vector2(0.98, -0.96), Vector2(0.96, -0.84), Vector2(0.74, -0.82), Vector2(0.52, -0.5)], hide)
	if not fut:
		bar(Vector2(-0.57, -0.66), Vector2(-0.78, -0.36), 0.09, hide.darkened(0.4))
	else:
		shine(Vector2(0.72, -0.96), Vector2(0.9, -0.92), 0.03, glow)
	# saddle cloth, or full horse armour for the iron cavalry
	if army == 1:
		poly([Vector2(-0.56, -0.74), Vector2(0.46, -0.76), Vector2(0.5, -0.34), Vector2(-0.52, -0.32)], team if not fut else team.lerp(Color("e4ebee"), 0.55))
		for k in 3:
			draw_line(Vector2(-0.54, -0.64 + k * 0.11), Vector2(0.48, -0.65 + k * 0.11), Color("ffcf5a") if not fut else glow, 0.025)
	else:
		poly([Vector2(-0.28, -0.75), Vector2(0.2, -0.75), Vector2(0.22, -0.42), Vector2(-0.3, -0.42)], team)

func _wheel(x: float, y: float, r: float, turn: float) -> void:
	ball(Vector2(x, y), r, Color("5a3d22") if not fut else Color("1c222a"), 0.035)
	if fut:
		draw_arc(Vector2(x, y), r * 0.62, 0, TAU, 20, glow, 0.04)
	else:
		for k in 4:
			var a := turn + k * PI / 4
			draw_line(Vector2(x, y) - Vector2(cos(a), sin(a)) * r * 0.9, Vector2(x, y) + Vector2(cos(a), sin(a)) * r * 0.9, Color("b98a55"), 0.04)
	ball(Vector2(x, y), r * 0.25, Color("2a1d12") if not fut else Color("76838f"), 0.0)

func _wagon(f: int, army: int) -> void:
	shade(1.1, 0.2)
	var turn: float = [0.0, 0.35, 0.0, 0.0][f]
	var wall := Color("7a5230") if not fut else Color("3a4550")
	if army == 0:                              # a rolling box with a curved roof and gun slits
		rect(-1.02, -1.0, 2.04, 0.72, wall)
		for k in 4:
			draw_line(Vector2(-1.0 + k * 0.51, -1.0), Vector2(-1.0 + k * 0.51, -0.3), wall.darkened(0.35), 0.03)
		rect(-1.02, -0.62, 2.04, 0.12, team, 0.0)
		poly([Vector2(-1.25, -1.0), Vector2(-0.95, -1.18), Vector2(-0.62, -1.42), Vector2(0.62, -1.42), Vector2(0.95, -1.18), Vector2(1.25, -1.0)], Color("2d3238") if not fut else Color("222a33"))
		draw_line(Vector2(-1.2, -1.02), Vector2(1.2, -1.02), team if not fut else glow, 0.06)
		for k in 3:
			var x := -0.55 + k * 0.55
			bar(Vector2(x, -0.8), Vector2(x + 0.26, -0.8), 0.07, Color("1c1f24") if not fut else glow, 0.02)
		bar(Vector2(1.0, -0.78), Vector2(1.38, -0.8), 0.11, Color("30343a"))
		if f == 3:
			poly([Vector2(1.42, -0.8), Vector2(1.55, -0.96), Vector2(1.52, -0.8), Vector2(1.55, -0.64)], Color("fff2b0"), 0.0)
	else:                                      # an open cart with a rack full of rockets
		rect(-1.0, -0.62, 1.95, 0.32, wall)
		rect(-1.0, -0.5, 1.95, 0.1, team, 0.0)
		var p := [Vector2(-0.85, -0.72), Vector2(0.45, -1.42), Vector2(0.85, -0.98), Vector2(-0.4, -0.52)]
		poly(p, Color("b32a20") if not fut else Color("e4ebee"))
		for r in 3:
			var a: Vector2 = Vector2(0.46, -1.3).lerp(Vector2(0.76, -1.0), r / 2.0)
			bar(a - Vector2(1.05, -0.56), a + Vector2(0.12, -0.06), 0.06, Color("e0b04a") if not fut else Color("76838f"), 0.015)
			if f == 3:
				poly([a + Vector2(0.14, -0.13), a + Vector2(0.42, -0.24), a + Vector2(0.2, 0.0)], Color("ffb04a"), 0.0)
			elif fut:
				draw_circle(a + Vector2(0.12, -0.06), 0.05, glow)
			else:
				draw_circle(a + Vector2(0.12, -0.06), 0.05, Color("e8402f"))
	_wheel(-0.62, -0.22, 0.24, turn)
	_wheel(0.62, -0.22, 0.24, turn)

func _cannon(f: int, army: int) -> void:
	shade(0.95, 0.17)
	var back := -0.14 if f == 3 else 0.0
	var turn: float = [0.0, 0.35, 0.0, 0.0][f]
	bar(Vector2(-0.95, -0.12), Vector2(0.2, -0.46), 0.12, Color("7a5230") if not fut else Color("4a5663"))
	if army == 0:
		var c := Color("33383f") if not fut else Color("5d6b78")
		poly([Vector2(-0.45 + back, -0.66), Vector2(1.05 + back, -0.98), Vector2(1.1 + back, -0.76), Vector2(-0.38 + back, -0.36)], c)
		draw_line(Vector2(0.98 + back, -1.0), Vector2(1.04 + back, -0.74), Color("d8a83e") if not fut else glow, 0.07)
		if fut:
			shine(Vector2(-0.2 + back, -0.6), Vector2(0.95 + back, -0.86), 0.035, glow)
	else:                                      # a thick bronze barrel with a dragon mouth
		var c := Color("b07a34") if not fut else Color("e4ebee")
		poly([Vector2(-0.6 + back, -0.78), Vector2(0.95 + back, -1.14), Vector2(1.18 + back, -1.24), Vector2(1.24 + back, -0.74), Vector2(1.0 + back, -0.78), Vector2(-0.5 + back, -0.36)], c)
		for x in [-0.25, 0.2, 0.65]:
			draw_line(Vector2(x + back, -0.88 - x * 0.22), Vector2(x + 0.06 + back, -0.48 - x * 0.26), Color("ffdf8a") if not fut else glow, 0.05)
	if f == 3:
		poly([Vector2(1.15, -0.98), Vector2(1.5, -1.3), Vector2(1.45, -0.98), Vector2(1.55, -0.74), Vector2(1.18, -0.82)], Color("ffd98a"), 0.0)
	rect(-0.3, -0.42, 0.7, 0.1, team, 0.02)
	_wheel(0.05, -0.28, 0.3, turn)

func _flyer(f: int, army: int) -> void:
	var y: float = [0.0, 0.05, -0.05, 0.0][f]
	if army == 0 and not fut:                  # a kite with a pilot
		poly([Vector2(-1.1, -0.2 + y), Vector2(0.0, -0.72 + y), Vector2(1.1, -0.2 + y), Vector2(0.0, 0.42 + y)], Color("f2e6c8"))
		poly([Vector2(-0.62, -0.15 + y), Vector2(0.0, -0.45 + y), Vector2(0.62, -0.15 + y), Vector2(0.0, 0.2 + y)], team, 0.0)
		draw_line(Vector2(-1.1, -0.2 + y), Vector2(1.1, -0.2 + y), Color("7a5230"), 0.05)
		draw_line(Vector2(0, -0.72 + y), Vector2(0, 0.42 + y), Color("7a5230"), 0.05)
		draw_polyline(PackedVector2Array([Vector2(0.0, 0.42 + y), Vector2(-0.15, 0.58), Vector2(0.1, 0.68), Vector2(-0.05, 0.82)]), team, 0.06)
		ball(Vector2(0.0, -0.08 + y), 0.12, Color("d9a679"))
	elif army == 0:
		poly([Vector2(-0.95, -0.12 + y), Vector2(-0.35, -0.34 + y), Vector2(0.75, -0.26 + y), Vector2(1.15, -0.02 + y), Vector2(0.6, 0.16 + y), Vector2(-0.6, 0.14 + y)], Color("4a5663"))
		poly([Vector2(-0.45, 0.02 + y), Vector2(0.25, -0.02 + y), Vector2(-0.25, 0.5 + y), Vector2(-0.65, 0.5 + y)], Color("39434f"))
		poly([Vector2(-0.4, -0.3 + y), Vector2(0.15, -0.3 + y), Vector2(-0.35, -0.75 + y), Vector2(-0.65, -0.75 + y)], Color("39434f"))
		rect(-0.3, -0.12 + y, 0.7, 0.1, team, 0.0)
		shine(Vector2(0.55, -0.16 + y), Vector2(0.95, -0.06 + y), 0.045, glow)
		shine(Vector2(-1.0, -0.06 + y), Vector2(-1.25, -0.04 + y), 0.07, Color("7fd8ff"))
	else:                                      # a flock of burning birds
		for q in [[-0.6, 0.25, 0.8], [0.5, 0.3, 0.8], [0.0, -0.25, 1.1]]:
			var c := Vector2(q[0], q[1] + y * 2)
			var z: float = q[2]
			var up: float = [0.18, -0.12, 0.26, 0.1][f] * z
			var body := Color("2a2226") if not fut else Color("e4ebee")
			poly([c + Vector2(-0.12, 0) * z, c + Vector2(-0.3, -up - 0.22) * z, c + Vector2(0.12, -0.03) * z], team, 0.025)
			poly([c + Vector2(-0.12, 0) * z, c + Vector2(-0.34, up + 0.2) * z, c + Vector2(0.12, 0.05) * z], team, 0.025)
			poly([c + Vector2(-0.34, 0.0) * z, c + Vector2(0.1, -0.1) * z, c + Vector2(0.42, 0.0) * z, c + Vector2(0.1, 0.1) * z], body, 0.025)
			poly([c + Vector2(-0.34, -0.06) * z, c + Vector2(-0.72, 0.0) * z, c + Vector2(-0.34, 0.06) * z], Color("ff8a2a") if not fut else glow, 0.0)

# The banner of a squad: colour of the side and a sign for the role.
func _flag(key: String, army: int) -> void:
	draw_line(Vector2(0, 0), Vector2(0, -1.5), INK, 0.09)
	draw_line(Vector2(0, 0), Vector2(0, -1.5), Color("c9a86a") if not fut else Color("9fb0bd"), 0.04)
	if army == 0:
		rect(0.0, -1.5, 0.42, 0.8, team if not fut else team.darkened(0.15), 0.025)
	else:
		poly([Vector2(0, -1.5), Vector2(0.62, -1.3), Vector2(0.5, -1.05), Vector2(0.62, -0.8), Vector2(0, -0.78)], team if not fut else team.darkened(0.15), 0.025, Color("ffcf5a") if not fut else INK)
	sign_(D.UNITS[key].role, Vector2(0.22, -1.1), 0.17, self)

static func sign_(role: String, p: Vector2, r: float, c: CanvasItem, col := Color.WHITE) -> void:
	var w := r * 0.28
	match role:
		"spear":
			c.draw_line(p + Vector2(0, r), p + Vector2(0, -r * 0.4), col, w)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r * 1.2), p + Vector2(r * 0.45, -r * 0.2), p + Vector2(-r * 0.45, -r * 0.2)]), col)
		"archer":
			c.draw_arc(p + Vector2(-r * 0.5, 0), r, -1.2, 1.2, 12, col, w)
			c.draw_line(p + Vector2(-r, 0), p + Vector2(r, 0), col, w * 0.8)
		"gunner":
			c.draw_circle(p, r * 0.42, col)
			for k in 3:
				var a := -0.6 + k * 0.6
				c.draw_line(p + Vector2(cos(a), sin(a)) * r * 0.6, p + Vector2(cos(a), sin(a)) * r * 1.2, col, w * 0.8)
			c.draw_line(p + Vector2(-r, 0), p, col, w)
		"elite":
			c.draw_line(p + Vector2(-r, r), p + Vector2(r, -r), col, w)
			c.draw_line(p + Vector2(r, r), p + Vector2(-r, -r), col, w)
		"rider":
			c.draw_arc(p, r * 0.8, PI * 0.85, PI * 2.15, 14, col, w * 1.3)
		"wagon":
			c.draw_rect(Rect2(p + Vector2(-r, -r * 0.7), Vector2(r * 2, r)), col)
			c.draw_circle(p + Vector2(-r * 0.5, r * 0.6), r * 0.32, col)
			c.draw_circle(p + Vector2(r * 0.5, r * 0.6), r * 0.32, col)
		"cannon":
			c.draw_circle(p, r * 0.75, col)
		"flyer":
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-r * 1.1, 0), p + Vector2(0, -r), p + Vector2(r * 1.1, 0), p + Vector2(0, r * 0.6)]), col)
		"porter":
			c.draw_rect(Rect2(p + Vector2(-r * 0.7, -r * 0.5), Vector2(r * 1.4, r * 1.1)), col)
		"builder":
			c.draw_line(p + Vector2(-r * 0.6, r), p + Vector2(r * 0.4, -r * 0.5), col, w)
			c.draw_line(p + Vector2(-r * 0.2, -r), p + Vector2(r, 0), col, w * 1.8)

# ---- buildings -------------------------------------------------------------------------------
# A hall seen from the front and slightly from above: wall of height h on a base line, roof with upturned ends.
func _hall(x: float, y: float, w: float, h: float, roof: float, army: int, doors := 1) -> void:
	var wall := (Color("efe6d2") if army == 0 else Color("a8332a")) if not fut else (Color("2b343e") if army == 0 else Color("d7dfe2"))
	var beam := (Color("4a3524") if army == 0 else Color("6e1d18")) if not fut else (Color("4d5a67") if army == 0 else Color("8f9ba2"))
	var tiles := (Color("39434d") if army == 0 else Color("d8962e")) if not fut else (Color("161c23") if army == 0 else Color("7a2420"))
	rect(x - w * 0.5, y - h, w, h, wall)
	var n := maxi(2, int(w / 0.55))
	for k in n + 1:
		draw_line(Vector2(x - w * 0.5 + k * w / n, y - h), Vector2(x - w * 0.5 + k * w / n, y), beam, 0.06)
	for k in n:                                 # paper windows, or strips of light
		if doors and k == n / 2:
			rect(x - w * 0.5 + (k + 0.12) * w / n, y - h * 0.8, w / n * 0.76, h * 0.8, Color("2a1d14") if not fut else Color("0e1318"), 0.0)
		elif fut:
			shine(Vector2(x - w * 0.5 + (k + 0.25) * w / n, y - h * 0.5), Vector2(x - w * 0.5 + (k + 0.75) * w / n, y - h * 0.5), 0.035, glow)
		else:
			rect(x - w * 0.5 + (k + 0.2) * w / n, y - h * 0.72, w / n * 0.6, h * 0.36, Color("ffd98a"), 0.0)
	var e := 0.26 if army == 0 else 0.34
	var up := 0.10 if army == 0 else 0.24
	var t := y - h
	poly([Vector2(x - w * 0.5 - e, t + 0.06 - up), Vector2(x - w * 0.5 - e * 0.4, t + 0.07), Vector2(x, t + 0.1), Vector2(x + w * 0.5 + e * 0.4, t + 0.07), Vector2(x + w * 0.5 + e, t + 0.06 - up),
		Vector2(x + w * 0.36, t - roof), Vector2(x - w * 0.36, t - roof)], tiles)
	for k in range(1, n * 2):
		var f := float(k) / (n * 2)
		draw_line(Vector2(x - w * 0.36 + f * w * 0.72, t - roof), Vector2(x - w * 0.5 + f * w, t + 0.05), tiles.lightened(0.14), 0.025)
	bar(Vector2(x - w * 0.38, t - roof), Vector2(x + w * 0.38, t - roof), 0.09, tiles.lightened(0.25) if not fut else Color("55626f"), 0.02)
	draw_line(Vector2(x - w * 0.5 - e * 0.3, t + 0.1), Vector2(x + w * 0.5 + e * 0.3, t + 0.1), team if not fut else glow, 0.07)

func _ground(z: float, army: int) -> void:
	var c := (Color("8d8573") if army == 0 else Color("9a8f86")) if not fut else (Color("27303a") if army == 0 else Color("6d777d"))
	rect(-z * 0.5 + 0.08, -z * 0.5 + 0.08, z - 0.16, z - 0.16, c, 0.05)
	draw_rect(Rect2(-z * 0.5 + 0.2, -z * 0.5 + 0.2, z - 0.4, z - 0.4), c.lightened(0.09))
	draw_rect(Rect2(-z * 0.5 + 0.13, -z * 0.5 + 0.13, z - 0.26, z - 0.26), team if not fut else glow, false, 0.06)

func _building(key: String, army: int) -> void:
	var z: float = D.BUILDINGS[key].size
	var h := z * 0.5
	_ground(z, army)
	match key:
		"keep":
			_hall(0, h - 0.35, 4.1, 1.25, 0.75, army)
			_hall(0, h - 2.15, 3.0, 0.95, 0.65, army, 0)
			_hall(0, h - 3.6, 2.0, 0.85, 0.6, army, 0)
			if army == 1:
				_hall(0, h - 4.85, 1.15, 0.6, 0.55, army, 0)
			var top := h - (5.05 if army == 0 else 5.95)
			bar(Vector2(0, top), Vector2(0, top - 0.75), 0.06, Color("c9a86a"))
			poly([Vector2(0.02, top - 0.75), Vector2(0.75, top - 0.6), Vector2(0.02, top - 0.32)], team, 0.02)
		"granary":
			_hall(-0.55, h - 0.4, 2.5, 1.0, 0.75, army)
			for r in 3:
				for k in 3 - r:
					ball(Vector2(1.0 + k * 0.36 + r * 0.18, h - 0.45 - r * 0.3), 0.19, Color("e6c878") if not fut else Color("ffd76a"), 0.03)
		"dojo":
			_hall(0, h - 0.7, 3.2, 0.95, 0.9, army)
			for sx in [-1, 1]:                    # training posts in the yard
				bar(Vector2(sx * 1.45, h - 0.25), Vector2(sx * 1.45, h - 0.75), 0.1, Color("8a5a30") if not fut else Color("76838f"))
			bar(Vector2(-0.35, -h + 0.95), Vector2(0.35, -h + 0.35), 0.06, Color("e8edf2"), 0.025)
			bar(Vector2(0.35, -h + 0.95), Vector2(-0.35, -h + 0.35), 0.06, Color("e8edf2"), 0.025)
		"yard":
			_hall(0, h - 1.5, 4.0, 1.25, 0.8, army)
			_wheel(-1.4, h - 0.6, 0.42, 0.2)
			_wheel(-0.5, h - 0.55, 0.36, 0.5)
			rect(0.6, h - 1.0, 1.3, 0.6, Color("6b4526") if not fut else Color("3a4550"))
			rect(0.6, h - 0.8, 1.3, 0.12, team, 0.0)
			bar(Vector2(1.9, -h + 1.2), Vector2(1.9, -h - 0.3), 0.3, Color("5a5a5e") if not fut else Color("55626f"))
		"sky":
			for q in 4:
				var p := Vector2((q % 2) * 2.0 - 1.0, (q / 2) * 1.9 - 0.7)
				draw_arc(p, 0.72, 0, TAU, 28, team if not fut else glow, 0.07)
				draw_circle(p, 0.6, Color(0, 0, 0, 0.18))
			_hall(0, -h + 0.95, 2.2, 0.55, 0.5, army)
			bar(Vector2(-2.0, -h + 1.1), Vector2(-2.0, -h - 0.5), 0.07, Color("c9a86a"))
			poly([Vector2(-1.98, -h - 0.5), Vector2(-1.3, -h - 0.35), Vector2(-1.98, -h - 0.12)], team, 0.02)
		"council":
			_hall(0, h - 0.4, 3.2, 1.0, 0.65, army)
			_hall(0, h - 1.95, 2.1, 0.8, 0.8, army, 0)
			for sx in [-1, 1]:
				bar(Vector2(sx * 1.65, h - 0.2), Vector2(sx * 1.65, h - 2.2), 0.06, Color("c9a86a"))
				rect(sx * 1.65 - 0.02 if sx < 0 else 1.25, h - 2.2, 0.42, 1.0, team, 0.02)
		"kiln":
			if fut:
				ball(Vector2(0, -0.1), 0.95, Color("27303a") if army == 0 else Color("d7dfe2"), 0.05)
				for r in [0.72, 0.5, 0.28]:
					draw_arc(Vector2(0, -0.1), r, 0, TAU, 28, Color("7fd8ff"), 0.06)
				draw_circle(Vector2(0, -0.1), 0.2, Color.WHITE)
				_hall(0, h - 0.25, 1.4, 0.4, 0.35, army)
			else:
				for k in 2:
					var x := -0.55 + k * 1.05
					poly([Vector2(x - 0.55, h - 0.3), Vector2(x - 0.5, 0.1), Vector2(x - 0.2, -0.45), Vector2(x + 0.2, -0.45), Vector2(x + 0.5, 0.1), Vector2(x + 0.55, h - 0.3)], Color("9a6a48") if army == 0 else Color("8a4436"))
					rect(x - 0.2, h - 0.85, 0.4, 0.55, Color("ff9d3a"), 0.03)
					draw_circle(Vector2(x, h - 0.5), 0.12, Color("fff2a0"))
				bar(Vector2(1.05, 0.3), Vector2(1.05, -1.5), 0.22, Color("6d6258"))
		"gun", "bow":
			var stone := (Color("7d8088") if army == 0 else Color("a8332a")) if not fut else (Color("333e49") if army == 0 else Color("d7dfe2"))
			poly([Vector2(-0.72, h - 0.2), Vector2(-0.5, -1.0), Vector2(0.5, -1.0), Vector2(0.72, h - 0.2)], stone)
			for k in 3:
				draw_line(Vector2(-0.66 + k * 0.05, h - 0.6 - k * 0.45), Vector2(0.66 - k * 0.05, h - 0.6 - k * 0.45), stone.darkened(0.3), 0.03)
			_hall(0, -0.95, 1.25, 0.6, 0.5, army, 0)
			if key == "gun":
				for sx in [-1, 1]:
					bar(Vector2(sx * 0.5, -1.2), Vector2(sx * 1.0, -1.16), 0.13, Color("22262c") if not fut else glow)
				ball(Vector2(0, 0.1), 0.24, team, 0.03)
			else:
				for sx in [-1, 1]:
					draw_arc(Vector2(sx * 0.55, -1.2), 0.32, -1.3 if sx > 0 else PI - 1.3, 1.3 if sx > 0 else PI + 1.3, 12, INK, 0.13)
					draw_arc(Vector2(sx * 0.55, -1.2), 0.32, -1.3 if sx > 0 else PI - 1.3, 1.3 if sx > 0 else PI + 1.3, 12, Color("caa05a") if not fut else glow, 0.06)
				poly([Vector2(0, -0.2), Vector2(0.22, 0.15), Vector2(0, 0.42), Vector2(-0.22, 0.15)], team, 0.03)

# ---- things of the land ----------------------------------------------------------------------
func _scenery(key: String) -> void:
	match key:
		"tree0", "tree1":                        # maple and cherry, or trees with lights in them
			var leaf := (Color("b5482a") if key == "tree0" else Color("4f7a35")) if not fut else (Color("2d5a66") if key == "tree0" else Color("5a3f74"))
			shade(0.5, 0.14)
			bar(Vector2(0, 0), Vector2(0.03, -0.75), 0.13, Color("4b3322") if not fut else Color("2a333c"))
			ball(Vector2(-0.3, -0.85), 0.36, leaf.darkened(0.12), 0.035)
			ball(Vector2(0.32, -0.9), 0.36, leaf.darkened(0.05), 0.035)
			ball(Vector2(0.0, -1.25), 0.45, leaf, 0.035)
			draw_circle(Vector2(-0.3, -0.85), 0.33, leaf.darkened(0.12))
			draw_circle(Vector2(0.32, -0.9), 0.33, leaf.darkened(0.05))
			draw_circle(Vector2(0.0, -1.2), 0.42, leaf)
			for q in [[-0.15, -1.4, 0.13], [0.2, -1.2, 0.1], [-0.4, -0.95, 0.1]]:
				draw_circle(Vector2(q[0], q[1]), q[2], leaf.lightened(0.18))
		"tree2":                                  # pine
			var leaf := Color("2f5a3a") if not fut else Color("27505a")
			shade(0.45, 0.13)
			bar(Vector2(0, 0), Vector2(0, -0.5), 0.13, Color("4b3322"))
			for k in 3:
				var w := 0.62 - k * 0.15
				var y := -0.35 - k * 0.42
				poly([Vector2(-w, y), Vector2(0, y - 0.7), Vector2(w, y)], leaf.lightened(k * 0.06))
		"rock0", "rock1":
			var c := Color("7a7d84") if not fut else Color("4b5866")
			shade(0.6, 0.16)
			if key == "rock0":
				poly([Vector2(-0.6, 0.0), Vector2(-0.5, -0.5), Vector2(-0.1, -0.85), Vector2(0.35, -0.7), Vector2(0.62, -0.2), Vector2(0.5, 0.05)], c)
				poly([Vector2(-0.1, -0.85), Vector2(0.35, -0.7), Vector2(0.1, -0.35), Vector2(-0.25, -0.45)], c.lightened(0.18), 0.0)
			else:
				poly([Vector2(-0.45, 0.0), Vector2(-0.3, -1.1), Vector2(0.05, -1.45), Vector2(0.3, -0.9), Vector2(0.5, 0.0)], c.darkened(0.08))
				poly([Vector2(-0.3, -1.1), Vector2(0.05, -1.45), Vector2(0.05, -0.4)], c.lightened(0.14), 0.0)
		"house0", "house1":
			var straw := Color("a88a4a") if not fut else Color("2a3a46")
			var wall := Color("d9c9a6") if not fut else Color("3d4d5a")
			shade(1.05, 0.2)
			rect(-0.72, -0.72, 1.44, 0.72, wall)
			rect(-0.16, -0.55, 0.36, 0.55, Color("3a2a1c") if not fut else Color("ffd98a"), 0.02)
			for x in [-0.55, 0.36]:
				rect(x, -0.52, 0.22, 0.2, Color("ffd98a"), 0.02)
			if key == "house0":
				poly([Vector2(-1.05, -0.62), Vector2(-0.4, -1.4), Vector2(0.4, -1.4), Vector2(1.05, -0.62)], straw)
			else:
				poly([Vector2(-1.0, -0.66), Vector2(0.0, -1.5), Vector2(1.0, -0.66)], straw.darkened(0.12))
		"store", "store_empty":
			rect(-1.45, -0.8, 2.9, 2.25, Color("6d5b3d") if not fut else Color("27303a"), 0.05)
			draw_rect(Rect2(-1.3, -0.65, 2.6, 1.95), Color("85704b") if not fut else Color("33404c"))
			if key == "store":
				for row in 3:
					for k in 4 - (row % 2):
						var p := Vector2(-0.95 + k * 0.62 + (row % 2) * 0.31, 0.95 - row * 0.52)
						if fut:
							rect(p.x - 0.24, p.y - 0.42, 0.48, 0.46, Color("ffd76a"), 0.04)
							draw_line(p + Vector2(-0.24, -0.2), p + Vector2(0.24, -0.2), Color("fff6cf"), 0.07)
						else:
							ball(p + Vector2(0, -0.18), 0.27, Color("e6c878"), 0.04)
							draw_line(p + Vector2(-0.25, -0.18), p + Vector2(0.25, -0.18), Color("9a7a3a"), 0.05)
