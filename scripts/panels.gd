extends Control
class_name BWPanels
## The windows over the canvas (Variables, Problems, Controls, Groups; see the Windows
## menu, one of each). Each window can:
##   - dock in a sidebar on the left or right, at the top, the bottom or the full height:
##     drag it by its title bar against a side (a blue box shows where it will go, like
##     docking in Blender) or pick a place in its Dock menu. Docked windows lie over the
##     chart, on a sidebar background; the chart itself doesn't move or change size, but
##     F and jumping to a node centre it in the part you can still see.
##     A window docked at the top or the bottom keeps its half; drag its inner edge all the
##     way to the end to make it full height, or drag a full-height one's edge back.
##     Drag a sidebar's inner edge to make it wider: both windows on a side are always
##     equally wide.
##   - float over the chart: drag it by its title bar, resize it at any edge or corner.
## Where every window is, which are open and how wide the sidebars are is remembered.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

var ed: BWEditor

const MARGIN := 12.0       # how far a floating window stays inside the canvas
const GAP := 0.0           # space between a top and a bottom window in a sidebar (a line divides them)
const EDGE := 10.0         # how close to a window's edge the mouse must be to resize it
const UNDOCK_DISTANCE := 8.0  # how far a docked window must be dragged before it comes off its side
const SNAP := 60.0         # how close to a canvas side a dragged window docks
const FULL_AT := 0.92      # dragging a half-height window's edge past this makes it full height
const MIN_SIZE := Vector2(220, 110)
const SIDEBAR_WIDTH := 360.0  # how wide a new sidebar is (both sides the same)
const DOCK_ITEMS := [      # the Dock menu: label, side, slot
	["Float", "", ""],
	["Left: top", "left", "top"], ["Left: bottom", "left", "bottom"], ["Left: full height", "left", "full"],
	["Right: top", "right", "top"], ["Right: bottom", "right", "bottom"], ["Right: full height", "right", "full"],
]

var canvas: Control           # the area under the top bar; the windows lie over it
var view: Control             # the chart with its minimap and Find bar (always the full canvas)
var preview: Panel            # the blue box that shows where a dragged window will dock
var backgrounds := {}         # side -> the sidebar background Panel
var panels := {}              # key -> {"panel", "head", "on_open", "mode": "float"/"dock", "side", "slot", "rect"}
var widths := {"left": SIDEBAR_WIDTH, "right": SIDEBAR_WIDTH}
var splits := {"left": 0.5, "right": 0.5}
var _drag := {}               # what's being dragged right now
var _minimap_base := Vector2.ZERO  # the minimap's and the Find bar's own offsets, before
var _find_base := Vector2.ZERO     # they move out from under the right sidebar


func setup(p_canvas: Control, p_view: Control) -> void:
	canvas = p_canvas
	view = p_view
	for side in ["left", "right"]:
		var bg := Panel.new()
		bg.add_theme_stylebox_override("panel", BWTheme.box("sidebar." + side))  # colour.sidebar.*
		bg.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on an empty part don't reach the chart
		bg.visible = false
		canvas.add_child(bg)
		backgrounds[side] = bg
	preview = Panel.new()
	preview.add_theme_stylebox_override("panel", BWTheme.box("dock_preview"))  # colour.dock_preview.*
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.visible = false
	canvas.add_child(preview)
	var saved: Dictionary = ed.get_setting("panel_layout", {})
	for side in ["left", "right"]:
		widths[side] = float(saved.get("widths", {}).get(side, widths[side]))
		splits[side] = float(saved.get("splits", {}).get(side, splits[side]))
	_minimap_base = Vector2(ed.minimap.offset_left, ed.minimap.offset_right)
	_find_base = Vector2(ed.wire_follow.find_bar.offset_left, ed.wire_follow.find_bar.offset_right)


## Make `panel` (already in the canvas) a window: movable, resizable and dockable. `head` is
## its title row: dragging it moves the window, and the Dock menu is added to it.
## `start` is where it goes the first time: {"mode", "side", "slot"}. `on_open` runs each
## time it's opened (to fill it). Windows start closed unless they were open last time.
func add_panel(key: String, panel: PanelContainer, head: Control, start: Dictionary, on_open := Callable()) -> void:
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_MOVE
	head.gui_input.connect(_on_head_input.bind(key))
	panel.gui_input.connect(_on_panel_input.bind(key))
	var dock := MenuButton.new()
	dock.text = "Dock"
	dock.tooltip_text = "Dock this window in a sidebar, or let it float (or drag its title bar against a side)"
	dock.flat = false
	for i in DOCK_ITEMS.size():
		dock.get_popup().add_item(DOCK_ITEMS[i][0], i)
	dock.get_popup().id_pressed.connect(func(i: int):
		if DOCK_ITEMS[i][1] == "":
			set_float(key, _rect_of(key))
		else:
			_place(key, DOCK_ITEMS[i][1], DOCK_ITEMS[i][2])
		_save())
	head.add_child(dock)
	head.move_child(dock, head.get_child_count() - 2)  # just before the close button
	var saved: Dictionary = ed.get_setting("panel_layout", {}).get("panels", {}).get(key, {})
	var state := start.duplicate()
	state["mode"] = str(saved.get("mode", state.get("mode", "dock")))
	state["side"] = str(saved.get("side", state.get("side", "left")))
	state["slot"] = str(saved.get("slot", state.get("slot", "top")))
	var r: Array = saved.get("rect", [])
	state["rect"] = Rect2(r[0], r[1], r[2], r[3]) if r.size() == 4 else Rect2(MARGIN + 40, MARGIN + 40, 360, 320)
	state["panel"] = panel
	state["head"] = head
	state["on_open"] = on_open
	panels[key] = state
	panel.visible = false
	if bool(saved.get("open", false)):
		set_open.call_deferred(key, true)


func is_open(key: String) -> bool:
	return panels.has(key) and panels[key]["panel"].visible


## Open or close a window (the Windows menu, its x button).
func set_open(key: String, open: bool) -> void:
	if not panels.has(key):
		return
	var p: Dictionary = panels[key]
	p["panel"].visible = open
	if open:
		canvas.move_child(p["panel"], canvas.get_child_count() - 1)  # on top of the others
		if p["mode"] == "dock":
			dock_panel(key, p["side"], p["slot"])  # windows already in that spot make room
		if p["on_open"].is_valid():
			p["on_open"].call()
	_save()


# ============================================================================
# Where each window goes
# ============================================================================

func _process(_delta: float) -> void:
	if canvas == null:
		return
	# The sidebar backgrounds, and the minimap and Find bar out from under the right sidebar.
	for side in backgrounds:
		var w := sidebar_width(side)
		var bg: Panel = backgrounds[side]
		bg.visible = w > 0.0
		if bg.visible:
			var r := Rect2(0.0 if side == "left" else canvas.size.x - w, 0.0, w, canvas.size.y)
			if bg.position != r.position or bg.size != r.size:
				bg.position = r.position
				bg.size = r.size
	var right := sidebar_width("right")
	if ed.minimap.offset_right != _minimap_base.y - right:
		ed.minimap.offset_left = _minimap_base.x - right
		ed.minimap.offset_right = _minimap_base.y - right
	var find: Control = ed.wire_follow.find_bar
	if find.offset_right != _find_base.y - right:
		find.offset_left = _find_base.x - right
		find.offset_right = _find_base.y - right
	for key in panels:
		var p: Dictionary = panels[key]
		if not p["panel"].visible:
			continue
		# a docked window has no box of its own: the sidebar is its background (theme.gd)
		var style := "panel"
		if p["mode"] == "dock":
			style = "panel.docked_bottom" if p["slot"] == "bottom" else "panel.docked"
		if p.get("style", "") != style:
			p["style"] = style
			p["panel"].add_theme_stylebox_override("panel", BWTheme.box(style))
		var r := _rect_of(key)
		if p["panel"].position != r.position or p["panel"].size != r.size:
			p["panel"].position = r.position
			p["panel"].size = r.size


## Where a window is now, in canvas coordinates.
func _rect_of(key: String) -> Rect2:
	var p: Dictionary = panels[key]
	if p["mode"] == "dock":
		return dock_rect(p["side"], p["slot"])
	return _clamped(p["rect"])


func _docked_open(side: String) -> Array:
	var out := []
	for key in panels:
		var p: Dictionary = panels[key]
		if p["mode"] == "dock" and p["side"] == side and p["panel"].visible:
			out.append(key)
	return out


## How wide a sidebar is: 0 when no open window is docked there. Never narrower than what
## its windows need, so both windows on a side are always equally wide.
func sidebar_width(side: String) -> float:
	var keys := _docked_open(side)
	if keys.is_empty():
		return 0.0
	var need := MIN_SIZE.x
	for key in keys:
		need = maxf(need, panels[key]["panel"].get_combined_minimum_size().x)
	return clampf(maxf(widths[side], need), need, maxf(need, canvas.size.x * 0.45))


## The part of the canvas no sidebar covers, in canvas coordinates (F and jumping to a
## node centre the chart in it).
func free_rect() -> Rect2:
	var left := sidebar_width("left")
	var right := sidebar_width("right")
	return Rect2(left, 0, maxf(100.0, canvas.size.x - left - right), canvas.size.y)


func dock_rect(side: String, slot: String, split: float = splits[side]) -> Rect2:
	var w := sidebar_width(side)
	if w <= 0.0:  # (a preview of a sidebar that isn't there yet)
		w = clampf(widths[side], MIN_SIZE.x, maxf(MIN_SIZE.x, canvas.size.x * 0.45))
	var h := maxf(canvas.size.y, MIN_SIZE.y)
	var mid := h * split
	var x := 0.0 if side == "left" else canvas.size.x - w
	match slot:
		"top": return Rect2(x, 0, w, mid - GAP / 2.0)
		"bottom": return Rect2(x, mid + GAP / 2.0, w, h - mid - GAP / 2.0)
	return Rect2(x, 0, w, h)


## A floating window stays at least partly on the canvas and isn't too small.
func _clamped(r: Rect2) -> Rect2:
	r.size = r.size.max(MIN_SIZE)
	r.size = r.size.min(canvas.size - Vector2(2 * MARGIN, 2 * MARGIN)).max(MIN_SIZE)
	r.position.x = clampf(r.position.x, MARGIN - r.size.x + 80, canvas.size.x - 80)
	r.position.y = clampf(r.position.y, 0, maxf(0, canvas.size.y - 40))
	return r


## Dock a window where you dropped it or chose in its Dock menu.
func _place(key: String, side: String, slot: String) -> void:
	splits[side] = _split_for(key, side, slot)
	dock_panel(key, side, slot)


## Where the divider goes when a window docks here: it stays where you put it, but a top or
## bottom window that comes to a side without another one starts at half the height.
func _split_for(key: String, side: String, slot: String) -> float:
	var p: Dictionary = panels[key]
	var stays: bool = p["mode"] == "dock" and p["side"] == side and p["slot"] == slot
	var shared := _docked_open(side).any(func(k): return k != key and panels[k]["slot"] != "full")
	return splits[side] if stays or shared or slot == "full" else 0.5


## Dock a window. Open windows on the same side make room: a full-height one there starts
## floating, one in the same half moves to the other half (or floats when that's taken too).
func dock_panel(key: String, side: String, slot: String) -> void:
	for other in _docked_open(side):
		if other == key:
			continue
		var o: Dictionary = panels[other]
		if slot == "full":
			_push_out(other)
		elif o["slot"] == "full" or o["slot"] == slot:
			var free := "bottom" if slot == "top" else "top"
			var taken := _docked_open(side).any(func(k): return k != key and k != other and panels[k]["slot"] == free)
			if taken:
				_push_out(other)
			else:
				o["slot"] = free
	var p: Dictionary = panels[key]
	p["mode"] = "dock"
	p["side"] = side
	p["slot"] = slot
	_floating_on_top.call_deferred()


## Floating windows stay above docked ones, so a window docked over one can't hide it.
func _floating_on_top() -> void:
	var floating := []
	for k in panels:
		if panels[k]["mode"] == "float" and panels[k]["panel"].visible:
			floating.append(panels[k]["panel"])
	floating.sort_custom(func(a, b): return a.get_index() < b.get_index())
	for panel in floating:
		canvas.move_child(panel, canvas.get_child_count() - 1)


## A window that loses its place in a sidebar floats where it was (a bit smaller), on top
## of the others, so it can't end up hidden behind the window that took its place.
func _push_out(key: String) -> void:
	var p: Dictionary = panels[key]
	set_float(key, dock_rect(p["side"], p["slot"]).grow(-20))
	canvas.move_child.call_deferred(p["panel"], canvas.get_child_count() - 1)


func set_float(key: String, rect: Rect2) -> void:
	var p: Dictionary = panels[key]
	p["mode"] = "float"
	p["rect"] = rect


func _save() -> void:
	var out := {}
	for key in panels:
		var p: Dictionary = panels[key]
		var r: Rect2 = p["rect"]
		out[key] = {"mode": p["mode"], "side": p["side"], "slot": p["slot"], "open": p["panel"].visible,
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
			canvas.move_child(panel, canvas.get_child_count() - 1)  # the dragged window stays on top
			# A docked window only comes off its side once it's really dragged (not on a click).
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
## the ones that may be dragged: all of them when floating; when docked, the inner side,
## the edge facing the other half, and both ends of a full-height window (dragging one
## makes it a top or bottom window again).
func _edges_at(key: String, local: Vector2) -> Vector2i:
	var p: Dictionary = panels[key]
	var panel_size: Vector2 = p["panel"].size
	var e := Vector2i(0, 0)
	if local.x < EDGE:
		e.x = -1
	elif local.x > panel_size.x - EDGE:
		e.x = 1
	if local.y < EDGE:
		e.y = -1
	elif local.y > panel_size.y - EDGE:
		e.y = 1
	if p["mode"] == "dock":
		if (p["side"] == "left" and e.x == -1) or (p["side"] == "right" and e.x == 1):
			e.x = 0
		if (p["slot"] == "top" and e.y == -1) or (p["slot"] == "bottom" and e.y == 1):
			e.y = 0
		if p["slot"] == "full" and _docked_open(p["side"]).size() > 1:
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
			set_float(key, _rect_of(key))  # dragging a docked window takes it off the side
			_drag["kind"] = "move"
		if _drag["kind"] == "move":
			var r: Rect2 = p["rect"]
			r.position = mouse - _drag["offset"]
			p["rect"] = r
			var target := _dock_target(mouse)
			preview.visible = not target.is_empty()
			if preview.visible:
				var pr := dock_rect(target[0], target[1], _split_for(key, target[0], target[1]))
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
				_place(key, target[0], target[1])
		preview.visible = false
		_drag = {}
		_save()
		p["panel"].accept_event()


## Where a window dragged to `mouse` would dock: [side, slot], or [] when it floats.
## Near the left or right edge of the canvas; the top third docks at the top, the bottom
## third at the bottom, and the middle the full height.
func _dock_target(mouse: Vector2) -> Array:
	var side := ""
	if mouse.x < SNAP:
		side = "left"
	elif mouse.x > canvas.size.x - SNAP:
		side = "right"
	if side == "":
		return []
	var t := mouse.y / maxf(1.0, canvas.size.y)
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
			var t := clampf(mouse.y / maxf(1.0, canvas.size.y), 0.0, 1.0)
			var alone := _docked_open(side).size() == 1
			if p["slot"] == "full":  # dragging an end of a full-height window: a half again
				p["slot"] = "top" if e.y == 1 else "bottom"
			elif alone and ((p["slot"] == "top" and t > FULL_AT) or (p["slot"] == "bottom" and t < 1.0 - FULL_AT)):
				p["slot"] = "full"  # dragged all the way to the end: full height
				splits[side] = 0.5  # (not the end it was dragged to: the next window here gets a half)
				_drag = {}
				_save()
				return
			splits[side] = clampf(t, 0.15, 0.85) if not alone else clampf(t, 0.1, 0.95)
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
