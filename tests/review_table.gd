extends Node

# Test-only arrangement for the isolated offline profile. Uses retail item
# scenes, grid positions and permission setup. Never loaded by normal play.
const TABLE := ["beer", "magnifying glass", "handsaw", "handcuffs", "burner phone", "inverter", "cigarettes", "expired medicine"]
var mod: Node
var manager: Node
var rounds: Node
var actor: Node
var items: Node
var spawned := {}
var packed: PackedScene
var default_data: Resource
var room_loader := preload("res://mods-unpacked/TableVR-Bootstrap/room_loader.gd").new()
var covering := false

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 200

func _process(_delta: float) -> void:
	if not covering or not is_instance_valid(mod): return
	if is_instance_valid(mod.comfort):
		mod.comfort.shade(1.)
		mod.reveal_remaining = mod.REVEAL_SECONDS
	if is_instance_valid(mod.world_pointer): mod.world_pointer.set_active(false)

func warm(path: String) -> PackedScene:
	if ResourceLoader.has_cached(path): return load(path)
	room_loader.start(path,"review")
	while room_loader.active:
		room_loader.tick("review")
		await get_tree().process_frame
	var result := room_loader.room
	room_loader.room = null
	return result if result else load(path)

func _exit_tree() -> void:
	room_loader.finish()
	packed = null

# Only QA runs need a last-step breadcrumb in case the engine exits.
func trace(event: String) -> void:
	if not OS.get_user_data_dir().get_file().begins_with("BuckshotVR-QA-"): return
	var file := FileAccess.open("user://scene-step.txt",FileAccess.WRITE)
	if file: file.store_line(event)

func leave() -> void:
	trace("leave started")
	var scene := get_tree().current_scene
	if not scene: return
	if is_instance_valid(mod) and is_instance_valid(mod.pause_menu):
		mod.pause_menu.close_pause()
	if is_instance_valid(mod) and is_instance_valid(mod.world_pointer):
		mod.world_pointer.set_active(false)
	trace("audio and animation stop")
	for player in scene.find_children("*","AnimationPlayer",true,false):
		player.pause()
	for type in ["AudioStreamPlayer","AudioStreamPlayer2D","AudioStreamPlayer3D"]:
		for source in scene.find_children("*",type,true,false):
			source.stop()
	if DisplayServer.get_name() != "headless":
		var until := Time.get_ticks_msec() + 85
		while Time.get_ticks_msec() < until: await get_tree().process_frame
	else:
		for i in 3: await get_tree().process_frame

# A warm PackedScene reuses embedded resources. Localize the scene's
# environment so that a car or revival effect cannot tint the next table.
# Take the player defaults before a prior offline save can populate them.
func _localize_state() -> void:
	var state := packed.get_state()
	for n in state.get_node_count():
		for k in state.get_node_property_count(n):
			var key := state.get_node_property_name(n,k)
			if key != &"environment" and key != &"playerData": continue
			var value = state.get_node_property_value(n,k)
			if value is Environment: value.resource_local_to_scene = true
			if key == &"playerData" and value is Resource:
				default_data = value.duplicate()
				value.resource_local_to_scene = true

func enter(runtime: Node, simulated: bool) -> void:
	mod = runtime
	if not packed:
		# Keep the lobby and tracked hands running while preparing the room.
		if not simulated:
			while not is_instance_valid(runtime.rig): await get_tree().process_frame
			var panel: Node = runtime.menu_panel
			if is_instance_valid(panel):
				panel.hide()
				if panel.hand.select_changed.is_connected(panel._on_select):
					panel.hand.select_changed.disconnect(panel._on_select)
				var label := Label3D.new()
				label.font_size = 56
				label.pixel_size = .00080
				label.render_priority = 7
				label.no_depth_test = true
				label.outline_size = 10
				label.modulate = Color("#ffc67d")
				label.text = "QUICK REVIEW\nPreparing the table..."
				runtime.rig.add_child(label)
				label.global_transform = panel.global_transform
		packed = await warm(runtime.MAIN)
		_localize_state()
	covering = true
	await leave()
	var previous := get_tree().current_scene
	var old_id := previous.get_instance_id() if previous else -1
	trace("load")
	trace("change packed")
	mod.covered_entry = true
	get_tree().change_scene_to_packed(packed)
	trace("waiting for new scene")
	while not get_tree().current_scene or get_tree().current_scene.get_instance_id() == old_id:
		await get_tree().process_frame
	trace("attaching rig")
	if simulated:
		mod._process(0.0)
		mod.focused = true
		mod.needs_anchor = false
		mod.calibration = Transform3D.IDENTITY
		get_viewport().use_xr = false
		mod._process(0.0)
	while not is_instance_valid(mod.view_station):
		await get_tree().process_frame
	manager = mod.view_station.interaction
	actor = manager.shotgun
	items = manager.itemManager
	rounds = actor.roundManager
	if default_data:
		rounds.playerData = default_data.duplicate()
	spawned.clear()
	covering = false
	trace("ready")

func seat() -> void:
	rounds.playerData.hasSignedWaiver = true
	items.GridParents(false)
	# The native bathroom startup enables its cursor again after four
	# seconds. Finish that startup before handing over the test situation.
	covering = true
	var previous_speed := Engine.time_scale
	Engine.time_scale = 6.0
	for i in 600:
		if manager.intro.intbranch_bathroomdoor.interactionAllowed and not mod.player_impact.blocker.visible: break
		await get_tree().process_frame
	Engine.time_scale = previous_speed
	manager.intro.intbranch_bathroomdoor.interactionAllowed = false
	rounds.playerData.seenHint = true
	mod.view_station._lock_table()
	manager.intro.animator_camera.stop()
	manager.intro.blockout.HideClub()
	manager.intro.PanFilter()
	manager.intro.speaker_amb_restroom.stop()
	manager.sign.parent_waiver.hide()
	if manager.sign.origpos_shotgun is Vector3:
		manager.sign.parent_shotgun.position = manager.sign.origpos_shotgun
	rounds.mainBatchIndex = rounds.batchArray[0].batchIndex
	rounds.SetupRoundArray()
	rounds.ParseMainGameAmounts()
	rounds.currentRound = 0
	# Copy before editing. The same packed room is used across scenarios.
	rounds.roundArray[0] = rounds.roundArray[0].duplicate()
	rounds.roundArray[0].usingItems = true
	rounds.health_player = 3
	rounds.health_opponent = 3
	rounds.dealerAtTable = true
	rounds.animator_dealer.play("dealer return to table")
	rounds.animator_dealerHands.play("dealer hands on table")
	actor.shellSpawner.sequenceArray.assign(["live","blank","live","blank"])
	actor.death.dealerAI.sequenceArray_knownShell.assign([false,false,false,false])
	actor.ShotgunCollider(true)
	rounds.playerData.playername = "KAMIL"
	for res in rounds.amounts.array_amounts:
		res.amount_player = 0
		res.amount_dealer = 0
	await get_tree().process_frame
	covering = false

func deal(names: Array) -> void:
	for i in names.size():
		var label: String = names[i]
		for res in items.instanceArray:
			if res.itemName != label: continue
			var item: Node3D = res.instance.instantiate()
			items.itemSpawnParent.add_child(item)
			var slot := i if names.size() > 1 else 6
			var grid: Node3D = items.gridParentArray[slot]
			item.position = grid.position + res.pos_offset
			item.rotation_degrees = grid.rotation_degrees + res.rot_offset
			var indicator := item.get_child(0)
			var branch := item.get_child(1)
			indicator.locationInDynamicArray = items.items_dynamicIndicatorArray.size()
			indicator.dealerGridIndex = slot + 8
			branch.itemGridIndex = slot
			branch.isPlayerSide = true
			items.items_dynamicIndicatorArray.append(indicator)
			items.items_dynamicInteractionArray.append(branch)
			items.gridOccupiedArray[slot] = true
			items.numberOfOccupiedGrids += 1
			if label == "cigarettes": items.numberOfCigs_player += 1
			for amount in rounds.amounts.array_amounts:
				if amount.itemName == label: amount.amount_player += 1
			for shape in item.find_children("*","CollisionShape3D",true,false): shape.disabled = false
			spawned[label] = branch
			break
	if "adrenaline" in names:
		items.ResetDealerGrid()
		rounds.roundArray[0].numberOfItemsToGrab = 2
		items.GrabItems_Enemy()
	await rounds.BeginPlayerTurn()
	await get_tree().physics_frame
	await get_tree().physics_frame


func car() -> void:
	# Use the retail car, HUD, scoring and music without waiting for the
	# scripted pan. The cash case route still exercises the entire pan.
	var ending: Node = mod.finale.ending
	manager.sign.parent_shotgun.hide()
	actor.ShotgunCollider(false)
	manager.cursor.SetCursor(false,false)
	rounds.playerData.stat_doorsKicked = 2
	rounds.playerData.stat_shotsFired = 6
	rounds.playerData.stat_beerDrank = 330
	ending.cam.moving = false
	ending.music_ending.play()
	ending.FinalScore()
	await ending.SetupEnding()
	mod.finale._started(mod.finale.PAN)
	mod.finale.blend = 1.0
	ending.label_congrats.visible = true
	ending.animator_congrats.play("wobble it")
	ending.animator_cash.play("wobble it")
	ending.dia.ShowText_Forever(ending.glob_text_congratulations)
	for row in ending.fireArray: row.Fire()
	ending.GetInput()

func distribution() -> void:
	manager.sign.parent_shotgun.hide()
	rounds.playerData.hasReadItemSwapIntroduction = true
	rounds.playerData.hasReadItemDistributionIntro = true
	rounds.playerData.hasReadItemDistributionIntro2 = true
	rounds.roundArray[0].numberOfItemsToGrab = 4
	await items.BeginItemGrabbing()
	await get_tree().physics_frame
