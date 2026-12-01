extends VBoxContainer
## A text box with a pick-list: type freely, or
##   - pick from suggestions while typing (click one, or Up/Down + Enter/Tab),
##   - open the full list with the arrow button,
##   - press "+" to add what you typed to the list for good.

signal value_changed(text: String)

const Log = preload("res://scripts/debug_log.gd")

const MAX_SUGGESTIONS := 6

var field_name := ""
var lists  # value_lists.gd instance
var edit: LineEdit

var _drop_button: Button
var _add_button: Button
var _suggest_box: VBoxContainer
var _menu: PopupMenu
var _suggestions: Array = []
var _highlight := 0


func setup(p_field_name: String, p_lists) -> void:
	field_name = p_field_name
	lists = p_lists

	var row := HBoxContainer.new()
	add_child(row)

	edit = LineEdit.new()
	edit.placeholder_text = "type or pick..."
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(_on_typed)
	edit.text_submitted.connect(func(_t: String): _accept_highlight())
	edit.gui_input.connect(_on_edit_input)
	edit.focus_exited.connect(_on_focus_lost)
	edit.focus_entered.connect(_refresh_suggestions)  # show the list right away
	row.add_child(edit)

	_drop_button = Button.new()
	_drop_button.text = "▼"  # always visible, even if the theme has no arrow icon
	_drop_button.custom_minimum_size = Vector2(28, 0)
	_drop_button.tooltip_text = "Pick from the list"
	_drop_button.focus_mode = Control.FOCUS_NONE
	_drop_button.pressed.connect(_open_menu)
	row.add_child(_drop_button)

	_add_button = Button.new()
	_add_button.text = "+"
	_add_button.tooltip_text = "Add this to the list"
	_add_button.focus_mode = Control.FOCUS_NONE
	_add_button.pressed.connect(_add_current)
	row.add_child(_add_button)

	_suggest_box = VBoxContainer.new()
	_suggest_box.visible = false
	add_child(_suggest_box)

	_menu = PopupMenu.new()
	_menu.index_pressed.connect(func(i: int): _pick(_menu.get_item_text(i)))
	add_child(_menu)

	_update_add_button()


func get_value() -> String:
	return edit.text


func set_value(value: String) -> void:
	edit.text = value
	_update_add_button()


# ------------------------------------------------------------ typing

func _on_typed(_t: String) -> void:
	_refresh_suggestions()
	_update_add_button()
	value_changed.emit(edit.text)


func _refresh_suggestions() -> void:
	for child in _suggest_box.get_children():
		_suggest_box.remove_child(child)
		child.queue_free()
	_highlight = 0
	_suggestions = []
	if lists and edit.has_focus():
		if edit.text.strip_edges() == "":
			_suggestions = lists.values(field_name).slice(0, MAX_SUGGESTIONS)  # empty box: show the list
		else:
			_suggestions = lists.matches(field_name, edit.text).slice(0, MAX_SUGGESTIONS)

	for i in _suggestions.size():
		var b := Button.new()
		b.text = _suggestions[i]
		b.flat = true
		b.toggle_mode = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE  # so clicking it doesn't take focus from the text box
		b.pressed.connect(_pick.bind(_suggestions[i]))
		_suggest_box.add_child(b)
	if edit.has_focus() and Log.on():  # skip building the message in release builds
		Log.d("combo", "'%s' suggestions for '%s': %s" % [field_name, edit.text, _suggestions])
	_show_suggestions(not _suggestions.is_empty())


func _show_suggestions(open: bool) -> void:
	_suggest_box.visible = open
	_paint_highlight()
	# let the node shrink back when the list closes
	var node := _find_graph_node()
	if node:
		node.size = Vector2(node.size.x, 0)


func _paint_highlight() -> void:
	for i in _suggest_box.get_child_count():
		(_suggest_box.get_child(i) as Button).set_pressed_no_signal(i == _highlight)


func _on_edit_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or not _suggest_box.visible:
		return
	match k.keycode:
		KEY_DOWN:
			_highlight = (_highlight + 1) % _suggestions.size()
			_paint_highlight()
		KEY_UP:
			_highlight = (_highlight - 1 + _suggestions.size()) % _suggestions.size()
			_paint_highlight()
		KEY_TAB:
			_accept_highlight()
		KEY_ESCAPE:
			_show_suggestions(false)
		_:
			return
	edit.accept_event()


func _accept_highlight() -> void:
	if _suggest_box.visible and _highlight < _suggestions.size():
		_pick(_suggestions[_highlight])


func _pick(value: String) -> void:
	Log.d("combo", "'%s' picked: %s" % [field_name, value])
	edit.text = value
	edit.caret_column = value.length()
	_suggestions = []
	_show_suggestions(false)
	_update_add_button()
	value_changed.emit(value)


func _on_focus_lost() -> void:
	_show_suggestions(false)
	if lists:
		lists.learn(field_name, edit.text)


# -------------------------------------------------------- list / add

func _open_menu() -> void:
	Log.d("combo", "Opening full list for '%s'" % field_name)
	_menu.clear()
	var all: Array = lists.values(field_name) if lists else []
	for v in all:
		_menu.add_item(v)
	if all.is_empty():
		_menu.add_item("(list is empty: type a name and press +)")
		_menu.set_item_disabled(0, true)
	var pos := _drop_button.get_global_position() + Vector2(0, _drop_button.get_global_rect().size.y)
	if not get_viewport().gui_embed_subwindows:
		pos += Vector2(get_window().position)
	_menu.position = Vector2i(pos)
	_menu.popup()


func _add_current() -> void:
	if lists:
		lists.add(field_name, edit.text)
		Log.d("combo", "Added '%s' to the '%s' list" % [edit.text, field_name])
	_update_add_button()


func _update_add_button() -> void:
	var v := edit.text.strip_edges()
	_add_button.disabled = v == "" or (lists != null and lists.is_saved(field_name, v))


func _find_graph_node() -> GraphNode:
	var n := get_parent()
	while n and not n is GraphNode:
		n = n.get_parent()
	return n as GraphNode
