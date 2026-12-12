extends Node

# Exercise real Vulkan multiview with an in-process test interface. No
# headset, system runtime selection or driver installation is involved.
class TwoEyes extends XRInterfaceExtension:
	const WIDTH := 640
	const HEIGHT := 640
	var viewer := Transform3D.IDENTITY
	var color := RID()
	var frames := 0
	var queries := [0,0]
	var feedback := []

	func _get_name() -> StringName: return &"OfflineStereo"
	func _get_capabilities() -> int: return XRInterface.XR_STEREO
	func _is_initialized() -> bool: return true
	func _get_view_count() -> int: return 2
	func _get_render_target_size() -> Vector2: return Vector2(WIDTH,HEIGHT)
	func _get_camera_transform() -> Transform3D: return viewer

	func _get_transform_for_view(view: int, camera: Transform3D) -> Transform3D:
		queries[view] += 1
		var eye := viewer.translated_local(Vector3(.032 if view else -.032,0,0))
		eye.origin *= XRServer.world_scale
		return camera * XRServer.get_reference_frame() * eye

	func _get_projection_for_view(_view: int, aspect: float, z_near: float, z_far: float) -> PackedFloat64Array:
		var p := Projection.create_perspective(90.0,aspect,z_near,z_far)
		var values := PackedFloat64Array()
		for col in 4:
			for row in 4: values.append(p[col][row])
		return values

	func _post_draw_viewport(target: RID, rect: Rect2) -> void:
		frames += 1
		color = get_render_target_texture(target)
		for index in 2:
			var size := Vector2i(rect.size.x*.5,rect.size.y)
			var pos := Vector2i(rect.position) + Vector2i(index*size.x,0)
			add_blit(target,Rect2(0,0,1,1),Rect2i(pos,size),true,index,false,Vector2.ZERO,0,0,1,1)

	func _trigger_haptic_pulse(action: String, tracker: StringName, _hz: float, amplitude: float, duration: float, _delay: float) -> void:
		if action == "haptic" and amplitude > 0 and duration > 0: feedback.append(tracker)

const Table := preload("res://mods-unpacked/Local-RetailQA/review_table.gd")
var eyes := TwoEyes.new()
var table := Table.new()
var mod: Node
var head := XRPositionalTracker.new()
var hands: Array[XRPositionalTracker] = []
var output := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
var failed := 0

func _ready() -> void:
	add_child(table)
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok: failed += 1
	print("STEREO_QA ", "PASS " if ok else "FAIL ",label)

func pose(value: Transform3D) -> void:
	eyes.viewer = value
	head.set_pose(&"default",value,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)

func wait_frames(n: int) -> void:
	for i in n: await RenderingServer.frame_post_draw

func capture(label: String, dark := false) -> void:
	await wait_frames(3)
	var gpu := RenderingServer.get_rendering_device()
	print("STEREO_QA draw ",label," frames=",eyes.frames," views=",eyes.queries," color=",eyes.color)
	if not eyes.color.is_valid():
		check(false, "valid eye texture")
		return
	var pixels := []
	for idx in 2:
		var data := gpu.texture_get_data(eyes.color,idx)
		check(data.size() == TwoEyes.WIDTH * TwoEyes.HEIGHT * 4,label + " eye %d readback " % idx + str(data.size()))
		if data.size() != TwoEyes.WIDTH * TwoEyes.HEIGHT * 4: return
		var img := Image.create_from_data(TwoEyes.WIDTH,TwoEyes.HEIGHT,false,Image.FORMAT_RGBA8,data)
		var brightest := 0
		var lit := 0
		for i in range(0,data.size(),4*7):
			var value := maxi(data[i],maxi(data[i+1],data[i+2]))
			brightest = maxi(brightest,value)
			if value > 48: lit += 1
		print("STEREO_QA ",label," view=",idx," peak=",brightest," samples=",lit)
		check(brightest <= 4 if dark else (brightest >= 60 and lit >= 15),label+" expected exposure in eye "+str(idx))
		pixels.append(data)
		if idx == 0 and label in ["score","settled","payout","story-score","story-final"]:
			var finale: Node = mod.finale
			var ui: Label = finale.ending.label_array[5]
			var frame: Transform2D = ui.get_global_transform()
			var left := minf(frame.origin.x,(frame * Vector2(0,ui.size.y)).x)
			var pos: Vector3 = finale.car_frame.origin
			var distance := pos.distance_to(finale.ending.animator_cam.get_parent().global_position)
			print("STEREO_QA ",label," margin=",left," position=",pos," distance=",distance)
			check(left > 8 and left < 80,label+" payout inside canvas during its expansion")
			check(distance < XRServer.world_scale*1.1,label+" VR base inside the car")
			if not output.is_empty(): finale.surface.get_texture().get_image().save_png(output.path_join(label+"-content.png"))
		if not output.is_empty(): img.save_png(output.path_join(label+("-right.png" if idx else "-left.png")))
	if not dark: check(pixels[0] != pixels[1],label+" binocular disparity")

func button(side: int, action: StringName) -> void:
	for down in [false,true,false]:
		hands[side].set_input(action,down)
		await wait_frames(3)

func palm(at: Vector3, grip: float) -> void:
	var basis_hand := Basis(Vector3.RIGHT, PI/2)
	var pivot := at - basis_hand * Vector3(-.037,-.036,-.006)
	var frame := Transform3D(basis_hand,pivot)
	for action in [&"grip",&"aim"]:
		hands[1].set_pose(action,frame,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	hands[1].set_input(&"grip",grip)

func room() -> void:
	mod.prefs.values.full = true
	await table.enter(mod,false)
	await table.seat()
	await table.deal(table.TABLE)
	await wait_frames(65)
	check(mod.view_station.table_locked and get_viewport().use_xr,"table with live two-eye viewport")
	pose(Transform3D(Basis(Vector3.RIGHT,-.41),Vector3.ZERO))
	await capture("desk")
	var source: Node = table.spawned.beer
	var shape := source.get_parent().find_children("*","CollisionShape3D",true,false)[0] as CollisionShape3D
	var center: Vector3 = mod.rig.to_local(shape.global_position)/XRServer.world_scale
	for grip in [0.,1.]:
		palm(center + Vector3.UP*.09,grip)
		await wait_frames(7)
	palm(Vector3(.10,-.22,-.43),1.)
	await wait_frames(18)
	var full: Node = mod.world_pointer.full_input
	check(full.side_held == 1 and full.kind == "beer" and full.prop.visible,"tracked grip holds an item")
	await capture("grasp")
	await button(0,&"menu_button")
	check(mod.pause_menu.opened and full.side_held == -1 and full.prop.masks.is_empty(),"pause cancels preview with no hidden source")
	await capture("pause")
	palm(Vector3(.21,-.31,-.42),0.)
	await button(0,&"menu_button")
	check(not mod.pause_menu.opened and table.items.numberOfOccupiedGrids == 8,"resume preserves native inventory")
	pose(Transform3D.IDENTITY)
	await wait_frames(6)
	table.manager.cursor.SetCursor(false,false)
	table.actor.death.dealerAI.Shoot("player")
	var effect: Node = mod.player_impact
	for i in 550:
		if effect.unconscious: break
		await get_tree().process_frame
	check(effect.unconscious, "native blackout reached")
	if effect.unconscious: await capture("blackout",true)
	for i in 1100:
		if not effect.unconscious and not effect.visible: break
		await get_tree().process_frame
	check(not effect.unconscious and not effect.visible, "revival uncovered")
	await capture("revived")

func ending() -> void:
	await table.enter(mod,false)
	await table.seat()
	await table.car()
	await wait_frames(14)
	await capture("payout")
	await wait_frames(112)
	check(mod.finale.in_car() and mod.finale.panel.visible and get_viewport().use_xr,"score is active")
	await capture("score")
	await wait_frames(368)
	await capture("settled")
	var before: Vector3 = mod.rig.global_position
	await wait_frames(14)
	check(before.distance_to(mod.rig.global_position) < .001,"steady car anchor")

func story_ending() -> void:
	mod.prefs.values.fade = true
	await table.enter(mod,false)
	await table.seat()
	var finale: Node = mod.finale
	var brief: Node = finale.brief
	brief.MainRoutine()
	await wait_frames(811)
	brief.OpenLatch("L")
	brief.OpenLatch("R")
	# Follow the original reveal timing with comfort fade enabled.
	for i in 2890:
		if finale.in_car() and finale.ending.label_array[5].is_visible_in_tree() and finale.ending.fireArray[5].moving: break
		await get_tree().process_frame
	check(finale.in_car() and finale.ending.fireArray[5].moving,"stock briefcase reaches car payout")
	await wait_frames(32)
	await capture("story-score")
	for i in 502:
		if finale.ending.waitingForInput: break
		await get_tree().process_frame
	check(finale.ending.waitingForInput,"native score reaches the continue prompt")
	await capture("story-final")

func multiplayer() -> void:
	await table.leave()
	GlobalVariables.running_short_intro_in_lobby_scene = true
	if mod.lobby_filter == null: mod.lobby_filter = mod.ScreenMode.prepare_filter()
	var first := Transform3D(Basis(Vector3.UP,.27),Vector3(.32,.08,.23))
	pose(first)
	get_tree().change_scene_to_file(mod.MP_SCENES[0])
	while not get_tree().current_scene or get_tree().current_scene.scene_file_path != mod.MP_SCENES[0]:
		await get_tree().process_frame
	await wait_frames(265)
	var screen: Node = mod.menu_panel
	check(get_viewport().use_xr and screen.has_method("update_screen"),"lobby continues to render multiview")
	var middle: Vector3 = screen.head.global_transform * Vector3(0,0,-1.16)
	check(screen.global_position.distance_to(middle) < .003,"first tracked view centers the lobby")
	await capture("lobby")
	var at: Vector3 = screen.global_position
	pose(Transform3D(Basis(Vector3.UP,-.2),Vector3(.2,.15,-.14)))
	await wait_frames(8)
	check(screen.global_position.distance_to(at) < .003,"lobby remains fixed while leaning")
	await button(1,&"primary_click")
	middle = screen.head.global_transform * Vector3(0,0,-1.16)
	check(screen.global_position.distance_to(middle) < .003, "right stick centers the new pose")
	await capture("recentered")
	var peak := -200.0
	for i in 60:
		await get_tree().process_frame
		peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(0,0))
	print("STEREO_QA lobby music peak=",peak)
	check(peak > -65 and screen.surface.audio_listener_enable_2d,"lobby audio audible in multiview")
	var ui := get_tree().current_scene.get_node("standalone managers/lobby ui")
	ui.ShowPopupWindow("VR screen input check")
	await wait_frames(59)
	var close: Control = ui.button_class_popup_close
	var uv := close.get_global_rect().get_center() / Vector2(screen.PIXELS) - Vector2(.5,.5)
	var target: Vector3 = screen.to_global(Vector3(uv.x*screen.WIDTH,-uv.y*screen.HEIGHT,0.0))
	var glove: Node = mod.rig.get_node("RightGlove")
	var tip := Transform3D(Basis.IDENTITY,screen.head.global_transform * Vector3(.16,-.16,-.29))
	var grip: Transform3D = mod.rig.global_transform.affine_inverse() * tip.looking_at(target) * glove.index_ray.affine_inverse()
	grip.origin /= XRServer.world_scale
	for action in [&"grip",&"aim"]:
		hands[1].set_pose(action,grip,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	await wait_frames(12)
	await button(1,&"trigger_click")
	await wait_frames(58)
	check(not ui.lobby.viewing_popup,"tracked trigger closes a real lobby popup in multiview")
	# Stay fully offline. A single local instance supplies the camera and menu.
	get_tree().change_scene_to_file(mod.MP_SCENES[1])
	while not get_tree().current_scene or get_tree().current_scene.scene_file_path != mod.MP_SCENES[1]:
		await get_tree().process_frame
	await wait_frames(5)
	var handler := get_tree().current_scene.get_node("standalone managers/initial setup/user instance handler")
	handler.SetupInstances([{"socket_number": 0, "user_id": GlobalSteam.STEAM_ID, "cpu_enabled": false}])
	await wait_frames(6)
	var local: Node = handler.instance_property_array[0]
	local.mouse_raycast.make_current()
	await wait_frames(6)
	await button(0,&"menu_button")
	await wait_frames(16)
	check(local.intermediary.ingame_lobby_ui.viewing_ui and not get_tree().paused,"left menu opens native match menu without pausing")
	check(mod.menu_panel.desktop == local.mouse_raycast,"spawned player owns the screen camera")
	await capture("match-menu")
	await button(0,&"menu_button")
	check(not local.intermediary.ingame_lobby_ui.viewing_ui and GlobalSteam.LOBBY_ID == 0,"menu closes with no network lobby")


func _run() -> void:
	if GlobalSteam.ONLINE or GlobalVariables.using_steam or OS.get_user_data_dir().get_file() != "BuckshotVR-QA-xr-stereo" or XRServer.primary_interface != null:
		check(false,"requires an offline game with no active headset")
		get_tree().quit(1)
		return
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != mod.MENU:
		await get_tree().process_frame
	head.name = &"head"
	head.type = XRServer.TRACKER_HEAD
	XRServer.add_tracker(head)
	pose(Transform3D.IDENTITY)
	for side in [&"left_hand",&"right_hand"]:
		var tracker := XRPositionalTracker.new()
		tracker.name = side
		tracker.type = XRServer.TRACKER_CONTROLLER
		XRServer.add_tracker(tracker)
		hands.append(tracker)
		var x := -.20 if side == &"left_hand" else .20
		for action in [&"grip",&"aim"]:
			tracker.set_pose(action,Transform3D(Basis(Vector3.RIGHT,1.35),Vector3(x,-.29,-.39)),Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	XRServer.add_interface(eyes)
	XRServer.primary_interface = eyes
	mod.process_mode = PROCESS_MODE_ALWAYS
	mod.set_process(true)
	mod._set_focus(true)
	await wait_frames(42)
	check(get_viewport().use_xr and not mod.needs_anchor and mod.focused,"mod calibrated into the stereo viewport")
	await capture("title")
	mod.haptics.cue(&"kick")
	check(eyes.feedback.has(&"left_hand") and eyes.feedback.has(&"right_hand"),"XR interface receives both haptic requests")
	await room()
	await ending()
	await story_ending()
	await multiplayer()
	mod._stop_session()
	check(not get_viewport().use_xr and not is_instance_valid(mod.rig),"session stop restores the desktop viewport")
	XRServer.primary_interface = null
	XRServer.remove_interface(eyes)
	XRServer.remove_tracker(head)
	for tracker in hands: XRServer.remove_tracker(tracker)
	await wait_frames(2)
	print("STEREO_QA failures=",failed)
	get_tree().quit(failed)
