extends Control
class_name BWMenus
## The menus: the menu bar (File, Edit, View, Node, Tools, Help) and the right-click menus of
## the canvas and of a node. Actions that can have a key come from the list in shortcuts.gd (name,
## key and what they do), so here you only see where they stand; what's only in a menu is
## written out here. The Windows menu is in windows.gd, a group's menu in groups.gd and a
## wire's in wire_follow.gd.
##
## Each item carries what it needs as metadata: [what it does, its action id for the key,
## whether it's ticked]. Keys, ticks and disabled items are brought up to date in _sync(), each
## time a menu opens and after each click.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Log = preload("res://scripts/debug_log.gd")
const TIDY_STYLES := {"compact": "Compact: close together", "spacious": "Spacious: more room, easier to read"}

var ed: BWEditor
var canvas_menu: PopupMenu  # right-click on empty canvas
var node_menu: PopupMenu    # right-click on a node
var toggles := {}           # id -> [name, tooltip, setting, is it on, apply it] (View menu and Preferences)
var _check                  # a local check from the Tools menu, kept until it is done


func build(bar: Control) -> void:
	toggles = {
		"grid": ["Show grid", "", "show_grid",
			func(): return ed.graph.show_grid,
			func(on: bool): ed.graph.show_grid = on],
		"snap": ["Snap to grid", "", "snap_to_grid",
			func(): return ed.graph.snapping_enabled,
			func(on: bool): ed.graph.snapping_enabled = on],
		"minimap": ["Show minimap", "", "show_minimap",
			func(): return ed.minimap.visible,
			func(on: bool): ed.minimap.visible = on],
		"loops": ["Loop wires around nodes", "Draw wires that go back (e.g. to a hub) around the nodes in between, instead of straight through them.", "loops_over",
			func(): return ed.graph.loops_over,
			func(on: bool):
				ed.graph.loops_over = on
				ed.graph.refresh_wires()],
		"lock_drag": ["Locked nodes can't be dragged", "On: a locked node (and a group box with a locked node) stays put when you drag. Off: you can still drag them; Tidy leaves them alone either way.", "lock_stops_drag",
			func(): return ed.get_setting("lock_stops_drag", true),
			func(_on: bool):
				for n in ed.nodes.all():
					ed.locks.set_locked(n, ed.locks.is_locked(n))],  # applies the setting to every node and box
		"problem_marks": ["Show problems on nodes", "Mark nodes that have a problem (dead end, can't be reached, bad condition...) while you work. Hover the mark for the list.", "problem_marks",
			func(): return ed.checks.marks_on(),
			func(_on: bool): ed.checks.refresh_marks()],
		"tidy_inside": ["Also tidy inside each group", "Off: Tidy moves each group as a whole and keeps how you arranged its inside. On: it tidies the inside of every open group first.", "tidy_inside_groups",
			func(): return ed.get_setting("tidy_inside_groups", false),
			func(on: bool): ed.set_status("Tidy %s the inside of each group (press Ctrl+T to tidy)" % ("also tidies" if on else "keeps"))],
		"jump_far": ["Jump over long distances", "", "jump_far",  # (only in Preferences)
			func(): return ed.wire_follow.jump_far(),
			func(_on: bool): pass],
	}
	var menubar := MenuBar.new()
	menubar.flat = true
	bar.add_child(menubar)
	# The menus only *show* the keys. The keys themselves are handled in the editor's _input() /
	# _unhandled_key_input() through shortcuts.gd, which skips text boxes (so e.g. Ctrl+D while
	# typing doesn't duplicate nodes).
	menubar.set_process_shortcut_input.call_deferred(false)
	_file_menu(_bar_menu(menubar, "File"))
	_edit_menu(_bar_menu(menubar, "Edit"))
	_view_menu(_bar_menu(menubar, "View"))
	_node_bar_menu(_bar_menu(menubar, "Node"))
	_tools_menu(_bar_menu(menubar, "Tools"))
	ed.windows.build_menu(menubar)  # Windows: Variables, Problems, Groups, Controls (windows.gd)
	_help_menu(_bar_menu(menubar, "Help"))

	canvas_menu = _new_menu()
	add_child(canvas_menu)
	node_menu = _new_menu()
	node_menu.hide_on_checkable_item_selection = false  # pick a type and see it, like the Windows menu
	add_child(node_menu)


# ============================================================================
# What's in each menu
# ============================================================================

func _file_menu(m: PopupMenu) -> void:
	_actions(m, ["file.new", "file.open", "", "file.save", "file.save_as"])
	var export := _submenu(m, "Export")  # copies of the dialogue; the open file stays as it is
	_item(export, "Clean CSV (for the game)...", func(): ed.files.show_file_dialog("export"),
		"The dialogue only: without the layout, groups and locks.")
	_item(export, "Clean JSON (for the game)...", func(): ed.files.show_file_dialog("json_export"),
		"The dialogue as JSON, for engines other than Godot.")
	_item(export, "Full JSON (with layout, groups and locks)...", func(): ed.files.show_file_dialog("json_export_full"),
		"Everything the CSV holds, as JSON. Import JSON opens it exactly as it was.")
	_item(m, "Import JSON...", func(): ed.files.confirm_unsaved(func(): ed.files.show_file_dialog("json_import")),
		"Open a dialogue JSON (from File > Export, clean or full); it asks where to save it as a CSV.")
	_actions(m, ["", "file.quit"])


func _edit_menu(m: PopupMenu) -> void:
	_actions(m, ["edit.undo", "edit.redo", "", "edit.cut", "edit.copy"])
	_item(m, "Paste", func(): ed.clipboard.paste(), "", "edit.paste")  # next to the originals (the key: at the mouse)
	_actions(m, ["edit.duplicate", "", "edit.find", "edit.replace", "", "edit.select_all", "edit.delete",
		"", "edit.commands", "edit.preferences"])


func _view_menu(m: PopupMenu) -> void:
	_actions(m, ["view.tidy", "", "view.zoom_in", "view.zoom_out", "view.zoom_reset", ""])
	for id in ["grid", "snap", "minimap", "loops", "lock_drag"]:
		_toggle(m, id)
	m.add_separator()
	_toggle(m, "problem_marks")
	m.add_separator()
	var styles := _submenu(m, "Tidy style")
	for style in TIDY_STYLES:
		_radio(styles, TIDY_STYLES[style], set_tidy_style.bind(style), func(): return style == ed.get_setting("tidy_style", "spacious"))
	styles.add_separator()
	_toggle(styles, "tidy_inside")
	var themes := _submenu(m, "Theme")
	_fill_themes(themes)
	themes.about_to_popup.connect(func():  # (theme files may have been added to the folder)
		BWTheme.scan()
		_fill_themes(themes))


## The themes (built-in, then yours), then what you can do with their files.
func _fill_themes(m: PopupMenu) -> void:
	m.clear()
	for theme_name in BWTheme.names():
		_radio(m, theme_name, ed.appearance.apply_theme.bind(theme_name), func(): return theme_name == BWTheme.theme_name)
	m.add_separator()
	_item(m, "Reload theme", ed.appearance.reload_theme, "Read the theme files again and apply the one in use: after you changed its file")
	_item(m, "Duplicate current theme", ed.appearance.duplicate_theme, "Save the whole theme in use as a new file in the themes folder, to change and pick")
	_item(m, "Open themes folder", ed.appearance.open_themes_folder, "Put theme .json files here (or drop one on the window) and pick it from this menu")
	_sync(m)


func _node_bar_menu(m: PopupMenu) -> void:
	_actions(m, ["node.add"])
	var types := _submenu(m, "Set type of selected")
	var names := _type_names()
	for type in names:
		_item(types, names[type], _set_type_of_selected.bind(type))
	_actions(m, ["", "node.group", "node.ungroup", "node.lock", "", "edit.delete"])


func _tools_menu(m: PopupMenu) -> void:
	_item(m, "Preview dialogue...", func(): ed.help_tools.start_checker())
	if not OS.is_debug_build():
		return
	# Developer tools, not part of the repo: only offered when their file exists locally.
	for c in [["Tidy check: old vs new (debug)", "tidy_check", []], ["Group check (debug)", "group_check", []],
			["Feature check: quick (debug)", "feature_check", [false]],
			["Feature check: full, before a release (debug)", "feature_check", [true]]]:
		var path := "res://scripts/%s.gd" % c[1]
		if FileAccess.file_exists(path):
			if m.item_count == 1:
				m.add_separator()
			_item(m, c[0], func(): ed.files.confirm_unsaved(func():
				_check = load(path).new()
				_check.callv("run", [ed] + c[2])))


func _help_menu(m: PopupMenu) -> void:
	# a page in Preferences; Windows > Controls is the dockable window
	_item(m, "Controls...", func(): ed.preferences.open("Controls"), "Every mouse action and shortcut")
	_item(m, "Open README", func(): ed.help_tools.open_readme())
	_item(m, "Welcome...", func(): ed.files.confirm_unsaved(ed.help_tools.show_welcome))  # "Open the example" replaces what's open
	_item(m, "About", func(): ed.help_tools.show_about())


## Right-click on empty canvas.
func open_canvas_menu() -> void:
	var pos := ed.canvas.mouse_pos()
	Log.d("menu", "Opening right-click menu at canvas %s" % pos)
	canvas_menu.clear()
	_item(canvas_menu, "Add node here", ed.nodes.user_add.bind(pos), "", "node.add")
	_item(canvas_menu, "Paste here", ed.clipboard.paste.bind(pos), "", "edit.paste")
	_actions(canvas_menu, ["", "view.tidy", "edit.select_all", "edit.delete"])
	canvas_menu.set_item_disabled(-1, ed.nodes.selected().is_empty())
	_sync(canvas_menu)
	ed.canvas.popup_at_mouse(canvas_menu)


## Right-click on a node: pick its type, duplicate/copy/cut, group, lock or delete it.
func open_node_menu(node) -> void:
	var m := node_menu
	m.clear()
	m.add_separator("Type of %s" % node.get_id())
	var names := _type_names()
	for type in names:
		_radio(m, names[type], _set_type.bind(node, type), func(): return is_instance_valid(node) and node.get_type() == type)
	m.add_separator()
	# the whole selection if this node is part of it, otherwise just this node
	var targets := func() -> Array: return ed.nodes.selected() if node.selected else [node]
	_item(m, "Duplicate", func(): ed.clipboard.duplicate_nodes(targets.call()), "", "edit.duplicate")
	_item(m, "Copy", func(): ed.clipboard.copy(targets.call()), "", "edit.copy")
	_item(m, "Cut", func(): ed.clipboard.copy(targets.call(), true), "", "edit.cut")
	m.add_separator()
	_item(m, "Group selected...", _group_with.bind(node), "", "node.group")
	var group := ed.grouping.group_of(node)
	if group != "":
		_item(m, "Remove from group '%s'" % group, func():
			ed.grouping.set_group(node, "")
			ed.dialogue.commit())
	_item(m, "Unlock" if ed.locks.is_locked(node) else "Lock (Tidy leaves it alone)",
		func(): _lock(targets.call(), not ed.locks.is_locked(node)), "", "node.lock")
	m.add_separator()
	_item(m, "Delete node", ed.nodes.delete.bind(node))
	_sync(m)
	Log.d("menu", "Opening node menu for %s (type '%s')" % [node.get_id(), node.get_type()])
	ed.canvas.popup_at_mouse(m)


# ============================================================================
# What the items do that isn't an action of its own elsewhere
# ============================================================================

func toggle(id: String) -> void:
	var t: Array = toggles[id]
	var on: bool = not t[3].call()
	ed.set_setting(t[2], on)
	t[4].call(on)


func toggle_on(id: String) -> bool:
	return toggles[id][3].call()


func set_tidy_style(style: String) -> void:
	ed.set_setting("tidy_style", style)
	ed.set_status("Tidy style: %s (press Ctrl+T to tidy)" % style)


## The node types as the menus call them: type -> name ("" is Auto).
func _type_names() -> Dictionary:
	var names := {"": "Auto (colour by id / options)"}
	for t in ed.node_types:
		names[t] = t
	return names


func _set_type_of_selected(type: String) -> void:
	var nodes := ed.nodes.selected()
	if nodes.is_empty():
		ed.set_status("Select nodes first")
		return
	for node in nodes:
		ed.nodes.apply_type(node, type)
	ed.dialogue.commit()
	ed.set_status("%d node(s) are now %s" % [nodes.size(), type if type != "" else "Auto"])


func _set_type(node, type: String) -> void:
	ed.nodes.apply_type(node, type)
	ed.dialogue.commit()
	ed.set_status("%s is now %s" % [node.get_id(), type if type != "" else "Auto"])


func _group_with(node) -> void:
	if not node.selected:
		ed.nodes.select_all(false)
		node.selected = true
	ed.grouping.group_selected()


func _lock(nodes: Array, lock: bool) -> void:
	for n in nodes:
		ed.locks.set_locked(n, lock)
	ed.dialogue.commit()
	ed.set_status("%s %d node(s)" % ["Locked" if lock else "Unlocked", nodes.size()])


# ============================================================================
# Making menus and items
# ============================================================================

func _new_menu() -> PopupMenu:
	var m := PopupMenu.new()
	m.index_pressed.connect(func(i: int):
		Log.d("menu", "Picked: %s" % m.get_item_text(i))
		m.get_item_metadata(i)[0].call()
		_sync(m))
	return m


## A menu of the menu bar: its name is the title. Like the Windows menu, clicking a tick box or
## radio item keeps it open, so you can change several (click outside or press Esc to close).
func _bar_menu(menubar: MenuBar, title: String) -> PopupMenu:
	var m := _new_menu()
	m.name = title
	m.hide_on_checkable_item_selection = false
	m.about_to_popup.connect(_sync.bind(m))
	menubar.add_child(m)
	return m


func _submenu(parent: PopupMenu, title: String) -> PopupMenu:
	var m := _new_menu()
	m.hide_on_checkable_item_selection = false
	parent.add_submenu_node_item(title, m)
	return m


## Actions from shortcuts.gd by their id; "" is a line between them.
func _actions(m: PopupMenu, ids: Array) -> void:
	for id in ids:
		if id == "":
			m.add_separator()
		else:
			_item(m, ed.shortcuts.label(id), ed.shortcuts.run.bind(id), "", id)


## `key_of`: the action whose key it shows.
func _item(m: PopupMenu, text: String, what: Callable, tip := "", key_of := "") -> void:
	m.add_item(text)
	m.set_item_tooltip(-1, tip)
	m.set_item_metadata(-1, [what, key_of, Callable()])


func _toggle(m: PopupMenu, id: String) -> void:
	m.add_check_item(toggles[id][0])
	m.set_item_tooltip(-1, toggles[id][1])
	m.set_item_metadata(-1, [toggle.bind(id), "", toggles[id][3]])


func _radio(m: PopupMenu, text: String, what: Callable, is_on: Callable) -> void:
	m.add_radio_check_item(text)
	m.set_item_metadata(-1, [what, "", is_on])


## Bring a menu and its submenus up to date: the keys, the ticks, and whether there's
## something to undo or redo.
func _sync(m: PopupMenu) -> void:
	for i in m.item_count:
		if m.get_item_submenu_node(i) != null:
			_sync(m.get_item_submenu_node(i))
		var data = m.get_item_metadata(i)
		if data == null:
			continue
		if data[1] != "":
			ed.shortcuts.show_key(m, i, data[1])
		if data[2].is_valid():
			m.set_item_checked(i, data[2].call())
		if data[1] == "edit.undo":
			m.set_item_disabled(i, ed.undo_button.disabled)
		elif data[1] == "edit.redo":
			m.set_item_disabled(i, ed.redo_button.disabled)
