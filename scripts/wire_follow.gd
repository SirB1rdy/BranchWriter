extends Control
class_name BWWireFollow
## Finding your way: wires light up when you hover them or select a node, clicking a wire
## jumps to its other end, F zooms to the selection, and Ctrl+F finds nodes.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Schema = preload("res://scripts/schema.gd")

var ed: BWEditor


# ============================================================================
# Following wires: light up on hover and for selected nodes, click to jump, F to focus
# ============================================================================

# (the lit wire's colour comes from the theme: colour.wire.lit; the thickness is BWTheme.WIRE_THICKNESS)
const WIRE_HOVER_DISTANCE := 10.0        # how close (in pixels) the mouse must be to a wire
const MAX_LIT_SELECTED := 8              # light up the wires of at most this many selected nodes
const READABLE_ZOOM := 0.8               # Find and Problems zoom in to at least this


func setup_wire_highlight(graph: GraphEdit) -> void:
	# GraphEdit mixes a wire's colour towards "activity" by its activity amount (0..1).
	graph.add_theme_color_override("activity", BWTheme.colour("colour.wire.lit"))
	graph.node_selected.connect(func(n: Node):
		if n != ed.dialogue.pinned_node:
			ed.dialogue.pinned_wire = {}  # you selected another node yourself: show its wires again
		refresh_lit_wires.call_deferred())
	graph.node_deselected.connect(func(_n: Node): refresh_lit_wires.call_deferred())


## Light up the wire under the mouse, and say in the status bar where it goes.
func hover_wire_at(local_pos: Vector2) -> void:
	var c := {} if not local_pos.is_finite() else ed.graph.closest_wire(local_pos, WIRE_HOVER_DISTANCE)
	if _same_wire(c, ed.dialogue.hover_wire):
		return
	ed.dialogue.hover_wire = c
	ed.graph.mouse_default_cursor_shape = Control.CURSOR_ARROW if c.is_empty() else Control.CURSOR_POINTING_HAND
	if c.is_empty():
		ed.set_status("")
	else:
		var a = ed.graph.get_node_or_null(NodePath(str(c["from_node"])))
		var b = ed.graph.get_node_or_null(NodePath(str(c["to_node"])))
		if a and b:
			var label: String = a.get_output_label(c["from_port"])
			ed.set_status("%s (%s) -> %s   click to jump to the other end" % [a.get_id(),
					("\"%s\"" % label) if label != "" else "option %d" % (c["from_port"] + 1), b.get_id()])
	refresh_lit_wires()


func _same_wire(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return a.is_empty() and b.is_empty()
	return a["from_node"] == b["from_node"] and a["from_port"] == b["from_port"] \
			and a["to_node"] == b["to_node"] and a["to_port"] == b["to_port"]


## Lit up: the wire under the mouse, and every wire of the selected nodes
## (or, right after following a wire, only that wire).
func refresh_lit_wires() -> void:
	var d := ed.dialogue
	for c in d.lit_wires:
		ed.graph.set_connection_activity(c["from_node"], c["from_port"], c["to_node"], c["to_port"], 0.0)
	d.lit_wires = []
	var selected := ed.nodes.selected()
	if not d.pinned_wire.is_empty():
		d.lit_wires.append(d.pinned_wire)
	elif selected.size() <= MAX_LIT_SELECTED:
		var names := {}
		for n in selected:
			names[n.name] = true
		for c in ed.graph.get_connection_list():
			if names.has(c["from_node"]) or names.has(c["to_node"]):
				d.lit_wires.append(c)
	if not d.hover_wire.is_empty():
		d.lit_wires.append(d.hover_wire)
	for c in d.lit_wires:
		ed.graph.set_connection_activity(c["from_node"], c["from_port"], c["to_node"], c["to_port"], 1.0)


## A left click on a wire (not on a node) follows it. This is caught before Godot sees the
## press: near a wire's dot Godot would otherwise pick the wire up and disconnect it.
## If the mouse moves while held, it was a drag after all: the press is handed back to
## Godot, so dragging a wire off its dot still works.
const DRAG_DISTANCE := 6.0
var _wire_press: InputEventMouseButton  # a press on a wire, waiting to see if it's a click
var _wire_press_wire := {}
var _replaying_press := false


func catch_wire_click(event: InputEventMouse) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _replaying_press:
			_replaying_press = false  # the press handed back to Godot: let it through
			return
		if event.pressed:
			if not ed.canvas.mouse_over() or ed.canvas.node_under_mouse() != null or ed.grouping.over_group_title():
				return
			var c := ed.graph.closest_wire(ed.graph.get_local_mouse_position(), WIRE_HOVER_DISTANCE)
			if c.is_empty():
				return
			_wire_press = event.duplicate()
			_wire_press_wire = c
			get_viewport().set_input_as_handled()
		elif _wire_press != null:
			var c := _wire_press_wire
			_wire_press = null
			get_viewport().set_input_as_handled()
			ed.dialogue.pinned_wire = {}
			follow_wire(c)
	elif event is InputEventMouseMotion and _wire_press != null:
		if event.position.distance_to(_wire_press.position) > DRAG_DISTANCE:
			var press := _wire_press
			_wire_press = null
			_replaying_press = true
			Input.parse_input_event(press)  # comes back through _input once, then on to Godot


# ----------------------------------------------------------------- wire menu
# Right-click a wire: go to either end, or delete it. Ctrl+right-click deletes it right away.

var wire_menu: PopupMenu
var _menu_wire := {}
enum WireItem { GO_FROM, GO_TO, DELETE }


func build_wire_menu() -> void:
	wire_menu = PopupMenu.new()
	wire_menu.id_pressed.connect(_on_wire_menu)
	add_child(wire_menu)


## The wire under the mouse ({} = none): over the canvas, not over a node or a group's
## title bar.
func wire_under_mouse() -> Dictionary:
	if not ed.canvas.mouse_over() or ed.canvas.node_under_mouse() != null or ed.grouping.over_group_title():
		return {}
	return ed.graph.closest_wire(ed.graph.get_local_mouse_position(), WIRE_HOVER_DISTANCE)


func _node_of(node_name) -> Node:
	return ed.graph.get_node_or_null(NodePath(str(node_name)))


func open_wire_menu(c: Dictionary) -> void:
	var a = _node_of(c["from_node"])
	var b = _node_of(c["to_node"])
	if a == null or b == null:
		return
	_menu_wire = c
	wire_menu.clear()
	wire_menu.add_item("Go to %s (where it starts)" % a.get_id(), WireItem.GO_FROM)
	wire_menu.add_item("Go to %s (where it goes)" % b.get_id(), WireItem.GO_TO)
	wire_menu.add_separator()
	wire_menu.add_item("Delete wire        Ctrl+right-click", WireItem.DELETE)
	ed.canvas.popup_at_mouse(wire_menu)


func _on_wire_menu(id: int) -> void:
	var c := _menu_wire
	_menu_wire = {}
	match id:
		WireItem.GO_FROM, WireItem.GO_TO:
			var target = _node_of(c["from_node"] if id == WireItem.GO_FROM else c["to_node"])
			if target != null:
				ed.dialogue.pinned_wire = c
				ed.dialogue.pinned_node = target
				jump_to_node(target)
		WireItem.DELETE:
			delete_wire(c)


## Remove one wire (an undo step).
func delete_wire(c: Dictionary) -> void:
	var a = _node_of(c["from_node"])
	var b = _node_of(c["to_node"])
	ed.graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	ed.dialogue.pinned_wire = {}
	ed.dialogue.hover_wire = {}
	refresh_lit_wires()
	ed.dialogue.commit()
	if a != null and b != null:
		ed.set_status("Deleted the wire from %s to %s" % [a.get_id(), b.get_id()])


## Click on a wire: glide to the other end and select that node.
func follow_wire(c: Dictionary) -> void:
	var a = ed.graph.get_node_or_null(NodePath(str(c["from_node"])))
	var b = ed.graph.get_node_or_null(NodePath(str(c["to_node"])))
	if a == null or b == null:
		return
	var from_pos: Vector2 = a.position_offset + ed.graph.out_dot(a, c["from_port"])
	var to_pos: Vector2 = b.position_offset + ed.graph.in_dot(b, c["to_port"])
	# From a selected node (where you are), go to the other end. Otherwise go to the
	# end that is furthest from where you clicked.
	var target
	if a.selected != b.selected:
		target = b if a.selected else a
	else:
		var mouse := ed.canvas.mouse_pos()
		target = b if mouse.distance_to(to_pos) >= mouse.distance_to(from_pos) else a
	ed.dialogue.pinned_wire = c  # keep only this wire lit, not all the wires of the node we land on
	ed.dialogue.pinned_node = target
	jump_to_node(target)
	ed.set_status("Jumped to %s" % target.get_id())


## Select one node and glide the camera to it (used by wires, Find and Problems).
## zoom_in: also zoom in far enough to read the node, if the view is zoomed out.
func jump_to_node(node, zoom_in := false) -> void:
	ed.grouping.reveal(node)  # unfold its group if it's folded
	ed.nodes.select_all(false)
	node.selected = true
	if zoom_in and ed.graph.zoom < READABLE_ZOOM:
		ed.graph.zoom = READABLE_ZOOM
	glide_to(node.position_offset + node.size / 2.0)


## F: zoom to the selected nodes, or to the whole chart when nothing is selected.
func focus_selection() -> void:
	var nodes := ed.nodes.selected()
	var rects := []
	if nodes.is_empty():
		nodes = ed.nodes.all()
		for f in ed.grouping.boxes.values():  # a folded group counts as its block
			if f.get_meta("collapsed", false):
				rects.append(Rect2(f.position_offset, f.size))
	for n in nodes:
		if not ed.grouping.is_folded(n):
			rects.append(Rect2(n.position_offset, n.size))
	if rects.is_empty():
		return
	var r: Rect2 = rects[0]
	for rect in rects:
		r = r.merge(rect)
	r = r.grow(80)
	var room := ed.panels.free_rect().size  # the part of the chart the sidebars don't cover
	ed.graph.zoom = clampf(minf(room.x / r.size.x, room.y / r.size.y), ed.graph.zoom_min, 1.0)
	glide_to(r.get_center())
	ed.set_status("Focused on %d node(s)" % nodes.size())


const JUMP_SCREENS := 2.0  # further away than this many screens, the view jumps instead of sliding
var _glide: Tween


## Move the camera so a canvas point ends up in the middle of what you can see (the part of
## the chart the docked windows don't cover): smoothly, or at once when it's far away
## (Preferences > Canvas > Jump over long distances).
func glide_to(canvas_point: Vector2) -> void:
	var seen := ed.panels.free_rect()
	var target := canvas_point * ed.graph.zoom - seen.get_center()
	var screens := (target - ed.graph.scroll_offset).abs() / seen.size
	if _glide != null:
		_glide.kill()  # (still on its way somewhere else)
	if jump_far() and maxf(screens.x, screens.y) > JUMP_SCREENS:
		ed.graph.scroll_offset = target
		return
	_glide = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_glide.tween_property(ed.graph, "scroll_offset", target, 0.35)


func jump_far() -> bool:
	return ed.settings.read("jump_far")


# ============================================================================
# Find (Ctrl+F): nodes by id or by any text in them. Replace (Ctrl+H) changes the text
# in the found nodes: their fields, option texts and conditions (not their ids).
# ============================================================================

var find_bar: PanelContainer
var find_edit: LineEdit
var find_count: Label
var replace_row: HBoxContainer
var replace_edit: LineEdit
var replace_toggle: Button
var _find_matches := []
var _find_index := -1


func build_find_bar(canvas: Control) -> void:
	find_bar = PanelContainer.new()
	find_bar.add_theme_stylebox_override("panel", BWTheme.box("panel"))
	find_bar.visible = false
	find_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	find_bar.offset_left = -470
	find_bar.offset_right = -12
	find_bar.offset_top = 12
	var rows := VBoxContainer.new()
	find_bar.add_child(rows)
	var row := HBoxContainer.new()
	rows.add_child(row)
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
	replace_toggle = Button.new()
	replace_toggle.text = "Replace"
	ed.shortcuts.show_in(replace_toggle, "tooltip_text", "Show or hide Replace ({edit.replace})")
	replace_toggle.toggle_mode = true
	replace_toggle.focus_mode = Control.FOCUS_NONE
	replace_toggle.toggled.connect(func(on: bool): replace_row.visible = on)
	row.add_child(replace_toggle)
	var close := Button.new()
	close.text = "x"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_close_find)
	row.add_child(close)

	replace_row = HBoxContainer.new()
	replace_row.visible = false
	rows.add_child(replace_row)
	replace_edit = LineEdit.new()
	replace_edit.placeholder_text = "Replace with..."
	replace_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if "keep_editing_on_text_submit" in replace_edit:
		replace_edit.set("keep_editing_on_text_submit", true)
	replace_edit.text_submitted.connect(func(_t: String): replace_current())
	replace_edit.gui_input.connect(_on_find_key)
	replace_row.add_child(replace_edit)
	var one := Button.new()
	one.text = "Replace"
	one.tooltip_text = "Replace in the shown node and go to the next (Enter)"
	one.focus_mode = Control.FOCUS_NONE
	one.pressed.connect(replace_current)
	replace_row.add_child(one)
	var all := Button.new()
	all.text = "All"
	all.tooltip_text = "Replace in every found node (one undo step)"
	all.focus_mode = Control.FOCUS_NONE
	all.pressed.connect(replace_all)
	replace_row.add_child(all)
	canvas.add_child(find_bar)


## Ctrl+F opens Find; Ctrl+H opens it with Replace.
func open_find(with_replace := false) -> void:
	find_bar.visible = true
	if with_replace:
		replace_toggle.button_pressed = true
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
		replace_edit.release_focus()
	elif (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and k.shift_pressed:
		_find_step(-1)
	elif k.keycode == KEY_DOWN:
		_find_step(1)
	elif k.keycode == KEY_UP:
		_find_step(-1)
	else:
		return
	find_edit.accept_event()


## The chart changed while Find is open (undo, redo, a replace...): search again, so the
## count is right and a word that came back is found again, without moving the view.
func refresh_find() -> void:
	var index := _find_index
	_find_matches = _find_nodes()
	_find_index = clampi(index, 0, _find_matches.size() - 1) if not _find_matches.is_empty() else -1
	_find_show(false)


## New search text: list the matching nodes (left to right) and jump to the first.
func _find_update() -> void:
	_find_matches = _find_nodes()
	_find_index = 0 if not _find_matches.is_empty() else -1
	_find_show()


## The nodes that contain the search text, left to right.
func _find_nodes() -> Array:
	var text := find_edit.text.strip_edges().to_lower()
	var found := []
	if text != "":
		var names := Schema.field_names(ed.fields)
		for n in ed.nodes.all():
			if _node_text(n, names).contains(text):
				found.append(n)
		found.sort_custom(func(a, b):
			return a.position_offset.x < b.position_offset.x \
					or (a.position_offset.x == b.position_offset.x and a.position_offset.y < b.position_offset.y))
	return found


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


func _find_show(jump := true) -> void:
	if find_edit.text.strip_edges() == "":
		find_count.text = ""
	elif _find_matches.is_empty():
		find_count.text = "none"
	else:
		find_count.text = "%d of %d" % [_find_index + 1, _find_matches.size()]
		var node = _find_matches[_find_index]
		if jump and is_instance_valid(node):
			jump_to_node(node, true)


# ----------------------------------------------------------------- replace

## The fields Replace may change: the text ones (not dropdowns, tick boxes or numbers).
func _text_fields() -> Array:
	return ed.fields.filter(func(f): return str(f.get("type", "string")) in ["string", "multiline", "combo"]) \
			.map(func(f): return str(f.get("name", "")))


## Replace `what` (any case) by `with` in one node's text fields, option texts and
## conditions. Returns how many times.
func _replace_in(node, what: String, with: String) -> int:
	var count := 0
	for f in _text_fields():
		var value: String = node.get_field(f)
		var c := value.countn(what)
		if c > 0:
			node.set_field(f, value.replacen(what, with))
			count += c
	for port in node.output_count():
		var label: String = node.get_output_label(port)
		var c := label.countn(what)
		if c > 0:
			node.set_output_label(port, label.replacen(what, with))
			count += c
		var cond: String = node.get_output_condition(port)
		c = cond.countn(what)
		if c > 0:
			node.set_output_condition(port, cond.replacen(what, with))
			count += c
	return count


## Replace in the node that's shown now, then show the next match.
func replace_current() -> void:
	var what := find_edit.text.strip_edges()
	if what == "" or _find_matches.is_empty():
		ed.set_status("Nothing found to replace")
		return
	var index := _find_index
	var node = _find_matches[index]
	var count := _replace_in(node, what, replace_edit.text)
	if count == 0:
		ed.set_status("Only the id of %s matches; ids aren't replaced" % node.get_id())
		_find_step(1)
		return
	ed.dialogue.commit()
	ed.set_status("Replaced %d time(s) in %s" % [count, node.get_id()])
	_find_update()
	if not _find_matches.is_empty():  # the next match is now at the same place in the list
		_find_index = mini(index, _find_matches.size() - 1)
		_find_show()


## Replace in every node that's found, as one undo step.
func replace_all() -> void:
	var what := find_edit.text.strip_edges()
	if what == "" or _find_matches.is_empty():
		ed.set_status("Nothing found to replace")
		return
	var count := 0
	var nodes := 0
	for node in _find_matches:
		var c := _replace_in(node, what, replace_edit.text)
		count += c
		nodes += 1 if c > 0 else 0
	if count == 0:
		ed.set_status("Only ids match; ids aren't replaced")
		return
	ed.dialogue.commit()
	ed.set_status("Replaced %d time(s) in %d node(s)" % [count, nodes])
	_find_update()
