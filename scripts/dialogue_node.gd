extends GraphNode
## One box in the flowchart.
##
## Its fields come from node_types.json, so adding a field needs no changes here.
##
## Child layout (each child is one "slot" row of the GraphNode):
##   0            : id row        -> input port on the left
##   1 .. n       : one row per field
##   after fields : one row per option -> output port on the right
##   last         : "+ Add option" button
##
## The "name" of this Godot node is an internal key that never changes, so
## you can rename the id without breaking any wires.

signal output_removed(port: int)

const PORT_COLOR := Color(0.85, 0.85, 0.85)

var _id_edit: LineEdit
var _editors := {}               # field name -> the Control that edits it
var _output_rows: Array[Control] = []
var _add_button: Button
var _color_rules: Array = []
var _fallback_color := ""
var _current_color := ""


func setup(internal_name: String, id: String, fields: Array, color_hex: String, color_rules: Array = []) -> void:
	name = internal_name
	title = id
	resizable = true
	resize_request.connect(func(new_size: Vector2): size = new_size)
	custom_minimum_size = Vector2(300, 0)
	_fallback_color = color_hex
	_color_rules = color_rules

	var id_row := HBoxContainer.new()
	var id_label := Label.new()
	id_label.text = "id"
	_id_edit = LineEdit.new()
	_id_edit.text = id
	_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_id_edit.text_changed.connect(_on_id_changed)
	id_row.add_child(id_label)
	id_row.add_child(_id_edit)
	add_child(id_row)

	for field in fields:
		_add_field(field)

	_add_button = Button.new()
	_add_button.text = "+ Add option"
	_add_button.pressed.connect(func(): add_output(""))
	add_child(_add_button)

	add_output("")  # every node starts with one exit: a plain "next"
	_update_color()


func _on_id_changed(new_text: String) -> void:
	title = new_text
	_update_color()


func get_id() -> String:
	return _id_edit.text.strip_edges()


func set_id(id: String) -> void:
	_id_edit.text = id
	title = id
	_update_color()


# ---------------------------------------------------------------- fields

func _add_field(field: Dictionary) -> void:
	var field_name := str(field.get("name", "?"))
	var box := VBoxContainer.new()
	var label := Label.new()
	label.text = field_name
	label.modulate = Color(1, 1, 1, 0.6)
	box.add_child(label)

	var editor: Control
	match str(field.get("type", "string")):
		"multiline":
			var te := TextEdit.new()
			te.custom_minimum_size = Vector2(0, 70)
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			editor = te
		"enum":
			var ob := OptionButton.new()
			for option in field.get("options", []):
				ob.add_item(str(option))
			editor = ob
		"bool":
			editor = CheckBox.new()
		"number":
			var sb := SpinBox.new()
			sb.allow_greater = true
			sb.allow_lesser = true
			sb.step = float(field.get("step", 1))
			editor = sb
		_:
			editor = LineEdit.new()

	editor.tooltip_text = str(field.get("hint", ""))
	box.add_child(editor)
	add_child(box)
	_editors[field_name] = editor
	if field.has("default"):
		set_field(field_name, str(field["default"]))


func has_field(field_name: String) -> bool:
	return _editors.has(field_name)


## Every value is read and written as text, which is what ends up in the CSV.
func get_field(field_name: String) -> String:
	var ed = _editors.get(field_name)
	if ed is TextEdit or ed is LineEdit:
		return ed.text
	if ed is OptionButton:
		return ed.get_item_text(ed.selected) if ed.selected >= 0 else ""
	if ed is CheckBox:
		return "true" if ed.button_pressed else "false"
	if ed is SpinBox:
		return String.num(ed.value)
	return ""


func set_field(field_name: String, value: String) -> void:
	var ed = _editors.get(field_name)
	if ed is TextEdit or ed is LineEdit:
		ed.text = value
	elif ed is OptionButton:
		for i in ed.item_count:
			if ed.get_item_text(i) == value:
				ed.select(i)
	elif ed is CheckBox:
		ed.button_pressed = value.strip_edges().to_lower() in ["true", "1", "yes"]
	elif ed is SpinBox and value.is_valid_float():
		ed.value = value.to_float()


# --------------------------------------------------------------- options

func add_output(option_text: String) -> void:
	var row := HBoxContainer.new()
	var le := LineEdit.new()
	le.placeholder_text = "option text (empty = just next)"
	le.text = option_text
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(func(_t: String): _update_color())
	var remove := Button.new()
	remove.text = "x"
	remove.tooltip_text = "Remove this option"
	remove.pressed.connect(func(): remove_output(row))
	row.add_child(le)
	row.add_child(remove)

	add_child(row)
	move_child(row, _add_button.get_index())  # keep the button last
	_output_rows.append(row)
	_refresh_slots()
	_update_color()


func remove_output(row: Control) -> void:
	var port := _output_rows.find(row)
	if port == -1 or _output_rows.size() <= 1:
		return  # always keep at least one exit
	_output_rows.remove_at(port)
	remove_child(row)
	row.queue_free()
	_refresh_slots()
	_update_color()
	reset_size()
	output_removed.emit(port)  # main.gd fixes the wires


func output_count() -> int:
	return _output_rows.size()


func get_output_label(port: int) -> String:
	return (_output_rows[port].get_child(0) as LineEdit).text


func set_output_label(port: int, text: String) -> void:
	(_output_rows[port].get_child(0) as LineEdit).text = text
	_update_color()


## A node "has options" when the player has to pick: several exits, or one exit with text.
func has_options() -> bool:
	return _output_rows.size() > 1 or (_output_rows.size() == 1 and get_output_label(0).strip_edges() != "")


## Make sure the node has at least `count` exits (used when loading).
func ensure_outputs(count: int) -> void:
	while _output_rows.size() < count:
		add_output("")


# ---------------------------------------------------------------- visuals

## Colour from the first rule in node_types.json that matches this node.
func _update_color() -> void:
	var hex := _fallback_color
	for rule in _color_rules:
		if _rule_matches(rule):
			hex = str(rule["color"])
			break
	if hex != _current_color:
		_current_color = hex
		_apply_color(hex)


func _rule_matches(rule: Dictionary) -> bool:
	if rule.has("id_contains"):
		var needles = rule["id_contains"]
		if not needles is Array:
			needles = [needles]
		var id := get_id().to_lower()
		var found := false
		for n in needles:
			if id.contains(str(n).to_lower()):
				found = true
		if not found:
			return false
	if rule.has("has_options") and bool(rule["has_options"]) != has_options():
		return false
	return true


func _refresh_slots() -> void:
	clear_all_slots()
	set_slot(0, true, 0, PORT_COLOR, false, 0, PORT_COLOR)
	for row in _output_rows:
		set_slot(row.get_index(), false, 0, PORT_COLOR, true, 0, PORT_COLOR)
		# the remove button is greyed out when this is the only exit
		(row.get_child(1) as Button).disabled = _output_rows.size() <= 1


func _apply_color(hex: String) -> void:
	if hex == "" or not Color.html_is_valid(hex):
		return
	var base := Color.html(hex)
	for style_name in ["titlebar", "titlebar_selected"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = base if style_name == "titlebar" else base.lightened(0.25)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		sb.corner_radius_top_left = 6
		sb.corner_radius_top_right = 6
		add_theme_stylebox_override(style_name, sb)
