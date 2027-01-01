extends Control
class_name BWStatusBar
## The status bar: messages on the left, what's in the chart on the right (nodes, selected,
## problems, zoom).
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

var ed: BWEditor

var message: Label                # on the left (BWEditor.set_status())
var _counts: HBoxContainer        # on the right
var _count_nodes: Label
var _count_selected: Label
var _count_problems: Button        # click: the Problems window
var _count_zoom: Button            # click: back to 100%
var _counts_queued := false


func build(root: Control) -> void:
	var panel := PanelContainer.new()
	panel.theme_type_variation = "BWStatusBar"  # colour.bar.*
	root.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	panel.add_child(row)
	message = Label.new()
	message.theme_type_variation = "BWStatusText"
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Long messages get "..." instead of making the window wider.
	message.clip_text = true
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	message.custom_minimum_size = Vector2(80, 0)
	row.add_child(message)
	_counts = HBoxContainer.new()
	_counts.add_theme_constant_override("separation", 20)
	row.add_child(_counts)
	_count_nodes = _status_label()
	_count_selected = _status_label()
	_count_problems = _status_link("Open the Problems window", func():
		if not ed.panels.is_open("problems"):
			ed.help_tools.start_problems())
	_count_zoom = _status_link("Back to 100%", func(): ed.canvas.zoom_by(0.0))


func _status_label() -> Label:
	var l := Label.new()
	l.theme_type_variation = "BWStatusMuted"
	_counts.add_child(l)
	return l


## Words in the status bar you can click (BWStatusLink: text only, brighter on hover).
func _status_link(tip: String, on_click: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "BWStatusLink"
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(on_click)
	_counts.add_child(b)
	return b


## The counts in the status bar are worked out again once, at the end of this frame
## (selecting 500 nodes at once asks 500 times, but counts once).
func queue_counts() -> void:
	if _counts_queued:
		return
	_counts_queued = true
	_update_counts.call_deferred()


func _update_counts() -> void:
	_counts_queued = false
	var nodes := ed.nodes.all()
	var selected := nodes.filter(func(n): return n.selected).size()
	_count_nodes.text = "1 node" if nodes.size() == 1 else "%d nodes" % nodes.size()
	_count_selected.text = "%d selected" % selected
	_count_selected.visible = selected > 0
	var p := ed.dialogue.problem_count
	_count_problems.text = "1 problem" if p == 1 else "%d problems" % p
	_count_problems.visible = p >= 0
	_count_zoom.text = "Zoom %d%%" % roundi(ed.graph.zoom * 100.0)
