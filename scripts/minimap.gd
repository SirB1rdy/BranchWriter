## Minimap for the canvas. Unlike Godot's built-in one, it has a fixed zoom, so zooming
## the canvas only changes the size of the view box; the map pans to keep the view on it.
## Click or drag on it to move the camera there.
extends Control

const WIDTH := 240.0           # the map box; its height follows the canvas shape
const ZOOM_OUT := 1.5            # map shows this many times the canvas at its furthest zoom-out
const PADDING := 40.0           # graph units kept between the view box and the map edge
# (its colours come from the theme: colour.minimap.*)

var graph: GraphEdit
var _bounds := Rect2()          # graph-space area the map shows
var _scale := 1.0
var _origin := Vector2.ZERO     # where _bounds.position lands on the map
var _dragging := false
var _center := Vector2.ZERO    # graph-space point in the middle of the map
var _has_center := false
var _last_state := 0            # hash of what the map shows; redraw only when it changes


func _init(target: GraphEdit) -> void:
	graph = target
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	graph.node_selected.connect(func(_n): _selection += 1)
	graph.node_deselected.connect(func(_n): _selection += 1)


var _selection := 0  # goes up when the selection changes (selected nodes are outlined)


func _process(_delta: float) -> void:
	if not visible:
		return
	# Give the box the same shape as the canvas, so the map isn't squeezed into
	# a box of a different shape. The width stays fixed; the height follows.
	if graph.size.x > 0.0:
		var h := roundf(WIDTH * graph.size.y / graph.size.x)
		if not is_equal_approx(offset_bottom - offset_top, h):
			offset_top = offset_bottom - h
	var state := _state_hash()
	if state != _last_state:
		_last_state = state
		queue_redraw()


## A fingerprint of everything drawn: camera, sizes, and the canvas's counters for when the
## layout (places, sizes) and the content (wires, colours) change, and the selection.
## Cheap, so it can be checked every frame without going through every node.
func _state_hash() -> int:
	var parts := [graph.scroll_offset, graph.zoom, graph.size, size, _dragging, _selection,
			graph.get("layout_version"), graph.get("content_version")]
	return hash(parts)


func _nodes() -> Array[GraphNode]:
	var out: Array[GraphNode] = []
	for child in graph.get_children():
		if child is GraphNode and child.visible and not child.has_meta("expanded_pos"):  # (not nodes in a folded group)
			out.append(child)
	return out


## The map has one fixed zoom: it shows ZOOM_OUT times as much as the canvas does when
## fully zoomed out (graph.zoom_min). It never rescales; it only pans, just far enough to keep the
## part of the canvas you're looking at on the map.
func _update_transform(nodes: Array[GraphNode]) -> void:
	var span := graph.size / graph.zoom_min * ZOOM_OUT
	if span.x <= 0.0 or span.y <= 0.0:
		return
	var view := Rect2(graph.scroll_offset / graph.zoom, graph.size / graph.zoom)
	if not _has_center:
		# First time: centre the map on the nodes (or on the view if there are none).
		_center = view.get_center()
		if not nodes.is_empty():
			var r := Rect2(nodes[0].position_offset, nodes[0].size)
			for n in nodes:
				r = r.merge(Rect2(n.position_offset, n.size))
			_center = r.get_center()
		_has_center = true
	if not _dragging:  # hold the map still while you drag on it
		_center.x = _follow(_center.x, span.x, view.position.x, view.end.x)
		_center.y = _follow(_center.y, span.y, view.position.y, view.end.y)
	_bounds = Rect2(_center - span / 2.0, span)
	_scale = minf(size.x / span.x, size.y / span.y)
	_origin = (size - span * _scale) / 2.0


## Move a map centre (one axis) just enough that [lo, hi] fits inside the map.
func _follow(center: float, span: float, lo: float, hi: float) -> float:
	var margin := minf(PADDING, maxf(0.0, (span - (hi - lo)) / 2.0))
	var left := center - span / 2.0
	if lo - margin < left:
		center += (lo - margin) - left
	elif hi + margin > left + span:
		center += (hi + margin) - (left + span)
	return center


func _to_map(p: Vector2) -> Vector2:
	return _origin + (p - _bounds.position) * _scale


func _to_graph(p: Vector2) -> Vector2:
	return (p - _origin) / _scale + _bounds.position


func _draw() -> void:
	var nodes := _nodes()
	_update_transform(nodes)
	draw_rect(Rect2(Vector2.ZERO, size), BWTheme.colour("colour.minimap.background"))

	var by_name := {}
	for n in nodes:
		by_name[str(n.name)] = n
	var wire_colour := BWTheme.colour("colour.minimap.wire")
	for c in graph.get_connection_list():
		var a: GraphNode = by_name.get(str(c["from_node"]))
		var b: GraphNode = by_name.get(str(c["to_node"]))
		if a and b:
			var from := _to_map(a.position_offset + Vector2(a.size.x, a.size.y / 2.0))
			var to := _to_map(b.position_offset + Vector2(0, b.size.y / 2.0))
			draw_line(from, to, wire_colour, 1.0, true)

	for n in nodes:
		var r := Rect2(_to_map(n.position_offset), n.size * _scale)
		var col: Color = n.call("get_color") if n.has_method("get_color") else Color.GRAY
		draw_rect(r, col.darkened(0.2))
		if n.selected:
			draw_rect(r, BWTheme.colour("colour.minimap.selected"), false, 1.0)

	# The part of the canvas that is on screen right now.
	var view := Rect2(graph.scroll_offset / graph.zoom, graph.size / graph.zoom)
	var vr := Rect2(_to_map(view.position), view.size * _scale)
	draw_rect(vr, BWTheme.colour("colour.minimap.view"), false, 1.5)
	draw_rect(Rect2(Vector2.ZERO, size), BWTheme.colour("colour.minimap.border"), false, 1.0)


## The theme changed: draw again even though the chart didn't change.
func restyle() -> void:
	_last_state = 0
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_center_on(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_center_on(event.position)
		accept_event()


## Move the camera so the clicked point is in the middle of the screen.
func _center_on(map_pos: Vector2) -> void:
	graph.scroll_offset = _to_graph(map_pos) * graph.zoom - graph.size / 2.0
