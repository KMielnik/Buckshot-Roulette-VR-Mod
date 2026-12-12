extends Node3D

const GLYPH_SHADER := """
	shader_type spatial;
	render_mode unshaded, depth_test_disabled, cull_disabled;
	uniform sampler2D score : source_color, filter_linear, repeat_disable;
	void fragment() {
		vec4 glyph = texture(score, UV);
		vec2 pixel = 2.0 / vec2(textureSize(score, 0));
		float edge = 0.0;
		for (int x = -1; x <= 1; x++) {
			for (int y = -1; y <= 1; y++) {
				edge = max(edge, texture(score, UV + pixel * vec2(float(x), float(y))).a);
			}
		}
		ALPHA = max(glyph.a, edge * 0.94);
		ALBEDO = glyph.rgb * glyph.a / max(ALPHA, 0.001);
	}
	"""

const HUD_LAYER := 1 << 17
const UNLOCK_LAYER := 1 << 18
const PAN := &"pan to brief"
const CAR_CLIP := &"camera loop car"
# From corresponding latch centres in Steam 2.2.0.6: 0.562 vs 4.209 units.
const CAR_UNITS_RATIO := 0.1335
var ending: Node
var brief: Node
var desk_camera: Camera3D
var active := false
var opened_lid := false
var panel: MeshInstance3D
var surface: SubViewport
var old_layers := {}
var entry := Transform3D.IDENTITY
var blend := 0.0
var continue_armed := false
var score_retired := false
var unlock_retired := false
var shared_canvas := false
var car_frame := Transform3D.IDENTITY
var car_anchored := false
var cash: Label
var payout_position := Vector2.ZERO
var payout_pivot := Vector2.ZERO
const CASE_REACH_M := .43
const DELIVERY := &"move to table"
var travel: Animation
var original_library: AnimationLibrary
var local_library: AnimationLibrary
var last_key := 0
var motion_track := -1
var stop_at := 0.0
var original_stop := Vector3.ZERO
var tray_shift := Vector3.ZERO
var delivered := false

func mount(camera: Camera3D, interaction: Node) -> bool:
	desk_camera = camera
	brief = interaction.get("brief")
	if brief == null: return false
	ending = brief.get("ending")
	if ending == null or ending.cam.cam != camera or not ending.animator_pan.has_animation(PAN):
		return false
	if ending.uiparent == null or ending.unlocker.ui == null or not ending.animator_cam.has_animation(CAR_CLIP):
		return false
	ending.animator_pan.animation_started.connect(_started)
	if ending.animator_pan.current_animation == PAN or ending.animator_cam.current_animation == CAR_CLIP:
		_started(PAN)
	return true

# The motor is the root mesh. Extending only the child tray leaves the
# visible motor behind. Give this scene its own copy of the position track
# before playback. The animation player still owns the entire movement.
func prepare_delivery(seat: Transform3D, units: float) -> void:
	var player: AnimationPlayer = brief.anim_machine
	var motor := brief.parent_machine as Node3D
	if active or delivered or not motor or motor.visible or not player or player.is_playing(): return
	if travel == null:
		if player.get_node_or_null(player.root_node) != motor or not player.has_animation_library(&""): return
		for child in [brief.intbranch_L,brief.intbranch_R,brief.anim_lid]:
			if not motor.is_ancestor_of(child): return
		var stock := player.get_animation_library(&"")
		if not stock.has_animation(DELIVERY): return
		var clip := stock.get_animation(DELIVERY)
		motion_track = clip.find_track(".:position", Animation.TYPE_VALUE)
		if motion_track < 0: return
		last_key = clip.track_get_key_count(motion_track)-1
		if last_key < 1: return
		original_stop = clip.track_get_key_value(motion_track,last_key)
		stop_at = clip.track_get_key_time(motion_track,last_key)
		var unique := AnimationLibrary.new()
		travel = clip.duplicate() as Animation
		for name in stock.get_animation_list():
			unique.add_animation(name,travel if name == DELIVERY else stock.get_animation(name))
		player.remove_animation_library(&"")
		if player.add_animation_library(&"",unique) != OK:
			player.add_animation_library(&"",stock)
			travel = null
			return
		local_library = unique
		original_library = stock
	var frame := motor.get_parent_node_3d().global_transform
	var delta := frame * original_stop - motor.global_position
	var at: Vector3 = brief.intbranch_L.get_parent().global_position + delta
	var distance := (seat.origin - at).dot(seat.basis.z)
	tray_shift = seat.basis.z * clampf(distance - CASE_REACH_M * units, 0, units * 1.25)
	travel.track_set_key_value(motion_track,last_key,original_stop + frame.basis.inverse() * tray_shift)

func deliver_case() -> void:
	if active or delivered or travel == null or not brief.parent_machine.visible: return
	var machine: AnimationPlayer = brief.anim_machine
	delivered = (machine.current_animation == DELIVERY and machine.current_animation_position >= stop_at) or (
		brief.intbranch_L.interactionAllowed or brief.intbranch_R.interactionAllowed)

func _restore_delivery() -> void:
	if not is_instance_valid(brief) or original_library == null: return
	var player := brief.anim_machine as AnimationPlayer
	if not player or not player.has_animation_library(&"") or player.get_animation_library(&"") != local_library: return
	var running := player.current_animation == DELIVERY
	var clock := player.current_animation_position if running else 0.0
	player.remove_animation_library(&"")
	player.add_animation_library(&"",original_library)
	if running and is_inside_tree() and player.is_inside_tree():
		player.play(DELIVERY)
		player.seek(clock,true)
	elif delivered and is_instance_valid(brief.parent_machine):
		brief.parent_machine.position = original_stop
	original_library = null
	local_library = null
	travel = null

func open_if_ready(allowed: bool) -> bool:
	if allowed and not opened_lid and not active and brief.latchRaisedL and brief.latchRaisedR and brief.intbranch_lid.interactionAllowed and not brief.intbranch_lid.interactionInvalid:
		opened_lid = true
		brief.OpenLid()
		return true
	return false

func _started(clip: StringName) -> void:
	if active or clip != PAN: return
	active = true
	var head := get_parent().get_node("Head") as Camera3D
	entry = head.global_transform.orthonormalized()
	# The rig will retain live pitch/roll. The initial base only needs the
	# current heading; carrying headset pitch into it would apply pitch twice.
	var backwards := entry.basis.z
	entry.basis = Basis(Vector3.UP, atan2(backwards.x, backwards.z))
	_make_score_panel()
	print("[TableVR] ending camera handover")

# The AnimationPlayer can report the car clip a frame before it writes
# the first pose. Reading the live camera then would pin us to the table.
func _car_anchor() -> Transform3D:
	var clip: Animation = ending.animator_cam.get_animation(CAR_CLIP)
	var root: Node = ending.animator_cam.get_node_or_null(ending.animator_cam.root_node)
	if root != null and root.get_node_or_null("../Camera") == desk_camera:
		var pos := clip.find_track("../Camera:position", Animation.TYPE_VALUE)
		var rot := clip.find_track("../Camera:rotation", Animation.TYPE_VALUE)
		if pos >= 0 and rot >= 0 and clip.track_get_key_count(pos) and clip.track_get_key_count(rot):
			var first := Transform3D(Basis.from_euler(clip.track_get_key_value(rot,0), desk_camera.rotation_order), clip.track_get_key_value(pos,0))
			var parent := desk_camera.get_parent_node_3d()
			return (parent.global_transform * first if parent else first).orthonormalized()
	return desk_camera.global_transform.orthonormalized()

func camera_frame(delta: float) -> Transform3D:
	blend = minf(1.0, blend + delta / .35)
	var frame := desk_camera.global_transform.orthonormalized()
	# Preserve the original viewing distance during the pan, even with
	# the case closer. The car is a different set and has its own anchor.
	if delivered and not in_car(): frame.origin += tray_shift
	if in_car():
		# Keep the authored placement without inheriting the looping shake.
		if not car_anchored:
			car_frame = _car_anchor()
			car_anchored = true
		frame = car_frame
	return entry.interpolate_with(frame, smoothstep(0.0, 1.0, blend)) if blend < 1.0 else frame

func in_car() -> bool:
	return active and ending.animator_cam.current_animation == CAR_CLIP

func returning() -> bool:
	return active and not ending.isActive

# The native screen fades for three seconds before the scene is replaced.
# Disconnect the shared canvas while both worlds are still alive. A first
# win then needs only the independent unlock layer for its own fade.
func _update_outro() -> bool:
	if not returning(): return false
	if not score_retired and ending.viewblocker.color.a >= .999:
		score_retired = true
		for motion in [ending.animator_cash, ending.animator_congrats, ending.animator_anykey]:
			if is_instance_valid(motion) and motion.is_playing(): motion.pause()
		_release_canvas()
		print("[TableVR] returning to title, score canvas released")
	var unlock: Node = ending.unlocker
	if not score_retired or unlock_retired or unlock.dia.dialogueUI != unlock.ui: return false
	if unlock.ui.self_modulate.a < .035 and unlock.anim.assigned_animation == &"fade":
		unlock_retired = true
		_release_canvas()
		return false
	if not shared_canvas: _share_canvas()
	return true

func present(allowed: bool, hand: XRController3D) -> void:
	if not active: return
	var unlocking := _update_outro()
	panel.visible = allowed and in_car() and (not score_retired or unlocking)
	surface.render_target_update_mode = SubViewport.UPDATE_ALWAYS if panel.visible else SubViewport.UPDATE_DISABLED
	if panel.visible:
		var layer := UNLOCK_LAYER if unlocking else HUD_LAYER
		if surface.canvas_cull_mask != layer:
			surface.canvas_cull_mask = layer
			panel.mesh.material.render_priority = Material.RENDER_PRIORITY_MAX if unlocking else 4
		var frame := car_frame if car_anchored else desk_camera.global_transform.orthonormalized()
		var units := XRServer.world_scale
		panel.global_transform = Transform3D(frame.basis.scaled(Vector3.ONE * units),
			frame * (Vector3(0, 0, -1.45) * units))
	var aim := hand.get_node_or_null("../Right") as XRController3D
	var tracked := hand.get_has_tracking_data() or (aim != null and aim.get_has_tracking_data())
	if not allowed or returning() or not ending.waitingForInput or not tracked:
		continue_armed = false
	elif not hand.is_button_pressed(&"trigger_click"):
		continue_armed = true
	elif continue_armed:
		continue_armed = false
		ending.waitingForInput = false
		ending.ExitGame()

func _make_score_panel() -> void:
	# The payout expands about a distant centre pivot. Its first letters
	# otherwise spend two seconds outside the native canvas. Anchor its
	# scale animation at the left margin, preserving the settled layout.
	if ending.label_array.size() > 5 and ending.label_array[5] is Label:
		cash = ending.label_array[5]
		payout_position = cash.position
		payout_pivot = cash.pivot_offset
		cash.position.x += cash.pivot_offset.x * (1.0 - cash.scale.x)
		cash.pivot_offset.x = 0.0
	surface = SubViewport.new()
	surface.size = Vector2i(960, 540)
	surface.disable_3d = true
	surface.transparent_bg = true
	surface.gui_disable_input = true
	_share_canvas()
	# Unregister from the shared audio world before this viewport dies.
	surface.tree_exiting.connect(_release_canvas)
	surface.canvas_cull_mask = HUD_LAYER
	surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(surface)
	for source in [ending.uiparent, ending.animator_anykey.get_parent(), ending.unlocker.ui]:
		var items = source.find_children("*", "CanvasItem", true, false)
		items.append(source)
		for item in items:
			if not old_layers.has(item):
				old_layers[item] = item.visibility_layer
				item.visibility_layer |= UNLOCK_LAYER if source == ending.unlocker.ui else HUD_LAYER
	# The bright moving car can wash out the original pale lettering. Outline
	# the actual rendered glyphs so transparent parts still show the car.
	var shader := Shader.new()
	shader.code = GLYPH_SHADER
	var ink := ShaderMaterial.new()
	ink.shader = shader
	ink.render_priority = 4
	ink.set_shader_parameter("score", surface.get_texture())
	var quad := QuadMesh.new()
	quad.size = Vector2(1.85, 1.85 * 540.0 / 960.0)
	quad.material = ink
	panel = MeshInstance3D.new()
	panel.mesh = quad
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panel.top_level = true
	panel.hide()
	add_child(panel)

func _share_canvas() -> void:
	surface.world_2d = desk_camera.get_viewport().world_2d
	shared_canvas = true

func _release_canvas() -> void:
	if not shared_canvas or not is_instance_valid(surface) or not surface.is_inside_tree(): return
	shared_canvas = false
	surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
	surface.audio_listener_enable_2d = false
	surface.world_2d = World2D.new()


func unmount(leaving_scene := false) -> void:
	_release_canvas()
	# On a live XR stop, restore the desktop view. On a scene change,
	# writing a Control as it leaves can enqueue redraws after its deletion.
	if not leaving_scene:
		if is_instance_valid(cash):
			cash.pivot_offset = payout_pivot
			cash.position = payout_position
		_restore_delivery()
		for item in old_layers:
			if is_instance_valid(item): item.visibility_layer = old_layers[item]
	cash = null
	if is_instance_valid(ending) and is_instance_valid(ending.animator_pan) and ending.animator_pan.animation_started.is_connected(_started):
		ending.animator_pan.animation_started.disconnect(_started)
	old_layers.clear()
