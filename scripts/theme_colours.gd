extends VBoxContainer
class_name BWThemeColours
## Preferences > Appearance, under the theme cards: the colours of the theme in use. In your
## own theme, click one to change it. It shows in Preferences while you pick, and is saved in
## the theme's file when you're done (Enter, OK or a click outside; Esc puts the old one back).

const MAIN := {  # always shown; the rest is under "All colours"
	"colour.window.background": "Window", "colour.bar.background": "Bars",
	"colour.bar.line": "Lines", "colour.input.background": "Text boxes",
	"colour.text.normal": "Text", "colour.text.muted": "Muted text",
	"colour.focus": "Accent", "colour.wire.lit": "Lit wire",
	"colour.node.problem_mark": "Problems",
}
const MORE := {  # part -> its colours; one that isn't named here shows under "Other", by its key
	"Text": {
		"colour.text.bright": "Bright text", "colour.text.selected": "Selected text",
		"colour.text.disabled": "Text that's off", "colour.text.warning": "Warnings",
		"colour.text_selection": "Behind selected text",
		"colour.help.heading": "Headings in Help", "colour.help.text": "Text in Help",
	},
	"Buttons and text boxes": {
		"colour.control.background": "Button", "colour.control.hover": "Button, mouse on it",
		"colour.control.pressed": "Button, pressed", "colour.control.border": "Button edge",
		"colour.input.border": "Text box edge",
		"colour.scrollbar.grabber": "Scrollbar", "colour.scrollbar.grabber_hover": "Scrollbar, mouse on it",
	},
	"Lists and menus": {
		"colour.list.selected": "Selected row", "colour.list.stripe": "Every other row",
		"colour.list.empty_text": "Text in an empty list",
		"colour.popup.background": "Menu", "colour.popup.border": "Menu edge",
		"colour.popup.hover": "Menu, mouse on it", "colour.tooltip.background": "Hints",
	},
	"Windows and sidebars": {
		"colour.panel.background": "Floating window", "colour.panel.border": "Floating window edge",
		"colour.sidebar.background": "Sidebar", "colour.sidebar.border": "Sidebar edge",
		"colour.dock_preview.fill": "Docking place", "colour.dock_preview.border": "Docking place edge",
	},
	"Chart and wires": {
		"colour.canvas.background": "Chart", "colour.canvas.grid_minor": "Thin grid lines",
		"colour.canvas.grid_major": "Thick grid lines", "colour.canvas.selection": "Selection box",
		"colour.wire.port": "Dots",
	},
	"Nodes and groups": {
		"colour.node.background": "Node", "colour.node.title_text": "Node title",
		"colour.node.field_label": "Names of text boxes", "colour.node.option_stripe": "Every other option",
		"colour.node.condition_tint": "Condition", "colour.node.lock_label": "Locked",
		"colour.group.title_text": "Group title",
	},
	"Minimap": {
		"colour.minimap.background": "Minimap", "colour.minimap.border": "Minimap edge",
		"colour.minimap.wire": "Wires", "colour.minimap.view": "The part you see",
		"colour.minimap.selected": "Selected nodes",
	},
}
const ITEM_SIZE := Vector2(232, 28)
const PICKER_SQUARE := 180   # how big the picker's square is, or less in a small window

var ed: BWEditor
var changed := Callable()    # called when another theme is in use or a colour was saved
var _title: Label
var _copy: Button
var _main: HFlowContainer
var _fold: Button
var _more: VBoxContainer
var _before := {}            # theme name -> its colours when Preferences was opened ("put back")
var _buttons := {}           # key -> its button
var _key := ""               # the colour that's being picked ("" = none)
var _old: Color
var _wanted: Color           # what the picker says; shown as soon as there's time for it
var _shown: Color
var _next_show := 0          # not before this (ms)
var _overlay: Control        # catches the clicks outside the picker
var _box: PanelContainer
var _picker: ColorPicker
var _name: Label
var _opacity_row: HBoxContainer
var _opacity: HSlider
var _percent: Label


func build(title: Label, over: Control) -> void:
	add_theme_constant_override("separation", 12)
	_title = title
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	var head := HBoxContainer.new()
	head.add_child(_title)
	_copy = _button("Make a copy to edit", make_copy, "A built-in theme can't be changed. This saves a copy of it as your own theme and switches to it")
	head.add_child(_copy)
	add_child(head)
	_main = _flow(self)
	_fold = _button("All colours", func(): _show_more(not _more.visible))
	_fold.size_flags_horizontal = SIZE_SHRINK_BEGIN
	add_child(_fold)
	_more = VBoxContainer.new()
	_more.add_theme_constant_override("separation", 12)
	_more.visible = false
	add_child(_more)
	_build_picker(over)


## Preferences opens: "put back" goes back to the colours from now.
func remember() -> void:
	_before = {}


## Show the colours of the theme in use.
func fill() -> void:
	var own := not BWTheme.comes_built_in(BWTheme.theme_name)
	if not _before.has(BWTheme.theme_name):
		_before[BWTheme.theme_name] = BWTheme.values_of(BWTheme.theme_name)
	_title.text = ("Colours of %s" % BWTheme.theme_name).to_upper()
	_copy.visible = not own
	_buttons = {}
	_clear(_main)
	for key in MAIN:
		_main.add_child(_item(key, MAIN[key], own))
	_show_more(_more.visible)


func _show_more(on: bool) -> void:
	_more.visible = on
	_fold.icon = get_theme_icon("arrow" if on else "arrow_collapsed", "Tree")
	_clear(_more)
	if not on:
		return
	var own := not BWTheme.comes_built_in(BWTheme.theme_name)
	var parts := MORE.duplicate()
	var unnamed := unnamed_keys()
	if not unnamed.is_empty():
		parts["Other"] = {}
		for key in unnamed:
			parts["Other"][key] = key
	for part in parts:
		var l := Label.new()
		l.text = part
		l.theme_type_variation = "BWNote"
		_more.add_child(l)
		var flow := _flow(_more)
		for key in parts[part]:
			flow.add_child(_item(key, parts[part][key], own))


## The theme's colours that have no name here (there should be none).
static func unnamed_keys() -> Array:
	var named: Array = MAIN.keys()
	for part in MORE:
		named.append_array(MORE[part].keys())
	return BWTheme.keys().filter(func(k): return k.begins_with("colour.") and not named.has(k))


## Save a copy of the theme in use, and switch to it.
func make_copy() -> void:
	var path := BWTheme.save_copy()
	if path == "":
		ed.set_status(BWTheme.problems[0])
		return
	ed.appearance.apply_theme(path.get_file().get_basename())
	changed.call()
	ed.set_status("This is your own copy now: click a colour to change it")


func put_back(key: String) -> void:
	_save(key, _before[BWTheme.theme_name][key])


## Into the theme's file, and shown everywhere. (From the file again, so what was changed in
## it outside BranchWriter shows too; if it couldn't be saved, the old colour is back.)
func _save(key: String, c: Color) -> void:
	var error := BWTheme.save_colour(key, c)
	BWTheme.scan()
	ed.appearance.apply_theme(BWTheme.theme_name)
	ed.preferences.view.theme = null
	changed.call()
	ed.set_status(error if error != "" else "Saved in %s" % BWTheme.theme_name)


# ---------------------------------------------------------------- the picker

func is_picking() -> bool:
	return _key != ""


func pick(key: String) -> void:
	if is_picking():
		keep()
	_key = key
	_old = BWTheme.colour(key)
	_wanted = _old
	_shown = _old
	_name.text = _name_of(key)
	_picker.edit_alpha = BWTheme.can_see_through(key)
	_picker.color = _old
	_opacity_row.visible = _picker.edit_alpha
	_show_opacity()
	_solid_box()
	_overlay.show()
	_place.call_deferred(_buttons[key])


## Enter, OK or a click outside.
func keep() -> void:
	get_viewport().gui_release_focus()  # (a code you typed counts, also without Enter)
	var key := _key
	_key = ""
	_overlay.hide()
	if key != "" and _wanted != _old:
		_save(key, _wanted)


## Esc or Cancel.
func cancel() -> void:
	get_viewport().gui_release_focus()
	var key := _key
	_key = ""
	_overlay.hide()
	if key != "" and _shown != _old:
		_show_colour(key, _old)
		ed.preferences.view.theme = null


func _on_picked(c: Color) -> void:
	if not is_picking():
		return
	if _wanted.a == 0.0 and c.a == 0.0 and Color(c, 1) != Color(_wanted, 1):
		c.a = 1.0  # (else you'd pick a colour and see nothing)
		_picker.color = c
	_wanted = c if _picker.edit_alpha else Color(c, _old.a)
	_show_opacity()


## With a break as long as the last one took, so the picker itself stays smooth.
func _process(_delta: float) -> void:
	if not is_picking() or _wanted == _shown or Time.get_ticks_msec() < _next_show:
		return
	var t0 := Time.get_ticks_msec()
	_show_colour(_key, _wanted)
	_next_show = 2 * Time.get_ticks_msec() - t0


## Only in Preferences, which covers the rest of the window: with a big chart, doing it all
## takes too long while you drag. The rest follows when the colour is kept.
func _show_colour(key: String, c: Color) -> void:
	_shown = c
	BWTheme.set_colour(key, c)
	ed.preferences.view.theme = BWTheme.godot_theme
	_buttons[key].icon = _swatch(c)
	_solid_box()


## The floating windows' look, but not see-through: the colours are right behind it.
func _solid_box() -> void:
	var sb: StyleBoxFlat = BWTheme.box("panel").duplicate()
	sb.bg_color.a = 1.0
	_box.add_theme_stylebox_override("panel", sb)


func _show_opacity() -> void:
	_opacity.set_value_no_signal(roundf(_wanted.a * 100.0))
	_percent.text = "%d%%" % roundi(_wanted.a * 100.0)


func _build_picker(over: Control) -> void:
	_overlay = Control.new()
	_overlay.visible = false
	_overlay.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			keep())
	over.add_child(_overlay)
	_box = PanelContainer.new()
	_overlay.add_child(_box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_box.add_child(column)
	_name = Label.new()
	column.add_child(_name)
	_picker = ColorPicker.new()
	_picker.color_modes_visible = false
	_picker.sliders_visible = false
	_picker.sampler_visible = false
	_picker.presets_visible = false
	_picker.can_add_swatches = false
	_picker.color_changed.connect(_on_picked)
	column.add_child(_picker)
	for edit in _picker.find_children("*", "LineEdit", true, false):
		if edit.get_parent() is HBoxContainer:  # Godot's row with the code: without its copy button
			edit.get_parent().get_child(-1, true).visible = false
	_opacity_row = HBoxContainer.new()
	var l := Label.new()
	l.text = "Opacity"
	_opacity_row.add_child(l)
	_opacity = HSlider.new()
	_opacity.size_flags_horizontal = SIZE_EXPAND_FILL
	_opacity.size_flags_vertical = SIZE_SHRINK_CENTER
	_opacity.focus_mode = FOCUS_NONE
	_opacity.value_changed.connect(func(v: float):
		_picker.color.a = v / 100.0
		_on_picked(_picker.color))
	_opacity_row.add_child(_opacity)
	_percent = Label.new()
	_percent.custom_minimum_size = Vector2(44, 0)
	_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_opacity_row.add_child(_percent)
	column.add_child(_opacity_row)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(_button("OK", keep))
	row.add_child(_button("Cancel", cancel))
	column.add_child(row)


## Under the colour you clicked, or above it when there's no room, always inside the window.
func _place(button: Control) -> void:
	_picker.add_theme_constant_override("sv_width", PICKER_SQUARE)
	_picker.add_theme_constant_override("sv_height", PICKER_SQUARE)
	var too_high := _box.get_combined_minimum_size().y - _overlay.size.y
	if too_high > 0:
		_picker.add_theme_constant_override("sv_height", maxi(60, PICKER_SQUARE - int(too_high)))
	_box.reset_size()
	var at := button.global_position - _overlay.global_position
	var below := at.y + button.size.y + 4
	var y := below if below + _box.size.y <= _overlay.size.y else at.y - _box.size.y - 4
	_box.position = Vector2(at.x, y).clamp(Vector2.ZERO, (_overlay.size - _box.size).max(Vector2.ZERO))


# ---------------------------------------------------------------- building blocks

## A colour with its name, and the arrow that puts it back when it's not what it was.
func _item(key: String, text: String, own: bool) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size = ITEM_SIZE
	row.add_theme_constant_override("separation", 4)
	var c := BWTheme.colour(key)
	var b := _button(text, pick.bind(key), "#" + c.to_html(c.a < 1.0))
	b.theme_type_variation = "BWBarButton"
	b.icon = _swatch(c)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_color_override("icon_%s_color" % state, Color.WHITE)  # (the icon is the colour itself)
	if not own:
		b.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_child(b)
	_buttons[key] = b
	if own and c != _before[BWTheme.theme_name][key]:
		var back := _button("", put_back.bind(key), "Put back the colour it had when you opened Preferences")
		back.theme_type_variation = "BWBarButton"
		back.icon = DPITexture.create_from_string(BWEditor.ICON_UNDO)
		back.custom_minimum_size = Vector2(ITEM_SIZE.y, 0)
		back.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(back)
	return row


func _swatch(c: Color) -> DPITexture:
	return DPITexture.create_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><rect x="0.5" y="0.5" width="19" height="19" fill="#%s" fill-opacity="%.3f" stroke="#%s"/></svg>'
			% [c.to_html(false), c.a, BWTheme.colour("colour.text.muted").to_html(false)])


func _name_of(key: String) -> String:
	for part in MORE:
		if MORE[part].has(key):
			return MORE[part][key]
	return MAIN.get(key, key)


func _flow(parent: Control) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 12)
	f.add_theme_constant_override("v_separation", 4)
	parent.add_child(f)
	return f


func _button(text: String, on_press: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = FOCUS_NONE
	b.pressed.connect(on_press)
	return b


func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
