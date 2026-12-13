extends RefCounted
## Ctrl+T: arrange the nodes neatly.
##
## A layered ("Sugiyama-style") layout, the usual method for flowcharts:
##   1. Loops (a wire going back to an earlier node) are left out of the layout,
##      so the rest is a clean left-to-right flow.
##   2. Columns: every node goes one column right of the furthest node leading into it;
##      nodes that nothing leads into sit just left of the first node they lead to.
##   3. Long wires: a wire that skips columns gets an invisible placeholder in every
##      column it passes through, so room is kept free where the wire runs.
##   4. Order inside each column: nodes move towards the exit dots that lead into them
##      (so option 1's node sits above option 2's), sweeping left and right and keeping
##      the order with the fewest crossing wires.
##   5. Heights: a node's next nodes are fanned out around its middle, in option order,
##      like a family tree; nodes are only pushed apart where they would overlap.
##
## The old, simpler layout is kept below as arrange_legacy(); set USE_LEGACY to true
## to go back to it.

const USE_LEGACY := false

## Two styles (View > Tidy style). Distances in canvas pixels:
##   row:    between two nodes in a column
##   branch: between two nodes in a column that come from different places
##   lane:   room kept for a wire passing through a column
##   column: between two columns
const STYLES := {
	"compact": {"row": 40.0, "branch": 80.0, "lane": 24.0, "column": 80.0},
	"spacious": {"row": 120.0, "branch": 280.0, "lane": 64.0, "column": 120.0},
}
const COLUMN_GAP_PER_WIRE := 6.0  # extra room per wire between two columns (up to 10 wires)
const ORDER_SWEEPS := 8
const PLACE_PASSES := 8
const DUMMY_WEIGHT := 0.4         # placeholders give way to real nodes when placing heights

# (legacy layout only)
const SWEEPS := 4
const LEGACY_ROW_GAP := 40.0
const LEGACY_COLUMN_GAP := 100.0


## nodes: Array of GraphNodes.  edges: Array of [from_name, to_name, from_port].
## style: "compact" or "spacious" (see STYLES).
## The result only depends on the nodes and wires, not on where the nodes are now,
## so tidying twice gives the same layout.
## pins: node name -> position, for nodes that are already placed (locked nodes). They are
## part of the layout like any other node (their wires count, they get a column and a place
## in it), but they stay exactly where they are; the rest is laid out around them. With
## pins, the layout comes out in the pins' own coordinates (their columns are moved to
## where they are), so nothing has to be shifted afterwards.
static func arrange(nodes: Array, edges: Array, style := "spacious", pins: Dictionary = {}) -> void:
	if USE_LEGACY:
		arrange_legacy(nodes, edges)
		return
	if nodes.is_empty():
		return
	var g := _Graph.new(nodes, edges, STYLES.get(style, STYLES["spacious"]))
	g.pins = pins
	g.find_loops()
	g.assign_columns()
	g.add_placeholders()
	g.initial_order()
	g.reduce_crossings()
	g.order_pins()
	g.place()
	_last_crossings = g.best_crossings


## A stand-in that is laid out like a node: tidy.gd uses one for each group's box,
## so a group stays together and keeps its own layout inside.
class Block:
	var name: String
	var position_offset: Vector2
	var size: Vector2
	var ports := 1  # its exits, numbered top to bottom

	func _init(p_name: String, pos: Vector2, p_size: Vector2) -> void:
		name = p_name
		position_offset = pos
		size = p_size

	func get_output_port_count() -> int:
		return ports

	func get_type() -> String:
		return ""


## Internal node names are _g1, _g2, ... in the order the nodes were made.
static func made_index(internal_name: String) -> int:
	var digits := internal_name.trim_prefix("_g")
	return digits.to_int() if digits.is_valid_int() else 1 << 30


## Crossings between neighbouring columns that the last arrange() ended with (for logging).
static var _last_crossings := 0


static func last_crossings() -> int:
	return _last_crossings


class _Graph:
	var by_name := {}              # name -> GraphNode
	var names: Array = []          # real node names: Start nodes first, then in the order they were made
	var wires: Array = []          # {from, to, port} for every wire (without self-loops)
	var loop := {}                 # wire index -> true for wires that go back (left out)
	var column := {}               # id -> column
	var columns: Array = []        # Array of Arrays of ids, top to bottom
	var down := {}                 # id -> Array of [child id, port]  (layout wires, column c -> c+1)
	var up := {}                   # id -> Array of [parent id, port]
	var is_dummy := {}             # id -> true for placeholders
	var y := {}                    # id -> top y
	var best_crossings := 0
	var pins := {}                 # id -> fixed position (see arrange())
	var col_x: Array[float] = []   # left edge of each column
	var row_gap: float
	var branch_gap: float
	var lane: float
	var column_gap: float

	func _init(nodes: Array, edges: Array, style: Dictionary) -> void:
		row_gap = style["row"]
		branch_gap = style["branch"]
		lane = style["lane"]
		column_gap = style["column"]
		var order := {}  # name -> sort key
		for n in nodes:
			var k := str(n.name)
			by_name[k] = n
			names.append(k)
			# Not the current positions: then every Tidy would start from the last result
			# and could come out a little different each time.
			var is_start: bool = n.has_method("get_type") and n.get_type() == "Start"
			order[k] = [0 if is_start else 1, _made_index(k), k]
		names.sort_custom(func(p, q): return order[p] < order[q])
		for e in edges:
			var a := str(e[0])
			var b := str(e[1])
			var port: int = int(e[2]) if e.size() > 2 else 0
			if a == b or not by_name.has(a) or not by_name.has(b):
				continue  # a node leading to itself doesn't affect the layout
			wires.append({"from": a, "to": b, "port": port})
		var index := {}
		for i in names.size():
			index[names[i]] = i
		# option order first; ties in a fixed order so the result is always the same
		wires.sort_custom(func(p, q):
			return [p["port"], index[p["from"]], index[p["to"]]] < [q["port"], index[q["from"]], index[q["to"]]])

	# Internal names are _g1, _g2, ... in the order the nodes were made (or read from the file).
	static func _made_index(internal_name: String) -> int:
		var digits := internal_name.trim_prefix("_g")
		return digits.to_int() if digits.is_valid_int() else 1 << 30

	# 1. Depth-first search from the start nodes; a wire to a node that is still
	#    "open" (on the current path) closes a loop.
	func find_loops() -> void:
		var outs := {}
		var indeg := {}
		for k in names:
			outs[k] = []
			indeg[k] = 0
		for i in wires.size():
			outs[wires[i]["from"]].append(i)
			indeg[wires[i]["to"]] += 1
		var starts: Array = names.filter(func(k): return indeg[k] == 0)
		starts.append_array(names.filter(func(k): return indeg[k] > 0))
		var state := {}
		for k in names:
			state[k] = 0
		for s in starts:
			if state[s] != 0:
				continue
			state[s] = 1
			var stack := [[s, 0]]
			while not stack.is_empty():
				var top: Array = stack[-1]
				var v: String = top[0]
				var i: int = top[1]
				if i < outs[v].size():
					top[1] = i + 1
					var wi: int = outs[v][i]
					var w: String = wires[wi]["to"]
					if state[w] == 0:
						state[w] = 1
						stack.append([w, 0])
					elif state[w] == 1:
						loop[wi] = true
				else:
					state[v] = 2
					stack.pop_back()

	# 2. Longest path: a node sits one column right of everything that leads into it.
	func assign_columns() -> void:
		var waiting := {}
		var outs := {}
		for k in names:
			waiting[k] = 0
			outs[k] = []
			column[k] = 0
		for i in wires.size():
			if not loop.has(i):
				waiting[wires[i]["to"]] += 1
				outs[wires[i]["from"]].append(wires[i]["to"])
		var queue: Array = names.filter(func(k): return waiting[k] == 0)
		var qi := 0
		while qi < queue.size():
			var v: String = queue[qi]
			qi += 1
			for w in outs[v]:
				column[w] = maxi(column[w], column[v] + 1)
				waiting[w] -= 1
				if waiting[w] == 0:
					queue.append(w)
		# Nodes nothing leads into start at column 0; move them right, up against the
		# first node they lead to, so their wires don't run across the whole chart.
		# (Backwards through the order, so a chain of such nodes moves together.)
		var has_parent := {}
		for k in names:
			for w in outs[k]:
				has_parent[w] = true
		for i in range(queue.size() - 1, -1, -1):
			var v: String = queue[i]
			if has_parent.has(v) or outs[v].is_empty():
				continue
			var first := 1 << 30
			for w in outs[v]:
				first = mini(first, column[w])
			column[v] = maxi(column[v], first - 1)

	# 3. Placeholders for wires that skip columns, and the column-to-column links.
	func add_placeholders() -> void:
		for k in names:
			down[k] = []
			up[k] = []
		var count := 0
		for i in wires.size():
			if loop.has(i):
				continue
			var w: Dictionary = wires[i]
			var prev: String = w["from"]
			var port: int = w["port"]
			for c in range(column[w["from"]] + 1, column[w["to"]]):
				var d := "~%d" % count
				count += 1
				is_dummy[d] = true
				column[d] = c
				down[d] = []
				up[d] = []
				_link(prev, d, port)
				prev = d
				port = 0
			_link(prev, w["to"], port)

	func _link(a: String, b: String, port: int) -> void:
		down[a].append([b, port])
		up[b].append([a, port])

	# 4a. Starting order: walk the chart from the start nodes, children in option order,
	#     so option 1's node lands above option 2's.
	func initial_order() -> void:
		var last := 0
		for k in column:
			last = maxi(last, column[k])
		columns = []
		for c in last + 1:
			columns.append([])
		var seen := {}
		for s in names:
			if seen.has(s):
				continue
			var stack := [s]
			while not stack.is_empty():
				var v: String = stack.pop_back()
				if seen.has(v):
					continue
				seen[v] = true
				columns[column[v]].append(v)
				var kids: Array = down[v].duplicate()
				kids.sort_custom(func(p, q): return p[1] < q[1])
				kids.reverse()  # the stack takes the last one first
				for k in kids:
					if not seen.has(k[0]):
						stack.append(k[0])

	# Where along a node's right side a port sits, from -0.5 (top) to 0.5 (bottom).
	func _port_frac(id: String, port: int) -> float:
		if is_dummy.has(id):
			return 0.0
		var n = by_name[id]  # a GraphNode, or a Block (a group's box)
		var count := maxi(n.get_output_port_count(), 1)
		return (port + 1.0) / (count + 1.0) - 0.5

	var pos := {}                  # id -> index in its column (kept up to date)

	func _update_pos(c: int) -> void:
		var col: Array = columns[c]
		for i in col.size():
			pos[col[i]] = i

	# Crossings between column c and c+1: pairs of links whose ends are in opposite order
	# (strictly: links that share an end don't cross). Counted by sorting the links by
	# their left end and counting, for each one, the earlier links whose right end is
	# lower (a Fenwick tree), instead of comparing every pair: fast on wide columns too.
	func _crossings_between(c: int) -> int:
		var links := []
		for v in columns[c]:
			for k in down[v]:
				links.append(Vector2(pos[v] + _port_frac(v, k[1]), pos[k[0]]))
		var n := links.size()
		if n < 2:
			return 0
		links.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
		var size: int = columns[c + 1].size() + 1
		var tree := PackedInt32Array()
		tree.resize(size + 1)
		tree.fill(0)
		var inserted := 0
		var total := 0
		var i := 0
		while i < n:
			var j := i
			while j < n and links[j].x == links[i].x:
				j += 1
			for k in range(i, j):  # same left end: they don't cross each other, so look first...
				var at := int(links[k].y) + 1
				var below_or_same := 0
				while at > 0:
					below_or_same += tree[at]
					at -= at & -at
				total += inserted - below_or_same
			for k in range(i, j):  # ...then add them
				var at := int(links[k].y) + 1
				while at <= size:
					tree[at] += 1
					at += at & -at
				inserted += 1
			i = j
		return total

	func _crossings() -> int:
		var total := 0
		for c in columns.size() - 1:
			total += _crossings_between(c)
		return total

	# 4b. Sweep left-to-right and right-to-left, moving each node towards the average
	#     place of its neighbours, and keep the order with the fewest crossings.
	#     Then try swapping neighbours.
	func reduce_crossings() -> void:
		for c in columns.size():
			_update_pos(c)
		var best: Array = _copy(columns)
		var best_count := _crossings()
		for s in ORDER_SWEEPS:
			if best_count == 0:
				break
			var going_right := s % 2 == 0
			var order: Array = range(1, columns.size()) if going_right else range(columns.size() - 2, -1, -1)
			for c in order:
				var weight := {}
				for v in columns[c]:
					var sum := 0.0
					var n := 0
					if going_right:
						for k in up[v]:
							sum += pos[k[0]] + _port_frac(k[0], k[1])
							n += 1
					else:
						for k in down[v]:
							sum += pos[k[0]]
							n += 1
					weight[v] = sum / n if n > 0 else float(pos[v])
				var col: Array = columns[c]
				var old := {}
				for v in col:
					old[v] = pos[v]
				col.sort_custom(func(p, q):
					return weight[p] < weight[q] or (weight[p] == weight[q] and old[p] < old[q]))
				_update_pos(c)
			var count := _crossings()
			if count < best_count:
				best_count = count
				best = _copy(columns)
		columns = best
		for c in columns.size():
			_update_pos(c)
		# finally, swapping neighbours (slow on big charts, so only once, at the end)
		if best_count > 0:
			_transpose()
			best_count = _crossings()
		best_crossings = best_count

	# Swap neighbours in a column when that removes crossings.
	func _transpose() -> void:
		for r in 3:
			var improved := false
			for c in columns.size():
				var col: Array = columns[c]
				for i in col.size() - 1:
					var u = col[i]
					var v = col[i + 1]
					var before := _pair_crossings(u, v)
					_swap(col, i)
					if _pair_crossings(u, v) < before:
						improved = true
					else:
						_swap(col, i)
			if not improved:
				break

	func _swap(col: Array, i: int) -> void:
		var t = col[i]
		col[i] = col[i + 1]
		col[i + 1] = t
		pos[col[i]] = i
		pos[col[i + 1]] = i + 1

	# Swapping two neighbours in a column only changes whether their own wires cross each
	# other (every other pair keeps its order), so that's all that needs counting: the
	# crossings between u's wires and v's wires, on both sides, where they are now.
	func _pair_crossings(u, v) -> int:
		var total := 0
		for a in up[u]:
			var ax: float = pos[a[0]] + _port_frac(a[0], a[1])
			for b in up[v]:
				var bx: float = pos[b[0]] + _port_frac(b[0], b[1])
				if (ax - bx) * (pos[u] - pos[v]) < 0:
					total += 1
		for a in down[u]:
			var ax: float = pos[u] + _port_frac(u, a[1])
			for b in down[v]:
				var bx: float = pos[v] + _port_frac(v, b[1])
				if (ax - bx) * (pos[a[0]] - pos[b[0]]) < 0:
					total += 1
		return total

	func _copy(cols: Array) -> Array:
		var out := []
		for col in cols:
			out.append(col.duplicate())
		return out

	# Pinned nodes keep their top-to-bottom order from where they are: in each column they
	# swap places among themselves (the free nodes around them stay as ordered).
	func order_pins() -> void:
		if pins.is_empty():
			return
		for c in columns.size():
			var col: Array = columns[c]
			var slots := []
			var pinned := []
			for i in col.size():
				if pins.has(col[i]):
					slots.append(i)
					pinned.append(col[i])
			pinned.sort_custom(func(p, q): return pins[p].y < pins[q].y)
			for k in slots.size():
				col[slots[k]] = pinned[k]
			_update_pos(c)

	# Put a column's pinned nodes back where they are and make room for the free ones:
	# above the first pinned node they stack upwards from it; further down each keeps clear
	# of the one above, and one that would land on a pinned node goes below it.
	func _settle_pins(c: int) -> void:
		var col: Array = columns[c]
		var first := -1
		for i in col.size():
			if pins.has(col[i]):
				y[col[i]] = pins[col[i]].y
				if first < 0:
					first = i
		if first < 0:
			return
		for i in range(first - 1, -1, -1):
			y[col[i]] = minf(y[col[i]], y[col[i + 1]] - _gap(col[i], col[i + 1]) - _height(col[i]))
		var bottom: float = y[col[first]] + _height(col[first])
		for i in range(first + 1, col.size()):
			var v: String = col[i]
			if pins.has(v):
				bottom = maxf(bottom, y[v] + _height(v))
				continue
			var top: float = maxf(y[v], bottom + _gap(col[i - 1], v))
			for j in range(i + 1, col.size()):
				var u: String = col[j]
				if pins.has(u) and top < y[u] + _height(u) + _gap(v, u) and top + _height(v) + _gap(v, u) > y[u]:
					top = y[u] + _height(u) + _gap(u, v)
			y[v] = top
			bottom = maxf(bottom, top + _height(v))

	# 5. Heights and columns.
	func _height(id: String) -> float:
		return lane if is_dummy.has(id) else by_name[id].size.y

	# Space between two neighbours in a column: wires get a bit of room, nodes more,
	# and nodes of different branches (nothing leads into both from one node) the most,
	# so separate parts of the story are easy to tell apart.
	func _gap(a: String, b: String) -> float:
		if is_dummy.has(a) or is_dummy.has(b):
			return row_gap / 2.0
		for pa in up[a]:
			for pb in up[b]:
				if pa[0] == pb[0]:
					return row_gap
		return branch_gap if not up[a].is_empty() or not up[b].is_empty() else row_gap

	# Where the node behind link k of node v should have its middle, relative to v's middle:
	# a node's next nodes are fanned out around it, in option order (option 1 on top).
	func _fan_offset(v: String, k: int) -> float:
		var kids: Array = down[v]
		var total := 0.0
		for i in kids.size():
			total += _height(kids[i][0]) + (row_gap if i > 0 else 0.0)
		var before := 0.0
		for i in k:
			before += _height(kids[i][0]) + row_gap
		return -total / 2.0 + before + _height(kids[k][0]) / 2.0

	func _middle(id: String) -> float:
		return y[id] + _height(id) / 2.0

	func place() -> void:
		for v in down:
			down[v].sort_custom(func(p, q): return p[1] < q[1] or (p[1] == q[1] and pos.get(p[0], 0) < pos.get(q[0], 0)))
		# Columns left to right, worked out first; wider gaps where many wires cross between
		# two columns. A column with pinned nodes is moved to where they are, and the columns
		# after it keep their spacing from there.
		col_x.clear()
		var x := 0.0
		var widths := []
		for c in columns.size():
			var width := 0.0
			for v in columns[c]:
				if not is_dummy.has(v):
					width = maxf(width, by_name[v].size.x)
			col_x.append(x)
			widths.append(width)
			var links := 0
			for v in columns[c]:
				links += down[v].size()
			x += width + column_gap + COLUMN_GAP_PER_WIRE * mini(links, 10)
		var base_y := 0.0
		if not pins.is_empty():
			var shifts := []
			for c in columns.size():
				var target := INF
				for v in columns[c]:
					if pins.has(v):
						target = minf(target, pins[v].x)
				shifts.append(target - col_x[c] if target != INF else INF)
			var shift: float = INF
			for d in shifts:
				if d != INF:
					shift = d
					break
			for c in columns.size():
				if shifts[c] != INF:
					shift = shifts[c]
				col_x[c] += shift
			base_y = INF
			for v in pins:
				base_y = minf(base_y, pins[v].y)
		# start: every column stacked from the top
		for c in columns.size():
			var col: Array = columns[c]
			var top := base_y
			for i in col.size():
				y[col[i]] = top
				if i < col.size() - 1:
					top += _height(col[i]) + _gap(col[i], col[i + 1])
			_settle_pins(c)
		# then move nodes level with their neighbours, sweeping right and left
		for p in PLACE_PASSES:
			var going_right := p % 2 == 0
			var order: Array = range(1, columns.size()) if going_right else range(columns.size() - 2, -1, -1)
			for c in order:
				var want := {}
				for v in columns[c]:
					var sum := 0.0
					var n := 0
					if going_right:
						for parent in up[v]:
							var u: String = parent[0]
							for k in down[u].size():
								if down[u][k][0] == v:
									sum += _middle(u) + _fan_offset(u, k)
									n += 1
					else:
						for k in down[v].size():
							sum += _middle(down[v][k][0]) - _fan_offset(v, k)
							n += 1
					want[v] = (sum / n - _height(v) / 2.0) if n > 0 else y[v]
					if pins.has(v):
						want[v] = pins[v].y
				_fit_column(columns[c], want)
				_settle_pins(c)
		for c in columns.size():
			for v in columns[c]:
				if pins.has(v):
					by_name[v].position_offset = pins[v]
				elif not is_dummy.has(v):
					by_name[v].position_offset = Vector2(col_x[c], roundf(y[v]))

	# Place one column as close as possible to the wanted heights, keeping the order and
	# the gaps (weighted "pool adjacent violators": nodes that want to overlap share the
	# difference; placeholders give way first).
	func _fit_column(col: Array, want: Dictionary) -> void:
		var offsets := []
		var off := 0.0
		for i in col.size():
			offsets.append(off)
			if i < col.size() - 1:
				off += _height(col[i]) + _gap(col[i], col[i + 1])
		var blocks := []  # [weighted sum, weight, count]
		for i in col.size():
			var w := DUMMY_WEIGHT if is_dummy.has(col[i]) else (1000000.0 if pins.has(col[i]) else 1.0)
			blocks.append([w * (want[col[i]] - offsets[i]), w, 1])
			while blocks.size() > 1:
				var b: Array = blocks[-1]
				var a: Array = blocks[-2]
				if a[0] / a[1] <= b[0] / b[1]:
					break
				blocks.pop_back()
				blocks[-1] = [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
		var i := 0
		for b in blocks:
			var level: float = b[0] / b[1]
			for k in b[2]:
				y[col[i]] = level + offsets[i]
				i += 1


# ------------------------------------------------------------------ the old layout
# Kept as it was, in case the new one misbehaves (set USE_LEGACY above).

static func arrange_legacy(nodes: Array, edges: Array) -> void:
	if nodes.is_empty():
		return

	var names: Array = []
	var by_name := {}
	for n in nodes:
		var k := str(n.name)
		names.append(k)
		by_name[k] = n

	var out := {}
	var indeg := {}
	for k in names:
		out[k] = []
		indeg[k] = 0
	for e in edges:
		var a := str(e[0])
		var b := str(e[1])
		if a == b or not out.has(a) or not out.has(b) or out[a].has(b):
			continue
		out[a].append(b)
		indeg[b] += 1

	# Start points: nodes nothing leads into, then the rest (in case of loops),
	# both in their current left-to-right order so results feel predictable.
	var by_position := names.duplicate()
	by_position.sort_custom(func(p, q):
		var A: Vector2 = by_name[p].position_offset
		var B: Vector2 = by_name[q].position_offset
		return A.x < B.x or (A.x == B.x and A.y < B.y))
	var starts: Array = by_position.filter(func(k): return indeg[k] == 0)
	starts.append_array(by_position.filter(func(k): return indeg[k] > 0))

	# 1. Depth-first search; a wire to a node that is still "open" closes a loop.
	var state := {}  # 0 = not visited, 1 = open, 2 = done
	for k in names:
		state[k] = 0
	var loop_wires := {}
	for s in starts:
		if state[s] != 0:
			continue
		state[s] = 1
		var stack := [[s, 0]]
		while not stack.is_empty():
			var top: Array = stack[-1]
			var v: String = top[0]
			var i: int = top[1]
			if i < out[v].size():
				top[1] = i + 1
				var w: String = out[v][i]
				if state[w] == 0:
					state[w] = 1
					stack.append([w, 0])
				elif state[w] == 1:
					loop_wires[v + ">" + w] = true
			else:
				state[v] = 2
				stack.pop_back()

	var fwd := {}
	var back := {}
	var waiting := {}
	for k in names:
		fwd[k] = []
		back[k] = []
		waiting[k] = 0
	for a in names:
		for b in out[a]:
			if not loop_wires.has(a + ">" + b):
				fwd[a].append(b)
				back[b].append(a)
				waiting[b] += 1

	# 2. Longest-path columns, in topological order.
	var column := {}
	for k in names:
		column[k] = 0
	var topo: Array = starts.filter(func(k): return waiting[k] == 0)
	var qi := 0
	while qi < topo.size():
		var v: String = topo[qi]
		qi += 1
		for w in fwd[v]:
			column[w] = maxi(column[w], column[v] + 1)
			waiting[w] -= 1
			if waiting[w] == 0:
				topo.append(w)

	var columns := []
	for k in topo:
		while columns.size() <= column[k]:
			columns.append([])
		columns[column[k]].append(k)

	# 3. Reduce crossings: sort each column by the average row of its neighbours.
	var row := {}
	_store_rows(columns, row)
	for s in SWEEPS:
		var going_right := s % 2 == 0
		var order: Array = range(1, columns.size()) if going_right else range(columns.size() - 2, -1, -1)
		var neighbours: Dictionary = back if going_right else fwd
		for c in order:
			var weight := {}
			for k in columns[c]:
				var ns: Array = neighbours[k]
				if ns.is_empty():
					weight[k] = float(row[k])
				else:
					var sum := 0.0
					for n in ns:
						sum += row[n]
					weight[k] = sum / ns.size()
			columns[c].sort_custom(func(p, q): return weight[p] < weight[q])
			for i in columns[c].size():
				row[columns[c][i]] = i

	# 4. Positions: columns left to right, each column centred vertically.
	var x := 0.0
	for col in columns:
		var width := 0.0
		var height := LEGACY_ROW_GAP * maxi(col.size() - 1, 0)
		for k in col:
			var sz: Vector2 = by_name[k].size
			width = maxf(width, sz.x)
			height += sz.y
		var y := -height / 2.0
		for k in col:
			by_name[k].position_offset = Vector2(x, y)
			y += by_name[k].size.y + LEGACY_ROW_GAP
		x += width + LEGACY_COLUMN_GAP


static func _store_rows(columns: Array, row: Dictionary) -> void:
	for col in columns:
		for i in col.size():
			row[col[i]] = i
