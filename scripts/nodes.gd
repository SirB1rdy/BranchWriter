extends Control
class_name BWNodes
## The nodes of the open dialogue and the wires between them: adding, removing, selecting,
## their types, and one node as plain data (for undo, copy/paste and opening files).
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Log = preload("res://scripts/debug_log.gd")
const DialogueNode = preload("res://scripts/dialogue_node.gd")

var ed: BWEditor

var graph: BWDialogue.WireGraph:  # the open dialogue's
	get: return ed.graph


# ============================================================================
# Nodes: add, remove, select, types
# ============================================================================

## Adding a node yourself (button, Space, menu) is one undo step.
func user_add(pos: Vector2) -> void:
	add(pos)
	ed.dialogue.commit()


## Space or N: at the mouse, or in the middle of the canvas.
func add_here() -> void:
	Log.d("keys", "new node (mouse over canvas: %s)" % ed.canvas.mouse_over())
	user_add(ed.canvas.mouse_pos() if ed.canvas.mouse_over() else ed.canvas.centre())


func add(pos: Vector2):
	var node = _create("n%d" % ed.dialogue.next_id)
	ed.dialogue.next_id += 1
	node.position_offset = pos
	return node


## light: start as a light node (lod.gd makes it full when it's near the view).
func _create(id: String, internal_name: String = "", light := false):
	if internal_name == "":
		internal_name = "_g%d" % ed.dialogue.next_internal
		ed.dialogue.next_internal += 1
	var node := DialogueNode.new()
	node.setup(internal_name, id, ed.fields, ed.node_color, ed.color_rules, ed.dialogue.lists, ed.node_types, light)
	graph.add_child(node)
	Log.d("node", "Created node %s (id '%s')" % [internal_name, id])
	node.output_removed.connect(_on_output_removed.bind(node))
	node.id_finished.connect(_on_id_finished.bind(node))
	node.changed.connect(ed.dialogue.on_node_edited)
	node.resize_end.connect(func(_size: Vector2): ed.dialogue.commit())  # (after the node remembered it)
	return node


func all() -> Array:
	return graph.get_children().filter(func(c): return c is GraphNode)


func selected() -> Array:
	return all().filter(func(n): return n.selected)


func select_all(value: bool) -> void:
	Log.d("select", "Select all = %s (%d nodes)" % [value, all().size()])
	for node in all():
		node.selected = value and not ed.grouping.is_folded(node)


func delete_selected() -> void:
	_delete_nodes(selected())


func delete(node) -> void:
	remove(node)
	ed.dialogue.commit()
	ed.set_status("Deleted %s" % node.get_id())


## Delete key while the canvas has focus (Godot sends the selected nodes' names).
func on_delete_request(names: Array) -> void:
	Log.d("node", "Delete request (Delete key) for %s" % [names])
	var nodes := []
	var ungrouped := false
	for n in names:
		var node := graph.get_node_or_null(NodePath(str(n)))
		if node is GraphFrame:  # a group's box: remove the group, keep its nodes
			ed.grouping.set_collapsed(node, false)
			for m in ed.grouping.group_nodes(str(node.get_meta("group"))):
				ed.grouping.set_group(m, "")
			ungrouped = true
		elif node:
			nodes.append(node)
	_delete_nodes(nodes)
	if ungrouped and nodes.is_empty():
		ed.dialogue.commit()


## Remove nodes as one undo step. All Delete paths (key, menus) end up here.
func _delete_nodes(nodes: Array) -> void:
	for node in nodes:
		remove(node)
	if not nodes.is_empty():
		ed.dialogue.commit()


func remove(node: Node) -> void:
	Log.d("node", "Removing node %s (%s)" % [node.name, node.get_id() if node.has_method("get_id") else "?"])
	for c in graph.get_connection_list():
		if c["from_node"] == node.name or c["to_node"] == node.name:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	if ed.grouping.group_of(node) != "":
		ed.grouping.detach(node)
		node.set_meta("group", "")
	graph.remove_child(node)
	node.queue_free()
	ed.grouping.remove_empty_groups()


func clear() -> void:
	ed.grouping.clear_groups()
	graph.clear_connections()  # once, instead of per node in remove()
	for child in graph.get_children():
		if child is GraphNode:
			remove(child)
	ed.dialogue.next_id = 1


## Set a node's type and remove wires it can no longer have.
func apply_type(node, type_name: String) -> void:
	node.set_type(type_name)
	split_pointer(node)
	for c in graph.get_connection_list():
		# no exits (e.g. End): remove outgoing wires. No input (e.g. Start): remove incoming wires.
		if (node.outputs_hidden() and c["from_node"] == node.name) or (node.input_hidden() and c["to_node"] == node.name):
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])


const POINTER_GAP := 100.0  # between a text and the Start or End that was split off it


## Start and End only point to a branch (see is_pointer() in dialogue_node.gd). If this one has
## a text or options, those move to a node of their own with a new id: after a Start, before an
## End. The Start or End keeps its id, so a game that begins at start_elder still finds it.
## Used when opening a file and when a node gets such a type. True when it split the node.
func split_pointer(node) -> bool:
	if not node.is_pointer() or not node.has_content():
		return false
	var is_end: bool = node.outputs_hidden()
	var data := data_of(node)
	data["type"] = "Choice" if node.has_choices() else "Line"
	if not ed.node_types.has(data["type"]):
		data["type"] = ""
	while graph.get_children().any(func(n): return n is GraphNode and n.get_id() == "n%d" % ed.dialogue.next_id):
		ed.dialogue.next_id += 1
	var text_node = build(data, "n%d" % ed.dialogue.next_id, "", true)
	ed.dialogue.next_id += 1
	graph.move_child(text_node, node.get_index() + (0 if is_end else 1))
	for c in graph.get_connection_list():
		if c["from_node"] != node.name and c["to_node"] != node.name:
			continue
		graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
		if is_end and c["from_node"] == node.name:
			continue  # it ends here: every exit of the text leads to the End
		graph.connect_node(text_node.name if c["from_node"] == node.name else c["from_node"], c["from_port"],
				text_node.name if c["to_node"] == node.name else c["to_node"], c["to_port"])
	node.clear_content()
	node.set_type(node.get_type(), true)
	if is_end:
		for port in text_node.output_count():
			graph.connect_node(text_node.name, port, node.name, 0)
	else:
		graph.connect_node(node.name, 0, text_node.name, 0)
	# the text stays where it was; the Start or End goes beside it, lower if something is there
	var spot := Rect2(text_node.position_offset, node.size)
	spot.position.x += text_node.size.x + POINTER_GAP if is_end else -node.size.x - POINTER_GAP
	var others := all().filter(func(n): return n != node)
	while others.any(func(n): return spot.grow(graph.snapping_distance).intersects(Rect2(n.position_offset, n.size))):
		spot.position.y += graph.snapping_distance
	node.position_offset = spot.position
	Log.d("type", "The text of %s moved to %s" % [node.get_id(), text_node.get_id()])
	return true


## When you finish typing an id: an Auto node whose id matches a colour rule with a "type"
## (e.g. id starts with "start_" or "end_") gets that type, so its fields and dots change too.
func _on_id_finished(node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.get_type() != "":
		return  # (also called when a node loses focus because it's being deleted)
	var t: String = node.type_from_rules()
	if t == "":
		return
	ed.dialogue.commit_typing()  # the id typing is its own undo step
	apply_type(node, t)
	ed.dialogue.commit()
	ed.set_status("%s is now %s (its id matches a colour rule)" % [node.get_id(), t])


# ============================================================================
# Wires (each exit leads to one next node)
# ============================================================================

func on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	Log.d("wire", "Connect request: %s:%d -> %s:%d" % [from_node, from_port, to_node, to_port])
	_connect_exit(from_node, from_port, to_node, to_port)
	ed.dialogue.commit()


func _connect_exit(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	# Each exit leads to exactly one next node, so replace any existing wire.
	for c in graph.get_connection_list():
		if c["from_node"] == from_node and c["from_port"] == from_port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	var err := graph.connect_node(from_node, from_port, to_node, to_port)
	if err != OK:
		Log.warn("wire", "connect_node failed (%s): %s:%d -> %s:%d" % [error_string(err), from_node, from_port, to_node, to_port])


func on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	Log.d("wire", "Disconnect request: %s:%d -> %s:%d" % [from_node, from_port, to_node, to_port])
	graph.disconnect_node(from_node, from_port, to_node, to_port)
	# (Godot itself doesn't send connection_to_empty after a wire is pulled off,
	# so dropping a pulled-off wire on empty canvas only disconnects.)
	ed.dialogue.commit()


## Wire dragged from an output and dropped on empty canvas: make a new node there and connect it.
func on_connection_to_empty(from_node: StringName, from_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire from %s:%d dropped on empty canvas at %s -> creating node" % [from_node, from_port, release_position])
	var pos := (graph.scroll_offset + release_position) / graph.zoom - Vector2(0, 40)
	var node = add(pos)
	_connect_exit(from_node, from_port, node.name, 0)
	ed.dialogue.commit()


## Wire dragged from an input and dropped on empty canvas: make a new node that leads into it.
func on_connection_from_empty(to_node: StringName, to_port: int, release_position: Vector2) -> void:
	Log.d("wire", "Wire into %s:%d dropped on empty canvas at %s -> creating node" % [to_node, to_port, release_position])
	var node = add(Vector2.ZERO)
	node.reset_size()
	var pos := (graph.scroll_offset + release_position) / graph.zoom
	node.position_offset = pos - Vector2(node.size.x, 40)  # place it left of the drop point
	_connect_exit(node.name, 0, to_node, to_port)
	ed.dialogue.commit()


## An option was removed: drop its wire and shift the wires below it up.
func _on_output_removed(port: int, node: GraphNode) -> void:
	Log.d("option", "Option %d removed from %s, shifting wires" % [port, node.name])
	var shifted := []
	for c in graph.get_connection_list():
		if c["from_node"] == node.name and c["from_port"] >= port:
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
			if c["from_port"] > port:
				shifted.append(c)
	for c in shifted:
		graph.connect_node(node.name, c["from_port"] - 1, c["to_node"], c["to_port"])
	ed.dialogue.commit()


# ============================================================================
# Node data: one node as plain data (used by undo, copy/paste and opening files)
# ============================================================================

## Everything about one node as plain data.
func data_of(node) -> Dictionary:
	var v: Dictionary = node.values()
	var group := ed.grouping.group_of(node)
	return {
		"name": str(node.name), "id": v["id"], "type": v["type"], "fields": v["fields"],
		"options": v["options"], "conditions": v["conditions"], "pos": ed.grouping.node_pos(node), "size": node.dragged_size, "group": group,
		"locked": ed.locks.is_locked(node),
		"group_color": ed.grouping.boxes[group].get_meta("color") if ed.grouping.boxes.has(group) else "",
	}


## Make a node from data_of() output.
func build(n: Dictionary, id: String, internal_name: String = "", light := false):
	var node = _create(id, internal_name, light)
	node.position_offset = n["pos"]
	for f in n["fields"]:
		node.set_field(f, str(n["fields"][f]))
	node.ensure_outputs(n["options"].size())
	for port in n["options"].size():
		node.set_output_label(port, str(n["options"][port]))
		node.set_output_condition(port, str(n["conditions"][port]))
	node.dragged_size = n.get("size", Vector2.ZERO)
	node.set_type(str(n.get("type", "")))  # (also gives it that size)
	if str(n.get("group", "")) != "":
		ed.grouping.set_group(node, str(n["group"]), str(n.get("group_color", "")))
	if n.get("locked", false):
		ed.locks.set_locked(node, true)
	return node
