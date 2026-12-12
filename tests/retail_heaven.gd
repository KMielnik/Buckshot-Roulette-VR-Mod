extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var mod := get_node("/root/ModLoader/TableVR-Bootstrap")
	mod.prefs.values.fade = true
	var tracker := XRPositionalTracker.new()
	tracker.type = XRServer.TRACKER_CONTROLLER
	tracker.name = &"right_hand"
	XRServer.add_tracker(tracker)
	tracker.set_pose(&"aim", Transform3D.IDENTITY,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	get_tree().change_scene_to_file(mod.HEAVEN)
	while not get_tree().current_scene or get_tree().current_scene.scene_file_path != mod.HEAVEN: await get_tree().process_frame
	mod._process(0)
	mod.focused = true
	mod.needs_anchor = false
	var adapter = mod.afterlife
	var manager = adapter.manager
	var hand = mod.rig.get_node("Right")
	var exit: bool = OS.get_user_data_dir().ends_with("-exit")
	for tick in 1190:
		mod._process(1./90)
		await get_tree().process_frame
	if not manager.intbranch_heavendoor.interactionAllowed or adapter.visible: return fail("door unavailable")
	hand.global_transform = adapter.station.looking_at(manager.intbranch_heavendoor.get_parent().global_position)
	tracker.set_input(&"trigger_click",true)
	mod.world_pointer._physics_process(0)
	if manager.intbranch_heavendoor.interactionAllowed: return fail("door press rejected")
	var covered := false
	for tick in 1500:
		mod._process(1./90)
		covered = covered or adapter.fade > .99
		await get_tree().process_frame
	if not covered or not adapter.visible or adapter.leaving: return fail("transition or fresh trigger gate")
	tracker.set_input(&"trigger_click",false)
	hand.global_transform = adapter.station.looking_at(adapter.labels[int(exit)].global_position)
	mod._process(0)
	tracker.set_input(&"trigger_click",true)
	if not adapter.leaving or manager.buttonArray[0].isActive: return fail("choice rejected")
	if not exit and (not mod.loader.active or mod.loader.path != mod.MAIN):
		return fail("retry did not request the room")
	if exit and mod.loader.active: return fail("exit loaded a room")
	print("HEAVEN_QA native choice accepted ", "exit" if exit else "retry")
	if exit: print("HEAVEN_QA failures=0")
	for tick in 350:
		await get_tree().process_frame
		mod._process(1./90)
		if get_tree().current_scene and get_tree().current_scene.scene_file_path == mod.MAIN:
			if exit: return fail("wrong action")
			if not is_instance_valid(mod.rig) or mod.loader.room != null or mod.view_station == null:
				return fail("retry rig or cache")
			print("HEAVEN_QA failures=0")
			get_tree().quit()
			return
	fail("no native transition")

func fail(reason: String) -> void:
	print("HEAVEN_QA FAIL ",reason)
	get_tree().quit(1)
