extends Control
class_name BWWireFollow
## Finding your way: wires light up when you hover them or select a node, clicking a wire
## jumps to its other end, F zooms to the selection, and Ctrl+F finds nodes.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor, and its other
## parts are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files and ed.help_tools.

const Schema = preload("res://scripts/schema.gd")

var ed: BWEditor


# ============================================================================
# Following wires: light up on hover and for selected nodes, click to jump, F to focus
# ============================================================================

const WIRE_THICKNESS := 4.0              # at 100% zoom; thinner when zoomed out
const WIRE_LIT := Color(1.0, 0.72, 0.2)  # colour of a lit-up wire
const WIRE_HOVER_DISTANCE := 10.0        # how close (in pixels) the mouse must be to a wire
const MAX_LIT_SELECTED := 8              # light up the wires of at most this many selected nodes
const READABLE_ZOOM := 0.8               # Find and Problems zoom in to at least this

var hover_wire := {}    # the connection under the mouse ({} = none)
var pinned_wire := {}   # the wire you just followed: stays lit (alone) until the next click
var _pinned_node: Node   # the node that wire took you to
var _lit_wires := []     # connections that are lit up now


func setup_wire_highlight() -> void:
	# GraphEdit mixes a wire's colour towards "activity" by its activity amount (0..1).
	ed.graph.add_theme_color_override("activity", WIRE_LIT)
	ed.graph.node_selected.connect(func(n: Node):
		if n != _pinned_node:
			pinned_wire = {}  # you selected another node yourself: show its wires again
		refresh_lit_wires.call_deferred())
	ed.graph.node_deselected.connect(func(_n: Node): refresh_lit_wires.call_deferred())


## Light up the wire under the mouse, and say in the status bar where it goes.
func hover_wire_at(local_pos: Vector2) -> void:
	var c := {} if not local_pos.is_finite() else ed.graph.get_closest_connection_at_point(local_pos, WIRE_HOVER_DISTANCE)
	if _same_wire(c, hover_wire):
		return
	hover_wire = c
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
	for c in _lit_wires:
		ed.graph.set_connection_activity(c["from_node"], c["from_port"], c["to_node"], c["to_port"], 0.0)
	_lit_wires = []
	var selected := ed.selected_nodes()
	if not pinned_wire.is_empty():
		_lit_wires.append(pinned_wire)
	elif selected.size() <= MAX_LIT_SELECTED:
		var names := {}
		for n in selected:
			names[n.name] = true
		for c in ed.graph.get_connection_list():
			if names.has(c["from_node"]) or names.has(c["to_node"]):
				_lit_wires.append(c)
	if not hover_wire.is_empty():
		_lit_wires.append(hover_wire)
	for c in _lit_wires:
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
			if not ed.mouse_over_graph() or ed.node_under_mouse() != null or ed.grouping.over_group_title():
				return
			var c := ed.graph.get_closest_connection_at_point(ed.graph.get_local_mouse_position(), WIRE_HOVER_DISTANCE)
			if c.is_empty():
				return
			_wire_press = event.duplicate()
			_wire_press_wire = c
			get_viewport().set_input_as_handled()
		elif _wire_press != null:
			var c := _wire_press_wire
			_wire_press = null
			get_viewport().set_input_as_handled()
			pinned_wire = {}
			follow_wire(c)
	elif event is InputEventMouseMotion and _wire_press != null:
		if event.position.distance_to(_wire_press.position) > DRAG_DISTANCE:
			var press := _wire_press
			_wire_press = null
			_replaying_press = true
			Input.parse_input_event(press)  # comes back through _input once, then on to Godot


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
		var mouse := ed.mouse_canvas_pos()
		target = b if mouse.distance_to(to_pos) >= mouse.distance_to(from_pos) else a
	pinned_wire = c  # keep only this wire lit, not all the wires of the node we land on
	_pinned_node = target
	jump_to_node(target)
	ed.set_status("Jumped to %s" % target.get_id())


## Select one node and glide the camera to it (used by wires, Find and Problems).
## zoom_in: also zoom in far enough to read the node, if the view is zoomed out.
func jump_to_node(node, zoom_in := false) -> void:
	ed.grouping.reveal(node)  # unfold its group if it's folded
	ed.select_all_nodes(false)
	node.selected = true
	if zoom_in and ed.graph.zoom < READABLE_ZOOM:
		ed.graph.zoom = READABLE_ZOOM
	_glide_to(node.position_offset + node.size / 2.0)


## F: zoom to the selected nodes, or to the whole chart when nothing is selected.
func focus_selection() -> void:
	var nodes := ed.selected_nodes()
	var rects := []
	if nodes.is_empty():
		nodes = ed.dialogue_nodes()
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
	ed.graph.zoom = clampf(minf(ed.graph.size.x / r.size.x, ed.graph.size.y / r.size.y), ed.graph.zoom_min, 1.0)
	_glide_to(r.get_center())
	ed.set_status("Focused on %d node(s)" % nodes.size())


## Move the camera smoothly so a canvas point ends up in the middle of the screen.
func _glide_to(canvas_point: Vector2) -> void:
	var target := canvas_point * ed.graph.zoom - ed.graph.size / 2.0
	create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT) \
			.tween_property(ed.graph, "scroll_offset", target, 0.35)


# ============================================================================
# Find (Ctrl+F): nodes by id or by any text in them
# ============================================================================

var find_bar: PanelContainer
var find_edit: LineEdit
var find_count: Label
var _find_matches := []
var _find_index := -1


func build_find_bar(canvas: Control) -> void:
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


func open_find() -> void:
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
		var names := Schema.field_names(ed.fields)
		for n in ed.dialogue_nodes():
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
			jump_to_node(node, true)
