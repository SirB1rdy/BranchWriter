extends Control
class_name BWEditor
## The editor window: the top bar (menus, undo/redo), the flowchart canvas and the status bar.
## Everything is built in code. This file starts the editor, puts the window together and
## passes on the keys and clicks; the work is done in its parts. What belongs to one file (its
## chart, name and undo steps) is in dialogue.gd; `dialogue` is the open one. Each part has its
## own file and reaches back here through its `ed` variable:
##   canvas.gd       canvas       what's under the mouse, right-clicking, zoom, grid, sharp text
##   nodes.gd        nodes        the nodes and wires: adding, removing, types; a node as data
##   clipboard.gd    clipboard    copy, cut, paste and duplicate
##   appearance.gd   appearance   switching themes, and the interface size
##   status_bar.gd   status_bar   messages, and the counts on the right
##   groups.gd       grouping     boxes around nodes (Ctrl+G), folding, resizing
##   lock.gd         locks        locked nodes stay put (Ctrl+L)
##   tidy.gd         tidying      Tidy (Ctrl+T), using auto_layout.gd
##   wire_follow.gd  wire_follow  lit-up wires, clicking a wire, F to focus, Find and replace
##   window_place.gd window_place where the window was, how big, and whether it was maximized
##   files.gd        files        new, open, save, Export clean, JSON, unsaved changes
##   help_tools.gd   help_tools   Help, Preview dialogue, the Problems window, the welcome
##   checks.gd       checks       problems and variables, checked in the editor; problem marks
##   variables.gd    variables    the Variables window
##   panels.gd       panels       docking, moving and resizing the windows (each is a dock_window.gd)
##   windows.gd      windows      the Windows menu, and the Groups window
##   lod.gd          lod          level of detail: full nodes near the view, light ones further away
##   preferences.gd  preferences  Edit > Preferences (Ctrl+,): the settings, over the whole window
##   shortcuts.gd    shortcuts    every action with its key in one list (changeable in Preferences)
##   menus.gd        menus        the menu bar, and the right-click menus of the canvas and a node
##   command_search.gd command_search  Shift+: search for an action and run it
## The windows that ask or show something are made in dialogs.gd.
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
var node_types := {}  # from node_types.json: type name -> {color, hide}
var schema_path := ""  # which node_types.json is used (shown in Help > About)

var dialogue: BWDialogue  # the open dialogue: its chart, file and undo steps (dialogue.gd)
var graph: WireGraph:     # its canvas, for short
	get: return dialogue.graph
var minimap: Control

# The parts of the editor (see the top of this file).
var canvas: BWCanvas
var nodes: BWNodes
var clipboard: BWClipboard
var appearance: BWAppearance
var status_bar: BWStatusBar
var window_place: BWWindowPlace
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
var menus: BWMenus


func _ready() -> void:
	Log.d("start", "Editor starting (Godot %s)" % Engine.get_version_info()["string"])
	var schema := Schema.load_schema()
	fields = schema["fields"]
	node_color = schema["node_color"]
	color_rules = schema["color_rules"]
	node_types = schema["node_types"]
	schema_path = schema["path"]
	canvas = _add_part(BWCanvas.new())
	nodes = _add_part(BWNodes.new())
	clipboard = _add_part(BWClipboard.new())
	appearance = _add_part(BWAppearance.new())
	status_bar = _add_part(BWStatusBar.new())
	window_place = _add_part(BWWindowPlace.new())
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
	shortcuts.setup()  # (before the menus: they're made from its list)
	command_search = _add_part(BWCommandSearch.new())
	menus = _add_part(BWMenus.new())
	appearance.start()
	_build_ui()
	minimap.visible = get_setting("show_minimap", minimap.visible)  # (remembered: View menu, Preferences)
	canvas.restyle()
	get_tree().set_auto_accept_quit(false)  # ask about unsaved changes before closing
	_set_window_icon()
	# Resizable window: the layout fills it (no scaling, just more or less canvas).
	get_window().min_size = Vector2i(900, 500)
	window_place.restore()
	dialogue.reset_history()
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
# The window: top bar, canvas and status bar
# ============================================================================

var _root: VBoxContainer  # the bars and the canvas
var undo_button: Button
var redo_button: Button
var file_label: Label     # top bar, right: the file's name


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
	menus.build(bar)
	help_tools.build_about_dialog()
	preferences.build()
	command_search.build()
	bar.add_child(VSeparator.new())
	# Only undo and redo are buttons; Add node, Save and Tidy are in the menus and on keys.
	undo_button = _add_icon_button(bar, ICON_UNDO, "Undo (Ctrl+Z)", func(): dialogue.undo())
	redo_button = _add_icon_button(bar, ICON_REDO, "Redo (Ctrl+Shift+Z)", func(): dialogue.redo_step())
	file_label = Label.new()  # the file's name on the right ("*" = unsaved changes); files.set_dirty()
	file_label.theme_type_variation = "BWBarText"
	file_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	file_label.clip_text = true
	file_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	file_label.custom_minimum_size = Vector2(80, 0)
	file_label.text = "Untitled"
	bar.add_child(file_label)

	dialogue = _make_dialogue()
	# The canvas sits in a holder (`view`) so our own minimap and the Find bar can float over
	# its corners. The view itself sits in `middle`, which also holds the panels: docked ones
	# in a sidebar left or right of the view (panels.gd makes the view narrower for them).
	var middle := Control.new()
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle.clip_contents = true
	root.add_child(middle)
	status_bar.build(root)
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.add_child(view)
	graph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.add_child(graph)
	minimap = Minimap.new(graph)
	minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -16 - Minimap.WIDTH
	minimap.offset_top = -176
	minimap.offset_right = -16
	minimap.offset_bottom = -16
	view.add_child(minimap)
	wire_follow.build_find_bar(view)
	panels.setup(middle, view)  # Variables and Problems can be moved, resized and docked (panels.gd)
	DialogueNode.measure_rows(graph, fields, dialogue.lists, node_types)  # for light nodes (see dialogue_node.gd)
	help_tools.build_problems_window()
	variables.build_window()
	help_tools.build_controls_window()
	windows.build_groups_window()
	canvas.hide_scrollbars()
	grouping.build_group_ui()
	wire_follow.build_wire_menu()
	files.build_dialogs()


## A new, empty dialogue, with its chart connected to the editor.
func _make_dialogue() -> BWDialogue:
	var d := BWDialogue.new(self)
	add_child(d)
	var g := d.graph
	g.connection_request.connect(nodes.on_connection_request)
	g.disconnection_request.connect(nodes.on_disconnection_request)
	g.delete_nodes_request.connect(nodes.on_delete_request)
	g.connection_to_empty.connect(nodes.on_connection_to_empty)
	g.connection_from_empty.connect(nodes.on_connection_from_empty)
	g.gui_input.connect(canvas.on_gui_input)
	# Only when something changes (never every frame): selecting, and see status_bar.queue_counts().
	g.node_selected.connect(func(_n: Node): status_bar.queue_counts())
	g.node_deselected.connect(func(_n: Node): status_bar.queue_counts())
	g.end_node_move.connect(grouping.on_end_node_move)   # dragging is an undo step (see groups.gd)
	g.graph_elements_linked_to_frame_request.connect(grouping.on_dropped_on_group)
	wire_follow.setup_wire_highlight(g)
	return d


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


func update_undo_buttons() -> void:
	undo_button.disabled = dialogue.history.size() <= 1
	redo_button.disabled = dialogue.redo.is_empty()


## A message in the status bar (and in Preferences, when that's open).
func set_status(text: String) -> void:
	status_bar.message.text = text
	preferences.show_message(text)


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
		canvas.handle_right_click(event)
	elif event is InputEventMouseButton and event.ctrl_pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and canvas.mouse_over():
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


func _is_typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is TextEdit
