extends RefCounted

const PATH := "user://tablevr.cfg"
const DEFAULTS := {
	"height": 0, "reach": 0, "turn": 0, "fade": false, "speed": 100,
	"impacts": 100, "actions": 100, "text": 100, "beam": true, "touch": true, "dust": true, "assist": false,
	"glow": true, "turn_rate": 75, "full": false, "hints": true
}
const LIMITS := {
	"turn_rate": [30, 180], "height": [-20, 20], "reach": [-15, 15], "turn": [0, 3], "speed": [50, 125],
	"impacts": [0, 100], "actions": [0, 100], "text": [80, 140]
}
var values := DEFAULTS.duplicate()

func restore() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK: return
	for key in DEFAULTS:
		var value = cfg.get_value("vr", key, DEFAULTS[key])
		if typeof(value) == typeof(DEFAULTS[key]): set_option(key, value)

func set_option(key: String, value: Variant) -> void:
	if LIMITS.has(key):
		value = clampi(value, LIMITS[key][0], LIMITS[key][1])
	values[key] = value

func save() -> bool:
	var cfg := ConfigFile.new()
	for key in values: cfg.set_value("vr", key, values[key])
	return cfg.save(PATH) == OK

func seat(desk: Transform3D, units: float) -> Transform3D:
	return desk.translated_local(Vector3(0, values.height, -values.reach) * .01 * units)
