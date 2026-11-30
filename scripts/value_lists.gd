extends RefCounted
## The pick-lists for "combo" fields (e.g. the list of speakers).
##
## A value can come from three places:
##   - "options" on the field in node_types.json   (the starting list)
##   - speakers.json, which the "+" button writes to  (names you added yourself)
##   - values already typed in the open dialogue   (remembered until you close or open another file)
##
## speakers.json is your own data, so it lives with your dialogue saves, not in the project code:
## next to the CSV you opened or saved, or in the saves/ folder before you've saved anything.
## Both saves/ and speakers.json are in .gitignore.

const FILE_NAME := "speakers.json"
const OLD_FILE_NAME := "lists.json"  # earlier name; read if there's no speakers.json yet
const SAVES_DIR := "saves"
const Log = preload("res://scripts/debug_log.gd")

var _schema_values := {}  # field name -> Array of values from node_types.json
var _saved := {}          # field name -> Array of values (schema options + speakers.json)
var _learned := {}        # field name -> Array of values seen in the open dialogue
var _path := ""


func _init(fields: Array) -> void:
	for f in fields:
		if str(f.get("type", "")) == "combo":
			var field := str(f.get("name", ""))
			_schema_values[field] = []
			for v in f.get("options", []):
				_add_unique(_schema_values, field, str(v))
	use_folder(default_saves_dir())


## The saves/ folder: in the project folder when running from Godot,
## next to the .exe in the exported app. Created if missing.
static func default_saves_dir() -> String:
	var base: String
	if OS.has_feature("editor"):
		base = ProjectSettings.globalize_path("res://")
	else:
		base = OS.get_executable_path().get_base_dir()
	var dir := base.path_join(SAVES_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	# keep Godot from importing the CSVs in here as translations
	var ignore := dir.path_join(".gdignore")
	if not FileAccess.file_exists(ignore):
		var f := FileAccess.open(ignore, FileAccess.WRITE)
		if f:
			f.store_string("")
	return dir


## Switch to the speakers.json in another folder (when opening or saving a dialogue there).
## keep_current: also carry over the names you have now (used when saving into a folder).
func use_folder(dir: String, keep_current: bool = false) -> void:
	var previous := _saved.duplicate(true)
	_path = dir.path_join(FILE_NAME)
	_saved = {}
	for field in _schema_values:
		_saved[field] = _schema_values[field].duplicate()
	var exists := FileAccess.file_exists(_path)
	var read_path := _path
	if not exists and FileAccess.file_exists(dir.path_join(OLD_FILE_NAME)):
		read_path = dir.path_join(OLD_FILE_NAME)  # older folders: read lists.json; the next name added is written to speakers.json
		exists = true
	if exists:
		var data = JSON.parse_string(FileAccess.get_file_as_string(read_path))
		if data is Dictionary:
			for field in data:
				if data[field] is Array:
					for v in data[field]:
						_add_unique(_saved, str(field), str(v))
		else:
			Log.warn("lists", "%s is not valid JSON, ignoring it" % _path)
	var added := 0
	if keep_current:
		for field in previous:
			for v in previous[field]:
				if not _saved.get(field, []).has(v):
					_add_unique(_saved, field, v)
					added += 1
		if added > 0:
			_write()
	Log.d("lists", "Pick-list file: %s (exists: %s, carried over: %d)" % [_path, exists, added])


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
	_write()


func _write() -> void:
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f == null:
		Log.warn("lists", "Could not save %s (%s)" % [_path, error_string(FileAccess.get_open_error())])
		return
	f.store_string(JSON.stringify(_saved, "\t"))


## Remember a value typed in the open dialogue (not saved to speakers.json).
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
