extends Control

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

func _load_fonts() -> void:
	body = load(RECEIPT) if ResourceLoader.exists(RECEIPT) else ThemeDB.fallback_font
	display = load(TITLE) if ResourceLoader.exists(TITLE) else body

func _can_print(value: String, font: Font) -> bool:
	for i in value.length():
		if not font.has_char(value.unicode_at(i)): return false
	return true

func _frame(bounds: Vector2i) -> void:
	var face := Rect2(Vector2.ZERO,bounds)
	draw_rect(face, Color("#0a0c09"))
	draw_rect(face.grow(-10),Color("#584933"),false,5)
	draw_rect(face.grow(-22),INK)
	for i in 4:
		var p := Vector2(32 if i % 2 == 0 else bounds.x-32,32 if i < 2 else bounds.y-32)
		draw_circle(p,8,Color("#867553"))
		draw_line(p-Vector2(5,-3),p+Vector2(5,-3),INK,3)

func _finish_print(bounds: Vector2i) -> void:
	# A stable texture is easier to read in VR than changing grain.
	for i in range(25,bounds.y-24,5):
		draw_line(Vector2(23,i),Vector2(bounds.x-24,i),Color(0,0,0,.085),1)
	var grain := RandomNumberGenerator.new()
	grain.seed = 7026
	for i in roundi(bounds.x*bounds.y*.00071):
		var c := Color(1,.82,.59,.08) if i % 3 else Color(0,0,0,.25)
		draw_rect(Rect2(grain.randi_range(23,bounds.x-31),grain.randi_range(22,bounds.y-29),grain.randi_range(1,6),2),c)

func _print(value: String, x: float, y: float, width: float, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, font: Font = null) -> void:
	if font == null: font = body
	while font_size > 20 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		font_size -= 1
	var baseline := y + (font.get_ascent(font_size) - font.get_descent(font_size)) * .5
	draw_string(font, Vector2(x, baseline), value, align, width, font_size, color)
