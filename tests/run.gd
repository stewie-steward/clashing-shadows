extends SceneTree
const Lib = preload("res://tests/lib.gd")
const Replay = preload("res://rules/replay.gd")
func _init():
	var a := OS.get_cmdline_user_args()
	match a[0]:
		"bench": print(Lib.bench())
		"record":                                 # record <seed> <army> <army> <file>
			var r := Lib.play(int(a[1]), [int(a[2]), int(a[3])], [2, 2])
			var f := FileAccess.open(a[4], FileAccess.WRITE)
			f.store_string(Replay.write(r.sim, int(a[1])))
			f.close()
			print(r.sec, " s ", r.how, " ", r.hash)
		"replay":                                 # replay <file>: must end with the same fingerprint, twice
			var d := Replay.read(FileAccess.get_file_as_string(a[1]))
			var x := Replay.run(d)
			var y := Replay.run(d)
			print("OK " if x == y and x == d.hash else "FAIL ", x, " ", y, " recorded ", d.hash)
		"duels": print(Lib.duel_table())
		"many":                                   # many <from> <to> <army> <army> <level> <level> [opening opening]: one line for each match
			for q in range(int(a[1]), int(a[2])):
				var r := Lib.play(q, [int(a[3]), int(a[4])], [int(a[5]), int(a[6])], [a[7], a[8]] if a.size() > 8 else ["", ""])
				print("M %d %d %s %d %s %s %d %d %d %d %s" % [q, r.winner, r.how if r.how else "time", r.sec, r.ops[0], r.ops[1], r.first[0], r.first[1], r.earned[0], r.earned[1], r.hash])
		"watch":                                  # watch <seed> <army> <army> <level> <level> [opening opening] : one match with a line every 30 seconds
			var r := Lib.play(int(a[1]), [int(a[2]), int(a[3])], [int(a[4]), int(a[5])], [a[6], a[7]] if a.size() > 7 else ["", ""], 1800, 30)
			print(r.winner, " ", r.how, " ", r.sec, " s ", r.ops, " ", r.hash)
		"bridge":
			print("spears    ", Lib.bridge(["ja_spear"]))
			print("mixed     ", Lib.bridge(["ja_spear", "ja_rider", "ja_archer", "ja_wagon", "ja_elite"]))
			print("wagons    ", Lib.bridge(["ja_wagon"]))
	quit()
