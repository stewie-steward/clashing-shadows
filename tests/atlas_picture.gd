extends SceneTree
const Fig = preload("res://ui/figures.gd")
const L = preload("res://ui/look.gd")
func _initialize():
	var a := OS.get_cmdline_user_args()
	var vp := SubViewport.new()
	vp.size = Vector2i(4096, 4096)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var f := Fig.new()
	f.plan([[0, int(a[1]), L.TEAMS[0]], [1, int(a[1]), L.TEAMS[1]]])
	vp.add_child(f)
	root.add_child(vp)
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	var bg := Image.create(4096, 4096, false, im.get_format()); bg.fill(Color("4d6b3c") if a[1] == "0" else Color("22333c"))
	bg.blend_rect(im, Rect2i(0, 0, 4096, 4096), Vector2i.ZERO)
	bg.crop(4096, 3000)
	bg.resize(2048, 1500, Image.INTERPOLATE_LANCZOS)
	bg.save_png(a[0])
	quit()
