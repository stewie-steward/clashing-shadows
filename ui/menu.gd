extends "res://ui/kit.gd"
# Main menu, match setup, settings, pause and the end of a match. Mouse, or arrow keys and Enter.
signal chose(what: String)

const General = preload("res://bot/general.gd")

var page := ""                              # main, play, settings, pause, end, or empty
var back := "main"
var web := false
var set_ := {"volume": 0.7, "full": false, "calm": false, "edge": true, "ui": 1.0}
var opt := {"army": 0, "foe": 1, "level": 1, "look": 1, "foe_look": 1, "color": 0, "foe_color": 1, "speed": 1.0}
var result := {}                            # win, how, time, history, me, teams
var busy := false
var clock := 0.0
var note := ""
var note_at := -99.0
var armies_ready := 2                       # armies that can be chosen
var levels := [0, 1, 2, 3]

func open(p: String, from := "") -> void:
	if from != "":
		back = from
	page = p
	focus = 0
	visible = p != ""

func say(s: String) -> void:
	note = s
	note_at = clock

func close_() -> void:
	open("")

func escape() -> void:
	match page:
		"play": open("main")
		"settings": open(back)
		"pause": chose.emit("continue")
		"end": chose.emit("menu")

func _process(dt: float) -> void:
	clock += dt

func _draw() -> void:
	if page == "":
		return
	begin()
	if page == "pause" or page == "end" or (page == "settings" and back == "pause"):
		draw_rect(Rect2(Vector2.ZERO, size), Color(L.C.bg2, 0.72))
	else:
		_backdrop()
	match page:
		"main": _main()
		"play": _play()
		"settings": _settings()
		"pause": _pause()
		"end": _end()
	if _n > 0:
		focus = posmod(focus, _n)
	finish()

func _backdrop() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), L.C.bg1)
	var pts := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, size.y * 0.55), Vector2(0, size.y * 0.55)])
	draw_polygon(pts, PackedColorArray([L.C.bg0, L.C.bg0, L.C.bg1, L.C.bg1]))
	draw_polygon(PackedVector2Array([Vector2(0, size.y * 0.55), Vector2(size.x, size.y * 0.55), size, Vector2(0, size.y)]), PackedColorArray([L.C.bg1, L.C.bg1, L.C.bg2, L.C.bg2]))
	var g := 26.0 * u
	var x := 0.0
	while x < size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(L.C.line, 0.10), 1.0)
		x += g
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(L.C.line, 0.10), 1.0)
		y += g
	# two keeps facing each other
	for k in 2:
		var s := 1.0 if k == 0 else -1.0
		var o := Vector2(size.x * (0.14 if k == 0 else 0.86), size.y)
		var col := Color(L.TEAMS[k], 0.35)
		for q in 4:
			var w := (190.0 - q * 38.0) * u
			var top := o.y - (90.0 + q * 95.0) * u
			draw_rect(Rect2(o.x - w * 0.62, top, w * 1.24, 95 * u), Color(L.C.bg2, 0.85))
			var e := (22.0 if k == 0 else 34.0) * u
			draw_colored_polygon(PackedVector2Array([Vector2(o.x - w * 0.8 - e, top + (4.0 if k == 0 else -12.0) * u), Vector2(o.x - w * 0.5, top - 34 * u), Vector2(o.x + w * 0.5, top - 34 * u), Vector2(o.x + w * 0.8 + e, top + (4.0 if k == 0 else -12.0) * u), Vector2(o.x + w * 0.7, top + 12 * u), Vector2(o.x - w * 0.7, top + 12 * u)]), Color(L.C.bg2.lerp(L.TEAMS[k], 0.12), 0.95))
			draw_line(Vector2(o.x - w * 0.7, top + 13 * u), Vector2(o.x + w * 0.7, top + 13 * u), col, 3 * u)
		draw_line(Vector2(o.x, o.y - 440 * u), Vector2(o.x, o.y - 510 * u), Color(L.C.muted, 0.5), 3 * u)
		draw_colored_polygon(PackedVector2Array([Vector2(o.x, o.y - 510 * u), Vector2(o.x + s * 62 * u, o.y - 495 * u + sin(clock * 2.0) * 3 * u), Vector2(o.x, o.y - 474 * u)]), Color(L.TEAMS[k], 0.75))

func _title(y: float) -> void:
	var s := L.TITLE.to_upper()
	text(Vector2(size.x * 0.5 + 3 * u, y + 3 * u), s, 58, L.C.bg2, 1, true)
	text(Vector2(size.x * 0.5, y), s, 58, L.C.accent, 1, true)

func _main() -> void:
	_title(size.y * 0.25)
	text(Vector2(size.x * 0.5, size.y * 0.25 + 38 * u), "Two armies, five villages, one keep to break", 19, L.C.muted, 1)
	var w := 340 * u
	var x := size.x * 0.5 - w * 0.5
	var y := size.y * 0.42
	if button(Rect2(x, y, w, 60 * u), "PLAY", L.C.accent, 25, true):
		open("play")
		return
	y += 78 * u
	if button(Rect2(x, y, w, 50 * u), "WATCH A RECORDING", L.C.line, 19, true):
		chose.emit("paste")
		return
	y += 66 * u
	if button(Rect2(x, y, w, 50 * u), "SETTINGS", L.C.line, 19, true):
		open("settings", "main")
		return
	y += 66 * u
	if not web and button(Rect2(x, y, w, 50 * u), "QUIT", L.C.danger, 19, true):
		chose.emit("quit")
	if note != "" and clock - note_at < 6.0:
		text(Vector2(size.x * 0.5, y + 84 * u), note, 16, L.C.koku, 1)
	text(Vector2(size.x - 14 * u, size.y - 12 * u), "Version " + L.VERSION, 13, L.C.muted, 2)

func _play() -> void:
	var w := 900 * u
	var x := size.x * 0.5 - w * 0.5
	var y := maxf(40 * u, size.y * 0.5 - 390 * u)
	box(Rect2(x - 28 * u, y, w + 56 * u, 780 * u), Color(L.C.bg2, 0.88), Color(L.C.line, 0.6), 12.0)
	text(Vector2(size.x * 0.5, y + 44 * u), "SKIRMISH", 30, L.C.accent, 1, true)
	y += 66 * u
	var h := 38 * u
	var names := []
	for k in armies_ready:
		names.append(L.ARMY[k].name[0])
	for k in 2:
		var a: String = "army" if k == 0 else "foe"
		text(Vector2(x, y + 16 * u), "YOU" if k == 0 else "ENEMY", 18, L.TEAMS[opt["color" if k == 0 else "foe_color"]], 0, true)
		y += 26 * u
		opt[a] = choice(Vector2(x, y), w, h, "Army", names, mini(opt[a], armies_ready - 1))
		y += 42 * u
		var d: Dictionary = L.ARMY[opt[a]]
		text(Vector2(x + 172 * u, y + 12 * u), d.line, 15, L.C.text)
		text(Vector2(x + 172 * u, y + 32 * u), d.gift, 14, L.C.muted)
		text(Vector2(x + 172 * u, y + 51 * u), d.power[opt["look" if k == 0 else "foe_look"]] + ": " + d.power_text, 14, L.C.muted)
		y += 64 * u
		var l := "look" if k == 0 else "foe_look"
		opt[l] = choice(Vector2(x, y), w, h, "Look", L.LOOKS, opt[l])
		y += 46 * u
		var c := "color" if k == 0 else "foe_color"
		var was: int = opt[c]
		opt[c] = choice(Vector2(x, y), w, 28 * u, "Colour", L.TEAM_NAMES, opt[c], L.TEAMS)
		if opt.color == opt.foe_color:                # never the same colour twice
			if k == 0:
				opt.foe_color = was
			else:
				opt.foe_color = posmod(opt.foe_color + (1 if opt.foe_color >= was else -1), L.TEAMS.size())
		y += 48 * u
	var lv := []
	for k in levels:
		lv.append(General.LEVELS[k].name)
	opt.level = levels[choice(Vector2(x, y), w, h, "Strength", lv, maxi(0, levels.find(opt.level)))]
	y += 46 * u
	text(Vector2(x + 172 * u, y + 10 * u), ["Builds and defends, never attacks. Good for a first look.", "Slow, one thing at a time, no attack before 6:30.", "Scouts, takes villages, attacks when it feels stronger.", "Quick, answers your army, raids. No extra money on any level."][opt.level], 15, L.C.muted)
	y += 26 * u
	if button(Rect2(x, y, w * 0.3, 52 * u), "BACK", L.C.line, 18, true):
		open("main")
	elif button(Rect2(x + w * 0.33, y, w * 0.67, 52 * u), "LOADING ..." if busy else "START", L.C.accent, 22, true, false, not busy):
		chose.emit("start")

func _settings() -> void:
	var w := 560 * u
	var x := size.x * 0.5 - w * 0.5
	var y := size.y * 0.5 - 250 * u
	box(Rect2(x - 28 * u, y, w + 56 * u, 480 * u), Color(L.C.bg2, 0.93), Color(L.C.line, 0.6), 12.0)
	text(Vector2(size.x * 0.5, y + 44 * u), "SETTINGS", 28, L.C.accent, 1, true)
	y += 74 * u
	var old := set_.duplicate()
	set_.volume = slider(Vector2(x, y), w, "Volume", set_.volume, 0.0, 1.0, "%d%%" % roundi(set_.volume * 100), "vol")
	y += 58 * u
	set_.full = choice(Vector2(x, y), w, 36 * u, "Full screen", ["Off", "On"], int(set_.full)) == 1
	y += 50 * u
	set_.calm = choice(Vector2(x, y), w, 36 * u, "Calm mode", ["Off", "On"], int(set_.calm)) == 1
	y += 50 * u
	set_.edge = choice(Vector2(x, y), w, 36 * u, "Scroll at edge", ["Off", "On"], int(set_.edge)) == 1
	y += 50 * u
	var sizes := [0.8, 1.0, 1.2, 1.4]
	set_.ui = sizes[choice(Vector2(x, y), w, 36 * u, "Text size", ["80%", "100%", "120%", "140%"], maxi(0, sizes.find(set_.ui)))]
	y += 44 * u
	text(Vector2(x, y + 14 * u), "Calm mode: no shaking, no flashing, still water.", 14, L.C.muted)
	y += 34 * u
	if old != set_:
		chose.emit("settings")
	if button(Rect2(x, y, w, 48 * u), "BACK", L.C.line, 18, true):
		open(back)

func _pause() -> void:
	var w := 340 * u
	var x := size.x * 0.5 - w * 0.5
	var y := size.y * 0.5 - 210 * u
	text(Vector2(size.x * 0.5, y), "PAUSED", 40, L.C.accent, 1, true)
	y += 40 * u
	for b in [["CONTINUE", "continue", L.C.accent], ["RESTART", "restart", L.C.line], ["SETTINGS", "settings", L.C.line], ["SURRENDER", "surrender", L.C.danger], ["BACK TO MENU", "menu", L.C.danger]]:
		if button(Rect2(x, y, w, 50 * u), b[0], b[2], 19, true):
			if b[1] == "settings":
				open("settings", "pause")
			else:
				chose.emit(b[1])
			return
		y += 62 * u

func _end() -> void:
	var w := 860 * u
	var x := size.x * 0.5 - w * 0.5
	var y := size.y * 0.5 - 330 * u
	box(Rect2(x - 28 * u, y, w + 56 * u, 640 * u), Color(L.C.bg2, 0.93), Color(L.C.line, 0.7), 12.0)
	text(Vector2(size.x * 0.5, y + 60 * u), "VICTORY" if result.win else "DEFEAT", 48, L.C.ok if result.win else L.C.danger, 1, true)
	text(Vector2(size.x * 0.5, y + 92 * u), result.how + "  " + result.time, 18, L.C.text, 1)
	_chart(Rect2(x, y + 112 * u, w, 410 * u))
	y += 550 * u
	var each := w / 4.0
	for b in [["PLAY AGAIN", "restart", L.C.accent], ["CHANGE MATCH", "setup", L.C.line], ["COPIED" if clock - note_at < 3.0 else "COPY RECORDING", "copy", L.C.line], ["MENU", "menu", L.C.line]]:
		if button(Rect2(x, y, each - 10 * u, 52 * u), b[0], b[2], 16, true):
			chose.emit(b[1])
			return
		x += each

# The match as two curves: what the squads were worth, and what came in every minute.
func _chart(r: Rect2) -> void:
	var me: int = result.me
	var h: Array = result.history
	var col := [result.teams[0], result.teams[1]]
	var who := ["You", "Enemy"] if me == 0 else ["Enemy", "You"]
	var y := r.position.y + 14 * u
	for q in [["Koku earned", result.earned], ["Value lost", result.lost], ["Villages at the end", result.villages]]:
		var k: int = [0, 1, 2][["Koku earned", "Value lost", "Villages at the end"].find(q[0])]
		var x: float = r.position.x + k * r.size.x / 3.0
		text(Vector2(x, y), q[0], 14, L.C.muted)
		text(Vector2(x, y + 24 * u), str(q[1][me]), 21, col[me], 0, true)
		text(Vector2(x + 110 * u, y + 24 * u), str(q[1][1 - me]), 21, col[1 - me], 0, true)
	if h.size() < 2:
		text(r.get_center(), "Too short for a timeline", 15, L.C.muted, 1)
		return
	var end: float = h[-1][0]
	for part in 2:
		var b := Rect2(r.position.x + 52 * u, r.position.y + (74 + part * 172) * u, r.size.x - 118 * u, 128 * u)
		text(b.position + Vector2(-52, -8) * u, ["Worth of the squads", "Koku a minute"][part], 14, L.C.text, 0, true)
		var top := 100.0
		var lines := [[], []]
		for k in 2:
			for i in h.size():
				var v: float = h[i][2 + k * 2]
				if part == 1:
					var from: int = maxi(0, i - 3)
					v = (h[i][1 + k * 2] - h[from][1 + k * 2]) * 1200.0 / (h[i][0] - h[from][0]) if i > from else 0.0
				lines[k].append(v)
				top = maxf(top, v)
		var tick: float = [50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000][clampi([50, 100, 250, 500, 1000, 2500, 5000, 10000, 25000].bsearch(int(top / 3.0)), 0, 8)]
		var g := 0.0
		while g <= top:
			var gy := b.end.y - g / top * b.size.y
			draw_line(Vector2(b.position.x, gy), Vector2(b.end.x, gy), Color(1, 1, 1, 0.10), 1.0)
			text(Vector2(b.position.x - 6 * u, gy + 5 * u), str(int(g)), 12, L.C.muted, 2)
			g += tick
		var minute := 1200.0 * (1 if end < 9600 else 2 if end < 21600 else 5)
		var m := minute
		while m <= end:
			var gx := b.position.x + m / end * b.size.x
			draw_line(Vector2(gx, b.position.y), Vector2(gx, b.end.y), Color(1, 1, 1, 0.06), 1.0)
			text(Vector2(gx, b.end.y + 15 * u), L.clock(int(m)), 12, L.C.muted, 1)
			m += minute
		var ends := [0.0, 0.0]
		for k in [1 - me, me]:
			var p := PackedVector2Array()
			for i in h.size():
				p.append(Vector2(b.position.x + h[i][0] / end * b.size.x, b.end.y - lines[k][i] / top * b.size.y))
			draw_polyline(p, col[k], 2.4 * u, true)
			ends[k] = p[-1].y
		if absf(ends[0] - ends[1]) < 16 * u:              # the names at the ends must not touch
			var up := 0 if ends[0] < ends[1] else 1
			var middle: float = (ends[0] + ends[1]) * 0.5
			ends[up] = middle - 8 * u
			ends[1 - up] = middle + 8 * u
		for k in 2:
			text(Vector2(b.end.x + 8 * u, ends[k] + 5 * u), who[k], 14, col[k], 0, true)
