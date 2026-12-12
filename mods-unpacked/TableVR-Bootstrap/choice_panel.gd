extends Node3D

# The bathroom question is a hidden canvas and the score buttons face the
# desktop camera, about 1.5 m from the seat. Mirror both choices at arm's
# length. Resolve the real button body again at the moment of selection.
const WIDTH := .182
const HEIGHT := .081
const CENTRE := .105
const ROW := -.052
const Card := preload("res://mods-unpacked/TableVR-Bootstrap/choice_card.gd")
var pointer: Node
var touch: Node
var head: Camera3D
var rounds: Node
var intro: Node
var units := 1.0
var mode := ""
var pairs: Dictionary
var prompts: Dictionary
var surface: SubViewport
var card: Card
var dot: MeshInstance3D
var hover := -1
var armed := false
var poke_armed := [false,false]
var previous := [Vector3.INF,Vector3.INF]
var targets := {}

func mount(ray: Node, eye: Camera3D) -> bool:
	pointer = ray
	touch = ray.near_input
	head = eye
	intro = pointer.manager.get("intro")
	rounds = pointer.manager.shotgun.get("roundManager")
	var source: Node = pointer.camera.get_node_or_null("dialogue UI/pills choice")
	if source == null or intro == null or rounds == null: return false
	var title := source.get_node_or_null("consume pills label") as Label
	var subtitle := source.get_node_or_null("may impair ability") as Label
	var yes := source.get_node_or_null("pill choice yes") as Label
	var no := source.get_node_or_null("pill choice no") as Label
	if not title or not subtitle or not yes or not no or not rounds.ui_doubleornothing: return false
	pairs = {"pills":[intro.intbranch_pillyes,intro.intbranch_pillno],"double":[rounds.intbranch_yes,rounds.intbranch_no]}
	for pair in pairs.values():
		for branch in pair:
			if not is_instance_valid(branch): return false
			var shape := branch.get_parent().get_node_or_null("StaticBody3D/CollisionShape3D") as CollisionShape3D
			if not shape or not shape.shape is ConcavePolygonShape3D: return false
			var points: PackedVector3Array = shape.shape.get_faces()
			if points.is_empty(): return false
			var bounds := AABB(points[0],Vector3.ZERO)
			for point in points: bounds = bounds.expand(point)
			targets[branch] = [shape,bounds.get_center(),bounds.size.length()]
	prompts = {"pills":title,"warning":subtitle,"double":rounds.ui_doubleornothing,"yes":yes,"no":no}
	units = XRServer.world_scale
	top_level = true
	hide()
	surface = SubViewport.new()
	surface.size = Card.PIXELS
	surface.disable_3d = true
	surface.gui_disable_input = true
	surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(surface)
	card = Card.new()
	card.native_font = title.get_theme_font(&"font")
	surface.add_child(card)
	for i in 2:
		var center := button_center(i)
		var point := Vector2(Card.PIXELS)*.5 + Vector2(center.x,-center.y)*Card.PER_METRE
		var key_size := Vector2(WIDTH,HEIGHT)*Card.PER_METRE
		card.keys.append(Rect2(point-key_size*.5,key_size))
	var backing := _quad(Vector2(Card.PIXELS)/Card.PER_METRE,Vector3.ZERO,Color.WHITE,0)
	backing.mesh.material.albedo_texture = surface.get_texture()
	dot = _quad(Vector2(.008,.008),Vector3.ZERO,Color("#a3ffff"),6)
	return true

func _quad(size: Vector2, at: Vector3, color: Color, priority: int) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.render_priority = priority + 4
	material.albedo_color = color
	var node := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = material
	node.mesh = mesh
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func button_center(index: int) -> Vector3:
	return Vector3(CENTRE if index else -CENTRE,ROW,.003)

func _place(key: String) -> void:
	mode = key
	var z := head.global_transform.basis.z
	var yaw := Basis(Vector3.UP,atan2(z.x,z.z))
	global_transform = Transform3D((yaw * Basis(Vector3.RIGHT,-.31)).scaled(Vector3.ONE*units),
		head.global_position + yaw * Vector3(0,-.168,-.485) * units)
	card.question = tr(prompts[mode].text).replace("\n"," ").strip_edges()
	card.is_score = mode == "double"
	card.detail = "$ " + str(rounds.ui_score.text) if card.is_score else tr(prompts.warning.text).replace("\n"," ").strip_edges()
	card.answers.assign([tr(prompts.yes.text),tr(prompts.no.text)])
	_focus(-1)
	dot.hide()
	show()

func reset() -> void:
	hide()
	mode = ""
	hover = -1
	armed = false
	previous.fill(Vector3.INF)
	poke_armed.fill(false)

func _focus(index: int) -> void:
	hover = index
	card.hover = index
	card.queue_redraw()
	surface.render_target_update_mode = SubViewport.UPDATE_ONCE

func _index(at: Vector3) -> int:
	if absf(at.y - ROW) > HEIGHT*.5 or absf(absf(at.x)-CENTRE) > WIDTH*.5: return -1
	var i := 1 if at.x > 0 else 0
	return i if touch._allowed(pairs[mode][i]) else -1

func _hit(branch: Node) -> Dictionary:
	var target: Array = targets[branch]
	var shape := target[0] as CollisionShape3D
	if not is_instance_valid(shape) or shape.disabled or shape.get_parent().collision_layer == 0: return {}
	var center := shape.to_global(target[1])
	for axis in [Vector3.BACK,Vector3.UP,Vector3.RIGHT]:
		var span: Vector3 = shape.global_transform.basis * axis * target[2]
		for sign_axis in [1.,-1.]:
			var hit: Dictionary = touch._ray(center+span*sign_axis,center)
			if hit.get("collider") == shape.get_parent() and touch._branch(hit) == branch: return hit
	return {}

func _select(index: int, side: int) -> void:
	var branch: Node = pairs[mode][index]
	if touch._allowed(branch) and pointer.commit_near(_hit(branch),branch,side):
		reset()

func _finger(side: int) -> bool:
	var h := touch.hands[side] as XRController3D
	if not touch.enabled_touch or not h.get_has_tracking_data() or h.get_float(&"trigger") >= .35:
		previous[side] = Vector3.INF
		poke_armed[side] = false
		return false
	var point := to_local(h.global_transform * h.get("index_ray").origin)
	var last: Vector3 = previous[side]
	previous[side] = point
	# A stationary fingertip inside a newly placed panel must clear it
	# before it can press anything. Never bridge a tracking jump.
	if not last.is_finite() or last.distance_to(point) > .16:
		poke_armed[side] = point.z >= .035
		return false
	if point.z >= .035: poke_armed[side] = true
	if not poke_armed[side] or last.z <= .006 or point.z > .006: return false
	poke_armed[side] = false
	var hit := last.lerp(point,inverse_lerp(last.z,point.z,.006))
	var index := _index(hit)
	if index < 0: return false
	_select(index,side)
	return true

func tick() -> bool:
	var key := ""
	if pointer.manager.cursor.cursor_visible:
		if intro.btn_pillsYes.visible and (touch._allowed(intro.intbranch_pillyes) or touch._allowed(intro.intbranch_pillno)):
			key = "pills"
		elif rounds.btnParent_doubleor.visible and (touch._allowed(rounds.intbranch_yes) or touch._allowed(rounds.intbranch_no)):
			key = "double"
	if key.is_empty():
		if not mode.is_empty(): reset()
		return false
	if key != mode:
		reset()
		_place(key)
		touch.cancel()
		pointer.full_input.cancel()
	var request: bool = pointer.pending and pointer.press_source_revision == pointer.hand.source_revision and pointer.hand.can_point()
	var index := -1
	dot.hide()
	if pointer.hand.can_point():
		var ray: Transform3D = pointer.press_pose if request else pointer.hand.pointer_pose()
		var at := to_local(ray.origin)
		var direction := global_transform.basis.inverse() * -ray.basis.z
		if direction.z < -.0001 and at.z > 0:
			var point := at + direction * (-at.z/direction.z)
			index = _index(point)
			if absf(point.x) <= .5*Card.PIXELS.x/Card.PER_METRE and absf(point.y) <= .5*Card.PIXELS.y/Card.PER_METRE:
				dot.position = Vector3(point.x,point.y,.009)
				dot.show()
		if not pointer.hand.held and not request: armed = true
	else: armed = false
	if index != hover:
		_focus(index)
		if index >= 0: pointer.target_entered.emit()
	if armed and request and index >= 0:
		_select(index,1)
	elif not pointer.hand.held:
		if not _finger(0): _finger(1)
	else:
		previous.fill(Vector3.INF)
		poke_armed.fill(false)
	return true
