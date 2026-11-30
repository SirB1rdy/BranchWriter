extends RefCounted
## Debug messages for the Output panel (Godot) or the console (exported app).
##
## Every line looks like:   [BW 12.345s] [area] message
## Set ENABLED to false to turn all of them off.
##
## When running the exported .exe, start it from a terminal (cmd) to see these,
## or export with "Export With Debug" and use the "console" .exe Godot makes.

const ENABLED := true


static func d(area: String, message: String) -> void:
	if ENABLED:
		print("[BW %.3fs] [%s] %s" % [Time.get_ticks_msec() / 1000.0, area, message])


## Problems that are worth noticing: also shown as a warning in the Debugger panel.
static func warn(area: String, message: String) -> void:
	if ENABLED:
		print("[BW %.3fs] [%s] WARNING: %s" % [Time.get_ticks_msec() / 1000.0, area, message])
	push_warning("[%s] %s" % [area, message])
