extends GraphNode
## One box in the flowchart.
##
## Its fields come from node_types.json, so adding a field needs no changes here.
##
## Child layout (each child is one "slot" row of the GraphNode):
##   0            : id row        -> input port on the left
##   1 .. n       : one row per field
##   after fields : one row per option -> output port on the right
##                  (option text, condition, remove button)
##   last         : "+ Add option" button
##
## The "name" of this Godot node is an internal key that never changes, so
## you can rename the id without breaking any wires.

## The user edited something (used for undo).
signal changed
signal output_removed(port: int)
## The id was edited and the user moved on (Enter or clicked elsewhere).
signal id_finished

const ComboField = preload("res://scripts/combo_field.gd")
const Log = preload("res://scripts/debug_log.gd")
const PORT_COLOR := Color(0.85, 0.85, 0.85)
const OPTION_STRIPE := Color(1, 1, 1, 0.06)  # every other option row, so it's clear which dot is whose
const CONDITION_TOOLTIP := "Only show this option when this is true, e.g.\n  has_key\n  gold >= 10\n  reputation >= 3 and not angry\nLeave empty to always show it."

var _id_edit: LineEdit
var _editors := {}               # field name -> the Control that edits it
var _output_rows: Array[Control] = []
var _add_button: Button
var _color_rules: Array = []
var _fallback_color := ""
var _current_color := ""
var _lists  # value_lists.gd: pick-lists for combo fields
var _types := {}                 # node types from node_types.json: name -> {color, hide}
var _node_type := ""             # "" = Auto (coloured by color_rules)
var _field_boxes := {}           # field name -> the row (label + editor), so it can be hidden
var _dragged_height := 0.0       # how tall you made the node by dragging its corner (0 = fit)


func setup(internal_name: String, id: String, fields: Array, color_hex: String, color_rules: Array = [], lists = null, types: Dictionary = {}) -> void:
	_lists = lists
	_types = types
	name = internal_name
	title = id
	resizable = true
	resize_request.connect(func(new_size: Vector2):
		_dragged_height = new_size.y  # remembered, so the node doesn't snap back when it changes
		size = new_size)
	custom_minimum_size = Vector2(380, 0)
	_make_opaque()
	_fallback_color = color_hex
	_color_rules = color_rules

	var id_row := HBoxContainer.new()
	var id_label := Label.new()
	id_label.text = "id"
	_id_edit = LineEdit.new()
	_id_edit.text = id
	_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_id_edit.text_changed.connect(_on_id_changed)
	_id_edit.text_submitted.connect(func(_t: String): id_finished.emit())
	_id_edit.focus_exited.connect(func(): id_finished.emit())
	_watch(_id_edit)
	id_row.add_child(id_label)
	id_row.add_child(_id_edit)
	add_child(id_row)

	for field in fields:
		_add_field(field)

	_add_button = Button.new()
	_add_button.text = "+ Add option"
	_add_button.focus_mode = Control.FOCUS_NONE
	_add_button.pressed.connect(func():
		add_output()
		changed.emit())
	add_child(_add_button)

	add_output()  # every node starts with one exit: a plain "next"
	_update_color()


func _on_id_changed(new_text: String) -> void:
	title = new_text
	_update_color()


func get_id() -> String:
	return _id_edit.text.strip_edges()


## Clicking into any text box of this node also selects the node,
## and every edit is reported for undo.
func _watch(control: Control) -> void:
	if control is ComboField:  # (checked by type: SpinBox also has value_changed/get_value)
		control.edit.focus_entered.connect(_select_me)
		control.value_changed.connect(func(_t: String): changed.emit())
		return
	control.focus_entered.connect(_select_me)
	if control is LineEdit:
		control.text_changed.connect(func(_t: String): changed.emit())
	elif control is TextEdit:
		control.text_changed.connect(func(): changed.emit())
	elif control is OptionButton:
		control.item_selected.connect(func(_i): changed.emit())
	elif control is CheckBox:
		control.toggled.connect(func(_b): changed.emit())
	elif control is SpinBox:
		control.value_changed.connect(func(_v): changed.emit())


func _select_me() -> void:
	var graph := get_parent() as GraphEdit
	if graph and not selected:
		graph.set_selected(self)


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
			# A node made bigger by dragging gives the extra room to its text boxes, so
			# you don't have to scroll when there's space to show it all.
			te.size_flags_vertical = Control.SIZE_EXPAND_FILL
			box.size_flags_vertical = Control.SIZE_EXPAND_FILL
			editor = te
		"enum":
			var ob := OptionButton.new()
			for option in field.get("options", []):
				ob.add_item(str(option))
			editor = ob
		"combo":
			var cf := ComboField.new()
			cf.setup(field_name, _lists)
			editor = cf
			Log.d("field", "Combo field '%s' created (lists loaded: %s)" % [field_name, _lists != null])
		"bool":
			editor = CheckBox.new()
		"number":
			var sb := SpinBox.new()
			sb.allow_greater = true
			sb.allow_lesser = true
			sb.step = float(field.get("step", 1))
			editor = sb
		_:
			if str(field.get("type", "string")) != "string":
				Log.warn("field", "Unknown field type '%s' for '%s', using a text box" % [field.get("type"), field_name])
			editor = LineEdit.new()

	editor.tooltip_text = str(field.get("hint", ""))
	box.add_child(editor)
	add_child(box)
	_editors[field_name] = editor
	_field_boxes[field_name] = box
	if field.has("default"):
		set_field(field_name, str(field["default"]))
	_watch(editor)


func has_field(field_name: String) -> bool:
	return _editors.has(field_name)


## Every value is read and written as text, which is what ends up in the CSV.
func get_field(field_name: String) -> String:
	var ed = _editors.get(field_name)
	if ed is ComboField:
		return ed.get_value()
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
	if ed is ComboField:
		ed.set_value(value)
	elif ed is TextEdit or ed is LineEdit:
		ed.text = value
	elif ed is OptionButton:
		for i in ed.item_count:
			if ed.get_item_text(i) == value:
				ed.select(i)
	elif ed is CheckBox:
		ed.set_pressed_no_signal(value.strip_edges().to_lower() in ["true", "1", "yes"])
	elif ed is SpinBox and value.is_valid_float():
		ed.set_value_no_signal(value.to_float())


# --------------------------------------------------------------- options
# Each option row: [option text] [condition] [x]

## Add an empty exit row; its text and condition are filled in with set_output_label/_condition.
func add_output() -> void:
	var row := HBoxContainer.new()

	var text_edit := LineEdit.new()
	text_edit.placeholder_text = "option (empty = just next)"
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.size_flags_stretch_ratio = 1.4
	text_edit.text_changed.connect(func(_t: String): _update_color())

	var cond_edit := LineEdit.new()
	cond_edit.placeholder_text = "if... (optional)"
	cond_edit.tooltip_text = CONDITION_TOOLTIP
	cond_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cond_edit.text_changed.connect(func(_t: String):
		_tint_condition(cond_edit)
		_update_color())
	_tint_condition(cond_edit)

	var remove := Button.new()
	remove.text = "x"
	remove.tooltip_text = "Remove this option"
	remove.focus_mode = Control.FOCUS_NONE
	remove.pressed.connect(func(): remove_output(row))

	row.add_child(text_edit)
	row.add_child(cond_edit)
	row.add_child(remove)
	_watch(text_edit)
	_watch(cond_edit)

	row.draw.connect(_draw_option_stripe.bind(row))
	add_child(row)
	move_child(row, _add_button.get_index())  # keep the button last
	_output_rows.append(row)
	_refresh_slots()
	_update_color()


func remove_output(row: Control) -> void:
	var port := _output_rows.find(row)
	if port == -1 or _output_rows.size() <= 1:
		Log.d("option", "Not removing the last exit of %s" % get_id())
		return  # always keep at least one exit
	_output_rows.remove_at(port)
	remove_child(row)
	row.queue_free()
	_refresh_slots()
	_update_color()
	reset_size()
	output_removed.emit(port)  # main.gd fixes the wires and records the undo step


func output_count() -> int:
	return _output_rows.size()


func get_output_label(port: int) -> String:
	return (_output_rows[port].get_child(0) as LineEdit).text


func set_output_label(port: int, text: String) -> void:
	(_output_rows[port].get_child(0) as LineEdit).text = text
	_update_color()


## Conditions are trimmed; option texts are not (a text may need its spaces).
func get_output_condition(port: int) -> String:
	return (_output_rows[port].get_child(1) as LineEdit).text.strip_edges()


func set_output_condition(port: int, text: String) -> void:
	var le := _output_rows[port].get_child(1) as LineEdit
	le.text = text
	_tint_condition(le)
	_update_color()


## Make sure the node has at least `count` exits (used when loading).
func ensure_outputs(count: int) -> void:
	while _output_rows.size() < count:
		add_output()


## A node "has options" when it isn't a plain next: several exits,
## or one exit with option text or a condition.
func has_options() -> bool:
	if outputs_hidden():
		return false
	if _output_rows.size() > 1:
		return true
	return _output_rows.size() == 1 and (get_output_label(0).strip_edges() != "" or get_output_condition(0) != "")


# ------------------------------------------------------------------ type

func get_type() -> String:
	return _node_type


## Change the node's type: its colour and which fields/options are shown.
## Hidden fields keep their text, so switching back brings it back.
func set_type(type_name: String) -> void:
	if type_name != "" and not _types.has(type_name):
		Log.warn("type", "Unknown node type '%s' on %s, using Auto" % [type_name, get_id()])
		type_name = ""
	_node_type = type_name
	var hidden_fields: Array = _types.get(type_name, {}).get("hide", [])
	for field_name in _field_boxes:
		_field_boxes[field_name].visible = not hidden_fields.has(field_name)
	var hide_options := hidden_fields.has("options")
	for row in _output_rows:
		row.visible = not hide_options
	_add_button.visible = not hide_options
	_refresh_slots()
	_current_color = ""  # force a recolour
	_update_color()
	size = Vector2(size.x, _dragged_height)  # shrink to fit (or to the height you dragged it to)
	Log.d("type", "%s is now type '%s' (hidden_fields: %s)" % [get_id(), type_name if type_name != "" else "Auto", hidden_fields])


## True when this node's type hides its input (e.g. Start): nothing can lead into it.
func input_hidden() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("input")


## True when this node's type hides the options (e.g. End): it has no exits.
func outputs_hidden() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("options")


# ---------------------------------------------------------------- visuals

## A filled-in condition gets a yellow tint so conditional options stand out.
func _tint_condition(le: LineEdit) -> void:
	le.modulate = Color(1.0, 0.9, 0.55) if le.text.strip_edges() != "" else Color.WHITE


## Colour from the first rule in node_types.json that matches this node.
func _update_color() -> void:
	var hex := _fallback_color
	var type_color := str(_types.get(_node_type, {}).get("color", ""))
	if type_color != "":
		hex = type_color  # a chosen type decides the colour
	else:
		for rule in _color_rules:
			if _rule_matches(rule):
				hex = str(rule["color"])
				break
	if hex != _current_color:
		_current_color = hex
		_apply_color(hex)
		if Log.on():  # has_options() and the message only matter when logging
			Log.d("colour", "%s -> %s (has options: %s)" % [get_id(), hex, has_options()])


## For an Auto node: the type the first matching colour rule gives it ("type" in the rule), or "".
func type_from_rules() -> String:
	for rule in _color_rules:
		if _rule_matches(rule):
			var t := str(rule.get("type", ""))
			return t if _types.has(t) else ""
	return ""


func _rule_matches(rule: Dictionary) -> bool:
	var id := get_id().to_lower()
	if rule.has("id_starts_with") and not _any_match(rule["id_starts_with"], func(n): return id.begins_with(n)):
		return false
	if rule.has("id_contains") and not _any_match(rule["id_contains"], func(n): return id.contains(n)):
		return false
	if rule.has("has_options") and bool(rule["has_options"]) != has_options():
		return false
	return true


## True if `test` passes for the text (or any text in the list), compared in lower case.
func _any_match(needles, test: Callable) -> bool:
	if not needles is Array:
		needles = [needles]
	for n in needles:
		if test.call(str(n).to_lower()):
			return true
	return false


func _refresh_slots() -> void:
	clear_all_slots()
	set_slot(0, not input_hidden(), 0, PORT_COLOR, false, 0, PORT_COLOR)  # no entry dot for e.g. Start
	var hide_outputs := outputs_hidden()
	for row in _output_rows:
		set_slot(row.get_index(), false, 0, PORT_COLOR, not hide_outputs, 0, PORT_COLOR)
		# the remove button is greyed out when this is the only exit
		(row.get_child(2) as Button).disabled = _output_rows.size() <= 1
		row.queue_redraw()  # which rows are striped depends on their order


## With several options, every other option row gets a lighter band across the whole
## node, up to its exit dot, so it's easy to see which wire belongs to which option.
func _draw_option_stripe(row: Control) -> void:
	var port := _output_rows.find(row)
	if port == -1 or port % 2 == 1 or _output_rows.size() < 2 or outputs_hidden():
		return
	var gap := float(get_theme_constant("separation"))
	# the row draws it under its text boxes, stretched from the node's left edge to its right edge
	row.draw_rect(Rect2(Vector2(-row.position.x, -gap / 2.0), Vector2(size.x, row.size.y + gap)), OPTION_STRIPE)


## Godot's default node background is see-through, so wires behind a node show through
## its text. Use the same style with a fully opaque background instead.
func _make_opaque() -> void:
	for style_name in ["panel", "panel_selected"]:
		var sb := get_theme_stylebox(style_name)
		var solid: StyleBoxFlat
		if sb is StyleBoxFlat:
			solid = sb.duplicate()
		else:
			solid = StyleBoxFlat.new()
			solid.bg_color = Color(0.12, 0.12, 0.13)
			solid.set_content_margin_all(12)
		solid.bg_color.a = 1.0
		add_theme_stylebox_override(style_name, solid)


## The node's current colour (used by the minimap).
func get_color() -> Color:
	if Color.html_is_valid(_current_color):
		return Color.html(_current_color)
	return Color.GRAY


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
