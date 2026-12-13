extends RefCounted
## Debug messages for the Output panel (Godot) or the console (exported app).
##
## Every line looks like:   [BW 12.345s] [area] message
## They only show in debug runs (playing from Godot, or an export made with
## "Export With Debug"); a release export stays silent. Set ENABLED to false to
## turn them off everywhere.

const ENABLED := true

## Set by the developer checks while they run, so their thousands of steps don't flood
## the Output panel. Warnings still show.
static var muted := false


## Whether messages are printed (debug runs only).
static func on() -> bool:
	return ENABLED and OS.is_debug_build() and not muted


static func d(area: String, message: String) -> void:
	if on():
		print("[BW %.3fs] [%s] %s" % [Time.get_ticks_msec() / 1000.0, area, message])


## Problems that are worth noticing: also shown as a warning in the Debugger panel.
static func warn(area: String, message: String) -> void:
	if ENABLED and OS.is_debug_build():
		print("[BW %.3fs] [%s] WARNING: %s" % [Time.get_ticks_msec() / 1000.0, area, message])
	push_warning("[%s] %s" % [area, message])
