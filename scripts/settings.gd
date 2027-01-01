extends Control
class_name BWSettings
## The settings that are remembered between runs, in user://settings.cfg: read once at the
## start, saved as soon as one changes. What each one is before you change it is in DEFAULTS.
##
## One part of the editor (main.gd, class BWEditor): `ed` is the editor.

const PATH := "user://settings.cfg"
const SECTION := "app"
const DEFAULTS := {
	"theme": BWTheme.DEFAULT_THEME,
	"ui_scale": 1.0,              # Interface size
	"window": {},                 # where the window was (window_place.gd)
	"panel_layout": {},           # where the windows in it are (panels.gd)
	"shortcuts": {},              # changed keys: action id -> its keys (shortcuts.gd)
	"preferences_page": "General",
	"welcome_shown": false,
	"welcome_on_start": false,
	"show_grid": true,
	"snap_to_grid": true,
	"show_minimap": true,
	"loops_over": true,           # Loop wires around nodes
	"lock_stops_drag": true,      # Locked nodes can't be dragged
	"problem_marks": false,       # Show problems on nodes
	"jump_far": true,             # Jump over long distances
	"tidy_style": "spacious",
	"tidy_inside_groups": false,  # Also tidy inside each group
}

var ed: BWEditor
var _file := ConfigFile.new()


func _init() -> void:
	_file.load(PATH)  # missing on the first launch; that's fine


func read(key: String) -> Variant:
	return _file.get_value(SECTION, key, DEFAULTS[key])


func save(key: String, value: Variant) -> void:
	_file.load(PATH)  # another BranchWriter that's open may have changed a setting too
	_file.set_value(SECTION, key, value)
	_file.save(PATH)
