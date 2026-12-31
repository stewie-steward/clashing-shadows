extends SceneTree
# map_picture.gd -- <file.png>: the maps for two to eight players side by side, starts red, storehouses yellow, villages white
const Map = preload("res://rules/map.gd")
func _init():
	var sheet := Image.create(4 * 224, 2 * 224, false, Image.FORMAT_RGB8)
	for n in range(2, 9):
		var m := Map.land(range(n))
		var z: int = m.get("size", 160)
		var im := Image.create(z, z, false, Image.FORMAT_RGB8)
		var col := [Color(.35, .5, .25), Color(.1, .3, .12), Color(.45, .45, .45), Color(.2, .4, .75), Color(.65, .55, .35), Color(.55, .6, .25), Color(.8, .5, .2)]
		for c in z * z: im.set_pixel(c % z, c / z, col[m.ter[c]])
		for p in m.starts: im.fill_rect(Rect2i(int(p[0]) - 2, int(p[1]) - 2, 5, 5), Color.RED)
		for p in m.stores: im.fill_rect(Rect2i(int(p[0]) - 1, int(p[1]) - 1, 3, 3), Color.YELLOW)
		for p in m.villages: im.fill_rect(Rect2i(int(p[0]) - 1, int(p[1]) - 1, 3, 3), Color.WHITE)
		sheet.blit_rect(im, Rect2i(0, 0, z, z), Vector2i((n - 2) % 4 * 224, (n - 2) / 4 * 224))
	sheet.save_png(OS.get_cmdline_user_args()[0])
	quit()
