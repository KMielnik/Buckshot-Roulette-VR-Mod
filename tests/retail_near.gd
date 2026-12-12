extends Node

var failures := 0
var mod: Node
var pointer: Node
var gestures: Node
var tracks: Array[XRPositionalTracker] = []
var units := 1.0


func _ready() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print("NEAR_QA ", "PASS " if ok else "FAIL ", label)


func center(target: Node) -> Vector3:
	for body in target.get_parent().find_children("*", "StaticBody3D", false, false):
		var shapes := body.find_children("*", "CollisionShape3D", false, false)
		if not shapes.is_empty():
			return shapes[0].global_position
	return target.get_parent().global_position


func contact(target: Node) -> Vector3:
	var position := center(target)
	var hit: Dictionary = gestures._ray(position + Vector3.UP * units * 0.25, position - Vector3.UP * units * 0.08)
	return hit.position if gestures._branch(hit) == target else position


func fingertip(position: Vector3, side := 1) -> void:
	var glove = gestures.hands[side]
	glove.global_position += position - (glove.global_transform * glove.index_ray.origin)
	gestures.tick(true)


func press_key(key: Node) -> void:
	var position := contact(key)
	fingertip(position + Vector3.UP * 0.065 * units)
	fingertip(position - Vector3.UP * 0.006 * units)


func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	get_tree().change_scene_to_file(mod.MAIN)
	while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != mod.MAIN:
		await get_tree().process_frame
	mod._process(0)
	pointer = mod.world_pointer
	pointer.set_physics_process(false)
	mod.view_station._lock_table()
	pointer.set_active(true)
	gestures = pointer.near_input
	units = XRServer.world_scale
	check(is_instance_valid(gestures), "key and latch adapter is part of the main mod")
	for tracker_name in [&"left_hand", &"right_hand"]:
		var tracker := XRPositionalTracker.new()
		tracker.type = XRServer.TRACKER_CONTROLLER
		tracker.name = tracker_name
		XRServer.add_tracker(tracker)
		tracker.set_pose(&"grip", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		tracks.append(tracker)
	var signature = pointer.manager.sign
	signature.SetupWaiver()
	signature.PickUpWaiver()
	for frame in 300:
		await get_tree().process_frame
	await get_tree().physics_frame
	var keys := {}
	for key in signature.intbranches:
		keys[key.signatureButton_letterAlias if key.signatureButton_letterAlias != "" else key.signatureButton_specialAlias] = key
	tracks[1].set_input(&"grip", 1.0)
	press_key(keys["a"])
	fingertip(contact(keys["a"]) - Vector3.UP * 0.006 * units)
	check(signature.markerIndex == 1 and signature.letterArray[0].text == "a", "closed grip with extended index pokes once")
	pointer.pending = true
	pointer._physics_process(0)
	check(not pointer.pending and signature.markerIndex == 1, "contact claims simultaneous pointer input")
	pointer.set_active(false)
	fingertip(contact(keys["a"]))
	pointer.set_active(true)
	pointer._physics_process(0)
	check(signature.markerIndex == 1, "focus restoration cannot repeat a resting key")
	var b := contact(keys["b"])
	fingertip(b + Vector3.UP * .065 * units, 0)
	fingertip(b - Vector3.UP * .006 * units, 0)
	check(signature.markerIndex == 2 and signature.letterArray[1].text == "b", "left index types a native key")
	fingertip(b + Vector3.UP * .065 * units, 0)
	press_key(keys["backspace"])
	check(signature.markerIndex == 1 and signature.letterArray[1].text == "", "withdrawal permits another key and backspace")
	press_key(keys["enter"])
	check(signature.fullstring == "a" and not keys["enter"].interactionAllowed, "enter calls the native signature")
	var brief = pointer.manager.brief
	var desk: Transform3D = mod.view_station.desk
	var tray: Node3D = brief.intbranch_L.get_parent().get_parent()
	var tray_offset := tray.transform
	var rigid := true
	var midway := false
	var stock = mod.finale.original_library.get_animation(&"move to table")
	var stop: Vector3 = stock.track_get_key_value(mod.finale.motion_track,mod.finale.last_key)
	brief.MainRoutine()
	for frame in 800:
		await get_tree().process_frame
		mod.finale.deliver_case()
		rigid = rigid and tray.transform.is_equal_approx(tray_offset)
		if brief.anim_machine.current_animation == "move to table" and absf(brief.anim_machine.current_animation_position - 3.) < .02:
			var t: float = brief.anim_machine.current_animation_position / mod.finale.stop_at
			var start: Vector3 = stock.track_get_key_value(mod.finale.motion_track,0)
			var expected: Vector3 = start.lerp(stop,t) + t * mod.finale.tray_shift
			midway = brief.parent_machine.position.distance_to(expected) < .02
	check(midway and rigid, "carrier moves through the extension with invariant tray and clasp transforms")
	check(mod.finale.original_stop.is_equal_approx(stop) and brief.parent_machine.position.distance_to(stop + mod.finale.tray_shift) < .01, "extends motor motion without mutating the shared animation")
	await get_tree().physics_frame
	var reach: Vector3 = desk.affine_inverse() * center(brief.intbranch_L) / units
	check(absf(reach.z + .43) < .02, "latch depth is 43 cm from calibrated seat")
	var target := contact(brief.intbranch_L)
	var aim := desk.looking_at(target)
	var direct: Dictionary = gestures._ray(aim.origin, aim.origin-aim.basis.z*units*2.)
	check(gestures._branch(direct) == brief.intbranch_L and gestures.assist_hit(aim,direct) == direct, "assistance never overrides an exact hit")
	var assisted := false
	for i in range(-130,131):
		var ray := aim.translated_local(Vector3.RIGHT*units*i*.001)
		var primary: Dictionary = gestures._ray(ray.origin, ray.origin-ray.basis.z*units*2.)
		if gestures._branch(primary) == brief.intbranch_L: continue
		var candidate: Dictionary = gestures.assist_hit(ray,primary)
		if gestures._branch(candidate) == brief.intbranch_L:
			assisted = true
			brief.intbranch_L.interactionAllowed = false
			check(gestures.assist_hit(ray,primary) == primary, "assistance rejects locked controls")
			brief.intbranch_L.interactionAllowed = true
			break
	check(assisted, "a small miss can acquire an isolated latch")
	gestures.cancel()
	for side in 2: tracks[side].set_input(&"grip",0.)
	var left: MeshInstance3D = brief.anim_latchL.get_parent()
	var right: MeshInstance3D = brief.anim_latchR.get_parent()
	var l := left.to_global(left.get_aabb().get_center())
	var r := right.to_global(right.get_aabb().get_center())
	var away := desk.basis.z * .13 * units
	gestures.enabled_touch = false
	fingertip(l+away,0)
	fingertip(l,0)
	gestures.enabled_touch = true
	fingertip(l,0)
	fingertip(l+Vector3.UP*.002*units,0)
	check(not brief.latchRaisedL, "disabled touch and restoring a resting finger cannot open a clasp")
	fingertip(l+away*3,0)
	fingertip(l,0)
	check(not brief.latchRaisedL, "tracking jump rejected")
	fingertip(l+away,0)
	fingertip(l,0)
	check(brief.latchRaisedL and not brief.latchRaisedR, "left index opens only the visible clasp without a squeeze")
	var hand := gestures.hands[1] as XRController3D
	var palm: Vector3 = hand.global_transform * (Vector3(-.037,-.036,-.006) * units)
	var finger: Vector3 = hand.global_transform * hand.index_ray.origin
	var offset := finger - palm
	fingertip(r+offset+away,1)
	fingertip(r+offset,1)
	check(brief.latchRaisedL and brief.latchRaisedR, "palm opens the second clasp with no pointer press")
	for frame in 50:
		await get_tree().process_frame
	mod.finale.open_if_ready(true)
	check(mod.finale.active and brief.anim_lid.current_animation == "open", "both latches open the case without another input")
	var motor: Node3D = brief.parent_machine
	var home: Vector3 = mod.finale.original_stop
	var original: AnimationLibrary = mod.finale.original_library
	mod._detach()
	check(motor.position.is_equal_approx(home) and brief.anim_machine.get_animation_library(&"") == original, "detaching restores the original machine position and animation library")
	for tracker in tracks:
		XRServer.remove_tracker(tracker)
	print("NEAR_QA failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
