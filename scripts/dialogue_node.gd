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
##
## Level of detail (lod.gd decides which): a full node has all its text boxes. A light
## node has empty rows of exactly the same sizes instead, so it's just as big and its dots
## are in the same places (wires end where they would on the full node), and it keeps
## its values in _data. Building and laying out the text boxes is most of what a node
## costs, so nodes far from the view are light. Everything outside reads and writes a
## node through the same functions (get_id, get_field, set_field, get_output_label...),
## whichever it is; only a full node can be clicked into and typed in.

## The user edited something (used for undo).
signal changed
signal output_removed(port: int)
## The id was edited and the user moved on (Enter or clicked elsewhere).
signal id_finished

const ComboField = preload("res://scripts/combo_field.gd")
const Log = preload("res://scripts/debug_log.gd")
# (colours and sizes come from the theme: theme.gd, colour.node.* and colour.wire.port)
const CONDITION_TOOLTIP := "Only show this option when this is true, e.g.\n  has_key\n  gold >= 10\n  reputation >= 3 and not angry\nLeave empty to always show it."
## How much of an option row the option text gets; the condition gets the rest. A sum of
## halves (19/32), so Godot's container shares out every pixel: with 1.4 to 1 it lost one.
const OPTION_TEXT_SHARE := 0.59375

## Two of the canvas' big squares, so nodes line up with the grid.
const WIDTH := 400.0

var _id_edit: LineEdit
var _editors := {}               # field name -> the Control that edits it
var _output_rows: Array[Control] = []
var _add_button: Control         # the "+ Add option" button (a placeholder on a light node)
var _color_rules: Array = []
var _fallback_color := ""
var _current_color := ""
var _lists  # value_lists.gd: pick-lists for combo fields
var _types := {}                 # node types from node_types.json: name -> {color, hide}
var _node_type := ""             # "" = Auto (coloured by color_rules)
var _field_boxes := {}           # field name -> the row (label + editor), so it can be hidden
var dragged_size := Vector2.ZERO # how big you made the node by dragging its corner (0 = as its rows need)

## A full row's minimum size: "id", "option", "add" and each field name (measure_rows()).
static var row_sizes := {}
## Sizes inside the full rows, so a light node can draw what they look like (measure_rows()).
static var row_parts := {}
static var _tinted_boxes := {}   # tint -> the text box style with that tint (drawn by light nodes)
var full := true
var _data := {"id": "", "fields": {}, "options": [""], "conditions": [""]}  # a light node's values
var _fields: Array = []          # the field definitions (from node_types.json)
var _field_types := {}           # field name -> its type ("string", "multiline", "bool"...)
var _field_options := {}         # enum field -> its choices
var _field_steps := {}           # number field -> its step


## light: start as a light node (when the row sizes are known).
func setup(internal_name: String, id: String, fields: Array, color_hex: String, color_rules: Array = [], lists = null, types: Dictionary = {}, light := false) -> void:
	_lists = lists
	_types = types
	name = internal_name
	title = id
	resizable = true
	resize_end.connect(func(_size: Vector2):  # remembered (the canvas itself resizes it while you drag)
		var least := get_combined_minimum_size()
		dragged_size = Vector2(size.x if size.x > least.x else 0.0, size.y if size.y > least.y else 0.0))
	custom_minimum_size = Vector2(WIDTH, 0)
	_make_opaque()
	_fallback_color = color_hex
	_color_rules = color_rules
	_fields = fields
	_data["id"] = id
	for field in fields:
		var field_name := str(field.get("name", "?"))
		_field_types[field_name] = str(field.get("type", "string"))
		_field_options[field_name] = field.get("options", []).map(func(o): return str(o))
		_field_steps[field_name] = float(field.get("step", 1))
		if field.has("default"):
			_data["fields"][field_name] = _normalized(field_name, str(field["default"]))
	if light and not row_sizes.is_empty():
		full = false
		_build_light()
	else:
		_build_full()
	_update_color()


## The text boxes: the id row, a row per field, the "+ Add option" button and a row per option.
func _build_full() -> void:
	var id_row := HBoxContainer.new()
	var id_label := Label.new()
	id_label.text = "id"
	_id_edit = LineEdit.new()
	_id_edit.text = _data["id"]
	_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_id_edit.text_changed.connect(_on_id_changed)
	_id_edit.text_submitted.connect(func(_t: String): id_finished.emit())
	_id_edit.focus_exited.connect(func(): id_finished.emit())
	_watch(_id_edit)
	id_row.add_child(id_label)
	id_row.add_child(_id_edit)
	add_child(id_row)

	for field in _fields:
		_add_field(field)
	for field_name in _data["fields"]:
		set_field(field_name, _data["fields"][field_name])

	var add_button := Button.new()
	add_button.text = "+ Add option"
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.pressed.connect(func():
		add_output()
		changed.emit())
	_add_button = add_button
	add_child(_add_button)

	var options: Array = _data["options"]
	var conditions: Array = _data["conditions"]
	for port in options.size():  # a new node has one exit: a plain "next"
		add_output()
		set_output_label(port, options[port])
		set_output_condition(port, conditions[port])


## Empty rows of the same sizes as the full node's rows (see row_sizes).
func _build_light() -> void:
	var id_row := _placeholder("id")
	id_row.draw.connect(_draw_id_row.bind(id_row))
	add_child(id_row)
	for field in _fields:
		var field_name := str(field.get("name", "?"))
		var box := _placeholder(field_name)
		if _field_types[field_name] == "multiline":
			box.size_flags_vertical = Control.SIZE_EXPAND_FILL  # (gets the extra room, like the text box)
		box.draw.connect(_draw_field_row.bind(box, field_name))
		add_child(box)
		_field_boxes[field_name] = box
	_add_button = _placeholder("add")
	_add_button.draw.connect(_draw_add_row.bind(_add_button))
	add_child(_add_button)
	for port in _data["options"].size():
		_add_light_row()


func _placeholder(key: String) -> Control:
	var c := Control.new()
	c.custom_minimum_size = row_sizes.get(key, Vector2(0, 30))
	c.set_meta("row_key", key)  # (restyle() sizes it again when the theme changes)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks go to the node (select, drag)
	return c


func _add_light_row() -> void:
	var row := _placeholder("option")
	row.draw.connect(_draw_option_stripe.bind(row))
	row.draw.connect(_draw_option_row.bind(row))
	add_child(row)
	move_child(row, _add_button.get_index())
	_output_rows.append(row)
	_refresh_slots()


## Switch to a light node (keeps every value, the size and the type).
func make_light() -> void:
	if not full or row_sizes.is_empty():
		return
	_data = values()
	var keep := size
	full = false
	_clear_rows()
	_build_light()
	_reapply(keep)


## Switch to a full node with all its text boxes again.
func make_full() -> void:
	if full:
		return
	var keep := size
	full = true
	_clear_rows()
	_build_full()
	_reapply(keep)  # (no fade: the light node drew the same picture, so a fade is a flash)


func _clear_rows() -> void:
	for child in get_children():  # (the title bar isn't one of them: its things stay)
		remove_child(child)
		child.queue_free()
	_editors.clear()
	_field_boxes.clear()
	_output_rows.clear()
	_id_edit = null
	_add_button = null


## As big as you dragged it, or as its rows need when that's more (or you didn't drag it).
func fit() -> void:
	size = dragged_size


func _reapply(keep: Vector2) -> void:
	var color := _current_color
	set_type(_node_type, true)  # which rows are shown, the dots and the colour
	if _current_color != color:
		_update_color()
	size = keep


## Every value as text: {"id", "type", "fields", "options", "conditions"} (what a light
## node keeps, and what an undo step stores).
func values() -> Dictionary:
	var values := {"id": get_id(), "type": _node_type, "fields": {}, "options": [], "conditions": []}
	for field_name in _field_types:
		values["fields"][field_name] = get_field(field_name)
	for port in output_count():
		values["options"].append(get_output_label(port))
		values["conditions"].append(get_output_condition(port))
	return values


## What a field's editor turns a value into (so a light node gives back the same text).
func _normalized(field_name: String, value: String, old := "") -> String:
	match _field_types.get(field_name, "string"):
		"bool":
			return "true" if value.strip_edges().to_lower() in ["true", "1", "yes"] else "false"
		"enum":
			return value if _field_options[field_name].has(value) else old
		"number":
			return String.num(snappedf(value.to_float(), _field_steps[field_name])) if value.is_valid_float() else old
	return value


## A light node's value when it was never set: what the empty editor would say.
func _empty_value(field_name: String) -> String:
	match _field_types.get(field_name, "string"):
		"bool":
			return "false"
		"enum":
			return _field_options[field_name][0] if not _field_options[field_name].is_empty() else ""
		"number":
			return "0"
	return ""


func _on_id_changed(new_text: String) -> void:
	title = new_text
	_update_color()


func get_id() -> String:
	return (_id_edit.text if full else str(_data["id"])).strip_edges()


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
	label.theme_type_variation = "BWFieldLabel"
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


## Every value is read and written as text, which is what ends up in the CSV.
func get_field(field_name: String) -> String:
	if not full:
		if not _field_types.has(field_name):
			return ""
		return str(_data["fields"].get(field_name, _empty_value(field_name)))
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
	if not full:
		if _field_types.has(field_name):
			_data["fields"][field_name] = _normalized(field_name, value, get_field(field_name))
			if _field_boxes.has(field_name):
				_field_boxes[field_name].queue_redraw()
		return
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
	if not full:
		_data["options"].append("")
		_data["conditions"].append("")
		_add_light_row()
		_update_color()
		return
	var row := HBoxContainer.new()

	var text_edit := LineEdit.new()
	text_edit.placeholder_text = "option (empty = just next)"
	text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_edit.size_flags_stretch_ratio = OPTION_TEXT_SHARE
	text_edit.text_changed.connect(func(_t: String): _update_color())

	var cond_edit := LineEdit.new()
	cond_edit.placeholder_text = "if... (optional)"
	cond_edit.tooltip_text = CONDITION_TOOLTIP
	cond_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cond_edit.size_flags_stretch_ratio = 1.0 - OPTION_TEXT_SHARE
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
	if not full:
		_data["options"].remove_at(port)
		_data["conditions"].remove_at(port)
	remove_child(row)
	row.queue_free()
	_refresh_slots()
	_update_color()
	fit()
	output_removed.emit(port)  # main.gd fixes the wires and records the undo step


func output_count() -> int:
	return _output_rows.size()


func get_output_label(port: int) -> String:
	if not full:
		return str(_data["options"][port])
	return (_output_rows[port].get_child(0) as LineEdit).text


func set_output_label(port: int, text: String) -> void:
	if not full:
		_data["options"][port] = text
		_output_rows[port].queue_redraw()
	else:
		(_output_rows[port].get_child(0) as LineEdit).text = text
	_update_color()


## Conditions are trimmed; option texts are not (a text may need its spaces).
func get_output_condition(port: int) -> String:
	if not full:
		return str(_data["conditions"][port]).strip_edges()
	return (_output_rows[port].get_child(1) as LineEdit).text.strip_edges()


func set_output_condition(port: int, text: String) -> void:
	if not full:
		_data["conditions"][port] = text
		_output_rows[port].queue_redraw()
		_update_color()
		return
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
## Hidden fields keep their text, so switching back brings it back. (Text in a node that
## becomes a pointer moves to a node of its own: BWNodes.split_pointer().)
func set_type(type_name: String, quiet := false) -> void:
	if type_name != "" and not _types.has(type_name):
		Log.warn("type", "Unknown node type '%s' on %s, using Auto" % [type_name, get_id()])
		type_name = ""
	_node_type = type_name
	var hidden_fields: Array = _types.get(type_name, {}).get("hide", [])
	for field_name in _field_boxes:
		_field_boxes[field_name].visible = not (hidden_fields.has(field_name) or is_pointer())
	var hide_options := outputs_hidden() or single_exit()
	for row in _output_rows:
		row.visible = not hide_options
	_add_button.visible = not hide_options
	_refresh_slots()
	_current_color = ""  # force a recolour
	_update_color()
	fit()
	if not quiet:
		Log.d("type", "%s is now type '%s' (hidden_fields: %s)" % [get_id(), type_name if type_name != "" else "Auto", hidden_fields])


## True when this node's type hides its input (e.g. Start): nothing can lead into it.
func input_hidden() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("input")


## True when this node's type hides the options (e.g. End): it has no exits.
func outputs_hidden() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("options")


## True when this node's type has exactly one exit, a plain "next" (e.g. Start): its dot is
## on the id row and there are no option rows.
func single_exit() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("choices")


## True when this node's type hides every field (e.g. Start and End): it only points to a branch.
func is_pointer() -> bool:
	return _types.get(_node_type, {}).get("hide", []).has("fields")


## Something was written in this node: a text in one of its fields, an option or a condition.
## (A speaker alone doesn't count: without a text there's no line.)
func has_content() -> bool:
	for field in _fields:
		var field_name := str(field.get("name", "?"))
		if _field_types[field_name] in ["string", "multiline"]:
			var value := get_field(field_name)
			if value.strip_edges() != "" and value != str(field.get("default", "")):
				return true
	return has_choices()


## An option text or a condition, or (when the type can have exits) several exits.
func has_choices() -> bool:
	if output_count() > 1 and not outputs_hidden():
		return true
	for port in output_count():
		if get_output_label(port).strip_edges() != "" or get_output_condition(port) != "":
			return true
	return false


## Empty every field and leave one plain exit.
func clear_content() -> void:
	for field_name in _field_types:
		set_field(field_name, _empty_value(field_name))
	while _output_rows.size() > 1:
		var row: Control = _output_rows.pop_back()
		remove_child(row)
		row.queue_free()
		if not full:
			_data["options"].pop_back()
			_data["conditions"].pop_back()
	set_output_label(0, "")
	set_output_condition(0, "")
	dragged_size = Vector2.ZERO


# ---------------------------------------------------------------- visuals

## A filled-in condition gets a yellow tint so conditional options stand out.
func _tint_condition(le: LineEdit) -> void:
	le.modulate = BWTheme.colour("colour.node.condition_tint") if le.text.strip_edges() != "" else Color.WHITE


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
	var port_colour := BWTheme.colour("colour.wire.port")
	set_slot(0, not input_hidden(), 0, port_colour, single_exit(), 0, port_colour)  # no entry dot for e.g. Start
	var hide_outputs := outputs_hidden() or single_exit()
	for row in _output_rows:
		set_slot(row.get_index(), false, 0, port_colour, not hide_outputs, 0, port_colour)
		if full:  # the remove button is greyed out when this is the only exit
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
	row.draw_rect(Rect2(Vector2(-row.position.x, -gap / 2.0), Vector2(size.x, row.size.y + gap)), BWTheme.colour("colour.node.option_stripe"))


## Godot's default node background is see-through, so wires behind a node show through
## its text. Use the same style with a fully opaque background instead.
## (Made once and shared by every node: making them per node was a good part of what
## opening a big chart cost.)
static var _opaque := {}


func _make_opaque() -> void:
	for style_name in ["panel", "panel_selected"]:
		if not _opaque.has(style_name):
			var solid: StyleBoxFlat = get_theme_stylebox(style_name).duplicate()
			solid.bg_color = BWTheme.colour("colour.node.background")
			solid.bg_color.a = 1.0
			_opaque[style_name] = solid
		add_theme_stylebox_override(style_name, _opaque[style_name])


## The node's current colour (used by the minimap).
func get_color() -> Color:
	if Color.html_is_valid(_current_color):
		return Color.html(_current_color)
	return Color.GRAY


## Title bar styles per colour, shared by every node of that colour.
static var _title_styles := {}


func _apply_color(hex: String) -> void:
	if hex == "" or not Color.html_is_valid(hex):
		return
	if not _title_styles.has(hex):
		var base := Color.html(hex)
		var pair := {}
		for style_name in ["titlebar", "titlebar_selected"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = base if style_name == "titlebar" else base.lightened(0.25)
			sb.content_margin_left = 10
			sb.content_margin_right = 10
			sb.content_margin_top = 6
			sb.content_margin_bottom = 6
			sb.corner_radius_top_left = int(BWTheme.size("size.radius.node_title"))
			sb.corner_radius_top_right = sb.corner_radius_top_left
			pair[style_name] = sb
		_title_styles[hex] = pair
	for style_name in ["titlebar", "titlebar_selected"]:
		add_theme_stylebox_override(style_name, _title_styles[hex][style_name])


# ------------------------------------------------------- light node drawing
# What the full rows look like, drawn with the same theme (no text boxes are made).
# The rectangles follow the containers' own rules: an HBox puts its parts side by side with
# "separation" between them, a VBox stacks them; parts that expand share the rest.

func _font(c: Control, type: String) -> Font:
	return c.get_theme_font("font", type)


func _font_size(c: Control, type: String) -> int:
	return c.get_theme_font_size("font_size", type)


## A text box (LineEdit look) with its text, or its placeholder text when empty.
func _draw_box(c: Control, r: Rect2, text: String, placeholder := "", tint := Color.WHITE) -> void:
	var sb := c.get_theme_stylebox("normal", "LineEdit")
	if tint != Color.WHITE and sb is StyleBoxFlat:  # a full text box is tinted as a whole, box too
		if not _tinted_boxes.has(tint):
			var tinted: StyleBoxFlat = sb.duplicate()
			tinted.bg_color *= tint
			tinted.border_color *= tint
			_tinted_boxes[tint] = tinted
		sb = _tinted_boxes[tint]
	c.draw_style_box(sb, r)
	var empty := text == ""
	var col: Color = c.get_theme_color("font_placeholder_color" if empty else "font_color", "LineEdit") * tint
	_draw_line_text(c, r, sb, placeholder if empty else text, col, "LineEdit")


## One line of text inside a box, cut off where the box ends (like a text box does).
func _draw_line_text(c: Control, r: Rect2, sb: StyleBox, text: String, col: Color, type: String, centred := false) -> void:
	if text == "":
		return
	var font := _font(c, type)
	var fs := _font_size(c, type)
	var left := sb.get_margin(SIDE_LEFT) if sb else 0.0
	var right := sb.get_margin(SIDE_RIGHT) if sb else 0.0
	var width := maxf(1.0, r.size.x - left - right)
	text = text.replace("\n", " ")
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		var lo := 0
		var hi := text.length()
		while lo < hi:  # the longest start of the text that fits
			var mid := (lo + hi + 1) / 2
			if font.get_string_size(text.left(mid), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
				lo = mid
			else:
				hi = mid - 1
		text = text.left(lo)
	var y := r.position.y + (r.size.y - font.get_height(fs)) / 2.0 + font.get_ascent(fs)
	var align := HORIZONTAL_ALIGNMENT_CENTER if centred else HORIZONTAL_ALIGNMENT_LEFT
	c.draw_string(font, Vector2(r.position.x + left, y), text, align, width, fs, col)


## The text of a multiline box, with every line where TextEdit puts it: it wraps a little
## before the edge, and earlier still when the text doesn't fit: then there's a scrollbar.
func _draw_wrapped_text(c: Control, r: Rect2, sb: StyleBox, text: String) -> void:
	var font := _font(c, "TextEdit")
	var fs := _font_size(c, "TextEdit")
	var inner := Rect2(r.position + sb.get_offset(), r.size - sb.get_minimum_size())
	var row_h := int(font.get_height(fs)) + c.get_theme_constant("line_spacing", "TextEdit")
	var rows := int(inner.size.y / row_h)
	var para := TextParagraph.new()
	para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	para.width = inner.size.x - c.get_theme_constant("wrap_offset", "TextEdit")
	if text != "":
		para.add_string(text, font, fs)
	var too_long := para.get_line_count() > rows
	if too_long:
		var bar_w: float = row_parts.get("scrollbar", 8.0)
		para.width -= bar_w
		# the scrollbar, at the top, as long as Godot makes it
		var grabber := c.get_theme_stylebox("grabber", "VScrollBar")
		var track := c.get_theme_stylebox("scroll", "VScrollBar")
		var least := grabber.get_minimum_size().y
		var room := inner.size.y - track.get_minimum_size().y - least
		var length := room * (inner.size.y / row_h) / para.get_line_count() + least
		c.draw_style_box(grabber, Rect2(r.end.x - bar_w, inner.position.y + track.get_margin(SIDE_TOP), bar_w, length))
	# the last line may be cut in half by the box's edge (only then: clipping costs a draw call)
	RenderingServer.canvas_item_set_clip(c.get_canvas_item(), too_long)
	var colour := c.get_theme_color("font_color", "TextEdit")
	for i in mini(para.get_line_count(), rows + 1):
		var y := i * row_h + int((row_h - para.get_line_size(i).y) / 2.0)
		para.draw_line(c.get_canvas_item(), inner.position + Vector2(0, y), i, colour)


func _draw_button(c: Control, r: Rect2, text: String, disabled := false) -> void:
	var sb := c.get_theme_stylebox("disabled" if disabled else "normal", "Button")
	c.draw_style_box(sb, r)
	_draw_line_text(c, r, sb, text, c.get_theme_color("font_disabled_color" if disabled else "font_color", "Button"), "Button", true)


func _draw_id_row(c: Control) -> void:
	var label_w: float = row_parts.get("id_label", Vector2(16, 0)).x
	var font := _font(c, "Label")
	var fs := _font_size(c, "Label")
	var y := (c.size.y - font.get_height(fs)) / 2.0 + font.get_ascent(fs)
	c.draw_string(font, Vector2(0, y), "id", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c.get_theme_color("font_color", "Label"))
	var x: float = label_w + row_parts.get("hsep", 4.0)
	_draw_box(c, Rect2(x, 0, c.size.x - x, c.size.y), str(_data["id"]))


func _draw_field_row(c: Control, field_name: String) -> void:
	var label_size: Vector2 = row_parts.get("label:" + field_name, Vector2(0, 20))
	var font := _font(c, "Label")
	var fs := _font_size(c, "Label")
	var y := (label_size.y - font.get_height(fs)) / 2.0 + font.get_ascent(fs)
	c.draw_string(font, Vector2(0, y), field_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BWTheme.colour("colour.node.field_label"))
	var top: float = label_size.y + row_parts.get("vsep", 4.0)
	var r := Rect2(0, top, c.size.x, c.size.y - top)
	var value := get_field(field_name)
	match _field_types.get(field_name, "string"):
		"multiline":
			var sb := c.get_theme_stylebox("normal", "TextEdit")
			c.draw_style_box(sb, r)
			_draw_wrapped_text(c, r, sb, value)
		"combo":
			var drop_w: float = row_parts.get("combo_drop", 28.0)
			var add_w: float = row_parts.get("combo_add", 28.0)
			var sep: float = row_parts.get("hsep", 4.0)
			var h: float = row_parts.get("combo_edit", Vector2(0, r.size.y)).y
			var er := Rect2(r.position, Vector2(r.size.x - drop_w - add_w - 2.0 * sep, h))
			_draw_box(c, er, value, "type or pick...")
			_draw_button(c, Rect2(er.end.x + sep, r.position.y, drop_w, h), "▼")
			_draw_button(c, Rect2(er.end.x + 2.0 * sep + drop_w, r.position.y, add_w, h), "+", value == "" or (_lists != null and _lists.is_saved(field_name, value)))
		"enum":
			var sb := c.get_theme_stylebox("normal", "OptionButton")
			c.draw_style_box(sb, r)
			_draw_line_text(c, r, sb, value, c.get_theme_color("font_color", "OptionButton"), "OptionButton")
			var arrow := c.get_theme_icon("arrow", "OptionButton")
			if arrow:
				c.draw_texture(arrow, Vector2(r.end.x - arrow.get_width() - sb.get_margin(SIDE_RIGHT), r.position.y + (r.size.y - arrow.get_height()) / 2.0))
		"bool":
			var icon := c.get_theme_icon("checked" if value == "true" else "unchecked", "CheckBox")
			if icon:
				c.draw_texture(icon, Vector2(r.position.x, r.position.y + (r.size.y - icon.get_height()) / 2.0))
		_:
			_draw_box(c, r, value)


func _draw_add_row(c: Control) -> void:
	_draw_button(c, Rect2(Vector2.ZERO, c.size), "+ Add option")


func _draw_option_row(c: Control) -> void:
	var port := _output_rows.find(c)
	if port == -1:
		return
	var sep: float = row_parts.get("hsep", 4.0)
	var remove_w: float = row_parts.get("remove", Vector2(24, 0)).x
	var avail := c.size.x - remove_w - 2.0 * sep
	var text_w := floorf(avail * OPTION_TEXT_SHARE)  # (whole pixels, like the container)
	var cond := get_output_condition(port)
	_draw_box(c, Rect2(0, 0, text_w, c.size.y), get_output_label(port), "option (empty = just next)")
	_draw_box(c, Rect2(text_w + sep, 0, avail - text_w, c.size.y), cond, "if... (optional)", BWTheme.colour("colour.node.condition_tint") if cond != "" else Color.WHITE)
	_draw_button(c, Rect2(c.size.x - remove_w, 0, remove_w, c.size.y), "x", _output_rows.size() <= 1)


## The theme changed: forget the styles made from the old one (see restyle()).
static func clear_style_caches() -> void:
	_opaque.clear()
	_title_styles.clear()
	_tinted_boxes.clear()


## The theme changed (BWAppearance.apply_theme()): take its styles, colours and the row
## sizes measured in it (measure_rows() runs first).
func restyle() -> void:
	for style_name in ["panel", "panel_selected"]:
		remove_theme_stylebox_override(style_name)  # so _make_opaque() starts from the new theme
	_make_opaque()
	if _current_color != "":
		_apply_color(_current_color)
	_refresh_slots()
	if full:
		for row in _output_rows:
			_tint_condition(row.get_child(1) as LineEdit)
	else:
		for child in get_children():
			if child.has_meta("row_key"):
				var row := child as Control
				row.custom_minimum_size = row_sizes.get(row.get_meta("row_key"), row.custom_minimum_size)
	for child in get_children():
		(child as CanvasItem).queue_redraw()
	fit()  # the rows may need more or less room now


## Measure a full node's rows once (with these fields, in this theme), so light nodes
## can copy their sizes. `parent` is where it's measured (it needs the theme); the node is
## removed again straight away.
static func measure_rows(parent: Node, fields: Array, lists, types: Dictionary) -> void:
	var node = load("res://scripts/dialogue_node.gd").new()
	node.setup("_measure", "measure", fields, "#808080", [], lists, types)
	node.position_offset = Vector2(-100000, -100000)
	parent.add_child(node)
	var sizes := {"id": node.get_child(0).get_combined_minimum_size(),
			"option": node._output_rows[0].get_combined_minimum_size(),
			"add": node._add_button.get_combined_minimum_size()}
	for field_name in node._field_boxes:
		sizes[field_name] = node._field_boxes[field_name].get_combined_minimum_size()
	var parts := {
		"hsep": float(node.get_theme_constant("separation", "HBoxContainer")),
		"vsep": float(node.get_theme_constant("separation", "VBoxContainer")),
		"id_label": node.get_child(0).get_child(0).get_combined_minimum_size(),
		"remove": node._output_rows[0].get_child(2).get_combined_minimum_size(),
	}
	for field_name in node._field_boxes:
		var box: Control = node._field_boxes[field_name]
		parts["label:" + field_name] = box.get_child(0).get_combined_minimum_size()
		var editor = node._editors[field_name]
		if editor is ComboField:
			var row: Control = editor.get_child(0)
			parts["combo_drop"] = row.get_child(1).get_combined_minimum_size().x
			parts["combo_add"] = row.get_child(2).get_combined_minimum_size().x
			parts["combo_edit"] = row.get_child(0).get_combined_minimum_size()
		elif editor is TextEdit:
			parts["scrollbar"] = editor.get_v_scroll_bar().get_combined_minimum_size().x
	row_parts = parts
	parent.remove_child(node)
	node.free()
	row_sizes = sizes
