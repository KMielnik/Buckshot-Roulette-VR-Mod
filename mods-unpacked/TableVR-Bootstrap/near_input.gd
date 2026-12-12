extends Node3D

const GRIP_PRESS := 0.65
const GRIP_RELEASE := 0.30
const KEY_WITHDRAW_METRES := 0.024
const MAX_POKE_STEP_METRES := 0.20

var pointer: Node
var station: RefCounted
var hands: Array[XRController3D] = []
var grip_armed := [false, false]
var enabled_touch := true
var previous_tip := [Vector3.ZERO, Vector3.ZERO]
var have_tip := [false, false]
var key_contact := [false, false]
var contact_position := [Vector3.ZERO, Vector3.ZERO]


func mount(world_pointer: Node, rig: XROrigin3D, view_station: RefCounted) -> void:
	pointer = world_pointer
	station = view_station
	hands.assign([rig.get_node("LeftGlove"), rig.get_node("RightGlove")])


func cancel() -> void:
	grip_armed.fill(false)
	have_tip.fill(false)
	key_contact.fill(false)


func tick(enabled: bool) -> bool:
	if not enabled or not enabled_touch or station.arriving:
		cancel()
		return false
	var consumed := false
	var first_latch := ""
	for side in hands.size():
		var hand := hands[side]
		if not hand.get_has_tracking_data():
			grip_armed[side] = false
			have_tip[side] = false
			key_contact[side] = false
			continue
		var squeeze := hand.get_float(&"grip")
		if squeeze <= GRIP_RELEASE:
			grip_armed[side] = true
		elif squeeze >= GRIP_PRESS and grip_armed[side]:
			grip_armed[side] = false
			# One action per tick, except for two distinct physical clasps.
			if (not consumed or not first_latch.is_empty()) and not pointer.hand.held:
				var pressed := _latch(side, first_latch)
				if not pressed.is_empty():
					consumed = true
					if pressed in ["latch left", "latch right"]: first_latch = pressed
		var tip: Vector3 = hand.global_transform * hand.index_ray.origin
		var can_poke: bool = not consumed and hand.get_float(&"trigger") < 0.35 and not pointer.hand.held
		consumed = _poke(tip, can_poke, side) or consumed
	return consumed


func _ray(start: Vector3, end: Vector3) -> Dictionary:
	if start.is_equal_approx(end):
		return {}
	var query := PhysicsRayQueryParameters3D.create(start, end)
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _branch(hit: Dictionary) -> Node:
	if hit.is_empty():
		return null
	for child in hit.collider.get_parent().get_children():
		if "interactionAlias" in child:
			return child
	return null


func _allowed(branch: Node) -> bool:
	return is_instance_valid(branch) and branch.interactionAllowed and not branch.interactionInvalid


# Four rays less than half a degree from centre. Never switch from an eligible direct
# hit, cross a foreground surface or guess between adjacent controls.
func assist_hit(pose: Transform3D, direct: Dictionary) -> Dictionary:
	var direct_target := _branch(direct)
	# The inactive lid collider extends beyond both clasps.
	if direct_target != null and (direct_target.interactionAlias != "briefcase lid" or _allowed(direct_target)):
		return direct
	var units := XRServer.world_scale
	var limit := 2.0 * units
	if not direct.is_empty():
		limit = minf(limit, pose.origin.distance_to(direct.position))
	var choice: Node
	var best := direct
	for offset in [pose.basis.x, -pose.basis.x, pose.basis.y, -pose.basis.y]:
		var aim: Vector3 = (-pose.basis.z + .007 * offset).normalized()
		var hit := _ray(pose.origin, pose.origin + aim * limit)
		var target := _branch(hit)
		if target == null or target == direct_target: continue
		if direct_target != null and target.interactionAlias not in ["latch left", "latch right"]: return direct
		if not _allowed(target) or target.interactionAlias not in ["signature machine button", "crt button", "latch left", "latch right"]:
			return direct
		if choice != null and choice != target: return direct
		choice = target
		best = hit
	return best


func _latch(side: int, first_latch: String) -> String:
	var hand := hands[side]
	var units := XRServer.world_scale
	var palm := hand.global_position - hand.global_transform.basis.y.normalized() * 0.045 * units
	var hit := _ray(palm + Vector3.UP * 0.04 * units, palm - Vector3.UP * 0.085 * units)
	var branch := _branch(hit)
	if first_latch.is_empty() and _allowed(branch) and branch.interactionAlias in ["release form on table", "briefcase intake", "pill bottle"]:
		return "near" if pointer.commit_near(hit, branch, side) else ""
	if first_latch.is_empty() and not _allowed(branch) and side == 1 and pointer.hand.can_point():
		var aim: Transform3D = pointer.hand.pointer_pose()
		hit = _ray(aim.origin, aim.origin - aim.basis.z * 2.0 * units)
		branch = _branch(hit)
	if not _allowed(branch) or branch.interactionAlias not in ["latch left", "latch right"]:
		return ""
	var alias: String = branch.interactionAlias
	if alias == first_latch: return ""
	return alias if pointer.commit_near(hit, branch, side) else ""


func _poke(tip: Vector3, can_press: bool, side: int) -> bool:
	var units := XRServer.world_scale
	if key_contact[side] and tip.distance_to(contact_position[side]) > KEY_WITHDRAW_METRES * units:
		key_contact[side] = false
	var last_tip: Vector3 = previous_tip[side]
	previous_tip[side] = tip
	var had_tip: bool = have_tip[side]
	have_tip[side] = true
	if not can_press or not had_tip or key_contact[side] or tip.distance_to(last_tip) > MAX_POKE_STEP_METRES * units:
		return key_contact[side]
	var hit := _ray(last_tip, tip)
	var key := _branch(hit)
	if not _allowed(key) or key.interactionAlias not in ["signature machine button", "crt button"] or hit.normal == Vector3.ZERO:
		return false
	if pointer.commit_near(hit, key, side):
		key_contact[side] = true
		contact_position[side] = hit.position
	return key_contact[side]
