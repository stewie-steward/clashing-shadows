extends RefCounted
## Colours, shapes and text of the shared menu (SPEC 6b, the tokens of ui.js).
const BG0 := Color("0c3a44")
const BG1 := Color("06222a")
const BG2 := Color("020c10")
const TEXT := Color("e6fffd")
const MUTED := Color("7fb8bd")
const ACCENT := Color("5ff3ff")
const PANEL := Color("0d3c47")
const LINE := Color("2fd0e0")
const PLAY := Color("5ff3ff")
const INFO := Color("5ff3ff")
const DANGER := Color("ff6a6a")
const OK := Color("7dffcf")

static var _font: FontVariation


static func font() -> FontVariation:
	if _font == null:
		_font = FontVariation.new()
		_font.base_font = ThemeDB.fallback_font
		_font.variation_embolden = 0.7
		_font.spacing_glyph = 1
	return _font


static func width(s: String, size: int) -> float:
	return font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## one line of text. align: 0 left, 1 centre, 2 right; at = that point of the base line
static func text(ci: CanvasItem, at: Vector2, s: String, size: int, col: Color, align := 0) -> void:
	var p := at - Vector2(width(s, size) * 0.5 * align, 0)
	ci.draw_string(font(), p + Vector2(0, maxf(2.0, size * 0.05)), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(BG2, 0.85 * col.a))
	ci.draw_string(font(), p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## panel with two cut corners: top left and bottom right
static func panel(ci: CanvasItem, r: Rect2, fill: Color, ring: Color, w := 2.0, cut := 14.0) -> void:
	var a := r.position
	var b := r.end
	var pts := PackedVector2Array([Vector2(a.x + cut, a.y), Vector2(b.x, a.y), Vector2(b.x, b.y - cut), Vector2(b.x - cut, b.y), Vector2(a.x, b.y), Vector2(a.x, a.y + cut)])
	ci.draw_colored_polygon(pts, fill)
	if ring.a > 0.0:
		pts.append(pts[0])
		ci.draw_polyline(pts, ring, w, true)


## the screen behind a menu: gradient and grid
static func backdrop(ci: CanvasItem) -> void:
	ci.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)]), PackedColorArray([BG0, BG1, BG2, BG2]))
	for x in range(0, 1920, 26):
		ci.draw_line(Vector2(x, 0), Vector2(x, 1080), Color(LINE, 0.05), 1.0)
	for y in range(0, 1080, 26):
		ci.draw_line(Vector2(0, y), Vector2(1920, y), Color(LINE, 0.05), 1.0)
