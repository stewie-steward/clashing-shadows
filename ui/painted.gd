extends RefCounted
# The picture themes of the future look: a set is a folder art/<set>/ ("painted" Future Samurai, "comic" Comic). Whatever has no picture is drawn in code, as in Retro.
# painted.json: name -> {"h": height of the picture in tiles, "anchor": [x, y] of the ground point in its pixels}.
# <name>_team.webp is white where the colour of the army goes. Ground tiles cover 8 x 8 tiles.
const DIR := "res://art/"
const GROUND := ["grass", "woods", "rock", "road", "rice"]

static var _lists := {}
static var _textures := {}

static func list(set_: String) -> Dictionary:
	if not _lists.has(set_):
		var path := DIR + set_ + "/painted.json"
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_lists[set_] = read if read is Dictionary else {}
	return _lists[set_]

# with mipmaps, because the pictures are drawn at half their size and less
static func texture(set_: String, name_: String) -> Texture2D:
	var path := DIR + set_ + "/" + name_ + ".webp"
	if not _textures.has(path):
		var t: Texture2D = null
		if set_ != "" and ResourceLoader.exists(path):
			var im: Image = (load(path) as Texture2D).get_image()
			if im.is_compressed():
				im.decompress()
			im.generate_mipmaps()
			t = ImageTexture.create_from_image(im)
		_textures[path] = t
	return _textures[path]

static func has(set_: String, name_: String) -> bool:
	return set_ != "" and list(set_).has(name_) and texture(set_, name_) != null

# sets the ground of the land shader; painted only if all tiles of the set are there ("" for none)
static func ground(m: ShaderMaterial, set_: String) -> void:
	var on := set_ != ""
	for kind in GROUND:
		on = on and texture(set_, "ground_" + kind) != null
	m.set_shader_parameter("painted", 1.0 if on else 0.0)
	if on:
		for kind in GROUND:
			m.set_shader_parameter("t_" + kind, texture(set_, "ground_" + kind))
