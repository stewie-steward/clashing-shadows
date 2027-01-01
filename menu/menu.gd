extends Control
## The menu of every Godot game of the family (SPEC 12, DM1 to DM8). Copied unmodified into each game.
## The game hands over its entries as data in `game` (a Dictionary, see README.md); this file owns order, words and look.
const S := preload("style.gd")
const Row := preload("row.gd")
const Prefs := preload("prefs.gd")
const Board := preload("board.gd")
const Cloud := preload("cloud.gd")
const TABS: Array[String] = ["GAME", "CONTROLS", "REPLAY", "GENERAL", "AUDIO", "VIDEO"]
const HUB_PAGE := "https://github.com/stewie-steward/play-server"      # where HOST leads when the game does not run on a play hub
signal prefs_changed

var game := {}
var prefs := Prefs.new()
var board := Board.new()
var cloud := Cloud.new()                  ## account, shared leaderboard, savegames on the play server
var _extras: Array[Node] = []
var page := ""
var tab := 0
var items: Array[Row] = []
var touch_mode: Callable                 ## true: fingers, so larger controls
var sound: Callable                      ## func(name)
var note := ""                           ## short answer next to the controls ("COPIED")
var note_good := true
var _list := Control.new()               ## the clipping window of the lines
var _inner := Control.new()              ## what scrolls in it
var _back: Callable
var _scroll := 0.0
var _content := 0.0
var _finger := false
var _from := Vector2.ZERO
var _dragging := false
var _cols := 1
var _col := 0
var _y := 0.0
var _width := 640.0
var _x0 := 0.0
var _title := ""
var _title_at := Vector2.ZERO
var _tip_at := Vector2.ZERO
var _tip_align := 0
var _dim := false
var _replay_code := ""
var _replay_say := ""
var _replay_ok := false
var _fps := Label.new()
var _hub := 0                            # 0 = not known yet, 1 = the page comes from a play hub, 2 = it does not


func _ready() -> void:
	size = Vector2(1920, 1080)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.clip_contents = true
	_list.add_child(_inner)
	add_child(_list)
	var layer := CanvasLayer.new()
	layer.layer = 20
	_fps.position = Vector2(12, 1040)
	_fps.add_theme_font_size_override("font_size", 26)
	layer.add_child(_fps)
	add_child(layer)
	board.load_file()
	cloud.menu = self
	add_child(cloud)
	board.added.connect(cloud.scored)
	cloud.changed.connect(func() -> void:
		if page == "main":
			show_main(maxi(0, items.find(get_viewport().gui_get_focus_owner()))))
	visible = false
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__hub=0;fetch('../api/games',{cache:'no-store'}).then(r=>r.ok?r.json():null).then(j=>{window.__hub=j?1:2}).catch(()=>{window.__hub=2})", true)
	else:
		_hub = 2
		cloud.start.call_deferred()


func apply_prefs() -> void:
	Engine.max_fps = 30 if prefs.video.battery else 0
	_fps.visible = prefs.video.fps
	if not OS.has_feature("web"):
		var full := DisplayServer.window_get_mode() >= DisplayServer.WINDOW_MODE_FULLSCREEN
		if full != prefs.video.full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if prefs.video.full else DisplayServer.WINDOW_MODE_WINDOWED)
	prefs_changed.emit()


func _process(_dt: float) -> void:
	if _hub == 0:
		var h: Variant = JavaScriptBridge.eval("window.__hub", true)
		if h != null and int(h) > 0:
			_hub = int(h)
			if _hub == 1:
				cloud.start()
			if page == "main" and bool(_ask("multiplayer", false)):
				show_main(maxi(0, items.find(get_viewport().gui_get_focus_owner())))
	if _fps.visible:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()


func big() -> bool:
	return touch_mode.is_valid() and touch_mode.call()


func _ask(key: String, fallback: Variant = null) -> Variant:
	if not game.has(key):
		return fallback
	var x: Variant = game[key]
	return x.call() if x is Callable else x


func in_match() -> bool:
	return bool(_ask("in_match", false))


# ---------------------------------------------------------------- building a page

func open(name_: String, title: String, back: Callable, o := {}) -> void:
	for i in items:
		i.get_parent().remove_child(i)
		i.queue_free()
	items.clear()
	for n in _extras:
		n.queue_free()
	_extras.clear()
	page = name_
	_title = title
	_back = back
	note = ""
	_scroll = 0.0
	_dragging = false
	_dim = o.get("dim", false)
	_cols = o.get("cols", 1)
	_width = o.get("width", 640.0)
	var area: Rect2 = o.get("area", Rect2(140, 262, 640, 640))
	_x0 = 8.0
	_list.position = area.position - Vector2(8, 6)
	_list.size = area.size + Vector2(16, 12)
	_title_at = o.get("title_at", area.position + Vector2(-4, -82))
	_tip_at = o.get("tip_at", area.position + Vector2(0, -34))
	_tip_align = o.get("tip_align", 0)
	_y = 6.0
	_col = 0
	_content = 0.0
	_inner.position = Vector2.ZERO
	visible = name_ != ""
	queue_redraw()


func close() -> void:
	open("", "", Callable())


func row_height() -> float:
	return 124.0 if big() else 66.0


func _make(kind: int, text: String, act: Callable, hint: String, role: Color) -> Row:
	var i := Row.new()
	i.kind = kind
	i.text = text
	i.hint = hint
	i.role = role
	i.big = big()
	i.scale_text = prefs.text_scale()
	i.sound = func(n: String) -> void: if sound.is_valid(): sound.call(n)
	i.dragged = func() -> bool: return _dragging
	if act.is_valid():
		(i.pressed if kind == Row.BUTTON else i.changed).connect(act)
	i.focus_entered.connect(func() -> void:
		_show(i)
		queue_redraw())
	i.changed.connect(queue_redraw)
	items.append(i)
	return i


## the next line of the list (or the next cell, when the page has columns)
func add(kind: int, text: String, act := Callable(), hint := "", role := S.ACCENT) -> Row:
	var i := _make(kind, text, act, hint, role)
	var h := row_height()
	i.size = Vector2(_width, h)
	i.position = Vector2(_x0 + _col * (_width + 30.0), _y)
	_inner.add_child(i)
	_content = _y + h + 6.0
	_col += 1
	if _col >= _cols:
		_col = 0
		_y += h + 10.0
	return i


## a line that is filled by hand: x and width inside the list; `last` ends the line
func add_at(kind: int, text: String, act: Callable, x: float, w: float, last: bool, hint := "", role := S.ACCENT) -> Row:
	var i := _make(kind, text, act, hint, role)
	var h := row_height()
	i.size = Vector2(w, h)
	i.position = Vector2(_x0 + x, _y)
	_inner.add_child(i)
	_content = _y + h + 6.0
	if last:
		_y += h + 10.0
	return i


## a control that does not scroll, at a fixed place of the screen
func fixed(kind: int, text: String, act: Callable, r: Rect2, role := S.ACCENT) -> Row:
	var i := _make(kind, text, act, "", role)
	i.position = r.position
	i.size = r.size
	add_child(i)
	return i


func footer_y() -> float:
	return 1080.0 - row_height() - 26.0


func choice(text: String, values: Array, index: int, act: Callable, hint: Variant = "") -> Row:
	var i := add(Row.CHOICE, text, act)
	i.values = values
	i.index = index
	if hint is Array:
		i.hints = hint
	else:
		i.hint = hint
	return i


func slider(text: String, lo: float, hi: float, step: float, value: float, act: Callable, hint := "") -> Row:
	var i := add(Row.SLIDER, text, act, hint)
	i.lo = lo
	i.hi = hi
	i.step = step
	i.value = value
	i.percent = true
	return i


## a line of text over the whole width; a long one goes on in further lines
func label(text: String, role := S.TEXT) -> Row:
	while _col != 0:
		_col = (_col + 1) % _cols
		if _col == 0:
			_y += row_height() + 10.0
	var w := _width * _cols + 30.0 * (_cols - 1)
	var fs := roundi((maxf(24 * 1.3, 32.0) if big() else 24.0) * prefs.text_scale())
	var lines: Array[String] = [""]
	for word: String in text.split(" "):
		var longer := word if lines[-1] == "" else lines[-1] + " " + word
		if lines[-1] != "" and S.width(longer, fs) > w - 20:
			lines.append(word)
		else:
			lines[-1] = longer
	var i: Row
	for line: String in lines:
		i = _make(Row.LABEL, line, Callable(), "", role)
		i.focus_mode = Control.FOCUS_NONE
		var h := fs * 1.5
		i.size = Vector2(w, h)
		i.position = Vector2(_x0, _y)
		i.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_inner.add_child(i)
		_y += h + 2.0
	_y += 8.0
	_content = _y
	return i


## a picture of a page that is no line of it; it goes with the page
func extra(n: Control, r: Rect2) -> void:
	n.position = r.position
	n.size = r.size
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_extras.append(n)
	add_child(n)


## links the controls in a ring and puts the focus on one of them
func ready_page(focus := 0) -> void:
	link()
	if items.is_empty():
		return
	focus = clampi(focus, 0, items.size() - 1)
	for n in items.size():
		var i: Row = items[(focus + n) % items.size()]
		if i.dead or i.kind == Row.LABEL:
			continue
		var s := i.sound
		i.sound = Callable()
		i.grab_focus()
		i.sound = s
		break
	queue_redraw()


func link() -> void:
	var live := items.filter(func(i: Row) -> bool: return not i.dead and i.kind != Row.LABEL)
	for i in items:
		i.focus_mode = Control.FOCUS_NONE if i.dead or i.kind == Row.LABEL else Control.FOCUS_ALL
		i.queue_redraw()
	for n in live.size():
		var i: Row = live[n]
		var up: Row = live[posmod(n - 1, live.size())]
		var down: Row = live[(n + 1) % live.size()]
		i.focus_neighbor_top = i.get_path_to(up)
		i.focus_neighbor_bottom = i.get_path_to(down)
		i.focus_neighbor_left = i.get_path_to(up if i.tab else i)
		i.focus_neighbor_right = i.get_path_to(down if i.tab else i)


func say(what: String, good := true) -> void:
	note = what
	note_good = good
	queue_redraw()


func back() -> bool:
	if page == "" or not _back.is_valid():
		return false
	if sound.is_valid():
		sound.call("move")
	_back.call()
	return true


# ---------------------------------------------------------------- scrolling

func _max_scroll() -> float:
	return maxf(0.0, _content + 6.0 - _list.size.y)


func _set_scroll(v: float) -> void:
	_scroll = clampf(v, 0.0, _max_scroll())
	_inner.position.y = -_scroll
	queue_redraw()


func _show(i: Row) -> void:
	if i.get_parent() != _inner or _finger:
		return
	if i.position.y - 6.0 < _scroll:
		_set_scroll(i.position.y - 6.0)
	elif i.position.y + i.size.y + 6.0 > _scroll + _list.size.y:
		_set_scroll(i.position.y + i.size.y + 6.0 - _list.size.y)


func _input(e: InputEvent) -> void:
	if page == "":
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			_finger = e.pressed
			if e.pressed:
				_from = e.position
				_dragging = false
		elif e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_set_scroll(_scroll + (-90.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 90.0))
	elif e is InputEventMouseMotion and _finger and _max_scroll() > 0.0:
		if not _dragging and absf(e.position.y - _from.y) > 24.0:
			_dragging = true
		if _dragging:
			_set_scroll(_scroll - e.relative.y)


# ---------------------------------------------------------------- the pages

func show_main(focus := 0) -> void:
	open("main", "", Callable(), {"area": Rect2(140, 408 if big() else 420, 640, 672), "tip_at": Vector2(140, 406)})
	var go := bool(_ask("can_continue", false))
	add(Row.BUTTON, "PLAY", func() -> void: show_play(), str(_ask("play_hint", "")), S.PLAY)
	add(Row.BUTTON, "CONTINUE", func() -> void: game["continue"].call(), "Back to the match on hold" if go else "", S.INFO).dead = not go
	var multi := bool(_ask("multiplayer", false))
	var half := (_width - 10.0) * 0.5
	if multi:                                    # together: on a play hub both lead into its lobby, elsewhere HOST shows how to get a hub
		add_at(Row.BUTTON, "JOIN", _to_hub.bind("#join"), 0, half, false, "Join friends with their code" if _hub == 1 else "Joining works on a play hub").dead = _hub != 1
		add_at(Row.BUTTON, "HOST", _to_hub.bind("?host="), half + 10.0, half, true, "Open a room for friends" if _hub == 1 else "How to run a play hub for you and your friends")
	if cloud.available:
		add_at(Row.BUTTON, "LEADERBOARD", func() -> void: show_board(), 0, half, false, "", S.OK)
		add_at(Row.BUTTON, cloud.label_text(), func() -> void: cloud.show_account(show_main), half + 10.0, half, true, "Your account on the play hub", S.INFO)
	else:
		add(Row.BUTTON, "LEADERBOARD", func() -> void: show_board(), "", S.OK)
	var at := items.size()
	var settings := func() -> void: show_settings(show_main.bind(at), 0)
	if OS.has_feature("web"):
		add(Row.BUTTON, "SETTINGS", settings)
	elif multi and big():                        # six lines do not fit on a small screen
		add_at(Row.BUTTON, "SETTINGS", settings, 0, half, false)
		add_at(Row.BUTTON, "QUIT", _quit, half + 10.0, half, true, "", S.DANGER)
	else:
		add(Row.BUTTON, "SETTINGS", settings)
		add(Row.BUTTON, "QUIT", _quit, "", S.DANGER)
	ready_page(focus)
	cloud.on_main.call_deferred()


func _quit() -> void:
	await cloud.flush()
	get_tree().quit()


func _to_hub(how: String) -> void:
	if _hub == 1:
		var id := "location.pathname.split('/').filter(x=>x&&!/\\.html?$/.test(x)).pop()"
		JavaScriptBridge.eval("location.href='../%s'%s" % [how, "+encodeURIComponent(" + id + ")" if how == "?host=" else ""], true)
	elif OS.has_feature("web"):
		JavaScriptBridge.eval("(function(u){var w=window.open(u,'_blank');if(!w)location.href=u})('%s')" % HUB_PAGE, true)
	else:
		OS.shell_open(HUB_PAGE)


# ---------------------------------------------------------------- a match from the play hub

func _match_page(name_: String, title: String, back: Callable) -> void:
	var w := 1100.0 if big() else 800.0
	open(name_, title, back, {"area": Rect2(960 - w * 0.5, 330, w, 720), "width": w, "title_at": Vector2(960, 230), "tip_at": Vector2(960, 285), "tip_align": 1, "dim": true})


## before the match runs ("WAITING FOR BEN"), while the connection is gone, or when joining failed
func show_wait(title: String, text: String, cancel: Callable) -> void:
	_match_page("wait", title, Callable())
	if text != "":
		label(text)
	ready_page(items.find(add(Row.BUTTON, "BACK TO HUB", cancel)))


## the pause key in a match: nothing stops, it only asks
func show_leave(text: String, yes: Callable) -> void:
	_match_page("leave", "LEAVE THE MATCH?", close)
	if text != "":
		label(text)
	var stay := add(Row.BUTTON, "KEEP PLAYING", close, "", S.PLAY)
	add(Row.BUTTON, "SETTINGS", func() -> void: show_settings(show_leave.bind(text, yes), 5))
	add(Row.BUTTON, "LEAVE", yes, "", S.DANGER)
	ready_page(items.find(stay))


## the end of a match; rows: [[left, right], ...]
func show_result(title: String, rows: Array, back: Callable) -> void:
	_match_page("result", title, Callable())
	var half := _width * 0.5
	for r: Array in rows:
		var fs := (34.0 if big() else 24.0) * prefs.text_scale()
		for n in 2:
			var i := _make(Row.LABEL, str(r[n]) if n < r.size() else "", Callable(), "", S.TEXT if n == 0 else S.ACCENT)
			i.focus_mode = Control.FOCUS_NONE
			i.mouse_filter = Control.MOUSE_FILTER_IGNORE
			i.position = Vector2(_x0 + half * n, _y)
			i.size = Vector2(half, fs * 1.5)
			_inner.add_child(i)
		_y += fs * 1.5 + 2.0
	_y += 10.0
	ready_page(items.find(add(Row.BUTTON, "BACK TO HUB", back, "", S.PLAY)))


## the game's own choices; it adds them and returns {start: Callable, focus_start: bool}
func show_play() -> void:
	var cols := 2 if big() else 1
	open("play", "PLAY", show_main, {"area": Rect2(140, 236, 1670 if big() else 640, footer_y() - 250), "cols": cols, "width": 810.0 if big() else 640.0, "title_at": Vector2(136, 170), "tip_at": Vector2(140, 214)})
	var start: Callable = game["play"].call(self)
	var h := row_height()
	var w := 810.0 if big() else 315.0
	var s := fixed(Row.BUTTON, "START", start, Rect2(140 + (w + 10 if big() else 0.0), footer_y(), w, h), S.PLAY)
	fixed(Row.BUTTON, "BACK", show_main, Rect2(140 + (0.0 if big() else w + 10), footer_y(), w, h))
	ready_page(items.find(s))


## over a running match: Continue, the game's entries, Restart, Settings, Main menu
func show_pause(focus := 0) -> void:
	var cols := 2 if big() else 1
	var w := 800.0 if big() else 640.0
	var all := 1630.0 if big() else 640.0
	open("pause", "PAUSE", game["resume"], {"dim": true, "area": Rect2(960 - all * 0.5, 240, all, 820), "cols": cols, "width": w, "title_at": Vector2(960, 150), "tip_at": Vector2(960, 205), "tip_align": 1})
	add(Row.BUTTON, "CONTINUE", game["resume"], "", S.PLAY)
	if game.has("pause"):
		game["pause"].call(self)
	add(Row.BUTTON, "RESTART", game["restart"])
	add(Row.BUTTON, "SETTINGS", func() -> void: show_settings(show_pause, 0))
	add(Row.BUTTON, "MAIN MENU", game["main_menu"], "The match stays on hold")
	ready_page(focus)


func show_board(load_all := true) -> void:
	var wide := 1640.0
	open("board", "LEADERBOARD", show_main.bind(2), {"area": Rect2(140, 236, wide, footer_y() - 250), "title_at": Vector2(136, 170), "tip_at": Vector2(140, 214)})
	if cloud.board_tabs(show_board):
		if load_all:
			cloud.board_page(show_board, fixed(Row.BUTTON, "BACK", show_main.bind(2), Rect2(140, footer_y(), 420, row_height())))
		return
	if board.list.is_empty():
		label(str(game.get("empty_board", "NO ENTRY YET.")), S.MUTED)
	var n := 0
	for e: Dictionary in board.list:
		n += 1
		var line := "%2d.  %s   %d   %s" % [n, str(e.name), int(e.score), str(_ask_entry(e))]
		var code := str(e.get("code", ""))
		var current: bool = code != "" and str(e.get("v", "")) == str(game.get("version", ""))
		add_at(Row.LABEL, line, Callable(), 0, wide - 560, false, "", S.TEXT).focus_mode = Control.FOCUS_NONE
		var a := add_at(Row.BUTTON, "WATCH", func() -> void: game["watch"].call(code), wide - 540, 260, false)
		a.dead = not current
		var b := add_at(Row.BUTTON, "COPY", func() -> void:
			DisplayServer.clipboard_set(code)
			say("COPIED"), wide - 270, 260, true)
		b.dead = not current
	var back_row := fixed(Row.BUTTON, "BACK", show_main.bind(2), Rect2(140, footer_y(), 420, row_height()))
	ready_page(items.find(back_row))


func _ask_entry(e: Dictionary) -> String:
	return game["entry_text"].call(e) if game.has("entry_text") else str(e.get("diff", "")).to_upper()


func show_settings(back_to: Callable, open_tab := -1, focus := -1) -> void:
	if open_tab >= 0:
		tab = open_tab
	var cols := 2 if big() else 1
	var h := row_height()
	var top := 150.0 + h + 56.0
	open("settings", "SETTINGS", back_to, {"area": Rect2(140, top, 1640 if big() else 900, footer_y() - top - 10), "cols": cols, "width": 805.0 if big() else 900.0, "title_at": Vector2(136, 116), "tip_at": Vector2(140, top - 18), "dim": in_match()})
	var w := 1640.0 / TABS.size()
	for t in TABS.size():
		var i := fixed(Row.BUTTON, TABS[t], func() -> void: show_settings(back_to, t, t), Rect2(140 + t * w, 142, w - 10, h))
		i.tab = true
		i.selected = t == tab
	match TABS[tab]:
		"GAME":
			if game.has("game_rows"):
				game["game_rows"].call(self)
		"CONTROLS":
			for l: Variant in _ask("controls", []):
				label(str(l))
		"REPLAY":
			_replay_tab(back_to)
		"GENERAL":
			_general_tab(back_to)
		"AUDIO":
			_audio_tab()
		"VIDEO":
			_video_tab()
	fixed(Row.BUTTON, "BACK", back_to, Rect2(140, footer_y(), 420, h))
	ready_page(focus if focus >= 0 else TABS.size())


func _paste() -> String:
	if OS.has_feature("web"):            # a phone cannot hand its clipboard to the game, its own question box can
		var s: Variant = JavaScriptBridge.eval("window.prompt('Paste the replay code','')||''")
		return str(s).strip_edges()
	return DisplayServer.clipboard_get().strip_edges()


func _replay_tab(back_to: Callable) -> void:
	label("Copy a replay code, then press PASTE.", S.MUTED)
	add(Row.BUTTON, "PASTE A CODE", func() -> void:
		_replay_code = _paste()
		var r: Dictionary = game["check_code"].call(_replay_code)
		_replay_ok = r.has("label")
		_replay_say = r.get("label", r.get("err", ""))
		show_settings(back_to, TABS.find("REPLAY"), TABS.size() + (2 if _replay_ok else 0)))
	var watch := add(Row.BUTTON, "WATCH IT", func() -> void: game["watch"].call(_replay_code))
	watch.dead = not _replay_ok
	if _replay_say != "":
		label(_replay_say, S.OK if _replay_ok else S.DANGER)


func _general_tab(back_to: Callable) -> void:
	var r := add(Row.BUTTON, "RESTART", game["restart"], "Start the match again")
	r.dead = not in_match()
	if game.has("general_rows"):
		game["general_rows"].call(self)
	add(Row.BUTTON, "DEVICE INFO", func() -> void: _show_info(back_to))
	add(Row.BUTTON, "DELETE SAVE DATA", func() -> void:
		confirm("DELETE SAVE DATA?", "Leaderboard and game settings of this game are removed.", func() -> void:
			board.wipe()
			if game.has("wipe"):
				game["wipe"].call()
			cloud.wipe()
			show_settings(back_to)
			say("DELETED"), func() -> void: show_settings(back_to)), "", S.DANGER)


func _show_info(back_to: Callable) -> void:
	open("info", "DEVICE INFO", func() -> void: show_settings(back_to), {"area": Rect2(140, 236, 1640, footer_y() - 250), "title_at": Vector2(136, 170), "dim": in_match()})
	var win := DisplayServer.window_get_size()
	for l: String in ["SYSTEM: %s" % OS.get_name(), "SCREEN: %d x %d, SCALE %.2f" % [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y, DisplayServer.screen_get_scale()],
			"WINDOW: %d x %d" % [win.x, win.y], "GRAPHICS: %s" % RenderingServer.get_video_adapter_name(), "TOUCH: %s" % ("YES" if DisplayServer.is_touchscreen_available() else "NO"),
			"VERSION: %s" % game.get("version", "")]:
		label(l)
	var b := fixed(Row.BUTTON, "BACK", func() -> void: show_settings(back_to), Rect2(140, footer_y(), 420, row_height()))
	ready_page(items.find(b))


func confirm(title: String, text: String, yes: Callable, no: Callable) -> void:
	open("confirm", title, no, {"area": Rect2(560, 420, 800, 560), "width": 800.0, "title_at": Vector2(960, 270), "tip_at": Vector2(960, 340), "tip_align": 1, "dim": in_match()})
	label(text, S.TEXT)
	add(Row.BUTTON, "YES", yes, "", S.DANGER)
	var b := add(Row.BUTTON, "BACK", no)
	ready_page(items.find(b))


func _audio_tab() -> void:
	var has := bool(_ask("audio", true))
	var music := bool(_ask("music", false))
	var mute := choice("MUTE", ["OFF", "ON"], int(prefs.audio.mute), func() -> void:
		prefs.audio.mute = items[TABS.size()].index == 1
		_changed())
	mute.dead = not has
	for a: Array in [["master", "MASTER VOLUME", has], ["music", "MUSIC", music], ["sfx", "EFFECTS", has]]:
		var n := items.size()
		var i := slider(a[1], 0.0, 1.0, 0.05, prefs.audio[a[0]], func() -> void:
			prefs.audio[a[0]] = items[n].value
			_changed())
		i.dead = not a[2]


func _video_tab() -> void:
	var themes: Array = _ask("themes", ["FUTURE SAMURAI"])
	var t := items.size()
	choice("THEME", themes, int(_ask("theme", 0)), func() -> void:
		if game.has("set_theme"):
			game["set_theme"].call(items[t].index),
		"Changes what is shown, never the rules." if themes.size() > 1 else "").dead = themes.size() < 2
	if not OS.has_feature("web"):
		_pref_choice("FULL SCREEN", "full", "")
	_pref_choice("CALM MODE", "calm", "The picture does not shake, fewer sparks, shorter stops.")
	_pref_choice("BATTERY SAVER", "battery", "At most 30 frames per second.")
	_pref_choice("SHOW FRAMES PER SECOND", "fps", "")
	var n := items.size()
	choice("TEXT SIZE", ["NORMAL", "LARGE", "LARGEST"], prefs.video.text, func() -> void:
		prefs.video.text = items[n].index
		_changed()
		show_settings(_back, -1, n), "The letters of the menus.")


func _pref_choice(text: String, key: String, hint: String) -> void:
	var n := items.size()
	choice(text, ["OFF", "ON"], int(prefs.video[key]), func() -> void:
		prefs.video[key] = items[n].index == 1
		_changed(), hint)


func _changed() -> void:
	prefs.save()
	apply_prefs()


# ---------------------------------------------------------------- what lies behind the controls

func _draw() -> void:
	if page == "":
		return
	if _dim:
		draw_rect(Rect2(0, 0, 1920, 1080), Color(S.BG2, 0.78))
	elif page != "custom":
		S.backdrop(self)
	if game.has("art"):
		game["art"].call(self, page)
	if page == "main":
		var t: Array = game.get("title", ["GAME", ""])
		S.text(self, Vector2(136, 250), t[0], 120, S.TEXT)
		S.text(self, Vector2(136, 356), t[1], 96, S.ACCENT)
		S.text(self, Vector2(136, 396), "VERSION %s" % game.get("version", ""), 26, S.MUTED)
	elif _title != "":
		S.text(self, _title_at, _title, 72, S.TEXT, 1 if _title_at.x == 960.0 else 0)
	if page == "end" and cloud.line != "":
		S.text(self, Vector2(960, 40), cloud.line, 30, S.ACCENT, 1)
	if note != "":
		S.text(self, Vector2(1780, 100), note, 32, S.OK if note_good else S.DANGER, 2)
	for i in items:
		if i.has_focus() and i.tip() != "" and page != "main":
			var fs := 32 if big() else 26
			S.text(self, _tip_at, i.tip(), fs, S.ACCENT, _tip_align)
		elif i.has_focus() and i.tip() != "" and page == "main":
			S.text(self, Vector2(820, 1056), i.tip(), 26, S.ACCENT)
	if _max_scroll() > 0.0:
		var r := Rect2(_list.position.x + _list.size.x + 8, _list.position.y, 8, _list.size.y)
		draw_rect(r, Color(S.BG2, 0.8))
		var part := _list.size.y / (_content + 6.0)
		draw_rect(Rect2(r.position + Vector2(0, r.size.y * _scroll / (_content + 6.0)), Vector2(8, r.size.y * part)), S.ACCENT)
