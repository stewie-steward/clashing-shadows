extends RefCounted
const Sim = preload("res://rules/sim.gd")
const Map = preload("res://rules/map.gd")
const D = preload("res://rules/data.gd")
const General = preload("res://bot/general.gd")

static func army(s: Sim, sd: int, list: Dictionary, x: float, y: float, space := 1.8) -> Array:
	var ids: Array = []
	var k := 0
	for u in list:
		for q in int(list[u]):
			ids.append(s.spawn(sd, Sim.tid[u], x + (k % 8 - 3.5) * space, y + (k / 8) * space))
			k += 1
	return ids

# Two full sides (100 places each, porters and builders) march across the real map and fight, with new orders every four seconds.
static func bench(steps := 2400) -> String:
	var s := Sim.new(7, [0, 1], Map.valley())
	s.no_win = true
	s.want_events = true
	var ids := [[], []]
	for k in 2:
		var u: Array = D.ARMIES[k].units
		var p: Array = s.map.starts[k]
		ids[k] = army(s, k, {u[0]: 22, u[1]: 14, u[2]: 9, u[3]: 8, u[4]: 4, u[5]: 3, u[6]: 1, u[7]: 1}, p[0] + (8 if k == 0 else -8), p[1] + (-22 if k == 0 else 10))
		for q in 18:
			s.spawn(k, Sim.tid["porter"], p[0] + q % 6, p[1] + (6 if k == 0 else -6))
		for z in 12:
			var c := s.path.near_free(int(p[0]) + (z % 4) * 6 - 10, int(p[1]) + (z / 4) * 6 - 6)
			var b := s.add_building(k, Sim.tid[["granary", "dojo", "yard", "gun"][z % 4]], c % 160, c / 160, false)
			s.loads[b] = 100.0
	var us := PackedInt32Array()
	var orders := 0
	for t in steps:
		for k in 2:
			if s.t % 80 == k * 40:
				for part in 4:                    # four groups, each somewhere else
					var g: Array = []
					for q in range(part, ids[k].size(), 4):
						g.append(ids[k][q])
					var v: Array = s.map.villages[(part + s.t / 400 + k) % 5]
					s.order(k, [Sim.O_AMOVE, g, int(v[0] * 100) + part * 150, int(v[1] * 100), -1, 0])
					orders += 1
		var a := Time.get_ticks_usec()
		s.step()
		us.append(Time.get_ticks_usec() - a)
		s.events.clear()
	var n := 0
	for i in s.n_units:
		if s.alive[i] == 1:
			n += 1
	var sum := 0
	for v in us:
		sum += v
	us.sort()
	return "%d steps, %d squads left, %d group orders: average %.2f ms, 99%% below %.2f ms, worst %.2f ms\nhash %s" % [steps, n, orders, sum / 1000.0 / steps, us[int(steps * 0.99)] / 1000.0, us[steps - 1] / 1000.0, s.fingerprint()]

# 40 squads of one side through a passage of three tiles, half of them in each direction.
static func bridge(kinds: Array, trace := false) -> Dictionary:
	var s := Sim.new(3, [0, 0], Map.field(3), false)
	var ids := [[], []]
	for q in 40:
		var left := q % 2 == 0
		var row := q / 2
		ids[0 if left else 1].append(s.spawn(0, Sim.tid[kinds[row % kinds.size()]], (58.0 if left else 102.0) + (row % 5) * 1.8 - 3.6, 77.0 + (row / 5) * 1.8))
	s.order(0, [Sim.O_MOVE, ids[0], 10400, 8150, -1, 0])
	s.order(0, [Sim.O_MOVE, ids[1], 5600, 8150, -1, 0])
	var first := 0
	var last := 0
	var turns := 0                        # sharp turns while walking: trembling
	var idle_moves := 0.0
	var walked := 0
	var ox := PackedFloat64Array()
	var oy := PackedFloat64Array()
	var px := s.px.duplicate()
	var py := s.py.duplicate()
	ox.resize(40)
	oy.resize(40)
	var arrived := {}
	var waits := 0
	for t in 2400:
		s.step()
		for i in 40:
			var dx := s.px[i] - px[i]
			var dy := s.py[i] - py[i]
			var l := sqrt(dx * dx + dy * dy)
			var p := sqrt(ox[i] * ox[i] + oy[i] * oy[i])
			if s.job[i] == Sim.MOVE:
				walked += 1
				if l < s.t_speed[s.type[i]] * 0.3 and t > 15:
					waits += 1
				if l > 0.02 and p > 0.02 and (dx * ox[i] + dy * oy[i]) / (l * p) < 0.0:
					turns += 1
			elif not arrived.has(i):
				arrived[i] = t
				last = t
				if first == 0:
					first = t
			elif t > last + 40:
				idle_moves = maxf(idle_moves, l)
			ox[i] = dx
			oy[i] = dy
			px[i] = s.px[i]
			py[i] = s.py[i]
		if arrived.size() == 40 and t > last + 200:
			break
	var wrong := 0
	for i in 40:
		if (i % 2 == 0) != (s.px[i] > 90.0):
			wrong += 1
	return {"arrived": arrived.size(), "wrong side": wrong, "first": first / 20.0, "last": last / 20.0, "alone": 46.0 / (s.t_speed[Sim.tid[kinds[0]]] * 20.0), "standing still %": 100.0 * waits / walked, "sharp turns %": 100.0 * turns / walked, "moving after arrival": idle_moves}

# Two computer generals play a whole match. trace: seconds between two lines about the state.
static func play(seed_: int, armies: Array, levels: Array, ops := ["", ""], limit := 1800, trace := 0, map := {}) -> Dictionary:
	var s := Sim.new(seed_, armies, Map.valley() if map.is_empty() else map)
	var g := [General.new(s, 0, levels[0], seed_, ops[0]), General.new(s, 1, levels[1], seed_, ops[1])]
	while s.winner < 0 and s.t < limit * 20:
		if s.t & 1:                               # nobody always thinks first
			g[0].think()
			g[1].think()
		else:
			g[1].think()
			g[0].think()
		s.step()
		if trace and s.t % (trace * 20) == 0:
			var line := "%5d s" % (s.t / 20)
			for k in 2:
				var n := {}
				for i in s.n_units:
					if s.alive[i] == 1 and s.side[i] == k:
						var r: String = Sim.ty_def[s.type[i]].role
						n[r] = n.get(r, 0) + 1
				var units := ""
				for r in ["porter", "builder", "spear", "archer", "gunner", "elite", "rider", "wagon", "cannon", "flyer"]:
					if n.has(r):
						units += "%s%d " % [r.substr(0, 2), n[r]]
				line += " | %s %s koku %d earned %d worth %d lost %d vil %d fire %d %s %s" % [g[k].name_.substr(0, 4), g[k].state, s.koku[k], s.earned[k], s.army_value(k), s.lost_value[k], s.villages[k], s.fire[k], units, " ".join(s.have[k].keys().map(func(b: String) -> String: return b.substr(0, 2) + str(s.have[k][b])))]
			print(line)
	return {"seed": seed_, "winner": s.winner, "how": s.how, "sec": s.t / 20, "ops": [g[0].name_, g[1].name_], "first": [g[0].first_out / 20, g[1].first_out / 20], "attacks": [g[0].attacks, g[1].attacks],
		"earned": [int(s.earned[0]), int(s.earned[1])], "hash": s.fingerprint(), "sim": s, "generals": g}

# Squads for the same money on both sides of an open field. Result: what is left of the first minus what is left of the second, -1 to 1.
static func duel(a: String, b: String, money := 2100.0) -> float:
	var sum := 0.0
	for turn in 2:                                # once from each side
		var s := Sim.new(3 + turn, [0 if (b if turn else a).begins_with("ja") else 1, 0 if (a if turn else b).begins_with("ja") else 1], Map.field(150))
		s.no_win = true
		var ids := [[], []]
		var worth := [0.0, 0.0]
		for k in 2:
			var ty: int = Sim.tid[a if k == turn else b]
			var n := maxi(1, int(money / Sim.t_cost[ty] + 0.5))
			for q in n:
				ids[k].append(s.spawn(k, ty, (62.0 if k == 0 else 98.0) + (q / 6) * (-2.0 if k == 0 else 2.0), 80.0 + (q % 6 - minf(5, n - 1) * 0.5) * 2.0))
			worth[k] = n * Sim.t_cost[ty]
			for q in 2:                               # home for flyers
				s.add_building(k, Sim.tid["sky"], 40 if k == 0 else 115, 70 + q * 12, true)
			s.seen[k].fill(1 << 20)
			s.order(k, [Sim.O_AMOVE, ids[k], 9600 if k == 0 else 6400, 8000, -1, 0])
		for t in 2400:
			s.step()
			if s.army_value(0) < 1.0 or s.army_value(1) < 1.0:
				break
		var l := [s.army_value(0) / worth[0], s.army_value(1) / worth[1]]
		sum += l[turn] - l[1 - turn]
	return sum * 0.5

static func duel_table(armies := [0, 1]) -> String:
	var names: Array = []
	for k in armies:
		for u in D.ARMIES[k].units:
			if not names.has(u):
				names.append(u)
	var out := "%-11s" % "row wins +"
	for n in names:
		out += "%5s" % (n.substr(0, 1) + n.substr(3, 3))
	var v := {}
	for i in names.size():
		for j in range(i + 1, names.size()):
			var r := duel(names[i], names[j])
			v[i * 100 + j] = r
			v[j * 100 + i] = -r
	for i in names.size():
		out += "\n%-11s" % names[i]
		var wins := 0
		var losses := 0
		for j in names.size():
			if i == j:
				out += "    ."
				continue
			var r: float = v[i * 100 + j]
			out += "%5d" % int(round(r * 100))
			wins += int(r > 0.25)
			losses += int(r < -0.25)
		out += "   won %d lost %d" % [wins, losses]
	return out
