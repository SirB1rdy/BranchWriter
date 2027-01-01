extends Control
class_name BWLock
## Lock: a locked node stays where it is (Ctrl+L). Tidy lays everything else out around it
## (see tidy.gd), and it can't be dragged unless View > Locked nodes can't be dragged is off.
## Locking a group locks all its nodes. Saved in the "locked" column ("1"), which Export
## clean leaves out.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

var ed: BWEditor


## Is this node locked?
func is_locked(node) -> bool:
	return node.get_meta("locked", false)


## Lock or unlock a node: whether it can be dragged, the "locked" label in its title bar,
## and its group's title ("· locked").
func set_locked(node, on: bool) -> void:
	node.set_meta("locked", on)
	node.draggable = not (on and ed.get_setting("lock_stops_drag", true))  # View > Locked nodes can't be dragged
	var bar: HBoxContainer = node.get_titlebar_hbox()
	var label: Label = node.get_meta("lock_label") if node.has_meta("lock_label") else null
	if label == null:
		label = Label.new()
		label.text = "locked"
		label.theme_type_variation = "BWLockLabel"  # colour.node.lock_label, font.size.small
		label.tooltip_text = "Locked: Tidy doesn't move it (Ctrl+L to unlock)"
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		bar.add_child(label)
		node.set_meta("lock_label", label)
	label.visible = on
	var group := ed.grouping.group_of(node)
	if ed.grouping.boxes.has(group):
		ed.grouping.style_frame(ed.grouping.boxes[group])


## 0: no node of the group is locked, 1: some are, 2: all are.
func group_locked(f: GraphFrame) -> int:
	var nodes := ed.grouping.group_nodes(str(f.get_meta("group")))
	var locked := nodes.filter(func(n): return is_locked(n)).size()
	return 0 if locked == 0 else (2 if locked == nodes.size() else 1)


## Ctrl+L: lock the selected nodes (or the selected group), or unlock them when they
## are all locked already.
func toggle_lock_selected() -> void:
	var nodes := ed.selected_nodes()
	if nodes.is_empty():
		var f := ed.grouping.selected_frame()
		if f != null:
			nodes = ed.grouping.group_nodes(str(f.get_meta("group")))
	if nodes.is_empty():
		ed.set_status("Select nodes or a group's box first, then Ctrl+L locks them")
		return
	var lock := not nodes.all(func(n): return is_locked(n))
	for n in nodes:
		set_locked(n, lock)
	ed.dialogue.commit()
	ed.set_status("%s %d node(s)%s" % ["Locked" if lock else "Unlocked", nodes.size(),
			": Tidy leaves them where they are" if lock else ""])
