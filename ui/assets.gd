extends Node
## Every picture of the game in one list, for the asset sheet. The pictures are made by the same code that draws the
## match (ui/figures.gd, ui/world.gd, ui/hud.gd), for both armies and both looks.
const L = preload("res://ui/look.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const Figures = preload("res://ui/figures.gd")
const World = preload("res://ui/world.gd")
const Hud = preload("res://ui/hud.gd")
const S = preload("res://menu/style.gd")

const TILE := 41.0                           # pixels of one tile in a match on a 1920 x 1080 window
const KINDS := ["grass", "woods floor", "rock", "water", "road", "rice field", "bridge"]
const Painted = preload("res://ui/painted.gd")
const GROUPS := ["FUTURE", "COMIC", "RETRO", "MEDIEVAL"]    # one per theme (L.THEMES), the order of the sheet's switch
const EFFECTS := {"arrow": 0.5, "bolt": 0.5, "bullet": 0.25, "shot": 0.3, "keep": 0.3, "pike": 0.25, "blade": 0.25, "lance": 0.25, "flame": 0.6, "shell": 0.7, "rocket": 0.9, "bomb": 0.5, "fire": 0.5, "blast": 0.7, "storm": 4.0, "drums": 4.0, "coin": 0.9}

var atlas: Array = []                        # per theme: texture
var cells: Array = []                        # per theme: name -> [Rect2 in atlas pixels, size and origin in tiles]
var floors: Array = []                       # per theme: one picture of all kinds of ground
var _worlds: Array = []
var _hud: Object
var theme_now := 0                           # the theme the sheet shows

## draws the pictures; call with await
func prepare() -> void:
	Sim.tables()
	var shots: Array = []
	for theme in L.THEMES.size():
		var look: int = L.THEME_LOOK[theme]
		var vp := _view(Vector2i(Figures.SIZE, Figures.SIZE))
		var f := Figures.new()
		f.plan([[0, look, L.TEAMS[0]], [1, look, L.TEAMS[1]]])
		f.land = look
		f.art = L.THEME_ART[theme]
		vp.add_child(f)
		var gp := _view(Vector2i(int(KINDS.size() * 4 * TILE), int(4 * TILE)))
		var rect := ColorRect.new()
		rect.size = Vector2(160, 160)
		rect.scale = Vector2(TILE, TILE)
		var ter := PackedByteArray()
		ter.resize(160 * 160)
		for i in ter.size():
			ter[i] = mini(KINDS.size() - 1, (i % 160) / 4)
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = World.GROUND
		var n := FastNoiseLite.new()
		n.seed = 5
		n.frequency = 0.035
		var im := n.get_seamless_image(256, 256)
		im.generate_mipmaps()
		m.set_shader_parameter("noise", ImageTexture.create_from_image(im))
		m.set_shader_parameter("ter", ImageTexture.create_from_image(Image.create_from_data(160, 160, false, Image.FORMAT_L8, ter)))
		m.set_shader_parameter("fut", float(look))
		m.set_shader_parameter("calm", 1.0)
		Painted.ground(m, L.THEME_ART[theme])
		rect.material = m
		gp.add_child(rect)
		shots.append([vp, f, gp])
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	for theme in L.THEMES.size():
		var vp: SubViewport = shots[theme][0]
		var f: Object = shots[theme][1]
		var im := vp.get_texture().get_image()
		im.resize(Figures.SIZE / 2, Figures.SIZE / 2, Image.INTERPOLATE_BILINEAR)
		im.generate_mipmaps()
		atlas.append(ImageTexture.create_from_image(im))
		var list := {}
		for key in f.cells:
			var c: Array = f.cells[key]
			var r: Rect2 = c[0]
			list[key] = [Rect2(r.position * 0.5, r.size * 0.5), r.size / Figures.U, c[1] / Figures.U]
		cells.append(list)
		floors.append(ImageTexture.create_from_image(shots[theme][2].get_texture().get_image()))
		vp.queue_free()
		shots[theme][2].queue_free()
	for look in 2:                            # a world that is never shown: it only draws the effects
		var w := World.new()
		w.sim = Sim.new(1, [0, 1], Map.field(), false)
		w.looks = [look, look]
		w.teams = [L.TEAMS[0], L.TEAMS[1]]
		_worlds.append(w)
	_hud = Hud.new()
	_hud.u = 1.0

func _view(size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	return vp

func ground(ci: CanvasItem, r: Rect2) -> void:
	ci.draw_texture_rect_region(floors[theme_now], r, Rect2(0, 0, minf(r.size.x, 4 * TILE), minf(r.size.y, 4 * TILE)), Color(0.8, 0.8, 0.85))

# one figure of the atlas, or a list of frames that play one after another
func _figure(group: String, name_: String, theme: int, frames: Array, size := 1.0) -> Dictionary:
	var missing := false
	for key in frames:
		missing = missing or not cells[theme].has(key)
	var box := Vector2(1.5, 1.5) if missing else cells[theme][frames[0]][1] as Vector2
	var out := {"group": group, "name": name_, "size": Vector2(maxf(280.0, box.x * TILE * size), box.y * TILE * size), "missing": missing}
	if not missing:
		out["draw"] = func(ci: CanvasItem, at: Vector2, t: float) -> void:
			var c: Array = cells[theme][frames[int(t * 6.0) % frames.size()]]
			var s: Vector2 = c[1] * TILE * size
			ci.draw_texture_rect_region(atlas[theme], Rect2(at - Vector2(s.x * 0.5, s.y), s), c[0])
	return out

func _effect(theme: int, kind: String) -> Dictionary:
	var look: int = L.THEME_LOOK[theme]
	var dur: float = EFFECTS[kind]
	return {"group": "EFFECTS, " + GROUPS[theme], "name": kind, "size": Vector2(6.0, 4.0) * TILE, "draw": func(ci: CanvasItem, at: Vector2, t: float) -> void:
		var w: Object = _worlds[look]
		var time := fmod(t, dur + 0.4)
		w.clock = time
		var a := Vector2(-2.2, -1.2)
		var b := Vector2(2.2, -1.2)
		var e: Array
		match kind:
			"blast": e = [kind, 0.0, dur, 0.0, -1.6, 1.4, "shell", 0]
			"storm": e = ["power", 0.0, dur, 0.0, -2.0, 1.8, 0, 0]
			"drums": e = ["power", 0.0, dur, 0.0, -2.0, 1.8, 1, 1]
			"coin": e = [kind, 0.0, dur, 0.0, 0.0]
			_: e = [kind, 0.0, dur, a.x, a.y, b.x, b.y, 0, true]
		w.fx = [e] if time < dur else []
		ci.draw_set_transform(at, 0.0, Vector2(TILE, TILE))
		w._draw_fx(ci)
		ci.draw_set_transform(Vector2.ZERO)}

# everything of one theme: index into L.THEMES
func entries(theme := 0) -> Array:
	theme_now = theme
	var look: int = L.THEME_LOOK[theme]
	var out: Array = []
	for army in 2:
		var group: String = "UNITS, %s, %s" % [str(L.ARMY[army].name[0]).to_upper(), GROUPS[theme]]
		var keys: Array = ["porter", "builder"] + D.ARMIES[army].units
		for key in keys:
			out.append(_figure(group, L.text(army, key, look), theme, ["%d %s 0" % [army, key], "%d %s 1" % [army, key], "%d %s 0" % [army, key], "%d %s 2" % [army, key], "%d %s 3" % [army, key]]))
		for key in keys:
			out.append(_figure("BANNERS, %s, %s" % [str(L.ARMY[army].name[0]).to_upper(), GROUPS[theme]], key.trim_prefix("ja_").trim_prefix("dy_"), theme, ["%d %s flag" % [army, key]]))
		for key in D.BUILDINGS:
			out.append(_figure("BUILDINGS, %s, %s" % [str(L.ARMY[army].name[0]).to_upper(), GROUPS[theme]], L.text(army, key, look), theme, ["%d %s" % [army, key]]))
	for key in ["tree0", "tree1", "tree2", "rock0", "rock1", "house0", "house1", "store", "store_empty"]:
		out.append(_figure("LAND, " + GROUPS[theme], key.replace("_", " "), theme, [key]))
	for k in KINDS.size():
		var from := Rect2(k * 4 * TILE, 0, 4 * TILE, 4 * TILE)
		out.append({"group": "GROUND, " + GROUPS[theme], "name": KINDS[k], "size": Vector2(4, 4) * TILE, "draw": func(ci: CanvasItem, at: Vector2, _t: float) -> void:
			ci.draw_texture_rect_region(floors[theme], Rect2(at - Vector2(2, 4) * TILE, Vector2(4, 4) * TILE), from)})
	for role in ["spear", "archer", "gunner", "elite", "rider", "wagon", "cannon", "flyer", "porter", "builder"]:
		out.append({"group": "ICONS", "name": role, "size": Vector2(80, 80), "draw": func(ci: CanvasItem, at: Vector2, _t: float) -> void:
			Figures.sign_(role, at + Vector2(0, -40), 28.0, ci)})
	for kind in ["amove", "stop", "hold", "stance", "x", "sell", "power"]:
		out.append({"group": "ICONS", "name": kind, "size": Vector2(80, 80), "draw": func(ci: CanvasItem, at: Vector2, _t: float) -> void:
			_hud._glyph(kind, at + Vector2(0, -40), 24.0, ci)})
	for kind in EFFECTS:
		out.append(_effect(theme, kind))
	return out

func _exit_tree() -> void:
	for n in _worlds + [_hud]:
		if n:
			n.free()
