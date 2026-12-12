extends Node

const RIG := preload("res://mods-unpacked/TableVR-Bootstrap/rig.tscn")
const MenuPanel := preload("res://mods-unpacked/TableVR-Bootstrap/menu_panel.gd")
const WorldPointer := preload("res://mods-unpacked/TableVR-Bootstrap/world_pointer.gd")
const ViewStation := preload("res://mods-unpacked/TableVR-Bootstrap/view_station.gd")
const DealerImpact := preload("res://mods-unpacked/TableVR-Bootstrap/dealer_impact.gd")
const PlayerImpact := preload("res://mods-unpacked/TableVR-Bootstrap/player_impact.gd")
const Haptics := preload("res://mods-unpacked/TableVR-Bootstrap/haptics.gd")
const ActionFeedback := preload("res://mods-unpacked/TableVR-Bootstrap/action_feedback.gd")
const Cuffs := preload("res://mods-unpacked/TableVR-Bootstrap/cuffs.gd")
const TableAir := preload("res://mods-unpacked/TableVR-Bootstrap/table_air.gd")
const TableText := preload("res://mods-unpacked/TableVR-Bootstrap/table_text.gd")
const MenuBullets := preload("res://mods-unpacked/TableVR-Bootstrap/menu_bullets.gd")
const RetailGrade := preload("res://mods-unpacked/TableVR-Bootstrap/retail_grade.gd")
const Finale := preload("res://mods-unpacked/TableVR-Bootstrap/finale.gd")
const PauseMenu := preload("res://mods-unpacked/TableVR-Bootstrap/pause_menu.gd")
const FullInput := preload("res://mods-unpacked/TableVR-Bootstrap/full_input.gd")
const NearInput := preload("res://mods-unpacked/TableVR-Bootstrap/near_input.gd")
const ScreenMode := preload("res://mods-unpacked/TableVR-Bootstrap/screen_mode.gd")
const Preferences := preload("res://mods-unpacked/TableVR-Bootstrap/preferences.gd")
const Comfort := preload("res://mods-unpacked/TableVR-Bootstrap/comfort.gd")
const Afterlife := preload("res://mods-unpacked/TableVR-Bootstrap/afterlife.gd")
const HEAVEN := "res://scenes/heaven.tscn"
var prefs := Preferences.new()
var comfort: Comfort
var afterlife: Afterlife
var snap_ready := false
var end_start := Transform3D.IDENTITY
var end_time := 0.0
const MENU := "res://scenes/menu.tscn"
const MAIN := "res://scenes/main.tscn"
const TEST_ROOM := "res://tests/room.tscn"
const MP_SCENES := ["res://multiplayer/scenes/mp_lobby.tscn", "res://multiplayer/scenes/mp_main.tscn", "res://multiplayer/scenes/buffer_scene.tscn"]
const DEFAULT_WORLD_SIZE := 0.88

var target_scene := MENU
var xr: OpenXRInterface
var rig: XROrigin3D
var base_camera: Camera3D
var viewport: Viewport
var menu_panel: MenuPanel
var world_pointer: WorldPointer
var dealer_impact: DealerImpact
var player_impact: PlayerImpact
var haptics: Haptics
var action_feedback: ActionFeedback
var cuffs: Cuffs
var table_text: TableText
var air: TableAir
var hall_light: OmniLight3D
var stair_light: OmniLight3D
var menu_bullets: MenuBullets
var grade: RetailGrade
var finale: Finale
var pause_menu: PauseMenu
var ending_calibrated := false
var wrists_were_at_rail := false
var saved_scale := 1.0
var calibration: Transform3D
var view_station: ViewStation
var stick_yaw := 0.0
var turn_shift := Vector3.ZERO
var focused := false
var stopped := false
var needs_anchor := true
var inspected_scene: Node
var lobby_filter: Shader
var loader := preload("res://mods-unpacked/TableVR-Bootstrap/room_loader.gd").new()
var last_frame := 0
var last_report := 0
var menu_intro: AnimationPlayer
var warm_path := MAIN
var transition_hooks: Array[Dictionary] = []
var covered_entry := false
var reveal_remaining := 0.0
const REVEAL_SECONDS := 0.34


func _ready() -> void:
	set_process(false)
	if not OS.get_cmdline_user_args().has("--buckshot-vr"):
		print("[TableVR] loaded; opt-in absent")
		return
	var engine := Engine.get_version_info()
	if engine.major != 4 or engine.minor != 1 or engine.patch != 1:
		print("[TableVR] unsupported engine")
		return
	if ProjectSettings.get_setting("buckshot_vr/fixture", false):
		target_scene = TEST_ROOM
	else:
		var globals := get_node_or_null("/root/GlobalVariables")
		if globals == null or globals.get("version_to_check") != "v2.2.0.6":
			print("[TableVR] unsupported game")
			return
	prefs.restore()
	print("[TableVR] host accepted")
	xr = XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null or not (xr.is_initialized() or xr.initialize()):
		print("[TableVR] OpenXR unavailable; desktop camera retained")
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	xr.session_focussed.connect(_set_focus.bind(true))
	xr.session_visible.connect(_set_focus.bind(false))
	xr.session_stopping.connect(_stop_session)
	xr.session_begun.connect(_begin_session)
	xr.pose_recentered.connect(_request_anchor)
	set_process(true)
	print("[TableVR] OpenXR initialized; waiting for supported scene")


func _process(delta: float) -> void:
	var scene := get_tree().current_scene
	if stopped or scene == null:
		return
	_watch_frames(scene)
	# The game can insert a single-frame intermediary before the prepared
	# room. Retain the cache across it, then drop references on arrival.
	var path := scene.scene_file_path
	if (loader.owner == HEAVEN and path == "res://scenes/death.tscn") or (loader.owner == MP_SCENES[0] and path == MP_SCENES[2]):
		path = loader.owner
	loader.tick(path)
	if scene != inspected_scene:
		_detach()
		inspected_scene = scene
		if scene.scene_file_path == target_scene or (target_scene == MENU and (scene.scene_file_path in [MAIN, HEAVEN] or scene.scene_file_path in MP_SCENES)):
			var camera := scene.get_viewport().get_camera_3d() if scene.scene_file_path in MP_SCENES else scene.get_node_or_null("Camera") as Camera3D
			if camera != null and camera.is_current() and not camera.get_viewport().use_xr:
				_attach(scene, camera)
			else:
				print("[TableVR] expected desktop camera unavailable or viewport already owned")
	if is_instance_valid(rig):
		var station_frame: Transform3D = menu_panel.station if menu_panel is ScreenMode else base_camera.global_transform
		var head: XRCamera3D = rig.get_node("Head")
		var ready := focused and not needs_anchor
		var settings_were_open := is_instance_valid(pause_menu) and pause_menu.opened
		if is_instance_valid(pause_menu):
			var leaving := is_instance_valid(finale) and finale.returning()
			if leaving and pause_menu.opened: pause_menu.close_pause()
			pause_menu.update(ready and not leaving)
		var paused := is_instance_valid(pause_menu) and pause_menu.opened
		var playing := ready and not paused
		if is_instance_valid(finale):
			if view_station.table_locked: finale.deliver_case()
			if finale.open_if_ready(playing): haptics.cue(&"case")
		var ending := is_instance_valid(finale) and finale.active
		if is_instance_valid(comfort):
			comfort.hide()
			# The desktop view blocker isn't on the VR canvas. Match its last
			# beat so the final, main-thread scene swap happens in darkness.
			if is_instance_valid(menu_intro) and menu_intro.current_animation == "snap":
				if loader.started == 0 and not loader.active: loader.start(warm_path,MENU)
				comfort.shade(smoothstep(3.28, 3.80, menu_intro.current_animation_position))
				covered_entry = menu_intro.current_animation_position >= 3.80
			elif reveal_remaining > 0.0:
				comfort.shade(smoothstep(0.0, REVEAL_SECONDS, reveal_remaining))
				if playing: reveal_remaining = maxf(0.0, reveal_remaining - minf(.025, delta))
		if is_instance_valid(afterlife):
			afterlife.update(playing, delta, prefs.values.fade)
			station_frame = afterlife.station
			comfort.shade(afterlife.fade)
		if ending:
			if not ending_calibrated: end_start = Transform3D(Basis(Vector3.UP, _yaw(head.global_transform.basis)), head.global_position)
			if playing: end_time += delta
			if finale.in_car():
				var car_units := view_station.units * Finale.CAR_UNITS_RATIO
				if not is_equal_approx(car_units, XRServer.world_scale):
					var ratio := car_units / XRServer.world_scale
					XRServer.world_scale = car_units
					calibration.origin *= ratio
					rig.get_node("LeftGlove").rescale_for_scene(ratio)
					rig.get_node("RightGlove").rescale_for_scene(ratio)
			station_frame = finale.camera_frame(delta if playing else 0.0)
			if prefs.values.fade and not finale.in_car():
				# Hold the current seat through the long scripted pan, then cover
				# the change of set. The native ending still owns music and score.
				station_frame = end_start
				comfort.shade(smoothstep(9.9,10.6,end_time))
		elif view_station != null:
			var can_interact := playing
			var was_arriving := view_station.arriving
			var choosing: bool = is_instance_valid(world_pointer) and is_instance_valid(world_pointer.choices) and world_pointer.choices.visible
			var can_drive := can_interact and not was_arriving and not choosing
			var move: Vector2 = rig.get_node("Left").primary_stick(can_drive and not view_station.table_locked, ViewStation.DEADZONE)
			var turn: Vector2 = rig.get_node("Right").primary_stick(can_drive, ViewStation.DEADZONE)
			_turn(turn.x, delta, head)
			station_frame = view_station.update(move, delta, head.global_transform.basis.z, can_interact)
			if not was_arriving and view_station.arriving and can_interact:
				view_station.start_from_eye(head.global_position, _yaw(head.global_transform.basis))
				_calibrate(head)
				station_frame = view_station.station
			if view_station.table_locked:
				station_frame = prefs.seat(view_station.desk, view_station.units)
			elif view_station.arriving:
				var progress := view_station.arrival_elapsed / ViewStation.ARRIVAL_SECONDS
				var seat := prefs.seat(view_station.desk, view_station.units)
				if view_station.comfort_cut:
					if progress >= .5: station_frame = seat
					comfort.transition(progress)
				else:
					station_frame.origin += (seat.origin - view_station.desk.origin) * smoothstep(0,1,progress)
		if paused and is_instance_valid(comfort): comfort.hide()
		if focused and needs_anchor:
			var tracker := XRServer.get_tracker(&"head")
			if tracker != null and tracker.has_pose(&"default"):
				_calibrate(head)
				_align(station_frame, calibration)
				needs_anchor = false
				print("[TableVR] head calibrated")
		elif (view_station != null or is_instance_valid(afterlife)) and not needs_anchor and not ending:
			_align(station_frame, calibration)
		if ending and focused and not needs_anchor:
			if not ending_calibrated:
				_calibrate(head)
				ending_calibrated = true
			var frame := station_frame.basis * Basis(Vector3.UP, -_yaw(calibration.basis))
			rig.global_transform = Transform3D(frame, station_frame.origin - frame * calibration.origin)
		if is_instance_valid(finale):
			finale.present(playing, rig.get_node("RightGlove"))
		haptics.set_active(playing)
		if is_instance_valid(action_feedback): action_feedback.update(playing and not ending)
		var bound := cuffs.update(playing and not ending) if is_instance_valid(cuffs) else false
		var wrists_at_rail := bound and is_instance_valid(cuffs.second) and cuffs.second.visible
		if wrists_at_rail and not wrists_were_at_rail:
			haptics.cue(&"cuffs")
		wrists_were_at_rail = wrists_at_rail
		rig.get_node("Left").sample(playing and not bound)
		rig.get_node("Right").sample(playing and not bound)
		rig.get_node("LeftGlove").sample(playing or (paused and ready))
		rig.get_node("RightGlove").sample(playing or (paused and ready))
		var holding := false
		if playing and is_instance_valid(world_pointer) and is_instance_valid(world_pointer.full_input):
			holding = world_pointer.full_input.present()
		if not paused and (holding or not prefs.values.beam or (view_station != null and not view_station.table_locked and view_station.opened[0])):
			rig.get_node("Right/Direction").hide()
		if is_instance_valid(menu_panel):
			if menu_panel is ScreenMode: menu_panel.update_screen(playing)
			elif is_instance_valid(pause_menu) and pause_menu.at_title:
				if paused or settings_were_open: menu_panel.visible = not paused
			menu_panel.update_pointer(playing)
		if is_instance_valid(world_pointer):
			if is_instance_valid(afterlife):
				world_pointer.set_active(playing and afterlife.manager.intbranch_heavendoor.interactionAllowed)
			else:
				world_pointer.set_active(playing and not ending and not bound and view_station.sequence < 0)
		if is_instance_valid(table_text):
			table_text.set_active(playing and not ending and view_station.table_locked)
		if is_instance_valid(hall_light):
			hall_light.visible = not view_station.table_locked and not ending
			stair_light.visible = hall_light.visible
		if is_instance_valid(air): air.visible = prefs.values.dust and playing and not ending and view_station.table_locked
		if is_instance_valid(player_impact):
			player_impact.in_ending = ending
			player_impact.set_active(playing)


func _watch_transition(source: Signal, callback: Callable) -> void:
	if source.is_connected(callback): return
	source.connect(callback)
	transition_hooks.append({"source": source, "callback": callback})


func _lobby_loading(clip: StringName) -> void:
	# Presentation-only signal. Never join, start or defer a network match.
	if clip == &"show": loader.start(MP_SCENES[1],MP_SCENES[0])


func _destination(path: String) -> void:
	if not loader.active: warm_path = path


func _watch_frames(scene: Node) -> void:
	var now := Time.get_ticks_msec()
	var gap := now - last_frame
	if focused and last_frame > 0 and gap >= 80 and now - last_report >= 2000:
		print("[TableVR] frame gap ", gap, " ms entering " if scene != inspected_scene else " ms in ", scene.scene_file_path.get_file())
		last_report = now
	last_frame = now


func _attach(scene: Node, camera: Camera3D) -> void:
	var in_game := scene.scene_file_path == MAIN
	var interaction := scene.get_node_or_null("standalone managers/interaction manager")
	if (in_game or scene.scene_file_path == HEAVEN) and (interaction == null or interaction.get("mouseRay") != camera or not interaction.has_method("MainInteractionEvent")):
		print("[TableVR] unsupported main interaction layout")
		return
	if scene.scene_file_path == HEAVEN:
		var heaven := scene.get_node_or_null("standalone managers/heaven manager")
		if heaven == null or heaven.buttonArray.size() != 2 or not heaven.animator.has_animation("move"):
			print("[TableVR] unsupported final defeat layout")
			return
	if in_game:
		var world_size = ProjectSettings.get_setting("buckshot_vr/world_size", DEFAULT_WORLD_SIZE)
		var units := gameplay_units_per_metre(world_size)
		view_station = ViewStation.new()
		if not view_station.bind(scene, camera, units):
			view_station = null
			print("[TableVR] unsupported camera station layout")
			return
	base_camera = camera
	viewport = camera.get_viewport()
	saved_scale = XRServer.world_scale
	if in_game:
		XRServer.world_scale = view_station.units
		print("[TableVR] gameplay world size ", snappedf(WorldPointer.UNITS_PER_METRE / view_station.units, .001))
	rig = RIG.instantiate()
	scene.add_child(rig)
	haptics = Haptics.new()
	rig.add_child(haptics)
	haptics.mount(rig)
	if in_game or scene.scene_file_path in [HEAVEN, MENU, MP_SCENES[0]]:
		comfort = Comfort.new()
		rig.get_node("Head").add_child(comfort)
	reveal_remaining = REVEAL_SECONDS if covered_entry and (in_game or scene.scene_file_path == MP_SCENES[0]) else 0.0
	covered_entry = false
	_align(view_station.station if in_game else camera.global_transform, Transform3D.IDENTITY)
	rig.get_node("Head").make_current()
	viewport.use_xr = true
	var ui := camera.get_node_or_null("dialogue UI")
	if in_game or scene.scene_file_path == MENU:
		grade = RetailGrade.new()
		if grade.mount(camera):
			print("[TableVR] retail posterization enabled")
	if in_game:
		action_feedback = ActionFeedback.new()
		rig.add_child(action_feedback)
		if action_feedback.mount(scene):
			action_feedback.feedback.connect(haptics.cue)
		else:
			action_feedback.queue_free()
			action_feedback = null
		finale = Finale.new()
		rig.add_child(finale)
		if not finale.mount(camera, interaction):
			finale.queue_free()
			finale = null
		var exit_node := camera.get_node_or_null("dialogue UI/hold to exit label/hold to exit")
		if exit_node != null and exit_node.has_method("ExitGame"):
			_mount_settings(exit_node)
		cuffs = Cuffs.new()
		rig.add_child(cuffs)
		if not cuffs.mount(scene, rig):
			cuffs.queue_free()
			cuffs = null
			print("[TableVR] cuff layout unavailable")
		# A dim warm bounce at the railing separates the hands and the
		# bystander from the dark club. It never follows the head.
		var ember := scene.get_node_or_null("smoking dude/particle_smoking dude") as Node3D
		if ember != null:
			hall_light = OmniLight3D.new()
			rig.add_child(hall_light)
			hall_light.top_level = true
			hall_light.global_position = ember.global_position + Vector3(-4.4,1.5,-7.2)
			hall_light.omni_range = 17.0
			hall_light.omni_attenuation = .85
			hall_light.light_color = Color(1,.57,.34)
			hall_light.light_energy = 1.55
			hall_light.hide()
			# Cool bounce from below the walkway, between the first door
			# and the railing. Local lights never illuminate the table.
			stair_light = OmniLight3D.new()
			rig.add_child(stair_light)
			stair_light.top_level = true
			stair_light.global_position = view_station.centers[0].lerp(ember.global_position,.39) + Vector3(0,6.0,-7.0)
			stair_light.omni_range = 34.0
			stair_light.omni_attenuation = .70
			stair_light.light_color = Color(.62,.71,1)
			stair_light.light_energy = 1.3
			stair_light.hide()
		air = TableAir.new()
		rig.add_child(air)
		air.mount(view_station.desk, view_station.units)
		table_text = TableText.new()
		rig.add_child(table_text)
		if not table_text.mount(scene, view_station.desk, view_station.units):
			table_text.queue_free()
			table_text = null
			print("[TableVR] text layout unavailable")
		else:
			table_text.seconds_left.connect(haptics.countdown)
		world_pointer = WorldPointer.new()
		rig.add_child(world_pointer)
		world_pointer.mount(camera, interaction, rig.get_node("Right"))
		world_pointer.target_entered.connect(haptics.cue.bind(&"hover"))
		world_pointer.selected.connect(haptics.world_press)
		world_pointer.near_selected.connect(haptics.near_press)
		var near_input := NearInput.new()
		world_pointer.add_child(near_input)
		near_input.mount(world_pointer, rig, view_station)
		world_pointer.near_input = near_input
		var full := FullInput.new()
		world_pointer.add_child(full)
		full.mount(world_pointer,rig,prefs,haptics)
		world_pointer.full_input = full
		var choices := preload("res://mods-unpacked/TableVR-Bootstrap/choice_panel.gd").new()
		world_pointer.add_child(choices)
		if choices.mount(world_pointer,rig.get_node("Head")):
			world_pointer.choices = choices
		else:
			choices.queue_free()
			print("[TableVR] native choice layout unavailable")
		if reveal_remaining > 0 and DisplayServer.get_name() != "headless":
			comfort.shade(1.0)
			var first := preload("res://mods-unpacked/TableVR-Bootstrap/first_frame.gd").new()
			first.prepare(rig.get_node("Head"), table_text, interaction, full.guide)
		if is_instance_valid(action_feedback):
			action_feedback.feedback.connect(full.handoff.on_feedback)
		view_station.kick_contact.connect(haptics.cue.bind(&"kick"))
		dealer_impact = DealerImpact.new()
		rig.add_child(dealer_impact)
		if not dealer_impact.mount(scene):
			dealer_impact.queue_free()
			dealer_impact = null
			print("[TableVR] dealer impact layout unavailable")
		player_impact = PlayerImpact.new()
		rig.get_node("Head").add_child(player_impact)
		if not player_impact.mount(scene):
			player_impact.queue_free()
			player_impact = null
			print("[TableVR] player impact layout unavailable")
		else:
			player_impact.player_hit.connect(haptics.cue.bind(&"hit"))
			player_impact.player_hit.connect(full.handoff.on_feedback.bind(&"hit"))
			player_impact.revived.connect(haptics.cue.bind(&"revival"))
			player_impact.heartbeat.connect(haptics.heartbeat)
	elif scene.scene_file_path == HEAVEN:
		afterlife = Afterlife.new()
		rig.add_child(afterlife)
		afterlife.mount(scene, camera, rig.get_node("Right"))
		afterlife.feedback.connect(haptics.cue)
		# The native retry fades to black for 3.12 seconds, then passes
		# through an intermediate scene before rebuilding the room.
		_watch_transition(afterlife.manager.buttonArray[0].is_pressed, loader.start.bind(MAIN,HEAVEN))
		world_pointer = WorldPointer.new()
		rig.add_child(world_pointer)
		world_pointer.mount(camera, interaction, rig.get_node("Right"))
		world_pointer.target_entered.connect(haptics.cue.bind(&"hover"))
		world_pointer.selected.connect(haptics.world_press)
		world_pointer.marker_size = .24
	elif scene.scene_file_path in MP_SCENES:
		menu_panel = ScreenMode.new()
		rig.add_child(menu_panel)
		menu_panel.mount_screen(scene, camera, rig.get_node("Right"))
		menu_panel.halo.visible = prefs.values.glow
		if scene.scene_file_path == MP_SCENES[0]:
			var lobby := scene.get_node_or_null("standalone managers/lobby ui")
			var animation := lobby.get("animator_game_start") as AnimationPlayer if lobby else null
			if animation and animation.has_animation("show"):
				_watch_transition(animation.animation_started, _lobby_loading)
		menu_panel.feedback.connect(haptics.cue)
	elif ui != null and ui.has_node("menu ui"):
		var menu := scene.get_node_or_null("standalone managers/menu manager")
		if menu != null and menu.get("viewing_intro") == true and menu.has_method("SkipIntro"):
			menu.SkipIntro()
		menu_panel = MenuPanel.new()
		rig.add_child(menu_panel)
		menu_panel.mount(ui.get_node("menu ui"), camera, rig.get_node("Right"))
		menu_panel.feedback.connect(haptics.cue)
		if scene.scene_file_path == MENU:
			if lobby_filter == null: lobby_filter = ScreenMode.prepare_filter()
			loader.started = 0
			if not loader.active: warm_path = MAIN
			# The two buttons share the same transition clip and duration.
			if menu != null and menu.buttons.size() > 22:
				_mount_settings(null)
				pause_menu.at_title = true
				pause_menu.title_manager = menu
				menu_panel.add_options(menu)
				menu_panel.options_requested.connect(pause_menu.show_pause)
				_watch_transition(menu.buttons[0].is_pressed, _destination.bind(MAIN))
				_watch_transition(menu.buttons[22].is_pressed, _destination.bind(MP_SCENES[0]))
			menu_intro = scene.get_node_or_null("animator_intro")
			menu_bullets = MenuBullets.new()
			rig.add_child(menu_bullets)
			if not menu_bullets.mount(scene):
				menu_bullets.queue_free()
				menu_bullets = null
				print("[TableVR] menu casing layout unavailable")
	_settings("")
	needs_anchor = true
	# The rig is the last scene child and leaves before native UI/cameras.
	# Release captured GUI state while those original nodes are still in-tree.
	rig.tree_exiting.connect(_scene_exiting)
	scene.tree_exiting.connect(_scene_exiting)
	print("[TableVR] rig attached ", scene.scene_file_path)


func gameplay_units_per_metre(world_size: Variant) -> float:
	var ratio := DEFAULT_WORLD_SIZE
	if (world_size is float or world_size is int) and is_finite(float(world_size)):
		ratio = clampf(float(world_size), 0.80, 1.20)
	return WorldPointer.UNITS_PER_METRE / ratio


func _align(station_frame: Transform3D, head_local: Transform3D) -> void:
	var yaw := _yaw(station_frame.basis) - _yaw(head_local.basis) + stick_yaw
	var level := Basis(Vector3.UP, yaw)
	rig.global_transform = Transform3D(level, station_frame.origin + turn_shift - level * head_local.origin)


func _yaw(frame: Basis) -> float:
	if Vector2(frame.z.x, frame.z.z).length_squared() < 0.0001:
		return atan2(-frame.x.z, frame.x.x)
	return atan2(frame.z.x, frame.z.z)


func _calibrate(head: XRCamera3D) -> void:
	calibration = head.transform
	stick_yaw = 0.0
	turn_shift = Vector3.ZERO


func _mount_settings(exit_node: Node) -> void:
	pause_menu = PauseMenu.new()
	rig.add_child(pause_menu)
	pause_menu.prefs = prefs
	pause_menu.mount(rig, exit_node)
	pause_menu.recenter.connect(_recenter)
	pause_menu.changed.connect(_settings)
	pause_menu.tick.connect(haptics.menu_tick)


func _settings(key: String) -> void:
	haptics.impacts = prefs.values.impacts / 100.0
	haptics.actions = prefs.values.actions / 100.0
	if key in ["actions","impacts"] and focused: haptics.preview(key == "impacts")
	if view_station != null and is_instance_valid(world_pointer):
		if is_instance_valid(finale) and key in ["","reach","height","Reset seat"]:
			finale.prepare_delivery(prefs.seat(view_station.desk,view_station.units),view_station.units)
		view_station.speed = prefs.values.speed / 100.0
		view_station.comfort_cut = prefs.values.fade
		world_pointer.near_input.enabled_touch = prefs.values.touch
		world_pointer.assist = prefs.values.assist
		if is_instance_valid(world_pointer.full_input):
			world_pointer.full_input.guide.text_scale = prefs.values.text / 100.0
		if is_instance_valid(table_text):
			for label in [table_text.dialogue, table_text.timer]:
				label.pixel_size = .00088 * view_station.units * prefs.values.text / 100.0
	if key == "turn": snap_ready = false


func _recenter() -> void:
	var head: XRCamera3D = rig.get_node("Head")
	_calibrate(head)
	if is_instance_valid(finale) and finale.active and not finale.in_car():
		end_start = Transform3D(Basis(Vector3.UP, _yaw(head.global_transform.basis)), head.global_position)


func _turn(axis: float, delta: float, head: XRCamera3D) -> void:
	if absf(axis) <= ViewStation.DEADZONE:
		snap_ready = true
		return
	var strength := inverse_lerp(ViewStation.DEADZONE, 1.0, minf(1.0, absf(axis)))
	var angle := -signf(axis) * deg_to_rad(prefs.values.turn_rate) * strength * minf(delta, .05)
	if prefs.values.turn != 0:
		if not snap_ready or absf(axis) < .68: return
		snap_ready = false
		angle = -signf(axis) * deg_to_rad(15.0 * prefs.values.turn)
	# Rotate about the current head even if the player has leaned away from calibration.
	var lean := rig.global_transform.basis * (head.position - calibration.origin)
	turn_shift += lean - lean.rotated(Vector3.UP, angle)
	stick_yaw = wrapf(stick_yaw + angle, -PI, PI)


func _set_focus(value: bool) -> void:
	if focused != value:
		print("[TableVR] session focused=", value)
	focused = value
	last_frame = 0
	if not value and is_instance_valid(rig):
		haptics.set_active(false)
		if is_instance_valid(pause_menu):
			pause_menu.update(false)
		if is_instance_valid(finale):
			finale.continue_armed = false
		if is_instance_valid(cuffs):
			cuffs.update(false)
		if is_instance_valid(table_text):
			table_text.set_active(false)
		if is_instance_valid(player_impact):
			player_impact.set_active(false)
		if is_instance_valid(action_feedback): action_feedback.update(false)
		if is_instance_valid(menu_panel) and menu_panel is ScreenMode: menu_panel.update_screen(false)
		rig.get_node("Left").sample(false)
		rig.get_node("Right").sample(false)
		rig.get_node("LeftGlove").sample(false)
		rig.get_node("RightGlove").sample(false)
		if is_instance_valid(world_pointer):
			world_pointer.set_active(false)


func _request_anchor() -> void:
	needs_anchor = true


func _stop_session() -> void:
	_set_focus(false)
	stopped = true
	_detach()
	lobby_filter = null
	loader.room = null
	inspected_scene = null


func _begin_session() -> void:
	stopped = false
	_request_anchor()


func _scene_exiting() -> void:
	_detach(true)


func _detach(leaving_scene := false) -> void:
	if not is_instance_valid(viewport):
		return
	for hook in transition_hooks:
		var source: Signal = hook.source
		if is_instance_valid(source.get_object()) and source.is_connected(hook.callback):
			source.disconnect(hook.callback)
	transition_hooks.clear()
	if is_instance_valid(pause_menu):
		pause_menu.close_pause()
	pause_menu = null
	if is_instance_valid(finale): finale.unmount(leaving_scene)
	finale = null
	ending_calibrated = false
	if is_instance_valid(action_feedback): action_feedback.unmount()
	action_feedback = null
	if is_instance_valid(haptics):
		haptics.set_active(false)
		haptics = null
	if is_instance_valid(cuffs):
		cuffs.unmount()
		cuffs = null
	wrists_were_at_rail = false
	if is_instance_valid(table_text):
		table_text.unmount()
		table_text = null
	if is_instance_valid(menu_bullets):
		menu_bullets.unmount()
		menu_bullets = null
	if is_instance_valid(menu_panel):
		if menu_panel is ScreenMode: base_camera = menu_panel.desktop
		menu_panel.unmount(leaving_scene)
		menu_panel = null
	if is_instance_valid(world_pointer):
		world_pointer.unmount()
		# The scene camera may already be outside the tree when scene.tree_exiting fires.
		viewport.canvas_cull_mask = world_pointer.old_canvas_mask
		world_pointer = null
	if is_instance_valid(afterlife): afterlife.unmount()
	afterlife = null
	comfort = null
	menu_intro = null
	end_time = 0.0
	snap_ready = false
	if is_instance_valid(player_impact):
		player_impact.unmount()
		player_impact = null
	if grade != null:
		grade.unmount()
		grade = null
	if is_instance_valid(dealer_impact):
		dealer_impact.unmount()
		dealer_impact = null
	if view_station != null:
		view_station.unbind()
	XRServer.world_scale = saved_scale
	viewport.use_xr = false
	if not leaving_scene and is_instance_valid(base_camera) and base_camera.is_inside_tree():
		base_camera.make_current()
	if is_instance_valid(rig):
		if rig.tree_exiting.is_connected(_scene_exiting): rig.tree_exiting.disconnect(_scene_exiting)
		var scene := rig.get_parent()
		if is_instance_valid(scene) and scene.tree_exiting.is_connected(_scene_exiting):
			scene.tree_exiting.disconnect(_scene_exiting)
		rig.get_node("Left").sample(false)
		rig.get_node("Right").sample(false)
		if not leaving_scene: rig.queue_free()
	rig = null
	hall_light = null
	stair_light = null
	air = null
	view_station = null
	stick_yaw = 0.0
	turn_shift = Vector3.ZERO
	base_camera = null
	viewport = null
	print("[TableVR] rig detached")


func _exit_tree() -> void:
	_detach()
	loader.finish()
	lobby_filter = null
