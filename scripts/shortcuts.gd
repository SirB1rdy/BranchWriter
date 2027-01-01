extends Control
class_name BWShortcuts
## Every action that can have a key, in one list: the menus (menus.gd) and Search for an action
## take its name, key and what it does from it, the key handling looks keys up in it, and
## Edit > Preferences > Keyboard changes the keys. Only the keys you change are stored
## (settings.cfg, "shortcuts": action -> its keys).
##
## A key is written like "Ctrl+Shift+Z" (Godot's key names, so it reads back exactly); a
## key with Ctrl or Alt works anywhere, unless its action says it doesn't while you type in
## a text box (there Ctrl+Z undoes the typing, Ctrl+C copies text...). A key without Ctrl or
## Alt (Space, N, F, Delete) only works when no text box used it, so you can still type it.

const Log = preload("res://scripts/debug_log.gd")

const SETTING := "shortcuts"
const SHOWS_KEYS := "shows_keys"  # the Godot group of everything show_in() keeps up to date

var ed: BWEditor
## Per action: id, what it's called, its menu, default keys ([key, ctrl, shift]), works while
## typing, what it does.
var actions: Array = []
var recording := false            # Preferences is waiting for a new key: no shortcut runs
var _keys := {}                   # action id -> its keys now (defaults with your changes)
var _by_key := {}                 # "Ctrl+S" -> action id (the first action that has it)


func setup() -> void:
	actions = [
		["file.new", "New", "File", [[KEY_N, true, false]], true,
			func(): ed.files.confirm_unsaved(ed.files.on_new)],
		["file.open", "Open...", "File", [[KEY_O, true, false]], true,
			func(): ed.files.confirm_unsaved(func(): ed.files.show_file_dialog("open"))],
		["file.save", "Save", "File", [[KEY_S, true, false]], true,
			func(): ed.files.on_save()],
		["file.save_as", "Save as...", "File", [[KEY_S, true, true]], true,
			func(): ed.files.show_file_dialog("save")],
		["file.quit", "Quit", "File", [[KEY_Q, true, false]], true,
			func(): ed.files.ask_quit()],
		["edit.undo", "Undo", "Edit", [[KEY_Z, true, false]], false,
			func(): ed.dialogue.undo()],
		["edit.redo", "Redo", "Edit", [[KEY_Z, true, true], [KEY_Y, true, false]], false,
			func(): ed.dialogue.redo_step()],
		["edit.cut", "Cut", "Edit", [[KEY_X, true, false]], false,
			func(): ed.clipboard.copy_selected(true)],
		["edit.copy", "Copy", "Edit", [[KEY_C, true, false]], false,
			func(): ed.clipboard.copy_selected(false)],
		["edit.paste", "Paste", "Edit", [[KEY_V, true, false]], false,
			func(): ed.clipboard.paste_here()],
		["edit.duplicate", "Duplicate", "Edit", [[KEY_D, true, false]], false,
			func(): ed.clipboard.duplicate_selected()],
		["edit.find", "Find...", "Edit", [[KEY_F, true, false]], true,
			func(): ed.wire_follow.open_find()],
		["edit.replace", "Find and replace...", "Edit", [[KEY_H, true, false]], true,
			func(): ed.wire_follow.open_find(true)],
		["edit.select_all", "Select all", "Edit", [[KEY_A, true, false]], false,
			func(): ed.nodes.select_all(true)],
		["edit.delete", "Delete selected", "Edit", [[KEY_DELETE, false, false]], false,
			func(): ed.nodes.delete_selected()],
		["edit.preferences", "Preferences...", "Edit", [[KEY_COMMA, true, false]], true,
			func(): ed.preferences.open()],
		["edit.commands", "Search for an action...", "Edit", [[KEY_SEMICOLON, false, true]], false,
			func(): ed.command_search.open()],
		["view.tidy", "Tidy layout", "View", [[KEY_T, true, false]], true,
			func(): ed.tidying.auto_layout()],
		["view.zoom_in", "Zoom in", "View", [[KEY_EQUAL, true, false], [KEY_PLUS, true, false], [KEY_KP_ADD, true, false]], false,
			func(): ed.canvas.zoom_by(ed.graph.zoom_step)],
		["view.zoom_out", "Zoom out", "View", [[KEY_MINUS, true, false], [KEY_KP_SUBTRACT, true, false]], false,
			func(): ed.canvas.zoom_by(1.0 / ed.graph.zoom_step)],
		["view.zoom_reset", "Reset zoom", "View", [[KEY_0, true, false], [KEY_KP_0, true, false]], false,
			func(): ed.canvas.zoom_by(0.0)],
		["view.ui_scale_reset", "Reset interface size to 100%", "View", [[KEY_0, true, true]], true,
			func(): ed.appearance.set_ui_scale(1.0)],
		["view.focus", "Focus on the selection", "View", [[KEY_F, false, false]], false,
			func(): ed.wire_follow.focus_selection()],
		["node.add", "Add node", "Node", [[KEY_SPACE, false, false], [KEY_N, false, false]], false,
			func(): ed.nodes.add_here()],
		["node.group", "Group selected...", "Node", [[KEY_G, true, false]], false,
			func(): ed.grouping.group_selected()],
		["node.ungroup", "Remove selected from their group", "Node", [[KEY_G, true, true]], false,
			func(): ed.grouping.ungroup_selected()],
		["node.lock", "Lock / unlock selected", "Node", [[KEY_L, true, false]], false,
			func(): ed.locks.toggle_lock_selected()],
	]
	var changed: Dictionary = ed.settings.read(SETTING)
	for a in actions:
		_keys[a[0]] = changed[a[0]] if changed.has(a[0]) else defaults(a[0])
	_rebuild()


# ---------------------------------------------------------------- the list

func _action(id: String) -> Array:
	for a in actions:
		if a[0] == id:
			return a
	return []


func ids() -> Array:
	return actions.map(func(a): return a[0])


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


## Give an action other keys (or [] for none) and remember only what differs.
func set_keys(id: String, new_keys: Array) -> void:
	_keys[id] = new_keys
	var changed := {}
	for a in actions:
		if is_changed(a[0]):
			changed[a[0]] = keys(a[0])
	ed.settings.save(SETTING, changed)
	_rebuild()
	for c in get_tree().get_nodes_in_group(SHOWS_KEYS):
		_show_keys(c)
	if ed.panels.is_open("groups"):
		ed.windows.refresh_groups()  # (its hint when there are no groups)
	Log.d("keys", "%s: %s" % [id, ", ".join(PackedStringArray(new_keys))])


func reset(id: String) -> void:
	set_keys(id, defaults(id))


func reset_all() -> void:
	for a in actions:
		_keys[a[0]] = defaults(a[0])
	set_keys(actions[0][0], keys(actions[0][0]))  # (saves once)


## The other actions that use this key.
func clashes(key: String, except_id: String) -> Array:
	return ids().filter(func(id): return id != except_id and keys(id).has(key))


func _rebuild() -> void:
	_by_key.clear()
	for a in actions:
		for k in keys(a[0]):
			if not _by_key.has(k):  # (with a clash, the first action in the list wins)
				_by_key[k] = a[0]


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


## A text with each {action} replaced by its keys now ("Ctrl+Z", "Space or N"). Without a key
## it says "(no key)", or the whole bracket goes when it's in one: "Undo ({edit.undo})" is "Undo".
func with_keys(text: String) -> String:
	for id in ids():
		var place := "{%s}" % id
		if not place in text:
			continue
		if keys(id).is_empty():
			text = RegEx.create_from_string("\\s*\\([^()]*\\{%s\\}[^()]*\\)" % id.replace(".", "\\.")).sub(text, "", true)
		var names := PackedStringArray(keys(id).map(func(k): return pretty(k)))
		text = text.replace(place, " or ".join(names) if not names.is_empty() else "(no key)")
	return text


## Set a control's text or tooltip (`property`) to a text with {action} places, and keep it up
## to date when you change a key.
func show_in(c: Control, property: String, text: String) -> void:
	c.set_meta(SHOWS_KEYS, [property, text])
	c.add_to_group(SHOWS_KEYS)
	_show_keys(c)


func _show_keys(c: Control) -> void:
	var what: Array = c.get_meta(SHOWS_KEYS)
	c.set(what[0], with_keys(what[1]))


static func event_of(key: String) -> InputEventKey:
	var ev := InputEventKey.new()
	var parts := key.split("+")
	ev.keycode = OS.find_keycode_from_string(parts[parts.size() - 1])
	ev.ctrl_pressed = parts.has("Ctrl")
	ev.shift_pressed = parts.has("Shift")
	ev.alt_pressed = parts.has("Alt")
	return ev


# ---------------------------------------------------------------- menus

## Show an action's first key on the right of a menu item (menus.gd). Only shown: handle() does
## the real work.
func show_key(m: PopupMenu, i: int, action_id: String) -> void:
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


## Run an action (the menus and the command search use this).
func run(id: String) -> void:
	_action(id)[5].call()


func _run_key(key: String, typing: bool) -> bool:
	var id: String = _by_key.get(key, "")
	if id == "":
		return false
	if typing and not _action(id)[4]:
		return false  # the text box gets it (undo the typing, copy text...)
	Log.d("keys", "%s -> %s" % [key, id])
	run(id)
	return true
