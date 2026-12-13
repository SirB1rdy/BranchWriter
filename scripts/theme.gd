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
## Every theme is complete: it lists every value (no theme is built on another). Your own
## themes are JSON files in the themes folder next to the app (BWTheme.folder):
##   {"name": "Midnight", "values": {"colour.window.background": "#101418", ...every key...}}
## Make one with "Duplicate current theme" (a full copy you then change), put it in the
## folder or drop it on the window (it's copied there and applied). "name" is optional (the
## file name is used). A value the file leaves out gets BranchWriter's, and is reported. A theme changes only colours, corner rounding and font sizes: spacing is
## fixed (PADDING_X and the others below), so switching themes never moves anything.

const Log = preload("res://scripts/debug_log.gd")

## BranchWriter: the look from the design. Every theme lists every one of these keys.
const BRANCHWRITER := {
	"name": "BranchWriter",
	"values": {
		# the window, its top bar and the status bar
		"colour.window.background": "#26292d",
		"colour.bar.background": "#1f2226",
		"colour.bar.line": "#33373c",
		# text
		"colour.text.normal": "#d9dde2",
		"colour.text.bright": "#f2f4f6",          # hovered and pressed
		"colour.text.muted": "#9aa0a8",           # hints, placeholders, the file's name
		"colour.text.disabled": "#5c626b",
		"colour.text_selection": "#4cc38a59",
		"colour.focus": "#4cc38a",                # the outline of the text box you type in
		# buttons and menu titles
		"colour.control.background": "#2c3035",
		"colour.control.hover": "#33373c",
		"colour.control.pressed": "#3a3f46",
		# text boxes and lists
		"colour.input.background": "#16181c",
		"colour.input.border": "#33373c",
		"colour.list.selected": "#33373c",
		"colour.list.stripe": "#ffffff0f",         # every other row
		"colour.list.empty_text": "#9aa0a8",       # "No conditions use variables yet"
		# menus, tooltips, dialogs
		"colour.popup.background": "#1f2226",
		"colour.popup.border": "#33373c",
		"colour.popup.hover": "#33373c",
		"colour.tooltip.background": "#1a1c1f",
		"colour.scrollbar.grabber": "#454a52",
		"colour.scrollbar.grabber_hover": "#5c626b",
		# floating panels (Find, Problems, Variables...) and the sidebars they dock in
		"colour.panel.background": "#1f2226fa",
		"colour.panel.border": "#33373c",
		"colour.sidebar.background": "#1f2226",
		"colour.sidebar.border": "#33373c",
		"colour.dock_preview.fill": "#5999ff2e",   # where a panel lands when you drop it
		"colour.dock_preview.border": "#73b3ffe6",
		"colour.help.heading": "#f2f4f6",          # section titles in the Controls list
		"colour.help.text": "#d9dde2",
		# wires and the dots they connect to
		"colour.wire.lit": "#ffb833",              # a lit-up wire (hovered, or of a selected node)
		"colour.wire.port": "#d9d9d9",             # the dots on the nodes
		# nodes
		"colour.node.body_fallback": "#1f1f21",    # only used if Godot's node style isn't a flat one
		"colour.node.option_stripe": "#ffffff0f",  # every other option row
		"colour.node.condition_tint": "#ffe68c",   # an option's condition box when it's filled in
		"colour.node.field_label": "#9aa0a8",      # the small names above the fields
		"colour.node.lock_label": "#9aa0a8",       # "locked" in the title bar
		"colour.node.problem_mark": "#ff9e40",     # "2 problems" in the title bar
		# group boxes (their own colour comes from the group; these are how strong it is)
		"colour.group.title_text": "#ffffff",
		"opacity.group.body_open": 0.16,
		"opacity.group.body_folded": 0.55,
		# the minimap
		"colour.minimap.background": "#141417d9",
		"colour.minimap.border": "#ffffff26",
		"colour.minimap.wire": "#ffffff40",
		"colour.minimap.view": "#ffffffcc",
		"colour.minimap.selected": "#ffffff",
		# corner rounding
		"size.radius.control": 3,                  # buttons, text boxes, menu titles
		"size.radius.popup": 4,                    # menus, tooltips, dialogs
		"size.radius.panel": 4,
		"size.radius.dock_preview": 4,
		"size.radius.node_title": 6,
		"size.radius.group": 8,
		# font sizes
		"font.size.small": 12,                     # the labels in a node's title bar
		"font.size.status": 13,                    # the status bar under the canvas
		"font.size.heading": 17,                   # section titles in the Controls list
	},
}

## Classic: Godot's own gray colours, as BranchWriter looked before 1.3.0. A complete copy of
## BranchWriter with only colours and rounding changed, so nothing moves when you switch.
const CLASSIC := {
	"name": "Classic",
	"values": {
		# the window, its top bar and the status bar
		"colour.window.background": "#4d4d4d",
		"colour.bar.background": "#4d4d4d",
		"colour.bar.line": "#00000033",
		# text
		"colour.text.normal": "#dfdfdf",
		"colour.text.bright": "#f2f2f2",          # hovered and pressed
		"colour.text.muted": "#dfdfdf99",           # hints, placeholders, the file's name
		"colour.text.disabled": "#dfdfdf80",
		"colour.text_selection": "#80808099",
		"colour.focus": "#ffffffbf",                # the outline of the text box you type in
		# buttons and menu titles
		"colour.control.background": "#1a1a1a99",
		"colour.control.hover": "#39393999",
		"colour.control.pressed": "#00000099",
		# text boxes and lists
		"colour.input.background": "#1a1a1a99",
		"colour.input.border": "#00000000",
		"colour.list.selected": "#ffffff26",
		"colour.list.stripe": "#ffffff0f",         # every other row
		"colour.list.empty_text": "#ffffff80",       # "No conditions use variables yet"
		# menus, tooltips, dialogs
		"colour.popup.background": "#404040",
		"colour.popup.border": "#2d2d2d",
		"colour.popup.hover": "#5a5a5a",
		"colour.tooltip.background": "#404040",
		"colour.scrollbar.grabber": "#666666",
		"colour.scrollbar.grabber_hover": "#8c8c8c",
		# floating panels (Find, Problems, Variables...) and the sidebars they dock in
		"colour.panel.background": "#1c1c1ffa",
		"colour.panel.border": "#ffffff1f",
		"colour.sidebar.background": "#161618f7",
		"colour.sidebar.border": "#ffffff1a",
		"colour.dock_preview.fill": "#5999ff2e",   # where a panel lands when you drop it
		"colour.dock_preview.border": "#73b3ffe6",
		"colour.help.heading": "#a6bfff",          # section titles in the Controls list
		"colour.help.text": "#ffffffbf",
		# wires and the dots they connect to
		"colour.wire.lit": "#ffb833",              # a lit-up wire (hovered, or of a selected node)
		"colour.wire.port": "#d9d9d9",             # the dots on the nodes
		# nodes
		"colour.node.body_fallback": "#1f1f21",    # only used if Godot's node style isn't a flat one
		"colour.node.option_stripe": "#ffffff0f",  # every other option row
		"colour.node.condition_tint": "#ffe68c",   # an option's condition box when it's filled in
		"colour.node.field_label": "#ffffff99",      # the small names above the fields
		"colour.node.lock_label": "#ffffffbf",       # "locked" in the title bar
		"colour.node.problem_mark": "#ff9e40",     # "2 problems" in the title bar
		# group boxes (their own colour comes from the group; these are how strong it is)
		"colour.group.title_text": "#ffffff",
		"opacity.group.body_open": 0.16,
		"opacity.group.body_folded": 0.55,
		# the minimap
		"colour.minimap.background": "#141417d9",
		"colour.minimap.border": "#ffffff26",
		"colour.minimap.wire": "#ffffff40",
		"colour.minimap.view": "#ffffffcc",
		"colour.minimap.selected": "#ffffff",
		# corner rounding
		"size.radius.control": 3,                  # buttons, text boxes, menu titles
		"size.radius.popup": 3,                    # menus, tooltips, dialogs
		"size.radius.panel": 4,
		"size.radius.dock_preview": 4,
		"size.radius.node_title": 6,
		"size.radius.group": 8,
		# font sizes
		"font.size.small": 12,                     # the labels in a node's title bar
		"font.size.status": 13,                    # the status bar under the canvas
		"font.size.heading": 17,                   # section titles in the Controls list
	},
}

## Spacing is the same in every theme, so switching never moves anything; a theme only
## changes colours (colour.*, opacity.*), corner rounding (size.radius.*) and font sizes (font.size.*).
const PADDING_X := 8         # inside buttons, menu titles and text boxes
const PADDING_Y := 4
const PANEL_MARGIN := 8      # inside the floating panels
const BORDER := 1            # panels, text boxes, menus, the bars
const DOCK_PREVIEW_BORDER := 2
const GROUP_BORDER := 2
const GROUP_BORDER_FOLDED := 4
const WIRE_THICKNESS := 4.0  # at 100% zoom; thinner when zoomed out

const BUILT_IN := [BRANCHWRITER, CLASSIC]
const DEFAULT_THEME := "BranchWriter"
const KINDS := ["colour.", "size.", "opacity.", "font."]

static var folder := ""          # where your own theme files are (set by the editor at start)
static var _user_themes: Array = []  # the theme files found there (dictionaries like CLASSIC)
static var problems: Array = []  # what was wrong with the last theme used or file read (for the status bar)
static var theme_name := ""
static var _values := {}        # the theme in use, complete: key -> Color or float
static var godot_theme: Theme   # made from _values by build_godot_theme()
static var _boxes := {}         # shared styles: name -> StyleBoxFlat (updated in place)
static var _tracked: Array = []  # [WeakRef to a StyleBoxFlat, colour key]: updated in place too


## The names of the themes you can pick, in menu order: the built-in ones, then yours.
static func names() -> Array:
	return (BUILT_IN + _user_themes).map(func(t): return str(t["name"]))


static func is_built_in(wanted: String) -> bool:
	return BUILT_IN.any(func(t): return str(t["name"]) == wanted)


static func _find(wanted: String) -> Dictionary:
	for t in BUILT_IN + _user_themes:
		if str(t["name"]) == wanted:
			return t
	return {}


## Read the theme files in the folder again (at start, and when a menu or Preferences opens).
static func scan() -> void:
	_user_themes.clear()
	problems.clear()
	if folder == "" or not DirAccess.dir_exists_absolute(folder):
		return
	var files := Array(DirAccess.get_files_at(folder)).filter(func(f): return str(f).to_lower().ends_with(".json"))
	files.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	for file in files:
		var t := read_file(folder.path_join(file))
		if t.is_empty():
			continue
		if _find(str(t["name"])).is_empty():
			_user_themes.append(t)
		else:
			problems.append("%s: there's already a theme called '%s'" % [file, t["name"]])


## A theme file as a theme (like CLASSIC), or {} when it isn't one (the reason is in problems).
static func read_file(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("values")) != TYPE_DICTIONARY:
		problems.append("%s isn't a theme (it needs a \"values\" list)" % path.get_file())
		return {}
	var t := {
		"name": str(data.get("name", path.get_file().get_basename())).strip_edges(),
		"values": data["values"],
		"file": path,
	}
	if t["name"] == "":
		t["name"] = path.get_file().get_basename()
	return t


## "Duplicate current theme": the whole theme in use, every value, as a new file in the
## folder ("<name> copy.json", or "copy 2"...), to change and pick. Returns its path ("" = failed).
static func save_copy() -> String:
	DirAccess.make_dir_recursive_absolute(folder)
	var base := "%s copy" % theme_name
	var copy_name := base
	var n := 2
	while not _find(copy_name).is_empty() or FileAccess.file_exists(folder.path_join(copy_name + ".json")):
		copy_name = "%s %d" % [base, n]
		n += 1
	var values := {}
	for key in BRANCHWRITER["values"]:  # in BranchWriter's order, so every file reads the same
		var v = _values[key]
		if v is Color:
			values[key] = "#" + v.to_html(v.a < 1.0)
		elif is_equal_approx(v, roundf(v)):
			values[key] = int(v)
		else:
			values[key] = v
	var path := folder.path_join(copy_name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		problems = ["Couldn't write %s (error %d)" % [path.get_file(), FileAccess.get_open_error()]]
		return ""
	f.store_string(JSON.stringify({"name": copy_name, "values": values}, "\t", false))
	f.close()
	scan()
	return path


## A theme file dropped on the window: copy it into the folder (replacing an older copy of
## the same file) and return the theme's name, or "" when it isn't a theme.
static func add_file(path: String) -> String:
	problems.clear()
	var t := read_file(path)
	if t.is_empty():
		return ""
	if is_built_in(str(t["name"])):
		problems.append("'%s' is a built-in theme; give yours another name" % t["name"])
		return ""
	DirAccess.make_dir_recursive_absolute(folder)
	var target := folder.path_join(path.get_file())
	if path.simplify_path() != target.simplify_path():
		var err := DirAccess.copy_absolute(path, target)
		if err != OK:
			problems.append("Couldn't copy %s into the themes folder (error %d)" % [path.get_file(), err])
			return ""
	scan()
	return str(t["name"])


## Switch to a theme (by name; an unknown name gives Classic). Returns the name used.
static func use(wanted: String) -> String:
	var t := _find(wanted)
	if t.is_empty():
		Log.d("theme", "No theme called '%s'; using %s" % [wanted, DEFAULT_THEME])
		t = _find(DEFAULT_THEME)
	_values = _resolve(t)
	theme_name = str(t["name"])
	_update_boxes()
	godot_theme = build_godot_theme()
	Log.d("theme", "Theme: %s (%d values)" % [theme_name, _values.size()])
	return theme_name


## A theme's values, every key (what the theme leaves out or gets wrong: BranchWriter's,
## noted in problems).
static func _resolve(t: Dictionary) -> Dictionary:
	var values := {}
	problems.clear()
	for key in t["values"]:
		var parsed = _parse(str(key), t["values"][key], t)
		if parsed != null:
			values[str(key)] = parsed
	# a value the theme leaves out (or got wrong): BranchWriter's, so the editor always has one
	var missing: Array = []
	for key in BRANCHWRITER["values"]:
		if not values.has(key):
			values[key] = _parse(key, BRANCHWRITER["values"][key], BRANCHWRITER)
			missing.append(key)
	if not missing.is_empty():
		problems.append("%d value(s) missing, BranchWriter's used (e.g. '%s')" % [missing.size(), missing.front()])
	return values


## A theme's values without switching to it (the pictures on the theme cards).
static func values_of(wanted: String) -> Dictionary:
	var t := _find(wanted)
	if t.is_empty():
		t = BRANCHWRITER
	var kept := problems.duplicate()
	var values := _resolve(t)
	problems = kept
	return values


## A value from a theme, checked: the key must be one BranchWriter has (so it's one the
## editor uses), and the value of the kind the key says. Anything else is left out and noted.
static func _parse(key: String, raw: Variant, from: Dictionary) -> Variant:
	var where := str(from.get("file", from["name"])).get_file()
	if from.has("file") and not BRANCHWRITER["values"].has(key):  # (a theme file of yours)
		problems.append("%s: '%s' isn't a theme value (only colour.*, size.radius.*, opacity.* and font.size.*)" % [where, key])
		return null
	if key.begins_with("colour."):
		if typeof(raw) == TYPE_STRING and Color.html_is_valid(raw):
			return Color.html(raw)
	elif key.begins_with("size.") or key.begins_with("opacity.") or key.begins_with("font."):
		if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
			return float(raw)
	problems.append("%s: '%s' should be %s, not %s" % [where, key,
			"a colour like \"#26292d\"" if key.begins_with("colour.") else "a number", JSON.stringify(raw)])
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
## name: "list.heading" and "list.heading_first" (a category title in the Controls list, with a
## line under it; the first one has less room above it), "panel" (a floating window), "panel.docked" and "panel.docked_bottom" (a window in
## a sidebar: no box of its own, the sidebar is its background; the bottom one has a line
## above it), "sidebar.left", "sidebar.right", "dock_preview".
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
				sb.set_border_width_all(BORDER)
				sb.set_corner_radius_all(int(size("size.radius.panel")))
				sb.set_content_margin_all(PANEL_MARGIN)
			"panel.docked", "panel.docked_bottom":
				sb.bg_color = Color(0, 0, 0, 0)
				sb.border_color = colour("colour.sidebar.border")
				sb.set_border_width_all(0)
				if box_name == "panel.docked_bottom":
					sb.border_width_top = BORDER
				sb.set_corner_radius_all(0)
				sb.set_content_margin_all(PANEL_MARGIN)
			"list.heading", "list.heading_first":
				sb.bg_color = Color(0, 0, 0, 0)
				sb.border_color = colour("colour.panel.border")
				sb.set_border_width_all(0)
				sb.border_width_bottom = BORDER
				sb.content_margin_left = PADDING_X
				sb.content_margin_right = PADDING_X
				sb.content_margin_top = 6 if box_name == "list.heading_first" else 18
				sb.content_margin_bottom = 4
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
				sb.set_border_width_all(DOCK_PREVIEW_BORDER)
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
##   BWTopBar, BWStatusBar, BWBarText, BWStatusText, BWStatusMuted, BWBarButton,
##   BWNav (Preferences' page list), BWNote (a note under a setting), BWGroupLabel
## The controls only get styles for the colours the theme has; others keep Godot's look.
static func build_godot_theme() -> Theme:
	var t := Theme.new()
	_variation(t, "BWFieldLabel", "Label", {"font_color": colour("colour.node.field_label")})
	_variation(t, "BWLockLabel", "Label", {"font_color": colour("colour.node.lock_label")},
			font_size("font.size.small"))
	_variation(t, "BWProblemMark", "Label", {"font_color": colour("colour.node.problem_mark")},
			font_size("font.size.small"))
	_variation(t, "BWGroupTitle", "Label", {"font_color": colour("colour.group.title_text")})
	_variation(t, "BWHelpHeading", "Label", {"font_color": colour("colour.help.heading")},
			font_size("font.size.heading"))
	var bold := FontVariation.new()  # the default font, a bit heavier
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.6
	t.set_font("font", "BWHelpHeading", bold)
	_variation(t, "BWHelpText", "Label", {"font_color": colour("colour.help.text")})
	# the top bar and the status bar under the canvas
	t.set_type_variation("BWTopBar", "PanelContainer")
	t.set_type_variation("BWStatusBar", "PanelContainer")
	var bar := _flat("colour.bar.background", "")
	bar.border_color = colour("colour.bar.line")
	bar.border_width_bottom = BORDER
	# the menu titles and buttons have their own padding: the bar adds only a little at the ends
	bar.content_margin_left = PADDING_X / 2.0
	bar.content_margin_right = PADDING_X
	bar.content_margin_top = 0
	bar.content_margin_bottom = 0
	t.set_stylebox("panel", "BWTopBar", bar)
	var status_bar := _flat("colour.bar.background", "")
	status_bar.border_color = colour("colour.bar.line")
	status_bar.border_width_top = BORDER
	status_bar.content_margin_left = 12
	status_bar.content_margin_right = 12
	status_bar.content_margin_top = 3
	status_bar.content_margin_bottom = 3
	t.set_stylebox("panel", "BWStatusBar", status_bar)
	var text_colour := colour("colour.text.normal")
	var muted_colour := colour("colour.text.muted")
	_variation(t, "BWBarText", "Label", {"font_color": muted_colour})
	_variation(t, "BWStatusText", "Label", {"font_color": text_colour}, font_size("font.size.status"))
	_variation(t, "BWStatusMuted", "Label", {"font_color": muted_colour}, font_size("font.size.status"))
	# Preferences: the page list on the left (a darker sidebar, roomy rows, the open page
	# highlighted) and the small notes under the settings
	t.set_type_variation("BWNav", "ItemList")
	var nav := _flat("colour.bar.background", "")
	nav.border_color = colour("colour.bar.line")
	nav.border_width_right = BORDER
	nav.set_content_margin_all(8)
	t.set_stylebox("panel", "BWNav", nav)
	t.set_stylebox("focus", "BWNav", StyleBoxEmpty.new())
	# the open page: the accent bar, also while the mouse is still on it (the moment you click)
	for item in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		var on := _flat("colour.control.hover")
		on.border_color = colour("colour.focus")
		on.border_width_left = 2
		t.set_stylebox(item, "BWNav", on)
	t.set_stylebox("hovered", "BWNav", _flat("colour.control.background"))  # hover alone: plain
	t.set_constant("v_separation", "BWNav", 10)
	t.set_constant("h_separation", "BWNav", 8)
	t.set_color("font_color", "BWNav", colour("colour.text.muted"))
	t.set_color("font_hovered_color", "BWNav", colour("colour.text.normal"))
	t.set_color("font_selected_color", "BWNav", colour("colour.text.bright"))
	_variation(t, "BWNote", "Label", {"font_color": muted_colour}, font_size("font.size.status"))
	_variation(t, "BWGroupLabel", "Label", {"font_color": muted_colour}, font_size("font.size.small"))
	# words in the status bar you can click (problems, zoom): text only, brighter on hover
	t.set_type_variation("BWStatusLink", "Button")
	for item in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		t.set_stylebox(item, "BWStatusLink", StyleBoxEmpty.new())
	t.set_font_size("font_size", "BWStatusLink", font_size("font.size.status"))
	t.set_color("font_color", "BWStatusLink", muted_colour)
	t.set_color("font_hover_color", "BWStatusLink", colour("colour.text.bright"))
	t.set_color("font_pressed_color", "BWStatusLink", colour("colour.text.bright"))
	t.set_color("font_hover_pressed_color", "BWStatusLink", colour("colour.text.bright"))
	t.set_color("font_focus_color", "BWStatusLink", muted_colour)
	# the icon buttons in the top bar: no background until you hover them
	t.set_type_variation("BWBarButton", "Button")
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
	_text_colours(t)
	_buttons(t)
	_inputs(t)
	_popups(t)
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
	if radius_key != "":
		sb.set_corner_radius_all(int(size(radius_key)))
	sb.content_margin_left = PADDING_X
	sb.content_margin_right = PADDING_X
	sb.content_margin_top = PADDING_Y
	sb.content_margin_bottom = PADDING_Y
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
	line.color = colour("colour.bar.line")
	line.vertical = true
	t.set_stylebox("separator", "VSeparator", line)
	var hline: StyleBoxLine = line.duplicate()
	hline.vertical = false
	t.set_stylebox("separator", "HSeparator", hline)


## No background, but the same padding as _flat(), so a control is the same size in every state.
static func _padding_only() -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = PADDING_X
	sb.content_margin_right = PADDING_X
	sb.content_margin_top = PADDING_Y
	sb.content_margin_bottom = PADDING_Y
	return sb


static func _focus_ring() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = colour("colour.focus")
	sb.set_border_width_all(BORDER)
	sb.set_corner_radius_all(int(size("size.radius.control")))
	return sb


static func _inputs(t: Theme) -> void:
	for type in ["LineEdit", "TextEdit"]:
		var normal := _flat("colour.input.background")
		normal.border_color = colour("colour.input.border")
		normal.set_border_width_all(BORDER)
		var focus: StyleBoxFlat = normal.duplicate()
		focus.border_color = colour("colour.focus")
		var read_only: StyleBoxFlat = normal.duplicate()
		read_only.bg_color.a *= 0.5
		t.set_stylebox("normal", type, normal)
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("read_only", type, read_only)
	for type in ["ItemList", "Tree"]:
		# the lists sit in a window that already has a background, border and margin
		t.set_stylebox("panel", type, StyleBoxEmpty.new())
		for item in ["selected", "selected_focus", "hovered"]:
			t.set_stylebox(item, type, _flat("colour.list.selected"))
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor", type, StyleBoxEmpty.new())
		t.set_stylebox("cursor_unfocused", type, StyleBoxEmpty.new())


static func _popups(t: Theme) -> void:
	var panel := _flat("colour.popup.background", "size.radius.popup")
	panel.border_color = colour("colour.popup.border")
	panel.set_border_width_all(BORDER)
	panel.set_content_margin_all(4)
	t.set_stylebox("panel", "PopupMenu", panel)
	t.set_stylebox("hover", "PopupMenu", _flat("colour.popup.hover"))
	var sep := StyleBoxLine.new()
	sep.color = colour("colour.popup.border")
	t.set_stylebox("separator", "PopupMenu", sep)
	t.set_stylebox("labeled_separator_left", "PopupMenu", sep)
	t.set_stylebox("labeled_separator_right", "PopupMenu", sep)
	var tip := _flat("colour.tooltip.background", "size.radius.popup")
	tip.border_color = colour("colour.popup.border")
	tip.set_border_width_all(BORDER)
	t.set_stylebox("panel", "TooltipPanel", tip)
	# dialogs (Unsaved changes, About...): their body, and the frame drawn around them
	var body := _flat("colour.popup.background", "size.radius.popup")
	body.set_content_margin_all(8)
	t.set_stylebox("panel", "AcceptDialog", body)
	var frame := StyleBoxFlat.new()
	frame.bg_color = colour("colour.popup.background")
	frame.border_color = colour("colour.popup.border")
	frame.set_border_width_all(BORDER)
	frame.expand_margin_top = 28  # Godot draws the title in this margin
	frame.expand_margin_left = 1
	frame.expand_margin_right = 1
	frame.expand_margin_bottom = 1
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
		var grab_hover := _flat("colour.scrollbar.grabber_hover")
		grab_hover.set_content_margin_all(4)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, grab_hover)
		t.set_stylebox("grabber_pressed", type, grab_hover)
