extends RefCounted
# A match as text: seed, armies and every order with its step. Played again it gives the same match, on every machine.
const Sim = preload("res://rules/sim.gd")
const Map = preload("res://rules/map.gd")
const MARK := "CSH1."                    # the number goes up when the rules change

static func write(s: Sim, seed_: int, extra := {}) -> String:
	var d := {"seed": seed_, "armies": s.army, "steps": s.t, "hash": s.fingerprint(), "extra": extra, "orders": s.record}
	var raw := JSON.stringify(d).to_utf8_buffer()
	return MARK + str(raw.size()) + "." + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))

static func read(code: String) -> Dictionary:          # empty when the text is no recording for these rules
	var p := code.strip_edges().split(".")
	if p.size() != 3 or p[0] + "." != MARK or not p[1].is_valid_int() or int(p[1]) <= 0 or int(p[1]) > 50000000:
		return {}
	var packed := Marshalls.base64_to_raw(p[2])
	if packed.is_empty():
		return {}
	var d: Variant = JSON.parse_string(packed.decompress(int(p[1]), FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())
	if not d is Dictionary or not d.has_all(["seed", "armies", "steps", "hash", "orders"]):
		return {}
	return d

static func feed(s: Sim, d: Dictionary, at: int) -> int:      # gives the orders for the next step, returns the new place in the list
	var l: Array = d.orders
	while at < l.size() and int(l[at][0]) <= s.t + 1:
		s.order(int(l[at][1]), l[at][2])
		at += 1
	return at

static func run(d: Dictionary) -> String:              # the fingerprint after the last step
	var s := Sim.new(int(d.seed), [int(d.armies[0]), int(d.armies[1])], Map.valley())
	var at := 0
	while s.t < int(d.steps):
		at = feed(s, d, at)
		s.step()
	return s.fingerprint()
