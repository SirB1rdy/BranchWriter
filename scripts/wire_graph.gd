extends GraphEdit
## The canvas: Godot's GraphEdit, but a wire that goes back (to a node further left,
## like a "Back" option returning to a hub) is drawn around the nodes between its two
## ends instead of as a curve straight through them: out to the right, up or down to
## the nearest free gap between the nodes (or over the top / under the bottom when
## there's none), across, and into its entry from the left. Forward wires stay curves.
## Loops that share a gap get their own lanes. View > Loop wires around nodes turns it off.

const LOOP_OUT := 24.0      # how far a loop wire runs out sideways before it turns
const LOOP_CLEAR := 36.0    # space above the highest / below the lowest node
const LOOP_MARGIN := 14.0   # space kept between a lane and a node
const LOOP_LANE := 16.0     # space between two lanes
const LOOP_CORNER := 12.0   # corner rounding
const CURVE_STAGES := 5     # same as Godot's own curved wires
var loops_over := true

var _lanes := {}            # wire key -> y of its lane (graph space, zoom 1)
var _lanes_frame := -1


## Redraw every wire. Godot only redraws the wires of nodes that moved, but a loop's
## lane depends on every node it passes over.
func refresh_wires() -> void:
	_lanes_frame = -1
	connection_lines_curvature = connection_lines_curvature  # setting it makes Godot redo all wires


## Godot asks this for the points of every wire (drawing, clicking on it, box select).
## The positions are graph positions times the zoom.
func _get_connection_line(from_position: Vector2, to_position: Vector2) -> PackedVector2Array:
	if not loops_over or to_position.x > from_position.x - 1.0:
		return _curve(from_position, to_position)
	var z := zoom if zoom > 0.0 else 1.0
	var a := from_position / z
	var b := to_position / z
	if _lanes_frame != Engine.get_process_frames():
		_build_lanes()
	var lane_y: float = _lanes.get(_key(a, b), _best_lane(a, b)["y"])
	var corners := PackedVector2Array([
		a, Vector2(a.x + LOOP_OUT, a.y), Vector2(a.x + LOOP_OUT, lane_y),
		Vector2(b.x - LOOP_OUT, lane_y), Vector2(b.x - LOOP_OUT, b.y), b,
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
	_lanes_frame = Engine.get_process_frames()
	_lanes.clear()
	var loops := []
	for c in get_connection_list():
		var from_node := get_node_or_null(NodePath(str(c["from_node"]))) as GraphNode
		var to_node := get_node_or_null(NodePath(str(c["to_node"]))) as GraphNode
		if from_node == null or to_node == null:
			continue
		var a := from_node.position_offset + from_node.get_output_port_position(c["from_port"])
		var b := to_node.position_offset + to_node.get_input_port_position(c["to_port"])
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
		var best := _best_lane(w["a"], w["b"])
		var y: float = best["y"]
		for k in 12:  # 0, +1, -1, +2, -2, ... lanes away from the best spot
			var step := int((k + 1) / 2.0) * (1 if k % 2 == 1 else -1)
			var t: float = best["y"] + step * LOOP_LANE
			if t <= best["lo"] or t >= best["hi"]:
				continue
			var free := true
			for p in placed:
				if p["x0"] < w["x1"] and w["x0"] < p["x1"] and absf(p["y"] - t) < LOOP_LANE * 0.9:
					free = false
					break
			if free:
				y = t
				break
		w["y"] = y
		placed.append(w)
		_lanes[_key(w["a"], w["b"])] = y


## Where a loop from a (an exit) back to b (an entry) runs across: the free gap between
## the nodes in its way that needs the least going up and down, or above / below them all.
## Returns {"y": the lane, "lo"/"hi": the free space around it}.
func _best_lane(a: Vector2, b: Vector2) -> Dictionary:
	var x0 := b.x - LOOP_OUT
	var x1 := a.x + LOOP_OUT
	var blocked := []  # [top, bottom] of every node in the way, with a margin
	for child in get_children():
		if not (child is GraphElement) or not child.visible:
			continue
		if child is GraphFrame and not child.get_meta("collapsed", false):
			continue  # an open group's box: its nodes count, not the box
		var r := Rect2(child.position_offset, child.size)
		if r.end.x > x0 and r.position.x < x1:
			blocked.append([r.position.y - LOOP_MARGIN, r.end.y + LOOP_MARGIN])
	if blocked.is_empty():
		var mid := (a.y + b.y) / 2.0
		return {"y": mid, "lo": -INF, "hi": INF}
	blocked.sort_custom(func(p, q): return p[0] < q[0])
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
	var best: Dictionary = options[0]
	for o in options:
		if absf(a.y - o["y"]) + absf(b.y - o["y"]) < absf(a.y - best["y"]) + absf(b.y - best["y"]):
			best = o
	return best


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
