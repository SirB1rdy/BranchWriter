extends Control
class_name BWWindowPlace
## Remembers where BranchWriter's window was, how big, and whether it was maximized, and puts
## it back at the next start. (The windows inside it, like Problems, are in panels.gd.)
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const SETTING := "window"   # {"rect": [x, y, width, height], "maximized": bool}
const TITLE_BAR := 30       # about how high the title bar is: it's above the window's own place
const GRAB_WIDTH := 100     # at least this much of the title bar has to be on a screen

var ed: BWEditor
var _rect := Rect2i()       # the place when it's not maximized (empty: not known yet)
var _maximized := false


## Not without a window (the checks), and not inside the Godot editor's Game tab.
func _has_place() -> bool:
	return DisplayServer.get_name() != "headless" and not Engine.is_embedded_in_editor()


func restore() -> void:
	if not _has_place():
		return
	var w := get_window()
	var saved: Dictionary = ed.settings.read(SETTING)
	var r: Array = saved.get("rect", [])
	if r.size() == 4:
		var screens: Array[Rect2i] = []
		for i in DisplayServer.get_screen_count():
			screens.append(DisplayServer.screen_get_usable_rect(i))
		var place := in_view(Rect2i(r[0], r[1], r[2], r[3]), screens, screens[DisplayServer.get_primary_screen()], w.min_size)
		w.size = place.size
		w.position = place.position
		_rect = place
		if saved.get("maximized", false):
			w.mode = Window.MODE_MAXIMIZED
	w.size_changed.connect(_note, CONNECT_DEFERRED)
	_note.call_deferred()


## The saved place if it's (still) on a screen and fits there, otherwise the middle of the
## main screen, no bigger than that screen.
static func in_view(saved: Rect2i, screens: Array[Rect2i], main: Rect2i, smallest: Vector2i) -> Rect2i:
	saved.size = saved.size.max(smallest)
	var title := Rect2i(saved.position - Vector2i(0, TITLE_BAR), Vector2i(saved.size.x, TITLE_BAR))
	for screen in screens:
		var seen := screen.intersection(title)
		if seen.size.x >= GRAB_WIDTH and seen.size.y >= TITLE_BAR / 2 and saved.size.x <= screen.size.x and saved.size.y <= screen.size.y:
			return saved
	var room := Rect2i(main.position + Vector2i(0, TITLE_BAR), main.size - Vector2i(0, TITLE_BAR))
	var fits := saved.size.min(room.size)
	return Rect2i(room.position + (room.size - fits) / 2, fits)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_POSITION_CHANGED:
		_note.call_deferred()


## Called after every move and resize: un-maximizing should give back the size from before.
## (Minimized doesn't count: it opens the way it was.)
func _note() -> void:
	if not is_inside_tree() or not _has_place():
		return
	var w := get_window()
	if w.mode == Window.MODE_WINDOWED:
		_rect = Rect2i(w.position, w.size)
		_maximized = false
	elif w.mode == Window.MODE_MAXIMIZED:
		_maximized = true


func _exit_tree() -> void:
	if _rect.has_area():
		ed.settings.save(SETTING, {"rect": [_rect.position.x, _rect.position.y, _rect.size.x, _rect.size.y], "maximized": _maximized})
