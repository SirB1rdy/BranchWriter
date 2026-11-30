extends RefCounted
## The pick-lists for "combo" fields (e.g. the list of speakers).
##
## A value can come from three places:
##   - "options" on the field in node_types.json   (the starting list)
##   - lists.json, which the "+" button writes to  (names you added yourself)
##   - values already typed in the open dialogue   (remembered until you close or open another file)
##
## lists.json lives next to node_types.json (or next to the .exe in the exported app).

const FILE_NAME := "lists.json"
const Log = preload("res://scripts/debug_log.gd")

var _saved := {}     # field name -> Array of values (schema options + lists.json)
var _learned := {}   # field name -> Array of values seen in the open dialogue
var _path := ""


func _init(fields: Array) -> void:
	if OS.has_feature("editor"):
		_path = "res://schema".path_join(FILE_NAME)
	else:
		_path = OS.get_executable_path().get_base_dir().path_join(FILE_NAME)

	for f in fields:
		if str(f.get("type", "")) == "combo":
			var field := str(f.get("name", ""))
			_saved[field] = []
			for v in f.get("options", []):
				_add_unique(_saved, field, str(v))

	Log.d("lists", "Pick-list file: %s (exists: %s)" % [_path, FileAccess.file_exists(_path)])
	if FileAccess.file_exists(_path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(_path))
		if data is Dictionary:
			for field in data:
				if data[field] is Array:
					for v in data[field]:
						_add_unique(_saved, str(field), str(v))


## All values for a field, sorted alphabetically.
func values(field: String) -> Array:
	var result: Array = _saved.get(field, []).duplicate()
	for v in _learned.get(field, []):
		if not result.has(v):
			result.append(v)
	result.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return result


## Values matching what's typed: ones that start with it first, then ones that contain it.
func matches(field: String, typed: String) -> Array:
	var t := typed.strip_edges().to_lower()
	var starts := []
	var contains := []
	for v in values(field):
		var lower: String = v.to_lower()
		if lower == t:
			continue
		if lower.begins_with(t):
			starts.append(v)
		elif lower.contains(t):
			contains.append(v)
	return starts + contains


func is_saved(field: String, value: String) -> bool:
	return _saved.get(field, []).has(value)


## "+" button: add the value to the list for good.
func add(field: String, value: String) -> void:
	value = value.strip_edges()
	if value == "":
		return
	_add_unique(_saved, field, value)
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f == null:
		Log.warn("lists", "Could not save %s (%s)" % [_path, error_string(FileAccess.get_open_error())])
		return
	f.store_string(JSON.stringify(_saved, "\t"))


## Remember a value typed in the open dialogue (not saved to lists.json).
func learn(field: String, value: String) -> void:
	value = value.strip_edges()
	if value != "" and _saved.has(field):  # only for combo fields
		_add_unique(_learned, field, value)


func clear_learned() -> void:
	_learned.clear()


static func _add_unique(target: Dictionary, field: String, value: String) -> void:
	if not target.has(field):
		target[field] = []
	if value != "" and not target[field].has(value):
		target[field].append(value)
