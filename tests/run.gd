extends SceneTree
const Lib = preload("res://tests/lib.gd")
func _init():
	var a := OS.get_cmdline_user_args()
	match a[0]:
		"bench": print(Lib.bench())
		"watch":                                  # watch <seed> <army> <army> <level> <level> [opening opening] : one match with a line every 30 seconds
			var r := Lib.play(int(a[1]), [int(a[2]), int(a[3])], [int(a[4]), int(a[5])], [a[6], a[7]] if a.size() > 7 else ["", ""], 1800, 30)
			print(r.winner, " ", r.how, " ", r.sec, " s ", r.ops, " ", r.hash)
		"bridge":
			print("spears    ", Lib.bridge(["ja_spear"]))
			print("mixed     ", Lib.bridge(["ja_spear", "ja_rider", "ja_archer", "ja_wagon", "ja_elite"]))
			print("wagons    ", Lib.bridge(["ja_wagon"]))
	quit()
