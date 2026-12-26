extends Control
## One control of a menu: a button, a choice, a slider or a line of text. Keys, gamepad, mouse and touch.
const S := preload("style.gd")
signal pressed
signal changed
enum { BUTTON, CHOICE, SLIDER, LABEL }

var kind := BUTTON
var text := ""
var hint := ""
var hints: Array = []                    ## one per choice
var values: Array = []
var index := 0
var value := 0.0
var lo := 0.0
var hi := 1.0
var step := 0.05
var digits := 2
var percent := false
var role := S.ACCENT
var dead := false                        ## shown, but cannot be used
var selected := false                    ## the open tab
var tab := false
var big := false                         ## touch: larger letters
var scale_text := 1.0
var sound: Callable
var dragged: Callable                    ## true while the finger scrolls the list: then nothing is pressed
var _slide_on := false
var _armed := false


func _init() -> void:
	focus_mode = Control.FOCUS_ALL


func _ready() -> void:
	mouse_entered.connect(func() -> void: if not dead and kind != LABEL: grab_focus())
	focus_entered.connect(func() -> void:
		queue_redraw()
		if sound.is_valid():
			sound.call("move"))
	focus_exited.connect(queue_redraw)


func tip() -> String:
	return hints[index] if index < hints.size() else hint


func _fs(base: int) -> int:
	return roundi(maf(base) * scale_text)


func maf(base: int) -> float:
	return maxf(base * 1.3, 32.0) if big else float(base)


func _go(d: int) -> void:
	if kind == CHOICE:
		if values.size() < 2:
			return
		index = posmod(index + d, values.size())
	elif kind == SLIDER:
		value = clampf(snappedf(value + d * step, step), lo, hi)
	else:
		return
	if sound.is_valid():
		sound.call("move")
	queue_redraw()
	changed.emit()


func _press() -> void:
	if kind == BUTTON:
		if sound.is_valid():
			sound.call("pick")
		pressed.emit()
	elif kind == CHOICE:
		_go(1)


func _gui_input(e: InputEvent) -> void:
	if dead or kind == LABEL:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_armed = true
			if kind == SLIDER:
				var b := _bar()                  # the name and the number do not react, only the bar
				if e.position.x > b.position.x - 24 and e.position.x < b.end.x + 24:
					_slide_on = true
					_slide(e.position.x)
		else:
			var go: bool = _armed and Rect2(Vector2.ZERO, size).has_point(e.position) and not (dragged.is_valid() and dragged.call())
			_armed = false
			_slide_on = false
			accept_event()
			if not go:
				return
			if kind == CHOICE:
				_go(-1 if e.position.x > size.x * 0.45 and e.position.x < size.x * 0.62 else 1)
			elif kind == BUTTON:
				_press()
			return
		accept_event()
	elif e is InputEventMouseMotion and _slide_on:
		_slide(e.position.x)
	elif e.is_action_pressed("ui_accept"):
		accept_event()
		_press()
	elif (kind == CHOICE or kind == SLIDER) and e.is_action_pressed("ui_left", true):
		accept_event()
		_go(-1)
	elif (kind == CHOICE or kind == SLIDER) and e.is_action_pressed("ui_right", true):
		accept_event()
		_go(1)


func _bar() -> Rect2:
	var h := 18.0 if big else 10.0
	return Rect2(size.x * 0.52, size.y * 0.5 - h * 0.5, size.x * 0.29, h)


func _slide(x: float) -> void:
	var b := _bar()
	var n := clampf(snappedf(lo + (hi - lo) * (x - b.position.x) / b.size.x, step), lo, hi)
	if n != value:
		value = n
		queue_redraw()
		changed.emit()


func shown() -> String:
	return "%d%%" % roundi(value * 100.0) if percent else String.num(value, digits).pad_decimals(digits)


## the largest size at which the text fits into the width
func _fit(s: String, fs: int, room: float) -> int:
	var w := S.width(s, fs)
	return fs if w <= room else maxi(18, floori(fs * room / w))


func _draw() -> void:
	var mid_y := size.y * 0.5
	if kind == LABEL:
		var fs := _fit(text, _fs(24), size.x - 20)
		S.text(self, Vector2(10, mid_y + fs * 0.36), text, fs, Color(role, 0.95))
		return
	var on := has_focus() and not dead
	var r := Rect2(Vector2.ZERO, size)
	if on:
		S.panel(self, r.grow(4), Color(role, 0.16), Color(role, 0.25), 6.0, 16.0)
	var ring := role if on else Color(role if role != S.ACCENT else S.LINE, 0.45)
	if dead:
		ring = Color(S.MUTED, 0.25)
	if selected:
		S.panel(self, r, Color(S.PANEL, 1.0), S.ACCENT, 4.0, 10.0)
	else:
		S.panel(self, r, Color(S.PANEL, 0.95 if on else 0.72), ring, 3.0 if on else 1.5, 10.0)
	var col := S.TEXT if on or selected else Color(S.TEXT, 0.82)
	if dead:
		col = Color(S.MUTED, 0.45)
	if kind == BUTTON:
		var fs := _fit(text, _fs(24 if tab else 28), size.x - (20 if tab else 60))
		S.text(self, Vector2(size.x * 0.5 if tab else 24.0, mid_y + fs * 0.36), text, fs, S.ACCENT if selected else col, 1 if tab else 0)
		if on and not tab:
			draw_colored_polygon(PackedVector2Array([Vector2(size.x - 34, mid_y - 10), Vector2(size.x - 18, mid_y), Vector2(size.x - 34, mid_y + 10)]), role)
		return
	var name_fs := _fit(text, _fs(22), size.x * (0.48 if kind == SLIDER else 0.46))
	S.text(self, Vector2(24, mid_y + name_fs * 0.36), text, name_fs, S.MUTED if not dead else col)
	if kind == CHOICE:
		var v := str(values[index])
		var vfs := _fit(v, _fs(26), size.x * 0.36)
		S.text(self, Vector2(size.x * 0.76, mid_y + vfs * 0.36), v, vfs, col, 1)
		if values.size() < 2:
			return
		var c := role if on else Color(S.MUTED, 0.5)
		if dead:
			c = Color(S.MUTED, 0.2)
		var a := size.x * 0.52
		var b := size.x - 18.0
		draw_colored_polygon(PackedVector2Array([Vector2(a + 12, mid_y - 10), Vector2(a, mid_y), Vector2(a + 12, mid_y + 10)]), c)
		draw_colored_polygon(PackedVector2Array([Vector2(b - 12, mid_y - 10), Vector2(b, mid_y), Vector2(b - 12, mid_y + 10)]), c)
	else:
		var b := _bar()
		draw_rect(b, Color(S.BG2, 0.9))
		var w := b.size.x * (value - lo) / (hi - lo)
		draw_rect(Rect2(b.position, Vector2(w, b.size.y)), (role if on else S.LINE.darkened(0.3)) if not dead else Color(S.MUTED, 0.3))
		draw_circle(b.position + Vector2(w, b.size.y * 0.5), b.size.y * 1.1, col, true, -1.0, true)
		var vfs := _fit(shown(), _fs(26), size.x * 0.16)
		S.text(self, Vector2(size.x - 14, mid_y + vfs * 0.36), shown(), vfs, col, 2)
