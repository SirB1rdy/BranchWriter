extends Control
## The editor window: toolbar + flowchart canvas.
## Builds its UI in code so the whole app is readable in this one file.

const Schema = preload("res://scripts/schema.gd")
const CsvIO = preload("res://scripts/csv_io.gd")
const DialogueNode = preload("res://scripts/dialogue_node.gd")

var fields: Array = []           # field definitions from the schema
var node_color := ""
var color_rules: Array = []
var graph: GraphEdit
var file_dialog: FileDialog
var status: Label

var _next_id := 1                # for default ids: n1, n2, ...
var _next_internal := 1          # for internal Godot node names: _g1, _g2, ...
var _dialog_mode := ""           # "open" or "save"
var _current_file := ""


func _ready() -> void:
	var schema := Schema.load_schema()
	fields = schema["fields"]
	node_color = schema["node_color"]
	color_rules = schema["color_rules"]
	_build_ui()
	_set_status("Fields: %s. Right-click the canvas to add a node." % ", ".join(PackedStringArray(Schema.field_names(fields))))


# ------------------------------------------------------------------- UI

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var bar := HBoxContainer.new()
	root.add_child(bar)
	_add_toolbar_button(bar, "+ Add node", func(): _add_node_at(_canvas_centre()))
	_add_toolbar_button(bar, "New", _on_new)
	_add_toolbar_button(bar, "Open...", func(): _show_file_dialog("open"))
	_add_toolbar_button(bar, "Save", _on_save)
	_add_toolbar_button(bar, "Save as...", func(): _show_file_dialog("save"))

	_add_legend(bar)

	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(status)

	graph = GraphEdit.new()
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.right_disconnects = true      # drag a wire off an input to remove it
	graph.connection_request.connect(_on_connection_request)
	graph.disconnection_request.connect(_on_disconnection_request)
	graph.delete_nodes_request.connect(_on_delete_nodes_request)
	graph.popup_request.connect(func(at: Vector2): _add_node_at((graph.scroll_offset + at) / graph.zoom))
	root.add_child(graph)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.filters = PackedStringArray(["*.csv ; CSV files"])
	file_dialog.use_native_dialog = true
	file_dialog.file_selected.connect(_on_file_selected)
	add_child(file_dialog)


func _add_toolbar_button(bar: Control, text: String, callback: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(callback)
	bar.add_child(b)


## Small coloured squares in the toolbar for every colour rule that has a label.
func _add_legend(bar: Control) -> void:
	for rule in color_rules:
		if not rule.has("label") or not Color.html_is_valid(str(rule["color"])):
			continue
		var swatch := ColorRect.new()
		swatch.color = Color.html(str(rule["color"]))
		swatch.custom_minimum_size = Vector2(14, 14)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var lbl := Label.new()
		lbl.text = str(rule["label"])
		bar.add_child(swatch)
		bar.add_child(lbl)


func _set_status(text: String) -> void:
	status.text = text


func _canvas_centre() -> Vector2:
	return (graph.scroll_offset + graph.size / 2.0) / graph.zoom


# ------------------------------------------------------------ nodes

func _add_node_at(pos: Vector2) -> void:
	var node = _create_node("n%d" % _next_id)
	_next_id += 1
	node.position_offset = pos


func _create_node(id: String):
	var node := DialogueNode.new()
	node.setup("_g%d" % _next_internal, id, fields, node_color, color_rules)
	_next_internal += 1
	graph.add_child(node)
	node.output_removed.connect(_on_output_removed.bind(node))
	return node


func _remove_node(node: Node) -> void:
	for c in graph.get_connection_list():
		if c["from_node"] == node.name or c["to_node"] == node.name:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	graph.remove_child(node)
	node.queue_free()


func _clear_graph() -> void:
	for child in graph.get_children():
		if child is GraphNode:
			_remove_node(child)
	_next_id = 1


func _dialogue_nodes() -> Array:
	return graph.get_children().filter(func(c): return c is GraphNode)


# ------------------------------------------------------------ wires

func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	# Each exit leads to exactly one next node, so replace any existing wire.
	for c in graph.get_connection_list():
		if c["from_node"] == from_node and c["from_port"] == from_port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	graph.connect_node(from_node, from_port, to_node, to_port)


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	graph.disconnect_node(from_node, from_port, to_node, to_port)


func _on_delete_nodes_request(names: Array) -> void:
	for n in names:
		var node := graph.get_node_or_null(NodePath(str(n)))
		if node:
			_remove_node(node)


## An option was removed: drop its wire and shift the wires below it up.
func _on_output_removed(port: int, node: GraphNode) -> void:
	var shifted := []
	for c in graph.get_connection_list():
		if c["from_node"] == node.name and c["from_port"] >= port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
			if c["from_port"] > port:
				shifted.append(c)
	for c in shifted:
		graph.connect_node(node.name, c["from_port"] - 1, c["to_node"], c["to_port"])


func _target_of(node_name: StringName, port: int) -> StringName:
	for c in graph.get_connection_list():
		if c["from_node"] == node_name and c["from_port"] == port:
			return c["to_node"]
	return &""


# ---------------------------------------------------------- toolbar

func _on_new() -> void:
	_clear_graph()
	_current_file = ""
	_set_status("New dialogue")


func _on_save() -> void:
	if _current_file == "":
		_show_file_dialog("save")
	else:
		_save_to(_current_file)


func _show_file_dialog(mode: String) -> void:
	_dialog_mode = mode
	if mode == "open":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Open dialogue CSV"
	else:
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Save dialogue CSV"
	file_dialog.popup_centered_ratio(0.6)


func _on_file_selected(path: String) -> void:
	if _dialog_mode == "open":
		_load_from(path)
	else:
		if path.get_extension().to_lower() != "csv":
			path += ".csv"
		_save_to(path)


# ------------------------------------------------------ save / load

func _save_to(path: String) -> void:
	var names := Schema.field_names(fields)
	var nodes := _dialogue_nodes()

	# Check ids first: the game uses them as keys, so they must be unique.
	var id_of := {}      # internal name -> id
	var seen := {}
	for node in nodes:
		var id: String = node.get_id()
		if id == "" or seen.has(id) or id.contains(CsvIO.LIST_SEPARATOR):
			_set_status("Not saved: id '%s' is empty, used twice, or contains '%s'" % [id, CsvIO.LIST_SEPARATOR])
			node.selected = true
			return
		seen[id] = true
		id_of[str(node.name)] = id

	var header := PackedStringArray(["id"])
	header.append_array(PackedStringArray(names))
	header.append_array(PackedStringArray(["options", "next", "x", "y"]))

	var rows := []
	for node in nodes:
		var row := [id_of[str(node.name)]]
		for f in names:
			row.append(node.get_field(f))
		var options := PackedStringArray()
		var nexts := PackedStringArray()
		for port in node.output_count():
			options.append(node.get_output_label(port).replace(CsvIO.LIST_SEPARATOR, "/"))
			nexts.append(id_of.get(str(_target_of(node.name, port)), ""))
		row.append(CsvIO.LIST_SEPARATOR.join(options))
		row.append(CsvIO.LIST_SEPARATOR.join(nexts))
		row.append(str(roundi(node.position_offset.x)))
		row.append(str(roundi(node.position_offset.y)))
		rows.append(row)

	var err := CsvIO.write_rows(path, header, rows)
	if err != OK:
		_set_status("Could not save: %s" % error_string(err))
		return
	_current_file = path
	_set_status("Saved %d nodes to %s" % [rows.size(), path.get_file()])


func _load_from(path: String) -> void:
	var rows := CsvIO.read_rows(path)
	if rows.is_empty():
		_set_status("Nothing to open in %s" % path.get_file())
		return

	_clear_graph()
	var node_by_id := {}
	var highest := 0

	# 1) Recreate every node with its fields, position and options.
	for row in rows:
		var id: String = row.get("id", "")
		var node = _create_node(id)
		node.position_offset = Vector2(float(row.get("x", "0")), float(row.get("y", "0")))
		for key in row:
			if node.has_field(key):
				node.set_field(key, row[key])  # columns that aren't in the schema are ignored
		var options: PackedStringArray = str(row.get("options", "")).split(CsvIO.LIST_SEPARATOR)
		var nexts: PackedStringArray = str(row.get("next", "")).split(CsvIO.LIST_SEPARATOR)
		node.ensure_outputs(maxi(options.size(), nexts.size()))
		for port in options.size():
			node.set_output_label(port, options[port])
		node_by_id[id] = node
		if id.begins_with("n") and id.substr(1).is_valid_int():
			highest = maxi(highest, id.substr(1).to_int())
	_next_id = highest + 1

	# 2) Draw the wires using the "next" column.
	var missing := 0
	for row in rows:
		var from_node = node_by_id[row.get("id", "")]
		var nexts: PackedStringArray = str(row.get("next", "")).split(CsvIO.LIST_SEPARATOR)
		for port in nexts.size():
			var target := nexts[port].strip_edges()
			if target == "":
				continue
			if node_by_id.has(target):
				graph.connect_node(from_node.name, port, node_by_id[target].name, 0)
			else:
				missing += 1

	_current_file = path
	var msg := "Opened %s (%d nodes)" % [path.get_file(), rows.size()]
	if missing > 0:
		msg += ", %d links point to ids that don't exist" % missing
	_set_status(msg)
