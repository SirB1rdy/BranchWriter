extends RefCounted
## Ctrl+T: arrange the nodes neatly.
##
## A simplified "layered" (Sugiyama-style) layout, the usual method for flowcharts:
##   1. Find loops (a wire going back to an earlier node) and ignore those wires
##      for the layout, so the rest is a clean left-to-right flow.
##   2. Give every node a column: the longest path from a starting node.
##      So a node always sits to the right of everything that leads into it.
##   3. Sort the nodes inside each column to reduce crossing wires
##      (each node moves towards the average height of its neighbours, a few passes).
##   4. Place the columns left to right and stack the nodes in each column.
## Every step goes over the nodes and wires a fixed number of times, so it stays fast
## even for big dialogues.

const COLUMN_GAP := 100.0
const ROW_GAP := 40.0
const SWEEPS := 4


## nodes: Array of GraphNodes.  edges: Array of [from_name, to_name].
static func arrange(nodes: Array, edges: Array) -> void:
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
		var height := ROW_GAP * maxi(col.size() - 1, 0)
		for k in col:
			var sz: Vector2 = by_name[k].size
			width = maxf(width, sz.x)
			height += sz.y
		var y := -height / 2.0
		for k in col:
			by_name[k].position_offset = Vector2(x, y)
			y += by_name[k].size.y + ROW_GAP
		x += width + COLUMN_GAP


static func _store_rows(columns: Array, row: Dictionary) -> void:
	for col in columns:
		for i in col.size():
			row[col[i]] = i
