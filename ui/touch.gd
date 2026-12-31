extends "res://ui/kit.gd"
# Fingers on the battlefield. Tap: choose, or send the chosen troops. Drag: move the map. Two fingers: zoom.
# Hold, then drag (or BOX first): choose a group. The buttons at the left stand for keys. The rules never see any of
# this: it ends in the same orders as mouse and keys.
const Sim = preload("res://rules/sim.gd")

const HOLD := 0.45                          # seconds until a finger counts as holding still
const BAR := [["army", "ARMY"], ["idle", "IDLE"], ["next", "NEXT"], ["alarm", "ALARM"], ["box", "BOX"], ["groups", "GROUPS"], ["clear", "X"], ["help", "HELP"]]

var main: Node
var enabled := false                        # the first touch turns it on, a key or the mouse off
var forced := false                         # ?touch or --touch: stays on
var pointer := Vector2(-1, -1)              # where the buttons of the battlefield see the finger
var ghost := Vector2(-1, -1)                # the place (tiles) chosen for a building, until it is tapped again
var box_next := false
var groups_open := false
var group_set := false
var fingers: Dictionary = {}
var state := ""                             # bar, hud, map, field, pan, box, pinch, dead
var _from := Vector2.ZERO
var _last := Vector2.ZERO
var _time := 0.0
var _button := ""
var _let_go := 0                            # frames until the pointer of a tap is forgotten

func reset() -> void:
	fingers.clear()
	state = ""
	pointer = Vector2(-1, -1)
	ghost = Vector2(-1, -1)
	box_next = false
	groups_open = false
	group_set = false
	if main:
		main.drag_from = Vector2(-1, -1)
		main.hud.held = false

# the buttons: name -> place
func buttons() -> Dictionary:
	var out := {}
	var w := 76.0 * u
	var h := 46.0 * u
	var bottom: float = main.hud.map_rect.position.y - 8.0 * u
	for k in BAR.size():
		out[BAR[k][0]] = Rect2(8 * u + (k % 2) * (w + 4 * u), bottom - (4 - k / 2) * (h + 4 * u), w, h)
	if groups_open:
		var x: float = out["groups"].end.x + 10 * u
		var y: float = out["groups"].position.y
		out["set"] = Rect2(x, y, 66 * u, h)
		for n in 5:
			out["g%d" % (n + 1)] = Rect2(x + 70 * u + n * 50 * u, y, 46 * u, h)
	return out

func _hit(p: Vector2) -> String:
	var b := buttons()
	for id in b:
		if b[id].has_point(p):
			return id
	return ""

func down(i: int, p: Vector2) -> void:
	fingers[i] = p
	if fingers.size() == 2 and state in ["field", "pan", "box"]:
		state = "pinch"
		main.drag_from = Vector2(-1, -1)
		return
	if fingers.size() > 1:
		return
	_from = p
	_last = p
	_time = 0.0
	_button = _hit(p)
	_let_go = 0
	if _button != "":
		state = "bar"
	elif main.hud.map_rect.has_point(p):
		state = "map"
		pointer = p
		main.hud.held = true
	elif main.hud.covers(p):
		state = "hud"
		pointer = p
	else:
		state = "field"

func move(i: int, p: Vector2) -> void:
	if not fingers.has(i):
		return
	var was: Vector2 = fingers[i]
	if state == "pinch" and fingers.size() >= 2:
		var keys := fingers.keys()
		var a: Vector2 = fingers[keys[0]]
		var b: Vector2 = fingers[keys[1]]
		fingers[i] = p
		var a2: Vector2 = fingers[keys[0]]
		var b2: Vector2 = fingers[keys[1]]
		var mid := (a2 + b2) * 0.5
		if a.distance_to(b) > 10.0:
			main._zoom(a2.distance_to(b2) / a.distance_to(b), mid)
		main._look_at(main.world.cam - (mid - (a + b) * 0.5) / main.world.zoom)
		return
	fingers[i] = p
	var far := p.distance_to(_from) > 14.0 * u
	match state:
		"field":
			if far:
				if box_next:
					state = "box"
					main.drag_from = _from
					pointer = p
				else:
					state = "pan"
					main._look_at(main.world.cam - (p - _from) / main.world.zoom)
		"pan":
			main._look_at(main.world.cam - (p - was) / main.world.zoom)
		"box", "map":
			pointer = p
		"hud":
			pointer = p
			if far:
				state = "dead"
				pointer = Vector2(-1, -1)

func tick(dt: float) -> void:
	_time += dt
	if state == "field" and _time > HOLD:
		state = "box"
		main.drag_from = _from
		pointer = _from
	if _let_go > 0:
		_let_go -= 1
		if _let_go == 0 and fingers.is_empty():
			pointer = Vector2(-1, -1)

func up(i: int) -> void:
	if not fingers.has(i):
		return
	var p: Vector2 = fingers[i]
	fingers.erase(i)
	match state:
		"bar":
			if _hit(p) == _button:
				_press(_button)
		"hud":
			if _time <= HOLD:                  # holding shows what a button does, a short tap presses it
				pointer = p
				main.hud.pressed = true
				_let_go = 2
			else:
				pointer = Vector2(-1, -1)
		"map":
			var at: Vector2 = (p - main.hud.map_rect.position) / main.hud.map_rect.size.x * main.sim.S
			main.hud.held = false
			pointer = Vector2(-1, -1)
			if main.hud.map_rect.has_point(p):
				if main.hud.mode == "amove" or main.hud.mode == "power":
					main.strike(at)
				elif _time > HOLD:
					main._smart(at, false, true)
		"field":
			main.tap(p)
		"box":
			if main.drag_from.distance_to(p) > 14.0 * u:
				main._box(main.drag_from, p, false)
			main.drag_from = Vector2(-1, -1)
			pointer = Vector2(-1, -1)
			box_next = false
	if state != "hud":
		pointer = Vector2(-1, -1)
	state = "" if fingers.is_empty() else "dead"

func _press(id: String) -> void:
	main.sound.play("click", 0, 0.5)
	match id:
		"army": main.whole_army()
		"idle": main._idle_builder()
		"next": main._next_building()
		"alarm": main.jump_alarm()
		"box": box_next = not box_next
		"groups":
			groups_open = not groups_open
			group_set = false
		"set": group_set = not group_set
		"clear":
			if main.hud.mode != "":
				main._cancel()
			else:
				main._select([])
			box_next = false
		"help": main.toggle_help()
		_:
			main._group_key(int(id.substr(1)), group_set, false)
			group_set = false

func _draw() -> void:
	begin()
	var b := buttons()
	var names := {}
	for a in BAR:
		names[a[0]] = a[1]
	for id in b:
		var r: Rect2 = b[id]
		var on: bool = (id == "box" and box_next) or (id == "groups" and groups_open) or (id == "set" and group_set)
		var label: String = names.get(id, "SET" if id == "set" else id.substr(1))
		box(r, L.C.accent if on else Color(L.C.bg2, 0.82), Color(L.C.line, 0.8), 8.0)
		text(r.get_center() + Vector2(0, 6 * u), label, 16, L.C.bg2 if on else L.C.text, 1, true)
	finish()
