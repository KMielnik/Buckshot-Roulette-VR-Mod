extends Node

# Separate private review mod. No QA flags, scenario logic or profile
# shortcuts are included in the public runtime.
const Table := preload("res://mods-unpacked/Local-RetailQA/review_table.gd")
const Picker := preload("res://mods-unpacked/Local-RetailQA/review_card.gd")
var mod: Node
var table := Table.new()
var menu: Picker
var active := ""
var changing := false
var shortcut_ready := false
var tour_ready := false
const Desktop := preload("res://mods-unpacked/Local-RetailQA/review_desktop.gd")
var sim := false
var trial := false
var desktop_test := false
var desktop: Desktop
var elapsed := 0.0
var released := false
var failed := 0
var seen_scene: Node
var output := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
var controllers: Array[XRPositionalTracker] = []

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	set_process(false)
	var profile := OS.get_user_data_dir().get_file()
	var qa := profile == "BuckshotVR-QA-xr-review"
	if (not qa and profile != "BuckshotVR-Private-Review-XR") or GlobalSteam.ONLINE or GlobalVariables.using_steam:
		push_error("Review requires its own offline profile")
		get_tree().quit(1)
		return
	var args := OS.get_cmdline_user_args()
	trial = qa or args.has("--review-check")
	desktop_test = args.has("--review-desktop-smoke")
	sim = trial or desktop_test or args.has("--review-desktop")
	if not qa: output = ""
	# This retail export leaves a nonzero process code on an implicit
	# window close. Report an intentional exit to the review launcher.
	if not trial and not desktop_test:
		get_tree().root.close_requested.connect(_window_closed)
	if sim and not trial:
		desktop = Desktop.new()
		add_child(desktop)
	add_child(table)
	call_deferred("_start")

func _window_closed() -> void:
	get_tree().quit(0)

func _start() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	mod.prefs.values.full = true
	mod.prefs.values.hints = true
	if sim:
		for side in [&"left_hand", &"right_hand"]:
			var t := XRPositionalTracker.new()
			t.type = XRServer.TRACKER_CONTROLLER
			t.name = side
			XRServer.add_tracker(t)
			controllers.append(t)
			var sign_x := -1. if side == &"left_hand" else 1.
			var rest := Transform3D(Basis(Vector3.UP,sign_x*.29) * Basis(Vector3.RIGHT,1.02),Vector3(sign_x*.235,-.325,-.315))
			for pose in [&"grip",&"aim"]:
				t.set_pose(pose,rest,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	elif not mod.is_processing():
		print("[Review] Connect the headset before launching review")
		get_tree().quit(2)
		return
	while not get_tree().current_scene: await get_tree().process_frame
	await _load("Stocked table")
	while not mod.focused or mod.needs_anchor: await get_tree().process_frame
	menu.picker()
	set_process(true)
	if trial: await _check_all()
	elif desktop_test: await _check_desktop()

func _inject_menu() -> void:
	# Keep the real title panel (and its VR Options signal) after Continue.
	# Right-stick click can still bring the review table back from there.
	if not is_instance_valid(mod.pause_menu) or mod.pause_menu.at_title:
		menu = null
		return
	if mod.pause_menu is Picker: return
	var old: Node = mod.pause_menu
	var exit_manager: Node = old.exit_manager
	old.close_pause()
	old.queue_free()
	menu = Picker.new()
	mod.rig.add_child(menu)
	menu.prefs = mod.prefs
	menu.mount(mod.rig,exit_manager)
	menu.recenter.connect(mod._recenter)
	menu.changed.connect(mod._settings)
	menu.tick.connect(mod.haptics.menu_tick)
	menu.selected.connect(_select)
	menu.last = active
	menu.loading = changing
	mod.pause_menu = menu

func _select(label: String) -> void:
	if changing: return
	changing = true
	_load.call_deferred(label)

func _load(label: String) -> void:
	changing = true
	active = label
	released = false
	shortcut_ready = false
	tour_ready = false
	if is_instance_valid(menu):
		menu.loading = true
		menu.close_pause()
	if is_instance_valid(mod.world_pointer): mod.world_pointer.set_active(false)
	if label in ["Lobby screen","Final defeat"]:
		var to: String = mod.HEAVEN if label == "Final defeat" else mod.MP_SCENES[0]
		if label == "Lobby screen":
			GlobalVariables.running_short_intro_in_lobby_scene = true
			if mod.lobby_filter == null: mod.lobby_filter = mod.ScreenMode.prepare_filter()
		var target := await table.warm(to)
		await table.leave()
		get_tree().change_scene_to_packed(target)
		while not get_tree().current_scene or get_tree().current_scene.scene_file_path != to:
			await get_tree().process_frame
		if sim:
			mod._process(0)
			mod.needs_anchor = false
			get_viewport().use_xr = false
	else:
		await table.enter(mod,sim)
		_inject_menu()
		if label == "Bathroom pills":
			var intro := table.manager.intro as Node
			while not intro.intbranch_bathroomdoor.interactionAllowed: await get_tree().process_frame
			intro.allowingPills = true
			intro.parent_pills.visible = true
			intro.intbranch_pillbottle.interactionAllowed = true
			intro.anim_pillflicker.play("flicker pill")
		elif label != "Bathroom walk":
			await table.seat()
			if label in ["Player hit","Cuffs and release"]:
				# Passive demonstrations own this short sequence. Keep the
				# picker and pause available, without leaving a stale world hit.
				table.manager.cursor.SetCursor(false,false)
			match label:
				"Stocked table":
					await table.deal(table.TABLE)
				"Target choice","Dealer hit","Blank turn":
					if label == "Blank turn":
						table.actor.shellSpawner.sequenceArray.assign(["blank","live","blank","live"])
					await table.deal([])
					if label == "Dealer hit": table.manager.cursor.SetCursor(false,false)
				"Draw and place":
					await table.distribution()
				"Cuffs and release":
					table.rounds.playerCuffed = true
					await table.rounds.handcuffs.AttachHandCuffs()
				"Player hit":
					table.actor.death.dealerAI.GrabShotgun()
				"Car and score": await table.car()
				"Double or Nothing":
					table.actor.ShotgunCollider(false)
					table.manager.sign.parent_shotgun.hide()
					table.manager.cursor.SetCursor(false,false)
					table.rounds.BeginScoreLerp()
				"Cash case":
					table.manager.sign.parent_shotgun.hide()
					table.manager.brief.MainRoutine()
				"Sign the waiver":
					var sign = table.manager.sign
					if not sign.origpos_shotgun is Vector3: sign.SetupWaiver()
					sign.PickUpWaiver()
				_:
					await table.deal([label.to_lower()])
			if sim: mod._process(1.0/90)
	await get_tree().process_frame
	seen_scene = get_tree().current_scene
	elapsed = 0.0
	if is_instance_valid(menu):
		menu.loading = false
		menu.last = active
	if desktop: desktop.reset()
	changing = false
	print("[Review] ready ",active)

func _process(delta: float) -> void:
	if changing: return
	if sim and mod.inspected_scene != get_tree().current_scene:
		mod._process(0.0)
		mod.needs_anchor = false
		get_viewport().use_xr = false
	if not is_instance_valid(mod.rig): return
	if mod.inspected_scene != seen_scene:
		seen_scene = mod.inspected_scene
		_inject_menu()
	if desktop: desktop.update(mod, controllers, delta)
	if sim: mod._process(delta)
	var left: XRController3D = mod.rig.get_node("LeftGlove")
	var right: XRController3D = mod.rig.get_node("RightGlove")
	var advance := left.is_button_pressed(&"ax_button") or (desktop != null and Input.is_key_pressed(KEY_N))
	var repeat := left.is_button_pressed(&"by_button") or (desktop != null and Input.is_key_pressed(KEY_B))
	if not mod.focused or mod.needs_anchor or not left.get_has_tracking_data():
		tour_ready = false
	elif not advance and not repeat:
		tour_ready = true
	elif tour_ready:
		tour_ready = false
		if advance != repeat:
			var index := Picker.TOUR.find(active)
			_select(active if repeat else Picker.TOUR[(index+1) % Picker.TOUR.size()])
			return
	var outside := not is_instance_valid(mod.pause_menu)
	var device := XRServer.get_tracker(&"left_hand")
	var fallback := device != null and device.profile.contains("index_controller") and left.is_button_pressed(&"primary_click")
	var in_lobby: bool = is_instance_valid(mod.menu_panel) and mod.menu_panel.has_method("update_screen")
	var press := (not in_lobby and right.is_button_pressed(&"primary_click")) or (outside and (left.is_button_pressed(&"menu_button") or fallback))
	if desktop and Input.is_key_pressed(KEY_R): press = true
	if not mod.focused or mod.needs_anchor or not right.get_has_tracking_data():
		shortcut_ready = false
	elif not press:
		shortcut_ready = true
	elif shortcut_ready:
		shortcut_ready = false
		if not outside and is_instance_valid(menu) and menu == mod.pause_menu:
			if not menu.opened or menu.section.is_empty(): menu.picker()
			else: menu.close_pause()
		else: _home()
	if get_tree().paused or changing or not is_instance_valid(mod.view_station): return
	if not is_instance_valid(table.manager) or table.manager != mod.view_station.interaction: return
	elapsed += delta
	if active == "Cuffs and release" and elapsed >= 8.0 and not released:
		released = true
		table.rounds.handcuffs.RemoveAllCuffsRoutine()
	if active == "Player hit" and elapsed >= 2.2 and not released:
		released = true
		table.actor.death.dealerAI.Shoot("player")
	if active == "Dealer hit" and elapsed >= 1.65 and not released:
		released = true
		table.manager.InteractWith("shotgun")
		var current := table.manager
		await get_tree().create_timer(.95,false).timeout
		if is_instance_valid(current) and active == "Dealer hit": current.InteractWith("text dealer")

func _home() -> void:
	await _load("Stocked table")
	if is_instance_valid(menu): menu.picker()

func _check(ok: bool, label: String) -> void:
	if not ok: failed += 1
	print("REVIEW_QA ","PASS " if ok else "FAIL ",label)

func _press(label: String) -> void:
	var row := menu.keys.find(label)
	if row < 0:
		_check(false,"missing " + label)
		return
	var pose: Transform3D = menu.global_transform.orthonormalized()
	pose.origin = menu.to_global(Vector3(0,menu.row_y(row),.3))
	var glove := mod.rig.get_node("RightGlove") as XRController3D
	for t in [false,true,false]:
		glove.global_transform = pose * glove.get("index_ray").affine_inverse()
		controllers[1].set_input(&"trigger_click",t)
		menu.update(true)

func _view(label: String) -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless": return
	for i in 2: await RenderingServer.frame_post_draw
	menu.surface.get_texture().get_image().save_png(output.path_join(label+".png"))

func _key(code: Key) -> void:
	for pressed in [true,false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)
		for i in 4: await get_tree().process_frame

func _check_desktop() -> void:
	for i in 12: await get_tree().process_frame
	_check(menu.opened and menu.visible and menu.section == "Quick review","desktop review opens at the live picker")
	var eye := mod.rig.get_node("Head") as XRCamera3D
	var row := menu.keys.find("Try an item")
	desktop.mouse = eye.unproject_position(menu.to_global(Vector3(0,menu.row_y(row),0)))
	for i in 6: await get_tree().process_frame
	_check(menu.hovered == row,"desktop ray reaches the intended row")
	await _key(KEY_F)
	_check(menu.section == "Try an item","desktop click activates menu")
	if menu.section == "Try an item":
		row = menu.keys.find("Beer")
		desktop.mouse = eye.unproject_position(menu.to_global(Vector3(0,menu.row_y(row),0)))
		for i in 6: await get_tree().process_frame
		await _key(KEY_F)
		while changing: await get_tree().process_frame
		_check(active == "Beer" and table.spawned.has("beer") and not menu.opened,"desktop opens the item scene")
		await _key(KEY_R)
		_check(menu.opened and menu.section == "Quick review","desktop can return to the picker")
		await _key(KEY_N)
		while changing: await get_tree().process_frame
		_check(active == "Magnifying glass" and table.spawned.has("magnifying glass"), "desktop next advances while paused")
		var before := table.manager.get_instance_id()
		await _key(KEY_B)
		while changing: await get_tree().process_frame
		_check(active == "Magnifying glass" and table.manager.get_instance_id() != before, "desktop replay rebuilds the scene")
	menu.close_pause()
	await table.leave()
	print("REVIEW_QA failures=",failed)
	get_tree().quit(failed)

func _check_all() -> void:
	for i in 3: await get_tree().process_frame
	_check(menu.opened and menu.section == "Quick review" and menu.visible and not mod.comfort.visible,"boots directly to visible picker")
	_check(not GlobalSteam.ONLINE and not GlobalVariables.using_steam and mod.prefs.values.full and mod.prefs.values.hints,"offline and Full with guidance")
	_check(table.manager.intro.intbranch_bathroomdoor.interactionAllowed == false and table.rounds.playerData.seenHint,"late bathroom prompt retired")
	await _view("home")
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(output.path_join("picker-room.png"))
	var labels := {}
	for section in Picker.SECTIONS.values():
		for label in section:
			if label in Picker.TOUR: labels[label] = true
	_check(labels.size() == Picker.TOUR.size() and labels.size() == 24,"every tour stop has a picker entry")
	controllers[0].set_input(&"ax_button",true)
	await get_tree().process_frame
	await get_tree().process_frame
	while changing: await get_tree().process_frame
	for i in 12: await get_tree().process_frame
	_check(active == "Beer" and table.spawned.has("beer") and not changing, "X advances once, even held across the load")
	controllers[0].set_input(&"ax_button",false)
	for i in 3: await get_tree().process_frame
	var old_table := table.manager.get_instance_id()
	controllers[0].set_input(&"by_button",true)
	for i in 2: await get_tree().process_frame
	while changing: await get_tree().process_frame
	_check(active == "Beer" and table.manager.get_instance_id() != old_table and table.spawned.has("beer"), "Y replays the same item on a fresh table")
	controllers[0].set_input(&"by_button",false)
	for label in Picker.TOUR.slice(1,9):
		menu.picker()
		_press("Try an item")
		if not menu.keys.has(label): _press("More items")
		_press(label)
		while changing: await get_tree().process_frame
		var branch: Node = table.spawned.get(label.to_lower())
		_check(active == label and is_instance_valid(branch) and branch.itemGridIndex == 6 and
				table.items.numberOfOccupiedGrids == 1 and mod.world_pointer.full_input._eligible(branch),
				"picker offers a reachable " + label)
	menu.picker()
	_press("Try an item")
	await _view("items")
	_press("More items")
	_press("Adrenaline")
	while changing: await get_tree().process_frame
	_check(table.spawned.has("adrenaline") and not menu.opened,"pointer opens individual item")
	_check(table.items.numberOfItemsGrabbed_enemy == 2 and table.spawned.adrenaline.itemGridIndex == 6,"adrenaline has a reachable slot and two items to choose from")
	controllers[1].set_input(&"primary_click",false)
	await get_tree().process_frame
	controllers[1].set_input(&"primary_click",true)
	for i in 2: await get_tree().process_frame
	controllers[1].set_input(&"primary_click",false)
	_check(menu.opened and menu.section == "Quick review","thumbstick shortcut opens picker")
	_press("Table moments")
	await _view("moments")
	_press("Cuffs and release")
	while changing: await get_tree().process_frame
	for i in 30: await get_tree().process_frame
	_check(mod.cuffs.is_bound() and not table.manager.cursor.cursor_visible,"cuffs scenario holds both wrists and blocks table input")
	for i in 870: await get_tree().process_frame
	_check(not mod.cuffs.is_bound(),"review automatically releases both hands")
	var first_environment: Environment = table.manager.brief.ending.pp.environment
	var brightness := first_environment.adjustment_brightness
	for label in ["Stocked table","Target choice","Blank turn","Draw and place","Sign the waiver","Cash case","Car and score","Bathroom walk","Bathroom pills","Double or Nothing","Dealer hit","Player hit","Final defeat","Lobby screen"]:
		await _load(label)
		var frames := 60
		match label:
			"Car and score": frames = 115
			"Double or Nothing": frames = 655
			"Cash case": frames = 820
			"Sign the waiver": frames = 300
			"Player hit","Dealer hit": frames = 620
			"Lobby screen": frames = 300
		for i in frames: await get_tree().process_frame
		var ok := true
		match label:
			"Double or Nothing":
				ok = table.rounds.intbranch_yes.interactionAllowed and table.rounds.intbranch_no.interactionAllowed
				await _choice([table.rounds.intbranch_yes,table.rounds.intbranch_no],"double")
				await _choose(1,false)
				_check(not table.rounds.intbranch_no.interactionAllowed and table.rounds.anim_no.assigned_animation == "press","score choice routed to native no key")
			"Bathroom pills":
				var intro: Node = table.manager.intro
				ok = intro.parent_pills.visible and intro.intbranch_pillbottle.interactionAllowed
				await _choice([intro.intbranch_pillbottle],"bottle")
				intro.Interaction_PillBottle()
				for frame in 360: await get_tree().process_frame
				await _choice([intro.intbranch_pillyes,intro.intbranch_pillno],"pill")
				await _choose(1,true)
				_check(not intro.intbranch_pillno.interactionAllowed and intro.animator_pillchoice.assigned_animation == "hide","bathroom poke routed to native no key")
			"Cash case":
				ok = table.manager.brief.intbranch_L.interactionAllowed and mod.finale.delivered
				if ok: await _both_latches()
			"Sign the waiver": ok = table.manager.sign.intbranches[0].interactionAllowed
			"Stocked table":
				ok = table.spawned.size()==8 and not mod.comfort.visible and mod.reveal_remaining <= 0
				if not output.is_empty() and DisplayServer.get_name() != "headless":
					var eye := mod.rig.get_node("Head") as XRCamera3D
					eye.rotation_degrees.x = -23
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(output.path_join("open-table.png"))
					eye.rotation_degrees.x = 0
			"Target choice","Blank turn": ok = table.actor.collider_shotgun.collision_layer == 1
			"Draw and place": ok = table.items.interaction_intake.interactionAllowed
			"Car and score":
				ok = mod.finale.in_car() and mod.finale.panel.visible and mod.finale.ending.waitingForInput
				_check(mod.finale.ending.label_array[0].get_child(2).text == "6", "score uses the native panel")
				if ok and OS.get_user_data_dir().get_file() == "BuckshotVR-QA-xr-review":
					await _return_to_picker()
			"Bathroom walk":
				ok = not mod.view_station.table_locked
				var next: Environment = table.manager.brief.ending.pp.environment
				_check(next != first_environment and is_equal_approx(next.adjustment_brightness,brightness),"new room restores lighting after car")
				_check(not table.rounds.playerData.hasSignedWaiver and table.rounds.playerData.stat_shotsFired == 0,"walk resets story and stats")
			"Player hit": ok = released and table.rounds.health_player < 3
			"Dealer hit": ok = released and table.rounds.health_opponent < 3
			"Final defeat": ok = is_instance_valid(mod.afterlife)
			"Lobby screen": ok = is_instance_valid(mod.menu_panel) and mod.menu_panel.has_method("update_screen")
		_check(ok,label)
	await _home()
	_check(menu.opened and table.spawned.size()==8,"returns to fresh table after lobby")
	menu.close_pause()
	await table.leave()
	print("REVIEW_QA failures=",failed)
	get_tree().quit(failed)


func _return_to_picker() -> void:
	controllers[1].set_input(&"trigger_click",true)
	for i in 1450:
		await get_tree().process_frame
		if is_instance_valid(mod.pause_menu) and mod.pause_menu.at_title: break
	controllers[1].set_input(&"trigger_click",false)
	for i in 12: await get_tree().process_frame
	var title: bool = is_instance_valid(mod.pause_menu) and mod.pause_menu.at_title and not is_instance_valid(menu)
	_check(title,"Continue retains the real title VR options in private review")
	if not title: return
	controllers[1].set_input(&"primary_click",true)
	for i in 4: await get_tree().process_frame
	controllers[1].set_input(&"primary_click",false)
	for i in 900:
		if not changing: break
		await get_tree().process_frame
	_check(is_instance_valid(menu) and menu.opened and menu.section == "Quick review" and active == "Stocked table","right stick returns from the title to a working scenario picker")

func _both_latches() -> void:
	var brief: Node = table.manager.brief
	var touch: Node = mod.world_pointer.near_input
	var units := XRServer.world_scale
	var saved := []
	var pulses := []
	var heard := func(hand, kind, _amp, _length):
		if kind == &"case": pulses.append(hand)
	mod.haptics.pulse_requested.connect(heard)
	for side in 2:
		var branch: Node = [brief.intbranch_L,brief.intbranch_R][side]
		var shape := branch.get_parent().find_children("*","CollisionShape3D",true,false)[0] as CollisionShape3D
		var point := shape.global_position
		var hit: Dictionary = touch._ray(point + Vector3.UP*.25*units, point - Vector3.UP*.08*units)
		if touch._branch(hit) == branch: point = hit.position
		var pose := Transform3D(Basis.IDENTITY, mod.rig.to_local(point + Vector3.UP*.063*units)/units)
		saved.append(controllers[side].get_pose(&"grip").transform)
		controllers[side].set_pose(&"grip", pose, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	for grip in [0.,1.]:
		for t in controllers: t.set_input(&"grip",grip)
		for i in 6: await get_tree().process_frame
	_check(brief.latchRaisedL and brief.latchRaisedR, "simultaneous grips open both latches")
	for side in 2:
		controllers[side].set_input(&"grip",0.)
		controllers[side].set_pose(&"grip", saved[side], Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	for i in 52: await get_tree().process_frame
	_check(mod.finale.opened_lid and mod.finale.active and pulses.size() == 2, "one automatic lid opening with feedback on both hands")
	mod.haptics.pulse_requested.disconnect(heard)

func _choice(branches: Array, tag: String) -> void:
	var eye := mod.rig.get_node("Head") as XRCamera3D
	var point := Vector3.ZERO
	for branch in branches:
		var shape: CollisionShape3D = branch.get_parent().find_children("*","CollisionShape3D",true,false)[0]
		point += shape.global_position
		if tag == "bottle": continue
		var panel: Node = mod.world_pointer.choices
		_check(panel.visible and not panel._hit(branch).is_empty(), "visible panel maps " + branch.interactionAlias)
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		if tag == "bottle": eye.look_at(point/branches.size())
		else: eye.look_at(mod.world_pointer.choices.global_position)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(output.path_join(tag+".png"))
		eye.basis = Basis.IDENTITY

func _choose(index: int, direct: bool) -> void:
	var panel: Node = mod.world_pointer.choices
	if not is_instance_valid(panel) or not panel.visible: return
	var side := 0 if direct else 1
	var glove: Node = mod.rig.get_node("RightGlove" if side else "LeftGlove")
	var at: Vector3 = panel.button_center(index)
	var count := 0
	if direct:
		# Pause with an index resting on the button. Slight drift on
		# resume must not spend that choice without a deliberate new poke.
		menu.show_pause()
		for i in 3: await get_tree().process_frame
		_check(not panel.visible,"pause hides native choices")
		menu.close_pause()
		var near: Transform3D = panel.global_transform.orthonormalized()
		for z in [.010,.001,.010,-.004]:
			near.origin = panel.to_global(at+Vector3.BACK*z)
			var test: Transform3D = mod.rig.global_transform.affine_inverse() * near * glove.index_ray.affine_inverse()
			test.origin /= XRServer.world_scale
			controllers[side].set_pose(&"grip",test,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
			for i in 3: await get_tree().process_frame
		_check(panel.visible and not panel.poke_armed[side],"resting finger jitter after resume does not answer")
	for z in [.085,.051,-.005]:
		var frame: Transform3D = panel.global_transform.orthonormalized()
		frame.origin = panel.to_global(at+Vector3.BACK*(z if direct else .29))
		var pose: Transform3D = mod.rig.global_transform.affine_inverse() * frame * glove.index_ray.affine_inverse()
		pose.origin /= XRServer.world_scale
		controllers[side].set_pose(&"grip",pose,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		controllers[side].set_input(&"trigger_click",not direct and z < 0)
		for i in 4: await get_tree().process_frame
		if not panel.visible: count += 1
	controllers[side].set_input(&"trigger_click",false)
	_check(count == 1, "one deliberate " + ("poke" if direct else "pointer press") + " resolves the prompt")
