extends Control

# Draw the ticket only when something changes. Measurements are in the same
# coordinates as the ray hit tests, including the two ends of a value row.
const PIXELS := Vector2i(1056, 864)
const FIRST := 202.0
const STEP := 89.0
const INK := Color("#121710")
const PAPER := Color("#edddba")
const RUST := Color("#d75a36")
const BRASS := Color("#e0a461")
const FOCUS := Color("#f9c476")
const MUTED := Color("#969477")
const RECEIPT := "res://fonts/fake receipt.otf"
const TITLE := "res://fonts/steelfish rg.otf"
var body: Font
var display: Font
var title := ""
var footer := ""
var entries: Array = []
var hover := -1
var direction := 0
var pressed := false

func _ready() -> void:
	size = PIXELS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	body = load(RECEIPT) if ResourceLoader.exists(RECEIPT) else ThemeDB.fallback_font
	display = load(TITLE) if ResourceLoader.exists(TITLE) else body

func _print(value: String, x: float, y: float, width: float, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, font: Font = null) -> void:
	if font == null: font = body
	while font_size > 20 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	var baseline := y + (font.get_ascent(font_size) - font.get_descent(font_size)) * .5
	draw_string(font, Vector2(x, baseline), value, align, width, font_size, color)

func _arrow(x: float, y: float, side: int, color: Color, hot := false) -> void:
	if hot: draw_rect(Rect2(x - 34,y - 31,68,62),INK)
	var tip := Vector2(x + 9 * side,y)
	draw_polyline(PackedVector2Array([tip + Vector2(-17 * side,-17), tip, tip + Vector2(-17 * side,17)]), FOCUS if hot else color, 6, true)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, PIXELS), Color("#0a0c09"))
	draw_rect(Rect2(10,10,1036,844),Color("#353126"),false,5)
	draw_rect(Rect2(22,22,1012,820),INK)
	# Printed registration strip and worn corners.
	for i in 4:
		var p := Vector2(32 if i % 2 == 0 else 1024, 32 if i < 2 else 832)
		draw_circle(p, 8, Color("#71634c"))
		draw_line(p - Vector2(5,-3),p + Vector2(5,-3),INK,3)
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
	# Subtle horizontal lines and static paper grain, never flickering in VR.
	for i in range(25,840,5):
		draw_line(Vector2(23,i),Vector2(1032,i),Color(0,0,0,.085),1)
	var grain := RandomNumberGenerator.new()
	grain.seed = 7026
	for i in 650:
		var c := Color(1,.82,.59,.08) if i % 3 else Color(0,0,0,.25)
		draw_rect(Rect2(grain.randi_range(23,1025),grain.randi_range(22,835),grain.randi_range(1,6),2),c)
