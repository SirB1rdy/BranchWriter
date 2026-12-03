extends Control
## The editor window: menu bar, toolbar and the flowchart canvas.
## Builds its UI in code, so the whole app can be read in this one file, top to bottom:
## start-up, the window, input (keys, mouse, menus), the canvas, nodes and wires,
## undo and copy/paste, files, and finally Help, Tools and the first-launch welcome.

const Schema = preload("res://scripts/schema.gd")
const CsvIO = preload("res://scripts/csv_io.gd")
const DialogueNode = preload("res://scripts/dialogue_node.gd")
const AutoLayout = preload("res://scripts/auto_layout.gd")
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
var _current_file := ""
var _next_id := 1                # for default ids: n1, n2, ...
var _next_internal := 1          # for internal Godot node names: _g1, _g2, ...


func _ready() -> void:
	Log.d("start", "Editor starting (Godot %s)" % Engine.get_version_info()["string"])
	var schema := Schema.load_schema()
	fields = schema["fields"]
	node_color = schema["node_color"]
	color_rules = schema["color_rules"]
	node_types = schema["node_types"]
	schema_path = schema["path"]
	lists = ValueLists.new(fields)
	_build_ui()
	_grid_minor_base = graph.get_theme_color("grid_minor")
	get_tree().set_auto_accept_quit(false)  # ask about unsaved changes before closing
	# Resizable window: the layout fills it (no scaling, just more or less canvas).
	get_window().min_size = Vector2i(900, 500)
	_reset_history()
	_set_status("Ready. Right-click the canvas for the menu.")
	# Show which schema file is used, so an old copy (e.g. next to the .exe) is easy to spot.
	Log.d("start", "Schema: %s" % schema_path)
	Log.d("start", "Fields: %s" % ", ".join(PackedStringArray(Schema.field_names(fields))))
	Log.d("start", "Colour rules: %d" % color_rules.size())
	Log.d("start", "Node types: %s" % ", ".join(PackedStringArray(node_types.keys())))
	_show_welcome_once.call_deferred()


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
# The window: toolbar, canvas and dialogs
# ============================================================================

func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var bar := HBoxContainer.new()
	root.add_child(bar)
	_build_menu_bar(bar)
	bar.add_child(VSeparator.new())
	# the main buttons stay in the toolbar; everything else is in the menus
	_add_toolbar_button(bar, "+ Add node", func(): _user_add_node(_canvas_centre())).tooltip_text = "Space / N"
	save_button = _add_toolbar_button(bar, "Save", _on_save)
	save_button.tooltip_text = "Ctrl+S"
	bar.add_child(VSeparator.new())
	var tidy := _add_toolbar_button(bar, "Tidy", _auto_layout)
	tidy.tooltip_text = "Ctrl+T"
	bar.add_child(VSeparator.new())
	undo_button = _add_toolbar_button(bar, "Undo", _undo)
	undo_button.tooltip_text = "Ctrl+Z"
	redo_button = _add_toolbar_button(bar, "Redo", _redo_step)
	redo_button.tooltip_text = "Ctrl+Shift+Z"
	bar.add_child(VSeparator.new())

	status = Label.new()
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Long messages get "..." instead of making the toolbar (and the whole window) wider.
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.custom_minimum_size = Vector2(80, 0)
	bar.add_child(status)

	graph = WireGraph.new()  # a GraphEdit that draws wires going back around the nodes
	graph.loops_over = get_setting("loops_over", true)
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.right_disconnects = true      # drag a wire off an input to remove it
	# Godot's built-in "Arrange nodes" button uses a different (vertical) layout and
	# isn't undoable, so hide it; the toolbar's Tidy button and Ctrl+T use ours.
	graph.show_arrange_button = false
	# Godot's own zoom/grid/minimap toolbar on the canvas: those options are in the View menu now
	graph.show_menu = false
	graph.zoom_min = 0.1                # zoom out further than Godot's default (~0.23)
	graph.connection_request.connect(_on_connection_request)
	graph.disconnection_request.connect(_on_disconnection_request)
	graph.delete_nodes_request.connect(_on_delete_nodes_request)
	graph.connection_to_empty.connect(_on_connection_to_empty)
	graph.connection_from_empty.connect(_on_connection_from_empty)
	graph.gui_input.connect(_on_graph_gui_input)
	graph.end_node_move.connect(_on_end_node_move)   # dragging is an undo step (see Groups)
	# The canvas sits in a holder so our own minimap can float over its corner.
	var canvas := Control.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(canvas)
	graph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(graph)
	# Godot's minimap zooms along with the canvas; ours stays put and only the view box changes.
	graph.minimap_enabled = false
	minimap = Minimap.new(graph)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -16 - Minimap.WIDTH
	minimap.offset_top = -176
	minimap.offset_right = -16
	minimap.offset_bottom = -16
	canvas.add_child(minimap)
	_build_find_bar(canvas)
	_build_problems_panel(canvas)
	_hide_scrollbars()
	_build_group_ui()
	_setup_wire_highlight()

	menu = PopupMenu.new()
	# The shortcut keys are shown as text only; _input() does the real work.
	menu.add_item("Add node here        Space / N", MenuItem.ADD_NODE)
	menu.add_item("Paste here               Ctrl+V", MenuItem.PASTE)
	menu.add_separator()
	menu.add_item("Tidy layout            Ctrl+T", MenuItem.AUTO_LAYOUT)
	menu.add_item("Select all               Ctrl+A", MenuItem.SELECT_ALL)
	menu.add_item("Delete selected       Delete", MenuItem.DELETE_SELECTED)
	menu.id_pressed.connect(_on_menu_item)
	add_child(menu)

	node_menu = PopupMenu.new()
	node_menu.id_pressed.connect(_on_node_menu_item)
	add_child(node_menu)

	_edit_timer = Timer.new()
	_edit_timer.one_shot = true
	_edit_timer.wait_time = TYPING_PAUSE
	_edit_timer.timeout.connect(_commit)
	add_child(_edit_timer)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.filters = PackedStringArray(["*.csv ; CSV files"])
	file_dialog.use_native_dialog = true
	file_dialog.current_dir = ValueLists.default_saves_dir()  # your saves (not in git)
	file_dialog.file_selected.connect(_on_file_selected)
	file_dialog.canceled.connect(func(): _after_save = Callable())
	add_child(file_dialog)

	unsaved_dialog = ConfirmationDialog.new()
	unsaved_dialog.title = "Unsaved changes"
	unsaved_dialog.ok_button_text = "Save"
	unsaved_dialog.cancel_button_text = "Cancel"
	unsaved_dialog.add_button("Don't save", true, "discard")
	unsaved_dialog.confirmed.connect(_on_unsaved_save)
	unsaved_dialog.custom_action.connect(_on_unsaved_custom_action)
	add_child(unsaved_dialog)


func _add_toolbar_button(bar: Control, text: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE  # so Space doesn't "click" the last used button
	b.pressed.connect(callback)
	bar.add_child(b)
	return b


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


func _set_status(text: String) -> void:
	status.text = text


# ============================================================================
# Menu bar (File, Edit, View, Node, Tools, Help)
# The menus only show the shortcuts; the keys themselves are handled under "Keyboard shortcuts".
# ============================================================================

# Item ids of the menu bar menus
enum FileItem { NEW, OPEN, SAVE, SAVE_AS, EXPORT_CLEAN, QUIT }
enum EditItem { UNDO, REDO, CUT, COPY, PASTE, DUPLICATE, SELECT_ALL, DELETE, FIND }
enum ViewItem { TIDY, ZOOM_IN, ZOOM_OUT, ZOOM_RESET, GRID, SNAP, MINIMAP, LOOPS }
enum NodeItem { ADD, DELETE, GROUP, UNGROUP }
enum ToolsItem { CHECKER, PROBLEMS, TIDY_CHECK, GROUP_CHECK }
# Developer tool, not part of the repo: only offered when this file exists locally.
const TIDY_CHECK_SCRIPT := "res://scripts/tidy_check.gd"
const GROUP_CHECK_SCRIPT := "res://scripts/group_check.gd"
enum HelpItem { CONTROLS, README, WELCOME, ABOUT }

var edit_menu: PopupMenu
var tidy_style_menu: PopupMenu   # View > Tidy style
const TIDY_STYLES := ["compact", "spacious"]  # item order in that menu
var _tidy_check  # Tools > Tidy check (local developer tool), kept until it is done
var view_menu: PopupMenu
var type_menu: PopupMenu  # Node > Set type of selected


func _build_menu_bar(bar: Control) -> void:
	var menubar := MenuBar.new()
	menubar.flat = true
	bar.add_child(menubar)
	# The menus only *show* the shortcuts. The keys themselves are handled in _input() /
	# _unhandled_key_input(), which skip text boxes (so e.g. Ctrl+D while typing doesn't duplicate nodes).
	menubar.set_process_shortcut_input.call_deferred(false)
	# Each PopupMenu child becomes a menu; its name is the title.

	var file_menu := _add_menu(menubar, "File")
	_menu_item(file_menu, "New", FileItem.NEW, KEY_N, true, false)
	_menu_item(file_menu, "Open...", FileItem.OPEN, KEY_O, true, false)
	file_menu.add_separator()
	_menu_item(file_menu, "Save", FileItem.SAVE, KEY_S, true, false)
	_menu_item(file_menu, "Save as...", FileItem.SAVE_AS, KEY_S, true, true)
	file_menu.add_item("Export clean CSV...", FileItem.EXPORT_CLEAN)
	file_menu.set_item_tooltip(file_menu.get_item_index(FileItem.EXPORT_CLEAN),
		"Save a copy for the game: no x, y, group or group_color columns. The open file stays as it is.")
	file_menu.add_separator()
	_menu_item(file_menu, "Quit", FileItem.QUIT, KEY_Q, true, false)
	file_menu.id_pressed.connect(_on_file_menu)

	edit_menu = _add_menu(menubar, "Edit")
	_menu_item(edit_menu, "Undo", EditItem.UNDO, KEY_Z, true, false)
	_menu_item(edit_menu, "Redo", EditItem.REDO, KEY_Z, true, true)
	edit_menu.add_separator()
	_menu_item(edit_menu, "Cut", EditItem.CUT, KEY_X, true, false)
	_menu_item(edit_menu, "Copy", EditItem.COPY, KEY_C, true, false)
	_menu_item(edit_menu, "Paste", EditItem.PASTE, KEY_V, true, false)
	_menu_item(edit_menu, "Duplicate", EditItem.DUPLICATE, KEY_D, true, false)
	edit_menu.add_separator()
	_menu_item(edit_menu, "Find...", EditItem.FIND, KEY_F, true, false)
	edit_menu.add_separator()
	_menu_item(edit_menu, "Select all", EditItem.SELECT_ALL, KEY_A, true, false)
	_menu_item(edit_menu, "Delete selected", EditItem.DELETE, KEY_DELETE, false, false)
	edit_menu.id_pressed.connect(_on_edit_menu)

	view_menu = _add_menu(menubar, "View")
	_menu_item(view_menu, "Tidy layout", ViewItem.TIDY, KEY_T, true, false)
	view_menu.add_separator()
	_menu_item(view_menu, "Zoom in", ViewItem.ZOOM_IN, KEY_EQUAL, true, false)
	_menu_item(view_menu, "Zoom out", ViewItem.ZOOM_OUT, KEY_MINUS, true, false)
	_menu_item(view_menu, "Reset zoom", ViewItem.ZOOM_RESET, KEY_0, true, false)
	view_menu.add_separator()
	view_menu.add_check_item("Show grid", ViewItem.GRID)
	view_menu.add_check_item("Snap to grid", ViewItem.SNAP)
	view_menu.add_check_item("Show minimap", ViewItem.MINIMAP)
	view_menu.add_check_item("Loop wires around nodes", ViewItem.LOOPS)
	view_menu.set_item_tooltip(view_menu.get_item_index(ViewItem.LOOPS),
		"Draw wires that go back (e.g. to a hub) around the nodes in between, instead of straight through them.")
	view_menu.add_separator()
	tidy_style_menu = PopupMenu.new()
	tidy_style_menu.add_radio_check_item("Compact: close together", 0)
	tidy_style_menu.add_radio_check_item("Spacious: more room, easier to read", 1)
	tidy_style_menu.id_pressed.connect(_on_tidy_style_menu)
	view_menu.add_submenu_node_item("Tidy style", tidy_style_menu)
	view_menu.id_pressed.connect(_on_view_menu)
	view_menu.about_to_popup.connect(_sync_view_checks)

	var node_bar_menu := _add_menu(menubar, "Node")
	_menu_item(node_bar_menu, "Add node", NodeItem.ADD, KEY_SPACE, false, false)
	type_menu = PopupMenu.new()
	type_menu.add_item("Auto (colour by id / options)", 0)
	var i := 1
	for t in node_types:
		type_menu.add_item(t, i)
		i += 1
	type_menu.id_pressed.connect(_on_type_menu)
	node_bar_menu.add_submenu_node_item("Set type of selected", type_menu)
	node_bar_menu.add_separator()
	_menu_item(node_bar_menu, "Group selected...", NodeItem.GROUP, KEY_G, true, false)
	_menu_item(node_bar_menu, "Remove selected from their group", NodeItem.UNGROUP, KEY_G, true, true)
	node_bar_menu.add_separator()
	_menu_item(node_bar_menu, "Delete selected", NodeItem.DELETE, KEY_DELETE, false, false)
	node_bar_menu.id_pressed.connect(_on_node_bar_menu)

	var tools_menu := _add_menu(menubar, "Tools")
	tools_menu.add_item("Show problems", ToolsItem.PROBLEMS)
	tools_menu.add_item("Check and play a dialogue...", ToolsItem.CHECKER)
	if OS.is_debug_build() and FileAccess.file_exists(TIDY_CHECK_SCRIPT):  # local developer tool only
		tools_menu.add_separator()
		tools_menu.add_item("Tidy check: old vs new (debug)", ToolsItem.TIDY_CHECK)
	if OS.is_debug_build() and FileAccess.file_exists(GROUP_CHECK_SCRIPT):
		tools_menu.add_item("Group check (debug)", ToolsItem.GROUP_CHECK)
	tools_menu.id_pressed.connect(_on_tools_menu)

	var help_menu := _add_menu(menubar, "Help")
	help_menu.add_item("Controls...", HelpItem.CONTROLS)
	help_menu.add_item("Open README", HelpItem.README)
	help_menu.add_item("Welcome...", HelpItem.WELCOME)
	help_menu.add_item("About", HelpItem.ABOUT)
	help_menu.id_pressed.connect(_on_help_menu)

	help_dialog = AcceptDialog.new()  # About
	add_child(help_dialog)
	_build_controls_dialog()


## A menu item with its shortcut shown on the right (the key itself is handled in _input()).
func _menu_item(m: PopupMenu, label: String, id: int, key: Key, ctrl: bool = false, shift: bool = false) -> void:
	m.add_item(label, id)
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	var sc := Shortcut.new()
	sc.events = [ev]
	m.set_item_shortcut(m.get_item_index(id), sc)


func _add_menu(menubar: MenuBar, title: String) -> PopupMenu:
	var m := PopupMenu.new()
	m.name = title
	menubar.add_child(m)
	return m


func _on_file_menu(id: int) -> void:
	Log.d("menu", "File > %s" % FileItem.keys()[id])
	match id:
		FileItem.NEW: _confirm_unsaved(_on_new)
		FileItem.OPEN: _confirm_unsaved(func(): _show_file_dialog("open"))
		FileItem.SAVE: _on_save()
		FileItem.SAVE_AS: _show_file_dialog("save")
		FileItem.EXPORT_CLEAN: _show_file_dialog("export")
		FileItem.QUIT: _confirm_unsaved(func(): get_tree().quit())


func _on_edit_menu(id: int) -> void:
	Log.d("menu", "Edit > %s" % EditItem.keys()[id])
	match id:
		EditItem.UNDO: _undo()
		EditItem.REDO: _redo_step()
		EditItem.CUT: _copy_nodes(_selected_nodes(), true)
		EditItem.COPY: _copy_nodes(_selected_nodes())
		EditItem.PASTE: _paste()
		EditItem.DUPLICATE: _duplicate(_selected_nodes())
		EditItem.FIND: _open_find()
		EditItem.SELECT_ALL: _select_all(true)
		EditItem.DELETE: _delete_selected()


func _on_view_menu(id: int) -> void:
	Log.d("menu", "View > %s" % ViewItem.keys()[id])
	match id:
		ViewItem.TIDY: _auto_layout()
		ViewItem.ZOOM_IN: _zoom(graph.zoom_step)
		ViewItem.ZOOM_OUT: _zoom(1.0 / graph.zoom_step)
		ViewItem.ZOOM_RESET: _zoom(0.0)
		ViewItem.GRID: graph.show_grid = not graph.show_grid
		ViewItem.SNAP: graph.snapping_enabled = not graph.snapping_enabled
		ViewItem.MINIMAP: minimap.visible = not minimap.visible
		ViewItem.LOOPS:
			graph.loops_over = not graph.loops_over
			set_setting("loops_over", graph.loops_over)
			graph.refresh_wires()
	_sync_view_checks()


func _on_tidy_style_menu(id: int) -> void:
	var style: String = TIDY_STYLES[id]
	set_setting("tidy_style", style)
	_sync_view_checks()
	_set_status("Tidy style: %s (press Ctrl+T to tidy)" % style)


## Tick the View menu's check items to match the canvas.
func _sync_view_checks() -> void:
	for i in TIDY_STYLES.size():
		tidy_style_menu.set_item_checked(i, TIDY_STYLES[i] == get_setting("tidy_style", "spacious"))
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.GRID), graph.show_grid)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.SNAP), graph.snapping_enabled)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.MINIMAP), minimap.visible)
	view_menu.set_item_checked(view_menu.get_item_index(ViewItem.LOOPS), graph.loops_over)


func _on_node_bar_menu(id: int) -> void:
	Log.d("menu", "Node > %s" % NodeItem.keys()[id])
	match id:
		NodeItem.ADD: _user_add_node(_mouse_canvas_pos() if _mouse_over_graph() else _canvas_centre())
		NodeItem.DELETE: _delete_selected()
		NodeItem.GROUP: _group_selected()
		NodeItem.UNGROUP: _ungroup_selected()


func _on_type_menu(id: int) -> void:
	var nodes := _selected_nodes()
	if nodes.is_empty():
		_set_status("Select nodes first")
		return
	var type_name: String = "" if id == 0 else node_types.keys()[id - 1]
	for node in nodes:
		_apply_type(node, type_name)
	_commit()
	_set_status("%d node(s) are now %s" % [nodes.size(), type_name if type_name != "" else "Auto"])


func _on_tools_menu(id: int) -> void:
	match id:
		ToolsItem.CHECKER: _start_checker()
		ToolsItem.PROBLEMS: _start_problems()
		ToolsItem.TIDY_CHECK:
			_tidy_check = load(TIDY_CHECK_SCRIPT).new()  # kept so it lives until done
			_tidy_check.run(self)
		ToolsItem.GROUP_CHECK:
			_confirm_unsaved(func():
				_tidy_check = load(GROUP_CHECK_SCRIPT).new()  # kept so it lives until done
				_tidy_check.run(self))


func _on_help_menu(id: int) -> void:
	if id == HelpItem.CONTROLS:
		controls_dialog.popup_centered()
	elif id == HelpItem.README:
		_open_readme()
	elif id == HelpItem.WELCOME:
		_confirm_unsaved(_show_welcome)  # "Open the example" replaces what's open
	else:
		help_dialog.title = "About"
		help_dialog.dialog_text = "BranchWriter %s\nA flowchart editor for branching dialogue, saved as CSV.\n\nSchema: %s" % [
				ProjectSettings.get_setting("application/config/version", ""), schema_path]
		help_dialog.popup_centered()


# ============================================================================
# Keyboard shortcuts
# ============================================================================

## Shortcuts are handled here, before any button or text box can take the key.
func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_shortcut(event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_handle_right_click(event)
	elif event is InputEventMouse:
		_catch_wire_click(event)  # see "Following wires"


func _handle_shortcut(k: InputEventKey) -> void:
	if not k.pressed or k.echo or not k.is_command_or_control_pressed():
		return
	var key := k.keycode
	var typing := _is_typing()
	Log.d("keys", "Ctrl+%s%s pressed (typing in a text box: %s)" % ["Shift+" if k.shift_pressed else "", OS.get_keycode_string(key), typing])
	if key == KEY_Z and not typing:          # in a text box, Ctrl+Z undoes the text instead
		if k.shift_pressed:
			_redo_step()
		else:
			_undo()
	elif key == KEY_Y and not typing:
		_redo_step()
	elif key == KEY_T:
		_auto_layout()
	elif key == KEY_N:
		_confirm_unsaved(_on_new)
	elif key == KEY_O:
		_confirm_unsaved(func(): _show_file_dialog("open"))
	elif key == KEY_Q:
		_confirm_unsaved(func(): get_tree().quit())
	elif (key == KEY_EQUAL or key == KEY_PLUS or key == KEY_KP_ADD) and not typing:
		_zoom(graph.zoom_step)
	elif (key == KEY_MINUS or key == KEY_KP_SUBTRACT) and not typing:
		_zoom(1.0 / graph.zoom_step)
	elif (key == KEY_0 or key == KEY_KP_0) and not typing:
		_zoom(0.0)
	elif key == KEY_S:                        # works while typing too
		if k.shift_pressed:
			_show_file_dialog("save")
		else:
			_on_save()
	elif key == KEY_A and not typing:
		_select_all(true)
	elif key == KEY_C and not typing:          # in a text box these copy/paste text instead
		_copy_nodes(_selected_nodes())
	elif key == KEY_X and not typing:
		_copy_nodes(_selected_nodes(), true)
	elif key == KEY_V and not typing:
		if _mouse_over_graph():
			_paste(_mouse_canvas_pos())  # at the mouse
		else:
			_paste()                     # next to where they were copied from
	elif key == KEY_F:                        # works while typing too
		_open_find()
	elif key == KEY_G and not typing:
		if k.shift_pressed:
			_ungroup_selected()
		else:
			_group_selected()
	elif key == KEY_D and not typing:
		_duplicate(_selected_nodes())
	else:
		return
	get_viewport().set_input_as_handled()


## Space and N make a node at the mouse. These run only if no text box used the key,
## so you can still type spaces and n's.
func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or k.is_command_or_control_pressed():
		return
	if k.keycode == KEY_DELETE:
		_delete_selected()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_F:
		_focus_selection()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_SPACE or k.keycode == KEY_N:
		Log.d("keys", "%s pressed -> new node (mouse over canvas: %s)" % [OS.get_keycode_string(k.keycode), _mouse_over_graph()])
		if _mouse_over_graph():
			_user_add_node(_mouse_canvas_pos())
		else:
			_user_add_node(_canvas_centre())
		get_viewport().set_input_as_handled()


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
	if not _mouse_over_graph():
		return
	var node = _node_under_mouse()
	# The click itself doesn't always carry Ctrl (e.g. when the game runs embedded in the
	# Godot editor), so also ask the keyboard directly.
	var ctrl := mb.ctrl_pressed or Input.is_key_pressed(KEY_CTRL)
	Log.d("mouse", "Right %s (ctrl: %s) over %s" % ["press" if mb.pressed else "release", ctrl, node.name if node else "empty canvas"])
	if ctrl and node != null:
		get_viewport().set_input_as_handled()
		if mb.pressed:
			_swallow_right_release = true
			_remove_node(node)
			_commit()
			_set_status("Deleted %s" % node.get_id())
		return
	if node != null:
		if _mouse_over_text_box(node):
			return  # let the text box show its own copy/paste menu
		get_viewport().set_input_as_handled()
		if not mb.pressed:
			_open_node_menu(node)
		return
	get_viewport().set_input_as_handled()
	var frame := _frame_under_mouse()
	if not mb.pressed:  # open on release, so the same click can't pick a menu item
		if frame:
			_open_group_menu(frame)
		else:
			_open_menu()


## Clicking empty canvas takes the keyboard focus away from text fields,
## so Space/N make a node again instead of typing.
## Clicking empty canvas takes the keyboard focus away from text fields; hovering
## and clicking wires is handled under "Following wires".
func _on_graph_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		# nodes are drawn over the wires, so a wire behind a node can't be hovered
		_hover_wire_at(event.position if _node_under_mouse() == null else Vector2(-INF, -INF))
	elif event is InputEventMouseButton and event.pressed:
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		_pinned_wire = {}  # any click ends the highlight of a followed wire
		if event.button_index == MOUSE_BUTTON_LEFT and not _hover_wire.is_empty() and _node_under_mouse() == null:
			graph.accept_event()  # a click on a wire follows it instead of starting a box select
			_follow_wire(_hover_wire)
		else:
			_refresh_lit_wires.call_deferred()


func _mouse_over_graph() -> bool:
	return graph.get_global_rect().has_point(get_global_mouse_position())


func _node_under_mouse():
	var mouse := get_global_mouse_position()
	var nodes := _dialogue_nodes()
	nodes.reverse()  # the last child is drawn on top
	for node in nodes:
		if node.visible and node.get_global_rect().has_point(mouse):  # (nodes in a folded group are hidden)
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
	Log.d("menu", "Opening right-click menu at canvas %s" % _mouse_canvas_pos())
	_menu_canvas_pos = _mouse_canvas_pos()
	menu.set_item_disabled(menu.get_item_index(MenuItem.DELETE_SELECTED), _selected_nodes().is_empty())
	_popup_at_mouse(menu)


func _on_menu_item(id: int) -> void:
	Log.d("menu", "Menu item picked: %s" % MenuItem.keys()[id])
	match id:
		MenuItem.ADD_NODE:
			_user_add_node(_menu_canvas_pos)
		MenuItem.AUTO_LAYOUT:
			_auto_layout()
		MenuItem.SELECT_ALL:
			_select_all(true)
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
	node_menu.add_item("Duplicate        Ctrl+D", NODE_MENU_DUPLICATE)
	node_menu.add_item("Copy               Ctrl+C", NODE_MENU_COPY)
	node_menu.add_item("Cut                 Ctrl+X", NODE_MENU_CUT)
	node_menu.add_separator()
	node_menu.add_item("Group selected...   Ctrl+G", NODE_MENU_GROUP)
	if _group_of(node) != "":
		node_menu.add_item("Remove from group '%s'" % _group_of(node), NODE_MENU_UNGROUP)
	node_menu.add_separator()
	node_menu.add_item("Delete node", NODE_MENU_DELETE)
	Log.d("menu", "Opening node menu for %s (type '%s')" % [node.get_id(), current])
	_popup_at_mouse(node_menu)


func _on_node_menu_item(id: int) -> void:
	var node = _menu_node
	if node == null or not is_instance_valid(node):
		return
	if id == NODE_MENU_DELETE:
		_remove_node(node)
		_commit()
		_set_status("Deleted %s" % node.get_id())
		return
	if id == NODE_MENU_GROUP:
		if not node.selected:
			_select_all(false)
			node.selected = true
		_group_selected()
		return
	if id == NODE_MENU_UNGROUP:
		_set_group(node, "")
		_commit()
		return
	if id in [NODE_MENU_DUPLICATE, NODE_MENU_COPY, NODE_MENU_CUT]:
		# act on the whole selection if this node is part of it, otherwise just this node
		var targets: Array = _selected_nodes() if node.selected else [node]
		if id == NODE_MENU_DUPLICATE:
			_duplicate(targets)
		else:
			_copy_nodes(targets, id == NODE_MENU_CUT)
		return
	var type_name: String = "" if id == NODE_MENU_AUTO else node_types.keys()[id - 1]
	_apply_type(node, type_name)
	_commit()
	_set_status("%s is now %s" % [node.get_id(), type_name if type_name != "" else "Auto"])


## Open a popup menu just below-right of the mouse. Popups are separate OS windows
## unless subwindows are embedded, so the position is in screen or window coordinates.
func _popup_at_mouse(popup: PopupMenu) -> void:
	var pos: Vector2
	if get_viewport().gui_embed_subwindows:
		pos = get_viewport().get_mouse_position()
	else:
		pos = Vector2(DisplayServer.mouse_get_position())
	popup.popup(Rect2i(Vector2i(pos) + Vector2i(2, 2), Vector2i.ZERO))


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


func _mouse_canvas_pos() -> Vector2:
	return (graph.scroll_offset + graph.get_local_mouse_position()) / graph.zoom


## factor > 0: multiply the zoom; 0: back to 100%.
func _zoom(factor: float) -> void:
	graph.zoom = 1.0 if factor == 0.0 else graph.zoom * factor


## Fade the small grid lines out when zoomed far out, so it doesn't look like noise.
func _process(_delta: float) -> void:
	if is_equal_approx(graph.zoom, _last_zoom):
		return
	_last_zoom = graph.zoom
	var spacing := graph.snapping_distance * graph.zoom
	var t := clampf((spacing - GRID_FADE_START) / (GRID_FADE_END - GRID_FADE_START), 0.0, 1.0)
	var c := _grid_minor_base
	c.a *= t
	graph.add_theme_color_override("grid_minor", c)
	# Wires are drawn equally thick at every zoom; make them thinner when zoomed out.
	graph.connection_lines_thickness = clampf(WIRE_THICKNESS * graph.zoom, 1.5, WIRE_THICKNESS)
	Log.d("grid", "Zoom %.2f -> small grid opacity %.0f%%" % [graph.zoom, t * 100])


# ============================================================================
# Nodes: add, remove, select, types
# ============================================================================

## Adding a node yourself (button, Space, menu) is one undo step.
func _user_add_node(pos: Vector2) -> void:
	_add_node_at(pos)
	_commit()


func _add_node_at(pos: Vector2):
	var node = _create_node("n%d" % _next_id)
	_next_id += 1
	node.position_offset = pos
	return node


func _create_node(id: String, internal_name: String = ""):
	if internal_name == "":
		internal_name = "_g%d" % _next_internal
		_next_internal += 1
	var node := DialogueNode.new()
	node.setup(internal_name, id, fields, node_color, color_rules, lists, node_types)
	graph.add_child(node)
	Log.d("node", "Created node %s (id '%s')" % [internal_name, id])
	node.output_removed.connect(_on_output_removed.bind(node))
	node.id_finished.connect(_on_id_finished.bind(node))
	node.changed.connect(_on_node_edited)
	return node


func _dialogue_nodes() -> Array:
	return graph.get_children().filter(func(c): return c is GraphNode)


func _selected_nodes() -> Array:
	return _dialogue_nodes().filter(func(n): return n.selected)


func _select_all(value: bool) -> void:
	Log.d("select", "Select all = %s (%d nodes)" % [value, _dialogue_nodes().size()])
	for node in _dialogue_nodes():
		node.selected = value and node.visible


func _delete_selected() -> void:
	_delete_nodes(_selected_nodes())


## Delete key while the canvas has focus (Godot sends the selected nodes' names).
func _on_delete_nodes_request(names: Array) -> void:
	Log.d("node", "Delete request (Delete key) for %s" % [names])
	var nodes := []
	var ungrouped := false
	for n in names:
		var node := graph.get_node_or_null(NodePath(str(n)))
		if node is GraphFrame:  # a group's box: remove the group, keep its nodes
			_set_collapsed(node, false)
			for m in _group_nodes(str(node.get_meta("group"))):
				_set_group(m, "")
			ungrouped = true
		elif node:
			nodes.append(node)
	_delete_nodes(nodes)
	if ungrouped and nodes.is_empty():
		_commit()


## Remove nodes as one undo step. All Delete paths (key, menus) end up here.
func _delete_nodes(nodes: Array) -> void:
	for node in nodes:
		_remove_node(node)
	if not nodes.is_empty():
		_commit()


func _remove_node(node: Node) -> void:
	Log.d("node", "Removing node %s (%s)" % [node.name, node.get_id() if node.has_method("get_id") else "?"])
	for c in graph.get_connection_list():
		if c["from_node"] == node.name or c["to_node"] == node.name:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	if _group_of(node) != "":
		_detach(node)
		node.set_meta("group", "")
	graph.remove_child(node)
	node.queue_free()
	_remove_empty_groups()


func _clear_graph() -> void:
	_clear_groups()
	graph.clear_connections()  # once, instead of per node in _remove_node()
	for child in graph.get_children():
		if child is GraphNode:
			_remove_node(child)
	_next_id = 1


## Set a node's type and remove wires it can no longer have.
func _apply_type(node, type_name: String) -> void:
	node.set_type(type_name)
	for c in graph.get_connection_list():
		# no exits (e.g. End): remove outgoing wires. No input (e.g. Start): remove incoming wires.
		if (node.outputs_hidden() and c["from_node"] == node.name) or (node.input_hidden() and c["to_node"] == node.name):
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])


## When you finish typing an id: an Auto node whose id matches a colour rule with a "type"
## (e.g. id starts with "start_" or "end_") gets that type, so its fields and dots change too.
func _on_id_finished(node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.get_type() != "":
		return  # (also called when a node loses focus because it's being deleted)
	var t: String = node.type_from_rules()
	if t == "":
		return
	if not _edit_timer.is_stopped():
		_commit()  # store the id typing as its own undo step first
	_apply_type(node, t)
	_commit()
	_set_status("%s is now %s (its id matches a colour rule)" % [node.get_id(), t])


# ============================================================================
# Wires (each exit leads to one next node)
# ============================================================================

func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	Log.d("wire", "Connect request: %s:%d -> %s:%d" % [from_node, from_port, to_node, to_port])
	_connect_exit(from_node, from_port, to_node, to_port)
	_commit()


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
	_commit()


## Wire dragged from an output and dropped on empty canvas: make a new node there and connect it.
func _on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire from %s:%d dropped on empty canvas at %s -> creating node" % [from_node, from_port, release_position])
	var pos := (graph.scroll_offset + release_position) / graph.zoom - Vector2(0, 40)
	var node = _add_node_at(pos)
	_connect_exit(from_node, from_port, node.name, 0)
	_commit()


## Wire dragged from an input and dropped on empty canvas: make a new node that leads into it.
func _on_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire into %s:%d dropped on empty canvas at %s -> creating node" % [to_node, to_port, release_position])
	var node = _add_node_at(Vector2.ZERO)
	node.reset_size()
	var pos := (graph.scroll_offset + release_position) / graph.zoom
	node.position_offset = pos - Vector2(node.size.x, 40)  # place it left of the drop point
	_connect_exit(node.name, 0, to_node, to_port)
	_commit()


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
	_commit()


# ============================================================================
# Following wires: light up on hover and for selected nodes, click to jump, F to focus
# ============================================================================

const WIRE_THICKNESS := 4.0              # at 100% zoom; thinner when zoomed out
const WIRE_LIT := Color(1.0, 0.72, 0.2)  # colour of a lit-up wire
const WIRE_HOVER_DISTANCE := 10.0        # how close (in pixels) the mouse must be to a wire
const MAX_LIT_SELECTED := 8              # light up the wires of at most this many selected nodes
const READABLE_ZOOM := 0.8               # Find and Problems zoom in to at least this

var _hover_wire := {}    # the connection under the mouse ({} = none)
var _pinned_wire := {}   # the wire you just followed: stays lit (alone) until the next click
var _pinned_node: Node   # the node that wire took you to
var _lit_wires := []     # connections that are lit up now


func _setup_wire_highlight() -> void:
	# GraphEdit mixes a wire's colour towards "activity" by its activity amount (0..1).
	graph.add_theme_color_override("activity", WIRE_LIT)
	graph.node_selected.connect(func(n: Node):
		if n != _pinned_node:
			_pinned_wire = {}  # you selected another node yourself: show its wires again
		_refresh_lit_wires.call_deferred())
	graph.node_deselected.connect(func(_n: Node): _refresh_lit_wires.call_deferred())


## Light up the wire under the mouse, and say in the status bar where it goes.
func _hover_wire_at(local_pos: Vector2) -> void:
	var c := {} if not local_pos.is_finite() else graph.get_closest_connection_at_point(local_pos, WIRE_HOVER_DISTANCE)
	if _same_wire(c, _hover_wire):
		return
	_hover_wire = c
	graph.mouse_default_cursor_shape = Control.CURSOR_ARROW if c.is_empty() else Control.CURSOR_POINTING_HAND
	if c.is_empty():
		_set_status("")
	else:
		var a = graph.get_node_or_null(NodePath(str(c["from_node"])))
		var b = graph.get_node_or_null(NodePath(str(c["to_node"])))
		if a and b:
			var label: String = a.get_output_label(c["from_port"])
			_set_status("%s (%s) -> %s   click to jump to the other end" % [a.get_id(),
					("\"%s\"" % label) if label != "" else "option %d" % (c["from_port"] + 1), b.get_id()])
	_refresh_lit_wires()


func _same_wire(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return a.is_empty() and b.is_empty()
	return a["from_node"] == b["from_node"] and a["from_port"] == b["from_port"] \
			and a["to_node"] == b["to_node"] and a["to_port"] == b["to_port"]


## Lit up: the wire under the mouse, and every wire of the selected nodes
## (or, right after following a wire, only that wire).
func _refresh_lit_wires() -> void:
	for c in _lit_wires:
		graph.set_connection_activity(c["from_node"], c["from_port"], c["to_node"], c["to_port"], 0.0)
	_lit_wires = []
	var selected := _selected_nodes()
	if not _pinned_wire.is_empty():
		_lit_wires.append(_pinned_wire)
	elif selected.size() <= MAX_LIT_SELECTED:
		var names := {}
		for n in selected:
			names[n.name] = true
		for c in graph.get_connection_list():
			if names.has(c["from_node"]) or names.has(c["to_node"]):
				_lit_wires.append(c)
	if not _hover_wire.is_empty():
		_lit_wires.append(_hover_wire)
	for c in _lit_wires:
		graph.set_connection_activity(c["from_node"], c["from_port"], c["to_node"], c["to_port"], 1.0)


## A left click on a wire (not on a node) follows it. This is caught before Godot sees the
## press: near a wire's dot Godot would otherwise pick the wire up and disconnect it.
## If the mouse moves while held, it was a drag after all: the press is handed back to
## Godot, so dragging a wire off its dot still works.
const DRAG_DISTANCE := 6.0
var _wire_press: InputEventMouseButton  # a press on a wire, waiting to see if it's a click
var _wire_press_wire := {}
var _replaying_press := false


func _catch_wire_click(event: InputEventMouse) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _replaying_press:
			_replaying_press = false  # the press handed back to Godot: let it through
			return
		if event.pressed:
			if not _mouse_over_graph() or _node_under_mouse() != null or _over_group_title():
				return
			var c := graph.get_closest_connection_at_point(graph.get_local_mouse_position(), WIRE_HOVER_DISTANCE)
			if c.is_empty():
				return
			_wire_press = event.duplicate()
			_wire_press_wire = c
			get_viewport().set_input_as_handled()
		elif _wire_press != null:
			var c := _wire_press_wire
			_wire_press = null
			get_viewport().set_input_as_handled()
			_pinned_wire = {}
			_follow_wire(c)
	elif event is InputEventMouseMotion and _wire_press != null:
		if event.position.distance_to(_wire_press.position) > DRAG_DISTANCE:
			var press := _wire_press
			_wire_press = null
			_replaying_press = true
			Input.parse_input_event(press)  # comes back through _input once, then on to Godot


## The title bar of a group's box is for dragging the box, even with a wire behind it.
func _over_group_title() -> bool:
	var mouse := get_global_mouse_position()
	for f in _frames.values():
		var r: Rect2 = f.get_global_rect()
		if Rect2(r.position, Vector2(r.size.x, 36.0 * graph.zoom)).has_point(mouse):
			return true
	return false


## Click on a wire: glide to the other end and select that node.
func _follow_wire(c: Dictionary) -> void:
	var a = graph.get_node_or_null(NodePath(str(c["from_node"])))
	var b = graph.get_node_or_null(NodePath(str(c["to_node"])))
	if a == null or b == null:
		return
	var from_pos: Vector2 = a.position_offset + a.get_output_port_position(c["from_port"])
	var to_pos: Vector2 = b.position_offset + b.get_input_port_position(c["to_port"])
	# From a selected node (where you are), go to the other end. Otherwise go to the
	# end that is furthest from where you clicked.
	var target
	if a.selected != b.selected:
		target = b if a.selected else a
	else:
		var mouse := _mouse_canvas_pos()
		target = b if mouse.distance_to(to_pos) >= mouse.distance_to(from_pos) else a
	_pinned_wire = c  # keep only this wire lit, not all the wires of the node we land on
	_pinned_node = target
	_jump_to_node(target)
	_set_status("Jumped to %s" % target.get_id())


## Select one node and glide the camera to it (used by wires, Find and Problems).
## zoom_in: also zoom in far enough to read the node, if the view is zoomed out.
func _jump_to_node(node, zoom_in := false) -> void:
	_reveal(node)  # unfold its group if it's folded
	_select_all(false)
	node.selected = true
	if zoom_in and graph.zoom < READABLE_ZOOM:
		graph.zoom = READABLE_ZOOM
	_glide_to(node.position_offset + node.size / 2.0)


## F: zoom to the selected nodes, or to the whole chart when nothing is selected.
func _focus_selection() -> void:
	var nodes := _selected_nodes()
	if nodes.is_empty():
		nodes = _dialogue_nodes()
	if nodes.is_empty():
		return
	var r := Rect2(nodes[0].position_offset, nodes[0].size)
	for n in nodes:
		r = r.merge(Rect2(n.position_offset, n.size))
	r = r.grow(80)
	graph.zoom = clampf(minf(graph.size.x / r.size.x, graph.size.y / r.size.y), graph.zoom_min, 1.0)
	_glide_to(r.get_center())
	_set_status("Focused on %d node(s)" % nodes.size())


## Move the camera smoothly so a canvas point ends up in the middle of the screen.
func _glide_to(canvas_point: Vector2) -> void:
	var target := canvas_point * graph.zoom - graph.size / 2.0
	create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT) \
			.tween_property(graph, "scroll_offset", target, 0.35)


# ============================================================================
# Find (Ctrl+F): nodes by id or by any text in them
# ============================================================================

var find_bar: PanelContainer
var find_edit: LineEdit
var find_count: Label
var _find_matches := []
var _find_index := -1


func _build_find_bar(canvas: Control) -> void:
	find_bar = PanelContainer.new()
	find_bar.visible = false
	find_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	find_bar.offset_left = -470
	find_bar.offset_right = -12
	find_bar.offset_top = 12
	var row := HBoxContainer.new()
	find_bar.add_child(row)
	find_edit = LineEdit.new()
	find_edit.placeholder_text = "Find a node by id, speaker, text or option..."
	find_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if "keep_editing_on_text_submit" in find_edit:
		find_edit.set("keep_editing_on_text_submit", true)  # Enter goes to the next match, keep typing
	find_edit.text_changed.connect(func(_t: String): _find_update())
	find_edit.text_submitted.connect(func(_t: String): _find_step(1))
	find_edit.gui_input.connect(_on_find_key)
	row.add_child(find_edit)
	find_count = Label.new()
	find_count.custom_minimum_size = Vector2(70, 0)
	find_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(find_count)
	for b in [["▲", "Previous (Shift+Enter)", -1], ["▼", "Next (Enter)", 1]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.tooltip_text = b[1]
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_find_step.bind(b[2]))
		row.add_child(btn)
	var close := Button.new()
	close.text = "x"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_close_find)
	row.add_child(close)
	canvas.add_child(find_bar)


func _open_find() -> void:
	find_bar.visible = true
	find_edit.grab_focus()
	find_edit.select_all()
	_find_update()


func _close_find() -> void:
	find_bar.visible = false
	find_edit.release_focus()


func _on_find_key(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if k.keycode == KEY_ESCAPE:
		_close_find()
	elif (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and k.shift_pressed:
		_find_step(-1)
	elif k.keycode == KEY_DOWN:
		_find_step(1)
	elif k.keycode == KEY_UP:
		_find_step(-1)
	else:
		return
	find_edit.accept_event()


## New search text: list the matching nodes (left to right) and jump to the first.
func _find_update() -> void:
	var text := find_edit.text.strip_edges().to_lower()
	_find_matches = []
	if text != "":
		var names := Schema.field_names(fields)
		for n in _dialogue_nodes():
			if _node_text(n, names).contains(text):
				_find_matches.append(n)
		_find_matches.sort_custom(func(a, b):
			return a.position_offset.x < b.position_offset.x \
					or (a.position_offset.x == b.position_offset.x and a.position_offset.y < b.position_offset.y))
	_find_index = 0 if not _find_matches.is_empty() else -1
	_find_show()


## Everything searchable in a node, in lower case: id, fields, option texts and conditions.
func _node_text(n, names: Array) -> String:
	var parts := PackedStringArray([n.get_id()])
	for f in names:
		parts.append(n.get_field(f))
	for port in n.output_count():
		parts.append(n.get_output_label(port))
		parts.append(n.get_output_condition(port))
	return "\n".join(parts).to_lower()


func _find_step(direction: int) -> void:
	if _find_matches.is_empty():
		return
	_find_index = posmod(_find_index + direction, _find_matches.size())
	_find_show()


func _find_show() -> void:
	if find_edit.text.strip_edges() == "":
		find_count.text = ""
	elif _find_matches.is_empty():
		find_count.text = "none"
	else:
		find_count.text = "%d of %d" % [_find_index + 1, _find_matches.size()]
		var node = _find_matches[_find_index]
		if is_instance_valid(node):
			_jump_to_node(node, true)


# ============================================================================
# Tidy layout (Ctrl+T)
# ============================================================================

## Ctrl+T. With a group's box selected, only that group is tidied, inside its box.
## Otherwise the whole chart, with every group kept together as one block.
func _auto_layout() -> void:
	var f := _selected_frame()
	if f and not f.get_meta("collapsed", false):
		_tidy_group(f)
		return
	var nodes := _dialogue_nodes()
	Log.d("layout", "Tidy layout requested (%d nodes, %d wires)" % [nodes.size(), graph.get_connection_list().size()])
	if nodes.is_empty():
		return
	await _slide_to(tidy_positions(nodes))
	_set_status("Tidied %d nodes (%s; View > Tidy style to change)" % [nodes.size(), get_setting("tidy_style", "spacious")])
	Log.d("layout", "Tidy finished (%d crossings between columns)" % AutoLayout.last_crossings())
	_commit()


## Tidy only the nodes of one group (its box follows them).
func _tidy_group(f: GraphFrame) -> void:
	var group := str(f.get_meta("group"))
	var nodes := _group_nodes(group)
	await _slide_to(tidy_positions(nodes, "", false))
	_set_status("Tidied group '%s' (%d nodes)" % [group, nodes.size()])
	_commit()


## Slide nodes (and folded groups) to their new spots so you can see what moved.
func _slide_to(targets: Dictionary) -> void:
	if targets.is_empty():
		return
	var tween := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for item in targets:
		tween.tween_property(item, "position_offset", targets[item], 0.3)
	await tween.finished
	for fr in _frames.values():
		if fr.get_meta("collapsed", false):
			_stack_hidden(fr)


## Where Tidy would put things (node or folded group's box -> position); nothing moves yet.
## style: "compact" or "spacious" (View > Tidy style when empty), or "old" for the
## old layout (for comparing old and new).
## keep_groups: lay out each group as one block that keeps its own inside layout.
func tidy_positions(nodes: Array, style := "", keep_groups := true) -> Dictionary:
	if style == "":
		style = get_setting("tidy_style", "spacious")
	var legacy := style == "old"

	# What gets laid out: the nodes, but each group as one block (a stand-in the size of its box).
	var items := []
	var item_of := {}   # node name -> name of the item it's part of
	var blocks := {}    # block name -> its group's box
	for n in nodes:
		var group := _group_of(n)
		if keep_groups and group != "" and _frames.has(group):
			var f: GraphFrame = _frames[group]
			var key := ""
			for b in blocks:
				if blocks[b] == f:
					key = b
			if key == "":
				# named after its oldest node, so blocks are ordered like nodes
				var first := 1 << 30
				for m in _group_nodes(group):
					first = mini(first, AutoLayout.made_index(str(m.name)))
				key = "_g%d" % first
				blocks[key] = f
				items.append(AutoLayout.Block.new(key, f.position_offset, f.size))
			item_of[str(n.name)] = key
		else:
			items.append(n)
			item_of[str(n.name)] = str(n.name)

	# Wires between items. A block's exits are numbered top to bottom.
	var exits := {}     # block name -> Array of [height, "node:port"]
	for c in graph.get_connection_list():
		var a = item_of.get(str(c["from_node"]))
		if blocks.has(a) and item_of.get(str(c["to_node"])) != a:
			var node = graph.get_node(NodePath(str(c["from_node"])))
			var key := "%s:%d" % [c["from_node"], c["from_port"]]
			if not exits.has(a):
				exits[a] = []
			exits[a].append([_node_pos(node).y + node.get_output_port_position(c["from_port"]).y, key])
	for b in exits:
		exits[b].sort()
	var edges := []
	for c in graph.get_connection_list():
		var a = item_of.get(str(c["from_node"]))
		var b = item_of.get(str(c["to_node"]))
		if a == null or b == null or a == b:
			continue  # not part of this tidy, or a wire inside a group
		var port: int = c["from_port"]
		if exits.has(a):
			var key := "%s:%d" % [c["from_node"], c["from_port"]]
			for i in exits[a].size():
				if exits[a][i][1] == key:
					port = i
		edges.append([a, b, port])
	for it in items:
		if it is AutoLayout.Block:
			it.ports = maxi(exits.get(it.name, []).size(), 1)

	var old_positions := {}
	for it in items:
		old_positions[it] = it.position_offset
	if legacy:
		AutoLayout.arrange_legacy(items, edges)
	else:
		AutoLayout.arrange(items, edges, style)

	# Keep the tidied chart where the nodes already were (same top-left corner),
	# so the camera (scroll and zoom) doesn't have to move.
	var old_min := Vector2(INF, INF)
	var new_min := Vector2(INF, INF)
	for it in items:
		old_min = Vector2(minf(old_min.x, old_positions[it].x), minf(old_min.y, old_positions[it].y))
		new_min = Vector2(minf(new_min.x, it.position_offset.x), minf(new_min.y, it.position_offset.y))
	var grid := float(graph.snapping_distance)
	var shift := (old_min - new_min).snapped(Vector2(grid, grid))
	var targets := {}
	for it in items:
		var p: Vector2 = it.position_offset + shift
		if legacy or AutoLayout.USE_LEGACY:
			p = p.snapped(Vector2(grid, grid))
		else:
			# only the columns snap to the grid: snapping heights would bend the straight wires
			p = Vector2(snappedf(p.x, grid), roundf(p.y))
		if p.distance_to(old_positions[it]) <= 2.0:
			p = old_positions[it]  # already there (give or take rounding): don't nudge it
		if it is AutoLayout.Block:
			# the whole group moves by the same amount, so its inside stays as it is
			var f: GraphFrame = blocks[it.name]
			var delta: Vector2 = p - old_positions[it]
			if f.get_meta("collapsed", false):
				targets[f] = f.position_offset + delta
			else:
				for m in _group_nodes(str(f.get_meta("group"))):
					targets[m] = m.position_offset + delta
		else:
			targets[it] = p
			it.position_offset = old_positions[it]
	return targets


# ============================================================================
# Node data: one node as plain data (used by undo, copy/paste and opening files)
# ============================================================================

## Everything about one node as plain data.
func _node_data(node, names: Array = []) -> Dictionary:
	if names.is_empty():
		names = Schema.field_names(fields)
	var values := {}
	for f in names:
		values[f] = node.get_field(f)
	var options := []
	var conditions := []
	for port in node.output_count():
		options.append(node.get_output_label(port))
		conditions.append(node.get_output_condition(port))
	var group := _group_of(node)
	return {
		"name": str(node.name), "id": node.get_id(), "type": node.get_type(), "fields": values,
		"options": options, "conditions": conditions, "pos": _node_pos(node), "group": group,
		"group_color": _frames[group].get_meta("color") if _frames.has(group) else "",
	}


## Make a node from _node_data() output.
func _build_node(n: Dictionary, id: String, internal_name: String = ""):
	var node = _create_node(id, internal_name)
	node.position_offset = n["pos"]
	for f in n["fields"]:
		node.set_field(f, str(n["fields"][f]))
	node.ensure_outputs(n["options"].size())
	for port in n["options"].size():
		node.set_output_label(port, str(n["options"][port]))
		node.set_output_condition(port, str(n["conditions"][port]))
	node.set_type(str(n.get("type", "")))
	if str(n.get("group", "")) != "":
		_set_group(node, str(n["group"]), str(n.get("group_color", "")))
	return node


# ============================================================================
# Groups: a labelled, coloured box around related nodes (Ctrl+G)
# A group is a Godot GraphFrame. Its nodes move with it, it can be collapsed into
# one small block, and Tidy keeps each group together. In the CSV every node has a
# "group" column (the group's name) and a "group_color" column.
# ============================================================================

const GROUP_COLORS := ["#4f7bd0", "#3f9e6a", "#c08a2e", "#b0473f", "#8a5cc4", "#2f9ea0", "#c45c9a", "#7a7a7a"]
const GROUP_COLOR_NAMES := ["Blue", "Green", "Amber", "Red", "Purple", "Teal", "Pink", "Grey"]
const COLLAPSED_SIZE := Vector2(380, 90)  # a collapsed group: as wide as a node
const DRAG_OUT_MARGIN := 60.0             # how far from its group a node must be dropped to leave it

enum GroupItem { RENAME, COLLAPSE, TIDY_INSIDE, SELECT, UNGROUP, COLOR = 100 }

var _frames := {}            # group name -> GraphFrame
var _next_frame := 1         # for internal frame names: _f1, _f2, ...
var group_menu: PopupMenu    # right-click on a group's box
var group_color_menu: PopupMenu
var _menu_frame: GraphFrame  # the group group_menu was opened for
var name_dialog: ConfirmationDialog  # asks for a group name
var name_edit: LineEdit
var _after_name := Callable()


func _build_group_ui() -> void:
	group_menu = PopupMenu.new()
	group_color_menu = PopupMenu.new()
	for i in GROUP_COLORS.size():
		group_color_menu.add_item(GROUP_COLOR_NAMES[i], GroupItem.COLOR + i)
	group_color_menu.id_pressed.connect(_on_group_menu_item)
	group_menu.id_pressed.connect(_on_group_menu_item)
	add_child(group_menu)
	name_dialog = ConfirmationDialog.new()
	name_dialog.title = "Group name"
	name_edit = LineEdit.new()
	name_edit.custom_minimum_size = Vector2(320, 0)
	name_edit.text_submitted.connect(func(_t: String):
		name_dialog.hide()
		_on_name_confirmed())
	name_dialog.add_child(name_edit)
	name_dialog.register_text_enter(name_edit)
	name_dialog.confirmed.connect(_on_name_confirmed)
	add_child(name_dialog)
	graph.graph_elements_linked_to_frame_request.connect(_on_dropped_on_group)


## Ask for a name, then call then(name).
func _ask_group_name(title: String, start_text: String, then: Callable) -> void:
	name_dialog.title = title
	name_edit.text = start_text
	_after_name = then
	name_dialog.popup_centered()
	name_edit.grab_focus.call_deferred()
	name_edit.select_all.call_deferred()


func _on_name_confirmed() -> void:
	var text := name_edit.text.strip_edges().replace(CsvIO.LIST_SEPARATOR, "/")
	var then := _after_name
	_after_name = Callable()
	if text != "" and then.is_valid():
		then.call(text)


# ---------------------------------------------------------------- membership

func _group_of(node) -> String:
	return str(node.get_meta("group", ""))


func _group_nodes(group: String) -> Array:
	return _dialogue_nodes().filter(func(n): return _group_of(n) == group)


## The group's box, made when the first node joins.
func _ensure_group(group: String, color_hex := "") -> GraphFrame:
	if _frames.has(group):
		return _frames[group]
	var f := GraphFrame.new()
	f.name = "_f%d" % _next_frame
	_next_frame += 1
	f.set_meta("group", group)
	f.title = group
	f.autoshrink_enabled = true
	f.autoshrink_margin = 30
	f.tint_color_enabled = true
	_set_frame_color(f, color_hex if color_hex != "" else GROUP_COLORS[absi(group.hash()) % GROUP_COLORS.size()])
	var fold := Button.new()
	fold.text = "▾"
	fold.flat = true
	fold.focus_mode = Control.FOCUS_NONE
	fold.tooltip_text = "Collapse / expand this group"
	fold.pressed.connect(func():
		_set_collapsed(f, not f.get_meta("collapsed", false))
		_commit())
	f.get_titlebar_hbox().add_child(fold)
	f.set_meta("fold_button", fold)
	f.position_offset_changed.connect(func():  # wires follow a folded block while it's dragged
		if f.get_meta("collapsed", false):
			_stack_hidden(f))
	graph.add_child(f)
	graph.move_child(f, 0)  # boxes behind the nodes
	_frames[group] = f
	Log.d("group", "Group '%s' made (%s)" % [group, f.name])
	return f


func _set_frame_color(f: GraphFrame, hex: String) -> void:
	if not Color.html_is_valid(hex):
		hex = GROUP_COLORS[0]
	var c := Color.html(hex)
	f.set_meta("color", hex)
	f.tint_color = Color(c, 0.45)


## Put a node in a group ("" = no group). Empty groups disappear.
func _set_group(node, group: String, color_hex := "") -> void:
	var old := _group_of(node)
	if old == group:
		return
	if old != "" and _frames.has(old):
		_set_collapsed(_frames[old], false)  # a node can't leave a folded box
		_detach(node)
	node.set_meta("group", group)
	if group != "":
		var f := _ensure_group(group, color_hex)
		_set_collapsed(f, false)
		graph.attach_graph_element_to_frame(node.name, f.name)
	_remove_empty_groups()


## Take a node out of its box (a node in a folded group is already out of it).
func _detach(node) -> void:
	if graph.get_element_frame(node.name) != null:
		graph.detach_graph_element_from_frame(node.name)


func _remove_empty_groups() -> void:
	for group in _frames.keys():
		if _group_nodes(group).is_empty():
			var f: GraphFrame = _frames[group]
			_frames.erase(group)
			graph.remove_child(f)
			f.queue_free()


func _clear_groups() -> void:
	for n in _dialogue_nodes():
		if _group_of(n) != "":
			_detach(n)
			n.set_meta("group", "")
	for f in _frames.values():
		graph.remove_child(f)
		f.queue_free()
	_frames.clear()


## Ctrl+G: put the selected nodes in a group (a new one, or one you name that exists).
func _group_selected() -> void:
	var nodes := _selected_nodes()
	if nodes.is_empty():
		_set_status("Select the nodes to group first")
		return
	var start := "Group %d" % (_frames.size() + 1)
	_ask_group_name("Group %d node(s)" % nodes.size(), start, func(group: String):
		for n in nodes:
			if is_instance_valid(n):
				_set_group(n, group)
		_commit()
		_set_status("%d node(s) in group '%s'" % [nodes.size(), group]))


func _ungroup_selected() -> void:
	var nodes := _selected_nodes().filter(func(n): return _group_of(n) != "")
	for n in nodes:
		_set_group(n, "")
	if not nodes.is_empty():
		_commit()
		_set_status("%d node(s) taken out of their group" % nodes.size())


## Nodes dragged onto a group's box join it (Godot asks when they're dropped there).
func _on_dropped_on_group(elements: Array, frame: StringName) -> void:
	var f := graph.get_node_or_null(NodePath(str(frame))) as GraphFrame
	if f == null:
		return
	var count := 0
	for e in elements:
		var node = e if e is Node else graph.get_node_or_null(NodePath(str(e)))
		if node is GraphNode:
			_set_group(node, str(f.get_meta("group")))
			count += 1
	if count > 0:
		_commit()
		_set_status("%d node(s) added to '%s'" % [count, f.get_meta("group")])


## After dragging: a grouped node dropped well away from the rest of its group leaves it.
## Called when a drag ends, before the undo step is stored.
func _check_dragged_out() -> void:
	for n in _selected_nodes():
		var group := _group_of(n)
		if group == "" or not n.visible:
			continue
		var others := _group_nodes(group).filter(func(o): return not o.selected)
		if others.is_empty():
			continue  # the whole group was moved
		var r := Rect2(others[0].position_offset, others[0].size)
		for o in others:
			r = r.merge(Rect2(o.position_offset, o.size))
		if not Rect2(n.position_offset, n.size).intersects(r.grow(DRAG_OUT_MARGIN)):
			_set_group(n, "")
			_set_status("%s left group '%s'" % [n.get_id(), group])


func _on_end_node_move() -> void:
	_check_dragged_out()
	for f in _frames.values():
		if f.get_meta("collapsed", false):
			_stack_hidden(f)
	_commit()


# ------------------------------------------------------------------- collapse

## Fold a group into one small block (its nodes are hidden), or unfold it.
## The nodes keep their places: where they were is remembered relative to the box,
## so moving the folded block moves them too.
func _set_collapsed(f: GraphFrame, collapsed: bool) -> void:
	if f.get_meta("collapsed", false) == collapsed:
		return
	var group := str(f.get_meta("group"))
	var nodes := _group_nodes(group)
	var fold: Button = f.get_meta("fold_button")
	if collapsed:
		var at := f.position_offset
		f.set_meta("collapsed_at", at)
		f.autoshrink_enabled = false  # first, or the box refits around the nodes as they leave it
		for n in nodes:
			n.set_meta("expanded_pos", n.position_offset)
			n.selected = false
			n.visible = false
			_detach(n)  # otherwise Godot keeps fitting (and moving) the box around the hidden nodes
		f.position_offset = at
		f.size = COLLAPSED_SIZE
		f.title = "%s  (%d nodes)" % [group, nodes.size()]
		fold.text = "▸"
		_stack_hidden(f)
	else:
		var delta: Vector2 = f.position_offset - f.get_meta("collapsed_at", f.position_offset)
		for n in nodes:
			n.position_offset = n.get_meta("expanded_pos", n.position_offset) + delta
			n.remove_meta("expanded_pos")
			n.visible = true
			graph.attach_graph_element_to_frame(n.name, f.name)
		f.remove_meta("collapsed_at")
		f.title = group
		fold.text = "▾"
		f.autoshrink_enabled = true
	f.set_meta("collapsed", collapsed)
	Log.d("group", "Group '%s' %s" % [group, "collapsed" if collapsed else "expanded"])


## Park the hidden nodes of a folded group at the block, so their wires end there:
## a node that wires from outside lead into sits on the block's left edge, the others
## (which only lead out) on its right edge.
func _stack_hidden(f: GraphFrame) -> void:
	var members := _group_nodes(str(f.get_meta("group")))
	var inside := {}
	for n in members:
		inside[str(n.name)] = true
	var fed := {}
	for c in graph.get_connection_list():
		if inside.has(str(c["to_node"])) and not inside.has(str(c["from_node"])):
			fed[str(c["to_node"])] = true
	for n in members:
		var x := 0.0 if fed.has(str(n.name)) else COLLAPSED_SIZE.x
		n.position_offset = f.position_offset + Vector2(x, COLLAPSED_SIZE.y / 2.0)


## Where a node really is: for a node in a folded group, where it will be when unfolded.
func _node_pos(node) -> Vector2:
	if not node.has_meta("expanded_pos"):
		return node.position_offset
	var f: GraphFrame = _frames.get(_group_of(node))
	var delta := Vector2.ZERO
	if f and f.has_meta("collapsed_at"):
		delta = f.position_offset - f.get_meta("collapsed_at")
	return node.get_meta("expanded_pos") + delta


## Show a node that sits in a folded group (for Find, Problems and following wires).
func _reveal(node) -> void:
	var group := _group_of(node)
	if not node.visible and _frames.has(group):
		_set_collapsed(_frames[group], false)


# ------------------------------------------------------------- the group menu

func _frame_under_mouse() -> GraphFrame:
	var mouse := get_global_mouse_position()
	for f in _frames.values():
		if f.get_global_rect().has_point(mouse):
			return f
	return null


func _selected_frame() -> GraphFrame:
	for f in _frames.values():
		if f.selected:
			return f
	return null


func _open_group_menu(f: GraphFrame) -> void:
	_menu_frame = f
	group_menu.clear()
	var collapsed: bool = f.get_meta("collapsed", false)
	group_menu.add_separator("Group: %s" % f.get_meta("group"))
	group_menu.add_item("Rename...", GroupItem.RENAME)
	group_menu.add_submenu_node_item("Colour", group_color_menu)
	group_menu.add_item("Expand" if collapsed else "Collapse", GroupItem.COLLAPSE)
	if not collapsed:
		group_menu.add_item("Tidy inside    (select the box, Ctrl+T)", GroupItem.TIDY_INSIDE)
		group_menu.add_item("Select its nodes", GroupItem.SELECT)
	group_menu.add_separator()
	group_menu.add_item("Ungroup (keep the nodes)", GroupItem.UNGROUP)
	_popup_at_mouse(group_menu)


func _on_group_menu_item(id: int) -> void:
	var f := _menu_frame
	if f == null or not is_instance_valid(f):
		return
	var group := str(f.get_meta("group"))
	if id >= GroupItem.COLOR:
		_set_frame_color(f, GROUP_COLORS[id - GroupItem.COLOR])
		_commit()
		return
	match id:
		GroupItem.RENAME:
			_ask_group_name("Rename group", group, func(new_name: String):
				if new_name == group or _frames.has(new_name):
					_set_status("There is already a group called '%s'" % new_name)
					return
				_frames.erase(group)
				_frames[new_name] = f
				f.set_meta("group", new_name)
				for n in _group_nodes(group):
					n.set_meta("group", new_name)
				f.title = new_name if not f.get_meta("collapsed", false) else "%s  (%d nodes)" % [new_name, _group_nodes(new_name).size()]
				_commit())
		GroupItem.COLLAPSE:
			_set_collapsed(f, not f.get_meta("collapsed", false))
			_commit()
		GroupItem.TIDY_INSIDE:
			_tidy_group(f)
		GroupItem.SELECT:
			_select_all(false)
			for n in _group_nodes(group):
				n.selected = true
		GroupItem.UNGROUP:
			_set_collapsed(f, false)
			for n in _group_nodes(group):
				_set_group(n, "")
			_commit()
			_set_status("Group '%s' removed; its nodes stay" % group)


# ------------------------------------------------------------- saving / undo

## The groups' colours and folded state (for undo and copy/paste).
func _groups_data() -> Dictionary:
	var out := {}
	for group in _frames:
		var f: GraphFrame = _frames[group]
		out[group] = {"color": f.get_meta("color"), "collapsed": f.get_meta("collapsed", false)}
	return out


## After the nodes are built: fold the groups that were folded.
func _apply_groups_data(groups: Dictionary) -> void:
	for group in groups:
		if _frames.has(group):
			_set_frame_color(_frames[group], str(groups[group].get("color", "")))
			if groups[group].get("collapsed", false):
				_set_collapsed(_frames[group], true)


# ============================================================================
# Undo / redo
# After every change, a snapshot of the whole chart is stored. Undo goes back one
# snapshot and rebuilds the chart from it. Simple and reliable, and fast enough for
# dialogues with hundreds of nodes.
# ============================================================================

const MAX_UNDO_STEPS := 200
const TYPING_PAUSE := 0.6        # seconds of no typing before text edits become one undo step

# Undo/redo: a list of snapshots of the whole chart. The last one is what's on screen.
var _history: Array = []
var _redo: Array = []
var _edit_timer: Timer
var undo_button: Button
var redo_button: Button


func _snapshot() -> Dictionary:
	var names := Schema.field_names(fields)
	var nodes := []
	for node in _dialogue_nodes():
		nodes.append(_node_data(node, names))
	var wires := []
	for c in graph.get_connection_list():
		wires.append([str(c["from_node"]), c["from_port"], str(c["to_node"]), c["to_port"]])
	return {"nodes": nodes, "wires": wires, "groups": _groups_data(), "next_id": _next_id, "next_internal": _next_internal}


func _restore(snap: Dictionary) -> void:
	Log.d("undo", "Restoring snapshot: %d nodes, %d wires" % [snap["nodes"].size(), snap["wires"].size()])
	_clear_graph()
	for n in snap["nodes"]:
		_build_node(n, n["id"], n["name"])
	for w in snap["wires"]:
		graph.connect_node(w[0], w[1], w[2], w[3])
	_apply_groups_data(snap.get("groups", {}))
	_next_id = snap["next_id"]
	_next_internal = snap["next_internal"]
	graph.refresh_wires.call_deferred()


## Record the current state as an undo step (if anything changed).
func _commit() -> void:
	_edit_timer.stop()
	graph.refresh_wires.call_deferred()  # a loop wire's lane depends on every node it passes over
	var snap := _snapshot()
	if not _history.is_empty() and snap == _history[-1]:
		return
	_history.append(snap)
	if _history.size() > 1:
		_set_dirty(true)
	Log.d("undo", "Step stored (%d undo steps)" % (_history.size() - 1))
	if _history.size() > MAX_UNDO_STEPS:
		_history.pop_front()
	_redo.clear()
	_update_undo_buttons()


func _reset_history() -> void:
	graph.refresh_wires.call_deferred()
	_set_dirty(false)
	_edit_timer.stop()
	_history = [_snapshot()]
	_redo.clear()
	_update_undo_buttons()


## Typing: wait for a short pause, then store it as one step (not one step per letter).
func _on_node_edited() -> void:
	_edit_timer.start()


func _undo() -> void:
	if not _edit_timer.is_stopped():
		_commit()  # store unfinished typing first, so undo removes exactly that
	if _history.size() <= 1:
		_set_status("Nothing to undo")
		return
	Log.d("undo", "Undo (%d steps left)" % (_history.size() - 2))
	_redo.append(_history.pop_back())
	_restore(_history[-1])
	_set_dirty(true)
	_update_undo_buttons()
	_set_status("Undo")


func _redo_step() -> void:
	if _redo.is_empty():
		_set_status("Nothing to redo")
		return
	Log.d("undo", "Redo")
	var snap = _redo.pop_back()
	_history.append(snap)
	_restore(snap)
	_set_dirty(true)
	_update_undo_buttons()
	_set_status("Redo")


func _update_undo_buttons() -> void:
	undo_button.disabled = _history.size() <= 1
	redo_button.disabled = _redo.is_empty()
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
	var names := Schema.field_names(fields)
	var items := []
	for n in nodes:
		var d := _node_data(n, names)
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
		_set_status("Select nodes first")
		return
	DisplayServer.clipboard_set(JSON.stringify(_nodes_payload(nodes)))
	if cut:
		for n in nodes:
			_remove_node(n)
		_commit()
	_set_status("%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])
	Log.d("clipboard", "%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])


## Paste nodes from the clipboard. `at`: canvas position for the top-left node (null = next to the originals).
func _paste(at = null) -> void:
	var data = JSON.parse_string(DisplayServer.clipboard_get())
	if not (data is Dictionary and data.get("tag", "") == CLIPBOARD_TAG):
		_set_status("The clipboard has no nodes to paste")
		return
	_add_payload(data, at)


## Duplicate nodes right next to themselves, without touching the clipboard.
func _duplicate(nodes: Array) -> void:
	if nodes.is_empty():
		_set_status("Select nodes first")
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
	for n in _dialogue_nodes():
		taken[n.get_id()] = true
	_select_all(false)
	var new_names := {}
	for d in items:
		var id := _unique_id(str(d["id"]), taken)
		taken[id] = true
		d["pos"] = Vector2(float(d["pos"][0]), float(d["pos"][1])) + offset
		var node = _build_node(d, id)
		node.selected = true
		new_names[str(d["name"])] = node.name
	for w in data.get("wires", []):
		if new_names.has(str(w[0])) and new_names.has(str(w[2])):
			graph.connect_node(new_names[str(w[0])], int(w[1]), new_names[str(w[2])], int(w[3]))
	_commit()
	_set_status("Pasted %d node(s)" % items.size())
	Log.d("clipboard", "Pasted %d node(s), %d wire(s)" % [items.size(), data.get("wires", []).size()])


## A free id for a pasted node: n12 -> the next free nN, anything else -> name_2, name_3, ...
func _unique_id(id: String, taken: Dictionary) -> String:
	if not taken.has(id):
		return id
	if id.begins_with("n") and id.substr(1).is_valid_int():
		while taken.has("n%d" % _next_id):
			_next_id += 1
		var fresh := "n%d" % _next_id
		_next_id += 1
		return fresh
	var i := 2
	while taken.has("%s_%d" % [id, i]):
		i += 1
	return "%s_%d" % [id, i]


# ============================================================================
# Files: new, open, save
# ============================================================================

var file_dialog: FileDialog
var _dialog_mode := ""           # "open", "save" or "check"


func _on_new() -> void:
	Log.d("file", "New dialogue")
	_clear_graph()
	_current_file = ""
	lists.clear_learned()
	lists.use_folder(ValueLists.default_saves_dir())
	_reset_history()
	_set_status("New dialogue")


func _on_save() -> void:
	if _current_file == "":
		_show_file_dialog("save")
	else:
		_save_to(_current_file)


func _show_file_dialog(mode: String) -> void:
	_dialog_mode = mode
	if mode == "open":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Open dialogue CSV"
	elif mode == "check":
		file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		file_dialog.title = "Pick a dialogue to check and play"
		if _current_file != "":
			file_dialog.current_path = _current_file  # suggest the open dialogue
	elif mode == "export":
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Export clean CSV (no positions or groups)"
		if _current_file != "":
			file_dialog.current_path = _current_file.get_basename() + "_clean.csv"
	else:
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.title = "Save dialogue CSV"
	file_dialog.popup_centered_ratio(0.6)


func _on_file_selected(path: String) -> void:
	Log.d("file", "File picked (%s): %s" % [_dialog_mode, path])
	if _dialog_mode == "open":
		_load_from(path)
	elif _dialog_mode == "check":
		_run_checker(path)
	elif _dialog_mode == "export":
		if path.get_extension().to_lower() != "csv":
			path += ".csv"
		_save_to(path, true)
	else:
		if path.get_extension().to_lower() != "csv":
			path += ".csv"
		_save_to(path)
		if _after_save.is_valid() and not _dirty:  # e.g. "Save" in the unsaved-changes question
			var then := _after_save
			_after_save = Callable()
			then.call()


## Write the dialogue to `path`. With `clean` it writes a copy for the game: no x, y,
## group or group_color columns, and the open file (and its unsaved state) stays the same.
func _save_to(path: String, clean := false) -> void:
	Log.d("file", "%s to %s" % ["Exporting clean copy" if clean else "Saving", path])
	var names := Schema.field_names(fields)
	var nodes := _dialogue_nodes()

	# Check ids first: the game uses them as keys, so they must be unique.
	var id_of := {}      # internal name -> id
	var seen := {}
	for node in nodes:
		var id: String = node.get_id()
		if id == "" or seen.has(id) or id.contains(CsvIO.LIST_SEPARATOR):
			Log.warn("file", "Save blocked by id '%s'" % id)
			_set_status("Not saved: id '%s' is empty, used twice, or contains '%s'" % [id, CsvIO.LIST_SEPARATOR])
			node.selected = true
			return
		seen[id] = true
		id_of[str(node.name)] = id

	var header := PackedStringArray(["id", "type"])
	header.append_array(PackedStringArray(names))
	if not clean:
		header.append_array(PackedStringArray(["group", "group_color"]))
	header.append_array(PackedStringArray(["options", "conditions", "next"]))
	if not clean:
		header.append_array(PackedStringArray(["x", "y"]))

	# Where each exit leads, looked up once: "internal name:port" -> internal name of the target
	var target_of := {}
	for c in graph.get_connection_list():
		target_of["%s:%d" % [c["from_node"], c["from_port"]]] = str(c["to_node"])

	var rows := []
	var colour_written := {}  # a group's colour goes on its first row only, so it can't disagree
	for node in nodes:
		var row := [id_of[str(node.name)], node.get_type()]
		for f in names:
			row.append(node.get_field(f))
		if not clean:
			var group := _group_of(node)
			row.append(group)
			if group != "" and _frames.has(group) and not colour_written.has(group):
				row.append(_frames[group].get_meta("color"))
				colour_written[group] = true
			else:
				row.append("")
		var options := PackedStringArray()
		var conditions := PackedStringArray()
		var nexts := PackedStringArray()
		for port in (0 if node.outputs_hidden() else node.output_count()):  # no exits for e.g. End
			options.append(node.get_output_label(port))
			conditions.append(node.get_output_condition(port))
			nexts.append(id_of.get(target_of.get("%s:%d" % [node.name, port], ""), ""))
		row.append(CsvIO.join_list(options))      # a | inside a text is written as \|
		row.append(CsvIO.join_list(conditions))
		row.append(CsvIO.join_list(nexts))
		if not clean:
			var pos := _node_pos(node)  # (where it is when its group is unfolded)
			row.append(str(roundi(pos.x)))
			row.append(str(roundi(pos.y)))
		rows.append(row)

	var err := CsvIO.write_rows(path, header, rows)
	if err != OK:
		_set_status("Could not %s: %s" % ["export" if clean else "save", error_string(err)])
		return
	if clean:
		_set_status("Exported a clean copy (%d nodes) to %s" % [rows.size(), path.get_file()])
		return
	_current_file = path
	_set_dirty(false)
	lists.use_folder(path.get_base_dir(), true)  # keep the speaker list next to the save
	_set_status("Saved %d nodes to %s" % [rows.size(), path.get_file()])
	Log.d("file", "Saved %d rows, columns: %s" % [rows.size(), ", ".join(header)])


func _load_from(path: String) -> void:
	Log.d("file", "Opening %s" % path)
	var rows := CsvIO.read_rows(path)
	if rows.is_empty():
		_set_status("Nothing to open in %s" % path.get_file())
		return

	_clear_graph()
	lists.clear_learned()
	lists.use_folder(path.get_base_dir())  # the speaker list that belongs with this file
	var node_by_id := {}
	var highest := 0

	# 1) Recreate every node with its fields, position and options.
	#    Each row is turned into the same data undo uses, so _build_node() makes both.
	var names := Schema.field_names(fields)
	# A group's colour is written once (on its first row); older files repeat it on every
	# row. Either way the first colour found for a group name is the one used.
	var group_colors := {}
	for row in rows:
		var g := str(row.get("group", "")).strip_edges()
		var c := str(row.get("group_color", "")).strip_edges()
		if g != "" and c != "" and not group_colors.has(g):
			group_colors[g] = c
	for row in rows:
		var id: String = row.get("id", "")
		var options: PackedStringArray = CsvIO.split_list(str(row.get("options", "")))
		var conditions: PackedStringArray = CsvIO.split_list(str(row.get("conditions", "")))
		var nexts: PackedStringArray = CsvIO.split_list(str(row.get("next", "")))
		var data := {
			"pos": Vector2(float(row.get("x", "0")), float(row.get("y", "0"))),
			"type": str(row.get("type", "")), "fields": {}, "options": [], "conditions": [],
			"group": str(row.get("group", "")).strip_edges(),
			"group_color": group_colors.get(str(row.get("group", "")).strip_edges(), ""),
		}
		for f in names:  # columns that aren't in the schema are ignored
			if row.has(f):
				data["fields"][f] = row[f]
				lists.learn(f, row[f])  # so combo fields suggest names used in this file
		for port in maxi(options.size(), maxi(conditions.size(), nexts.size())):
			data["options"].append(options[port] if port < options.size() else "")
			data["conditions"].append(conditions[port] if port < conditions.size() else "")
		var node = _build_node(data, id)
		if node.get_type() == "" and node.type_from_rules() != "":
			node.set_type(node.type_from_rules())  # e.g. an Auto node with "end" in its id becomes End
		node_by_id[id] = node
		if id.begins_with("n") and id.substr(1).is_valid_int():
			highest = maxi(highest, id.substr(1).to_int())
	_next_id = highest + 1

	# 2) Draw the wires using the "next" column.
	var missing := 0
	for row in rows:
		var from_node = node_by_id[row.get("id", "")]
		var nexts: PackedStringArray = CsvIO.split_list(str(row.get("next", "")))
		for port in nexts.size():
			var target := nexts[port].strip_edges()
			if target == "":
				continue
			if node_by_id.has(target) and node_by_id[target].input_hidden():
				Log.warn("file", "'%s' leads into '%s', which can't have anything leading into it (its type hides input); wire skipped" % [row.get("id", ""), target])
			elif node_by_id.has(target):
				graph.connect_node(from_node.name, port, node_by_id[target].name, 0)
			else:
				missing += 1
				Log.warn("file", "Node '%s' points to unknown id '%s'" % [row.get("id", ""), target])

	# A file without positions (e.g. a clean export): lay it out instead of stacking it at 0,0.
	var placed := not rows.is_empty() and rows[0].has("x") and rows[0].has("y")
	if not placed:
		var targets := tidy_positions(_dialogue_nodes())
		for item in targets:
			item.position_offset = targets[item]

	_current_file = path
	_reset_history()
	var msg := "Opened %s (%d nodes)" % [path.get_file(), rows.size()]
	if not placed:
		msg += ", no positions in the file so it was tidied"
	if missing > 0:
		msg += ", %d links point to ids that don't exist" % missing
	_set_status(msg)
	Log.d("file", msg)
	Log.d("file", "Columns in file: %s" % ", ".join(PackedStringArray(rows[0].keys())))


# ============================================================================
# Unsaved changes: the * in the title, and asking before they are lost
# ============================================================================

var save_button: Button
var unsaved_dialog: ConfirmationDialog
var _dirty := false                  # unsaved changes since the last save/open/new
var _after_unsaved := Callable()     # what to do after the unsaved-changes question
var _after_save := Callable()        # what to do after a Save-as dialog finishes


func _set_dirty(value: bool) -> void:
	_dirty = value
	if save_button:
		save_button.text = "Save *" if _dirty else "Save"
	var file_name := _current_file.get_file() if _current_file != "" else "Untitled"
	get_window().title = "%s%s - BranchWriter" % [file_name, " *" if _dirty else ""]


## Run `then` right away if everything is saved; otherwise ask Save / Don't save / Cancel first.
func _confirm_unsaved(then: Callable) -> void:
	if not _edit_timer.is_stopped():
		_commit()  # count typing that hasn't become an undo step yet
	if not _dirty:
		then.call()
		return
	_after_unsaved = then
	var file_name := _current_file.get_file() if _current_file != "" else "This dialogue"
	unsaved_dialog.dialog_text = "%s has unsaved changes.\nSave them first?" % file_name
	Log.d("file", "Asking about unsaved changes")
	unsaved_dialog.popup_centered()


func _on_unsaved_save() -> void:
	var then := _after_unsaved
	_after_unsaved = Callable()
	if _current_file == "":
		_after_save = then  # continue once the Save-as dialog has saved
		_show_file_dialog("save")
	else:
		_save_to(_current_file)
		if not _dirty and then.is_valid():
			then.call()


func _on_unsaved_custom_action(action: StringName) -> void:
	if action != "discard":
		return
	unsaved_dialog.hide()
	Log.d("file", "Unsaved changes discarded")
	var then := _after_unsaved
	_after_unsaved = Callable()
	if then.is_valid():
		then.call()


## Closing the window: ask first if there are unsaved changes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_confirm_unsaved(func(): get_tree().quit())


# ============================================================================
# Help: Controls, README and About
# ============================================================================

const README_URL := "https://github.com/SirB1rdy/BranchWriter#readme"
var help_dialog: AcceptDialog    # Help > About
var controls_dialog: AcceptDialog  # Help > Controls


## Help > Controls: a two-column table (what you want to do | how).
const CONTROLS := [
	["Canvas", ""],
	["Canvas menu", "Right-click empty canvas"],
	["New node at the mouse", "Space or N"],
	["New connected node", "Drag a wire onto empty canvas"],
	["Pan", "Middle-mouse drag, or scroll"],
	["Zoom", "Ctrl+scroll, Ctrl+= / Ctrl+-, Ctrl+0 to reset"],
	["Tidy layout", "Ctrl+T or the Tidy button"],
	["Focus", "F: zoom to the selected nodes (or the whole chart)"],
	["List the problems", "Tools > Show problems; click one (or use the arrow keys) to jump to its node"],
	["Check and play a dialogue", "Tools > Check and play a dialogue (needs Python 3)"],
	["Nodes", ""],
	["Node menu (type, duplicate, copy, cut, delete)", "Right-click a node (not inside a text box)"],
	["Select", "Click a node; Ctrl+click to add"],
	["Box select", "Left-drag on empty canvas"],
	["Select all", "Ctrl+A"],
	["Find a node", "Ctrl+F: by id, speaker, text or option. Enter = next, Shift+Enter = previous, Esc closes"],
	["Copy / cut / paste", "Ctrl+C / Ctrl+X / Ctrl+V"],
	["Duplicate", "Ctrl+D"],
	["Delete selected", "Delete"],
	["Delete one node", "Ctrl+right-click it"],
	["Groups", ""],
	["Group the selected nodes", "Ctrl+G (Node menu, or right-click a node)"],
	["Add to / take out of a group", "Drag a node onto a group's box / drag it away from the group"],
	["Take selected nodes out", "Ctrl+Shift+G"],
	["Collapse / expand a group", "The ▾ button on its box, or right-click the box"],
	["Rename, colour, ungroup", "Right-click the group's box"],
	["Tidy inside one group", "Select its box (click the title), then Ctrl+T"],
	["Wires", ""],
	["Connect", "Drag from an output dot to an input dot"],
	["Disconnect", "Drag a wire off its input dot"],
	["Follow a long wire", "Hover it to light it up; click it to jump to its other end (from the selected node to the other one)"],
	["Tidy style", "View > Tidy style: compact, or spacious and easier to read"],
	["See a node's wires", "Select the node: its wires light up"],
	["Files and undo", ""],
	["New / Open", "Ctrl+N / Ctrl+O"],
	["Save / Save as", "Ctrl+S / Ctrl+Shift+S"],
	["Undo / redo", "Ctrl+Z / Ctrl+Shift+Z (in a text box: that text only)"],
	["Quit", "Ctrl+Q"],
]


func _build_controls_dialog() -> void:
	controls_dialog = AcceptDialog.new()
	controls_dialog.title = "Controls"
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(620, 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	controls_dialog.add_child(scroll)
	for row in CONTROLS:
		var what := Label.new()
		var how := Label.new()
		what.text = row[0]
		how.text = row[1]
		how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		how.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if row[1] == "":  # section header
			what.add_theme_color_override("font_color", Color(0.65, 0.75, 1.0))
		else:
			what.modulate = Color(1, 1, 1, 0.75)
		grid.add_child(what)
		grid.add_child(how)
	add_child(controls_dialog)


## Help > Open README: the README next to the .exe in your default app, or the GitHub page.
func _open_readme() -> void:
	var path := _app_dir().path_join("README.md")
	if FileAccess.file_exists(path):
		OS.shell_open(path)
	else:
		OS.shell_open(README_URL)
	Log.d("help", "Opening README: %s" % (path if FileAccess.file_exists(path) else README_URL))


## The folder BranchWriter runs from: next to the .exe, or the project folder in Godot.
func _app_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://")
	return OS.get_executable_path().get_base_dir()


# ============================================================================
# Tools: check and play a dialogue with the Python checker
# ============================================================================

const CHECKER_SCRIPT := "tools/dialogue_demo.py"  # next to the .exe (or in the project folder)


## Tools > Check and play a dialogue: save first if needed (the checker reads the file), then pick a CSV.
func _start_checker() -> void:
	# deferred: after "Save" in the unsaved question, a Save-as dialog may only just be closing
	_confirm_unsaved(func(): _show_file_dialog.call_deferred("check"))


## Run tools/dialogue_demo.py on a CSV in its own console window.
## Done with a small .bat file, so the window stays open, finds Python as "py" or
## "python", and explains what to do if Python isn't installed.
func _run_checker(csv_path: String) -> void:
	var script_path := _app_dir().path_join(CHECKER_SCRIPT)
	if not FileAccess.file_exists(script_path):
		_set_status("Can't find %s next to BranchWriter" % CHECKER_SCRIPT)
		Log.warn("checker", "Missing %s" % script_path)
		return
	if OS.get_name() != "Windows":
		_set_status("Run it in a terminal: python3 \"%s\" \"%s\"" % [script_path, csv_path])
		return
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	var bat := OS.get_user_data_dir().path_join("run_checker.bat")
	var f := FileAccess.open(bat, FileAccess.WRITE)
	if f == null:
		_set_status("Could not start the checker (%s)" % error_string(FileAccess.get_open_error()))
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
		_set_status("Could not start the checker (%s)" % error_string(err))
		return
	_set_status("Checking %s in a new window" % csv_path.get_file())
	Log.d("checker", "Started %s on %s" % [script_path, csv_path])


# ============================================================================
# Problems list: the Python checker's problems, click one to jump to its node
# ============================================================================

var problems_panel: PanelContainer
var problems_title: Label
var problems_list: ItemList


func _build_problems_panel(canvas: Control) -> void:
	problems_panel = PanelContainer.new()
	problems_panel.visible = false
	problems_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	problems_panel.offset_left = -470
	problems_panel.offset_right = -12
	problems_panel.offset_top = 60  # under the Find bar
	var box := VBoxContainer.new()
	problems_panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	problems_title = Label.new()
	problems_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(problems_title)
	var again := Button.new()
	again.text = "Check again"
	again.tooltip_text = "Save and check the dialogue again"
	again.focus_mode = Control.FOCUS_NONE
	again.pressed.connect(_start_problems)
	head.add_child(again)
	var close := Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): problems_panel.visible = false)
	head.add_child(close)
	problems_list = ItemList.new()
	problems_list.custom_minimum_size = Vector2(0, 260)
	problems_list.item_selected.connect(_on_problem_selected)
	box.add_child(problems_list)
	canvas.add_child(problems_panel)


## Tools > Show problems: the checker reads the saved file, so save first.
func _start_problems() -> void:
	_confirm_unsaved(func():
		if _current_file == "":
			_set_status("Save the dialogue first, then show its problems")
		else:
			_show_problems.call_deferred())


func _show_problems() -> void:
	var script_path := _app_dir().path_join(CHECKER_SCRIPT)
	if not FileAccess.file_exists(script_path):
		_set_status("Can't find %s next to BranchWriter" % CHECKER_SCRIPT)
		return
	var output := []
	var code := -1
	for python in ["py", "python", "python3"]:  # whichever is installed
		output = []
		code = OS.execute(python, [script_path, _current_file, "--json"], output)
		if code == 0:
			break
	var data = JSON.parse_string(output[0] if code == 0 and not output.is_empty() else "")
	if not data is Dictionary:
		_set_status("Couldn't run the checker: Python 3 is needed (python.org)")
		Log.warn("problems", "Checker failed (exit code %d): %s" % [code, output])
		return
	problems_list.clear()
	for p in data.get("problems", []):
		var node_id := str(p.get("node", ""))
		var text := ("%s: %s" % [node_id, p.get("message", "")]) if node_id != "" else str(p.get("message", ""))
		var i := problems_list.add_item(text)
		problems_list.set_item_metadata(i, node_id)
		problems_list.set_item_tooltip(i, text)
	var count := problems_list.item_count
	problems_title.text = "Problems in %s: %d" % [_current_file.get_file(), count]
	if count == 0:
		problems_list.add_item("No problems found")
		problems_list.set_item_disabled(0, true)
	problems_panel.visible = true
	if count > 0:
		problems_list.grab_focus()  # the arrow keys walk through the list
	_set_status("%d problem(s) found" % count)


func _on_problem_selected(index: int) -> void:
	var node_id := str(problems_list.get_item_metadata(index))
	for n in _dialogue_nodes():
		if n.get_id() == node_id:
			_jump_to_node(n, true)
			return
	if node_id != "":
		_set_status("There is no node '%s' (any more)" % node_id)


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
func _show_welcome_once() -> void:
	if get_setting("welcome_shown", false):
		return
	set_setting("welcome_shown", true)
	Log.d("start", "First launch: showing the welcome")
	_show_welcome()


func _show_welcome() -> void:
	if welcome_dialog == null:
		welcome_dialog = ConfirmationDialog.new()
		welcome_dialog.title = "Welcome to BranchWriter"
		welcome_dialog.ok_button_text = "Open the example"
		welcome_dialog.cancel_button_text = "Start blank"
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.text = WELCOME_TEXT
		text.fit_content = true
		text.custom_minimum_size = Vector2(560, 0)
		welcome_dialog.add_child(text)
		welcome_dialog.confirmed.connect(_open_example)
		welcome_dialog.canceled.connect(_on_new)  # also when the window is closed with X
		add_child(welcome_dialog)
	welcome_dialog.popup_centered()


func _open_example() -> void:
	var path := _app_dir().path_join(EXAMPLE_FILE)
	if FileAccess.file_exists(path):
		_load_from(path)
	else:
		_on_new()
		_set_status("Can't find %s next to BranchWriter" % EXAMPLE_FILE)
