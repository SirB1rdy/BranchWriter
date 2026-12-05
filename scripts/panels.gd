extends Control
class_name BWPanels
## The Variables and Problems panels. Each can:
##   - dock in a sidebar left or right of the chart, at the top, the bottom or the full
##     height: drag it against a side (a blue box shows where it will go, like docking in
##     Blender) or pick a place in its Dock menu. The chart gets narrower to make room.
##     Drag a sidebar's inner edge to make it wider, and the edge between a top and a
##     bottom panel to move the split. A docked panel alone on its side fills the height;
##   - float over the chart: drag it by its title bar, resize it at any edge or corner.
## Dragging a docked panel by its title bar takes it out of the sidebar again. Where every
## panel is, and how wide each sidebar is, is remembered between runs.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables and ed.panels (see the list at the top of main.gd).

var ed: BWEditor

const MARGIN := 12.0       # how far a floating panel stays inside the canvas
const GAP := 4.0           # space between a top and a bottom panel in a sidebar
const EDGE := 10.0         # how close to a panel's edge the mouse must be to resize it
const UNDOCK_DISTANCE := 8.0  # how far a docked panel must be dragged before it comes off its side
const SNAP := 60.0         # how close to a canvas side a dragged panel docks
const MIN_SIZE := Vector2(220, 110)
const DOCK_ITEMS := [      # the Dock menu: label, side, slot
	["Float", "", ""],
	["Left: top", "left", "top"], ["Left: bottom", "left", "bottom"], ["Left: full height", "left", "full"],
	["Right: top", "right", "top"], ["Right: bottom", "right", "bottom"], ["Right: full height", "right", "full"],
]

var canvas: Control           # the whole area under the toolbar: the view and the sidebars
var view: Control             # the chart, with its minimap and Find bar (narrower with sidebars)
var preview: Panel             # the blue box that shows where a dragged panel will dock
var panels := {}               # key -> {"panel": PanelContainer, "mode": "float"/"dock", "side", "slot", "rect": Rect2}
var widths := {"left": 360.0, "right": 460.0}
var splits := {"left": 0.5, "right": 0.5}
var _drag := {}                # what's being dragged right now (see _start_drag)


func setup(p_canvas: Control, p_view: Control) -> void:
	canvas = p_canvas
	view = p_view
	preview = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.35, 0.6, 1.0, 0.18)
	sb.border_color = Color(0.45, 0.7, 1.0, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	preview.add_theme_stylebox_override("panel", sb)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.visible = false
	canvas.add_child(preview)
	var saved: Dictionary = ed.get_setting("panel_layout", {})
	for side in ["left", "right"]:
		widths[side] = float(saved.get("widths", {}).get(side, widths[side]))
		splits[side] = float(saved.get("splits", {}).get(side, splits[side]))


## Make `panel` (already in the canvas) movable, resizable and dockable. `head` is its
## title row: dragging it moves the panel, and the Dock menu is added to it.
## `start` is where it goes the first time: {"mode", "side", "slot", "rect"}.
func add_panel(key: String, panel: PanelContainer, head: Control, start: Dictionary) -> void:
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_MOVE
	head.gui_input.connect(_on_head_input.bind(key))
	panel.gui_input.connect(_on_panel_input.bind(key))
	var dock := MenuButton.new()
	dock.text = "Dock"
	dock.tooltip_text = "Dock this panel to a side, or let it float (or drag its title bar against a side)"
	dock.flat = false
	for i in DOCK_ITEMS.size():
		dock.get_popup().add_item(DOCK_ITEMS[i][0], i)
	dock.get_popup().id_pressed.connect(func(i: int):
		if DOCK_ITEMS[i][1] == "":
			set_float(key, _rect_of(key))
		else:
			dock_panel(key, DOCK_ITEMS[i][1], DOCK_ITEMS[i][2])
		_save())
	head.add_child(dock)
	head.move_child(dock, head.get_child_count() - 2)  # just before the close button
	var saved: Dictionary = ed.get_setting("panel_layout", {}).get("panels", {}).get(key, {})
	var state := start.duplicate()
	if not saved.is_empty():
		state["mode"] = str(saved.get("mode", state["mode"]))
		state["side"] = str(saved.get("side", state.get("side", "left")))
		state["slot"] = str(saved.get("slot", state.get("slot", "top")))
		var r: Array = saved.get("rect", [])
		if r.size() == 4:
			state["rect"] = Rect2(r[0], r[1], r[2], r[3])
	state["panel"] = panel
	state["head"] = head
	if not state.has("rect"):
		state["rect"] = Rect2(MARGIN, MARGIN, 360, 320)
	panels[key] = state


# ============================================================================
# Where each panel goes
# ============================================================================

func _process(_delta: float) -> void:
	if canvas == null:
		return
	# The chart makes room for the sidebars.
	var left := sidebar_width("left")
	var right := sidebar_width("right")
	if view.offset_left != left or view.offset_right != -right:
		view.offset_left = left
		view.offset_right = -right
	for key in panels:
		var p: Dictionary = panels[key]
		if not p["panel"].visible:
			continue
		var r := _rect_of(key)
		if p["panel"].position != r.position or p["panel"].size != r.size:
			p["panel"].position = r.position
			p["panel"].size = r.size


## Where a panel is now, in canvas coordinates.
func _rect_of(key: String) -> Rect2:
	var p: Dictionary = panels[key]
	if p["mode"] == "dock":
		return dock_rect(p["side"], _slot_of(key))
	return _clamped(p["rect"])


## A docked panel's slot, but "full" when it's alone in its sidebar (the other half is
## empty or closed).
func _slot_of(key: String) -> String:
	var p: Dictionary = panels[key]
	if p["slot"] == "full":
		return "full"
	for other in panels:
		var o: Dictionary = panels[other]
		if other != key and o["mode"] == "dock" and o["side"] == p["side"] and o["panel"].visible:
			return p["slot"]
	return "full"


## How wide a sidebar is: 0 when no open panel is docked there.
func sidebar_width(side: String) -> float:
	for key in panels:
		var p: Dictionary = panels[key]
		if p["mode"] == "dock" and p["side"] == side and p["panel"].visible:
			return _width(side)
	return 0.0


func _width(side: String) -> float:
	return clampf(widths[side], MIN_SIZE.x, maxf(MIN_SIZE.x, canvas.size.x * 0.45))


## The room in a sidebar, top to bottom.
func _side_span(_side: String) -> Vector2:
	return Vector2(0, maxf(canvas.size.y, MIN_SIZE.y))


func dock_rect(side: String, slot: String) -> Rect2:
	var w := _width(side)
	var span := _side_span(side)
	var mid: float = span.x + (span.y - span.x) * float(splits[side])
	var x := 0.0 if side == "left" else canvas.size.x - w
	match slot:
		"top": return Rect2(x, span.x, w, mid - GAP / 2.0 - span.x)
		"bottom": return Rect2(x, mid + GAP / 2.0, w, span.y - mid - GAP / 2.0)
	return Rect2(x, span.x, w, span.y - span.x)


## A floating panel stays at least partly on the canvas and isn't too small.
func _clamped(r: Rect2) -> Rect2:
	r.size = r.size.max(MIN_SIZE)
	r.size = r.size.min(canvas.size - Vector2(2 * MARGIN, 2 * MARGIN)).max(MIN_SIZE)
	r.position.x = clampf(r.position.x, MARGIN - r.size.x + 80, canvas.size.x - 80)
	r.position.y = clampf(r.position.y, 0, maxf(0, canvas.size.y - 40))
	return r


## Dock a panel. Another panel on the same side makes room: a full-height panel there
## starts floating, a top or bottom one moves to the other half.
func dock_panel(key: String, side: String, slot: String) -> void:
	for other in panels:
		var o: Dictionary = panels[other]
		if other == key or o["mode"] != "dock" or o["side"] != side:
			continue
		if slot == "full":
			set_float(other, dock_rect(o["side"], o["slot"]).grow(-20))
		elif o["slot"] == "full" or o["slot"] == slot:
			o["slot"] = "bottom" if slot == "top" else "top"
	var p: Dictionary = panels[key]
	p["mode"] = "dock"
	p["side"] = side
	p["slot"] = slot


func set_float(key: String, rect: Rect2) -> void:
	var p: Dictionary = panels[key]
	p["mode"] = "float"
	p["rect"] = rect


func _save() -> void:
	var out := {}
	for key in panels:
		var p: Dictionary = panels[key]
		var r: Rect2 = p["rect"]
		out[key] = {"mode": p["mode"], "side": p.get("side", "left"), "slot": p.get("slot", "top"),
				"rect": [r.position.x, r.position.y, r.size.x, r.size.y]}
	ed.set_setting("panel_layout", {"panels": out, "widths": widths, "splits": splits})


# ============================================================================
# Dragging: the title bar moves, the edges resize
# ============================================================================

func _on_head_input(event: InputEvent, key: String) -> void:
	var panel: PanelContainer = panels[key]["panel"]
	var edges := _edges_at(key, panel.get_local_mouse_position())  # the top edge runs over the title bar
	if _drag.is_empty() and event is InputEventMouseMotion:
		panels[key]["head"].mouse_default_cursor_shape = Control.CURSOR_MOVE if edges == Vector2i.ZERO else _cursor_for(edges)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if edges != Vector2i.ZERO:
			_drag = {"key": key, "kind": "resize", "edges": edges, "rect": _rect_of(key)}
		else:
			# A docked panel only comes off its side once it's really dragged (not on a click).
			var mouse := canvas.get_local_mouse_position()
			_drag = {"key": key, "kind": "move" if panels[key]["mode"] == "float" else "undock",
					"start": mouse, "offset": mouse - _rect_of(key).position}
		panel.accept_event()
	else:
		_continue_drag(event)


func _on_panel_input(event: InputEvent, key: String) -> void:
	var panel: PanelContainer = panels[key]["panel"]
	if _drag.is_empty() and event is InputEventMouseMotion:
		panel.mouse_default_cursor_shape = _cursor_for(_edges_at(key, event.position))
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var edges := _edges_at(key, event.position)
		if edges != Vector2i.ZERO:
			_drag = {"key": key, "kind": "resize", "edges": edges, "rect": _rect_of(key)}
			panel.accept_event()
	else:
		_continue_drag(event)


## Which edges the mouse is on (x: -1 left, 1 right; y: -1 top, 1 bottom), keeping only
## the ones that may be dragged: all of them when floating; when docked, the inner side
## and the edge it shares with the other half.
func _edges_at(key: String, local: Vector2) -> Vector2i:
	var p: Dictionary = panels[key]
	var size: Vector2 = p["panel"].size
	var e := Vector2i(0, 0)
	if local.x < EDGE:
		e.x = -1
	elif local.x > size.x - EDGE:
		e.x = 1
	if local.y < EDGE:
		e.y = -1
	elif local.y > size.y - EDGE:
		e.y = 1
	if p["mode"] == "dock":
		var slot := _slot_of(key)
		if (p["side"] == "left" and e.x == -1) or (p["side"] == "right" and e.x == 1):
			e.x = 0
		if slot == "full" or (slot == "top" and e.y == -1) or (slot == "bottom" and e.y == 1):
			e.y = 0
	return e


func _cursor_for(e: Vector2i) -> Control.CursorShape:
	if e.x != 0 and e.y != 0:
		return Control.CURSOR_FDIAGSIZE if e.x == e.y else Control.CURSOR_BDIAGSIZE
	if e.x != 0:
		return Control.CURSOR_HSIZE
	if e.y != 0:
		return Control.CURSOR_VSIZE
	return Control.CURSOR_ARROW


func _continue_drag(event: InputEvent) -> void:
	if _drag.is_empty():
		return
	var key: String = _drag["key"]
	var p: Dictionary = panels[key]
	var mouse := canvas.get_local_mouse_position()
	if event is InputEventMouseMotion:
		if _drag["kind"] == "undock":
			if mouse.distance_to(_drag["start"]) < UNDOCK_DISTANCE:
				return
			set_float(key, _rect_of(key))  # dragging a docked panel takes it off the side
			_drag["kind"] = "move"
		if _drag["kind"] == "move":
			var r: Rect2 = p["rect"]
			r.position = mouse - _drag["offset"]
			p["rect"] = r
			var target := _dock_target(mouse)
			preview.visible = not target.is_empty()
			if preview.visible:
				var pr := dock_rect(target[0], target[1])
				preview.position = pr.position
				preview.size = pr.size
				canvas.move_child(preview, canvas.get_child_count() - 1)
		else:
			_resize(key, mouse)
		p["panel"].accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if _drag["kind"] == "move":
			var target := _dock_target(mouse)
			if not target.is_empty():
				dock_panel(key, target[0], target[1])
		preview.visible = false
		_drag = {}
		_save()
		p["panel"].accept_event()


## Where a panel dragged to `mouse` would dock: [side, slot], or [] when it floats.
## Near the left or right edge of the canvas; the top third docks at the top, the
## bottom third at the bottom, and the middle the full height.
func _dock_target(mouse: Vector2) -> Array:
	var side := ""
	if mouse.x < SNAP:
		side = "left"
	elif mouse.x > canvas.size.x - SNAP:
		side = "right"
	if side == "":
		return []
	var span := _side_span(side)
	var t := (mouse.y - span.x) / maxf(1.0, span.y - span.x)
	return [side, "top" if t < 0.33 else ("bottom" if t > 0.67 else "full")]


func _resize(key: String, mouse: Vector2) -> void:
	var p: Dictionary = panels[key]
	var e: Vector2i = _drag["edges"]
	if p["mode"] == "dock":
		var side: String = p["side"]
		if e.x != 0:
			widths[side] = clampf(mouse.x if side == "left" else canvas.size.x - mouse.x,
					MIN_SIZE.x, canvas.size.x * 0.45)
		if e.y != 0:
			var span := _side_span(side)
			splits[side] = clampf((mouse.y - span.x) / maxf(1.0, span.y - span.x), 0.15, 0.85)
		return
	var r: Rect2 = _drag["rect"]
	var left := r.position.x
	var right := r.end.x
	var top := r.position.y
	var bottom := r.end.y
	if e.x == -1:
		left = minf(mouse.x, right - MIN_SIZE.x)
	elif e.x == 1:
		right = maxf(mouse.x, left + MIN_SIZE.x)
	if e.y == -1:
		top = minf(mouse.y, bottom - MIN_SIZE.y)
	elif e.y == 1:
		bottom = maxf(mouse.y, top + MIN_SIZE.y)
	p["rect"] = Rect2(left, top, right - left, bottom - top)
