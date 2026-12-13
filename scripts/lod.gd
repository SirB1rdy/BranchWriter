extends Control
class_name BWLod
## Level of detail. A light node draws what its text boxes look like (see dialogue_node.gd)
## but doesn't have them: building and laying out the real text boxes is most of what a
## node costs. So every node is light, except where you work with it:
##   - under or near the mouse (so the text boxes are there before you click), but not
##     while a mouse button is held (panning moves nodes past the mouse),
##   - selected (that includes being dragged),
##   - with the keyboard in one of its text boxes.
## A node the mouse left stays full for a moment (KEEP_MS), so moving across nodes doesn't
## switch them back and forth. Light and full look nearly the same, so nothing pops in when
## you open a chart, pan or zoom; only the few nodes near the mouse are ever full.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels, ed.windows and ed.lod (see the list at the top of main.gd).

var ed: BWEditor

const FULL_ZOOM := 0.2       # below this zoom the mouse doesn't make nodes full (too small to edit)
const HOVER_MARGIN := 48.0   # screen pixels around the mouse that count as "near"
const KEEP_MS := 700         # a node the mouse left stays full this long

## Off: every node is (made) full and stays full (the developer checks switch it off to
## compare light and full nodes themselves).
var enabled := true


var _dirty := true        # the selection, the keyboard focus or the nodes changed
var _waiting := false     # a full node is waiting to turn light (KEEP_MS)
var _last_look := []      # mouse, scroll and zoom when last checked


func _ready() -> void:
	get_viewport().gui_focus_changed.connect(func(_c): _dirty = true)


## Only when something that matters changed: the mouse, the view, the selection, the focus,
## the nodes (one added), or a node is waiting to turn light. Otherwise nothing is checked.
func _process(_delta: float) -> void:
	if ed == null or ed.graph == null or not enabled:
		return
	if not ed.graph.node_selected.is_connected(_on_change):
		ed.graph.node_selected.connect(_on_change)
		ed.graph.node_deselected.connect(_on_change)
		ed.graph.child_entered_tree.connect(_on_change)
	var look := [ed.graph.get_global_mouse_position(), ed.graph.scroll_offset, ed.graph.zoom,
			Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT), Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)]
	if not _dirty and not _waiting and look == _last_look:
		return
	_last_look = look
	_dirty = false
	update()


func _on_change(_node) -> void:
	_dirty = true


func update() -> void:
	var now := Time.get_ticks_msec()
	var z := ed.graph.zoom if ed.graph.zoom > 0.0 else 1.0
	var near := Rect2()
	# (not while a mouse button is held: panning or box-selecting moves nodes past the mouse)
	var busy := Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var hovering := not busy and not ed.preferences.is_open() and z >= FULL_ZOOM and ed.graph.get_global_rect().has_point(ed.graph.get_global_mouse_position())
	if hovering:
		var mouse := (ed.graph.get_local_mouse_position() + ed.graph.scroll_offset) / z
		near = Rect2(mouse, Vector2.ZERO).grow(HOVER_MARGIN / z)
	var typing_in := _node_with_focus()
	_waiting = false
	for node in ed.dialogue_nodes():
		var wanted: bool = node.selected or node == typing_in or (hovering and node.visible and near.intersects(Rect2(node.position_offset, node.size)))
		if wanted:
			node.set_meta("lod_seen", now)
			if not node.full:
				node.make_full()
		elif node.full:
			if now - int(node.get_meta("lod_seen", 0)) > KEEP_MS:
				node.make_light()
			else:
				_waiting = true


## The node whose text box has the keyboard, or null. Selected nodes (that includes
## dragged ones) and this one stay full.
func _node_with_focus() -> Node:
	var at: Node = get_viewport().gui_get_focus_owner()
	while at != null and at != ed.graph:
		if at is GraphNode:
			return at
		at = at.get_parent()
	return null


## Make every node full now.
func all_full() -> void:
	for node in ed.dialogue_nodes():
		node.make_full()


func set_enabled(on: bool) -> void:
	enabled = on
	_dirty = true
	if not on:
		all_full()
