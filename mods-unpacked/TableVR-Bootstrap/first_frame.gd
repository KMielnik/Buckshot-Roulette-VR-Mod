extends Node3D

# Godot 4.1 builds some Vulkan pipelines at first draw. Submit tiny samples
# of common first-use materials under the already opaque entry fade. No
# borrowed nodes, animation players, script instances or physics bodies.
func prepare(head: Camera3D, text: Node, interaction: Node, guide: Node) -> void:
	if DisplayServer.get_name() == "headless": return
	head.add_child(self)
	position.z = -.35 * XRServer.world_scale
	scale = Vector3.ONE * .003
	var rounds := interaction.shotgun.roundManager as Node
	if is_instance_valid(rounds):
		_sample(rounds.roundIndicatorParent)
		_sample(rounds.roundIndicator)
	if is_instance_valid(text):
		for prototype in [text.dialogue,text.timer,guide.title]:
			var sample := Label3D.new()
			sample.font = prototype.font
			sample.font_size = prototype.font_size
			sample.outline_size = prototype.outline_size
			sample.no_depth_test = prototype.no_depth_test
			sample.double_sided = prototype.double_sided
			sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sample.text = "A"
			add_child(sample)
	for item in [guide.fill,guide.backing,guide.glow]: _sample(item)
	RenderingServer.frame_post_draw.connect(_retire,CONNECT_ONE_SHOT)

func _sample(item: Node) -> void:
	if not item is MeshInstance3D or item.mesh == null: return
	var display := MeshInstance3D.new()
	display.mesh = item.mesh
	display.material_override = item.material_override
	for i in item.get_surface_override_material_count():
		display.set_surface_override_material(i,item.get_surface_override_material(i))
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	display.ignore_occlusion_culling = true
	display.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	display.position = -item.get_aabb().get_center()
	add_child(display)

func _retire() -> void:
	hide()
	queue_free()
