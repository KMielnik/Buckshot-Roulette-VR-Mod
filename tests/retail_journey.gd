extends Node

# Exercise real unmodified story progression with synthetic controller data.
# Wall time gaps include GPU work. A separate timer covers the VR update.
var mod: Node
var head := XRPositionalTracker.new()
var tracks: Array[XRPositionalTracker] = []
var previous := 0
var gaps := PackedFloat32Array()
var costs := PackedFloat32Array()
var stage := "title"
var failed := false
var units := 1.0
const DT := 1. / 90.

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	failed = failed or not ok
	print("JOURNEY_QA ","PASS " if ok else "FAIL ",label)

func point(tip: Vector3, direction: Vector3, squeeze := 0.0, trigger := false) -> void:
	var right := mod.rig.get_node("RightGlove") as XRController3D
	var aim := Transform3D(Basis.IDENTITY,tip * units)
	aim = aim.looking_at(aim.origin + direction)
	var grip: Transform3D = aim.rotated_local(Vector3.BACK,.48 * PI) * right.index_ray.affine_inverse()
	grip.origin /= units
	for action in [&"grip",&"aim"]:
		tracks[1].set_pose(action,grip,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	tracks[1].set_input(&"grip",squeeze)
	tracks[1].set_input(&"trigger_click",trigger)
	tracks[1].set_input(&"trigger",1.0 if trigger else 0.)

func mark(label: String) -> void:
	if gaps.size() > 0:
		gaps.sort()
		costs.sort()
		var p := floori(gaps.size()*.99)
		print("JOURNEY_QA ",stage," n=",gaps.size()," p99_ms=",snappedf(gaps[p],.1),
				" max_ms=",snappedf(gaps[-1],.1)," vr_update_p99_ms=",snappedf(costs[p],.01))
	stage = label
	gaps.clear()
	costs.clear()

func frame() -> void:
	await get_tree().process_frame
	var now := Time.get_ticks_usec()
	var gap := .001 * (now-previous)
	previous = now
	if not stage.is_empty() and gap > 25: print("JOURNEY_QA gap ",stage," at ",gaps.size()," ms=",snappedf(gap,.1))
	mod._process(DT)
	if is_instance_valid(mod.rig) and get_viewport().use_xr:
		get_viewport().use_xr = false
	gaps.append(gap)
	costs.append(.001 * (Time.get_ticks_usec()-now))

func walk(view) -> void:
	for i in 2:
		mark("bathroom" if i == 0 else "hallway")
		var goal: Vector3 = view.centers[i] + units * view.forward_axes[i] * 1.35
		for j in 1450:
			var local: Vector3 = mod.rig.to_local(goal)
			var dir := Vector2(local.x,-local.z).normalized()
			if j == 0 or (view.activated[i] and not view.opened[i]): dir = Vector2.ZERO
			tracks[0].set_input(&"primary",dir*.87)
			await frame()
			if i == 0 and view._depth(view.station.origin,i) > .16 * units: break
			if i == 1 and view.table_locked: break
		check(view.opened[i], "stick opens door " + str(i+1))
		if failed: return
	tracks[0].set_input(&"primary",Vector2.ZERO)
	check(view.table_locked,"native walk arrives at desk")

func contact(branch: Node) -> Vector3:
	var center: Vector3 = branch.get_parent().find_children("*","CollisionShape3D",true,false)[0].global_position
	var ray: Node = mod.world_pointer.near_input
	var hit: Dictionary = ray._ray(center+Vector3.UP*.25*units,center-Vector3.UP*.11*units)
	var point_at: Vector3 = hit.position if ray._branch(hit) == branch else center
	return mod.rig.to_local(point_at) / units

func waiver(manager: Node) -> void:
	mark("greeting")
	var sign: Node = manager.sign
	for i in 1400:
		if sign.intrbranch_waiver.interactionAllowed and manager.cursor.cursor_visible: break
		await frame()
	check(sign.intrbranch_waiver.interactionAllowed,"native waiver available")
	if failed: return
	var target := contact(sign.intrbranch_waiver)
	var tip := Vector3(.14,-.28,-.38)
	for press in [false,true,false]:
		point(tip,target-tip,0.,press)
		for j in 4: await frame()
	for j in 349:
		if sign.intbranches[0].interactionAllowed: break
		await frame()
	check(sign.intbranches[0].interactionAllowed,"pointer opens waiver")
	if failed: return
	mark("signature")
	for key in ["k","a","m","i","l","enter"]:
		var branch: Node
		for button in sign.intbranches:
			if key in [button.signatureButton_letterAlias,button.signatureButton_specialAlias]: branch = button
		check(is_instance_valid(branch), "key " + key)
		if failed: return
		var dest := contact(branch)
		for i in 22:
			var t := i/21.
			var pos := tip.lerp(dest,smoothstep(0,.61,t))
			pos.y += .083 - .10 * sin(PI * smoothstep(.5,1.,t))
			point(pos,Vector3(-.25,-.60,-1),.85)
			await frame()
		tip = dest
	point(Vector3(.31,-.27,-.29),Vector3(-.25,-.60,-1))
	for i in 310:
		await frame()
		if sign.roundManager.playerData.hasSignedWaiver: break
	check(sign.roundManager.playerData.playername.strip_edges().to_lower()=="kamil","fingertip signs Kamil and confirms")
	if failed: print("JOURNEY_QA typed ",sign.fullstring)

func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod.prefs.values.full = true
	head.name = &"head"
	head.type = XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	head.set_pose(&"default",Transform3D.IDENTITY,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	for side in [&"left_hand",&"right_hand"]:
		var t := XRPositionalTracker.new()
		t.name = side
		t.type = XRServer.TRACKER_CONTROLLER
		XRServer.add_tracker(t)
		tracks.append(t)
		for action in [&"aim",&"grip"]:
			t.set_pose(action,Transform3D(Basis(Vector3.RIGHT,1.52),Vector3(.22 if tracks.size()==2 else -.22,-.30,-.31)),Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	mod.focused = true
	while not is_instance_valid(get_tree().current_scene) or get_tree().current_scene.scene_file_path != mod.MENU:
		await get_tree().process_frame
	previous = Time.get_ticks_usec()
	for i in 25: await frame()
	mark("start")
	get_tree().current_scene.get_node("standalone managers/menu manager").buttons[0].is_pressed.emit()
	for i in 520:
		await frame()
		if mod.view_station != null: break
	check(mod.view_station != null,"title to bathroom")
	if not failed:
		units = XRServer.world_scale
		var view = mod.view_station
		var manager: Node = view.interaction
		for i in 560:
			if manager.intro.intbranch_bathroomdoor.interactionAllowed: break
			await frame()
		await walk(view)
		if not failed: await waiver(manager)
		if not failed:
			mark("round")
			var available := false
			for i in 6500:
				if manager.cursor.cursor_visible and manager.shotgun.collider_shotgun.collision_layer == 1:
					var held := mod.world_pointer.full_input as Node
					var branch := held.touch._branch({"collider":manager.shotgun.collider_shotgun}) as Node
					if held._eligible(branch):
						available = true
						break
				await frame()
			check(available,"first ordinary turn permits interaction")
			for i in 150: await frame()
	mark("complete")
	print("JOURNEY_QA failures=",int(failed))
	get_tree().quit(int(failed))
