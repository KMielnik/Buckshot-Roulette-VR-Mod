extends Node3D

signal seconds_left(seconds: int)

var voice: Label
var blocker: ColorRect
var interaction: Node
var dialogue: Label3D
var timer: Label3D
var items: Node
var last_second := 0
var active := false


func mount(scene: Node, desk: Transform3D, units: float) -> bool:
	var speaker := scene.get_node_or_null("standalone managers/dialogue manager")
	var info := scene.get_node_or_null("standalone managers/description manager")
	var death := scene.get_node_or_null("standalone managers/death manager")
	if speaker == null or info == null or death == null or units <= 0:
		return false
	voice = speaker.get("dialogueUI") as Label
	blocker = death.get("viewblocker") as ColorRect
	interaction = info.get("interaction") as Node
	if voice == null or blocker == null or interaction == null:
		return false
	top_level = true
	global_transform = desk
	dialogue = Label3D.new()
	items = interaction.get("itemManager")
	timer = Label3D.new()
	_setup_label(timer, voice, Vector3(.418, -.087, -1.32), 1200, units)
	timer.no_depth_test = true
	timer.render_priority = 6
	timer.outline_render_priority = 5
	timer.hide()
	# The shared item card owns the lower rail, including pointer-only play.
	_setup_label(dialogue, voice, Vector3(0, 0.33, -1.65), 1350, units)
	dialogue.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	process_priority = 10
	set_active(false)
	return true


func _setup_label(label: Label3D, source: Label, offset_metres: Vector3, width_pixels: int, units: float) -> void:
	label.font_size = 44
	label.font = source.get_theme_font(&"font")
	label.pixel_size = 0.00088 * units
	label.position = offset_metres * units
	label.width = width_pixels
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color(1.0, 0.94, 0.83)
	label.outline_modulate = Color(0.045, 0.028, 0.023)
	label.outline_size = 7
	label.double_sided = false
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)


func set_active(value: bool) -> void:
	active = value
	if not active:
		hide()


func _process(_delta: float) -> void:
	if not active or not is_instance_valid(voice) or not is_instance_valid(blocker) or blocker.is_visible_in_tree():
		hide()
		return
	show()
	_countdown()
	var message := voice.tr(voice.text)
	var count := voice.visible_characters
	dialogue.visible = voice.is_visible_in_tree() and count != 0 and not message.is_empty()
	if dialogue.visible:
		dialogue.text = message if count < 0 else message.left(count)


# The game leaves counting set after a timeout. Tie the VR readout to
# the actual choice window, even while the player previews an item.
func _countdown() -> void:
	if not is_instance_valid(items) or not items.counting or not items.checking or not items.btnParent_stealing.visible:
		timer.hide()
		last_second = 0
		return
	var remaining := maxi(0, ceili(items.timer_steal_max - items.timer_steal_current))
	timer.visible = remaining > 0
	if remaining == last_second: return
	timer.text = "TAKE AN ITEM   /   %d" % remaining
	timer.modulate = Color("#ff9d69") if remaining <= 3 else Color("#ffeed9")
	if remaining > 0 and remaining <= 3 and last_second > remaining: seconds_left.emit(remaining)
	last_second = remaining


func unmount() -> void:
	set_active(false)
	set_process(false)
