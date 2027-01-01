extends RefCounted
## Loads the node definition (the "schema"): which fields every node has.
##
## When running the exported app, a node_types.json placed next to the .exe
## wins over the built-in copy, so you can change fields without re-exporting.

const BUILT_IN_PATH := "res://schema/node_types.json"
const FILE_NAME := "node_types.json"
const Log = preload("res://scripts/debug_log.gd")

## Columns the editor always writes itself. Schema fields with these names are ignored.
const RESERVED := ["id", "type", "group", "group_color", "group_box", "locked", "node_size", "options", "conditions", "next", "x", "y"]


static func load_schema() -> Dictionary:
	var candidates: Array[String] = []
	if not OS.has_feature("editor"):
		candidates.append(OS.get_executable_path().get_base_dir().path_join(FILE_NAME))
	candidates.append(BUILT_IN_PATH)

	for path in candidates:
		Log.d("schema", "Looking for schema at %s (exists: %s)" % [path, FileAccess.file_exists(path)])
		if not FileAccess.file_exists(path):
			continue
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary and data.get("fields") is Array:
			var fields: Array = []
			for f in data["fields"]:
				if f is Dictionary and not str(f.get("name", "")) in RESERVED:
					fields.append(f)
			var rules: Array = []
			for r in data.get("color_rules", []):
				if r is Dictionary and r.has("color"):
					rules.append(r)
			var types := {}
			var raw_types = data.get("node_types", {})
			if raw_types is Dictionary:
				for t in raw_types:
					if raw_types[t] is Dictionary:
						types[str(t)] = raw_types[t]
			return {"fields": fields, "node_color": str(data.get("node_color", "")), "color_rules": rules,
					"node_types": types, "path": path}
		Log.warn("schema", "Schema file %s is not valid (check commas and brackets, and that it has a \"fields\" list)." % path)
	return {"fields": [], "node_color": "", "color_rules": [], "node_types": {}, "path": ""}


static func field_names(fields: Array) -> Array[String]:
	var names: Array[String] = []
	for f in fields:
		names.append(str(f.get("name", "")))
	return names
