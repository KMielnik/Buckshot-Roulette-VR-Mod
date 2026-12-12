extends MultiMeshInstance3D

const DUST_SHADER := """
	shader_type spatial;
	render_mode unshaded, depth_draw_never;
	varying float brightness;
	void vertex() {
		float p = float(INSTANCE_ID) * 2.4;
		float t = TIME * (0.32 + 0.14 * sin(p)) + p;
		VERTEX += vec3(0.052*sin(t), 0.075*cos(t*0.86), 0.025*cos(t));
		brightness = 0.22 + 0.15 * sin(p + t * 1.7);
	}
	void fragment() {
		ALBEDO = vec3(1.0, 0.77, 0.5);
		ALPHA = brightness;
	}
	"""

# Sparse fibres suspended in the pool of light. One world-space draw shared
# by both eyes. No lights, screen texture, physics or game RNG.
func mount(desk: Transform3D, units: float) -> void:
	top_level = true
	global_transform = Transform3D(desk.basis.scaled(Vector3.ONE * units), desk.origin)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = units * .2
	var shader := Shader.new()
	shader.code = DUST_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	var grain := SphereMesh.new()
	grain.radial_segments = 5
	grain.rings = 2
	grain.radius = .00135
	grain.height = .0027
	grain.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = grain
	batch.instance_count = 48
	var random := RandomNumberGenerator.new()
	random.seed = 1983
	for i in batch.instance_count:
		var offset := Vector3(random.randf_range(-.52,.52), random.randf_range(-.19,.44), random.randf_range(-1.04,-.48))
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, offset))
	multimesh = batch
	hide()
