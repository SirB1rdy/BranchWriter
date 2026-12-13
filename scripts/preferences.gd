extends Control
class_name BWPreferences
## Edit > Preferences (Ctrl+,): the settings window. Changes apply right away and are
## remembered (settings.cfg), so there's no Save button.
## For now it has the theme (built-in ones and your theme files); the Canvas, Tidy and
## Keyboard pages come later.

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
	_themes.item_selected.connect(func(i: int): ed.apply_theme(_themes.get_item_text(i)))
	box.add_child(_themes)
	var row := HBoxContainer.new()
	var note := Label.new()
	note.text = "Duplicate a theme, change the copy, and pick it here. Or drop a theme's .json file on the window."
	note.theme_type_variation = "BWBarText"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(note)
	var copy := Button.new()
	copy.text = "Duplicate"
	copy.tooltip_text = "Save the whole theme in use as a new file in the themes folder, to change and pick"
	copy.focus_mode = Control.FOCUS_NONE
	copy.pressed.connect(func():
		ed.duplicate_theme()
		open())  # (the copy is in the list now)
	row.add_child(copy)
	var folder := Button.new()
	folder.text = "Open themes folder"
	folder.focus_mode = Control.FOCUS_NONE
	folder.pressed.connect(ed.open_themes_folder)
	row.add_child(folder)
	box.add_child(row)
	dialog.add_child(box)
	add_child(dialog)


func open() -> void:
	BWTheme.scan()  # (theme files may have been added to the folder)
	_themes.clear()
	for theme_name in BWTheme.names():
		_themes.add_item(theme_name)
	for i in _themes.item_count:
		if _themes.get_item_text(i) == BWTheme.theme_name:
			_themes.select(i)
	dialog.popup_centered()
