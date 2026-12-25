extends SceneTree
const Map = preload("res://rules/map.gd")
func _init():
	var m: Dictionary = Map.valley()
	var im := Image.create(160, 160, false, Image.FORMAT_RGB8)
	var col := [Color("3c5a32"), Color("16301c"), Color("6b6f76"), Color("1c5a8c"), Color("8a7a55"), Color("6f8a3a"), Color("b08050")]
	for c in 160 * 160: im.set_pixel(c % 160, c / 160, col[m.ter[c]])
	for a in [[m.starts, Color.RED, 2], [m.stores, Color.YELLOW, 1], [m.villages, Color.WHITE, 1]]:
		for p in a[0]:
			for y in range(-a[2], a[2] + 1):
				for x in range(-a[2], a[2] + 1): im.set_pixel(int(p[0]) + x, int(p[1]) + y, a[1])
	im.resize(960, 960, Image.INTERPOLATE_NEAREST)
	im.save_png(OS.get_cmdline_user_args()[0])
	quit()
