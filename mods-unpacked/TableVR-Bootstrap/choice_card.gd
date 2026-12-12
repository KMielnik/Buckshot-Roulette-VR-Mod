extends "res://mods-unpacked/TableVR-Bootstrap/print_panel.gd"

# Physical hit areas are supplied by the panel in metres. Drawing in the
# same coordinate system prevents the printed edges drifting from touch.
const PIXELS := Vector2i(928,520)
const PER_METRE := 2000.
var question := ""
var detail := ""
var answers: Array[String] = []
var keys: Array[Rect2] = []
var native_font: Font
var hover := -1
var is_score := false

func _ready() -> void:
	size = PIXELS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_fonts()

func _draw() -> void:
	if answers.size() != 2 or keys.size() != 2: return
	_frame(PIXELS)
	var title := display if _can_print(question,display) else native_font
	draw_rect(Rect2(66,63,15,86),RUST)
	_print(question,105,104,731,98,PAPER,HORIZONTAL_ALIGNMENT_LEFT,title)
	for i in 3:
		draw_rect(Rect2(813+i*17,78,8,49),BRASS if is_score else RUST)
	draw_line(Vector2(65,172),Vector2(863,172),MUTED,3)
	_print(detail,65,221,798,60 if is_score else 40,FOCUS,HORIZONTAL_ALIGNMENT_CENTER,native_font)
	for i in 2:
		var rect := keys[i]
		var y := rect.get_center().y
		var hot := hover == i
		var ink := INK if hot else PAPER
		draw_rect(rect.grow(3),FOCUS if hot else Color("#8d7450"))
		draw_rect(rect,FOCUS if hot else Color("#29291f"))
		draw_rect(rect.grow(-8),INK if hot else Color("#584633"),false,2)
		if hot: draw_rect(Rect2(rect.position.x+12,y-51,10,102),RUST)
		_print(answers[i],rect.position.x+25,y,rect.size.x-50,65,ink,HORIZONTAL_ALIGNMENT_CENTER,native_font)
	for i in 40:
		draw_line(Vector2(66+i*20,469),Vector2(76+i*20,469),MUTED,2)
	_finish_print(PIXELS)
