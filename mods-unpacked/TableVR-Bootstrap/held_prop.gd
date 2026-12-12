extends Node3D

# Only rendering is borrowed. Never duplicate a script, collider, inventory
# entry or animation player. All coordinates here are visual pose offsets.
const POSES := {
	"beer": [Vector3(0,1.30,0), .69, .68],
	"burner phone": [Vector3(.32,0,0), .84, .63],
	"magnifying glass": [Vector3(.14,-1.03,0), .81, .79],
	"handsaw": [Vector3(1.43,0,.06), .82, .78],
	"handcuffs": [Vector3(.77,.15,.68), .78, .68],
	"cigarettes": [Vector3(0,.27,-.32), .74, .56],
	"expired medicine": [Vector3(.42,0,0), .71, .59],
	"inverter": [Vector3(.42,0,0), .67, .56],
	"adrenaline": [Vector3(0,0,0), .72, .70],
	"shotgun": [Vector3(0,-1.82,-.50), .72, .77]
}
var masks := {}
var copies: Array[MeshInstance3D] = []
# Reuse display nodes. The pool is bounded by the largest prop in this
# room and never owns a script or the game object it represents.
var pool: Array[MeshInstance3D] = []
var source: Node3D
var kind := ""
var start: Transform3D
var units := 1.0
var pull := 0.0
var travel := 0.0
var follow_from: Transform3D
var returning := false
var rejoin := 0.0
var hand_side := 1
var contact := Vector3.ZERO
var dial: MeshInstance3D
var dial_rest := Transform3D.IDENTITY
var dial_reference := Basis.IDENTITY
var last_relative := Basis.IDENTITY
var dial_angle := 0.
var clicks := 0
var actor_offset := 0.

func lift(root: Node3D, item: String, side: int, palm: Vector3) -> bool:
	clear()
	if not is_instance_valid(root) or not POSES.has(item): return false
	source = root
	kind = item
	hand_side = side
	units = XRServer.world_scale
	start = root.global_transform
	var visuals := root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: visuals.push_front(root)
	for original in visuals:
		if not original.is_visible_in_tree() or not original.mesh or original.layers == 0: continue
		var local: Transform3D = start.affine_inverse() * original.global_transform
		var bounds: AABB = local * original.get_aabb()
		# Exclude the oversized effect volumes in the tabletop hierarchy.
		if bounds.size.length() > 15.0 or bounds.get_center().length() > 9.0: continue
		_copy(original,local)
		masks[original.get_instance_id()] = original.layers
		original.layers = 0
	if copies.is_empty():
		clear()
		return false
	top_level = true
	global_transform = start
	if kind == "inverter":
		dial = display_part("inverter dial")
		if dial: dial_rest = dial.transform
	pull = 0
	travel = clampf((start * POSES[kind][0]).distance_to(palm) / units * .17, .075, .21)
	returning = false
	show()
	return true

func display_part(child: NodePath) -> MeshInstance3D:
	if not is_instance_valid(source): return null
	var original := source.get_node_or_null(child) as MeshInstance3D
	if not original or not original.mesh: return null
	for piece in copies:
		if piece.mesh == original.mesh: return piece
	return null


func _copy(original: MeshInstance3D, local: Transform3D) -> void:
	if pool.size() == copies.size():
		var created := MeshInstance3D.new()
		created.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(created)
		pool.append(created)
	var copy := pool[copies.size()]
	copy.mesh = original.mesh
	copy.material_override = original.material_override
	for i in original.get_surface_override_material_count():
		copy.set_surface_override_material(i, original.get_surface_override_material(i))
	copy.transform = local
	copy.show()
	copies.append(copy)

# Switch from the static inventory mesh to the actor's animated children.
# Their absolute motion stays on the native animation player. Local tracks
# (the opening phone, can tab and blinking dial) follow the player's hand.
func use_actor(pieces: Array, frame: Node3D) -> void:
	for copy in copies: copy.hide()
	copies.clear()
	var root := frame.global_transform.affine_inverse()
	for original in pieces:
		_copy(original,root * original.global_transform)

func animate(pieces: Array, frame: Node3D) -> void:
	var root := frame.global_transform.affine_inverse()
	for i in pieces.size():
		var original := pieces[i] as MeshInstance3D
		copies[i].visible = is_instance_valid(original) and original.is_visible_in_tree()
		if copies[i].visible: copies[i].transform = root * original.global_transform

		# Let the native animation pick up a hand-turned dial from its last
		# displayed angle. The game's blink and reset tracks stay authoritative.
		if actor_offset != 0 and copies[i].visible and original.name == &"inverter dial":
			copies[i].transform = copies[i].transform.rotated_local(Vector3.UP,actor_offset)

func start_dial(hand: XRController3D) -> void:
	dial_reference = global_transform.basis.orthonormalized().transposed()*hand.global_transform.basis.orthonormalized()
	last_relative = dial_reference
	clicks = 0

func turn_dial(hand: XRController3D) -> float:
	var relative := global_transform.basis.orthonormalized().transposed()*hand.global_transform.basis.orthonormalized()
	# A discontinuity in a single tracking sample is not a deliberate turn.
	# Require fresh travel from the new relative orientation.
	if absf(relative.get_rotation_quaternion().dot(last_relative.get_rotation_quaternion())) < .925:
		start_dial(hand)
	last_relative = relative
	var spin := (relative*dial_reference.transposed()).get_rotation_quaternion()
	if spin.w < 0: spin = -spin
	# Signed twist around the actual hinge. Translation, nodding the head,
	# and turning both hands together cancel out of this measurement.
	dial_angle = clampf(2.*atan2(spin.y,maxf(.001,spin.w)),-1.,1.)
	dial.transform = dial_rest.rotated_local(Vector3.UP,dial_angle)
	return clampf((absf(dial_angle)-.09)/.70,0.,1.)

func relax_dial() -> void:
	if not dial or is_zero_approx(dial_angle): return
	dial_angle = 0.
	dial.transform = dial_rest
	clicks = 0

func grip_frame(hand: XRController3D) -> Transform3D:
	# Hand-local -Z is the thumb side and -Y continues through the knuckles.
	var raw := hand.global_transform.orthonormalized()
	var mirror := 1.0 if hand_side else -1.0
	var y := -raw.basis.z
	var z := raw.basis.y
	var basis := Basis(y.cross(z),y,z)
	var offset := Vector3(-mirror * .040,-.036,-.007)
	match kind:
		"shotgun":
			# Use the same calibrated pointing direction as the fingertip beam.
			var ray: Transform3D = raw * hand.get("index_ray")
			var forward := -ray.basis.z.normalized()
			var up := y.slide(forward).normalized()
			basis = Basis(forward.cross(up), forward, up)
			offset = Vector3(-mirror * .033,-.037,-.004)
		"magnifying glass":
			basis = Basis(z,y,-basis.x)
		"handsaw", "adrenaline":
			basis = Basis(z,-basis.x,-y).rotated(y,mirror * .49)
		"burner phone", "inverter", "expired medicine":
			basis = Basis(-y,z,-basis.x)
			if kind == "burner phone": offset.z -= .016
		"cigarettes":
			basis = Basis(basis.x,z,-y)
		"handcuffs":
			basis = Basis(basis.x,-z,y)
	var result := Transform3D(basis.scaled(Vector3.ONE * float(POSES[kind][1])),raw * (offset * units))
	contact = result.origin
	return result.translated_local(-POSES[kind][0])

func follow(hand: XRController3D, delta: float) -> void:
	pull = minf(1, pull + delta / travel)
	var destination := grip_frame(hand)
	if pull < 1:
		global_transform = start.interpolate_with(destination,smoothstep(0,1,pull))
		global_position.y += sin(PI * pull) * .045 * units
	else:
		global_transform = destination

func pass_to(side: int) -> void:
	start = global_transform
	hand_side = side
	travel = .095
	pull = 0.0

func put_back() -> void:
	if copies.is_empty(): return
	returning = true
	rejoin = 0.0
	follow_from = global_transform

func settle(delta: float) -> bool:
	if not returning: return false
	if not is_instance_valid(source) or not source.is_inside_tree() or not source.is_visible_in_tree():
		clear()
		return false
	rejoin += delta
	global_transform = follow_from.interpolate_with(source.global_transform,smoothstep(0,.16,rejoin))
	if rejoin < .16: return false
	clear()
	return true

func clear() -> void:
	# A native pickup may have freed every source mesh by now. Keep
	# instance IDs as keys so no lookup ever hashes a destroyed Node.
	for id in masks:
		if not is_instance_id_valid(id): continue
		var original := instance_from_id(id) as MeshInstance3D
		if original != null and original.layers == 0: original.layers = masks[id]
	masks.clear()
	dial = null
	dial_angle = 0.
	actor_offset = 0.
	clicks = 0
	for copy in copies:
		copy.hide()
	copies.clear()
	source = null
	kind = ""
	returning = false
	hide()
