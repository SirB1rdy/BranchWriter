extends Control
class_name BWCanvas
## The canvas you work on: what's under the mouse and right-clicking it, zoom, the fading grid,
## and sharp text when you zoom in. (Drawing the wires is in wire_graph.gd.)
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor

var graph: BWDialogue.WireGraph:  # the open dialogue's
	get: return ed.graph


# ============================================================================
# Mouse
# ============================================================================

var _swallow_right_release := false  # the release after a Ctrl+right-click delete


## Right-click on empty canvas opens the canvas menu, on a node the node menu
## (except inside a text box, which has its own copy/paste menu).
## Ctrl+right-click on a node deletes it.
func handle_right_click(mb: InputEventMouseButton) -> void:
	if not mb.pressed and _swallow_right_release:
		# the node under the mouse was just deleted; don't open the menu on release
		_swallow_right_release = false
		get_viewport().set_input_as_handled()
		return
	if not mouse_over():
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
			ed.nodes.delete(node)
		return
	if node != null:
		if _mouse_over_text_box(node):
			return  # let the text box show its own copy/paste menu
		get_viewport().set_input_as_handled()
		if not mb.pressed:
			ed.menus.open_node_menu(node)
		return
	var wire := ed.wire_follow.wire_under_mouse()
	if not wire.is_empty():  # a wire: its menu, or Ctrl+right-click deletes it
		get_viewport().set_input_as_handled()
		if ctrl:
			if mb.pressed:
				_swallow_right_release = true
				ed.wire_follow.delete_wire(wire)
		elif not mb.pressed:
			ed.wire_follow.open_wire_menu(wire)
		return
	get_viewport().set_input_as_handled()
	var frame := ed.grouping.frame_under_mouse()
	if not mb.pressed:  # open on release, so the same click can't pick a menu item
		if frame:
			ed.grouping.open_group_menu(frame)
		else:
			ed.menus.open_canvas_menu()


## Clicking empty canvas takes the keyboard focus away from text fields, so Space/N make a
## node again instead of typing. (Hovering and clicking wires: wire_follow.gd.)
func on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		# nodes are drawn over the wires, so a wire behind a node can't be hovered
		ed.wire_follow.hover_wire_at(event.position if node_under_mouse() == null else Vector2(-INF, -INF))
	elif event is InputEventMouseButton and event.pressed:
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		ed.dialogue.pinned_wire = {}  # any click ends the highlight of a followed wire
		# (a click on a wire is followed in ed.wire_follow.catch_wire_click; a press that gets
		# here on a wire is a drag that was handed back to Godot, so it picks the wire up)
		ed.wire_follow.refresh_lit_wires.call_deferred()


func mouse_over() -> bool:
	return graph.get_global_rect().has_point(get_global_mouse_position())


func node_under_mouse(mouse := Vector2.INF):
	if mouse == Vector2.INF:
		mouse = get_global_mouse_position()
	var nodes := ed.nodes.all()
	nodes.reverse()  # the last child is drawn on top
	for node in nodes:
		if not ed.grouping.is_folded(node) and node.get_global_rect().has_point(mouse):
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
# Canvas view: positions, zoom and the fading grid
# ============================================================================

## The small grid fades out when its lines get closer together than this (in pixels).
const GRID_FADE_START := 6.0     # fully hidden below this spacing
const GRID_FADE_END := 14.0      # fully visible above this spacing
var _grid_minor_base := Color.WHITE  # the theme's own colour for the small grid


## Take the theme's colours for the lit wires and the grid.
func restyle() -> void:
	graph.add_theme_color_override("activity", BWTheme.colour("colour.wire.lit"))
	graph.remove_theme_color_override("grid_minor")
	_grid_minor_base = graph.get_theme_color("grid_minor")
	ed.dialogue.last_zoom = -1.0  # _process() sets the grid and the wire thickness again


func centre() -> Vector2:
	return (graph.scroll_offset + graph.size / 2.0) / graph.zoom


func mouse_pos() -> Vector2:
	return (graph.scroll_offset + graph.get_local_mouse_position()) / graph.zoom


## factor > 0: multiply the zoom; 0: back to 100%.
func zoom_by(factor: float) -> void:
	graph.zoom = 1.0 if factor == 0.0 else graph.zoom * factor


## Fade the small grid lines out when zoomed far out, so it doesn't look like noise.
func _process(_delta: float) -> void:
	if graph.is_layout_dirty():  # (only when something moved: the boxes follow their nodes)
		ed.grouping.fit_frames()
	_sharpen()
	if is_equal_approx(graph.zoom, ed.dialogue.last_zoom):
		return
	ed.dialogue.last_zoom = graph.zoom
	ed.status_bar.queue_counts()  # (the zoom in the status bar)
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


## The canvas only scrolls by panning; hide both of its scrollbars.
## (They're internal children of GraphEdit, so they're made invisible rather than removed.)
func hide_scrollbars(parent: Node = null) -> void:
	if parent == null:
		parent = graph
	for child in parent.get_children(true):  # true: include Godot's internal children
		if child is ScrollBar:  # both HScrollBar and VScrollBar
			child.self_modulate = Color.TRANSPARENT
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
			Log.d("start", "%s hidden" % child.get_class())
		else:
			hide_scrollbars(child)
