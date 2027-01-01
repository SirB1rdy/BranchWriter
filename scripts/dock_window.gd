extends PanelContainer
class_name BWDockWindow
## One window over the canvas (Variables, Problems, Controls, Groups): its bar, with the title,
## its own buttons, the Dock menu and the x (title_row.gd), and where it is now. Whoever makes
## one (BWPanels.add_window()) only adds its buttons (add_button()) and its contents
## (add_content()). Docking, moving and resizing are in panels.gd.

var box: VBoxContainer   # the bar, then the window's contents
var head: BWTitleRow     # the bar: dragging it moves the window
var refresh: Callable    # fills the window, each time it opens

var mode := "dock"       # "dock" or "float"
var side := "left"       # docked: "left" or "right"
var slot := "top"        # docked: "top", "bottom" or "full" height
var rect := Rect2()      # floating: where, in canvas coordinates
var style := ""          # see set_style()


func _init() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE  # (the edges are the window's: resizing)
	add_child(box)
	head = BWTitleRow.new()
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_MOVE
	box.add_child(head)
	set_style(".window")


## A button of the window's own in the bar, before the Dock menu.
func add_button(text: String, on_click: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_click)
	head.add_button(b)
	return b


## Its look, docked or floating (theme.gd: "panel.*" and "panel_bar").
func set_style(new_style: String) -> void:
	if new_style == style:
		return
	style = new_style
	add_theme_stylebox_override("panel", BWTheme.box("panel" + style))
	head.set_bar(BWTheme.box("panel_bar" if style == ".window" else "panel_bar.docked"))


## The window's contents, under the bar: they get the rest of the height, down to 40.
func add_content(content: Control) -> void:
	content.custom_minimum_size = Vector2(0, 40)
	var room := MarginContainer.new()
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for edge in ["left", "right", "top", "bottom"]:
		room.add_theme_constant_override("margin_" + edge, BWTheme.PANEL_MARGIN)
	room.add_child(content)
	box.add_child(room)
