class_name DialogueData
extends RefCounted
## Copy this file into your GAME project to read dialogues made with the editor.
##
## IMPORTANT: Godot imports .csv files as translations by default. In your
## game project, select the dialogue .csv, open the Import tab, set
## "Import As" to "Keep File (exported as is)" and click Reimport.
##
## load_csv() gives you a hashmap (Dictionary): id -> node, where each node is
##   { "id": "n2", "speaker": "...", "text": "...", "prompt": "...",
##     "options": [ {"text": "Look around", "next": "n3"},
##                  {"text": "Go back to sleep", "next": "n4"} ] }
## The x and y columns are left out.
##
## Example:
##   var nodes := DialogueData.load_csv("res://dialogue/chapter1.csv")
##   var id := "start"
##   while id != "":
##       var node: Dictionary = nodes[id]
##       print(node["speaker"], ": ", node["text"])
##       if DialogueData.is_choice(node):
##           for o in node["options"]: print(" - ", o["text"])
##           id = node["options"][0]["next"]   # use the option the player picked
##       else:
##           id = node["options"][0]["next"]   # "" means the dialogue ends here

const DELIMITER := ","        # keep the same as in the editor's csv_io.gd
const LIST_SEPARATOR := "|"
const SKIP_COLUMNS := ["options", "next", "x", "y"]


static func load_csv(path: String) -> Dictionary:
	var nodes := {}
	for row in _read(path):
		var node := {}
		for key in row:
			if not key in SKIP_COLUMNS:
				node[key] = row[key]
		var texts: PackedStringArray = row.get("options", "").split(LIST_SEPARATOR)
		var nexts: PackedStringArray = row.get("next", "").split(LIST_SEPARATOR)
		var options := []
		for i in maxi(texts.size(), nexts.size()):
			options.append({
				"text": texts[i] if i < texts.size() else "",
				"next": nexts[i].strip_edges() if i < nexts.size() else "",
			})
		node["options"] = options
		nodes[node["id"]] = node
	return nodes


## True when the player has to pick something (any option has text, or there are several).
static func is_choice(node: Dictionary) -> bool:
	var options: Array = node["options"]
	return options.size() > 1 or (options.size() == 1 and options[0]["text"] != "")


static func _read(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DialogueData: cannot open " + path)
		return rows
	var header := f.get_csv_line(DELIMITER)
	if header.size() > 0:
		header[0] = header[0].trim_prefix(char(0xFEFF))
	while not f.eof_reached():
		var line := f.get_csv_line(DELIMITER)
		if line.size() == 1 and line[0].strip_edges() == "":
			continue
		var row := {}
		for i in header.size():
			row[header[i].strip_edges()] = line[i] if i < line.size() else ""
		rows.append(row)
	return rows
