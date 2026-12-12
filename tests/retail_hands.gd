extends Node

const Table := preload("res://mods-unpacked/Local-RetailQA/review_table.gd")
const DT := 1.0 / 90.0
var mod: Node
var table := Table.new()
var failures := 0
var units := 1.0
var rig: XROrigin3D
var output := OS.get_environment("BUCKSHOT_VR_QA_CAPTURE_DIR")
var tracks: Array[XRPositionalTracker] = []
var pointer: Node
var full: Node
var actions := []
var camera: Camera3D
var preview: SubViewport
var pulses := []

func _ready() -> void:
	add_child(table)
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok: failures += 1
	print("HANDS_QA ","PASS " if ok else "FAIL ",label)

func simulate(count := 1) -> void:
	for i in count:
		mod._process(DT)
		pointer._physics_process(DT)

func pose(side: int, grip: Transform3D, squeeze: float, trigger := false) -> void:
	var t := tracks[side]
	for action in [&"grip", &"aim"]:
		t.set_pose(action,grip,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	t.set_input(&"grip",squeeze)
	t.set_input(&"trigger_click",trigger)
	t.set_input(&"trigger",1.0 if trigger else 0.0)

func palm(side: int, at: Vector3, squeeze := 1.0, orientation := Basis(Vector3.RIGHT, PI/2), trigger := false) -> void:
	var centre := Vector3(-.037 if side else .037,-.036,-.006)
	pose(side,Transform3D(orientation,at - orientation*centre),squeeze,trigger)

func ray(side: int, at: Vector3, squeeze: float, trigger := false, point := Vector3.ZERO) -> void:
	var tip := Vector3(.20 if side else -.20,-.26,-.37) if point == Vector3.ZERO else point
	var aim := Transform3D(Basis.IDENTITY,tip * units)
	aim = aim.looking_at(at * units)
	var grip: Transform3D = aim.rotated_local(Vector3.BACK,PI*.48 if side else -PI*.48) * full.hands[side].index_ray.affine_inverse()
	grip.origin /= units
	pose(side,grip,squeeze,trigger)

func _take(name_text: String, tilt := -29.0, yaw := 0.0, fov := 78.0) -> void:
	if not preview: return
	camera.global_transform = rig.global_transform * Transform3D(Basis.from_euler(Vector3(deg_to_rad(tilt),deg_to_rad(yaw),0)),Vector3.ZERO)
	camera.fov = fov
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	preview.get_texture().get_image().save_png(output.path_join(name_text+".png"))

func fresh(names: Array) -> void:
	await table.enter(mod,true)
	mod.prefs.values = mod.prefs.DEFAULTS.duplicate()
	mod.prefs.values.full = true
	mod._settings("")
	pointer = mod.world_pointer
	pointer.set_physics_process(false)
	full = pointer.full_input
	rig = mod.rig
	units = XRServer.world_scale
	actions.clear()
	pulses.clear()
	pointer.near_selected.connect(func(side,alias,item,grid): actions.append([side,alias,item,grid]))
	pointer.selected.connect(func(alias,item,grid): actions.append([-1,alias,item,grid]))
	mod.haptics.pulse_requested.connect(func(side,kind,_amp,_length): pulses.append([side,kind]))
	if preview: preview.world_3d = rig.get_world_3d()
	await table.seat()
	await table.deal(names)
	palm(0,Vector3(-.3,-.4,-.17),0.)
	palm(1,Vector3(.3,-.4,-.17),0.)
	simulate(3)

func center(branch: Node) -> Vector3:
	var shape: CollisionShape3D = branch.get_parent().find_children("*","CollisionShape3D",true,false)[0]
	return rig.to_local(shape.global_position)/units

func gun() -> Node:
	for n in table.actor.collider_shotgun.get_parent().get_children():
		if n.get("interactionAlias") == "shotgun": return n
	return null

func grab(label: String, side: int, direct := false) -> void:
	var branch: Node = gun() if label == "shotgun" else table.spawned[label]
	var at := center(branch)
	if not direct:
		var physical: Dictionary = full.touch._ray(rig.to_global((at + Vector3.UP*.43)*units),rig.to_global(at*units))
		if full.touch._branch(physical) == branch:
			at = rig.to_local(physical.position)/units - Vector3.UP*.012
	for squeeze in [0.,1.]:
		if direct:
			palm(side,at + Vector3.UP*.09,squeeze)
		else:
			ray(side,at,squeeze)
		simulate()
	if full.side_held != side or full.kind != label:
		var test_ray: Transform3D = full.hands[side].global_transform * full.hands[side].index_ray
		var test_hit: Dictionary = full.touch._ray(test_ray.origin, test_ray.origin-test_ray.basis.z*units*2.)
		if test_hit: print("HANDS_QA blocker ",test_hit.collider.get_path()," hit ",rig.to_local(test_hit.position)/units)
		print("HANDS_QA miss ",label," target=",at," allowed=",branch.interactionAllowed," invalid=",branch.interactionInvalid," side=",full.side_held," kind=",full.kind," cursor=",table.manager.cursor.cursor_visible," active=",pointer.active," hit=",full._find(side,full._palm(side)))
	check(full.side_held == side and full.kind == label, ("contact" if direct else "distance") + " grip " + label)
	palm(side,Vector3(.135 if side else -.135,-.265,-.43))
	simulate(22)

func put_back(side: int) -> void:
	palm(side,Vector3(.20 if side else -.20,-.26,-.38),0.)
	simulate(22)

func reach_hints() -> void:
	var a := center(table.spawned["beer"])
	var b := center(table.spawned["magnifying glass"])
	ray(0,a,0)
	ray(1,b,0,false,Vector3(.1,-.12,-.22))
	simulate(3)
	if not full.guide.other_ring.visible or not full.guide.left_beam.visible:
		print("HANDS_QA blocker ",full.hover_names," ",full.hover_at," direct ",full.direct," ",full.guide.detail.text)
	check(full.guide.visible and full.guide.other_ring.visible and full.guide.left_beam.visible,"distinct targets show both hover marks and an offhand beam")
	ray(0,a,.39)
	simulate(3)
	check(full.hint_side == 0 and full.guide.detail.text == "HOLD LEFT GRIP" and full.guide.title.text == "BEER", "partial left squeeze selects the corresponding help without taking")
	mod.prefs.values.text = 140
	mod._settings("text")
	simulate(2)
	check(is_equal_approx(full.guide.scale.x,1.4) and full.guide.glow.global_position.distance_to(full.hover_at[0]) < .001, "text scale does not move the grip marker")
	await _take("left-hint",-28)
	ray(1,a,0)
	simulate(2)
	check(not full.guide.other_ring.visible and full.guide.detail.text == "HOLD EITHER GRIP","one object has one marker when both hands point")
	mod.prefs.values.beam = false
	simulate(2)
	check(not full.guide.left_beam.is_visible_in_tree() and not rig.get_node("Right/Direction").visible,"beam option also turns off the left helper")
	mod.prefs.values.hints = false
	simulate()
	check(not full.guide.visible,"quiet mode hides grip cues")
	mod.prefs.values.beam = true
	mod.prefs.values.hints = true
	mod.prefs.values.text = 100
	mod._settings("text")
	palm(0,Vector3(-.3,-.4,-.17),0.)
	palm(1,Vector3(.3,-.4,-.17),0.)
	simulate(2)
	check(actions.is_empty() and full.side_held == -1,"hover alternatives are read only")

func exchange() -> void:
	grab("beer",1)
	palm(0,Vector3(-.25,-.27,-.43),1.)
	simulate()
	palm(0,Vector3(.033,-.27,-.43),1.)
	simulate()
	check(not full.passing,"already-squeezed hand cannot take an item")
	palm(0,Vector3(.033,-.27,-.43),0.)
	simulate(18)
	check(full.guide.detail.text.contains("PASS") and not full.passing, "bringing the free hand close explains the pass")
	for squeeze in [0.,1.]:
		palm(0,Vector3(.033,-.27,-.43),squeeze)
		simulate()
	check(full.passing and full.side_held == 1, "both grips steady before passing")
	await _take("both",-25)
	palm(1,Vector3(.135,-.265,-.43),0.)
	simulate(16)
	check(full.side_held == 0 and not full.passing and full.hands[1].hold_curl < 0 and full.hands[0].hold_curl > 0, "release hands the preview to the left")
	palm(0,Vector3(-.15,-.27,-.43))
	simulate(12)
	check(full.prop.contact.distance_to(full._palm(0)) < .01 * units and actions.is_empty(), "handed-off object remains reversible")
	var landing: AudioStream = full.set_down
	put_back(0)
	check(landing != null and full.pickup.stream == landing and full.set_down == null and full.pickup.bus == table.manager.itemInteraction.speaker_pickup.bus, "setting the can down plays its original cue on the native bus")
	check(full.prop.masks.is_empty() and table.items.numberOfOccupiedGrids == 8, "return after passing preserves the grid")

func examine_interrupts() -> void:
	grab("beer",1)
	var before_frame: Vector3 = full.prop.global_position
	var elapsed: float = full.rules.elapsed
	palm(1,Vector3(.24,-.24,-.41))
	mod._process(DT)
	check(full.prop.global_position.distance_to(before_frame) > .05 * units and is_equal_approx(elapsed,full.rules.elapsed) and actions.is_empty(), "render-only frames follow the hand without advancing the action")
	var body: Node = full.held_body
	var before: Dictionary = full.prop.masks.duplicate()
	mod.pause_menu.show_pause()
	simulate()
	check(full.side_held == -1 and full.prop.masks.is_empty() and not full.guide.visible, "pause drops the preview immediately")
	var restored := true
	for source in before: restored = restored and instance_from_id(source).layers == before[source]
	check(restored, "pause restores every retail render layer")
	mod.pause_menu.close_pause()
	simulate(8)
	check(full.side_held == -1 and actions.is_empty(), "held grip after pause does not take another item")
	grab("beer",1)
	mod._set_focus(false)
	mod._set_focus(true)
	simulate(2)
	check(full.side_held == -1 and actions.is_empty(), "focus loss cancels without spending")
	grab("beer",0)
	tracks[0].invalidate_pose(&"grip")
	simulate(2)
	check(full.side_held == -1 and actions.is_empty(), "tracking loss cancels without spending")
	ray(0,center(table.spawned["beer"]),1.0,true)
	simulate(24)
	check(full.side_held == -1 and actions.is_empty() and not full.armed[0],"returning with a held grip and trigger needs a new grip edge")
	palm(0,Vector3(-.2,-.25,-.3),0.)
	grab("beer",1)
	table.spawned["beer"].interactionInvalid = true
	simulate()
	check(full.side_held == -1 and actions.is_empty(), "native invalidation wins during a grab")
	table.spawned["beer"].interactionInvalid = false
	grab("beer",0)
	body.collision_layer = 0
	simulate()
	check(full.side_held == -1 and actions.is_empty(), "disabled collider cancels")
	body.collision_layer = 1
	grab("beer",0)
	mod.prefs.values.full = false
	simulate()
	check(full.side_held == -1 and full.prop.masks.is_empty(), "Pointer mode cannot retain a prop")
	put_back(0)
	mod.prefs.values.full = true

func distribution() -> void:
	await fresh([])
	table.manager.itemInteraction.DisablePermissions()
	await table.distribution()
	var intake: Node = table.items.interaction_intake
	var pos := center(intake)
	for squeeze in [0.,1.]:
		ray(1,pos,squeeze)
		simulate()
	check(full.dealing and actions.size() == 1, "grip starts exactly one native item draw")
	for i in 35:
		await get_tree().process_frame
		simulate()
	var branch: Node = table.items.gridParentArray[3].get_child(0)
	var loc := center(branch)
	ray(1,loc,1.)
	simulate(3)
	check(full.slot == branch, "held draw can target an empty slot")
	await _take("placing",-43)
	ray(1,loc,0.)
	simulate()
	check(table.items.gridOccupiedArray[3] and table.items.numberOfOccupiedGrids == 1, "release places the dealt item in the chosen slot")
	for i in 54:
		await get_tree().process_frame
		simulate()
	check(actions.size() == 2 and actions[1][3] and not full.dealing and full.prop.masks.is_empty(), "placement ends with native object and no duplicate")
	for squeeze in [0.,1.]:
		ray(0,pos,squeeze)
		simulate()
	for i in 38:
		await get_tree().process_frame
		simulate()
	ray(0,Vector3(0,0,-1),0.)
	simulate(30)
	check(not full.dealing and table.items.numberOfOccupiedGrids == 1 and table.items.gridParentArray[1].get_child(0).interactionAllowed,"off-grid release falls back to native pointer placement")

func gestures() -> void:
	var cases := ["magnifying glass", "burner phone","inverter","handcuffs","handsaw","expired medicine","cigarettes","adrenaline"]
	var single := OS.get_environment("BUCKSHOT_VR_GESTURE_CASE")
	if single: cases = single.split(",")
	for label in cases:
		await fresh([label])
		grab(label,0)
		simulate(12)
		var orientation := Basis(Vector3.RIGHT,PI/2)
		match label:
			"magnifying glass":
				palm(0,Vector3(0,-.415,-.52))
			"burner phone":
				palm(0,Vector3(-.21,-.055,-.068))
			"inverter":
				palm(0,Vector3(-.1,-.20,-.35),1.,orientation.rotated(Vector3.BACK,1.88))
			"handcuffs":
				palm(0,Vector3(0,-.26,-.59))
			"handsaw":
				for i in 16:
					palm(0,Vector3(-.085+.009*i,-.41,-.52))
					simulate()
				check(actions.is_empty() and full.rules.phase != 0, "one stroke is incomplete")
				for i in 16:
					palm(0,Vector3(.048-.009*i,-.41,-.52))
					simulate()
			"expired medicine":
				palm(0,Vector3(-.075,-.13,-.25),1.,orientation.rotated(Vector3.RIGHT,1.92))
			"cigarettes":
				palm(0,Vector3(-.06,-.12,-.17))
			"adrenaline":
				palm(1,Vector3(.05,-.21,-.35),0.)
				palm(0,Vector3(-.03,-.20,-.33))
		simulate(42)
		check(pointer.camera.result.is_empty(), "consumed hit is cleared immediately for " + label)
		if actions.is_empty(): print("HANDS_QA missed ",label," progress=",full.rules.progress," stage=",full.rules.phase," elapsed=",full.rules.elapsed," start=",full.rules.start_origin," pose=",full.prop.contact/units)
		check(actions.size() == 1 and actions[0][0] == 0 and actions[0][2] == label, "one left-hand gesture for " + label)
		for i in 62:
			await get_tree().process_frame
			simulate()
		if label != "handcuffs":
			check(full.handoff.started,"native handoff bound for " + label)
		check(mod.haptics.action_side == 0 and table.items.numberOfOccupiedGrids == 0,"feedback side and native grid for " + label)
		table.trace(label + " drawing")
		await _take("used-" + label.replace(" ","-"), -21)
		var message := false
		var longest := 0.0
		var frames := 715 if label in ["burner phone","adrenaline"] else 340
		for i in frames:
			if i % 90 == 0: table.trace(label + " frames " + str(i))
			var start := Time.get_ticks_usec()
			await get_tree().process_frame
			simulate()
			longest = maxf(longest,(Time.get_ticks_usec()-start)*.001)
			if mod.table_text.dialogue.visible and mod.table_text.dialogue.text.length() > 5: message = true
			if label == "magnifying glass" and i in [125,207,265,305]: await _take("lens" + str(i),-20)
			if label in ["burner phone","inverter"] and i == 110:
				check(full.handoff.animated and full.prop.visible and full.prop.copies.size() >= 3, "held actor uses the live animated pieces for " + label)
				palm(0,Vector3(-.12,-.20,-.41))
				simulate()
				await _take("active-" + label.replace(" ","-"),-19)
			if label == "burner phone" and i in [105,298,410]:
				if i == 410: check(full.handoff.side == 0 and not full.handoff.releasing, "phone follows the hand during the native call")
				await _take("phone" + str(i),-8)
			if label == "adrenaline" and i == 632: await _take("pick",-19)
		print("HANDS_QA frame ",label," worst_ms=",snappedf(longest,.1))
		if label == "burner phone": check(message,"burner phone clue appears in stereo dialogue")
		if label == "adrenaline":
			check(table.items.counting and table.manager.itemInteraction.stealing_fs,"native timed item window starts")
			await _steal_window()
		table.trace(label + " done")
		check(full.handoff.side == -1 and full.prop.masks.is_empty() and full.handoff.masks.is_empty(),"restores animated meshes for " + label)

func _steal_window() -> void:
	var ticks: Array[int] = []
	mod.table_text.seconds_left.connect(func(n: int): ticks.append(n))
	check(mod.table_text.timer.is_visible_in_tree() and mod.table_text.timer.text.begins_with("TAKE AN ITEM"),"timed choice countdown is visible")
	await _take("timed",-14)
	# The dealer gets a random layout. The first branch in the array can
	# be occluded by an item in the nearer row. Only the visible surface
	# should be available from this pose, regardless of inventory order.
	var target: Node
	var at: Vector3
	var tip: Vector3
	for branch in table.items.items_dynamicInteractionArray:
		if not full._eligible(branch): continue
		at = center(branch)
		for origin in [Vector3(.2,-.26,-.37),Vector3(-.2,-.14,-.38),Vector3(.2,.04,-.29)]:
			tip = origin
			var hit: Dictionary = full.touch._ray(rig.to_global(tip*units),rig.to_global(at*units))
			var first: Node = full.touch._branch(hit)
			if first == branch:
				target = first
				break
			if full._eligible(first):
				ray(1,at,0.0,false,tip)
				simulate()
				check(full.hover_ids[1] == first.get_instance_id(),"occluded target cannot steal a nearer hover")
		if target: break
	check(target != null,"a dealer item has a clear line of sight")
	if not target: return
	for squeeze in [0.,1.]:
		ray(1,at,squeeze,false,tip)
		simulate()
	check(full.side_held == 1 and full.held == target,"distance grip reaches a timed choice")
	palm(1,Vector3(.32,-.34,-.22))
	for i in 640:
		await get_tree().process_frame
		simulate()
	check(ticks == [3,2,1] and not mod.table_text.timer.visible,"three final countdown cues and clean dismissal")
	check(full.side_held == -1 and full.prop.masks.is_empty() and actions.size() == 1 and not table.manager.itemInteraction.stealing and table.manager.cursor.cursor_visible,"timeout restores the item and native permission without a duplicate")

func _run() -> void:
	mod = get_node("/root/ModLoader/TableVR-Bootstrap")
	for side in [&"left_hand", &"right_hand"]:
		var t := XRPositionalTracker.new()
		t.type = XRServer.TRACKER_CONTROLLER
		t.name = side
		XRServer.add_tracker(t)
		tracks.append(t)
		pose(tracks.size()-1,Transform3D.IDENTITY,0.)
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		preview = SubViewport.new()
		preview.size = Vector2i(1280,800)
		preview.canvas_cull_mask = 0
		preview.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(preview)
		camera = Camera3D.new()
		camera.near = .03
		preview.add_child(camera)
		camera.make_current()
	if OS.get_environment("BUCKSHOT_VR_GESTURE_CASE"):
		await gestures()
		await table.leave()
		print("HANDS_QA failures=",failures)
		get_tree().quit(failures)
		return
	await fresh(table.TABLE)
	check(table.spawned.size() == 8,"eight live table slots")
	for j in 128:
		await get_tree().process_frame
		simulate()
	check(not mod.comfort.visible and mod.reveal_remaining <= 0, "table uncovered after entry fade")
	await _take("table",-34)
	await reach_hints()
	for i in table.TABLE.size():
		var label: String = table.TABLE[i]
		var side := i % 2
		grab(label,side)
		simulate(4)
		check(full.side_held == side and actions.is_empty(), "stable hold for " + label)
		await _take("held-" + label.replace(" ","-"), -26,10 if not side else -10)
		put_back(side)
		check(actions.is_empty() and table.items.numberOfOccupiedGrids == 8 and full.prop.masks.is_empty(), "drop returns " + label)
	await exchange()
	examine_interrupts()
	grab("beer",1,true)
	put_back(1)
	grab("shotgun",1)
	await _take("held-decision",-18)
	var second: Vector3 = rig.to_local(full.prop.contact + full.prop.global_transform.basis.y.normalized() * units * .225)/units
	palm(0,second,0.)
	simulate()
	palm(0,second,1.)
	simulate(2)
	check(full.support,"support hand attaches only near the held prop")
	palm(0,second + Vector3.UP*.045,1.)
	mod._process(DT)
	var offset: Vector3 = (full._palm(0)-full.prop.contact).normalized()
	check(full.prop.global_transform.basis.y.normalized().dot(offset) > .997,"support follows between physics ticks")
	await _take("support",-18)
	palm(0,second,0.)
	simulate()
	check(not full.support and full.side_held == 1,"releasing the second hand preserves the primary grasp")
	put_back(1)
	check(actions.is_empty() and table.actor.collider_shotgun.collision_layer == 1, "preview never advances the turn")
	grab("beer",1)
	var before: int = table.rounds.playerData.stat_beerDrank
	palm(1,Vector3(.04,-.11,-.19),1.,Basis(Vector3.RIGHT,2.7))
	simulate(33)
	check(actions.size() == 1 and actions[0][2] == "beer", "sip dispatches a single native item use")
	for i in 54:
		await get_tree().process_frame
		simulate()
	check(full.handoff.side == 1 and full.handoff.animated and not full.handoff.masks.is_empty(),"hold survives the native sip with no duplicate")
	palm(1,Vector3(.19,-.24,-.36),1.)
	simulate()
	check(full.prop.contact.distance_to(full._palm(1)) < .02 * units,"can stays in hand while sound plays")
	await _take("sip",-22)
	palm(1,Vector3(.20,-.26,-.37),0.)
	simulate(20)
	check(not full.prop.visible and not full.handoff.masks.is_empty(),"early release waits for the retail visibility key")
	check(table.items.numberOfOccupiedGrids == 7 and table.rounds.playerData.stat_beerDrank == before + 330, "native beer result and grid accounting")
	for i in 490:
		await get_tree().process_frame
		simulate()
	check(full.handoff.side < 0 and full.handoff.masks.is_empty() and full.prop.masks.is_empty(),"sip masks restored after the authored clip")
	check(table.manager.cursor.cursor_visible,"normal turn resumes after drinking")
	actions.clear()
	var expected_health := 3 if table.actor.shellSpawner.sequenceArray.front() == "blank" else 2
	grab("shotgun",1)
	ray(1,Vector3(0,-.04,-1.96),1.)
	simulate(20)
	await _take("choice",-13)
	check(full.rules.ready and full.rules.choice == "text dealer", "stable dealer choice")
	ray(1,Vector3(0,-.04,-1.96),1.,true)
	simulate(1)
	check(full.waiting=="text dealer" and actions.size()==1,"choice waits for the retail UI")
	for i in 6:
		await get_tree().physics_frame
		simulate()
	check(actions.size() == 2 and actions[0][1] == "shotgun" and actions[1][1] == "text dealer", "native pickup and decision exactly once")
	check(full.handoff.side == 1 and full.prop.visible,"confirmed choice does not jump back to the table")
	for i in 292:
		await get_tree().process_frame
		simulate()
		if i == 98: await _take("decision-hold",-10)
	check(full.handoff.side < 0 and full.prop.masks.is_empty() and table.rounds.health_opponent == expected_health,"native result follows the post-drink sequence and restores visuals")
	await fresh([])
	grab("shotgun",0)
	ray(0,Vector3(0,-.18,.0),1.,true)
	simulate(24)
	check(actions.is_empty() and full.rules.choice == "text you", "held trigger while changing target cannot fire")
	ray(0,Vector3(0,-.18,.0),1.,false)
	simulate(2)
	ray(0,Vector3(0,-.18,.0),1.,true)
	simulate(1)
	for i in 6:
		await get_tree().physics_frame
		simulate()
	check(actions.size() == 2 and actions[1][1]=="text you", "fresh press confirms the alternate native choice")
	await distribution()
	await gestures()
	await table.leave()
	print("HANDS_QA failures=",failures)
	get_tree().quit(failures)
