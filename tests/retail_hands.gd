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
	# The shared item card has its own update-once viewport.
	await RenderingServer.frame_post_draw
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

func rotate_pair(primary: int) -> void:
	var second := 1-primary
	var anchor := Vector3(.045 if primary else -.045,-.265,-.48)
	var arc := 1. if primary else -1.
	var attached := true
	# Keep the original wrist unchanged, including at the antipode.
	for i in 67:
		var separation := Vector3.FORWARD.rotated(Vector3.UP,arc * float(i) * PI / 66.) * .225
		palm(primary,anchor)
		palm(second,anchor + separation)
		simulate()
		var offset: Vector3 = (full._palm(second) - full.prop.contact).normalized()
		attached = attached and full.support and full.prop.global_transform.basis.y.normalized().dot(offset) > .997
	check(attached, "two-hand frame survives the full arc with the original wrist unchanged")
	simulate(16)
	check(full.rules.ready and full.rules.choice == "text you" and actions.is_empty(), "reversed two-hand choice is stable, deliberate and reversible")
	await _take("both-you",-15)
	var hold: Basis = full.prop.global_transform.basis
	palm(second,anchor)
	simulate(2)
	check(full.support and hold.is_equal_approx(full.prop.global_transform.basis),"nearly overlapping hands do not flip the frame")
	palm(second,anchor + Vector3.BACK * .225,0.)
	simulate()
	palm(second,anchor + Vector3.BACK * .225,1.)
	simulate(15)
	check(full.support and full.rules.ready and full.rules.choice == "text you","support can join on the near side")
	tracks[second].invalidate_pose(&"grip")
	simulate(2)
	check(not full.support and full.hands[second].hold_curl < 0 and actions.is_empty(),"losing support tracking clears the second hand")
	palm(second,anchor + Vector3.BACK * .225,1.)
	simulate(2)
	check(not full.support,"reacquisition requires a fresh squeeze")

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
		print("HANDS_QA blocker ",full.hover_names," ",full.hover_at," direct ",full.direct," ",full.guide.card.instruction)
	check(full.guide.visible and full.guide.other_ring.visible and full.guide.left_beam.visible,"distinct targets show both hover marks and an offhand beam")
	ray(0,a,.39)
	simulate(3)
	check(full.hint_side == 0 and full.guide.card.instruction == "HOLD LEFT GRIP" and full.guide.card.caption == tr("BEER"), "partial left squeeze selects the corresponding help without taking")
	check(full.guide.card.description == tr("BEER DESC").replace("\n"," ").strip_edges() and not full.guide.card.description.is_empty(), "selected hand owns one description with its own localized name")
	await _take("single-card",-25)
	mod.prefs.values.text = 140
	mod._settings("text")
	simulate(2)
	check(is_equal_approx(full.guide.scale.x,1.4) and full.guide.glow.global_position.distance_to(full.hover_at[0]) < .001, "text scale does not move the grip marker")
	await _take("left-hint",-28)
	ray(1,a,0)
	simulate(2)
	check(not full.guide.other_ring.visible and full.guide.card.instruction == "HOLD EITHER GRIP","one object has one marker when both hands point")
	mod.prefs.values.beam = false
	simulate(2)
	check(not full.guide.left_beam.is_visible_in_tree() and not rig.get_node("Right/Direction").visible,"beam option also turns off the left helper")
	mod.prefs.values.hints = false
	simulate()
	check(not full.guide.visible or full.guide.card.instruction.is_empty(),"quiet mode hides grip cues")
	ray(1,b,0,false,Vector3(.1,-.12,-.22))
	mod.prefs.values.full = false
	simulate(3)
	check(full.guide.visible and not full.guide.card.instruction and full.guide.card.description == tr("MAGNIFIER DESC").replace("\n"," ").strip_edges(),"pointer mode retains the translated description without a grip hint")
	await _take("pointer-card",-25)
	mod.prefs.values.full = true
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
	check(full.guide.card.instruction.contains("PASS") and not full.passing, "bringing the free hand close explains the pass")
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
		if i == 30: await _take("timed-held",-14)
	check(ticks == [3,2,1] and not mod.table_text.timer.visible,"three final countdown cues and clean dismissal")
	check(full.side_held == -1 and full.prop.masks.is_empty() and actions.size() == 1 and not table.manager.itemInteraction.stealing and table.manager.cursor.cursor_visible,"timeout restores the item and native permission without a duplicate")

func dial_flow() -> void:
	for owner in [0,1]:
		var other: int = 1-owner
		var sense := 1. if owner else -1.
		var first := Vector3(.078*sense,-.215,-.368)
		var second := first + Vector3(-.124*sense,.023,.013)
		await fresh(["inverter"])
		grab("inverter",owner)
		if not full.prop.dial:
			check(false,"inventory dial available")
			return
		var neutral := Basis(Vector3.RIGHT,PI*.5)
		palm(owner,first)
		palm(other,second,0.)
		simulate(19)
		check(full.guide.card.instruction.contains("DIAL"),"a free hand near the dial prompts for grip")
		palm(other,second,1.)
		simulate(3)
		check(full.passing and actions.is_empty(),"grip by itself holds the dial without using it")
		palm(other,second,1.,neutral.rotated(Vector3.BACK,1.71))
		simulate(3)
		palm(other,second)
		simulate(3)
		check(actions.is_empty() and absf(full.prop.dial_angle) < .02,"one discontinuous tracking sample cannot spend the inverter")
		for i in 32:
			var both := neutral.rotated(Vector3.BACK,float(i)/31.)
			palm(owner,first,1.,both)
			palm(other,second,1.,both)
			simulate()
		check(actions.is_empty() and absf(full.prop.dial_angle) < .02, "turning both wrists together ignores common motion")
		palm(owner,first)
		palm(other,second,1.,neutral.rotated(Vector3.BACK,.45*sense))
		simulate(4)
		check(actions.is_empty() and absf(full.prop.dial_angle)>.39 and full.prop.clicks==1,"partial twist previews a dial detent")
		await _take("dial-preview-"+str(owner),-24,0,62)
		palm(other,second,0.)
		simulate(5)
		check(actions.is_empty() and not full.passing and full.prop.dial.transform.is_equal_approx(full.prop.dial_rest), "release resets dial without spending it")
		palm(other,second,1.)
		simulate()
		if not owner:
			palm(owner,first,0.)
			simulate(15)
			check(full.side_held==other and actions.is_empty(),"dial item still passes on first grip release")
			put_back(other)
			continue
		var before: String = table.actor.shellSpawner.sequenceArray[0]
		for i in 23:
			palm(other,second,1.,neutral.rotated(Vector3.BACK,-.815*sense*i/22.))
			simulate()
		check(actions.size()==1 and actions[0][2]=="inverter","opposite twist completes exactly one native inverter use")
		palm(other,second,0.)
		for i in 353:
			await get_tree().process_frame
			simulate()
			if i==71: await _take("dial-live",-24,0,62)
		check(table.actor.shellSpawner.sequenceArray[0]!=before and actions.size()==1 and full.prop.masks.is_empty() and full.handoff.masks.is_empty(),"game resolves the inversion and restores the dial")

func pack_preview(side: int) -> void:
	grab("cigarettes",side)
	simulate(16)
	var sign_x := 1. if side else -1.
	var box := Vector3(.105*sign_x,-.21,-.37)
	var away := Vector3(-.25*sign_x,-.27,-.32)
	var close := box + Vector3(-.139*sign_x,.069,.02)
	var second := 1-side
	var pack: Node = full.pack
	check(pack.active and not pack.drawn and actions.is_empty(),"the original carton and both moving parts are available")
	if not pack.active: return
	palm(side,box,1.,Basis(Vector3.RIGHT,1.12))
	palm(second,away,1.)
	simulate(3)
	palm(second,close,1.)
	simulate(20)
	check(pack.opening == 1 and not pack.drawn and actions.is_empty(),"wrist or nearby hand opens only the lid, an old squeeze cannot take one")
	await _take("pack-open",-26,0,66)
	palm(second,close,0.)
	simulate(8)
	palm(second,close,1.)
	simulate(9)
	await _take("pack-take",-23,0,65)
	palm(second,Vector3(-.112*sign_x,-.169,-.324),1.)
	simulate(18)
	check(pack.drawn and pack.picked == 1. and full.hands[second].pinching and not full.passing and actions.is_empty(), "free grip takes one piece without a pass or item use")
	var gap: Vector3 = full.hands[second].finger_gap()
	check(pack.stick.global_position.distance_to(gap)<.016*units,"piece follows the posed index and middle fingers")
	await _take("pack-drawn-"+str(side),-21,0,63)

func pack_flow() -> void:
	await fresh(["cigarettes"])
	var before: int = table.rounds.playerData.stat_cigSmoked
	await pack_preview(0)
	if not full.pack.active: return
	put_back(1)
	check(full.side_held<0 and not full.pack.active and not full.hands[1].pinching and full.prop.masks.is_empty() and actions.is_empty(),"release before use returns the complete pack")
	palm(0,Vector3(-.28,-.35,-.24),0.)
	simulate(8)
	await pack_preview(0)
	if not full.pack.active: return
	tracks[1].invalidate_pose(&"grip")
	tracks[1].invalidate_pose(&"aim")
	simulate(24)
	check(full.side_held<0 and full.prop.masks.is_empty() and table.items.numberOfOccupiedGrids == 1 and actions.is_empty(),"losing extraction tracking cancels without using inventory")
	for i in 2: palm(i,Vector3(.32 if i else -.32,-.23,-.27),0.)
	simulate(5)
	await pack_preview(1)
	if not full.pack.active: return
	check(full.pack.side == 1,"either hand can own the pack")
	palm(1,Vector3(.19,-.29,-.36),0.)
	simulate(20)
	check(full.pack.drawn and not full.pack.carton.visible and full.pack.stick.visible and actions.is_empty(),"relaxing the first hand keeps the piece in the other fingers")
	palm(0,Vector3(-.076,-.12,-.17),1.)
	simulate(21)
	check(actions.size()==1 and actions[0][0]==0 and actions[0][2]=="cigarettes","face gesture requests one native use for the drawing hand")
	if not full.pack.committed: return
	var loose: MeshInstance3D = full.pack.actor.get_parent().get_node("cigarette box pivot parent/cigarette box_cigarette unparented")
	var had_ember := false
	var had_smoke := false
	palm(0,Vector3(-.124,-.18,-.34),1.)
	for i in 529:
		await get_tree().process_frame
		simulate()
		if full.pack.committed and full.pack.ember.visible:
			had_ember = had_ember or (full.pack.clip_time>=1.55 and full.pack.clip_time<=3.05 and loose.layers == 0)
			had_smoke = had_smoke or (full.pack.smoke != null and full.pack.smoking and (DisplayServer.get_name()=="headless" or full.pack.smoke.emitting))
		if i == 201:
			check(full.pack.ember.is_visible_in_tree() and full.pack.stick.to_local(full.pack.ember.global_position).y < full.pack.stick.get_aabb().position.y,"tip sits just beyond the paper")
			check(full.hands[0].pinching and full.pack.stick.global_position.distance_to(full.hands[0].finger_gap())<.017*units, "a held grip can inspect the lit tip")
			palm(0,Vector3(-.08,-.14,-.17),0.)
		if i == 235: check(full.pack.at_mouth and not full.hands[0].pinching,"letting go after use frees the hand without aborting the effect")
		if i in [51,161,199,254,313]: await _take("pack-use"+str(i),-20,0,80)
	check(had_ember and had_smoke and not full.pack.active and not full.pack.ember.visible and not full.hands[0].pinching,"ember and smoke follow the animation, then release both hands")
	check(loose.layers != 0 and full.pack.masks.is_empty() and full.prop.masks.is_empty() and full.handoff.masks.is_empty(),"all pack and lighter visuals restored")
	check(actions.size()==1 and table.items.numberOfOccupiedGrids == 0 and table.rounds.playerData.stat_cigSmoked == before + 1 and table.items.numberOfCigs_player==0,"one native statistic, consumption and permission cycle")

func impact_frames() -> void:
	await fresh([])
	for i in 84:
		await get_tree().process_frame
		simulate()
	table.manager.cursor.SetCursor(false,false)
	table.actor.shellSpawner.sequenceArray.assign(["live","blank","live"])
	await _take("impact-before",-6,0,58)
	table.actor.Shoot("dealer")
	var fx: Node = mod.dealer_impact
	for i in 400:
		await get_tree().process_frame
		simulate()
		if fx.visible: break
	check(fx.visible,"native live recoil emits one impact")
	if not fx.visible: return
	print("HANDS_QA impact width ",fx.head_width," local ",rig.to_local(fx.global_position)/units)
	for millis in [30,65,112,175,245,335,470,655]:
		while fx.visible and fx.elapsed < millis * .001:
			await get_tree().process_frame
			simulate()
		await _take("impact-%03d"%millis,-6,0,58)
	check(not fx.visible,"no persistent effect in either eye")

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
		if OS.get_environment("BUCKSHOT_VR_GESTURE_CASE") == "impact": await impact_frames()
		elif OS.get_environment("BUCKSHOT_VR_GESTURE_CASE") == "pack": await pack_flow()
		elif OS.get_environment("BUCKSHOT_VR_GESTURE_CASE") == "dial": await dial_flow()
		else: await gestures()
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
	await rotate_pair(1)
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
	var frozen: Transform3D = full.prop.global_transform
	palm(1,Vector3(-.25,-.42,-.33),0.,Basis(Vector3.RIGHT,-1.2))
	mod._process(DT)
	check(full.decision_pose.locked and full.prop.global_position.distance_to(frozen.origin) < .03*units,"choice stays anchored during UI transfer")
	for i in 6:
		await get_tree().physics_frame
		simulate()
	check(actions.size() == 2 and actions[0][1] == "shotgun" and actions[1][1] == "text dealer", "native pickup and decision exactly once")
	check(full.handoff.side == 1 and full.prop.visible,"confirmed choice does not jump back to the table")
	for i in 292:
		await get_tree().process_frame
		simulate()
		if i == 98:
			var drift: float = full.prop.global_position.distance_to(frozen.origin) / units
			check(full.decision_pose.locked and drift < .03 and full.prop.global_transform.basis.y.normalized().dot(frozen.basis.y.normalized()) > .999, "releasing and moving cannot redirect a committed choice")
			check(full.hands[1].shell.global_position.distance_to(full.hands[1].global_position) > .12 * units,"display hand stays with the prop while its tracker moves")
			await _take("decision-hold",-10)
	check(full.handoff.side < 0 and full.prop.masks.is_empty() and table.rounds.health_opponent == expected_health,"native result follows the post-drink sequence and restores visuals")
	check(not full.decision_pose.locked and full.hands[1].shell.transform.is_equal_approx(full.hands[1].resting_shell),"display hand resumes tracking after the native response")
	await fresh([])
	grab("shotgun",0)
	ray(0,Vector3(0,-.18,.0),1.,true)
	simulate(24)
	check(actions.is_empty() and full.rules.choice == "text you", "held trigger while changing target cannot fire")
	# Rejoin with a second controller already on the alternate side.
	var first := Vector3(-.045,-.265,-.48)
	second = first + Vector3.BACK*.225
	palm(0,first)
	palm(1,second,0.)
	simulate(3)
	palm(1,second)
	simulate(18)
	check(full.support and full.rules.ready and full.rules.choice == "text you" and actions.is_empty(),"left-handed two-controller selection arms without a wrist flip")
	palm(0,first,1.,Basis(Vector3.RIGHT,PI/2),true)
	simulate(1)
	for i in 6:
		await get_tree().physics_frame
		simulate()
	check(actions.size() == 2 and actions[1][1]=="text you", "fresh press confirms the alternate native choice")
	var self_anchor: Transform3D = full.prop.global_transform
	var second_shell: Vector3 = full.hands[1].shell.global_position
	palm(0,Vector3(-.45,-.11,-.54),1.)
	palm(1,Vector3(.32,-.185,-.33),1.)
	for i in 306:
		await get_tree().process_frame
		simulate()
		if i == 26:
			check(full.decision_pose.secondary == 1 and full.hands[1].shell.global_position.distance_to(second_shell)<.03*units,"second display hand stays in the confirmed frame")
			palm(1,Vector3(.32,-.185,-.33),0.)
		if i == 32:
			check(full.decision_pose.secondary == -1 and full.hands[1].shell.transform.is_equal_approx(full.hands[1].resting_shell) and full.hands[1].hold_curl < 0,"relaxing the second grip releases only that display hand")
		if i == 137:
			check(full.decision_pose.locked and full.prop.global_position.distance_to(self_anchor.origin) < .03*units,"alternate choice remains in its confirmed pose")
	check(full.handoff.responded and not full.decision_pose.locked and full.handoff.side == -1, "native player response releases the alternate choice exactly once")
	await distribution()
	await dial_flow()
	await pack_flow()
	await gestures()
	await table.leave()
	print("HANDS_QA failures=",failures)
	get_tree().quit(failures)
