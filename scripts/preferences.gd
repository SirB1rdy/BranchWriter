extends Control
class_name BWPreferences
## Edit > Preferences (Ctrl+,): the settings window. Changes apply right away and are
## remembered (settings.cfg), so there's no Save button.
## For now it has the theme; the Canvas, Tidy and Keyboard pages come later.

var ed: BWEditor
var dialog: AcceptDialog
var _themes: ItemList


func build() -> void:
	dialog = AcceptDialog.new()
	dialog.title = "Preferences"
	dialog.ok_button_text = "Close"
	dialog.min_size = Vector2i(420, 240)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var heading := Label.new()
	heading.text = "Theme"
	heading.theme_type_variation = "BWHelpHeading"
	box.add_child(heading)
	_themes = ItemList.new()
	_themes.auto_height = true
	_themes.custom_minimum_size = Vector2(380, 0)
	for theme_name in BWTheme.names():
		_themes.add_item(theme_name)
	_themes.item_selected.connect(func(i: int): ed.apply_theme(_themes.get_item_text(i)))
	box.add_child(_themes)
	var note := Label.new()
	note.text = "Changes apply right away."
	note.theme_type_variation = "BWBarText"
	box.add_child(note)
	dialog.add_child(box)
	add_child(dialog)


func open() -> void:
	for i in _themes.item_count:
		if _themes.get_item_text(i) == BWTheme.theme_name:
			_themes.select(i)
	dialog.popup_centered()
