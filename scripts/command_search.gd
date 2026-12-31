extends Control
class_name BWCommandSearch
## Search for an action (Shift+:, or Edit > Search for an action): type part of its name,
## Enter runs it. Every action in shortcuts.gd is there with its key, and each theme as
## "Theme: <name>". A temporary window (BWEditor.temporary_window): Esc, the x or a click
## outside closes it.

var ed: BWEditor
var dialog: AcceptDialog
var _search: LineEdit
var _list: Tree
var _entries: Array = []  # [what it's called, its key or "", what it runs]


func build() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Search for an action"
	ed.temporary_window(dialog)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(520, 360)
	_search = LineEdit.new()
	_search.placeholder_text = "Type part of its name, then Enter"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String): _fill())
	_search.text_submitted.connect(func(_t: String): _run_selected())
	_search.gui_input.connect(_on_search_keys)
	box.add_child(_search)
	_list = Tree.new()
	_list.columns = 2
	_list.hide_root = true
	_list.select_mode = Tree.SELECT_ROW
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.set_column_expand(1, false)
	_list.set_column_custom_minimum_width(1, 150)
	_list.item_activated.connect(_run_selected)
	box.add_child(_list)
	dialog.add_child(box)
	add_child(dialog)


func open() -> void:
	_entries.clear()
	var sc := ed.shortcuts
	for id in sc.ids():
		if id == "edit.commands":
			continue
		var keys: Array = sc.keys(id)
		_entries.append([sc.label(id).trim_suffix("..."), BWShortcuts.pretty(keys[0]) if not keys.is_empty() else "", sc.run.bind(id)])
	BWTheme.scan()
	for theme_name in BWTheme.names():
		_entries.append(["Theme: %s" % theme_name, "", ed.apply_theme.bind(theme_name)])
	_search.text = ""
	_fill()
	dialog.popup_centered()
	_search.grab_focus()


## The entries that have every typed word in their name or key, best first: names that start
## with what you typed, then the rest in list order.
func _fill() -> void:
	_list.clear()
	var root := _list.create_item()
	var words := Array(_search.text.strip_edges().to_lower().split(" ", false))
	var starts: Array = []
	var others: Array = []
	for e in _entries:
		var hay := ("%s %s" % [e[0], e[1]]).to_lower()
		if words.any(func(w): return not hay.contains(w)):
			continue
		if not words.is_empty() and str(e[0]).to_lower().begins_with(words[0]):
			starts.append(e)
		else:
			others.append(e)
	for e in starts + others:
		var item := _list.create_item(root)
		item.set_text(0, e[0])
		item.set_text(1, e[1])
		item.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		item.set_custom_color(1, BWTheme.colour("colour.text.muted"))
		item.set_metadata(0, e[2])
	var first := root.get_first_child()
	if first != null:
		first.select(0)


## Up and Down move through the list while you type.
func _on_search_keys(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	var item := _list.get_selected()
	if k.keycode == KEY_DOWN and item != null and item.get_next() != null:
		item.get_next().select(0)
		_list.scroll_to_item(item.get_next())
		_search.accept_event()
	elif k.keycode == KEY_UP and item != null and item.get_prev() != null:
		item.get_prev().select(0)
		_list.scroll_to_item(item.get_prev())
		_search.accept_event()


func _run_selected() -> void:
	var item := _list.get_selected()
	if item == null:
		return
	var what: Callable = item.get_metadata(0)
	dialog.hide()
	what.call_deferred()  # (after the window is gone, so the action sees the canvas)
