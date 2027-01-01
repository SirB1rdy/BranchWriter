extends Control
class_name BWClipboard
## Copy, cut, paste and duplicate nodes, with the wires between them. They go through the
## system clipboard, so you can paste them in another BranchWriter too.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor

const CLIPBOARD_TAG := "branchwriter-nodes"  # marks our nodes on the system clipboard


## The nodes plus the wires between them, as data that survives JSON.
func _nodes_payload(nodes: Array) -> Dictionary:
	var inside := {}
	for n in nodes:
		inside[str(n.name)] = true
	var items := []
	for n in nodes:
		var d := ed.nodes.data_of(n)
		for key in ["pos", "size"]:
			d[key] = [d[key].x, d[key].y]  # JSON has no Vector2
		items.append(d)
	var wires := []
	for c in ed.graph.get_connection_list():
		if inside.has(str(c["from_node"])) and inside.has(str(c["to_node"])):
			wires.append([str(c["from_node"]), c["from_port"], str(c["to_node"]), c["to_port"]])
	return {"tag": CLIPBOARD_TAG, "nodes": items, "wires": wires}


## Copy (or cut) nodes to the system clipboard, so they can be pasted here or in another editor.
func copy(nodes: Array, cut: bool = false) -> void:
	if nodes.is_empty():
		ed.set_status("Select nodes first")
		return
	DisplayServer.clipboard_set(JSON.stringify(_nodes_payload(nodes)))
	if cut:
		for n in nodes:
			ed.nodes.remove(n)
		ed.dialogue.commit()
	ed.set_status("%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])
	Log.d("clipboard", "%s %d node(s)" % ["Cut" if cut else "Copied", nodes.size()])


## Paste nodes from the clipboard. `at`: canvas position for the top-left node (null = next to the originals).
func paste(at = null) -> void:
	var data = JSON.parse_string(DisplayServer.clipboard_get())
	if not (data is Dictionary and data.get("tag", "") == CLIPBOARD_TAG):
		ed.set_status("The clipboard has no nodes to paste")
		return
	_add_payload(data, at)


## Duplicate nodes right next to themselves, without touching the clipboard.
func duplicate_nodes(nodes: Array) -> void:
	if nodes.is_empty():
		ed.set_status("Select nodes first")
		return
	_add_payload(_nodes_payload(nodes), null)  # freshly built, so it can be used as is


func _add_payload(data: Dictionary, at) -> void:
	var items: Array = data.get("nodes", [])
	if items.is_empty():
		return
	var top_left := Vector2(INF, INF)
	for d in items:
		top_left = Vector2(minf(top_left.x, float(d["pos"][0])), minf(top_left.y, float(d["pos"][1])))
	var offset: Vector2 = (at - top_left) if at != null else Vector2(40, 40)

	var taken := {}
	for n in ed.nodes.all():
		taken[n.get_id()] = true
	ed.nodes.select_all(false)
	var new_names := {}
	for d in items:
		var id := _unique_id(str(d["id"]), taken)
		taken[id] = true
		d["pos"] = Vector2(float(d["pos"][0]), float(d["pos"][1])) + offset
		var dragged: Array = d.get("size", [0, 0])  # (not there when copied from an older version)
		d["size"] = Vector2(float(dragged[0]), float(dragged[1]))
		var node = ed.nodes.build(d, id)
		node.selected = true
		new_names[str(d["name"])] = node.name
	for w in data.get("wires", []):
		if new_names.has(str(w[0])) and new_names.has(str(w[2])):
			ed.graph.connect_node(new_names[str(w[0])], int(w[1]), new_names[str(w[2])], int(w[3]))
	ed.dialogue.commit()
	ed.set_status("Pasted %d node(s)" % items.size())
	Log.d("clipboard", "Pasted %d node(s), %d wire(s)" % [items.size(), data.get("wires", []).size()])


## A free id for a pasted node: n12 -> the next free nN, anything else -> name_2, name_3, ...
func _unique_id(id: String, taken: Dictionary) -> String:
	if not taken.has(id):
		return id
	if id.begins_with("n") and id.substr(1).is_valid_int():
		while taken.has("n%d" % ed.dialogue.next_id):
			ed.dialogue.next_id += 1
		var fresh := "n%d" % ed.dialogue.next_id
		ed.dialogue.next_id += 1
		return fresh
	var i := 2
	while taken.has("%s_%d" % [id, i]):
		i += 1
	return "%s_%d" % [id, i]


# What the shortcuts do (shortcuts.gd), the same as their menu items.
func copy_selected(cut: bool) -> void:
	copy(ed.nodes.selected(), cut)


func paste_here() -> void:
	if ed.canvas.mouse_over():
		paste(ed.canvas.mouse_pos())  # at the mouse
	else:
		paste()  # next to where they were copied from


func duplicate_selected() -> void:
	duplicate_nodes(ed.nodes.selected())
