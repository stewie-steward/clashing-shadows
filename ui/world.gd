extends Node2D
# The picture of the battlefield. It reads the state of the rules and never changes it. All coordinates in tiles.
const L = preload("res://ui/look.gd")
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")
const Map = preload("res://rules/map.gd")
const Figures = preload("res://ui/figures.gd")
const Painted = preload("res://ui/painted.gd")
const MAX := 2400                         # figures, banners and buildings on the screen at once

const GROUND := """
shader_type canvas_item;
uniform sampler2D ter : filter_nearest;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float fut = 0.0;
uniform float painted = 0.0;
uniform sampler2D t_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D t_woods : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D t_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D t_road : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D t_rice : source_color, filter_linear_mipmap, repeat_enable;
uniform float calm = 0.0;
varying vec2 p;
void vertex() { p = UV * 160.0; }
int kind(vec2 q) { return int(texture(ter, clamp(q, vec2(0.5), vec2(159.5)) / 160.0).r * 255.0 + 0.5); }
void fragment() {
	float n1 = texture(noise, p / 23.0).r;
	float n2 = texture(noise, p / 5.0 + 0.3).r;
	float n3 = texture(noise, p / 61.0 + 0.7).r;
	vec2 q = p + (vec2(n2, texture(noise, p / 5.0 + 0.8).r) - 0.5) * 1.3;
	int k = kind(q);
	int exact = kind(p);
	if (exact == 6) k = 6;
	vec3 grass = mix(mix(vec3(0.34, 0.45, 0.22), vec3(0.45, 0.50, 0.25), n1), vec3(0.52, 0.47, 0.27), smoothstep(0.45, 0.75, n3));
	vec3 gfut = mix(mix(vec3(0.13, 0.22, 0.25), vec3(0.17, 0.28, 0.29), n1), vec3(0.17, 0.22, 0.29), smoothstep(0.45, 0.75, n3));
	vec3 c = mix(grass, gfut, fut) * (0.9 + 0.2 * n2);
	if (k == 1) c *= 0.55;
	else if (k == 2) c = mix(vec3(0.40, 0.40, 0.40), vec3(0.20, 0.25, 0.31), fut) * (0.75 + 0.5 * n2);
	else if (k == 3) {
		float t = TIME * (1.0 - calm);
		float w = texture(noise, p / 9.0 + vec2(t * 0.02, t * 0.013)).r + texture(noise, p / 7.0 - vec2(t * 0.017, -t * 0.02)).r;
		vec3 a = mix(vec3(0.12, 0.33, 0.44), vec3(0.03, 0.18, 0.30), fut);
		vec3 b = mix(vec3(0.33, 0.58, 0.63), vec3(0.25, 0.85, 1.0), fut);
		c = mix(a, b, smoothstep(0.85, 1.45, w) * mix(0.5, 0.55, fut));
		float edge = 0.0;
		for (int i = 0; i < 4; i++) { vec2 o = vec2(i < 2 ? (i == 0 ? 0.7 : -0.7) : 0.0, i < 2 ? 0.0 : (i == 2 ? 0.7 : -0.7)); if (kind(q + o) != 3) edge += 0.25; }
		c = mix(c, mix(vec3(0.62, 0.60, 0.45), vec3(0.35, 0.95, 1.0), fut), edge * 0.55);
	}
	else if (k == 4) c = mix(vec3(0.56, 0.47, 0.32), vec3(0.27, 0.32, 0.37), fut) * (0.88 + 0.24 * n2);
	else if (k == 5) {
		float row = abs(fract(p.y * 0.8) - 0.5);
		float bank = step(0.93, max(abs(fract(p.x / 4.0) - 0.5), abs(fract(p.y / 4.0) - 0.5)) * 2.0);
		c = mix(mix(vec3(0.44, 0.52, 0.24), vec3(0.11, 0.27, 0.28), fut), mix(vec3(0.55, 0.60, 0.28), vec3(0.13, 0.36, 0.35), fut), smoothstep(0.2, 0.4, row));
		c = mix(c, mix(vec3(0.42, 0.34, 0.22), vec3(0.22, 0.55, 0.55), fut), bank * 0.7);
	}
	else if (k == 6) {
		float plank = step(0.86, fract((p.x + p.y) * 1.2));
		c = mix(mix(vec3(0.60, 0.42, 0.25), vec3(0.34, 0.40, 0.47), fut), vec3(0.12, 0.09, 0.07), plank * 0.55);
	}
	if (painted > 0.5 && k != 3 && k != 6) {
		vec2 uv = p / 8.0;
		if (k == 1) c = texture(t_woods, uv).rgb;
		else if (k == 2) c = texture(t_rock, uv).rgb;
		else if (k == 4) c = texture(t_road, uv).rgb;
		else if (k == 5) c = texture(t_rice, uv).rgb;
		else c = texture(t_grass, uv).rgb;
		c *= 0.92 + 0.16 * n1;
	}
	COLOR = vec4(c, 1.0);
}
"""
const FOG := """
shader_type canvas_item;
uniform sampler2D seen : filter_nearest;
uniform float now = 0.0;
uniform float off = 0.0;
varying vec2 p;
void vertex() { p = UV * 160.0; }
float lit(vec2 q) {
	vec4 v = texelFetch(seen, ivec2(clamp(q, vec2(0.0), vec2(159.0))), 0);
	float n = floor(v.r * 255.0 + 0.5) + 256.0 * floor(v.g * 255.0 + 0.5);
	return n < 0.5 ? 0.0 : (n >= now ? 1.0 : 0.5);
}
void fragment() {
	vec2 q = p - 0.5;
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	vec2 b = floor(q) ;
	float a = mix(mix(lit(b), lit(b + vec2(1, 0)), f.x), mix(lit(b + vec2(0, 1)), lit(b + vec2(1, 1)), f.x), f.y);
	float dark = a < 0.5 ? mix(1.0, 0.45, a * 2.0) : mix(0.45, 0.0, a * 2.0 - 1.0);
	COLOR = vec4(0.008, 0.035, 0.055, dark * (1.0 - off));
}
"""
const FIGURE := """
shader_type canvas_item;
varying vec4 inst;
varying vec2 local;
// a match with others: the pictures are there with black and with white team parts, and every side's colour is mixed in here
uniform sampler2D bright : filter_linear_mipmap;
uniform vec3 colours[8];
uniform float many = 0.0;
varying flat int who;
void vertex() { inst = COLOR; who = int(floor(COLOR.r * 0.5)); inst.r -= 2.0 * float(who); local = UV; UV = mix(INSTANCE_CUSTOM.xy, INSTANCE_CUSTOM.zw, UV); }
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (many > 0.5) c.rgb += (texture(bright, UV).rgb - c.rgb) * colours[clamp(who, 0, 7)];
	if (local.y < 1.0 - inst.g) {             // a building going up: scaffolding above the finished part
		float grid = max(step(0.9, fract(local.x * 9.0)), step(0.88, fract(local.y * 9.0)));
		c = vec4(0.75, 0.6, 0.38, c.a * grid * 0.8);
	}
	c.rgb = mix(c.rgb, vec3(1.0), inst.r);
	c.rgb = mix(c.rgb, vec3(0.03, 0.06, 0.09), inst.b);
	COLOR = vec4(c.rgb, c.a * inst.a);
}
"""

var S := 160                               # tiles along one edge of the map
var sim: Sim
var me := 0
var show_all := false
var many := false                          # a match with others: one set of pictures for each army, coloured while drawing
var sets: Array = [0, 1]                   # the set of pictures of each side
var bright: ImageTexture                   # the pictures with white team parts
var names: Callable                        # the name of a side, for its keep
var looks := [0, 0]
var art := ""                              # set before prepare(): the picture set of the future look
var teams := [Color.WHITE, Color.WHITE]
var calm := false
var cam := Vector2(80, 80)
var zoom := 34.0
var view := Vector2(1600, 900)
var selected: Dictionary = {}
var hover := -1
var ghost := {}                            # a building waiting for its place: type, x, y, ok
var markers: Array = []
var aim := {}                              # circle of a power: x, y, r

var atlas: ImageTexture
var cell := PackedFloat32Array()           # for each set, type and frame: u0 v0 u1 v1 w h ox oy
var scenery: Dictionary = {}
var ground: ColorRect
var fog: ColorRect
var fog_tex: ImageTexture
var under: Node2D
var over: Node2D
var fx_node: Node2D
var trees: MultiMeshInstance2D
var figs: MultiMeshInstance2D
var buf := PackedFloat32Array()
var count := 0
var lx := PackedFloat64Array()             # positions one step ago
var ly := PackedFloat64Array()
var face := PackedFloat32Array()
var left := PackedInt32Array()             # figures left, to notice who fell
var stamp := PackedInt32Array()
var fx: Array = []
var dead: Array = []                       # fallen figures and ruins, under the living ones
var clock := 0.0
var alpha := 0.0
const SPOTS := {
	1: [[0.0, 0.0]], 3: [[-0.55, -0.1], [0.5, -0.42], [0.42, 0.42]],
	5: [[-0.5, -0.38], [0.08, -0.45], [0.6, -0.3], [-0.24, 0.24], [0.36, 0.28]],
	6: [[-0.55, -0.4], [0.02, -0.45], [0.58, -0.38], [-0.5, 0.2], [0.07, 0.24], [0.62, 0.2]],
}

func _ready() -> void:
	ground = _sheet(GROUND)
	under = Node2D.new()
	under.draw.connect(_draw_under)
	add_child(under)
	trees = _mesh(4200)
	figs = _mesh(MAX)
	fx_node = Node2D.new()
	fx_node.draw.connect(_draw_fx)
	add_child(fx_node)
	fog = _sheet(FOG)
	over = Node2D.new()
	over.draw.connect(_draw_over)
	add_child(over)
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.035
	var im := n.get_seamless_image(256, 256)
	im.generate_mipmaps()
	(ground.material as ShaderMaterial).set_shader_parameter("noise", ImageTexture.create_from_image(im))

func _sheet(code: String) -> ColorRect:
	var r := ColorRect.new()
	r.size = Vector2(S, S)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	r.material = m
	add_child(r)
	return r

func _mesh(n: int) -> MultiMeshInstance2D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(0, 0, -1), Vector3(S, S, 2))
	var i := MultiMeshInstance2D.new()
	i.multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = FIGURE
	i.material = m
	i.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(i)
	return i

# Draws the atlas for this match. Call with await.
func prepare(s: Sim, player: int, looks_: Array, teams_: Array) -> void:
	me = player
	looks = looks_
	teams = teams_
	many = s.multi
	_measure(s.S)
	var f := Figures.new()
	f.land = looks[player]
	f.art = art
	if many:                                 # both armies once with black and once with white team parts, and the own one as it is for the buttons
		sets = s.army.duplicate()
		var own := [s.army[player], looks[player], teams[player], true]
		f.plan([[0, looks[player], Color.WHITE], [1, looks[player], Color.WHITE], own])
		bright = await _shoot(f)
		f = f.duplicate()
		f.land = looks[player]
		f.art = art
		f.plan([[0, looks[player], Color.BLACK], [1, looks[player], Color.BLACK], own])
	else:
		sets = [0, 1]
		bright = null
		f.plan([[s.army[0], looks[0], teams[0]], [s.army[1], looks[1], teams[1]]])
	atlas = await _shoot(f)
	figs.texture = atlas
	trees.texture = atlas
	var fm := figs.material as ShaderMaterial
	fm.set_shader_parameter("many", 1.0 if many else 0.0)
	if many:
		fm.set_shader_parameter("bright", bright)
		var c := PackedVector3Array()
		for k in 8:
			var q: Color = teams[k % teams.size()]
			c.append(Vector3(q.r, q.g, q.b))
		fm.set_shader_parameter("colours", c)
	var types := Sim.keys.size()
	var n_sets := 3 if many else 2
	cell.resize(n_sets * types * 5 * 8)
	cell.fill(0.0)
	for k in n_sets:
		for ty in types:
			for q in 5:
				var key := Sim.keys[ty]
				var c: Variant = f.cells.get("%d %s" % [k, key]) if ty >= Sim.first_building else f.cells.get("%d %s %d" % [k, key, q] if q < 4 else "%d %s flag" % [k, key])
				if c != null:
					_put_cell(((k * types + ty) * 5 + q) * 8, c, cell)
	scenery.clear()
	for key in f.cells:
		if not " " in key:
			var a := PackedFloat32Array()
			a.resize(8)
			_put_cell(0, f.cells[key], a)
			scenery[key] = a
	f.queue_free()
	buf.resize(MAX * 16)
	attach(s)
	var ter := Image.create_from_data(S, S, false, Image.FORMAT_L8, s.map.ter)
	var gm := ground.material as ShaderMaterial
	gm.set_shader_parameter("ter", ImageTexture.create_from_image(ter))
	gm.set_shader_parameter("fut", float(looks[player]))
	Painted.ground(gm, art if looks[player] == 1 else "")
	_plant()

# the finished pictures as a texture
func _shoot(f: Figures) -> ImageTexture:
	var vp := SubViewport.new()
	vp.size = Vector2i(Figures.SIZE, Figures.SIZE)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(f)
	add_child(vp)
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	vp.remove_child(f)
	vp.queue_free()
	im.resize(Figures.SIZE / 2, Figures.SIZE / 2, Image.INTERPOLATE_BILINEAR)
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)

# grounds, fog and woods for a map of another size
func _measure(size: int) -> void:
	if size == S:
		return
	S = size
	for q in [[ground, GROUND], [fog, FOG]]:
		q[0].size = Vector2(S, S)
		q[0].material.shader.code = q[1].replace("160.0", "%d.0" % S).replace("159.5", "%d.5" % (S - 1)).replace("159.0", "%d.0" % (S - 1))
	for m in [trees, figs]:
		m.multimesh.custom_aabb = AABB(Vector3(0, 0, -1), Vector3(S, S, 2))
	trees.multimesh.instance_count = 4200 if S == 160 else 9000

# the set of pictures for buttons and lists: the own army in its colour
func icon_set(sd: int) -> int:
	return 2 if many and (sd == me or sim.army[sd] == sim.army[me]) else sets[sd]

func attach(s: Sim) -> void:
	sim = s
	lx = s.px.duplicate()
	ly = s.py.duplicate()
	face.resize(s.emax)
	left.resize(s.emax)
	stamp.resize(s.emax)
	left.fill(0)
	stamp.fill(-1)
	for i in s.emax:
		face[i] = 1.0 if s.side[i] == 0 else -1.0
	fx.clear()
	dead.clear()
	markers.clear()
	selected.clear()
	fog_tex = null

func _put_cell(at: int, c: Array, a: PackedFloat32Array) -> void:
	var r: Rect2 = c[0]
	var z := float(Figures.SIZE)
	a[at] = r.position.x / z
	a[at + 1] = r.position.y / z
	a[at + 2] = r.end.x / z
	a[at + 3] = r.end.y / z
	a[at + 4] = r.size.x / Figures.U
	a[at + 5] = r.size.y / Figures.U
	a[at + 6] = c[1].x / Figures.U
	a[at + 7] = c[1].y / Figures.U

func _put(b: PackedFloat32Array, n: int, a: PackedFloat32Array, at: int, x: float, y: float, flip: float, white: float, build: float, dim: float, op: float, size := 1.0) -> void:
	var w := a[at + 4] * size
	var h := a[at + 5] * size
	b[n] = w * flip
	b[n + 1] = 0.0
	b[n + 2] = 0.0
	b[n + 3] = x - a[at + 6] * size * flip
	b[n + 4] = 0.0
	b[n + 5] = h
	b[n + 6] = 0.0
	b[n + 7] = y - a[at + 7] * size
	b[n + 8] = white
	b[n + 9] = build
	b[n + 10] = dim
	b[n + 11] = op
	b[n + 12] = a[at]
	b[n + 13] = a[at + 1]
	b[n + 14] = a[at + 2]
	b[n + 15] = a[at + 3]

func _plant() -> void:                       # woods, rocks and houses never change: one buffer for the whole match
	var room := trees.multimesh.instance_count
	var b := PackedFloat32Array()
	b.resize(room * 16)
	var n := 0
	var r := RandomNumberGenerator.new()
	r.seed = 11
	var things: Array = []
	for y in range(1, S - 1):
		for x in range(1, S - 1):
			var k: int = sim.map.ter[y * S + x]
			if k == Map.FOREST and r.randf() < 0.55:
				things.append([y + r.randf(), x + r.randf(), ["tree0", "tree1", "tree1", "tree2"][r.randi() % 4], r.randf_range(0.85, 1.25)])
			elif k == Map.ROCK and r.randf() < 0.6:
				things.append([y + r.randf(), x + r.randf(), ["rock0", "rock1"][r.randi() % 2], r.randf_range(0.8, 1.3)])
	for v in sim.map.villages:
		for q in [[-2.6, -1.6, 0], [2.4, -2.0, 1], [-1.9, 2.4, 1], [2.8, 1.8, 0], [0.2, -3.2, 0]]:
			things.append([v[1] + q[1], v[0] + q[0], "house%d" % q[2], 1.0])
	things.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	for q in things:
		if n >= room:
			break
		_put(b, n * 16, scenery[q[2]], 0, q[1], q[0], 1.0 if r.randf() < 0.5 else -1.0, 0.0, 1.0, 0.0, 1.0, q[3])
		n += 1
	trees.multimesh.buffer = b
	trees.multimesh.visible_instance_count = n

# ---- every step and every frame --------------------------------------------------------------
func before_step() -> void:
	lx = sim.px.duplicate()
	ly = sim.py.duplicate()

func after_step() -> void:
	for e in sim.events:
		_event(e)

func to_tile(p: Vector2) -> Vector2:
	return (p - view * 0.5) / zoom + cam

func to_screen(p: Vector2) -> Vector2:
	return (p - cam) * zoom + view * 0.5

func visible_(i: int) -> bool:
	return show_all or sim.can_see(me, i)

func at(i: int) -> Vector2:                  # where a unit is drawn between two steps
	if sim.gen[i] != stamp[i]:
		return Vector2(sim.px[i], sim.py[i])
	return Vector2(lerpf(lx[i], sim.px[i], alpha), lerpf(ly[i], sim.py[i], alpha))

func frame(a: float, dt: float) -> void:
	alpha = a
	clock += dt
	scale = Vector2(zoom, zoom)
	position = view * 0.5 - cam * zoom
	_figures()
	if fog_tex == null or sim.t % 5 == 0:
		_fog()
	under.queue_redraw()
	over.queue_redraw()
	fx_node.queue_redraw()

func _fog() -> void:
	var im := Image.create_from_data(S, S, false, Image.FORMAT_RGBA8, sim.seen[me].to_byte_array())
	var m := fog.material as ShaderMaterial
	if fog_tex == null:
		fog_tex = ImageTexture.create_from_image(im)
		m.set_shader_parameter("seen", fog_tex)
	else:
		fog_tex.update(im)
	m.set_shader_parameter("now", float(sim.t / 10))
	m.set_shader_parameter("off", 1.0 if show_all else 0.0)
	(ground.material as ShaderMaterial).set_shader_parameter("calm", 1.0 if calm else 0.0)

func _figures() -> void:
	var s := sim
	var x0 := cam.x - view.x * 0.5 / zoom - 3.0
	var x1 := cam.x + view.x * 0.5 / zoom + 3.0
	var y0 := cam.y - view.y * 0.5 / zoom - 3.0
	var y1 := cam.y + view.y * 0.5 / zoom + 5.0
	var list := PackedInt64Array()
	for i in s.n_units:
		if s.gen[i] != stamp[i]:                 # somebody new in this place: no gliding from the old one
			stamp[i] = s.gen[i]
			lx[i] = s.px[i]
			ly[i] = s.py[i]
			left[i] = Sim.t_figs[s.type[i]]
		if s.alive[i] != 1:
			continue
		var y := s.py[i]
		var x := s.px[i]
		if x < x0 or x > x1 or y < y0 or y > y1 or not (s.side[i] == me or visible_(i)):
			continue
		list.append((int(y * 256.0) + (60000 if Sim.t_role[s.type[i]] == 3 else 0)) * 4096 + i)
	for i in range(Sim.UMAX, Sim.UMAX + s.n_builds):
		if not s.known[me][i] and not show_all:
			continue
		if s.alive[i] == 1 or (s.alive[i] == 0 and s.side[i] != me and s.known[me][i]):
			var y := s.py[i] + Sim.t_rad[s.type[i]]
			if s.px[i] > x0 - 3.0 and s.px[i] < x1 + 3.0 and y > y0 and y < y1 + 4.0:
				list.append(int((y - 0.6) * 256.0) * 4096 + i)
	list.sort()
	var b := buf
	var n := 0
	var types := Sim.keys.size()
	var walk: Array[int] = [1, 0, 2, 0]
	var flag := clampf(30.0 * view.y / 900.0 / zoom, 1.0, 1.9)      # banners stay readable from far away
	for v in list:
		var i := int(v & 4095)
		if n + 8 * 16 > MAX * 16:
			break
		var ty := s.type[i]
		var sd := s.side[i]
		var base: int = (sets[sd] * types + ty) * 40
		var ink := 2.0 * sd if many else 0.0
		if i >= Sim.UMAX:
			var y := s.py[i]
			var white := (0.35 if s.t - s.lasthurt[i] < 2 else 0.0) + ink
			_put(b, n, cell, base, s.px[i], y, 1.0, white, maxf(0.12, s.done[i]), 0.0 if visible_(i) else 0.35, 0.55 if s.done[i] < 1.0 and not s.started[i] else 1.0)
			n += 16
			continue
		var p := at(i)
		var e := s.tgt[i]
		if s.mode[i] == 2 and e >= 0:
			face[i] = 1.0 if s.px[e] >= s.px[i] else -1.0
		elif absf(s.vx[i]) > 0.008:
			face[i] = 1.0 if s.vx[i] > 0.0 else -1.0
		var role := Sim.t_role[ty]
		var total := Sim.t_figs[ty]
		var alive := total if total == 1 else mini(total, int(s.hp[i] / Sim.t_hp[ty] * total - 0.0001) + 1)
		var spots: Array = SPOTS[total]
		var white := (0.4 if s.t - s.lasthurt[i] < 2 else 0.0) + ink
		var hit := s.t - s.lasthit[i] < 5
		var moving := s.mode[i] == 1 and (absf(s.vx[i]) + absf(s.vy[i])) > 0.004
		if role == 3:
			p.y -= 1.7
			moving = true
		if alive < left[i]:                        # who fell stays on the ground for a while
			for q in range(alive, left[i]):
				dead.append(["fall", clock, 3.5, p.x + spots[q][0], p.y + spots[q][1], base, face[i], sd])
		left[i] = alive
		var speed := 9.0 if role != 3 else 7.0
		for q in alive:
			var o: Array = spots[q]
			var f := 0
			if role == 2 and s.mode[i] == 2:
				f = 3 if int(clock * 5.0 + i) % 2 else 0
			elif hit and s.mode[i] == 2 and ((s.t - s.lasthit[i]) * 2 + q * 3) % 7 < 5:
				f = 3
			elif moving:
				f = walk[int(clock * speed + q * 1.7 + i) % 4]
			var push := 0.14 * face[i] if f == 3 and role == 0 else 0.0
			_put(b, n, cell, base + f * 8, p.x + o[0] * face[i] + push, p.y + o[1], face[i], white, 1.0, 0.0, 1.0)
			n += 16
		if total > 1:                                # the banner stands above the heads: the sign says what they are
			_put(b, n, cell, base + 32, p.x - 0.2 * flag, p.y - 0.62, 1.0, ink, 1.0, 0.0, 1.0, flag)
			n += 16
	count = n / 16
	figs.multimesh.buffer = b
	figs.multimesh.visible_instance_count = count

# ---- what lies under the figures --------------------------------------------------------------
func _draw_under() -> void:
	if sim == null:
		return
	var c := under
	for v in sim.vil_owner.size():
		var p := Vector2(sim.map.villages[v][0], sim.map.villages[v][1])
		var o := sim.vil_owner[v]
		var col: Color = Color(1, 1, 1, 0.55) if o < 0 else teams[o]
		c.draw_arc(p, D.VILLAGE_RADIUS, 0, TAU, 48, Color(col, 0.75), 0.12)
		if sim.vil_prog[v] > 0.0 and sim.vil_by[v] >= 0:
			c.draw_arc(p, D.VILLAGE_RADIUS + 0.25, -PI / 2, -PI / 2 + TAU * sim.vil_prog[v] / D.VILLAGE_TAKE, 48, teams[sim.vil_by[v]], 0.28)
	for k in sim.stock.size():
		var p := Vector2(sim.map.stores[k][0], sim.map.stores[k][1])
		var a: PackedFloat32Array = scenery["store" if sim.stock[k] > 0.0 else "store_empty"]
		c.draw_texture_rect_region(atlas, Rect2(p.x - a[6] + 0.5 - 0.5, p.y - a[7] - 0.3, a[4], a[5]), Rect2(Vector2(a[0], a[1]) * atlas.get_size(), Vector2(a[2] - a[0], a[3] - a[1]) * atlas.get_size()))
	_draw_dead(c)
	for i in selected:
		if sim.alive[i] != 1:
			continue
		if i >= Sim.UMAX:
			var z := Sim.t_rad[sim.type[i]] + 0.15
			c.draw_rect(Rect2(sim.px[i] - z, sim.py[i] - z, z * 2, z * 2), L.C.accent, false, 0.12)
			if sim.side[i] == me and sim.done[i] >= 1.0 and (absf(sim.hx[i] - sim.px[i]) > z or absf(sim.hy[i] - sim.py[i]) > z):
				c.draw_dashed_line(Vector2(sim.px[i], sim.py[i]), Vector2(sim.hx[i], sim.hy[i]), Color(L.C.accent, 0.8), 0.08, 0.5)
				c.draw_circle(Vector2(sim.hx[i], sim.hy[i]), 0.25, L.C.accent)
		else:
			_ring(c, at(i), Sim.t_rad[sim.type[i]] + 0.35, L.C.ok if sim.side[i] == me else teams[sim.side[i]] if many else L.C.danger)
	if hover >= 0 and hover < Sim.UMAX and sim.alive[hover] == 1 and not selected.has(hover):
		_ring(c, at(hover), Sim.t_rad[sim.type[hover]] + 0.35, Color(1, 1, 1, 0.5))
	for i in sim.n_units:                         # shadows of the flyers
		if sim.alive[i] == 1 and Sim.t_role[sim.type[i]] == 3 and visible_(i):
			c.draw_set_transform(at(i), 0, Vector2(1.0, 0.4))
			c.draw_circle(Vector2.ZERO, 0.8, Color(0, 0, 0, 0.3))
			c.draw_set_transform(Vector2.ZERO)
	for m in markers:
		var f: float = (clock - m[2]) / 0.6
		c.draw_arc(m[0], 1.1 * (1.0 - f) + 0.15, 0, TAU, 24, Color(m[1], 1.0 - f * 0.6), 0.12)
	markers = markers.filter(func(m: Array) -> bool: return clock - m[2] < 0.6)

func _ring(c: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	c.draw_set_transform(p + Vector2(0, 0.05), 0, Vector2(1.0, 0.72))
	c.draw_arc(Vector2.ZERO, r, 0, TAU, 24, col, 0.11)
	c.draw_set_transform(Vector2.ZERO)

func _draw_over() -> void:
	if sim == null:
		return
	var c := over
	var x0 := cam.x - view.x * 0.5 / zoom - 1.0
	var x1 := cam.x + view.x * 0.5 / zoom + 1.0
	var y0 := cam.y - view.y * 0.5 / zoom - 1.0
	var y1 := cam.y + view.y * 0.5 / zoom + 3.0
	var thin := 3.2 / zoom
	for i in range(0, Sim.UMAX + sim.n_builds):
		if i >= sim.n_units and i < Sim.UMAX:
			continue
		if sim.alive[i] != 1 or sim.px[i] < x0 or sim.px[i] > x1 or sim.py[i] < y0 or sim.py[i] > y1:
			continue
		var ty := sim.type[i]
		var share := sim.hp[i] / Sim.t_hp[ty]
		var sel := selected.has(i)
		if not (sel or i == hover or share < 0.995) or not visible_(i):
			continue
		var p := at(i)
		var w := maxf(0.7, Sim.t_rad[ty])
		p.y -= (Sim.t_rad[ty] + 0.6) if i >= Sim.UMAX else (2.9 if Sim.t_role[ty] == 3 else 2.35 if Sim.t_figs[ty] > 1 else 1.7)
		if i >= Sim.UMAX and sim.done[i] < 1.0:
			c.draw_rect(Rect2(p.x - w, p.y - thin * 1.6, w * 2, thin), Color(0, 0, 0, 0.7))
			c.draw_rect(Rect2(p.x - w, p.y - thin * 1.6, w * 2 * sim.done[i], thin), L.C.koku)
		c.draw_rect(Rect2(p.x - w - 0.03, p.y - 0.03, w * 2 + 0.06, thin + 0.06), Color(0, 0, 0, 0.75))
		c.draw_rect(Rect2(p.x - w, p.y, w * 2 * share, thin), Color("5be36a") if share > 0.6 else Color("ffd23e") if share > 0.3 else Color("ff5a4a"))
		if i < Sim.UMAX and sim.guard[i] > sim.t:
			c.draw_arc(at(i) + Vector2(0, -0.4), 1.15, 0, TAU, 24, Color(1.0, 0.85, 0.4, 0.6), 0.08)
		if Sim.t_role[ty] == 3 and sel:
			for q in int(sim.loads[i]):
				c.draw_circle(Vector2(p.x - w + 0.2 + q * 0.35, p.y - 0.25), 0.1, L.C.koku)
	if ghost.size():
		var z: int = Sim.ty_def[ghost.type].size
		var a: float = (sim.army[me])
		var at_ := ((icon_set(me) * Sim.keys.size() + int(ghost.type)) * 40)
		var col: Color = L.C.ok if ghost.ok else L.C.danger
		c.draw_rect(Rect2(ghost.x, ghost.y, z, z), Color(col, 0.28))
		c.draw_rect(Rect2(ghost.x, ghost.y, z, z), col, false, 0.1)
		c.draw_texture_rect_region(atlas, Rect2(ghost.x + z * 0.5 - cell[at_ + 6], ghost.y + z * 0.5 - cell[at_ + 7], cell[at_ + 4], cell[at_ + 5]),
			Rect2(Vector2(cell[at_], cell[at_ + 1]) * atlas.get_size(), Vector2(cell[at_ + 2] - cell[at_], cell[at_ + 3] - cell[at_ + 1]) * atlas.get_size()), Color(1, 1, 1, 0.6))
		if Sim.t_range[ghost.type] > 0.0:
			c.draw_arc(Vector2(ghost.x + z * 0.5, ghost.y + z * 0.5), Sim.t_range[ghost.type] + z * 0.5, 0, TAU, 64, Color(col, 0.6), 0.08)
		if a >= 0 and Sim.keys[ghost.type] == "granary":
			for s in sim.map.stores:
				c.draw_arc(Vector2(s[0], s[1]), D.GRANARY_REACH, 0, TAU, 64, Color(L.C.koku, 0.5), 0.1)
	if aim.size():
		c.draw_circle(Vector2(aim.x, aim.y), aim.r, Color(L.C.honour, 0.18))
		c.draw_arc(Vector2(aim.x, aim.y), aim.r, 0, TAU, 64, L.C.honour, 0.12)

# ---- effects ---------------------------------------------------------------------------------
func _event(e: Array) -> void:
	if fx.size() > 420:
		return
	match e[0]:
		Sim.EV_SHOT:
			if not (visible_(e[1]) or visible_(e[2])):
				return
			var d: Dictionary = Sim.ty_def[e[7]]
			var a := Vector2(e[3], e[4])
			var b := Vector2(e[5], e[6])
			var sd := sim.side[e[1]]
			if Sim.t_role[e[7]] == 3:
				a.y -= 1.7
			elif e[1] >= Sim.UMAX:
				a.y -= Sim.t_rad[e[7]] + 0.6
			else:
				a.y -= 0.6
			if e[2] < Sim.UMAX and Sim.t_role[sim.type[e[2]]] == 3:
				b.y -= 1.7
			else:
				b.y -= 0.4
			var far := a.distance_to(b)
			var time := clampf(far / 26.0, 0.08, 0.5)
			if d.has("splash"):
				time = d.get("delay", 0.25)
			fx.append([d.type, clock, time, a.x, a.y, b.x, b.y, sd, e[8]])
		Sim.EV_BLAST:
			fx.append(["blast", clock, 0.7, e[3], e[4], e[5], Sim.kinds[e[1]], e[2]])
		Sim.EV_DIE:
			if not visible_(e[1]) and e[2] != me:
				return
			if e[1] >= Sim.UMAX:
				var z := Sim.t_rad[e[5]]
				dead.append(["ruin", clock, 7.0, e[3], e[4], z])
				for k in 7:
					fx.append(["blast", clock + k * 0.13, 0.9, e[3] + (k * 37 % 11 / 5.5 - 1.0) * z, e[4] + (k * 23 % 7 / 3.5 - 1.0) * z, 1.6, "shell", e[2]])
			else:
				var base: int = (sets[e[2]] * Sim.keys.size() + int(e[5])) * 40
				var total := Sim.t_figs[e[5]]
				for q in mini(maxi(1, left[e[1]]), total):
					var o: Array = SPOTS[total][q]
					dead.append(["fall", clock, 3.5, e[3] + o[0], e[4] + o[1], base, face[e[1]], e[2]])
				if total == 1 and Sim.t_role[e[5]] != 1 and Sim.t_role[e[5]] != 2:
					fx.append(["blast", clock, 0.7, e[3], e[4], 1.5, "shell", e[2]])
		Sim.EV_POWER:
			var p: Dictionary = D.ARMIES[e[1]].power
			fx.append(["power", clock, p.secs, e[3], e[4], p.radius, e[1], e[2]])
		Sim.EV_COIN:
			if e[2] == me:
				fx.append(["coin", clock, 0.9, e[3], e[4]])

func _draw_fx(on: CanvasItem = null) -> void:
	if sim == null:
		return
	var c: CanvasItem = on if on != null else fx_node
	var keep: Array = []
	for e in fx:
		var f: float = (clock - e[1]) / e[2]
		if f >= 1.0:
			continue
		keep.append(e)
		if f < 0.0:
			continue
		var fade := 1.0 - f
		match e[0]:
			"arrow", "bolt":
				var a := Vector2(e[3], e[4])
				var b := Vector2(e[5], e[6])
				var col: Color = Color("f6ead0") if looks[e[7]] == 0 else teams[e[7]].lightened(0.5)
				var d := (b - a).normalized()
				for k in 4:
					var o := Vector2((k * 5 % 4) * 0.22 - 0.33, (k * 3 % 4) * 0.2 - 0.3)
					var p := a.lerp(b, f) + o + Vector2(0, -sin(f * PI) * a.distance_to(b) * 0.09)
					c.draw_line(p - d * 0.45, p, col, 0.07 if e[0] == "arrow" else 0.1)
			"bullet", "keep", "shot":
				var a := Vector2(e[3], e[4])
				var b := Vector2(e[5], e[6])
				if looks[e[7]] == 0:
					c.draw_circle(a + (b - a).normalized() * 0.7, 0.35 + f * 0.5, Color(0.9, 0.9, 0.88, 0.5 * fade))
					for k in 3:
						var o := Vector2(k * 0.25 - 0.25, (k * 2 % 3) * 0.25 - 0.25)
						c.draw_line(a.lerp(b, f * 0.9) + o, a.lerp(b, minf(1.0, f * 0.9 + 0.12)) + o, Color("fff0b8"), 0.06)
				else:
					var col: Color = teams[e[7]].lightened(0.35)
					c.draw_line(a, b, Color(col, 0.35 * fade), 0.26)
					c.draw_line(a, b, Color(1, 1, 1, fade), 0.07)
			"pike", "blade", "lance":
				var b := Vector2(e[5], e[6])
				var a := Vector2(e[3], e[4])
				var ang := (b - a).angle()
				var p := a.lerp(b, 0.7)
				var col: Color = Color(1, 1, 1, fade) if looks[e[7]] == 0 else Color(teams[e[7]].lightened(0.4), fade)
				if e[8]:                             # a first blow or a charge is larger
					c.draw_arc(p, 1.25, ang - 1.1, ang + 1.1, 14, Color("ffe27a", fade), 0.26)
				c.draw_arc(p, 0.65, ang - 0.9 + f, ang + 0.3 + f, 10, col, 0.12)
			"flame":
				var a := Vector2(e[3], e[4])
				var b := Vector2(e[5], e[6])
				for k in 6:
					var g := fposmod(f * 1.4 + k / 6.0, 1.0)
					c.draw_circle(a.lerp(b, g) + Vector2(sin(k * 9.0) * 0.25, cos(k * 7.0) * 0.2), 0.14 + g * 0.32, Color(1.0, 0.75 - g * 0.45, 0.2, 0.75 * fade))
			"shell":
				var p := Vector2(e[3], e[4]).lerp(Vector2(e[5], e[6]), f)
				p.y -= sin(f * PI) * Vector2(e[3], e[4]).distance_to(Vector2(e[5], e[6])) * 0.22
				if looks[e[7]] == 1:
					c.draw_circle(p, 0.42, Color(teams[e[7]].lightened(0.3), 0.4))
				c.draw_circle(p, 0.24, Color("1a1a1d") if looks[e[7]] == 0 else Color.WHITE)
				if f < 0.35:
					c.draw_circle(Vector2(e[3], e[4]), 0.6 + f * 2.0, Color(0.9, 0.88, 0.85, 0.5 - f))
			"rocket":
				for k in 6:
					var g := clampf(f * 1.25 - k * 0.05, 0.0, 1.0)
					var to := Vector2(e[5] + (k * 7 % 5 - 2) * 0.7, e[6] + (k * 3 % 5 - 2) * 0.55)
					var a := Vector2(e[3], e[4])
					var h := a.distance_to(to) * 0.2
					var p := a.lerp(to, g) - Vector2(0, sin(g * PI) * h)
					var q := a.lerp(to, maxf(0.0, g - 0.12)) - Vector2(0, sin(maxf(0.0, g - 0.12) * PI) * h)
					c.draw_line(q, p, Color(1.0, 0.65, 0.25, 0.8), 0.13)
					c.draw_circle(p, 0.1, Color("fff2c0"))
			"bomb", "fire":
				var p := Vector2(e[3], e[4]).lerp(Vector2(e[5], e[6]), f * f)
				c.draw_circle(p, 0.2, Color("222226") if e[0] == "bomb" else Color("ff9a3a"))
			"blast":
				var p := Vector2(e[3], e[4])
				var r: float = e[5]
				var hot: Color = Color("ff9a3a") if e[6] != "shell" or looks[e[7]] == 0 else teams[e[7]].lightened(0.2)
				c.draw_circle(p, r * (0.4 + f * 0.7), Color(0.25, 0.22, 0.2, 0.4 * fade))
				c.draw_circle(p, r * (0.3 + f * 0.45), Color(hot, 0.7 * fade * fade))
				c.draw_circle(p, r * 0.35 * fade, Color(1.0, 0.95, 0.75, fade))
				c.draw_arc(p, r * (0.3 + f * 0.75), 0, TAU, 28, Color(hot, fade * 0.8), 0.1)
			"power":
				var p := Vector2(e[3], e[4])
				var r: float = e[5]
				if D.ARMIES[e[6]].power.has("hurt"):
					c.draw_circle(p, r, Color(teams[e[7]], 0.12))
					c.draw_arc(p, r, 0, TAU, 48, Color(teams[e[7]].lightened(0.3), 0.7), 0.1)
					for k in 26:                          # falling arrows
						var g := fposmod(clock * 2.6 + k * 0.377, 1.0)
						var q := p + Vector2(cos(k * 2.4) * r * sqrt(fposmod(k * 0.618, 1.0)), sin(k * 2.4) * r * sqrt(fposmod(k * 0.618, 1.0)))
						q += Vector2(-2.0, -7.0) * (1.0 - g)
						c.draw_line(q - Vector2(0.25, 0.9), q, Color("fff4d8") if looks[e[7]] == 0 else teams[e[7]].lightened(0.6), 0.08)
				else:
					var g := fposmod(clock * 1.6, 1.0)
					c.draw_arc(p, r, 0, TAU, 48, Color(1.0, 0.85, 0.4, 0.7 * minf(1.0, fade * 5.0)), 0.12)
					c.draw_arc(p, r * g, 0, TAU, 40, Color(1.0, 0.85, 0.4, 0.5 * (1.0 - g)), 0.2)
			"coin":
				c.draw_circle(Vector2(e[3], e[4] - 0.9 - f * 0.9), 0.17, Color(L.C.koku, fade))
	fx = keep

func _draw_dead(c: CanvasItem) -> void:
	if dead.size() > 400:
		dead = dead.slice(dead.size() - 400)
	var keep: Array = []
	for e in dead:
		var f: float = (clock - e[1]) / e[2]
		if f >= 1.0:
			continue
		keep.append(e)
		if e[0] == "ruin":
			c.draw_circle(Vector2(e[3], e[4]), e[5] * 1.1, Color(0.05, 0.04, 0.04, 0.55 * (1.0 - f)))
			continue
		var a := cell
		var i: int = e[5]
		var type_ := (i / 40) % Sim.keys.size()
		var man := Sim.t_figs[type_] > 1 or Sim.t_role[type_] == 1 or Sim.t_role[type_] == 2
		var ang: float = -PI / 2 * minf(1.0, f * 9.0) * e[6] if man else 0.12 * e[6]       # men fall over, wagons burn out
		var grey := 0.62 if man else 0.28
		c.draw_set_transform(Vector2(e[3], e[4]), ang, Vector2(e[6], 1.0))
		c.draw_texture_rect_region(atlas, Rect2(-a[i + 6], -a[i + 7], a[i + 4], a[i + 5]), Rect2(Vector2(a[i], a[i + 1]) * atlas.get_size(), Vector2(a[i + 2] - a[i], a[i + 3] - a[i + 1]) * atlas.get_size()), Color(grey, grey, grey, minf(1.0, (1.0 - f) * 2.0) * 0.7))
	c.draw_set_transform(Vector2.ZERO)
	dead = keep
