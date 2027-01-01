extends Control
class_name BWGroups
## Groups: a labelled, coloured box around nodes that belong together (Ctrl+G). Its title
## bar (click: fold / open, drag: move), folding it into one block, dragging its edges to
## make it bigger, Tidy inside one group, the group menu, and what's saved for it.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

const CsvIO = preload("res://scripts/csv_io.gd")
const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor


# ============================================================================
# Groups: a labelled, coloured box around related nodes (Ctrl+G)
# A group is a Godot GraphFrame. Its nodes move with it, it can be collapsed into
# one small block, and Tidy keeps each group together. In the CSV every node has a
# "group" column (the group's name); the group's first row also holds its colour
# ("group_color") and how far its box was dragged bigger ("group_box").
# ============================================================================

const GROUP_COLORS := ["#4f7bd0", "#3f9e6a", "#c08a2e", "#b0473f", "#8a5cc4", "#2f9ea0", "#c45c9a", "#7a7a7a"]
const GROUP_COLOR_NAMES := ["Blue", "Green", "Amber", "Red", "Purple", "Teal", "Pink", "Grey"]
const COLLAPSED_SIZE := Vector2(520, 240)  # a collapsed group: bigger than a node, so it stands out
const GROUP_TITLE_SIZE := 18                # font size of a group's title bar
const GROUP_PADDING := 60                   # space between a group's nodes and its box
# The nodes of a folded group stay "visible" for Godot (a hidden GraphNode has no wire
# dots, and Godot logs errors for every wire to it), but they're see-through and parked
# this far from their block, out of reach of the mouse. wire_graph.gd draws their wires
# to the block, and is_folded() tells them apart.
const FOLD_PARK := Vector2(-100000, -100000)
const GROUP_EDGE_GRAB := 10.0               # how close to a box's edge (on screen) you can grab it to resize
const GROUP_CLICK_SLOP := 4.0               # a press on the title bar that moves less than this is a click
const DRAG_OUT_MARGIN := 60.0             # how far from its group a node must be dropped to leave it

enum GroupItem { RENAME, COLLAPSE, TIDY_INSIDE, SELECT, UNGROUP, LOCK, COLOR = 100 }

var boxes: Dictionary:       # the open dialogue's: group name -> GraphFrame
	get: return ed.dialogue.boxes
var group_menu: PopupMenu    # right-click on a group's box
var group_color_menu: PopupMenu
var _menu_frame: GraphFrame  # the group group_menu was opened for
var name_dialog: ConfirmationDialog  # asks for a group name
var name_edit: LineEdit
var _after_name := Callable()
var resizing := {}          # while dragging a box's edge: {"frame", "left", "right", "bottom"}
var _bar_press := Vector2.INF  # where the mouse went down on a title bar (screen), to tell a click from a drag
var _box_click := {}           # a left press inside a group's box: {"frame", "at"} (screen)


func build_group_ui() -> void:
	group_menu = PopupMenu.new()
	group_color_menu = PopupMenu.new()
	for i in GROUP_COLORS.size():
		group_color_menu.add_item(GROUP_COLOR_NAMES[i], GroupItem.COLOR + i)
	group_color_menu.id_pressed.connect(_on_group_menu_item)
	group_menu.id_pressed.connect(_on_group_menu_item)
	add_child(group_menu)
	name_dialog = ConfirmationDialog.new()
	name_dialog.title = "Group name"
	ed.dialog_window(name_dialog)
	name_edit = LineEdit.new()
	name_edit.custom_minimum_size = Vector2(320, 0)
	name_edit.text_submitted.connect(func(_t: String):
		name_dialog.hide()
		_on_name_confirmed())
	name_dialog.add_child(name_edit)
	name_dialog.register_text_enter(name_edit)
	name_dialog.confirmed.connect(_on_name_confirmed)
	add_child(name_dialog)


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

func group_of(node) -> String:
	return str(node.get_meta("group", ""))


func group_nodes(group: String) -> Array:
	return ed.dialogue_nodes().filter(func(n): return group_of(n) == group)


## The group's box, made when the first node joins.
func _ensure_group(group: String, color_hex := "") -> GraphFrame:
	if boxes.has(group):
		return boxes[group]
	var f := GraphFrame.new()
	f.name = "_f%d" % ed.dialogue.next_frame
	ed.dialogue.next_frame += 1
	f.set_meta("group", group)
	f.title = group
	f.autoshrink_enabled = false  # fit_frames() fits the box: padding all round plus any size you dragged it to
	f.set_meta("extra", {"left": 0.0, "right": 0.0, "bottom": 0.0})
	f.tint_color_enabled = false  # the colour comes from the styles in style_frame()
	var bar := f.get_titlebar_hbox()
	bar.add_theme_constant_override("separation", 10)
	for c in bar.get_children():
		if c is Label:
			c.add_theme_font_size_override("font_size", GROUP_TITLE_SIZE)
			c.theme_type_variation = "BWGroupTitle"  # colour.group.title_text
	var fold := Button.new()
	fold.focus_mode = Control.FOCUS_NONE
	fold.add_theme_font_size_override("font_size", 15)
	fold.custom_minimum_size = Vector2(0, 30)
	fold.tooltip_text = "Collapse / expand this group (or click anywhere on its title bar)"
	fold.pressed.connect(func():
		set_collapsed(f, not f.get_meta("collapsed", false))
		ed.dialogue.commit())
	bar.add_child(fold)
	bar.move_child(fold, 0)  # on the left, before the title
	f.set_meta("fold_button", fold)
	var summary := Label.new()  # shown on a collapsed group: how many nodes, which ones
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.vertical_alignment = VERTICAL_ALIGNMENT_TOP  # wires meet the block lower down
	summary.autowrap_mode = TextServer.AUTOWRAP_OFF  # wrapping makes Godot think it needs to be very tall
	summary.clip_text = true
	summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary.add_theme_font_size_override("font_size", 16)
	summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary.visible = false
	f.add_child(summary)
	f.set_meta("summary", summary)
	f.gui_input.connect(func(e: InputEvent): on_frame_input(f, e))
	_set_frame_color(f, color_hex if color_hex != "" else GROUP_COLORS[absi(group.hash()) % GROUP_COLORS.size()])
	f.position_offset_changed.connect(func():  # wires follow a folded block while it's dragged
		if f.get_meta("collapsed", false):
			stack_hidden(f))
	ed.graph.add_child(f)
	ed.graph.move_child(f, 0)  # boxes behind the nodes
	boxes[group] = f
	Log.d("group", "Group '%s' made (%s)" % [group, f.name])
	return f


func _set_frame_color(f: GraphFrame, hex: String) -> void:
	if not Color.html_is_valid(hex):
		hex = GROUP_COLORS[0]
	f.set_meta("color", hex)
	style_frame(f)


## Paint a group's box: a solid title bar in the group's colour over a lightly tinted
## body. A collapsed group gets a stronger body and a thick border, so it doesn't look
## like a node. Also sets the title, the fold button and the summary.
func style_frame(f: GraphFrame) -> void:
	var c := Color.html(str(f.get_meta("color", GROUP_COLORS[0])))
	var collapsed: bool = f.get_meta("collapsed", false)
	var group := str(f.get_meta("group"))
	for selected in [false, true]:
		var bar := StyleBoxFlat.new()
		bar.bg_color = c.darkened(0.15)
		bar.set_corner_radius_all(0)
		bar.corner_radius_top_left = int(BWTheme.size("size.radius.group"))
		bar.corner_radius_top_right = bar.corner_radius_top_left
		bar.content_margin_left = 8
		bar.content_margin_right = 10
		bar.content_margin_top = 6
		bar.content_margin_bottom = 6
		var body := StyleBoxFlat.new()
		body.bg_color = Color(c, BWTheme.opacity("opacity.group.body_folded" if collapsed else "opacity.group.body_open"))
		body.set_border_width_all(BWTheme.GROUP_BORDER_FOLDED if collapsed else BWTheme.GROUP_BORDER)
		body.border_color = c.lightened(0.5) if selected else c
		body.set_corner_radius_all(int(BWTheme.size("size.radius.group")))
		body.content_margin_left = 12
		body.content_margin_right = 12
		body.content_margin_top = 8
		body.content_margin_bottom = 8
		if selected:
			bar.bg_color = c.lightened(0.1)
		f.add_theme_stylebox_override("titlebar_selected" if selected else "titlebar", bar)
		f.add_theme_stylebox_override("panel_selected" if selected else "panel", body)
	var count := group_nodes(group).size()
	var lock_state := ed.locks.group_locked(f)
	f.title = ("%s  (%d nodes)" % [group, count] if collapsed else group) \
			+ ["", "   · some nodes locked", "   · locked"][lock_state]
	f.draggable = lock_state == 0 or not ed.get_setting("lock_stops_drag", true)  # moving the box would move its locked nodes
	if f.has_meta("fold_button"):
		f.get_meta("fold_button").text = "▸ Open" if collapsed else "▾ Fold"
	if f.has_meta("summary"):
		var summary: Label = f.get_meta("summary")
		summary.visible = collapsed
		if collapsed:
			var ids := PackedStringArray()
			for n in group_nodes(group):
				ids.append(n.get_id())
			var lines := PackedStringArray()  # the first ids, three per line
			for i in range(0, mini(ids.size(), 9), 3):
				lines.append(", ".join(ids.slice(i, mini(i + 3, 9))))
			if ids.size() > 9:
				lines.append("and %d more" % (ids.size() - 9))
			summary.text = "%d nodes\n%s" % [count, "\n".join(lines)]
			summary.position = Vector2(12, 56)  # below the title bar
			summary.size = Vector2(COLLAPSED_SIZE.x - 24, 100)


## A box always fits its nodes with GROUP_PADDING all round (the title bar on top),
## plus however far you dragged its left, right or bottom edge out. Done every frame,
## so the box follows its nodes while they are dragged or tidied.
func fit_frames() -> void:
	for f in boxes.values():
		if f.get_meta("collapsed", false):
			continue
		var r := frame_fit_rect(f)
		if r.size.x <= 0.0:
			continue
		var extra: Dictionary = f.get_meta("extra", {})
		r.position.x -= float(extra.get("left", 0.0))
		r.size.x += float(extra.get("left", 0.0)) + float(extra.get("right", 0.0))
		r.size.y += float(extra.get("bottom", 0.0))
		if not f.position_offset.is_equal_approx(r.position):
			f.position_offset = r.position
		if not f.size.is_equal_approx(r.size):
			f.size = r.size


## The smallest box around a group's nodes: GROUP_PADDING on every side, title bar on top.
func frame_fit_rect(f: GraphFrame) -> Rect2:
	var bounds := Rect2()
	var first := true
	for n in group_nodes(str(f.get_meta("group"))):
		var r := Rect2(n.position_offset, n.size)
		bounds = r if first else bounds.merge(r)
		first = false
	if first:
		return Rect2()
	var bar_h: float = f.get_titlebar_hbox().get_combined_minimum_size().y + 12.0
	bounds = bounds.grow(GROUP_PADDING)
	bounds.position.y -= bar_h
	bounds.size.y += bar_h
	return bounds


## Mouse on a group's box: click the title bar to fold / unfold, drag its left, right or
## bottom edge to make it bigger. Dragging the title bar still moves the box (Godot does that).
func on_frame_input(f: GraphFrame, e: InputEvent) -> void:
	var bar_bottom: float = f.get_titlebar_hbox().position.y + f.get_titlebar_hbox().size.y + 6.0
	var grab := GROUP_EDGE_GRAB / maxf(ed.graph.zoom, 0.01)  # in the box's own (unzoomed) units
	var collapsed: bool = f.get_meta("collapsed", false)
	if e is InputEventMouseMotion:
		if not resizing.is_empty():
			drag_frame_edge(f.position_offset + e.position)
			f.accept_event()
			return
		var on := _frame_edges(f, e.position, grab, bar_bottom) if not collapsed else {}
		if on.is_empty():
			f.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if e.position.y <= bar_bottom else Control.CURSOR_ARROW
		elif on["bottom"] and (on["left"] or on["right"]):
			f.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE if on["right"] else Control.CURSOR_BDIAGSIZE
		elif on["bottom"]:
			f.mouse_default_cursor_shape = Control.CURSOR_VSIZE
		else:
			f.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		return
	if not (e is InputEventMouseButton) or e.button_index != MOUSE_BUTTON_LEFT:
		return
	if e.pressed:
		var on := _frame_edges(f, e.position, grab, bar_bottom) if not collapsed else {}
		if not on.is_empty():
			resizing = on
			resizing["frame"] = f
			f.accept_event()  # don't let Godot start moving the box
		elif e.position.y <= bar_bottom:
			_bar_press = get_global_mouse_position()
	else:
		if not resizing.is_empty():
			resizing = {}
			ed.dialogue.commit()
			f.accept_event()
		elif _bar_press != Vector2.INF:
			var moved := get_global_mouse_position().distance_to(_bar_press)
			_bar_press = Vector2.INF
			if moved < GROUP_CLICK_SLOP and e.position.y <= bar_bottom:
				set_collapsed(f, not collapsed)
				ed.dialogue.commit()
				# Godot selects a box when its title bar is pressed; a click that folds or
				# opens it shouldn't leave it selected (dragging the bar still does).
				f.set_deferred("selected", false)


## Which edges of the box the point (box's own units) is on: {} when none.
## The top edge is the title bar, which is for moving the box.
func _frame_edges(f: GraphFrame, p: Vector2, grab: float, bar_bottom: float) -> Dictionary:
	if p.y <= bar_bottom:
		return {}
	var left := p.x <= grab
	var right := p.x >= f.size.x - grab
	var bottom := p.y >= f.size.y - grab
	if not (left or right or bottom):
		return {}
	return {"left": left, "right": right, "bottom": bottom}


## Dragging a box's edge to the point (graph units): the box can grow past its nodes,
## never shrink into them.
func drag_frame_edge(p: Vector2) -> void:
	var f: GraphFrame = resizing["frame"]
	var fit := frame_fit_rect(f)
	var extra: Dictionary = f.get_meta("extra", {}).duplicate()
	if resizing["left"]:
		extra["left"] = maxf(0.0, fit.position.x - p.x)
	if resizing["right"]:
		extra["right"] = maxf(0.0, p.x - fit.end.x)
	if resizing["bottom"]:
		extra["bottom"] = maxf(0.0, p.y - fit.end.y)
	f.set_meta("extra", extra)
	fit_frames()


## A left click (not a drag) anywhere inside an open group's box, but not on a node or a
## wire, selects the box (e.g. for Ctrl+T). Godot passes clicks in the middle of a box on
## to the canvas, so this watches them before Godot does; Godot still gets the click
## (so dragging there still draws a selection rectangle), and the box is selected after.
## `at` is where the click is on screen; it is the mouse position unless a test passes one.
func catch_box_click(event: InputEventMouse, at := Vector2.INF) -> void:
	if not (event is InputEventMouseButton) or event.button_index != MOUSE_BUTTON_LEFT:
		return
	if at == Vector2.INF:
		at = get_global_mouse_position()
	if event.pressed:
		_box_click = {}
		if not ed.graph.get_global_rect().has_point(at) or ed.node_under_mouse(at) != null or over_group_title(at):
			return
		var f := frame_under_mouse(at)
		if f != null and not f.get_meta("collapsed", false) and not event.ctrl_pressed and not event.shift_pressed:
			_box_click = {"frame": f, "at": event.position}
	elif not _box_click.is_empty():
		var f: GraphFrame = _box_click["frame"]
		var moved: float = event.position.distance_to(_box_click["at"])
		_box_click = {}
		if moved < GROUP_CLICK_SLOP and is_instance_valid(f):
			ed.graph.set_selected.call_deferred(f)


## How far a box was dragged bigger, for the CSV: "left|right|bottom", or "" when not at all.
func box_text(f: GraphFrame) -> String:
	var extra: Dictionary = f.get_meta("extra", {})
	var l := roundi(float(extra.get("left", 0.0)))
	var r := roundi(float(extra.get("right", 0.0)))
	var b := roundi(float(extra.get("bottom", 0.0)))
	if l == 0 and r == 0 and b == 0:
		return ""
	return "%d|%d|%d" % [l, r, b]


func box_from_text(text: String) -> Dictionary:
	var parts := text.split("|")
	var num := func(i: int) -> float: return maxf(0.0, float(parts[i])) if i < parts.size() and parts[i].is_valid_float() else 0.0
	return {"left": num.call(0), "right": num.call(1), "bottom": num.call(2)}


## Put a node in a group ("" = no group). Empty groups disappear.
func set_group(node, group: String, color_hex := "") -> void:
	var old := group_of(node)
	if old == group:
		return
	if old != "" and boxes.has(old):
		set_collapsed(boxes[old], false)  # a node can't leave a folded box
		detach(node)
	node.set_meta("group", group)
	if group != "":
		var f := _ensure_group(group, color_hex)
		set_collapsed(f, false)
		ed.graph.attach_graph_element_to_frame(node.name, f.name)
		style_frame(f)
	if old != "" and boxes.has(old):
		style_frame(boxes[old])
	remove_empty_groups()


## Take a node out of its box (a node in a folded group is already out of it).
func detach(node) -> void:
	if ed.graph.get_element_frame(node.name) != null:
		ed.graph.detach_graph_element_from_frame(node.name)


func remove_empty_groups() -> void:
	for group in boxes.keys():
		if group_nodes(group).is_empty():
			var f: GraphFrame = boxes[group]
			boxes.erase(group)
			ed.graph.remove_child(f)
			f.queue_free()


func clear_groups() -> void:
	for n in ed.dialogue_nodes():
		if group_of(n) != "":
			detach(n)
			n.set_meta("group", "")
	for f in boxes.values():
		ed.graph.remove_child(f)
		f.queue_free()
	boxes.clear()


## Ctrl+G: put the selected nodes in a group (a new one, or one you name that exists).
func group_selected() -> void:
	var nodes := ed.selected_nodes()
	if nodes.is_empty():
		ed.set_status("Select the nodes to group first")
		return
	var start := "Group %d" % (boxes.size() + 1)
	_ask_group_name("Group %d node(s)" % nodes.size(), start, func(group: String):
		for n in nodes:
			if is_instance_valid(n):
				set_group(n, group)
		ed.dialogue.commit()
		ed.set_status("%d node(s) in group '%s'" % [nodes.size(), group]))


func ungroup_selected() -> void:
	var nodes := ed.selected_nodes().filter(func(n): return group_of(n) != "")
	for n in nodes:
		set_group(n, "")
	if not nodes.is_empty():
		ed.dialogue.commit()
		ed.set_status("%d node(s) taken out of their group" % nodes.size())


## Nodes dragged onto a group's box join it (Godot asks when they're dropped there).
func on_dropped_on_group(elements: Array, frame: StringName) -> void:
	var f := ed.graph.get_node_or_null(NodePath(str(frame))) as GraphFrame
	if f == null:
		return
	var count := 0
	for e in elements:
		var node = e if e is Node else ed.graph.get_node_or_null(NodePath(str(e)))
		if node is GraphNode:
			set_group(node, str(f.get_meta("group")))
			count += 1
	if count > 0:
		ed.dialogue.commit()
		ed.set_status("%d node(s) added to '%s'" % [count, f.get_meta("group")])


## After dragging: a grouped node dropped well away from the rest of its group leaves it.
## Called when a drag ends, before the undo step is stored.
func check_dragged_out() -> void:
	for n in ed.selected_nodes():
		var group := group_of(n)
		if group == "" or is_folded(n):
			continue
		var others := group_nodes(group).filter(func(o): return not o.selected)
		if others.is_empty():
			continue  # the whole group was moved
		var r := Rect2(others[0].position_offset, others[0].size)
		for o in others:
			r = r.merge(Rect2(o.position_offset, o.size))
		if not Rect2(n.position_offset, n.size).intersects(r.grow(DRAG_OUT_MARGIN)):
			set_group(n, "")
			ed.set_status("%s left group '%s'" % [n.get_id(), group])


func on_end_node_move() -> void:
	check_dragged_out()
	for f in boxes.values():
		if f.get_meta("collapsed", false):
			stack_hidden(f)
	ed.dialogue.commit()


# ------------------------------------------------------------------- collapse

## Fold a group into one small block (its nodes are hidden), or unfold it.
## The nodes keep their places: where they were is remembered relative to the box,
## so moving the folded block moves them too.
func set_collapsed(f: GraphFrame, collapsed: bool) -> void:
	if f.get_meta("collapsed", false) == collapsed:
		return
	var group := str(f.get_meta("group"))
	var nodes := group_nodes(group)
	if collapsed:
		# The block sits centred on where the group's nodes are.
		var bounds := Rect2()
		for i in nodes.size():
			var r := Rect2(nodes[i].position_offset, nodes[i].size)
			bounds = r if i == 0 else bounds.merge(r)
		var at := (bounds.get_center() - COLLAPSED_SIZE / 2.0).round() if not nodes.is_empty() else f.position_offset
		f.set_meta("collapsed_at", at)
		for n in nodes:
			n.set_meta("expanded_pos", n.position_offset)
			n.selected = false
			n.modulate = Color(1, 1, 1, 0)  # see FOLD_PARK
			detach(n)  # otherwise Godot keeps fitting (and moving) the box around the hidden nodes
		f.set_meta("collapsed", true)
		f.position_offset = at
		f.size = COLLAPSED_SIZE
		stack_hidden(f)
	else:
		var delta: Vector2 = f.position_offset - f.get_meta("collapsed_at", f.position_offset)
		# Open first: attaching the nodes makes Godot refit (move) the box, and a move of a
		# folded box would park the nodes again (see position_offset_changed in _ensure_group).
		f.set_meta("collapsed", false)
		for n in nodes:
			n.position_offset = n.get_meta("expanded_pos", n.position_offset) + delta
			n.remove_meta("expanded_pos")
			n.modulate = Color.WHITE
			ed.graph.attach_graph_element_to_frame(n.name, f.name)
		f.remove_meta("collapsed_at")
	f.set_meta("collapsed", collapsed)
	style_frame(f)
	Log.d("group", "Group '%s' %s" % [group, "collapsed" if collapsed else "expanded"])


## Park the nodes of a folded group out of sight (see FOLD_PARK). They move along with
## the block, so each block's nodes have their own spot; their wires are drawn to the
## block by wire_graph.gd.
func stack_hidden(f: GraphFrame) -> void:
	for n in group_nodes(str(f.get_meta("group"))):
		n.position_offset = f.position_offset + FOLD_PARK


## Is this node inside a folded group (parked out of sight)?
func is_folded(node) -> bool:
	return node.has_meta("expanded_pos")


## Where a node really is: for a node in a folded group, where it will be when unfolded.
func node_pos(node) -> Vector2:
	if not node.has_meta("expanded_pos"):
		return node.position_offset
	var f: GraphFrame = boxes.get(group_of(node))
	var delta := Vector2.ZERO
	if f and f.has_meta("collapsed_at"):
		delta = f.position_offset - f.get_meta("collapsed_at")
	return node.get_meta("expanded_pos") + delta


## Show a node that sits in a folded group (for Find, Problems and following wires).
func reveal(node) -> void:
	var group := group_of(node)
	if is_folded(node) and boxes.has(group):
		set_collapsed(boxes[group], false)


# ------------------------------------------------------------- the group menu

func frame_under_mouse(mouse := Vector2.INF) -> GraphFrame:
	if mouse == Vector2.INF:
		mouse = get_global_mouse_position()
	for f in boxes.values():
		if f.get_global_rect().has_point(mouse):
			return f
	return null


func selected_frame() -> GraphFrame:
	for f in boxes.values():
		if f.selected:
			return f
	return null


func open_group_menu(f: GraphFrame) -> void:
	_menu_frame = f
	group_menu.clear()
	var collapsed: bool = f.get_meta("collapsed", false)
	group_menu.add_separator("Group: %s" % f.get_meta("group"))
	group_menu.add_item("Rename...", GroupItem.RENAME)
	group_menu.add_submenu_node_item("Colour", group_color_menu)
	group_menu.add_item("Open" if collapsed else "Fold", GroupItem.COLLAPSE)
	if not collapsed:
		group_menu.add_item("Tidy inside    (select the box, Ctrl+T)", GroupItem.TIDY_INSIDE)
		group_menu.add_item("Select its nodes", GroupItem.SELECT)
	group_menu.add_item("Unlock group" if ed.locks.group_locked(f) == 2 else "Lock group (Tidy leaves it alone)", GroupItem.LOCK)
	group_menu.add_separator()
	group_menu.add_item("Ungroup (keep the nodes)", GroupItem.UNGROUP)
	ed.popup_at_mouse(group_menu)


func _on_group_menu_item(id: int) -> void:
	var f := _menu_frame
	if f == null or not is_instance_valid(f):
		return
	var group := str(f.get_meta("group"))
	if id >= GroupItem.COLOR:
		_set_frame_color(f, GROUP_COLORS[id - GroupItem.COLOR])
		ed.dialogue.commit()
		return
	match id:
		GroupItem.RENAME:
			_ask_group_name("Rename group", group, func(new_name: String):
				if new_name == group or boxes.has(new_name):
					ed.set_status("There is already a group called '%s'" % new_name)
					return
				boxes.erase(group)
				boxes[new_name] = f
				f.set_meta("group", new_name)
				for n in group_nodes(group):
					n.set_meta("group", new_name)
				style_frame(f)
				ed.dialogue.commit())
		GroupItem.COLLAPSE:
			set_collapsed(f, not f.get_meta("collapsed", false))
			ed.dialogue.commit()
		GroupItem.TIDY_INSIDE:
			ed.tidying.tidy_group(f)
		GroupItem.SELECT:
			ed.select_all_nodes(false)
			for n in group_nodes(group):
				n.selected = true
		GroupItem.LOCK:
			var lock := ed.locks.group_locked(f) != 2
			for n in group_nodes(group):
				ed.locks.set_locked(n, lock)
			ed.dialogue.commit()
			ed.set_status("Group '%s' %s" % [group, "locked" if lock else "unlocked"])
		GroupItem.UNGROUP:
			set_collapsed(f, false)
			for n in group_nodes(group):
				set_group(n, "")
			ed.dialogue.commit()
			ed.set_status("Group '%s' removed; its nodes stay" % group)


# ------------------------------------------------------------- saving / undo

## The groups' colours and folded state (for undo and copy/paste).
func groups_data() -> Dictionary:
	var out := {}
	for group in boxes:
		var f: GraphFrame = boxes[group]
		out[group] = {"color": f.get_meta("color"), "collapsed": f.get_meta("collapsed", false),
				"extra": f.get_meta("extra", {}).duplicate()}
	return out


## After the nodes are built: fold the groups that were folded.
func apply_groups_data(groups: Dictionary) -> void:
	for group in groups:
		if boxes.has(group):
			_set_frame_color(boxes[group], str(groups[group].get("color", "")))
			var extra = groups[group].get("extra", {})
			if extra is Dictionary and not extra.is_empty():
				boxes[group].set_meta("extra", extra.duplicate())
			fit_frames()
			if groups[group].get("collapsed", false):
				set_collapsed(boxes[group], true)


## The title bar of a group's box is for dragging the box, even with a wire behind it.
func over_group_title(mouse := Vector2.INF) -> bool:
	if mouse == Vector2.INF:
		mouse = get_global_mouse_position()
	for f in boxes.values():
		var r: Rect2 = f.get_global_rect()
		var bar_bottom: float = f.get_titlebar_hbox().get_global_rect().end.y + 6.0 * ed.graph.zoom
		if Rect2(r.position, Vector2(r.size.x, bar_bottom - r.position.y)).has_point(mouse):
			return true
	return false
