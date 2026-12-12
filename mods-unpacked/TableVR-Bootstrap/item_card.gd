extends "res://mods-unpacked/TableVR-Bootstrap/print_panel.gd"

# A single printed label for the item itself, its native translation and
# the current action. It is rendered only when its content changes.
const PIXELS := Vector2i(992,342)
const PAD := 40
const INNER := 912
const WRAP := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
var caption := ""
var instruction := ""
var description := ""
var ready_mark := false
var caption_font: Font
var native_font: Font
var measured := Vector2.ZERO
var body_points := 40
var height_px := 0

func _ready() -> void:
	size = PIXELS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_fonts()

func typeset(value: String, hint: String, info: String, good: bool) -> bool:
	if value == caption and instruction == hint and description == info and good == ready_mark: return false
	caption = value
	instruction = hint
	description = info
	ready_mark = good
	caption_font = display if _can_print(caption,display) else native_font
	if caption_font == null: caption_font = body
	var max_body := 153 if instruction else 208
	measured = Vector2.ZERO
	body_points = 42
	if not description.is_empty():
		var ink := native_font if native_font else body
		while true:
			measured = ink.get_multiline_string_size(description,HORIZONTAL_ALIGNMENT_LEFT,INNER,body_points,-1,WRAP)
			if measured.y <= max_body or body_points <= 22: break
			body_points -= 2
	height_px = 107 + (ceili(measured.y)+10 if description else 0) + (70 if instruction else 0)
	height_px = mini(height_px,PIXELS.y-2)
	queue_redraw()
	return true

func _draw() -> void:
	var y := (PIXELS.y - height_px) * .5
	var rect := Rect2(0,y,PIXELS.x,height_px)
	draw_rect(rect,Color("#090b08"))
	draw_rect(rect.grow(-6),Color("#61513d"),false,3)
	draw_rect(rect.grow(-11),INK)
	var accent := Color("#ebc88b") if ready_mark else BRASS
	draw_rect(Rect2(PAD,y+26,12,53),RUST)
	_print(caption,70,y+53,810,68,PAPER,HORIZONTAL_ALIGNMENT_LEFT,caption_font)
	# Two slotted fasteners and a three-bar registration mark.
	for x in [20,972]:
		draw_circle(Vector2(x,y+21),5,Color("#826649"))
		draw_line(Vector2(x-3,y+22),Vector2(x+3,y+20),INK,2)
	for i in 3:
		draw_rect(Rect2(889+i*20,y+35,10,35),accent if ready_mark or i == 2 else MUTED)
	if description:
		var ink := native_font if native_font else body
		draw_multiline_string(ink,Vector2(PAD,y+93+ink.get_ascent(body_points)),description,
			HORIZONTAL_ALIGNMENT_LEFT,INNER,body_points,-1,PAPER,WRAP)
	if instruction:
		var line := y + height_px - 78
		draw_rect(Rect2(PAD-9,line,INNER+18,57),accent if ready_mark else Color("#2c2a1e"))
		draw_rect(Rect2(PAD-9,line,INNER+18,3),accent)
		_print(instruction,PAD,line+30,INNER,37,INK if ready_mark else Color("#f3c079"),HORIZONTAL_ALIGNMENT_CENTER)
	for i in range(13,height_px-11,6):
		draw_line(Vector2(12,y+i),Vector2(980,y+i),Color(0,0,0,.10),1)
