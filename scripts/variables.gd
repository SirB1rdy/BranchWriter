extends Control
class_name BWVariables
## The Variables panel (View > Variables panel): every variable used in the conditions,
## with how often and where. Click a use to jump to its node. A variable that's used only
## once and has a name close to another one is marked: probably a typo (has_kye next to
## has_key). Rename changes a variable in every condition at once, as one undo step.
##
## The variables themselves are found by checks.gd.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor. Its other parts
## are ed.grouping, ed.locks, ed.tidying, ed.wire_follow, ed.files, ed.help_tools,
## ed.checks, ed.variables and ed.panels (see the list at the top of main.gd).

var ed: BWEditor

var panel: PanelContainer
var title: Label
var tree: Tree
var rename_button: Button
var rename_dialog: ConfirmationDialog
var rename_edit: LineEdit
var rename_label: Label
var _rename_from := ""


func build_panel(canvas: Control) -> void:
	panel = PanelContainer.new()
	ed.solid_panel(panel)
	panel.visible = false
	var box := VBoxContainer.new()
	panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	title = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	rename_button = Button.new()
	rename_button.text = "Rename..."
	rename_button.tooltip_text = "Rename the selected variable in every condition"
	rename_button.focus_mode = Control.FOCUS_NONE
	rename_button.disabled = true
	rename_button.pressed.connect(_ask_rename)
	head.add_child(rename_button)
	var close := Button.new()
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): set_open(false))
	head.add_child(close)
	tree = Tree.new()
	tree.custom_minimum_size = Vector2(0, 40)
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.hide_root = true
	tree.columns = 2
	tree.set_column_expand(1, false)
	tree.set_column_custom_minimum_width(1, 90)
	tree.item_selected.connect(_on_item_selected)
	tree.item_activated.connect(_on_item_activated)
	box.add_child(tree)
	canvas.add_child(panel)
	ed.panels.add_panel("variables", panel, head, {"mode": "dock", "side": "left", "slot": "top"})

	rename_dialog = ConfirmationDialog.new()
	rename_dialog.title = "Rename variable"
	rename_dialog.ok_button_text = "Rename"
	var rename_box := VBoxContainer.new()
	rename_label = Label.new()
	rename_box.add_child(rename_label)
	rename_edit = LineEdit.new()
	rename_edit.custom_minimum_size = Vector2(300, 0)
	rename_box.add_child(rename_edit)
	rename_dialog.add_child(rename_box)
	rename_dialog.register_text_enter(rename_edit)
	rename_dialog.confirmed.connect(_do_rename)
	add_child(rename_dialog)
	set_open(ed.get_setting("variables_panel", false))


func is_open() -> bool:
	return panel != null and panel.visible


## View > Variables panel. Remembered between runs.
func set_open(open: bool) -> void:
	panel.visible = open
	ed.set_setting("variables_panel", open)
	if open:
		refresh()


## Fill the list again from the chart (keeps which variables were expanded and selected).
func refresh() -> void:
	var expanded := {}
	var selected_name := _selected_variable()
	var root_old := tree.get_root()
	if root_old != null:
		for item in root_old.get_children():
			if not item.collapsed:
				expanded[item.get_metadata(0)] = true
	tree.clear()
	var root := tree.create_item()
	var vars: Dictionary = ed.checks.variables()
	title.text = "Variables: %d" % vars.size()
	rename_button.disabled = true
	if vars.is_empty():
		var none := tree.create_item(root)
		none.set_text(0, "No conditions use variables yet")
		none.set_selectable(0, false)
		none.set_selectable(1, false)
		none.set_custom_color(0, Color(1, 1, 1, 0.5))
		return
	var row := 0
	for v in vars:
		var uses: Array = vars[v]
		var item := tree.create_item(root)
		item.set_text(0, v)
		item.set_metadata(0, v)
		item.set_text(1, "used once" if uses.size() == 1 else "%d uses" % uses.size())
		item.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		var twin := typo_of(v, vars) if uses.size() == 1 else ""
		if twin != "":
			var tip := "Used only once, and close to '%s': a typo?" % twin
			item.set_custom_color(0, BWChecks.MARK_COLOR)
			item.set_custom_color(1, BWChecks.MARK_COLOR)
			item.set_tooltip_text(0, tip)
			item.set_tooltip_text(1, tip)
		if row % 2 == 0:  # every other variable a bit lighter, like the other lists
			item.set_custom_bg_color(0, Color(1, 1, 1, 0.06))
			item.set_custom_bg_color(1, Color(1, 1, 1, 0.06))
		row += 1
		for use in uses:
			var child := tree.create_item(item)
			child.set_text(0, "%s · option %d: %s" % [use["node"].get_id(), use["port"] + 1, use["condition"]])
			child.set_tooltip_text(0, "Click to go to %s" % use["node"].get_id())
			child.set_metadata(0, use["node"])
		item.collapsed = not expanded.has(v)
		if v == selected_name:
			item.select(0)
			rename_button.disabled = false


func _selected_variable() -> String:
	var item: TreeItem = tree.get_selected() if tree != null else null
	if item == null:
		return ""
	var meta = item.get_metadata(0)
	if meta is String:
		return meta
	var parent := item.get_parent()
	return str(parent.get_metadata(0)) if parent != null and parent.get_metadata(0) is String else ""


## The variable that `name` (used once) is probably a typo of: another one whose name is
## at most 2 letters different, or "" when there's none.
static func typo_of(name: String, vars: Dictionary) -> String:
	var best := ""
	var best_distance := 3
	for other in vars:
		if other == name:
			continue
		var d := edit_distance(name.to_lower(), other.to_lower())
		if d < best_distance and mini(name.length(), other.length()) >= 3:
			best = other
			best_distance = d
	return best


## How many letters to add, remove, change or swap to turn `a` into `b`.
static func edit_distance(a: String, b: String) -> int:
	var prev2: Array[int] = []
	var prev: Array[int] = []
	for j in b.length() + 1:
		prev.append(j)
	for i in range(1, a.length() + 1):
		var row: Array[int] = [i]
		for j in range(1, b.length() + 1):
			var cost := 0 if a[i - 1] == b[j - 1] else 1
			var d := mini(mini(prev[j] + 1, row[j - 1] + 1), prev[j - 1] + cost)
			if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
				d = mini(d, prev2[j - 2] + 1)  # two letters swapped (has_kye / has_key)
			row.append(d)
		prev2 = prev
		prev = row
	return prev[b.length()]


## A variable: it can be renamed. One of its uses: go to that node.
func _on_item_selected() -> void:
	var item := tree.get_selected()
	rename_button.disabled = _selected_variable() == ""
	var meta = item.get_metadata(0) if item != null else null
	if meta != null and not meta is String and is_instance_valid(meta):
		ed.wire_follow.jump_to_node(meta, true)


## Double-click (or Enter) on a variable opens or closes its list of uses.
func _on_item_activated() -> void:
	var item := tree.get_selected()
	if item != null and item.get_metadata(0) is String:
		item.collapsed = not item.collapsed


func _ask_rename() -> void:
	_rename_from = _selected_variable()
	if _rename_from == "":
		return
	rename_label.text = "New name for '%s' in every condition:" % _rename_from
	rename_edit.text = _rename_from
	rename_dialog.popup_centered()
	rename_edit.grab_focus()
	rename_edit.select_all()


func _do_rename() -> void:
	var to := rename_edit.text.strip_edges()
	if _rename_from == "" or to == _rename_from:
		return
	if not to.is_valid_ascii_identifier() or to.to_lower() in BWChecks.KEYWORDS:
		ed.set_status("'%s' can't be a variable name: use letters, digits and _, not starting with a digit" % to)
		return
	var merged: bool = ed.checks.variables().has(to)
	var count := rename_variable(_rename_from, to)
	ed.set_status("Renamed '%s' to '%s' in %d condition(s)%s" % [_rename_from, to, count,
			" (it was already used, so they're one variable now)" if merged else ""])


## Rename a variable in every condition (whole words only, not inside quotes). Returns
## how many conditions changed; all of it is one undo step.
func rename_variable(from: String, to: String) -> int:
	var count := 0
	for node in ed.dialogue_nodes():
		for port in node.output_count():
			var cond: String = node.get_output_condition(port)
			var changed := replace_word(cond, from, to)
			if changed != cond:
				node.set_output_condition(port, changed)
				count += 1
	if count > 0:
		ed.commit()
	return count


## `text` with every whole word `from` replaced by `to`, skipping texts in quotes.
static func replace_word(text: String, from: String, to: String) -> String:
	var out := ""
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == "\"" or ch == "'":
			var end := text.find(ch, i + 1)
			end = n - 1 if end == -1 else end
			out += text.substr(i, end - i + 1)
			i = end + 1
		elif ch == "_" or ch.to_lower() != ch.to_upper():
			var start := i
			while i < n and (text[i] == "_" or text[i].to_lower() != text[i].to_upper() or text[i].is_valid_int()):
				i += 1
			var word := text.substr(start, i - start)
			out += to if word == from else word
		else:
			out += ch
			i += 1
	return out
