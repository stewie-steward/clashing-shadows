extends Node2D
## The asset sheet (SPEC 6c, G1): every picture of the game at real size on the game's own ground.
## The game hands over `entries`: [{group, name, size: Vector2, draw: Callable(ci, at: Vector2, t: float)}]
## `at` is the lower middle of the cell. An entry without a draw function, or marked missing, shows as an empty slot.
const S := preload("../menu/style.gd")
const HEAD := 150.0

var entries: Array = []
var ground: Callable                     ## func(ci, rect): what lies behind a cell
var themes: Array = ["FUTURE SAMURAI"]
var lights: Array = ["NORMAL"]
var set_light: Callable                  ## func(index)
var set_theme: Callable                  ## func(index)
var theme := 0
var closed: Callable
var light := 0
var animate := true
var _t := 0.0
var _scroll := 0.0
var _height := 0.0
var _finger := false
var _from := Vector2.ZERO


func _process(dt: float) -> void:
	if animate:
		_t += dt
	queue_redraw()


func _buttons() -> Array:
	var out := []
	if closed.is_valid():
		out.append(["BACK", "back"])
	out.append(["THEME: " + str(themes[theme]), "theme"])
	out.append(["LIGHT: " + str(lights[light]), "light"])
	out.append(["ANIMATION: " + ("ON" if animate else "OFF"), "animate"])
	return out


func _button_rect(n: int) -> Rect2:
	return Rect2(30 + n * 470, 18, 450, 120)


func _tap(p: Vector2) -> void:
	var list := _buttons()
	for n in list.size():
		if _button_rect(n).has_point(p):
			match list[n][1]:
				"back":
					closed.call()
				"theme":
					theme = (theme + 1) % themes.size()
					if set_theme.is_valid():
						set_theme.call(theme)
				"light":
					light = (light + 1) % lights.size()
					if set_light.is_valid():
						set_light.call(light)
				"animate":
					animate = not animate


func _move(by: float) -> void:
	_scroll = clampf(_scroll + by, 0.0, maxf(0.0, _height - 1080.0))


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_finger = e.pressed
			if e.pressed:
				_from = e.position
			elif e.position.distance_to(_from) < 24.0:
				_tap(make_input_local(e).position)
		elif e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_move(-120.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 120.0)
	elif e is InputEventMouseMotion and _finger:
		_move(-e.relative.y)
	elif e.is_action_pressed("ui_down", true):
		_move(160.0)
	elif e.is_action_pressed("ui_up", true):
		_move(-160.0)
	elif e.is_action_pressed("ui_cancel") and closed.is_valid():
		closed.call()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), S.BG2)
	var x := 30.0
	var y := HEAD + 20.0 - _scroll
	var line := 0.0
	var group := ""
	for e: Dictionary in entries:
		var cell := Vector2(maxf(e.size.x + 40.0, 260.0), e.size.y + 80.0)
		if e.group != group:
			y += line
			group = e.group
			S.text(self, Vector2(30, y + 44), group, 36, S.ACCENT)
			y += 64.0
			x = 30.0
			line = 0.0
		elif x + cell.x > 1890.0:
			y += line
			x = 30.0
			line = 0.0
		line = maxf(line, cell.y + 14.0)
		var r := Rect2(x, y, cell.x, cell.y)
		x += cell.x + 14.0
		if r.end.y < HEAD or r.position.y > 1080.0:
			continue
		if ground.is_valid():
			ground.call(self, r)
		else:
			draw_rect(r, S.BG1)
		var at := Vector2(r.position.x + r.size.x * 0.5, r.end.y - 52.0)
		var fn: Callable = e.get("draw", Callable())
		if fn.is_valid() and not e.get("missing", false):
			fn.call(self, at, _t)
		else:
			var slot := Rect2(at - Vector2(e.size.x * 0.5, e.size.y), e.size)
			draw_rect(slot, S.DANGER, false, 4.0)
			draw_line(slot.position, slot.end, S.DANGER, 3.0)
			S.text(self, slot.get_center(), "MISSING", 30, S.DANGER, 1)
		S.text(self, Vector2(at.x, r.end.y - 14.0), e.name, 30, S.TEXT, 1)
	_height = y + line + _scroll + 30.0
	draw_rect(Rect2(0, 0, 1920, HEAD), S.BG1)
	var list := _buttons()
	for n in list.size():
		var r := _button_rect(n)
		S.panel(self, r, S.PANEL, S.LINE, 2.0, 10.0)
		S.text(self, r.get_center() + Vector2(0, 11), list[n][0], 30, S.TEXT, 1)
