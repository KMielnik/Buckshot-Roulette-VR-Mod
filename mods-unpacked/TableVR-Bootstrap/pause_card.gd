extends "res://mods-unpacked/TableVR-Bootstrap/print_panel.gd"

# Draw the ticket only when something changes. Measurements are in the same
# coordinates as the ray hit tests, including the two ends of a value row.
const PIXELS := Vector2i(1056, 864)
const FIRST := 202.0
const STEP := 89.0
var title := ""
var footer := ""
var entries: Array = []
var hover := -1
var direction := 0
var pressed := false

func _ready() -> void:
	size = PIXELS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_fonts()

func _arrow(x: float, y: float, side: int, color: Color, hot := false) -> void:
	if hot: draw_rect(Rect2(x - 34,y - 31,68,62),INK)
	var tip := Vector2(x + 9 * side,y)
	draw_polyline(PackedVector2Array([tip + Vector2(-17 * side,-17), tip, tip + Vector2(-17 * side,17)]), FOCUS if hot else color, 6, true)

func _draw() -> void:
	_frame(PIXELS)
	draw_rect(Rect2(64,46,15,79),RUST)
	_print(title, 100,82,650,94,PAPER,HORIZONTAL_ALIGNMENT_LEFT,display)
	_print("BUCKSHOT",740,64,244,34,BRASS,HORIZONTAL_ALIGNMENT_RIGHT)
	_print("ROULETTE  /  VR",718,104,266,25,MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(62,144),Vector2(994,144),BRASS,3)
	for i in entries.size():
		var entry: Array = entries[i]
		var y := FIRST + i * STEP
		var hot := hover == i
		var fg := INK if hot else PAPER
		var accent := INK if hot else BRASS
		if hot:
			draw_rect(Rect2(54,y-40,948,80),PAPER if pressed else FOCUS)
			draw_rect(Rect2(54,y-40,10,80),RUST)
		else:
			draw_rect(Rect2(54,y-40,948,80),Color("#20221a") if i % 2 == 0 else Color("#191d16"))
		var adjustable := entry.size() > 1
		_print(entry[0],95,y,480 if adjustable else 810,43,fg)
		if adjustable:
			_arrow(642,y,-1,accent,hot and direction < 0)
			_print(entry[1],687,y,209,36,accent,HORIZONTAL_ALIGNMENT_CENTER)
			_arrow(942,y,1,accent,hot and direction > 0)
		else:
			_arrow(942,y,-1 if entry[0] == "BACK" else 1,accent)
	for i in 48:
		draw_line(Vector2(64+i*19.5,787),Vector2(74+i*19.5,787),MUTED,2)
	_print(footer,65,812,925,26,BRASS,HORIZONTAL_ALIGNMENT_CENTER)
	_finish_print(PIXELS)
