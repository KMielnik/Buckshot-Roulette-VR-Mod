extends Node3D

signal feedback(kind: StringName)
var manager: Node
var station: Transform3D
var destination: Transform3D
var hand: XRController3D
var labels: Array[Label3D] = []
var hover := -1
var enabled := false
var flight := -1.0
var leaving := false
var fade := 0.0
var old_mask: int
var viewport: Viewport

func mount(scene: Node, camera: Camera3D, controller: XRController3D) -> void:
	manager = scene.get_node("standalone managers/heaven manager")
	hand = controller
	viewport = camera.get_viewport()
	old_mask = viewport.canvas_cull_mask
	viewport.canvas_cull_mask = 0
	station = camera.global_transform.looking_at(manager.intbranch_heavendoor.get_parent().global_position)
	station.basis = Basis(Vector3.UP, atan2(station.basis.z.x, station.basis.z.z))
	destination = station
	var anim: Animation = manager.animator.get_animation("move")
	var track := anim.find_track("../Camera:position", Animation.TYPE_VALUE)
	if track >= 0:
		destination.origin = camera.get_parent_node_3d().to_global(anim.track_get_key_value(track, anim.track_get_key_count(track)-1))
	top_level = true
	for button in manager.buttonArray:
		var label := Label3D.new()
		label.font = button.t.get_theme_font("font")
		label.text = button.t.tr(button.orig)
		label.font_size = 56
		label.pixel_size = .001
		label.position.y = .08 - labels.size() * .16
		label.no_depth_test = true
		label.outline_size = 9
		label.render_priority = 10
		add_child(label)
		labels.append(label)
	hide()
	hand.select_changed.connect(_select)

func update(allowed: bool, delta: float, cuts: bool) -> void:
	enabled = allowed
	if flight < 0 and manager.animator.current_animation == "move": flight = 0
	if flight >= 0:
		flight += delta
		if cuts:
			if flight >= 7.8: station = destination
			fade = 1.0 - smoothstep(.12,.48,absf(flight-7.8))
		else:
			station.origin = manager.interactionManager.mouseRay.global_position
	if leaving: fade = 1.0
	elif flight < 0: fade = 1.0 if manager.viewblocker.visible else 0.0
	visible = allowed and not leaving and manager.buttonArray[0].isActive and manager.cursor.cursor_visible
	global_transform = station.translated_local(Vector3(0,0,-1.35))
	var next := _target()
	if next != hover and next >= 0: feedback.emit(&"hover")
	hover = next
	for i in labels.size():
		labels[i].modulate = Color(.32,1,.92) if i == hover else Color(1,.92,.78)

func _target() -> int:
	if not visible or not enabled or not hand.can_point(): return -1
	var ray: Transform3D = hand.pointer_pose()
	var start := to_local(ray.origin)
	var dir := global_transform.basis.inverse() * -ray.basis.z
	if start.z <= 0 or dir.z >= -.001: return -1
	var point := start - dir * (start.z / dir.z)
	for i in labels.size():
		if absf(point.x) < .29 and absf(point.y - labels[i].position.y) < .072: return i
	return -1

func _select(phase: String) -> void:
	if phase != "press" or leaving: return
	var target := _target()
	if target < 0 or not manager.cursor.cursor_visible: return
	var button: Node = manager.buttonArray[target]
	if button.isActive and button.mainActive:
		leaving = true
		feedback.emit(&"key")
		button.OnPress()

func unmount() -> void:
	if is_instance_valid(hand) and hand.select_changed.is_connected(_select): hand.select_changed.disconnect(_select)
	if is_instance_valid(viewport): viewport.canvas_cull_mask = old_mask
