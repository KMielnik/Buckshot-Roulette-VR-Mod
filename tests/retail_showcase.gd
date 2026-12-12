extends Node

# Test-only virtual tracking. The game and public mod are both loaded from the
# installed release. No test hooks or synthetic input are shipped to players.
var mod: Node
var tracks: Array[XRPositionalTracker] = []
var output := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
var live := false
var mouse := Vector2(480,270)
var extension := .29
var smoke := OS.get_environment("BUCKSHOT_VR_QA_SMOKE") == "1"
var head: XRCamera3D
var capture: SubViewport
var lens: Camera3D
var look := Vector2.ZERO
var shot := ""
var frame := 0
var units := 1.0
var failed := false
var timeline: FileAccess

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	set_process(false)
	call_deferred("_run")

func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	for side in [&"left_hand", &"right_hand"]:
		var t := XRPositionalTracker.new()
		t.type = XRServer.TRACKER_CONTROLLER
		t.name = side
		XRServer.add_tracker(t)
		tracks.append(t)
		pose(tracks.size()-1,Transform3D.IDENTITY)
	if OS.get_user_data_dir().ends_with("-desktop"):
		live = true
		set_process(true)
		print("DESKTOP_QA ready")
		return
	if output.is_empty(): return
	timeline = FileAccess.open(output.path_join("frames.csv"), FileAccess.WRITE)
	if not timeline:
		get_tree().quit(1)
		return
	await film()
	timeline.close()
	print("SHOW_QA failures=",int(failed))
	get_tree().quit(int(failed))

func pose(side: int, transform: Transform3D, grip := 0.0) -> void:
	var t := tracks[side]
	for name in [&"grip", &"aim"]:
		t.set_pose(name,transform,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	t.set_input(&"grip",grip)

func attach() -> void:
	mod._process(0)
	if not is_instance_valid(mod.rig): return
	get_viewport().use_xr = false
	mod.focused = true
	mod.needs_anchor = false
	mod.calibration = Transform3D.IDENTITY
	head = mod.rig.get_node("Head")
	head.transform = Transform3D.IDENTITY
	units = XRServer.world_scale
	look = Vector2.ZERO
	mod._process(0)

func point(side: int, tip: Vector3, direction: Vector3, grip := 0.0) -> void:
	var glove = mod.rig.get_node("RightGlove" if side else "LeftGlove")
	var ray := Transform3D(Basis.IDENTITY,tip * units)
	ray = ray.looking_at(ray.origin + direction, Vector3.UP)
	var transform: Transform3D = ray.rotated_local(Vector3.BACK,PI*.48 if side else -PI*.48) * glove.index_ray.affine_inverse()
	transform.origin /= units
	pose(side,transform,grip)

func latch(side: int, palm: Vector3, squeeze: float) -> void:
	# Put grip -Y along the fingers, with the back of each hand facing up.
	var y := Vector3(.14 if side else -.14,.3,1).normalized()
	var x := Vector3.UP.slide(y).normalized() * (1 if side else -1)
	var facing := Basis(x,y,x.cross(y))
	pose(side,Transform3D(facing,palm + y*.045),squeeze)

func _input(event: InputEvent) -> void:
	if not live or not event is InputEventMouseMotion: return
	if is_instance_valid(mod.menu_panel) and mod.menu_panel.sending_pointer_input: return
	if not smoke: mouse = event.position

func _process(delta: float) -> void:
	if not live or not get_tree().current_scene: return
	if not is_instance_valid(mod.rig) or mod.inspected_scene != get_tree().current_scene: attach()
	if not is_instance_valid(mod.rig): return
	if Input.is_key_pressed(KEY_F10): get_tree().quit()
	look.x += (float(Input.is_key_pressed(KEY_LEFT))-float(Input.is_key_pressed(KEY_RIGHT))) * 1.6 * delta
	look.y = clampf(look.y + (float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN))) * 1.4 * delta,-1.4,1.4)
	head.basis = Basis(Vector3.UP,look.x) * Basis(Vector3.RIGHT,look.y)
	extension = clampf(extension + (float(Input.is_key_pressed(KEY_X))-float(Input.is_key_pressed(KEY_Z))) * delta * .45,.2,.85)
	var ray: Vector3 = mod.rig.global_transform.basis.inverse() * head.project_ray_normal(mouse)
	var tip := head.basis * Vector3(.14,-.12,-.29).lerp(ray * extension,inverse_lerp(.29,.85,extension))
	point(1,tip,ray * 1.1 - tip,float(Input.is_key_pressed(KEY_G)))
	point(0,head.basis * Vector3(-.2,-.18,-.34),head.basis * Vector3.FORWARD)
	tracks[0].set_input(&"primary", Vector2(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))).limit_length())
	tracks[1].set_input(&"primary",Vector2(float(Input.is_key_pressed(KEY_E))-float(Input.is_key_pressed(KEY_Q)),0))
	tracks[0].set_input(&"menu_button",Input.is_key_pressed(KEY_P))
	tracks[1].set_input(&"trigger_click",Input.is_key_pressed(KEY_F))
	mod._process(delta)
	if smoke:
		frame += 1
		if frame == 160:
			var ok: bool = is_instance_valid(mod.menu_panel) and mod.menu_panel.dot.visible and mod.rig.get_node("Right").can_point() and head.is_current() and not get_viewport().use_xr
			print("DESKTOP_QA failures=",int(not ok))
			get_tree().quit(int(not ok))

func start(name: String) -> void:
	shot = name
	frame = 0
	print("SHOW_QA ",name)

func take(pitch: float, yaw: float, lean := Vector3.ZERO, fov := 77.) -> void:
	head.position = lean * units
	head.basis = Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT,deg_to_rad(pitch))
	mod._process(1./30.)
	lens.global_transform = head.global_transform
	lens.environment = head.environment
	lens.fov = fov * .79
	timeline.store_csv_line(PackedStringArray([shot,str(frame),str(Engine.get_process_frames())]))
	await RenderingServer.frame_post_draw
	var pic := capture.get_texture().get_image()
	if pic.save_jpg(output.path_join("%s-%03d.jpg" % [shot,frame]),.97) != OK: failed = true
	frame += 1
	await get_tree().process_frame

# Orient the stick independently of the gaze to walk a straight line while
# examining each hand and looking over the rail. All distances in metres.
func walk_to_table(view, smoker: Vector3) -> void:
	start("walk")
	for door in 2:
		var goal: Vector3 = view.centers[door] + units * view.forward_axes[door]
		for tick in 280:
			var back: Vector3 = view.station.origin - goal
			back.y = 0
			var heading := wrapf(atan2(back.x,back.z) - mod._yaw(view.station.basis),-PI,PI)
			var depth: float = view._depth(view.station.origin,door)/units
			if depth > (.05 if door == 0 else .60): break
			var d: float = view._depth(view.station.origin,0)/units
			var lift := smoothstep(.55,1.68,d) - smoothstep(4.05,5.4,d)
			var glance := smoothstep(4.13,5.64,d) - smoothstep(6.34,7.82,d)
			var offset: Vector3 = mod.rig.to_local(smoker)
			var look_at_man := wrapf(atan2(-offset.x,-offset.z)-heading,-PI,PI)
			var angle := glance * look_at_man + .045*sin(d*1.72)*lift
			var yaw := heading + angle
			var tilt := -29.0 + 14.0*lift + 21.0*glance + 2.0*sin(1.7*d)
			for side in 2:
				var mirror := 1.0 if side else -1.0
				var wave := d*17.0 + mirror*6.0
				var flex := .5 - .5*cos(wave*.155)
				var bob := .021*sin(wave*.25)
				var raised := lift * (.94+.06*mirror)
				var palm := Vector3(mirror*(.142+.012*cos(.13*wave)),-.33+.20*raised+bob,-.405-.081*raised+.03*flex)
				var direction := Vector3(-mirror*(.32+.14*sin(.16*wave)), -.57+1.6*raised, -1.)
				var y := -direction.rotated(Vector3.UP,heading).normalized()
				var dorsal := Vector3.UP.slide(y).normalized()
				var turn := .48 + .74*raised + .18*sin(wave*.096)
				var x := dorsal.rotated(y,mirror*turn) * mirror
				tracks[side].set_input(&"trigger",.14+flex*(.19+.57*lift))
				pose(side,Transform3D(Basis(x,y,x.cross(y)),palm.rotated(Vector3.UP,heading)),.13+flex*.79)
			var walking: bool = not view.activated[door] or view.opened[door]
			var stick := Vector2(sin(angle),cos(angle)) * .852
			tracks[0].set_input(&"primary",stick if walking and frame else Vector2.ZERO)
			await take(tilt,rad_to_deg(yaw),Vector3.ZERO,93-18*lift-23*glance)
		print("SHOW_QA door ",door," opened ",view.opened[door]," at ",frame)
	tracks[0].set_input(&"primary",Vector2.ZERO)
	for tracker in tracks: tracker.set_input(&"trigger",0.)
	if not view.opened[0] or not view.opened[1]: failed = true


func film() -> void:
	get_tree().change_scene_to_file(mod.MAIN)
	while not get_tree().current_scene or get_tree().current_scene.scene_file_path != mod.MAIN: await get_tree().process_frame
	attach()
	capture = SubViewport.new()
	capture.size = Vector2i(1920,1080)
	capture.world_3d = head.get_world_3d()
	capture.canvas_cull_mask = 0
	capture.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(capture)
	lens = Camera3D.new()
	lens.near = .03
	capture.add_child(lens)
	lens.make_current()
	if not OS.get_environment("BUCKSHOT_VR_FILM_ITEMS").is_empty():
		await film_items()
		return
	var view = mod.view_station
	var intro = view.interaction.intro
	var rounds = intro.roundManager
	var sign = view.interaction.sign
	var scene := get_tree().current_scene
	var handcuffs := scene.get_node("standalone managers/handcuff manager")
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod._settings("")
	while not intro.intbranch_bathroomdoor.interactionAllowed: await get_tree().process_frame
	var smoker_rig: Skeleton3D = scene.get_node("smoking dude/smoking dude_armature/Skeleton3D")
	var smoker: Vector3 = smoker_rig.to_global(smoker_rig.get_bone_global_pose(smoker_rig.find_bone("mixamorig_Head")).origin)
	await walk_to_table(view,smoker)
	if failed: return
	if not view.table_locked:
		view._release_timeline()
		view._lock_table()
		intro.blockout.HideClub()
		intro.PanFilter()
		rounds.animator_dealer.play("dealer return to table")
		rounds.animator_dealerHands.play("dealer hands on table")
	start("dealer")
	for i in 86:
		var t := i/85.
		point(1,Vector3(.15-.07*t,-.26+.12*t,-.48),Vector3(-.32,.08,-1),t)
		await take(-9+8*t, 2-3*t, Vector3(.025*sin(t*PI),0,-.18*t),72-14*t)
	if sign.origpos_shotgun == null: sign.SetupWaiver()
	sign.PickUpWaiver()
	for i in 95: await get_tree().process_frame
	await get_tree().physics_frame
	start("keys")
	var last := Vector3(.05,-.2,-.34)
	for letter in ["k","a","m","i","l"]:
		var key: Node
		for k in sign.intbranches:
			if k.signatureButton_letterAlias == letter: key = k
		var shape = key.get_parent().find_children("*","CollisionShape3D",true,false)[0]
		var hit: Dictionary = mod.world_pointer.near_input._ray(shape.global_position+Vector3.UP*units*.25,shape.global_position-Vector3.UP*units*.1)
		var dest: Vector3 = mod.rig.to_local(hit.get("position",shape.global_position))/units
		for i in 13:
			var t := i/12.
			var tip := last.lerp(dest,smoothstep(0,.68,t))
			tip.y += .085 - .10 * sin(PI * smoothstep(.44,1.,t))
			point(1,tip,Vector3(-.35,-.65,-1),.85)
			point(0,Vector3(-.24,-.25,-.42), Vector3(.18,-.6,-1))
			await take(-38, -10,Vector3(.035,.015,-.04),75)
		last = dest
	var nickname := ""
	for label in sign.letterArray: nickname += label.text
	print("SHOW_QA waiver ",nickname)
	if nickname.to_lower() != "kamil": failed = true
	for i in 12:
		point(1,(last+Vector3.UP*.085).lerp(Vector3(.29,-.25,-.28),i/11.),Vector3(-.25,-.38,-1),.85-.05*i)
		await take(-38, -10,Vector3(.035,.015,-.04),75)
	sign.GetInput("","enter")
	if sign.fullstring.to_lower() != "kamil": failed = true
	for i in 54:
		await take(-38,-10+10*smoothstep(0,35,i),Vector3(.035,.015,-.04),75)
	print("SHOW_QA signed ",rounds.playerData.playername)
	if rounds.playerData.playername.strip_edges().to_lower() != "kamil": failed = true
	sign.parent_separateWaiver.hide()
	sign.parent_signatureMachineMainParent.hide()
	sign.parent_waiver.hide()
	if sign.origpos_shotgun is Vector3: sign.parent_shotgun.position = sign.origpos_shotgun
	mod.world_pointer.set_active(false)
	for i in 60: await get_tree().process_frame
	rounds.playerCuffed = true
	await handcuffs.AttachHandCuffs()
	start("cuffs")
	for i in 75:
		if i == 18: handcuffs.RemoveAllCuffsRoutine()
		var t := i/74.
		point(1,Vector3(.12+.075*t,-.27+.11*t,-.43),Vector3(-.3,-.25,-1),1.-t)
		await take(-63+14*t, 22-14*t,Vector3(-.06,0,-.04),71)
	start("pause")
	head.transform = Transform3D.IDENTITY
	mod.pause_menu.show_pause()
	mod.pause_menu._activate(1)
	for i in 45:
		point(1,Vector3(.15,-.11,-.36), Vector3(.09,.27-.16*smoothstep(7,27,i),-1))
		tracks[1].set_input(&"trigger_click",false)
		await take(1,0,Vector3.ZERO,87)
	mod.pause_menu.close_pause()
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod.prefs.save()
	mod._settings("")
	await fresh_table()
	var brief = mod.view_station.interaction.brief
	mod.view_station.interaction.sign.parent_shotgun.hide()
	brief.ending.roundManager.animator_dealer.play("dealer return to table")
	start("delivery")
	brief.MainRoutine()
	while not brief.intbranch_L.interactionAllowed:
		if brief.anim_machine.current_animation == "move to table" and brief.anim_machine.current_animation_position >= 1.8:
			var t := smoothstep(1.8,4.0,brief.anim_machine.current_animation_position)
			latch(0,Vector3(-.115,-.27,-.245),.24)
			latch(1,Vector3(.115,-.27,-.245),.24)
			await take(-12-21*t,0,Vector3(0,0,.1),71+23*t)
		else:
			mod._process(1./30.)
			await get_tree().process_frame
	start("cash")
	await get_tree().physics_frame
	var targets: Array[Vector3] = []
	for branch in [brief.intbranch_L,brief.intbranch_R]:
		var body = branch.get_parent().find_children("*","StaticBody3D",false,false)[0]
		var shape = body.find_children("*","CollisionShape3D",false,false)[0]
		var at: Vector3 = shape.global_position
		var hit: Dictionary = mod.world_pointer.near_input._ray(at+Vector3.UP*units*.25,at-Vector3.UP*units*.08)
		var contact: Vector3 = hit.position if mod.world_pointer.near_input._branch(hit) == branch else at
		targets.append(mod.rig.to_local(contact)/units + Vector3.UP*.018)
	print("SHOW_QA locks ",targets)
	for i in 80:
		for side in 2:
			var t: int = i - side*16
			var rest := Vector3(.115 if side else -.115,-.27,-.245)
			var gain := smoothstep(0,12,t) - smoothstep(19,31,t)
			var lower := smoothstep(34,50,i)
			var position := rest.lerp(targets[side],gain) - Vector3.UP*(.28*lower-.065*sin(PI*gain))
			tracks[side].set_input(&"trigger",.25+.64*gain)
			latch(side,position,float(t >= 14 and t < 23))
		await take(-34+16*smoothstep(35,60,i),0,Vector3(0,0,.10),94-12*smoothstep(35,60,i))
	print("SHOW_QA grips ",brief.latchRaisedL,brief.latchRaisedR)
	if not brief.latchRaisedL or not brief.latchRaisedR or not mod.finale.active: failed = true
	for tracker in tracks: tracker.set_input(&"trigger",0.)
	await fresh_table()
	var effect = mod.player_impact
	var actor = effect.shooter
	await actor.death.dealerAI.GrabShotgun()
	for i in 34: await get_tree().process_frame
	actor.death.dealerAI.Shoot("player")
	start("impact")
	for i in 190:
		point(1,Vector3(.1,-.28,-.45),Vector3(-.25,-.45,-1))
		point(0,Vector3(-.1,-.28,-.45),Vector3(.25,-.45,-1))
		await take(-5,1,Vector3(0,0,-.18),59)
		if effect.blocker.visible: break
	print("SHOW_QA impact frames ",frame)
	if not effect.blocker.visible: failed = true
	for i in 420:
		if not effect.blocker.visible: break
		mod._process(1./30.)
		await get_tree().process_frame
	print("SHOW_QA revival ",effect.revival.current_animation)
	if effect.revival.current_animation != effect.REVIVE: failed = true
	start("revive")
	for i in 98:
		var t := i/97.
		await take(-39+29*t,0,Vector3.ZERO,88)
	await fresh_table()
	actor = mod.player_impact.shooter
	actor.death.dealerAI.sequenceArray_knownShell.assign([false,false,false])
	start("player")
	mod.view_station.interaction.InteractWith("shotgun")
	var burst := false
	for i in 152:
		if i == 31: mod.view_station.interaction.InteractWith("text dealer")
		var t := smoothstep(5,56,i)
		point(1,Vector3(.14,-.26-.10*t,-.35),Vector3(-.3,-.4,-1),.6)
		await take(-27+20*t,1,Vector3(0,0,-.08),80-16*t)
		burst = burst or mod.dealer_impact.visible
	print("SHOW_QA player impact ",burst)
	if not burst: failed = true
	capture.queue_free()
	await get_tree().process_frame
	mod._detach()


# Disjoint story beats use fresh scenes so timers from the waiver, ending and
# revival never leak into a later take.
func fresh_table() -> void:
	mod._detach()
	var old := get_tree().current_scene.get_instance_id()
	get_tree().change_scene_to_file(mod.MAIN)
	while not get_tree().current_scene or get_tree().current_scene.get_instance_id() == old:
		await get_tree().process_frame
	attach()
	capture.world_3d = head.get_world_3d()
	var effect = mod.player_impact
	while effect.blocker.visible: await get_tree().process_frame
	mod.view_station._lock_table()
	mod.view_station.interaction.intro.animator_camera.stop()
	mod.view_station.interaction.intro.blockout.HideClub()
	mod.view_station.interaction.intro.PanFilter()
	var actor = effect.shooter
	mod.view_station.interaction.sign.parent_waiver.hide()
	var signature = mod.view_station.interaction.sign
	if signature.origpos_shotgun is Vector3:
		signature.parent_shotgun.position = signature.origpos_shotgun
	actor.roundManager.health_player = 3
	actor.roundManager.health_opponent = 3
	actor.roundManager.animator_dealer.play("dealer return to table")
	actor.roundManager.animator_dealerHands.play("dealer hands on table")
	for i in 100: await get_tree().process_frame
	actor.shellSpawner.sequenceArray.assign(["live","blank","live"])


func hold_prop(side: int, at: Vector3, grip: float, wrist: Basis) -> void:
	var pivot := at - wrist * Vector3(-.037 if side else .037,-.036,-.006)
	pose(side,Transform3D(wrist,pivot),grip)


func film_items() -> void:
	var table := preload("res://mods-unpacked/Local-RetailQA/review_table.gd").new()
	add_child(table)
	var items := ["cigarettes","inverter","beer"]
	if OS.get_environment("BUCKSHOT_VR_FILM_ITEMS") == "pack": items = ["cigarettes"]
	for label in items:
		await table.enter(mod,true)
		mod.prefs.values.full = true
		mod.prefs.values.hints = false
		mod._settings("")
		mod.world_pointer.set_physics_process(false)
		attach()
		capture.world_3d = head.get_world_3d()
		await table.seat()
		await table.deal([label])
		for j in 35:
			mod._process(1./30.)
			await get_tree().process_frame
		var source: Node = table.spawned[label]
		var shape := source.get_parent().find_children("*","CollisionShape3D",true,false)[0] as CollisionShape3D
		var center: Vector3 = mod.rig.to_local(shape.global_position)/units + Vector3.UP*.09
		var full: Node = mod.world_pointer.full_input
		start(label)
		for i in 148:
			var lift := smoothstep(23,44,i)
			var reach := smoothstep(0,16,i)
			var offer := smoothstep(40,57,i)
			var turn := smoothstep(63,84,i)
			var draw := smoothstep(80,99,i)
			var sip := smoothstep(47,73,i) if label=="beer" else 0.
			var pack: bool = label=="cigarettes"
			var box := Vector3(.105,-.21,-.37) if pack else Vector3(.078,-.215,-.368)
			var right := Vector3(.20,-.26,-.32).lerp(center,reach).lerp(box,lift)
			right.y += .051*sin(PI*reach)+.024*sin(PI*lift)
			if pack: right = right.lerp(Vector3(.21,-.38,-.31),draw)
			right = right.lerp(Vector3(.04,-.11,-.19),sip)
			var left := Vector3(-.25,-.27+.02*sin(i*.062),-.32)
			if label!="beer": left = left.lerp(Vector3(.020,-.134,-.365) if pack else Vector3(-.046,-.192,-.355),offer)
			if pack: left = left.lerp(Vector3(-.112,-.169,-.324),smoothstep(63,75,i)).lerp(Vector3(-.076,-.12,-.17),draw)
			var wrist := Basis(Vector3.RIGHT,PI*.5)
			if label=="inverter": wrist = wrist.rotated(Vector3.BACK,turn*.98)
			hold_prop(0,left,float(label!="beer" and i>=60 and i<132),wrist)
			hold_prop(1,right,float(i>=18 and i<(93 if pack else 102)),Basis(Vector3.RIGHT,PI*.5+1.13*sip-(.45*lift if pack else 0.)))
			for tick in 3:
				mod._process(1./90.)
				mod.world_pointer._physics_process(1./90.)
			if i == 40 and full.kind != label: failed = true
			if pack and i == 74 and not full.pack.drawn: failed = true
			await take(-40+15*lift+12*sip+(6*draw if pack else 0.),-2+2*lift,Vector3.ZERO,78-11*lift+7*sip)
			if i in [40,74,99]: print("SHOW_QA ",label," ",i," held ",full.kind," inventory ",table.items.numberOfOccupiedGrids," drawn ",full.pack.drawn)
	capture.queue_free()
	mod._detach()
