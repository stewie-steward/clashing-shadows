extends Node
# ?touchlog: says in the console what is on the screen and where, so that the browser test can put fingers on it.
# The browser plays the finger itself; this file only reads.
var main: Node
var _said := ""
var _wait := 0.0
var _pace := 0

func _process(dt: float) -> void:
	_wait -= dt
	if _wait > 0.0 or not main.menu:
		return
	_wait = 0.25
	if main.match_ and main.sim and Time.get_ticks_msec() > _pace:      # how well this device keeps up with the others
		_pace = Time.get_ticks_msec() + 5000
		print("PACE step %d, %.1f s behind, %d pictures a second, step %.1f ms (worst %.1f), %s" % [main.sim.t, main.match_.net.behind(), Engine.get_frames_per_second(), main.hud.step_ms, main.hud.step_worst, main.match_.net.state])
		main.hud.step_worst = 0.0
	var at := {}
	var s := {"page": main.menu.page, "playing": main.playing, "held": main.held, "touch": main.touch.enabled, "sheet": main.sheet != null}
	if main.menu.page != "":
		for i in main.menu.items:
			if i.kind != 3 and not i.dead:
				at[i.text] = _xy(i.get_global_transform_with_canvas() * (i.size * 0.5))
	elif main.playing and main.sim:
		s.sel = main.sel.size()
		s.mode = main.hud.mode
		s.cam = _xy(main.world.cam)
		s.zoom = roundi(main.world.zoom)
		for id in main.touch.buttons():
			at[id] = _xy(main.touch.buttons()[id].get_center())
		var u: float = main.hud.u
		var full: Vector2 = main.hud.size
		at["menu"] = _xy(Vector2(full.x - 60 * u, 24 * u))
		at["middle"] = _xy(full * 0.5)
		for k in 12:
			at["slot%d" % k] = _xy(Vector2(full.x - 310 * u + (k % 4) * 74 * u + 35 * u, full.y - 170 * u + (k / 4) * 52 * u + 24 * u))
	s.at = at
	var text := JSON.stringify(s)
	if text != _said:
		_said = text
		print("UI ", text)

func _xy(p: Vector2) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]
