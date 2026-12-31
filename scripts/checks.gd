extends Control
class_name BWChecks
## Checks the dialogue inside the editor, without Python and without saving: the variables
## used in conditions, and problems such as dead ends, nodes that can't be reached and
## conditions that don't make sense. The same rules as tools/dialogue_demo.py.
##
## Used by the Variables panel (variables.gd), the Problems window (help_tools.gd) and
## View > Show problems on nodes (the marks in the nodes' title bars, made here).
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

var ed: BWEditor

## Words in a condition that aren't variables.
const KEYWORDS := ["and", "or", "not", "true", "false", "null"]


# ============================================================================
# Conditions
# ============================================================================

## The variables in one condition, and what's wrong with it ("" when nothing is).
## Conditions are Godot expressions, like the game reads them: has_key, gold >= 5,
## met_birdy and not angry, && || ! also work.
func read_condition(condition: String) -> Dictionary:
	var names := PackedStringArray()
	var error := ""
	var i := 0
	var n := condition.length()
	while i < n:
		var ch := condition[i]
		if ch == "\"" or ch == "'":  # a text in quotes: skip to its end
			var end := condition.find(ch, i + 1)
			if end == -1:
				error = "a text in quotes isn't closed"
				break
			i = end + 1
		elif _is_name_start(ch):
			var start := i
			while i < n and (_is_name_start(condition[i]) or condition[i].is_valid_int()):
				i += 1
			var word := condition.substr(start, i - start)
			var after := condition.substr(i).strip_edges(true, false)
			if start > 0 and condition[start - 1] == ".":
				error = "'.%s' isn't allowed in a condition" % word
			elif after.begins_with("("):
				error = "'%s(...)' isn't allowed in a condition" % word
			elif not word.to_lower() in KEYWORDS and not names.has(word):
				names.append(word)
		else:
			i += 1
	if error == "":
		var expr := Expression.new()
		if expr.parse(condition, names) != OK:
			error = expr.get_error_text().strip_edges().trim_suffix(".")
			if error == "":
				error = "this isn't a valid condition"
	return {"names": names, "error": error}


func _is_name_start(ch: String) -> bool:
	return ch == "_" or (ch.to_lower() != ch.to_upper())


## Every variable in the dialogue: name -> list of uses, each {node, port, condition}.
## Sorted by name, case ignored.
func variables() -> Dictionary:
	var found := {}
	for node in ed.dialogue_nodes():
		if node.outputs_hidden():
			continue
		for port in node.output_count():
			var cond: String = node.get_output_condition(port)
			if cond == "":
				continue
			for v in read_condition(cond)["names"]:
				if not found.has(v):
					found[v] = []
				found[v].append({"node": node, "port": port, "condition": cond})
	var sorted := {}
	var keys := found.keys()
	keys.sort_custom(func(a, b): return a.to_lower() < b.to_lower())
	for k in keys:
		sorted[k] = found[k]
	return sorted


# ============================================================================
# Problems
# ============================================================================

## Every problem as {node (or null), id, message}, in chart order.
func problems() -> Array:
	var out := []
	var nodes := ed.dialogue_nodes()
	var by_id := {}
	var count := {}
	var has_exit := {}  # node names with at least one wire out (the wire list is read once)
	for c in ed.graph.get_connection_list():
		has_exit[str(c["from_node"])] = true
	for node in nodes:
		var id: String = node.get_id()
		count[id] = count.get(id, 0) + 1
		if not by_id.has(id):
			by_id[id] = node
	for node in nodes:
		var id: String = node.get_id()
		if id == "":
			out.append(_problem(node, "has an empty id"))
		elif count[id] > 1:
			out.append(_problem(node, "id '%s' is used more than once" % id))
		elif id.contains("|"):
			out.append(_problem(node, "id '%s' contains '|'" % id))
		if node.outputs_hidden():
			continue
		for port in node.output_count():
			var cond: String = node.get_output_condition(port)
			if cond != "":
				var err: String = read_condition(cond)["error"]
				if err != "":
					out.append(_problem(node, "option %d condition '%s': %s" % [port + 1, cond, err]))
		if not has_exit.has(str(node.name)):
			out.append(_problem(node, "dead end (not an End node, but nothing comes after it)"))

	var start = find_start(nodes)
	if start != null:
		var reach := reachable_from(start)
		for node in nodes:
			if not reach.has(node):
				out.append(_problem(node, "can't be reached from '%s'" % start.get_id()))
	return out


func _problem(node, message: String) -> Dictionary:
	return {"node": node, "id": node.get_id(), "message": message}


## Where the dialogue starts: the first Start node, else the first id starting with
## "start_", else the first node (the same rule as the checker).
func find_start(nodes: Array):
	for node in nodes:
		if node.get_type() == "Start":
			return node
	for node in nodes:
		if node.get_id().to_lower().begins_with("start_"):
			return node
	return nodes[0] if not nodes.is_empty() else null


## The nodes you can get to from `start` by following the wires (node -> true).
func reachable_from(start) -> Dictionary:
	var next := {}
	for c in ed.graph.get_connection_list():
		var from := str(c["from_node"])
		if not next.has(from):
			next[from] = []
		next[from].append(str(c["to_node"]))
	var reach := {start: true}
	var queue := [start]
	while not queue.is_empty():
		var node = queue.pop_front()
		for to_name in next.get(str(node.name), []):
			var to = ed.graph.get_node_or_null(NodePath(to_name))
			if to != null and not reach.has(to):
				reach[to] = true
				queue.append(to)
	return reach


# ============================================================================
# After every change: the marks on the nodes and the panels
# ============================================================================

var _refresh_queued := false
var problem_count := -1  # after the last change (shown in the status bar); -1 = not worked out yet

## Something in the chart changed (an undo step, undo/redo, opening a file): update the
## problem marks and the Variables panel once, at the end of this frame.
func chart_changed() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	var found := problems()  # once for everything below; the status bar shows how many
	problem_count = found.size()
	ed.queue_counts()
	refresh_marks(found)
	if ed.variables.is_open():
		ed.variables.refresh()
	if ed.panels.is_open("groups"):
		ed.windows.refresh_groups()
	if ed.help_tools.problems_panel.visible:
		ed.help_tools.show_problems(found)
	if ed.wire_follow.find_bar.visible and ed.wire_follow.find_edit.text.strip_edges() != "":
		ed.wire_follow.refresh_find()  # only while Find is open with something to look for


## View > Show problems on nodes.
func marks_on() -> bool:
	return ed.get_setting("problem_marks", false)


## Put a small orange "N problem(s)" in the title bar of each node that has problems
## (hover it for the list), or take them all away when the setting is off.
## `found`: the problems if they were just worked out (else they're worked out here).
var _marked := {}  # node -> the problems its mark shows ("" none), so only changed marks are touched


func refresh_marks(found = null) -> void:
	var by_node := {}
	if marks_on():
		for p in (found if found != null else problems()):
			if not by_node.has(p["node"]):
				by_node[p["node"]] = []
			by_node[p["node"]].append(p["message"])
	var marked := {}
	for node in ed.dialogue_nodes():
		var messages: Array = by_node.get(node, [])
		var text := "\n".join(PackedStringArray(messages))
		marked[node] = text
		if _marked.get(node, "") == text and (text == "" or node.has_meta("problem_label")):
			continue
		var label: Label = node.get_meta("problem_label") if node.has_meta("problem_label") else null
		if messages.is_empty():
			if label != null:
				label.visible = false
			continue
		if label == null:
			label = Label.new()
			label.theme_type_variation = "BWProblemMark"  # colour.node.problem_mark, font.size.small
			label.mouse_filter = Control.MOUSE_FILTER_STOP  # its own tooltip: hover it for the reasons
			label.mouse_default_cursor_shape = Control.CURSOR_HELP
			node.get_titlebar_hbox().add_child(label)
			node.set_meta("problem_label", label)
		label.text = "1 problem" if messages.size() == 1 else "%d problems" % messages.size()
		label.tooltip_text = "\n".join(PackedStringArray(messages))
		label.visible = true
	_marked = marked
