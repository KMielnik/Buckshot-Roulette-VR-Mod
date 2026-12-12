extends Node3D

# Optional table input. A grab is a reversible visual preview. Leave the
# original body and all game permissions intact until the gesture commits.
const Prop := preload("res://mods-unpacked/TableVR-Bootstrap/held_prop.gd")
const Rules := preload("res://mods-unpacked/TableVR-Bootstrap/gesture_rules.gd")
const Handoff := preload("res://mods-unpacked/TableVR-Bootstrap/gesture_handoff.gd")
const Guide := preload("res://mods-unpacked/TableVR-Bootstrap/gesture_guide.gd")
const PRESS := .65
const RELEASE := .30
var prop := Prop.new()
var pack := preload("res://mods-unpacked/TableVR-Bootstrap/pack_action.gd").new()
var rules := Rules.new()
var guide := Guide.new()
var handoff := Handoff.new()
var pointer: Node
var touch: Node
var manager: Node
var head: XRCamera3D
var haptics: Node
var hands: Array[XRController3D] = []
var prefs: RefCounted
var station: RefCounted
var armed := [false,false]
var tracked := [false,false]
var previous := [Vector3.ZERO,Vector3.ZERO]
var side_held := -1
var held: Node
var held_body: StaticBody3D
var kind := ""
var hover_ids := [0,0]
var direct := [false,false]
var hover_at := [Vector3.INF,Vector3.INF]
var hover_names := ["",""]
var hover_branches := [null,null]
var pointer_card := false
var held_name := ""
var hint_side := 1
var pass_ready := 0.0
var units := 1.0
var waiting := ""
var wait_elapsed := 0.0
var pickup := AudioStreamPlayer.new()
var set_down: AudioStream
var decision_pose := preload("res://mods-unpacked/TableVR-Bootstrap/decision_pose.gd").new()
var support := false
var support_follow := false
var passing := false
var returning_side := -1
var mask_time := 0.0
var dealing := false
var placing := false
var slot: Node

func mount(ray: Node, rig: XROrigin3D, settings: RefCounted, feedback: Node) -> void:
	pointer = ray
	touch = ray.near_input
	manager = ray.manager
	station = touch.station
	prefs = settings
	hands.assign(touch.hands)
	head = rig.get_node("Head")
	haptics = feedback
	units = XRServer.world_scale
	add_child(prop)
	add_child(pack)
	add_child(guide)
	guide.mount(units, manager)
	add_child(pickup)
	pickup.volume_db = -10.0
	pickup.bus = manager.itemInteraction.speaker_pickup.bus

func _palm(side: int) -> Vector3:
	var h := hands[side]
	var mirror := 1.0 if side else -1.0
	return h.global_transform * (Vector3(-.037*mirror,-.036,-.006) * units)

func _eligible(branch: Node) -> bool:
	if not touch._allowed(branch) or branch.is_queued_for_deletion(): return false
	var node := branch.get_parent()
	if not node is Node3D or not node.is_visible_in_tree() or node.is_queued_for_deletion(): return false
	if branch.interactionAlias == "briefcase intake":
		return branch == manager.itemManager.interaction_intake and manager.itemManager.numberOfOccupiedGrids < 8
	if branch.interactionAlias == "shotgun":
		return manager.shotgun.collider_shotgun.get_parent() == node
	return branch.interactionAlias == "item" and Rules.LABELS.has(branch.itemName) and manager.itemManager.items_dynamicInteractionArray.has(branch)

func _held_valid() -> bool:
	return is_instance_valid(held) and _eligible(held) and is_instance_valid(held_body) and held_body.collision_layer != 0 and held_body.get_parent() == held.get_parent()

func _find(side: int, palm: Vector3) -> Dictionary:
	# A swept palm comes first. The fingertip ray is a seated alternative.
	var hit: Dictionary = {}
	if tracked[side] and palm.distance_to(previous[side]) < .19 * units:
		hit = touch._ray(previous[side],palm)
	if not _eligible(touch._branch(hit)):
		hit = touch._ray(palm + Vector3.UP*.045*units,palm - Vector3.UP*.118*units)
	direct[side] = _eligible(touch._branch(hit))
	if direct[side]: return hit
	var ray: Transform3D = hands[side].global_transform * hands[side].get("index_ray")
	var aimed: Dictionary = touch._ray(ray.origin, ray.origin - ray.basis.z * units * 2.15)
	return aimed if _eligible(touch._branch(aimed)) else {}

func _name(branch: Node) -> String:
	if branch.interactionAlias == "briefcase intake": return "deal"
	return "shotgun" if branch.interactionAlias == "shotgun" else branch.itemName

func _acquire(side: int, hit: Dictionary, branch: Node) -> bool:
	var item := _name(branch)
	if item == "deal":
		return _draw_item(side,hit,branch)
	var source: Node3D = branch.get_parent() if item != "shotgun" else manager.shotgun.shotgunIndicator.obj
	if not prop.lift(source,item,side,_palm(side)): return false
	side_held = side
	kind = item
	held = branch
	held_body = hit.collider
	guide.read_item(branch,Rules.LABELS[item])
	held_name = guide.localized
	_start_grasp()
	touch.cancel()
	hover_ids.fill(0)
	guide.hide()
	pointer.camera.result = {}
	manager.CheckPickupLerp()
	manager.CheckInteractionBranch()
	# Original short pickup sound, with the full interaction sound still
	# driven by the native action when the gesture is accepted.
	var indicator: Node = manager.shotgun.shotgunIndicator if kind == "shotgun" else source.get_child(0)
	set_down = indicator.get("sound_placeDown") as AudioStream
	if indicator.get("sound_pickup") is AudioStream:
		pickup.stream = indicator.sound_pickup
		pickup.play()
	haptics.hand_cue(side,&"grasp")
	return true

func _start_grasp() -> void:
	var hand := hands[side_held]
	hand.hold_curl = Prop.POSES[kind][2]
	hand.hold_index = .18 if kind == "shotgun" else .51
	var frame := prop.grip_frame(hand).orthonormalized()
	rules.begin(kind, frame, prop.contact / units)
	if kind == "cigarettes": pack.start_pack(prop,side_held)
	passing = false
	pass_ready = 0

# A second intentional squeeze, followed by opening the first hand.
# Neither passing nor closing an already-held grip counts as item use.
func _pass_item(delta: float) -> bool:
	var next := 1 - side_held
	var other := hands[next]
	if not other.get_has_tracking_data():
		armed[next] = false
		passing = false
		pass_ready = 0
		prop.relax_dial()
		other.hold_curl = -1
		return false
	var grip := other.get_float(&"grip")
	var position_other := _palm(next)
	var close := position_other.distance_to(prop.contact) < (.19 if passing else .136) * units
	if prop.dial: close = close or position_other.distance_to(prop.dial.global_position) < (.235 if passing else .174)*units
	if grip <= RELEASE:
		armed[next] = true
		passing = false
	elif grip >= PRESS and armed[next]:
		armed[next] = false
		if prop.pull >= 1.0 and close:
			passing = true
			if prop.dial: prop.start_dial(other)
			haptics.hand_cue(next,&"touch")
	if not close: passing = false
	pass_ready = pass_ready + minf(.035,delta) if (close and armed[next] and prop.pull >= 1.0) else 0.0
	if not passing:
		prop.relax_dial()
		other.hold_curl = -1
		return false
	other.hold_curl = Prop.POSES[kind][2]
	other.hold_index = .51
	if hands[side_held].get_float(&"grip") <= RELEASE:
		prop.relax_dial()
		hands[side_held].hold_curl = -1
		side_held = next
		prop.pass_to(next)
		_start_grasp()
		armed.fill(false)
		guide.hide()
		haptics.hand_cue(next,&"grasp")
	else:
		var desk: Transform3D = prefs.seat(station.desk,units)
		rules.trigger_armed = false
		if prop.dial:
			var progress := prop.turn_dial(other)
			var mark := floori(progress * 3)
			if mark > prop.clicks:
				prop.clicks = mark
				haptics.hand_cue(next,&"detent")
			guide.present(desk,head.global_position,held_name,"TWIST THE DIAL",progress,progress >= 1.,prefs.values.hints)
			if progress >= 1.: _commit()
		else:
			guide.present(desk,head.global_position,held_name,"RELEASE FIRST HAND TO PASS",0,true,prefs.values.hints)
	return true

func _draw_item(side: int, hit: Dictionary, branch: Node) -> bool:
	var items: Node = manager.itemManager
	var previous_item = items.activeItem
	if not pointer.commit_near(hit,branch,side): return false
	# Random draw and permission timing remain native. A full grid or a
	# scripted interruption may mean no new object appears.
	if not is_instance_valid(items.activeItem) or (is_instance_valid(previous_item) and items.activeItem == previous_item): return true
	var next: Node = items.activeItem.get_child(1)
	if not prop.lift(items.activeItem,next.itemName,side,_palm(side)): return true
	dealing = true
	held = next
	side_held = side
	kind = next.itemName
	hands[side].hold_curl = Prop.POSES[kind][2]
	hands[side].hold_index = .55
	touch.cancel()
	guide.hide()
	return true

func _place_item(delta: float) -> void:
	var hand := hands[side_held]
	var items: Node = manager.itemManager
	if not is_instance_valid(held) or not is_instance_valid(prop.source) or items.activeItem != prop.source or not manager.cursor.cursor_visible:
		cancel()
		return
	prop.follow(hand,delta)
	var palm := _palm(side_held)
	var hit: Dictionary = touch._ray(palm + Vector3.UP * .04 * units,palm - Vector3.UP * .19 * units)
	var branch: Node = touch._branch(hit)
	if not touch._allowed(branch) or not branch.isGrid:
		var ray: Transform3D = hand.global_transform * hand.get("index_ray")
		hit = touch._ray(ray.origin,ray.origin - ray.basis.z * units * 2.15)
		branch = touch._branch(hit)
	if not touch._allowed(branch) or not branch.isGrid or items.gridOccupiedArray[branch.gridIndex]:
		branch = null
	if slot != branch:
		slot = branch
		if slot != null: haptics.hand_cue(side_held,&"touch")
	var at: Vector3 = hit.position if slot != null else Vector3.INF
	guide.present(prefs.seat(station.desk,units),head.global_position,Rules.LABELS[kind],"RELEASE TO PLACE" if slot != null else "AIM AT AN OPEN SLOT",0,slot != null,prefs.values.hints,at)
	if hand.get_float(&"grip") > RELEASE: return
	if slot != null and pointer.commit_near(hit,slot,side_held):
		placing = true
		prop.follow_from = prop.global_transform
		mask_time = .46
		_finish()
	else:
		# Return to the regular free-slot pointer rather than guessing a slot.
		_drop(true)

func _drop(soft: bool) -> void:
	if pack.active: pack.clear()
	if not soft:
		set_down = null
		returning_side = -1
	if side_held >= 0:
		hands[side_held].hold_curl = -1
		hands[1-side_held].hold_curl = -1
		if soft and not prop.copies.is_empty():
			returning_side = side_held
			prop.put_back()
		else:
			prop.clear()
	dealing = false
	slot = null
	side_held = -1
	held = null
	held_body = null
	decision_pose.reset(hands)
	support = false
	passing = false
	kind = ""
	waiting = ""
	guide.hide()
	armed.fill(false)
	tracked.fill(false)

func cancel() -> void:
	_release_support()
	_drop(false)
	handoff.clear(prop,hands)
	if prop.returning or mask_time > 0: prop.clear()
	mask_time = 0
	placing = false
	hover_ids.fill(0)
	if is_instance_valid(pickup): pickup.stop()

func _confirm_body(body: StaticBody3D, branch: Node) -> bool:
	if not is_instance_valid(body) or body.collision_layer == 0: return false
	for shape in body.get_children():
		if not shape is CollisionShape3D or shape.disabled: continue
		# Never fabricate an interaction result. Re-query the actual selected
		# collider, re-check the branch and let the regular dispatcher decide.
		var center: Vector3 = shape.global_position
		var hit: Dictionary = touch._ray(center + Vector3.UP * .4 * units, center)
		if hit.get("collider") != body:
			hit = touch._ray(center, center + Vector3.UP * .03 * units)
		var user := 1-side_held if pack.drawn else side_held
		if hit.get("collider") == body and pointer.commit_near(hit,branch,user):
			return true
	return false

func _commit() -> void:
	if not _held_valid() or not _confirm_body(held_body,held):
		_drop(true)
		return
	if kind == "shotgun":
		# The original pickup activates two decision colliders. Their new
		# physics layers may not be visible until the next physics step.
		decision_pose.capture(prop,hands,side_held)
		waiting = rules.choice
		wait_elapsed = 0.0
		guide.hide()
		return
	handoff.begin(manager,kind,side_held,prop)
	if pack.active:
		pack.commit(handoff.actor,head,hands)
		if not pack.committed: pack.clear()
	_finish()

func _finish() -> void:
	set_down = null
	if handoff.side < 0: hands[side_held].hold_curl = -1
	support_follow = support and handoff.side >= 0
	if not support_follow and not pack.drawn: hands[1-side_held].hold_curl = -1
	dealing = false
	slot = null
	side_held = -1
	held = null
	held_body = null
	kind = ""
	support = false
	waiting = ""
	armed.fill(false)
	tracked.fill(false)
	guide.hide()

func _choose(delta: float) -> void:
	wait_elapsed += delta
	if manager.fs_dec or not manager.cursor.cursor_visible or wait_elapsed > .35:
		# If the retail UI changed, restore it fully for controller fallback.
		_drop(false)
		return
	for body in manager.decision.colliderArray:
		if body.collision_layer == 0: continue
		for branch in body.get_parent().get_children():
			if branch.get("interactionAlias") != waiting or not touch._allowed(branch): continue
			if _confirm_body(body,branch):
				haptics.hand_cue(side_held,&"metal")
				handoff.begin(manager,kind,side_held,prop)
				_finish()
				return

func _follow(delta: float) -> void:
	var hand := hands[side_held]
	if not hand.get_has_tracking_data():
		cancel()
		return
	if dealing:
		_place_item(delta)
		return
	if not waiting.is_empty():
		_choose(delta)
		return
	if not _held_valid() or not manager.cursor.cursor_visible:
		cancel()
		return
	prop.follow(hand,delta)
	if not pack.active and kind not in ["shotgun","adrenaline"] and _pass_item(delta): return
	if hand.get_float(&"grip") <= RELEASE and not pack.drawn:
		_drop(true)
		return
	var other := hands[1-side_held]
	var off := _palm(1-side_held)/units if other.get_has_tracking_data() else Vector3.INF
	if kind == "shotgun": _support(off)
	var pose := prop.global_transform.orthonormalized()
	pose.origin /= units
	var desk: Transform3D = prefs.seat(station.desk,units)
	desk.origin /= units
	var eye := head.global_transform.orthonormalized()
	eye.origin /= units
	var trigger := hand.is_button_pressed(&"trigger_click") or hand.get_float(&"trigger") >= .78
	if prop.pull < 1:
		rules.trigger_armed = false
		return
	if not pack.drawn:
		rules.step(kind,pose,prop.contact/units,eye,off,desk,trigger,delta)
	if pack.active:
		if pack.preview(delta,prop,hands,off*units,head.global_transform.orthonormalized(),rules,haptics):
			_drop(true)
			return
		pack.present(head)
	if rules.beat: haptics.hand_cue(side_held,&"stroke" if kind == "handsaw" else &"settle")
	desk.origin *= units
	var target := rules.target * units if rules.target.is_finite() else Vector3.INF
	var prompt := rules.prompt
	if pass_ready >= .16 and rules.progress <= 0.0:
		prompt = "GRIP THE DIAL TO TURN" if prop.dial else "SQUEEZE OTHER GRIP TO PASS"
	guide.present(desk,head.global_position,rules.label if kind == "shotgun" else held_name,prompt,rules.progress,rules.ready,prefs.values.hints or kind == "shotgun",target)
	if rules.confirmed: _commit()

func _support(off: Vector3) -> void:
	var second := hands[1-side_held]
	if not off.is_finite():
		second.hold_curl = -1
		support = false
		decision_pose.supported = false
		armed[1-side_held] = false
		return
	var axis := prop.global_transform.basis.y.normalized()
	var offset := off - prop.contact / units
	var grab := second.get_float(&"grip")
	var fresh: bool = grab >= PRESS and armed[1-side_held]
	if grab <= RELEASE:
		armed[1-side_held] = true
		support = false
	elif fresh:
		armed[1-side_held] = false
		if not support and decision_pose.can_join(axis,offset,prop.contact/units,head.global_position/units):
			support = true
			haptics.hand_cue(1-side_held,&"grasp")
	if support:
		second.hold_curl = .70
		prop.global_transform = decision_pose.orient(prop.global_transform,prop.contact,offset)
	else:
		second.hold_curl = -1
		decision_pose.supported = false

func _release_support() -> void:
	if support_follow and handoff.side >= 0 and is_instance_valid(hands[1-handoff.side]):
		hands[1-handoff.side].hold_curl = -1
	support_follow = false

# Reapply the latest tracked poses between physics ticks. Never advance
# a timer, accept a gesture or submit game input from this render path.
func present() -> bool:
	var side := side_held if side_held >= 0 else handoff.side
	if side < 0: return false
	var hand := hands[side]
	if not prop.visible or not hand.get_has_tracking_data():
		return true
	if decision_pose.locked:
		var blend := smoothstep(0,1,handoff.blend) if handoff.side >= 0 and handoff.releasing else 0.0
		decision_pose.present(prop,hands,blend)
		return true
	if handoff.side >= 0 and handoff.releasing: return true
	if not pack.released and pack.put_away <= 0: prop.follow(hand,0)
	if pack.active: pack.present(head)
	if support:
		var other := hands[1-side]
		if other.get_has_tracking_data() and other.get_float(&"grip") > RELEASE:
			prop.global_transform = decision_pose.orient(prop.global_transform,prop.contact,(_palm(1-side) - prop.contact) / units)
	return true

func pointer_hover(branch: Node) -> void:
	if not station.table_locked or not touch._allowed(branch) or branch.interactionAlias not in ["item","shotgun"]: return
	if guide.visible and not pointer_card: return
	guide.read_item(branch,Rules.LABELS.get(_name(branch),""))
	if not guide.description: return
	pointer_card = true
	guide.present(station.desk,head.global_position,guide.localized,"",-1,false,true,Vector3.INF,guide.description)

func tick(delta: float) -> bool:
	if pointer_card:
		pointer_card = false
		guide.hide()
	if not prefs.values.full or not station.table_locked:
		if side_held >= 0 or prop.returning or mask_time > 0 or handoff.side >= 0 or guide.visible or tracked.has(true): cancel()
		return false
	if handoff.side >= 0:
		var done: bool = pack.advance(delta,handoff,hands,prop,head) if pack.committed else handoff.advance(delta,prop,hands)
		done = done or manager.cursor.cursor_visible
		if support_follow:
			var second := hands[1-handoff.side]
			if done or handoff.releasing or not second.get_has_tracking_data() or second.get_float(&"grip") <= RELEASE:
				_release_support()
		if done:
			if pack.active: pack.clear()
			decision_pose.reset(hands)
			handoff.clear(prop,hands)
		return true
	if mask_time > 0:
		if placing and is_instance_valid(prop.source):
			prop.global_transform = prop.follow_from.interpolate_with(prop.source.global_transform,smoothstep(.03,.42,.46-mask_time))
		mask_time -= delta
		if mask_time <= 0 or not is_instance_valid(prop.source):
			mask_time = 0
			placing = false
			prop.clear()
		return true
	if prop.returning:
		if prop.settle(delta) and returning_side >= 0:
			haptics.hand_cue(returning_side, &"place")
			if set_down:
				pickup.stream = set_down
				pickup.play()
		if not prop.returning:
			returning_side = -1
			set_down = null
		return true
	if side_held >= 0:
		_follow(delta)
		return true
	if not manager.cursor.cursor_visible:
		guide.hide()
		armed.fill(false)
		tracked.fill(false)
		hover_ids.fill(0)
		return false
	hover_at.fill(Vector3.INF)
	var best_score := -1.0
	for side in [1,0]:
		var hand := hands[side]
		if not hand.get_has_tracking_data():
			armed[side] = false
			tracked[side] = false
			hover_ids[side] = 0
			continue
		var squeeze := hand.get_float(&"grip")
		var press: bool = squeeze >= PRESS and armed[side]
		if squeeze <= RELEASE: armed[side] = true
		elif press: armed[side] = false
		var palm := _palm(side)
		var hit := _find(side,palm)
		previous[side] = palm
		tracked[side] = true
		if hit.is_empty():
			hover_ids[side] = 0
			continue
		var branch: Node = touch._branch(hit)
		if hover_ids[side] != branch.get_instance_id():
			hover_ids[side] = branch.get_instance_id()
			haptics.hand_cue(side,&"touch")
		if press and _acquire(side,hit,branch):
			_follow(delta)
			return true
		if not prefs.values.hints: continue
		hover_at[side] = hit.position
		hover_branches[side] = branch
		hover_names[side] = Rules.LABELS.get(_name(branch),"DRAW ITEM")
		# Prefer actual contact or an intentional partial squeeze. A small
		# bias keeps the receipt steady when both hands rest over the table.
		var score := (2.0 if direct[side] else 0.0) + squeeze + (.10 if hint_side == side else 0.)
		if score > best_score:
			best_score = score
			hint_side = side
	if best_score >= 0.0: _show_hover()
	else: guide.hide()
	return false


func _show_hover() -> void:
	var prompt := "HOLD RIGHT GRIP" if hint_side else "HOLD LEFT GRIP"
	var other: Vector3 = hover_at[1-hint_side]
	if hover_ids[0] == hover_ids[1]:
		prompt = "HOLD EITHER GRIP"
		other = Vector3.INF
	guide.read_item(hover_branches[hint_side],hover_names[hint_side])
	guide.present(station.desk,head.global_position,guide.localized,prompt,-1,false,true,hover_at[hint_side],guide.description)
	var left_ray: Transform3D = hands[0].global_transform * hands[0].get("index_ray")
	var beam: bool = hover_at[0].is_finite() and not direct[0] and prefs.values.beam
	guide.second(other,left_ray,beam)
