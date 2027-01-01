extends PanelContainer
class_name BWDockWindow
## One window over the canvas (Variables, Problems, Controls, Groups): its title row, with the
## title, its own buttons, the Dock menu and the x, and where it is now. Whoever makes one
## (BWPanels.add_window()) only puts its contents in `box`. Docking, moving and resizing are in
## panels.gd.

var title: Label
var box: VBoxContainer   # the title row, then the window's contents
var head: HBoxContainer  # the title row: dragging it moves the window
var dock: MenuButton
var close: Button
var refresh: Callable    # fills the window, each time it opens

var mode := "dock"       # "dock" or "float"
var side := "left"       # docked: "left" or "right"
var slot := "top"        # docked: "top", "bottom" or "full" height
var rect := Rect2()      # floating: where, in canvas coordinates
var style := ""          # the background it has now (theme.gd)


func _init() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	box = VBoxContainer.new()
	add_child(box)
	head = HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.mouse_default_cursor_shape = Control.CURSOR_MOVE
	box.add_child(head)
	title = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true  # a narrow sidebar cuts the title short instead of getting wider
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(title)
	dock = MenuButton.new()
	dock.text = "Dock"
	dock.tooltip_text = "Dock this window in a sidebar, or let it float (or drag its title bar against a side)"
	dock.flat = false
	head.add_child(dock)
	close = Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	head.add_child(close)


## A button of the window's own in the title row, before the Dock menu.
func add_button(text: String, on_click: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_click)
	head.add_child(b)
	head.move_child(b, dock.get_index())
	return b


## The window's contents, under the title row: they get the rest of the height, down to 40.
func add_content(content: Control) -> void:
	content.custom_minimum_size = Vector2(0, 40)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(content)
