extends Control
class_name BWHelpTools
## Help (Controls, README, About), Tools > Check and play a dialogue, the Problems window and the
## welcome on the first launch.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor


# ============================================================================
# Help: About, Controls and README
# ============================================================================

const REPO_URL := "https://github.com/SirB1rdy/BranchWriter"
const README_URL := REPO_URL + "#readme"

## Help > About: what's new in this version (update it with each release).
const WHATS_NEW := [
	"A new look and its own icon: a slim top bar with undo and redo, and a status bar with nodes, selection, problems and zoom",
	"Themes: View > Theme switches between BranchWriter, Classic and High contrast; duplicate one into a file and change it, or drop a theme file on the window",
	"Edit > Preferences (Ctrl+,): theme, canvas, Tidy and keyboard settings in one place",
	"Change any shortcut in Preferences > Keyboard; the Controls list follows your keys",
	"Search for an action (Shift+:): type part of its name and press Enter",
	"Interface size in Preferences > Appearance, for large or sharp screens",
	"Click the problem count in the status bar for the Problems window, the zoom for 100%",
	"Menus stay open while you tick options, like the Windows menu",
	"Help > Controls opens as a pop-up with clearer categories; Windows > Controls stays a window you can dock",
]
var about_dialog: AcceptDialog   # Help > About
var about_text: RichTextLabel    # its text (rich text, so the repo link can be clicked)
var controls_panel: PanelContainer  # Windows > Controls: a window you can dock or move
var controls_dialog: AcceptDialog   # Help > Controls: the same list as a pop-up you close
var _key_texts: Array = []  # [WeakRef to a Label, its text with {action} places]: refresh_controls()


## Help > Controls: a two-column table (what you want to do | how).
const CONTROLS := [
	["Canvas", ""],
	["Canvas menu", "Right-click empty canvas"],
	["Pan", "Middle-mouse drag"],
	["Zoom", "Scroll; Ctrl+middle-mouse drag for a fast zoom; {view.zoom_in} / {view.zoom_out}, {view.zoom_reset} to reset"],
	["Focus", "{view.focus}: zoom to the selected nodes (or the whole chart)"],
	["New node at the mouse", "{node.add}"],
	["New connected node", "Drag a wire onto empty canvas"],
	["Tidy layout", "{view.tidy} or View > Tidy layout"],
	["Tidy style", "View > Tidy style: compact, or spacious and easier to read; and whether Tidy also tidies inside each group"],
	["Selecting", ""],
	["Select", "Click a node; Ctrl+click to add"],
	["Box select", "Left-drag on empty canvas"],
	["Select all", "{edit.select_all}"],
	["Nodes", ""],
	["Node menu (type, duplicate, copy, cut, delete)", "Right-click a node (not inside a text box)"],
	["Copy / cut / paste", "{edit.copy} / {edit.cut} / {edit.paste}"],
	["Duplicate", "{edit.duplicate}"],
	["Delete selected", "{edit.delete}"],
	["Delete one node", "Ctrl+right-click it"],
	["Make a node bigger", "Drag its bottom-right corner (the text boxes grow with it)"],
	["Wires", ""],
	["Connect", "Drag from an output dot to an input dot"],
	["Disconnect", "Drag a wire off its input dot"],
	["Delete a wire", "Ctrl+right-click it, or right-click it for its menu (go to either end, delete)"],
	["See a node's wires", "Select the node: its wires light up"],
	["Follow a long wire", "Hover it to light it up; click it to jump to its other end (from the selected node to the other one)"],
	["Groups", ""],
	["Group the selected nodes", "{node.group} (Node menu, or right-click a node)"],
	["Add to / take out of a group", "Drag a node onto a group's box / drag it away from the group"],
	["Take selected nodes out", "{node.ungroup}"],
	["Lock / unlock (Tidy leaves them alone)", "{node.lock} on the selected nodes or group box (Node menu, right-click a node or a box)"],
	["Select a group", "Click an empty spot inside its box"],
	["Fold / open a group", "Click its title bar (dragging the bar moves the box), or right-click the box"],
	["Make a group's box bigger", "Drag its left, right or bottom edge (or a corner)"],
	["Rename, colour, ungroup", "Right-click the group's box"],
	["Tidy inside one group", "Select its box (click an empty spot inside it), then {view.tidy}"],
	["Find", ""],
	["Find a node", "{edit.find}: by id, speaker, text or option. Enter = next, Shift+Enter = previous, Esc closes"],
	["Find and replace", "{edit.replace}: Replace = the shown node, All = every found node (ids stay as they are)"],
	["Problems and variables", ""],
	["List the problems", "Windows > Problems; click one (or use the arrow keys) to jump to its node"],
	["Problems on the nodes", "View > Show problems on nodes; hover a node's orange mark for the list"],
	["Variables", "Windows > Variables: click a use to jump to it; Rename... changes it everywhere"],
	["Check and play a dialogue", "Tools > Check and play a dialogue (needs Python 3)"],
	["Windows", ""],
	["Windows", "Windows menu: Variables, Problems, Groups, Controls"],
	["Groups list", "Windows > Groups: click a group to go to it; double-click to fold or open it"],
	["Dock or move a window", "Drag its title bar against a side to put it in a sidebar, or away to float; or its Dock menu"],
	["Resize a window", "Drag its edges; a docked one's edge all the way makes it full height"],
	["Files and undo", ""],
	["New / Open", "{file.new} / {file.open}"],
	["Save / Save as", "{file.save} / {file.save_as}"],
	["Export", "File > Export: Clean CSV, Clean JSON (for the game) or Full JSON (everything)"],
	["Import a JSON", "File > Import JSON; it asks where to save it as a CSV"],
	["Undo / redo", "{edit.undo} / {edit.redo} or the arrows in the top bar (in a text box: that text only)"],
	["Quit", "{file.quit}, then {file.quit} again (or Quit) to confirm; with unsaved changes it asks to save"],
	["Settings", ""],
	["Preferences", "{edit.preferences} or Edit > Preferences: theme, canvas, Tidy and keys"],
	["Change a shortcut", "Edit > Preferences > Keyboard; this list follows your keys"],
]


func build_about_dialog() -> void:
	about_dialog = AcceptDialog.new()
	about_dialog.title = "About BranchWriter"
	ed.temporary_window(about_dialog)
	about_text = RichTextLabel.new()
	about_text.bbcode_enabled = true
	about_text.fit_content = true
	about_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about_text.custom_minimum_size = Vector2(560, 0)
	about_text.meta_clicked.connect(func(meta): OS.shell_open(str(meta)))  # the [url] links
	about_text.meta_hover_started.connect(func(_m): about_text.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND)
	about_text.meta_hover_ended.connect(func(_m): about_text.mouse_default_cursor_shape = Control.CURSOR_ARROW)
	about_dialog.add_child(about_text)
	add_child(about_dialog)


## Help > About: version, what's new, the licence and which node_types.json is used.
func show_about() -> void:
	var lines := PackedStringArray([
		"BranchWriter %s" % ProjectSettings.get_setting("application/config/version", ""),
		"A flowchart editor for branching dialogue, saved as CSV.",
		"",
		"New in this version:",
	])
	for item in WHATS_NEW:
		lines.append("  • " + item)
	lines.append_array(PackedStringArray([
		"",
		"Free to use under the MIT License.",
		"Code, releases and the README: [url=%s]%s[/url]" % [REPO_URL, REPO_URL],
		"Made with Godot %s." % Engine.get_version_info()["string"],
		"",
		"Node types from: %s" % ed.schema_path.replace("[", "[lb]"),
	]))
	about_text.text = "\n".join(lines)
	about_dialog.reset_size()  # fit the new text
	about_dialog.popup_centered()


## The Controls window: every mouse action and shortcut. A window like Variables and
## Problems, so it can stay open in a sidebar while you work (panels.gd).
func build_controls_panel(canvas: Control) -> void:
	controls_panel = PanelContainer.new()
	ed.solid_panel(controls_panel)
	controls_panel.visible = false
	var box := VBoxContainer.new()
	controls_panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := Label.new()
	title.text = "Controls"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): ed.panels.set_open("controls", false))
	head.add_child(close)
	var scroll := _controls_list()
	scroll.custom_minimum_size = Vector2(0, 40)
	box.add_child(scroll)
	canvas.add_child(controls_panel)
	ed.panels.add_panel("controls", controls_panel, head, {"mode": "dock", "side": "right", "slot": "bottom"})


## Help > Controls: the same list in a plain pop-up (it doesn't dock or move like a window).
func build_controls_dialog() -> void:
	controls_dialog = AcceptDialog.new()
	controls_dialog.title = "Controls"
	ed.temporary_window(controls_dialog)
	var scroll := _controls_list()
	scroll.custom_minimum_size = Vector2(640, 480)
	controls_dialog.add_child(scroll)
	add_child(controls_dialog)


func show_controls_dialog() -> void:
	controls_dialog.popup_centered()


## The list of controls (a two-column table that scrolls), for the window and the pop-up.
func _controls_list() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# One row per control, every other row a bit lighter so it's clear which keys go with which line
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0)
	scroll.add_child(rows)
	var stripe := 0
	var first := true
	for row in CONTROLS:
		var header: bool = row[1] == ""
		var panel := PanelContainer.new()
		if header:
			# a category: bold, larger, the full width, a line under it and room above it
			panel.add_theme_stylebox_override("panel", BWTheme.box("list.heading_first" if first else "list.heading"))
			var title := Label.new()
			title.text = row[0]
			title.theme_type_variation = "BWHelpHeading"
			panel.add_child(title)
			rows.add_child(panel)
			stripe = 0  # each category starts with a light row
			first = false
			continue
		var striped := stripe % 2 == 0
		var style := BWTheme.tracked_box("colour.list.stripe") if striped else StyleBoxFlat.new()
		style.content_margin_left = 8
		style.content_margin_right = 8
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		if not striped:
			style.bg_color = Color(0, 0, 0, 0)
		stripe += 1
		panel.add_theme_stylebox_override("panel", style)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		panel.add_child(line)
		var what := Label.new()
		var how := Label.new()
		what.text = row[0]
		how.text = keys_in(row[1])
		if "{" in row[1]:
			_key_texts.append([weakref(how), row[1]])
		# the same proportions on every row, so the two columns line up
		for label in [what, how]:
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		what.size_flags_stretch_ratio = 2.0
		how.size_flags_stretch_ratio = 3.0
		what.theme_type_variation = "BWHelpText"
		line.add_child(what)
		line.add_child(how)
		rows.add_child(panel)
	return scroll


## A row's text with each {action} replaced by its keys now ("Ctrl+Z", "Space or N").
func keys_in(text: String) -> String:
	var out := text
	for id in ed.shortcuts.ids():
		var place := "{%s}" % id
		if place in out:
			var keys: Array = ed.shortcuts.keys(id).map(func(k): return BWShortcuts.pretty(k))
			out = out.replace(place, " or ".join(PackedStringArray(keys)) if not keys.is_empty() else "(no key)")
	return out


## A shortcut changed (Preferences > Keyboard): both Controls lists show the new keys.
func refresh_controls() -> void:
	var alive: Array = []
	for entry in _key_texts:
		var label = entry[0].get_ref()
		if label != null:
			label.text = keys_in(entry[1])
			alive.append(entry)
	_key_texts = alive


## Help > Open README: the README next to the .exe in your default app, or the GitHub page.
func open_readme() -> void:
	var path := ed.app_dir().path_join("README.md")
	if FileAccess.file_exists(path):
		OS.shell_open(path)
	else:
		OS.shell_open(README_URL)
	Log.d("help", "Opening README: %s" % (path if FileAccess.file_exists(path) else README_URL))


# ============================================================================
# Tools: check and play a dialogue with the Python checker
# ============================================================================

const CHECKER_SCRIPT := "tools/dialogue_demo.py"  # next to the .exe (or in the project folder)


## Tools > Check and play a dialogue: save first if needed (the checker reads the file), then pick a CSV.
func start_checker() -> void:
	# deferred: after "Save" in the unsaved question, a Save-as dialog may only just be closing
	ed.files.confirm_unsaved(func(): ed.files.show_file_dialog.call_deferred("check"))


## Run tools/dialogue_demo.py on a CSV in its own console window.
## Done with a small .bat file, so the window stays open, finds Python as "py" or
## "python", and explains what to do if Python isn't installed.
func run_checker(csv_path: String) -> void:
	var script_path := ed.app_dir().path_join(CHECKER_SCRIPT)
	if not FileAccess.file_exists(script_path):
		ed.set_status("Can't find %s next to BranchWriter" % CHECKER_SCRIPT)
		Log.warn("checker", "Missing %s" % script_path)
		return
	if OS.get_name() != "Windows":
		ed.set_status("Run it in a terminal: python3 \"%s\" \"%s\"" % [script_path, csv_path])
		return
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	var bat := OS.get_user_data_dir().path_join("run_checker.bat")
	var f := FileAccess.open(bat, FileAccess.WRITE)
	if f == null:
		ed.set_status("Could not start the checker (%s)" % error_string(FileAccess.get_open_error()))
		return
	var lines := [
		"@echo off",
		"chcp 65001 >nul",
		"title BranchWriter - check and play %s" % csv_path.get_file(),
		"set \"SCRIPT=%s\"" % script_path.replace("/", "\\"),
		"set \"CSV=%s\"" % csv_path.replace("/", "\\"),
		"where py >nul 2>nul || goto try_python",
		"py \"%SCRIPT%\" \"%CSV%\"",
		"goto done",
		":try_python",
		"where python >nul 2>nul || goto no_python",
		"python \"%SCRIPT%\" \"%CSV%\"",
		"goto done",
		":no_python",
		"echo Python 3 was not found. Install it from https://www.python.org/downloads/",
		"echo (tick \"Add python.exe to PATH\"), then try again.",
		":done",
		"echo.",
		"pause",
	]
	f.store_string("\r\n".join(PackedStringArray(lines)) + "\r\n")
	f.close()
	var err := OS.shell_open(bat)
	if err != OK:
		ed.set_status("Could not start the checker (%s)" % error_string(err))
		return
	ed.set_status("Checking %s in a new window" % csv_path.get_file())
	Log.d("checker", "Started %s on %s" % [script_path, csv_path])


# ============================================================================
# Problems list: the Python checker's problems, click one to jump to its node
# ============================================================================

var problems_panel: PanelContainer
var problems_title: Label
var problems_list: ItemList


func build_problems_panel(canvas: Control) -> void:
	problems_panel = PanelContainer.new()
	ed.solid_panel(problems_panel)
	problems_panel.visible = false
	var box := VBoxContainer.new()
	problems_panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	problems_title = Label.new()
	problems_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	problems_title.clip_text = true  # a narrow sidebar cuts the title short instead of getting wider
	problems_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(problems_title)
	var again := Button.new()
	again.text = "Check again"
	again.tooltip_text = "Check the dialogue again (the list also updates by itself while you work)"
	again.focus_mode = Control.FOCUS_NONE
	again.pressed.connect(start_problems)
	head.add_child(again)
	var close := Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): ed.panels.set_open("problems", false))
	head.add_child(close)
	problems_list = ItemList.new()
	problems_list.custom_minimum_size = Vector2(0, 40)
	problems_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	problems_list.item_selected.connect(_on_problem_selected)
	box.add_child(problems_list)
	canvas.add_child(problems_panel)
	ed.panels.add_panel("problems", problems_panel, head, {"mode": "dock", "side": "right", "slot": "top"}, show_problems)


## Windows > Problems: every problem in the chart, checked in the editor (checks.gd),
## so it works without saving and without Python. The list updates while you work.
func start_problems() -> void:
	ed.panels.set_open("problems", true)  # (fills the list)
	if problems_list.item_count > 0 and not problems_list.is_item_disabled(0):
		problems_list.grab_focus()  # the arrow keys walk through the list
	ed.set_status("%d problem(s) found" % _problem_count)


var _problem_count := 0

## `found`: the problems if they were just worked out (else they're worked out here).
var _shown_problems := 0  # what the list shows (a hash); it's only made again when that changes


func show_problems(found = null) -> void:
	var problems: Array = found if found != null else ed.checks.problems()
	_problem_count = problems.size()
	var parts := [ed.current_file]
	for p in problems:
		parts.append([p["node"].get_instance_id() if p["node"] != null else 0, p["id"], p["message"]])
	var shown := hash(parts)
	if shown == _shown_problems and problems_list.item_count > 0:
		return
	_shown_problems = shown
	problems_list.clear()
	for p in problems:
		var text := "%s: %s" % [p["id"], p["message"]] if p["id"] != "" else str(p["message"])
		var i := problems_list.add_item(text)
		problems_list.set_item_metadata(i, p["node"])
		problems_list.set_item_tooltip(i, text)
		if i % 2 == 0:  # every other line a bit lighter, like the Controls list
			problems_list.set_item_custom_bg_color(i, BWTheme.colour("colour.list.stripe"))
	var file_name := ed.current_file.get_file() if ed.current_file != "" else "this dialogue"
	problems_title.text = "Problems in %s: %d" % [file_name, _problem_count]
	if _problem_count == 0:
		problems_list.add_item("No problems found")
		problems_list.set_item_disabled(0, true)


func _on_problem_selected(index: int) -> void:
	var node = problems_list.get_item_metadata(index)
	if node != null and is_instance_valid(node):
		ed.wire_follow.jump_to_node(node, true)
	else:
		ed.set_status("That node isn't there any more")


# ============================================================================
# Welcome on the first launch
# ============================================================================

const EXAMPLE_FILE := "examples/showcase.csv"
var welcome_dialog: ConfirmationDialog


const WELCOME_TEXT := """[b]BranchWriter[/b] turns a branching conversation into a flowchart and saves it as one CSV file.

[b]Nodes[/b]  Each box is one line of dialogue. Fill in the speaker and the text. Press [b]Space[/b] or [b]N[/b] for a new node.

[b]Wires[/b]  Drag from a node's exit dot (right) to another node's entry dot (left) to say what comes next. Drop a wire on empty canvas to make a new node that's already connected.

[b]Choices[/b]  Click [b]+ Add option[/b] to give the player choices, one exit each. Put a condition in the [i]if...[/i] box, like [code]gold >= 5[/code], to only show that option when it's true.

[b]Node types[/b]  Right-click a node to make it a Start, Line, Choice or End node. Ids that start with [code]start_[/code] or [code]end_[/code] do this by themselves.

[b]Handy keys[/b]  Ctrl+T tidies the layout, Ctrl+Z undoes, Ctrl+S saves. [b]Help > Controls[/b] lists every shortcut.

[b]Testing[/b]  [b]Tools > Check and play a dialogue[/b] finds mistakes and lets you play the dialogue through (needs Python 3).

Open the example to see all of this in one dialogue?"""


## On the very first launch: show the welcome. Afterwards only via Help > Welcome.
## At start: the first time, or every time when Preferences > General says so.
func show_welcome_once() -> void:
	if ed.get_setting("welcome_shown", false) and not ed.get_setting("welcome_on_start", false):
		return
	ed.set_setting("welcome_shown", true)
	Log.d("start", "First launch: showing the welcome")
	show_welcome()


func show_welcome() -> void:
	if welcome_dialog == null:
		welcome_dialog = ConfirmationDialog.new()
		welcome_dialog.title = "Welcome to BranchWriter"
		welcome_dialog.ok_button_text = "Open the example"
		welcome_dialog.cancel_button_text = "Start blank"
		ed.dialog_window(welcome_dialog)  # (a choice: closing it with the x means Start blank)
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.text = WELCOME_TEXT
		text.fit_content = true
		text.custom_minimum_size = Vector2(560, 0)
		welcome_dialog.add_child(text)
		welcome_dialog.confirmed.connect(_open_example)
		welcome_dialog.canceled.connect(ed.files.on_new)  # also when the window is closed with X
		add_child(welcome_dialog)
	welcome_dialog.popup_centered()


func _open_example() -> void:
	var path := ed.app_dir().path_join(EXAMPLE_FILE)
	if FileAccess.file_exists(path):
		ed.files.load_from(path)
	else:
		ed.files.on_new()
		ed.set_status("Can't find %s next to BranchWriter" % EXAMPLE_FILE)
