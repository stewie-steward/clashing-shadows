extends RefCounted
## The leaderboard (SPEC 4): best 20, sorted by score, kept in the game's user folder.
## Entry: {id, name, score, t, diff, code, v (rules version), won, plus what the game adds}
const MAX := 20

signal added(entry: Dictionary)          ## the play server sends it to the shared leaderboard
static var account := ""                 ## signed in on the play server: its name is the player's

var file := "user://board.json"
var keep := true
var list: Array = []


func load_file() -> void:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return
	var x: Variant = JSON.parse_string(f.get_as_text())
	if x is Array:
		list = x.filter(func(e: Variant) -> bool: return e is Dictionary and e.has("score") and e.has("name"))


func add(entry: Dictionary) -> void:
	if not entry.has("id"):
		entry.id = int(Time.get_unix_time_from_system() * 1000.0)
	list.append(entry)
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	if list.size() > MAX:
		list.resize(MAX)
	save()
	if keep:
		added.emit(entry)


func save() -> void:
	if not keep:
		return
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(list))


func wipe() -> void:
	list.clear()
	if keep:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


## the player's name: the shared identity of the family on the web, else "PLAYER"
static func player_name() -> String:
	if account != "":
		return account
	if OS.has_feature("web"):
		var s := str(JavaScriptBridge.eval("(function(){try{var v=localStorage.getItem('play.identity')||'';try{v=JSON.parse(v).name||''}catch(e){}return String(v)}catch(e){return ''}})()"))
		if s.strip_edges() != "":
			return s.strip_edges().left(12)
	return "PLAYER"
