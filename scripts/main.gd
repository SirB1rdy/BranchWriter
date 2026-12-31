extends Control
class_name BWEditor
## The editor window: the top bar (menus, undo/redo), the flowchart canvas and the status bar. Everything is built in
## code. This file holds the core, top to bottom: start-up, the window, the menus, keys and
## mouse, the canvas, nodes and wires, undo and copy/paste. Each bigger feature has its
## own file, a "part" of the editor that reaches back here through its `ed` variable:
##   groups.gd       grouping     boxes around nodes (Ctrl+G), folding, resizing
##   lock.gd         locks        locked nodes stay put (Ctrl+L)
##   tidy.gd         tidying      Tidy (Ctrl+T), using auto_layout.gd
##   wire_follow.gd  wire_follow  lit-up wires, clicking a wire, F to focus, Find and replace
##   files.gd        files        new, open, save, Export clean, JSON, unsaved changes
##   help_tools.gd   help_tools   Help, Preview dialogue, the Problems window, the welcome
##   checks.gd       checks       problems and variables, checked in the editor; problem marks
##   variables.gd    variables    the Variables panel
##   panels.gd       panels       the windows (Variables, Problems...): docking, moving, resizing
##   windows.gd      windows      the Windows menu, and the Groups window
##   lod.gd          lod          level of detail: full nodes near the view, light ones further away
##   preferences.gd  preferences  Edit > Preferences (Ctrl+,): the settings, over the whole window
##   shortcuts.gd    shortcuts    every keyboard shortcut in one list (changeable in Preferences)
##   command_search.gd command_search  Shift+: search for an action and run it
## The canvas itself is wire_graph.gd, and each node is a dialogue_node.gd.

const Schema = preload("res://scripts/schema.gd")
const DialogueNode = preload("res://scripts/dialogue_node.gd")
const ValueLists = preload("res://scripts/value_lists.gd")
const Minimap = preload("res://scripts/minimap.gd")
const WireGraph = preload("res://scripts/wire_graph.gd")
const Log = preload("res://scripts/debug_log.gd")


# ============================================================================
# Start-up and shared state
# ============================================================================

var fields: Array = []           # field definitions from the schema
var node_color := ""
var color_rules: Array = []
var lists  # pick-lists for combo fields (e.g. speakers)
var node_types := {}  # from node_types.json: type name -> {color, hide}
var schema_path := ""  # which node_types.json is used (shown in Help > About)

var graph: WireGraph  # the canvas: a GraphEdit (see wire_graph.gd)
var minimap: Control
var status: Label
var current_file := ""
var next_id := 1                # for default ids: n1, n2, ...
var _next_internal := 1          # for internal Godot node names: _g1, _g2, ...

# The parts of the editor (see the top of this file).
var grouping: BWGroups
var locks: BWLock
var tidying: BWTidy
var wire_follow: BWWireFollow
var files: BWFiles
var help_tools: BWHelpTools
var checks: BWChecks
var variables: BWVariables
var panels: BWPanels
var windows: BWWindows
var lod: BWLod
var preferences: BWPreferences
var shortcuts: BWShortcuts
var command_search: BWCommandSearch


func _ready() -> void:
	Log.d("start", "Editor starting (Godot %s)" % Engine.get_version_info()["string"])
	var schema := Schema.load_schema()
	fields = schema["fields"]
	node_color = schema["node_color"]
	color_rules = schema["color_rules"]
	node_types = schema["node_types"]
	schema_path = schema["path"]
	lists = ValueLists.new(fields)
	grouping = _add_part(BWGroups.new())
	locks = _add_part(BWLock.new())
	tidying = _add_part(BWTidy.new())
	wire_follow = _add_part(BWWireFollow.new())
	files = _add_part(BWFiles.new())
	help_tools = _add_part(BWHelpTools.new())
	checks = _add_part(BWChecks.new())
	variables = _add_part(BWVariables.new())
	panels = _add_part(BWPanels.new())
	windows = _add_part(BWWindows.new())
	lod = _add_part(BWLod.new())
	preferences = _add_part(BWPreferences.new())
	shortcuts = _add_part(BWShortcuts.new())
	shortcuts.setup()  # (before the menus: they show its keys)
	command_search = _add_part(BWCommandSearch.new())
	BWTheme.folder = app_dir().path_join("themes").path_join("user")  # your own theme files (theme.gd)
	BWTheme.scan()
	_use_theme(get_setting("theme", BWTheme.DEFAULT_THEME))
	# Preferences > Appearance > Interface size (in steps of 25%: sizes between look blurry)
	get_window().content_scale_factor = clampf(snappedf(float(get_setting("ui_scale", 1.0)), 0.25), 0.25, 3.0)
	_build_ui()
	graph.show_grid = get_setting("show_grid", graph.show_grid)  # (remembered: View menu, Preferences)
	graph.snapping_enabled = get_setting("snap_to_grid", graph.snapping_enabled)
	minimap.visible = get_setting("show_minimap", minimap.visible)
	get_window().files_dropped.connect(_on_files_dropped)  # a theme's .json dropped on the window
	_grid_minor_base = graph.get_theme_color("grid_minor")
	get_tree().set_auto_accept_quit(false)  # ask about unsaved changes before closing
	_set_window_icon()
	# Resizable window: the layout fills it (no scaling, just more or less canvas).
	get_window().min_size = Vector2i(900, 500)
	reset_history()
	set_status("Ready. Right-click the canvas for the menu.")
	# Show which schema file is used, so an old copy (e.g. next to the .exe) is easy to spot.
	Log.d("start", "Schema: %s" % schema_path)
	Log.d("start", "Fields: %s" % ", ".join(PackedStringArray(Schema.field_names(fields))))
	Log.d("start", "Colour rules: %d" % color_rules.size())
	Log.d("start", "Node types: %s" % ", ".join(PackedStringArray(node_types.keys())))
	help_tools.show_welcome_once.call_deferred()


## Our icon on the window (title bar, taskbar, Alt+Tab). An exported .exe has it already;
## run from the Godot editor, the window belongs to Godot's program, so it's set here too.
func _set_window_icon() -> void:
	if not OS.has_feature("editor"):
		return  # (an exported .exe has the icon built in)
	if OS.get_name() == "Windows" and FileAccess.file_exists("res://branding/icon.ico"):
		DisplayServer.set_native_icon(ProjectSettings.globalize_path("res://branding/icon.ico"))
		return
	var tex := load("res://branding/icon.svg") as Texture2D
	if tex != null:
		DisplayServer.set_icon(tex.get_image())


## Each part is an invisible Control under the editor, so it can add its own dialogs and
## menus and use the mouse position like the editor does.
func _add_part(part):  # (untyped, so each part can go into its own typed variable)
	part.ed = self
	part.name = part.get_script().resource_path.get_file().get_basename()
	part.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(part)
	return part


## Closing the window: ask first if there are unsaved changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		files.confirm_unsaved(func(): get_tree().quit())


## The folder BranchWriter runs from: next to the .exe, or the project folder in Godot.
func app_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://")
	return OS.get_executable_path().get_base_dir()


# ============================================================================
# Settings that are remembered between runs (user://settings.cfg)
# ============================================================================

const SETTINGS_PATH := "user://settings.cfg"


func get_setting(key: String, default_value: Variant) -> Variant:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # missing on the first launch; that's fine
	return cfg.get_value("app", key, default_value)


func set_setting(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("app", key, value)
	cfg.save(SETTINGS_PATH)


# ============================================================================
# The window: top bar, canvas, status bar and dialogs
# ============================================================================

var _root: VBoxContainer  # the bars and the canvas


## Whether the keyboard can go to anything in the bars and the canvas (not while Preferences covers them).
func set_window_focusable(on: bool) -> void:
	_root.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if on else Control.FOCUS_BEHAVIOR_DISABLED


func _build_ui() -> void:
	var root := VBoxContainer.new()
	_root = root
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)  # the bars touch the canvas; their borders divide them
	add_child(root)

	var bar_panel := PanelContainer.new()
	bar_panel.theme_type_variation = "BWTopBar"  # colour.bar.* (Classic: nothing behind the bar)
	root.add_child(bar_panel)
	var bar := HBoxContainer.new()
	bar_panel.add_child(bar)
	_build_menu_bar(bar)
	bar.add_child(VSeparator.new())
	# Only undo and redo are buttons; Add node, Save and Tidy are in the menus and on keys.
	undo_button = _add_icon_button(bar, ICON_UNDO, "Undo (Ctrl+Z)", undo)
	redo_button = _add_icon_button(bar, ICON_REDO, "Redo (Ctrl+Shift+Z)", redo_step)
	file_label = Label.new()  # the file's name on the right ("*" = unsaved changes); files.set_dirty()
	file_label.theme_type_variation = "BWBarText"
	file_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	file_label.clip_text = true
	file_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	file_label.custom_minimum_size = Vector2(80, 0)
	file_label.text = "Untitled"
	bar.add_child(file_label)

	graph = WireGraph.new()  # a GraphEdit that draws wires going back around the nodes
	graph.loops_over = get_setting("loops_over", true)
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.right_disconnects = true      # drag a wire off an input to remove it
	# Godot's built-in "Arrange nodes" button uses a different (vertical) layout and
	# isn't undoable, so hide it; View > Tidy layout and Ctrl+T use ours.
	graph.show_arrange_button = false
	# Godot's own zoom/grid/minimap toolbar on the canvas: those options are in the View menu now
	graph.show_menu = false
	graph.zoom_min = 0.1                # zoom out further than Godot's default (~0.23)
	graph.connection_request.connect(_on_connection_request)
	graph.disconnection_request.connect(_on_disconnection_request)
	graph.delete_nodes_request.connect(on_delete_nodes_request)
	graph.connection_to_empty.connect(_on_connection_to_empty)
	graph.connection_from_empty.connect(_on_connection_from_empty)
	graph.gui_input.connect(_on_graph_gui_input)
	graph.end_node_move.connect(grouping.on_end_node_move)   # dragging is an undo step (see groups.gd)
	# The canvas sits in a holder (`view`) so our own minimap and the Find bar can float over
	# its corners. The view itself sits in `canvas`, which also holds the panels: docked ones
	# in a sidebar left or right of the view (panels.gd makes the view narrower for them).
	var canvas := Control.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.clip_contents = true
	root.add_child(canvas)
	_build_status_bar(root)
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(view)
	graph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.add_child(graph)
	# Godot's minimap zooms along with the canvas; ours stays put and only the view box changes.
	graph.minimap_enabled = false
	minimap = Minimap.new(graph)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -16 - Minimap.WIDTH
	minimap.offset_top = -176
	minimap.offset_right = -16
	minimap.offset_bottom = -16
	view.add_child(minimap)
	wire_follow.build_find_bar(view)
	panels.setup(canvas, view)  # Variables and Problems can be moved, resized and docked (panels.gd)
	DialogueNode.measure_rows(graph, fields, lists, node_types)  # for light nodes (see dialogue_node.gd)
	help_tools.build_problems_panel(canvas)
	variables.build_panel(canvas)
	help_tools.build_controls_panel(canvas)
	windows.build_groups_panel(canvas)
	_hide_scrollbars()
	grouping.build_group_ui()
	wire_follow.setup_wire_highlight()
	wire_follow.build_wire_menu()

	menu = PopupMenu.new()
	# The keys on the right come from shortcuts.gd (they follow Preferences > Keyboard).
	shortcuts.add_menu_item(menu, "Add node here", MenuItem.ADD_NODE, "node.add")
	shortcuts.add_menu_item(menu, "Paste here", MenuItem.PASTE, "edit.paste")
	menu.add_separator()
	shortcuts.add_menu_item(menu, "Tidy layout", MenuItem.AUTO_LAYOUT, "view.tidy")
	shortcuts.add_menu_item(menu, "Select all", MenuItem.SELECT_ALL, "edit.select_all")
	shortcuts.add_menu_item(menu, "Delete selected", MenuItem.DELETE_SELECTED, "edit.delete")
	menu.id_pressed.connect(_on_menu_item)
	add_child(menu)

	node_menu = PopupMenu.new()
	node_menu.hide_on_checkable_item_selection = false  # pick a type and see it, like the Windows menu
	node_menu.id_pressed.connect(_on_node_menu_item)
	add_child(node_menu)

	edit_timer = Timer.new()
	edit_timer.one_shot = true
	edit_timer.wait_time = TYPING_PAUSE
	edit_timer.timeout.connect(commit)
	add_child(edit_timer)

	files.file_dialog = FileDialog.new()
	files.file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	files.file_dialog.filters = PackedStringArray(["*.csv ; CSV files"])
	files.file_dialog.use_native_dialog = true
	files.file_dialog.current_dir = ValueLists.default_saves_dir()  # your saves (not in git)
	files.file_dialog.file_selected.connect(files.on_file_selected)
	files.file_dialog.canceled.connect(func(): files.after_save = Callable())
	add_child(files.file_dialog)

	files.unsaved_dialog = ConfirmationDialog.new()
	files.unsaved_dialog.title = "Unsaved changes"
	files.unsaved_dialog.ok_button_text = "Save"
	files.unsaved_dialog.cancel_button_text = "Cancel"
	files.unsaved_dialog.add_button("Don't save", true, "discard")
	files.unsaved_dialog.confirmed.connect(files.on_unsaved_save)
	files.unsaved_dialog.custom_action.connect(files.on_unsaved_custom_action)
	dialog_window(files.unsaved_dialog)
	add_child(files.unsaved_dialog)


# Two kinds of windows, so each kind works the same everywhere:
#   temporary window: shows something (About, Search for an action). Closes with the
#     title bar's x, Esc or a click outside it, and has no Close button.
#   dialog: asks something (unsaved changes, quit, a group's name, renaming a variable, the
#     welcome's choice). Stays open until you answer; a click outside does nothing.
# (The windows that dock in a sidebar, like Windows > Controls, are panels: panels.gd.)

func temporary_window(w: AcceptDialog) -> void:
	w.exclusive = false
	w.popup_window = true      # a click outside closes it
	w.get_ok_button().hide()   # (the x, Esc or a click outside close it)


func dialog_window(w: AcceptDialog) -> void:
	w.popup_window = false
	w.exclusive = true         # the rest of the window waits for the answer


## A solid background for the panels that float over the canvas (Find, Problems,
## Variables), so the nodes behind them don't show through their text.
## (One style shared by all of them, from the theme: colour.panel.*, size.*.panel.)
func solid_panel(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel", BWTheme.box("panel"))


## The top bar's icons, drawn white; the theme tints them (icon_*_color of BWBarButton).
const ICON_UNDO := '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M5.5 4 L2.5 7 L5.5 10 M2.5 7 H10 A3.5 3.5 0 0 1 10 14 H7"/></svg>'
const ICON_REDO := '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M10.5 4 L13.5 7 L10.5 10 M13.5 7 H6 A3.5 3.5 0 0 0 6 14 H9"/></svg>'


## A square icon button for the top bar (its name is in the tooltip).
func _add_icon_button(bar: Control, svg: String, tooltip: String, callback: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "BWBarButton"
	b.icon = DPITexture.create_from_string(svg)  # (stays sharp and the same size at every interface size)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(28, 28)
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE  # so Space doesn't "click" the last used button
	b.pressed.connect(callback)
	bar.add_child(b)
	return b


# ============================================================================
# The status bar: messages on the left, what's in the chart on the right
# ============================================================================

var file_label: Label     # top bar, right: the file's name
var status_counts: HBoxContainer  # status bar, right: nodes, selected, problems, zoom
var _count_nodes: Label
var _count_selected: Label
var _count_problems: Button        # click: the Problems window
var _count_zoom: Button            # click: back to 100%
var _counts_queued := false


func _build_status_bar(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "BWStatusBar"  # colour.bar.*
	root.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	panel.add_child(row)
	status = Label.new()
	status.theme_type_variation = "BWStatusText"
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Long messages get "..." instead of making the window wider.
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.custom_minimum_size = Vector2(80, 0)
	row.add_child(status)
	status_counts = HBoxContainer.new()
	status_counts.add_theme_constant_override("separation", 20)
	row.add_child(status_counts)
	_count_nodes = _status_label()
	_count_selected = _status_label()
	_count_problems = _status_link("Open the Problems window", func():
		if not panels.is_open("problems"):
			help_tools.start_problems())
	_count_zoom = _status_link("Back to 100%", func(): zoom_by(0.0))
	# Only when something changes (never every frame): selecting, and see queue_counts().
	graph.node_selected.connect(func(_n: Node): queue_counts())
	graph.node_deselected.connect(func(_n: Node): queue_counts())


func _status_label() -> Label:
	var l := Label.new()
	l.theme_type_variation = "BWStatusMuted"
	status_counts.add_child(l)
	return l


## Words in the status bar you can click (BWStatusLink: text only, brighter on hover).
func _status_link(tip: String, on_click: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "BWStatusLink"
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(on_click)
	status_counts.add_child(b)
	return b


## The counts in the status bar are worked out again once, at the end of this frame
## (selecting 500 nodes at once asks 500 times, but counts once).
func queue_counts() -> void:
	if _counts_queued:
		return
	_counts_queued = true
	_update_counts.call_deferred()


func _update_counts() -> void:
	_counts_queued = false
	var nodes := dialogue_nodes()
	var selected := nodes.filter(func(n): return n.selected).size()
	_count_nodes.text = "1 node" if nodes.size() == 1 else "%d nodes" % nodes.size()
	_count_selected.text = "%d selected" % selected
	_count_selected.visible = selected > 0
	var p := checks.problem_count
	_count_problems.text = "1 problem" if p == 1 else "%d problems" % p
	_count_problems.visible = p >= 0
	_count_zoom.text = "Zoom %d%%" % roundi(graph.zoom * 100.0)


## The canvas only scrolls by panning; hide both of its scrollbars.
## (They're internal children of GraphEdit, so they're made invisible rather than removed.)
func _hide_scrollbars(parent: Node = null) -> void:
	if parent == null:
		parent = graph
	for child in parent.get_children(true):  # true: include Godot's internal children
		if child is ScrollBar:  # both HScrollBar and VScrollBar
			child.self_modulate = Color.TRANSPARENT
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
			Log.d("start", "%s hidden" % child.get_class())
		else:
			_hide_scrollbars(child)


func set_status(text: String) -> void:
	status.text = text
	preferences.show_message(text)


# ============================================================================
# Menu bar (File, Edit, View, Node, Tools, Help)
# The menus only show the shortcuts; the keys themselves are handled under "Keyboard shortcuts".
# ============================================================================

# Item ids of the menu bar menus
enum FileItem { NEW, OPEN, SAVE, SAVE_AS, EXPORT_CLEAN, QUIT, EXPORT_JSON, IMPORT_JSON, EXPORT_JSON_FULL }
enum EditItem { UNDO, REDO, CUT, COPY, PASTE, DUPLICATE, SELECT_ALL, DELETE, FIND, REPLACE, PREFERENCES, COMMANDS }
enum ViewItem { TIDY, ZOOM_IN, ZOOM_OUT, ZOOM_RESET, GRID, SNAP, MINIMAP, LOOPS, LOCK_DRAG, VARIABLES, PROBLEM_MARKS }
enum NodeItem { ADD, DELETE, GROUP, UNGROUP, LOCK }
enum ToolsItem { CHECKER, TIDY_CHECK, GROUP_CHECK, FEATURE_CHECK, FEATURE_CHECK_QUICK }
# Developer tool, not part of the repo: only offered when this file exists locally.
const TIDY_CHECK_SCRIPT := "res://scripts/tidy_check.gd"
const GROUP_CHECK_SCRIPT := "res://scripts/group_check.gd"
const FEATURE_CHECK_SCRIPT := "res://scripts/feature_check.gd"
enum HelpItem { CONTROLS, README, WELCOME, ABOUT }

var edit_menu: PopupMenu
var tidy_style_menu: PopupMenu   # View > Tidy style
const TIDY_STYLES := ["compact", "spacious"]  # item order in that menu
const TIDY_INSIDE_GROUPS := 10                 # the check item below them
var _tidy_check  # Tools > Tidy check (local developer tool), kept until it is done
var view_menu: PopupMenu
var help_menu: PopupMenu
var theme_menu: PopupMenu  # View > Theme: one radio item per theme (BWTheme.names())
var type_menu: PopupMenu  # Node > Set type of selected


func _build_menu_bar(bar: Control) -> void:
	var menubar := MenuBar.new()
	menubar.flat = true
	bar.add_child(menubar)
	# The menus only *show* the shortcuts (from shortcuts.gd, which you can change in Preferences).
	# The keys themselves are handled in _input() / _unhandled_key_input() through shortcuts.gd,
	# which skips text boxes (so e.g. Ctrl+D while typing doesn't duplicate nodes).
	menubar.set_process_shortcut_input.call_deferred(false)
	# Each PopupMenu child becomes a menu; its name is the title.

	var file_menu := _add_menu(menubar, "File")
	shortcuts.add_menu_item(file_menu, "New", FileItem.NEW, "file.new")
	shortcuts.add_menu_item(file_menu, "Open...", FileItem.OPEN, "file.open")
	file_menu.add_separator()
	shortcuts.add_menu_item(file_menu, "Save", FileItem.SAVE, "file.save")
	shortcuts.add_menu_item(file_menu, "Save as...", FileItem.SAVE_AS, "file.save_as")
	# File > Export: copies of the dialogue; the open file stays as it is.
	var export_menu := PopupMenu.new()
	export_menu.add_item("Clean CSV (for the game)...", FileItem.EXPORT_CLEAN)
	export_menu.set_item_tooltip(0, "The dialogue only: without the layout, groups and locks.")
	export_menu.add_item("Clean JSON (for the game)...", FileItem.EXPORT_JSON)
	export_menu.set_item_tooltip(1, "The dialogue as JSON, for engines other than Godot.")
	export_menu.add_item("Full JSON (with layout, groups and locks)...", FileItem.EXPORT_JSON_FULL)
	export_menu.set_item_tooltip(2, "Everything the CSV holds, as JSON. Import JSON opens it exactly as it was.")
	export_menu.id_pressed.connect(_on_file_menu)
	file_menu.add_submenu_node_item("Export", export_menu, 100)  # its own id, not one of FileItem
	file_menu.add_item("Import JSON...", FileItem.IMPORT_JSON)
	file_menu.set_item_tooltip(file_menu.get_item_index(FileItem.IMPORT_JSON),
		"Open a dialogue JSON (from File > Export, clean or full); it asks where to save it as a CSV.")
	file_menu.add_separator()
	shortcuts.add_menu_item(file_menu, "Quit", FileItem.QUIT, "file.quit")
	file_menu.id_pressed.connect(_on_file_menu)

	edit_menu = _add_menu(menubar, "Edit")
	shortcuts.add_menu_item(edit_menu, "Undo", EditItem.UNDO, "edit.undo")
	shortcuts.add_menu_item(edit_menu, "Redo", EditItem.REDO, "edit.redo")
	edit_menu.add_separator()
	shortcuts.add_menu_item(edit_menu, "Cut", EditItem.CUT, "edit.cut")
	shortcuts.add_menu_item(edit_menu, "Copy", EditItem.COPY, "edit.copy")
	shortcuts.add_menu_item(edit_menu, "Paste", EditItem.PASTE, "edit.paste")
	shortcuts.add_menu_item(edit_menu, "Duplicate", EditItem.DUPLICATE, "edit.duplicate")
	edit_menu.add_separator()
	shortcuts.add_menu_item(edit_menu, "Find...", EditItem.FIND, "edit.find")
	shortcuts.add_menu_item(edit_menu, "Find and replace...", EditItem.REPLACE, "edit.replace")
	edit_menu.add_separator()
	shortcuts.add_menu_item(edit_menu, "Select all", EditItem.SELECT_ALL, "edit.select_all")
	shortcuts.add_menu_item(edit_menu, "Delete selected", EditItem.DELETE, "edit.delete")
	edit_menu.add_separator()
	shortcuts.add_menu_item(edit_menu, "Search for an action...", EditItem.COMMANDS, "edit.commands")
	shortcuts.add_menu_item(edit_menu, "Preferences...", EditItem.PREFERENCES, "edit.preferences")
	edit_menu.id_pressed.connect(_on_edit_menu)

	view_menu = _add_menu(menubar, "View")
	shortcuts.add_menu_item(view_menu, "Tidy layout", ViewItem.TIDY, "view.tidy")
	view_menu.add_separator()
	shortcuts.add_menu_item(view_menu, "Zoom in", ViewItem.ZOOM_IN, "view.zoom_in")
	shortcuts.add_menu_item(view_menu, "Zoom out", ViewItem.ZOOM_OUT, "view.zoom_out")
	shortcuts.add_menu_item(view_menu, "Reset zoom", ViewItem.ZOOM_RESET, "view.zoom_reset")
	view_menu.add_separator()
	view_menu.add_check_item("Show grid", ViewItem.GRID)
	view_menu.add_check_item("Snap to grid", ViewItem.SNAP)
	view_menu.add_check_item("Show minimap", ViewItem.MINIMAP)
	view_menu.add_check_item("Loop wires around nodes", ViewItem.LOOPS)
	view_menu.set_item_tooltip(view_menu.get_item_index(ViewItem.LOOPS),
		"Draw wires that go back (e.g. to a hub) around the nodes in between, instead of straight through them.")
	view_menu.add_check_item("Locked nodes can't be dragged", ViewItem.LOCK_DRAG)
	view_menu.set_item_tooltip(view_menu.get_item_index(ViewItem.LOCK_DRAG),
		"On: a locked node (and a group box with a locked node) stays put when you drag. Off: you can still drag them; Tidy leaves them alone either way.")
	view_menu.add_separator()
	view_menu.add_check_item("Show problems on nodes", ViewItem.PROBLEM_MARKS)
	view_menu.set_item_tooltip(view_menu.get_item_index(ViewItem.PROBLEM_MARKS),
		"Mark nodes that have a problem (dead end, can't be reached, bad condition...) while you work. Hover the mark for the list.")
	view_menu.add_separator()
	tidy_style_menu = PopupMenu.new()
	tidy_style_menu.add_radio_check_item("Compact: close together", 0)
	tidy_style_menu.add_radio_check_item("Spacious: more room, easier to read", 1)
	tidy_style_menu.add_separator()
	tidy_style_menu.add_check_item("Also tidy inside each group", TIDY_INSIDE_GROUPS)
	tidy_style_menu.set_item_tooltip(tidy_style_menu.get_item_index(TIDY_INSIDE_GROUPS),
		"Off: Tidy moves each group as a whole and keeps how you arranged its inside. On: it tidies the inside of every open group first.")
	tidy_style_menu.id_pressed.connect(_on_tidy_style_menu)
	view_menu.add_submenu_node_item("Tidy style", tidy_style_menu, 101)
	theme_menu = PopupMenu.new()
	_fill_theme_menu()
	theme_menu.about_to_popup.connect(func():  # (theme files may have been added to the folder)
		BWTheme.scan()
		_fill_theme_menu())
	theme_menu.id_pressed.connect(func(id: int):
		if id == THEME_MENU_FOLDER:
			open_themes_folder()
		elif id == THEME_MENU_DUPLICATE:
			duplicate_theme()
		elif id == THEME_MENU_RELOAD:
			reload_theme()
		else:
			apply_theme(theme_menu.get_item_text(theme_menu.get_item_index(id))))
	view_menu.add_submenu_node_item("Theme", theme_menu, 102)
	view_menu.id_pressed.connect(_on_view_menu)
	view_menu.about_to_popup.connect(_sync_view_checks)

	var node_bar_menu := _add_menu(menubar, "Node")
	shortcuts.add_menu_item(node_bar_menu, "Add node", NodeItem.ADD, "node.add")
	type_menu = PopupMenu.new()
	type_menu.add_item("Auto (colour by id / options)", 0)
	var i := 1
	for t in node_types:
		type_menu.add_item(t, i)
		i += 1
	type_menu.id_pressed.connect(_on_type_menu)
	node_bar_menu.add_submenu_node_item("Set type of selected", type_menu, 102)
	node_bar_menu.add_separator()
	shortcuts.add_menu_item(node_bar_menu, "Group selected...", NodeItem.GROUP, "node.group")
	shortcuts.add_menu_item(node_bar_menu, "Remove selected from their group", NodeItem.UNGROUP, "node.ungroup")
	shortcuts.add_menu_item(node_bar_menu, "Lock / unlock selected", NodeItem.LOCK, "node.lock")
	node_bar_menu.add_separator()
	shortcuts.add_menu_item(node_bar_menu, "Delete selected", NodeItem.DELETE, "edit.delete")
	node_bar_menu.id_pressed.connect(_on_node_bar_menu)

	var tools_menu := _add_menu(menubar, "Tools")
	tools_menu.add_item("Preview dialogue...", ToolsItem.CHECKER)
	if OS.is_debug_build() and FileAccess.file_exists(TIDY_CHECK_SCRIPT):  # local developer tool only
		tools_menu.add_separator()
		tools_menu.add_item("Tidy check: old vs new (debug)", ToolsItem.TIDY_CHECK)
	if OS.is_debug_build() and FileAccess.file_exists(GROUP_CHECK_SCRIPT):
		tools_menu.add_item("Group check (debug)", ToolsItem.GROUP_CHECK)
	if OS.is_debug_build() and FileAccess.file_exists(FEATURE_CHECK_SCRIPT):
		tools_menu.add_item("Feature check: quick (debug)", ToolsItem.FEATURE_CHECK_QUICK)
		tools_menu.add_item("Feature check: full, before a release (debug)", ToolsItem.FEATURE_CHECK)
	tools_menu.id_pressed.connect(_on_tools_menu)

	windows.build_menu(menubar)  # Windows: Variables, Problems, Groups, Controls (windows.gd)

	help_menu = _add_menu(menubar, "Help")
	help_menu.add_item("Controls...", HelpItem.CONTROLS)  # a page in Preferences; Windows > Controls is the dockable window
	help_menu.set_item_tooltip(help_menu.get_item_index(HelpItem.CONTROLS), "Every mouse action and shortcut")
	help_menu.add_item("Open README", HelpItem.README)
	help_menu.add_item("Welcome...", HelpItem.WELCOME)
	help_menu.add_item("About", HelpItem.ABOUT)
	help_menu.id_pressed.connect(_on_help_menu)

	help_tools.build_about_dialog()
	preferences.build()
	command_search.build()
	_keep_open_on_ticks(menubar)


## Like the Windows menu: clicking a tick box or radio item keeps the menu open, so you can
## change several (click outside or press Esc to close). Plain actions still close it.
## Goes through the submenus too (Tidy style, Theme, Export...).
func _keep_open_on_ticks(parent: Node) -> void:
	for child in parent.get_children():
		if child is PopupMenu:
			child.hide_on_checkable_item_selection = false
		_keep_open_on_ticks(child)


func _add_menu(menubar: MenuBar, title: String) -> PopupMenu:
	var m := PopupMenu.new()
	m.name = title
	menubar.add_child(m)
	return m


func _on_file_menu(id: int) -> void:
	Log.d("menu", "File > %s" % FileItem.keys()[id])
	match id:
		FileItem.NEW: files.confirm_unsaved(files.on_new)
		FileItem.OPEN: files.confirm_unsaved(func(): files.show_file_dialog("open"))
		FileItem.SAVE: files.on_save()
		FileItem.SAVE_AS: files.show_file_dialog("save")
		FileItem.EXPORT_CLEAN: files.show_file_dialog("export")
		FileItem.EXPORT_JSON: files.show_file_dialog("json_export")
		FileItem.EXPORT_JSON_FULL: files.show_file_dialog("json_export_full")
		FileItem.IMPORT_JSON: files.confirm_unsaved(func(): files.show_file_dialog("json_import"))
		FileItem.QUIT: files.ask_quit()


func _on_edit_menu(id: int) -> void:
	Log.d("menu", "Edit > %s" % EditItem.keys()[id])
	match id:
		EditItem.UNDO: undo()
		EditItem.REDO: redo_step()
		EditItem.CUT: _copy_nodes(selected_nodes(), true)
		EditItem.COPY: _copy_nodes(selected_nodes())
		EditItem.PASTE: _paste()
		EditItem.DUPLICATE: _duplicate(selected_nodes())
		EditItem.FIND: wire_follow.open_find()
		EditItem.REPLACE: wire_follow.open_find(true)
		EditItem.SELECT_ALL: select_all_nodes(true)
		EditItem.DELETE: _delete_selected()
		EditItem.PREFERENCES: preferences.open()
		EditItem.COMMANDS: command_search.open()


func _on_view_menu(id: int) -> void:
	Log.d("menu", "View > %s" % ViewItem.keys()[id])
	match id:
		ViewItem.TIDY: tidying.auto_layout()
		ViewItem.ZOOM_IN: _zoom(graph.zoom_step)
		ViewItem.ZOOM_OUT: _zoom(1.0 / graph.zoom_step)
		ViewItem.ZOOM_RESET: _zoom(0.0)
		ViewItem.GRID:
			graph.show_grid = not graph.show_grid
			set_setting("show_grid", graph.show_grid)
		ViewItem.SNAP:
			graph.snapping_enabled = not graph.snapping_enabled
			set_setting("snap_to_grid", graph.snapping_enabled)
		ViewItem.MINIMAP:
			minimap.visible = not minimap.visible
			set_setting("show_minimap", minimap.visible)
		ViewItem.LOOPS:
			graph.loops_over = not graph.loops_over
			set_setting("loops_over", graph.loops_over)
			graph.refresh_wires()
		ViewItem.LOCK_DRAG:
			set_setting("lock_stops_drag", not get_setting("lock_stops_drag", true))
			for n in dialogue_nodes():
				locks.set_locked(n, locks.is_locked(n))  # applies the setting to every node and box
		ViewItem.PROBLEM_MARKS:
			set_setting("problem_marks", not checks.marks_on())
			checks.refresh_marks()
	_sync_view_checks()


func _on_tidy_style_menu(id: int) -> void:
	if id == TIDY_INSIDE_GROUPS:
		var on: bool = not get_setting("tidy_inside_groups", false)
		set_setting("tidy_inside_groups", on)
		_sync_view_checks()
		set_status("Tidy %s the inside of each group (press Ctrl+T to tidy)" % ("also tidies" if on else "keeps"))
		return
	var style: String = TIDY_STYLES[id]
	set_setting("tidy_style", style)
	_sync_view_checks()
	set_status("Tidy style: %s (press Ctrl+T to tidy)" % style)


## The View menu's toggles, for Preferences > Canvas and Tidy (the same settings).
func toggle_view(id: int) -> void:
	_on_view_menu(id)


func view_on(id: int) -> bool:
	match id:
		ViewItem.GRID: return graph.show_grid
		ViewItem.SNAP: return graph.snapping_enabled
		ViewItem.MINIMAP: return minimap.visible
		ViewItem.LOOPS: return graph.loops_over
		ViewItem.LOCK_DRAG: return get_setting("lock_stops_drag", true)
		ViewItem.PROBLEM_MARKS: return checks.marks_on()
	return false


func tidy_choice(id: int) -> void:
	_on_tidy_style_menu(id)


## Tick the View menu's check items to match the canvas.
func _sync_view_checks() -> void:
	for i in TIDY_STYLES.size():
		tidy_style_menu.set_item_checked(i, TIDY_STYLES[i] == get_setting("tidy_style", "spacious"))
	tidy_style_menu.set_item_checked(tidy_style_menu.get_item_index(TIDY_INSIDE_GROUPS), get_setting("tidy_inside_groups", false))
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.GRID), graph.show_grid)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.SNAP), graph.snapping_enabled)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.MINIMAP), minimap.visible)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.LOOPS), graph.loops_over)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.LOCK_DRAG), get_setting("lock_stops_drag", true))
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.PROBLEM_MARKS), checks.marks_on())
	for i in theme_menu.item_count:
		theme_menu.set_item_checked(i, theme_menu.get_item_text(i) == BWTheme.theme_name)


func _on_node_bar_menu(id: int) -> void:
	Log.d("menu", "Node > %s" % NodeItem.keys()[id])
	match id:
		NodeItem.ADD: _user_add_node(mouse_canvas_pos() if mouse_over_graph() else _canvas_centre())
		NodeItem.DELETE: _delete_selected()
		NodeItem.GROUP: grouping.group_selected()
		NodeItem.UNGROUP: grouping.ungroup_selected()
		NodeItem.LOCK: locks.toggle_lock_selected()


func _on_type_menu(id: int) -> void:
	var nodes := selected_nodes()
	if nodes.is_empty():
		set_status("Select nodes first")
		return
	var type_name: String = "" if id == 0 else node_types.keys()[id - 1]
	for node in nodes:
		_apply_type(node, type_name)
	commit()
	set_status("%d node(s) are now %s" % [nodes.size(), type_name if type_name != "" else "Auto"])


func _on_tools_menu(id: int) -> void:
	match id:
		ToolsItem.CHECKER: help_tools.start_checker()
		ToolsItem.TIDY_CHECK:
			_tidy_check = load(TIDY_CHECK_SCRIPT).new()  # kept so it lives until done
			_tidy_check.run(self)
		ToolsItem.FEATURE_CHECK, ToolsItem.FEATURE_CHECK_QUICK:
			var full_round := id == ToolsItem.FEATURE_CHECK
			files.confirm_unsaved(func():
				_tidy_check = load(FEATURE_CHECK_SCRIPT).new()  # kept so it lives until done
				_tidy_check.run(self, full_round))
		ToolsItem.GROUP_CHECK:
			files.confirm_unsaved(func():
				_tidy_check = load(GROUP_CHECK_SCRIPT).new()  # kept so it lives until done
				_tidy_check.run(self))


func _on_help_menu(id: int) -> void:
	if id == HelpItem.CONTROLS:
		preferences.open("Controls")
	elif id == HelpItem.README:
		help_tools.open_readme()
	elif id == HelpItem.WELCOME:
		files.confirm_unsaved(help_tools.show_welcome)  # "Open the example" replaces what's open
	else:
		help_tools.show_about()


# ============================================================================
# Keyboard shortcuts
# ============================================================================

## Shortcuts are handled here, before any button or text box can take the key.
func _input(event: InputEvent) -> void:
	if preferences.is_open():  # (it covers the canvas: no shortcuts or canvas clicks)
		if event is InputEventKey:
			preferences.handle_key(event)
		return
	if event is InputEventKey:
		_handle_shortcut(event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_handle_right_click(event)
	elif event is InputEventMouseButton and event.ctrl_pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mouse_over_graph():
		get_viewport().set_input_as_handled()  # Godot would scroll the canvas up/down; only plain scroll (zoom) is used
	elif event is InputEventMouse:
		wire_follow.catch_wire_click(event)  # see wire_follow.gd
		if not get_viewport().is_input_handled():
			grouping.catch_box_click(event)  # see groups.gd


func _handle_shortcut(k: InputEventKey) -> void:
	if shortcuts.handle(k, _is_typing()):  # keys with Ctrl or Alt (shortcuts.gd)
		get_viewport().set_input_as_handled()


## Keys without Ctrl (Space, N, F, Delete...) run only if no text box used the key, so you
## can still type spaces and n's.
func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and not preferences.is_open() and shortcuts.handle_plain(k):
		get_viewport().set_input_as_handled()


# What the shortcuts do (shortcuts.gd), the same as their menu items.
func copy_selection(cut: bool) -> void:
	_copy_nodes(selected_nodes(), cut)


func paste_here() -> void:
	if mouse_over_graph():
		_paste(mouse_canvas_pos())  # at the mouse
	else:
		_paste()                     # next to where they were copied from


func duplicate_selection() -> void:
	_duplicate(selected_nodes())


func delete_selection() -> void:
	_delete_selected()


func zoom_by(factor: float) -> void:
	_zoom(factor)


func add_node_here() -> void:
	Log.d("keys", "new node (mouse over canvas: %s)" % mouse_over_graph())
	_user_add_node(mouse_canvas_pos() if mouse_over_graph() else _canvas_centre())


func _is_typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit


# ============================================================================
# Mouse and right-click menus
# ============================================================================

enum MenuItem { ADD_NODE, AUTO_LAYOUT, SELECT_ALL, DELETE_SELECTED, PASTE }

# Right-click menu on a node: 0 = Auto, 1..n = the node types, then these
const NODE_MENU_AUTO := 0
const NODE_MENU_DELETE := 1000
const NODE_MENU_DUPLICATE := 1001
const NODE_MENU_COPY := 1002
const NODE_MENU_CUT := 1003
const NODE_MENU_GROUP := 1004
const NODE_MENU_UNGROUP := 1005
const NODE_MENU_LOCK := 1006

var menu: PopupMenu
var node_menu: PopupMenu  # right-click on a node
var _menu_node = null     # the node node_menu was opened for
var _menu_canvas_pos := Vector2.ZERO
var _swallow_right_release := false  # the release after a Ctrl+right-click delete


## Right-click on empty canvas opens the canvas menu, on a node the node menu
## (except inside a text box, which has its own copy/paste menu).
## Ctrl+right-click on a node deletes it.
func _handle_right_click(mb: InputEventMouseButton) -> void:
	if not mb.pressed and _swallow_right_release:
		# the node under the mouse was just deleted; don't open the menu on release
		_swallow_right_release = false
		get_viewport().set_input_as_handled()
		return
	if not mouse_over_graph():
		return
	var node = node_under_mouse()
	# The click itself doesn't always carry Ctrl (e.g. when the game runs embedded in the
	# Godot editor), so also ask the keyboard directly.
	var ctrl := mb.ctrl_pressed or Input.is_key_pressed(KEY_CTRL)
	Log.d("mouse", "Right %s (ctrl: %s) over %s" % ["press" if mb.pressed else "release", ctrl, node.name if node else "empty canvas"])
	if ctrl and node != null:
		get_viewport().set_input_as_handled()
		if mb.pressed:
			_swallow_right_release = true
			_remove_node(node)
			commit()
			set_status("Deleted %s" % node.get_id())
		return
	if node != null:
		if _mouse_over_text_box(node):
			return  # let the text box show its own copy/paste menu
		get_viewport().set_input_as_handled()
		if not mb.pressed:
			_open_node_menu(node)
		return
	var wire := wire_follow.wire_under_mouse()
	if not wire.is_empty():  # a wire: its menu, or Ctrl+right-click deletes it
		get_viewport().set_input_as_handled()
		if ctrl:
			if mb.pressed:
				_swallow_right_release = true
				wire_follow.delete_wire(wire)
		elif not mb.pressed:
			wire_follow.open_wire_menu(wire)
		return
	get_viewport().set_input_as_handled()
	var frame := grouping.frame_under_mouse()
	if not mb.pressed:  # open on release, so the same click can't pick a menu item
		if frame:
			grouping.open_group_menu(frame)
		else:
			_open_menu()


## Clicking empty canvas takes the keyboard focus away from text fields,
## so Space/N make a node again instead of typing.
## Clicking empty canvas takes the keyboard focus away from text fields; hovering
## and clicking wires is handled under "Following wires".
func _on_graph_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		# nodes are drawn over the wires, so a wire behind a node can't be hovered
		wire_follow.hover_wire_at(event.position if node_under_mouse() == null else Vector2(-INF, -INF))
	elif event is InputEventMouseButton and event.pressed:
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		wire_follow.pinned_wire = {}  # any click ends the highlight of a followed wire
		# (a click on a wire is followed in wire_follow.catch_wire_click; a press that gets
		# here on a wire is a drag that was handed back to Godot, so it picks the wire up)
		wire_follow.refresh_lit_wires.call_deferred()


func mouse_over_graph() -> bool:
	return graph.get_global_rect().has_point(get_global_mouse_position())


func node_under_mouse(mouse := Vector2.INF):
	if mouse == Vector2.INF:
		mouse = get_global_mouse_position()
	var nodes := dialogue_nodes()
	nodes.reverse()  # the last child is drawn on top
	for node in nodes:
		if not grouping.is_folded(node) and node.get_global_rect().has_point(mouse):
			return node
	return null


func _mouse_over_text_box(root: Node) -> bool:
	var mouse := get_global_mouse_position()
	for child in root.get_children():
		if child is Control and child.is_visible_in_tree():
			if (child is LineEdit or child is TextEdit) and child.get_global_rect().has_point(mouse):
				return true
			if _mouse_over_text_box(child):
				return true
	return false


func _open_menu() -> void:
	Log.d("menu", "Opening right-click menu at canvas %s" % mouse_canvas_pos())
	_menu_canvas_pos = mouse_canvas_pos()
	menu.set_item_disabled(menu.get_item_index(MenuItem.DELETE_SELECTED), selected_nodes().is_empty())
	popup_at_mouse(menu)


func _on_menu_item(id: int) -> void:
	Log.d("menu", "Menu item picked: %s" % MenuItem.keys()[id])
	match id:
		MenuItem.ADD_NODE:
			_user_add_node(_menu_canvas_pos)
		MenuItem.AUTO_LAYOUT:
			tidying.auto_layout()
		MenuItem.SELECT_ALL:
			select_all_nodes(true)
		MenuItem.DELETE_SELECTED:
			_delete_selected()
		MenuItem.PASTE:
			_paste(_menu_canvas_pos)


## Right-click menu for one node: pick its type, duplicate/copy/cut, or delete it.
func _open_node_menu(node) -> void:
	_menu_node = node
	node_menu.clear()
	node_menu.add_separator("Type of %s" % node.get_id())
	node_menu.add_radio_check_item("Auto (colour by id / options)", NODE_MENU_AUTO)
	var i := 1
	for t in node_types:
		node_menu.add_radio_check_item(t, i)
		i += 1
	# tick the current type
	var current: String = node.get_type()
	var current_id := NODE_MENU_AUTO if current == "" else node_types.keys().find(current) + 1
	node_menu.set_item_checked(node_menu.get_item_index(current_id), true)
	node_menu.add_separator()
	node_menu.add_item("Duplicate", NODE_MENU_DUPLICATE)
	shortcuts.show_key(node_menu, NODE_MENU_DUPLICATE, "edit.duplicate")
	node_menu.add_item("Copy", NODE_MENU_COPY)
	shortcuts.show_key(node_menu, NODE_MENU_COPY, "edit.copy")
	node_menu.add_item("Cut", NODE_MENU_CUT)
	shortcuts.show_key(node_menu, NODE_MENU_CUT, "edit.cut")
	node_menu.add_separator()
	node_menu.add_item("Group selected...", NODE_MENU_GROUP)
	shortcuts.show_key(node_menu, NODE_MENU_GROUP, "node.group")
	if grouping.group_of(node) != "":
		node_menu.add_item("Remove from group '%s'" % grouping.group_of(node), NODE_MENU_UNGROUP)
	node_menu.add_item("Unlock" if locks.is_locked(node) else "Lock (Tidy leaves it alone)", NODE_MENU_LOCK)
	shortcuts.show_key(node_menu, NODE_MENU_LOCK, "node.lock")
	node_menu.add_separator()
	node_menu.add_item("Delete node", NODE_MENU_DELETE)
	Log.d("menu", "Opening node menu for %s (type '%s')" % [node.get_id(), current])
	popup_at_mouse(node_menu)


func _on_node_menu_item(id: int) -> void:
	var node = _menu_node
	if node == null or not is_instance_valid(node):
		return
	if id == NODE_MENU_DELETE:
		_remove_node(node)
		commit()
		set_status("Deleted %s" % node.get_id())
		return
	if id == NODE_MENU_GROUP:
		if not node.selected:
			select_all_nodes(false)
			node.selected = true
		grouping.group_selected()
		return
	if id == NODE_MENU_UNGROUP:
		grouping.set_group(node, "")
		commit()
		return
	if id == NODE_MENU_LOCK:
		# the whole selection if this node is part of it, otherwise just this node
		var targets: Array = selected_nodes() if node.selected else [node]
		var lock := not locks.is_locked(node)
		for n in targets:
			locks.set_locked(n, lock)
		commit()
		set_status("%s %d node(s)" % ["Locked" if lock else "Unlocked", targets.size()])
		return
	if id in [NODE_MENU_DUPLICATE, NODE_MENU_COPY, NODE_MENU_CUT]:
		# act on the whole selection if this node is part of it, otherwise just this node
		var targets: Array = selected_nodes() if node.selected else [node]
		if id == NODE_MENU_DUPLICATE:
			_duplicate(targets)
		else:
			_copy_nodes(targets, id == NODE_MENU_CUT)
		return
	var type_name: String = "" if id == NODE_MENU_AUTO else node_types.keys()[id - 1]
	_apply_type(node, type_name)
	commit()
	set_status("%s is now %s" % [node.get_id(), type_name if type_name != "" else "Auto"])
	for i in node_types.size() + 1:  # the menu stays open: move the tick to the new type
		node_menu.set_item_checked(node_menu.get_item_index(i), i == id)


## Open a popup menu just below-right of the mouse. Popups are separate OS windows
## unless subwindows are embedded, so the position is in screen or window coordinates.
func popup_at_mouse(popup: PopupMenu) -> void:
	var pos: Vector2
	if get_viewport().gui_embed_subwindows:
		pos = get_viewport().get_mouse_position()
	else:
		pos = Vector2(DisplayServer.mouse_get_position())
	popup.popup(Rect2i(Vector2i(pos) + Vector2i(2, 2), Vector2i.ZERO))


# ============================================================================
# Themes: the colours, sizes and fonts of everything (theme.gd)
# ============================================================================

const THEME_MENU_FOLDER := 1000     # View > Theme > Open themes folder
const THEME_MENU_DUPLICATE := 1001  # View > Theme > Duplicate current theme
const THEME_MENU_RELOAD := 1002     # View > Theme > Reload theme


## View > Theme: the themes (built-in, then yours), then "Duplicate current theme" and
## "Open themes folder".
func _fill_theme_menu() -> void:
	theme_menu.clear()
	var names := BWTheme.names()
	for i in names.size():
		theme_menu.add_radio_check_item(names[i], i)
		theme_menu.set_item_checked(i, names[i] == BWTheme.theme_name)
	theme_menu.add_separator()
	theme_menu.add_item("Reload theme", THEME_MENU_RELOAD)
	theme_menu.set_item_tooltip(theme_menu.get_item_index(THEME_MENU_RELOAD),
		"Read the theme files again and apply the one in use: after you changed its file")
	theme_menu.add_item("Duplicate current theme", THEME_MENU_DUPLICATE)
	theme_menu.set_item_tooltip(theme_menu.get_item_index(THEME_MENU_DUPLICATE),
		"Save the whole theme in use as a new file in the themes folder, to change and pick")
	theme_menu.add_item("Open themes folder", THEME_MENU_FOLDER)
	theme_menu.set_item_tooltip(theme_menu.get_item_index(THEME_MENU_FOLDER),
		"Put theme .json files here (or drop one on the window) and pick it from this menu")


## The folder your theme files go in (made when it isn't there yet), in your file manager.
func open_themes_folder() -> void:
	DirAccess.make_dir_recursive_absolute(BWTheme.folder)
	OS.shell_open(BWTheme.folder)


## Preferences > Appearance > Interface size: everything bigger or smaller (1.0 = 100%).
## A new size is a try-out: it's only kept (saved) when you say so within KEEP_SECONDS,
## otherwise it goes back by itself, so a size too big to reach the slider can't trap you.
const KEEP_SECONDS := 10
var _scale_dialog: ConfirmationDialog
var _scale_timer: Timer
var _scale_before := 1.0
var _scale_left := 0


func try_ui_scale(factor: float) -> void:
	if _scale_dialog == null:
		_scale_dialog = ConfirmationDialog.new()
		_scale_dialog.title = "Interface size"
		_scale_dialog.ok_button_text = "Keep"
		_scale_dialog.cancel_button_text = "Go back"
		dialog_window(_scale_dialog)
		_scale_dialog.confirmed.connect(func():
			_scale_timer.stop()
			set_ui_scale(get_window().content_scale_factor))
		_scale_dialog.canceled.connect(_scale_go_back)  # (also the x and Esc)
		add_child(_scale_dialog)
		_scale_timer = Timer.new()
		_scale_timer.wait_time = 1.0
		_scale_timer.timeout.connect(_scale_tick)
		add_child(_scale_timer)
	if not _scale_timer.is_stopped():
		pass  # (another try while one is open: go back to the size from before the first)
	else:
		_scale_before = float(get_setting("ui_scale", 1.0))
	get_window().content_scale_factor = factor
	_scale_left = KEEP_SECONDS
	_scale_dialog.dialog_text = _scale_text()
	_scale_dialog.popup_centered()
	_scale_timer.start()


func _scale_text() -> String:
	return "Keep the interface at %d%%?\nGoing back to %d%% in %d s." % [
			roundi(get_window().content_scale_factor * 100.0), roundi(_scale_before * 100.0), _scale_left]


func _scale_tick() -> void:
	_scale_left -= 1
	if _scale_left <= 0:
		_scale_dialog.hide()
		_scale_go_back()
	else:
		_scale_dialog.dialog_text = _scale_text()


func _scale_go_back() -> void:
	_scale_timer.stop()
	get_window().content_scale_factor = _scale_before
	set_status("Interface size back to %d%%" % roundi(_scale_before * 100.0))
	preferences.show_scale()


## Keep a size (or Ctrl+Shift+0: back to 100%, from anywhere).
func set_ui_scale(factor: float) -> void:
	get_window().content_scale_factor = factor
	set_setting("ui_scale", factor)
	set_status("Interface size: %d%%" % roundi(factor * 100.0))
	preferences.show_scale()


## Read the theme files again and apply the one in use (you changed its file).
func reload_theme() -> void:
	BWTheme.reload()
	apply_theme(BWTheme.theme_name)
	if BWTheme.problems.is_empty():
		set_status("Theme reloaded: %s" % BWTheme.theme_name)


## A full copy of the theme in use, as a file in the themes folder (then the folder opens,
## so it can be changed straight away; pick it from View > Theme once it's saved).
func duplicate_theme() -> void:
	var path := BWTheme.save_copy()
	if path == "":
		set_status(BWTheme.problems[0] if not BWTheme.problems.is_empty() else "Couldn't save the copy")
		return
	set_status("Saved %s in the themes folder: change it, then pick it from View > Theme" % path.get_file())
	open_themes_folder()


## Files dropped on the window: a theme's .json is copied into the themes folder and applied.
func _on_files_dropped(paths: PackedStringArray) -> void:
	for path in paths:
		if path.get_extension().to_lower() != "json":
			continue
		var theme_name := BWTheme.add_file(path)
		if theme_name != "":
			apply_theme(theme_name)
			if preferences.is_open():
				preferences.show_page("Appearance")
		else:
			set_status("Not added: %s" % (BWTheme.problems[0] if not BWTheme.problems.is_empty() else path.get_file()))
		return


## Pick a theme and give the window its Godot theme (before or after the UI is built).
func _use_theme(theme_name: String) -> void:
	BWTheme.use(theme_name)
	get_window().theme = BWTheme.godot_theme  # the root window: menus, popups and dialogs get it too
	RenderingServer.set_default_clear_color(BWTheme.colour("colour.window.background"))


## View > Theme: switch to another theme while the editor runs, and remember it.
func apply_theme(theme_name: String) -> void:
	var t0 := Time.get_ticks_msec()
	_use_theme(theme_name)
	set_setting("theme", BWTheme.theme_name)
	# the canvas: lit wires, the grid (worked out again from the theme's own grid colour)
	graph.add_theme_color_override("activity", BWTheme.colour("colour.wire.lit"))
	graph.remove_theme_color_override("grid_minor")
	_grid_minor_base = graph.get_theme_color("grid_minor")
	_last_zoom = -1.0  # _process() sets the grid and the wire thickness again
	# nodes: shared styles made again, and the light nodes' row sizes measured again
	DialogueNode.clear_style_caches()
	DialogueNode.measure_rows(graph, fields, lists, node_types)
	for n in dialogue_nodes():
		n.restyle()
	for f in grouping.boxes.values():
		grouping.style_frame(f)
	minimap.call("restyle")  # (minimap is typed as a plain Control)
	# the lists that colour their own rows
	variables._shown = 0
	variables.refresh()
	help_tools._shown_problems = 0
	help_tools.show_problems()
	windows.refresh_groups()
	_sync_view_checks()
	if BWTheme.problems.is_empty():
		set_status("Theme: %s" % BWTheme.theme_name)
	else:  # values in a theme file that were left out (all of them are in the debug log)
		for p in BWTheme.problems:
			Log.d("theme", p)
		set_status("Theme: %s (%d value(s) left out: %s)" % [BWTheme.theme_name, BWTheme.problems.size(), BWTheme.problems[0]])
	Log.d("theme", "Switched to %s in %d ms" % [BWTheme.theme_name, Time.get_ticks_msec() - t0])


# ============================================================================
# Canvas view: positions, zoom and the fading grid
# ============================================================================

## The small grid fades out when its lines get closer together than this (in pixels).
const GRID_FADE_START := 6.0     # fully hidden below this spacing
const GRID_FADE_END := 14.0      # fully visible above this spacing
var _grid_minor_base := Color.WHITE
var _last_zoom := -1.0


func _canvas_centre() -> Vector2:
	return (graph.scroll_offset + graph.size / 2.0) / graph.zoom


func mouse_canvas_pos() -> Vector2:
	return (graph.scroll_offset + graph.get_local_mouse_position()) / graph.zoom


## factor > 0: multiply the zoom; 0: back to 100%.
func _zoom(factor: float) -> void:
	graph.zoom = 1.0 if factor == 0.0 else graph.zoom * factor


## Fade the small grid lines out when zoomed far out, so it doesn't look like noise.
func _process(_delta: float) -> void:
	if graph.is_layout_dirty():  # (only when something moved: the boxes follow their nodes)
		grouping.fit_frames()
	_sharpen()
	if is_equal_approx(graph.zoom, _last_zoom):
		return
	_last_zoom = graph.zoom
	queue_counts()  # (the zoom in the status bar)
	var spacing := graph.snapping_distance * graph.zoom
	var t := clampf((spacing - GRID_FADE_START) / (GRID_FADE_END - GRID_FADE_START), 0.0, 1.0)
	var c := _grid_minor_base
	c.a *= t
	graph.add_theme_color_override("grid_minor", c)
	# Wires are drawn equally thick at every zoom; make them thinner when zoomed out.
	var thickness := BWTheme.WIRE_THICKNESS
	graph.connection_lines_thickness = clampf(thickness * graph.zoom, 1.5, thickness)
	Log.d("grid", "Zoom %.2f -> small grid opacity %.0f%%" % [graph.zoom, t * 100])


## Above 100% zoom, Godot stretches text and icons made for 100%, which looks blurry. So the
## nodes and boxes you can see make theirs again at the size you see, whenever the zoom
## changed or they come into view. (Only those: doing it for a whole big chart is slow.)
const SHARP_MARGIN := 100.0  # screen pixels around the canvas that count as "in view"
var _sharp := {}             # node or box -> the zoom its text was made for


func _sharpen() -> void:
	var zoomed_in := graph.zoom > 1.001
	if not zoomed_in and _sharp.is_empty():
		return
	var sharp := {}
	if zoomed_in:
		var view := Rect2(graph.scroll_offset, graph.size).grow(SHARP_MARGIN)
		for node in graph.get_children():
			if node is GraphElement and node.visible and view.intersects(Rect2(node.position_offset * graph.zoom, node.size * graph.zoom)):
				sharp[node] = graph.zoom
				if _sharp.get(node, 0.0) != graph.zoom:
					# (off and on: Godot doesn't pass a new zoom on to what's inside a node)
					node.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_DISABLED
					node.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	for node in _sharp:
		if is_instance_valid(node) and not sharp.has(node):
			node.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_DISABLED
	_sharp = sharp

# ============================================================================
# Nodes: add, remove, select, types
# ============================================================================

## Adding a node yourself (button, Space, menu) is one undo step.
func _user_add_node(pos: Vector2) -> void:
	add_node_at(pos)
	commit()


func add_node_at(pos: Vector2):
	var node = _create_node("n%d" % next_id)
	next_id += 1
	node.position_offset = pos
	return node


## light: start as a light node (lod.gd makes it full when it's near the view).
func _create_node(id: String, internal_name: String = "", light := false):
	if internal_name == "":
		internal_name = "_g%d" % _next_internal
		_next_internal += 1
	var node := DialogueNode.new()
	node.setup(internal_name, id, fields, node_color, color_rules, lists, node_types, light)
	graph.add_child(node)
	Log.d("node", "Created node %s (id '%s')" % [internal_name, id])
	node.output_removed.connect(_on_output_removed.bind(node))
	node.id_finished.connect(_on_id_finished.bind(node))
	node.changed.connect(_on_node_edited)
	return node


func dialogue_nodes() -> Array:
	return graph.get_children().filter(func(c): return c is GraphNode)


func selected_nodes() -> Array:
	return dialogue_nodes().filter(func(n): return n.selected)


func select_all_nodes(value: bool) -> void:
	Log.d("select", "Select all = %s (%d nodes)" % [value, dialogue_nodes().size()])
	for node in dialogue_nodes():
		node.selected = value and not grouping.is_folded(node)


func _delete_selected() -> void:
	_delete_nodes(selected_nodes())


## Delete key while the canvas has focus (Godot sends the selected nodes' names).
func on_delete_nodes_request(names: Array) -> void:
	Log.d("node", "Delete request (Delete key) for %s" % [names])
	var nodes := []
	var ungrouped := false
	for n in names:
		var node := graph.get_node_or_null(NodePath(str(n)))
		if node is GraphFrame:  # a group's box: remove the group, keep its nodes
			grouping.set_collapsed(node, false)
			for m in grouping.group_nodes(str(node.get_meta("group"))):
				grouping.set_group(m, "")
			ungrouped = true
		elif node:
			nodes.append(node)
	_delete_nodes(nodes)
	if ungrouped and nodes.is_empty():
		commit()


## Remove nodes as one undo step. All Delete paths (key, menus) end up here.
func _delete_nodes(nodes: Array) -> void:
	for node in nodes:
		_remove_node(node)
	if not nodes.is_empty():
		commit()


func _remove_node(node: Node) -> void:
	Log.d("node", "Removing node %s (%s)" % [node.name, node.get_id() if node.has_method("get_id") else "?"])
	for c in graph.get_connection_list():
		if c["from_node"] == node.name or c["to_node"] == node.name:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	if grouping.group_of(node) != "":
		grouping.detach(node)
		node.set_meta("group", "")
	graph.remove_child(node)
	node.queue_free()
	grouping.remove_empty_groups()


func clear_graph() -> void:
	grouping.clear_groups()
	graph.clear_connections()  # once, instead of per node in _remove_node()
	for child in graph.get_children():
		if child is GraphNode:
			_remove_node(child)
	next_id = 1


## Set a node's type and remove wires it can no longer have.
func _apply_type(node, type_name: String) -> void:
	node.set_type(type_name)
	split_pointer(node)
	for c in graph.get_connection_list():
		# no exits (e.g. End): remove outgoing wires. No input (e.g. Start): remove incoming wires.
		if (node.outputs_hidden() and c["from_node"] == node.name) or (node.input_hidden() and c["to_node"] == node.name):
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])


const POINTER_GAP := 100.0  # between a text and the Start or End that was split off it


## Start and End only point to a branch (see is_pointer() in dialogue_node.gd). If this one has
## a text or options, those move to a node of their own with a new id: after a Start, before an
## End. The Start or End keeps its id, so a game that begins at start_elder still finds it.
## Used when opening a file and when a node gets such a type. True when it split the node.
func split_pointer(node) -> bool:
	if not node.is_pointer() or not node.has_content():
		return false
	var is_end: bool = node.outputs_hidden()
	var data := _node_data(node)
	data["type"] = "Choice" if node.has_choices() else "Line"
	if not node_types.has(data["type"]):
		data["type"] = ""
	while graph.get_children().any(func(n): return n is GraphNode and n.get_id() == "n%d" % next_id):
		next_id += 1
	var text_node = build_node(data, "n%d" % next_id, "", true)
	next_id += 1
	graph.move_child(text_node, node.get_index() + (0 if is_end else 1))
	for c in graph.get_connection_list():
		if c["from_node"] != node.name and c["to_node"] != node.name:
			continue
		graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
		if is_end and c["from_node"] == node.name:
			continue  # it ends here: every exit of the text leads to the End
		graph.connect_node(text_node.name if c["from_node"] == node.name else c["from_node"], c["from_port"],
				text_node.name if c["to_node"] == node.name else c["to_node"], c["to_port"])
	node.clear_content()
	node.set_type(node.get_type(), true)
	if is_end:
		for port in text_node.output_count():
			graph.connect_node(text_node.name, port, node.name, 0)
	else:
		graph.connect_node(node.name, 0, text_node.name, 0)
	# the text stays where it was; the Start or End goes beside it, lower if something is there
	var spot := Rect2(text_node.position_offset, node.size)
	spot.position.x += text_node.size.x + POINTER_GAP if is_end else -node.size.x - POINTER_GAP
	var others := dialogue_nodes().filter(func(n): return n != node)
	while others.any(func(n): return spot.grow(graph.snapping_distance).intersects(Rect2(n.position_offset, n.size))):
		spot.position.y += graph.snapping_distance
	node.position_offset = spot.position
	Log.d("type", "The text of %s moved to %s" % [node.get_id(), text_node.get_id()])
	return true


## When you finish typing an id: an Auto node whose id matches a colour rule with a "type"
## (e.g. id starts with "start_" or "end_") gets that type, so its fields and dots change too.
func _on_id_finished(node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.get_type() != "":
		return  # (also called when a node loses focus because it's being deleted)
	var t: String = node.type_from_rules()
	if t == "":
		return
	if not edit_timer.is_stopped():
		commit()  # store the id typing as its own undo step first
	_apply_type(node, t)
	commit()
	set_status("%s is now %s (its id matches a colour rule)" % [node.get_id(), t])


# ============================================================================
# Wires (each exit leads to one next node)
# ============================================================================

func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	Log.d("wire", "Connect request: %s:%d -> %s:%d" % [from_node, from_port, to_node, to_port])
	_connect_exit(from_node, from_port, to_node, to_port)
	commit()


func _connect_exit(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	# Each exit leads to exactly one next node, so replace any existing wire.
	for c in graph.get_connection_list():
		if c["from_node"] == from_node and c["from_port"] == from_port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	var err := graph.connect_node(from_node, from_port, to_node, to_port)
	if err != OK:
		Log.warn("wire", "connect_node failed (%s): %s:%d -> %s:%d" % [error_string(err), from_node, from_port, to_node, to_port])


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	Log.d("wire", "Disconnect request: %s:%d -> %s:%d" % [from_node, from_port, to_node, to_port])
	graph.disconnect_node(from_node, from_port, to_node, to_port)
	# (Godot itself doesn't send connection_to_empty after a wire is pulled off,
	# so dropping a pulled-off wire on empty canvas only disconnects.)
	commit()


## Wire dragged from an output and dropped on empty canvas: make a new node there and connect it.
func _on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire from %s:%d dropped on empty canvas at %s -> creating node" % [from_node, from_port, release_position])
	var pos := (graph.scroll_offset + release_position) / graph.zoom - Vector2(0, 40)
	var node = add_node_at(pos)
	_connect_exit(from_node, from_port, node.name, 0)
	commit()


## Wire dragged from an input and dropped on empty canvas: make a new node that leads into it.
func _on_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire into %s:%d dropped on empty canvas at %s -> creating node" % [to_node, to_port, release_position])
	var node = add_node_at(Vector2.ZERO)
	node.reset_size()
	var pos := (graph.scroll_offset + release_position) / graph.zoom
	node.position_offset = pos - Vector2(node.size.x, 40)  # place it left of the drop point
	_connect_exit(node.name, 0, to_node, to_port)
	commit()


## An option was removed: drop its wire and shift the wires below it up.
func _on_output_removed(port: int, node: GraphNode) -> void:
	Log.d("option", "Option %d removed from %s, shifting wires" % [port, node.name])
	var shifted := []
	for c in graph.get_connection_list():
		if c["from_node"] == node.name and c["from_port"] >= port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
			if c["from_port"] > port:
				shifted.append(c)
	for c in shifted:
		graph.connect_node(node.name, c["from_port"] - 1, c["to_node"], c["to_port"])
	commit()


# ============================================================================
# Node data: one node as plain data (used by undo, copy/paste and opening files)
# ============================================================================

## Everything about one node as plain data.
func _node_data(node) -> Dictionary:
	var v: Dictionary = node.values()
	var group := grouping.group_of(node)
	return {
		"name": str(node.name), "id": v["id"], "type": v["type"], "fields": v["fields"],
		"options": v["options"], "conditions": v["conditions"], "pos": grouping.node_pos(node), "group": group,
		"locked": locks.is_locked(node),
		"group_color": grouping.boxes[group].get_meta("color") if grouping.boxes.has(group) else "",
	}


## Make a node from _node_data() output.
func build_node(n: Dictionary, id: String, internal_name: String = "", light := false):
	var node = _create_node(id, internal_name, light)
	node.position_offset = n["pos"]
	for f in n["fields"]:
		node.set_field(f, str(n["fields"][f]))
	node.ensure_outputs(n["options"].size())
	for port in n["options"].size():
		node.set_output_label(port, str(n["options"][port]))
		node.set_output_condition(port, str(n["conditions"][port]))
	node.set_type(str(n.get("type", "")))
	if str(n.get("group", "")) != "":
		grouping.set_group(node, str(n["group"]), str(n.get("group_color", "")))
	if n.get("locked", false):
		locks.set_locked(node, true)
	return node


# ============================================================================
# Undo / redo
# After every change, a snapshot of the whole chart is stored. Undo goes back one
# snapshot and rebuilds the chart from it. Simple and reliable, and fast enough for
# dialogues with hundreds of nodes.
# ============================================================================

const MAX_UNDO_STEPS := 200
const TYPING_PAUSE := 0.6        # seconds of no typing before text edits become one undo step

# Undo/redo: a list of snapshots of the whole chart. The last one is what's on screen.
var history: Array = []
var redo: Array = []
var edit_timer: Timer
var undo_button: Button
var redo_button: Button


func snapshot() -> Dictionary:
	var nodes := []
	for node in dialogue_nodes():
		nodes.append(_node_data(node))
	var wires := []
	for c in graph.get_connection_list():
		wires.append([str(c["from_node"]), c["from_port"], str(c["to_node"]), c["to_port"]])
	return {"nodes": nodes, "wires": wires, "groups": grouping.groups_data(), "next_id": next_id, "next_internal": _next_internal}


## Undo and redo: make the chart match a snapshot. Only what differs is changed: nodes
## that only moved are moved, a changed node is made again on its own (in its place in the
## order, so a saved file keeps its order), and only the wires that differ are connected or
## disconnected. On a big chart that's instant instead of building every node again.
## When the groups differ, or a group is folded, the whole chart is built again (that keeps
## folding simple; it's what restoring always did).
func restore(snap: Dictionary) -> void:
	Log.d("undo", "Restoring snapshot: %d nodes, %d wires" % [snap["nodes"].size(), snap["wires"].size()])
	if not _restore_in_place(snap):
		Log.d("undo", "Groups changed or folded: building the whole chart again")
		_restore_all(snap)
	graph.content_version += 1
	next_id = snap["next_id"]
	_next_internal = snap["next_internal"]
	graph.wires_maybe_changed.call_deferred()  # (and what moved is followed by wire_graph.gd itself)


func _restore_all(snap: Dictionary) -> void:
	clear_graph()
	for n in snap["nodes"]:
		build_node(n, n["id"], n["name"], true)  # light: lod.gd makes the ones near the mouse full
	for w in snap["wires"]:
		graph.connect_node(w[0], w[1], w[2], w[3])
	grouping.apply_groups_data(snap.get("groups", {}))


func _restore_in_place(snap: Dictionary) -> bool:
	var groups: Dictionary = snap.get("groups", {})
	if groups != grouping.groups_data():
		return false
	for g in groups:
		if groups[g].get("collapsed", false):
			return false
	var now := {}
	for node in dialogue_nodes():
		now[str(node.name)] = node
	var wanted := {}
	for n in snap["nodes"]:
		wanted[n["name"]] = true
	var changed := 0
	for node_name in now:
		if not wanted.has(node_name):
			_remove_node(now[node_name])
			changed += 1
	var order := []
	for n in snap["nodes"]:
		var node = now.get(n["name"])
		if node == null:
			node = build_node(n, n["id"], n["name"], true)
			changed += 1
		else:
			var have := _node_data(node)
			if have != n:
				var moved_only := have.duplicate()
				moved_only["pos"] = n["pos"]
				if moved_only == n:
					node.position_offset = n["pos"]
				else:
					var at: int = node.get_index()
					_remove_node(node)
					node = build_node(n, n["id"], n["name"], true)
					graph.move_child(node, at)
				changed += 1
		order.append(node)
	if dialogue_nodes() != order:  # (after nodes came back: put them in the snapshot's order)
		for node in order:
			graph.move_child(node, graph.get_child_count() - 1)
	var have_wires := {}
	for c in graph.get_connection_list():
		have_wires["%s|%d|%s|%d" % [c["from_node"], c["from_port"], c["to_node"], c["to_port"]]] = c
	var want_wires := {}
	for w in snap["wires"]:
		want_wires["%s|%d|%s|%d" % w] = w
	for k in have_wires:
		if not want_wires.has(k):
			var c: Dictionary = have_wires[k]
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	for k in want_wires:
		if not have_wires.has(k):
			var w: Array = want_wires[k]
			graph.connect_node(w[0], w[1], w[2], w[3])
	grouping.apply_groups_data(groups)  # (a node made again may have taken a group's colour)
	Log.d("undo", "Restored in place: %d node(s) changed" % changed)
	return true


## Record the current state as an undo step (if anything changed).
func commit() -> void:
	edit_timer.stop()
	graph.wires_maybe_changed.call_deferred()  # (moving things is followed by wire_graph.gd itself)
	var snap := snapshot()
	if not history.is_empty() and snap == history[-1]:
		return
	history.append(snap)
	graph.content_version += 1
	if history.size() > 1:
		files.set_dirty(true)
	Log.d("undo", "Step stored (%d undo steps)" % (history.size() - 1))
	if history.size() > MAX_UNDO_STEPS:
		history.pop_front()
	redo.clear()
	_update_undo_buttons()
	checks.chart_changed()


func reset_history() -> void:
	graph.content_version += 1
	graph.refresh_wires.call_deferred()
	files.set_dirty(false)
	edit_timer.stop()
	history = [snapshot()]
	redo.clear()
	_update_undo_buttons()
	checks.chart_changed()


## Typing: wait for a short pause, then store it as one step (not one step per letter).
func _on_node_edited() -> void:
	edit_timer.start()


func undo() -> void:
	if not edit_timer.is_stopped():
		commit()  # store unfinished typing first, so undo removes exactly that
	if history.size() <= 1:
		set_status("Nothing to undo")
		return
	Log.d("undo", "Undo (%d steps left)" % (history.size() - 2))
	redo.append(history.pop_back())
	restore(history[-1])
	files.set_dirty(true)
	_update_undo_buttons()
	checks.chart_changed()
	set_status("Undo")


func redo_step() -> void:
	if redo.is_empty():
		set_status("Nothing to redo")
		return
	Log.d("undo", "Redo")
	var snap = redo.pop_back()
	history.append(snap)
	restore(snap)
	files.set_dirty(true)
	_update_undo_buttons()
	checks.chart_changed()
	set_status("Redo")


func _update_undo_buttons() -> void:
	undo_button.disabled = history.size() <= 1
	redo_button.disabled = redo.is_empty()
	if edit_menu:
		edit_menu.set_item_disabled(edit_menu.get_item_index(EditItem.UNDO), undo_button.disabled)
		edit_menu.set_item_disabled(edit_menu.get_item_index(EditItem.REDO), redo_button.disabled)


# ============================================================================
# Copy, cut, paste and duplicate (through the system clipboard)
# ============================================================================

const CLIPBOARD_TAG := "branchwriter-nodes"  # marks our nodes on the system clipboard


## The nodes plus the wires between them, as data that survives JSON.
func _nodes_payload(nodes: Array) -> Dictionary:
	var inside := {}
	for n in nodes:
		inside[str(n.name)] = true
	var items := []
	for n in nodes:
		var d := _node_data(n)
		d["pos"] = [d["pos"].x, d["pos"].y]  # JSON has no Vector2
		items.append(d)
	var wires := []
	for c in graph.get_connection_list():
		if inside.has(str(c["from_node"])) and inside.has(str(c["to_node"])):
			wires.append([str(c["from_node"]), c["from_port"], str(c["to_node"]), c["to_port"]])
	return {"tag": CLIPBOARD_TAG, "nodes": items, "wires": wires}


## Copy (or cut) nodes to the system clipboard, so they can be pasted here or in another editor.
func _copy_nodes(nodes: Array, cut: bool = false) -> void:
	if nodes.is_empty():
		set_status("Select nodes first")
		return
	DisplayServer.clipboard_set(JSON.stringify(_nodes_payload(nodes)))
	if cut:
		for n in nodes:
			_remove_node(n)
		commit()
	set_status("%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])
	Log.d("clipboard", "%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])


## Paste nodes from the clipboard. `at`: canvas position for the top-left node (null = next to the originals).
func _paste(at = null) -> void:
	var data = JSON.parse_string(DisplayServer.clipboard_get())
	if not (data is Dictionary and data.get("tag", "") == CLIPBOARD_TAG):
		set_status("The clipboard has no nodes to paste")
		return
	_add_payload(data, at)


## Duplicate nodes right next to themselves, without touching the clipboard.
func _duplicate(nodes: Array) -> void:
	if nodes.is_empty():
		set_status("Select nodes first")
		return
	_add_payload(_nodes_payload(nodes), null)  # freshly built, so it can be used as is


func _add_payload(data: Dictionary, at) -> void:
	var items: Array = data.get("nodes", [])
	if items.is_empty():
		return
	var top_left := Vector2(INF, INF)
	for d in items:
		top_left = Vector2(minf(top_left.x, float(d["pos"][0])), minf(top_left.y, float(d["pos"][1])))
	var offset: Vector2 = (at - top_left) if at != null else Vector2(40, 40)

	var taken := {}
	for n in dialogue_nodes():
		taken[n.get_id()] = true
	select_all_nodes(false)
	var new_names := {}
	for d in items:
		var id := _unique_id(str(d["id"]), taken)
		taken[id] = true
		d["pos"] = Vector2(float(d["pos"][0]), float(d["pos"][1])) + offset
		var node = build_node(d, id)
		node.selected = true
		new_names[str(d["name"])] = node.name
	for w in data.get("wires", []):
		if new_names.has(str(w[0])) and new_names.has(str(w[2])):
			graph.connect_node(new_names[str(w[0])], int(w[1]), new_names[str(w[2])], int(w[3]))
	commit()
	set_status("Pasted %d node(s)" % items.size())
	Log.d("clipboard", "Pasted %d node(s), %d wire(s)" % [items.size(), data.get("wires", []).size()])


## A free id for a pasted node: n12 -> the next free nN, anything else -> name_2, name_3, ...
func _unique_id(id: String, taken: Dictionary) -> String:
	if not taken.has(id):
		return id
	if id.begins_with("n") and id.substr(1).is_valid_int():
		while taken.has("n%d" % next_id):
			next_id += 1
		var fresh := "n%d" % next_id
		next_id += 1
		return fresh
	var i := 2
	while taken.has("%s_%d" % [id, i]):
		i += 1
	return "%s_%d" % [id, i]
