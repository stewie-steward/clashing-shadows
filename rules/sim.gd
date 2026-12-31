extends RefCounted
# The whole game without a picture: orders in, state and hash out, twenty steps a second.
# Same seed, same options and same orders give the same result on every machine.
# Two sides against each other, or in a match with others up to eight sides in teams (`multi`).
const D = preload("res://rules/data.gd")
const Path = preload("res://rules/path.gd")
const Map = preload("res://rules/map.gd")

const HZ := 20
const DT := 0.05
const UMAX := 320                       # places for units
const BMAX := 128                       # places for buildings, behind the units
const EMAX := UMAX + BMAX
const PLACES := [100, 100, 100, 84, 70, 60, 52, 46, 40]     # for squads of one side, by the number of sides in a match with others
const BUDGET := 2200                    # tiles the way finding may work on in one step

enum { O_MOVE = 1, O_AMOVE, O_ATTACK, O_STOP, O_STANCE, O_GATHER, O_BUILD, O_HELP, O_TRAIN, O_CANCEL, O_RALLY, O_POWER, O_SURRENDER, O_TUNE, O_SELL }
enum { IDLE, MOVE, AMOVE, ATTACK, GATHER, WORK }
enum { GROUND, CHASE, STAND, CEASE }    # stances
enum { EV_SHOT, EV_BLAST, EV_DIE, EV_READY, EV_DONE, EV_ALARM, EV_POWER, EV_VILLAGE, EV_COIN, EV_OUT }

const LOAD := 50.0
const LOAD_TICKS := 200
const DROP_TICKS := 40

# ---- types, flattened from the tables -------------------------------------------------------
static var keys: Array[String] = []     # units first, then buildings
static var tid: Dictionary = {}
static var ty_def: Array[Dictionary] = []
static var first_building := 0
static var t_hp := PackedFloat64Array()
static var t_dmg := PackedFloat64Array()
static var t_cd := PackedInt32Array()
static var t_range := PackedFloat64Array()
static var t_min := PackedFloat64Array()
static var t_speed := PackedFloat64Array()
static var t_rad := PackedFloat64Array()
static var t_arm := PackedInt32Array()
static var t_kind := PackedInt32Array() # row in the damage table, -1 unarmed
static var t_figs := PackedInt32Array()
static var t_sight := PackedInt32Array()
static var t_role := PackedInt32Array() # 0 squad, 1 porter, 2 builder, 3 flyer, 4 building
static var t_cost := PackedFloat64Array()
static var t_pop := PackedInt32Array()
static var t_mass := PackedFloat64Array()
static var mult := PackedFloat64Array()
static var kinds: Array = []
static var discs: Array = []            # for each sight: half width of every row

static func tables() -> void:
	if keys.size():
		return
	kinds = D.DMG.keys()
	for k in kinds:
		for v in D.DMG[k]:
			mult.append(v)
	for k in D.UNITS:
		keys.append(k)
		ty_def.append(D.UNITS[k])
	first_building = keys.size()
	for k in D.BUILDINGS:
		keys.append(k)
		ty_def.append(D.BUILDINGS[k])
	for i in keys.size():
		var d := ty_def[i]
		tid[keys[i]] = i
		var b := i >= first_building
		t_hp.append(d.hp)
		t_dmg.append(d.get("dmg", 0))
		t_cd.append(int(d.get("cd", 1.0) * HZ + 0.5))
		t_range.append(d.get("range", 0.0))
		t_min.append(d.get("min", 0.0))
		t_speed.append(d.get("speed", 0.0) * DT)
		t_rad.append(d.size * 0.5 if b else d.rad)
		t_arm.append(4 if b else D.ARMOUR.find(d.arm))
		t_kind.append(kinds.find(d.type) if d.has("type") else -1)
		t_figs.append(d.get("figs", 1))
		t_sight.append(d.get("sight", 9))
		t_role.append(4 if b else {"porter": 1, "builder": 2, "flyer": 3}.get(d.role, 0))
		t_cost.append(d.cost)
		t_pop.append(d.get("pop", 0))
		t_mass.append(1.0 if b else (4.0 if d.arm == "V" else 2.0 if d.arm == "M" else 1.0))
	for r in 16:
		var o := PackedInt32Array()
		for k in range(-r, r + 1):
			o.append(int(sqrt(r * r - k * k + r * 0.6)))
		discs.append(o)

# ---- state ----------------------------------------------------------------------------------
var S := 160                            # tiles along one edge of the map
var G := 40                             # squares of 4 x 4 tiles for finding neighbours
var GG := 1600
var emax := EMAX
var bmax := BMAX
var t := 0
var rng := 1
var map: Dictionary
var path: Path
var army := [0, 0]
# who is with whom: every side has a team, allies share what they see
var sides := 2
var teams := 2
var team := PackedInt32Array([0, 1])
var firsts := PackedInt32Array([0, 1])  # the first side of each team
var multi := false                      # a match with others: a side that has fallen drops out, the last team wins
var out := PackedInt32Array([0, 0])     # the step in which a side dropped out, 0: it plays
var places := D.POP                     # places for squads of one side
var most := UMAX                        # units of all kinds of one side
var budget := BUDGET
var need := D.MANDATE_NEED              # villages a team has to hold for the mandate
var alive := PackedByteArray()          # 0 free, 1 living, 2 just fallen
var type := PackedInt32Array()
var side := PackedInt32Array()
var gen := PackedInt32Array()           # counts how often a place was used
var px := PackedFloat64Array()
var py := PackedFloat64Array()
var vx := PackedFloat64Array()
var vy := PackedFloat64Array()
var sx := PackedFloat64Array()          # the point a squad steers to now, below zero: decide anew
var sy := PackedFloat64Array()
var hx := PackedFloat64Array()          # where it belongs while it has no order; the rally point of a building
var hy := PackedFloat64Array()
var hp := PackedFloat64Array()
var cd := PackedInt32Array()
var tgt := PackedInt32Array()
var job := PackedInt32Array()
var ox := PackedFloat64Array()
var oy := PackedFloat64Array()
var okey := PackedInt32Array()
var otgt := PackedInt32Array()
var stance := PackedInt32Array()
var mode := PackedByteArray()           # 0 stands, 1 walks, 2 fights or works
var lasthit := PackedInt32Array()
var lasthurt := PackedInt32Array()
var close := PackedInt32Array()
var guard := PackedInt32Array()         # protected until this step
var phase := PackedInt32Array()
var timer := PackedInt32Array()
var loads := PackedFloat64Array()       # koku carried, bombs left, or what was paid for a building
var work := PackedInt32Array()
var stuck := PackedInt32Array()
var wx := PackedFloat64Array()
var wy := PackedFloat64Array()
var queue: Array[Array] = []                   # more orders for each unit, or the production of a building
# buildings only
var done := PackedFloat64Array()        # 0 to 1
var made := PackedFloat64Array()        # progress of the first thing in production
var hands := PackedInt32Array()         # builders at work in this step
var bx := PackedInt32Array()
var by := PackedInt32Array()
var started := PackedByteArray()
var known: Array = []                    # for each side what buildings it knows; allies have the same array

var n_units := 0                        # places in use so far
var n_builds := 0
var free_units: Array = []
var head := PackedInt32Array()          # for each team and square the first unit there
var nxt := PackedInt32Array()
var occ := PackedInt32Array()           # which teams are in a square, one bit each
var builds := PackedInt32Array()        # which teams have a building within reach of a square of 16 x 16 tiles
var seen: Array = []                    # for each side when it saw a tile last; allies have the same array
var stock := PackedFloat64Array()
var at_store := PackedInt32Array()
var vil_owner := PackedInt32Array()
var vil_prog := PackedFloat64Array()
var vil_by := PackedInt32Array()
var koku := PackedFloat64Array([0, 0])
var honour := PackedFloat64Array([0, 0])
var ready := PackedInt32Array([0, 0])
var mandate := PackedInt32Array([0, 0])
var pop := PackedInt32Array([0, 0])
var count := PackedInt32Array([0, 0])    # units of all kinds
var fire := PackedInt32Array([0, 0])     # made minus needed
var villages := PackedInt32Array([0, 0])
var keep := PackedInt32Array([-1, -1])
var earned := PackedFloat64Array([0, 0])
var lost_value := PackedFloat64Array([0, 0])
var have: Array = [{}, {}]               # finished buildings of each kind
var impacts: Array = []
var zones: Array = []
var pending: Array = []
var record: Array = []                   # every order with its step: the recording of the match
var history: Array = []                  # timeline: [step, earned, army, earned, army, ...] for all sides
var events: Array = []
var want_events := false
var winner := -1                         # a side, in a match with others a team
var how := ""
var tune := PackedFloat64Array([1.0, 1.0, 1.0])       # unit speed, damage, income
var alarm := PackedInt32Array([-999, -999])
var no_win := false                      # tests: the match does not end

# teams_: the team of each side, only for a match with others
func _init(seed_: int, armies: Array, m: Dictionary, bases := true, teams_: Array = []) -> void:
	tables()
	rng = seed_ & 0xFFFFFFFF
	map = m
	S = m.get("size", 160)
	G = S / 4
	GG = G * G
	need = m.get("need", D.MANDATE_NEED)
	if teams_.size():
		_line_up(armies, teams_)
	else:
		army = [armies[0], armies[1]]
	for k in teams:
		var s := PackedInt32Array()
		s.resize(S * S)
		seen.append(s)
		var b := PackedByteArray()
		b.resize(emax)
		known.append(b)
	if multi:
		seen = range(sides).map(func(k: int) -> Variant: return seen[team[k]])
		known = range(sides).map(func(k: int) -> Variant: return known[team[k]])
	for a in [px, py, vx, vy, sx, sy, hx, hy, hp, ox, oy, loads, wx, wy, done, made, alive, type, side, gen, cd, tgt, job, okey, otgt, stance, mode, lasthit, lasthurt, close, guard, phase, timer, work, stuck, nxt, hands, bx, by, started]:
		a.resize(emax)
	queue.resize(emax)
	for i in emax:
		queue[i] = []
	head.resize(teams * GG)
	occ.resize(GG)
	builds.resize((S / 16 + 1) * (S / 16 + 1))
	var blocked := PackedByteArray()
	blocked.resize(S * S)
	for c in S * S:
		blocked[c] = 1 if Map.blocked(m.ter[c]) else 0
	path = Path.new(blocked, S)
	if multi:
		path.KEEP = 48 + 16 * sides
		path.lazy = true
		budget = BUDGET if sides < 3 else 1300
	for s in m.stores:
		stock.append(float(s[2]))
		at_store.append(0)
		path.set_block(int(s[0]) - 1, int(s[1]) - 1, 3, 3, 2)
	for v in m.villages:
		vil_owner.append(-1)
		vil_prog.append(0.0)
		vil_by.append(-1)
	for k in sides:
		koku[k] = D.START_KOKU
	if bases:
		for k in sides:
			var p: Array = m.starts[k]
			keep[k] = add_building(k, tid["keep"], int(p[0]) - 2, int(p[1]) - 2, true)
			for y in range(maxi(0, int(p[1]) - 24), mini(S, int(p[1]) + 25)):      # everybody knows the land around the own keep
				for x in range(maxi(0, int(p[0]) - 24), mini(S, int(p[0]) + 25)):
					if (x - p[0]) * (x - p[0]) + (y - p[1]) * (y - p[1]) < 576.0:
						seen[k][y * S + x] = 1
			for q in D.START_BUILDERS:
				spawn(k, tid["builder"], p[0] + (q * 2 - 1) * 1.5, p[1] + (4.5 if p[1] < S * 0.5 else -4.5))

# a match with others: any number of sides from two to eight, the fewer places the more there are
func _line_up(armies: Array, teams_: Array) -> void:
	multi = true
	sides = armies.size()
	army = armies.duplicate()
	team.resize(sides)
	firsts.clear()
	var names := {}
	for k in sides:                          # teams are counted 0, 1, 2 in the order in which they appear
		if not names.has(teams_[k]):
			names[teams_[k]] = names.size()
			firsts.append(k)
		team[k] = names[teams_[k]]
	teams = names.size()
	for a in [koku, honour, ready, mandate, pop, count, fire, villages, keep, earned, lost_value, alarm, out]:
		a.resize(sides)
		a.fill(0)
	keep.fill(-1)
	alarm.fill(-999)
	have = range(sides).map(func(_k: int) -> Dictionary: return {})
	places = PLACES[sides]
	most = UMAX / sides
	bmax = maxi(BMAX, 24 * sides)
	emax = UMAX + bmax

# the one place that decides who fights whom
func foes(a: int, b: int) -> bool:
	return team[a] != team[b]

func rand(n: int) -> int:
	rng = (rng + 0x6D2B79F5) & 0xFFFFFFFF
	var a := rng
	a = ((a ^ (a >> 15)) * (a | 1)) & 0xFFFFFFFF
	a = (a ^ ((a + (((a ^ (a >> 7)) * (a | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF)) & 0xFFFFFFFF
	return (a ^ (a >> 14)) % n

# ---- entities -------------------------------------------------------------------------------
func _fresh(i: int, sd: int, ty: int, x: float, y: float) -> void:
	alive[i] = 1
	type[i] = ty
	side[i] = sd
	gen[i] += 1
	px[i] = x
	py[i] = y
	hp[i] = t_hp[ty]
	vx[i] = 0.0
	vy[i] = 0.0
	sx[i] = -1.0
	sy[i] = y
	hx[i] = x
	hy[i] = y
	cd[i] = 0
	tgt[i] = -1
	job[i] = IDLE
	otgt[i] = -1
	okey[i] = -1
	stance[i] = GROUND
	mode[i] = 0
	lasthit[i] = -9999
	lasthurt[i] = -9999
	close[i] = 0
	guard[i] = 0
	phase[i] = 0
	timer[i] = 0
	loads[i] = ty_def[ty].get("loads", 0)
	work[i] = -1
	stuck[i] = 0
	wx[i] = x
	wy[i] = y
	queue[i] = []

func spawn(sd: int, ty: int, x: float, y: float) -> int:
	var i := -1
	if free_units.size():
		i = free_units.pop_front()
	elif n_units < UMAX:
		i = n_units
		n_units += 1
	else:
		return -1
	_fresh(i, sd, ty, x, y)
	if want_events:
		events.append([EV_READY, i, sd, x, y])
	return i

func add_building(sd: int, ty: int, cx: int, cy: int, ready_ := false) -> int:
	var i := -1
	for k in range(UMAX, UMAX + n_builds):
		if alive[k] == 0 and not _remembered(k):
			i = k
			break
	if i < 0:
		if n_builds >= bmax:
			return -1
		i = UMAX + n_builds
		n_builds += 1
	var z: int = ty_def[ty].size
	_fresh(i, sd, ty, cx + z * 0.5, cy + z * 0.5)
	bx[i] = cx
	by[i] = cy
	done[i] = 1.0 if ready_ else 0.0
	started[i] = 1 if ready_ else 0
	made[i] = 0.0
	hands[i] = 0
	known[sd][i] = 1
	if ready_:
		path.set_block(cx, cy, z, z, 2)
		_count(sd)
	else:
		hp[i] = t_hp[ty] * 0.1
	_mark_builds()
	return i

func _remembered(i: int) -> bool:        # somebody still believes that this building stands
	for k in firsts:
		if known[k][i]:
			return true
	return false

func _mark_builds() -> void:             # no weapon reaches further than two of these squares
	var z := S / 16 + 1
	builds.fill(0)
	for i in range(UMAX, UMAX + n_builds):
		if alive[i] == 1:
			var cx := int(px[i]) >> 4
			var cy := int(py[i]) >> 4
			for y in range(maxi(0, cy - 2), mini(z, cy + 3)):
				for x in range(maxi(0, cx - 2), mini(z, cx + 3)):
					builds[y * z + x] |= 1 << team[side[i]]

func _count(sd: int) -> void:
	var h := {}
	var f := 0
	for i in range(UMAX, UMAX + n_builds):
		if alive[i] == 1 and side[i] == sd and done[i] >= 1.0:
			var k := keys[type[i]]
			h[k] = h.get(k, 0) + 1
			f += int(ty_def[type[i]].fire)
	have[sd] = h
	fire[sd] = f

func can_see(sd: int, i: int) -> bool:   # the one place that decides who is visible, also for later hidden units
	return team[side[i]] == team[sd] or seen[sd][int(py[i]) * S + int(px[i])] >= t / 10

# distance from a point to the edge of an entity
func gap(x: float, y: float, e: int) -> float:
	if e >= UMAX:
		var h := t_rad[type[e]]
		var dx := maxf(0.0, absf(x - px[e]) - h)
		var dy := maxf(0.0, absf(y - py[e]) - h)
		return sqrt(dx * dx + dy * dy)
	var ax := x - px[e]
	var ay := y - py[e]
	return sqrt(ax * ax + ay * ay) - t_rad[type[e]]

# ---- orders ---------------------------------------------------------------------------------
# [kind, list of units, x, y, target or type, queued]; x and y in hundredths of a tile
func order(sd: int, o: Array) -> void:
	pending.append([sd, o])

# An order as it came over the network: only what a player may give, in the right form, or nothing at all.
func order_from(sd: int, o: Variant) -> bool:
	if not o is Array or o.size() != 6 or sd < 0 or sd >= sides or out[sd] or not o[1] is Array or o[1].size() > UMAX:
		return false
	for k in [0, 2, 3, 4, 5]:
		if not o[k] is int:
			return false
	var list: Array = []
	for u: Variant in o[1]:
		if not u is int:
			return false
		list.append(clampi(u, -1, emax))
	if o[0] < O_MOVE or o[0] > O_SELL or o[0] == O_TUNE:
		return false
	order(sd, [o[0], list, clampi(o[2], 0, S * 100), clampi(o[3], 0, S * 100), clampi(o[4], -1, emax), 1 if o[5] else 0])
	return true

func _apply(sd: int, o: Array) -> void:
	var kind: int = int(o[0])
	var list: Array = []
	for u in o[1]:
		var i := int(u)
		if i >= 0 and i < emax and alive[i] == 1 and side[i] == sd:
			list.append(i)
	var x := clampf(int(o[2]) / 100.0, 1.0, S - 1.01)
	var y := clampf(int(o[3]) / 100.0, 1.0, S - 1.01)
	var k := int(o[4])
	var q := int(o[5]) != 0
	match kind:
		O_MOVE, O_AMOVE:
			_group(list, MOVE if kind == O_MOVE else AMOVE, x, y, q)
		O_ATTACK:
			if k < 0 or k >= emax or alive[k] != 1 or not foes(side[k], sd):
				return
			for i: int in list:
				if i < UMAX and t_kind[type[i]] >= 0 and mult[t_kind[type[i]] * 6 + t_arm[type[k]]] > 0.0:
					_give(i, [ATTACK, px[k], py[k], k], q)
		O_STOP:
			for i: int in list:
				if i < UMAX:
					_leave_store(i)
					queue[i].clear()
					_set_idle(i)
		O_STANCE:
			for i: int in list:
				if i < UMAX:
					stance[i] = clampi(k, 0, 3)
					tgt[i] = -1
		O_GATHER:
			for i: int in list:
				if i < UMAX and t_role[type[i]] == 1:
					_leave_store(i)
					queue[i].clear()
					job[i] = GATHER
					phase[i] = 0 if loads[i] <= 0.0 else 2
					work[i] = k if k >= 0 and k < stock.size() else -1
					otgt[i] = -1
					sx[i] = -1.0
		O_BUILD:
			if can_place(sd, k, int(x), int(y)) != "":
				return
			var crew: Array = []
			for i: int in list:
				if i < UMAX and t_role[type[i]] == 2:
					crew.append(i)
			if crew.is_empty():
				return
			var b := add_building(sd, k, int(x), int(y))
			if b < 0:
				return
			loads[b] = t_cost[k] * D.DOWN        # what was paid so far
			koku[sd] -= loads[b]
			for i: int in crew:
				_give(i, [WORK, px[b], py[b], b], q)
			for i in n_units:                    # squads make room
				if alive[i] == 1 and side[i] == sd and job[i] == IDLE and t_role[type[i]] == 0 and gap(px[i], py[i], b) < 0.8:
					var dx := px[i] - px[b]
					var dy := py[i] - py[b]
					var l := maxf(0.1, sqrt(dx * dx + dy * dy))
					_group([i], MOVE, px[b] + dx / l * (t_rad[k] + 2.5), py[b] + dy / l * (t_rad[k] + 2.5), false)
		O_HELP:
			if k >= UMAX and k < emax and alive[k] == 1 and side[k] == sd:
				for i: int in list:
					if i < UMAX and t_role[type[i]] == 2:
						_give(i, [WORK, px[k], py[k], k], q)
		O_TRAIN:
			var best := -1                         # the building with the shortest queue
			for b: int in list:
				if b >= UMAX and done[b] >= 1.0 and queue[b].size() < D.MAX_QUEUE and can_train(sd, k, b) == "" and (best < 0 or queue[b].size() < queue[best].size()):
					best = b
			if best >= 0 and koku[sd] >= t_cost[k]:
				koku[sd] -= t_cost[k]
				queue[best].append(k)
		O_CANCEL:
			for b: int in list:
				if b < UMAX:
					continue
				if done[b] < 1.0:
					koku[sd] += loads[b]
					_remove_building(b)
				elif queue[b].size():
					var at := clampi(k, 0, queue[b].size() - 1) if k >= 0 else queue[b].size() - 1
					koku[sd] += t_cost[queue[b][at]]
					queue[b].remove_at(at)
					if at == 0:
						made[b] = 0.0
		O_RALLY:
			for b: int in list:
				if b >= UMAX:
					hx[b] = x
					hy[b] = y
					work[b] = k
		O_SELL:
			for b: int in list:
				if b >= UMAX and b != keep[sd] and done[b] >= 1.0:
					koku[sd] += t_cost[type[b]] * 0.4 * hp[b] / t_hp[type[b]]
					for u: int in queue[b]:
						koku[sd] += t_cost[u]
					_remove_building(b)
		O_POWER:
			if power_wait(sd) != 0:
				return
			var p: Dictionary = D.ARMIES[army[sd]].power
			ready[sd] = t + int(p.wait * HZ)
			zones.append([t + 10, t + int(p.secs * HZ), sd, x, y, p])
			if want_events:
				events.append([EV_POWER, army[sd], sd, x, y])
			if p.has("heal"):
				for i in n_units:
					if alive[i] == 1 and not foes(side[i], sd) and (px[i] - x) * (px[i] - x) + (py[i] - y) * (py[i] - y) < p.radius * p.radius:
						hp[i] = minf(t_hp[type[i]], hp[i] + t_hp[type[i]] * p.heal)
		O_SURRENDER:
			if multi:
				_drop(sd, "surrender")
			elif not no_win and winner < 0:
				winner = 1 - sd
				how = "surrender"
		O_TUNE:
			if k >= 0 and k < 3 and not multi:
				tune[k] = clampf(int(o[2]) / 100.0, 0.25, 4.0)

func power_wait(sd: int) -> int:           # 0: ready, -1: not enough honour, else steps to wait
	if honour[sd] < D.HONOUR_POINT:
		return -1
	return maxi(0, ready[sd] - t)

func can_train(sd: int, ty: int, b: int) -> String:
	if ty < 0 or ty >= first_building:
		return "no"
	var d := ty_def[ty]
	if d["from"] != keys[type[b]]:
		return "no"
	if d.role != "porter" and d.role != "builder" and not D.ARMIES[army[sd]].units.has(keys[ty]):
		return "no"
	if d.has("needs") and not have[sd].has(d.needs):
		return "needs " + d.needs
	return ""

func can_place(sd: int, ty: int, cx: int, cy: int) -> String:
	if ty < first_building or ty >= keys.size() or keys[ty] == "keep":
		return "no"
	var d := ty_def[ty]
	var z: int = d.size
	if d.has("needs") and not have[sd].has(d.needs):
		return "needs " + d.needs
	if koku[sd] < d.cost * D.DOWN:
		return "koku"
	if cx < 2 or cy < 2 or cx + z > S - 2 or cy + z > S - 2:
		return "blocked"
	for y in range(cy - 1, cy + z + 1):          # a free ring of one tile: nobody can be walled in
		for x in range(cx - 1, cx + z + 1):
			if path.blk[y * S + x]:
				return "blocked"
			if seen[sd][y * S + x] == 0:
				return "unknown ground"
	for i in range(UMAX, UMAX + n_builds):
		if alive[i] == 1 and not started[i] and not foes(side[i], sd):
			var w: int = ty_def[type[i]].size
			if cx <= bx[i] + w and bx[i] <= cx + z and cy <= by[i] + w and by[i] <= cy + z:
				return "blocked"
	var mx := cx + z * 0.5
	var my := cy + z * 0.5
	for v in map.villages:
		if absf(v[0] - mx) < z * 0.5 + 2.5 and absf(v[1] - my) < z * 0.5 + 2.5:
			return "blocked"
	if keys[ty] == "granary":
		for s in map.stores:
			if (s[0] - mx) * (s[0] - mx) + (s[1] - my) * (s[1] - my) < D.GRANARY_REACH * D.GRANARY_REACH:
				return ""
		return "needs a storehouse nearby"
	return ""

func _give(i: int, o: Array, queued: bool) -> void:
	if queued and (job[i] != IDLE or queue[i].size()):
		if queue[i].size() < 12:
			queue[i].append(o)
		return
	queue[i].clear()
	_start(i, o)

func _leave_store(i: int) -> void:
	if t_role[type[i]] == 1 and phase[i] == 1:
		if work[i] >= 0:
			at_store[work[i]] -= 1
		phase[i] = 0

func _start(i: int, o: Array) -> void:
	_leave_store(i)
	job[i] = o[0]
	ox[i] = o[1]
	oy[i] = o[2]
	otgt[i] = o[3]
	tgt[i] = -1
	stuck[i] = 0
	if o[0] == MOVE or o[0] == AMOVE:
		okey[i] = o[4]
	sx[i] = -1.0

func _set_idle(i: int) -> void:
	job[i] = IDLE
	otgt[i] = -1
	tgt[i] = -1
	hx[i] = px[i]
	hy[i] = py[i]
	sx[i] = -1.0

func _next(i: int) -> void:
	if queue[i].size():
		_start(i, queue[i].pop_front())
	else:
		_set_idle(i)

static func _by_first(a: Array, b: Array) -> bool:
	return a[0] < b[0] if a[0] != b[0] else a[1] < b[1]

# A group gets one goal and every squad its own place in a formation there, strong ones in front.
func _group(list: Array, what: int, x: float, y: float, queued: bool) -> void:
	var us: Array = []
	var mx := 0.0
	var my := 0.0
	for i: int in list:
		if i < UMAX:
			us.append(i)
			mx += px[i]
			my += py[i]
	if us.is_empty():
		return
	x = clampf(x, 1.5, S - 1.5)
	y = clampf(y, 1.5, S - 1.5)
	var c := path.near_free(int(x), int(y))
	if c < 0:
		return
	if path.blk[int(y) * S + int(x)]:
		x = c % S + 0.5
		y = c / S + 0.5
	mx = x - mx / us.size()
	my = y - my / us.size()
	var l := sqrt(mx * mx + my * my)
	if l < 0.5:
		mx = 0.0
		my = -1.0
	else:
		mx /= l
		my /= l
	if us.size() == 1:
		_give(us[0], [what, x, y, -1, c], queued)
		return
	# rows across the direction of the march
	var sorted: Array = []
	var space := 1.75
	for i: int in us:
		sorted.append([ty_def[type[i]].line, i])
		if t_rad[type[i]] > 0.9:
			space = 2.2
	sorted.sort_custom(_by_first)
	var cols := maxi(2, int(sqrt(us.size() * 2.0) + 0.99))
	var rows := (us.size() + cols - 1) / cols
	var taken := {}
	for r in rows:
		var row: Array = []
		for k in range(r * cols, mini(us.size(), (r + 1) * cols)):
			var i: int = sorted[k][1]
			row.append([-px[i] * my + py[i] * mx, i])
		row.sort_custom(_by_first)
		for k in row.size():
			var i: int = row[k][1]
			var f := (rows - 1) * 0.5 - r
			var w := k - (row.size() - 1) * 0.5
			var gx := x + (mx * f - my * w) * space
			var gy := y + (my * f + mx * w) * space
			if t_role[type[i]] != 3:
				var g := _slot(gx, gy, x, y, taken)
				gx = g[0]
				gy = g[1]
			_give(i, [what, gx, gy, -1, c], queued)

func _slot(gx: float, gy: float, x: float, y: float, taken: Dictionary) -> Array:
	gx = clampf(gx, 1.5, S - 1.5)
	gy = clampf(gy, 1.5, S - 1.5)
	var c := int(gy) * S + int(gx)
	if not taken.has(c) and not path.blk[c] and path.line(x, y, gx, gy):
		taken[c] = 1
		return [gx, gy]
	for r in range(1, 14):                # the nearest free place around the goal
		for a in range(-r, r + 1):
			for b in range(-r, r + 1):
				if maxi(absi(a), absi(b)) != r:
					continue
				var qx := x + a * 1.6
				var qy := y + b * 1.6
				if qx < 1.5 or qy < 1.5 or qx > S - 1.5 or qy > S - 1.5:
					continue
				c = int(qy) * S + int(qx)
				if taken.has(c) or path.blk[c] or not path.line(x, y, qx, qy):
					continue
				taken[c] = 1
				return [qx, qy]
	return [x, y]

# ---- a step ---------------------------------------------------------------------------------
func step() -> void:
	t += 1
	if want_events and events.size() > 4000:
		events.clear()
	if pending.size():
		var p := pending
		pending = []
		for o in p:
			record.append([t, o[0], o[1]])
			_apply(o[0], o[1])
	path.step(budget)
	head.fill(-1)
	occ.fill(0)
	pop.fill(0)
	count.fill(0)
	for i in n_units:
		if alive[i] != 1:
			if alive[i] == 2 and t >= timer[i]:
				alive[i] = 0
				free_units.append(i)
			continue
		var sd := side[i]
		var tm := team[sd]
		var c := (int(py[i]) >> 2) * G + (int(px[i]) >> 2)
		occ[c] |= 1 << tm
		c += tm * GG
		nxt[i] = head[c]
		head[c] = i
		pop[sd] += t_pop[type[i]]
		count[sd] += 1
	for q in n_units:                     # nobody always strikes first
		var i := q if t & 1 else n_units - 1 - q
		if alive[i] != 1:
			continue
		if cd[i] > 0:
			cd[i] -= 1
		match t_role[type[i]]:
			0: _squad(i)
			1: _porter(i)
			2: _builder(i)
			3: _flyer(i)
		if (t + i) % 10 == 0:
			if not multi or (t + i) % 20 == 0:
				_look(side[i], int(px[i]), int(py[i]), t_sight[type[i]])
			if hp[i] < t_hp[type[i]] and t - lasthurt[i] > 200:
				_heal(i)
	for i in range(UMAX, UMAX + n_builds):
		if alive[i] == 1:
			_building(i)
		elif alive[i] == 2 and t >= timer[i]:
			alive[i] = 0
		if (t + i) % 10 == 5:             # who knows about this building
			for k in firsts:
				if alive[i] == 1:
					if not foes(side[i], k) or (not known[k][i] and started[i] and can_see(k, i)):
						known[k][i] = 1
				elif known[k][i] and (not foes(side[i], k) or seen[k][int(py[i]) * S + int(px[i])] >= t / 10):
					known[k][i] = 0
	if impacts.size():
		_impacts()
	if zones.size():
		_zones()
	if t % 5 == 0:
		_villages()
	if t % 200 == 0:
		var line := [t]
		for k in sides:
			line.append(int(earned[k]))
			line.append(int(army_value(k)))
		history.append(line)

func army_value(sd: int) -> float:
	var v := 0.0
	for i in n_units:
		if alive[i] == 1 and side[i] == sd and t_pop[type[i]] > 0:
			v += t_cost[type[i]] * hp[i] / t_hp[type[i]]
	return v

# lasting: in a match with others everybody looks less often, so what is seen stays in sight that many half seconds
func _look(sd: int, x0: int, y0: int, r: int, lasting := 2) -> void:
	var sn: PackedInt32Array = seen[sd]
	var w: PackedInt32Array = discs[r]
	var now := t / 10 + (lasting if multi else 1)
	for k in range(maxi(0, r - y0), mini(2 * r, S - 1 - y0 + r) + 1):
		var row := (y0 + k - r) * S
		var h := w[k]
		for c in range(row + maxi(0, x0 - h), row + mini(S - 1, x0 + h) + 1):
			sn[c] = now

func _heal(i: int) -> void:
	for b in range(UMAX, UMAX + n_builds):
		if alive[b] == 1 and not foes(side[b], side[i]) and done[b] >= 1.0 and keys[type[b]] == "granary":
			var dx := px[b] - px[i]
			var dy := py[b] - py[i]
			if dx * dx + dy * dy < D.HEAL_REACH * D.HEAL_REACH:
				hp[i] = minf(t_hp[type[i]], hp[i] + t_hp[type[i]] * D.HEAL_RATE * 0.5)
				return

# ---- walking --------------------------------------------------------------------------------
# keys of goals: a tile, or S*S + a building, or S*S + emax + a storehouse
func _seeds(key: int) -> PackedInt32Array:
	if key < S * S:
		return PackedInt32Array([key])
	var x0: int
	var y0: int
	var z: int
	if key < S * S + emax:
		var e := key - S * S
		x0 = bx[e]
		y0 = by[e]
		z = ty_def[type[e]].size
	else:
		var s: Array = map.stores[key - S * S - emax]
		x0 = int(s[0]) - 1
		y0 = int(s[1]) - 1
		z = 3
	var r := PackedInt32Array()
	for y in range(y0 - 1, y0 + z + 1):
		for x in range(x0 - 1, x0 + z + 1):
			if (x < x0 or y < y0 or x >= x0 + z or y >= y0 + z) and not path.blk[y * S + x]:
				r.append(y * S + x)
	return r

func _steer(i: int, tx: float, ty_: float, key: int) -> void:
	var x := px[i]
	var y := py[i]
	var dx := tx - x
	var dy := ty_ - y
	if dx * dx + dy * dy < 324.0 and path.line(x, y, tx, ty_):
		sx[i] = tx
		sy[i] = ty_
		return
	var f: Path.Field = path.fields.get(key)
	if f == null or f.version != path.version:
		f = path.want(key, _seeds(key), t)
	else:
		f.used = t
	var c := int(y) * S + int(x)
	var n := path.next(f, c)
	if n < 0:
		if f.dist[c] == 0:                  # on the goal tile, but the place itself is not in a straight line
			sx[i] = tx
			sy[i] = ty_
			return
		sx[i] = x
		sy[i] = y
		if multi:                           # the way is still being worked out: a few steps straight ahead
			var l := maxf(1.0, sqrt(dx * dx + dy * dy)) / 2.5
			if path.line(x, y, x + dx / l, y + dy / l):
				sx[i] = x + dx / l
				sy[i] = y + dy / l
		return
	var best := n
	for k in 9:
		n = path.next(f, n)
		if n < 0:
			break
		if k % 3 == 2:
			if not path.line(x, y, n % S + 0.5, n / S + 0.5):
				break
			best = n
	sx[i] = best % S + 0.5
	sy[i] = best / S + 0.5

# One step towards (tx, ty_). stop: how close is close enough. Returns true when there.
func _walk(i: int, tx: float, ty_: float, key: int, stop: float) -> bool:
	var x := px[i]
	var y := py[i]
	var dx := tx - x
	var dy := ty_ - y
	var q := dx * dx + dy * dy
	if q <= stop * stop:
		return true
	if sx[i] < 0.0 or (t + i) % 5 == 0 or (sx[i] - x) * (sx[i] - x) + (sy[i] - y) * (sy[i] - y) < 0.2:
		_steer(i, tx, ty_, key)
	dx = sx[i] - x
	dy = sy[i] - y
	q = dx * dx + dy * dy
	if q < 0.0001:
		return false
	var v := t_speed[type[i]] * tune[0]
	var l := sqrt(q)
	if l < v and sx[i] == tx and sy[i] == ty_:
		vx[i] = dx
		vy[i] = dy
	else:
		var a := 0.4 if t_mass[type[i]] < 3.0 else 0.2
		vx[i] += (dx / l * v - vx[i]) * a
		vy[i] += (dy / l * v - vy[i]) * a
	mode[i] = 1
	return false

func _halt(i: int) -> void:
	vx[i] = 0.0
	vy[i] = 0.0

func _shift(i: int, ax: float, ay: float) -> void:      # move and slide along walls
	var x := px[i]
	var y := py[i]
	var nx := clampf(x + ax, 1.05, S - 1.05)
	var ny := clampf(y + ay, 1.05, S - 1.05)
	if not path.blk[int(ny) * S + int(nx)] or path.blk[int(y) * S + int(x)]:
		px[i] = nx
		py[i] = ny
	elif not path.blk[int(y) * S + int(nx)]:
		px[i] = nx
	elif not path.blk[int(ny) * S + int(x)]:
		py[i] = ny

# Bodies: enemies block each other, friends walk through each other and spread out when they stand.
func _press(i: int) -> void:
	var x := px[i]
	var y := py[i]
	var ty := type[i]
	var r := t_rad[ty]
	var m := mode[i]
	var ax := 0.0
	var ay := 0.0
	var near := 0
	var gx := int(x) >> 2
	var gy := int(y) >> 2
	var own := team[side[i]]
	for cy in range(maxi(0, gy - 1), mini(G, gy + 2)):
		for cx in range(maxi(0, gx - 1), mini(G, gx + 2)):
			var cell := cy * G + cx
			var who := occ[cell]
			if who == 0:
				continue
			var j := head[own * GG + cell]
			while j >= 0:
				if j != i and t_role[type[j]] == 0:
					var dx := x - px[j]
					var dy := y - py[j]
					var q := dx * dx + dy * dy
					if q < 12.25:
						near += 1
						var rr := r + t_rad[type[j]]
						if q < rr * rr:
							var l := sqrt(q)
							if l < 0.02:         # exactly on top of each other: apart by their numbers
								l = 0.02
								dx = 0.014 if i < j else -0.014
								dy = 0.014 if (i & 1) else -0.014
							if m == 1:
								if mode[j] == 1:
									if vx[i] * vx[j] + vy[i] * vy[j] < 0.0:      # somebody comes the other way: keep left
										var s := 0.22 * (1.0 - l / rr)
										ax += vy[i] * s
										ay -= vx[i] * s
									elif l < rr * 0.85:
										var s := (rr * 0.85 - l) * 0.07 / l
										ax += dx * s
										ay += dy * s
							elif mode[j] != 1:
								var want := rr * (0.72 if m == 2 or mode[j] == 2 else 0.95)
								if want - l > 0.04:
									var s := (want - l) * 0.12 / l
									ax += dx * s
									ay += dy * s
				j = nxt[j]
			who &= ~(1 << own)
			var f := 0
			while who:                     # the other teams in this square
				if who & 1:
					j = head[f * GG + cell]
					while j >= 0:
						if t_role[type[j]] != 3:
							var dx := x - px[j]
							var dy := y - py[j]
							var q := dx * dx + dy * dy
							var rr := (r + t_rad[type[j]]) * 0.9
							if q < rr * rr and q > 0.0001:
								var l := sqrt(q)
								var mj := t_mass[type[j]]
								var s := (rr - l) * 0.6 * mj / (mj + t_mass[ty]) / l
								ax += dx * s
								ay += dy * s
						j = nxt[j]
				who >>= 1
				f += 1
	close[i] = near
	var a2 := ax * ax + ay * ay
	if a2 > 0.0144:
		var l := 0.12 / sqrt(a2)
		ax *= l
		ay *= l
	if m == 0 and a2 > 0.0 and job[i] == IDLE:
		hx[i] += ax
		hy[i] += ay
	if m == 1:
		ax += vx[i]
		ay += vy[i]
	if ax != 0.0 or ay != 0.0:
		_shift(i, ax, ay)

# ---- fighting -------------------------------------------------------------------------------
# The best target around a point: near, visible, and one this weapon is good against.
func _seek(sd: int, x: float, y: float, reach: float, least: float, kind: int) -> int:
	var sn: PackedInt32Array = seen[sd]
	var now := t / 10
	var best := -1
	var bs := 1e9
	var o := kind * 6
	var gx := int(x) >> 2
	var gy := int(y) >> 2
	var r := (int(reach) >> 2) + 1
	var others := ~(1 << team[sd])
	for cy in range(maxi(0, gy - r), mini(G, gy + r + 1)):
		for cx in range(maxi(0, gx - r), mini(G, gx + r + 1)):
			var cell := cy * G + cx
			var who := occ[cell] & others
			while who:
				var j := head[cell]
				if who & 1:
					while j >= 0:
						var ty := type[j]
						var m := mult[o + t_arm[ty]]
						if m > 0.0 and hp[j] > 0.0:
							var dx := px[j] - x
							var dy := py[j] - y
							var l := sqrt(dx * dx + dy * dy) - t_rad[ty]
							if l <= reach and l >= least and sn[int(py[j]) * S + int(px[j])] >= now:
								var s := l - 3.0 * m
								if t_pop[ty] == 0:
									s += 5.0
								if s < bs:
									bs = s
									best = j
						j = nxt[j]
				who >>= 1
				cell += GG
	if best >= 0 or mult[o + 4] <= 0.0 or builds[(int(y) >> 4) * (S / 16 + 1) + (int(x) >> 4)] & others == 0:
		return best
	for b in range(UMAX, UMAX + n_builds):
		if alive[b] == 1 and hp[b] > 0.0 and foes(side[b], sd):
			if absf(px[b] - x) > reach + 3.0 or absf(py[b] - y) > reach + 3.0:
				continue
			var l := gap(x, y, b)
			if l <= reach and l >= least and sn[int(py[b]) * S + int(px[b])] >= now:
				if t_kind[type[b]] >= 0:
					l -= 4.0
				if l < bs:
					bs = l
					best = b
	return best

func _strike(i: int, e: int, share: float) -> void:
	var ty := type[i]
	var a := t_dmg[ty] * share * tune[1]
	var d := ty_def[ty]
	var first := false
	if i < UMAX:
		var g: Dictionary = D.ARMIES[army[side[i]]].gift
		if g.has("first") and t - lasthit[i] > int(g.after * HZ):
			a *= g.first
			first = true
		if d.has("charge") and t - lasthit[i] > 120:
			a *= d.charge
			first = true
	cd[i] = t_cd[ty]
	lasthit[i] = t
	if want_events:
		events.append([EV_SHOT, i, e, px[i], py[i], px[e], py[e], ty, first])
	if d.has("splash"):
		impacts.append([t + int(d.get("delay", 0.25) * HZ), px[e], py[e], a, t_kind[ty], side[i], d.splash])
	else:
		_hurt(e, a * mult[t_kind[ty] * 6 + t_arm[type[e]]], side[i])

func _hurt(e: int, a: float, by_side: int) -> void:
	if hp[e] <= 0.0 or alive[e] != 1:
		return
	if e < UMAX:
		if guard[e] > t:
			a *= D.ARMIES[army[side[e]]].power.guard
		var g: Dictionary = D.ARMIES[army[side[e]]].gift
		if g.has("close") and close[e] >= g.near:
			a *= g.close
	hp[e] -= a
	lasthurt[e] = t
	var sd := side[e]
	if t - alarm[sd] > 240 and (e >= UMAX or t_pop[type[e]] == 0):
		alarm[sd] = t
		if want_events:
			events.append([EV_ALARM, e, sd, px[e], py[e]])
	if hp[e] <= 0.0:
		_die(e, by_side)

func _die(e: int, by_side: int) -> void:
	var ty := type[e]
	var worth := t_cost[ty]
	if e >= UMAX and done[e] < 1.0:
		worth *= done[e]
	honour[by_side] += worth
	honour[side[e]] += worth * 0.5
	lost_value[side[e]] += worth
	hp[e] = 0.0
	if want_events:
		events.append([EV_DIE, e, side[e], px[e], py[e], ty])
	if e >= UMAX:
		_remove_building(e)
		if e == keep[side[e]]:
			if multi:
				_drop(side[e], "keep")
			elif winner < 0 and not no_win:
				winner = 1 - side[e]
				how = "keep"
	else:
		_leave_store(e)
		alive[e] = 2
		timer[e] = t + 60

# Only in a match with others: a side is out, and what it had goes with it. The last team wins.
func _drop(sd: int, why: String) -> void:
	if out[sd] or winner >= 0:
		return
	out[sd] = t
	if want_events:
		events.append([EV_OUT, sd, why])
	for i in n_units:
		if alive[i] == 1 and side[i] == sd:
			_leave_store(i)
			hp[i] = 0.0
			alive[i] = 2
			timer[i] = t + 60
			if want_events:
				events.append([EV_DIE, i, sd, px[i], py[i], type[i]])
	for b in range(UMAX, UMAX + n_builds):
		if alive[b] == 1 and side[b] == sd:
			if want_events and started[b]:
				events.append([EV_DIE, b, sd, px[b], py[b], type[b]])
			_remove_building(b)
	for v in vil_owner.size():
		if vil_owner[v] == sd:
			vil_owner[v] = -1
		if vil_by[v] == sd:
			vil_by[v] = -1
			vil_prog[v] = 0.0
	villages[sd] = 0
	var left := -1
	for k in sides:
		if out[k] == 0:
			if left >= 0 and team[k] != left:
				return
			left = team[k]
	if not no_win:
		winner = left if left >= 0 else team[sd]
		how = why

func _remove_building(b: int) -> void:
	alive[b] = 2
	timer[b] = t + 60
	hp[b] = 0.0
	queue[b] = []
	var z: int = ty_def[type[b]].size
	if started[b]:
		path.set_block(bx[b], by[b], z, z, 0)
	started[b] = 0
	_count(side[b])
	_mark_builds()

func _impacts() -> void:
	var later: Array = []
	for m in impacts:
		if m[0] > t:
			later.append(m)
			continue
		var x: float = m[1]
		var y: float = m[2]
		var r: float = m[6]
		var o: int = m[4] * 6
		var others := ~(1 << team[m[5]])
		if want_events:
			events.append([EV_BLAST, m[4], m[5], x, y, r])
		var gx := int(x) >> 2
		var gy := int(y) >> 2
		for cy in range(maxi(0, gy - 1), mini(G, gy + 2)):
			for cx in range(maxi(0, gx - 1), mini(G, gx + 2)):
				var cell := cy * G + cx
				var who := occ[cell] & others
				while who:
					var j := head[cell] if who & 1 else -1
					while j >= 0:
						var after := nxt[j]
						if alive[j] == 1:
							var dx := px[j] - x
							var dy := py[j] - y
							var l := sqrt(dx * dx + dy * dy)
							if l < r + t_rad[type[j]] * 0.5:
								var f := mult[o + t_arm[type[j]]]
								if f > 0.0:
									_hurt(j, m[3] * f * (1.0 if l < r * 0.55 else 0.5), m[5])
						j = after
					who >>= 1
					cell += GG
		for b in range(UMAX, UMAX + n_builds):
			if alive[b] == 1 and foes(side[b], m[5]) and absf(px[b] - x) < 6.0 and absf(py[b] - y) < 6.0 and gap(x, y, b) < r * 0.5:
				_hurt(b, m[3] * mult[o + 4], m[5])
	impacts = later

func _zones() -> void:
	var later: Array = []
	for z in zones:
		if t >= z[0]:
			z[0] = t + 10
			var p: Dictionary = z[5]
			for i in n_units:
				if alive[i] != 1:
					continue
				var dx: float = px[i] - z[3]
				var dy: float = py[i] - z[4]
				if dx * dx + dy * dy > p.radius * p.radius:
					continue
				if p.has("hurt") and foes(side[i], z[2]):
					_hurt(i, p.hurt * tune[1], z[2])
				if p.has("guard") and not foes(side[i], z[2]):
					guard[i] = t + 12
		if t < z[1]:
			later.append(z)
	zones = later

func _squad(i: int) -> void:
	var ty := type[i]
	var sd := side[i]
	var o := job[i]
	var st := stance[i]
	var x := px[i]
	var y := py[i]
	var e := tgt[i]
	mode[i] = 0
	if e >= 0 and (alive[e] != 1 or ((t + i) % 5 == 0 and not can_see(sd, e))):
		e = -1
	if o == ATTACK:
		e = otgt[i]
		if e < 0 or alive[e] != 1 or not foes(side[e], sd):
			_next(i)
			o = job[i]
			e = -1
		elif e < UMAX and not can_see(sd, e):    # out of sight: go to where it was seen last
			e = -1
			if _walk(i, ox[i], oy[i], _spot(ox[i], oy[i]), 1.0):
				_next(i)
				o = job[i]
		else:
			ox[i] = px[e]
			oy[i] = py[e]
	elif o == MOVE or st == CEASE:
		e = -1
	elif (t + i) % 10 == 0 or (e < 0 and (t + i) % 5 == 0):
		var reach := maxf(t_range[ty] + 1.5, 9.0)
		if st == STAND:
			reach = t_range[ty] + t_rad[ty]
		elif st == CHASE:
			reach += 4.0
		var f := _seek(sd, x, y, reach, t_min[ty], t_kind[ty])
		if f >= 0 and o == IDLE and st == GROUND:   # guards do not run after everybody
			var dx := px[f] - hx[i]
			var dy := py[f] - hy[i]
			var far := 8.0 + t_range[ty]
			if dx * dx + dy * dy > far * far and gap(x, y, f) > t_range[ty] + t_rad[ty]:
				f = -1
		e = f
	tgt[i] = e
	if e >= 0:
		var l := gap(x, y, e)
		var reach := t_range[ty] + t_rad[ty]
		if l <= reach and l >= t_min[ty] - 0.5:
			mode[i] = 2
			_halt(i)
			if cd[i] == 0:
				var n := t_figs[ty]
				_strike(i, e, 1.0 if n == 1 else (int(hp[i] / t_hp[ty] * n - 0.0001) + 1.0) / n)
		elif st != STAND or o == ATTACK:
			if e >= UMAX:
				var h := t_rad[type[e]] + 0.6
				_walk(i, clampf(x, px[e] - h, px[e] + h), clampf(y, py[e] - h, py[e] + h), S * S + e, 0.1)
			else:
				_walk(i, px[e], py[e], _spot(px[e], py[e]), 0.1)
	elif o == MOVE or o == AMOVE:
		if _walk(i, ox[i], oy[i], okey[i], 0.15):
			_next(i)
			mode[i] = 0
		elif (t + i) % 20 == 0:                 # no way forward although nearly there: this is the place
			var dx := x - wx[i]
			var dy := y - wy[i]
			wx[i] = x
			wy[i] = y
			if dx * dx + dy * dy < 0.12:
				stuck[i] += 1
				var ex := x - ox[i]
				var ey := y - oy[i]
				if stuck[i] >= (3 if ex * ex + ey * ey < 16.0 else 12):
					_next(i)
					mode[i] = 0
			else:
				stuck[i] = 0
	elif o == IDLE:
		var dx := x - hx[i]
		var dy := y - hy[i]
		if dx * dx + dy * dy > 0.5:
			_walk(i, hx[i], hy[i], _spot(hx[i], hy[i]), 0.2)
	if mode[i] != 1:
		_halt(i)
	_press(i)

func _spot(x: float, y: float) -> int:         # moving goals share fields: one for each square of 4 x 4 tiles
	var cx := clampi((int(x) >> 2) * 4 + 2, 1, S - 2)
	var cy := clampi((int(y) >> 2) * 4 + 2, 1, S - 2)
	if path.blk[cy * S + cx]:
		var c := path.near_free(int(x), int(y))
		return c if c >= 0 else int(y) * S + int(x)
	return cy * S + cx

func _flyer(i: int) -> void:
	var ty := type[i]
	var sd := side[i]
	mode[i] = 1
	if phase[i] == 1:                          # empty: home
		var b := work[i]
		if b < 0 or alive[b] != 1 or side[b] != sd:
			b = keep[sd]
			var bd := 1e9
			for k in range(UMAX, UMAX + n_builds):
				if alive[k] == 1 and side[k] == sd and done[k] >= 1.0 and keys[type[k]] == "sky":
					var q := (px[k] - px[i]) * (px[k] - px[i]) + (py[k] - py[i]) * (py[k] - py[i])
					if q < bd:
						bd = q
						b = k
			work[i] = b
		if b < 0:
			phase[i] = 0
			return
		if _fly(i, px[b] + (i % 2) * 2.0 - 1.0, py[b] + (i / 2 % 2) * 2.0 - 1.0):
			phase[i] = 2
			timer[i] = t + int(ty_def[ty].rearm * HZ) * (1 if keys[type[b]] == "sky" else 2)
		return
	if phase[i] == 2:
		mode[i] = 0
		_halt(i)
		if t >= timer[i]:
			phase[i] = 0
			loads[i] = ty_def[ty].loads
			work[i] = -1
		return
	var o := job[i]
	var e := tgt[i]
	if e >= 0 and (alive[e] != 1 or not can_see(sd, e)):
		e = -1
	if o == ATTACK:
		e = otgt[i]
		if e < 0 or alive[e] != 1 or not (can_see(sd, e) or e >= UMAX):
			_next(i)
			return
	elif o == MOVE or stance[i] == CEASE:
		e = -1
	elif (t + i) % 10 == 0:
		e = _seek(sd, px[i], py[i], 11.0 if stance[i] != STAND else 3.0, 0.0, t_kind[ty])
	tgt[i] = e
	if e >= 0:
		if gap(px[i], py[i], e) <= t_range[ty]:
			_halt(i)
			mode[i] = 2
			if cd[i] == 0:
				_strike(i, e, 1.0)
				loads[i] -= 1.0
				if loads[i] <= 0.0:
					phase[i] = 1
					work[i] = -1
		else:
			_fly(i, px[e], py[e])
	elif o == MOVE or o == AMOVE:
		if _fly(i, ox[i], oy[i]):
			_next(i)
	elif absf(px[i] - hx[i]) + absf(py[i] - hy[i]) > 1.0:
		_fly(i, hx[i], hy[i])
	else:
		mode[i] = 0
		_halt(i)

func _fly(i: int, tx: float, ty_: float) -> bool:
	var dx := tx - px[i]
	var dy := ty_ - py[i]
	var l := sqrt(dx * dx + dy * dy)
	var v := t_speed[type[i]] * tune[0]
	if l < 0.3:
		_halt(i)
		return true
	if l < v * 4.0:
		v = l * 0.25
	vx[i] += (dx / l * v - vx[i]) * 0.2
	vy[i] += (dy / l * v - vy[i]) * 0.2
	px[i] = clampf(px[i] + vx[i], 1.05, S - 1.05)
	py[i] = clampf(py[i] + vy[i], 1.05, S - 1.05)
	return false

# ---- porters and builders: they walk through everybody, so the economy never jams -----------
func _assign(i: int) -> bool:
	var sd := side[i]
	var crowd := PackedInt32Array()
	crowd.resize(stock.size())
	for j in n_units:
		if alive[j] == 1 and side[j] == sd and j != i and t_role[type[j]] == 1 and job[j] == GATHER and work[j] >= 0:
			crowd[work[j]] += 1
	var want := work[i]
	var bs := 1e9
	var bk := -1
	var bb := -1
	for b in range(UMAX, UMAX + n_builds):
		if alive[b] != 1 or side[b] != sd or done[b] < 1.0 or keys[type[b]] != "granary":
			continue
		for k in stock.size():
			if stock[k] <= 0.0:
				continue
			var s: Array = map.stores[k]
			var dx: float = s[0] - px[b]
			var dy: float = s[1] - py[b]
			var q := dx * dx + dy * dy
			if q > D.GRANARY_REACH * D.GRANARY_REACH:
				continue
			var ex: float = s[0] - px[i]
			var ey: float = s[1] - py[i]
			var v := sqrt(q) + maxi(0, crowd[k] - D.PER_STORE + 1) * 30.0 + 0.1 * sqrt(ex * ex + ey * ey)
			if k == want:
				v -= 500.0
			if v < bs:
				bs = v
				bk = k
				bb = b
	work[i] = bk
	otgt[i] = bb
	return bk >= 0

func _porter(i: int) -> void:
	mode[i] = 0
	var o := job[i]
	if o == MOVE or o == AMOVE:
		if _walk(i, ox[i], oy[i], okey[i], 0.3):
			_next(i)
	elif o == GATHER:
		_gather(i)
	elif o != IDLE:
		_next(i)
	if mode[i] == 1:
		_shift(i, vx[i], vy[i])
	else:
		_halt(i)

func _gather(i: int) -> void:
	var g := otgt[i]
	if g < 0 or alive[g] != 1 or side[g] != side[i] or work[i] < 0:
		_leave_store(i)
		if (t + i) % 20 == 0:
			_assign(i)
		return
	var k := work[i]
	match phase[i]:
		0:
			if stock[k] <= 0.0:
				if (t + i) % 20 == 0:
					work[i] = -1
					_assign(i)
				return
			var s: Array = map.stores[k]
			if maxf(absf(px[i] - s[0]), absf(py[i] - s[1])) < 2.5:
				phase[i] = 1
				at_store[k] += 1
				timer[i] = t + LOAD_TICKS
			else:
				_walk(i, clampf(px[i], s[0] - 2.0, s[0] + 2.0), clampf(py[i], s[1] - 2.0, s[1] + 2.0), S * S + emax + k, 0.05)
		1:
			if at_store[k] > D.PER_STORE and (t + i) % 2:     # more than six stand in each other's way
				timer[i] += 1
			if t >= timer[i]:
				var a := minf(LOAD, stock[k])
				stock[k] -= a
				loads[i] = a
				at_store[k] -= 1
				phase[i] = 2 if a > 0.0 else 0
		2:
			if gap(px[i], py[i], g) < 0.9:
				phase[i] = 3
				timer[i] = t + DROP_TICKS
			else:
				var h := t_rad[type[g]] + 0.6
				_walk(i, clampf(px[i], px[g] - h, px[g] + h), clampf(py[i], py[g] - h, py[g] + h), S * S + g, 0.05)
		3:
			if t >= timer[i]:
				var a := loads[i] * tune[2]
				koku[side[i]] += a
				earned[side[i]] += a
				loads[i] = 0.0
				phase[i] = 0
				if want_events:
					events.append([EV_COIN, i, side[i], px[i], py[i]])

func _builder(i: int) -> void:
	mode[i] = 0
	match job[i]:
		MOVE, AMOVE:
			if _walk(i, ox[i], oy[i], okey[i], 0.3):
				_next(i)
		WORK:
			var b := otgt[i]
			if b < 0 or alive[b] != 1 or side[b] != side[i] or (done[b] >= 1.0 and hp[b] >= t_hp[type[b]]):
				_next(i)
			elif gap(px[i], py[i], b) < 1.1:
				mode[i] = 2
				if not started[b]:
					_break_ground(b)
				hands[b] += 1
			else:
				var h := t_rad[type[b]] + 0.6
				_walk(i, clampf(px[i], px[b] - h, px[b] + h), clampf(py[i], py[b] - h, py[b] + h), S * S + b, 0.05)
		IDLE:
			pass
		_:
			_next(i)
	if mode[i] == 1:
		_shift(i, vx[i], vy[i])
	else:
		_halt(i)

func _break_ground(b: int) -> void:
	var z: int = ty_def[type[b]].size
	started[b] = 1
	path.set_block(bx[b], by[b], z, z, 2)
	for j in n_units:                          # whoever still stands there steps out
		if alive[j] == 1 and t_role[type[j]] != 3 and path.blk[int(py[j]) * S + int(px[j])]:
			var c := path.near_free(int(px[j]), int(py[j]))
			if c >= 0:
				px[j] = c % S + 0.5
				py[j] = c / S + 0.5

# ---- buildings ------------------------------------------------------------------------------
func _building(b: int) -> void:
	var ty := type[b]
	var sd := side[b]
	var d := ty_def[ty]
	var full := t_hp[ty]
	var h := hands[b]
	hands[b] = 0
	if done[b] < 1.0:
		if h > 0:
			var r: float = (1.0 + 0.6 * (h - 1)) / (d.time * HZ)
			var pay := t_cost[ty] * (1.0 - D.DOWN) * r
			if koku[sd] >= pay:
				koku[sd] -= pay
				loads[b] += pay
				done[b] += r
				hp[b] = minf(full, hp[b] + full * 0.9 * r)
				if done[b] >= 1.0:
					done[b] = 1.0
					_count(sd)
					if want_events:
						events.append([EV_DONE, b, sd, px[b], py[b]])
					for k in int(d.get("porters", 0)):
						_out(b, tid["porter"])
		return
	if h > 0 and hp[b] < full:                 # repairs cost a third of the price for the whole building
		var r := minf(full - hp[b], h * 2.0)
		var pay := t_cost[ty] * 0.33 * r / full
		if koku[sd] >= pay:
			koku[sd] -= pay
			hp[b] += r
	if (t + b) % (40 if multi else 10) == 0:
		_look(sd, int(px[b]), int(py[b]), t_sight[ty], 4)
	if queue[b].size():
		var u: int = queue[b][0]
		if pop[sd] + t_pop[u] <= places and (not multi or count[sd] < most):
			made[b] += (1.0 if fire[sd] >= 0 else 0.5) / (ty_def[u].time * HZ)
			if made[b] >= 1.0 and _out(b, u) >= 0:
				queue[b].pop_front()
				made[b] = 0.0
				pop[sd] += t_pop[u]
				count[sd] += 1
	if t_kind[ty] < 0:
		return
	if cd[b] > 0:
		cd[b] -= 1
	var e := tgt[b]
	if e >= 0 and (alive[e] != 1 or not can_see(sd, e) or gap(px[b], py[b], e) > t_range[ty] + t_rad[ty]):
		e = -1
	if e < 0 and (t + b) % 5 == 0:
		e = _seek(sd, px[b], py[b], t_range[ty] + t_rad[ty], 0.0, t_kind[ty])
		if e >= UMAX:
			e = -1
	tgt[b] = e
	if e >= 0 and cd[b] == 0:
		_strike(b, e, 1.0)
		if fire[sd] < 0:
			cd[b] = cd[b] * 3 / 2

func _out(b: int, u: int) -> int:               # a finished squad steps out on the side of the rally point
	var best := -1
	var bd := 1e18
	var gx := hx[b]
	var gy := hy[b]
	var rally := absf(gx - px[b]) > t_rad[type[b]] or absf(gy - py[b]) > t_rad[type[b]]
	if not rally:
		gx = S * 0.5 if multi else map.starts[1 - side[b]][0]
		gy = S * 0.5 if multi else map.starts[1 - side[b]][1]
	for c in _seeds(S * S + b):
		var dx := c % S + 0.5 - gx
		var dy := c / S + 0.5 - gy
		var q := dx * dx + dy * dy
		if q < bd:
			bd = q
			best = c
	if best < 0:
		return -1
	var i := spawn(side[b], u, best % S + 0.5, best / S + 0.5)
	if i < 0:
		return -1
	if t_role[u] == 1:
		job[i] = GATHER
		work[i] = work[b] if work[b] < stock.size() else -1
		_assign(i)
	elif rally:
		_group([i], AMOVE if t_role[u] == 0 else MOVE, gx, gy, false)
	else:
		var dx := best % S + 0.5 - px[b]
		var dy := best / S + 0.5 - py[b]
		_group([i], MOVE, px[i] + dx * 0.8 + rand(5) - 2, py[i] + dy * 0.8 + rand(5) - 2, false)
	return i

# ---- villages and the mandate ---------------------------------------------------------------
func _villages() -> void:
	var r2 := D.VILLAGE_RADIUS * D.VILLAGE_RADIUS
	var n := PackedInt32Array()
	n.resize(sides)
	var c := PackedInt32Array()
	c.resize(sides)
	for v in vil_owner.size():
		var p: Array = map.villages[v]
		var gx := int(p[0]) >> 2
		var gy := int(p[1]) >> 2
		c.fill(0)
		for cy in range(maxi(0, gy - 2), mini(G, gy + 3)):
			for cx in range(maxi(0, gx - 2), mini(G, gx + 3)):
				var cell := cy * G + cx
				var here := occ[cell]
				while here:
					var j := head[cell] if here & 1 else -1
					while j >= 0:
						if t_role[type[j]] == 0 and alive[j] == 1 and (px[j] - p[0]) * (px[j] - p[0]) + (py[j] - p[1]) * (py[j] - p[1]) < r2:
							c[side[j]] += 1
						j = nxt[j]
					here >>= 1
					cell += GG
		# one team alone takes the village, for whoever of it has the most squads there
		var who := -1
		var all := 0
		var alone := true
		for k in sides:
			if c[k] == 0:
				continue
			all += c[k]
			if who < 0:
				who = k
			elif foes(who, k):
				alone = false
			elif c[k] > c[who]:
				who = k
		if not alone:
			who = -1
		if who >= 0 and (vil_owner[v] < 0 or foes(vil_owner[v], who)):
			if vil_by[v] < 0 or foes(vil_by[v], who):
				vil_prog[v] = 0.0
			vil_by[v] = who
			vil_prog[v] += 0.25 * (1.0 + 0.25 * mini(3, all - 1))
			if vil_prog[v] >= D.VILLAGE_TAKE:
				vil_owner[v] = who
				vil_prog[v] = 0.0
				if want_events:
					events.append([EV_VILLAGE, v, who, p[0], p[1]])
		elif who >= 0 or all == 0:
			vil_prog[v] = maxf(0.0, vil_prog[v] - 0.25)
		if vil_owner[v] >= 0:
			n[vil_owner[v]] += 1
			if t % 10 == 0:                     # an own village sees its surroundings
				_look(vil_owner[v], int(p[0]), int(p[1]), 7)
	for k in sides:
		villages[k] = n[k]
		if out[k]:
			continue
		var a: float = (n[k] * D.VILLAGE_PER_MIN + D.KEEP_PER_MIN) / 240.0 * tune[2]
		koku[k] += a
		earned[k] += a
	for tm in teams:                          # the mandate belongs to the team
		if held(tm) >= need:
			mandate[tm] += 5
			if mandate[tm] >= int(D.MANDATE_SEC * HZ) and winner < 0 and not no_win:
				winner = tm
				how = "villages"

func held(tm: int) -> int:                 # villages of a team
	var n := 0
	for k in sides:
		if team[k] == tm:
			n += villages[k]
	return n

# ---- the fingerprint of the state -----------------------------------------------------------
func fingerprint() -> String:
	var h := 1469598103934665603
	for a in [px, py, hp, loads, done, made, koku, honour, stock, vil_prog]:
		for v in a.to_byte_array().to_int64_array():
			h = (h ^ v) * 1099511628211
	for a in [type, side, cd, tgt, job, otgt, phase, mandate, vil_owner]:
		for v in a:
			h = (h ^ v) * 1099511628211
	h = (h ^ rng) * 1099511628211
	h = (h ^ t) * 1099511628211
	if multi:
		for k in sides:
			for v in [army[k], team[k], out[k], ready[k], pop[k], fire[k], villages[k], keep[k], int(earned[k] * 16.0)]:
				h = (h ^ v) * 1099511628211
	var top := (h & 0x7FFFFFFFFFFFFFFF) >> 32
	return "%08x%08x" % [top if h >= 0 else top + 0x80000000, h & 0xFFFFFFFF]
