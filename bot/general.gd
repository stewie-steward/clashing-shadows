extends RefCounted
# The computer general. It gives the same orders as a player, knows only what its own squads have seen,
# and gets no extra money on any level. Easier levels think later, give fewer orders and do less at once.
# It stands outside the rules, like a player: a recording holds its orders, not its thoughts.
const Sim = preload("res://rules/sim.gd")
const D = preload("res://rules/data.gd")

const LEVELS := [
	{"name": "Training", "every": 24, "orders": 75, "openings": ["balanced"], "attack": false, "counter": 0.0, "limit": 40, "villages": 0, "fixed": true},
	{"name": "Easy", "every": 50, "orders": 34, "openings": ["balanced"], "attack": true, "earliest": 10800, "counter": 0.0, "limit": 45, "villages": 1, "slack": 1.35, "porters": 0.28},
	{"name": "Normal", "every": 22, "orders": 80, "openings": ["fast", "balanced", "economy"], "attack": true, "counter": 0.5, "limit": 100, "villages": 2, "slack": 1.12, "porters": 0.9},
	{"name": "Hard", "every": 8, "orders": 220, "openings": ["fast"], "attack": true, "counter": 1.0, "limit": 100, "villages": 4, "slack": 1.0, "porters": 1.4,
		"late": 26, "barracks": 2, "spare": 2500.0, "wave": 3600.0},   # porters after the opening, houses of each kind, koku before more of them, smallest later attack
]
# The Samurai need their own numbers for the balanced opening, or the Dynasty wins most of these matches.
const SAMURAI_BALANCED := {"attack": 4900, "mix": {"spear": 3, "archer": 3, "gunner": 2, "rider": 2, "elite": 1, "wagon": 1, "cannon": 1, "flyer": 1}}
# A shopping list in order, then a mix of units to go on with.
const OPENINGS := {
	"fast": {"plan": ["dojo", "granary", "builder", "spear", "porter", "spear", "archer", "porter", "spear", "porter", "archer", "porter", "spear", "dojo", "spear", "archer", "spear", "archer", "spear", "archer", "spear", "kiln", "spear", "archer", "yard"],
		"attack": 2600, "porters": 9, "mix": {"spear": 3, "archer": 3, "gunner": 2, "rider": 2, "elite": 1, "wagon": 1}, "council": 660, "field": 110},
	"balanced": {"plan": ["granary", "dojo", "builder", "spear", "porter", "porter", "spear", "porter", "porter", "archer", "spear", "kiln", "archer", "granary", "porter", "yard", "spear", "porter", "gunner", "archer", "rider", "porter", "gunner", "spear", "dojo", "archer", "gunner", "rider", "porter", "spear", "gun", "porter", "rider"],
		"attack": 5200, "porters": 18, "mix": {"spear": 2, "archer": 2, "gunner": 3, "rider": 2, "elite": 2, "wagon": 2, "cannon": 1, "flyer": 1}, "council": 540, "field": 150},
	"economy": {"plan": ["granary", "dojo", "builder", "spear", "porter", "porter", "spear", "porter", "porter", "granary", "spear", "archer", "porter", "kiln", "porter", "gun", "archer", "porter", "spear", "porter", "yard", "porter", "archer", "porter", "gunner", "dojo", "porter", "gunner", "rider", "yard"],
		"attack": 6000, "porters": 18, "mix": {"spear": 1, "archer": 2, "gunner": 3, "rider": 2, "elite": 3, "wagon": 3, "cannon": 2, "flyer": 2}, "council": 450, "field": 170},
}

var S := 160                             # tiles along one edge of the map
var sim: Sim
var me := 0
var foe := 1
var lv: Dictionary
var name_ := ""
var op: Dictionary
var plan: Array = []
var rng := 1
var budget := 10.0                       # orders it may still give now
var unit_of: Dictionary = {}             # role -> type number in this army
var role_of: Dictionary = {}
var home := Vector2.ZERO                 # only for its own planning, positions in orders are whole numbers
var enemy_home := Vector2.ZERO
var spot := Vector2.ZERO                 # where squads gather
var places: Dictionary = {}              # sorted building places for each kind
var tried: Dictionary = {}               # in a match with others: where the search for a place goes on next time
var mem: Dictionary = {}                 # enemy squads seen: key -> [value, x, y, step, type]
var duty: Dictionary = {}                # squad key -> "village 3", "scout", "out"
var state := "home"                      # home, gather, go, back
var since := 0
var target := Vector2.ZERO
var stage := Vector2.ZERO
var out_value := 0.0
var first_attack := true
var attacks := 0
var mood := 1.0
var weak := 0
var scouted := -9999
var threat := 0.0
var threat_at := Vector2.ZERO
var first_out := -1                      # step of the first attack, for the tests
var exploring: Dictionary = {}
var send := Callable()                   # who gives orders like a player over the network: send.call(order) instead of sim.order()

func _init(s: Sim, side: int, level: int, seed_: int, opening := "") -> void:
	sim = s
	S = s.S
	me = side
	foe = 1 - side
	lv = LEVELS[level]
	if s.multi:                                      # less room for everybody
		lv = lv.duplicate()
		lv.limit = lv.limit * s.places / 100
	rng = (seed_ * 7919 + side * 104729 + 1) & 0xFFFFFFFF
	name_ = opening if opening != "" else lv.openings[_rand(lv.openings.size())]
	op = OPENINGS[name_].duplicate()
	if name_ == "balanced" and s.army[side] == 0:
		op.merge(SAMURAI_BALANCED, true)
	plan = []
	var most := int(op.porters * lv.get("porters", 1.0))
	for k in op.plan:                                # a weaker general also has fewer porters from the start
		if k == "porter":
			most -= 1
			if most < 0:
				continue
		plan.append(k)
	mood = 0.9 + _rand(21) * 0.01
	for k in D.ARMIES[s.army[side]].units:
		unit_of[D.UNITS[k].role] = Sim.tid[k]
	unit_of["porter"] = Sim.tid["porter"]
	unit_of["builder"] = Sim.tid["builder"]
	for r in unit_of:
		role_of[unit_of[r]] = r
	var p: Array = s.map.starts[side]
	home = Vector2(p[0], p[1])
	if s.multi:
		_aim()
	var q: Array = s.map.starts[foe]
	enemy_home = Vector2(q[0], q[1])
	spot = home + (enemy_home - home).normalized() * 13.0
	since = _rand(200)

# In a match with others: the nearest hostile side that still stands. Between two equally near ones the dice decide.
func _aim() -> void:
	var bd := 1e9
	for k in sim.sides:
		if sim.foes(k, me) and sim.out[k] == 0:
			var p: Array = sim.map.starts[k]
			var d := home.distance_to(Vector2(p[0], p[1])) + _rand(12)
			if d < bd:
				bd = d
				foe = k

# For the comparison between the players: a number that changes with everything it thinks.
func mind() -> int:
	var h := rng
	for v: int in [foe, plan.size(), mem.size(), duty.size(), exploring.size(), since, attacks, weak, scouted, state.hash(), int(budget * 1000.0), int(threat), int(target.x * 100.0), int(target.y * 100.0), int(stage.x * 100.0), int(stage.y * 100.0), int(out_value)]:
		h = (h * 31 + v) & 0x7FFFFFFFFFFF
	return h

func _rand(n: int) -> int:
	rng = (rng + 0x6D2B79F5) & 0xFFFFFFFF
	var a := rng
	a = ((a ^ (a >> 15)) * (a | 1)) & 0xFFFFFFFF
	a = (a ^ ((a + (((a ^ (a >> 7)) * (a | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF)) & 0xFFFFFFFF
	return (a ^ (a >> 14)) % n

func _key(i: int) -> int:
	return i * 100000 + sim.gen[i]

func _pos(i: int) -> Vector2:
	return Vector2(sim.px[i], sim.py[i])

func _order(kind: int, list: Array, p := Vector2.ZERO, k := -1, queued := 0) -> bool:
	if budget < 1.0:
		return false
	budget -= 1.0
	var o := [kind, list, int(p.x * 100.0), int(p.y * 100.0), k, queued]
	if send.is_valid():
		send.call(o)
	else:
		sim.order(me, o)
	return true

func think() -> void:                      # called before every step
	var t := sim.t
	budget = minf(12.0, budget + lv.orders / 1200.0)
	if sim.winner >= 0:
		return
	if sim.multi and (sim.out[me] or sim.out[foe]):
		if sim.out[me]:
			return
		_aim()                                           # the enemy has fallen: home first, then the next one
		enemy_home = Vector2(sim.map.starts[foe][0], sim.map.starts[foe][1])
		spot = home + (enemy_home - home).normalized() * 13.0
		if state != "home":
			state = "back"
			since = t
	var every: int = lv.every
	var turn := t + me * 3
	if turn % 20 == 0:
		_watch()
	if turn % every == 0:
		_economy()
	elif turn % every == every / 2:
		_army()
	if lv.attack and turn % 40 == 11:
		_power()
	if lv.attack and turn % 20 == 7:
		_give_up()

# ---- knowledge -------------------------------------------------------------------------------
func _watch() -> void:
	var t := sim.t
	threat = 0.0
	var near := 1e9
	for i in sim.n_units:
		if sim.alive[i] != 1 or not sim.foes(sim.side[i], me) or not sim.can_see(me, i):
			continue
		var ty := sim.type[i]
		if Sim.t_pop[ty] == 0:
			continue
		var v := Sim.t_cost[ty] * sim.hp[i] / Sim.t_hp[ty]
		mem[_key(i)] = [v, sim.px[i], sim.py[i], t, ty, sim.side[i]]
		var b := _near_base(sim.px[i], sim.py[i], 15.0)
		if b >= 0:
			threat += v
			var d := _pos(i).distance_to(home)
			if d < near:
				near = d
				threat_at = _pos(i)
	for k in mem.keys():
		var m: Array = mem[k]
		if t - m[3] > 1800 or (t - m[3] > 20 and sim.seen[me][int(m[2]) * S + int(m[1])] >= t / 10):
			mem.erase(k)

func _near_base(x: float, y: float, r: float) -> int:
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] == 1 and sim.side[b] == me and absf(sim.px[b] - x) < r and absf(sim.py[b] - y) < r:
			return b
	return -1

func enemy_value() -> float:
	var v := 0.0
	for m in mem.values():
		if m[5] == foe:
			v += m[0]
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.known[me][b] and sim.side[b] == foe and sim.alive[b] == 1 and Sim.t_kind[sim.type[b]] >= 0:
			v += 600.0 if sim.type[b] != Sim.tid["keep"] else 500.0
	return v

# ---- economy ---------------------------------------------------------------------------------
var _porters := 0
var _owed := 0.0                          # still to be paid for what is going up
var _coming := {}
var _free: Array = []

func _count() -> void:
	_porters = 0
	_owed = 0.0
	_coming = {}
	_free = []
	for i in sim.n_units:
		if sim.alive[i] != 1 or sim.side[i] != me:
			continue
		var r := Sim.t_role[sim.type[i]]
		if r == 1:
			_porters += 1
		elif r == 2 and (sim.job[i] == Sim.IDLE or (sim.job[i] == Sim.MOVE and not exploring.has(_key(i)))):
			_free.append(i)
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] != 1 or sim.side[b] != me:
			continue
		if sim.done[b] < 1.0:
			var k := Sim.keys[sim.type[b]]
			_coming[k] = _coming.get(k, 0) + 1
			_owed += (Sim.t_cost[sim.type[b]] - sim.loads[b]) * (0.9 if k == "granary" else 0.45)
			if sim.hands[b] == 0:
				var busy := false
				for i in sim.n_units:
					if sim.alive[i] == 1 and sim.side[i] == me and sim.job[i] == Sim.WORK and sim.otgt[i] == b:
						busy = true
				if not busy and _free.size() and sim.t - sim.lasthurt[b] > 100:      # somebody has to finish it
					_order(Sim.O_HELP, [_free.pop_back()], Vector2.ZERO, b)
		for u in sim.queue[b]:
			_coming[u] = _coming.get(u, 0) + 1

func _have(k: String) -> int:
	return sim.have[me].get(k, 0) + _coming.get(k, 0)

func _economy() -> void:
	_count()
	if threat > 0.0 and lv.attack:                       # a bigger army at the gate: squads before everything else
		var mine := sim.army_value(me)
		if mine < threat * 1.2:
			for i in 3:
				if _buy(_pick()) != "ok":
					break
			if sim.koku[me] < 900.0:
				return
	if _repair():
		return
	if plan.is_empty():                                  # what was lost comes first
		if _have("granary") == 0 and _buy("granary") != "busy":
			return
		if _have("dojo") == 0 and _buy("dojo") != "busy":
			return
	if plan.size():
		var look := 0
		var i := 0
		while i < plan.size() and look < 5:
			if i > 0 and D.BUILDINGS.has(plan[i]) and not plan[0] in ["porter", "builder"] and not D.BUILDINGS.has(plan[0]):
				i += 1
				look += 1
				continue
			var r := _buy(plan[i])
			if r == "ok":
				plan.remove_at(i)
				if budget < 2.0:
					return
			elif r == "money":
				return
			else:
				i += 1
				look += 1
		return
	_go_on()

func _go_on() -> void:                       # after the opening
	var sec := sim.t / 20
	var full: int = int(lv.get("late", 18)) if sec > 420 else op.porters
	full = int(full * lv.get("porters", 1.0))
	if sim.multi:
		full = mini(full, sim.most * 2 / 5)
	var places_left := 0
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] == 1 and sim.side[b] == me and sim.done[b] >= 1.0 and Sim.keys[sim.type[b]] == "granary" and _store_left(b) > 0.0:
			places_left += D.PER_STORE
	if sim.fire[me] < 0 and not _coming.has("kiln"):
		_buy("kiln")
		return
	if _porters + _coming.get(unit_of["porter"], 0) < mini(full, places_left) and _coming.get(unit_of["porter"], 0) < 2:
		if _buy("porter") == "money":
			return
	if _have("granary") < 4 and places_left <= D.PER_STORE and not _coming.has("granary") or (full > places_left and _have("granary") < 3 and not _coming.has("granary")):
		if _buy("granary") == "money":
			return
	if sim.army_value(me) < sim.t * 0.09 and sim.koku[me] < 1500.0 and threat > 0.0:
		pass
	elif lv.limit > 40:
		if sec > op.council and _have("council") == 0:
			if _buy("council") != "busy":
				return
		if sec > op.council + 60 and _have("sky") == 0 and op.mix.has("flyer"):
			if _buy("sky") != "busy":
				return
	if _have("builder") + 0 == 0 and _builders() < 2:
		_buy("builder")
	if sim.koku[me] > lv.get("spare", 1500.0):
		var k := "yard" if _have("yard") < _have("dojo") else "dojo"
		if _have(k) < int(lv.get("barracks", 4)) and not _coming.has(k):
			_buy(k)
		elif _have("gun") < 3 and not _coming.has("gun"):
			_buy("gun")
	for i in 3:
		if _buy(_pick()) != "ok":
			break

func _builders() -> int:
	var n: int = _coming.get(unit_of["builder"], 0)
	for i in sim.n_units:
		if sim.alive[i] == 1 and sim.side[i] == me and Sim.t_role[sim.type[i]] == 2:
			n += 1
	return n

func _store_left(b: int) -> float:
	var v := 0.0
	for k in sim.stock.size():
		var s: Array = sim.map.stores[k]
		if (s[0] - sim.px[b]) * (s[0] - sim.px[b]) + (s[1] - sim.py[b]) * (s[1] - sim.py[b]) < D.GRANARY_REACH * D.GRANARY_REACH:
			v += sim.stock[k]
	return v

func _repair() -> bool:
	if _free.is_empty() or threat > 0.0:
		return false
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] == 1 and sim.side[b] == me and sim.done[b] >= 1.0 and sim.hp[b] < Sim.t_hp[sim.type[b]] * 0.7 and sim.t - sim.lasthurt[b] > 200:
			for i in sim.n_units:
				if sim.alive[i] == 1 and sim.side[i] == me and sim.job[i] == Sim.WORK and sim.otgt[i] == b:
					return false
			_order(Sim.O_HELP, [_free.pop_back()], Vector2.ZERO, b)
			return true
	return false

func _pick() -> String:                        # the squad the mix is shortest of
	var n := {}
	var foes := {}
	var all := 1.0
	for i in sim.n_units:
		if sim.alive[i] == 1 and sim.side[i] == me and Sim.t_pop[sim.type[i]] > 0:
			n[sim.type[i]] = n.get(sim.type[i], 0) + 1
	for m in mem.values():
		foes[m[4]] = foes.get(m[4], 0.0) + m[0]
		all += m[0]
	var best := ""
	var bv := 1e9
	for r in op.mix:
		var ty: int = unit_of[r]
		var d := Sim.ty_def[ty]
		if not sim.have[me].has(d["from"]) or (d.has("needs") and not sim.have[me].has(d.needs)):
			continue
		var w: float = op.mix[r]
		if lv.counter > 0.0 and all > 400.0:          # more of what beats the army it has seen
			var s := 0.0
			for f in foes:
				var e := Sim.ty_def[f]
				s += foes[f] / all * (D.DMG[d.type][Sim.t_arm[f]] - D.DMG[e.type][Sim.t_arm[ty]])
			w *= clampf(1.0 + 0.7 * lv.counter * s, 0.3, 2.5)
		var v: float = (n.get(ty, 0) + _coming.get(ty, 0) + 0.5) * d.cost / w
		if v < bv:
			bv = v
			best = r
	return best

func _buy(k: String) -> String:
	if k == "":
		return "busy"
	if D.BUILDINGS.has(k):
		return _raise(k)
	var ty: int = unit_of.get(k, -1)
	if ty < 0:
		return "ok"
	var d := Sim.ty_def[ty]
	if Sim.t_pop[ty] > 0 and sim.pop[me] + Sim.t_pop[ty] > lv.limit:
		return "busy"
	if d.has("needs") and not sim.have[me].has(d.needs):
		return "busy"
	var best := -1
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] == 1 and sim.side[b] == me and sim.done[b] >= 1.0 and Sim.keys[sim.type[b]] == d["from"] and sim.queue[b].size() < 2:
			if sim.queue[b].size() == 1 and sim.made[b] < 0.6:
				continue
			if best < 0 or sim.queue[b].size() < sim.queue[best].size():
				best = b
	if best < 0:
		return "busy"
	if sim.koku[me] - _spent() - _owed < d.cost:
		return "money"
	_order(Sim.O_TRAIN, [best], Vector2.ZERO, ty)
	_coming[ty] = _coming.get(ty, 0) + 1
	return "ok"

func _spent() -> float:                          # orders already given for the next step
	var v := 0.0
	for o in sim.pending:
		if o[0] == me:
			if o[1][0] == Sim.O_TRAIN:
				v += Sim.t_cost[o[1][4]]
			elif o[1][0] == Sim.O_BUILD:
				v += Sim.t_cost[o[1][4]] * D.DOWN
	return v

func _raise(k: String) -> String:
	var d: Dictionary = D.BUILDINGS[k]
	if d.has("needs") and not sim.have[me].has(d.needs):
		return "busy"
	if d.fire < 0 and sim.fire[me] + d.fire + _coming.get("kiln", 0) * 10 < 0:
		if _coming.has("kiln"):
			return "busy"
		return "busy" if _raise("kiln") == "ok" else "money"
	if _free.is_empty():
		return "busy"
	if sim.koku[me] - _spent() - _owed < d.cost * (0.8 if k == "granary" else 0.6):
		return "money"
	var p := _place(k)
	if p.x < 0.0:
		return "busy"
	var i: int = _free[0]
	for j in _free:
		if _pos(j).distance_squared_to(p) < _pos(i).distance_squared_to(p):
			i = j
	_free.erase(i)
	if not _order(Sim.O_BUILD, [i], p, Sim.tid[k]):
		return "money"
	_coming[k] = _coming.get(k, 0) + 1
	return "ok"

func _place(k: String) -> Vector2:
	var ty: int = Sim.tid[k]
	var z: int = D.BUILDINGS[k].size
	if k == "granary":
		return _granary_place(ty)
	if not places.has(k):                          # all places around the keep, the best first; tested only when needed
		var l: Array = []
		var to := (enemy_home - home).normalized()
		for y in range(-22, 23, 2):
			for x in range(-22, 23, 2):
				var v := Vector2(x, y)
				var far := v.length()
				if far < 7.0 or far > 23.0:
					continue
				var front := v.normalized().dot(to)
				var s := absf(far - 11.0)
				if k == "gun" or k == "bow":
					s = absf(far - 14.0) * 1.5 - front * 9.0
				elif k == "dojo" or k == "yard":
					s -= front * 3.0
				else:
					s += front * 4.0
				l.append([s + _rand(100) * 0.02, int(home.x) + x, int(home.y) + y])
		l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		places[k] = l
	if sim.multi:                                  # a few places each time
		var from: int = tried.get(k, 0)
		tried[k] = (from + 30) % 150
		for n in range(from, mini(from + 30, places[k].size())):
			var q: Array = places[k][n]
			if sim.can_place(me, ty, q[1] - z / 2, q[2] - z / 2) == "" and _roomy(q[1] - z / 2, q[2] - z / 2, z):
				tried[k] = 0
				return Vector2(q[1] - z / 2 + 0.5, q[2] - z / 2 + 0.5)
		return Vector2(-1, -1)
	var tries := 0
	for q in places[k]:
		tries += 1
		if tries > 160:
			break
		var cx: int = q[1] - z / 2
		var cy: int = q[2] - z / 2
		if sim.can_place(me, ty, cx, cy) != "" or not _roomy(cx, cy, z):
			continue
		return Vector2(cx + 0.5, cy + 0.5)
	return Vector2(-1, -1)

func _roomy(cx: int, cy: int, z: int) -> bool:       # two tiles free all around, and not in the way of the porters
	for y in range(cy - 2, cy + z + 2):
		for x in range(cx - 2, cx + z + 2):
			if x < 1 or y < 1 or x >= S - 1 or y >= S - 1 or sim.path.blk[y * S + x]:
				return false
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.alive[b] == 1 and sim.side[b] == me and not sim.started[b] and absf(sim.px[b] - cx - z * 0.5) < z + 1.0 and absf(sim.py[b] - cy - z * 0.5) < z + 1.0:
			return false
	for s in sim.map.stores:
		if absf(s[0] - cx - z * 0.5) < z * 0.5 + 6.0 and absf(s[1] - cy - z * 0.5) < z * 0.5 + 6.0:
			return false
	return true

func _granary_place(ty: int) -> Vector2:
	var best := -1
	var bd := 1e9
	for k in sim.stock.size():
		var s: Array = sim.map.stores[k]
		var p := Vector2(s[0], s[1])
		if sim.stock[k] < 1500.0 or p.distance_to(home) > p.distance_to(enemy_home) * 1.1:
			continue
		if sim.multi and k / 3 != me and not sim.foes(k / 3, me) and sim.out[k / 3] == 0:      # that is where a friend lives
			continue
		var taken := false
		for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
			if sim.alive[b] == 1 and Sim.keys[sim.type[b]] == "granary" and (sim.side[b] == me or sim.known[me][b]) and p.distance_to(_pos(b)) < 11.0:
				taken = true
		if not taken and p.distance_to(home) < bd:
			bd = p.distance_to(home)
			best = k
	if best < 0:
		return Vector2(-1, -1)
	var s := Vector2(sim.map.stores[best][0] + 0.5, sim.map.stores[best][1] + 0.5)      # the middle of the storehouse
	var at := Vector2(-1, -1)
	bd = 1e9
	var unknown := false
	for y in range(-9, 7):
		for x in range(-9, 7):
			var c := s + Vector2(x + 2.0, y + 2.0)
			var d := c.distance_to(s)
			if maxf(absf(c.x - s.x), absf(c.y - s.y)) < 5.0 or d > 9.0:       # a lane of two tiles for the porters
				continue
			var v := d * 2.0 + c.distance_to(home) * 0.5
			if v >= bd:
				continue
			var why := sim.can_place(me, ty, int(s.x) + x, int(s.y) + y)
			if why == "unknown ground":
				unknown = true
			elif why == "":
				bd = v
				at = Vector2(int(s.x) + x + 0.5, int(s.y) + y + 0.5)
	if at.x < 0.0 and unknown and _free.size():         # nobody has been there yet: a builder goes and looks
		var i: int = _free[0]
		if not exploring.has(_key(i)) and _order(Sim.O_MOVE, [i], s + (home - s).normalized() * 5.0):
			exploring[_key(i)] = 1
			_free.erase(i)
	return at

# ---- the army --------------------------------------------------------------------------------
func _value(l: Array) -> float:
	var v := 0.0
	for i in l:
		v += Sim.t_cost[sim.type[i]] * sim.hp[i] / Sim.t_hp[sim.type[i]]
	return v

func _middle(l: Array) -> Vector2:
	var p := Vector2.ZERO
	for i in l:
		p += _pos(i)
	return p / maxi(1, l.size())

func _seen_near(p: Vector2, r: float, age := 100) -> float:
	var v := 0.0
	for m in mem.values():
		if sim.t - m[3] <= age and Vector2(m[1], m[2]).distance_to(p) < r:
			v += m[0]
	return v

func _army() -> void:
	var t := sim.t
	var at_home: Array = []
	var out: Array = []
	var guards := {}
	var alive := {}
	var scouts: Array = []
	for i in sim.n_units:
		if sim.alive[i] != 1 or sim.side[i] != me or Sim.t_pop[sim.type[i]] == 0:
			continue
		var k := _key(i)
		alive[k] = 1
		var w: String = duty.get(k, "")
		if w == "out":
			out.append(i)
		elif w == "scout":
			scouts.append(i)
		elif w.begins_with("village"):
			guards[int(w.substr(8))] = guards.get(int(w.substr(8)), []) + [i]
		else:
			at_home.append(i)
	for k in duty.keys():
		if not alive.has(k):
			duty.erase(k)
	_defend(at_home, out)
	if not lv.attack:
		return
	_villages(at_home, guards, out)
	_scout(at_home, scouts)
	_attack(at_home, out)
	if lv.every <= 22:
		_save_hurt(out)

func _defend(at_home: Array, out: Array) -> void:
	if at_home.is_empty():
		return
	var idle: Array = []
	if threat > 0.0:
		var brave := _value(at_home) > threat * 0.45 or threat_at.distance_to(home) < 16.0
		var goal := threat_at if brave else home + (enemy_home - home).normalized() * 5.0
		for i in at_home:
			if sim.job[i] == Sim.IDLE and sim.tgt[i] < 0 and _pos(i).distance_to(goal) > 5.0:
				idle.append(i)
			elif (sim.job[i] == Sim.MOVE or sim.job[i] == Sim.AMOVE) and sim.tgt[i] < 0 and Vector2(sim.ox[i], sim.oy[i]).distance_to(goal) > 12.0:
				idle.append(i)
		if idle.size():
			_order(Sim.O_AMOVE, idle, goal)
		if out.size() and state != "back" and threat > _value(at_home) * 1.4 and _middle(out).distance_to(enemy_home) > 22.0:
			_go_home(out)
		return
	for i in at_home:                               # nobody stands about far from the gathering place
		if sim.job[i] == Sim.IDLE and _pos(i).distance_to(spot) > 9.0 and sim.hp[i] > Sim.t_hp[sim.type[i]] * 0.55:
			idle.append(i)
	if idle.size() >= 2 or (idle.size() and sim.t % 3 == 0):
		_order(Sim.O_AMOVE, idle, spot)

func _villages(at_home: Array, guards: Dictionary, out: Array) -> void:
	if sim.t < op.field * 20 or threat > 0.0:
		return
	var want: int = lv.villages
	if sim.t > 7200:
		want += 1
	var held := 0
	var list: Array = []
	for v in sim.vil_owner.size():
		var p := Vector2(sim.map.villages[v][0], sim.map.villages[v][1])
		if sim.vil_owner[v] == me or guards.has(v):
			held += 1
			if guards.has(v):                          # a guard that is outnumbered goes home
				var g: Array = guards[v]
				if _seen_near(p, 11.0) > _value(g) * 1.6 + 150.0:
					for i in g:
						duty.erase(_key(i))
					_order(Sim.O_MOVE, g, spot)
		elif sim.vil_owner[v] < 0 or sim.foes(sim.vil_owner[v], me):
			list.append([p.distance_to(home) + (30.0 if sim.vil_owner[v] >= 0 else 0.0) + _seen_near(p, 12.0, 900) * 0.05, v])
	if held >= want or list.is_empty() or at_home.size() < 3:
		return
	list.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var v: int = list[0][1]
	var p := Vector2(sim.map.villages[v][0], sim.map.villages[v][1])
	var danger := _seen_near(p, 12.0, 900)
	var team: Array = []
	var sum := 0.0
	at_home.sort_custom(func(a: int, b: int) -> bool: return Sim.t_cost[sim.type[a]] < Sim.t_cost[sim.type[b]] if sim.type[a] != sim.type[b] else a < b)
	for i in at_home:
		if Sim.t_role[sim.type[i]] == 0 and Sim.t_cost[sim.type[i]] < 500.0 and sim.hp[i] > Sim.t_hp[sim.type[i]] * 0.6:
			team.append(i)
			sum += Sim.t_cost[sim.type[i]]
			if sum > danger * 1.5:
				break
	if team.is_empty() or team.size() > maxi(1, at_home.size() / 2) or sum <= danger * 1.5:
		return
	if _order(Sim.O_AMOVE, team, p):
		for i in team:
			duty[_key(i)] = "village %d" % v
			at_home.erase(i)

func _scout(at_home: Array, scouts: Array) -> void:
	for i in scouts:
		if sim.job[i] == Sim.IDLE or sim.hp[i] < Sim.t_hp[sim.type[i]] * 0.5:
			duty.erase(_key(i))
			scouted = sim.t
			_order(Sim.O_MOVE, [i], spot)
	var gap := 1500 if first_attack else 2400
	if lv.counter <= 0.0 or scouts.size() or sim.t - scouted < gap or sim.t < 1700 or threat > 0.0 or state == "go" or at_home.size() < 2:
		return
	var best := -1
	for i in at_home:                              # the cheapest quick one
		if Sim.t_role[sim.type[i]] == 0 and (best < 0 or Sim.t_cost[sim.type[i]] < Sim.t_cost[sim.type[best]]):
			best = i
	if best < 0:
		return
	# round the storehouses and the front of the enemy base, then home
	var side := (enemy_home - home).normalized()
	var a := enemy_home - side * 17.0
	var b := Vector2(sim.map.stores[foe * 3 + 1][0], sim.map.stores[foe * 3 + 1][1]) - side * 6.0
	if _order(Sim.O_MOVE, [best], a) and _order(Sim.O_MOVE, [best], b, -1, 1) and _order(Sim.O_MOVE, [best], spot, -1, 1):
		duty[_key(best)] = "scout"
		at_home.erase(best)
		scouted = sim.t

func _go_home(out: Array) -> void:
	state = "back"
	since = sim.t
	if out.size():
		_order(Sim.O_MOVE, out, spot)

func _next_target(from: Vector2) -> Vector2:
	var best := enemy_home
	var bd := from.distance_to(enemy_home) + 8.0
	for b in range(Sim.UMAX, Sim.UMAX + sim.n_builds):
		if sim.known[me][b] and sim.side[b] == foe and sim.alive[b] == 1:
			var d := from.distance_to(_pos(b)) - (9.0 if Sim.keys[sim.type[b]] in ["granary", "yard", "dojo"] else 0.0)
			if d < bd:
				bd = d
				best = _pos(b)
	return best

func _attack(at_home: Array, out: Array) -> void:
	var t := sim.t
	if state == "home":
		var mine := _value(at_home)
		if threat > 0.0 or at_home.is_empty() or t < lv.get("earliest", 0) or t < since:
			return
		var est := enemy_value()
		if t - scouted > 2600:                      # nothing seen lately: expects a match on equal terms
			est = maxf(est, mine * 0.8)
		var slack: float = lv.slack
		var need := maxf(op.attack * lv.get("first", 1.0), lv.get("edge", 1.3) * est) if first_attack else maxf(lv.get("wave", 2400.0), lv.get("edge2", 1.1) * est)
		if mine >= need * mood * slack or sim.pop[me] >= int(0.92 * lv.limit):
			first_attack = false
			attacks += 1
			if first_out < 0:
				first_out = t
			for i in at_home:
				duty[_key(i)] = "out"
			target = _next_target(home)
			stage = target + (home - target).normalized() * 26.0
			out_value = mine
			state = "gather"
			since = t
			_order(Sim.O_AMOVE, at_home, stage)
		return
	if out.is_empty():
		state = "home"
		since = t + 200
		return
	var mid := _middle(out)
	var now := _value(out)
	var foes := _seen_near(mid, 17.0)
	if state != "back" and (now < out_value * 0.35 and foes > now * 0.9 or lv.has("flee") and foes > now * lv.flee):
		_go_home(out)
		return
	match state:
		"gather":
			var there := 0
			for i in out:
				if _pos(i).distance_to(stage) < 11.0 or sim.job[i] == Sim.IDLE:
					there += 1
			if there >= out.size() * 0.8 or t - since > 1300 or foes > 300.0:
				state = "go"
				since = t
				_order(Sim.O_AMOVE, out, target)
		"go":
			var idle: Array = []
			for i in out:
				if sim.job[i] == Sim.IDLE and sim.tgt[i] < 0:
					idle.append(i)
			if idle.size() >= maxi(1, out.size() / 4):
				var c := path_target(mid)
				target = c
				_order(Sim.O_AMOVE, idle, c)
			if at_home.size() >= 5 and threat == 0.0 and now > foes * 0.7:          # reinforcements go together
				if _order(Sim.O_AMOVE, at_home, target):
					for i in at_home:
						duty[_key(i)] = "out"
					out_value += _value(at_home)
		"back":
			var there := 0
			for i in out:
				if _pos(i).distance_to(spot) < 13.0 or sim.job[i] == Sim.IDLE:
					there += 1
			if there >= out.size() * 0.8 or t - since > 1400:
				for i in out:
					duty.erase(_key(i))
				state = "home"
				since = t + 300

func path_target(mid: Vector2) -> Vector2:
	var p := _next_target(mid)
	if p.distance_to(mid) < 3.0:
		return enemy_home
	return p

func _save_hurt(out: Array) -> void:              # nearly broken squads leave the fight and heal at a granary
	if out.size() < 4 or state == "back":
		return
	for i in out:
		if sim.hp[i] < Sim.t_hp[sim.type[i]] * 0.25 and Sim.t_cost[sim.type[i]] >= 350.0 and Sim.t_speed[sim.type[i]] > 0.11 and sim.t - sim.lasthurt[i] < 40:
			if _order(Sim.O_MOVE, [i], home):
				duty.erase(_key(i))
			return

func _power() -> void:
	if sim.power_wait(me) != 0:
		return
	var p: Dictionary = D.ARMIES[sim.army[me]].power
	var best := 0.0
	var at := Vector2.ZERO
	if p.has("hurt"):                             # where most enemies stand close together
		for m in mem.values():
			if sim.t - m[3] > 25:
				continue
			var q := Vector2(m[1], m[2])
			var v := 0.0
			for n in mem.values():
				if sim.t - n[3] <= 25 and Vector2(n[1], n[2]).distance_to(q) < p.radius:
					v += Sim.t_cost[n[4]] * minf(1.0, 480.0 / Sim.t_hp[n[4]])
			if v > best:
				best = v
				at = q
		if best < 900.0:
			return
	else:                                          # where most of the own squads are hurt in a fight
		for i in sim.n_units:
			if sim.alive[i] != 1 or sim.side[i] != me or Sim.t_pop[sim.type[i]] == 0 or sim.t - sim.lasthurt[i] > 60:
				continue
			var v := 0.0
			for j in sim.n_units:
				if sim.alive[j] == 1 and sim.side[j] == me and Sim.t_pop[sim.type[j]] > 0 and _pos(j).distance_to(_pos(i)) < p.radius:
					v += Sim.t_cost[sim.type[j]] * minf(p.heal, 1.0 - sim.hp[j] / Sim.t_hp[sim.type[j]])
			if v > best:
				best = v
				at = _pos(i)
		if best < 500.0:
			return
	_order(Sim.O_POWER, [], at)

func _give_up() -> void:                          # beaten for good: no long won ending
	if sim.t < 6000:
		return
	if threat > 1500.0 and threat > 4.0 * sim.army_value(me):       # a large army stands in the base and nothing is left against it
		weak += 20
	else:
		weak = maxi(0, weak - 10)
	if weak >= 900:
		_order(Sim.O_SURRENDER, [])
