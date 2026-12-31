extends SceneTree
# The rules for more than two sides:  godot --headless --path . --script res://tests/teams.gd -- <what>
#   rules          who is friend and foe, dropping out, villages of a team, orders from outside, the maps
#   play <seed> <teams like 0,0,1,1> <levels like 2,2,2,2> <minutes> [quiet]     computer sides against each other, with the time of a step
const Sim = preload("res://rules/sim.gd")
const Map = preload("res://rules/map.gd")
const D = preload("res://rules/data.gd")
const General = preload("res://bot/general.gd")
var bad := 0

func check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "WRONG ") + what)
	bad += int(not ok)

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a[0] == "play":
		play(int(a[1]), numbers(a[2]), numbers(a[3]), int(a[4]), a.size() > 5)
	else:
		rules()
	quit(1 if bad else 0)

func numbers(s: String) -> Array:
	return Array(s.split(",")).map(func(x: String) -> int: return int(x))

static func new_sim(seed_: int, teams: Array) -> Sim:
	return Sim.new(seed_, range(teams.size()).map(func(k: int) -> int: return k % 2), Map.land(Map.seats(teams)), true, teams)

func play(seed_: int, teams: Array, levels: Array, minutes: int, quiet: bool) -> void:
	var s := new_sim(seed_, teams)
	s.want_events = true
	var g: Array = []
	for k in teams.size():
		g.append(General.new(s, k, levels[k], seed_))
	var us := PackedInt32Array()
	var th := PackedInt32Array()
	while s.winner < 0 and s.t < minutes * 1200:
		var a := Time.get_ticks_usec()
		for x: General in g:
			x.think()
		var b := Time.get_ticks_usec()
		s.step()
		us.append(Time.get_ticks_usec() - b)
		th.append(b - a)
		s.events.clear()
		if s.t % 6000 == 0 or s.winner >= 0:
			var line := "%2d min  step %s  thinking %s  units %d  buildings %d  hash %s" % [s.t / 1200, times(us), times(th), Array(s.count).reduce(func(p: int, q: int) -> int: return p + q, 0), Array(s.alive.slice(Sim.UMAX)).count(1), s.fingerprint()]
			print(line)
			us.clear()
			th.clear()
			if not quiet:
				for k in s.sides:
					print("     side %d team %d %s: places %d/%d units %d/%d koku %d earned %d worth %d villages %d attacks %d %s%s" % [k, s.team[k], ["ja", "dy"][s.army[k]], s.pop[k], s.places, s.count[k], s.most, s.koku[k], s.earned[k], s.army_value(k), s.villages[k], g[k].attacks, g[k].state, "  OUT at %d" % (s.out[k] / 20) if s.out[k] else ""])
	print("END winner %d %s after %d s, mandate %s, hash %s" % [s.winner, s.how, s.t / 20, s.mandate, s.fingerprint()])

static func times(v: PackedInt32Array) -> String:
	var sum := 0
	for x in v:
		sum += x
	var w := v.duplicate()
	w.sort()
	return "%.2f ms (99%% %.1f, worst %.1f)" % [sum / 1000.0 / maxi(1, v.size()), w[int(w.size() * 0.99)] / 1000.0, w[-1] / 1000.0]

func rules() -> void:
	# the maps: everything can be reached, the same land for everybody
	for n in range(2, 9):
		var m := Map.land(range(n))
		var s := Sim.new(1, range(n).map(func(_k: int) -> int: return 0), m, true, range(n))
		var f := s.path.want(1, PackedInt32Array([s.path.near_free(int(m.starts[0][0]) + 4, int(m.starts[0][1]) + 4)]), 0)
		while not f.done:
			f.wanted = true
			s.path.step(5000)
		var lost := 0
		var way: Array = []
		for l in [m.starts, m.stores, m.villages]:
			for p in l:
				var c := s.path.near_free(int(p[0]), int(p[1]))
				lost += int(c < 0 or f.dist[c] >= 0x3FFFFFFF)
		for k in n:                               # from every base to the middle
			var q := s.path.want(100 + k, PackedInt32Array([s.path.near_free(int(m.villages[0][0]), int(m.villages[0][1]))]), 0)
			while not q.done:
				q.wanted = true
				s.path.step(5000)
			var out := Vector2(m.villages[0][0] - m.starts[k][0], m.villages[0][1] - m.starts[k][1]).normalized() * 5.0      # in front of the keep
			way.append(q.dist[s.path.near_free(int(m.starts[k][0] + out.x), int(m.starts[k][1] + out.y))] / 10)
		check(lost == 0 and way.max() - way.min() <= 12 and m.stores.size() == n * 3, "map for %d: size %d, villages %d, needed %d, way to the middle %s" % [n, s.S, m.villages.size(), s.need, way])
	check(Map.seats([0, 1, 0, 1]) == [0, 2, 1, 3], "allies sit beside each other")

	# four sides, two teams
	var s := new_sim(5, [0, 1, 0, 1])
	check(not s.foes(0, 2) and s.foes(0, 1) and s.foes(2, 3), "teams decide who is a foe")
	var mid: float = s.S * 0.5
	var a := s.spawn(0, Sim.tid["ja_spear"], mid - 3, mid + 12)
	var b := s.spawn(2, Sim.tid["ja_spear"], mid - 2, mid + 12)
	var x := s.spawn(1, Sim.tid["dy_spear"], mid + 3, mid + 12)
	check(not s.order_from(0, "x") and not s.order_from(0, [1, 2]) and not s.order_from(9, [2, [a], 100, 100, -1, 0]) and not s.order_from(0, [Sim.O_TUNE, [], 400, 0, 1, 0]) and not s.order_from(0, [2, [a, "b"], 100, 100, -1, 0]) and not s.order_from(0, [2, [a], 1.5, 100, -1, 0]), "wrong orders are refused")
	check(s.order_from(0, [Sim.O_MOVE, [a, x, 99999, -7], -900000, 1 << 40, -5, 7]), "strange numbers are cut to size")
	s.step()
	check(s.job[a] == Sim.MOVE and s.job[x] == Sim.IDLE, "nobody commands foreign troops")
	s.order(0, [Sim.O_ATTACK, [a], 0, 0, b, 0])
	s.step()
	check(s.job[a] != Sim.ATTACK, "no attack on an ally")
	s.order(0, [Sim.O_AMOVE, [a], int(mid * 100) - 300, int(mid * 100) + 1200, -1, 0])
	for q in 600:
		s.step()
	check(s.hp[b] > 0.0 and (s.hp[x] < Sim.t_hp[s.type[x]] or s.alive[x] != 1), "allies fight side by side")
	check(s.can_see(2, a) and s.seen[0][int(s.py[b]) * s.S + int(s.px[b])] > 0, "allies share what they see")

	# a village belongs to who stands there, and counts for the team
	s = new_sim(6, [0, 1, 0, 1])
	s.need = 2
	var v0: Array = s.map.villages[1]
	var v1: Array = s.map.villages[3]
	s.spawn(0, Sim.tid["ja_spear"], v0[0], v0[1])
	s.spawn(2, Sim.tid["ja_spear"], v1[0], v1[1])
	s.spawn(2, Sim.tid["ja_spear"], v1[0] + 1, v1[1])
	s.spawn(0, Sim.tid["ja_spear"], v1[0] - 1, v1[1])
	for q in 620:
		s.step()
	check(s.vil_owner[1] == 0 and s.vil_owner[3] == 2 and s.held(0) == 2 and s.mandate[0] > 0 and s.mandate[1] == 0, "villages of a team count together: owners %s, mandate %s" % [s.vil_owner, s.mandate])

	# dropping out
	s.order(1, [Sim.O_SURRENDER, [], 0, 0, -1, 0])
	s.step()
	check(s.out[1] > 0 and s.winner < 0 and s.count[3] > 0, "a side gives up, its ally plays on")
	s.step()
	check(s.count[1] == 0 and s.keep[1] >= 0 and s.alive[s.keep[1]] != 1 and not s.order_from(1, [Sim.O_STOP, [], 0, 0, -1, 0]), "what it had is gone, it gives no more orders")
	s._hurt(s.keep[3], 1e6, 0)
	check(s.winner == 0 and s.how == "keep", "the last team wins with the fall of the last keep")

	# the same orders give the same match, also with computer sides
	var h: Array = []
	for turn in 2:
		s = new_sim(7, [0, 0, 1, 1])
		var g := range(4).map(func(k: int) -> General: return General.new(s, k, 3, 7))
		for q in 2400:
			for y: General in g:
				y.think()
			s.step()
		h.append(s.fingerprint() + str(g.map(func(y: General) -> int: return y.mind())))
	check(h[0] == h[1], "twice the same match: " + h[0])
	print("ALL RIGHT" if bad == 0 else "%d WRONG" % bad)
