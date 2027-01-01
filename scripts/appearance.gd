extends Control
class_name BWAppearance
## How the editor looks: switching between themes (theme.gd reads them) and the interface size.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const Log = preload("res://scripts/debug_log.gd")
const DialogueNode = preload("res://scripts/dialogue_node.gd")

var ed: BWEditor


## At start-up, before the window is built.
func start() -> void:
	BWTheme.folder = ed.app_dir().path_join("themes").path_join("user")  # your own theme files (theme.gd)
	BWTheme.scan()
	_use_theme(ed.get_setting("theme", BWTheme.DEFAULT_THEME))
	# Preferences > Appearance > Interface size (in steps of 25%: sizes between look blurry)
	get_window().content_scale_factor = clampf(snappedf(float(ed.get_setting("ui_scale", 1.0)), 0.25), 0.25, 3.0)
	get_window().files_dropped.connect(_on_files_dropped)  # a theme's .json dropped on the window


# ============================================================================
# Themes: the colours, sizes and fonts of everything (theme.gd)
# ============================================================================

## The folder your theme files go in (made when it isn't there yet), in your file manager.
func open_themes_folder() -> void:
	DirAccess.make_dir_recursive_absolute(BWTheme.folder)
	OS.shell_open(BWTheme.folder)


## Read the theme files again and apply the one in use (you changed its file).
func reload_theme() -> void:
	BWTheme.reload()
	apply_theme(BWTheme.theme_name)
	if BWTheme.problems.is_empty():
		ed.set_status("Theme reloaded: %s" % BWTheme.theme_name)


## A full copy of the theme in use, as a file in the themes folder (then the folder opens,
## so it can be changed straight away; pick it from View > Theme once it's saved).
func duplicate_theme() -> void:
	var path := BWTheme.save_copy()
	if path == "":
		ed.set_status(BWTheme.problems[0] if not BWTheme.problems.is_empty() else "Couldn't save the copy")
		return
	ed.set_status("Saved %s in the themes folder: change it, then pick it from View > Theme" % path.get_file())
	open_themes_folder()


## Files dropped on the window: a theme's .json is copied into the themes folder and applied.
func _on_files_dropped(paths: PackedStringArray) -> void:
	for path in paths:
		if path.get_extension().to_lower() != "json":
			continue
		var theme_name := BWTheme.add_file(path)
		if theme_name != "":
			apply_theme(theme_name)
			if ed.preferences.is_open():
				ed.preferences.show_page("Appearance")
		else:
			ed.set_status("Not added: %s" % (BWTheme.problems[0] if not BWTheme.problems.is_empty() else path.get_file()))
		return


## Pick a theme and give the window its Godot theme (before or after the UI is built).
func _use_theme(theme_name: String) -> void:
	BWTheme.use(theme_name)
	get_window().theme = BWTheme.godot_theme  # the root window: menus, popups and dialogs get it too
	RenderingServer.set_default_clear_color(BWTheme.colour("colour.window.background"))


## View > Theme: switch to another theme while the editor runs, and remember it.
func apply_theme(theme_name: String) -> void:
	var t0 := Time.get_ticks_msec()
	_use_theme(theme_name)
	ed.set_setting("theme", BWTheme.theme_name)
	ed.canvas.restyle()
	# nodes: shared styles made again, and the light nodes' row sizes measured again
	DialogueNode.clear_style_caches()
	DialogueNode.measure_rows(ed.graph, ed.fields, ed.dialogue.lists, ed.node_types)
	for n in ed.nodes.all():
		n.restyle()
	for f in ed.grouping.boxes.values():
		ed.grouping.style_frame(f)
	ed.minimap.call("restyle")  # (minimap is typed as a plain Control)
	# the lists that colour their own rows
	ed.variables._shown = 0
	ed.variables.refresh()
	ed.help_tools._shown_problems = 0
	ed.help_tools.show_problems()
	ed.windows.refresh_groups()
	if BWTheme.problems.is_empty():
		ed.set_status("Theme: %s" % BWTheme.theme_name)
	else:  # values in a theme file that were left out (all of them are in the debug log)
		for p in BWTheme.problems:
			Log.d("theme", p)
		ed.set_status("Theme: %s (%d value(s) left out: %s)" % [BWTheme.theme_name, BWTheme.problems.size(), BWTheme.problems[0]])
	Log.d("theme", "Switched to %s in %d ms" % [BWTheme.theme_name, Time.get_ticks_msec() - t0])


# ============================================================================
# Interface size
# ============================================================================

## Preferences > Appearance > Interface size: everything bigger or smaller (1.0 = 100%).
## A new size is a try-out: it's only kept (saved) when you say so within KEEP_SECONDS,
## otherwise it goes back by itself, so a size too big to reach the slider can't trap you.
const KEEP_SECONDS := 10
var _scale_dialog: ConfirmationDialog
var _scale_timer: Timer
var _scale_before := 1.0
var _scale_left := 0


func try_ui_scale(factor: float) -> void:
	if _scale_dialog == null:
		_scale_dialog = BWDialogs.question(self, "Interface size", "Keep", "Go back")
		_scale_dialog.confirmed.connect(func():
			_scale_timer.stop()
			set_ui_scale(get_window().content_scale_factor))
		_scale_dialog.canceled.connect(_scale_go_back)  # (also the x and Esc)
		_scale_timer = Timer.new()
		_scale_timer.wait_time = 1.0
		_scale_timer.timeout.connect(_scale_tick)
		add_child(_scale_timer)
	if not _scale_timer.is_stopped():
		pass  # (another try while one is open: go back to the size from before the first)
	else:
		_scale_before = float(ed.get_setting("ui_scale", 1.0))
	get_window().content_scale_factor = factor
	_scale_left = KEEP_SECONDS
	_scale_dialog.dialog_text = _scale_text()
	_scale_dialog.popup_centered()
	_scale_timer.start()


func _scale_text() -> String:
	return "Keep the interface at %d%%?\nGoing back to %d%% in %d s." % [
			roundi(get_window().content_scale_factor * 100.0), roundi(_scale_before * 100.0), _scale_left]


func _scale_tick() -> void:
	_scale_left -= 1
	if _scale_left <= 0:
		_scale_dialog.hide()
		_scale_go_back()
	else:
		_scale_dialog.dialog_text = _scale_text()


func _scale_go_back() -> void:
	_scale_timer.stop()
	get_window().content_scale_factor = _scale_before
	ed.set_status("Interface size back to %d%%" % roundi(_scale_before * 100.0))
	ed.preferences.show_scale()


## Keep a size (or Ctrl+Shift+0: back to 100%, from anywhere).
func set_ui_scale(factor: float) -> void:
	get_window().content_scale_factor = factor
	ed.set_setting("ui_scale", factor)
	ed.set_status("Interface size: %d%%" % roundi(factor * 100.0))
	ed.preferences.show_scale()
