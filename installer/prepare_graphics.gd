extends SceneTree

# Optional desktop pass for this PC's own shader cache. The normal game
# autoloads run. No gameplay scene is instantiated or added to the tree.
const ROOT := "res://mods-unpacked/TableVR-Bootstrap/"
const ROOMS := {
	"Title": "res://scenes/menu.tscn",
	"Table": "res://scenes/main.tscn",
	"Lobby": "res://multiplayer/scenes/mp_lobby.tscn",
	"Multiplayer": "res://multiplayer/scenes/mp_main.tscn",
}
var assets: Array[Resource] = []
const EFFECTS := {
	"menu_bullets": "SHELL_SHADER",
	"screen_mode": "LIGHT_SHADER",
	"player_impact": "COVER_SHADER",
	"table_air": "DUST_SHADER",
	"pack_action": "EMBER_SHADER",
	"comfort": "FADE_SHADER",
	"finale": "GLYPH_SHADER",
	"dealer_impact": ["FLUID_SHADER","MIST_SHADER"],
}

func _initialize() -> void:
	call_deferred("_prepare")

func _prepare() -> void:
	var globals := root.get_node_or_null("GlobalVariables")
	if globals == null or globals.get("version_to_check") != "v2.2.0.6":
		_fail("Unsupported game version")
		return
	if not ProjectSettings.get_setting("xr/shaders/enabled", false) or DisplayServer.get_name() == "headless":
		_fail("Use the Prepare VR graphics launcher with a Vulkan display")
		return
	var screen := load(ROOT + "screen_mode.gd") as GDScript
	if not screen:
		_fail("The VR mod could not load")
		return
	var filter: Shader = screen.prepare_filter()
	if filter: assets.append(filter)
	root.title = "Buckshot Roulette VR"
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 21)
	label.modulate = Color("ffdb9d")
	root.add_child(label)
	RenderingServer.set_default_clear_color(Color("140e0b"))
	label.text = "PREPARING VR GRAPHICS\n\nHands and effects"
	await RenderingServer.frame_post_draw
	if not _effects():
		_fail("Could not load VR materials")
		return
	await _panels()
	var count := 0
	for key in ROOMS:
		count += 1
		label.text = "PREPARING VR GRAPHICS\n\n%d / %d     %s" % [count, ROOMS.size(), key]
		await RenderingServer.frame_post_draw
		var scene := load(ROOMS[key]) as PackedScene
		if scene == null:
			_fail("Could not load " + key)
			return
		assets.append(scene)
		# Allow renderer jobs queued by these materials to reach disk.
		for frame in 3: await RenderingServer.frame_post_draw
	assets.clear()
	label.text = "VR GRAPHICS READY"
	for frame in 6: await RenderingServer.frame_post_draw
	print("[TableVR] desktop graphics preparation complete")
	quit()

func _effects() -> bool:
	# Read the exact shader strings from the mod already mounted by the
	# loader. Compiling them here keeps their first use out of the headset.
	for key in EFFECTS:
		var script := load(ROOT + key + ".gd") as GDScript
		if script == null: return false
		var names: Array = EFFECTS[key] if EFFECTS[key] is Array else [EFFECTS[key]]
		for name in names:
			var code: String = script.get_script_constant_map().get(name,"")
			if code.is_empty(): return false
			var shader := Shader.new()
			shader.code = code
			var material := ShaderMaterial.new()
			material.shader = shader
			assets.append(material)
	var hand := load("res://multiplayer/instances/main hand instances/main_hand_instance_scene.tscn")
	if hand: assets.append(hand)
	return true

func _panels() -> void:
	# StandardMaterial3D and Label3D generate additional shader variants
	# only at draw time. Draw original geometry into an offscreen viewport.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128,128)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.make_current()
	for i in 4:
		var label := Label3D.new()
		label.no_depth_test = i % 2 == 0
		label.double_sided = i < 2
		label.font_size = 42
		label.text = "VR"
		label.position = Vector3(0,0,-1)
		viewport.add_child(label)
		var material := StandardMaterial3D.new()
		if i == 0:
			material.emission_enabled = true
		else:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if i >= 2:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.no_depth_test = true
			if i == 3: material.albedo_texture = GradientTexture2D.new()
		var sample := MeshInstance3D.new()
		var mesh := QuadMesh.new()
		mesh.material = material
		sample.mesh = mesh
		sample.position = Vector3(0,0,-2)
		viewport.add_child(sample)
	for i in 4: await RenderingServer.frame_post_draw
	viewport.queue_free()

func _fail(reason: String) -> void:
	push_error(reason)
	quit(1)
