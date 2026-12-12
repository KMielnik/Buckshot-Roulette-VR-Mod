extends Node

# Use the actual menu transition and its four-second intro. No altered saves
# or staged gameplay outside the offline QA profile.
var mod: Node
var prev: int
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func tick() -> float:
	var now := Time.get_ticks_usec()
	var gap := .001 * (now-prev)
	prev = now
	mod._process(minf(.05,.001*gap))
	return gap

func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != mod.MENU:
		await get_tree().process_frame
	var head := XRPositionalTracker.new()
	head.name = &"head"
	head.type = XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	head.set_pose(&"default",Transform3D.IDENTITY,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	var hand := XRPositionalTracker.new()
	hand.name = &"right_hand"
	hand.type = XRServer.TRACKER_CONTROLLER
	XRServer.add_tracker(hand)
	hand.set_pose(&"grip",Transform3D.IDENTITY,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	mod.focused = true
	tick()
	for i in 12:
		await get_tree().process_frame
		tick()
	var menu := get_tree().current_scene.get_node("standalone managers/menu manager")
	var lobby := OS.get_user_data_dir().ends_with("-lobby-load")
	var path: String = mod.MP_SCENES[0] if lobby else mod.MAIN
	var cold := not ResourceLoader.has_cached(path)
	var start := Time.get_ticks_usec()
	menu.buttons[22 if lobby else 0].is_pressed.emit()
	var updates := 0
	var waited := 0
	var last: Vector3 = Vector3.ZERO
	var frames := PackedFloat32Array()
	var peak := 0.0
	var during := 0.0
	var after := 0.0
	var first := -1
	var warm := -1
	var slow := 0
	var blackout := false
	var fading_in := false
	var revealed := false
	for i in 720:
		await get_tree().process_frame
		hand.set_pose(&"grip",Transform3D(Basis.IDENTITY, Vector3(.1*sin(.07*i),-.25,-.3)),Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		var gap := tick()
		var scene := get_tree().current_scene
		frames.append(gap)
		if first < 0 and mod.loader.active and is_instance_valid(mod.rig):
			waited += 1
			var glove: XRController3D = mod.rig.get_node("RightGlove")
			if glove.visible and not last.is_equal_approx(glove.position): updates += 1
			last = glove.position
		if first < 0 and mod.covered_entry: blackout = true
		if first >= 0 and is_instance_valid(mod.comfort):
			if mod.reveal_remaining > 0.0 and mod.comfort.visible: fading_in = true
			if mod.reveal_remaining <= 0.0 and not mod.comfort.visible: revealed = true
		if scene != null and scene.scene_file_path == path and first < 0: first = i
		if warm < 0 and is_instance_valid(mod.loader.room) and mod.warm_path == path: warm = i
		if gap > 20.0:
			slow += 1
			if slow <= 12: print("LOAD_QA gap_ms=", snappedf(gap,.1), " frame=", i)
		if first < 0: during = maxf(during, gap)
		elif i > first + 2: after = maxf(after, gap)
		peak = maxf(peak,gap)
		if first >= 0 and i > first + 135: break
	print("LOAD_QA cold=",cold," cache_frame=",warm," entry_frame=",first," max_ms=",snappedf(peak,.1)," intro_ms=",snappedf(during,.1)," play_ms=",snappedf(after,.1)," frames_over_20ms=",slow," elapsed_ms=", (Time.get_ticks_usec() - start)/1000)
	frames.sort()
	print("LOAD_QA destination=",path.get_file()," covered=",blackout," revealed=",revealed," pose_updates=",updates,"/",waited," p95_ms=",snappedf(frames[floori(frames.size()*.95)],.1)," p99_ms=",snappedf(frames[floori(frames.size()*.99)],.1))
	if updates < 2 or updates < waited*.95: failures += 1
	if not blackout or not fading_in or not revealed or warm < 0 or warm > first: failures += 1
	if first < 0 or not is_instance_valid(mod.rig) or mod.warm_path != path: failures += 1
	if lobby:
		if not is_instance_valid(mod.menu_panel) or not mod.menu_panel.has_method("update_screen"): failures += 1
	elif mod.view_station == null: failures += 1
	print("LOAD_QA failures=", failures)
	get_tree().quit(failures)
