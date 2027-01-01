extends GraphEdit
## The canvas: Godot's GraphEdit, but a wire that goes back (to a node further left,
## like a "Back" option returning to a hub) is drawn around the nodes between its two
## ends instead of as a curve straight through them: out to the right, up or down to
## the nearest free gap between the nodes (or over the top / under the bottom when
## there's none), across, and into its entry from the left. Forward wires stay curves.
## Loops that share a gap get their own lanes, and their up/down runs beside a column get
## their own tracks. A group's box counts as one big obstacle unless one of the wire's
## ends is inside it, and its title bar always does. View > Loop wires around nodes turns it off.
##
## Wires of a folded group (a GraphFrame with meta "collapsed"; its nodes are parked out of sight) are
## drawn to the block instead of to the hidden nodes: into its left edge, out of its
## right edge. Wires between two nodes of the same folded group aren't drawn.

const LOOP_OUT := 24.0      # how far a loop wire runs out sideways before it turns
const LOOP_CLEAR := 36.0    # space above the highest / below the lowest node
const LOOP_MARGIN := 14.0   # space kept between a lane and a node
const LOOP_LANE := 16.0     # space between two lanes (also between side-by-side vertical runs)
const LOOP_STACK := 4       # at most this many vertical runs side by side; more share the outer one
const LOOP_CORNER := 12.0   # corner rounding
const CURVE_STAGES := 5     # same as Godot's own curved wires
var loops_over := true

const FOLDED_WIRE_Y := 0.72  # where wires meet a folded block, as a part of its height

var _lanes := {}            # wire key -> {"y": its lane, "ox": x of its run at the exit, "ix": at the entry} (zoom 1)
var _lanes_valid := false   # the lanes are worked out again only after something moved or changed
var _obstacles: Array[Rect2] = []  # nodes, group boxes and folded blocks (zoom 1), rebuilt with the lanes
var _is_box: Array[bool] = []      # for each obstacle: is it an open group's box?
var _cells := {}                   # x cell -> indexes of the obstacles that reach into it (see _near())
var _by_top := PackedInt32Array()  # the obstacles' indexes, highest first (see _lane_options())
const CELL := 256.0
var _moving := false               # something moved this frame (the lanes wait until it stops)
var _layout_dirty := true          # a node or box moved, changed size or was shown/hidden
var _built_wires := 0              # hash of the wire list when the lanes were last worked out

## Emitted once per frame in which nodes or boxes moved, changed size or were shown/hidden.
signal layout_changed
## Go up when the layout changed / when the chart's content changed (dialogue.gd bumps that one
## after every change); the minimap redraws when either does, instead of checking every node.
var layout_version := 0
var content_version := 0


func is_layout_dirty() -> bool:
	return _layout_dirty

## Wires far outside the view aren't worked out or drawn. The area around the view that
## was drawn last time (zoom 1); scrolling out of it draws the wires there.
var _drawn_area := Rect2()
var _cull := true
## Each wire's points, until something changes (lanes, the drawn area, the zoom). Godot
## asks for every wire again whenever the view scrolls (except while panning with the
## mouse), although a wire's points don't depend on the scroll; this answers from memory.
var _line_cache := {}
var _out_ends := {}         # point key of an exit of a hidden node -> [point on the block's right edge, block]
var _in_ends := {}          # point key of an entry of a hidden node -> [point on the block's left edge, block]


## Redraw every wire. Godot only redraws the wires of nodes that moved, but a loop's
## lane depends on every node it passes over.
func refresh_wires() -> void:
	_lanes_valid = false
	_redraw_lines()


## Make Godot ask for every wire's points again (the lanes are kept). Changing the
## curvature does that. Two real changes, because setting the same value may be skipped.
func _redraw_lines() -> void:
	_line_cache.clear()
	_drawn_area = _view_rect().grow_individual(size.x / _z(), size.y / _z(), size.x / _z(), size.y / _z())
	var c := connection_lines_curvature
	connection_lines_curvature = c + 0.001
	connection_lines_curvature = c


func _z() -> float:
	return zoom if zoom > 0.0 else 1.0


## What you see of the chart, in graph coordinates (zoom 1).
func _view_rect() -> Rect2:
	return Rect2(scroll_offset / _z(), size / _z())


## Every wire as it's drawn, also the ones far outside the view (for the developer checks).
func wire_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	_cull = false
	var pts := _get_connection_line(from_position, to_position)
	_cull = true
	return pts


## The lanes are worked out again the next time a wire is drawn.
func invalidate_lanes() -> void:
	_lanes_valid = false
	_line_cache.clear()


## When any node or box moved or changed size (dragging, Tidy, folding, a box following
## its nodes...), redraw every wire: a loop's route depends on everything it passes, and
## Godot only redraws the wires of the nodes that moved. While things keep moving, only
## those are redrawn (Godot does that), and the other loops keep their lanes; everything
## is worked out again once, in the first frame nothing moves.
func _ready() -> void:
	child_entered_tree.connect(_on_child_entered)


## Every node and box tells when it moves, changes size or is shown or hidden; nothing has
## to be checked every frame.
func _on_child_entered(child: Node) -> void:
	if child is GraphElement and child.get_parent() == self:
		child.position_offset_changed.connect(_mark_layout)
		child.resized.connect(_mark_layout)
		child.visibility_changed.connect(_mark_layout)
		child.tree_exited.connect(_mark_layout)
		_mark_layout()


func _mark_layout() -> void:
	_layout_dirty = true


func _process(_delta: float) -> void:
	if _layout_dirty:
		_layout_dirty = false
		_moving = true  # Godot redraws the wires of what moved itself
		layout_version += 1
		layout_changed.emit()
	elif _moving:
		_moving = false
		refresh_wires()
	elif not _drawn_area.encloses(_view_rect()):
		_redraw_lines()  # scrolled or zoomed out past what was drawn


## After the wires changed (an undo step): only when they really did, the lanes are
## worked out again (typing in a node changes nothing about the wires).
func wires_maybe_changed() -> void:
	if hash(get_connection_list()) != _built_wires:
		refresh_wires()


## Godot asks this for the points of every wire (drawing, clicking on it, box select).
## The positions are graph positions times the zoom.
func _get_connection_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	var key := Vector4(from_position.x, from_position.y, to_position.x, to_position.y)
	var pts: PackedVector2Array
	if _cull and _lanes_valid and _line_cache.has(key):
		pts = _line_cache[key]
	else:
		pts = _connection_line(from_position, to_position)
		if _cull:
			_line_cache[key] = pts
	return pts


func _connection_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	var z := _z()
	var a := from_position / z
	var b := to_position / z
	if not _lanes_valid:
		_build_lanes()
	# A wire of a folded group goes to / from the block.
	var out_end: Array = _out_ends.get(_pt_key(a), [])
	var in_end: Array = _in_ends.get(_pt_key(b), [])
	if not out_end.is_empty() and not in_end.is_empty() and out_end[1] == in_end[1]:
		return PackedVector2Array([from_position, from_position])  # inside one folded block: not drawn
	if not out_end.is_empty():
		a = out_end[0]
	if not in_end.is_empty():
		b = in_end[0]
	if not loops_over or b.x > a.x - 1.0:
		if _cull:  # (a curve stays inside the box around its ends, plus its bend)
			var reach := absf(b.x - a.x) * connection_lines_curvature
			if not Rect2(a, Vector2.ZERO).expand(b).grow_individual(0, 0, reach, 0).grow(8.0).intersects(_drawn_area):
				return PackedVector2Array([from_position, from_position])
		return _curve(a * z, b * z)
	var lane: Dictionary = _lanes.get(_key(a, b), {})
	var lane_y: float = lane.get("y", _best_lane(a, b)["y"])
	var ox: float = lane.get("ox", a.x + LOOP_OUT)
	var ix: float = lane.get("ix", b.x - LOOP_OUT)
	if _cull and not Rect2(a, Vector2.ZERO).expand(b).expand(Vector2(ox, lane_y)).expand(Vector2(ix, lane_y)) \
			.grow(LOOP_CORNER).intersects(_drawn_area):
		return PackedVector2Array([from_position, from_position])
	var corners := PackedVector2Array([
		a, Vector2(ox, a.y), Vector2(ox, lane_y),
		Vector2(ix, lane_y), Vector2(ix, b.y), b,
	])
	var out := _rounded(corners)
	for i in out.size():
		out[i] *= z
	return out


## Godot's own curved wire.
func _curve(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	var offset := absf(to_position.x - from_position.x) * connection_lines_curvature
	var curve := Curve2D.new()
	curve.add_point(from_position)
	curve.set_point_out(0, Vector2(offset, 0))
	curve.add_point(to_position)
	curve.set_point_in(1, Vector2(-offset, 0))
	if connection_lines_curvature > 0.0:
		return curve.tessellate(CURVE_STAGES, 2.0)
	return curve.tessellate(1)


## The lanes of all loop wires, worked out together so they don't lie on top of each other.
func _build_lanes() -> void:
	_lanes_valid = true
	_line_cache.clear()
	_lanes.clear()
	_built_wires = hash(get_connection_list())
	_out_ends.clear()
	_in_ends.clear()
	_obstacles.clear()
	_is_box.clear()
	for child in get_children():
		if child is GraphElement and child.visible and not child.has_meta("expanded_pos"):  # (not nodes in a folded group)
			_obstacles.append(Rect2(child.position_offset, child.size))
			var open_box: bool = child is GraphFrame and not child.get_meta("collapsed", false)
			_is_box.append(open_box)
			if open_box:
				# Its title bar is always in the way, also for wires inside the group, so
				# loop wires never run over it (you click there to fold and to drag the box).
				var bar_h: float = child.get_titlebar_hbox().get_combined_minimum_size().y + 12.0
				_obstacles.append(Rect2(child.position_offset, Vector2(child.size.x, bar_h)))
				_is_box.append(false)
	var order := range(_obstacles.size())
	order.sort_custom(func(p, q): return _obstacles[p].position.y < _obstacles[q].position.y)
	_by_top = PackedInt32Array(order)
	_cells.clear()
	for i in _obstacles.size():
		var r := _obstacles[i]
		for cell in range(floori(r.position.x / CELL), floori(r.end.x / CELL) + 1):
			if not _cells.has(cell):
				_cells[cell] = []
			_cells[cell].append(i)
	var folded := {}  # group name -> its folded block
	for child in get_children():
		if child is GraphFrame and child.get_meta("collapsed", false):
			folded[str(child.get_meta("group", ""))] = child
	var loops := []
	for c in get_connection_list():
		var from_node := get_node_or_null(NodePath(str(c["from_node"]))) as GraphNode
		var to_node := get_node_or_null(NodePath(str(c["to_node"]))) as GraphNode
		if from_node == null or to_node == null:
			continue
		var a := from_node.position_offset + out_dot(from_node, c["from_port"])
		var b := to_node.position_offset + in_dot(to_node, c["to_port"])
		var from_block: GraphFrame = _folded_block(from_node, folded)
		var to_block: GraphFrame = _folded_block(to_node, folded)
		if from_block != null:
			var edge := from_block.position_offset + Vector2(from_block.size.x, from_block.size.y * FOLDED_WIRE_Y)
			_out_ends[_pt_key(a)] = [edge, from_block]
			a = edge
		if to_block != null:
			var edge := _block_left(to_block)
			_in_ends[_pt_key(b)] = [edge, to_block]
			b = edge
		if from_block != null and from_block == to_block:
			continue
		if b.x > a.x - 1.0:
			continue
		loops.append({"a": a, "b": b, "x0": b.x - LOOP_OUT, "x1": a.x + LOOP_OUT})
	# Shorter loops first: they get the lanes nearest their gap's middle.
	loops.sort_custom(func(p, q):
		var wp: float = p["x1"] - p["x0"]
		var wq: float = q["x1"] - q["x0"]
		return wp < wq if not is_equal_approx(wp, wq) else p["a"].y < q["a"].y)
	var placed := []
	for w in loops:
		# Try the routes from best to worst; in each, the spots 0, +1, -1, +2, -2, ...
		# lanes away from its middle. The first spot no other loop uses wins, so two
		# loops only share a line when there's no room anywhere.
		var options := _lane_options(w["a"], w["b"])
		var y: float = options[0]["y"]
		var found := false
		for o in options:
			for k in 12:
				var step := int((k + 1) / 2.0) * (1 if k % 2 == 1 else -1)
				var t: float = o["y"] + step * LOOP_LANE
				if t < o["lo"] + LOOP_LANE * 0.5 or t > o["hi"] - LOOP_LANE * 0.5:
					continue
				var free := true
				for p in placed:
					if p["x0"] < w["x1"] and w["x0"] < p["x1"] and absf(p["y"] - t) < LOOP_LANE * 0.9:
						free = false
						break
				if free:
					y = t
					found = true
					break
			if found:
				break
		w["y"] = y
		placed.append(w)
	_stack_vertical_runs(placed)
	for w in placed:
		w["ox"] = _clear_track(w["ox"], 1.0, w["a"], w["y"])
		w["ix"] = _clear_track(w["ix"], -1.0, w["b"], w["y"])
	for w in placed:
		_lanes[_key(w["a"], w["b"])] = {"y": w["y"], "ox": w["ox"], "ix": w["ix"]}


## Loops that go up (or down) beside the same column run side by side instead of on top
## of each other: the one with the outer lane gets the outer track, so they nest without
## crossing (like the lanes do).
func _stack_vertical_runs(loops: Array) -> void:
	var sides := {}  # "in|x|up" / "out|x|up" -> the loops turning there
	for w in loops:
		w["ox"] = w["a"].x + LOOP_OUT
		w["ix"] = w["b"].x - LOOP_OUT
		for entry in [true, false]:
			var end: Vector2 = w["b"] if entry else w["a"]
			var key := "%s|%d|%s" % ["in" if entry else "out", roundi(end.x), w["y"] < end.y]
			if not sides.has(key):
				sides[key] = []
			sides[key].append(w)
	for key in sides:
		var list: Array = sides[key]
		var entry: bool = key.begins_with("in")
		var up: bool = key.ends_with("true")
		# Innermost first: the lane nearest the nodes (lowest of the ones above, highest below).
		list.sort_custom(func(p, q): return p["y"] > q["y"] if up else p["y"] < q["y"])
		for i in list.size():
			var off := LOOP_OUT + mini(i, LOOP_STACK - 1) * LOOP_LANE
			if entry:
				list[i]["ix"] = list[i]["b"].x - off
			else:
				list[i]["ox"] = list[i]["a"].x + off


## Move a loop's up/down run sideways (dir 1: right, at the exit; -1: left, at the entry)
## until it, and the short piece from the wire's end to it, don't touch a node or a box.
## When the short piece itself would hit something, the run stays where it was.
func _clear_track(x: float, dir: float, end: Vector2, lane_y: float) -> float:
	var start := x
	var y0 := minf(end.y, lane_y)
	var y1 := maxf(end.y, lane_y)
	for i in 12:
		var run := Rect2(x - 1.0, y0, 2.0, y1 - y0)
		var piece := Rect2(minf(end.x, x), end.y - 1.0, absf(x - end.x), 2.0)
		var hit := Rect2()
		for oi in _near(minf(minf(end.x, x), x - 1.0), maxf(maxf(end.x, x), x + 1.0)):
			var r := _obstacles[oi]
			if _holds(r, end):
				continue
			var wall := r.grow(LOOP_MARGIN * 0.5)
			if wall.intersects(piece):
				return start
			if wall.intersects(run):
				hit = wall
				break
		if hit.size == Vector2.ZERO:
			return x
		x = hit.end.x + LOOP_LANE if dir > 0.0 else hit.position.x - LOOP_LANE
	return start


## The obstacles that reach between x0 and x1 (and maybe a few more), in their original
## order, so the result is the same as going through all of them.
func _near(x0: float, x1: float) -> PackedInt32Array:
	var first := floori((x0 - LOOP_MARGIN) / CELL)
	var last := floori((x1 + LOOP_MARGIN) / CELL)
	if last - first > 64:  # a very wide loop: just go through all of them
		var all := PackedInt32Array()
		all.resize(_obstacles.size())
		for i in all.size():
			all[i] = i
		return all
	var seen := {}
	for cell in range(first, last + 1):
		for i in _cells.get(cell, []):
			seen[i] = true
	var out := PackedInt32Array(seen.keys())
	out.sort()
	return out


## Is this point on or inside the rectangle (a node's dot sits on its edge)?
func _holds(r: Rect2, p: Vector2) -> bool:
	return r.grow(2.0).has_point(p)


## Where a loop from a (an exit) back to b (an entry) runs across: the free gap between
## the nodes in its way that needs the least going up and down, or above / below them all.
## Returns {"y": the lane, "lo"/"hi": the free space around it}.
func _best_lane(a: Vector2, b: Vector2) -> Dictionary:
	return _lane_options(a, b)[0]


## Every route a loop from a back to b could take across (the gaps between the nodes in
## its way, over the top, under the bottom), the least going up and down first.
## Each is {"y": its middle, "lo"/"hi": the free space around it}.
func _lane_options(a: Vector2, b: Vector2) -> Array:
	var x0 := b.x - LOOP_OUT
	var x1 := a.x + LOOP_OUT
	if not _lanes_valid:
		_build_lanes()
	# [top, bottom] of every node or box in the way, with a margin, highest first (going
	# through the obstacles already sorted by height, so there's nothing to sort here).
	var blocked := []
	for i in _by_top:
		var r := _obstacles[i]
		if r.end.x > x0 and r.position.x < x1:
			if _is_box[i] and (_holds(r, a) or _holds(r, b)):
				continue  # a group's box the wire starts or ends in (its nodes still count)
			blocked.append([r.position.y - LOOP_MARGIN, r.end.y + LOOP_MARGIN])
	if blocked.is_empty():
		var mid := (a.y + b.y) / 2.0
		return [{"y": mid, "lo": -INF, "hi": INF}]
	var merged := [blocked[0].duplicate()]
	for r in blocked:
		var last: Array = merged[merged.size() - 1]
		if r[0] <= last[1]:
			last[1] = maxf(last[1], r[1])
		else:
			merged.append(r.duplicate())
	var top: float = merged[0][0]
	var bottom: float = merged[merged.size() - 1][1]
	var options := [{"y": top + LOOP_MARGIN - LOOP_CLEAR, "lo": -INF, "hi": top}]
	for i in range(1, merged.size()):
		var lo: float = merged[i - 1][1]
		var hi: float = merged[i][0]
		options.append({"y": (lo + hi) / 2.0, "lo": lo, "hi": hi})
	options.append({"y": bottom - LOOP_MARGIN + LOOP_CLEAR, "lo": bottom, "hi": INF})
	options.sort_custom(func(p, q): return absf(a.y - p["y"]) + absf(b.y - p["y"]) < absf(a.y - q["y"]) + absf(b.y - q["y"]))
	return options


## The wire nearest to `local_point` (in the canvas), within `max_distance` pixels, or {}.
## Godot's own get_closest_connection_at_point() only looks inside the box between a
## wire's two ends, so it misses loop wires that run around the nodes in between; this
## measures the wire as it's drawn.
func closest_wire(local_point: Vector2, max_distance: float) -> Dictionary:
	var p := local_point + scroll_offset
	var best := {}
	var best_distance := max_distance
	for c in get_connection_list():
		var a := get_node_or_null(NodePath(str(c["from_node"]))) as GraphNode
		var b := get_node_or_null(NodePath(str(c["to_node"]))) as GraphNode
		if a == null or b == null:
			continue
		var pts := _get_connection_line((a.position_offset + out_dot(a, c["from_port"])) * zoom,
				(b.position_offset + in_dot(b, c["to_port"])) * zoom)
		for i in pts.size() - 1:
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]))
			if d < best_distance:
				best_distance = d
				best = c
	return best


## Where a node's exit dot is (relative to the node). A hidden node (in a folded group)
## has no dots, and Godot then draws its wires from the node's corner, so that's
## returned too (without Godot's "index out of bounds" error).
func out_dot(node: GraphNode, port: int) -> Vector2:
	return node.get_output_port_position(port) if port < node.get_output_port_count() else Vector2.ZERO


func in_dot(node: GraphNode, port: int) -> Vector2:
	return node.get_input_port_position(port) if port < node.get_input_port_count() else Vector2.ZERO


## The folded block a hidden node is in, or null.
func _folded_block(node: GraphNode, folded: Dictionary) -> GraphFrame:
	if not node.has_meta("expanded_pos"):  # not in a folded group (see groups.gd FOLD_PARK)
		return null
	return folded.get(str(node.get_meta("group", "")), null)


func _block_left(block: GraphFrame) -> Vector2:
	return block.position_offset + Vector2(0.0, block.size.y * FOLDED_WIRE_Y)


func _pt_key(p: Vector2) -> String:
	return "%d,%d" % [roundi(p.x), roundi(p.y)]


func _key(a: Vector2, b: Vector2) -> String:
	return "%d,%d>%d,%d" % [roundi(a.x), roundi(a.y), roundi(b.x), roundi(b.y)]


## A line through the points with rounded corners.
func _rounded(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size() - 1):
		var p := pts[i]
		var before := pts[i - 1]
		var after := pts[i + 1]
		var r := minf(LOOP_CORNER, minf(p.distance_to(before), p.distance_to(after)) / 2.0)
		if r < 0.5:
			if out[out.size() - 1] != p:
				out.append(p)
			continue
		var s := p + (before - p).normalized() * r
		var e := p + (after - p).normalized() * r
		for k in 5:
			var t := k / 4.0
			out.append(s.lerp(p, t).lerp(p.lerp(e, t), t))
	out.append(pts[pts.size() - 1])
	return out
