extends RefCounted
## Audio and video settings that all games of the family share (SPEC 7).
## In the browser they are the localStorage keys play.audio and play.video, so they apply to every game of one address.
const FILE := "user://play.cfg"
const AUDIO := {"master": 0.8, "music": 0.6, "sfx": 0.8, "mute": false}
const VIDEO := {"fps": false, "battery": false, "calm": false, "quality": "auto", "full": false, "text": 0}
const TEXT_SCALES: Array[float] = [1.0, 1.15, 1.3]

var audio := AUDIO.duplicate()
var video := VIDEO.duplicate()
var keep := true                         ## false: tests and demo pages change nothing


func load_all() -> void:
	_merge(audio, _read("audio"))
	_merge(video, _read("video"))
	video.text = clampi(int(video.text), 0, TEXT_SCALES.size() - 1)


func _merge(into: Dictionary, from: Variant) -> void:
	if not from is Dictionary:
		return
	for k: String in into:
		if from.has(k):
			var x: Variant = from[k]
			if typeof(x) == typeof(into[k]) or (x is float and into[k] is int) or (x is int and into[k] is float):
				into[k] = type_convert(x, typeof(into[k]))


func _read(part: String) -> Variant:
	if OS.has_feature("web"):
		var s: Variant = JavaScriptBridge.eval("(function(){try{return localStorage.getItem('play.%s')||''}catch(e){return ''}})()" % part)
		return JSON.parse_string(str(s)) if str(s) != "" else null
	var c := ConfigFile.new()
	return c.get_value("play", part, null) if c.load(FILE) == OK else null


func save() -> void:
	if not keep:
		return
	if OS.has_feature("web"):
		for part: Array in [["audio", audio], ["video", video]]:
			JavaScriptBridge.eval("(function(){try{localStorage.setItem('play.%s',%s)}catch(e){}})()" % [part[0], JSON.stringify(JSON.stringify(part[1]))])
		return
	var c := ConfigFile.new()
	c.set_value("play", "audio", audio)
	c.set_value("play", "video", video)
	c.save(FILE)


func volume(bus := "sfx") -> float:
	return 0.0 if audio.mute else audio.master * audio[bus]


func text_scale() -> float:
	return TEXT_SCALES[video.text]
