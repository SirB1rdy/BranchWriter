extends RefCounted
class_name BWTheme
## The look of the editor: every colour, size and font size, by name, and the Godot theme
## made from them. Pick a theme with View > Theme; BWEditor.apply_theme() switches to it.
##
## Every key starts with what kind of value it is, so a key always says what it holds:
##   colour.*   a colour ("#rrggbb" or "#rrggbbaa")      BWTheme.colour("colour.wire.lit")
##   size.*     a size in pixels (radius, border, margin)  BWTheme.size("size.radius.panel")
##   opacity.*  0 (see-through) to 1 (solid)                BWTheme.opacity("opacity.group.body_open")
##   font.*     a font setting (font.size.* in pixels)      BWTheme.font_size("font.size.small")
## Asking for a key with the wrong kind (BWTheme.colour("size.radius.panel")) is an error.
##
## A theme lists only what differs from the theme it's based on ("based_on"); BranchWriter
## is complete. Keys for the window's controls (colour.bar.*, colour.text.*, colour.control.*,
## colour.input.*, colour.popup.*...) are optional: without them a control keeps Godot's
## own look, which is what Classic does.

const Log = preload("res://scripts/debug_log.gd")

## BranchWriter: the look from the design. It's complete: every key has a value here, and
## other themes are made from it ("based_on") by listing only what they change.
const BRANCHWRITER := {
	"name": "BranchWriter",
	"values": {
		# the window, the top bar and text
		"colour.window.background": "#26292d",
		"colour.bar.background": "#1f2226",
		"colour.bar.line": "#33373c",
		"colour.text.normal": "#d9dde2",
		"colour.text.bright": "#f2f4f6",
		"colour.text.muted": "#9aa0a8",
		"colour.text.disabled": "#5c626b",
		"colour.control.background": "#2c3035",
		"colour.control.hover": "#33373c",
		"colour.control.pressed": "#3a3f46",
		"colour.input.background": "#16181c",
		"colour.input.border": "#33373c",
		"colour.focus": "#4cc38a",
		"colour.text_selection": "#4cc38a59",
		"colour.popup.background": "#1f2226",
		"colour.popup.border": "#33373c",
		"colour.popup.hover": "#33373c",
		"colour.tooltip.background": "#1a1c1f",
		"colour.scrollbar.grabber": "#454a52",
		"colour.scrollbar.grabber_hover": "#5c626b",
		"colour.list.selected": "#33373c",
		"size.radius.control": 3,
		"size.radius.popup": 4,
		"size.padding.control_x": 8,             # inside buttons and menu titles
		"size.padding.control_y": 4,
		"font.size.status": 13,                  # the status bar under the canvas
		# floating panels, sidebars, nodes and lists (BranchWriter's own colours)
		"colour.panel.background": "#1f2226fa",
		"colour.panel.border": "#33373c",
		"colour.sidebar.background": "#1f2226",
		"colour.sidebar.border": "#33373c",
		"colour.node.field_label": "#9aa0a8",
		"colour.node.lock_label": "#9aa0a8",
		"colour.help.heading": "#f2f4f6",
		"colour.help.text": "#d9dde2",
		# shared with Classic for now
		# wires and the dots they connect to
		"colour.wire.lit": "#ffb833",              # a lit-up wire (hovered, or of a selected node)
		"colour.wire.port": "#d9d9d9",             # the dots on the nodes
		"size.wire.thickness": 4,                  # at 100% zoom; thinner when zoomed out
		# nodes
		"colour.node.body_fallback": "#1f1f21",    # only used if Godot's node style isn't a flat one
		"colour.node.option_stripe": "#ffffff0f",  # every other option row
		"colour.node.condition_tint": "#ffe68c",   # an option's condition box when it's filled in
		"colour.node.problem_mark": "#ff9e40",     # "2 problems" in the title bar
		"size.radius.node_title": 6,
		# group boxes (their own colour comes from the group)
		"colour.group.title_text": "#ffffff",
		"opacity.group.body_open": 0.16,
		"opacity.group.body_folded": 0.55,
		"size.radius.group": 8,
		"size.border.group": 2,
		"size.border.group_folded": 4,
		# the minimap
		"colour.minimap.background": "#141417d9",
		"colour.minimap.border": "#ffffff26",
		"colour.minimap.wire": "#ffffff40",
		"colour.minimap.view": "#ffffffcc",
		"colour.minimap.selected": "#ffffff",
		# floating panels (Find, Problems, Variables...) and the sidebars they dock in
		"size.radius.panel": 4,
		"size.border.panel": 1,
		"size.margin.panel": 8,
		"colour.dock_preview.fill": "#5999ff2e",   # where a panel lands when you drop it
		"colour.dock_preview.border": "#73b3ffe6",
		"size.radius.dock_preview": 4,
		"size.border.dock_preview": 2,
		# lists (Problems, Variables, Groups, Controls)
		"colour.list.stripe": "#ffffff0f",         # every other row
		"colour.list.empty_text": "#ffffff80",     # "No conditions use variables yet"
		# text
		"font.size.small": 12,                     # the labels in a node's title bar
	},
}

## Classic: the look BranchWriter had before 1.3.0 (Godot's own controls). For now it
## stands on its own; it will be remade as BranchWriter plus what it changes.
const CLASSIC := {
	"name": "Classic",
	"values": {
		# the window behind everything
		"colour.window.background": "#4d4d4d",
		# wires and the dots they connect to
		"colour.wire.lit": "#ffb833",              # a lit-up wire (hovered, or of a selected node)
		"colour.wire.port": "#d9d9d9",             # the dots on the nodes
		"size.wire.thickness": 4,                  # at 100% zoom; thinner when zoomed out
		# nodes
		"colour.node.body_fallback": "#1f1f21",    # only used if Godot's node style isn't a flat one
		"colour.node.option_stripe": "#ffffff0f",  # every other option row
		"colour.node.condition_tint": "#ffe68c",   # an option's condition box when it's filled in
		"colour.node.field_label": "#ffffff99",    # the small names above the fields
		"colour.node.lock_label": "#ffffffbf",     # "locked" in the title bar
		"colour.node.problem_mark": "#ff9e40",     # "2 problems" in the title bar
		"size.radius.node_title": 6,
		# group boxes (their own colour comes from the group)
		"colour.group.title_text": "#ffffff",
		"opacity.group.body_open": 0.16,
		"opacity.group.body_folded": 0.55,
		"size.radius.group": 8,
		"size.border.group": 2,
		"size.border.group_folded": 4,
		# the minimap
		"colour.minimap.background": "#141417d9",
		"colour.minimap.border": "#ffffff26",
		"colour.minimap.wire": "#ffffff40",
		"colour.minimap.view": "#ffffffcc",
		"colour.minimap.selected": "#ffffff",
		# floating panels (Find, Problems, Variables...) and the sidebars they dock in
		"colour.panel.background": "#1c1c1ffa",
		"colour.panel.border": "#ffffff1f",
		"size.radius.panel": 4,
		"size.border.panel": 1,
		"size.margin.panel": 8,
		"colour.sidebar.background": "#161618f7",
		"colour.sidebar.border": "#ffffff1a",
		"colour.dock_preview.fill": "#5999ff2e",   # where a panel lands when you drop it
		"colour.dock_preview.border": "#73b3ffe6",
		"size.radius.dock_preview": 4,
		"size.border.dock_preview": 2,
		# lists (Problems, Variables, Groups, Controls)
		"colour.list.stripe": "#ffffff0f",         # every other row
		"colour.list.empty_text": "#ffffff80",     # "No conditions use variables yet"
		"colour.help.heading": "#a6bfff",          # section titles in the Controls list
		"colour.help.text": "#ffffffbf",
		# text
		"font.size.small": 12,                     # the labels in a node's title bar
		"size.padding.control_x": 8,
		"size.padding.control_y": 4,
		"font.size.status": 14,
	},
}

const BUILT_IN := [BRANCHWRITER, CLASSIC]
const DEFAULT_THEME := "BranchWriter"
const KINDS := ["colour.", "size.", "opacity.", "font."]

static var theme_name := ""
static var _values := {}        # the theme in use, complete: key -> Color or float
static var godot_theme: Theme   # made from _values by build_godot_theme()
static var _boxes := {}         # shared styles: name -> StyleBoxFlat (updated in place)
static var _tracked: Array = []  # [WeakRef to a StyleBoxFlat, colour key]: updated in place too


## The names of the themes you can pick, in menu order.
static func names() -> Array:
	return BUILT_IN.map(func(t): return str(t["name"]))


static func _find(wanted: String) -> Dictionary:
	for t in BUILT_IN:
		if str(t["name"]) == wanted:
			return t
	return {}


## Switch to a theme (by name; an unknown name gives Classic). Returns the name used.
static func use(wanted: String) -> String:
	var t := _find(wanted)
	if t.is_empty():
		Log.d("theme", "No theme called '%s'; using %s" % [wanted, DEFAULT_THEME])
		t = _find(DEFAULT_THEME)
	# the chain of themes it's based on, Classic first, so later ones overrule earlier ones
	var chain: Array = [t]
	while chain[0].has("based_on") and chain.size() < 8:
		var base := _find(str(chain[0]["based_on"]))
		if base.is_empty():
			break
		chain.push_front(base)
	var values := {}
	for link in chain:
		for key in link["values"]:
			var parsed = _parse(str(key), link["values"][key])
			if parsed != null:
				values[str(key)] = parsed
	_values = values
	theme_name = str(t["name"])
	_update_boxes()
	godot_theme = build_godot_theme()
	Log.d("theme", "Theme: %s (%d values)" % [theme_name, _values.size()])
	return theme_name


## A value from a theme file, checked against the kind its key says it is.
static func _parse(key: String, raw: Variant) -> Variant:
	if key.begins_with("colour."):
		if typeof(raw) == TYPE_STRING and Color.html_is_valid(raw):
			return Color.html(raw)
	elif key.begins_with("size.") or key.begins_with("opacity.") or key.begins_with("font."):
		if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
			return float(raw)
	else:
		push_error("Theme key '%s' doesn't start with a kind (%s)" % [key, ", ".join(KINDS)])
		return null
	push_error("Theme key '%s' has a value of the wrong kind: %s" % [key, str(raw)])
	return null


# ---------------------------------------------------------------- reading values

static func has(key: String) -> bool:
	if _values.is_empty():
		use(DEFAULT_THEME)
	return _values.has(key)


static func _value_of(key: String, kind: String) -> Variant:
	if not key.begins_with(kind):
		push_error("BWTheme: '%s' isn't a %s key" % [key, kind.trim_suffix(".")])
	if _values.is_empty():
		use(DEFAULT_THEME)
	if not _values.has(key):
		push_error("BWTheme: no value for '%s'" % key)
		return null
	return _values[key]


## A colour: keys starting with "colour.".
static func colour(key: String) -> Color:
	var v = _value_of(key, "colour.")
	return v if v is Color else Color.MAGENTA  # (a missing colour stands out)


## A size in pixels: keys starting with "size.".
static func size(key: String) -> float:
	var v = _value_of(key, "size.")
	return v if v != null else 0.0


## 0..1: keys starting with "opacity.".
static func opacity(key: String) -> float:
	var v = _value_of(key, "opacity.")
	return v if v != null else 1.0


## A font size in pixels: keys starting with "font.size.".
static func font_size(key: String) -> int:
	if not key.begins_with("font.size."):
		push_error("BWTheme: '%s' isn't a font size key" % key)
	var v = _value_of(key, "font.")
	return int(v) if v != null else 16


# ---------------------------------------------------------------- shared styles

## A style shared by everything that looks the same (the floating panels, the sidebars...).
## It's changed in place when the theme changes, so whatever uses it follows along.
## name: "panel", "sidebar.left", "sidebar.right", "dock_preview".
static func box(box_name: String) -> StyleBoxFlat:
	if _values.is_empty():
		use(DEFAULT_THEME)
	if not _boxes.has(box_name):
		_boxes[box_name] = StyleBoxFlat.new()
		_update_boxes()
	return _boxes[box_name]


## A new style (each user changes its own margins) whose background is a theme colour,
## kept up to date when the theme changes.
static func tracked_box(colour_key: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour(colour_key)
	_tracked.append([weakref(sb), colour_key])
	return sb


static func _update_boxes() -> void:
	for box_name in _boxes:
		var sb: StyleBoxFlat = _boxes[box_name]
		match box_name:
			"panel":
				sb.bg_color = colour("colour.panel.background")
				sb.border_color = colour("colour.panel.border")
				sb.set_border_width_all(int(size("size.border.panel")))
				sb.set_corner_radius_all(int(size("size.radius.panel")))
				sb.set_content_margin_all(size("size.margin.panel"))
			"sidebar.left", "sidebar.right":
				sb.bg_color = colour("colour.sidebar.background")
				sb.border_color = colour("colour.sidebar.border")
				sb.set_border_width_all(0)
				if box_name == "sidebar.left":
					sb.border_width_right = 1
				else:
					sb.border_width_left = 1
			"dock_preview":
				sb.bg_color = colour("colour.dock_preview.fill")
				sb.border_color = colour("colour.dock_preview.border")
				sb.set_border_width_all(int(size("size.border.dock_preview")))
				sb.set_corner_radius_all(int(size("size.radius.dock_preview")))
	var alive: Array = []
	for entry in _tracked:
		var sb = entry[0].get_ref()
		if sb != null:
			sb.bg_color = colour(entry[1])
			alive.append(entry)
	_tracked = alive


# ---------------------------------------------------------------- the Godot theme

## The theme for the whole window (set on the root window, so menus, popups, dialogs and
## tooltips get it too). Label styles of our own (theme_type_variation):
##   BWFieldLabel, BWLockLabel, BWProblemMark, BWGroupTitle, BWHelpHeading, BWHelpText,
##   BWTopBar, BWStatusBar, BWBarText, BWStatusText, BWStatusMuted, BWBarButton
## The controls only get styles for the colours the theme has; others keep Godot's look.
static func build_godot_theme() -> Theme:
	var t := Theme.new()
	_variation(t, "BWFieldLabel", "Label", {"font_color": colour("colour.node.field_label")})
	_variation(t, "BWLockLabel", "Label", {"font_color": colour("colour.node.lock_label")},
			font_size("font.size.small"))
	_variation(t, "BWProblemMark", "Label", {"font_color": colour("colour.node.problem_mark")},
			font_size("font.size.small"))
	_variation(t, "BWGroupTitle", "Label", {"font_color": colour("colour.group.title_text")})
	_variation(t, "BWHelpHeading", "Label", {"font_color": colour("colour.help.heading")})
	_variation(t, "BWHelpText", "Label", {"font_color": colour("colour.help.text")})
	# the top bar and the status bar under the canvas
	t.set_type_variation("BWTopBar", "PanelContainer")
	t.set_type_variation("BWStatusBar", "PanelContainer")
	if has("colour.bar.background"):
		var bar := _flat("colour.bar.background", "")
		bar.border_color = colour("colour.bar.line")
		bar.border_width_bottom = 1
		t.set_stylebox("panel", "BWTopBar", bar)
		var status_bar := _flat("colour.bar.background", "")
		status_bar.border_color = colour("colour.bar.line")
		status_bar.border_width_top = 1
		status_bar.content_margin_left = 12
		status_bar.content_margin_right = 12
		status_bar.content_margin_top = 3
		status_bar.content_margin_bottom = 3
		t.set_stylebox("panel", "BWStatusBar", status_bar)
	else:  # Classic: nothing behind the bars
		t.set_stylebox("panel", "BWTopBar", StyleBoxEmpty.new())
		var status_bar := StyleBoxEmpty.new()
		status_bar.content_margin_left = 8
		status_bar.content_margin_right = 8
		status_bar.content_margin_top = 2
		status_bar.content_margin_bottom = 2
		t.set_stylebox("panel", "BWStatusBar", status_bar)
	var text_colour := colour("colour.text.normal") if has("colour.text.normal") else Color.WHITE
	var muted_colour := colour("colour.text.muted") if has("colour.text.muted") else Color(1, 1, 1, 0.6)
	_variation(t, "BWBarText", "Label", {"font_color": muted_colour})
	_variation(t, "BWStatusText", "Label", {"font_color": text_colour}, font_size("font.size.status"))
	_variation(t, "BWStatusMuted", "Label", {"font_color": muted_colour}, font_size("font.size.status"))
	# the icon buttons in the top bar: no background until you hover them
	t.set_type_variation("BWBarButton", "Button")
	if has("colour.control.hover"):
		var still := StyleBoxEmpty.new()
		t.set_stylebox("normal", "BWBarButton", still)
		t.set_stylebox("disabled", "BWBarButton", still)
		for item in ["hover", "pressed", "hover_pressed"]:
			var sb := _flat("colour.control.hover" if item == "hover" else "colour.control.pressed")
			sb.set_content_margin_all(0)
			t.set_stylebox(item, "BWBarButton", sb)
		t.set_color("icon_normal_color", "BWBarButton", text_colour)
		t.set_color("icon_hover_color", "BWBarButton", colour("colour.text.bright"))
		t.set_color("icon_pressed_color", "BWBarButton", colour("colour.text.bright"))
		t.set_color("icon_hover_pressed_color", "BWBarButton", colour("colour.text.bright"))
		t.set_color("icon_disabled_color", "BWBarButton", colour("colour.text.disabled"))
	if has("colour.text.normal"):
		_text_colours(t)
	if has("colour.control.background"):
		_buttons(t)
	if has("colour.input.background"):
		_inputs(t)
	if has("colour.popup.background"):
		_popups(t)
	if has("colour.scrollbar.grabber"):
		_scrollbars(t)
	return t


static func _variation(t: Theme, type_name: String, base: String, colours: Dictionary, font_px := 0) -> void:
	t.set_type_variation(type_name, base)
	for item in colours:
		t.set_color(item, type_name, colours[item])
	if font_px > 0:
		t.set_font_size("font_size", type_name, font_px)


## A flat style in a theme colour, with the control radius when the theme has one.
static func _flat(colour_key: String, radius_key := "size.radius.control") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = colour(colour_key)
	if radius_key != "" and has(radius_key):
		sb.set_corner_radius_all(int(size(radius_key)))
	sb.content_margin_left = size("size.padding.control_x")
	sb.content_margin_right = size("size.padding.control_x")
	sb.content_margin_top = size("size.padding.control_y")
	sb.content_margin_bottom = size("size.padding.control_y")
	return sb


static func _text_colours(t: Theme) -> void:
	var normal := colour("colour.text.normal")
	var bright := colour("colour.text.bright")
	var muted := colour("colour.text.muted")
	var disabled := colour("colour.text.disabled")
	t.set_color("font_color", "Label", normal)
	for type in ["Button", "MenuBar", "OptionButton", "CheckBox", "CheckButton", "MenuButton", "LinkButton"]:
		t.set_color("font_color", type, normal)
		t.set_color("font_hover_color", type, bright)
		t.set_color("font_pressed_color", type, bright)
		t.set_color("font_hover_pressed_color", type, bright)
		t.set_color("font_focus_color", type, bright)
		t.set_color("font_disabled_color", type, disabled)
	for type in ["LineEdit", "TextEdit"]:
		t.set_color("font_color", type, normal)
		t.set_color("font_placeholder_color", type, muted)
		t.set_color("font_readonly_color", type, muted)
		t.set_color("caret_color", type, bright)
		if has("colour.text_selection"):
			t.set_color("selection_color", type, colour("colour.text_selection"))
	for type in ["ItemList", "Tree"]:
		t.set_color("font_color", type, normal)
		t.set_color("font_hovered_color", type, bright)
		t.set_color("font_selected_color", type, bright)
	t.set_color("font_color", "PopupMenu", normal)
	t.set_color("font_hover_color", "PopupMenu", bright)
	t.set_color("font_disabled_color", "PopupMenu", disabled)
	t.set_color("font_separator_color", "PopupMenu", muted)
	t.set_color("font_accelerator_color", "PopupMenu", muted)
	t.set_color("font_color", "TooltipLabel", normal)
	t.set_color("title_color", "Window", normal)


static func _buttons(t: Theme) -> void:
	for type in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, _flat("colour.control.background"))
		t.set_stylebox("hover", type, _flat("colour.control.hover"))
		t.set_stylebox("pressed", type, _flat("colour.control.pressed"))
		t.set_stylebox("hover_pressed", type, _flat("colour.control.pressed"))
		var off := _flat("colour.control.background")
		off.bg_color.a *= 0.5
		t.set_stylebox("disabled", type, off)
		t.set_stylebox("focus", type, _focus_ring())
	# the menu titles are flat: only hovering or opening one shows a background. Every
	# state has the same padding, so the titles keep their places when you hover them.
	t.set_stylebox("hover", "MenuBar", _flat("colour.control.hover"))
	t.set_stylebox("pressed", "MenuBar", _flat("colour.control.pressed"))
	t.set_stylebox("hover_pressed", "MenuBar", _flat("colour.control.pressed"))
	for item in ["normal", "disabled", "focus"]:
		t.set_stylebox(item, "MenuBar", _padding_only())
	var line := StyleBoxLine.new()
	line.color = colour("colour.bar.line") if has("colour.bar.line") else colour("colour.control.hover")
	line.vertical = true
	t.set_stylebox("separator", "VSeparator", line)
	var hline: StyleBoxLine = line.duplicate()
	hline.vertical = false
	t.set_stylebox("separator", "HSeparator", hline)


## No background, but the same padding as _flat(), so a control is the same size in every state.
static func _padding_only() -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = size("size.padding.control_x")
	sb.content_margin_right = size("size.padding.control_x")
	sb.content_margin_top = size("size.padding.control_y")
	sb.content_margin_bottom = size("size.padding.control_y")
	return sb


static func _focus_ring() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = colour("colour.focus") if has("colour.focus") else colour("colour.text.normal")
	sb.set_border_width_all(1)
	if has("size.radius.control"):
		sb.set_corner_radius_all(int(size("size.radius.control")))
	return sb


static func _inputs(t: Theme) -> void:
	for type in ["LineEdit", "TextEdit"]:
		var normal := _flat("colour.input.background")
		normal.border_color = colour("colour.input.border")
		normal.set_border_width_all(1)
		var focus: StyleBoxFlat = normal.duplicate()
		focus.border_color = colour("colour.focus") if has("colour.focus") else normal.border_color
		var read_only: StyleBoxFlat = normal.duplicate()
		read_only.bg_color.a *= 0.5
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("read_only", type, read_only)
	for type in ["ItemList", "Tree"]:
		var panel := _flat("colour.input.background")
		panel.border_color = colour("colour.input.border")
		panel.set_border_width_all(1)
		t.set_stylebox("panel", type, panel)
		if has("colour.list.selected"):
			for item in ["selected", "selected_focus", "hovered"]:
				t.set_stylebox(item, type, _flat("colour.list.selected"))
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor_unfocused", type, StyleBoxEmpty.new())


static func _popups(t: Theme) -> void:
	var panel := _flat("colour.popup.background", "size.radius.popup")
	panel.border_color = colour("colour.popup.border")
	panel.set_border_width_all(1)
	panel.set_content_margin_all(4)
	t.set_stylebox("panel", "PopupMenu", panel)
	t.set_stylebox("hover", "PopupMenu", _flat("colour.popup.hover"))
	var sep := StyleBoxLine.new()
	sep.color = colour("colour.popup.border")
	t.set_stylebox("separator", "PopupMenu", sep)
	t.set_stylebox("labeled_separator_left", "PopupMenu", sep)
	t.set_stylebox("labeled_separator_right", "PopupMenu", sep)
	var tip: StyleBoxFlat = _flat("colour.tooltip.background", "size.radius.popup") \
			if has("colour.tooltip.background") else panel.duplicate()
	tip.border_color = colour("colour.popup.border")
	tip.set_border_width_all(1)
	t.set_stylebox("panel", "TooltipPanel", tip)
	# dialogs (Unsaved changes, About...): their body, and the frame drawn around them
	var body := _flat("colour.popup.background", "size.radius.popup")
	body.set_content_margin_all(8)
	t.set_stylebox("panel", "AcceptDialog", body)
	var frame := StyleBoxFlat.new()
	frame.bg_color = colour("colour.popup.background")
	frame.border_color = colour("colour.popup.border")
	frame.set_border_width_all(1)
	frame.expand_margin_top = 28  # Godot draws the title in this margin
	frame.expand_margin_left = 1
	frame.expand_margin_right = 1
	frame.expand_margin_bottom = 1
	if has("size.radius.popup"):
		frame.set_corner_radius_all(int(size("size.radius.popup")))
	t.set_stylebox("embedded_border", "Window", frame)
	t.set_stylebox("embedded_unfocused_border", "Window", frame)
	t.set_stylebox("panel", "PanelContainer", _flat("colour.popup.background", "size.radius.popup"))
	t.set_stylebox("panel", "Panel", _flat("colour.popup.background", "size.radius.popup"))


static func _scrollbars(t: Theme) -> void:
	for type in ["HScrollBar", "VScrollBar"]:
		var track := StyleBoxEmpty.new()
		var grab := _flat("colour.scrollbar.grabber")
		grab.set_content_margin_all(4)
		var grab_hover := _flat("colour.scrollbar.grabber_hover" if has("colour.scrollbar.grabber_hover") else "colour.scrollbar.grabber")
		grab_hover.set_content_margin_all(4)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, grab_hover)
		t.set_stylebox("grabber_pressed", type, grab_hover)
