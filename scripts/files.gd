extends Control
class_name BWFiles
## Files: new, open, save, Save as, Export (clean CSV, clean or full JSON) and Import JSON,
## plus the * for unsaved changes and asking before they're lost.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Schema = preload("res://scripts/schema.gd")
const CsvIO = preload("res://scripts/csv_io.gd")
const ValueLists = preload("res://scripts/value_lists.gd")
const Log = preload("res://scripts/debug_log.gd")

## Columns only the editor uses. They come after "next", and Export clean leaves them out.
const EDITOR_COLUMNS := ["group", "group_color", "group_box", "locked", "node_size", "x", "y"]

var ed: BWEditor


# ============================================================================
# Files: new, open, save
# ============================================================================

var file_dialog: FileDialog
var _dialog_mode := ""           # "open", "save" or "check"


func build_dialogs() -> void:
	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.current_dir = ValueLists.default_saves_dir()  # your saves (not in git)
	file_dialog.file_selected.connect(on_file_selected)
	file_dialog.canceled.connect(func(): after_save = Callable())
	add_child(file_dialog)

	unsaved_dialog = BWDialogs.question(self, "Unsaved changes", "Save")
	unsaved_dialog.add_button("Don't save", true, "discard")
	unsaved_dialog.confirmed.connect(_on_unsaved_save)
	unsaved_dialog.custom_action.connect(_on_unsaved_custom_action)


func on_new() -> void:
	Log.d("file", "New dialogue")
	ed.nodes.clear()
	ed.dialogue.path = ""
	ed.dialogue.lists.clear_learned()
	ed.dialogue.lists.use_folder(ValueLists.default_saves_dir())
	ed.dialogue.reset_history()
	ed.set_status("New dialogue")


func on_save() -> void:
	if ed.dialogue.path == "":
		show_file_dialog("save")
	else:
		save_to(ed.dialogue.path)


const CSV_FILTER := "*.csv ; CSV files"
const JSON_FILTER := "*.json ; JSON files"


func show_file_dialog(mode: String) -> void:
	_dialog_mode = mode
	file_dialog.filters = PackedStringArray([JSON_FILTER if mode.begins_with("json") else CSV_FILTER])
	if mode == "open":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Open dialogue CSV"
	elif mode == "check":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Pick a dialogue to preview"
		if ed.dialogue.path != "":
			file_dialog.current_path = ed.dialogue.path  # suggest the open dialogue
	elif mode == "export":
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Export clean CSV (no positions or groups)"
		if ed.dialogue.path != "":
			file_dialog.current_path = ed.dialogue.path.get_basename() + "_clean.csv"
	elif mode == "json_export" or mode == "json_export_full":
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Export full JSON (with layout, groups and locks)" if mode == "json_export_full" \
				else "Export clean JSON (the dialogue, for the game)"
		if ed.dialogue.path != "":
			file_dialog.current_path = ed.dialogue.path.get_basename() + (".json" if mode == "json_export_full" else "_clean.json")
	elif mode == "json_import":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Import a dialogue JSON"
	else:
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Save dialogue CSV"
		if _save_suggestion != "":
			file_dialog.current_path = _save_suggestion
			_save_suggestion = ""
	file_dialog.popup_centered_ratio(0.6)


var _save_suggestion := ""  # a file name to offer in the next Save as (e.g. after Import JSON)


func on_file_selected(path: String) -> void:
	Log.d("file", "File picked (%s): %s" % [_dialog_mode, path])
	if _dialog_mode == "open":
		load_from(path)
	elif _dialog_mode == "check":
		ed.help_tools.run_checker(path)
	elif _dialog_mode == "export":
		if path.get_extension().to_lower() != "csv":
			path += ".csv"
		save_to(path, true)
	elif _dialog_mode == "json_export" or _dialog_mode == "json_export_full":
		if path.get_extension().to_lower() != "json":
			path += ".json"
		export_json(path, _dialog_mode == "json_export_full")
	elif _dialog_mode == "json_import":
		import_json(path)
	else:
		if path.get_extension().to_lower() != "csv":
			path += ".csv"
		save_to(path)
		if after_save.is_valid() and not ed.dialogue.dirty:  # e.g. "Save" in the unsaved-changes question
			var then := after_save
			after_save = Callable()
			then.call()


## Write the dialogue to `path`. With `clean` it writes a copy for the game: no x, y,
## or group columns, and the open file (and its unsaved state) stays the same.
func save_to(path: String, clean := false) -> void:
	Log.d("file", "%s to %s" % ["Exporting clean copy" if clean else "Saving", path])
	if not clean:
		ed.dialogue.commit_typing()  # (so the last step is exactly what's in the file)
	var names := Schema.field_names(ed.fields)
	var nodes := ed.nodes.all()
	var id_of := _ids(nodes)  # internal name -> id
	if id_of.is_empty() and not nodes.is_empty():
		return

	# The dialogue itself comes first and ends with "next"; the editor-only columns come after
	# it, so Export clean is the same file with those last columns cut off.
	var header := PackedStringArray(["id", "type"])
	header.append_array(PackedStringArray(names))
	header.append_array(PackedStringArray(["options", "conditions", "next"]))
	if not clean:
		header.append_array(PackedStringArray(EDITOR_COLUMNS))

	var target_of := _targets()
	var rows := []
	var colour_written := {}  # a group's colour and box go on its first row only, so they can't disagree
	for node in nodes:
		var row := [id_of[str(node.name)], node.get_type()]
		for f in names:
			row.append(node.get_field(f))
		var options := PackedStringArray()
		var conditions := PackedStringArray()
		var nexts := PackedStringArray()
		for port in (0 if node.outputs_hidden() else node.output_count()):  # no exits for e.g. End
			options.append(node.get_output_label(port))
			conditions.append(node.get_output_condition(port))
			nexts.append(id_of.get(target_of.get("%s:%d" % [node.name, port], ""), ""))
		row.append(CsvIO.join_list(options))      # a | inside a text is written as \|
		row.append(CsvIO.join_list(conditions))
		row.append(CsvIO.join_list(nexts))
		if not clean:  # the editor-only columns, in the order of EDITOR_COLUMNS
			var group := ed.grouping.group_of(node)
			row.append(group)
			if group != "" and ed.grouping.boxes.has(group) and not colour_written.has(group):
				row.append(ed.grouping.boxes[group].get_meta("color"))
				row.append(ed.grouping.box_text(ed.grouping.boxes[group]))
				colour_written[group] = true
			else:
				row.append("")
				row.append("")
			row.append("1" if ed.locks.is_locked(node) else "")
			row.append(_size_text(node.dragged_size))
			var pos := ed.grouping.node_pos(node)  # (where it is when its group is unfolded)
			row.append(str(roundi(pos.x)))
			row.append(str(roundi(pos.y)))
		rows.append(row)

	var err := CsvIO.write_rows(path, header, rows)
	if err != OK:
		ed.set_status("Could not %s: %s" % ["export" if clean else "save", error_string(err)])
		return
	if clean:
		ed.set_status("Exported a clean copy (%d nodes) to %s" % [rows.size(), path.get_file()])
		return
	ed.dialogue.path = path
	ed.dialogue.mark_saved()
	ed.dialogue.lists.use_folder(path.get_base_dir(), true)  # keep the speaker list next to the save
	ed.set_status("Saved %d nodes to %s" % [rows.size(), path.get_file()])
	Log.d("file", "Saved %d rows, columns: %s" % [rows.size(), ", ".join(header)])


## Check the ids first: the game uses them as keys, so they must be unique and can't
## contain "|". Returns internal name -> id, or {} (and says why) when one isn't right.
func _ids(nodes: Array) -> Dictionary:
	var id_of := {}
	var seen := {}
	for node in nodes:
		var id: String = node.get_id()
		if id == "" or seen.has(id) or id.contains(CsvIO.LIST_SEPARATOR):
			Log.warn("file", "Save blocked by id '%s'" % id)
			ed.set_status("Not saved: id '%s' is empty, used twice, or contains '%s'" % [id, CsvIO.LIST_SEPARATOR])
			node.selected = true
			return {}
		seen[id] = true
		id_of[str(node.name)] = id
	return id_of


## How big a node was dragged, for the file: "560|540" (width, height; 0 = as its rows need), or ""
## when it wasn't.
func _size_text(dragged: Vector2) -> String:
	return "%d|%d" % [roundi(dragged.x), roundi(dragged.y)] if dragged != Vector2.ZERO else ""


func _size_from_text(text: String) -> Vector2:
	var parts := text.split("|")
	return Vector2(maxf(0.0, float(parts[0])), maxf(0.0, float(parts[1]))) if parts.size() == 2 else Vector2.ZERO


## Where each exit leads: "internal name:port" -> internal name of the node it goes to.
func _targets() -> Dictionary:
	var target_of := {}
	for c in ed.graph.get_connection_list():
		target_of["%s:%d" % [c["from_node"], c["from_port"]]] = str(c["to_node"])
	return target_of


# ============================================================================
# JSON: the same dialogue as Export clean CSV, for engines other than Godot
# ============================================================================

## File > Export > Clean JSON: {"start": id, "nodes": {id: {id, type, fields..., options:
## [{text, condition, next}]}}}, the same shape DialogueData.load_csv() gives a game.
## Full JSON adds what only the editor uses: each node's "editor": {group, locked, size, x, y},
## and "groups": {name: {color, box}}. Import JSON reads both.
func export_json(path: String, full := false) -> void:
	var names := Schema.field_names(ed.fields)
	var nodes := ed.nodes.all()
	var id_of := _ids(nodes)
	if id_of.is_empty() and not nodes.is_empty():
		return
	var target_of := _targets()
	var out := {}
	for node in nodes:
		var entry := {"id": id_of[str(node.name)], "type": node.get_type()}
		for f in names:
			entry[f] = node.get_field(f)
		var options := []
		for port in (0 if node.outputs_hidden() else node.output_count()):
			options.append({
				"text": node.get_output_label(port),
				"condition": node.get_output_condition(port),
				"next": id_of.get(target_of.get("%s:%d" % [node.name, port], ""), ""),
			})
		entry["options"] = options
		if full:
			var pos := ed.grouping.node_pos(node)  # (where it is when its group is unfolded)
			entry["editor"] = {"group": ed.grouping.group_of(node), "locked": ed.locks.is_locked(node),
					"size": _size_text(node.dragged_size), "x": roundi(pos.x), "y": roundi(pos.y)}
		out[entry["id"]] = entry
	var start = ed.checks.find_start(nodes)
	var data := {"start": start.get_id() if start != null else "", "nodes": out}
	if full:
		var groups := {}
		for g in ed.grouping.boxes:
			var box: GraphFrame = ed.grouping.boxes[g]
			groups[g] = {"color": str(box.get_meta("color", "")), "box": ed.grouping.box_text(box)}
		data["groups"] = groups
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		ed.set_status("Could not export: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify(data, "  ", false) + "\n")
	f.close()
	ed.set_status("Exported %s JSON (%d nodes) to %s" % ["full" if full else "clean", out.size(), path.get_file()])


## The rows of a dialogue JSON, as if they came from a CSV: options, conditions and next
## as "|" lists. Takes what Export writes, clean or full ("nodes" as an object or a list).
func json_rows(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	var nodes = data.get("nodes", data) if data is Dictionary else data
	var groups = data.get("groups", {}) if data is Dictionary else {}
	if nodes is Dictionary:
		var list := []
		for id in nodes:
			var n = nodes[id]
			if n is Dictionary:
				if not n.has("id"):
					n = n.duplicate()
					n["id"] = id
				list.append(n)
		nodes = list
	if not nodes is Array:
		return rows
	for n in nodes:
		if not n is Dictionary or str(n.get("id", "")) == "":
			continue
		var row := {}
		for key in n:
			if key != "options" and key != "editor":
				row[str(key)] = str(n[key]) if n[key] != null else ""
		var editor = n.get("editor", {})
		if editor is Dictionary and not editor.is_empty():  # a full JSON: layout, group, lock
			row["x"] = str(editor.get("x", 0))
			row["y"] = str(editor.get("y", 0))
			row["locked"] = "1" if editor.get("locked", false) == true else ""
			row["node_size"] = str(editor.get("size", ""))
			var g := str(editor.get("group", ""))
			row["group"] = g
			if g != "" and groups is Dictionary and groups.get(g) is Dictionary:
				row["group_color"] = str(groups[g].get("color", ""))
				row["group_box"] = str(groups[g].get("box", ""))
		var texts := PackedStringArray()
		var conds := PackedStringArray()
		var nexts := PackedStringArray()
		for o in n.get("options", []):
			if o is Dictionary:
				texts.append(str(o.get("text", "")))
				conds.append(str(o.get("condition", "")))
				nexts.append(str(o.get("next", "")))
		row["options"] = CsvIO.join_list(texts)
		row["conditions"] = CsvIO.join_list(conds)
		row["next"] = CsvIO.join_list(nexts)
		rows.append(row)
	return rows


## File > Import JSON: open a dialogue JSON (clean or full) as a new chart, then ask
## where to save it as a CSV (the same name, .csv, is offered). Cancel keeps it open, unsaved.
func import_json(path: String, ask_save := true) -> void:
	var rows := json_rows(path)
	if rows.is_empty():
		ed.set_status("No dialogue found in %s" % path.get_file())
		return
	load_rows(rows, path)
	ed.dialogue.path = ""
	ed.dialogue.mark_unsaved()
	ed.set_status("Imported %s (%d nodes): choose where to save it as a CSV" % [path.get_file(), rows.size()])
	if ask_save:
		_save_suggestion = path.get_basename() + ".csv"
		show_file_dialog.call_deferred("save")  # after the Open dialog has closed


## How long each part of the last opening took, in ms (for the developer checks).
var open_times := {}
var _open_t := 0


func _open_mark(part: String) -> void:
	var now := Time.get_ticks_usec()
	open_times[part] = (now - _open_t) / 1000.0
	_open_t = now


func load_from(path: String) -> void:
	Log.d("file", "Opening %s" % path)
	open_times = {}
	_open_t = Time.get_ticks_usec()
	var rows := CsvIO.read_rows(path)
	_open_mark("read")
	if rows.is_empty():
		ed.set_status("Nothing to open in %s" % path.get_file())
		return
	load_rows(rows, path)


## Build the chart from rows (from a CSV, or from a JSON via json_rows()).
func load_rows(rows: Array[Dictionary], path: String) -> void:

	if _open_t == 0:
		_open_t = Time.get_ticks_usec()
	ed.nodes.clear()
	ed.dialogue.lists.clear_learned()
	ed.dialogue.lists.use_folder(path.get_base_dir())  # the speaker list that belongs with this file
	_open_mark("clear")
	var built := []       # the node of each row
	var node_by_id := {}  # where a wire to an id leads: the first node with it (like the checker)
	var highest := 0

	# 1) Recreate every node with its fields, position and options.
	#    Each row is turned into the same data undo uses, so build_node() makes both.
	var names := Schema.field_names(ed.fields)
	# A group's colour is written once (on its first row); older files repeat it on every
	# row. Either way the first colour found for a group name is the one used.
	var group_colors := {}
	var group_boxes := {}  # how far each group's box was dragged bigger (first one found)
	for row in rows:
		var g := str(row.get("group", "")).strip_edges()
		var c := str(row.get("group_color", "")).strip_edges()
		if g != "" and c != "" and not group_colors.has(g):
			group_colors[g] = c
		var box := str(row.get("group_box", "")).strip_edges()
		if g != "" and box != "" and not group_boxes.has(g):
			group_boxes[g] = box
	for row in rows:
		var id: String = row.get("id", "")
		var options: PackedStringArray = CsvIO.split_list(str(row.get("options", "")))
		var conditions: PackedStringArray = CsvIO.split_list(str(row.get("conditions", "")))
		var nexts: PackedStringArray = CsvIO.split_list(str(row.get("next", "")))
		var data := {
			"pos": Vector2(float(row.get("x", "0")), float(row.get("y", "0"))),
			"type": str(row.get("type", "")), "fields": {}, "options": [], "conditions": [],
			"group": str(row.get("group", "")).strip_edges(),
			"group_color": group_colors.get(str(row.get("group", "")).strip_edges(), ""),
			"locked": str(row.get("locked", "")).strip_edges().to_lower() in ["1", "true", "yes", "x"],
			"size": _size_from_text(str(row.get("node_size", ""))),
		}
		for f in names:  # columns that aren't in the schema are ignored
			if row.has(f):
				data["fields"][f] = row[f]
				ed.dialogue.lists.learn(f, row[f])  # so combo fields suggest names used in this file
		for port in maxi(options.size(), maxi(conditions.size(), nexts.size())):
			data["options"].append(options[port] if port < options.size() else "")
			data["conditions"].append(conditions[port] if port < conditions.size() else "")
		var node = ed.nodes.build(data, id, "", true)  # light: lod.gd makes the ones near the view full
		if node.get_type() == "" and node.type_from_rules() != "":
			node.set_type(node.type_from_rules())  # e.g. an Auto node with "end" in its id becomes End
		built.append(node)
		if not node_by_id.has(id):
			node_by_id[id] = node
		if id.begins_with("n") and id.substr(1).is_valid_int():
			highest = maxi(highest, id.substr(1).to_int())
	ed.dialogue.next_id = highest + 1
	_open_mark("nodes")

	# 2) Draw the wires using the "next" column.
	var missing := 0
	for i in rows.size():
		var row := rows[i]
		var from_node = built[i]
		var nexts: PackedStringArray = CsvIO.split_list(str(row.get("next", "")))
		for port in nexts.size():
			var target := nexts[port].strip_edges()
			if target == "":
				continue
			if node_by_id.has(target) and node_by_id[target].input_hidden():
				Log.warn("file", "'%s' leads into '%s', which can't have anything leading into it (its type hides input); wire skipped" % [row.get("id", ""), target])
			elif node_by_id.has(target):
				ed.graph.connect_node(from_node.name, port, node_by_id[target].name, 0)
			else:
				missing += 1
				Log.warn("file", "Node '%s' points to unknown id '%s'" % [row.get("id", ""), target])

	# Start and End only point to a branch: in an older file, their text moves to its own node.
	var split := 0
	for node in ed.nodes.all():
		if ed.nodes.split_pointer(node):
			split += 1

	_open_mark("wires")
	for g in group_boxes:
		if ed.grouping.boxes.has(g):
			ed.grouping.boxes[g].set_meta("extra", ed.grouping.box_from_text(group_boxes[g]))
	ed.grouping.fit_frames()

	# A file without positions (e.g. a clean export): lay it out instead of stacking it at 0,0.
	var placed := not rows.is_empty() and rows[0].has("x") and rows[0].has("y")
	if not placed:
		var targets := ed.tidying.tidy_positions(ed.nodes.all())
		for item in targets:
			item.position_offset = targets[item]

	_open_mark("groups")
	ed.dialogue.path = path
	ed.dialogue.reset_history()
	if split > 0:
		ed.dialogue.mark_unsaved()  # (the file itself only changes when you save)
	_open_mark("history")
	_open_t = 0
	var msg := "Opened %s (%d nodes)" % [path.get_file(), rows.size()]
	if not placed:
		msg += ", no positions in the file so it was tidied"
	if split > 0:
		msg += ", the text of %d Start or End node(s) moved to its own node (save to keep it)" % split
	if missing > 0:
		msg += ", %d links point to ids that don't exist" % missing
	ed.set_status(msg)
	Log.d("file", msg)
	Log.d("file", "Columns in file: %s" % ", ".join(PackedStringArray(rows[0].keys())))


# ============================================================================
# Unsaved changes: the * in the title, and asking before they are lost
# ============================================================================

var unsaved_dialog: ConfirmationDialog
var _after_unsaved := Callable()     # what to do after the unsaved-changes question
var after_save := Callable()        # what to do after a Save-as dialog finishes


func set_dirty(value: bool) -> void:
	ed.dialogue.dirty = value
	var file_name := ed.dialogue.path.get_file() if ed.dialogue.path != "" else "Untitled"
	get_window().title = "%s%s - BranchWriter" % [file_name, " *" if value else ""]
	if ed.file_label:
		ed.file_label.text = file_name + (" *" if value else "")  # the top bar, on the right


var quit_dialog: ConfirmationDialog

## File > Quit and its key: with unsaved changes, the Save / Don't save / Cancel question;
## otherwise "Quit BranchWriter?", which the key again (or Quit) confirms.
## (Closing the window with its X only asks when there are unsaved changes.)
func ask_quit() -> void:
	ed.dialogue.commit_typing()
	if ed.dialogue.dirty:
		confirm_unsaved(func(): get_tree().quit())
		return
	if quit_dialog == null:
		quit_dialog = BWDialogs.question(self, "Quit", "Quit")
		quit_dialog.confirmed.connect(func(): get_tree().quit())
		quit_dialog.window_input.connect(func(event: InputEvent):
			var k := event as InputEventKey
			if k != null and k.pressed and not k.echo and ed.shortcuts.keys("file.quit").has(BWShortcuts.combo_of(k)):
				get_tree().quit())
	quit_dialog.dialog_text = ed.shortcuts.with_keys("Quit BranchWriter?\n(Press {file.quit} again to quit.)")
	quit_dialog.popup_centered()


## Run `then` right away if everything is saved; otherwise ask Save / Don't save / Cancel first.
func confirm_unsaved(then: Callable) -> void:
	ed.dialogue.commit_typing()
	if not ed.dialogue.dirty:
		then.call()
		return
	_after_unsaved = then
	var file_name := ed.dialogue.path.get_file() if ed.dialogue.path != "" else "This dialogue"
	unsaved_dialog.dialog_text = "%s has unsaved changes.\nSave them first?" % file_name
	Log.d("file", "Asking about unsaved changes")
	unsaved_dialog.popup_centered()


func _on_unsaved_save() -> void:
	var then := _after_unsaved
	_after_unsaved = Callable()
	if ed.dialogue.path == "":
		after_save = then  # continue once the Save-as dialog has saved
		show_file_dialog("save")
	else:
		save_to(ed.dialogue.path)
		if not ed.dialogue.dirty and then.is_valid():
			then.call()


func _on_unsaved_custom_action(action: StringName) -> void:
	if action != "discard":
		return
	unsaved_dialog.hide()
	Log.d("file", "Unsaved changes discarded")
	var then := _after_unsaved
	_after_unsaved = Callable()
	if then.is_valid():
		then.call()
