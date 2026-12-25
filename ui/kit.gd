extends Control
# Small set of drawn controls: cut corners, glass buttons, one colour table. Everything is drawn anew each frame,
# and a control answers directly when it was clicked since the last frame.
const L = preload("res://ui/look.gd")

var u := 1.0                               # size of one design pixel (900 lines high)
var mouse := Vector2.ZERO
var pressed := false                       # the left button went down since the last frame
var held := false
var tip := ""
var tip_at := Rect2()
var focus := 0                             # keyboard choice in menus
var enter := false
var step_x := 0                            # arrow keys left and right
var _n := 0
var font: Font
var bold: FontVariation
var drag := ""
var on_click := Callable()

func _init() -> void:
	font = ThemeDB.fallback_font
	bold = FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = 0.7
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func begin() -> void:
	_n = 0
	tip = ""

func finish() -> void:
	if tip != "":
		_draw_tip()
	pressed = false
	enter = false
	step_x = 0
	if not held:
		drag = ""

func shape(r: Rect2, cut: float) -> PackedVector2Array:
	var a := r.position
	var b := r.end
	return PackedVector2Array([Vector2(a.x + cut, a.y), Vector2(b.x, a.y), Vector2(b.x, b.y - cut), Vector2(b.x - cut, b.y), Vector2(a.x, b.y), Vector2(a.x, a.y + cut)])

func box(r: Rect2, fill: Color, edge := Color.TRANSPARENT, cut := 8.0, w := 1.5) -> void:
	var p := shape(r, cut * u)
	draw_colored_polygon(p, fill)
	if edge.a > 0.0:
		p.append(p[0])
		draw_polyline(p, edge, w * u)

func text(p: Vector2, s: String, size := 16.0, col: Color = L.C.text, align := 0, strong := false, width := -1.0) -> void:
	var f: Font = bold if strong else font
	var z := int(size * u)
	if align != 0:
		var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, z).x
		p.x -= w * (0.5 if align == 1 else 1.0)
	draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, width, z, col)

func wide(s: String, size: float, strong := false) -> float:
	return (bold if strong else font).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size * u)).x

func para(p: Vector2, s: String, size: float, col: Color, width: float) -> float:       # returns the height used
	var z := int(size * u)
	draw_multiline_string(font, p + Vector2(0, font.get_ascent(z)), s, HORIZONTAL_ALIGNMENT_LEFT, width, z, -1, col)
	return font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, width, z).y

func hot(r: Rect2) -> bool:
	return r.has_point(mouse)

func click(r: Rect2) -> bool:
	if pressed and r.has_point(mouse):
		pressed = false
		if on_click.is_valid():
			on_click.call()
		return true
	return false

# A button. role: colour of its ring. keys: can be chosen with the arrow keys.
func button(r: Rect2, label: String, ring: Color, size := 18.0, keys := false, on := false, enabled := true) -> bool:
	var chosen := false
	if keys:
		chosen = _n == focus
		_n += 1
	var over := hot(r) and enabled
	var col := ring if enabled else Color(0.5, 0.5, 0.5)
	box(r, L.C.accent if on else L.C.bg1.lerp(col, 0.30 if over or chosen else 0.12), Color(col, 1.0 if over or chosen else 0.7), 9.0, 2.5 if chosen else 1.6)
	draw_line(r.position + Vector2(10, 2) * u, r.position + Vector2(r.size.x - 3 * u, 2 * u), Color(1, 1, 1, 0.13), 1.5 * u)
	text(r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5 + size * 0.36 * u), label, size, L.C.bg2 if on else (L.C.text if enabled else L.C.muted.darkened(0.3)), 1, true)
	if not enabled:
		return false
	if chosen and enter:
		enter = false
		if on_click.is_valid():
			on_click.call()
		return true
	return click(r)

# A row of choices. Returns the new choice.
func choice(p: Vector2, w: float, h: float, label: String, options: Array, now: int, colors: Array = []) -> int:
	var chosen := _n == focus
	_n += 1
	text(p + Vector2(0, h * 0.5 + 6 * u), label, 17, L.C.accent if chosen else L.C.muted, 0, true)
	var x := p.x + 170 * u
	var each := (w - 170 * u) / options.size()
	for k in options.size():
		var r := Rect2(x + k * each, p.y, each - 6 * u, h)
		var on := k == now
		var col: Color = colors[k] if colors.size() else L.C.line
		if colors.size():
			box(r, Color(col, 0.95 if on else 0.35), Color.WHITE if on else Color(col, 0.8), 6.0, 3.0 if on else 1.0)
		else:
			box(r, L.C.accent if on else L.C.bg1.lerp(L.C.line, 0.25 if hot(r) else 0.1), Color(L.C.line, 0.7), 6.0)
			text(r.position + Vector2(r.size.x * 0.5, h * 0.5 + 6 * u), options[k], 16, L.C.bg2 if on else L.C.text, 1, true)
		if click(r):
			now = k
	if chosen and step_x != 0:
		now = posmod(now + step_x, options.size())
		step_x = 0
	return now

func slider(p: Vector2, w: float, label: String, v: float, lo: float, hi: float, shown: String, id: String, by := 0.05, keys := true) -> float:
	var chosen := false
	if keys:
		chosen = _n == focus
		_n += 1
	text(p + Vector2(0, 16 * u), label, 16, L.C.accent if chosen else L.C.muted, 0, true)
	text(p + Vector2(w, 16 * u), shown, 16, L.C.accent, 2, true)
	var r := Rect2(p + Vector2(0, 24 * u), Vector2(w, 10 * u))
	draw_rect(r, L.C.panel)
	var f := clampf((v - lo) / (hi - lo), 0.0, 1.0)
	draw_rect(Rect2(r.position, Vector2(w * f, r.size.y)), L.C.accent)
	draw_circle(Vector2(r.position.x + w * f, r.position.y + 5 * u), 9 * u, L.C.text)
	if pressed and r.grow(9 * u).has_point(mouse):
		drag = id
		pressed = false
	if drag == id and held:
		v = snappedf(lo + clampf((mouse.x - r.position.x) / w, 0.0, 1.0) * (hi - lo), by)
	if chosen and step_x != 0:
		v = clampf(v + step_x * by, lo, hi)
		step_x = 0
	return v

func hint(r: Rect2, s: String) -> void:
	if hot(r) and s != "":
		tip = s
		tip_at = r

func _draw_tip() -> void:
	var w := 330 * u
	var z := int(15 * u)
	var size_ := font.get_multiline_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, w, z)
	var r := Rect2(tip_at.position.x + tip_at.size.x * 0.5 - size_.x * 0.5 - 12 * u, tip_at.position.y - size_.y - 30 * u, size_.x + 24 * u, size_.y + 20 * u)
	r.position.x = clampf(r.position.x, 6 * u, size.x - r.size.x - 6 * u)
	if r.position.y < 4:
		r.position.y = tip_at.end.y + 8 * u
	box(r, Color(L.C.bg2, 0.96), L.C.line, 7.0)
	para(r.position + Vector2(12, 9) * u, tip, 15, L.C.text, w)
