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
##     "options": [ {"text": "Look around", "condition": "", "next": "n3"},
##                  {"text": "Open the door", "condition": "has_key", "next": "n5"} ] }
## Expects a file from Export clean: id, type, your fields, then options, conditions, next.
## A full save works too: everything after the "next" column is editor data and is ignored.
##
## Example:
##   var nodes := DialogueData.load_csv("res://dialogue/forest_intro.csv")
##   var id := "start"
##   while id != "":
##       var node: Dictionary = nodes[id]
##       if node["text"] != "":   # Start and End nodes only point to a branch: nothing to show
##           print(node["speaker"], ": ", node["text"])
##       var vars := {"has_key": true, "gold": 12}       # your game's variables
##       var options := DialogueData.visible_options(node, vars)
##       if DialogueData.is_choice(node):
##           for o in options: print(" - ", o["text"])
##           id = options[0]["next"]   # use the option the player picked
##       else:
##           id = options[0]["next"] if options.size() > 0 else ""   # "" = dialogue ends

const DELIMITER := ","        # keep the same as in the editor's csv_io.gd
const LIST_SEPARATOR := "|"   # a | inside an option text or condition is written as \|


static func load_csv(path: String) -> Dictionary:
	var nodes := {}
	for row in _read(path):
		var node := {}
		for key in row:
			if not key in ["options", "conditions", "next"]:
				node[key] = row[key]
		var texts := split_list(row.get("options", ""))
		var conds := split_list(row.get("conditions", ""))
		var nexts := split_list(row.get("next", ""))
		var options := []
		for i in maxi(texts.size(), maxi(conds.size(), nexts.size())):
			options.append({
				"text": texts[i] if i < texts.size() else "",
				"condition": conds[i].strip_edges() if i < conds.size() else "",
				"next": nexts[i].strip_edges() if i < nexts.size() else "",
			})
		node["options"] = options
		nodes[node["id"]] = node
	return nodes


## True when the player has to pick something (any option has text, or there are several).
static func is_choice(node: Dictionary) -> bool:
	var options: Array = node["options"]
	return options.size() > 1 or (options.size() == 1 and options[0]["text"] != "")


## The options whose condition is true (or empty) for the given variables.
## Conditions are Godot expressions: has_key, gold >= 10, met_birdy and not angry, ...
## Options without text but with conditions work as automatic branches:
## the first one that passes is where the dialogue continues.
static func visible_options(node: Dictionary, vars: Dictionary) -> Array:
	var result := []
	for o in node["options"]:
		if check_condition(o["condition"], vars):
			result.append(o)
	return result


static func check_condition(condition: String, vars: Dictionary) -> bool:
	if condition == "":
		return true
	var expr := Expression.new()
	if expr.parse(condition, PackedStringArray(vars.keys())) != OK:
		push_warning("DialogueData: bad condition '%s': %s" % [condition, expr.get_error_text()])
		return false
	var value = expr.execute(vars.values(), null, false)
	if expr.has_execute_failed():
		push_warning("DialogueData: condition '%s' failed (missing variable?)" % condition)
		return false
	return bool(value)


## Split an options/conditions/next cell: "a\|b|c" -> ["a|b", "c"] (\| is a literal |, \\ a backslash).
## Same as split_list in the editor's csv_io.gd: keep them in sync.
static func split_list(text: String) -> PackedStringArray:
	var parts := PackedStringArray()
	var current := ""
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\\" and i + 1 < text.length() and (text[i + 1] == LIST_SEPARATOR or text[i + 1] == "\\"):
			current += text[i + 1]
			i += 2
			continue
		if ch == LIST_SEPARATOR:
			parts.append(current)
			current = ""
		else:
			current += ch
		i += 1
	parts.append(current)
	return parts


static func _read(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DialogueData: cannot open " + path)
		return rows
	var header := f.get_csv_line(DELIMITER)
	if header.size() > 0:
		header[0] = header[0].trim_prefix(char(0xFEFF))
	# The dialogue ends with the "next" column; anything after it is only for the editor.
	var last := header.find("next")
	if last != -1:
		header = header.slice(0, last + 1)
	while not f.eof_reached():
		var line := f.get_csv_line(DELIMITER)
		if line.size() == 1 and line[0].strip_edges() == "":
			continue
		var row := {}
		for i in header.size():
			row[header[i].strip_edges()] = line[i] if i < line.size() else ""
		rows.append(row)
	return rows
