extends RefCounted
## Developer check for Tidy (Ctrl+T): compares the old and the new layout.
## Only in debug runs: Tools > Tidy check (debug).
##
## For every CSV in saves/tidy_check/ it saves three pictures to saves/tidy_check/out/:
##   <name>_1_file.png  as the file was saved
##   <name>_2_old.png        after the old Tidy
##   <name>_3_compact.png    after the new Tidy, compact style
##   <name>_4_spacious.png   after the new Tidy, spacious style
## and writes report.md with these numbers for each:
##   crossings      wire crossings (each pair of wires counted once per place they cross)
##   behind nodes   wire passes behind a node it isn't connected to (counted per wire and node)
##   overlaps       nodes on top of each other
##   wire length    total length of all wires
##   size           width x height of the whole chart
##   repeat         "same" when tidying the result again changes nothing
## The files themselves are not changed.

const Log = preload("res://scripts/debug_log.gd")
const CsvIO = preload("res://scripts/csv_io.gd")

var main: Control
var graph: GraphEdit


func run(editor: Control) -> void:
	main = editor
	graph = main.graph
	var dir: String = main._app_dir().path_join("saves/tidy_check")
	var out := dir.path_join("out")
	DirAccess.make_dir_recursive_absolute(out)
	var files: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() == "csv":
			files.append(f)
	files.sort()
	if files.is_empty():
		main._set_status("No CSV files in %s" % dir)
		return
	var minimap_was_visible: bool = main.minimap.visible
	var moved := PackedStringArray()
	main.minimap.visible = false
	var report := PackedStringArray([
		"# Tidy check: old vs new", "",
		"| file | layout | crossings | behind nodes | overlaps | wire length | size | time | repeat |",
		"|---|---|---|---|---|---|---|---|---|",
	])
	for f in files:
		main._set_status("Tidy check: %s" % f)
		if CsvIO.read_rows(dir.path_join(f)).is_empty():
			report.append("| %s | (empty file: nothing to tidy) | | | | | | | |" % f.get_basename())
			continue
		main._load_from(dir.path_join(f))
		await _frames(3)
		var nodes: Array = main._dialogue_nodes()
		var name: String = f.get_basename()
		if nodes.is_empty():
			report.append("| %s | (no nodes) | | | | | | | |" % name)
			continue
		var start := {}
		for n in nodes:
			start[n] = n.position_offset
		await _shoot(nodes, out.path_join(name + "_1_file.png"))
		report.append(_row(name, "file", measure(nodes), -1, ""))
		var styles := [["old", "_2_old.png", "old tidy"], ["compact", "_3_compact.png", "compact"],
				["spacious", "_4_spacious.png", "spacious"]]
		for st in styles:
			var t0 := Time.get_ticks_usec()
			var targets: Dictionary = main.tidy_positions(nodes, st[0])
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			for n in nodes:
				n.position_offset = targets[n]
			await _frames(2)
			# tidy the result once more: a repeatable layout doesn't move anything
			var again: Dictionary = main.tidy_positions(nodes, st[0])
			var same := true
			for n in nodes:
				if again[n].distance_to(targets[n]) > 0.5:
					same = false
					moved.append("%s %s: %s moved %s -> %s" % [name, st[0], n.get_id(), targets[n], again[n]])
			await _shoot(nodes, out.path_join(name + st[1]))
			report.append(_row(name, st[2], measure(nodes), ms, "same" if same else "CHANGED"))
			for n in nodes:
				n.position_offset = start[n]
	main.minimap.visible = minimap_was_visible
	if not moved.is_empty():
		report.append("")
		report.append("Moved when tidied again:")
		report.append_array(moved)
	var fa := FileAccess.open(out.path_join("report.md"), FileAccess.WRITE)
	fa.store_string("\n".join(report) + "\n")
	fa.close()
	main._set_status("Tidy check done: %d files, see saves/tidy_check/out/report.md" % files.size())
	Log.d("tidy-check", "\n" + "\n".join(report))


func _row(file_name: String, layout: String, m: Dictionary, ms: float, repeat: String) -> String:
	return "| %s | %s | %d | %d | %d | %d | %d x %d | %s | %s |" % [file_name, layout, m["crossings"], m["behind"],
			m["overlaps"], m["length"], m["size"].x, m["size"].y, ("%.1f ms" % ms) if ms >= 0 else "", repeat]


func _frames(count: int) -> void:
	for i in count:
		await main.get_tree().process_frame


## Zoom so the whole chart fits, then save a picture of the canvas.
func _shoot(nodes: Array, path: String) -> void:
	var r := _bounds(nodes).grow(40)
	graph.zoom = clampf(minf(graph.size.x / r.size.x, graph.size.y / r.size.y), graph.zoom_min, 1.0)
	await _frames(1)
	graph.scroll_offset = r.get_center() * graph.zoom - graph.size / 2.0
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img := main.get_viewport().get_texture().get_image()
	img = img.get_region(Rect2i(graph.get_global_rect()))
	img.save_png(path)


func _bounds(nodes: Array) -> Rect2:
	var r := Rect2(nodes[0].position_offset, nodes[0].size)
	for n in nodes:
		r = r.merge(Rect2(n.position_offset, n.size))
	return r


## The numbers for the report, using the wires exactly as Godot draws them.
func measure(nodes: Array) -> Dictionary:
	var wires := []
	var length := 0.0
	for c in graph.get_connection_list():
		var a: GraphNode = graph.get_node(NodePath(str(c["from_node"])))
		var b: GraphNode = graph.get_node(NodePath(str(c["to_node"])))
		var p0: Vector2 = a.position_offset + a.get_output_port_position(c["from_port"])
		var p1: Vector2 = b.position_offset + b.get_input_port_position(c["to_port"])
		var pts := graph.get_connection_line(p0, p1)
		var box := Rect2(pts[0], Vector2.ZERO)
		for i in pts.size():
			box = box.expand(pts[i])
			if i > 0:
				length += pts[i].distance_to(pts[i - 1])
		wires.append({"a": a, "b": b, "pts": pts, "box": box})
	var behind := 0
	for w in wires:
		for n in nodes:
			if n == w["a"] or n == w["b"]:
				continue
			var r := Rect2(n.position_offset, n.size).grow(-6)
			if w["box"].intersects(r) and _line_hits_rect(w["pts"], r):
				behind += 1
	var crossings := 0
	for i in wires.size():
		for j in range(i + 1, wires.size()):
			var u: Dictionary = wires[i]
			var v: Dictionary = wires[j]
			if u["a"] in [v["a"], v["b"]] or u["b"] in [v["a"], v["b"]]:
				continue  # wires that share a node meet there; that's not a crossing
			if u["box"].intersects(v["box"]):
				crossings += _line_crossings(u["pts"], v["pts"])
	var overlaps := 0
	for i in nodes.size():
		for j in range(i + 1, nodes.size()):
			if Rect2(nodes[i].position_offset, nodes[i].size).grow(-1).intersects(Rect2(nodes[j].position_offset, nodes[j].size)):
				overlaps += 1
	return {"crossings": crossings, "behind": behind, "overlaps": overlaps, "length": roundi(length),
			"size": Vector2i(_bounds(nodes).size)}


func _line_hits_rect(pts: PackedVector2Array, r: Rect2) -> bool:
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in pts.size():
		if r.has_point(pts[i]):
			return true
		if i == 0:
			continue
		for k in 4:
			if Geometry2D.segment_intersects_segment(pts[i - 1], pts[i], corners[k], corners[(k + 1) % 4]) != null:
				return true
	return false


func _line_crossings(p: PackedVector2Array, q: PackedVector2Array) -> int:
	var count := 0
	for i in range(1, p.size()):
		var seg := Rect2(p[i - 1], Vector2.ZERO).expand(p[i])
		for j in range(1, q.size()):
			if not seg.intersects(Rect2(q[j - 1], Vector2.ZERO).expand(q[j]), true):
				continue
			if Geometry2D.segment_intersects_segment(p[i - 1], p[i], q[j - 1], q[j]) != null:
				count += 1
	return count
