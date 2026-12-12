extends "res://mods-unpacked/TableVR-Bootstrap/menu_panel.gd"

# Compatibility presentation for the separate multiplayer scene family.
# The native game retains Steam, UI, turn permissions and action dispatch.
const SCREEN_LAYER := 1 << 19
const RAY_SCRIPT := "res://multiplayer/scripts/user scripts/MP_MouseRaycast.gd"
const VHS := "res://multiplayer/misc/vhs3.gdshader"
const LIGHT_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;
uniform sampler2D frame : source_color, filter_linear, repeat_disable;

varying vec3 spill;
void vertex() {
	// Low frequency colour on a coarse grid. This costs a fixed number
	// of reads per vertex instead of a blur at headset resolution.
	vec2 p = (UV - 0.5) * vec2(1.62, 2.10);
	vec2 q = clamp(p, vec2(-0.355), vec2(0.355)) + 0.5;
	vec3 light = vec3(0.0);
	for (int i = 0; i < 64; i++) {
		float a = float(i) * 2.399963;
		vec2 sample_uv = q + vec2(cos(a), sin(a)) * sqrt(float(i) + 0.5) * vec2(0.018, 0.032);
		light += textureLod(frame, sample_uv, 0.0).rgb;
	}
	spill = min(sqrt(light / 64.0) * 0.17, vec3(0.080));
}
void fragment() {
	vec2 edge = abs((UV - 0.5) * vec2(1.62, 2.10)) - 0.5;
	if (max(edge.x, edge.y) < 0.0) { discard; }
	float r = length(max(edge, vec2(0.0)) * vec2(1.77778, 1.0));
	float fade = 1.0 - smoothstep(0.0, 0.53, r);
	ALBEDO = vec3(0.002, 0.006, 0.004) + spill;
	ALPHA = fade * fade;
}
"""
var halo: MeshInstance3D
var old_2d := true
var center_armed := false
var desktop: Camera3D
var capture: Camera3D
var head: XRCamera3D
var old_process := {}
var menu_armed := false
var menu_down := false
var allowed := false
var station := Transform3D.IDENTITY
var look_down := false
var look_armed := false

# The stock lobby passes a screen texture as a sampler function argument.
# In multiview that sampler is an array. Keep the retail filter, but reference
# its global uniform directly. Cache the adapted resource only for this process.
static func prepare_filter() -> Shader:
	if ResourceLoader.has_cached(VHS) or not FileAccess.file_exists(VHS): return null
	var source := FileAccess.get_file_as_string(VHS)
	if not source.contains("vhx_tex_2D(sampler2D tex,") or not source.contains("texture(tex,"): return null
	var shader := Shader.new()
	shader.code = source.replace("vhx_tex_2D(sampler2D tex,", "vhx_tex_2D(").replace("texture(tex,", "texture(screen_texture,").replace("vhx_tex_2D(screen_texture,", "vhx_tex_2D(")
	shader.take_over_path(VHS)
	return shader

func mount_screen(scene: Node, camera: Camera3D, right: XRController3D) -> void:
	super.mount(scene, camera, right)
	desktop = camera
	station = camera.global_transform
	head = get_parent().get_node("Head")
	head.cull_mask = SCREEN_LAYER
	var backdrop := Environment.new()
	backdrop.background_mode = Environment.BG_COLOR
	backdrop.background_color = Color(.008, .008, .008)
	head.environment = backdrop
	surface.disable_3d = false
	surface.transparent_bg = false
	surface.world_3d = root_view.world_3d
	# Include dynamically created lobby controls and the active player's UI.
	surface.canvas_cull_mask = original_mask
	capture = Camera3D.new()
	surface.add_child(capture)
	capture.make_current()
	# Put desktop UI and music at their intended distance from the listener,
	# independently of the size of the XR swapchain.
	old_2d = root_view.audio_listener_enable_2d
	surface.audio_listener_enable_2d = true
	root_view.audio_listener_enable_2d = false
	halo = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH * 1.62, HEIGHT * 2.10)
	quad.subdivide_width = 16
	quad.subdivide_depth = 10
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = LIGHT_SHADER
	material.set_shader_parameter("frame", surface.get_texture())
	quad.material = material
	halo.mesh = quad
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)
	for visual in get_parent().find_children("*", "VisualInstance3D", true, false):
		visual.layers = SCREEN_LAYER
	center()
	update_screen(false)
	print("[TableVR] multiplayer screen mode attached")

func center() -> void:
	var basis_head := head.global_transform.basis
	var z := basis_head.z
	var yaw := atan2(z.x, z.z) if Vector2(z.x,z.z).length_squared() > .001 else atan2(-basis_head.x.z,basis_head.x.x)
	var level := Basis(Vector3.UP, yaw)
	global_transform = Transform3D(level, head.global_position - level.z * 1.16)

func update_screen(value: bool) -> void:
	if value and not allowed: center()
	allowed = value
	# A newly spawned local user or outro can select another native camera.
	var selected := root_view.get_camera_3d()
	if selected != null and selected != head: desktop = selected
	if is_instance_valid(desktop):
		capture.global_transform = desktop.global_transform
		for property in [&"projection", &"keep_aspect", &"fov", &"size", &"frustum_offset", &"h_offset", &"v_offset", &"near", &"far", &"environment", &"attributes"]:
			capture.set(property, desktop.get(property))
		capture.cull_mask = desktop.cull_mask & ~SCREEN_LAYER
		if desktop.get_script() != null and desktop.get_script().resource_path == RAY_SCRIPT:
			if not old_process.has(desktop):
				old_process[desktop] = desktop.is_processing()
				desktop.set_process(false)
			_update_ray()
	if not head.is_current(): head.make_current()
	var left: XRController3D = get_parent().get_node("LeftGlove")
	var tracked := left.get_has_tracking_data()
	var pressed_menu := left.is_button_pressed(&"menu_button")
	var tracker := XRServer.get_tracker(left.tracker)
	if tracker != null and tracker.profile == "/interaction_profiles/valve/index_controller":
		pressed_menu = pressed_menu or left.is_button_pressed(&"primary_click")
	if not allowed or not tracked:
		menu_armed = false
		if menu_down: _menu_event(false)
	elif not pressed_menu:
		menu_armed = true
		if menu_down: _menu_event(false)
	elif menu_armed and not menu_down:
		menu_armed = false
		_menu_event(true)
	var right: XRController3D = get_parent().get_node("RightGlove")
	var center_pressed := right.is_button_pressed(&"primary_click")
	if not allowed or not right.get_has_tracking_data():
		center_armed = false
	elif not center_pressed:
		center_armed = true
	elif center_armed:
		center_armed = false
		center()
		feedback.emit(&"key")
	var grip := right.get_float(&"grip")
	if not allowed or not right.get_has_tracking_data():
		look_armed = false
		if look_down: _look_event(false)
	elif grip < .30:
		look_armed = true
		if look_down: _look_event(false)
	elif grip > .65 and look_armed and not look_down:
		look_armed = false
		_look_event(true)

func _look_event(down: bool) -> void:
	look_down = down
	var event := InputEventAction.new()
	event.action = &"free look toggle"
	event.pressed = down
	root_view.push_input(event, true)

func _menu_event(down: bool) -> void:
	menu_down = down
	var event := InputEventAction.new()
	event.action = &"exit game"
	event.pressed = down
	root_view.push_input(event, true)

func _update_ray() -> void:
	if not desktop.is_inside_tree() or not capture.is_inside_tree(): return
	if desktop.get_script() == null or desktop.get_script().resource_path != RAY_SCRIPT: return
	if not is_instance_valid(desktop.properties) or not is_instance_valid(desktop.properties.interaction): return
	if not allowed or last_pixel == OUTSIDE or not desktop.properties.is_active or not desktop.getting_selection:
		desktop.result = {}
	else:
		# The native ray camera belongs to the XR viewport. Use the screen camera's
		# projection for 960x540 mouse coordinates, keeping native hover/dispatch.
		var start := capture.project_ray_origin(last_pixel)
		var end := start + capture.project_ray_normal(last_pixel) * 20000.0
		desktop.result = desktop.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start, end))
	desktop.properties.interaction.CheckPickupLerp()
	desktop.properties.interaction.CheckInteractionBranch()

func _send_gui(event: InputEvent) -> void:
	if is_instance_valid(desktop) and is_instance_valid(capture): _update_ray()
	super._send_gui(event)

func unmount(leaving_scene := false) -> void:
	if is_instance_valid(root_view):
		root_view.audio_listener_enable_2d = old_2d
	if menu_down and is_instance_valid(root_view): _menu_event(false)
	if look_down and is_instance_valid(root_view): _look_event(false)
	# On explicit detach, release the shared world while the viewport is live.
	# In tree_exiting its children have already left. Replacing worlds on a
	# detached SubViewport can crash the 4.1.1 renderer during scene changes.
	if is_instance_valid(surface) and surface.is_inside_tree():
		surface.audio_listener_enable_2d = false
		surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if is_instance_valid(capture):
			capture.clear_current(false)
			capture.environment = null
		surface.world_3d = World3D.new()
		_release_canvas()
	for camera in old_process:
		if is_instance_valid(camera): camera.set_process(old_process[camera])
	old_process.clear()
	super.unmount(leaving_scene)
	if not leaving_scene and is_instance_valid(desktop) and desktop.is_inside_tree(): desktop.make_current()
