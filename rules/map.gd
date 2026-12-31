extends RefCounted
# The map for two: 160 x 160 tiles, the second half is the first turned by 180 degrees. More players: land() below.
const S := 160
enum { GRASS, FOREST, ROCK, WATER, ROAD, FIELD, BRIDGE }

static func blocked(t: int) -> bool:
	return t == FOREST or t == ROCK or t == WATER

static func _disc(ter: PackedByteArray, cx: float, cy: float, r: float, t: int, over := true) -> void:
	for m in 2:
		if m == 1:
			cx = S - 1 - cx
			cy = S - 1 - cy
		for y in range(maxi(1, int(cy - r)), mini(S - 1, int(cy + r) + 2)):
			for x in range(maxi(1, int(cx - r)), mini(S - 1, int(cx + r) + 2)):
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
					if over or ter[y * S + x] == GRASS:
						ter[y * S + x] = t

static func _line(ter: PackedByteArray, pts: Array, r: float, t: int, over := true) -> void:
	for k in range(pts.size() - 1):
		var ax: float = pts[k][0]
		var ay: float = pts[k][1]
		var bx: float = pts[k + 1][0]
		var by: float = pts[k + 1][1]
		var l := sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
		var n := int(l * 2.0) + 1
		for i in n + 1:
			var f := float(i) / n
			_disc(ter, ax + (bx - ax) * f, ay + (by - ay) * f, r, t, over)

static func valley() -> Dictionary:
	var ter := PackedByteArray()
	ter.resize(S * S)
	# woods and rocks of one half, the other half follows by symmetry
	for f in [[8, 104, 6], [14, 98, 5], [12, 146, 5], [46, 150, 6], [55, 152, 4], [70, 140, 5], [74, 146, 4], [48, 108, 5], [44, 104, 4], [18, 84, 5], [10, 70, 6], [22, 62, 4], [30, 56, 3.5],
			[68, 92, 4], [72, 96, 3], [94, 140, 5], [100, 146, 6], [104, 134, 3.5], [118, 150, 6], [130, 146, 4], [8, 44, 5], [14, 36, 4], [54, 74, 4], [58, 70, 3], [96, 112, 4.5], [90, 108, 3], [8, 20, 4], [66, 120, 3], [38, 94, 2.5], [146, 152, 5]]:
		_disc(ter, f[0], f[1], f[2], FOREST)
	for f in [[46, 124, 2.5], [48, 128, 2], [28, 108, 2], [78, 112, 2.5], [26, 74, 2.5], [110, 122, 2.5], [44, 62, 2], [66, 104, 1.6], [88, 150, 2.5]]:
		_disc(ter, f[0], f[1], f[2], ROCK)
	# the river runs across the way between the two bases
	_line(ter, [[0, 6], [16, 12], [28, 28], [40, 34], [48, 48], [60, 56], [66, 66], [79.5, 79.5]], 2.6, WATER)
	_disc(ter, 79.5, 79.5, 9.5, GRASS)
	# bridges: a wide one at the edge, a narrow one of three tiles nearer to the middle
	for b in [[23, 21, 5], [48, 48, 3]]:
		var w := int(b[2]) / 2
		for d in range(-9, 10):
			for k in range(-w, w + 1):
				for q in 2:
					var x := int(b[0]) + d + k
					var y := int(b[1]) - d + k + q
					if x < 1 or y < 1 or x >= S - 1 or y >= S - 1:
						continue
					for m in 2:
						var c := y * S + x if m == 0 else (S - 1 - y) * S + S - 1 - x
						if ter[c] == WATER or ter[c] == BRIDGE:
							ter[c] = BRIDGE
						elif blocked(ter[c]):
							ter[c] = GRASS
	# roads and rice fields are only for the eye
	for road in [[[33, 126], [52, 108], [60, 98], [79.5, 79.5]], [[33, 126], [38, 100], [38, 78], [48, 50]], [[33, 126], [58, 130], [84, 124], [110, 112]]]:
		var clear := ter.duplicate()
		_line(clear, road, 2.4, ROAD)
		for c in S * S:
			if clear[c] == ROAD and (ter[c] == FOREST or ter[c] == ROCK):
				ter[c] = GRASS
		_line(ter, road, 1.1, ROAD, false)
	for f in [[34, 74, 4], [42, 82, 4], [80, 120, 4], [88, 128, 4], [76, 84, 3.5], [22, 120, 3]]:
		_disc(ter, f[0], f[1], f[2], FIELD, false)
	for i in S:
		for c in [i, (S - 1) * S + i, i * S, i * S + S - 1]:
			ter[c] = ROCK
	var m := {"ter": ter, "starts": [], "stores": [], "villages": []}
	for k in 2:
		var f := func(x: float, y: float) -> Array: return [x, y] if k == 0 else [S - 1 - x, S - 1 - y]
		m.starts.append(f.call(33, 126))
		for s in [[21, 133, 12000], [58, 140, 12000], [60, 102, 8000]]:
			var p: Array = f.call(s[0], s[1])
			m.stores.append([p[0], p[1], s[2]])
	for v in [[79.5, 79.5], [38, 78], [121, 81], [84, 124], [75, 35]]:
		m.villages.append(v)
	for a in [m.starts, m.stores, m.villages]:      # room around everything that matters
		for p in a:
			var r := 13.0 if a == m.starts else 7.0
			for y in range(maxi(1, int(p[1] - r)), mini(S - 1, int(p[1] + r) + 1)):
				for x in range(maxi(1, int(p[0] - r)), mini(S - 1, int(p[0] + r) + 1)):
					if (x - p[0]) * (x - p[0]) + (y - p[1]) * (y - p[1]) <= r * r and blocked(ter[y * S + x]):
						ter[y * S + x] = GRASS
	m.ter = ter
	return m

# An empty field for duels and tests. gap > 0: a wall with one passage of that width in the middle.
static func field(gap := 0) -> Dictionary:
	var ter := PackedByteArray()
	ter.resize(S * S)
	for i in S:
		for c in [i, (S - 1) * S + i, i * S, i * S + S - 1]:
			ter[c] = ROCK
	if gap > 0:
		for y in S:
			for x in range(76, 84):
				if y < 80 or y >= 80 + gap:
					ter[y * S + x] = WATER
				else:
					ter[y * S + x] = BRIDGE
	return {"ter": ter, "starts": [[14, 145], [145, 14]], "stores": [], "villages": []}

# ---- a match with others: three to eight bases on a ring ---------------------------------------
# Every base has the same piece of land, turned by an equal angle, so nobody has the better place. The turns are written
# down as numbers, because a sine is not the same on every machine.
const RING := {
	3: [[0.000000000, 1.000000000], [-0.866025404, -0.500000000], [0.866025404, -0.500000000]],
	4: [[0.707106781, 0.707106781], [-0.707106781, 0.707106781], [-0.707106781, -0.707106781], [0.707106781, -0.707106781]],
	5: [[0.000000000, 1.000000000], [-0.951056516, 0.309016994], [-0.587785252, -0.809016994], [0.587785252, -0.809016994], [0.951056516, 0.309016994]],
	6: [[1.000000000, 0.000000000], [0.500000000, 0.866025404], [-0.500000000, 0.866025404], [-1.000000000, 0.000000000], [-0.500000000, -0.866025404], [0.500000000, -0.866025404]],
	7: [[0.000000000, 1.000000000], [-0.781831482, 0.623489802], [-0.974927912, -0.222520934], [-0.433883739, -0.900968868], [0.433883739, -0.900968868], [0.974927912, -0.222520934], [0.781831482, 0.623489802]],
	8: [[0.923879533, 0.382683432], [0.382683432, 0.923879533], [-0.382683432, 0.923879533], [-0.923879533, 0.382683432], [-0.923879533, -0.382683432], [-0.382683432, -0.923879533], [0.382683432, -0.923879533], [0.923879533, -0.382683432]],
}
const EDGE := [0, 0, 160, 160, 168, 184, 200, 216, 216]        # size of the map by the number of players
const FAR := [0, 0, 0, 58, 72, 72, 80, 88, 94]                 # from the middle to the bases

# seats: the side on each place of the ring, allies next to each other
static func land(seats: Array) -> Dictionary:
	var n := seats.size()
	if n < 3:
		return valley()
	var z: int = EDGE[n]
	var c := (z - 1) * 0.5
	var far: float = FAR[n]
	var ter := PackedByteArray()
	ter.resize(z * z)
	var m := {"size": z, "need": n + 1, "ter": ter, "starts": [], "stores": [], "villages": [[c, c]]}
	m.starts.resize(n)
	m.stores.resize(n * 3)
	for y in z:                                # woods all around the ring
		for x in z:
			if (x - c) * (x - c) + (y - c) * (y - c) > (far + 21.0) * (far + 21.0):
				ter[y * z + x] = FOREST
	var roads: Array = []
	for k in n:
		var a: Array = RING[n][k]
		var b: Array = RING[n][(k + 1) % n]
		var l := sqrt((a[0] + b[0]) * (a[0] + b[0]) + (a[1] + b[1]) * (a[1] + b[1]))
		var h := [(a[0] + b[0]) / l, (a[1] + b[1]) / l]     # half way to the next base
		# along: from the middle towards d, aside: to the left of that way
		var at := func(d: Array, along: float, aside: float) -> Array: return [c + d[0] * along - d[1] * aside, c + d[1] * along + d[0] * aside]
		var s: int = seats[k]
		m.starts[s] = at.call(a, far, 0.0)
		m.stores[s * 3] = at.call(a, far + 11.0, -8.0) + [12000]
		m.stores[s * 3 + 1] = at.call(a, far - 9.0, 22.0) + [12000]
		m.stores[s * 3 + 2] = at.call(a, far - 34.0, -3.0) + [8000]
		var mid: float = maxf(l * 0.5 * far, far * 0.45 + 14.0)      # how far out the line between two bases runs
		m.villages.append(at.call(h, far * 0.45, 0.0))
		m.villages.append(at.call(h, mid + 4.0, 0.0))
		for f in [[a, far - 20.0, -17.0, 5.0, FOREST], [a, far - 25.0, 13.0, 3.5, FOREST], [a, far - 21.0, 16.5, 2.0, ROCK], [a, far * 0.32, 4.5, 2.6, ROCK], [a, far + 4.0, -20.0, 3.5, FOREST],
				[h, far * 0.70, 5.0, 4.5, FOREST], [h, far * 0.70, -6.0, 3.0, FOREST], [h, far * 0.63, -8.0, 2.0, ROCK], [h, far * 0.24, 0.0, 3.4, WATER], [h, mid + 17.0, 0.0, 6.0, FOREST], [h, mid + 13.0, -8.0, 2.5, ROCK], [h, far * 0.84, 0.0, 2.0, ROCK]]:
			var p: Array = at.call(f[0], f[1], f[2])
			_round(ter, z, p[0], p[1], f[3], f[4])
		for f in [[a, far - 12.0, -9.0, 4.0], [h, mid - 6.0, 9.0, 4.0], [h, far * 0.45, 8.0, 3.5]]:
			var p: Array = at.call(f[0], f[1], f[2])
			_round(ter, z, p[0], p[1], f[3], FIELD, false)
		roads.append([m.starts[s], at.call(a, far * 0.5, -1.5), [c, c]])
		roads.append([m.starts[s], at.call(h, mid + 4.0, 0.0)])
		roads.append([at.call(h, mid + 4.0, 0.0), at.call(RING[n][(k + 1) % n], far, 0.0)])
	for w in roads:
		for k in w.size() - 1:
			var dx: float = w[k + 1][0] - w[k][0]
			var dy: float = w[k + 1][1] - w[k][1]
			var steps := int(sqrt(dx * dx + dy * dy) * 2.0) + 1
			for q in steps + 1:
				var x: float = w[k][0] + dx * q / steps
				var y: float = w[k][1] + dy * q / steps
				_round(ter, z, x, y, 2.2, GRASS, true, true)
				_round(ter, z, x, y, 1.1, ROAD, false)
	for a in [m.starts, m.stores, m.villages]:      # room around everything that matters
		for p in a:
			_round(ter, z, p[0], p[1], 13.0 if a == m.starts else 7.0, GRASS, true, true)
	for i in z:
		for q in [i, (z - 1) * z + i, i * z, i * z + z - 1]:
			ter[q] = ROCK
	m.ter = ter
	return m

# over: also where something else is than grass. open: only what blocks the way
static func _round(ter: PackedByteArray, z: int, cx: float, cy: float, r: float, t: int, over := true, open := false) -> void:
	for y in range(maxi(1, int(cy - r)), mini(z - 1, int(cy + r) + 2)):
		for x in range(maxi(1, int(cx - r)), mini(z - 1, int(cx + r) + 2)):
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
				var was := ter[y * z + x]
				if (over or was == GRASS) and (not open or blocked(was)):
					ter[y * z + x] = t

# The places on the ring for these teams: allies beside each other, in the order of the players.
static func seats(teams: Array) -> Array:
	var list: Array = []
	for t in teams:
		for k in teams.size():
			if teams[k] == t and not list.has(k):
				list.append(k)
	return list
