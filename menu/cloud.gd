extends Node
## The account of the play server: sign in, the shared leaderboard and savegames that follow the player.
## The same code for a web build behind the hub (the browser's cookie) and a desktop build (a token).
## Nothing shows and nothing is sent without a server that offers accounts:
##   web:     the page comes from a play hub
##   desktop: a file `play-server.cfg` next to the program holds the address (or the variable PLAY_SERVER)
##
## A game takes part with `game.cloud`:
##   id      its folder on the hub ("cool-smash")
##   slots   func() -> {slot: {read: func() -> PackedByteArray, write: func(bytes), merge?: func(mine, theirs) -> bytes,
##           time?: func() -> int}}  (empty bytes: no save; time: when it was saved, unix seconds)
##   busy    func() -> bool: a match runs or waits, a save from elsewhere must not be applied now
##   reload  func(): read the save files again
##   score   func(entry) -> {filters, detail, run?}, or {} for a game that does not count
##   filters [[id, "LABEL"], ...]

signal changed                           ## signed in or out, or the server was found
signal line_changed                      ## for a game that draws its end screen itself

const Row := preload("row.gd")
const Board := preload("board.gd")
const S := preload("style.gd")

var menu: Control
var base := ""                           ## address of the server, "" = none
var available := false                   ## the server offers accounts
var name_ := ""                          ## signed in as
var line := "":                          ## what the end screen says about the shared board
	set(v):
		line = v
		line_changed.emit()
		if menu != null:
			menu.queue_redraw()
var status := ""                         ## what the account page says about the savegames
var state_file := "user://cloud.json"
var _token := ""                         ## desktop only
var _state := {}
var _busy := false
var _again := false
var _asking := false
var _web := OS.has_feature("web")
var _pushed := {}
var _timer := Timer.new()
var _wanted := ""                        ## ?replay=<id> of the hub's leaderboard
var _last_full := 0
var _linking := 0
var _board_ask := 0
var _tab_all := false
var _all_scores := false
var _chosen := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer.wait_time = 5.0
	_timer.timeout.connect(_tick)
	add_child(_timer)


func _cfg() -> Dictionary:
	return menu.game.get("cloud", {}) if menu != null else {}


## the rules version as a number the server can order: "2" -> 2000, "0.4" -> 4
static func number(v: Variant) -> int:
	var p := str(v).split(".")
	return int(p[0]) * 1000 + (int(p[1]) if p.size() > 1 else 0)


static func version_text(n: int) -> String:
	return "%d.%d" % [floori(n / 1000.0), n % 1000]


# ---------------------------------------------------------------- finding the server

## called by the menu once it knows where the page comes from
func start() -> void:
	if _cfg().is_empty() or not menu.prefs.keep:
		return
	if _web:
		base = str(JavaScriptBridge.eval("location.origin"))
		_wanted = str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('replay')||''"))
	else:
		base = OS.get_environment("PLAY_SERVER")
		if base == "":
			base = FileAccess.get_file_as_string(OS.get_executable_path().get_base_dir().path_join("play-server.cfg"))
		base = base.strip_edges().trim_suffix("/")
		if not base.begins_with("http"):
			base = ""
			return
		var t: Variant = _read_json(_token_file())
		if t is Dictionary and t.get("server") == base:
			_token = str(t.get("token", ""))
			name_ = str(t.get("name", ""))
			Board.account = name_
			available = _token != ""      # known from before, even when the server cannot be reached
	var x: Variant = _read_json(state_file)
	_state = x if x is Dictionary else {}
	await check()


func check() -> void:
	var r := await request("GET", "/api/me")
	if r.status != 200 or not r.body.get("enabled") is bool:      # also a proxy's or a hotel's page: keep the login
		if available:
			status = "THE SERVER CANNOT BE REACHED"
			_timer.start()
		return
	available = r.body.enabled
	if not available:
		changed.emit()
		return
	var a: Variant = r.body.get("account")
	_signed(str(a.name) if a is Dictionary else "")
	changed.emit()
	_timer.start()
	if _wanted != "":
		_watch_asked()
	sync()


func _signed(who: String) -> void:
	name_ = who
	Board.account = who
	if who == "" and _token != "":       # the login was removed from another device
		_forget()


func signed() -> bool:
	return available and name_ != ""


func _token_file() -> String:
	return OS.get_data_dir().path_join("play-hub").path_join("account.json")


func _keep_token() -> void:
	DirAccess.make_dir_recursive_absolute(_token_file().get_base_dir())
	var f := FileAccess.open(_token_file(), FileAccess.WRITE)
	if f != null:
		FileAccess.set_unix_permissions(_token_file(), FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
		f.store_string(JSON.stringify({"server": base, "token": _token, "name": name_}))


func _forget() -> void:
	_token = ""
	if not _web:
		DirAccess.remove_absolute(_token_file())


# ---------------------------------------------------------------- talking to it

func request(method: String, path: String, body: Variant = null, timeout := 15.0) -> Dictionary:
	var h := HTTPRequest.new()
	h.timeout = timeout
	add_child(h)
	var head: PackedStringArray = []
	if body != null:
		head.append("Content-Type: application/json")
	if _token != "":
		head.append("Authorization: Bearer " + _token)
	var err := h.request(base + path, head, HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET, JSON.stringify(body) if body != null else "")
	if err != OK:
		h.queue_free()
		return {"status": 0, "body": {}}
	var a: Array = await h.request_completed
	h.queue_free()
	var j: Variant = JSON.parse_string((a[3] as PackedByteArray).get_string_from_utf8()) if a[0] == HTTPRequest.RESULT_SUCCESS else null
	return {"status": int(a[1]) if a[0] == HTTPRequest.RESULT_SUCCESS else 0, "body": j if j is Dictionary else {}}


func _path(kind: String, rest := "") -> String:
	return "/api/%s/%s%s" % [kind, _cfg().id, rest]


# ---------------------------------------------------------------- what this device knows per account

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _mine() -> Dictionary:
	if not _state.has(name_):
		_state[name_] = {"slots": {}, "sent": {}, "offered": false, "wipe": false}
	return _state[name_]


func _keep() -> void:
	var f := FileAccess.open(state_file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_state))


# ---------------------------------------------------------------- savegames

func _slots() -> Dictionary:
	var c := _cfg()
	return c.slots.call() if c.has("slots") else {}


static func _hash(b: PackedByteArray) -> String:
	if b.is_empty():
		return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(b)
	return "%d:%s" % [b.size(), h.finish().hex_encode()]


func _in_match() -> bool:
	var c := _cfg()
	return bool(c.busy.call()) if c.has("busy") else false


func _note(slot: String, rev: int, data: PackedByteArray, at := 0) -> void:
	_mine().slots[slot] = {"rev": rev, "hash": _hash(data), "at": at}
	_keep()


func _put(slot: String, data: PackedByteArray, rev: int) -> String:
	var who := name_
	var body := {"data": null if data.is_empty() else Marshalls.raw_to_base64(data), "base": rev, "version": number(menu.game.version)}
	var io: Dictionary = _slots().get(slot, {})
	if io.has("time") and not data.is_empty():
		body.at = int(io.time.call()) * 1000
	if not _web:
		body.device = OS.get_name() + " game"
	var r := await request("POST", _path("saves", "/" + slot), body)
	if who != name_:
		return "gone"
	if r.status == 200:
		_note(slot, int(r.body.rev), data)
		return "ok"
	if r.body.get("error") == "newer_version":
		status = "A SAVE IS FROM A NEWER VERSION: UPDATE THE GAME"
	elif r.body.get("error") == "conflict":
		return "conflict"
	else:
		status = str(r.body.get("msg", "NOT SAVED ON THE SERVER")).to_upper()
	return "failed"


## brings every save slot in step, then the leaderboard
func sync() -> void:
	if not signed():
		return
	if _busy:
		_again = true
		return
	_busy = true
	_last_full = Time.get_ticks_msec()
	await _sync_saves()
	await _send_scores()
	_busy = false
	if _again:
		_again = false
		sync()


func _sync_saves() -> void:
	if _mine().wipe:
		var w := await request("POST", _path("saves"), {"wipe": true})
		if w.status != 200:
			return
		_mine().wipe = false
		_mine().slots = {}
		_keep()
	var r := await request("GET", _path("saves"))
	if r.status != 200:
		status = "THE SERVER CANNOT BE REACHED"
		if r.status == 401 and r.body.get("error") == "signed_out":
			_signed("")
			changed.emit()
		return
	status = "SAVEGAMES ARE UP TO DATE"
	var slots := _slots()
	var reload := false
	for slot: String in slots:
		if not signed():
			return
		var io: Dictionary = slots[slot]
		var st: Dictionary = _mine().slots.get(slot, {"rev": 0, "hash": ""})
		var local: PackedByteArray = io.read.call()
		var remote: Dictionary = r.body.slots.get(slot, {})
		var rev := int(remote.get("rev", 0))
		var here: bool = _hash(local) != st.hash
		var there: bool = rev != int(st.rev)
		if not here and not there:
			continue
		if not there:
			await _put(slot, local, rev)
			continue
		var data := PackedByteArray()
		if not remote.get("deleted", true):
			if int(remote.version) > number(menu.game.version):
				status = "A SAVE IS FROM A NEWER VERSION: UPDATE THE GAME"
				continue
			var got := await request("GET", _path("saves", "/" + slot))
			if got.status != 200 or not got.body.get("data") is String:
				continue
			data = Marshalls.base64_to_raw(got.body.data)
		local = io.read.call()            # it may have changed while we waited
		if _hash(data) == _hash(local):
			_note(slot, rev, local)
		elif io.has("merge"):
			var both: PackedByteArray = io.merge.call(local, data)
			if _hash(both) != _hash(local):
				io.write.call(both)
				reload = true
			if _hash(both) != _hash(data):
				await _put(slot, both, rev)
			else:
				_note(slot, rev, both)
		elif data.is_empty() and not local.is_empty() and int(st.rev) == 0:
			await _put(slot, local, rev)
		elif local.is_empty() or _hash(local) == st.hash:
			if _in_match():
				status = "A SAVE FROM ANOTHER DEVICE WAITS: LEAVE THE MATCH"
				continue
			io.write.call(data)
			_note(slot, rev, data, int(remote.get("updated", 0)))
			reload = true
		elif data.is_empty():
			await _put(slot, local, rev)
		elif menu.page in ["main", "account"] and not _in_match():
			var pick := await _ask("TWO SAVED GAMES", "This device and %s have different saved games. Which one do you want to keep? The other one is lost." % str(remote.get("device", "another device")), "KEEP THIS DEVICE'S", "TAKE THE OTHER")
			if pick == 1:
				await _put(slot, local, rev)
			elif pick == 2:
				io.write.call(data)
				_note(slot, rev, data, int(remote.get("updated", 0)))
				reload = true
		else:
			status = "SAVED DIFFERENTLY ON ANOTHER DEVICE"
	if reload:
		if _cfg().has("reload"):
			_cfg().reload.call()
		if menu.page == "main":
			menu.show_main()


## when a save that came from another device was made there (unix seconds); 0: it was made here
func saved_at(slot: String, data: PackedByteArray) -> int:
	if not signed():
		return 0
	var st: Dictionary = _mine().slots.get(slot, {})
	return int(st.get("at", 0)) / 1000 if st.get("hash", "") == _hash(data) else 0


## while playing: send what changed here
func _tick() -> void:
	if not available:
		check()
		return
	if not signed() or _busy or _asking:
		return
	_busy = true
	var slots := _slots()
	for slot: String in slots:
		var st: Dictionary = _mine().slots.get(slot, {"rev": 0, "hash": ""})
		var local: PackedByteArray = slots[slot].read.call()
		if _hash(local) == st.hash or Time.get_ticks_msec() - int(_pushed.get(slot, -15000)) < 15000:
			continue
		_pushed[slot] = Time.get_ticks_msec()
		await _put(slot, local, int(st.rev))
	_busy = false
	if _again:
		_again = false
		sync()


## the main menu is up
func on_main() -> void:
	line = ""
	if signed() and Time.get_ticks_msec() - _last_full > 3000:
		sync()


## before the program ends: at most two seconds for what has not gone up yet
func flush() -> void:
	if not signed():
		return
	_pushed = {}
	var until := Time.get_ticks_msec() + 2000
	_tick()
	while _busy and Time.get_ticks_msec() < until:
		await get_tree().process_frame


## "delete save data": the copies on the server go too
func wipe() -> void:
	if not signed():
		return
	_mine().wipe = true
	_mine().slots = {}
	_keep()
	sync()


## 1 = the first button, 2 = the second, 0 = something else took the screen: ask again later
func _ask(title: String, text: String, a: String, b: String) -> int:
	_asking = true
	var got := [0]
	var open := func() -> void:
		menu.open("ask", title, Callable(), {"area": Rect2(560, 420, 800, 560), "width": 800.0, "title_at": Vector2(960, 270), "tip_at": Vector2(960, 340), "tip_align": 1})
		menu.label(text)
		var first: Row = menu.add(Row.BUTTON, a, func() -> void: got[0] = 1)
		menu.add(Row.BUTTON, b, func() -> void: got[0] = 2)
		menu.ready_page(menu.items.find(first))
	open.call()
	while got[0] == 0:
		await get_tree().process_frame
		if menu.page != "ask":
			break
	_asking = false
	if got[0] != 0:
		menu.show_main()
	return got[0]


# ---------------------------------------------------------------- the shared leaderboard

func _entry(e: Dictionary) -> Dictionary:
	var c := _cfg()
	if not c.has("score"):
		return {}
	var x: Dictionary = c.score.call(e)
	if x.is_empty():
		return {}
	var out := {"score": int(e.score), "version": number(e.get("v", menu.game.version)), "filters": x.get("filters", {}),
		"detail": x.get("detail", {}), "at": int(e.get("id", 0)), "replay": str(e.get("code", ""))}
	if x.has("run"):
		out.run = str(x.run)
	return out


func _unsent() -> Array:
	return menu.board.list.filter(func(e: Dictionary) -> bool: return not _mine().sent.has(str(int(e.get("id", 0)))) and not _entry(e).is_empty())


func _mark(list: Array) -> void:
	for e: Dictionary in list:
		_mine().sent[str(int(e.get("id", 0)))] = true
	_keep()


func _send_scores() -> void:
	if not signed():
		return
	var list := _unsent()
	if not _mine().offered:
		if list.is_empty():
			_mine().offered = true
			_keep()
			return
		if menu.page != "main" or _in_match():
			return
		var yes := await _ask("YOUR GAMES SO FAR", "Put your %d best games from this device on the shared leaderboard?" % list.size(), "UPLOAD", "NO")
		if yes == 0:
			return
		_mine().offered = true
		if yes == 2:
			_mark(list)
			return
		_keep()
	if list.is_empty():
		return
	list = list.slice(0, 20)
	var r := await request("POST", _path("scores"), {"entries": list.map(_entry)}, 30.0)
	if r.status == 200:
		_mark(list)


## a game has just ended and is on the local list
func scored(e: Dictionary) -> void:
	line = ""
	if not available:
		return
	var x := _entry(e)
	if x.is_empty():
		return
	var q := "?version=%d&score=%d" % [x.version, x.score]
	for k: String in x.filters:
		q += "&f.%s=%s" % [k, str(x.filters[k]).uri_encode()]
	if signed():
		line = "SENDING YOUR SCORE ..."
		var r := await request("POST", _path("scores"), {"entries": [x]}, 30.0)
		var ok: bool = r.status == 200 and r.body.results[0].get("ok", false)
		if r.status == 200:
			_mark([e])
		if not ok:
			line = "NOT SENT, IT GOES UP LATER" if r.status != 200 else str(r.body.results[0].get("error", "")).to_upper()
			return
	var p := await request("GET", _path("scores") + q)
	if p.status == 200 and p.body.has("place"):
		line = ("PLACE %d ON THE SHARED LEADERBOARD" if signed() else "THIS WOULD BE PLACE %d: SIGN IN TO CLAIM IT") % int(p.body.place)
	else:
		line = ""


func _watch_asked() -> void:
	var id := _wanted
	_wanted = ""
	JavaScriptBridge.eval("history.replaceState(null,'',location.pathname)")
	var r := await request("GET", _path("scores", "/%d/replay" % int(id)))
	if r.status != 200:
		return
	if int(r.body.version) != number(menu.game.version):
		menu.say("THIS REPLAY IS FROM ANOTHER VERSION", false)
		return
	menu.game.watch.call(str(r.body.replay))


## the two tabs on top of the leaderboard page; true: the shared list is shown instead of the local one
func board_tabs(again: Callable) -> bool:
	if not available:
		return false
	for t: Array in [[false, "THIS DEVICE", 1090.0], [true, "EVERYONE", 1440.0]]:
		var b: Row = menu.fixed(Row.BUTTON, t[1], func() -> void:
			_tab_all = t[0]
			again.call(), Rect2(t[2], 128, 340, menu.row_height()))
		b.selected = _tab_all == t[0]
	return _tab_all


func board_page(again: Callable, back: Row) -> void:
	_board_ask += 1
	var ask := _board_ask
	var wait: Row = menu.label("LOADING ...", S.MUTED)
	menu.ready_page(menu.items.find(back))
	var mine := number(menu.game.version)
	var q: PackedStringArray = []
	var version: int = _chosen.get("version", mine)
	if version >= 0:
		q.append("version=%d" % version)
	for f: Array in _cfg().get("filters", []):
		if _chosen.has(f[0]):
			q.append("f.%s=%s" % [f[0], str(_chosen[f[0]]).uri_encode()])
	if _all_scores:
		q.append("all=1")
	var r := await request("GET", _path("scores") + "?" + "&".join(q))
	if ask != _board_ask or menu.page != "board" or not _tab_all:
		return
	if r.status != 200:
		wait.text = "THE SHARED LEADERBOARD CANNOT BE REACHED"
		wait.queue_redraw()
		return
	again.call(false)                     # the page without "loading"
	var versions: Array = [mine]
	for v: Variant in r.body.versions:
		if int(v) != mine:
			versions.append(int(v))
	versions.append(-1)
	_pick("VERSION", "version", versions, versions.map(func(v: int) -> String: return "ALL" if v < 0 else version_text(v) + (" (THIS ONE)" if v == mine else "")), version, again)
	for f: Array in _cfg().get("filters", []):
		var values: Array = [""]
		values.append_array(r.body.filters.get(f[0], []))
		_pick(f[1], f[0], values, values.map(func(v: String) -> String: return "ALL" if v == "" else v.to_upper()), _chosen.get(f[0], ""), again)
	var n: int = menu.items.size()
	menu.choice("LIST", ["BEST PER PLAYER", "ALL SCORES"], int(_all_scores), func() -> void:
		_all_scores = menu.items[n].index == 1
		again.call())
	if r.body.entries.is_empty():
		menu.label("NO SCORE YET WITH THESE CHOICES.", S.MUTED)
	var place := 0
	for e: Dictionary in r.body.entries:
		place += 1
		var words: PackedStringArray = [str(e.name), str(int(e.score))]
		for k: String in e.filters:
			words.append(str(e.filters[k]).to_upper())
		if not e.checked:
			words.append("(NOT CHECKED)")
		var wide := 1640.0
		menu.add_at(Row.LABEL, "%2d.  %s" % [place, "   ".join(words)], Callable(), 0, wide - 290, false, "", S.ACCENT if e.mine else S.TEXT).focus_mode = Control.FOCUS_NONE
		var w: Row = menu.add_at(Row.BUTTON, "WATCH", func() -> void: _watch(int(e.id)), wide - 270, 260, true)
		w.dead = not e.replay or int(e.version) != mine
	if not signed():
		menu.add(Row.BUTTON, "SIGN IN TO PUT YOUR SCORES HERE", show_account.bind(again))
	var b: Row = menu.fixed(Row.BUTTON, "BACK", menu.show_main.bind(2), Rect2(140, menu.footer_y(), 420, menu.row_height()))
	menu.ready_page(menu.items.find(b))


func _pick(text: String, key: String, values: Array, names: Array, current: Variant, again: Callable) -> void:
	var n: int = menu.items.size()
	menu.choice(text, names, maxi(0, values.find(current)), func() -> void:
		var v: Variant = values[menu.items[n].index]
		if v is String and v == "":
			_chosen.erase(key)
		else:
			_chosen[key] = v
		again.call())


func _watch(id: int) -> void:
	var r := await request("GET", _path("scores", "/%d/replay" % id))
	if r.status == 200:
		menu.game.watch.call(str(r.body.replay))
	else:
		menu.say("NOT AVAILABLE", false)


# ---------------------------------------------------------------- the account page

func label_text() -> String:
	return name_.to_upper() if signed() else "SIGN IN"


func show_account(back := Callable()) -> void:
	if not back.is_valid():
		back = menu.show_main
	_linking += 1
	menu.open("account", "ACCOUNT", back, {"area": Rect2(140, 262, 900, 640), "width": 900.0})
	var first: Row
	if signed():
		menu.label("SIGNED IN AS %s" % name_.to_upper())
		if status != "":
			menu.label(status, S.MUTED)
		first = menu.add(Row.BUTTON, "SYNC NOW", func() -> void:
			await sync()
			if menu.page == "account":
				show_account(back))
		menu.add(Row.BUTTON, "MY DEVICES", _web_page.bind("/account"), "Passkeys and signed-in devices, in the browser")
		menu.add(Row.BUTTON, "SIGN OUT", func() -> void:
			await request("POST", "/api/account/logout", {})
			_signed("")
			changed.emit()
			show_account(back), "", S.DANGER)
	else:
		menu.label("With an account your scores go on the shared leaderboard and your saved games follow you. Playing needs none.", S.MUTED)
		first = menu.add(Row.BUTTON, "SIGN IN", (_web_page.bind("/account?back=") if _web else _link.bind(back)))
	menu.fixed(Row.BUTTON, "BACK", back, Rect2(140, menu.footer_y(), 420, menu.row_height()))
	menu.ready_page(menu.items.find(first))


func _web_page(path: String) -> void:
	if _web:
		if path.ends_with("back="):
			JavaScriptBridge.eval("location.href='/account?back='+encodeURIComponent(location.pathname)")
		else:
			JavaScriptBridge.eval("location.href=%s" % JSON.stringify(path))
	else:
		OS.shell_open(base + path)


## sign in by code: a phone confirms
func _link(back: Callable) -> void:
	_linking += 1
	var run := _linking
	var r := await request("POST", "/api/account/link/start", {"device": "%s on %s" % [str(" ".join(menu.game.title)).capitalize(), OS.get_name()]})
	if run != _linking or menu.page != "account":
		return
	if r.status != 200:
		menu.say("THE SERVER CANNOT BE REACHED", false)
		return
	menu.open("link", "SIGN IN", show_account.bind(back), {"area": Rect2(140, 262, 900, 640), "width": 900.0})
	menu.label("Scan the code with your phone, or open this address on it:")
	menu.label(base.trim_prefix("https://").trim_prefix("http://") + "/link", S.ACCENT)
	menu.label("and enter")
	menu.label("  ".join(str(r.body.code).split()), S.ACCENT)
	menu.label("Waiting ...", S.MUTED)
	var qr := Qr.new()
	qr.rows = r.body.qr
	menu.extra(qr, Rect2(1180, 260, 560, 560))
	var b: Row = menu.fixed(Row.BUTTON, "BACK", show_account.bind(back), Rect2(140, menu.footer_y(), 420, menu.row_height()))
	menu.ready_page(menu.items.find(b))
	var until := Time.get_ticks_msec() + 1000 * int(r.body.ttl)
	while run == _linking and menu.page == "link" and Time.get_ticks_msec() < until:
		var w := await request("POST", "/api/account/link/wait", {"secret": r.body.secret}, 40.0)
		if run != _linking or menu.page != "link":
			return
		if w.status == 200 and w.body.get("status") == "ok":
			_token = str(w.body.token)
			_signed(str(w.body.name))
			_keep_token()
			changed.emit()
			show_account(back)
			sync()
			return
		if w.status == 404:
			break
		if w.status != 200:
			await get_tree().create_timer(3.0).timeout
	if run == _linking and menu.page == "link":
		show_account(back)
		menu.say("THE CODE HAS EXPIRED", false)


class Qr extends Control:
	var rows: Array = []

	func _draw() -> void:
		var n := rows.size()
		if n == 0:
			return
		var k := floorf(size.x / (n + 8))
		draw_rect(Rect2(0, 0, k * (n + 8), k * (n + 8)), Color.WHITE)
		for y in n:
			for x in n:
				if str(rows[y])[x] == "1":
					draw_rect(Rect2((x + 4) * k, (y + 4) * k, k, k), Color.BLACK)
