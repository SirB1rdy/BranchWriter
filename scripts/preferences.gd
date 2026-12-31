extends Control
class_name BWPreferences
## Edit > Preferences (Ctrl+,): every setting, over the whole window. A list of pages on the
## left, the page on the right. Changes apply right away and are remembered (settings.cfg),
## so there's no Save button. Canvas and Tidy are the same settings as in the View menu, and
## Controls is the same list as Windows > Controls. Esc, the x or Close goes back.

const PAGES := ["General", "Appearance", "Keyboard", "Canvas", "Tidy", "Controls"]
const CANVAS := [  # View menu items on the Canvas page: id, text, what it does
	[BWEditor.ViewItem.GRID, "Show grid", ""],
	[BWEditor.ViewItem.SNAP, "Snap to grid", "Nodes land on the grid when you drop them."],
	[BWEditor.ViewItem.MINIMAP, "Show minimap", "The small map in the bottom-right corner."],
	[BWEditor.ViewItem.LOOPS, "Loop wires around nodes", "Wires that go back (e.g. to a hub) go around the nodes in between."],
	[BWEditor.ViewItem.LOCK_DRAG, "Locked nodes can't be dragged", "Tidy leaves locked nodes alone either way."],
	[BWEditor.ViewItem.PROBLEM_MARKS, "Show problems on nodes", "Dead ends, nodes that can't be reached, bad conditions..."],
]
const COLOURS := [  # Appearance: the theme's main colours
	["Window", "colour.window.background"], ["Bars", "colour.bar.background"],
	["Lines", "colour.bar.line"], ["Text boxes", "colour.input.background"],
	["Text", "colour.text.normal"], ["Muted text", "colour.text.muted"],
	["Accent", "colour.focus"], ["Lit wire", "colour.wire.lit"],
	["Problems", "colour.node.problem_mark"],
]
const HINT := "Changes apply right away"
const HINT_KEYS := "Click a key to change it, then press the new key. Esc cancels, Backspace removes it, + adds another."
const CONTENT_WIDTH := 900  # a page doesn't get wider than this, however big the window
const PAGE_MARGIN := 24
const CARD_SIZE := Vector2(190, 124)
const SCALE_MIN := 25    # Appearance > Interface size, in %: the slider's range,
const SCALE_MAX := 300   # its steps (SCALE_STEP) and a tick mark every SCALE_TICK
const SCALE_STEP := 25  # (sizes between these look blurry: the interface is scaled, not redrawn)
const SCALE_TICK := 25

var ed: BWEditor
var view: PanelContainer     # everything below, over the whole window
var _nav: ItemList
var _pages := {}             # page name -> its Control
var _hint: Label             # bottom left: a hint for the page, or the last message
var _reset_all: Button
var _welcome: CheckBox
var _cards: HFlowContainer
var _colours_title: Label
var _colours: HFlowContainer
var _scale: HSlider          # the size, in steps of 25% (one per tick)
var _scale_percent: SpinBox  # the same, to type an exact one
var _dragging_scale := false
var _canvas_checks := {}     # ViewItem -> CheckBox
var _tidy_buttons := {}      # "compact" / "spacious" / "inside" -> CheckBox
var _search: LineEdit
var _key_rows: VBoxContainer
var _recording := {}         # {"id", "index", "button"} while waiting for a new key


## Added to the editor itself, after the bars and the canvas, so it covers them.
func build() -> void:
	view = PanelContainer.new()
	view.theme_type_variation = "BWPage"
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.visible = false
	ed.add_child(view)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	view.add_child(column)

	var top := _bar(column, "BWTopBar")
	var title := Label.new()
	title.text = "Preferences"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.add_theme_constant_override("margin_left", BWTheme.PADDING_X)
	room.add_child(title)
	top.add_child(room)
	var x := _button(top, "x", close, "Close (Esc)")
	x.theme_type_variation = "BWBarButton"
	x.custom_minimum_size = Vector2(28, 28)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	column.add_child(body)
	_nav = ItemList.new()
	_nav.theme_type_variation = "BWNav"  # (theme.gd: darker, roomy rows, the open page marked)
	_nav.custom_minimum_size = Vector2(176, 0)
	for p in PAGES:
		_nav.set_item_tooltip_enabled(_nav.add_item(p), false)  # (the name is already on the row)
	_nav.item_selected.connect(func(i: int): show_page(PAGES[i]))
	body.add_child(_nav)
	for p in PAGES:
		var box := _page(body, p)
		var head := _heading(box, p)
		match p:
			"General": _build_general(box)
			"Appearance": _build_appearance(box)
			"Keyboard": _build_keyboard(box, head)
			"Canvas": _build_canvas(box)
			"Tidy": _build_tidy(box)
			"Controls": box.add_child(ed.help_tools.controls_rows())

	var bottom := _bar(column, "BWStatusBar")
	_hint = Label.new()
	_hint.theme_type_variation = "BWStatusMuted"
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	bottom.add_child(_hint)
	_reset_all = _button(bottom, "Reset all keys", _reset_all_keys, "Every shortcut back to its standard key")
	_button(bottom, "Close", close)


func is_open() -> bool:
	return view != null and view.visible


## Open Preferences, on a page if one is given (else the one you had open last).
func open(page := "") -> void:
	BWTheme.scan()  # (theme files may have been added to the folder)
	if page == "":
		page = str(ed.get_setting("preferences_page", "General"))
	show_page(page if PAGES.has(page) else "General")
	ed.set_window_focusable(false)  # (Tab stays in here, not in the text boxes underneath)
	view.show()


func close() -> void:
	_stop_recording()
	view.hide()
	ed.set_window_focusable(true)


func show_page(page: String) -> void:
	_stop_recording()
	for p in PAGES:
		_pages[p].visible = p == page
	_nav.select(PAGES.find(page))
	_hint.text = HINT_KEYS if page == "Keyboard" else HINT
	_reset_all.visible = page == "Keyboard"
	if page != "Controls":  # (Help > Controls opens that one; Preferences keeps its own last page)
		ed.set_setting("preferences_page", page)
	match page:
		"General": _welcome.set_pressed_no_signal(ed.get_setting("welcome_on_start", false))
		"Appearance":
			_fill_cards()
			_show_scale(float(ed.get_setting("ui_scale", 1.0)))
		"Keyboard": _fill_keys()
		"Canvas": _sync_canvas()
		"Tidy": _sync_tidy()


## The editor's messages (set_status) show here too: the status bar is covered.
func show_message(text: String) -> void:
	if is_open() and text != "":
		_hint.text = text


## A key while Preferences is open (the editor's _input): only Esc, and the shortcuts for
## Preferences itself and for the interface size, do something.
func handle_key(k: InputEventKey) -> void:
	if not _recording.is_empty() or not k.pressed or k.echo:
		return
	var key := BWShortcuts.combo_of(k)
	if k.keycode == KEY_ESCAPE or ed.shortcuts.keys("edit.preferences").has(key):
		close()
	elif ed.shortcuts.keys("view.ui_scale_reset").has(key):
		ed.shortcuts.run("view.ui_scale_reset")
	else:
		return
	get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- building blocks

func _bar(column: Control, style: String) -> HBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = style
	column.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	return row


## A page that scrolls; what's on it goes in the box this returns.
func _page(body: Control, page: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_pages[page] = scroll
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PAGE_MARGIN)
	scroll.resized.connect(func():
		margin.add_theme_constant_override("margin_right", maxi(PAGE_MARGIN, int(scroll.size.x) - PAGE_MARGIN - CONTENT_WIDTH)))
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	return box


## A page's title. Returns its row, for something at the right end of it.
func _heading(box: Control, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "BWHelpHeading"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	box.add_child(row)
	return row


func _group_label(text: String) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.theme_type_variation = "BWGroupLabel"
	return l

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
	_cards = HFlowContainer.new()
	_cards.add_theme_constant_override("h_separation", 12)
	_cards.add_theme_constant_override("v_separation", 12)
	box.add_child(_cards)
	_note(box, "The built-in themes can't be changed. New theme saves a copy of the one in use: change the colours in its file, then pick it here. You can also drop a theme's .json file on the window.")
	var row := HBoxContainer.new()
	_button(row, "Reload theme", _reload_theme, "Read the theme files again and apply the one in use: after you changed its file")
	_button(row, "Open themes folder", ed.open_themes_folder)
	box.add_child(row)
	_colours_title = _group_label("")
	box.add_child(_colours_title)
	_colours = HFlowContainer.new()
	_colours.add_theme_constant_override("h_separation", 12)
	_colours.add_theme_constant_override("v_separation", 8)
	box.add_child(_colours)
	# everything bigger or smaller, for large or sharp screens
	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 12)
	var size_label := Label.new()
	size_label.text = "Interface size"
	size_row.add_child(size_label)
	_scale = HSlider.new()
	_scale.min_value = SCALE_MIN
	_scale.max_value = SCALE_MAX
	_scale.step = SCALE_STEP
	_scale.tick_count = (SCALE_MAX - SCALE_MIN) / SCALE_TICK + 1
	_scale.ticks_on_borders = true
	_scale.custom_minimum_size = Vector2(280, 0)
	_scale.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_scale.focus_mode = Control.FOCUS_NONE
	_scale.tooltip_text = "%d%% to %d%%, in steps of %d%%" % [SCALE_MIN, SCALE_MAX, SCALE_STEP]
	# applied when you let go (rescaling while dragging would move the slider under the mouse);
	# while dragging, the number shows where it will land
	_scale.value_changed.connect(func(v: float):
		_scale_percent.set_value_no_signal(v)
		if not _dragging_scale:
			_set_scale(v / 100.0))
	_scale.drag_started.connect(func(): _dragging_scale = true)
	_scale.drag_ended.connect(func(_changed: bool):
		_dragging_scale = false
		_set_scale(_scale.value / 100.0))
	size_row.add_child(_scale)
	_scale_percent = SpinBox.new()
	_scale_percent.min_value = SCALE_MIN
	_scale_percent.max_value = SCALE_MAX
	_scale_percent.step = SCALE_STEP
	_scale_percent.suffix = "%"
	_scale_percent.tooltip_text = "Type a size and press Enter"
	_scale_percent.value_changed.connect(func(v: float): _set_scale(v / 100.0))
	size_row.add_child(_scale_percent)
	box.add_child(size_row)
	_note(box, "Makes the bars, menus, windows and nodes bigger or smaller together. A new size goes back by itself after 10 seconds unless you keep it; Ctrl+Shift+0 puts it back to 100% any time.", true)


## Interface size: apply and remember it, and show it in the list and the box.
func _set_scale(factor: float) -> void:
	factor = clampf(snappedf(factor, SCALE_STEP / 100.0), SCALE_MIN / 100.0, SCALE_MAX / 100.0)
	if is_equal_approx(factor, ed.get_window().content_scale_factor):
		_show_scale(factor)
		return
	ed.try_ui_scale(factor)  # (a try-out: it goes back by itself unless you keep it)
	_show_scale(factor)


## Show the size in use on the slider and in the box (after keeping it or going back).
func show_scale() -> void:
	if _scale != null:
		_show_scale(ed.get_window().content_scale_factor)


func _show_scale(factor: float) -> void:
	_scale.set_value_no_signal(roundf(factor * 100.0))
	_scale_percent.set_value_no_signal(roundf(factor * 100.0))


func _reload_theme() -> void:
	ed.reload_theme()
	_fill_cards()


func _duplicate_theme() -> void:
	ed.duplicate_theme()
	_fill_cards()


## One card per theme: a small picture in the theme's own colours, and its name. Then a card
## for a new one, and the main colours of the one in use.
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
	var add := _button(_cards, "+ New theme", _duplicate_theme, "Save a copy of the theme in use in the themes folder, and open the folder")
	add.custom_minimum_size = CARD_SIZE
	_colours_title.text = ("Colours of %s" % BWTheme.theme_name).to_upper()
	for c in _colours.get_children():
		_colours.remove_child(c)
		c.queue_free()
	for c in COLOURS:
		var item := HBoxContainer.new()
		item.custom_minimum_size = Vector2(CARD_SIZE.x, 0)
		var swatch := Panel.new()
		swatch.custom_minimum_size = Vector2(20, 20)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var sb := StyleBoxFlat.new()
		sb.bg_color = BWTheme.colour(c[1])
		sb.border_color = BWTheme.colour("colour.text.muted")
		sb.set_border_width_all(BWTheme.BORDER)
		swatch.add_theme_stylebox_override("panel", sb)
		item.add_child(swatch)
		var l := Label.new()
		l.text = c[0]
		item.add_child(l)
		_colours.add_child(item)


func _draw_card(c: Control, v: Dictionary, theme_name: String) -> void:
	var r := Rect2(Vector2(6, 6), c.size - Vector2(12, 36))
	var radius := int(v.get("size.radius.popup", 4.0))
	var box := StyleBoxFlat.new()
	box.bg_color = v["colour.window.background"].blend(v["colour.canvas.background"])
	box.set_corner_radius_all(radius)
	c.draw_style_box(box, r)
	c.draw_rect(Rect2(r.position, Vector2(r.size.x, 12)), v["colour.bar.background"])
	c.draw_line(r.position + Vector2(0, 12), r.position + Vector2(r.size.x, 12), v["colour.bar.line"])
	# two nodes and the wire between them, lit
	var node_r := int(v.get("size.radius.node_title", 6.0))
	for i in 2:
		var n := Rect2(r.position + Vector2(14 + i * 86, 26 + i * 10), Vector2(62, 44))
		var body := StyleBoxFlat.new()
		body.bg_color = v["colour.node.background"]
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
	var picked := (c.get_parent() as Button).button_pressed  # the picked card's name sits on the accent
	var colour := c.get_theme_color("font_pressed_color" if picked else "font_color", "Button")
	var width := c.size.x - 16
	if picked:
		c.draw_string(font, Vector2(8, c.size.y - 10), "In use", HORIZONTAL_ALIGNMENT_RIGHT, width, 12, colour)
		width -= 48
	c.draw_string(font, Vector2(8, c.size.y - 10), theme_name, HORIZONTAL_ALIGNMENT_LEFT, width, 14, colour)


# ---------------------------------------------------------------- Keyboard

func _build_keyboard(box: Control, head: Control) -> void:
	_search = LineEdit.new()
	_search.placeholder_text = "Search actions or keys"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t: String): _fill_keys())
	_search.custom_minimum_size = Vector2(260, 0)
	head.add_child(_search)
	_key_rows = VBoxContainer.new()
	_key_rows.add_theme_constant_override("separation", 0)
	box.add_child(_key_rows)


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
			var room := MarginContainer.new()
			room.add_theme_constant_override("margin_top", 0 if _key_rows.get_child_count() == 0 else 14)
			room.add_theme_constant_override("margin_bottom", 2)
			room.add_child(_group_label(last_group))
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
			clash.theme_type_variation = "BWWarning"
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
		var line := PanelContainer.new()
		line.theme_type_variation = "BWListRow"  # (a thin line under it)
		line.add_child(row)
		_key_rows.add_child(line)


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
