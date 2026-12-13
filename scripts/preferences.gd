extends Control
class_name BWPreferences
## Edit > Preferences (Ctrl+,): the settings window. A list of pages on the left, the page
## on the right. Changes apply right away and are remembered (settings.cfg), so there's no
## Save button. Canvas and Tidy are the same settings as in the View menu.

const PAGES := ["General", "Appearance", "Keyboard", "Canvas", "Tidy"]
const CANVAS := [  # View menu items on the Canvas page: id, text, what it does
	[BWEditor.ViewItem.GRID, "Show grid", ""],
	[BWEditor.ViewItem.SNAP, "Snap to grid", "Nodes land on the grid when you drop them."],
	[BWEditor.ViewItem.MINIMAP, "Show minimap", "The small map in the bottom-right corner."],
	[BWEditor.ViewItem.LOOPS, "Loop wires around nodes", "Wires that go back (e.g. to a hub) go around the nodes in between."],
	[BWEditor.ViewItem.LOCK_DRAG, "Locked nodes can't be dragged", "Tidy leaves locked nodes alone either way."],
	[BWEditor.ViewItem.PROBLEM_MARKS, "Show problems on nodes", "Dead ends, nodes that can't be reached, bad conditions..."],
]
const CARD_SIZE := Vector2(190, 124)

var ed: BWEditor
var dialog: AcceptDialog
var _nav: ItemList
var _pages := {}             # page name -> its Control
var _welcome: CheckBox
var _cards: GridContainer
var _canvas_checks := {}     # ViewItem -> CheckBox
var _tidy_buttons := {}      # "compact" / "spacious" / "inside" -> CheckBox
var _search: LineEdit
var _key_rows: VBoxContainer
var _recording := {}         # {"id", "index", "button"} while waiting for a new key


func build() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Preferences"
	ed.temporary_window(dialog)
	dialog.min_size = Vector2i(860, 560)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			_stop_recording())
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 0)
	_nav = ItemList.new()
	_nav.theme_type_variation = "BWNav"  # (theme.gd: darker, roomy rows, the open page marked)
	_nav.custom_minimum_size = Vector2(176, 0)
	for p in PAGES:
		_nav.add_item(p)
	_nav.item_selected.connect(func(i: int): show_page(PAGES[i]))
	body.add_child(_nav)
	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	for p in PAGES:
		var scroll := ScrollContainer.new()
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var margin := MarginContainer.new()
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin.add_theme_constant_override("margin_left", 24)
		margin.add_theme_constant_override("margin_right", 24)
		margin.add_theme_constant_override("margin_top", 16)
		margin.add_theme_constant_override("margin_bottom", 16)
		scroll.add_child(margin)
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 12)
		margin.add_child(box)
		holder.add_child(scroll)
		_pages[p] = scroll
		_heading(box, p)
		match p:
			"General": _build_general(box)
			"Appearance": _build_appearance(box)
			"Keyboard": _build_keyboard(box)
			"Canvas": _build_canvas(box)
			"Tidy": _build_tidy(box)
	dialog.add_child(body)
	add_child(dialog)


## Open Preferences, on a page if one is given (else the one you had open last).
func open(page := "") -> void:
	BWTheme.scan()  # (theme files may have been added to the folder)
	if page == "":
		page = str(ed.get_setting("preferences_page", "General"))
	show_page(page if PAGES.has(page) else "General")
	dialog.popup_centered()


func show_page(page: String) -> void:
	_stop_recording()
	for p in PAGES:
		_pages[p].visible = p == page
	_nav.select(PAGES.find(page))
	ed.set_setting("preferences_page", page)
	match page:
		"General": _welcome.set_pressed_no_signal(ed.get_setting("welcome_on_start", false))
		"Appearance": _fill_cards()
		"Keyboard": _fill_keys()
		"Canvas": _sync_canvas()
		"Tidy": _sync_tidy()


# ---------------------------------------------------------------- building blocks

func _heading(box: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "BWHelpHeading"
	box.add_child(l)


## A small muted line. under = it explains the setting just above it: indented to line up
## with that setting's words, and close to it.
func _note(box: Control, text: String, under := false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "BWNote"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if under:
		var indent := MarginContainer.new()
		indent.add_theme_constant_override("margin_left", 28)
		indent.add_theme_constant_override("margin_top", -10)  # (tucked under its setting)
		indent.add_child(l)
		box.add_child(indent)
	else:
		box.add_child(l)
	return l


func _button(parent: Control, text: String, on_press: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- General

func _build_general(box: Control) -> void:
	_welcome = CheckBox.new()
	_welcome.text = "Show the welcome every time BranchWriter starts"
	_welcome.toggled.connect(func(on: bool): ed.set_setting("welcome_on_start", on))
	box.add_child(_welcome)
	_note(box, "Help > Welcome shows it any time.", true)
	var row := HBoxContainer.new()
	_button(row, "Open settings folder", _open_settings_folder,
		"Where BranchWriter keeps your settings (settings.cfg) and its log")
	box.add_child(row)


func _open_settings_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path("user://"))


# ---------------------------------------------------------------- Appearance

func _build_appearance(box: Control) -> void:
	_note(box, "Pick a theme; it applies right away. To make your own, duplicate one, change the copy's colours in its file, and pick it here. You can also drop a theme's .json file on the window.")
	_cards = GridContainer.new()
	_cards.columns = 3
	_cards.add_theme_constant_override("h_separation", 12)
	_cards.add_theme_constant_override("v_separation", 12)
	box.add_child(_cards)
	var row := HBoxContainer.new()
	_button(row, "Duplicate current theme", _duplicate_theme,
		"Save the whole theme in use as a new file in the themes folder, to change and pick")
	_button(row, "Reload theme", _reload_theme, "Read the theme files again and apply the one in use: after you changed its file")
	_button(row, "Open themes folder", ed.open_themes_folder)
	box.add_child(row)


func _reload_theme() -> void:
	ed.reload_theme()
	_fill_cards()


func _duplicate_theme() -> void:
	ed.duplicate_theme()
	_fill_cards()


## One card per theme: a small picture in the theme's own colours, and its name.
func _fill_cards() -> void:
	for c in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	for theme_name in BWTheme.names():
		var card := Button.new()
		card.toggle_mode = true
		card.focus_mode = Control.FOCUS_NONE
		card.custom_minimum_size = CARD_SIZE
		card.button_pressed = theme_name == BWTheme.theme_name
		card.tooltip_text = theme_name
		var colours := BWTheme.values_of(theme_name)
		var picture := Control.new()
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.draw.connect(_draw_card.bind(picture, colours, theme_name))
		card.add_child(picture)
		card.pressed.connect(func():
			ed.apply_theme(theme_name)
			_fill_cards())
		_cards.add_child(card)


func _draw_card(c: Control, v: Dictionary, theme_name: String) -> void:
	var r := Rect2(Vector2(6, 6), c.size - Vector2(12, 36))
	var radius := int(v.get("size.radius.popup", 4.0))
	var box := StyleBoxFlat.new()
	box.bg_color = v["colour.window.background"]
	box.set_corner_radius_all(radius)
	c.draw_style_box(box, r)
	c.draw_rect(Rect2(r.position, Vector2(r.size.x, 12)), v["colour.bar.background"])
	c.draw_line(r.position + Vector2(0, 12), r.position + Vector2(r.size.x, 12), v["colour.bar.line"])
	# two nodes and the wire between them, lit
	var node_r := int(v.get("size.radius.node_title", 6.0))
	for i in 2:
		var n := Rect2(r.position + Vector2(14 + i * 86, 26 + i * 10), Vector2(62, 44))
		var body := StyleBoxFlat.new()
		body.bg_color = v["colour.node.body_fallback"]
		body.set_corner_radius_all(mini(node_r, 6))
		c.draw_style_box(body, n)
		var title := StyleBoxFlat.new()
		title.bg_color = Color("#7a4fb8") if i == 0 else Color("#2f7d9e")
		title.corner_radius_top_left = mini(node_r, 6)
		title.corner_radius_top_right = mini(node_r, 6)
		c.draw_style_box(title, Rect2(n.position, Vector2(n.size.x, 10)))
	var a := r.position + Vector2(76, 52)
	var b := r.position + Vector2(100, 62)
	c.draw_polyline(PackedVector2Array([a, a + Vector2(12, 0), b - Vector2(12, 0), b]), v["colour.wire.lit"], 2.0, true)
	var font := c.get_theme_font("font", "Label")
	c.draw_string(font, Vector2(8, c.size.y - 10), theme_name, HORIZONTAL_ALIGNMENT_LEFT, c.size.x - 16, 14,
			c.get_theme_color("font_color", "Button"))


# ---------------------------------------------------------------- Keyboard

func _build_keyboard(box: Control) -> void:
	_search = LineEdit.new()
	_search.placeholder_text = "Search actions or keys"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String): _fill_keys())
	box.add_child(_search)
	_note(box, "Click a key to change it, then press the new key. Esc cancels, Backspace removes that key; + adds another key.")
	_key_rows = VBoxContainer.new()
	_key_rows.add_theme_constant_override("separation", 2)
	box.add_child(_key_rows)
	var row := HBoxContainer.new()
	_button(row, "Reset all to the standard keys", _reset_all_keys)
	box.add_child(row)


func _reset_all_keys() -> void:
	ed.shortcuts.reset_all()
	_fill_keys()


func _fill_keys() -> void:
	for c in _key_rows.get_children():
		_key_rows.remove_child(c)
		c.queue_free()
	var sc := ed.shortcuts
	var wanted := _search.text.strip_edges().to_lower()
	var last_group := ""
	for id in sc.ids():
		var key_words := " ".join(PackedStringArray(sc.keys(id).map(func(k): return BWShortcuts.pretty(k)))).to_lower()
		if wanted != "" and not (sc.label(id).to_lower().contains(wanted) or key_words.contains(wanted)):
			continue
		if sc.group(id) != last_group:
			last_group = sc.group(id)
			var g := Label.new()
			g.text = last_group.to_upper()
			g.theme_type_variation = "BWGroupLabel"
			var room := MarginContainer.new()
			room.add_theme_constant_override("margin_top", 0 if _key_rows.get_child_count() == 0 else 14)
			room.add_theme_constant_override("margin_bottom", 2)
			room.add_child(g)
			_key_rows.add_child(room)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var name_label := Label.new()
		name_label.text = sc.label(id).trim_suffix("...")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var clashing := []
		for k in sc.keys(id):
			clashing.append_array(sc.clashes(k, id).map(func(o): return sc.label(o).trim_suffix("...")))
		if not clashing.is_empty():
			var clash := Label.new()
			clash.text = "Also used by: " + ", ".join(PackedStringArray(clashing))
			clash.theme_type_variation = "BWProblemMark"
			row.add_child(clash)
		var keys: Array = sc.keys(id)
		for i in keys.size():
			var b := Button.new()
			b.custom_minimum_size = Vector2(96, 0)
			b.text = BWShortcuts.pretty(keys[i])
			b.tooltip_text = "Click, then press the new key (Esc cancels, Backspace removes it)"
			b.pressed.connect(_start_recording.bind(id, i, b))
			b.gui_input.connect(_on_record_input.bind(b))
			row.add_child(b)
		var add := Button.new()
		add.text = "+"
		add.tooltip_text = "Add another key for this"
		add.pressed.connect(_start_recording.bind(id, -1, add))
		add.gui_input.connect(_on_record_input.bind(add))
		row.add_child(add)
		var reset := Button.new()
		reset.text = "Reset"
		reset.focus_mode = Control.FOCUS_NONE
		reset.tooltip_text = "Back to: " + ", ".join(PackedStringArray(sc.defaults(id).map(func(k): return BWShortcuts.pretty(k))))
		reset.modulate.a = 1.0 if sc.is_changed(id) else 0.0  # (keeps its room, so the rows line up)
		reset.disabled = not sc.is_changed(id)
		reset.pressed.connect(func():
			sc.reset(id)
			_fill_keys())
		row.add_child(reset)
		_key_rows.add_child(row)


func _start_recording(id: String, index: int, b: Button) -> void:
	_stop_recording()
	_recording = {"id": id, "index": index, "button": b}
	ed.shortcuts.recording = true  # no shortcut runs while you press the new key
	b.text = "Press a key..."
	b.grab_focus()


func _stop_recording() -> void:
	if _recording.is_empty():
		return
	_recording = {}
	if ed and ed.shortcuts:
		ed.shortcuts.recording = false


func _on_record_input(event: InputEvent, b: Button) -> void:
	if _recording.is_empty() or _recording["button"] != b:
		return
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode in [KEY_CTRL, KEY_SHIFT, KEY_ALT, KEY_META]:
		return  # wait for the key that goes with them
	b.accept_event()
	var id: String = _recording["id"]
	var index: int = _recording["index"]
	var keys: Array = ed.shortcuts.keys(id).duplicate()
	if k.keycode == KEY_ESCAPE:
		pass
	elif k.keycode == KEY_BACKSPACE:
		if index >= 0:
			keys.remove_at(index)
			ed.shortcuts.set_keys(id, keys)
	else:
		var key := BWShortcuts.combo_of(k)
		if not keys.has(key):
			if index >= 0:
				keys[index] = key
			else:
				keys.append(key)
			ed.shortcuts.set_keys(id, keys)
	_stop_recording()
	_fill_keys.call_deferred()  # (not while this button is still handling the key)


# ---------------------------------------------------------------- Canvas

func _build_canvas(box: Control) -> void:
	for item in CANVAS:
		var check := CheckBox.new()
		check.text = item[1]
		check.toggled.connect(func(_on: bool):
			ed.toggle_view(item[0])
			_sync_canvas())
		box.add_child(check)
		_canvas_checks[item[0]] = check
		if item[2] != "":
			_note(box, item[2], true)
	_note(box, "These are the same as in the View menu.")


func _sync_canvas() -> void:
	for id in _canvas_checks:
		_canvas_checks[id].set_pressed_no_signal(ed.view_on(id))


# ---------------------------------------------------------------- Tidy

func _build_tidy(box: Control) -> void:
	var group := ButtonGroup.new()
	for style in BWEditor.TIDY_STYLES:
		var radio := CheckBox.new()
		radio.button_group = group
		radio.text = "Compact: close together" if style == "compact" else "Spacious: more room, easier to read"
		radio.toggled.connect(func(on: bool):
			if on:
				ed.tidy_choice(BWEditor.TIDY_STYLES.find(style)))
		box.add_child(radio)
		_tidy_buttons[style] = radio
	var inside := CheckBox.new()
	inside.text = "Also tidy inside each group"
	_note(box, "How far apart Tidy puts the nodes.", true)
	inside.toggled.connect(func(_on: bool):
		ed.tidy_choice(BWEditor.TIDY_INSIDE_GROUPS)
		_sync_tidy())
	box.add_child(inside)
	_tidy_buttons["inside"] = inside
	_note(box, "Off: Tidy moves each group as a whole and keeps how you arranged its inside. On: it tidies the inside of every open group first. Ctrl+T tidies.", true)


func _sync_tidy() -> void:
	var style := str(ed.get_setting("tidy_style", "spacious"))
	for s in BWEditor.TIDY_STYLES:
		_tidy_buttons[s].set_pressed_no_signal(s == style)
	_tidy_buttons["inside"].set_pressed_no_signal(ed.get_setting("tidy_inside_groups", false))
