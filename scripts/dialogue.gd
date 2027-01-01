extends Node
class_name BWDialogue
## One open dialogue: everything that belongs to one file. Its chart (the canvas), where it's
## saved, its speaker list and its undo steps, plus what the editor's parts keep per chart
## (the group boxes, the lit wires, the problem marks).
##
## `ed` is the editor (main.gd, class BWEditor), and ed.dialogue is the dialogue you see. The
## menus, windows and tools are shared: they work on that one, and so do the undo steps here
## (they're made from, and put back in, the chart you see).

const WireGraph = preload("res://scripts/wire_graph.gd")
const ValueLists = preload("res://scripts/value_lists.gd")
const Log = preload("res://scripts/debug_log.gd")

var ed: BWEditor

var graph: WireGraph        # the canvas: a GraphEdit (see wire_graph.gd)
var path := ""              # its CSV ("" = not saved yet)
var dirty := false          # unsaved changes since the last save/open/new (files.set_dirty())
var lists: ValueLists       # pick-lists for combo fields (e.g. speakers)
var next_id := 1            # for default ids: n1, n2, ...
var next_internal := 1      # for internal Godot node names: _g1, _g2, ...
var last_zoom := -1.0       # the zoom its grid and wires were last styled for (canvas.gd)

# Groups (groups.gd)
var boxes := {}             # group name -> GraphFrame
var next_frame := 1         # for internal frame names: _f1, _f2, ...

# Wires that are lit up (wire_follow.gd)
var hover_wire := {}        # the connection under the mouse ({} = none)
var pinned_wire := {}       # the wire you just followed: stays lit (alone) until the next click
var pinned_node: Node       # the node that wire took you to
var lit_wires := []         # connections that are lit up now

# Problems (checks.gd)
var problem_count := -1     # after the last change (shown in the status bar); -1 = not worked out yet
var marked := {}            # node -> the problems its mark shows ("" none), so only changed marks are touched


func _init(editor: BWEditor) -> void:
	ed = editor
	name = "dialogue"
	lists = ValueLists.new(ed.fields)
	graph = WireGraph.new()  # a GraphEdit that draws wires going back around the nodes
	graph.loops_over = ed.settings.read("loops_over")
	graph.show_grid = ed.settings.read("show_grid")  # (remembered: View menu, Preferences)
	graph.snapping_enabled = ed.settings.read("snap_to_grid")
	graph.right_disconnects = true      # drag a wire off an input to remove it
	# Godot's built-in "Arrange nodes" button uses a different (vertical) layout and
	# isn't undoable, so hide it; View > Tidy layout and Ctrl+T use ours.
	graph.show_arrange_button = false
	# Godot's own zoom/grid/minimap toolbar on the canvas: those options are in the View menu now
	graph.show_menu = false
	graph.minimap_enabled = false       # it zooms along with the canvas; ours (minimap.gd) stays put
	graph.zoom_min = 0.1                # zoom out further than Godot's default (~0.23)
	edit_timer = Timer.new()
	edit_timer.one_shot = true
	edit_timer.wait_time = TYPING_PAUSE
	edit_timer.timeout.connect(commit)
	add_child(edit_timer)


# ============================================================================
# Undo / redo
# After every change, a snapshot of the whole chart is stored. Undo goes back one
# snapshot and rebuilds the chart from it. Simple and reliable, and fast enough for
# dialogues with hundreds of nodes.
# ============================================================================

const MAX_UNDO_STEPS := 200
const TYPING_PAUSE := 0.6        # seconds of no typing before text edits become one undo step

# Undo/redo: a list of snapshots of the whole chart. The last one is what's on screen.
var history: Array = []
var redo: Array = []
var saved := {}                  # the snapshot that's in the file ({} = none is)
var edit_timer: Timer            # runs while you type (see on_node_edited())


func snapshot() -> Dictionary:
	var nodes := []
	for node in ed.nodes.all():
		nodes.append(ed.nodes.data_of(node))
	var wires := []
	for c in graph.get_connection_list():
		wires.append([str(c["from_node"]), c["from_port"], str(c["to_node"]), c["to_port"]])
	return {"nodes": nodes, "wires": wires, "groups": ed.grouping.groups_data(), "next_id": next_id, "next_internal": next_internal}


## Undo and redo: make the chart match a snapshot. Only what differs is changed: nodes
## that only moved are moved, a changed node is made again on its own (in its place in the
## order, so a saved file keeps its order), and only the wires that differ are connected or
## disconnected. On a big chart that's instant instead of building every node again.
## When the groups differ, or a group is folded, the whole chart is built again (that keeps
## folding simple; it's what restoring always did).
func restore(snap: Dictionary) -> void:
	Log.d("undo", "Restoring snapshot: %d nodes, %d wires" % [snap["nodes"].size(), snap["wires"].size()])
	if not _restore_in_place(snap):
		Log.d("undo", "Groups changed or folded: building the whole chart again")
		_restore_all(snap)
	graph.content_version += 1
	next_id = snap["next_id"]
	next_internal = snap["next_internal"]
	graph.wires_maybe_changed.call_deferred()  # (and what moved is followed by wire_graph.gd itself)


func _restore_all(snap: Dictionary) -> void:
	ed.nodes.clear()
	for n in snap["nodes"]:
		ed.nodes.build(n, n["id"], n["name"], true)  # light: lod.gd makes the ones near the mouse full
	for w in snap["wires"]:
		graph.connect_node(w[0], w[1], w[2], w[3])
	ed.grouping.apply_groups_data(snap.get("groups", {}))


func _restore_in_place(snap: Dictionary) -> bool:
	var groups: Dictionary = snap.get("groups", {})
	if groups != ed.grouping.groups_data():
		return false
	for g in groups:
		if groups[g].get("collapsed", false):
			return false
	var now := {}
	for node in ed.nodes.all():
		now[str(node.name)] = node
	var wanted := {}
	for n in snap["nodes"]:
		wanted[n["name"]] = true
	var changed := 0
	for node_name in now:
		if not wanted.has(node_name):
			ed.nodes.remove(now[node_name])
			changed += 1
	var order := []
	for n in snap["nodes"]:
		var node = now.get(n["name"])
		if node == null:
			node = ed.nodes.build(n, n["id"], n["name"], true)
			changed += 1
		else:
			var have := ed.nodes.data_of(node)
			if have != n:
				var moved_only := have.duplicate()
				moved_only["pos"] = n["pos"]
				if moved_only == n:
					node.position_offset = n["pos"]
				else:
					var at: int = node.get_index()
					ed.nodes.remove(node)
					node = ed.nodes.build(n, n["id"], n["name"], true)
					graph.move_child(node, at)
				changed += 1
		order.append(node)
	if ed.nodes.all() != order:  # (after nodes came back: put them in the snapshot's order)
		for node in order:
			graph.move_child(node, graph.get_child_count() - 1)
	var have_wires := {}
	for c in graph.get_connection_list():
		have_wires["%s|%d|%s|%d" % [c["from_node"], c["from_port"], c["to_node"], c["to_port"]]] = c
	var want_wires := {}
	for w in snap["wires"]:
		want_wires["%s|%d|%s|%d" % w] = w
	for k in have_wires:
		if not want_wires.has(k):
			var c: Dictionary = have_wires[k]
			graph.disconnect_node(c["from_node"], c["from_port"], c["to_node"], c["to_port"])
	for k in want_wires:
		if not have_wires.has(k):
			var w: Array = want_wires[k]
			graph.connect_node(w[0], w[1], w[2], w[3])
	ed.grouping.apply_groups_data(groups)  # (a node made again may have taken a group's colour)
	Log.d("undo", "Restored in place: %d node(s) changed" % changed)
	return true


## Record the current state as an undo step (if anything changed).
func commit() -> void:
	edit_timer.stop()
	graph.wires_maybe_changed.call_deferred()  # (moving things is followed by wire_graph.gd itself)
	var snap := snapshot()
	if not history.is_empty() and snap == history[-1]:
		return
	history.append(snap)
	graph.content_version += 1
	if history.size() > 1:
		_update_dirty()
	Log.d("undo", "Step stored (%d undo steps)" % (history.size() - 1))
	if history.size() > MAX_UNDO_STEPS:
		history.pop_front()
	redo.clear()
	ed.update_undo_buttons()
	ed.checks.chart_changed()


func reset_history() -> void:
	graph.content_version += 1
	graph.refresh_wires.call_deferred()
	edit_timer.stop()
	history = [snapshot()]
	mark_saved()
	redo.clear()
	ed.update_undo_buttons()
	ed.checks.chart_changed()


## What's on screen is what's in the file (after saving, opening and New).
func mark_saved() -> void:
	saved = history[-1]
	_update_dirty()


## The file doesn't have this dialogue in any step (e.g. an imported JSON): unsaved until you save.
func mark_unsaved() -> void:
	saved = {}
	_update_dirty()


## Unsaved changes: only when what's on screen differs from the file, so undoing back to it clears the *.
func _update_dirty() -> void:
	ed.files.set_dirty(history[-1] != saved)


## Typing: wait for a short pause, then store it as one step (not one step per letter).
func on_node_edited() -> void:
	edit_timer.start()


## Typing that hasn't become an undo step yet becomes one now.
func commit_typing() -> void:
	if not edit_timer.is_stopped():
		commit()


func undo() -> void:
	commit_typing()  # store unfinished typing first, so undo removes exactly that
	if history.size() <= 1:
		ed.set_status("Nothing to undo")
		return
	Log.d("undo", "Undo (%d steps left)" % (history.size() - 2))
	redo.append(history.pop_back())
	restore(history[-1])
	_update_dirty()
	ed.update_undo_buttons()
	ed.checks.chart_changed()
	ed.set_status("Undo")


func redo_step() -> void:
	if redo.is_empty():
		ed.set_status("Nothing to redo")
		return
	Log.d("undo", "Redo")
	var snap = redo.pop_back()
	history.append(snap)
	restore(snap)
	_update_dirty()
	ed.update_undo_buttons()
	ed.checks.chart_changed()
	ed.set_status("Redo")
