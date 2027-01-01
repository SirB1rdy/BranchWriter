extends Control
class_name BWWindows
## The Windows menu: open or close each window (one of each): Variables, Problems,
## Controls and Groups. The windows themselves can be docked or float (panels.gd).
## This file also has the Groups window: every group with its colour and how many nodes
## it has; click one to go to it, double-click (or Enter) to fold or open it.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables, ed.panels and ed.windows (see the list at the top of main.gd).

var ed: BWEditor

## The Windows menu: label and the window's key in panels.gd.
const WINDOWS := [
	["Variables", "variables"],
	["Problems", "problems"],
	["Groups", "groups"],
	["Controls", "controls"],
]

var menu: PopupMenu


## The Windows menu in the menu bar.
func build_menu(menubar: MenuBar) -> void:
	menu = PopupMenu.new()
	menu.name = "Windows"
	menu.hide_on_checkable_item_selection = false  # stays open to tick several; click outside to close
	for i in WINDOWS.size():
		menu.add_check_item(WINDOWS[i][0], i)
	menu.set_item_tooltip(0, "Every variable used in the conditions, with where it's used; rename one everywhere")
	menu.set_item_tooltip(1, "Everything the checker finds: dead ends, nodes that can't be reached, bad conditions...")
	menu.set_item_tooltip(2, "Every group: go to one, fold or open it")
	menu.set_item_tooltip(3, "Every mouse action and shortcut")
	menu.id_pressed.connect(func(i: int):
		var key: String = WINDOWS[i][1]
		if key == "problems" and not ed.panels.is_open(key):
			ed.help_tools.start_problems()  # (also says how many it found)
		else:
			ed.panels.set_open(key, not ed.panels.is_open(key))
		menu.set_item_checked(i, ed.panels.is_open(key)))
	menu.about_to_popup.connect(func():
		for i in WINDOWS.size():
			menu.set_item_checked(i, ed.panels.is_open(WINDOWS[i][1])))
	menubar.add_child(menu)


# ============================================================================
# The Groups window
# ============================================================================

var groups_panel: PanelContainer
var groups_title: Label
var groups_list: ItemList


func build_groups_panel(canvas: Control) -> void:
	groups_panel = PanelContainer.new()
	ed.solid_panel(groups_panel)
	groups_panel.visible = false
	var box := VBoxContainer.new()
	groups_panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	groups_title = Label.new()
	groups_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	groups_title.clip_text = true
	groups_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(groups_title)
	for b in [["Fold all", true], ["Open all", false]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_fold_all.bind(b[1]))
		head.add_child(btn)
	var close := Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): ed.panels.set_open("groups", false))
	head.add_child(close)
	groups_list = ItemList.new()
	groups_list.custom_minimum_size = Vector2(0, 40)
	groups_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	groups_list.item_selected.connect(_on_group_selected)
	groups_list.item_activated.connect(_on_group_activated)
	box.add_child(groups_list)
	canvas.add_child(groups_panel)
	ed.panels.add_panel("groups", groups_panel, head, {"mode": "dock", "side": "left", "slot": "bottom"}, refresh_groups)


## Fill the list again (after every change, while the window is open).
func refresh_groups() -> void:
	var selected := ""
	var sel := groups_list.get_selected_items()
	if not sel.is_empty():
		selected = str(groups_list.get_item_metadata(sel[0]))
	groups_list.clear()
	var names: Array = ed.grouping.boxes.keys()
	names.sort_custom(func(a, b): return str(a).to_lower() < str(b).to_lower())
	groups_title.text = "Groups: %d" % names.size()
	for g in names:
		var f: GraphFrame = ed.grouping.boxes[g]
		var count: int = ed.grouping.group_nodes(g).size()
		var state := PackedStringArray()
		if f.get_meta("collapsed", false):
			state.append("folded")
		if ed.locks.group_locked(f) > 0:
			state.append("locked" if ed.locks.group_locked(f) == 2 else "partly locked")
		var text := "%s  (%d node%s%s)" % [g, count, "" if count == 1 else "s", (", " + ", ".join(state)) if not state.is_empty() else ""]
		var i := groups_list.add_item(text)
		groups_list.set_item_metadata(i, g)
		groups_list.set_item_icon_modulate(i, Color.WHITE)
		groups_list.set_item_custom_fg_color(i, Color.html(str(f.get_meta("color", "#ffffff"))).lerp(BWTheme.colour("colour.text.bright"), 0.35))
		groups_list.set_item_tooltip(i, "Click: go to %s. Double-click: fold or open it." % g)
		if i % 2 == 0:
			groups_list.set_item_custom_bg_color(i, BWTheme.colour("colour.list.stripe"))
		if g == selected:
			groups_list.select(i)
	if names.is_empty():
		groups_list.add_item("No groups yet (select nodes and press Ctrl+G)")
		groups_list.set_item_disabled(0, true)


func _box_of(index: int) -> GraphFrame:
	var g = groups_list.get_item_metadata(index)
	return ed.grouping.boxes.get(str(g)) if g != null else null


## Click: select the group's box and go to it.
func _on_group_selected(index: int) -> void:
	var f := _box_of(index)
	if f == null:
		return
	ed.select_all_nodes(false)
	ed.graph.set_selected(f)
	ed.wire_follow._glide_to(f.position_offset + f.size / 2.0)


## Double-click or Enter: fold or open it (an undo step).
func _on_group_activated(index: int) -> void:
	var f := _box_of(index)
	if f == null:
		return
	ed.grouping.set_collapsed(f, not f.get_meta("collapsed", false))
	ed.dialogue.commit()


func _fold_all(fold: bool) -> void:
	var changed := 0
	for f in ed.grouping.boxes.values():
		if f.get_meta("collapsed", false) != fold:
			ed.grouping.set_collapsed(f, fold)
			changed += 1
	if changed > 0:
		ed.dialogue.commit()
	ed.set_status("%s %d group(s)" % ["Folded" if fold else "Opened", changed])
