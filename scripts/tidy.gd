extends Control
class_name BWTidy
## Tidy (Ctrl+T): lays the chart out with auto_layout.gd, keeping each group together and
## the locked nodes where they are, and slides everything to its new place.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

const AutoLayout = preload("res://scripts/auto_layout.gd")
const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor


# ============================================================================
# Tidy layout (Ctrl+T)
# ============================================================================

## Ctrl+T. With a group's box selected, only that group is tidied, inside its box.
## Otherwise the whole chart, with every group kept together as one block (and, with
## View > Tidy style > Also tidy inside each group, every open group tidied inside first).
func auto_layout() -> void:
	var f := ed.grouping.selected_frame()
	if f and not f.get_meta("collapsed", false):
		tidy_group(f)
		return
	var nodes := ed.dialogue_nodes()
	Log.d("layout", "Tidy layout requested (%d nodes, %d wires)" % [nodes.size(), ed.graph.get_connection_list().size()])
	if nodes.is_empty():
		return
	var targets := tidy_with_insides(nodes) if ed.get_setting("tidy_inside_groups", false) else tidy_positions(nodes)
	await _slide_to(targets)
	ed.set_status("Tidied %d nodes (%s; View > Tidy style to change)" % [nodes.size(), ed.get_setting("tidy_style", "spacious")])
	Log.d("layout", "Tidy finished (%d crossings between columns)" % AutoLayout.last_crossings())
	ed.dialogue.commit()


## Tidy only the nodes of one group (its box follows them). If the box then covers
## other nodes or boxes (it grew), the rest of the chart is tidied around it too;
## every group keeps its inside layout.
func tidy_group(f: GraphFrame) -> void:
	var group := str(f.get_meta("group"))
	var nodes := ed.grouping.group_nodes(group)
	await _slide_to(tidy_positions(nodes, "", false))
	ed.grouping.fit_frames()
	if _frame_covers_others(f):
		await _slide_to(tidy_positions(ed.dialogue_nodes()))
		ed.set_status("Tidied group '%s'; it grew, so the chart was tidied around it" % group)
	else:
		ed.set_status("Tidied group '%s' (%d nodes)" % [group, nodes.size()])
	ed.dialogue.commit()


## Where Tidy puts everything when it also tidies inside the groups: each open group's
## inside is laid out on its own first, then the chart with every group as one block of
## its new size. Nothing moves yet (node -> position, like tidy_positions()).
func tidy_with_insides(nodes: Array) -> Dictionary:
	var old := {}
	for n in nodes:
		old[n] = n.position_offset
	# 1) every open group's inside, put in place for now so its box gets its new size
	for g in ed.grouping.boxes:
		var f: GraphFrame = ed.grouping.boxes[g]
		if f.get_meta("collapsed", false):
			continue
		var members := ed.grouping.group_nodes(str(g)).filter(func(m): return old.has(m))
		var inside := tidy_positions(members, "", false)
		# Its top-left corner stays exactly where it was: snapped to the grid here and once more
		# with the whole chart, every Tidy could move everything one step further.
		var nudge := Vector2.ZERO
		if ed.locks.group_locked(f) == 0:
			nudge = _corner(old, members) - _corner(inside, members)
		for m in inside:
			m.position_offset = inside[m] + nudge
	ed.grouping.fit_frames()
	# 2) the whole chart, groups as blocks (the inside layouts move along with them)
	var targets := tidy_positions(nodes)
	for n in nodes:  # members that the whole-chart layout didn't move stay at their new inside spot
		if not targets.has(n) and n.position_offset != old[n]:
			targets[n] = n.position_offset
	# 3) back to where they were, so Tidy can slide them there
	for n in nodes:
		n.position_offset = old[n]
	ed.grouping.fit_frames()
	return targets


## The top-left corner of these nodes, with their positions looked up in `positions`.
func _corner(positions: Dictionary, nodes: Array) -> Vector2:
	var corner := Vector2(INF, INF)
	for n in nodes:
		corner = corner.min(positions[n])
	return corner


## Does this group's box cover a node of another group (or none) or another box?
func _frame_covers_others(f: GraphFrame) -> bool:
	var box := Rect2(f.position_offset, f.size).grow(-2.0)
	var group := str(f.get_meta("group"))
	for n in ed.dialogue_nodes():
		if not ed.grouping.is_folded(n) and ed.grouping.group_of(n) != group and box.intersects(Rect2(n.position_offset, n.size)):
			return true
	for other in ed.grouping.boxes.values():
		if other != f and box.intersects(Rect2(other.position_offset, other.size)):
			return true
	return false


## Slide nodes (and folded groups) to their new spots so you can see what moved.
func _slide_to(targets: Dictionary) -> void:
	if targets.is_empty():
		return
	var tween := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for item in targets:
		tween.tween_property(item, "position_offset", targets[item], 0.3)
	await tween.finished
	for fr in ed.grouping.boxes.values():
		if fr.get_meta("collapsed", false):
			ed.grouping.stack_hidden(fr)


## Where Tidy would put things (node or folded group's box -> position); nothing moves yet.
## style: "compact" or "spacious" (View > Tidy style when empty), or "old" for the
## old layout (for comparing old and new).
## keep_groups: lay out each group as one block that keeps its own inside layout.
func tidy_positions(nodes: Array, style := "", keep_groups := true) -> Dictionary:
	if style == "":
		style = ed.get_setting("tidy_style", "spacious")
	var legacy := style == "old"

	# What gets laid out: the nodes, but each group as one block (a stand-in the size of its box).
	# Locked nodes, and groups that hold a locked node, are laid out like the rest (their
	# wires count) but pinned: they stay exactly where they are and the rest goes around them.
	var items := []
	var item_of := {}   # node name -> name of the item it's part of
	var blocks := {}    # block name -> its group's box
	var pins := {}      # item name -> its position (locked nodes and groups)
	for n in nodes:
		var group := ed.grouping.group_of(n)
		if keep_groups and group != "" and ed.grouping.boxes.has(group):
			var f: GraphFrame = ed.grouping.boxes[group]
			var key := ""
			for b in blocks:
				if blocks[b] == f:
					key = b
			if key == "":
				# named after its oldest node, so blocks are ordered like nodes
				var first := 1 << 30
				for m in ed.grouping.group_nodes(group):
					first = mini(first, AutoLayout.made_index(str(m.name)))
				key = "_g%d" % first
				blocks[key] = f
				items.append(AutoLayout.Block.new(key, f.position_offset, f.size))
			item_of[str(n.name)] = key
		else:
			items.append(n)
			item_of[str(n.name)] = str(n.name)
			if ed.locks.is_locked(n):
				pins[str(n.name)] = n.position_offset
	for b in blocks:
		if ed.locks.group_locked(blocks[b]) > 0:
			pins[b] = blocks[b].position_offset

	# Wires between items. A block's exits are numbered top to bottom.
	var exits := {}     # block name -> Array of [height, "node:port"]
	for c in ed.graph.get_connection_list():
		var a = item_of.get(str(c["from_node"]))
		if blocks.has(a) and item_of.get(str(c["to_node"])) != a:
			var node = ed.graph.get_node(NodePath(str(c["from_node"])))
			var key := "%s:%d" % [c["from_node"], c["from_port"]]
			if not exits.has(a):
				exits[a] = []
			var port_y: float = node.get_output_port_position(c["from_port"]).y \
					if c["from_port"] < node.get_output_port_count() else 20.0 * c["from_port"]  # a hidden node has no dots
			exits[a].append([ed.grouping.node_pos(node).y + port_y, key])
	for b in exits:
		exits[b].sort()
	var edges := []
	for c in ed.graph.get_connection_list():
		var a = item_of.get(str(c["from_node"]))
		var b = item_of.get(str(c["to_node"]))
		if a == null or b == null or a == b:
			continue  # not part of this tidy, or a wire inside a group
		var port: int = c["from_port"]
		if exits.has(a):
			var key := "%s:%d" % [c["from_node"], c["from_port"]]
			for i in exits[a].size():
				if exits[a][i][1] == key:
					port = i
		edges.append([a, b, port])
	for it in items:
		if it is AutoLayout.Block:
			it.ports = maxi(exits.get(it.name, []).size(), 1)

	var old_positions := {}
	for it in items:
		old_positions[it] = it.position_offset
	if legacy:
		AutoLayout.arrange_legacy(items, edges)  # (the old layout knows nothing about locks)
	else:
		AutoLayout.arrange(items, edges, style, pins)
	var pinned_layout := not pins.is_empty() and not legacy and not AutoLayout.USE_LEGACY

	# Keep the tidied chart where the nodes already were (same top-left corner),
	# so the camera (scroll and zoom) doesn't have to move.
	var old_min := Vector2(INF, INF)
	var new_min := Vector2(INF, INF)
	for it in items:
		old_min = Vector2(minf(old_min.x, old_positions[it].x), minf(old_min.y, old_positions[it].y))
		new_min = Vector2(minf(new_min.x, it.position_offset.x), minf(new_min.y, it.position_offset.y))
	var grid := float(ed.graph.snapping_distance)
	var shift := (old_min - new_min).snapped(Vector2(grid, grid))
	if pinned_layout:
		shift = Vector2.ZERO  # it came out where the locked nodes are already
	var targets := {}
	var placed := {}  # item -> where it goes (before the locked ones are taken into account)
	var fixed: Array[Rect2] = []  # the locked ones, for the safety net below
	var free := []
	for it in items:
		if pins.has(str(it.name)) and not legacy:
			fixed.append(Rect2(pins[str(it.name)], blocks[it.name].size if it is AutoLayout.Block else it.size))
			if not it is AutoLayout.Block:
				it.position_offset = old_positions[it]
			continue
		free.append(it)
	for it in free:
		var p: Vector2 = it.position_offset + shift
		if pinned_layout:
			p = p.round()  # columns line up with the locked nodes, not with the grid
		elif legacy or AutoLayout.USE_LEGACY:
			p = p.snapped(Vector2(grid, grid))
		else:
			# only the columns snap to the grid: snapping heights would bend the straight wires
			p = Vector2(snappedf(p.x, grid), roundf(p.y))
		if p.distance_to(old_positions[it]) <= 2.0:
			p = old_positions[it]  # already there (give or take rounding): don't nudge it
		placed[it] = p
	if not fixed.is_empty():
		_avoid_locked(placed, blocks, fixed, free)
	for it in free:
		var p: Vector2 = placed[it]
		if it is AutoLayout.Block:
			# the whole group moves by the same amount, so its inside stays as it is
			var f: GraphFrame = blocks[it.name]
			var delta: Vector2 = p - old_positions[it]
			if f.get_meta("collapsed", false):
				targets[f] = f.position_offset + delta
			else:
				for m in ed.grouping.group_nodes(str(f.get_meta("group"))):
					targets[m] = m.position_offset + delta
		else:
			targets[it] = p
			it.position_offset = old_positions[it]
	return targets


## Safety net after the layout planned around the locked nodes: push laid-out items down
## their column until they're clear of every locked node or group (with some room). What's
## below in the same column moves down along with them, so the column keeps its order.
func _avoid_locked(placed: Dictionary, blocks: Dictionary, fixed: Array[Rect2], items: Array) -> void:
	const ROOM := 40.0
	var size_of := func(it) -> Vector2: return blocks[it.name].size if it is AutoLayout.Block else it.size
	var columns := {}
	for it in items:
		var x := roundi(placed[it].x)
		if not columns.has(x):
			columns[x] = []
		columns[x].append(it)
	for x in columns:
		var column: Array = columns[x]
		column.sort_custom(func(a, b): return placed[a].y < placed[b].y)
		var carry := 0.0     # how far everything below has been pushed down so far
		var prev_end := -INF
		for it in column:
			var it_size: Vector2 = size_of.call(it)
			var y: float = maxf(placed[it].y + carry, prev_end + 20.0)
			for tries in 50:
				var moved := false
				for r in fixed:
					if Rect2(Vector2(placed[it].x, y), it_size).intersects(r.grow(ROOM)):
						y = r.end.y + ROOM + 1.0
						moved = true
				if not moved:
					break
			carry = y - placed[it].y
			placed[it] = Vector2(placed[it].x, y)
			prev_end = y + it_size.y
