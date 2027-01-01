extends Container
class_name BWTitleRow
## The bar at the top of a window (dock_window.gd), in the colours of the top bar: the title, the
## window's own buttons, the Dock menu and the x. When the whole title doesn't fit beside the buttons, they and the Dock menu
## go into one menu (the three dots). Only if it doesn't fit then either is it cut short.

const ICON_MORE := '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="#fff"><circle cx="8" cy="3.5" r="1.4"/><circle cx="8" cy="8" r="1.4"/><circle cx="8" cy="12.5" r="1.4"/></svg>'

var title := Label.new()
var dock := MenuButton.new()
var more := MenuButton.new()  # the three dots
var close := Button.new()
var _bar: StyleBox             # its background, and the room at its ends (theme.gd)
var _own: Array[Button] = []  # the window's own buttons
var _dock_items := PopupMenu.new()  # "Dock" in the three dots' menu


func _init() -> void:
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	dock.text = "Dock"
	dock.tooltip_text = "Dock this window in a sidebar, or let it float (or drag its title bar against a side)"
	dock.flat = false
	more.icon = DPITexture.create_from_string(ICON_MORE)
	more.tooltip_text = "More"
	more.flat = false
	more.visible = false
	more.about_to_popup.connect(_fill_menu)
	more.get_popup().index_pressed.connect(func(i: int): _own[i].pressed.emit())
	_dock_items.index_pressed.connect(func(i: int): dock.get_popup().index_pressed.emit(i))
	close.text = "x"
	close.focus_mode = Control.FOCUS_NONE
	for b in [dock, more, close]:
		b.theme_type_variation = "BWWindowButton"
	for c in [title, dock, more, close]:
		add_child(c)


func set_bar(bar: StyleBox) -> void:
	_bar = bar
	update_minimum_size()
	queue_sort()
	queue_redraw()


func set_title(text: String) -> void:
	title.text = text
	queue_sort()  # (it may need more or less room now)


func add_button(b: Button) -> void:
	b.theme_type_variation = "BWWindowButton"
	_own.append(b)
	add_child(b)
	move_child(b, dock.get_index())


## The same buttons and Dock places, as they are now (their names, and which are off).
func _fill_menu() -> void:
	var m := more.get_popup()
	m.clear()
	for b in _own:
		m.add_item(b.text)
		m.set_item_tooltip(-1, b.tooltip_text)
		m.set_item_disabled(-1, b.disabled)
	_dock_items.clear()
	for i in dock.get_popup().item_count:
		_dock_items.add_item(dock.get_popup().get_item_text(i))
	m.add_submenu_node_item("Dock", _dock_items)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_lay_out()
	elif what == NOTIFICATION_DRAW:
		draw_style_box(_bar, Rect2(Vector2.ZERO, size))
	elif what == NOTIFICATION_THEME_CHANGED:
		set_bar(_bar)


## As narrow as it can get: the three dots and the x.
func _get_minimum_size() -> Vector2:
	var least := Vector2(_gap() + _width([more, close]), 0)
	for c in get_children():
		least.y = maxf(least.y, c.get_combined_minimum_size().y)
	return least + _bar.get_minimum_size()


func _lay_out() -> void:
	var buttons: Array = _own + [dock]
	var font := title.get_theme_font("font")
	var title_width := ceilf(font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x) + 1.0
	var room := Rect2(_bar.get_offset(), size - _bar.get_minimum_size())
	var fits := title_width + _gap() + _width(buttons + [close]) <= room.size.x
	for b in buttons:
		b.visible = fits
	more.visible = not fits
	var right: Array = buttons + [close] if fits else [more, close]
	var x := room.end.x - _width(right)
	fit_child_in_rect(title, Rect2(room.position, Vector2(maxf(0, x - _gap() - room.position.x), room.size.y)))
	for b in right:
		var w: float = b.get_combined_minimum_size().x
		fit_child_in_rect(b, Rect2(x, room.position.y, w, room.size.y))
		x += w + _gap()


## How wide these are next to each other.
func _width(buttons: Array) -> float:
	var w: float = _gap() * (buttons.size() - 1)
	for b in buttons:
		w += b.get_combined_minimum_size().x
	return w


func _gap() -> float:
	return get_theme_constant("separation", "HBoxContainer")
