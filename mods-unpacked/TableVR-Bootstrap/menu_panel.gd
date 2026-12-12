extends MeshInstance3D

signal feedback(kind: StringName)
signal options_requested

const PIXELS := Vector2i(960, 540)
const WIDTH := 1.56
const HEIGHT := WIDTH * 540.0 / 960.0
const PANEL_LAYER := 1 << 18
const OUTSIDE := Vector2(-1000, -1000)

var root_view: Viewport
var original_mask: int
var original_layers := {}
var hand: XRController3D
var dot := MeshInstance3D.new()
var last_pixel := OUTSIDE
var pressed := false
var sending_pointer_input := false
var surface: SubViewport
var added_buttons: Array[Button] = []
var shifted: Array = []
var menu_manager: Node


func mount(ui: Node, camera: Camera3D, right: XRController3D) -> void:
	root_view = camera.get_viewport()
	original_mask = root_view.canvas_cull_mask
	hand = right
	surface = SubViewport.new()
	surface.size = PIXELS
	surface.disable_3d = true
	surface.transparent_bg = true
	surface.gui_disable_input = true
	surface.world_2d = root_view.world_2d
	surface.tree_exiting.connect(_release_canvas)
	surface.canvas_cull_mask = PANEL_LAYER
	surface.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(surface)
	# Share the drawn canvas. Original nodes, GUI ownership and animation paths stay intact.
	var items := ui.find_children("*", "CanvasItem", true, false)
	if ui is CanvasItem: items.append(ui)
	for item in items:
		original_layers[item] = item.visibility_layer
		item.visibility_layer |= PANEL_LAYER
	root_view.canvas_cull_mask = 0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.render_priority = 1
	material.albedo_texture = surface.get_texture()
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH, HEIGHT)
	quad.material = material
	mesh = quad
	var dot_material := StandardMaterial3D.new()
	dot_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_material.albedo_color = Color(0.1, 1.0, 1.0)
	dot_material.no_depth_test = true
	dot_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dot_material.render_priority = 2
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.006
	dot_mesh.height = 0.012
	dot_mesh.material = dot_material
	dot.mesh = dot_mesh
	dot.visible = false
	add_child(dot)
	top_level = true
	var forward := camera.global_transform.basis.z
	global_transform = Transform3D(Basis(Vector3.UP, atan2(forward.x, forward.z)), camera.global_position)
	translate_object_local(Vector3(0, 0.03, -1.25))
	hand.select_changed.connect(_on_select)
	for button in ui.find_children("*", "BaseButton", true, false):
		for logic in button.get_children():
			if logic.has_signal("is_pressed") and logic.has_method("OnHover"):
				button.mouse_entered.connect(_menu_hover.bind(logic))
				logic.is_pressed.connect(_menu_accept)
	print("[TableVR] menu panel mounted ", original_layers.size(), " canvas items")


# Add one row using the installed typeface and spacing. Keep the labels
# and hit areas of the native rows paired, including after a locale change.
func add_options(manager: Node) -> void:
	menu_manager = manager
	_add_row(manager.parent_main,"button_credits",["button_credits","true button_credits","button_exit","true button_exit"])
	_add_row(manager.parent_suboptions,"button_return",["button_return","true button_exit sub options"])


func _add_row(parent: Control, template_name: String, below: Array) -> void:
	var source := parent.get_node_or_null(template_name) as Label
	if not source: return
	for name in below:
		if not parent.get_node_or_null(name) is Control: return
	var button := Button.new()
	button.name = "TableVROptions"
	button.focus_mode = Control.FOCUS_NONE
	button.flat = true
	for state in ["normal","hover","pressed","focus","disabled","hover_pressed"]:
		button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
	button.visibility_layer = PANEL_LAYER
	parent.add_child(button)
	# The original 39 px text lines overlap. Use an independent 22 px
	# click region so the bottom of one row cannot steal the next.
	button.size = Vector2(188,22)
	button.position = source.position + source.size * .5 - button.size * .5 + Vector2(0,2)
	var label := Label.new()
	label.visibility_layer = PANEL_LAYER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override(&"font",source.get_theme_font(&"font"))
	label.add_theme_font_size_override(&"font_size",source.get_theme_font_size(&"font_size"))
	label.add_theme_color_override(&"font_shadow_color",Color.BLACK)
	label.auto_translate = false
	label.text = "VR OPTIONS"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.modulate = Color("#f5e1c0")
	button.add_child(label)
	label.size = Vector2(244,source.size.y)
	label.pivot_offset = label.size * .5
	label.scale = source.scale
	label.position = (button.size - label.size) * .5 - Vector2(0,2)
	button.mouse_entered.connect(_options_hover.bind(label))
	button.mouse_exited.connect(func(): label.modulate = Color("#f5e1c0"))
	button.pressed.connect(_options_press)
	added_buttons.append(button)
	for name in below:
		var row := parent.get_node(name) as Control
		shifted.append([row,row.position])
		row.position.y += 26


func _options_hover(label: Label) -> void:
	label.modulate = Color("#d58953")
	if not sending_pointer_input or not is_instance_valid(menu_manager): return
	feedback.emit(&"hover")
	var sound: Node = menu_manager.buttons[1].speaker_hover
	if sound: sound.play()


func _options_press() -> void:
	if not sending_pointer_input or not is_instance_valid(menu_manager): return
	feedback.emit(&"key")
	var sound: Node = menu_manager.buttons[1].speaker_press
	if sound: sound.play()
	options_requested.emit()


func update_pointer(active: bool) -> void:
	var pixel := OUTSIDE
	if active and hand.can_point():
		var pose: Transform3D = hand.pointer_pose()
		var start := to_local(pose.origin)
		var direction := global_transform.basis.inverse() * -pose.basis.z
		if direction.z < -0.0001 and start.z > 0.0:
			var point := start + direction * (-start.z / direction.z)
			var uv := Vector2(0.5 + point.x / WIDTH, 0.5 - point.y / HEIGHT)
			if Rect2(Vector2.ZERO, Vector2.ONE).has_point(uv):
				pixel = uv * Vector2(PIXELS)
				dot.position = Vector3(point.x, point.y, 0.006)
	dot.visible = pixel != OUTSIDE
	_move(pixel)


func _move(pixel: Vector2) -> void:
	if pixel == last_pixel:
		return
	var event := InputEventMouseMotion.new()
	event.position = pixel
	event.global_position = pixel
	event.relative = pixel - last_pixel if last_pixel != OUTSIDE else Vector2.ZERO
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	last_pixel = pixel
	_send_gui(event)


func _on_select(phase: String) -> void:
	if not is_instance_valid(root_view) or not root_view.is_inside_tree():
		return
	if phase == "cancel":
		_move(OUTSIDE)
	else:
		update_pointer(hand.can_point())
	var down := phase == "press"
	if (down and last_pixel == OUTSIDE) or down == pressed:
		return
	pressed = down
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.position = last_pixel
	event.global_position = last_pixel
	_send_gui(event)


func _send_gui(event: InputEvent) -> void:
	sending_pointer_input = true
	root_view.push_input(event, true)
	sending_pointer_input = false


func _menu_hover(logic: Node) -> void:
	if sending_pointer_input and logic.isActive and logic.mainActive:
		feedback.emit(&"hover")


func _menu_accept() -> void:
	if sending_pointer_input:
		feedback.emit(&"key")


# Godot 4.1.1 registers every SubViewport on its World2D. Its destructor
# does not unregister it. Unshare it before exit, otherwise native 2D
# audio can iterate an expired viewport on the next scene change.
func _release_canvas() -> void:
	if is_instance_valid(surface) and surface.is_inside_tree() and is_instance_valid(root_view) and surface.world_2d == root_view.world_2d:
		surface.audio_listener_enable_2d = false
		surface.world_2d = World2D.new()


func unmount(leaving_scene := false) -> void:
	if leaving_scene:
		if is_instance_valid(root_view): root_view.canvas_cull_mask = original_mask
		if is_instance_valid(hand) and hand.select_changed.is_connected(_on_select):
			hand.select_changed.disconnect(_on_select)
		# Native controls and the injected rows are being deleted together.
		# Don't move them, simulate mouse events or request a new layout here.
		return
	for button in added_buttons:
		if is_instance_valid(button):
			button.hide()
			button.queue_free()
	added_buttons.clear()
	for entry in shifted:
		if is_instance_valid(entry[0]): entry[0].position = entry[1]
	shifted.clear()
	menu_manager = null
	if is_instance_valid(hand) and hand.select_changed.is_connected(_on_select):
		hand.select_changed.disconnect(_on_select)
	if is_instance_valid(root_view):
		_move(OUTSIDE)
		if pressed:
			_on_select("cancel")
		root_view.canvas_cull_mask = original_mask
	for item in original_layers:
		if is_instance_valid(item):
			item.visibility_layer = original_layers[item]
	original_layers.clear()
