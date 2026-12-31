extends RefCounted
# Way finding: one distance field for each goal, shared by everybody who walks there.
# A field grows outward from its goal, a limited number of tiles in each step, so no step is slow.
const FAR := 0x3FFFFFFF
const RING := 24                       # larger than the dearest single step (14 + 9)
const COST: Array[int] = [10, 14, 10, 14, 10, 14, 10, 14]

class Field:
	var key := 0
	var version := 0
	var used := 0
	var wanted := true
	var done := false
	var d := 0
	var left := 0
	var ring: Array[PackedInt32Array] = []
	var dist := PackedInt32Array()
	var before := PackedInt32Array()    # the outdated distances, used until the new ones arrive

static var shared: Dictionary = {}      # size of the map -> [nb_off, nb_cost]

var S := 160                           # tiles along one edge
var KEEP := 48                         # fields that stay in memory
var OFF: Array[int] = []
var nb_off: Array[PackedInt32Array] = []
var nb_cost: Array[PackedInt32Array] = []

var blk := PackedByteArray()           # 0 free, 1 terrain, 2 building
var mask := PackedByteArray()          # which of the eight neighbours can be entered
var pen := PackedByteArray()           # extra cost next to walls, so nobody scrapes along them
var version := 1
var fields: Dictionary = {}
var work: Array[Field] = []
var cells := 0                         # tiles worked on in the last step
var lazy := false                      # fields nobody waits for do not grow: for many players on a large map

func _init(blocked: PackedByteArray, size := 160) -> void:
	S = size
	OFF = [-S, 1 - S, 1, S + 1, S, S - 1, -1, -S - 1]
	if shared.has(S):
		nb_off = shared[S][0]
		nb_cost = shared[S][1]
	else:
		for m in 256:
			var o := PackedInt32Array()
			var c := PackedInt32Array()
			for q in 8:
				if m & (1 << q):
					o.append(OFF[q])
					c.append(COST[q])
			nb_off.append(o)
			nb_cost.append(c)
		shared[S] = [nb_off, nb_cost]
	blk = blocked
	mask.resize(S * S)
	pen.resize(S * S)
	refresh(1, 1, S - 2, S - 2)

func refresh(x0: int, y0: int, x1: int, y1: int) -> void:
	for y in range(maxi(1, y0), mini(S - 2, y1) + 1):
		for x in range(maxi(1, x0), mini(S - 2, x1) + 1):
			var c := y * S + x
			var m := 0
			var p := 0
			for q in 8:
				if blk[c + OFF[q]]:
					p = 9
					continue
				if (q & 1) and (blk[c + OFF[q - 1]] or blk[c + OFF[(q + 1) & 7]]):
					continue
				m |= 1 << q
			mask[c] = 0 if blk[c] else m
			pen[c] = p

func set_block(x0: int, y0: int, w: int, h: int, v: int) -> void:
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			blk[y * S + x] = v
	refresh(x0 - 2, y0 - 2, x0 + w + 1, y0 + h + 1)
	version += 1

# The field for a goal. seeds: the tiles where the way ends. An outdated field stays in use until the new one reaches the asking squad.
func want(key: int, seeds: PackedInt32Array, now: int) -> Field:
	var f: Field = fields.get(key)
	if f and f.version == version:
		f.used = now
		return f
	var n := Field.new()
	n.key = key
	n.version = version
	n.used = now
	n.dist.resize(S * S)
	n.dist.fill(FAR)
	for i in RING:
		n.ring.append(PackedInt32Array())
	for c in seeds:
		if n.dist[c] != 0:
			n.dist[c] = 0
			n.ring[0].append(c)
			n.left += 1
	if f:
		n.before = f.dist if f.done else f.before
		work.erase(f)
	elif fields.size() >= KEEP:
		var old: Field = null
		for g: Field in fields.values():
			if old == null or g.used < old.used:
				old = g
		fields.erase(old.key)
		work.erase(old)
	fields[key] = n
	work.append(n)
	return n

func step(budget: int) -> void:
	cells = 0
	var i := 0
	for round_ in 2:                   # first the fields somebody is waiting for, then the rest
		i = 0
		if round_ == 1 and lazy:
			return
		while i < work.size() and cells < budget:
			var f := work[i]
			if round_ == 0 and not f.wanted:
				i += 1
				continue
			_grow(f, budget)
			if f.done:
				work.remove_at(i)
			else:
				i += 1

func _grow(f: Field, budget: int) -> void:
	var dist := f.dist
	var ring := f.ring
	var d := f.d
	var left := f.left
	var n := cells
	while left > 0 and n < budget:
		var b: PackedInt32Array = ring[d % RING]
		if b.size():
			ring[d % RING] = PackedInt32Array()
			left -= b.size()
			for c in b:
				if dist[c] != d:
					continue
				n += 1
				var m := mask[c]
				var cs := nb_cost[m]
				var i := 0
				for o in nb_off[m]:
					var q := c + o
					var e := d + cs[i] + pen[q]
					i += 1
					if e < dist[q]:
						dist[q] = e
						ring[e % RING].append(q)
						left += 1
		d += 1
	cells = n
	f.d = d
	f.left = left
	f.wanted = false
	if left <= 0:
		f.done = true
		f.ring = []
		f.before = PackedInt32Array()

# The next tile on the way, or -1: not known yet, or already there.
func next(f: Field, c: int) -> int:
	var dist := f.dist
	var best := dist[c]
	var r := -1
	if blk[c]:                         # inside a new building: out of it by the shortest way
		best = FAR
		for o in OFF:
			if not blk[c + o] and dist[c + o] < best:
				best = dist[c + o]
				r = c + o
		return r
	if best == FAR or (not f.done and best > f.d):
		f.wanted = true
		if f.before.size():
			dist = f.before
			best = dist[c]
		if best == FAR:
			return -1
	for o in nb_off[mask[c]]:
		if dist[c + o] < best:
			best = dist[c + o]
			r = c + o
	return r

# Can a squad walk straight from one point to the other?
func line(x0: float, y0: float, x1: float, y1: float) -> bool:
	var dx := x1 - x0
	var dy := y1 - y0
	var l := sqrt(dx * dx + dy * dy)
	var n := int(l * 2.0) + 1
	dx /= n
	dy /= n
	# two lines beside each other, so that nobody is sent through a gap he only fits through as a point
	var wx := 0.0
	var wy := 0.0
	if l > 0.5:
		wx = -dy / l * n * 0.35
		wy = dx / l * n * 0.35
	for i in range(1, n + 1):
		var x := x0 + dx * i
		var y := y0 + dy * i
		if blk[int(y + wy) * S + int(x + wx)] or blk[int(y - wy) * S + int(x - wx)]:
			return false
	return true

func near_free(x: int, y: int, reach := 20) -> int:
	x = clampi(x, 1, S - 2)
	y = clampi(y, 1, S - 2)
	if not blk[y * S + x]:
		return y * S + x
	var best := -1
	var bd := FAR
	for r in range(1, reach):
		for yy in range(maxi(1, y - r), mini(S - 2, y + r) + 1):
			for xx in range(maxi(1, x - r), mini(S - 2, x + r) + 1):
				if maxi(absi(xx - x), absi(yy - y)) != r or blk[yy * S + xx]:
					continue
				var q := (xx - x) * (xx - x) + (yy - y) * (yy - y)
				if q < bd:
					bd = q
					best = yy * S + xx
		if best >= 0:
			return best
	return -1
