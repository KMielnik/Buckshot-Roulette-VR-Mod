extends Node

var failures := 0
var mod: Node
var left: XRPositionalTracker
var right: XRPositionalTracker

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok: failures += 1
	print("PAUSE_QA ", "PASS " if ok else "FAIL ", label)

func tracker(hand: StringName) -> XRPositionalTracker:
	var t := XRPositionalTracker.new()
	t.type = XRServer.TRACKER_CONTROLLER
	t.name = hand
	t.profile = "/interaction_profiles/valve/index_controller"
	XRServer.add_tracker(t)
	t.set_pose(&"grip", Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	return t

func capture(label: String) -> void:
	var directory := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
	if directory.is_empty() or DisplayServer.get_name() == "headless": return
	for i in 2: await RenderingServer.frame_post_draw
	mod.pause_menu.surface.get_texture().get_image().save_png(directory.path_join(label + ".png"))

func select(row: int, side := 1) -> void:
	var menu = mod.pause_menu
	var ray: Transform3D = menu.global_transform.orthonormalized()
	ray.origin = menu.to_global(Vector3(.114 if side < 0 else .414,menu.row_y(row),.4))
	var glove = mod.rig.get_node("RightGlove")
	glove.global_transform = ray * glove.index_ray.affine_inverse()
	for key in [false,true,false]:
		right.set_input(&"trigger_click",key)
		mod._process(.0)

func toggle(key: StringName) -> void:
	for state in [false,true,false]:
		left.set_input(key,state)
		mod._process(.0)

func title_click(button: Button) -> void:
	var panel: Node = mod.menu_panel
	var uv := button.get_global_rect().get_center() / Vector2(panel.PIXELS)
	var point := Vector3((uv.x-.5)*panel.WIDTH,(.5-uv.y)*panel.HEIGHT,.37)
	var glove = mod.rig.get_node("RightGlove")
	var ray: Transform3D = panel.global_transform.translated_local(point)
	glove.global_transform = ray * glove.index_ray.affine_inverse()
	for state in [false,true,false]:
		right.set_input(&"trigger_click",state)
		mod._process(0.)
		await get_tree().process_frame

func title_options() -> void:
	mod._process(0.)
	mod.needs_anchor = false
	mod._process(0.)
	var panel: Node = mod.menu_panel
	var menu: Node = mod.pause_menu
	var manager: Node = menu.title_manager
	check(menu.dot.mesh.material.albedo_color == Color.BLACK and menu.dot.get_child_count() == 1,"black menu cursor with contrasting edge")
	var ui: Control = manager.parent_main
	var speed := Engine.time_scale
	check(menu.at_title and panel.added_buttons.size() == 2, "VR options available on the title and native options pages")
	if not menu.at_title or panel.added_buttons.size() != 2: return
	for i in 45: await get_tree().process_frame
	var start: Button = ui.get_node("true button_start")
	var options: Button = ui.get_node("true button_options")
	var credits: Button = ui.get_node("true button_credits")
	var exit: Button = ui.get_node("true button_exit")
	var added := panel.added_buttons[0] as Button
	check(not added.get_global_rect().intersects(options.get_global_rect()) and not added.get_global_rect().intersects(credits.get_global_rect()) and not added.get_global_rect().intersects(exit.get_global_rect()) and added.get_global_rect().position.y > start.get_global_rect().position.y, "new title row clears the native button hit areas")
	if DisplayServer.get_name() != "headless":
		var out := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
		if out: panel.surface.get_texture().get_image().save_png(out.path_join("title-canvas.png"))
	await title_click(added)
	check(menu.opened and not panel.visible and not get_tree().paused and is_equal_approx(Engine.time_scale,speed),"title button opens settings without stopping music or time")
	if not menu.opened: return
	check(menu.keys[0] == "full" and not menu.keys.has("Resume") and not menu.keys.has("Main menu"),"title offers Play style immediately and hides in-game navigation")
	await capture("vr-options")
	select(0)
	check(mod.prefs.values.full,"choosing Full before Start applies to the next room")
	select(1)
	check(menu.page == "Controls","title controls open")
	select(0,-1)
	check(not mod.prefs.values.hints,"title toggle updates gesture hints")
	select(0)
	select(3)
	select(6)
	check(not menu.opened and panel.visible and manager.currentScreen == "main","return restores main screen")
	await title_click(ui.get_node("true button_options"))
	check(manager.currentScreen == "sub options","retail Options button still works")
	await title_click(panel.added_buttons[1])
	check(menu.opened and manager.currentScreen == "sub options","VR settings also open from retail Options")
	if menu.opened: toggle(&"menu_button")
	await title_click(manager.parent_suboptions.get_node("true button_exit sub options"))
	check(manager.currentScreen == "main" and not menu.opened,"original Back button returns from Options")
	toggle(&"menu_button")
	check(menu.opened,"left Menu opens VR settings on the title screen")
	if menu.opened: toggle(&"menu_button")
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod.prefs.save()

func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	get_tree().change_scene_to_file(mod.MAIN)
	while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != mod.MAIN:
		await get_tree().process_frame
	left = tracker(&"left_hand")
	right = tracker(&"right_hand")
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod._process(0)
	mod.focused = true
	mod.needs_anchor = false
	get_tree().paused = true
	toggle(&"menu_button")
	check(mod.pause_menu.opened and get_tree().paused and Engine.time_scale == 0, "left menu opens over an existing scene pause")
	select(0)
	check(not mod.pause_menu.opened and get_tree().paused, "resume restores the previous scene pause")
	get_tree().paused = false
	mod._process(0)
	mod.needs_anchor = false
	left.profile = "/interaction_profiles/oculus/touch_controller"
	toggle(&"menu_button")
	check(mod.pause_menu.opened,"Quest left Menu opens pause")
	toggle(&"primary_click")
	check(not mod.pause_menu.opened,"Quest left stick also toggles pause")
	left.profile = "/interaction_profiles/valve/index_controller"
	Engine.time_scale = .85
	var timer := get_tree().create_timer(.10)
	var before := timer.time_left
	toggle(&"menu_button")
	await get_tree().process_frame # The in-flight frame already owns its delta.
	before = timer.time_left
	for i in 30: await get_tree().process_frame
	print("PAUSE_QA clock ",before," -> ", timer.time_left," paused=",get_tree().paused," selected=",mod.world_pointer.active)
	check(mod.pause_menu.opened and get_tree().paused and is_equal_approx(timer.time_left,before) and not mod.world_pointer.active, "game and process-always timer freeze, world selection is suspended")
	mod.pause_menu.update(false)
	left.set_input(&"menu_button",true)
	mod.pause_menu.update(true)
	check(mod.pause_menu.opened, "held menu button after focus loss cannot close the panel")
	left.set_input(&"menu_button",false)
	await capture("paused")
	select(1)
	check(mod.prefs.values.full,"play style selects Full")
	select(1,-1)
	check(not mod.prefs.values.full,"play style returns to Pointer")
	select(2)
	check(mod.pause_menu.page == "Options", "right pointer opens Options")
	await capture("options")
	var volume := AudioServer.get_bus_volume_db(0)
	AudioServer.set_bus_volume_db(0,linear_to_db(.6))
	select(0,-1)
	check(absf(db_to_linear(AudioServer.get_bus_volume_db(0))-.5)<.001, "left volume arrow changes the master bus")
	select(0)
	check(absf(db_to_linear(AudioServer.get_bus_volume_db(0))-.6)<.001, "right volume arrow changes the master bus")
	AudioServer.set_bus_volume_db(0,volume)
	select(1)
	select(0)
	select(1)
	check(mod.prefs.values.height == 2 and mod.prefs.values.reach == 2, "seat adjustments via pointer")
	var desk: Transform3D = mod.view_station.desk
	var offset: Vector3 = desk.affine_inverse() * mod.prefs.seat(desk,mod.view_station.units).origin
	check(offset.y > 0 and offset.z < 0, "positive reach moves closer and height raises eye")
	await capture("seat")
	select(3)
	select(4)
	select(2)
	select(1)
	check(mod.prefs.values.turn_rate == 80, "smooth turning speed increases")
	await capture("movement")
	select(0)
	select(3)
	check(mod.prefs.values.turn == 1 and mod.prefs.values.fade, "snap and comfort cuts toggle")
	var head := mod.rig.get_node("Head") as XRCamera3D
	mod._turn(0,.01,head)
	mod._turn(1,.01,head)
	mod._turn(1,.01,head)
	check(is_equal_approx(mod.stick_yaw, -deg_to_rad(15)), "held stick snaps only once")
	mod._turn(0,.01,head)
	mod._turn(-1,.01,head)
	check(is_zero_approx(mod.stick_yaw), "neutral re-arms a snap")
	select(4)
	select(3)
	select(0,-1)
	check(is_equal_approx(mod.haptics.impacts,.9) and mod.haptics.actions == 1, "impact adjustment is independent")
	await capture("haptics")
	select(2)
	select(4)
	select(0)
	select(1,-1)
	select(2,-1)
	check(mod.prefs.values.text == 110 and not mod.prefs.values.beam and not mod.prefs.values.glow, "display toggles and text scaling")
	select(3)
	select(5)
	select(2,-1)
	select(3)
	await capture("controls")
	check(not mod.world_pointer.near_input.enabled_touch and mod.world_pointer.assist, "touch and assistance are independent")
	var fresh = mod.Preferences.new()
	fresh.restore()
	check(fresh.values == mod.prefs.values, "settings survive reload")
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod.prefs.save()
	mod._settings("")
	select(4)
	select(6)
	head.position = Vector3(1,.4,.1)
	head.basis = Basis(Vector3.UP,.23)
	select(3)
	check(mod.calibration.is_equal_approx(head.transform) and not mod.pause_menu.opened, "Recenter now aligns the current head and resumes")
	check(not get_tree().paused and is_equal_approx(Engine.time_scale,.85), "Resume restores native running state and prior speed")
	Engine.time_scale = 1.0
	toggle(&"primary_click")
	check(mod.pause_menu.opened, "Index-profile left stick click is a usable runtime-menu fallback")
	select(4)
	check(mod.pause_menu.page == "Main menu" and mod.pause_menu.opened,"leaving a run requires confirmation")
	select(1)
	for i in 150:
		await get_tree().process_frame
		if get_tree().current_scene != null and get_tree().current_scene.scene_file_path == mod.MENU: break
	for i in 5: await get_tree().process_frame
	check(get_tree().current_scene.scene_file_path == mod.MENU and not get_tree().paused, "Main menu uses the retail exit path")
	await title_options()
	get_tree().change_scene_to_file(mod.MAIN)
	while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != mod.MAIN: await get_tree().process_frame
	mod._process(0)
	mod.needs_anchor = false
	toggle(&"menu_button")
	check(mod.pause_menu.opened, "pause available after returning to the game")
	print("PAUSE_QA failures=", failures)
	if failures > 0: get_tree().quit(1)
	else:
		select(5)
		select(1) # The actual exit must return zero.
