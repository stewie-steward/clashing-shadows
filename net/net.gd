extends Node
## Joins a match of the play hub (play-server) and runs the rules in step with the other players.
## The counterpart of mp.v1.js for Godot games, with the same messages: the server only puts the inputs of all
## players in order and sends them out in turns, every player's program runs the same rules on them (lockstep).
##
##   const Net := preload("res://net/net.gd")
##   if Net.match_id() != "":
##       net = Net.new(); add_child(net)
##       net.on_init = func(st): sim = Sim.new(st.seed); return roundi(st.turnMs / 1000.0 / Sim.DT)   # ticks per turn
##       net.on_input = func(slot, data): sim.act(slot, data)
##       net.on_tick = func(): sim.step()
##       net.on_hash = func(): return str(sim.state_hash())
##       net.join(Net.match_id())
##   every frame: net.pump(delta)      to act: net.input([..])      at the end: net.end({..}), net.back_to_hub()
##
## Program without a browser (tests): --mp=<match id> --mp-url=ws://127.0.0.1:8080/ws --mp-player=<player id>:<token>

signal changed                          ## `state`, `online` or `desync` changed
signal finished(result: Variant)        ## the match is closed, `result` is what the first player reported

const HASH_EVERY := 50                  # turns between two comparisons
const FAR := 3000.0                     # ms behind: play as fast as it goes

var on_init := Callable()
var on_input := Callable()
var on_tick := Callable()
var on_hash := Callable()

var state := "connecting"               ## connecting, waiting, running, lost, ended, failed
var message := ""                       ## why it failed
var st := {}                            ## match.state: seed, options, players [{slot, name, team, pick, bot}], you, turnMs
var you := -1                           ## own slot, -1 = watching
var online: Array[bool] = []            ## per slot; computer seats are always there
var desync := false                     ## the programs no longer agree
var updating := false                   ## the server restarts and keeps the match: say that instead of "connection lost"
var rtt := 0                            ## ms to the server and back
var ticks := 0                          ## ticks played since the start of the match

var _ws: WebSocketPeer
var _url := ""
var _mid := ""
var _me := {}                           # pid, token, name
var _queue: Array = []                  # turns not played yet: [number, [[slot, data], ..]]
var _at := 0                            # the first of them in _queue
var _next := 0
var _cur: Variant = null                # the turn that is being played
var _done := 0
var _per := 1
var _acc := 0.0
var _hello := false
var _known := false                     # was connected once
var _tries := 0
var _again := 0                         # when to connect again, 0 = not planned
var _ping := 0


static func _arg(key: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--" + key + "="):
			return a.substr(key.length() + 3)
	return ""


static func _js(code: String) -> String:
	var v: Variant = JavaScriptBridge.eval(code, true)
	return "" if v == null else str(v)


## the match this program was opened for, "" = none
static func match_id() -> String:
	if OS.has_feature("web"):
		return _js("new URLSearchParams(location.search).get('mp')||''")
	return _arg("mp")


func join(id: String) -> void:
	_mid = id
	if OS.has_feature("web"):
		_url = _js("(location.protocol==='https:'?'wss://':'ws://')+location.host+'/ws'")
		var known: Variant = JSON.parse_string(_js("(function(){try{return localStorage.getItem('play.identity')||'{}'}catch(e){return '{}'}})()"))
		_me = known if known is Dictionary else {}
	else:
		_url = _arg("mp-url")
		var p := _arg("mp-player").split(":")
		_me = {"pid": p[0], "token": p[1] if p.size() > 1 else ""}
	_open()


func _open() -> void:
	_again = 0
	_hello = false
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 4 << 20       # the whole log comes in one piece after a reconnect
	_ws.max_queued_packets = 32768          # a page in the background collects turns until it is shown again
	if _ws.connect_to_url(_url) != OK:
		_lost(0)


func _exit_tree() -> void:
	if _ws != null:
		_ws.close()


func _send(m: Dictionary) -> bool:
	return _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN and _ws.send_text(JSON.stringify(m)) == OK


func _set_state(s: String, text := "") -> void:
	if state != s:
		state = s
		message = text
		changed.emit()


func _process(_dt: float) -> void:
	var now := Time.get_ticks_msec()
	if _ws == null:
		if _again > 0 and now >= _again:
			_open()
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _hello:
				_hello = true
				_ping = now + 1000
				_send({"type": "hello", "pid": _me.get("pid"), "token": _me.get("token"), "name": _me.get("name", "")})
			while _ws != null and _ws.get_available_packet_count() > 0:
				var m: Variant = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
				if m is Dictionary:
					_receive(m)
			if now >= _ping:
				_ping = now + 3000
				_send({"type": "ping", "t": now})
		WebSocketPeer.STATE_CLOSED:
			_lost(_ws.get_close_code())


func _lost(code: int) -> void:
	_ws = null
	if state == "ended" or state == "failed":
		return
	if code == 4000:
		_set_state("failed", "This match is open in another tab or window.")
	elif not _known and _tries >= 5:
		_set_state("failed", "The server cannot be reached.")
	else:
		_again = Time.get_ticks_msec() + mini(5000, 400 << mini(_tries, 4))
		_tries += 1
		if _known:
			_set_state("lost")


## whole numbers as int, the way they were sent
static func _whole(v: Variant) -> Variant:
	if v is float:
		return int(v) if v == floorf(v) and absf(v) < 9.0e15 else v
	if v is Array:
		return (v as Array).map(_whole)
	if v is Dictionary:
		var d := {}
		for k: Variant in v:
			d[k] = _whole(v[k])
		return d
	return v


func _receive(m: Dictionary) -> void:
	match str(m.get("type")):
		"welcome":
			_known = true
			updating = false
			_tries = 0
			_me["pid"] = m.pid
			_me["name"] = m.name
			if m.has("token"):
				_me["token"] = m.token
				if OS.has_feature("web"):
					JavaScriptBridge.eval("try{localStorage.setItem('play.identity',%s)}catch(e){}" % JSON.stringify(JSON.stringify(_me)), true)
			_send({"type": "match.join", "mid": _mid})
		"match.state":
			_start(_whole(m))
		"match.start":
			if state == "waiting" or state == "lost":
				_set_state("running")
		"turn":
			var n := int(m.n)
			if st.is_empty() or n < _next:
				return
			if n > _next:                       # something is missing: ask for the whole log
				_send({"type": "match.join", "mid": _mid})
				return
			_queue.append([n, _whole(m.i)])
			_next = n + 1
		"match.presence":
			var s := int(m.slot)
			if s >= 0 and s < online.size():
				online[s] = bool(m.online)
				changed.emit()
		"match.ended":
			_set_state("ended")
			finished.emit(_whole(m.get("result")))
		"desync":
			push_warning("MP DESYNC at turn %d: %s" % [int(m.n), m.get("hashes")])
			if not desync:
				desync = true
				changed.emit()
		"server.shutdown":
			updating = bool(m.get("resume", false))
		"pong":
			rtt = Time.get_ticks_msec() - int(m.t)
		"error":
			if str(m.get("ref")) == "match.join":
				_set_state("failed", "The match is over, or the server was restarted." if m.get("code") == "no_match" else str(m.get("msg", "Cannot join the match.")))


func _start(m: Dictionary) -> void:
	st = m
	you = m.you
	online.clear()
	for p: Dictionary in m.players:
		if not p.has("pick") or p.pick == null:
			p["pick"] = {}
		online.append(p.get("bot") != null or m.online.has(p.slot) or p.slot == you)
	if m.get("options") == null:
		m["options"] = {}
	_cur = null
	_done = 0
	_acc = 0.0
	ticks = 0
	desync = false
	_queue = []
	_at = 0
	var log_: Dictionary = m.get("log", {})
	for n: int in int(m.turn):
		_queue.append([n, log_.get(str(n), [])])
	_next = int(m.turn)
	_per = maxi(1, int(on_init.call(st)))
	if m.ended:
		_set_state("ended")
		finished.emit(m.get("result"))
	else:
		state = ""                              # always announced, also when it only came back
		_set_state("running" if m.started else "waiting")


func _left() -> int:
	return _queue.size() - _at


func _step() -> bool:
	if _cur == null:
		if _left() == 0:
			return false
		_cur = _queue[_at]
		_at += 1
		if _at > 512 or _at == _queue.size():    # an array gets slow when its front is taken away one by one
			_queue = _queue.slice(_at)
			_at = 0
		_done = 0
		for i: Array in _cur[1]:
			on_input.call(int(i[0]), i[1])
	on_tick.call()
	ticks += 1
	_done += 1
	if _done >= _per:
		var n: int = _cur[0]
		_cur = null
		if n % HASH_EVERY == HASH_EVERY - 1 and you >= 0 and on_hash.is_valid():
			_send({"type": "match.hash", "n": n, "h": str(on_hash.call())})
	return true


## seconds of the match that are known but not played yet; more than 3 after a reconnect
func behind() -> float:
	return _left() * float(st.get("turnMs", 100)) / 1000.0


## every frame: plays the ticks that are due, spread evenly over the turn. Returns how many
func pump(delta: float) -> int:
	if st.is_empty():
		return 0
	var turn := float(st.turnMs)
	var late := _left() * turn
	var ran := 0
	if late > FAR:
		var t0 := Time.get_ticks_msec()
		var room := clampi(roundi(delta * 500.0), 60, 200)     # where drawing is slow, half of the time goes into catching up
		while _left() * turn > 800.0 and (Time.get_ticks_msec() - t0 < room or ran < _per):
			_step()
			ran += 1
		_acc = 0.0
	else:
		var tick := turn / _per / (3.0 if late > 800.0 else 2.0 if late > 300.0 else 1.1 if late > 150.0 else 1.0)
		_acc += delta * 1000.0
		while _acc >= tick and _step():
			_acc -= tick
			ran += 1
		_acc = minf(_acc, tick)             # waiting for the server: do not save up time
	return ran


## 0..1 between the last tick and the next one, for smooth drawing
func alpha() -> float:
	return 0.0 if st.is_empty() else clampf(_acc * _per / float(st.turnMs), 0.0, 1.0)


## sends what this player does. It counts when it comes back through on_input
func input(data: Variant) -> bool:
	return state == "running" and _send({"type": "match.input", "d": data})


## tells the server that the match is over (every player may, the first one counts)
func end(result: Variant) -> void:
	_send({"type": "match.end", "result": result})


func back_to_hub() -> void:
	if _ws != null:
		_ws.close()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("location.href='../'", true)
	else:
		get_tree().quit()
