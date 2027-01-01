extends Control
class_name BWShortcuts
## Every keyboard shortcut, in one list: the menus show their keys from it, the key handling
## looks keys up in it, and Edit > Preferences > Keyboard changes them. Only the keys you
## change are stored (settings.cfg, "shortcuts": action -> its keys).
##
## A key is written like "Ctrl+Shift+Z" (Godot's key names, so it reads back exactly); a
## key with Ctrl or Alt works anywhere, unless its action says it doesn't while you type in
## a text box (there Ctrl+Z undoes the typing, Ctrl+C copies text...). A key without Ctrl or
## Alt (Space, N, F, Delete) only works when no text box used it, so you can still type it.

const Log = preload("res://scripts/debug_log.gd")

## id, what it's called, its menu, default keys ([key, ctrl, shift]), works while typing.
const ACTIONS := [
	["file.new", "New", "File", [[KEY_N, true, false]], true],
	["file.open", "Open...", "File", [[KEY_O, true, false]], true],
	["file.save", "Save", "File", [[KEY_S, true, false]], true],
	["file.save_as", "Save as...", "File", [[KEY_S, true, true]], true],
	["file.quit", "Quit", "File", [[KEY_Q, true, false]], true],
	["edit.undo", "Undo", "Edit", [[KEY_Z, true, false]], false],
	["edit.redo", "Redo", "Edit", [[KEY_Z, true, true], [KEY_Y, true, false]], false],
	["edit.cut", "Cut", "Edit", [[KEY_X, true, false]], false],
	["edit.copy", "Copy", "Edit", [[KEY_C, true, false]], false],
	["edit.paste", "Paste", "Edit", [[KEY_V, true, false]], false],
	["edit.duplicate", "Duplicate", "Edit", [[KEY_D, true, false]], false],
	["edit.find", "Find...", "Edit", [[KEY_F, true, false]], true],
	["edit.replace", "Find and replace...", "Edit", [[KEY_H, true, false]], true],
	["edit.select_all", "Select all", "Edit", [[KEY_A, true, false]], false],
	["edit.delete", "Delete selected", "Edit", [[KEY_DELETE, false, false]], false],
	["edit.preferences", "Preferences...", "Edit", [[KEY_COMMA, true, false]], true],
	["edit.commands", "Search for an action...", "Edit", [[KEY_SEMICOLON, false, true]], false],
	["view.tidy", "Tidy layout", "View", [[KEY_T, true, false]], true],
	["view.zoom_in", "Zoom in", "View", [[KEY_EQUAL, true, false], [KEY_PLUS, true, false], [KEY_KP_ADD, true, false]], false],
	["view.zoom_out", "Zoom out", "View", [[KEY_MINUS, true, false], [KEY_KP_SUBTRACT, true, false]], false],
	["view.zoom_reset", "Reset zoom", "View", [[KEY_0, true, false], [KEY_KP_0, true, false]], false],
	["view.ui_scale_reset", "Reset interface size to 100%", "View", [[KEY_0, true, true]], true],
	["view.focus", "Focus on the selection", "View", [[KEY_F, false, false]], false],
	["node.add", "Add node", "Node", [[KEY_SPACE, false, false], [KEY_N, false, false]], false],
	["node.group", "Group selected...", "Node", [[KEY_G, true, false]], false],
	["node.ungroup", "Remove selected from their group", "Node", [[KEY_G, true, true]], false],
	["node.lock", "Lock / unlock selected", "Node", [[KEY_L, true, false]], false],
]
const SETTING := "shortcuts"

var ed: BWEditor
var recording := false            # Preferences is waiting for a new key: no shortcut runs
var _keys := {}                   # action id -> its keys now (defaults with your changes)
var _run := {}                    # action id -> what it does
var _menus: Array = []            # [menu, item id, action id]: menu items that show a key
var _by_key := {}                 # "Ctrl+S" -> action id (the first action that has it)


func setup() -> void:
	_run = {
		"file.new": func(): ed.files.confirm_unsaved(ed.files.on_new),
		"file.open": func(): ed.files.confirm_unsaved(func(): ed.files.show_file_dialog("open")),
		"file.save": func(): ed.files.on_save(),
		"file.save_as": func(): ed.files.show_file_dialog("save"),
		"file.quit": func(): ed.files.ask_quit(),
		"edit.undo": func(): ed.dialogue.undo(),
		"edit.redo": func(): ed.dialogue.redo_step(),
		"edit.cut": func(): ed.copy_selection(true),
		"edit.copy": func(): ed.copy_selection(false),
		"edit.paste": func(): ed.paste_here(),
		"edit.duplicate": func(): ed.duplicate_selection(),
		"edit.find": func(): ed.wire_follow.open_find(),
		"edit.replace": func(): ed.wire_follow.open_find(true),
		"edit.select_all": func(): ed.select_all_nodes(true),
		"edit.delete": func(): ed.delete_selection(),
		"edit.preferences": func(): ed.preferences.open(),
		"edit.commands": func(): ed.command_search.open(),
		"view.tidy": func(): ed.tidying.auto_layout(),
		"view.zoom_in": func(): ed.zoom_by(ed.graph.zoom_step),
		"view.zoom_out": func(): ed.zoom_by(1.0 / ed.graph.zoom_step),
		"view.zoom_reset": func(): ed.zoom_by(0.0),
		"view.ui_scale_reset": func(): ed.set_ui_scale(1.0),
		"view.focus": func(): ed.wire_follow.focus_selection(),
		"node.add": func(): ed.add_node_here(),
		"node.group": func(): ed.grouping.group_selected(),
		"node.ungroup": func(): ed.grouping.ungroup_selected(),
		"node.lock": func(): ed.locks.toggle_lock_selected(),
	}
	var changed: Dictionary = ed.get_setting(SETTING, {})
	for a in ACTIONS:
		_keys[a[0]] = changed[a[0]] if changed.has(a[0]) else defaults(a[0])
	_rebuild()


# ---------------------------------------------------------------- the list

func _action(id: String) -> Array:
	for a in ACTIONS:
		if a[0] == id:
			return a
	return []


func ids() -> Array:
	return ACTIONS.map(func(a): return a[0])


func label(id: String) -> String:
	return str(_action(id)[1])


func group(id: String) -> String:
	return str(_action(id)[2])


func keys(id: String) -> Array:
	return _keys.get(id, [])


func defaults(id: String) -> Array:
	return _action(id)[3].map(func(k): return combo(k[0], k[1], k[2], false))


func is_changed(id: String) -> bool:
	return keys(id) != defaults(id)


## Give an action other keys (or [] for none), remember only what differs, update the menus.
func set_keys(id: String, new_keys: Array) -> void:
	_keys[id] = new_keys
	var changed := {}
	for a in ACTIONS:
		if is_changed(a[0]):
			changed[a[0]] = keys(a[0])
	ed.set_setting(SETTING, changed)
	_rebuild()
	if ed.help_tools:
		ed.help_tools.refresh_controls()  # (the Controls lists show the keys too)
	Log.d("keys", "%s: %s" % [id, ", ".join(PackedStringArray(new_keys))])


func reset(id: String) -> void:
	set_keys(id, defaults(id))


func reset_all() -> void:
	for a in ACTIONS:
		_keys[a[0]] = defaults(a[0])
	set_keys(ACTIONS[0][0], keys(ACTIONS[0][0]))  # (saves and updates the menus once)


## The other actions that use this key.
func clashes(key: String, except_id: String) -> Array:
	return ids().filter(func(id): return id != except_id and keys(id).has(key))


func _rebuild() -> void:
	_by_key.clear()
	for a in ACTIONS:
		for k in keys(a[0]):
			if not _by_key.has(k):  # (with a clash, the first action in the list wins)
				_by_key[k] = a[0]
	for m in _menus:
		_show_on_menu(m[0], m[1], m[2])


# ---------------------------------------------------------------- keys as text

## "Ctrl+Shift+Z": the modifiers, then Godot's name for the key (it reads back exactly).
static func combo(keycode: int, ctrl: bool, shift: bool, alt: bool) -> String:
	var s := ""
	if ctrl:
		s += "Ctrl+"
	if shift:
		s += "Shift+"
	if alt:
		s += "Alt+"
	return s + OS.get_keycode_string(keycode)


static func combo_of(k: InputEventKey) -> String:
	var keycode := k.keycode if k.keycode != KEY_NONE else k.physical_keycode
	return combo(keycode, k.is_command_or_control_pressed(), k.shift_pressed, k.alt_pressed)


## The key as people read it: "Ctrl+=" rather than "Ctrl+Equal".
static func pretty(key: String) -> String:
	var names := {"Equal": "=", "Minus": "-", "Plus": "+", "Comma": ",", "Period": ".",
			"Slash": "/", "Kp Add": "Num +", "Kp Subtract": "Num -", "Kp 0": "Num 0"}
	var parts := key.split("+")
	var last := parts[parts.size() - 1]
	parts[parts.size() - 1] = names.get(last, last)
	return "+".join(parts)


static func event_of(key: String) -> InputEventKey:
	var ev := InputEventKey.new()
	var parts := key.split("+")
	ev.keycode = OS.find_keycode_from_string(parts[parts.size() - 1])
	ev.ctrl_pressed = parts.has("Ctrl")
	ev.shift_pressed = parts.has("Shift")
	ev.alt_pressed = parts.has("Alt")
	return ev


# ---------------------------------------------------------------- menus

## A menu item that shows this action's first key on the right (the menus only show keys;
## handle() does the real work).
func add_menu_item(m: PopupMenu, text: String, item_id: int, action_id: String) -> void:
	m.add_item(text, item_id)
	_menus.append([m, item_id, action_id])
	_show_on_menu(m, item_id, action_id)


## For menus that are made again each time (the right-click menus): just show the key.
func show_key(m: PopupMenu, item_id: int, action_id: String) -> void:
	_show_on_menu(m, item_id, action_id)


func _show_on_menu(m: PopupMenu, item_id: int, action_id: String) -> void:
	var i := m.get_item_index(item_id)
	if i == -1:
		return
	if keys(action_id).is_empty():
		m.set_item_shortcut(i, null)
		return
	var sc := Shortcut.new()
	sc.events = [event_of(keys(action_id)[0])]
	m.set_item_shortcut(i, sc)


# ---------------------------------------------------------------- the keys

## A key with Ctrl or Alt (from the editor's _input): runs its action, unless you're typing in
## a text box and the action doesn't work there. Returns whether it ran.
func handle(k: InputEventKey, typing: bool) -> bool:
	if recording or not k.pressed or k.echo:
		return false
	if not (k.is_command_or_control_pressed() or k.alt_pressed):
		return false
	return _run_key(combo_of(k), typing)


## A key without Ctrl or Alt that no text box used (the editor's _unhandled_key_input).
func handle_plain(k: InputEventKey) -> bool:
	if recording or not k.pressed or k.echo or k.is_command_or_control_pressed() or k.alt_pressed:
		return false
	return _run_key(combo_of(k), false)


## Run an action (the command search uses this).
func run(id: String) -> void:
	if _run.has(id):
		_run[id].call()


func _run_key(key: String, typing: bool) -> bool:
	var id: String = _by_key.get(key, "")
	if id == "":
		return false
	if typing and not _action(id)[4]:
		return false  # the text box gets it (undo the typing, copy text...)
	Log.d("keys", "%s -> %s" % [key, id])
	_run[id].call()
	return true
