extends Node
# A match from the play hub, seen from one player: the network, the computer sides, who is away.
# The rules change only in _on_input and _on_tick, in the same order for everybody. What this player does is sent and
# counts when it comes back.
const Sim = preload("res://rules/sim.gd")
const Map = preload("res://rules/map.gd")
const D = preload("res://rules/data.gd")
const General = preload("res://bot/general.gd")
const Net = preload("res://net/net.gd")

signal began                                # a new war: at the start, or after the devices did not agree

const LEVEL := {"easy": 1, "normal": 2, "hard": 3}
const AWAY := 30.0                          # seconds without a connection until the computer plays on for a player
const FAR := 3.0                            # seconds behind: only catching up, nothing to be seen or heard

var net := Net.new()
var main: Node
var sim: Sim
var bots: Array = []                        # for each side the general that plays it, or null
var seats: Array = []                       # for each side: does the computer play it from the start
var played := 0                             # steps of the match that are in this war
var leaving := false
var robot: General                          # a test: gives this player's orders
var robot_time := 0.0
var _broken := false                        # the devices no longer agree: play the log again from the start
var _repairs := 0
var _off := PackedFloat32Array()            # for each side: seconds without a connection
var _said := 0.0

func begin(id: String) -> void:
	add_child(net)
	net.on_init = _on_init
	net.on_input = _on_input
	net.on_tick = _on_tick
	net.on_hash = _on_hash
	net.changed.connect(func() -> void:
		if net.desync and not _broken:
			_broken = true
			_repair.call_deferred(id))
	net.join(id)

func _repair(id: String) -> void:
	if _repairs >= 3 or leaving:
		return
	_repairs += 1
	print("MP slot %d reads the match again" % net.you)
	net.join(id)

# ---- what the network calls ------------------------------------------------------------------
# also after a lost connection: then the war is still here, and only the missing turns are played
func _on_init(st: Dictionary) -> int:
	if sim == null or _broken or sim.sides != st.players.size():
		var teams: Array = []
		var armies: Array = []
		for p: Dictionary in st.players:
			teams.append(int(p.team) if p.get("team") is int else int(p.slot))
			armies.append(_army(p, st))
		if teams.all(func(t: int) -> bool: return t == teams[0]):      # nobody to fight: everybody for himself
			teams = range(teams.size())
		sim = Sim.new(int(st.seed), armies, Map.land(Map.seats(teams)), true, teams)
		sim.want_events = true
		bots.clear()
		seats.clear()
		for p: Dictionary in st.players:
			seats.append(p.get("bot") != null)
			bots.append(General.new(sim, int(p.slot), LEVEL.get(str(p.bot), 2), int(st.seed)) if seats[-1] else null)
		played = 0
		_broken = false
		_off.resize(sim.sides)
		_off.fill(0.0)
		robot = null
		if robot_time > 0.0 and net.you >= 0:
			robot = General.new(sim, net.you, 2, int(st.seed) + 77)
			robot.send = func(o: Array) -> void: net.input(o)
		began.emit()
	return maxi(1, roundi(float(st.turnMs) / 1000.0 / Sim.DT))

# what the player chose in the hub: the key of an army, or a name for "any"
func _army(p: Dictionary, st: Dictionary) -> int:
	var want: Variant = p.pick.get("army") if p.get("pick") is Dictionary else null
	for k in D.ARMIES.size():
		if str(want) == D.ARMIES[k].key:
			return k
	return (int(st.seed) + int(p.slot)) % D.ARMIES.size() if p.get("bot") != null or str(want) == "any" else 0

func _on_input(slot: int, d: Variant) -> void:
	if net.ticks < played or slot < 0 or slot >= sim.sides:
		return
	if d is Array and d.size() == 2 and d[0] is String:
		if d[0] == "away" and d[1] is int and d[1] >= 0 and d[1] < sim.sides and d[1] != slot and bots[d[1]] == null and sim.out[d[1]] == 0:
			var g := General.new(sim, d[1], 2, sim.t)          # the computer takes over what is there
			g.plan = []
			bots[d[1]] = g
		elif d[0] == "here":
			_back(slot)
		return
	if sim.order_from(slot, d):
		_back(slot)

func _back(slot: int) -> void:
	if not seats[slot]:
		bots[slot] = null

func _on_tick() -> void:
	if net.ticks < played:
		return
	if sim.winner < 0:
		main._step()
	played += 1
	if robot:
		if played % 200 == 0:
			print("MP slot %d tick %d hash %s" % [net.you, played, check_sum()])
		if live() and bots[net.you] == null:
			robot.think()

# called by the program before every step
func think() -> void:
	for q in sim.sides:                        # nobody always thinks first
		var g: General = bots[q if sim.t & 1 else sim.sides - 1 - q]
		if g:
			g.think()

func check_sum() -> String:
	var h := 0
	for g: General in bots:
		h = (h * 31 + (g.mind() if g else 1)) & 0x7FFFFFFFFFFF
	return "%s%x" % [sim.fingerprint(), h]

func _on_hash() -> String:                    # "" is not compared: while catching up it would only be a flood
	return check_sum() if net.ticks == played and net.behind() < 10.0 else ""

# ---- what this player does and sees ----------------------------------------------------------
func far() -> bool:
	return net.behind() > FAR

func live() -> bool:
	return sim != null and net.state == "running" and not far() and not leaving

func send(o: Array) -> bool:                  # an order: it happens when it comes back
	return live() and net.you >= 0 and sim.out[net.you] == 0 and net.input(o)

func name_of(k: int) -> String:
	var l: Array = net.st.get("players", [])
	return str(l[k].get("name", "")).strip_edges().left(14) if k >= 0 and k < l.size() else ""

# "", "OUT", "AWAY" or the strength of a computer side
func state_of(k: int) -> String:
	if sim.out[k]:
		return "OUT"
	if seats[k]:
		return str(net.st.players[k].bot).to_upper()
	return "" if net.online[k] else "AWAY"

func others() -> int:                         # how many other people are connected
	var n := 0
	for k in sim.sides if sim else 0:
		n += int(net.online[k] and k != net.you and not seats[k])
	return n

func pump(dt: float) -> int:                  # every picture: the steps that are due
	var n := net.pump(dt)
	if net.state != "running" or far() or net.you < 0 or leaving or sim.winner >= 0:
		return n
	_said += dt
	for k in sim.sides:
		_off[k] = 0.0 if net.online[k] else _off[k] + dt
	if _said > 3.0:
		if bots[net.you] != null:
			_said = 0.0
			net.input(["here", net.you])
		else:
			var first := range(sim.sides).filter(func(k: int) -> bool: return net.online[k] and not seats[k])
			if first.size() and first[0] == net.you:         # one of those who are here says it for all
				for k in sim.sides:
					if _off[k] > AWAY and bots[k] == null and sim.out[k] == 0:
						_said = 0.0
						net.input(["away", k])
						break
	return n

func leave() -> void:                         # gives up; the last one closes the match, or the hub would wait for him
	if leaving:
		return
	if net.state == "running" and net.you >= 0 and sim:
		if sim.winner < 0 and sim.out[net.you] == 0:
			net.input([Sim.O_SURRENDER, [], 0, 0, -1, 0])
		if others() == 0 and sim.winner < 0:
			net.end({"left": true, "t": sim.t / Sim.HZ})
		leaving = true
		await get_tree().create_timer(0.4).timeout             # let it go out
	net.back_to_hub()
