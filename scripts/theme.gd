extends RefCounted
class_name BWTheme
## The look of the editor: every colour, size and font size, by name, and the Godot theme
## made from them. Pick a theme with View > Theme; BWAppearance.apply_theme() switches to it.
##
## Every key starts with what kind of value it is, so a key always says what it holds:
##   colour.*   a colour ("#rrggbb" or "#rrggbbaa")      BWTheme.colour("colour.wire.lit")
##   size.*     a size in pixels (radius, border, margin)  BWTheme.size("size.radius.panel")
##   opacity.*  0 (see-through) to 1 (solid)                BWTheme.opacity("opacity.group.body_open")
##   font.*     a font setting (font.size.* in pixels)      BWTheme.font_size("font.size.small")
## Asking for a key with the wrong kind (BWTheme.colour("size.radius.panel")) is an error.
##
## Every theme is a complete JSON file: it lists every value (no theme is built on another).
##   themes/          the built-in ones (BranchWriter.json, Light.json...), part of the app
##   themes/user/     yours, next to the app (BWTheme.folder): "Duplicate current theme"
##                    saves a full copy there to change, and a theme file dropped on the
##                    window is copied there and applied
##   {"name": "Midnight", "values": {"colour.window.background": "#101418", ...every key...}}
## "name" is optional (the file name is used). BranchWriter.json is the reference: it has
## every key the editor uses, and a value another theme leaves out gets BranchWriter's (and
## is reported). A theme changes only colours, corner rounding and font sizes: spacing is
## fixed (PADDING_X and the others below), so switching themes never moves anything.

const Log = preload("res://scripts/debug_log.gd")

## Spacing is the same in every theme, so switching never moves anything; a theme only
## changes colours (colour.*, opacity.*), corner rounding (size.radius.*) and font sizes (font.size.*).
const PADDING_X := 8         # inside buttons, menu titles and text boxes
const PADDING_Y := 4
const PANEL_MARGIN := 8      # inside the floating panels
const SCROLLBAR := 8         # how wide a scrollbar is
const BORDER := 1            # panels, text boxes, menus, the bars
const DOCK_PREVIEW_BORDER := 2
const GROUP_BORDER := 2
const GROUP_BORDER_FOLDED := 4
const WIRE_THICKNESS := 4.0  # at 100% zoom; thinner when zoomed out

const BUILT_IN_FOLDER := "res://themes"  # the built-in theme files (inside the app)
const DEFAULT_THEME := "BranchWriter"         # also the reference: it has every key
const KINDS := ["colour.", "size.", "opacity.", "font."]

static var folder := ""          # where your own theme files are: themes/user next to the app (set at start)
static var _built_in: Array = []  # the built-in theme files, read once (dictionaries: name, values, file)
static var _user_themes: Array = []  # your theme files, read again by scan()
static var problems: Array = []  # what was wrong with the last theme used or file read (for the status bar)
static var theme_name := ""
static var _values := {}        # the theme in use, complete: key -> Color or float
static var godot_theme: Theme   # made from _values by build_godot_theme()
static var _boxes := {}         # shared styles: name -> StyleBoxFlat (updated in place)
static var _tracked: Array = []  # [WeakRef to a StyleBoxFlat, colour key]: updated in place too


## The names of the themes you can pick, in menu order: the built-in ones (BranchWriter
## first), then yours.
static func names() -> Array:
	_read_built_in()
	return (_built_in + _user_themes).map(func(t): return str(t["name"]))


static func comes_built_in(wanted: String) -> bool:
	_read_built_in()
	return _built_in.any(func(t): return str(t["name"]) == wanted)


static func _find(wanted: String) -> Dictionary:
	_read_built_in()
	for t in _built_in + _user_themes:
		if str(t["name"]) == wanted:
			return t
	return {}


## BranchWriter's theme: the reference for which keys there are, and their fallback values.
static func _reference() -> Dictionary:
	_read_built_in()
	for t in _built_in:
		if str(t["name"]) == DEFAULT_THEME:
			return t
	return {"name": DEFAULT_THEME, "values": {}}


static func _read_built_in() -> void:
	if not _built_in.is_empty():
		return
	var files := Array(DirAccess.get_files_at(BUILT_IN_FOLDER)).filter(func(f): return str(f).to_lower().ends_with(".json"))
	for file in files:
		var t := read_file(BUILT_IN_FOLDER.path_join(file))
		if not t.is_empty():
			_built_in.append(t)
	_built_in.sort_custom(func(a, b):
		if str(a["name"]) == DEFAULT_THEME or str(b["name"]) == DEFAULT_THEME:
			return str(a["name"]) == DEFAULT_THEME
		return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	if _reference()["values"].is_empty():
		push_error("BWTheme: %s/%s.json is missing; every colour will show as magenta" % [BUILT_IN_FOLDER, DEFAULT_THEME])


## Read every theme file again, the built-in ones too (View > Theme > Reload theme: you
## changed a theme's file and want to see it). (Not called reload(): every script already has
## that one, and it starts the script over.)
static func read_again() -> void:
	_built_in.clear()
	scan()


## Read your theme files again (at start, and when a menu or Preferences opens).
static func scan() -> void:
	_read_built_in()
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


## A theme file as a theme ({name, values, file}), or {} when it isn't one (the reason is in problems).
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


## "Duplicate current theme": the whole theme in use, every value, as a new file in your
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
	for key in _reference()["values"]:  # in BranchWriter's order, so every file reads the same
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


## Change one colour in the file of the theme in use (your own one). Only that value: the
## rest of the file, read again just before, stays as it is. Returns what went wrong, or "".
static func save_colour(key: String, c: Color) -> String:
	var path := str(_find(theme_name).get("file", ""))
	if path == "" or comes_built_in(theme_name):
		return "A built-in theme can't be changed"
	var file_name := path.get_file()
	var text := FileAccess.get_file_as_string(path)
	var code := "#" + c.to_html(c.a < 1.0)
	var entry := RegEx.create_from_string("(\"%s\"\\s*:\\s*)(\"(?:[^\"\\\\]|\\\\.)*\"|[^\\s,}]+)" % key.replace(".", "\\."))
	if entry.search(text) != null:
		text = entry.sub(text, "$1\"%s\"" % code)
	else:  # the file left this one out
		text = RegEx.create_from_string("(\"values\"\\s*:\\s*\\{)(\\s*)(?=\")").sub(text, "$1$2\"%s\": \"%s\",$2" % [key, code])
	var json := JSON.new()  # (parse_string() would also report an error)
	var data = json.data if json.parse(text) == OK else null
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("values")) != TYPE_DICTIONARY or data["values"].get(key) != code:
		return "Not saved: %s isn't a theme file BranchWriter can read" % file_name
	# into a second file first, so the theme's own file is never half written
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null or not f.store_string(text):
		return "Not saved: couldn't write in the themes folder"
	f.close()
	if f.get_error() != OK or DirAccess.rename_absolute(path + ".tmp", path) != OK:
		return "Not saved: couldn't write %s" % file_name
	return ""


## A theme file dropped on the window: copy it into your folder (replacing an older copy of
## the same file) and return the theme's name, or "" when it isn't a theme.
static func add_file(path: String) -> String:
	problems.clear()
	var t := read_file(path)
	if t.is_empty():
		return ""
	if comes_built_in(str(t["name"])):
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


## Another colour in the theme in use, without saving it (Preferences, while you pick one).
static func set_colour(key: String, c: Color) -> void:
	_values[key] = c
	_update_boxes()
	godot_theme = build_godot_theme()


## Switch to a theme (by name; an unknown name gives BranchWriter). Returns the name used.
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
	var ref := _reference()
	for key in ref["values"]:
		if not values.has(key):
			values[key] = _parse(key, ref["values"][key], ref)
			missing.append(key)
	if not missing.is_empty():
		problems.append("%d value(s) missing, BranchWriter's used (e.g. '%s')" % [missing.size(), missing.front()])
	return values


## A theme's values without switching to it (the pictures on the theme cards).
static func values_of(wanted: String) -> Dictionary:
	var t := _find(wanted)
	if t.is_empty():
		t = _reference()
	var kept := problems.duplicate()
	var values := _resolve(t)
	problems = kept
	return values


## A value from a theme, checked: the key must be one BranchWriter has (so it's one the
## editor uses), and the value of the kind the key says. Anything else is left out and noted.
static func _parse(key: String, raw: Variant, from: Dictionary) -> Variant:
	var where := str(from.get("file", from["name"])).get_file()
	var ref := _reference()
	if from.get("file", "") != ref.get("file", "") and not ref["values"].has(key):  # (BranchWriter itself is the list of keys)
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

## Every value a theme has.
static func keys() -> Array:
	return _reference()["values"].keys()


## Is this a colour you can (partly) see through: in this theme, or in a built-in one?
static func can_see_through(key: String) -> bool:
	_read_built_in()
	return colour(key).a < 1.0 or _built_in.any(func(t): return str(t["values"].get(key, "")).length() == 9)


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
## line under it; the first one has less room above it), "panel" (something that floats), "panel.window" (a floating window: its bar goes to the edges),
## "panel.docked_left", "panel.docked_left_bottom" and the same for the right (a window in a
## sidebar: no box of its own, the sidebar is its background; the bottom one has a line above
## it), "panel_bar" and "panel_bar.docked" (a window's bar: like the top bar; a floating one
## follows the window's round corners), "sidebar.left", "sidebar.right", "dock_preview".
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
			"panel", "panel.window":
				sb.bg_color = colour("colour.panel.background")
				sb.border_color = colour("colour.panel.border")
				sb.set_border_width_all(BORDER)
				sb.set_corner_radius_all(int(size("size.radius.panel")))
				sb.set_content_margin_all(PANEL_MARGIN if box_name == "panel" else BORDER)
			"panel_bar", "panel_bar.docked":
				sb.bg_color = colour("colour.bar.background")
				sb.border_color = colour("colour.bar.line")
				sb.border_width_bottom = BORDER
				if box_name == "panel_bar":
					sb.corner_radius_top_left = maxi(0, int(size("size.radius.panel")) - BORDER)
					sb.corner_radius_top_right = sb.corner_radius_top_left
				sb.content_margin_left = PANEL_MARGIN
				sb.content_margin_right = PADDING_X / 2.0
				sb.content_margin_top = 0
				sb.content_margin_bottom = BORDER
			"panel.docked_left", "panel.docked_left_bottom", "panel.docked_right", "panel.docked_right_bottom":
				sb.bg_color = Color(0, 0, 0, 0)
				sb.border_color = colour("colour.sidebar.border")
				sb.border_width_top = BORDER if box_name.ends_with("_bottom") else 0
				# (the sidebar's own line, on the side of the chart, stays in sight)
				sb.content_margin_left = BORDER if box_name.contains("right") else 0
				sb.content_margin_right = 0 if box_name.contains("right") else BORDER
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
##   BWWindowButton (in a window's bar),
##   BWPage (Preferences' background), BWNav (its page list), BWNote (a note under a setting),
##   BWWarning, BWGroupLabel, BWListRow (a row with a line under it)
## The controls only get styles for the colours the theme has; others keep Godot's look.
static func build_godot_theme() -> Theme:
	var t := Theme.new()
	_variation(t, "BWFieldLabel", "Label", {"font_color": colour("colour.node.field_label")})
	_variation(t, "BWLockLabel", "Label", {"font_color": colour("colour.node.lock_label")},
			font_size("font.size.small"))
	_variation(t, "BWProblemMark", "Label", {"font_color": colour("colour.node.problem_mark")},
			font_size("font.size.small"))
	_variation(t, "BWWarning", "Label", {"font_color": colour("colour.text.warning")},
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
	t.set_type_variation("BWPage", "PanelContainer")
	var page := StyleBoxFlat.new()
	page.bg_color = colour("colour.window.background")
	t.set_stylebox("panel", "BWPage", page)
	t.set_type_variation("BWListRow", "PanelContainer")
	var list_row := StyleBoxFlat.new()
	list_row.draw_center = false
	list_row.border_color = colour("colour.bar.line")
	list_row.border_width_bottom = BORDER
	list_row.content_margin_top = 2
	list_row.content_margin_bottom = 3
	t.set_stylebox("panel", "BWListRow", list_row)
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
	t.set_color("font_selected_color", "BWNav", colour("colour.text.selected"))
	t.set_color("font_hovered_selected_color", "BWNav", colour("colour.text.selected"))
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
	# the buttons in a window's bar: the same, with room for a text
	t.set_type_variation("BWWindowButton", "BWBarButton")
	for item in ["normal", "disabled", "hover", "pressed", "hover_pressed"]:
		var sb: StyleBox = t.get_stylebox(item, "BWBarButton").duplicate()
		sb.content_margin_left = PADDING_X
		sb.content_margin_right = PADDING_X
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		t.set_stylebox(item, "BWWindowButton", sb)
	t.set_color("icon_normal_color", "BWBarButton", text_colour)
	t.set_color("icon_hover_color", "BWBarButton", colour("colour.text.selected"))
	t.set_color("icon_pressed_color", "BWBarButton", colour("colour.text.selected"))
	t.set_color("icon_hover_pressed_color", "BWBarButton", colour("colour.text.selected"))
	t.set_color("icon_disabled_color", "BWBarButton", colour("colour.text.disabled"))
	_text_colours(t)
	_buttons(t)
	_inputs(t)
	_popups(t)
	_scrollbars(t)
	_ticks(t)
	_canvas(t)
	_recolour_icons(t)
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
	var selected := colour("colour.text.selected")  # on colour.control.hover / pressed / list.selected
	t.set_color("font_color", "Label", normal)
	for type in ["Button", "MenuBar", "OptionButton", "CheckBox", "CheckButton", "MenuButton", "LinkButton"]:
		# (tick boxes and links get no background when hovered or on, so their text stays bright)
		var active := bright if type in ["CheckBox", "CheckButton", "LinkButton"] else selected
		t.set_color("font_color", type, normal)
		t.set_color("font_hover_color", type, active)
		t.set_color("font_pressed_color", type, active)
		t.set_color("font_hover_pressed_color", type, active)
		t.set_color("font_focus_color", type, bright)
		t.set_color("font_disabled_color", type, disabled)
	t.set_color("icon_normal_color", "MenuButton", normal)  # (a window's three dots)
	for state in ["hover", "pressed", "hover_pressed"]:
		t.set_color("icon_%s_color" % state, "MenuButton", selected)
	for type in ["LineEdit", "TextEdit"]:
		t.set_color("font_color", type, normal)
		t.set_color("font_placeholder_color", type, muted)
		t.set_color("font_readonly_color", type, muted)
		t.set_color("caret_color", type, bright)
		t.set_color("clear_button_color", type, normal)
		t.set_color("clear_button_color_pressed", type, bright)
		t.set_color("selection_color", type, colour("colour.text_selection"))
		t.set_color("font_selected_color", type, selected)
	for type in ["ItemList", "Tree"]:
		t.set_color("font_color", type, normal)
		t.set_color("font_hovered_color", type, selected)
		t.set_color("font_selected_color", type, selected)
		t.set_color("font_hovered_selected_color", type, selected)
	t.set_color("font_color", "PopupMenu", normal)
	# (Godot draws a hovered menu row's text in font_color, so the hover box is made to suit
	# the normal text: in high contrast it's the background with an edge, not a light fill)
	t.set_color("font_hover_color", "PopupMenu", normal)
	t.set_color("font_disabled_color", "PopupMenu", disabled)
	t.set_color("font_separator_color", "PopupMenu", muted)
	t.set_color("font_accelerator_color", "PopupMenu", muted)
	t.set_color("font_color", "TooltipLabel", normal)
	t.set_color("title_color", "Window", normal)


static func _buttons(t: Theme) -> void:
	for type in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", type, _edged(_flat("colour.control.background")))
		t.set_stylebox("hover", type, _edged(_flat("colour.control.hover")))
		t.set_stylebox("pressed", type, _edged(_flat("colour.control.pressed")))
		t.set_stylebox("hover_pressed", type, _edged(_flat("colour.control.pressed")))
		var off := _edged(_flat("colour.control.background"))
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


## A button's edge (colour.control.border: see-through in most themes, so only themes that
## want edges show them; the padding stays the same, so nothing moves).
static func _edged(sb: StyleBoxFlat) -> StyleBoxFlat:
	sb.border_color = colour("colour.control.border")
	if sb.border_color.a == 0.0:  # (else the see-through black shows as dark dots in the corners)
		sb.border_color = Color(sb.bg_color, 0.0)
	sb.set_border_width_all(BORDER)
	return sb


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
		for item in ["selected", "selected_focus", "hovered", "hovered_selected", "hovered_selected_focus"]:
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
	t.set_stylebox("hover", "PopupMenu", _edged(_flat("colour.popup.hover")))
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
		track.set_content_margin_all(SCROLLBAR / 2.0)  # (the bar is as wide as its track)
		var grab := _flat("colour.scrollbar.grabber")
		grab.set_content_margin_all(4)
		var grab_hover := _flat("colour.scrollbar.grabber_hover")
		grab_hover.set_content_margin_all(4)
		t.set_stylebox("scroll", type, track)
		t.set_stylebox("scroll_focus", type, track)
		t.set_stylebox("grabber", type, grab)
		t.set_stylebox("grabber_highlight", type, grab_hover)
		t.set_stylebox("grabber_pressed", type, grab_hover)


## The canvas and the nodes on it (a node's title bar has the node's own colour: dialogue_node.gd).
static func _canvas(t: Theme) -> void:
	var back: StyleBoxFlat = ThemeDB.get_default_theme().get_stylebox("panel", "GraphEdit").duplicate()
	back.bg_color = colour("colour.canvas.background")
	t.set_stylebox("panel", "GraphEdit", back)
	t.set_color("grid_minor", "GraphEdit", colour("colour.canvas.grid_minor"))
	t.set_color("grid_major", "GraphEdit", colour("colour.canvas.grid_major"))
	t.set_color("connection_rim_color", "GraphEdit", colour("colour.canvas.background"))
	t.set_color("selection_fill", "GraphEdit", colour("colour.canvas.selection"))
	t.set_color("selection_stroke", "GraphEdit", Color(colour("colour.canvas.selection"), 0.8))
	t.set_color("font_color", "GraphNodeTitleLabel", colour("colour.node.title_text"))
	t.set_color("resizer_color", "GraphNode", colour("colour.text.normal"))


## Godot's own small icons (arrows, a dialog's x, the slider) are light, for a dark look: the
## same icons in the theme's text colour.
static func _recolour_icons(t: Theme) -> void:
	var paint := RegEx.create_from_string("(fill|stroke)=\"#[0-9a-fA-F]+\"")
	var to := "$1=\"#%s\"" % colour("colour.text.normal").to_html(false)
	for icon in [["submenu", "PopupMenu"], ["close", "Window"], ["close_pressed", "Window"], ["arrow", "OptionButton"],
			["arrow", "Tree"], ["arrow_collapsed", "Tree"], ["grabber", "HSlider"], ["grabber_highlight", "HSlider"], ["tick", "HSlider"]]:
		var original := ThemeDB.get_default_theme().get_icon(icon[0], icon[1]) as DPITexture
		if original != null:
			t.set_icon(icon[0], icon[1], DPITexture.create_from_string(paint.sub(original.get_source(), to, true)))
	for part in [["slider", "colour.control.pressed"], ["grabber_area", "colour.scrollbar.grabber"], ["grabber_area_highlight", "colour.scrollbar.grabber_hover"]]:
		var bar: StyleBoxFlat = ThemeDB.get_default_theme().get_stylebox(part[0], "HSlider").duplicate()
		bar.bg_color = colour(part[1])
		t.set_stylebox(part[0], "HSlider", bar)
	for item in ["up", "up_hover", "up_pressed", "down", "down_hover", "down_pressed"]:
		t.set_color(item + "_icon_modulate", "SpinBox", colour("colour.text.normal"))


## The tick boxes and radio buttons, in windows and in menus, in the theme's colours (Godot's
## own empty ones are too faint to see on a dark menu).
static func _ticks(t: Theme) -> void:
	for off in ["", "_disabled"]:
		var edge := colour("colour.text.disabled" if off != "" else "colour.text.muted")
		var fill := colour("colour.text.disabled" if off != "" else "colour.focus")
		var mark := colour("colour.window.background").to_html(false)
		var shapes := {
			"unchecked": '<rect x="2.5" y="2.5" width="11" height="11" rx="2" fill="none" stroke="#%s"/>' % edge.to_html(false),
			"checked": '<rect x="2" y="2" width="12" height="12" rx="2.5" fill="#%s"/><path d="M4.8 8.2 L7 10.4 L11.2 5.8" fill="none" stroke="#%s" stroke-width="1.8"/>' % [fill.to_html(false), mark],
			"radio_unchecked": '<circle cx="8" cy="8" r="5.5" fill="none" stroke="#%s"/>' % edge.to_html(false),
			"radio_checked": '<circle cx="8" cy="8" r="6" fill="#%s"/><circle cx="8" cy="8" r="2.5" fill="#%s"/>' % [fill.to_html(false), mark],
		}
		for shape in shapes:
			var icon := DPITexture.create_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16"><g opacity="%.2f">%s</g></svg>'
					% [(edge if shape.ends_with("unchecked") else fill).a, shapes[shape]])
			for type in ["CheckBox", "PopupMenu"]:
				t.set_icon(shape + off, type, icon)
